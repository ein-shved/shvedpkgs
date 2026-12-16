{
  config,
  lib,
  specialArgs,
  ...
}:
let
  host = config.networking.hostName;
  account = {
    name = config.user.name;
    homedir = config.user.home;
  };
  home = config.hm;
  helpers = lib.optionals
    ((home.home.bootstrap.enable or false)
      && home.home.bootstrap.debianIntegration)
    [ "swaylock" "fuse3" ];
  activate = ''
    set -eu
    grant="$(mktemp /etc/sudoers.d/hm-image-XXXXXXXX)"
    trap 'rm -f -- "$grant"' EXIT
    printf '%s ALL=(root) NOPASSWD: ALL\n' \
      ${lib.escapeShellArg account.name} > "$grant"
    chmod 0440 "$grant"
    uid="$(id -u ${lib.escapeShellArg account.name})"
    systemctl start "user@$uid.service"
    cd ${lib.escapeShellArg account.homedir}
    runuser -u ${lib.escapeShellArg account.name} -- env \
      HOME_MANAGER_BACKUP_EXT=before-hm \
      XDG_RUNTIME_DIR="/run/user/$uid" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
      ${home.home.activationPackage}/activate
    rm -f -- "$grant"
    trap - EXIT
  '';
in
{
  config = lib.mkIf (specialArgs ? standaloneHome) {
    nixpkgs.overlays = [
      (_: previous: {
        debian-vm = previous.debian-vm.override (old: {
          name = "${host}-debian-vm";
          hostname = host;
          user = (old.user or { }) // account;
        });
        debian-gnome-vm = previous.debian-gnome-vm.override (old: {
          name = "${host}-debian-gnome-vm";
          hostname = host;
          user = (old.user or { }) // account;
        });
        debian-hm-vm = previous.debian-vm.override (old: {
          name = "${host}-debian-hm-vm";
          hostname = host;
          user = (old.user or { }) // account;
          packages = (old.packages or [ ])
            ++ [ "dbus-user-session" ] ++ helpers;
          scripts = (old.scripts or [ ]) ++ [ activate ];
        });
        debian-gnome-hm-vm = previous.debian-gnome-vm.override (old: {
          name = "${host}-debian-gnome-hm-vm";
          hostname = host;
          user = (old.user or { }) // account;
          packages = (old.packages or [ ])
            ++ [ "dbus-user-session" ] ++ helpers;
          scripts = (old.scripts or [ ]) ++ [ activate ];
        });
      })
    ];
  };
}
