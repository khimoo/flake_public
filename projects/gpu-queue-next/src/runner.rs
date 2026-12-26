//! One call from its place in the queue to the start of its task.

use std::ffi::OsString;
use std::fs::File;
use std::iter;
use std::os::unix::fs::FileExt;
use std::os::unix::process::CommandExt;
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::thread;
use std::time::Duration;

use rustix::fs::{MemfdFlags, memfd_create};

use crate::admission::{Admission, Mib, Unmeasured, Vram, admit, count};
use crate::error::{Context, Error, Result, failed};
use crate::queue::{Queue, Record};
use crate::registry::{Argv, Job, Requirement};
use crate::scope::Scope;

const TIMEOUT: &str = match option_env!("GPU_QUEUE_TIMEOUT") {
    Some(path) => path,
    None => "timeout",
};

const PROBE_SECONDS: u32 = 10;
const PROBE_BYTES: usize = 64;
const RELEASE_SECONDS: u32 = 60;
const TURN_POLL: Duration = Duration::from_millis(500);

/// The pauses between two looks at the VRAM.
fn pauses() -> impl Iterator<Item = Duration> {
    [1, 2, 4, 8]
        .into_iter()
        .chain(iter::repeat(10))
        .map(Duration::from_secs)
}

pub struct Call {
    pub scope: Scope,
    pub device: PathBuf,
    pub job: Job,
    pub args: Vec<OsString>,
    /// The open file keeps the declarations, and the programs they name, from the Nix garbage collector.
    pub _declarations: File,
}

enum Look {
    Enough,
    Short(Mib),
    /// Nothing is known now. It can be known later.
    Unknown(String),
}

/// A call that is in the queue.
struct Queued {
    queue: Queue,
    number: u64,
    call: Call,
    told: String,
}

/// Waits until the task can start, and replaces this process by it.
pub fn run(queue: Queue, call: Call) -> Error {
    let number = match queue.publish(&call.record()) {
        Ok(number) => number,
        Err(error) => return error,
    };
    let mut queued = Queued::new(queue, number, call);
    match queued.wait_for_turn().and_then(|()| queued.wait_for_vram()) {
        Ok(()) => queued.start(),
        Err(error) => error,
    }
}

/// Replaces this process by the task if it can start now.
pub fn try_run(queue: Queue, call: Call) -> Error {
    let queue = queue.without_waiting();
    let number = match queue.publish_first(&call.record()) {
        Ok(Ok(number)) => number,
        Ok(Err(blocker)) => return Error::Unavailable(format!("the GPU belongs to {blocker}")),
        Err(error) => return error,
    };
    let queued = Queued::new(queue, number, call);
    match queued.look() {
        Ok(Look::Enough) => queued.start(),
        Ok(Look::Short(required)) => Error::Unavailable(format!("{required} of VRAM are not free")),
        Ok(Look::Unknown(reason)) => Error::Unavailable(reason),
        Err(error) => error,
    }
}

impl Call {
    fn record(&self) -> Record {
        Record {
            scope: self.scope.clone(),
            task: self.job.name.to_string(),
        }
    }
}

impl Queued {
    fn new(queue: Queue, number: u64, call: Call) -> Queued {
        Queued {
            queue,
            number,
            call,
            told: String::new(),
        }
    }

    fn wait_for_turn(&mut self) -> Result<()> {
        while let Some(blocker) = self.queue.blocker(self.number)? {
            self.wait(format!("waiting for {blocker}"), TURN_POLL)?;
        }
        Ok(())
    }

    fn wait_for_vram(&mut self) -> Result<()> {
        let mut turn = 0;
        for pause in pauses() {
            let reason = match self.look()? {
                Look::Enough => return Ok(()),
                Look::Unknown(reason) => format!("waiting: {reason}"),
                Look::Short(required) => {
                    let mut reason = format!("waiting for {required} of free VRAM");
                    let releases = &self.call.job.releases;
                    if let Some((provider, release)) = releases.get(turn % releases.len().max(1)) {
                        self.describe(&format!("asking {provider} to release VRAM"));
                        if let Err(error) = self.help(release, RELEASE_SECONDS, Stdio::null())? {
                            reason += &format!("; the release of {provider} {error}");
                        }
                        turn += 1;
                    }
                    reason
                }
            };
            self.wait(reason, pause)?;
        }
        unreachable!("the pauses do not end")
    }

