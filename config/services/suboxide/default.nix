{
  config,
  lib,
  ...
}:
let
  cfg = config.services.suboxide;
  domain = "music.shved.org";
  httpsEnabled = cfg.enable && config.services.nginx.enable;
in
{
  config = lib.mkIf config.hardware.isNas {
    services.suboxide = {
      enable = true;
      environmentFile = lib.mkDefault config.age.secrets.lastfm.path;
      user = config.services.navidrome.user;
      group = config.services.navidrome.group;
      dataDir = "${config.services.mediaStore}/suboxide";
      databasePath = "${cfg.dataDir}/suboxide.db";
      autoScan = true;
      listenAddress = "127.0.0.1";
    };
    services.feishin = lib.mkIf cfg.enable {
      enable = true;
      inherit domain;
      settings = {
        ANALYTICS_DISABLED = "true";
        PORTAL_URL = "https://home.shved.org/keys";
        SERVER_NAME = "Music";
        SERVER_TYPE = "subsonic";
        SERVER_URL = "https://${domain}";
        SERVER_LOCK = "true";
      };
      nginx = {
        enable = true;
        virtualHost = {
          forceSSL = true;
          useACMEHost = domain;
          listen = [
            {
              addr = "0.0.0.0";
              port = 443;
              ssl = true;
            }
            {
              addr = "0.0.0.0";
              port = 8443;
              ssl = true;
            }
            {
              addr = "0.0.0.0";
              port = 80;
              ssl = false;
            }
          ];
        };
      };
    };
    services.nginx.proxies = lib.mkIf cfg.enable {
      ${domain}.locations."/rest/".upstreamPort = cfg.port;
    };
    security.acme = lib.mkIf httpsEnabled {
      acceptTerms = true;
      certs.${domain} = {
        email = config.user.mail;
        dnsProvider = "cloudflare";
        environmentFile = config.age.secrets.cloudflare.path;
      };
    };
    users.users = lib.mkIf httpsEnabled {
      nginx.extraGroups = [ "acme" ];
    };
    networking.firewall.allowedTCPPorts = lib.mkIf httpsEnabled [
      80
      443
      8443
    ];
  };
}
