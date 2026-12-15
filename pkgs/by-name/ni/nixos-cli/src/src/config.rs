//! Load a JSON host catalog from [`CATALOG_ENV`] and add the local OS hostname.
//!
//! The root object maps host names to settings. An omitted `target_host` means
//! local execution; omitted `user` uses the SSH default for NixOS targets.
//! Sudo and password prompting default on.
//!
//! Missing hostname entries use os-release: ID=nixos selects NixOS,
//! otherwise the default is HM, including when identification is unavailable.
//! Existing entries keep their backend; omitted kinds default to NixOS.

use std::collections::BTreeMap;
use std::ffi::{OsStr, OsString};
use std::fs::{self, File};
use std::io::{self, BufReader};
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};

use serde::Deserialize;

use crate::cli::{Invocation, Target};

/// Environment variable containing the path to the JSON host catalog.
pub const CATALOG_ENV: &str = "NIXOS_CLI_CONFIG";

/// Deployment backend and its specific configuration.
#[derive(Clone, Debug, Default, Deserialize, PartialEq, Eq)]
#[serde(remote = "Self", rename_all = "lowercase", deny_unknown_fields)]
pub enum Kind {
    /// Existing nixos-rebuild backend, including legacy catalog entries.
    #[default]
    Nixos,
    /// Standalone Home Manager backend.
    Home {
        /// Home base for the default HM source, overriding XDG_CONFIG_HOME.
        home_directory: Option<String>,
    },
}

impl<'de> Deserialize<'de> for Kind {
    fn deserialize<D: serde::Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        let value = match serde_json::Value::deserialize(deserializer)? {
            serde_json::Value::String(name) => serde_json::Value::String(name.to_ascii_lowercase()),
            serde_json::Value::Object(fields) if fields.len() == 1 => serde_json::Value::Object(
                fields
                    .into_iter()
                    .map(|(name, value)| (name.to_ascii_lowercase(), value))
                    .collect(),
            ),
            value => value,
        };
        Self::deserialize(value).map_err(serde::de::Error::custom)
    }
}

/// Shared target connection, account and preparation settings.
#[derive(Clone, Debug, Deserialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct HostConfig {
    /// Backend and its configuration; omission selects NixOS.
    #[serde(default)]
    pub kind: Kind,
    /// Remote address, or local execution when absent.
    #[serde(default, deserialize_with = "present")]
    pub target_host: Option<String>,
    /// Optional SSH user for NixOS.
    pub user: Option<String>,
    /// Whether updating the target requires sudo; defaults to true.
    #[serde(default = "enabled")]
    pub use_sudo: bool,
    /// Whether sudo needs a password prompt; defaults to true.
    #[serde(default = "enabled")]
    pub ask_sudo_password: bool,
}

impl Default for HostConfig {
    fn default() -> Self {
        Self {
            kind: Kind::default(),
            target_host: None,
            user: None,
            use_sudo: enabled(),
            ask_sudo_password: enabled(),
        }
    }
}

fn present<'de, D: serde::Deserializer<'de>, T: Deserialize<'de>>(
    deserializer: D,
) -> Result<Option<T>, D::Error> {
    T::deserialize(deserializer).map(Some)
}

fn enabled() -> bool {
    true
}

/// Local settings and host settings keyed by the names accepted by the CLI.
#[derive(Debug, Default, Deserialize)]
#[serde(transparent)]
pub struct Catalog {
    hosts: BTreeMap<String, HostConfig>,
    #[serde(skip)]
    local_name: Option<String>,
}

/// Parsed invocation with its selected catalog name and host settings.
#[derive(Debug)]
pub struct ResolvedInvocation {
    /// Exact selected catalog key, or the cached local hostname.
    pub name: String,
    /// Selected target settings.
    pub host: HostConfig,
    /// Original generic arguments, without backend-specific interpretation.
    pub invocation: Invocation,
}

