{ lib }:
{ vm, backdoorText, packages ? [ ], scripts ? [ ] }:
let
  overlayOptions = lib.concatStringsSep "," [
    "lowerdir=/nix/.ro-store"
    "upperdir=/nix/store"
    "workdir=/nix/.work-store"
    "x-systemd.requires-mounts-for=/nix/.ro-store"
  ];
  prepareUnit = ''
    [Unit]
    Description=Prepare the disposable standalone HM test
    RequiresMountsFor=/nix/store /tmp/shared
    Before=backdoor.service nix-daemon.service

    [Service]
    Type=oneshot
    RemainAfterExit=yes
    ExecStart=/bin/bash /tmp/shared/hm-debian-prepare

    [Install]
    WantedBy=multi-user.target
  '';
in
vm.override (old: {
  user = (old.user or { }) // {
    name = "fixture";
    plain_text_passwd = "fixture-login";
    homedir = "/home/fixture";
    no_create_home = true;
  };
  packages = (old.packages or [ ]) ++ packages;
  scripts = [ ''
    set -eux
    install -d -m 0755 -o fixture -g fixture /home/fixture
    mkdir -p /nix/{.ro-store,.work-store} /tmp/shared
    printf '%s\n' 9pnet_virtio virtio_console overlay \
      > /etc/modules-load.d/nixostest.conf
    printf '%s %s %s %s 0 0\n' \
      nix-store /nix/.ro-store 9p \
      trans=virtio,version=9p2000.L,cache=loose,ro \
      overlay /nix/store overlay ${lib.escapeShellArg overlayOptions} \
      shared /tmp/shared 9p trans=virtio,version=9p2000.L \
      >> /etc/fstab
    cat > /etc/systemd/system/backdoor.service <<'EOF'
    ${backdoorText}
    EOF
    cat > /etc/systemd/system/hm-debian-prepare.service <<'EOF'
    ${prepareUnit}
    EOF
    mkdir -p /etc/systemd/system/nix-daemon.service.d
    cat > /etc/systemd/system/nix-daemon.service.d/fixture.conf <<'EOF'
    [Unit]
    Requires=hm-debian-prepare.service
    After=hm-debian-prepare.service
    EOF
    systemctl mask serial-getty@hvc0.service
    systemctl daemon-reload
    systemctl enable hm-debian-prepare.service backdoor.service
  '' ] ++ scripts ++ (old.scripts or [ ]);
})
