#![deny(warnings, missing_docs)]

//! Manage local and named NixOS systems and Home Manager environments.

use nixos_cli::{
    cli, completion,
    config::{Catalog, Kind},
    deployment, home,
};

fn main() -> anyhow::Result<()> {
    let catalog = Catalog::from_env()?;
    if completion::from_env(&catalog)? {
        return Ok(());
    }
    let invocation =
        cli::parse(std::env::args_os(), catalog.names()).unwrap_or_else(|error| error.exit());
    let resolved = catalog.resolve_invocation(invocation)?;
    match resolved.host.kind {
        Kind::Home { .. } => home::run(resolved),
        Kind::Nixos => deployment::run(resolved),
    }
}
