use std::collections::BTreeMap;
use std::fs::File;
use std::path::PathBuf;

use anyhow::{Context, Result};
use clap::Parser;

#[derive(Parser)]
#[command(version, about = "Keep awww wallpapers in sync with Niri outputs")]
struct Arguments {
    /// JSON map from connector names, make/model/serial selectors or "default" to images.
    #[arg(long)]
    config: PathBuf,

    /// awww client executable; the packaged default is available through PATH.
    #[arg(long, default_value = "awww")]
    awww: PathBuf,
}

fn run(arguments: Arguments) -> Result<()> {
    let wallpapers: BTreeMap<String, PathBuf> = serde_json::from_reader(
        File::open(&arguments.config).context("Cannot open wallpaper configuration")?,
    )
    .context("Cannot read wallpaper configuration")?;
    let socket = std::env::var_os("NIRI_SOCKET").context("NIRI_SOCKET is not set")?;
    niri_awww::watch(&wallpapers, socket.as_ref(), &arguments.awww)
}

fn main() {
    if let Err(error) = run(Arguments::parse()) {
        eprintln!("niri-awww: {error:#}");
        std::process::exit(1);
    }
}
