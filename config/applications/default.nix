{
  pkgs,
  ...
}:
{
  config = {
    environment.systemPackages = with pkgs; [
      ascii
      bash-completion
      killall
      psmisc
      screen
      tcpdump
      unzip
      wget
      zstd
    ];

    environment.graphicPackages = with pkgs; [
      cdrkit
      dconf
      element-desktop
      eog
      evince
      feishin
      fontconfig.lib
      gimp
      gnome-calculator
      hunspellDicts.en-us
      hunspellDicts.ru-ru
      libreoffice
      mpv
      pdftk
      pinta
      playerctl
      remmina
      telegram-desktop
      thunderbird
      xclip
      xdotool

      # Unavailable
      # discord
      # TODO(Shvedov) Disabled while swiching to 25.05. Enable it back
      # drawio
    ];

    environment.developmentPackages = with pkgs; [
      android-tools
      bear
      binutils
      dhcps
      docker
      dowork
      esp-config
      file
      gdb
      gh
      inotify-tools
      jq
      man
      man-pages
      man-pages-posix
      minicom
      niv
      nix-tree
      nixpkgs-review
      shunit2
      specd
      sshfs
      stdmanpages
      usbutils
    ];
  };
}
