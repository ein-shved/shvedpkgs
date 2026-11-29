{ config, ... }:
{
  services.power-profiles-daemon.enable = config.hardware.isGraphic;
  services.udisks2.enable = config.hardware.isGraphic;
  services.upower.enable = config.hardware.isGraphic;
  services.speechd.enable = false;
}
