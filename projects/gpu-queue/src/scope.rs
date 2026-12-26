//! Transient systemd user scopes. Every queued call lives in one of its own, so the kernel can tell
//! whether anything of the call still runs.

use std::ffi::OsString;
use std::io::{self, ErrorKind};
use std::os::unix::process::CommandExt;
use std::process::Command;
use std::time::Duration;
use std::{env, fs, process, thread};

use rustix::io::Errno;
use rustix::process::{Pid, PidfdFlags, Signal, pidfd_open, pidfd_send_signal};
use serde::{Deserialize, Serialize};

use crate::error::{Context, Error, Result, failed};

// The package fixes the store paths. A wrapper that sets PATH would change the environment of the tasks.
const SYSTEMD_RUN: &str = match option_env!("GPU_QUEUE_SYSTEMD_RUN") {
    Some(path) => path,
    None => "systemd-run",
};
const SYSTEMCTL: &str = match option_env!("GPU_QUEUE_SYSTEMCTL") {
    Some(path) => path,
    None => "systemctl",
};
const ENV: &str = match option_env!("GPU_QUEUE_ENV") {
    Some(path) => path,
    None => "env",
};

const CGROUPS: &str = "/sys/fs/cgroup";

/// The cgroup path of a scope that belongs to one queued call.
#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(try_from = "String", into = "String")]
pub struct Scope(String);

impl TryFrom<String> for Scope {
    type Error = String;

    fn try_from(path: String) -> std::result::Result<Scope, String> {
        let unit = path.rsplit('/').next().unwrap_or_default();
        if path.starts_with('/') && !path.split('/').any(|part| part == "..") && is_queued(unit) {
            Ok(Scope(path))
        } else {
            Err(format!("{path:?} is not the scope of a queued call"))
        }
    }
}

impl From<Scope> for String {
    fn from(scope: Scope) -> String {
        scope.0
    }
}

#[derive(Debug, PartialEq)]
pub enum Life {
    /// At least one process of the scope runs.
    Alive,
    Gone,
    Unknown(String),
}

/// Whether a cgroup with this name is the scope of a queued call.
fn is_queued(cgroup: &str) -> bool {
    cgroup.starts_with("gpu-queue-") && cgroup.ends_with(".scope")
}

fn cgroup_of(process: &str) -> io::Result<String> {
    let text = fs::read_to_string(format!("/proc/{process}/cgroup"))?;
    let path = text.lines().find_map(|line| line.strip_prefix("0::"));
    path.map(String::from)
        .ok_or_else(|| io::Error::other("cgroup v2 is not in use"))
}

/// Whether this process descends from a queued call. The parents count too, because a task can start
/// this process in another scope and still wait for it.
pub fn is_nested() -> Result<bool> {
    let mut pid = process::id();
    while pid != 0 {
        let parent = cgroup_of(&pid.to_string()).and_then(|cgroup| {
            let status = fs::read_to_string(format!("/proc/{pid}/status"))?;
            let parent = status.lines().find_map(|line| line.strip_prefix("PPid:"));
            Ok((cgroup, parent.and_then(|pid| pid.trim().parse().ok())))
        });
        match parent {
            Ok((cgroup, _)) if cgroup.split('/').any(is_queued) => return Ok(true),
            Ok((_, parent)) => pid = parent.unwrap_or(0),
            // The parent ended after it was looked up, so it does not wait for this process.
            Err(error)
                if error.kind() == ErrorKind::NotFound
                    || Errno::from_io_error(&error) == Some(Errno::SRCH) =>
            {
                break;
            }
            Err(error) => return Err(error).context("read the parents of this process"),
        }
    }
    Ok(false)
}

/// Replaces this process by `gpu-queue CALL` in a new scope. The process ID, the standard streams, the
/// working directory and the environment stay.
pub fn enter(call: impl FnOnce(&str) -> Vec<OsString>) -> Error {
    let prepared = fs::read_to_string("/proc/sys/kernel/random/uuid").and_then(|uuid| {
        Ok((
            format!("gpu-queue-{}.scope", uuid.trim()),
            env::current_exe()?,
        ))
    });
    let (unit, program) = match prepared.context("prepare a scope") {
        Ok(prepared) => prepared,
        Err(error) => return error,
    };
    // systemd-run replaces INVOCATION_ID by the one of the scope.
    let invocation = match env::var_os("INVOCATION_ID") {
        Some(id) => {
            let mut variable = OsString::from("INVOCATION_ID=");
            variable.push(id);
            vec![variable]
        }
        None => vec!["-u".into(), "INVOCATION_ID".into()],
    };
    let error = Command::new(SYSTEMD_RUN)
        .args(["--user", "--scope", "--collect", "--quiet"])
        .args(["--no-ask-password", "--expand-environment=no"])
        // The default description is the command line, whose arguments can be secrets.
        .arg("--description=A call of gpu-queue")
        .arg(format!("--unit={unit}"))
        .args(["--", ENV])
        .args(invocation)
        .arg(program)
        .args(call(&unit))
        .exec();
    Error::Failed(format!("cannot execute {SYSTEMD_RUN}: {error}"))
}

