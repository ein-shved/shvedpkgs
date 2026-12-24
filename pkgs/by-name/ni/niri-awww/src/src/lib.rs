use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::path::{Path, PathBuf};
use std::process::Command;

use anyhow::{bail, Context, Result};
use awww_ipc::ipc::{Answer, BgImg, BgInfo, IpcSocket, RequestSend};
use niri_ipc::socket::Socket;
use niri_ipc::{Event, LogicalOutput, Mode, Output, Request, Response};

pub type Wallpapers = BTreeMap<String, PathBuf>;

#[derive(Clone, Debug, PartialEq)]
struct Assignment {
    image: PathBuf,
    mode: Option<Mode>,
    logical: Option<LogicalOutput>,
}

fn assignments(
    wallpapers: &Wallpapers,
    outputs: impl IntoIterator<Item = Output>,
) -> BTreeMap<String, Assignment> {
    outputs
        .into_iter()
        .filter(|output| output.current_mode.is_some())
        .filter_map(|output| {
            let description = format!(
                "{} {} {}",
                output.make,
                output.model,
                output.serial.as_deref().unwrap_or("Unknown")
            );
            let image = wallpapers
                .get(&output.name)
                .or_else(|| wallpapers.get(&description))
                .or_else(|| wallpapers.get("default"))?
                .clone();
            let mode = output
                .current_mode
                .and_then(|index| output.modes.get(index))
                .copied();
            Some((
                output.name,
                Assignment {
                    image,
                    mode,
                    logical: output.logical,
                },
            ))
        })
        .collect()
}

fn outputs(socket: &Path) -> Result<HashMap<String, Output>> {
    let mut socket = Socket::connect_to(socket).context("Cannot connect to Niri IPC")?;
    match socket
        .send(Request::Outputs)
        .context("Cannot query Niri outputs")?
    {
        Ok(Response::Outputs(outputs)) => Ok(outputs),
        Ok(response) => bail!("Unexpected reply to Outputs: {response:?}"),
        Err(error) => bail!("Niri rejected Outputs: {error}"),
    }
}

fn set_image(backend: &Path, name: &str, image: &Path) -> Result<()> {
    let output = Command::new(backend)
        .args(["img", "--transition-type", "none", "--outputs", name, "--"])
        .arg(image)
        .output()
        .context("Cannot run awww")?;
    if !output.status.success() {
        bail!(
            "awww img for {name} failed ({}): {}",
            output.status,
            String::from_utf8_lossy(&output.stderr).trim()
        );
    }
    Ok(())
}

fn awww_state() -> Result<Box<[BgInfo]>> {
    let socket = IpcSocket::client("").context("Cannot connect to awww")?;
    RequestSend::Query
        .send(&socket)
        .context("Cannot query awww")?;
    match Answer::receive(socket.recv().context("Cannot receive awww state")?) {
        Answer::Info(outputs) => Ok(outputs),
        _ => bail!("Unexpected reply to awww Query"),
    }
}

#[derive(Default)]
struct State {
    applied: BTreeMap<String, Assignment>,
}

impl State {
    fn event(&mut self, event: &Event) -> bool {
        if let Event::WorkspacesChanged { workspaces } = event {
            let active: BTreeSet<_> = workspaces
                .iter()
                .filter_map(|workspace| workspace.output.as_deref())
                .collect();
            // Remember a disconnect even if the snapshot already sees the
            // connector reconnected with identical properties.
            self.applied
                .retain(|name, _| active.contains(name.as_str()));
            return true;
        }
        matches!(event, Event::ConfigLoaded { failed: false })
    }

