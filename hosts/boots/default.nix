let
  common = {
    user.name = "nixos";
    home.enable = true;
    system.stateVersion = "26.05";
  };
in
{
  bootWork = {
    configs = [
      common
      {
        hardware.isGraphic = true;
        hardware.isDevelopment = true;
        hardware.bluetooth.enable = true;
      }
    ];
  };
  bootGaming = {
    configs = [
      common
      {
        hardware.isGraphic = true;
        hardware.isDevelopment = true;
        hardware.bluetooth.enable = true;
        services.xserver.videoDrivers = [ "nvidia" ];
        hardware.nvidia = {
          modesetting.enable = true;
          open = false;
          nvidiaSettings = true;
        };
        environment = {
          printing3d.enable = true;
          gaming.enable = true;
        };
      }
    ];
  };
  bootServer = {
    configs = [
      common
      {
        # hardware.isNas = true; # TODO
        services.gerrit.serverId = "24247d56-4f56-473f-99f0-6680a185b369";
      }
    ];
  };
}
