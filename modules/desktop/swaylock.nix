{
  config,
  lib,
  pkgs,
  ...
}:
let
  monitors = config.hardware.wallpaperMonitors;
in
{
  hm =
    { config, ... }:
    let
      cfg = config.programs.swaylock;
      images = lib.mapAttrs (
        _: output:
        toString (
          pkgs.mkblur {
            src = output.wallpaper;
            blur = cfg.blur;
          }
        )
      ) monitors;
    in
    {
      options.programs.swaylock = {
        blur = lib.mkOption {
          type = lib.types.str;
          default = "0x20";
          description = "ImageMagick blur geometry for monitor wallpapers.";
        };
        package = lib.mkOption {
          apply =
            package:
            if cfg.enable && package != null then
              pkgs.swaylock-monitor-wrapper.override {
                swaylock = package;
                inherit images;
              }
            else
              package;
        };
      };
    };
}
