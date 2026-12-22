{
  hardware.monitors = {
    eDP-1 = {
      resolution = "1920x1080";
      position = "0x0";
      scale = "1";
      wallpaper = ./wallpapers/Demeter.jpg;
    };
    default = {
      position = "auto-right";
      wallpaper = ./wallpapers/RoR2.jpg;
    };
    # Found out that description of this monitor changes
    "XMI Mi Monitor 0000000000000" = {
      resolution = "3440x1440";
      position = "-760x1080";
      scale = "1";
      wallpaper = ./wallpapers/OuterWilds.png;
      aliases = [
        "Xiaomi Corporation Mi Monitor 0000000000000"
        "Xiaomi Corporation - Mi Monitor - DP-1"
      ];
    };
    "Microstep MSI MP275QPDG PC8M015700072" = {
      resolution = "2560x1440";
      position = "1920x0";
      scale = "1";
      wallpaper = ./wallpapers/Observation1.jpeg;
    };
    "Microstep MSI MP275QPDG PC8M055A00195" = {
      resolution = "2560x1440";
      position = "4480x0";
      scale = "1";
      wallpaper = ./wallpapers/Observation2.jpeg;
    };
  };
}
