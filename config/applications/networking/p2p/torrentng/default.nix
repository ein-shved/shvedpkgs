{
  config,
  options,
  lib,
  ...
}:
let
  cfg = config.services.torrentng;
in
{
  services.torrentng = {
    enable = config.home.enable && options.user.name.isDefined && !config.kl.domain.enable;
    user = config.user.name;
    settings.storage.download_dir = config.services.mediaStore;
    settings.daemon.api_bind = if config.hardware.isNas then "0.0.0.0:9091" else "127.0.0.1:9091";
    openFirewall = config.hardware.isNas;
    openRPCPort = config.hardware.isNas;
  };

  user.extraGroups = lib.mkIf cfg.enable [ cfg.group ];
}
