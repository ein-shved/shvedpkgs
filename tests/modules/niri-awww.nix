{
  lib,
  pkgs,
  extensions,
}:
let
  fixture = pkgs.writeText "awww-wallpaper.ppm" "P3\n1 1\n255\n32 64 128\n";
  policy = { lib, ... }: {
    user.name = "wallpaper-tester";
    networking.hostName = "awww-probe";
    system.stateVersion = "26.05";
    home.enable = true;
    hardware.isGraphic = lib.mkForce true;
    hardware.monitors = lib.mkForce {
      default.wallpaper = fixture;
      DP-1 = {
        wallpaper = fixture;
        aliases = [ "DP-2" ];
      };
      disabled = {
        enable = false;
        wallpaper = fixture;
      };
      unconfigured.wallpaper = null;
    };
  };
  flake = extensions.flake-inputs.self;
  base = flake.extendAttrs (
    _: previous: {
      defaultHost = "awww-system";
      hosts.awww-system.configs = [ policy ];
      homes = previous.homes // {
        hosts = { };
      };
    }
  );
  project = base.extendHomes { hosts.awwwProbe.configs = [ policy ]; };
  home = project.homeConfigurations."wallpaper-tester@awww-probe";
  cfg = home.config;
  nixos = base.nixosConfigurations.awww-system.config.hm;
  empty =
    (project.extendHomes {
      hosts.awwwProbe.configs = [ { hardware.monitors = lib.mkOverride 0 { }; } ];
    }).homeConfigurations."wallpaper-tester@awww-probe".config;
  headless =
    (project.extendHomes {
      hosts.awwwProbe.configs = [ { hardware.isGraphic = lib.mkOverride 0 false; } ];
    }).homeConfigurations."wallpaper-tester@awww-probe".config;
  integration = cfg.systemd.user.services.niri-awww;
  checks = {
    daemon = cfg.services.awww.enable;
    startup = integration.Install.WantedBy == [ "awww.service" ];
    ordering =
      builtins.elem "niri.service" integration.Unit.After
      && builtins.elem "awww.service" integration.Unit.After
      && integration.Unit.Requires == [ "awww.service" ];
    followsDaemonRestarts = builtins.elem "awww.service" integration.Unit.PartOf;
    followsSession = builtins.elem "niri.service" integration.Unit.PartOf;
    reconnect = integration.Service.Restart == "on-failure";
    noLegacyHook =
      !(cfg.systemd.user.services.awww.Service ? ExecStartPost)
      && !(cfg.systemd.user.services.awww.Service ? ExecReload);
    sharedNixOS =
      nixos.systemd.user.services.niri-awww.Service.ExecStart == integration.Service.ExecStart;
    emptyMap = !(empty.systemd.user.services ? niri-awww);
    headless = !(headless.systemd.user.services ? niri-awww) && !headless.services.awww.enable;
  };
  failed = builtins.attrNames (lib.filterAttrs (_: passed: !passed) checks);
in
assert lib.assertMsg (
  failed == [ ]
) "niri-awww integration checks failed: ${lib.concatStringsSep ", " failed}";
pkgs.runCommand "niri-awww-integration"
  {
    nativeBuildInputs = [ pkgs.python3 ];
    command = integration.Service.ExecStart;
    expectedImage = fixture;
    unit = cfg.xdg.configFile."systemd/user/niri-awww.service".source;
    checksJson = builtins.toJSON checks;
  }
  ''
    python3 - <<'PY'
    import json, os, shlex
    from pathlib import Path
    command = shlex.split(os.environ["command"])
    assert command[0].endswith("/bin/niri-awww")
    assert command[1] == "--config"
    assert json.loads(Path(command[2]).read_text()) == {
        name: os.environ["expectedImage"] for name in ["DP-1", "DP-2", "default"]
    }
    unit = Path(os.environ["unit"]).read_text()
    assert "WantedBy=awww.service" in unit and "Restart=on-failure" in unit
    Path(os.environ["out"]).write_text(os.environ["checksJson"])
    PY
  ''
