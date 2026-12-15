//! Native Home Manager delegation and process boundaries.

mod common;

use std::ffi::OsString;
use std::fs;
use std::os::unix::ffi::OsStringExt;
use std::os::unix::fs::PermissionsExt;
use std::os::unix::process::ExitStatusExt;
use std::path::PathBuf;
use std::process::{Command, Output, Stdio};
use std::sync::atomic::{AtomicUsize, Ordering};

use nixos_cli::config::CATALOG_ENV;

struct Fixture {
    directory: PathBuf,
}

fn executable(name: &str) -> PathBuf {
    std::env::split_paths(&std::env::var_os("PATH").unwrap())
        .map(|path| path.join(name))
        .find(|path| path.is_file())
        .unwrap()
}

impl Fixture {
    fn new() -> Self {
        static NEXT: AtomicUsize = AtomicUsize::new(0);
        let directory = std::env::temp_dir().join(format!(
            "nixos-home-{}-{}",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        ));
        fs::create_dir(&directory).unwrap();
        fs::create_dir(directory.join("bin")).unwrap();
        let fixture = Self { directory };
        fs::write(fixture.directory.join("catalog"), "{}").unwrap();
        // Explicit upstream process double; no HM grammar is implemented here.
        fixture.script(
            "home-manager",
            r#"
printf 'home-manager\n' >> "$TRACE"
printf '%s\0' "$@" > "$ARGUMENTS"
printf '%s\n' "$$" > "$UPSTREAM_PID"
printf '%s\0' "${HOME-}" "${XDG_CONFIG_HOME-}" \
  "${HOME_MANAGER_BACKUP_EXT-}" > "$ENVIRONMENT"
pwd > "$DIRECTORY"
printf 'native stdout\n'
printf 'native stderr\n' >&2
case "${UPSTREAM_RESULT:-0}" in
  signal) kill -TERM "$$" ;;
  *) exit "${UPSTREAM_RESULT:-0}" ;;
esac
"#,
        );
        fixture
    }

    fn script(&self, name: &str, body: &str) {
        let path = self.directory.join("bin").join(name);
        fs::write(
            &path,
            format!("#!{}\nset -eu\n{body}\n", executable("sh").display()),
        )
        .unwrap();
        fs::set_permissions(path, fs::Permissions::from_mode(0o755)).unwrap();
    }

    fn command(&self, local_home: bool) -> Command {
        let mut hosts: serde_json::Value =
            serde_json::from_slice(&fs::read(self.directory.join("catalog")).unwrap()).unwrap();
        hosts.as_object_mut().unwrap().insert(
            common::hostname(),
            if local_home {
                serde_json::json!({"kind": "home"})
            } else {
                serde_json::json!({})
            },
        );
        let path = self.directory.join("runtime-catalog");
        fs::write(&path, hosts.to_string()).unwrap();
        let mut command = Command::new(env!("CARGO_BIN_EXE_nixos"));
        command
            .env_clear()
            .env("PATH", self.directory.join("bin"))
            .env("HOME", self.directory.join("home"))
            .env(CATALOG_ENV, path)
            .env("TRACE", self.directory.join("trace"))
            .env("ARGUMENTS", self.directory.join("arguments"))
            .env("UPSTREAM_PID", self.directory.join("upstream-pid"))
            .env("ENVIRONMENT", self.directory.join("environment"))
            .env("DIRECTORY", self.directory.join("directory"));
        command
    }

    fn trace(&self) -> String {
        fs::read_to_string(self.directory.join("trace")).unwrap_or_default()
    }

    fn arguments(&self) -> Vec<u8> {
        fs::read(self.directory.join("arguments")).unwrap()
    }

    fn success(&self, output: Output) {
        assert!(
            output.status.success(),
            "{}",
            String::from_utf8_lossy(&output.stderr)
        );
    }
}

impl Drop for Fixture {
    fn drop(&mut self) {
        fs::remove_dir_all(&self.directory).unwrap();
    }
}

#[test]
fn native_command_and_arguments_are_forwarded_without_source_rewriting() {
    let fixture = Fixture::new();
    fs::write(
        fixture.directory.join("catalog"),
        r#"{"work":{"kind":"home"}}"#,
    )
    .unwrap();
    for (local, prefix) in [(true, vec![]), (false, vec!["work"])] {
        for arguments in [
            vec!["switch"],
            vec![
                "switch",
                "-b",
                "before hm",
                "--flake",
                "/source with spaces",
            ],
            vec!["--flake", "source#user@host", "build", "--no-out-link"],
            vec!["switch", "--flake=source#other"],
            vec!["switch", "--file", "home.nix", "-b", "backup"],
            vec!["build", "--argstr", "label", "--help"],
            vec![
                "unknown-command",
                "--unknown",
                "",
                "two words",
                "$(literal)",
            ],
            vec!["switch", "--", "--help"],
        ] {
            let output = fixture
                .command(local)
                .args(prefix.iter().chain(arguments.iter()))
                .output()
                .unwrap();
            fixture.success(output);
            let expected: Vec<_> = arguments
                .iter()
                .flat_map(|argument| argument.as_bytes().iter().copied().chain([0]))
                .collect();
            assert_eq!(fixture.arguments(), expected);
        }
    }
}

