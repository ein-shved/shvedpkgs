{ lib, pkgs, ... }:
{
  programs.swaylock.package = lib.mkDefault (
    pkgs.writeShellScriptBin "swaylock" ''
      exec /usr/bin/swaylock "$@"
    ''
  );
}
