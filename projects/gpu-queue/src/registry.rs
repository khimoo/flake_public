//! The declarations: which tasks may enter the queue, and which programs can free VRAM.

use std::collections::BTreeMap;
use std::fmt::{self, Display};
use std::fs;
use std::marker::PhantomData;
use std::path::PathBuf;

use rustix::fs::{Access, access};
use serde::de::{self, Deserializer, MapAccess, Visitor};
use serde::{Deserialize, Serialize};

use crate::admission::Mib;

#[derive(Clone, Debug, Deserialize, Eq, Ord, PartialEq, PartialOrd, Serialize)]
#[serde(try_from = "String")]
pub struct Name(String);

impl TryFrom<String> for Name {
    type Error = String;

    fn try_from(name: String) -> Result<Name, String> {
        let plain = |byte: u8| byte.is_ascii_alphanumeric() || b"._-".contains(&byte);
        if !name.is_empty() && name.bytes().all(plain) {
            Ok(Name(name))
        } else {
            Err(format!(
                "the name {name:?} must consist of ASCII letters, digits, '.', '_' and '-'"
            ))
        }
    }
}

impl Display for Name {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        f.write_str(&self.0)
    }
}

/// A program, by its absolute path, and its first arguments.
#[derive(Clone, Debug, Deserialize)]
#[serde(try_from = "Vec<String>")]
pub struct Argv(Vec<String>);

impl TryFrom<Vec<String>> for Argv {
    type Error = String;

    fn try_from(argv: Vec<String>) -> Result<Argv, String> {
        match argv.first() {
            Some(program) if program.starts_with('/') => {}
            _ => return Err("a command must start with the absolute path of a program".into()),
        }
        if argv.iter().any(|arg| arg.contains('\0')) {
            return Err("a command must not contain a NUL character".into());
        }
        Ok(Argv(argv))
    }
}

impl Argv {
    pub fn program(&self) -> &str {
        &self.0[0]
    }

    pub fn args(&self) -> &[String] {
        &self.0[1..]
    }
}

