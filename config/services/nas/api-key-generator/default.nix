{
  config,
  lib,
  ...
}:
let
  cfg = config.services.api-key-generator;
  authelia = config.services.authelia.instances.nas;
  suboxide = config.services.suboxide;
  domain = "home.shved.org";
  proxy = {
    upstreamPort = cfg.port;
    extraConfig.extraConfig = ''
      auth_request /internal/authelia/authz;
      auth_request_set $redirection_url $upstream_http_location;
      error_page 401 =302 $redirection_url;
    '';
  };
in
{
  config = lib.mkIf config.hardware.isNas {
    services.api-key-generator = {
      enable = true;
      baseUrl = "https://${domain}/keys";
      issuer = "https://${domain}/auth";
      clientId = "api-key-generator";
      clientSecretFile = "${authelia.secrets.generate.oidcClients.${cfg.clientId}}/secret";
      suboxideDatabase = suboxide.databasePath;
      inherit (suboxide) user group;
    };

    networking.hosts."127.0.0.1" = [ domain ];
    services.nginx.proxies.${domain}.locations = {
      "= /keys" = proxy;
      "/keys/" = proxy;
      "= /keys/suboxide/auto-key".upstreamPort = cfg.port;
      "= /keys/auth/login".upstreamPort = cfg.port;
      "= /keys/auth/callback".upstreamPort = cfg.port;
      "= /keys/auth/logout".upstreamPort = cfg.port;
      "= /internal/authelia/authz" = {
        upstreamPort = 9092;
        extraConfig = {
          proxyPass = "http://127.0.0.1:9092/auth/api/authz/auth-request";
          proxyWebsockets = false;
          extraConfig = ''
            internal;
            proxy_pass_request_body off;
            proxy_set_header Content-Length "";
            proxy_set_header Connection "";
            proxy_set_header X-Original-Method $request_method;
            proxy_set_header X-Original-URL $scheme://$http_host$request_uri;
          '';
        };
      };
    };

    systemd.services.api-key-generator = {
      environment.SUBOXIDE_ORIGINS = "https://music.shved.org,https://music.shved.org:8443";
      after = [
        "nginx.service"
        "authelia-nas.service"
        "suboxide.service"
      ];
      requires = [
        "nginx.service"
        "authelia-nas.service"
        "suboxide.service"
      ];
    };
  };
}