/// The scope of this process, which `enter` made with the name `unit`.
pub fn entered(unit: &str) -> Result<Scope> {
    let path = cgroup_of("self").context("read the cgroup of this process")?;
    let scope = match Scope::try_from(path) {
        Ok(scope) if scope.unit() == unit => scope,
        _ => return failed(format!("this process is not in the scope {unit}")),
    };
    // The other calls look at the same place, so they see this call only if this process sees itself.
    match scope.life() {
        Life::Alive => Ok(scope),
        _ => failed(format!("cannot see the scope {unit} in {CGROUPS}")),
    }
}

/// Fails when a missing cgroup would not mean that a scope has ended.
pub fn check_visible() -> Result<()> {
    let path = cgroup_of("self").context("read the cgroup of this process")?;
    fs::metadata(format!("{CGROUPS}{path}/cgroup.procs"))
        .map(drop)
        .context("see the cgroups")
}

impl Scope {
    fn unit(&self) -> &str {
        self.0.rsplit('/').next().unwrap_or_default()
    }

    /// Asks the kernel, because systemd keeps an empty scope active when its process was killed while the
    /// scope was made.
    pub fn life(&self) -> Life {
        match fs::read_to_string(format!("{CGROUPS}{}/cgroup.events", self.0)) {
            Ok(events) if events.lines().any(|line| line == "populated 1") => Life::Alive,
            Ok(events) if events.lines().any(|line| line == "populated 0") => Life::Gone,
            Ok(_) => Life::Unknown("its cgroup reports no state".into()),
            Err(error)
                if error.kind() == ErrorKind::NotFound
                    || Errno::from_io_error(&error) == Some(Errno::NODEV) =>
            {
                Life::Gone
            }
            Err(error) => Life::Unknown(format!("cannot read its cgroup: {error}")),
        }
    }

    /// Stops every process of the scope and returns when systemd is done.
    pub fn stop(&self) -> Result<()> {
        let output = Command::new(SYSTEMCTL)
            .args(["--user", "--no-ask-password", "stop", "--", self.unit()])
            .output()
            .context(format!("execute {SYSTEMCTL}"))?;
        match self.life() {
            Life::Gone => Ok(()),
            Life::Alive => failed(format!(
                "{} still runs: {}",
                self.unit(),
                String::from_utf8_lossy(&output.stderr).trim()
            )),
            Life::Unknown(reason) => failed(format!("{} may still run: {reason}", self.unit())),
        }
    }

    /// Kills all processes of the scope but this one, and returns when they are gone.
    pub fn kill_others(&self) -> Result<()> {
        let list = format!("{CGROUPS}{}/cgroup.procs", self.0);
        loop {
            let processes = fs::read_to_string(&list).context(format!("read {list}"))?;
            let mut others = processes
                .lines()
                .filter_map(|line| line.parse().ok().and_then(Pid::from_raw))
                .filter(|pid| *pid != rustix::process::getpid())
                .peekable();
            if others.peek().is_none() {
                return Ok(());
            }
            for pid in others {
                self.kill(pid);
            }
            thread::sleep(Duration::from_millis(20));
        }
    }

    /// Kills a process if it is still in this scope. `kill_others` repeats what fails here.
    fn kill(&self, pid: Pid) {
        let Ok(process) = pidfd_open(pid, PidfdFlags::empty()) else {
            return;
        };
        // The pidfd holds the process, so the number cannot pass to another process after this check.
        let cgroup = cgroup_of(&pid.as_raw_nonzero().to_string());
        if cgroup.is_ok_and(|cgroup| cgroup == self.0) {
            let _ = pidfd_send_signal(process, Signal::KILL);
        }
    }
}
