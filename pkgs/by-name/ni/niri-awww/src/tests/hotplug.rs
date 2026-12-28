use std::collections::BTreeMap;
use std::fs;
use std::io::{BufRead, BufReader, Read, Write};
use std::num::NonZeroI32;
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::Path;
use std::process::{Child, Command, Stdio};
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::{mpsc, Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

use awww_ipc::ipc::{Answer, BgImg, BgInfo, IpcSocket, PixelFormat, RequestRecv, Scale};
use niri_ipc::{Event, Reply, Request, Response, Workspace};
use serde_json::{json, Value};
use tempfile::TempDir;

fn wait_until(mut condition: impl FnMut() -> bool) {
    let deadline = Instant::now() + Duration::from_secs(8);
    while !condition() {
        assert!(
            Instant::now() < deadline,
            "Timed out waiting for fixture state"
        );
        thread::sleep(Duration::from_millis(10));
    }
}

fn output(name: &str, mode: Option<usize>) -> Value {
    json!({
        "name": name, "make": "Dell", "model": "U2723QE", "serial": "123",
        "physical_size": null, "modes": [], "is_custom_mode": false,
        "vrr_supported": false, "vrr_enabled": false,
        "current_mode": mode, "logical": {
            "x": 0, "y": 0, "width": 1920, "height": 1080,
            "scale": 1.0, "transform": "Normal"
        }
    })
}

fn workspaces(names: &[&str]) -> Vec<Workspace> {
    names
        .iter()
        .enumerate()
        .map(|(index, name)| Workspace {
            id: index as u64 + 1,
            idx: 1,
            name: None,
            output: Some((*name).into()),
            is_urgent: false,
            is_active: true,
            is_focused: index == 0,
            active_window_id: None,
        })
        .collect()
}

fn read_calls(path: impl AsRef<Path>) -> Vec<Vec<String>> {
    let bytes = fs::read(path).unwrap_or_default();
    let arguments: Vec<_> = bytes
        .split(|byte| *byte == 0)
        .filter(|argument| !argument.is_empty())
        .map(|argument| String::from_utf8(argument.to_vec()).unwrap())
        .collect();
    arguments
        .as_chunks::<7>()
        .0
        .iter()
        .map(|arguments| arguments.to_vec())
        .collect()
}

fn background_info(root: &Path) -> Box<[BgInfo]> {
    let calls = read_calls(root.join("applied"));
    fs::read_to_string(root.join("ready"))
        .unwrap()
        .lines()
        .map(|name| {
            let img = calls
                .iter()
                .rev()
                .find(|call| call[4] == name)
                .map(|call| {
                    BgImg::Img(fs::canonicalize(&call[6]).unwrap().to_str().unwrap().into())
                })
                .unwrap_or(BgImg::Color([0, 0, 0, 255]));
            BgInfo {
                name: name.into(),
                dim: (1920, 1080),
                scale_factor: Scale::Output(NonZeroI32::new(1).unwrap()),
                img,
                pixel_format: PixelFormat::Argb,
            }
        })
        .collect()
}

struct Fixture {
    directory: TempDir,
    outputs: Arc<Mutex<Value>>,
    queries: Arc<AtomicUsize>,
    background_queries: Arc<AtomicUsize>,
    stop: Arc<AtomicBool>,
    server: Option<thread::JoinHandle<()>>,
    background_server: Option<thread::JoinHandle<()>>,
    events: Option<UnixStream>,
    child: Child,
}

impl Fixture {
    fn new() -> Self {
        let directory = tempfile::tempdir().unwrap();
        let socket = directory.path().join("niri.sock");
        let listener = UnixListener::bind(&socket).unwrap();
        listener.set_nonblocking(true).unwrap();
        let outputs = Arc::new(Mutex::new(json!({"eDP-1": output("eDP-1", Some(0))})));
        let queries = Arc::new(AtomicUsize::new(0));
        let stop = Arc::new(AtomicBool::new(false));
        let (send_events, receive_events) = mpsc::channel();
        let (server_outputs, server_queries, server_stop) =
            (outputs.clone(), queries.clone(), stop.clone());
        let server = thread::spawn(move || {
            while !server_stop.load(Ordering::SeqCst) {
                let (stream, _) = match listener.accept() {
                    Ok(connection) => connection,
                    Err(error) if error.kind() == std::io::ErrorKind::WouldBlock => {
                        thread::sleep(Duration::from_millis(2));
                        continue;
                    }
                    Err(error) => panic!("Cannot accept fake Niri client: {error}"),
                };
                stream
                    .set_read_timeout(Some(Duration::from_secs(2)))
                    .unwrap();
                let mut stream = BufReader::new(stream);
                let mut request = String::new();
                stream.read_line(&mut request).unwrap();
                match serde_json::from_str::<Request>(&request).unwrap() {
                    Request::EventStream => {
                        let reply: Reply = Ok(Response::Handled);
                        serde_json::to_writer(stream.get_mut(), &reply).unwrap();
                        stream.get_mut().write_all(b"\n").unwrap();
                        send_events.send(stream.into_inner()).unwrap();
                    }
                    Request::Outputs => {
                        let outputs =
                            serde_json::from_value(server_outputs.lock().unwrap().clone()).unwrap();
                        let reply: Reply = Ok(Response::Outputs(outputs));
                        serde_json::to_writer(stream.get_mut(), &reply).unwrap();
                        stream.get_mut().write_all(b"\n").unwrap();
                        server_queries.fetch_add(1, Ordering::SeqCst);
                    }
                    other => panic!("Unexpected IPC request: {other:?}"),
                }
            }
        });
        let backend = directory.path().join("awww");
        let background_listener =
            UnixListener::bind(directory.path().join("wayland-test-awww-daemon.sock")).unwrap();
        background_listener.set_nonblocking(true).unwrap();
        let background_root = directory.path().to_path_buf();
        let background_stop = stop.clone();
        let background_queries = Arc::new(AtomicUsize::new(0));
        let query_count = background_queries.clone();
        let background_server = thread::spawn(move || {
            while !background_stop.load(Ordering::SeqCst) {
                let (stream, _) = match background_listener.accept() {
                    Ok(connection) => connection,
                    Err(error) if error.kind() == std::io::ErrorKind::WouldBlock => {
                        thread::sleep(Duration::from_millis(2));
                        continue;
                    }
                    Err(error) => panic!("Cannot accept fake awww client: {error}"),
                };
                stream
                    .set_read_timeout(Some(Duration::from_secs(2)))
                    .unwrap();
                let socket = IpcSocket::new(stream.into());
                let request = RequestRecv::receive(socket.recv().unwrap());
                let answer = match request {
                    RequestRecv::Query => Answer::Info(background_info(&background_root)),
                    _ => panic!("Unexpected awww IPC request"),
                };
                answer.send(&socket).unwrap();
                query_count.fetch_add(1, Ordering::SeqCst);
            }
        });
        let shell = std::env::var("SHELL").unwrap_or_else(|_| "/bin/sh".into());
        let root = directory.path().to_str().unwrap().replace('\'', "'\\''");
        fs::write(
            &backend,
            format!(
                r#"#!{shell}
root='{root}'
case "$1" in
  img)
    if [ -e "$root/fail" ]; then printf 'not ready\n' >&2; exit 1; fi
    found=false
    while IFS= read -r name; do
      if [ "$name" = "$5" ]; then found=true; fi
    done < "$root/ready"
    if [ "$found" = false ]; then printf 'invalid output\n' >&2; exit 1; fi
    printf '%s\000' "$@" >> "$root/calls"
    if [ ! -e "$root/ignore" ]; then printf '%s\000' "$@" >> "$root/applied"; fi
    ;;
  *) exit 2 ;;
esac
"#
            ),
        )
        .unwrap();
        fs::set_permissions(&backend, fs::Permissions::from_mode(0o755)).unwrap();
        fs::write(directory.path().join("ready"), "eDP-1\n").unwrap();
        fs::write(directory.path().join("default.png"), "fixture").unwrap();
        fs::write(
            directory.path().join("wallpaper 'quoted'\timage.png"),
            "fixture",
        )
        .unwrap();
        std::os::unix::fs::symlink("default.png", directory.path().join("default-link.png"))
            .unwrap();
        let config = directory.path().join("config.json");
        fs::write(
            &config,
            serde_json::to_vec(&json!({
                "default": directory.path().join("default-link.png"),
                "DP-1": directory.path().join("wallpaper 'quoted'\timage.png")
            }))
            .unwrap(),
        )
        .unwrap();
        let child = Command::new(env!("CARGO_BIN_EXE_niri-awww"))
            .arg("--config")
            .arg(config)
            .arg("--awww")
            .arg(backend)
            .env("NIRI_SOCKET", socket)
            .env("XDG_RUNTIME_DIR", directory.path())
            .env("WAYLAND_DISPLAY", "wayland-test")
            .stdout(Stdio::null())
            .stderr(Stdio::piped())
            .spawn()
            .unwrap();
        let events = receive_events.recv_timeout(Duration::from_secs(5)).unwrap();
        Self {
            directory,
            outputs,
            queries,
            background_queries,
            stop,
            server: Some(server),
            background_server: Some(background_server),
            events: Some(events),
            child,
        }
    }

    fn event(&mut self, names: &[&str]) {
        let event = Event::WorkspacesChanged {
            workspaces: workspaces(names),
        };
        let stream = self.events.as_mut().unwrap();
        serde_json::to_writer(&mut *stream, &event).unwrap();
        stream.write_all(b"\n").unwrap();
    }

    fn calls(&self) -> Vec<Vec<String>> {
        read_calls(self.directory.path().join("calls"))
    }

    fn initialized(&self) {
        wait_until(|| self.background_queries.load(Ordering::SeqCst) > 0);
        assert_eq!(self.images().get("eDP-1"), Some(&1));
    }

    fn images(&self) -> BTreeMap<String, usize> {
        let mut images = BTreeMap::new();
        for call in self.calls() {
            assert_eq!(
                call[0..4],
                ["img", "--transition-type", "none", "--outputs"]
            );
            assert_eq!(call[5], "--");
            assert_eq!(
                Path::new(&call[6]),
                self.directory.path().join(if call[4] == "DP-1" {
                    "wallpaper 'quoted'\timage.png"
                } else {
                    "default-link.png"
                })
            );
            *images.entry(call[4].clone()).or_default() += 1;
        }
        images
    }

    fn failure(&mut self) -> String {
        wait_until(|| self.child.try_wait().unwrap().is_some());
        assert!(!self.child.wait().unwrap().success());
        let mut error = String::new();
        self.child
            .stderr
            .take()
            .unwrap()
            .read_to_string(&mut error)
            .unwrap();
        error
    }
}

