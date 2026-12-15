//! Standalone deployment process boundaries and failure ordering.

mod common;

use std::fs;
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
        fs::create_dir(directory.join("bundle")).unwrap();
        let fixture = Self { directory };
        fs::write(fixture.directory.join("catalog"), "{}").unwrap();
        fixture.script(
            "nix",
            r#"
printf '%s\n' "$1" >> "$TRACE"
case "$1" in
  build)
    printf '%s\0' "$@" > "$ARGUMENTS"
    [ "${BUILD_FAIL:-0}" = 0 ] || exit 31
    printf '%s\n' "$BUNDLE" ;;
  *) exit 99 ;;
esac
"#,
        );
        // Explicit activator double; the Debian fixture uses native HM activation.
        fixture.script(
            "activate",
            r#"
printf 'activate\n' >> "$TRACE"
printf '%s\n' "$$" > "$ACTIVATION_PID"
printf '%s\0' "$#" "$@" > "$ACTIVATION_ARGUMENTS"
case "${ACTIVATION_RESULT:-0}" in
  signal) kill -TERM "$$" ;;
  *) exit "${ACTIVATION_RESULT:-0}" ;;
esac
"#,
        );
        fs::copy(
            fixture.directory.join("bin/activate"),
            fixture.directory.join("bundle/activate"),
        )
        .unwrap();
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

    fn command(&self, local: bool) -> Command {
        self.command_with_local(if local {
            serde_json::json!({
                "kind": {"home": {}},
            })
        } else {
            serde_json::json!({})
        })
    }

    fn command_with_local(&self, local: serde_json::Value) -> Command {
        let mut hosts: serde_json::Value =
            serde_json::from_slice(&fs::read(self.directory.join("catalog")).unwrap()).unwrap();
        hosts
            .as_object_mut()
            .unwrap()
            .insert(common::hostname(), local);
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
            .env(
                "ACTIVATION_ARGUMENTS",
                self.directory.join("activation-arguments"),
            )
            .env("ACTIVATION_PID", self.directory.join("activation-pid"))
            .env("BUNDLE", self.directory.join("bundle"));
        command
    }

    fn trace(&self) -> String {
        fs::read_to_string(self.directory.join("trace")).unwrap_or_default()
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
fn local_default_build_switch_and_source_fragment_use_one_selected_generation() {
    let fixture = Fixture::new();
    fixture.success(
        fixture
            .command(true)
            .args(["build", "--flake", "/source with spaces#other key"])
            .output()
            .unwrap(),
    );
    assert_eq!(fixture.trace(), "build\n");
    let arguments = fs::read(fixture.directory.join("arguments")).unwrap();
    assert!(arguments.split(|byte| *byte == 0).any(
        |arg| arg == b"/source with spaces#homeConfigurations.\"other key\".activationPackage"
    ));
    fixture.success(
        fixture
            .command(true)
            .args(["switch", "--flake=some-source"])
            .env("HOME", "/different HOME")
            .output()
            .unwrap(),
    );
    assert_eq!(fixture.trace(), "build\nbuild\nactivate\n");
    let arguments = fs::read(fixture.directory.join("arguments")).unwrap();
    let expected = format!(
        "some-source#homeConfigurations.{}.activationPackage",
        serde_json::to_string(&common::hostname()).unwrap()
    );
    assert!(arguments
        .split(|byte| *byte == 0)
        .any(|arg| arg == expected.as_bytes()));
}

#[test]
fn configured_home_source_precedes_xdg_and_preserves_other_fallbacks() {
    let fixture = Fixture::new();
    let attribute = format!(
        "homeConfigurations.{}.activationPackage",
        serde_json::to_string(&common::hostname()).unwrap()
    );
    for (configured_home, xdg, home, flake, expected_source) in [
        (
            Some("/configured home"),
            Some("/xdg"),
            Some("/env home"),
            Some("/explicit"),
            "/explicit",
        ),
        (
            Some("/configured home"),
            Some("/xdg"),
            None,
            None,
            "/configured home/.config/home-manager",
        ),
        (
            None,
            Some("/xdg"),
            Some("/env home"),
            None,
            "/xdg/home-manager",
        ),
        (
            None,
            Some(""),
            Some("/env home"),
            None,
            "/env home/.config/home-manager",
        ),
        (
            None,
            None,
            Some("/env home"),
            None,
            "/env home/.config/home-manager",
        ),
    ] {
        let local = match configured_home {
            Some(home) => serde_json::json!({"kind": {"home": {"home_directory": home}}}),
            None => serde_json::json!({"kind": {"home": {}}}),
        };
        let mut command = fixture.command_with_local(local);
        command.arg("build");
        if let Some(source) = flake {
            command.args(["--flake", source]);
        }
        for (name, value) in [("XDG_CONFIG_HOME", xdg), ("HOME", home)] {
            if let Some(value) = value {
                command.env(name, value);
            } else {
                command.env_remove(name);
            }
        }
        fixture.success(command.output().unwrap());
        let arguments = fs::read(fixture.directory.join("arguments")).unwrap();
        let expected = format!("{expected_source}#{attribute}");
        assert!(arguments
            .split(|byte| *byte == 0)
            .any(|arg| arg == expected.as_bytes()));
    }
    assert_eq!(fixture.trace(), "build\n".repeat(5));
}

#[test]
fn configured_home_name_selects_target_before_source_options() {
    let fixture = Fixture::new();
    fs::write(
        fixture.directory.join("catalog"),
        r#"{"work":{"kind":{"home":{}}},"switch":{"target_host":"nixos-operation-named-host"}}"#,
    )
    .unwrap();
    fixture.success(
        fixture
            .command(false)
            .args(["work", "--flake", "source", "switch"])
            .output()
            .unwrap(),
    );
    assert_eq!(fixture.trace(), "build\nactivate\n");
}

#[test]
fn help_completion_and_invalid_operations_do_not_start_a_deployment() {
    let fixture = Fixture::new();
    let hostname = common::hostname();
    for args in [
        vec!["--help"],
        vec!["switch", "--help"],
        vec!["switch", "--version"],
        vec![hostname.as_str(), "--help"],
    ] {
        fixture.success(fixture.command(true).args(args).output().unwrap());
    }
    let output = fixture
        .command(true)
        .env("NIXOS_CLI_COMPLETE", "bash")
        .args(["1", "nixos", ""])
        .output()
        .unwrap();
    assert!(output.stdout.starts_with(b"0\0"));
    assert!(output
        .stdout
        .split(|byte| *byte == 0)
        .any(|value| value == b"switch"));
    for args in [
        vec!["boot"],
        vec!["build", "--json"],
        vec!["build", "--dry-run"],
        vec!["switch", "--target-host", "elsewhere"],
    ] {
        assert!(!fixture
            .command(true)
            .args(args)
            .output()
            .unwrap()
            .status
            .success());
    }
    assert_eq!(fixture.trace(), "");
}

#[test]
fn build_and_activator_launch_failures_allow_retry() {
    let fixture = Fixture::new();
    let output = fixture
        .command(true)
        .args(["switch", "--flake", "source"])
        .env("BUILD_FAIL", "1")
        .output()
        .unwrap();
    assert!(!output.status.success());
    assert_eq!(fixture.trace(), "build\n");
    fs::remove_file(fixture.directory.join("bundle/activate")).unwrap();
    let output = fixture
        .command(true)
        .args(["switch", "--flake", "source"])
        .output()
        .unwrap();
    assert_eq!(output.status.code(), Some(1));
    assert!(String::from_utf8_lossy(&output.stderr).contains("cannot execute HM activation"));
    assert_eq!(fixture.trace(), "build\nbuild\n");
    fs::copy(
        fixture.directory.join("bin/activate"),
        fixture.directory.join("bundle/activate"),
    )
    .unwrap();
    fixture.success(
        fixture
            .command(true)
            .args(["switch", "--flake", "source"])
            .output()
            .unwrap(),
    );
    assert_eq!(fixture.trace(), "build\nbuild\nbuild\nactivate\n");
}

#[test]
fn native_activation_preserves_pid_and_result_without_cli_sudo_arguments() {
    for (result, policy) in [("0", false), ("37", true), ("signal", false)] {
        let fixture = Fixture::new();
        let child = fixture
            .command_with_local(serde_json::json!({
                "kind": {"home": {}}, "use_sudo": policy,
                "ask_sudo_password": policy,
            }))
            .args(["switch", "--flake", "source"])
            .env("ACTIVATION_RESULT", result)
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .unwrap();
        let pid = child.id();
        let output = child.wait_with_output().unwrap();
        assert_eq!(
            fs::read_to_string(fixture.directory.join("activation-pid")).unwrap(),
            format!("{pid}\n")
        );
        assert_eq!(
            fs::read(fixture.directory.join("activation-arguments")).unwrap(),
            b"0\0"
        );
        if result == "signal" {
            assert_eq!(output.status.signal(), Some(15));
            assert_eq!(output.status.code(), None);
        } else {
            assert_eq!(output.status.code(), Some(result.parse().unwrap()));
            assert_eq!(output.status.signal(), None);
        }
        assert_eq!(fixture.trace(), "build\nactivate\n");
    }
}

#[test]
fn remote_home_commands_are_not_implemented_before_source_or_host_work() {
    let fixture = Fixture::new();
    fs::write(
        fixture.directory.join("catalog"),
        r#"{"remote":{"kind":{"home":{}},"target_host":"server"}}"#,
    )
    .unwrap();
    for args in [
        vec!["remote", "--help"],
        vec!["remote", "switch", "--help"],
        vec!["remote", "build", "--version"],
    ] {
        fixture.success(fixture.command(false).args(args).output().unwrap());
    }
    for operation in ["build", "switch"] {
        for source in [None, Some("source")] {
            let mut command = fixture.command(false);
            command
                .args(["remote", operation])
                .env_remove("HOME")
                .env_remove("XDG_CONFIG_HOME");
            if let Some(source) = source {
                command.args(["--flake", source]);
            }
            let output = command.output().unwrap();
            assert_eq!(output.status.code(), Some(1));
            assert!(String::from_utf8_lossy(&output.stderr)
                .contains("remote Home Manager deployment is not implemented"));
        }
    }
    assert_eq!(fixture.trace(), "");
}

#[test]
fn clap_owns_values_and_rejects_unsupported_options_after_hm_selection() {
    let fixture = Fixture::new();
    let hostname = common::hostname();
    fixture.success(
        fixture
            .command(true)
            .args(["build", "--flake", "--help"])
            .output()
            .unwrap(),
    );
    assert_eq!(fixture.trace(), "build\n");
    for args in [
        vec!["switch", "--offline"],
        vec!["switch", "--argstr", "label", "--help"],
        vec![hostname.as_str(), "switch", "--flake=source", "--offline"],
    ] {
        let output = fixture.command(true).args(args).output().unwrap();
        assert!(!output.status.success());
        assert!(String::from_utf8_lossy(&output.stderr).contains("unexpected argument"));
    }
    assert_eq!(fixture.trace(), "build\n");
    fs::write(
        fixture.directory.join("catalog"),
        r#"{"work":{"kind":{"home":{}}}}"#,
    )
    .unwrap();
    let output = fixture
        .command(false)
        .args(["work", "switch", "--flake=source", "--offline"])
        .output()
        .unwrap();
    assert_eq!(output.status.code(), Some(2));
    assert!(String::from_utf8_lossy(&output.stderr).contains("unexpected argument"));
    assert_eq!(fixture.trace(), "build\n");
}

#[test]
fn source_fragment_overrides_the_configured_local_home_key() {
    let fixture = Fixture::new();
    let alternate = fixture.directory.join("alternate");
    fs::create_dir(&alternate).unwrap();
    fixture.script(
        "alternate-activate",
        "printf 'alternate-activate\\n' >> \"$TRACE\"",
    );
    fs::copy(
        fixture.directory.join("bin/alternate-activate"),
        alternate.join("activate"),
    )
    .unwrap();
    fixture.success(
        fixture
            .command(true)
            .args(["switch", "--flake", "source#work"])
            .env("BUNDLE", alternate)
            .output()
            .unwrap(),
    );
    let arguments = fs::read(fixture.directory.join("arguments")).unwrap();
    assert!(arguments
        .split(|byte| *byte == 0)
        .any(|arg| arg == b"source#homeConfigurations.\"work\".activationPackage"));
    assert_eq!(fixture.trace(), "build\nalternate-activate\n");
}

#[test]
fn uncataloged_nixos_arguments_and_leading_separator_stay_opaque() {
    let fixture = Fixture::new();
    fixture.script(
        "nixos-rebuild",
        "printf 'rebuild\\n' >> \"$TRACE\"\nprintf '%s\\0' \"$@\" > \"$ARGUMENTS\"",
    );
    for args in [
        vec!["unconfigured", "switch", "--target-host", "root@elsewhere"],
        vec!["unconfigured", "switch", "--help"],
        vec!["work", "switch", "--flake", "source"],
        vec!["--", "work", "switch", "--flake", "source"],
    ] {
        fixture.success(fixture.command(false).args(args).output().unwrap());
    }
    assert_eq!(fixture.trace(), "rebuild\n".repeat(4));
}

#[test]
fn unknown_home_names_are_rejected_without_building_or_reading_the_source() {
    let fixture = Fixture::new();
    let unknown = format!("{}-absent", common::hostname());
    for args in [
        vec![unknown.as_str(), "switch", "--flake", "source"],
        vec!["--", unknown.as_str(), "switch", "--flake", "source"],
        vec!["--flake", "source", unknown.as_str(), "switch"],
    ] {
        let output = fixture.command(true).args(args).output().unwrap();
        assert_eq!(output.status.code(), Some(2));
    }
    assert_eq!(fixture.trace(), "");
}

#[test]
fn configured_kind_selects_help_without_source_evaluation() {
    let fixture = Fixture::new();
    fixture.script(
        "nixos-rebuild",
        "printf 'rebuild\\n' >> \"$TRACE\"\nprintf '%s\\0' \"$@\" > \"$ARGUMENTS\"",
    );
    fs::write(
        fixture.directory.join("catalog"),
        r#"{"work":{"kind":{"home":{}}}}"#,
    )
    .unwrap();
    let output = fixture
        .command(false)
        .args(["work", "switch", "--flake", "source", "--help"])
        .output()
        .unwrap();
    assert!(String::from_utf8_lossy(&output.stdout).contains("--flake"));
    fixture.success(output);
    assert_eq!(fixture.trace(), "");
    fs::write(fixture.directory.join("catalog"), r#"{"work":{}}"#).unwrap();
    fixture.success(
        fixture
            .command(false)
            .args(["work", "switch", "--flake", "source", "--help"])
            .output()
            .unwrap(),
    );
    let arguments = fs::read(fixture.directory.join("arguments")).unwrap();
    assert!(arguments.ends_with(b"switch\0--flake\0source\0--help\0"));
    assert_eq!(fixture.trace(), "rebuild\n");
}

#[test]
fn unknown_option_values_and_missing_source_never_select_a_home() {
    let fixture = Fixture::new();
    fixture.script(
        "nixos-rebuild",
        "printf 'rebuild\\n' >> \"$TRACE\"\nprintf '%s\\0' \"$@\" > \"$ARGUMENTS\"",
    );
    for args in [
        vec!["--flake", "source", "--option", "switch", "value", "build"],
        vec!["work", "switch", "--flake"],
    ] {
        fixture.success(fixture.command(false).args(args).output().unwrap());
    }
    assert_eq!(fixture.trace(), "rebuild\nrebuild\n");
}

#[test]
fn configured_home_validates_commands_after_target_selection() {
    use std::ffi::OsString;
    use std::os::unix::ffi::OsStringExt;

    let fixture = Fixture::new();
    fs::write(
        fixture.directory.join("catalog"),
        r#"{"work":{"kind":{"home":{}}}}"#,
    )
    .unwrap();
    for operation in [OsString::from("boot"), OsString::from_vec(vec![0xff])] {
        let output = fixture
            .command(false)
            .args([
                OsString::from("work"),
                operation,
                OsString::from("--flake"),
                OsString::from("source"),
            ])
            .output()
            .unwrap();
        assert_eq!(output.status.code(), Some(2));
    }
    assert_eq!(fixture.trace(), "");
}
