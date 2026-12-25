{
  config,
  lib,
  pkgs,
  utils,
  ...
}:
let
  cfg = config.services.codex;
  absolutePath = lib.types.strMatching "/.*";
  account = config.users.users.${cfg.user};
  listener = if cfg.socketPath == null then "unix://" else "unix://${cfg.socketPath}";
  toml = pkgs.formats.toml { };
in
{
  options.services.codex = {
    enable = lib.mkEnableOption "the Codex CLI and shared configuration";
    service.enable = lib.mkEnableOption "the persistent Codex app-server" // {
      default = true;
    };
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.codex;
      defaultText = lib.literalExpression "pkgs.codex";
      description = "Codex package installed system-wide and used by the service.";
    };
    user = lib.mkOption {
      type = lib.types.str;
      description = "Existing local account running the app-server.";
    };
    home = lib.mkOption {
      type = absolutePath;
      default = account.home;
      defaultText = lib.literalExpression "config.users.users.<user>.home";
      description = "Home directory and working directory of the service.";
    };
    codexHome = lib.mkOption {
      type = absolutePath;
      default = "${cfg.home}/.codex";
      defaultText = lib.literalExpression ''"''${config.services.codex.home}/.codex"'';
      description = "Directory containing user-owned Codex state and authentication.";
    };
    settings = lib.mkOption {
      type = toml.type;
      default = { };
      description = "Shared Codex defaults written to /etc/codex/config.toml. User configuration takes precedence. Values are stored in the Nix store and must not contain secrets.";
    };
    requirements = lib.mkOption {
      type = toml.type;
      default = { };
      description = "Mandatory Codex requirements written to /etc/codex/requirements.toml. Values are stored in the Nix store and must not contain secrets.";
    };
    socketPath = lib.mkOption {
      type = lib.types.nullOr absolutePath;
      default = null;
      description = "Unix socket path; null uses Codex's standard control socket. A custom parent must already exist and be writable by the service user.";
    };
    remoteControl.enable = lib.mkEnableOption "Codex's outbound remote-control transport";
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ];
    environment.etc."codex/config.toml".source = toml.generate "codex-config.toml" cfg.settings;
    environment.etc."codex/requirements.toml".source = toml.generate "codex-requirements.toml" cfg.requirements;
    systemd.services.codex = lib.mkIf cfg.service.enable {
      description = "Shared Codex app-server";
      restartTriggers = [ config.environment.etc."codex/requirements.toml".source ];
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      unitConfig.RequiresMountsFor = [
        cfg.home
        cfg.codexHome
      ];
      path = [
        pkgs.bubblewrap
        "/run/current-system/sw"
      ];
      environment = {
        HOME = cfg.home;
        CODEX_HOME = cfg.codexHome;
      };
      # An explicit CODEX_HOME must exist even before the user's first login.
      preStart = ''
        ${pkgs.coreutils}/bin/mkdir -p -- ${lib.escapeShellArg cfg.codexHome}
      '';
      serviceConfig = {
        Type = "simple";
        User = account.name;
        WorkingDirectory = cfg.home;
        ExecStart = utils.escapeSystemdExecArgs (
          [
            (lib.getExe cfg.package)
            "app-server"
          ]
          ++ lib.optional cfg.remoteControl.enable "--remote-control"
          ++ [
            "--listen"
            listener
          ]
        );
        Restart = "on-failure";
        RestartSec = "5s";
        KillSignal = "SIGTERM";
        StandardOutput = "journal";
        StandardError = "journal";
      };
    };
  };
}
