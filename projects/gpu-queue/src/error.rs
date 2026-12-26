//! How a call ends without its task having started.

use std::fmt::{self, Display};

#[derive(Debug)]
pub enum Error {
    /// `try` could not start the task now.
    Unavailable(String),
    /// The call is refused or cannot continue.
    Failed(String),
}

pub type Result<T> = std::result::Result<T, Error>;

impl Error {
    pub fn exit_code(&self) -> u8 {
        match self {
            Error::Unavailable(_) => 75,
            Error::Failed(_) => 125,
        }
    }
}

impl Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        match self {
            Error::Unavailable(reason) | Error::Failed(reason) => f.write_str(reason),
        }
    }
}

pub fn failed<T>(reason: impl Into<String>) -> Result<T> {
    Err(Error::Failed(reason.into()))
}

pub trait Context<T> {
    fn context(self, action: impl Display) -> Result<T>;
}

impl<T, E: Display> Context<T> for std::result::Result<T, E> {
    fn context(self, action: impl Display) -> Result<T> {
        self.map_err(|error| Error::Failed(format!("cannot {action}: {error}")))
    }
}
