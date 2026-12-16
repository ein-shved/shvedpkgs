{
  lib,
  callPackage,
  fetchurl,
  writeText,
  runCommand,
  closureInfo,
  cdrkit,
  writeShellApplication,
  coreutils,
  util-linux,
  nix,
  qemu,
  name ? "debian-vm",
  hostname ? "debian",
  user ? { },
  packages ? [ ],
  scripts ? [ ],
}:
let
  metadata = builtins.fromJSON (builtins.readFile ./debian13.json);
  baseImage = fetchurl {
    url = metadata.base.url;
    hash = metadata.base.hash;
  };
  account = {
    name = "user";
    groups = [ "sudo" ];
    shell = "/bin/bash";
    lock_passwd = false;
    sudo = false;
  }
  //
    lib.optionalAttrs
      (!(user ? passwd || user ? hashed_passwd || user ? plain_text_passwd))
      {
        plain_text_passwd = "user";
      }
  // user;
  requested = [
    "nix-bin"
    "nix-setup-systemd"
    "sudo"
  ]
  ++ packages;
  packageRepository = callPackage ./apt {
    inherit baseImage metadata;
    packages = requested;
  };
  scriptFiles = lib.imap0 (
    number: script: writeText "debian-prepare-${toString number}" script
  ) scripts;
  scriptClosure = closureInfo { rootPaths = scriptFiles; };
  preparation = lib.concatMapStringsSep "\n" (
    script: "/bin/bash -e -o pipefail ${script}"
  ) scriptFiles;
  aptDirectory = "/var/lib/debian-image";
  media = "/media/debian-build-seed";
  buildStore = "/media/debian-build-store";
  cloudConfig = {
    inherit hostname;
    manage_etc_hosts = true;
    users = [ account ];
    chpasswd.expire = false;
    ssh_pwauth = true;
    package_update = false;
    package_upgrade = false;
    growpart = {
      mode = "auto";
      devices = [ "/" ];
    };
    resize_rootfs = true;
    swap = {
      filename = "/swapfile";
      size = "4G";
      maxsize = "4G";
    };
    bootcmd = [
      [
        "mkdir"
        "-p"
        media
      ]
      [
        "mount"
        "-t"
        "iso9660"
        "-o"
        "ro"
        "/dev/vdb"
        media
      ]
    ];
    write_files = [
      {
        path = "${aptDirectory}/apt.conf";
        content = ''
          Dir::Etc "${aptDirectory}/etc";
          Dir::Etc::main "apt.conf";
          Dir::Etc::parts "apt.conf.d";
          Dir::Etc::sourcelist "sources.list";
          Dir::Etc::sourceparts "sources.list.d";
          Dir::State::lists "${aptDirectory}/lists";
          Dir::State::status "/var/lib/dpkg/status";
          Dir::Cache::archives "${aptDirectory}/archives";
          APT::Install-Recommends "true";
          Acquire::Languages "none";
        '';
      }
      {
        path = "${aptDirectory}/etc/sources.list";
        content = "deb [trusted=yes] file:${media} ./\n";
      }
      {
        path = "/etc/nix/nix.conf";
        content = ''
          sandbox = true
          build-users-group = nixbld
          experimental-features = nix-command flakes
          max-jobs = 1
          cores = 2
        '';
      }
    ];
    runcmd = [
      [
        "/bin/bash"
        "-ec"
        ''
          export DEBIAN_FRONTEND=noninteractive
          export APT_CONFIG=${aptDirectory}/apt.conf
          mkdir -p ${aptDirectory}/{lists,archives}/partial \
            ${aptDirectory}/etc/{apt.conf.d,sources.list.d,preferences.d}
          policy=/usr/sbin/policy-rc.d
          if [[ -e "$policy" ]]; then
            cp -a "$policy" ${aptDirectory}/policy-rc.d
          fi
          restore_policy() {
            rm -f "$policy"
            if [[ -e ${aptDirectory}/policy-rc.d ]]; then
              cp -a ${aptDirectory}/policy-rc.d "$policy"
            fi
          }
          trap restore_policy EXIT
          printf '#!/bin/sh\nexit 101\n' > "$policy"
          chmod 0755 "$policy"
          apt-get update
          apt-get --assume-yes --no-remove \
            --option=Dpkg::Options::=--force-confold \
            install ${lib.escapeShellArgs requested}
          restore_policy
          trap - EXIT
          unset APT_CONFIG
          usermod -aG nix-users ${lib.escapeShellArg account.name}
          nix-store --init
          systemctl enable --now nix-daemon.service
          ${lib.optionalString (scriptFiles != [ ]) ''
            mkdir -p ${buildStore}
            modprobe 9pnet_virtio
            mount -t 9p -o trans=virtio,version=9p2000.L,cache=loose,ro \
              build-store ${buildStore}
            closure=${scriptClosure}
            closure=${buildStore}/''${closure##*/}
            while IFS= read -r path; do
              cp -a --reflink=auto "${buildStore}/''${path##*/}" "$path"
            done < "$closure/store-paths"
            nix-store --load-db < "$closure/registration"
            umount ${buildStore}
            rmdir ${buildStore}
          ''}
          ${preparation}
          runuser -u ${lib.escapeShellArg account.name} -- \
            nix store ping --store daemon
          dpkg-query -W ${lib.escapeShellArgs requested}
          rm -rf ${aptDirectory}
          umount ${media}
          rmdir ${media}
          touch /etc/cloud/cloud-init.disabled
          cloud-init clean --logs --seed
          fstrim /
          sync
          echo DEBIAN_IMAGE_READY > /dev/ttyS0
        ''
      ]
    ];
    power_state = {
      mode = "poweroff";
      delay = "now";
      timeout = 60;
      condition = true;
    };
  };
  userData = writeText "user-data" ''
    #cloud-config
    ${builtins.toJSON cloudConfig}
  '';
  metaData = writeText "meta-data" (
    builtins.toJSON {
      instance-id = "shvedpkgs-${name}-image";
      local-hostname = hostname;
    }
  );
  seed =
    runCommand "${name}-build-seed.iso"
      {
        nativeBuildInputs = [ cdrkit ];
      }
      ''
        mkdir -p iso/pool
        cp ${packageRepository}/Packages iso/Packages
        cp -L ${packageRepository}/pool/* iso/pool/
        cp ${userData} iso/user-data
        cp ${metaData} iso/meta-data
        genisoimage -output "$out" -volid cidata -joliet -rock iso
      '';
  image =
    runCommand "${name}.qcow2"
      {
        nativeBuildInputs = [ qemu ];
        requiredSystemFeatures = [ "nixos-test" ];
      }
      ''
        cp --reflink=auto ${baseImage} disk.qcow2
        chmod u+w disk.qcow2
        qemu-img resize disk.qcow2 64G
        storeShare=local,path=/nix/store,mount_tag=build-store
        storeShare+=,security_model=none,readonly=on
        storeArgs=()
        ${lib.optionalString (scriptFiles != [ ]) ''
          storeArgs=(-virtfs "$storeShare")
        ''}
        result=0
        set -o pipefail
        timeout --kill-after=30 3600 qemu-system-x86_64 \
          -machine q35,accel=kvm:tcg -cpu max -smp 2 -m 2048 \
          -drive file=disk.qcow2,if=virtio,format=qcow2,discard=unmap \
          -drive file=${seed},if=virtio,format=raw,readonly=on \
          "''${storeArgs[@]}" \
          -nic none -display none -serial stdio -no-reboot \
          | tee console.log || result=$?
        test "$result" -eq 0
        grep -q '^DEBIAN_IMAGE_READY' console.log
        qemu-img convert -f qcow2 -O qcow2 disk.qcow2 "$out"
      '';
in
writeShellApplication {
  inherit name;
  runtimeInputs = [
    coreutils
    util-linux
    nix
    qemu
  ];
  passthru = { inherit image packageRepository; };
  text = ''
    stateBase="''${XDG_STATE_HOME:-$HOME/.local/state}"
    state="''${DEBIAN_VM_STATE:-$stateBase/shvedpkgs/${name}}"
    mkdir -p "$state"
    state="$(realpath "$state")"
    exec 9>"$state/lock"
    if ! flock -n 9; then
      echo "This Debian VM is already running: $state" >&2
      exit 1
    fi
    disk="$state/disk.qcow2"
    if [[ ! -e "$disk" ]]; then
      nix-store --add-root "$state/base-image" --indirect \
        --realise ${image} > /dev/null
      qemu-img create -f qcow2 -F qcow2 -b "$state/base-image" "$disk"
    fi
    echo "Debian VM: $state"
    echo ${lib.escapeShellArg "Login: ${account.name}"}
    ${lib.optionalString (account ? plain_text_passwd) ''
      echo ${lib.escapeShellArg "Password: ${account.plain_text_passwd}"}
    ''}
    echo ${lib.escapeShellArg "SSH: ssh -p 2222 ${account.name}@127.0.0.1"}
    exec qemu-system-x86_64 \
      -name ${lib.escapeShellArg name} \
      -machine q35,accel=kvm -cpu host -smp 2 -m 3072 \
      -drive file="$disk",if=virtio,format=qcow2,discard=unmap \
      -vga none -device virtio-vga-gl -display gtk,gl=on \
      -device qemu-xhci -device usb-tablet -device virtio-rng-pci \
      -netdev user,id=net0,hostfwd=tcp:127.0.0.1:2222-:22 \
      -device virtio-net-pci,netdev=net0 \
      -serial file:"$state/console.log" \
      "$@"
  '';
  meta = {
    description = "Customizable prepared Debian VM with native Nix";
    mainProgram = name;
    platforms = [ "x86_64-linux" ];
  };
}
