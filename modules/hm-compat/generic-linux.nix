{ config, lib, osConfig, pkgs, ... }:
let
  nixPackage = if config.nix.package == null then pkgs.nix else config.nix.package;
  # Keep inherited data paths in first-occurrence order after Nix setup.
  normalizeXdgDataDirs = ''
    _hm_xdg_remaining="''${XDG_DATA_DIRS-}:"
    _hm_xdg_unique=
    while [[ -n "$_hm_xdg_remaining" ]]; do
      _hm_xdg_dir="''${_hm_xdg_remaining%%:*}"
      _hm_xdg_remaining="''${_hm_xdg_remaining#*:}"
      if [[ -n "$_hm_xdg_dir" ]]; then
        case ":$_hm_xdg_unique:" in
          *":$_hm_xdg_dir:"*) ;;
          *) _hm_xdg_unique+="''${_hm_xdg_unique:+:}$_hm_xdg_dir" ;;
        esac
      fi
    done
    export XDG_DATA_DIRS="$_hm_xdg_unique"
    unset _hm_xdg_remaining _hm_xdg_unique _hm_xdg_dir
  '';
in
{
  targets.genericLinux = {
    enable = true;
    gpu.enable = lib.mkDefault osConfig.hardware.isGraphic;
  };
  # Unit lookup uses the manager's environment, not environment.d for services.
  systemd.user.settings.Manager.ManagerEnvironment.XDG_DATA_HOME = lib.mkDefault config.xdg.dataHome;
  # Login shells can reset PATH after inheriting the session-vars once guard.
  programs.bash.profileExtra = lib.mkIf config.targets.genericLinux.enable (
    ''
      . "${nixPackage}/etc/profile.d/nix.sh"
    '' + normalizeXdgDataDirs
  );
  programs.bash.initExtra = lib.mkIf config.targets.genericLinux.enable (
    lib.mkAfter normalizeXdgDataDirs
  );
}