/// A failure to load a catalog or resolve a named target.
#[derive(Debug, thiserror::Error)]
pub enum Error {
    /// The operating system's hostname could not be obtained as a CLI name.
    #[error("cannot get local hostname")]
    Hostname(#[source] io::Error),
    /// The catalog file could not be opened.
    #[error("cannot open catalog {}", .path.display())]
    Read {
        /// Path to the requested catalog.
        path: PathBuf,
        /// Underlying filesystem error.
        source: io::Error,
    },
    /// The file could not be read as a JSON host catalog.
    #[error("cannot load catalog {}", .path.display())]
    Decode {
        /// Path to the requested catalog.
        path: PathBuf,
        /// Underlying JSON, schema or read error.
        source: serde_json::Error,
    },
    /// A requested target is absent from the catalog.
    #[error("unknown catalog host {0:?}")]
    UnknownHost(String),
}

impl Catalog {
    /// Read the catalog at [`CATALOG_ENV`], or use an empty catalog if unset,
    /// then add the local hostname if absent. Paths retain their OS representation.
    ///
    /// # Errors
    ///
    /// Returns an error if the configured file cannot be opened or decoded,
    /// or the local hostname cannot be read.
    pub fn from_env() -> Result<Self, Error> {
        match std::env::var_os(CATALOG_ENV) {
            Some(path) => Self::from_path(path),
            None => Self::default()
                .with_local_hostname(hostname, || local_kind(|path| fs::read_to_string(path))),
        }
    }

    /// Read a JSON object mapping host names to their settings,
    /// then add the local hostname if absent. The file is never modified.
    ///
    /// # Errors
    ///
    /// Returns an error if the file cannot be opened or decoded, including
    /// unknown setting fields, or if the local hostname cannot be obtained.
    pub fn from_path(path: impl AsRef<Path>) -> Result<Self, Error> {
        let path = path.as_ref();
        let file = File::open(path).map_err(|source| Error::Read {
            path: path.to_owned(),
            source,
        })?;
        let catalog: Self =
            serde_json::from_reader(BufReader::new(file)).map_err(|source| Error::Decode {
                path: path.to_owned(),
                source,
            })?;
        catalog.with_local_hostname(hostname, || local_kind(|path| fs::read_to_string(path)))
    }

    pub(crate) fn with_local_hostname(
        mut self,
        provider: impl FnOnce() -> io::Result<String>,
        kind: impl FnOnce() -> Kind,
    ) -> Result<Self, Error> {
        let name = provider().map_err(Error::Hostname)?;
        if name.is_empty() {
            return Err(Error::Hostname(io::Error::new(
                io::ErrorKind::InvalidData,
                "local hostname is empty",
            )));
        }
        self.hosts
            .entry(name.clone())
            .or_insert_with(|| HostConfig {
                kind: kind(),
                ..HostConfig::default()
            });
        self.local_name = Some(name);
        Ok(self)
    }

    /// Return catalog names for CLI parsing and help.
    pub fn names(&self) -> impl Iterator<Item = &str> {
        self.hosts.keys().map(String::as_str)
    }

    /// Resolve generic arguments into a named target and its invocation.
    ///
    /// # Errors
    ///
    /// Returns an error when the selected catalog name is unknown or the
    /// local hostname has not been initialized.
    pub fn resolve_invocation(&self, invocation: Invocation) -> Result<ResolvedInvocation, Error> {
        let name = match &invocation.target {
            Target::Local => self.local_name()?,
            Target::Host(name) => name.as_str(),
        };
        let host = self.resolve_named(name)?.clone();
        Ok(ResolvedInvocation {
            name: name.to_owned(),
            host,
            invocation,
        })
    }

    /// Resolve a catalog name or the configured local target.
    ///
    /// The current OS hostname selects the default target from the same map.
    /// Existing entries retain their settings.
    ///
    /// # Errors
    ///
    /// Returns [`Error::UnknownHost`] when the selected name is absent, or
    /// [`Error::Hostname`] when the local hostname has not been initialized.
    pub fn resolve(&self, name: Option<&str>) -> Result<&HostConfig, Error> {
        let name = match name {
            Some(name) => name,
            None => self.local_name()?,
        };
        self.resolve_named(name)
    }

    /// Resolve an explicit catalog name without applying a local default.
    ///
    /// # Errors
    ///
    /// Returns [`Error::UnknownHost`] when the selected name is absent.
    pub fn resolve_named(&self, name: &str) -> Result<&HostConfig, Error> {
        self.hosts
            .get(name)
            .ok_or_else(|| Error::UnknownHost(name.to_owned()))
    }