impl Drop for Fixture {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
        self.stop.store(true, Ordering::SeqCst);
        self.server.take().unwrap().join().unwrap();
        self.background_server.take().unwrap().join().unwrap();
    }
}

#[test]
fn watches_hotplug_and_reapplies_after_reconnect() {
    let mut fixture = Fixture::new();
    fixture.initialized();

    fixture.outputs.lock().unwrap()["DP-1"] = output("DP-1", Some(0));
    fs::write(fixture.directory.path().join("ready"), "eDP-1\nDP-1\n").unwrap();
    fixture.event(&["eDP-1", "DP-1"]);
    wait_until(|| fixture.images().get("DP-1") == Some(&1));
    assert_eq!(fixture.images()["eDP-1"], 1);

    // Workspace changes on the same monitors must not repeatedly set images.
    let queries = fixture.queries.load(Ordering::SeqCst);
    fixture.event(&["eDP-1", "DP-1"]);
    wait_until(|| fixture.queries.load(Ordering::SeqCst) > queries);
    assert_eq!(fixture.calls().len(), 2);

    // Disabling and re-enabling a connector with identical properties reapplies.
    fixture.outputs.lock().unwrap()["DP-1"] = output("DP-1", None);
    let queries = fixture.queries.load(Ordering::SeqCst);
    fixture.event(&["eDP-1"]);
    wait_until(|| fixture.queries.load(Ordering::SeqCst) > queries);
    fixture.outputs.lock().unwrap()["DP-1"] = output("DP-1", Some(0));
    fixture.event(&["eDP-1", "DP-1"]);
    wait_until(|| fixture.images().get("DP-1") == Some(&2));

    fixture.events.take();
    assert!(fixture.failure().contains("Cannot read Niri event stream"));
}

#[test]
fn reports_failed_image_application() {
    let mut fixture = Fixture::new();
    fixture.initialized();
    fs::write(fixture.directory.path().join("fail"), "").unwrap();
    fixture.outputs.lock().unwrap()["eDP-1"]["logical"]["scale"] = json!(2.0);
    fixture.event(&["eDP-1"]);
    assert!(fixture.failure().contains("not ready"));
}

#[test]
fn rejects_successful_command_without_confirmed_wallpaper() {
    let mut fixture = Fixture::new();
    fixture.initialized();
    fs::write(fixture.directory.path().join("ignore"), "").unwrap();
    fs::write(fixture.directory.path().join("ready"), "eDP-1\nDP-1\n").unwrap();
    fixture.outputs.lock().unwrap()["DP-1"] = output("DP-1", Some(0));
    fixture.event(&["eDP-1", "DP-1"]);
    assert!(fixture.failure().contains("awww did not confirm image"));
}
