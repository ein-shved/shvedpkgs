{
  config,
  lib,
  ...
}:
let
  cfg = config.services.suboxide;
  domain = "music.shved.org";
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
        extraConfig.extraConfig = "deny all;";
        locations."/".upstreamPort = cfg.port;
      };
    };
  };
}
