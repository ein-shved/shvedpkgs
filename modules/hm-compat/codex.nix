{
  config,
  osConfig,
  lib,
  pkgs,
  ...
}:
let
  cfg = osConfig.services.codex;
  service = osConfig.systemd.services.codex;
  translatePath = value: lib.concatMapStringsSep ":" (
    entry:
    if entry == "/run/current-system/sw/bin" then
      "${config.home.profileDirectory}/bin"
    else if entry == "/run/current-system/sw/sbin" then
      "${config.home.profileDirectory}/sbin"
    else
      entry
  ) (lib.splitString ":" value);
  environment = lib.mapAttrs (
    name: value: if name == "PATH" then translatePath value else value
  ) (lib.filterAttrs (_: value: value != null) service.environment);
  prepare =
    if service.enableStrictShellChecks then
      lib.getExe (pkgs.writeShellApplication {
        name = "prepare-codex-home";
        text = service.preStart;
      })
    else
      toString (pkgs.writeShellScript "prepare-codex-home" ''
        set -e
        ${service.preStart}
      '');
in
{
  config = lib.mkIf cfg.enable {
    assertions = lib.optionals cfg.service.enable [
      {
        assertion =
          cfg.user == config.home.username && service.serviceConfig.User == config.home.username;
        message = "Standalone Codex must run as the managed primary user.";
      }
    ];
    home.sessionVariables.CODEX_HOME = cfg.codexHome;
    systemd.user.services.codex = lib.mkIf cfg.service.enable {
      # System-manager network and mount ordering is a distro prerequisite.
      Unit = lib.mapAttrs (
        name: value:
        if builtins.elem name [ "X-Restart-Triggers" "X-Reload-Triggers" ] then
          lib.toList value
        else
          value
      ) (builtins.removeAttrs service.unitConfig [ "After" "Wants" "RequiresMountsFor" ]);
      # User ownership belongs to the user manager. Rebuild only preparation's
      # wrapper so it uses the native PATH rather than the NixOS job script.
      Service = builtins.removeAttrs service.serviceConfig [ "User" "ExecStartPre" ] // {
        Environment = lib.mapAttrsToList (name: value: lib.escapeShellArg "${name}=${value}") environment;
        ExecStartPre = prepare;
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
