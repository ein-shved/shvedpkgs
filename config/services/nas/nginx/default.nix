{ config, lib, ... }:
let
  domain = "home.shved.org";
  proxy = {
    upstreamPort = 9092;
  };
in
{
  config = lib.mkIf config.hardware.isNas {
    services.nginx.proxies.${domain} = {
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
      locations = {
        "= /auth" = proxy;
        "/auth/" = proxy;
      };
    };
    security.acme = {
      acceptTerms = true;
      certs.${domain} = {
        email = config.user.mail;
        dnsProvider = "cloudflare";
        environmentFile = config.age.secrets.cloudflare.path;
      };
    };
    users.users.nginx.extraGroups = [ "acme" ];
    networking.firewall.allowedTCPPorts = [
      80
      443
      8443
    ];
  };
}
