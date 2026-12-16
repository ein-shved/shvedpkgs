{
  lib,
  extensions,
  pkgs,
  testers,
  nixos-cli,
  fresh ? false,
}:
let
  project =
    name:
    lib.mkExtendableSystems {
      defaultSystem = pkgs.stdenv.hostPlatform.system;
      modules = extensions.modules;
      homes = {
        hmModules = [
          ../../modules/hm.nix
          extensions.flake-inputs.niri-flake.homeModules.niri
        ];
        hosts.${name}.configs = [
          {
            user.name = "fixture";
            networking.hostName = "machine";
            system.stateVersion = "26.05";
            programs.nixos-cli = {
              enable = true;
              useSudo = false;
              askSudoPassword = false;
            };
            hm = {
              home.bootstrap.enable = true;
              home.bootstrap.debianIntegration = true;
              home.emptyActivationPath = false;
              targets.genericLinux.gpu.enable = true;
              programs.bash.enable = true;
              systemd.user.systemctlPath = "/usr/bin/systemctl";
              home.file.".deployment-generation".text = if name == "work" then "A\n" else "B\n";
            };
          }
        ];
      };
    } { validationModules = [ ]; };
  # Separate sources provide two real generations of the same native home key.
  work = (project "work").homeConfigurations."fixture@machine";
  alternate = (project "alternate").homeConfigurations."fixture@machine";
  bootstrap = nixos-cli.override {
    catalog = pkgs.writeText "bootstrap-home-catalog.json" (
      builtins.toJSON {
        work = {
          kind = "home";
          use_sudo = false;
          ask_sudo_password = false;
        };
      }
    );
  };
  # Offline fixture projection of genuine native activation and news outputs.
  # The stock Home Manager CLI consumes both; no config values are fabricated.
  source =
    home:
    pkgs.writeTextDir "flake.nix" ''
      {
        inputs.generation = {
          url = "path:${home.activationPackage}";
          flake = false;
        };
        inputs.news = {
          url = "path:${home.config.news.json.output}";
          flake = false;
        };
        outputs = { self, generation, news }: {
          homeConfigurations."fixture@machine" = {
            activationPackage = generation.outPath;
            config.news.json.output = news.outPath;
          };
        };
      }
    '';
  workSource = source work;
  alternateSource = source alternate;
  python = pkgs.python3.withPackages (p: [ p.pexpect ]);
  passwordDriver = pkgs.writeText "home-deployment-password.py" ''
    import pexpect
    import sys

    password, expected, *argv = sys.argv[1:]
    child = pexpect.spawn(argv[0], argv[1:], encoding="utf-8", timeout=180)
    child.logfile_read = sys.stdout
    child.expect(r"\[sudo\] password for fixture:")
    child.sendline(password)
    child.expect(pexpect.EOF)
    child.close()
    if expected == "success":
        assert child.exitstatus == 0, (child.exitstatus, child.signalstatus)
    else:
        assert child.exitstatus is not None and child.exitstatus != 0
  '';
  helperRepository =
    (work.pkgs.debian-vm.override (old: {
      packages = (old.packages or [ ]) ++ [
        "swaylock"
        "fuse3"
      ];
    })).packageRepository;
  registration = pkgs.closureInfo {
    rootPaths = [
      work.activationPackage
      alternate.activationPackage
      work.config.news.json.output
      alternate.config.news.json.output
      bootstrap
      workSource
      alternateSource
      python
      passwordDriver
    ]
    ++ lib.optional fresh helperRepository;
  };
  prepare = pkgs.writeShellScript "prepare-debian-home-deployment" ''
    set -eux
    if [[ ! -e /var/lib/hm-deployment-ready ]]; then
      /usr/bin/nix-store --load-db < ${registration}/registration
      mkdir -p /home/fixture/.config/home-manager
      cp ${workSource}/flake.nix /home/fixture/.config/home-manager/flake.nix
      mkdir -p /home/fixture/alternate
      cp ${alternateSource}/flake.nix /home/fixture/alternate/flake.nix
      chown -R fixture:fixture /home/fixture
      mkdir -p /etc/sudoers.d
      echo 'Defaults:fixture logfile="/var/log/hm-deployment-sudo.log"' \
        > /etc/sudoers.d/hm-deployment
      echo 'fixture ALL=(root) NOPASSWD: /bin/false' \
        >> /etc/sudoers.d/hm-deployment
      chmod 0440 /etc/sudoers.d/hm-deployment
      printf '\nexperimental-features = nix-command flakes\nsubstituters =\n' \
        >> /etc/nix/nix.conf
      touch /var/lib/hm-deployment-ready
    fi
    touch /run/hm-deployment-ready
  '';
  makeDebian = import ../modules/fixtures/standalone-hm/debian.nix {
    inherit lib;
  };
  gpu = work.config.targets.genericLinux.gpu;
  installed = lib.findFirst (
    p: (p.pname or "") == "nixos-cli"
  ) (throw "CLI not installed") work.config.home.packages;