    fn reconcile(&mut self, desired: BTreeMap<String, Assignment>, backend: &Path) -> Result<()> {
        self.applied.retain(|name, _| desired.contains_key(name));
        let changed: Vec<_> = desired
            .into_iter()
            .filter(|(name, assignment)| self.applied.get(name) != Some(assignment))
            .collect();
        if changed.is_empty() {
            return Ok(());
        }
        for (name, assignment) in &changed {
            set_image(backend, name, &assignment.image)?;
        }
        let actual = awww_state()?;
        for (name, assignment) in changed {
            let expected = assignment
                .image
                .canonicalize()
                .with_context(|| format!("Cannot resolve image {}", assignment.image.display()))?;
            let reported = actual
                .iter()
                .find(|output| output.name.as_ref() == name)
                .map(|output| &output.img);
            if !matches!(reported, Some(BgImg::Img(path)) if Path::new(path.as_ref()) == expected) {
                bail!(
                    "awww did not confirm image {} on {name}; reported {reported:?}",
                    expected.display()
                );
            }
            self.applied.insert(name, assignment);
        }
        Ok(())
    }
}

pub fn watch(wallpapers: &Wallpapers, socket: &Path, backend: &Path) -> Result<()> {
    // Subscribe before the first snapshot so that hotplug during startup is
    // queued instead of disappearing between querying outputs and subscribing.
    let mut socket_client = Socket::connect_to(socket).context("Cannot connect to Niri IPC")?;
    match socket_client
        .send(Request::EventStream)
        .context("Cannot subscribe to Niri events")?
    {
        Ok(Response::Handled) => {}
        Ok(response) => bail!("Unexpected reply to EventStream: {response:?}"),
        Err(error) => bail!("Niri rejected EventStream: {error}"),
    }
    let mut read_event = socket_client.read_events();
    let mut state = State::default();
    state.reconcile(
        assignments(wallpapers, outputs(socket)?.into_values()),
        backend,
    )?;

    loop {
        let event = read_event().context("Cannot read Niri event stream")?;
        if state.event(&event) {
            state.reconcile(
                assignments(wallpapers, outputs(socket)?.into_values()),
                backend,
            )?;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn output(name: &str, serial: Option<&str>, active: bool) -> Output {
        serde_json::from_value(json!({
            "name": name, "make": "Dell", "model": "U2723QE", "serial": serial,
            "physical_size": null, "modes": [], "is_custom_mode": false,
            "vrr_supported": false, "vrr_enabled": false,
            "current_mode": active.then_some(0), "logical": null
        }))
        .unwrap()
    }

    #[test]
    fn selector_precedence_disabled_outputs_and_unknown_serial() {
        let wallpapers: Wallpapers = [
            ("default", "/default.png"),
            ("DP-1", "/connector.png"),
            ("Dell U2723QE 123", "/description.png"),
            ("Dell U2723QE Unknown", "/unknown.png"),
        ]
        .into_iter()
        .map(|(key, value)| (key.into(), value.into()))
        .collect();
        let outputs = [
            output("DP-1", Some("123"), true),
            output("DP-2", Some("123"), true),
            output("DP-3", None, true),
            output("DP-4", Some("456"), true),
            output("DP-5", None, false),
        ]
        .into_iter();
        let selected = assignments(&wallpapers, outputs);
        for (name, image) in [
            ("DP-1", "/connector.png"),
            ("DP-2", "/description.png"),
            ("DP-3", "/unknown.png"),
            ("DP-4", "/default.png"),
        ] {
            assert_eq!(selected[name].image, Path::new(image));
        }
        assert!(!selected.contains_key("DP-5"));
        assert!(assignments(&Wallpapers::new(), [output("DP-1", None, true)]).is_empty());
    }

    #[test]
    fn rapid_reconnect_invalidates_previously_applied_image() {
        let mut state = State::default();
        state.applied.insert(
            "DP-1".into(),
            Assignment {
                image: "/wallpaper.png".into(),
                mode: None,
                logical: None,
            },
        );
        assert!(!state.event(&Event::WindowFocusChanged { id: Some(4) }));
        assert_eq!(state.applied.len(), 1);
        assert!(state.event(&Event::WorkspacesChanged {
            workspaces: Vec::new()
        }));
        let workspace = niri_ipc::Workspace {
            id: 1,
            idx: 1,
            name: None,
            output: Some("DP-1".into()),
            is_urgent: false,
            is_active: true,
            is_focused: true,
            active_window_id: None,
        };
        assert!(state.event(&Event::WorkspacesChanged {
            workspaces: vec![workspace]
        }));
        assert!(state.applied.is_empty());
    }
}
