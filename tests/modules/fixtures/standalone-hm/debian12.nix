{ lib, pkgs }:
{ backdoorUnit }:
let
  lock = builtins.fromJSON (builtins.readFile ./debian12-packages.json);
  image = pkgs.fetchurl {
    name = "debian-12-generic-amd64-20261117-2665.qcow2";
    url = lock.base.url;
    hash = lock.base.hash;
  };
  debs = pkgs.linkFarm "debian12-home-prerequisite-debs" (
    map (package: {
      name = builtins.baseNameOf package.url;
      path = pkgs.fetchurl {
        inherit (package) url sha256;
      };
    }) lock.packages
  );
  prerequisites =
    pkgs.runCommand "debian12-home-prerequisites"
      {
        nativeBuildInputs = [ pkgs.dpkg ];
      }
      ''
        mkdir -p "$out/pool"
        for package in ${debs}/*.deb; do
          ln -s "$package" "$out/pool/$(basename "$package")"
        done
        cd "$out"
        dpkg-scanpackages --multiversion pool /dev/null > Packages
      '';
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
  aptDirectory = "/var/lib/hm-debian-bootstrap/apt";
  bootstrap = ''
    set -eux
    export DEBIAN_FRONTEND=noninteractive
    install -D -m 0644 ${backdoorUnit}/backdoor.service /etc/systemd/system/backdoor.service
    systemctl daemon-reload
    export APT_CONFIG=${aptDirectory}/isolated.conf
    apt-get update
    apt-get --assume-yes --no-install-recommends --no-remove install ${lib.escapeShellArgs lock.requested}
    useradd -M -G nix-users -d /home/fixture -s /bin/bash fixture
    # Public disposable fixture credentials, never deployment passwords.
    echo fixture:fixture-login | chpasswd
    install -d -m 0755 -o fixture -g fixture /home/fixture
    pam-auth-update --package
    # Debian's package profile manages password changes; console login also
    # needs the normal authentication/session integration from README.Debian.
    cat >> /etc/pam.d/login <<'EOF'
    auth optional pam_gnome_keyring.so
    session optional pam_gnome_keyring.so auto_start
    EOF
    fallocate -l 1G /swapfile
    chmod 0600 /swapfile
    mkswap /swapfile
    swapon /swapfile
    echo '/swapfile none swap sw 0 0' >> /etc/fstab
    systemctl enable hm-debian-prepare.service backdoor.service
    systemctl start hm-debian-prepare.service backdoor.service
  '';
  cloudConfig = {
    package_update = false;
    package_upgrade = false;
    growpart = {
      mode = "auto";
      devices = [ "/" ];
    };
    resize_rootfs = true;
    bootcmd = [
      [
        "mkdir"
        "-p"
        "/nix/.ro-store"
        "/nix/.rw-store"
        "/nix/.work-store"
        "/nix/store"
        "/tmp/shared"
      ]
      [
        "mkdir"
        "-p"
        "${aptDirectory}/etc/apt.conf.d"
        "${aptDirectory}/etc/preferences.d"
        "${aptDirectory}/etc/sources.list.d"
        "${aptDirectory}/lists/partial"
        "${aptDirectory}/archives/partial"
      ]
      [
        "modprobe"
        "9pnet_virtio"
      ]
      [
        "modprobe"
        "virtio_console"
      ]
      [
        "modprobe"
        "overlay"
      ]
    ];
    mounts = [
      [
        "nix-store"
        "/nix/.ro-store"
        "9p"
        "trans=virtio,version=9p2000.L,cache=loose,ro"
        "0"
        "0"
      ]
      [
        "overlay"
        "/nix/store"
        "overlay"
        "lowerdir=/nix/.ro-store,upperdir=/nix/.rw-store,workdir=/nix/.work-store,x-systemd.requires-mounts-for=/nix/.ro-store"
        "0"
        "0"
      ]
      [
        "shared"
        "/tmp/shared"
        "9p"
        "trans=virtio,version=9p2000.L"
        "0"
        "0"
      ]
    ];
    write_files = [
      {
        path = "/etc/modules-load.d/nixostest.conf";
        content = "9pnet_virtio\nvirtio_console\noverlay\n";
      }
      {
        path = "/etc/systemd/system/hm-debian-prepare.service";
        content = prepareUnit;
      }
      {
        path = "/etc/systemd/system/nix-daemon.service.d/fixture.conf";
        content = ''
          [Unit]
          Requires=hm-debian-prepare.service
          After=hm-debian-prepare.service
        '';
      }
      {
        path = "${aptDirectory}/isolated.conf";
        content = ''
          Dir::Etc "${aptDirectory}/etc";
          Dir::Etc::main "apt.conf";
          Dir::Etc::parts "apt.conf.d";
          Dir::Etc::sourcelist "sources.list";
          Dir::Etc::sourceparts "sources.list.d";
          Dir::State::lists "${aptDirectory}/lists";
          Dir::State::status "/var/lib/dpkg/status";
          Dir::Cache::archives "${aptDirectory}/archives";
          Acquire::Languages "none";
        '';
      }
      {
        path = "${aptDirectory}/etc/apt.conf";
        content = "";
      }
      {
        path = "${aptDirectory}/etc/sources.list";
        content = "deb [trusted=yes] file:${prerequisites} ./\n";
      }
      {
        path = "/usr/local/sbin/hm-debian-bootstrap";
        permissions = "0755";
        content = bootstrap;
      }
    ];
    runcmd = [
      [
        "/bin/bash"
        "/usr/local/sbin/hm-debian-bootstrap"
      ]
    ];
  };
  userData = pkgs.writeText "user-data" ("#cloud-config\n" + builtins.toJSON cloudConfig);
  metaData = pkgs.writeText "meta-data" ''
    instance-id: standalone-hm-debian12
    local-hostname: machine
  '';
  seed =
    pkgs.runCommand "debian12-home-seed.iso"
      {
        nativeBuildInputs = [ pkgs.cdrkit ];
      }
      ''
        cp ${userData} user-data
        cp ${metaData} meta-data
        genisoimage -output "$out" -volid cidata -joliet -rock user-data meta-data
      '';
in
{
  inherit image prerequisites seed;
}