    /// Compares what the task needs with what is free at this moment.
    fn look(&self) -> Result<Look> {
        let required = match &self.call.job.required {
            Requirement::Fixed(required) => *required,
            Requirement::Probe(probe) => match self.probe(probe)? {
                Ok(required) => required,
                Err(error) => return Ok(Look::Unknown(format!("the VRAM probe {error}"))),
            },
        };
        let vram = match Vram::read(&self.call.device) {
            Ok(vram) => vram,
            Err(Unmeasured::Unreadable(reason)) => return Ok(Look::Unknown(reason)),
            Err(Unmeasured::Invalid(reason)) => return failed(reason),
        };
        match admit(required, vram) {
            Admission::Start => Ok(Look::Enough),
            Admission::Insufficient => Ok(Look::Short(required)),
            Admission::Impossible => failed(format!(
                "the task needs {required} of VRAM, but the GPU has {}",
                vram.total
            )),
        }
    }

    /// Asks a probe how much VRAM the task needs. Returns the amount, or how the probe failed.
    fn probe(&self, argv: &Argv) -> Result<std::result::Result<Mib, String>> {
        self.describe("asking how much VRAM the task needs");
        // A pipe would stay open for as long as any descendant of the probe holds it.
        let output = memfd_create("gpu-queue-probe", MemfdFlags::CLOEXEC)
            .map(File::from)
            .context("create a buffer")?;
        let stdout = output.try_clone().context("create a buffer")?;
        if let Err(error) = self.help(argv, PROBE_SECONDS, stdout.into())? {
            return Ok(Err(error));
        }
        // The last byte is only used by an answer that is too long.
        let mut answer = [0; PROBE_BYTES + 1];
        let length = output.read_at(&mut answer, 0).context("read a buffer")?;
        let required = str::from_utf8(&answer[..length])
            .ok()
            .filter(|answer| answer.len() <= PROBE_BYTES)
            .and_then(count);
        match required {
            Some(required) => Ok(Ok(Mib(required))),
            None => failed(format!(
                "the VRAM probe did not print a number of MiB in at most {PROBE_BYTES} bytes"
            )),
        }
    }

    /// Runs a probe or a release. Returns how it failed.
    fn help(
        &self,
        argv: &Argv,
        seconds: u32,
        stdout: Stdio,
    ) -> Result<std::result::Result<(), String>> {
        let child = self.queue.start(self.number, || {
            // timeout(1) bounds the helper even if this process is killed.
            Command::new(TIMEOUT)
                .args(["--signal=KILL", &seconds.to_string()])
                .arg(argv.program())
                .args(argv.args())
                .stdin(Stdio::null())
                .stdout(stdout)
                .spawn()
        })?;
        let status = match child.and_then(|mut child| child.wait()) {
            Ok(status) => status,
            Err(error) => return Ok(Err(format!("could not run: {error}"))),
        };
        self.call.scope.kill_others()?;
        if status.code() == Some(137) {
            return Ok(Err(format!("was killed (the limit is {seconds} seconds)")));
        }
        if !status.success() {
            return Ok(Err(format!("failed ({status})")));
        }
        Ok(Ok(()))
    }

    fn start(self) -> Error {
        let Call { job, args, .. } = &self.call;
        let started = self.queue.start(self.number, || {
            self.describe("running");
            // The lock is released when the task replaces this process.
            Command::new(job.command.program())
                .args(job.command.args())
                .args(args)
                .exec()
        });
        match started {
            Ok(error) => {
                Error::Failed(format!("cannot execute {}: {error}", job.command.program()))
            }
            Err(error) => error,
        }
    }

    fn wait(&mut self, reason: String, pause: Duration) -> Result<()> {
        if self.queue.is_cancelled(self.number)? {
            return failed(format!("ticket {} is cancelled", self.number));
        }
        self.describe(&reason);
        if self.told != reason {
            eprintln!("gpu-queue: ticket {} is {reason}", self.number);
            self.told = reason;
        }
        thread::sleep(pause);
        Ok(())
    }

    /// Shows the state in `gpu-queue status`. A call does not end because this fails.
    fn describe(&self, state: &str) {
        if let Err(error) = self.queue.describe(self.number, state) {
            eprintln!("gpu-queue: {error}");
        }
    }
}