#[test]
fn native_defaults_environment_and_working_directory_are_preserved() {
    let fixture = Fixture::new();
    for (home, xdg) in [(Some("/user home"), Some("/xdg")), (None, None)] {
        let mut command = fixture.command(true);
        command
            .arg("switch")
            .current_dir(&fixture.directory)
            .env("HOME_MANAGER_BACKUP_EXT", "before-hm");
        for (name, value) in [("HOME", home), ("XDG_CONFIG_HOME", xdg)] {
            match value {
                Some(value) => {
                    command.env(name, value);
                }
                None => {
                    command.env_remove(name);
                }
            }
        }
        fixture.success(command.output().unwrap());
        assert_eq!(fixture.arguments(), b"switch\0");
        let expected = format!("{}\0{}\0before-hm\0", home.unwrap_or(""), xdg.unwrap_or(""));
        assert_eq!(
            fs::read(fixture.directory.join("environment")).unwrap(),
            expected.as_bytes()
        );
        assert_eq!(
            fs::read_to_string(fixture.directory.join("directory"))
                .unwrap()
                .trim(),
            fixture.directory.to_str().unwrap()
        );
    }
}

#[test]
fn upstream_pid_exit_signal_and_streams_are_preserved() {
    for result in ["0", "37", "signal"] {
        let fixture = Fixture::new();
        let child = fixture
            .command(true)
            .args(["switch", "--unknown", "value"])
            .env("UPSTREAM_RESULT", result)
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .unwrap();
        let pid = child.id();
        let output = child.wait_with_output().unwrap();
        assert_eq!(
            fs::read_to_string(fixture.directory.join("upstream-pid")).unwrap(),
            format!("{pid}\n")
        );
        assert_eq!(output.stdout, b"native stdout\n");
        assert_eq!(output.stderr, b"native stderr\n");
        if result == "signal" {
            assert_eq!(output.status.signal(), Some(15));
            assert_eq!(output.status.code(), None);
        } else {
            assert_eq!(output.status.code(), Some(result.parse().unwrap()));
            assert_eq!(output.status.signal(), None);
        }
    }
}

#[test]
fn non_utf8_command_and_values_reach_upstream_exactly() {
    let fixture = Fixture::new();
    let invalid = OsString::from_vec(vec![0xff, b'x']);
    for arguments in [
        vec![invalid.clone(), "--help".into()],
        vec!["switch".into(), "--flake".into(), invalid],
    ] {
        fixture.success(fixture.command(true).args(&arguments).output().unwrap());
        let expected: Vec<_> = arguments
            .iter()
            .flat_map(|argument| argument.as_encoded_bytes().iter().copied().chain([0]))
            .collect();
        assert_eq!(fixture.arguments(), expected);
    }
}

#[test]
fn remote_home_guard_precedes_upstream_and_native_parsing() {
    let fixture = Fixture::new();
    fs::write(
        fixture.directory.join("catalog"),
        r#"{"remote":{"kind":"home","target_host":"server"}}"#,
    )
    .unwrap();
    fixture.success(
        fixture
            .command(false)
            .args(["remote", "--help"])
            .output()
            .unwrap(),
    );
    for arguments in [
        vec!["remote", "build"],
        vec!["remote", "switch", "--flake", "source"],
        vec!["remote", "switch", "--help"],
        vec!["remote", "unknown", "--unknown"],
    ] {
        let output = fixture.command(false).args(arguments).output().unwrap();
        assert_eq!(output.status.code(), Some(1));
        assert!(String::from_utf8_lossy(&output.stderr)
            .contains("remote Home Manager deployment is not implemented"));
    }
    assert_eq!(fixture.trace(), "");
}

#[test]
fn wrapper_information_and_completion_never_execute_a_backend() {
    let fixture = Fixture::new();
    fixture.success(fixture.command(true).arg("--help").output().unwrap());
    let output = fixture
        .command(true)
        .env("NIXOS_CLI_COMPLETE", "bash")
        .args(["1", "nixos", ""])
        .output()
        .unwrap();
    assert!(output.status.success(), "{:?}", output);
    assert!(output.stdout.starts_with(b"1\0"));
    assert!(output
        .stdout
        .split(|byte| *byte == 0)
        .any(|word| word == b"home-manager"));
    assert_eq!(fixture.trace(), "");
}

#[test]
fn failed_native_launch_can_be_retried() {
    let fixture = Fixture::new();
    let path = fixture.directory.join("bin/home-manager");
    let script = fs::read(&path).unwrap();
    fs::remove_file(&path).unwrap();
    let output = fixture.command(true).arg("switch").output().unwrap();
    assert_eq!(output.status.code(), Some(1));
    assert!(String::from_utf8_lossy(&output.stderr).contains("cannot execute home-manager"));
    assert_eq!(fixture.trace(), "");
    fs::write(&path, script).unwrap();
    fs::set_permissions(path, fs::Permissions::from_mode(0o755)).unwrap();
    fixture.success(fixture.command(true).arg("switch").output().unwrap());
}
