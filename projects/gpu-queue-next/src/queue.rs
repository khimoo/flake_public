//! The queue on disk. Calls of any version of this program share it, so the names and the meaning of
//! the files must not change:
//!
//!   lock      held while a ticket is published or cancelled, and while a call starts a program
//!   last      the last number that was given to a ticket
//!   N.json    ticket N; complete and unchanged from its publication until its scope has ended
//!   N.state   what ticket N does now, for people
//!   N.cancel  exists when ticket N must not start another program
//!
//! A ticket counts for as long as its scope lives. The ticket with the lowest number has the GPU.

use std::fs::{self, DirBuilder, File, TryLockError};
use std::io::{ErrorKind, Write};
use std::os::unix::fs::DirBuilderExt;
use std::path::{Path, PathBuf};
use std::{env, fmt};

use serde::{Deserialize, Serialize};

use crate::admission::count;
use crate::error::{Context, Error, Result, failed};
use crate::scope::{Life, Scope, check_visible};

/// What other calls must know about a ticket. A later version can add fields.
#[derive(Debug, Deserialize, Serialize)]
pub struct Record {
    pub scope: Scope,
    pub task: String,
}

pub struct Ticket {
    pub number: u64,
    /// The reason instead of the record when the file cannot be read.
    record: std::result::Result<Record, String>,
}

impl Ticket {
    fn life(&self) -> Life {
        match &self.record {
            Ok(record) => record.scope.life(),
            Err(reason) => Life::Unknown(reason.clone()),
        }
    }

    pub fn task(&self) -> &str {
        self.record.as_ref().map_or("?", |record| &record.task)
    }
}

/// The ticket that must end first.
pub struct Blocker {
    number: u64,
    unknown: Option<String>,
}

impl fmt::Display for Blocker {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "ticket {}", self.number)?;
        match &self.unknown {
            Some(reason) => write!(f, ", which may still run: {reason}"),
            None => Ok(()),
        }
    }
}

/// What a call does while another one holds the lock.
enum Contention {
    Wait,
    GiveUp,
}

pub struct Queue {
    directory: PathBuf,
    contention: Contention,
}

impl Queue {
    pub fn open() -> Result<Queue> {
        check_visible()?;
        let Some(runtime) = env::var_os("XDG_RUNTIME_DIR").filter(|path| !path.is_empty()) else {
            return failed("XDG_RUNTIME_DIR is not set");
        };
        let directory = Path::new(&runtime).join("gpu-queue");
        match DirBuilder::new().mode(0o700).create(&directory) {
            Err(error) if error.kind() != ErrorKind::AlreadyExists => {
                Err(error).context(format!("create {}", directory.display()))
            }
            _ => Ok(Queue {
                directory,
                contention: Contention::Wait,
            }),
        }
    }

    /// Makes every use of the lock fail as unavailable instead of waiting for another call.
    pub fn without_waiting(self) -> Queue {
        Queue {
            contention: Contention::GiveUp,
            ..self
        }
    }

    fn path(&self, number: u64, kind: &str) -> PathBuf {
        self.directory.join(format!("{number}.{kind}"))
    }

    fn lock(&self) -> Result<File> {
        let path = self.directory.join("lock");
        let action = || format!("lock {}", path.display());
        let file = File::options()
            .create(true)
            .truncate(false)
            .write(true)
            .open(&path)
            .context(action())?;
        match self.contention {
            Contention::Wait => file.lock().context(action())?,
            Contention::GiveUp => match file.try_lock() {
                Err(TryLockError::WouldBlock) => {
                    return Err(Error::Unavailable("another call is using the queue".into()));
                }
                locked => locked.context(action())?,
            },
        }
        Ok(file)
    }

    /// The published tickets, in their order.
    fn tickets(&self) -> Result<Vec<Ticket>> {
        let action = || format!("read {}", self.directory.display());
        let mut numbers = Vec::new();
        for entry in fs::read_dir(&self.directory).context(action())? {
            let name = entry.context(action())?.file_name();
            let number = name.to_str().and_then(|name| name.strip_suffix(".json"));
            numbers.extend(number.and_then(count));
        }
        numbers.sort_unstable();
        let mut tickets = Vec::new();
        for number in numbers {
            let path = self.path(number, "json");
            let record = match fs::read_to_string(&path) {
                Ok(text) => serde_json::from_str(&text).map_err(|error| error.to_string()),
                // Only a ticket whose scope has ended is removed.
                Err(error) if error.kind() == ErrorKind::NotFound => continue,
                Err(error) => Err(error.to_string()),
            };
            tickets.push(Ticket {
                number,
                record: record.map_err(|error| format!("{}: {error}", path.display())),
            });
        }
        Ok(tickets)
    }

