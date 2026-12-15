//! Delegate standalone Home Manager commands to its native CLI.

use std::os::unix::process::CommandExt;
use std::process::Command;

use anyhow::{ensure, Result};

use crate::config::ResolvedInvocation;

/// Replace this process with native Home Manager for a local target.
///
/// # Errors
///
/// Returns an error for remote targets or if Home Manager cannot be launched.
pub fn run(resolved: ResolvedInvocation) -> Result<()> {
    ensure!(
        resolved.host.target_host.is_none(),
        "remote Home Manager deployment is not implemented"
    );
    Err(anyhow::Error::new(
        Command::new("home-manager")
            .args(resolved.invocation.command_line())
            .exec(),
    )
    .context("cannot execute home-manager"))
}