    fn local_name(&self) -> Result<&str, Error> {
        self.local_name.as_deref().ok_or_else(|| {
            Error::Hostname(io::Error::new(
                io::ErrorKind::NotFound,
                "catalog hostname is not initialized",
            ))
        })
    }
}

pub(crate) fn source_and_key(source: &OsStr, key: &str) -> (OsString, String) {
    let bytes = source.as_bytes();
    match bytes.iter().position(|byte| *byte == b'#') {
        Some(index) => (
            OsStr::from_bytes(&bytes[..index]).to_owned(),
            String::from_utf8_lossy(&bytes[index + 1..]).into_owned(),
        ),
        None => (source.to_owned(), key.to_owned()),
    }
}

pub(crate) fn installable(source: &OsStr, suffix: &str) -> OsString {
    let mut result = source.to_owned();
    result.push("#");
    result.push(suffix);
    result
}

fn local_kind(read: impl Fn(&str) -> io::Result<String>) -> Kind {
    let release = match read("/etc/os-release") {
        Err(error) if error.kind() == io::ErrorKind::NotFound => read("/usr/lib/os-release"),
        result => result,
    };
    let is_nixos = release.ok().is_some_and(|release| {
        release
            .lines()
            .map(str::trim)
            .rfind(|line| line.starts_with("ID="))
            .is_some_and(|line| matches!(line, "ID=nixos" | "ID='nixos'" | "ID=\"nixos\""))
    });
    if is_nixos {
        Kind::Nixos
    } else {
        Kind::Home {
            home_directory: None,
        }
    }
}

pub(crate) fn hostname() -> io::Result<String> {
    let mut buffer = vec![0_u8; 256];
    loop {
        // SAFETY: the buffer is writable for the supplied length. gethostname
        // retains no pointer; its return value is checked before reading bytes.
        let result = unsafe { libc::gethostname(buffer.as_mut_ptr().cast(), buffer.len()) };
        if result == 0 {
            if let Some(end) = buffer.iter().position(|byte| *byte == 0) {
                buffer.truncate(end);
                return String::from_utf8(buffer)
                    .map_err(|error| io::Error::new(io::ErrorKind::InvalidData, error));
            }
        } else {
            let error = io::Error::last_os_error();
            if error.raw_os_error() != Some(libc::ENAMETOOLONG) {
                return Err(error);
            }
        }
        // Some Unix implementations truncate without a terminator; retry with
        // a larger buffer in that case as well as on ENAMETOOLONG.
        buffer.resize(buffer.len() * 2, 0);
    }
}

#[cfg(test)]
mod tests {
    use clap::error::ErrorKind;

    use super::*;

    #[test]
    fn local_kind_reads_only_the_last_os_release_id() {
        for (release, expected_nixos) in [
            ("ID=nixos\n", true),
            ("ID='nixos'\n", true),
            ("ID=\"nixos\"\n", true),
            ("# ID=nixos\nID_LIKE=nixos\n", false),
            ("PRETTY_NAME=\"NixOS\"\nID=debian\n", false),
            ("ID=nixos\nID=debian\n", false),
            ("ID=debian\n ID=\"nixos\" \n", true),
            ("ID=\"nixos'\n", false),
            ("", false),
        ] {
            let kind = local_kind(|path| {
                assert_eq!(path, "/etc/os-release");
                Ok(release.to_owned())
            });
            assert_eq!(matches!(kind, Kind::Nixos), expected_nixos);
        }
    }

    #[test]
    fn os_release_fallback_is_only_for_a_missing_primary_file() {
        assert_eq!(
            local_kind(|path| match path {
                "/etc/os-release" => Err(io::Error::from(io::ErrorKind::NotFound)),
                "/usr/lib/os-release" => Ok("ID=nixos\n".into()),
                _ => panic!("unexpected os-release path"),
            }),
            Kind::Nixos
        );
        for error in [
            io::ErrorKind::NotFound,
            io::ErrorKind::PermissionDenied,
            io::ErrorKind::InvalidData,
        ] {
            let kind = local_kind(|path| {
                if error != io::ErrorKind::NotFound {
                    assert_eq!(path, "/etc/os-release");
                }
                Err(io::Error::from(error))
            });
            assert_eq!(
                kind,
                Kind::Home {
                    home_directory: None,
                }
            );
        }
    }

