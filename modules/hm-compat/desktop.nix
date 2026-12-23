{
  config,
  osConfig,
  lib,
  pkgs,
  ...
}:
let
  cfg = osConfig.programs.niri;
  portal = osConfig.xdg.portal;
  gtkPortal = osConfig.systemd.user.services.xdg-desktop-portal-gtk or null;
  applet = osConfig.systemd.user.services.nm-applet;
  appletEnvironment = lib.filterAttrs (_: value: value != null) applet.environment;
in
{
  home.packages =
    lib.optionals osConfig.fonts.fontconfig.enable osConfig.fonts.packages
    ++ lib.optional osConfig.xdg.icons.enable pkgs.hicolor-icon-theme
    ++ lib.optional osConfig.xdg.sounds.enable pkgs.sound-theme-freedesktop
    # Unprivileged FUSE mounts need the distribution's privileged helper.
    ++ lib.optional config.xdg.portal.enable (
      lib.hiPrio (pkgs.writeShellScriptBin "fusermount3" ''
        exec /usr/bin/fusermount3 "$@"
      '')
    );

  fonts.fontconfig.enable = osConfig.fonts.fontconfig.enable;
  qt = lib.mkIf osConfig.qt.enable {
    enable = true;
    platformTheme.name = osConfig.qt.platformTheme;
    style.name = osConfig.qt.style;
  };
  programs.niri = lib.mkIf cfg.enable {
    enable = true;
    package = cfg.package;
  };
  # The distribution's PAM session starts and unlocks this provider.
  services.gnome-keyring.enable = lib.mkIf cfg.enable (lib.mkForce false);
  services.polkit-gnome.enable = cfg.enable;
  services.blueman-applet.enable = lib.mkDefault (
    osConfig.hardware.isGraphic && osConfig.services.blueman.enable
  );
  # Blueman's D-Bus entry needs this unit; HM imports package units from share.
  xdg.configFile."systemd/user/blueman-manager.service" =
    lib.mkIf config.services.blueman-applet.enable {
      source = "${config.services.blueman-applet.package}/lib/systemd/user/blueman-manager.service";
    };
  systemd.user.services.nm-applet = lib.mkIf osConfig.programs.nm-applet.enable {
    Unit = applet.unitConfig;
    Service = applet.serviceConfig // lib.optionalAttrs (appletEnvironment != { }) {
      Environment = lib.mapAttrsToList (
        name: value: lib.escapeShellArg "${name}=${value}"
      ) appletEnvironment;
    };
    Install.WantedBy = applet.wantedBy;
  };
  xdg.portal = lib.mkIf portal.enable {
    inherit (portal)
      enable
      config
      configPackages
      xdgOpenUsePortal
      extraPortals
      ;
  };
  systemd.user.packages =
    lib.optionals cfg.enable [ cfg.package ]
    ++ lib.optionals portal.enable ([ pkgs.xdg-desktop-portal ] ++ portal.extraPortals);
  xdg.configFile."systemd/user/xdg-desktop-portal-gtk.service.d/session.conf" =
    lib.mkIf (portal.enable && gtkPortal != null && gtkPortal.after != [ ])
      {
        text = ''
          [Unit]
          After=${lib.concatStringsSep " " gtkPortal.after}
        '';
      };
}
