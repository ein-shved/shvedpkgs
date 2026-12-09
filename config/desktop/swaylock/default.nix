{
  lib,
  config,
  pkgs,
  ...
}:
let
  mkMonitor = name: lib.optionalString (name != "default" && name != null) "${name}:";
  mkBlurOutput =
    output:
    pkgs.mkblur {
      src = output.wallpaper;
      blur = "0x20";
    };
  mkImage =
    name: output:
    lib.optionalString ((output.wallpaper or null) != null) "${mkMonitor name}${mkBlurOutput output}";
  images = lib.mapAttrsToList mkImage config.hardware.wallpaperMonitors;
in
{
  hm = lib.mkIf config.hardware.isGraphic ({ config, ... }: {
    programs.swaylock = {
      enable = true;
      settings = {
        color = "000000";
        show-keyboard-layout = true;
      };
    };
    # Repeated image entries share HM's config without wrapping its package.
    xdg.configFile."swaylock/config" = lib.mkIf config.programs.swaylock.enable {
      text = lib.mkAfter (lib.concatMapStrings (image: "image=${image}\n") images);
    };
  });
}