    #[test]
    fn kind_accepts_every_ascii_case_and_keeps_default_and_validation() {
        for name in ["home", "HOME", "Home", "hOmE"] {
            let host: HostConfig = serde_json::from_value(serde_json::json!({
                "kind": {name: {"home_directory": "/home/operator"}},
                "target_host": "server", "user": "operator",
            }))
            .unwrap();
            assert_eq!(
                host.kind,
                Kind::Home {
                    home_directory: Some("/home/operator".into()),
                }
            );
        }
        for name in ["nixos", "NIXOS", "NixOS", "nIxOs"] {
            let host: HostConfig = serde_json::from_value(serde_json::json!({
                "kind": name, "target_host": "server",
            }))
            .unwrap();
            assert_eq!(host.kind, Kind::Nixos);
        }
        let host: HostConfig = serde_json::from_str(r#"{"target_host":"server"}"#).unwrap();
        assert_eq!(host.kind, Kind::Nixos);
        assert_eq!(
            HostConfig::default(),
            serde_json::from_str::<HostConfig>("{}").unwrap()
        );
        assert!(host.use_sudo && host.ask_sudo_password);
        for value in [
            serde_json::json!("other"),
            serde_json::json!({"other": {}}),
            serde_json::json!(1),
            serde_json::Value::Null,
        ] {
            assert!(serde_json::from_value::<HostConfig>(serde_json::json!({
                "kind": value, "target_host": "server",
            }))
            .is_err());
        }
        assert!(
            serde_json::from_str::<HostConfig>(r#"{"Kind":"home","target_host":"server"}"#)
                .is_err()
        );
    }

    #[test]
    fn resolver_selects_backend_and_preserves_catalog_settings() {
        let catalog = serde_json::from_value::<Catalog>(serde_json::json!({
            "remote": {"target_host": "nixos.example"},
            "home": {
                "kind": {"hOmE": {"home_directory": "/home/operator"}},
                "target_host": "home.example", "user": "operator", "use_sudo": false,
            },
            "local": {
                "kind": {"home": {}},
                "use_sudo": false, "ask_sudo_password": false,
            },
        }))
        .unwrap()
        .with_local_hostname(|| Ok("local".into()), || Kind::Nixos)
        .unwrap();
        let parse =
            |args: &[&str]| crate::cli::parse(args.iter().copied(), catalog.names()).unwrap();
        let invocation = parse(&["nixos", "remote", "switch", "--help"]);
        let resolved = catalog.resolve_invocation(invocation).unwrap();
        assert_eq!(resolved.name, "remote");
        assert_eq!(resolved.host.kind, Kind::Nixos);
        assert_eq!(resolved.host.target_host.as_deref(), Some("nixos.example"));
        assert_eq!(
            resolved.invocation,
            parse(&["nixos", "remote", "switch", "--help"])
        );
        let resolved = catalog
            .resolve_invocation(parse(&["nixos", "home", "build", "--flake", "source"]))
            .unwrap();
        assert_eq!(resolved.name, "home");
        assert_eq!(
            resolved.host.kind,
            Kind::Home {
                home_directory: Some("/home/operator".into()),
            }
        );
        assert_eq!(resolved.host.user.as_deref(), Some("operator"));
        assert!(!resolved.host.use_sudo);
        assert!(resolved.host.ask_sudo_password);
        assert_eq!(resolved.host.target_host.as_deref(), Some("home.example"));
        let resolved = catalog
            .resolve_invocation(parse(&["nixos", "switch"]))
            .unwrap();
        assert_eq!(resolved.name, "local");
        assert_eq!(&resolved.host, catalog.resolve_named("local").unwrap());
        let invocation = parse(&["nixos", "home", "switch", "--help"]);
        let resolved = catalog.resolve_invocation(invocation).unwrap();
        assert!(matches!(resolved.host.kind, Kind::Home { .. }));
        let error = crate::cli::parse_home(&resolved.invocation).unwrap_err();
        assert_eq!(error.kind(), ErrorKind::DisplayHelp);
    }

    #[test]
    fn home_targets_use_the_hostname_entry_for_local_settings() {
        let catalog = serde_json::from_value::<Catalog>(serde_json::json!({
            "remote-alias": {
                "kind": {"home": {"home_directory": "/home/operator"}},
                "target_host": "ssh-address.example", "user": "operator",
            },
            "local-node": {
                "kind": {"home": {}},
            },
        }))
        .unwrap()
        .with_local_hostname(|| Ok("local-node".into()), || Kind::Nixos)
        .unwrap();
        for (args, name, remote) in [
            (vec!["nixos", "build"], "local-node", None),
            (vec!["nixos", "--", "build"], "local-node", None),
            (
                vec!["nixos", "remote-alias", "build"],
                "remote-alias",
                Some("ssh-address.example"),
            ),
        ] {
            let invocation = crate::cli::parse(args, catalog.names()).unwrap();
            let resolved = catalog.resolve_invocation(invocation).unwrap();
            assert_eq!(resolved.name, name);
            assert!(matches!(resolved.host.kind, Kind::Home { .. }));
            assert_eq!(resolved.host.target_host.as_deref(), remote);
        }
        assert_eq!(
            catalog.names().filter(|name| *name == "local-node").count(),
            1
        );
        let invocation =
            crate::cli::parse(["nixos", "local-node", "switch"], catalog.names()).unwrap();
        let resolved = catalog.resolve_invocation(invocation).unwrap();
        assert_eq!(resolved.name, "local-node");
        assert!(matches!(resolved.host.kind, Kind::Home { .. }));
        assert_eq!(resolved.host.target_host, None);
        assert_eq!(resolved.host.user, None);
    }

    #[test]
    fn local_default_is_added_to_empty_and_nonempty_catalogs() {
        for kind in [
            Kind::Nixos,
            Kind::Home {
                home_directory: None,
            },
        ] {
            for json in ["{}", r#"{"remote":{"target_host":"server.example"}}"#] {
                let catalog: Catalog = serde_json::from_str(json).unwrap();
                let catalog = catalog
                    .with_local_hostname(|| Ok("local".into()), || kind.clone())
                    .unwrap();
                assert_eq!(catalog.names().filter(|name| *name == "local").count(), 1);
                assert_eq!(
                    catalog.resolve_named("local").unwrap(),
                    catalog.resolve(None).unwrap()
                );
                assert_eq!(catalog.resolve(None).unwrap().kind, kind);
                assert_eq!(catalog.resolve_named("local").unwrap().target_host, None);
                assert!(catalog.hosts.contains_key("local"));
                if json != "{}" {
                    assert_eq!(
                        catalog
                            .resolve_named("remote")
                            .unwrap()
                            .target_host
                            .as_deref(),
                        Some("server.example")
                    );
                }
            }
        }
    }

    #[test]
    fn existing_hostname_entry_is_reused_without_modification() {
        let catalog: Catalog = serde_json::from_str(
            r#"{"local":{
            "user":"operator",
            "use_sudo":false, "ask_sudo_password":false
        }}"#,
        )
        .unwrap();
        let catalog = catalog
            .with_local_hostname(
                || Ok("local".into()),
                || panic!("existing entries must not infer a backend"),
            )
            .unwrap();
        assert_eq!(catalog.names().collect::<Vec<_>>(), ["local"]);
        assert_eq!(
            catalog.resolve_named("local").unwrap(),
            &HostConfig {
                kind: Kind::Nixos,
                target_host: None,
                user: Some("operator".into()),
                use_sudo: false,
                ask_sudo_password: false,
            }
        );
        assert_eq!(
            catalog.resolve(None).unwrap(),
            catalog.resolve_named("local").unwrap()
        );
        assert_eq!(catalog.local_name.as_deref(), Some("local"));
    }

    #[test]
    fn hostname_provider_failure_fails_initialization() {
        let error = Catalog::default()
            .with_local_hostname(
                || {
                    Err(io::Error::new(
                        io::ErrorKind::PermissionDenied,
                        "hostname unavailable",
                    ))
                },
                || Kind::Nixos,
            )
            .unwrap_err();
        assert!(matches!(error, Error::Hostname(source)
            if source.kind() == io::ErrorKind::PermissionDenied
            && source.to_string() == "hostname unavailable"));
    }

    #[test]
    fn empty_hostname_is_an_initialization_error() {
        assert!(
            matches!(Catalog::default().with_local_hostname(|| Ok(String::new()), || Kind::Nixos),
            Err(Error::Hostname(source)) if source.kind() == io::ErrorKind::InvalidData)
        );
    }
}