in
testers.runNixOSTest {
  name = "nixos-cli-home${lib.optionalString fresh "-first-deployment"}";
  nodes.machine =
    { config, ... }:
    let
      debian = makeDebian {
        vm = if fresh then work.pkgs.debian-vm else work.pkgs.debian-hm-vm;
        backdoorText = config.systemd.units."backdoor.service".text;
        scripts = lib.optional fresh ''
          rm -f /etc/apt/sources.list
          rm -f /etc/apt/sources.list.d/*
          printf '%s\n' \
            'deb [trusted=yes] file:${helperRepository} ./' \
            > /etc/apt/sources.list
        '';
      };
    in
    {
      virtualisation = {
        fileSystems."/" = {
          device = "/dev/vda1";
          fsType = "ext4";
        };
        memorySize = 1536;
        cores = 1;
        directBoot.enable = false;
        useDefaultFilesystems = false;
        diskImage = "debian.qcow2";
        mountHostNixStore = true;
        qemu.forceAccel = false;
        additionalPaths = [
          registration
          workSource
          alternateSource
          bootstrap
        ]
        ++ lib.optional fresh helperRepository;
      };
      systemd.services.backdoor.unitConfig.RequiresMountsFor = [ "/nix/store" ];
      systemd.services.backdoor.requires = [ "hm-debian-prepare.service" ];
      systemd.services.backdoor.after = [ "hm-debian-prepare.service" ];
      system.build.debianTestImage = debian.image;
    };
  testScript =
    { nodes }:
    ''
      import shlex
      import shutil
      import subprocess

      subprocess.run([
          "${pkgs.qemu}/bin/qemu-img", "create", "-f", "qcow2", "-F", "qcow2",
          "-b", "${nodes.machine.system.build.debianTestImage}",
          str(machine.state_dir / "debian.qcow2"),
      ], check=True)
      shutil.copyfile("${prepare}", machine.shared_dir / "hm-debian-prepare")
      start_all()
      machine.wait_until_succeeds(
          "test -e /run/hm-deployment-ready", timeout=900
      )
      machine.wait_for_unit("nix-daemon.socket")
      machine.succeed(". /etc/os-release; test \"$ID:$VERSION_ID\" = debian:13")

      def user(command):
          return "su - fixture -c " + shlex.quote(command) + " 2>&1"

      def allow_setup(allow):
          policy = (
              'Defaults:fixture logfile="/var/log/hm-deployment-sudo.log",'
              'timestamp_timeout=0,passwd_tries=1\n'
          )
          policy += (
              "fixture ALL=(root) NOPASSWD: "
              + ("ALL" if allow else "/bin/false") + "\n"
          )
          machine.succeed(
              "printf %s " + shlex.quote(policy)
              + " > /etc/sudoers.d/hm-deployment"
          )

      bare = "${bootstrap}/bin/nixos"
      source = "--flake /home/fixture/.config/home-manager"
      alternate_source = "--flake /home/fixture/alternate#fixture@machine"
      build = user(bare + " work build " + source)
      switch = user(bare + " work switch " + source)
      fresh = ${if fresh then "True" else "False"}
      if fresh:
          machine.succeed(
              "test ! -e /home/fixture/.deployment-generation",
              "test ! -e /run/opengl-driver",
              "test ! -e /etc/tmpfiles.d/non-nixos-gpu.conf",
              "test ! -x /usr/bin/swaylock",
              "test ! -x /usr/bin/fusermount3",
          )
      else:
          assert machine.succeed(
              "cat /home/fixture/.deployment-generation"
          ).strip() == "A"
          machine.succeed("test -L /run/opengl-driver")
      machine.succeed(build, timeout=180)
      machine.succeed(
          user("DRY_RUN=1 " + bare + " work switch " + source), timeout=180
      )
      machine.succeed(user(bare + " --help"))
      machine.succeed(user(
          "NIXOS_CLI_COMPLETE=bash " + bare + " 1 nixos " + shlex.quote("")
      ))
      if fresh:
          machine.succeed(
              "test ! -e /home/fixture/.deployment-generation",
              "test ! -e /run/opengl-driver",
              "test ! -e /etc/tmpfiles.d/non-nixos-gpu.conf",
          )
      else:
          assert machine.succeed(
              "cat /home/fixture/.deployment-generation"
          ).strip() == "A"
          machine.succeed(
              "rm ${gpu.nixStateDirectory}/gcroots/non-nixos-gpu.conf"
          )
      machine.fail(switch, timeout=180)
      if fresh:
          machine.succeed("test ! -e /home/fixture/.deployment-generation")
      else:
          assert machine.succeed(
              "cat /home/fixture/.deployment-generation"
          ).strip() == "A"

      allow_setup(True)
      machine.succeed(switch, timeout=180)
      assert (
          machine.succeed("cat /home/fixture/.deployment-generation").strip()
          == "A"
      )
      machine.succeed(
          "test $(stat -c %U /home/fixture/.deployment-generation) = fixture"
      )
      assert (
          machine.succeed("readlink /run/opengl-driver").strip()
          == "${gpu.drivers}"
      )
      assert (
          machine.succeed(
              "readlink /etc/tmpfiles.d/non-nixos-gpu.conf"
          ).strip()
          == "${gpu.setupPackage}/lib/tmpfiles.d/non-nixos-gpu.conf"
      )
      assert (
          machine.succeed(
              "readlink ${gpu.nixStateDirectory}/gcroots/non-nixos-gpu.conf"
          ).strip() == "/etc/tmpfiles.d/non-nixos-gpu.conf"
      )

      machine.succeed("test -x /usr/bin/swaylock",
                      "test -x /usr/bin/fusermount3")

      ${lib.optionalString (!fresh) ''
        # Disable admin access: matching persistent preparation must be reused.
        allow_setup(False)
        installed = "${lib.getBin installed}/bin/nixos"
        machine.succeed(user(installed + " switch"), timeout=180)
        machine.succeed("rm ${gpu.nixStateDirectory}/gcroots/non-nixos-gpu.conf")
        password_policy = (
            'Defaults:fixture logfile="/var/log/hm-deployment-sudo.log",'
            'timestamp_timeout=0,passwd_tries=1\n'
        )
        password_policy += "fixture ALL=(root) ALL\n"
        machine.succeed(
            "printf %s " + shlex.quote(password_policy)
            + " > /etc/sudoers.d/hm-deployment"
        )
        password_command = installed + " switch " + source
        def setup_password(password, expected):
            argv = [
                "${python}/bin/python", "${passwordDriver}", password, expected,
                "su", "--pty", "-", "fixture", "-c", password_command,
            ]
            machine.succeed(shlex.join(argv), timeout=240)

        setup_password("wrong-password", "failure")
        machine.succeed(
            "test ! -L ${gpu.nixStateDirectory}/gcroots/non-nixos-gpu.conf"
        )
        assert (
            machine.succeed("cat /home/fixture/.deployment-generation").strip()
            == "A"
        )
        setup_password("fixture-login", "success")
        allow_setup(False)
        machine.succeed(
            user(installed + " switch " + alternate_source), timeout=180
        )
        assert (
            machine.succeed("cat /home/fixture/.deployment-generation").strip()
            == "B"
        )
        machine.succeed(
            "test $(stat -c %U /home/fixture/.deployment-generation) = fixture"
        )
        machine.succeed("test -f /home/fixture/.config/home-manager/flake.lock")

        machine.shutdown()
        machine.start()
        machine.wait_until_succeeds(
            "test -e /run/hm-deployment-ready", timeout=180
        )
        machine.wait_for_unit("nix-daemon.socket")
        assert (
            machine.succeed("readlink /run/opengl-driver").strip()
            == "${gpu.drivers}"
        )
        machine.succeed(user(installed + " switch"), timeout=180)
        assert (
            machine.succeed("cat /home/fixture/.deployment-generation").strip()
            == "A"
        )

        # An active driver link alone must not hide a missing persistent GC root.
        machine.succeed("rm ${gpu.nixStateDirectory}/gcroots/non-nixos-gpu.conf")
        machine.fail(
            user(installed + " switch " + alternate_source), timeout=180
        )
        assert (
            machine.succeed("cat /home/fixture/.deployment-generation").strip()
            == "A"
        )
        allow_setup(True)
        machine.succeed(
            user(installed + " switch " + alternate_source), timeout=180
        )
        assert (
            machine.succeed("cat /home/fixture/.deployment-generation").strip()
            == "B"
        )
      ''}
    '';
}