    /// The tickets that count, with what each does now.
    pub fn live(&self) -> Result<Vec<(Ticket, String)>> {
        let mut live = Vec::new();
        for ticket in self.tickets()? {
            let state = match ticket.life() {
                Life::Gone => continue,
                Life::Unknown(reason) => format!("may still run: {reason}"),
                Life::Alive if self.is_cancelled(ticket.number)? => "being cancelled".into(),
                Life::Alive => fs::read_to_string(self.path(ticket.number, "state"))
                    .unwrap_or_else(|_| "queued".into()),
            };
            live.push((ticket, state));
        }
        Ok(live)
    }

    /// The first ticket below `number` that has not ended for certain.
    pub fn blocker(&self, number: u64) -> Result<Option<Blocker>> {
        for ticket in self.tickets()? {
            if ticket.number >= number {
                break;
            }
            let unknown = match ticket.life() {
                Life::Gone => continue,
                Life::Alive => None,
                Life::Unknown(reason) => Some(reason),
            };
            return Ok(Some(Blocker {
                number: ticket.number,
                unknown,
            }));
        }
        Ok(None)
    }

    /// Adds a ticket at the end of the queue and returns its number.
    pub fn publish(&self, record: &Record) -> Result<u64> {
        let _lock = self.lock()?;
        self.append(record)
    }

    /// Adds a ticket only if the queue is empty.
    pub fn publish_first(&self, record: &Record) -> Result<std::result::Result<u64, Blocker>> {
        let _lock = self.lock()?;
        match self.blocker(u64::MAX)? {
            Some(blocker) => Ok(Err(blocker)),
            None => self.append(record).map(Ok),
        }
    }

    fn append(&self, record: &Record) -> Result<u64> {
        let path = self.directory.join("last");
        let last = match fs::read_to_string(&path) {
            Ok(text) => match count(&text) {
                Some(last) => last,
                None => return failed(format!("{} is damaged", path.display())),
            },
            Err(error) if error.kind() == ErrorKind::NotFound => 0,
            Err(error) => return Err(error).context(format!("read {}", path.display())),
        };
        let tickets = self.tickets()?;
        let number = 1 + tickets
            .last()
            .map_or(last, |ticket| last.max(ticket.number));
        for ticket in tickets.iter().filter(|ticket| ticket.life() == Life::Gone) {
            self.remove(ticket.number)?;
        }
        // In this order, a crash between the two writes loses a number and never gives one twice.
        self.replace(&path, &number.to_string())?;
        let record = serde_json::to_string(record).context("write a ticket")?;
        self.replace(&self.path(number, "json"), &record)?;
        Ok(number)
    }

    fn remove(&self, number: u64) -> Result<()> {
        // The ticket goes last, so an interrupted removal is repeated.
        for kind in ["state.new", "state", "cancel", "json"] {
            let path = self.path(number, kind);
            match fs::remove_file(&path) {
                Err(error) if error.kind() != ErrorKind::NotFound => {
                    return Err(error).context(format!("remove {}", path.display()));
                }
                _ => {}
            }
        }
        Ok(())
    }

    /// Replaces a file of the queue. The caller holds the lock.
    fn replace(&self, path: &Path, text: &str) -> Result<()> {
        write_and_rename(&self.directory.join("new"), path, text)
    }

    /// Records what a ticket does now. Only the call that owns the ticket does this.
    pub fn describe(&self, number: u64, state: &str) -> Result<()> {
        write_and_rename(
            &self.path(number, "state.new"),
            &self.path(number, "state"),
            state,
        )
    }

    pub fn is_cancelled(&self, number: u64) -> Result<bool> {
        let path = self.path(number, "cancel");
        path.try_exists()
            .context(format!("read {}", path.display()))
    }

    /// Starts a program for a ticket. A cancellation comes either before the start, which then does not
    /// happen, or after it, and then finds the program in the scope.
    pub fn start<T>(&self, number: u64, program: impl FnOnce() -> T) -> Result<T> {
        let _lock = self.lock()?;
        if self.is_cancelled(number)? {
            return failed(format!("ticket {number} is cancelled"));
        }
        Ok(program())
    }

    /// Stops everything of a ticket. Returns when its scope has ended.
    pub fn cancel(&self, number: u64) -> Result<()> {
        let lock = self.lock()?;
        let tickets = self.tickets()?;
        let ticket = tickets
            .into_iter()
            .find(|ticket| ticket.number == number && ticket.life() != Life::Gone);
        let Some(ticket) = ticket else {
            return failed(format!("ticket {number} is not in the queue"));
        };
        let record = ticket.record.or_else(failed)?;
        let path = self.path(number, "cancel");
        File::create(&path).context(format!("create {}", path.display()))?;
        drop(lock);
        record.scope.stop()
    }
}

fn write_and_rename(temporary: &Path, path: &Path, text: &str) -> Result<()> {
    File::create(temporary)
        .and_then(|mut file| file.write_all(text.as_bytes()))
        .and_then(|()| fs::rename(temporary, path))
        .context(format!("write {}", path.display()))
}