#[derive(Clone, Debug, Deserialize)]
#[serde(
    untagged,
    expecting = "requiredVramMiB must be an unsigned integer or the command of a probe"
)]
pub enum Requirement {
    Fixed(Mib),
    Probe(Argv),
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct Task {
    command: Argv,
    #[serde(rename = "requiredVramMiB")]
    required: Requirement,
    provider: Option<Name>,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct Provider {
    release: Argv,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Registry {
    /// The sysfs directory of the GPU.
    pub device: PathBuf,
    #[serde(deserialize_with = "unique")]
    tasks: BTreeMap<Name, Task>,
    #[serde(deserialize_with = "unique")]
    providers: BTreeMap<Name, Provider>,
}

/// What one call needs from the declarations.
pub struct Job {
    pub name: Name,
    pub command: Argv,
    pub required: Requirement,
    /// The providers that this task may ask for VRAM: all but its own.
    pub releases: Vec<(Name, Argv)>,
}

impl Registry {
    pub fn parse(text: &str) -> Result<Registry, String> {
        let registry: Registry = serde_json::from_str(text).map_err(|error| error.to_string())?;
        if !registry.device.is_absolute() {
            return Err("device must be an absolute path".into());
        }
        for (name, task) in &registry.tasks {
            if let Some(provider) = &task.provider
                && !registry.providers.contains_key(provider)
            {
                return Err(format!(
                    "task {name} names the unregistered provider {provider}"
                ));
            }
        }
        Ok(registry)
    }

    /// Fails when a declared program cannot be executed.
    pub fn check_programs(&self) -> Result<(), String> {
        let tasks = self.tasks.values().flat_map(|task| {
            let probe = match &task.required {
                Requirement::Probe(probe) => Some(probe),
                Requirement::Fixed(_) => None,
            };
            [Some(&task.command), probe].into_iter().flatten()
        });
        let releases = self.providers.values().map(|provider| &provider.release);
        for argv in tasks.chain(releases) {
            let program = argv.program();
            let is_file = fs::metadata(program).is_ok_and(|metadata| metadata.is_file());
            if !is_file || access(program, Access::EXEC_OK).is_err() {
                return Err(format!("{program} is not an executable file"));
            }
        }
        Ok(())
    }

    pub fn job(mut self, name: &str) -> Option<Job> {
        let (name, task) = self.tasks.remove_entry(&Name(name.into()))?;
        let releases = self
            .providers
            .into_iter()
            .filter(|(provider, _)| task.provider.as_ref() != Some(provider))
            .map(|(provider, declared)| (provider, declared.release))
            .collect();
        Some(Job {
            name,
            command: task.command,
            required: task.required,
            releases,
        })
    }
}

/// Reads a map and rejects a key that occurs twice, where serde would keep the last one.
fn unique<'de, D, V>(deserializer: D) -> Result<BTreeMap<Name, V>, D::Error>
where
    D: Deserializer<'de>,
    V: Deserialize<'de>,
{
    struct Unique<V>(PhantomData<V>);

    impl<'de, V: Deserialize<'de>> Visitor<'de> for Unique<V> {
        type Value = BTreeMap<Name, V>;

        fn expecting(&self, f: &mut fmt::Formatter) -> fmt::Result {
            f.write_str("an object of named declarations")
        }

        fn visit_map<A: MapAccess<'de>>(self, mut access: A) -> Result<Self::Value, A::Error> {
            let mut map = BTreeMap::new();
            while let Some((name, value)) = access.next_entry::<Name, V>()? {
                if map.contains_key(&name) {
                    return Err(de::Error::custom(format!("{name} is declared twice")));
                }
                map.insert(name, value);
            }
            Ok(map)
        }
    }

    deserializer.deserialize_map(Unique(PhantomData))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn declare(tasks: &str, providers: &str) -> Result<Registry, String> {
        Registry::parse(&format!(
            r#"{{"device": "/sys/gpu", "tasks": {{{tasks}}}, "providers": {{{providers}}}}}"#
        ))
    }

    #[test]
    fn a_task_asks_every_provider_but_its_own() {
        let providers = r#"
            "a": {"release": ["/bin/a"]},
            "b": {"release": ["/bin/b", "now"]},
            "c": {"release": ["/bin/c"]}"#;
        let asked = |task: &str| {
            let job = declare(task, providers).unwrap().job("t").unwrap();
            job.releases
                .iter()
                .map(|(name, _)| name.to_string())
                .collect::<Vec<_>>()
        };
        let own = r#""t": {"command": ["/bin/t"], "requiredVramMiB": 0, "provider": "b"}"#;
        let none = r#""t": {"command": ["/bin/t"], "requiredVramMiB": ["/bin/p"]}"#;
        assert_eq!(asked(own), ["a", "c"]);
        assert_eq!(asked(none), ["a", "b", "c"]);
    }

    #[test]
    fn a_wrong_declaration_is_refused() {
        let good = r#""t": {"command": ["/bin/t"], "requiredVramMiB": 1, "provider": null}"#;
        let provider = r#""p": {"release": ["/bin/p"]}"#;
        assert!(declare(good, provider).is_ok());
        for (tasks, providers) in [
            (&format!("{good}, {good}") as &str, provider),
            (good, &format!("{provider}, {provider}")),
            (good, r#""p": {"release": []}"#),
            (good, r#""p": {"release": ["/bin/p"], "unload": true}"#),
            (r#""t": {"requiredVramMiB": 1}"#, ""),
            (r#""t": {"command": ["/bin/t"]}"#, ""),
            (r#""t": {"command": [], "requiredVramMiB": 1}"#, ""),
            (r#""t": {"command": "/bin/t", "requiredVramMiB": 1}"#, ""),
            (r#""t": {"command": ["t"], "requiredVramMiB": 1}"#, ""),
            (
                r#""t": {"command": ["/t", "\u0000"], "requiredVramMiB": 1}"#,
                "",
            ),
            (r#""t": {"command": ["/bin/t"], "requiredVramMiB": -1}"#, ""),
            (
                r#""t": {"command": ["/bin/t"], "requiredVramMiB": 1.5}"#,
                "",
            ),
            (
                r#""t": {"command": ["/bin/t"], "requiredVramMiB": "1"}"#,
                "",
            ),
            (r#""t": {"command": ["/bin/t"], "requiredVramMiB": []}"#, ""),
            (
                r#""t": {"command": ["/t"], "requiredVramMiB": 1, "x": 1}"#,
                "",
            ),
            (
                r#""t": {"command": ["/t"], "requiredVramMiB": 1, "provider": "q"}"#,
                provider,
            ),
            (r#""": {"command": ["/bin/t"], "requiredVramMiB": 1}"#, ""),
            (
                r#""a b": {"command": ["/bin/t"], "requiredVramMiB": 1}"#,
                "",
            ),
            (
                r#""a\n": {"command": ["/bin/t"], "requiredVramMiB": 1}"#,
                "",
            ),
        ] {
            assert!(declare(tasks, providers).is_err(), "{tasks} / {providers}");
        }
        for text in [
            "",
            r#"{"device": "/sys/gpu", "tasks": {}}"#,
            r#"{"device": "card1", "tasks": {}, "providers": {}}"#,
            r#"{"device": "/sys/gpu", "tasks": {}, "providers": {}, "devices": 2}"#,
        ] {
            assert!(Registry::parse(text).is_err(), "{text}");
        }
    }

    #[test]
    fn every_declared_program_must_be_executable() {
        // The test binary itself is an executable file; its directory and this source are not.
        let this = std::env::current_exe().unwrap();
        let good = this.to_str().unwrap();
        let source = concat!(env!("CARGO_MANIFEST_DIR"), "/Cargo.toml");
        let directory = env!("CARGO_MANIFEST_DIR");
        let check = |command: &str, probe: &str, release: &str| {
            declare(
                &format!(r#""t": {{"command": ["{command}"], "requiredVramMiB": ["{probe}"]}}"#),
                &format!(r#""p": {{"release": ["{release}"]}}"#),
            )
            .unwrap()
            .check_programs()
        };
        assert_eq!(check(good, good, good), Ok(()));
        for bad in ["/does/not/exist", source, directory] {
            assert!(check(bad, good, good).is_err(), "{bad}");
            assert!(check(good, bad, good).is_err(), "{bad}");
            assert!(check(good, good, bad).is_err(), "{bad}");
        }
    }
}
