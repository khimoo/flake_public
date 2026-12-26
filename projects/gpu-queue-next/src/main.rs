//! gpu-queue runs declared GPU tasks one at a time, in the order of their calls, when enough VRAM is free.

mod admission;
mod error;
mod queue;
mod registry;
mod runner;
mod scope;

use std::ffi::OsString;
use std::fs::File;
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::{env, fs, io};

use admission::{Unmeasured, Vram, count};
use error::{Context, Error, Result, failed};
use queue::Queue;
use registry::Registry;
use runner::Call;

const USAGE: &str = "\
usage: gpu-queue [--config FILE] COMMAND
  run NAME [ARGS...]  wait for the turn of the task NAME and for its VRAM, then run it
  try NAME [ARGS...]  run the task NAME if it can start now, otherwise exit with status 75
  status              show the queue
  cancel NUMBER       stop everything of a ticket
  check               check the declarations";

/// The command that `run` and `try` execute in the scope they made.
const IN_SCOPE: &str = "__in-scope";

fn main() -> ExitCode {
    let args: Vec<_> = env::args_os().skip(1).collect();
    match execute(&args) {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("gpu-queue: {error}");
            ExitCode::from(error.exit_code())
        }
    }
}

fn execute(args: &[OsString]) -> Result<()> {
    let (config, args) = match args {
        [flag, path, rest @ ..] if flag == "--config" => (Some(Path::new(path)), rest),
        _ => (None, args),
    };
    match args {
        [mode, name, rest @ ..] if mode == "run" || mode == "try" => {
            Err(enter(config, mode, name, rest))
        }
        [command, unit, mode, name, rest @ ..] if command == IN_SCOPE => {
            Err(call(config, unit, mode, name, rest))
        }
        [command] if command == "status" => status(config),
        [command, number] if command == "cancel" => match number.to_str().and_then(count) {
            Some(number) => Queue::open()?.cancel(number),
            None => failed(USAGE),
        },
        [command] if command == "check" => {
            let (registry, _) = declarations(&config_path(config)?)?;
            registry.check_programs().or_else(failed)
        }
        [flag] if flag == "--help" => print(USAGE),
        _ => failed(USAGE),
    }
}

/// Checks a call and repeats it in a scope of its own.
fn enter(config: Option<&Path>, mode: &OsString, name: &OsString, args: &[OsString]) -> Error {
    let checked = || {
        // A switch of the Home Manager generation changes the link, not the file behind it.
        let path = config_path(config)?;
        let path = fs::canonicalize(&path).context(format!("read {}", path.display()))?;
        job(declarations(&path)?.0, name)?;
        if scope::is_nested()? {
            return failed("a task, a probe or a release must not use the queue it runs in");
        }
        // Without a runtime directory, systemd-run would fail with a status of its own.
        Queue::open()?;
        Ok(path)
    };
    match checked() {
        Ok(path) => scope::enter(|unit| {
            let head: [OsString; 6] = [
                "--config".into(),
                path.into(),
                IN_SCOPE.into(),
                unit.into(),
                mode.clone(),
                name.clone(),
            ];
            head.into_iter().chain(args.iter().cloned()).collect()
        }),
        Err(error) => error,
    }
}

/// Queues the call that `enter` made.
fn call(
    config: Option<&Path>,
    unit: &OsString,
    mode: &OsString,
    name: &OsString,
    args: &[OsString],
) -> Error {
    let prepare = || {
        let scope = scope::entered(&unit.to_string_lossy())?;
        let (registry, declarations) = declarations(&config_path(config)?)?;
        let call = Call {
            scope,
            device: registry.device.clone(),
            job: job(registry, name)?,
            args: args.to_vec(),
            _declarations: declarations,
        };
        Ok((Queue::open()?, call))
    };
    match prepare() {
        Ok((queue, call)) if mode == "try" => runner::try_run(queue, call),
        Ok((queue, call)) => runner::run(queue, call),
        Err(error) => error,
    }
}

fn job(registry: Registry, name: &OsString) -> Result<registry::Job> {
    let job = name.to_str().and_then(|name| registry.job(name));
    job.ok_or_else(|| Error::Failed(format!("the task {name:?} is not registered")))
}

fn config_path(config: Option<&Path>) -> Result<PathBuf> {
    let base = |name| {
        env::var_os(name)
            .filter(|path| !path.is_empty())
            .map(PathBuf::from)
    };
    let default = || {
        let base = base("XDG_CONFIG_HOME").or_else(|| Some(base("HOME")?.join(".config")))?;
        Some(base.join("gpu-queue/config.json"))
    };
    config
        .map(PathBuf::from)
        .or_else(default)
        .ok_or_else(|| Error::Failed("HOME is not set".into()))
}

/// Reads the declarations. Returns the open file too.
fn declarations(path: &Path) -> Result<(Registry, File)> {
    let mut text = String::new();
    let file = File::open(path)
        .and_then(|mut file| file.read_to_string(&mut text).map(|_| file))
        .context(format!("read {}", path.display()))?;
    match Registry::parse(&text) {
        Ok(registry) => Ok((registry, file)),
        Err(error) => failed(format!("{}: {error}", path.display())),
    }
}

fn status(config: Option<&Path>) -> Result<()> {
    let (registry, _) = declarations(&config_path(config)?)?;
    let vram = match Vram::read(&registry.device) {
        Ok(vram) => format!("{} free of {}", vram.free, vram.total),
        Err(Unmeasured::Unreadable(reason) | Unmeasured::Invalid(reason)) => reason,
    };
    let mut text = format!("VRAM: {vram}");
    for (ticket, state) in Queue::open()?.live()? {
        text += &format!("\n{}  {}  {state}", ticket.number, ticket.task());
    }
    print(&text)
}

fn print(text: &str) -> Result<()> {
    writeln!(io::stdout(), "{text}").context("write the output")
}
