{
  config,
  lib,
  pkgs,
  ...
}:
let
  session = if config.programs.niri.enable or false then {
    name = "niri-hm-${config.home.username}";
    source = pkgs.writeText "niri-hm-session.desktop" ''
      [Desktop Entry]
      Name=Niri (${config.home.username})
      Comment=A scrollable-tiling Wayland compositor
      Exec=${lib.getExe' config.programs.niri.package "niri-session"}
      Type=Application
      DesktopNames=niri
    '';
  } else null;
in
{
  options.home.bootstrap = {
    enable = lib.mkEnableOption "host bootstrap during activation";
    debianIntegration = lib.mkEnableOption
      "Debian swaylock and FUSE3 installation during host bootstrap";
  };

  config = lib.mkIf config.home.bootstrap.enable {
    assertions = [
      {
        assertion = !config.home.emptyActivationPath;
        message = "home.bootstrap requires home.emptyActivationPath = "
          + "false for system sudo.";
      }
    ];

    home.activation.bootstrap = lib.hm.dag.entryBetween
      [ "linkGeneration" "installPackages" ]
      [ "writeBoundary" ]
      ''
        run ${
          lib.getExe (pkgs.mkHmBootstrap {
            gpu = config.targets.genericLinux.gpu;
            inherit session;
            commands = lib.optionals config.home.bootstrap.debianIntegration [
              { command = "/usr/bin/swaylock"; package = "swaylock"; }
              { command = "/usr/bin/fusermount3"; package = "fuse3"; }
            ];
          })
        }
      '';
  };
}
