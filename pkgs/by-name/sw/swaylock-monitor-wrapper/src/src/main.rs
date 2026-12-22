use std::collections::BTreeMap;
use std::ffi::OsString;
use std::fs::File;
use std::os::unix::process::CommandExt;
use std::path::PathBuf;
use std::process::Command;

use anyhow::{Context, Result};
use clap::Parser;
use swaylock_monitor_wrapper::{discover_outputs, image_arguments};

#[derive(Parser)]
#[command(version, about = "Resolve monitor images and exec swaylock")]
struct Arguments {
    #[arg(long)]
    images: PathBuf,

    #[arg(last = true)]
    arguments: Vec<OsString>,
}

fn run(arguments: Arguments) -> Result<()> {
    let images: BTreeMap<String, PathBuf> = serde_json::from_reader(
        File::open(&arguments.images).context("Cannot open image mapping")?,
    )
    .context("Cannot read image mapping")?;
    let outputs = if images.keys().any(|name| name != "default") {
        match discover_outputs() {
            Ok(outputs) => outputs,
            Err(error) => {
                eprintln!("swaylock-monitor-wrapper: {error:#}; using default image");
                Vec::new()
            }
        }
    } else {
        Vec::new()
    };
    let error = Command::new("swaylock")
        .args(image_arguments(&images, &outputs))
        .args(arguments.arguments)
        .exec();
    Err(error).context("Cannot exec swaylock from PATH")
}

fn main() {
    if let Err(error) = run(Arguments::parse()) {
        eprintln!("swaylock-monitor-wrapper: {error:#}");
        std::process::exit(1);
    }
}
