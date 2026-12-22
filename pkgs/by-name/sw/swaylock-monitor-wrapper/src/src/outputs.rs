use std::collections::HashMap;
use std::os::fd::AsRawFd;
use std::time::{Duration, Instant};

use anyhow::{bail, Context, Result};
use wayland_client::backend::ObjectId;
use wayland_client::protocol::{wl_callback, wl_registry};
use wayland_client::{
    delegate_noop, event_created_child, Connection, Dispatch, Proxy, QueueHandle,
};
use wayland_protocols_wlr::output_management::v1::client::{
    zwlr_output_head_v1::{self, ZwlrOutputHeadV1},
    zwlr_output_manager_v1::{self, ZwlrOutputManagerV1},
    zwlr_output_mode_v1::ZwlrOutputModeV1,
};

#[derive(Debug, Default)]
#[cfg_attr(test, derive(serde::Deserialize))]
pub struct Output {
    pub name: String,
    pub description: Option<String>,
    pub make: Option<String>,
    pub model: Option<String>,
    pub serial: Option<String>,
    pub enabled: bool,
}

impl Output {
    pub fn matches(&self, selector: &str) -> bool {
        self.name == selector
            || self.description.as_deref() == Some(selector)
            || match (&self.make, &self.model, &self.serial) {
                (Some(make), Some(model), Some(serial)) => {
                    format!("{make} {model} {serial}") == selector
                }
                _ => false,
            }
    }
}

#[derive(Default)]
struct State {
    manager: Option<ZwlrOutputManagerV1>,
    registry_done: bool,
    done: bool,
    heads: HashMap<ObjectId, Output>,
}

pub fn discover_outputs() -> Result<Vec<Output>> {
    if std::env::var_os("WAYLAND_SOCKET").is_some() {
        bail!("Cannot inspect inherited WAYLAND_SOCKET without consuming it");
    }
    let connection = Connection::connect_to_env().context("Cannot connect to Wayland")?;
    let mut queue = connection.new_event_queue();
    let handle = queue.handle();
    let _registry = connection.display().get_registry(&handle, ());
    let _sync = connection.display().sync(&handle, ());
    let mut state = State::default();
    let deadline = Instant::now() + Duration::from_secs(2);
    loop {
        queue.dispatch_pending(&mut state)?;
        if state.done {
            return Ok(state
                .heads
                .into_values()
                .filter(|head| head.enabled)
                .collect());
        }
        if state.registry_done && state.manager.is_none() {
            bail!("Compositor does not provide wlr-output-management v2");
        }
        let Some(remaining) = deadline.checked_duration_since(Instant::now()) else {
            bail!("Timed out reading Wayland outputs");
        };
        queue.flush()?;
        let Some(read) = queue.prepare_read() else {
            continue;
        };
        let mut descriptor = libc::pollfd {
            fd: read.connection_fd().as_raw_fd(),
            events: libc::POLLIN,
            revents: 0,
        };
        let timeout = i32::try_from(remaining.as_millis())
            .unwrap_or(i32::MAX)
            .max(1);
        // SAFETY: poll receives one initialized descriptor, borrowed from read.
        let status = unsafe { libc::poll(&mut descriptor, 1, timeout) };
        if status < 0 {
            let error = std::io::Error::last_os_error();
            if error.kind() == std::io::ErrorKind::Interrupted {
                continue;
            }
            return Err(error).context("Cannot poll Wayland connection");
        }
        if status == 0 {
            bail!("Timed out reading Wayland outputs");
        }
        read.read()?;
    }
}

impl Dispatch<wl_registry::WlRegistry, ()> for State {
    fn event(
        state: &mut Self,
        registry: &wl_registry::WlRegistry,
        event: wl_registry::Event,
        _: &(),
        _: &Connection,
        handle: &QueueHandle<Self>,
    ) {
        if let wl_registry::Event::Global {
            name,
            interface,
            version,
        } = event
        {
            if interface == "zwlr_output_manager_v1" && version >= 2 && state.manager.is_none() {
                state.manager = Some(registry.bind(name, 2, handle, ()));
            }
        }
    }
}

impl Dispatch<wl_callback::WlCallback, ()> for State {
    fn event(
        state: &mut Self,
        _: &wl_callback::WlCallback,
        _: wl_callback::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        state.registry_done = true;
    }
}

impl Dispatch<ZwlrOutputManagerV1, ()> for State {
    fn event(
        state: &mut Self,
        _: &ZwlrOutputManagerV1,
        event: zwlr_output_manager_v1::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        match event {
            zwlr_output_manager_v1::Event::Head { head } => {
                state.heads.insert(head.id(), Output::default());
            }
            zwlr_output_manager_v1::Event::Done { .. } => state.done = true,
            _ => {}
        }
    }

    event_created_child!(State, ZwlrOutputManagerV1, [
        zwlr_output_manager_v1::EVT_HEAD_OPCODE => (ZwlrOutputHeadV1, ())
    ]);
}

impl Dispatch<ZwlrOutputHeadV1, ()> for State {
    fn event(
        state: &mut Self,
        head: &ZwlrOutputHeadV1,
        event: zwlr_output_head_v1::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let zwlr_output_head_v1::Event::Finished = event {
            state.heads.remove(&head.id());
            return;
        }
        let output = state.heads.entry(head.id()).or_default();
        match event {
            zwlr_output_head_v1::Event::Name { name } => output.name = name,
            zwlr_output_head_v1::Event::Description { description } => {
                output.description = Some(description);
            }
            zwlr_output_head_v1::Event::Make { make } => output.make = Some(make),
            zwlr_output_head_v1::Event::Model { model } => output.model = Some(model),
            zwlr_output_head_v1::Event::SerialNumber { serial_number } => {
                output.serial = Some(serial_number);
            }
            zwlr_output_head_v1::Event::Enabled { enabled } => output.enabled = enabled != 0,
            _ => {}
        }
    }

    event_created_child!(State, ZwlrOutputHeadV1, [
        zwlr_output_head_v1::EVT_MODE_OPCODE => (ZwlrOutputModeV1, ())
    ]);
}

delegate_noop!(State: ignore ZwlrOutputModeV1);
