use std::fs;
use std::os::fd::AsRawFd;
use std::os::unix::ffi::OsStringExt;
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::{UnixListener, UnixStream};
use std::os::unix::process::{CommandExt, ExitStatusExt};
use std::process::{Command, Stdio};
use std::sync::mpsc;
use std::thread;
use std::time::{Duration, Instant};

use serde_json::json;
use tempfile::TempDir;

fn command(images: serde_json::Value) -> (TempDir, Command) {
    let directory = tempfile::tempdir().unwrap();
    let backend = directory.path().join("swaylock");
    fs::write(
        &backend,
        r#"#!/bin/sh
printf '%s\0' "$@"
printf '%s' "$$" > "$CAPTURE_PID"
if [ -n "$CAPTURE_SOCKET" ]; then
    test -S "/proc/self/fd/$WAYLAND_SOCKET" || exit 91
    printf '%s' "$WAYLAND_SOCKET" > "$CAPTURE_SOCKET"
fi
if [ "$CAPTURE_SIGNAL" = yes ]; then
    kill -TERM "$$"
fi
exit "${CAPTURE_STATUS:-0}"
"#,
    )
    .unwrap();
    fs::set_permissions(&backend, fs::Permissions::from_mode(0o755)).unwrap();
    let mapping = directory.path().join("images.json");
    fs::write(&mapping, serde_json::to_vec(&images).unwrap()).unwrap();
    let mut command = Command::new(env!("CARGO_BIN_EXE_swaylock-monitor-wrapper"));
    command
        .args(["--images", mapping.to_str().unwrap(), "--"])
        .env("PATH", directory.path())
        .env("CAPTURE_PID", directory.path().join("pid"))
        .env("CAPTURE_SIGNAL", "no")
        .env("CAPTURE_STATUS", "0")
        .env_remove("WAYLAND_SOCKET")
        .env_remove("CAPTURE_SOCKET")
        .env("XDG_RUNTIME_DIR", directory.path())
        .env("WAYLAND_DISPLAY", "absent-wayland");
    (directory, command)
}

#[test]
fn native_tail_bytes_order_pid_and_exit_status_are_preserved() {
    let (directory, mut command) = command(json!({"default": "/prepared/default"}));
    let opaque = std::ffi::OsString::from_vec(b"opaque-\xff-value".to_vec());
    command
        .args([
            "--unknown-native-option",
            "value with spaces",
            "-i",
            "DP-2:/user/image",
        ])
        .arg(opaque)
        .env("CAPTURE_STATUS", "23");
    let child = command
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    let pid = child.id();
    let output = child.wait_with_output().unwrap();
    assert_eq!(output.status.code(), Some(23));
    assert_eq!(
        fs::read_to_string(directory.path().join("pid")).unwrap(),
        pid.to_string()
    );
    // The native tail remains after generated defaults, so native -i wins.
    let mut expected = b"--image\0/prepared/default\0--unknown-native-option\0value with spaces\0-i\0DP-2:/user/image\0".to_vec();
    expected.extend_from_slice(b"opaque-\xff-value\0");
    assert_eq!(output.stdout, expected);
}

#[test]
fn backend_signals_remain_signals() {
    let (_directory, mut command) = command(json!({}));
    let status = command.env("CAPTURE_SIGNAL", "yes").status().unwrap();
    assert_eq!(status.signal(), Some(libc::SIGTERM));
}

#[test]
fn unavailable_discovery_keeps_default_and_native_help_tail() {
    let (_directory, mut command) = command(json!({
        "default": "/prepared/default",
        "Acme Panel SERIAL-A": "/prepared/left"
    }));
    let output = command.arg("--help").output().unwrap();
    assert!(output.status.success());
    assert_eq!(output.stdout, b"--image\0/prepared/default\0--help\0");
    assert!(String::from_utf8_lossy(&output.stderr).contains("using default image"));
}

#[test]
fn inherited_wayland_socket_and_environment_reach_backend_untouched() {
    let (directory, mut command) = command(json!({
        "default": "/prepared/default",
        "Acme Panel SERIAL-A": "/prepared/left"
    }));
    let (socket, _peer) = UnixStream::pair().unwrap();
    let descriptor = socket.as_raw_fd();
    let capture = directory.path().join("socket");
    command
        .env("WAYLAND_SOCKET", descriptor.to_string())
        .env("CAPTURE_SOCKET", &capture)
        .env("CAPTURE_STATUS", "23");
    // SAFETY: the child only clears CLOEXEC on its inherited socket before exec.
    unsafe {
        command.pre_exec(move || {
            if libc::fcntl(descriptor, libc::F_SETFD, 0) == -1 {
                return Err(std::io::Error::last_os_error());
            }
            Ok(())
        });
    }
    let output = command.arg("--help").output().unwrap();
    assert_eq!(output.status.code(), Some(23));
    assert_eq!(fs::read_to_string(capture).unwrap(), descriptor.to_string());
    assert_eq!(output.stdout, b"--image\0/prepared/default\0--help\0");
    assert!(String::from_utf8_lossy(&output.stderr).contains("inherited WAYLAND_SOCKET"));
}

#[test]
fn stalled_compositor_does_not_prevent_backend_exec() {
    let (directory, mut command) = command(json!({
        "default": "/prepared/default",
        "Acme Panel SERIAL-A": "/prepared/left"
    }));
    let socket = directory.path().join("wayland-stalled");
    let listener = UnixListener::bind(&socket).unwrap();
    let (finished, receive_finished) = mpsc::channel();
    let server = thread::spawn(move || {
        let (_connection, _) = listener.accept().unwrap();
        let _ = receive_finished.recv_timeout(Duration::from_secs(10));
    });
    let started = Instant::now();
    let output = command.env("WAYLAND_DISPLAY", socket).output().unwrap();
    let elapsed = started.elapsed();
    let _ = finished.send(());
    server.join().unwrap();
    assert!(output.status.success());
    assert_eq!(output.stdout, b"--image\0/prepared/default\0");
    assert!(String::from_utf8_lossy(&output.stderr).contains("Timed out"));
    assert!(
        elapsed < Duration::from_secs(8),
        "discovery took {elapsed:?}"
    );
}

#[test]
fn missing_backend_reports_exec_failure() {
    let (directory, mut command) = command(json!({}));
    fs::remove_file(directory.path().join("swaylock")).unwrap();
    let output = command.output().unwrap();
    assert_eq!(output.status.code(), Some(1));
    assert!(String::from_utf8_lossy(&output.stderr).contains("Cannot exec swaylock from PATH"));
}
