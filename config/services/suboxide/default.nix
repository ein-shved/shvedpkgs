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
      user = config.services.navidrome.user;
      group = config.services.navidrome.group;
      dataDir = "${config.services.mediaStore}/suboxide";
      databasePath = "${cfg.dataDir}/suboxide.db";
      autoScan = true;
      listenAddress = "127.0.0.1";
    };
    services.nginx.proxies = lib.mkIf cfg.enable {
      ${domain} = {
        extraConfig = {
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
        locations."/".upstreamPort = cfg.port;
      };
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
