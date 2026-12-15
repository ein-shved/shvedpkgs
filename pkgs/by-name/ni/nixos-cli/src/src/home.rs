//! Build and deploy a selected standalone Home Manager generation.

use std::ffi::{OsStr, OsString};
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

use anyhow::{ensure, Context, Result};

use crate::{
    cli::{self, HomeOperation},
    config::{installable, source_and_key, Kind, ResolvedInvocation},
};

/// Built Home Manager generation containing its native activation script.
struct Bundle {
    path: PathBuf,
}

impl Bundle {
    fn build(key: &str, source: &OsStr) -> Result<Self> {
        let (source, selected) = source_and_key(source, key);
        ensure!(!selected.is_empty(), "the home configuration key is empty");
        let attribute = format!(
            "homeConfigurations.{}.activationPackage",
            serde_json::to_string(&selected)?
        );
        let output = Command::new("nix")
            .args([
                "build",
                "--no-link",
                "--print-out-paths",
                "--recreate-lock-file",
                "--no-write-lock-file",
            ])
            .arg(installable(&source, &attribute))
            .stderr(Stdio::inherit())
            .output()
            .context("cannot execute nix build")?;
        ensure!(
            output.status.success(),
            "HM build failed with {}",
            output.status
        );
        let output = String::from_utf8(output.stdout).context("invalid nix build output")?;
        let mut paths = output.lines();
        let path = paths
            .next()
            .context("nix build returned no home generation")?;
        ensure!(paths.next().is_none(), "expected one home generation");
        Ok(Self {
            path: PathBuf::from(path),
        })
    }

    fn exec(&self) -> Result<()> {
        Err(
            anyhow::Error::new(Command::new(self.path.join("activate")).exec())
                .context("cannot execute HM activation"),
        )
    }
}

fn default_source(home_directory: Option<&str>) -> Result<OsString> {
    if let Some(home) = home_directory {
        return Ok(Path::new(home)
            .join(".config/home-manager")
            .into_os_string());
    }
    let config = std::env::var_os("XDG_CONFIG_HOME")
        .filter(|value| !value.is_empty())
        .map(PathBuf::from)
        .or_else(|| std::env::var_os("HOME").map(|home| PathBuf::from(home).join(".config")))
        .context("HOME or XDG_CONFIG_HOME is needed for the HM source")?;
    Ok(config.join("home-manager").into_os_string())
}

/// Build a selected home and optionally exec its native activation script.
///
/// # Errors
///
/// Returns an error for remote targets, source or build failures, or if the
/// native activator cannot replace this process.
pub fn run(resolved: ResolvedInvocation) -> Result<()> {
    let ResolvedInvocation {
        name,
        host,
        invocation,
    } = resolved;
    let args = cli::parse_home(&invocation).unwrap_or_else(|error| error.exit());
    ensure!(
        host.target_host.is_none(),
        "remote Home Manager deployment is not implemented"
    );
    let Kind::Home { home_directory } = &host.kind else {
        anyhow::bail!("expected a Home Manager target");
    };
    let source = match args.flake {
        Some(source) => source,
        None => default_source(home_directory.as_deref())?,
    };
    let bundle = Bundle::build(&name, &source)?;
    if args.operation == HomeOperation::Build {
        println!("{}", bundle.path.display());
        return Ok(());
    }
    bundle.exec()
}
