{
  config,
  lib,
  pkgs,
  ...
}:
let
  enabled = config.hardware.isGraphic;
  monitors = lib.filterAttrs (_: monitor: monitor.enable) config.hardware.wallpaperMonitors;
  wallpapers = pkgs.writeText "awww-wallpapers.json" (
    builtins.toJSON (lib.mapAttrs (_: monitor: monitor.wallpaper) monitors)
  );
  integration = pkgs.niri-awww.override { awww = config.hm.services.awww.package; };
in
{
  hm = lib.mkIf enabled {
    services.awww.enable = true;
    systemd.user.services.awww = {
      Unit.After = [ "niri.service" ];
      Unit.ConditionEnvironment = lib.mkForce "";

      Service = {
        Restart = lib.mkForce "on-failure";
        RestartSec = lib.mkForce "100ms";
      };
    };
    home.packages = lib.optional (monitors != { }) integration;
    systemd.user.services.niri-awww = lib.mkIf (monitors != { }) {
      Unit = {
        Description = "Apply monitor wallpapers from Niri events";
        After = [
          "niri.service"
          "awww.service"
        ];
        Requires = [ "awww.service" ];
        PartOf = [
          "niri.service"
          "awww.service"
        ];
      };
      Service = {
        ExecStart = lib.escapeShellArgs [
          (lib.getExe integration)
          "--config"
          wallpapers
        ];
        Restart = "on-failure";
        RestartSec = "1s";
      };
      Install.WantedBy = [ "awww.service" ];
    };
  };
}
