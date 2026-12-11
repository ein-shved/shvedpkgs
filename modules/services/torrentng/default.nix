{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.torrentng;
  toml = pkgs.formats.toml { };
  socket = builtins.match "([[][0-9a-fA-F:]+[]]|[0-9.]+):([0-9]+)" cfg.settings.daemon.api_bind;
  apiPort = if socket == null then 0 else lib.toInt (builtins.elemAt socket 1);
  tokenFile =
    if cfg.apiTokenFile == null then
      "${cfg.dataDir}/api-token"
    else
      "/run/credentials/torrentng.service/api-token";
  configFile = toml.generate "torrentng.toml" (
    lib.recursiveUpdate cfg.settings {
      daemon.session_dir = cfg.dataDir;
      auth.api_tokens_file = tokenFile;
    }
  );
in
{
  options.services.torrentng = {
    enable = lib.mkEnableOption "TorrentNG native BitTorrent server";
    package = lib.mkPackageOption pkgs "torrentng" { };
    webui = {
      enable = lib.mkEnableOption "the TorrentNG WebUI" // {
        default = true;
      };
      package = lib.mkPackageOption pkgs "torrentng-webui" { };
    };
    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/torrentng";
      description = "Persistent session directory, including database, metainfo and resume state.";
    };
    user = lib.mkOption {
      type = lib.types.str;
      default = "torrentng";
      description = "Account running the server.";
    };
    group = lib.mkOption {
      type = lib.types.str;
      default = "torrentng";
      description = "Group running the server.";
    };
    apiTokenFile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        External file with one API token per line, passed through systemd
        credentials. Null creates a private persistent token in dataDir.
      '';
    };
    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Open the configured peer TCP/UDP port.";
    };
    openRPCPort = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Open the configured API/WebUI HTTP TCP port.";
    };
    settings = lib.mkOption {
      default = { };
      description = "Non-secret TorrentNG TOML settings. Session directory and token file are managed by the module.";
      type = lib.types.submodule {
        freeformType = toml.type;
        options = {
          daemon.api_bind = lib.mkOption {
            type = lib.types.str;
            default = "127.0.0.1:9091";
            description = "HTTP socket in IP:port form; IPv6 addresses use brackets.";
          };
          network.listen_port = lib.mkOption {
            type = lib.types.port;
            default = 44444;
            description = "Incoming BitTorrent peer TCP/UDP port.";
          };
          storage.download_dir = lib.mkOption {
            type = lib.types.str;
            default = "${cfg.dataDir}/downloads";
            description = "Default payload directory.";
          };
        };
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = socket != null && apiPort > 0 && apiPort <= 65535;
        message = "services.torrentng.settings.daemon.api_bind must be an IP:port socket with a nonzero port.";
      }
      {
        assertion = lib.hasPrefix "/" cfg.dataDir && cfg.dataDir != "/";
        message = "services.torrentng.dataDir must be an absolute directory other than /.";
      }
      {
        assertion =
          !(cfg.settings ? auth.password)
          && !(cfg.settings ? auth.api_tokens)
          && !(cfg.settings ? auth.api_tokens_file);
        message = "Use services.torrentng.apiTokenFile for tokens and the WebUI for the local password; secrets must not enter the Nix store through settings.";
      }
      {
        assertion = !(cfg.settings ? daemon.session_dir);
        message = "Use services.torrentng.dataDir to select the session directory.";
      }
    ];

    users.users = lib.mkIf (cfg.user == "torrentng") {
      torrentng = {
        isSystemUser = true;
        inherit (cfg) group;
        home = cfg.dataDir;
      };
    };
    users.groups = lib.mkIf (cfg.group == "torrentng") { torrentng = { }; };

    systemd.tmpfiles.rules = [
      "d ${lib.escapeShellArg cfg.dataDir} 0700 ${cfg.user} ${cfg.group} - -"
      "d ${lib.escapeShellArg cfg.settings.storage.download_dir} 0770 ${cfg.user} ${cfg.group} - -"
    ];

    systemd.services.torrentng = {
      description = "TorrentNG native BitTorrent server";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      unitConfig.RequiresMountsFor = [
        cfg.dataDir
        cfg.settings.storage.download_dir
      ];
      environment = {
        TORRENTNGD_CONFIG = configFile;
      }
      // lib.optionalAttrs cfg.webui.enable {
        TNG_STATIC_DIR = cfg.webui.package;
      };
      preStart = lib.optionalString (cfg.apiTokenFile == null) ''
        if [ ! -e ${lib.escapeShellArg tokenFile} ]; then
          token_tmp=$(${pkgs.coreutils}/bin/mktemp ${lib.escapeShellArg "${cfg.dataDir}/.api-token.XXXXXX"})
          ${pkgs.openssl}/bin/openssl rand -hex 32 > "$token_tmp"
          ${pkgs.coreutils}/bin/mv "$token_tmp" ${lib.escapeShellArg tokenFile}
        fi
      '';
      serviceConfig = {
        User = cfg.user;
        Group = cfg.group;
        WorkingDirectory = cfg.dataDir;
        ExecStart = lib.getExe cfg.package;
        Restart = "on-failure";
        TimeoutStopSec = 60;
        UMask = "0077";
        LoadCredential = lib.optionals (cfg.apiTokenFile != null) [ "api-token:${cfg.apiTokenFile}" ];
      };
    };

    networking.firewall = {
      allowedTCPPorts =
        lib.optional cfg.openRPCPort apiPort
        ++ lib.optional cfg.openFirewall cfg.settings.network.listen_port;
      allowedUDPPorts = lib.optional cfg.openFirewall cfg.settings.network.listen_port;
    };
  };
}
