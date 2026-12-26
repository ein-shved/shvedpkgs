{
  testers,
  pkgs,
  lib,
}:
let
  configClient = import ./stubs/codex-config-client.nix { inherit pkgs lib; };
  userConfig = pkgs.writeText "codex-user-config.toml" ''
    # Local preferences stay writable and survive system updates.
    model_verbosity = "low"
    [tui]
    vim_mode_default = false
    status_line = ["git-branch", "project-name"]
  '';
in
testers.runNixOSTest {
  name = "codex-config";
  requiredFeatures.kvm = false;
  nodes.machine = {
    imports = [ ../../config/services/codex ];
    hardware.isDevelopment = false;
    user = {
      name = "developer";
      password = "";
    };
    services.codex = {
      enable = true;
      user = "developer";
      package = pkgs.codex;
    };
    specialisation.updated.configuration.services.codex.settings = {
      model_reasoning_effort = lib.mkForce "high";
      tui.status_line = lib.mkForce [ "project-name" ];
      tui.animations = false;
    };
  };
  testScript =
    { nodes, ... }:
    ''
      import json
      import shlex

      machine.start()
      machine.wait_for_unit("codex.service")
      machine.wait_until_succeeds("test -S /home/developer/.codex/app-server-control/app-server-control.sock")

      def read_config(mode="remote", codex_home="/home/developer/.codex"):
          command = (
              "runuser -u developer -- env HOME=/home/developer CODEX_HOME=" + shlex.quote(codex_home)
              + " ${configClient} " + mode
          )
          return json.loads(machine.succeed(command))

      with subtest("fresh local and remote clients load shared configuration"):
          machine.succeed("runuser -u developer -- mkdir /home/developer/fresh-codex")
          machine.succeed("test ! -e /home/developer/.codex/config.toml")
          for config in [read_config(), read_config("local", "/home/developer/fresh-codex")]:
              assert config["system_keys"] == ["model_reasoning_effort", "tui"]
              assert config["effort"] == "xhigh"
              assert config["vim"] is True
              assert config["status_line"] == [
                  "thread-name", "project-name", "git-branch", "five-hour-limit",
                  "weekly-limit", "used-tokens", "model-with-reasoning",
              ]
          machine.succeed("test ! -e /home/developer/fresh-codex/config.toml")

      with subtest("local additions and overrides take precedence"):
          machine.succeed("runuser -u developer -- install -m600 ${userConfig} /home/developer/.codex/config.toml")
          machine.succeed("runuser -u developer -- touch /home/developer/.codex/local-note")
          config = read_config()
          assert config["verbosity"] == "low"
          assert config["vim"] is False
          assert config["status_line"] == ["git-branch", "project-name"]
          assert config["effort"] == "xhigh"

      with subtest("sandbox can run helpers but cannot read Codex state"):
          user = "runuser -u developer -- env HOME=/home/developer CODEX_HOME=/home/developer/.codex "
          machine.succeed(user + "mkdir -p /home/developer/.codex/tmp /home/developer/.codex/sessions")
          machine.succeed(user + "cp ${pkgs.coreutils}/bin/true /home/developer/.codex/tmp/true")
          for name in ["sessions/private.jsonl", "test.sqlite-wal"]:
              machine.succeed(user + "cp ${userConfig} /home/developer/.codex/" + name)
          for profile in ["workspace-git", ":read-only"]:
              probe = """
                  set -eu
                  "$HOME/.codex/tmp/true"
                  test ! -w "$HOME/.codex/tmp"
                  test ! -s "$HOME/.codex/config.toml"
                  test ! -s "$HOME/.codex/sessions/private.jsonl"
                  test ! -s "$HOME/.codex/test.sqlite-wal"
              """
              machine.succeed("cd /tmp && " + user + "PATH=${pkgs.bubblewrap}/bin:$PATH "
                              + "codex sandbox --include-managed-config -P " + profile
                              + " -- bash -c " + shlex.quote(probe))

      with subtest("NixOS updates preserve local configuration and update defaults"):
          machine.succeed("${nodes.machine.system.build.toplevel}/specialisation/updated/bin/switch-to-configuration test")
          machine.wait_for_unit("codex.service")
          config = read_config()
          assert config["verbosity"] == "low"
          assert config["vim"] is False
          assert config["status_line"] == ["git-branch", "project-name"]
          assert config["effort"] == "high"
          assert config["animations"] is False
          machine.succeed("cmp ${userConfig} /home/developer/.codex/config.toml")
          machine.succeed("runuser -u developer -- test -w /home/developer/.codex/config.toml")
          machine.succeed("test -e /home/developer/.codex/local-note")

          fresh = read_config("local", "/home/developer/fresh-codex")
          assert fresh["effort"] == "high"
          assert fresh["vim"] is True
          assert fresh["status_line"] == ["project-name"]
          assert fresh["animations"] is False
    '';
}
