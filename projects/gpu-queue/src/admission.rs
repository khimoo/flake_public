//! Whether a task fits in the VRAM that is free now.

use std::fmt::{self, Display};
use std::fs;
use std::path::Path;

use serde::Deserialize;

#[derive(Clone, Copy, Debug, Deserialize, Eq, Ord, PartialEq, PartialOrd)]
pub struct Mib(pub u64);

impl Display for Mib {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "{} MiB", self.0)
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Vram {
    pub free: Mib,
    pub total: Mib,
}

#[derive(Debug, PartialEq)]
pub enum Admission {
    Start,
    Insufficient,
    /// More than the GPU has, so waiting cannot help.
    Impossible,
}

pub fn admit(required: Mib, vram: Vram) -> Admission {
    if required > vram.total {
        Admission::Impossible
    } else if required > vram.free {
        Admission::Insufficient
    } else {
        Admission::Start
    }
}

pub enum Unmeasured {
    /// The read failed and can succeed later.
    Unreadable(String),
    /// The driver does not report amounts in the known form.
    Invalid(String),
}

impl Vram {
    /// Reads the counters of the amdgpu driver, which are in bytes.
    pub fn read(device: &Path) -> Result<Vram, Unmeasured> {
        let bytes = |file: &str| {
            let path = device.join(file);
            let text = fs::read_to_string(&path).map_err(|error| {
                Unmeasured::Unreadable(format!("cannot read {}: {error}", path.display()))
            })?;
            count(&text).ok_or_else(|| {
                Unmeasured::Invalid(format!("{} is not a number of bytes", path.display()))
            })
        };
        let total = bytes("mem_info_vram_total")?;
        let used = bytes("mem_info_vram_used")?;
        let free = total.checked_sub(used).ok_or_else(|| {
            Unmeasured::Invalid(format!(
                "{} reports more used VRAM than it has",
                device.display()
            ))
        })?;
        let mib = |bytes| Mib(bytes / (1024 * 1024));
        Ok(Vram {
            free: mib(free),
            total: mib(total),
        })
    }
}

/// The number on a single line of decimal digits.
pub fn count(text: &str) -> Option<u64> {
    let digits = text.strip_suffix('\n').unwrap_or(text);
    let decimal = digits.bytes().all(|byte| byte.is_ascii_digit());
    decimal.then(|| digits.parse().ok()).flatten()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_task_starts_only_when_its_whole_requirement_is_free() {
        let vram = Vram {
            free: Mib(3000),
            total: Mib(8000),
        };
        assert_eq!(admit(Mib(0), vram), Admission::Start);
        assert_eq!(admit(Mib(3000), vram), Admission::Start);
        assert_eq!(admit(Mib(3001), vram), Admission::Insufficient);
        assert_eq!(admit(Mib(8000), vram), Admission::Insufficient);
        assert_eq!(admit(Mib(8001), vram), Admission::Impossible);
    }

    #[test]
    fn only_a_single_unsigned_decimal_is_an_amount() {
        assert_eq!(count("4096\n"), Some(4096));
        assert_eq!(count("0"), Some(0));
        for text in [
            "",
            "\n",
            "-1",
            "+1",
            " 1",
            "1.5",
            "1 2",
            "1\n2\n",
            "18446744073709551616",
        ] {
            assert_eq!(count(text), None, "{text:?}");
        }
    }
}
