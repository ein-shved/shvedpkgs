{
  lib,
  extensions,
  pkgs,
}:
let
  flake = extensions.flake-inputs.self;
  system = pkgs.stdenv.hostPlatform.system;

  # These test doubles inspect assembly arguments without evaluating an OS.
  builder = args: {
    inherit args;
    pkgs = {
      stdenv.hostPlatform.system = args.system or args.defaultSystem;
      marker = args.specialArgs.marker or "base";
    };
    config = {
      formats = { };
      home.username = "tester";
    };
    _module.specialArgs.osConfig.networking.hostName = "machine";
  };
  assemblyLib = lib.extend (_: _: {
    mkSystem = builder;
    mkHome = builder;
  });
  base = assemblyLib.mkExtendableSystems {
    defaultSystem = system;
    defaultHost = "original";
    modules = [ "system-module" ];
    configs = [ "system-config" ];
    specialArgs.shared = "system-shared";
    hosts.original = { };
    checks.${system}.original = "original-check";
    homes = {
      modules = [ "home-module" ];
      configs = [ "home-config" ];
      hmModules = [ "native-module" ];
      specialArgs.shared = "home-shared";
    };
    custom = "retained";
  } { validationModules = [ ]; };
  extendSystem =
    project:
    project.extend {
      modules = [ "added-system-module" ];
      configs = [ "added-system-config" ];
      hosts.added.specialArgs.marker = "system";
      checks.added = "added-check";
    };
  extendHome =
    project:
    project.extendHomes {
      modules = [ "added-home-module" ];
      configs = [ "added-home-config" ];
      hmModules = [ "added-native-module" ];
      hosts.work = {
        modules = [ "host-module" ];
        configs = [ "host-config" ];
        hmModules = [ "host-native-module" ];
        specialArgs.marker = "home";
      };
    };
  mixed = extendHome (extendSystem base);
  reversed = extendSystem (extendHome base);
  composed = mixed.extendHomes {
    hosts.work = {
      modules = [ "extended-host-module" ];
      configs = [ "extended-host-config" ];
      hmModules = [ "extended-host-native-module" ];
      specialArgs.marker = "replacement";
    };
  };
  customized =
    (mixed.extendAttrs (
      _: _: {
        customMethod = value: "custom-${value}";
      }
    )).extend
      { configs = [ "later" ]; };
  overridden = mixed.extendAttrs (
    _: previous: {
      homeConfigurations."tester@machine" = previous.homeConfigurations."tester@machine" // {
        pkgs = previous.homeConfigurations."tester@machine".pkgs // {
          marker = "overridden";
        };
      };
    }
  );

  # Keep canonical policy, with only synthetic records for package-export folds.
  fixtureProject = flake.extendAttrs (_: previous: {
    defaultHost = "assembly-system";
    hosts.assembly-system = { };
    homes = previous.homes // { hosts = { }; };
  });
  homeProject = fixtureProject.extendHomes {
    hosts.assemblyProbe = {
      inherit system;
      specialArgs.testSystem = system;
      configs = [ ./fixtures/standalone-hm/home.nix ];
      hmModules = [ { home.sessionVariables.NATIVE_LIST = "yes"; } ];
    };
  };
  home = homeProject.homeConfigurations."assembly-tester@assembly-host";
  nixosHost = homeProject.nixosConfigurations.${fixtureProject.defaultHost};
  nixosPackages = homeProject.packages.${fixtureProject.defaultSystem};
  packageNames = map lib.getName home.config.home.packages;
  forced = homeProject.extendHomes {
    modules = [
      (
        { lib, pkgs, ... }:
        {
          environment.systemPackages = lib.mkForce [ pkgs.hello ];
        }
      )
    ];
  };
  forcedHome = forced.homeConfigurations."assembly-tester@assembly-host";
  activationHome =
    (fixtureProject.extendHomes {
      hosts.activationProbe = {
        inherit system;
        configs = [
          (
            { pkgs, ... }:
            {
              user.name = "assembly-tester";
              networking.hostName = "activation-host";
              hardware.isLaptop = true;
              environment.laptopPackages = [ pkgs.hello ];
              system.stateVersion = "26.05";
            }
          )
        ];
      };
    }).homeConfigurations."assembly-tester@activation-host";
  invalid =
    file:
    fixtureProject.extendHomes {
      hosts.invalid = {
        inherit system;
        specialArgs.testSystem = system;
        configs = [
          ./fixtures/standalone-hm/home.nix
          file
        ];
      };
    };
  extensionChecks = {
    bothFamilies =
      builtins.attrNames mixed.nixosConfigurations == [
        "added"
        "original"
      ]
      && builtins.attrNames mixed.homeConfigurations == [ "tester@machine" ];
    bothOrders =
      builtins.attrNames reversed.nixosConfigurations == builtins.attrNames mixed.nixosConfigurations
      && builtins.attrNames reversed.homeConfigurations == builtins.attrNames mixed.homeConfigurations;
    append =
      mixed.homeConfigurations."tester@machine".args.modules == [
        "host-module"
        "system-module"
        "added-system-module"
        "home-module"
        "added-home-module"
      ]
      &&
        mixed.homeConfigurations."tester@machine".args.configs == [
          "host-config"
          "system-config"
          "added-system-config"
          "home-config"
          "added-home-config"
        ];
    nativeAppend =
      mixed.homeConfigurations."tester@machine".args.hmModules == [
        "host-native-module"
        "native-module"
        "added-native-module"
      ];
    composeHost =
      composed.homeConfigurations."tester@machine".args.specialArgs.marker == "replacement"
      &&
        composed.homeConfigurations."tester@machine".args.modules == [
          "host-module"
          "extended-host-module"
          "system-module"
          "added-system-module"
          "home-module"
          "added-home-module"
        ]
      &&
        composed.homeConfigurations."tester@machine".args.configs == [
          "host-config"
          "extended-host-config"
          "system-config"
          "added-system-config"
          "home-config"
          "added-home-config"
        ]
      &&
        composed.homeConfigurations."tester@machine".args.hmModules == [
          "host-native-module"
          "extended-host-native-module"
          "native-module"
          "added-native-module"
        ];
    independentArguments =
      mixed.nixosConfigurations.added.args.modules == [
        "system-module"
        "added-system-module"
      ]
      && base.homes.hosts == { };
    checks =
      mixed.checks.${system} == {
        original = "original-check";
        added = "added-check";
      };
    customFields = customized.custom == "retained" && customized.customMethod "value" == "custom-value";
    homeCustomFields = (customized.extendHomes { }).customMethod "value" == "custom-value";
    libraryBuilders =
      !(base ? mkSystem) && !(base ? mkHome) && !(flake ? mkSystem) && !(flake ? mkHome);
    homePackages = mixed.packages.${system}.hm.work.marker == "home";
    finalHomePackages = overridden.packages.${system}.hm.work.marker == "overridden";
    nixosDefaults =
      mixed.packages.${system}.marker == "base" && mixed.packages.${system}.added.marker == "system";
    currentConfigurations =
      builtins.attrNames
        mixed.homeConfigurations."tester@machine".args.specialArgs.extensions.nixosConfigurations == [
        "added"
        "original"
      ];
    testModules =
      mixed.homeConfigurations."tester@machine".args.specialArgs.extensions.modules == mixed.modules;
    specialArgs =
      mixed.homeConfigurations."tester@machine".args.specialArgs.shared == "home-shared"
      && mixed.nixosConfigurations.added.args.specialArgs.shared == "system-shared";
    validationSeparation =
      builtins.length mixed.nixosValidationConfigurations.original.args.configs
      > builtins.length mixed.nixosConfigurations.original.args.configs;
  };
  homeChecks = {
    standardConfigurationNames =
      builtins.attrNames homeProject.homeConfigurations == [
        "assembly-tester@assembly-host"
      ];
    existingUser =
      home.config.home.username == "assembly-tester"
      && home.config.home.homeDirectory == "/home/assembly-tester";
    noAccountProvisioning = !(home.options ? users);
    noSystemServiceActivation =
      home.config.home.activation.transmission-daemon.data == ""
      && activationHome.config.home.activation.transmission-daemon.data == "";
    nativeModules =
      home.config.home.sessionVariables.IMPORTED_HOME == "yes"
      && home.config.home.sessionVariables.FUNCTION_HOME == "assembly-tester"
      && home.config.home.sessionVariables.NATIVE_LIST == "yes";
    fullSource =
      home.config.home.sessionVariables.SOURCE_GRAPH == "full"
      && home.config.home.sessionVariables.SOURCE_HOME_ENABLE == "1"
      && home.config.home.sessionVariables.SOURCE_HM_USERS == "0";
    stateVersionFallback = activationHome.config.home.stateVersion == "26.05";
    projection = home.config.home.sessionVariables.PROJECTED_HOME == "yes";
    orderAndPriority =
      home.config.home.sessionPath == [
        "/before"
        "/normal"
        "/after"
      ]
      && home.config.home.sessionVariables.PRIORITY == "forced";
    roles = home.pkgs.isGraphic && !home.pkgs.isLaptop && home.pkgs.isDevelopment == false;
    rolePackages = builtins.elem "hello" packageNames && !(builtins.elem "cowsay" packageNames);
    packageExports =
      homeProject.packages.${system}.hm.assemblyProbe.hello.drvPath == home.pkgs.hello.drvPath
      &&
        homeProject.packages.${system}.hm.assemblyProbe.pkgsUnstable.hello.drvPath
        == home.pkgs.pkgsUnstable.hello.drvPath;
    nixosPackageExports =
      nixosPackages.${fixtureProject.defaultHost}.hello.drvPath == nixosHost.pkgs.hello.drvPath
      && nixosPackages.hello.drvPath == nixosHost.pkgs.hello.drvPath
      && nixosPackages.pkgsUnstable.hello.drvPath == nixosHost.pkgs.pkgsUnstable.hello.drvPath;
    sharedPkgs = home.config.home.sessionVariables.SHARED_PACKAGE == home.pkgs.hello.drvPath;
    packageOrder =
      lib.filter (name: lib.hasPrefix "assembly-" name) packageNames
      == lib.splitString ":" home.config.home.sessionVariables.PACKAGE_ORDER;
    forcePackages = map lib.getName forcedHome.config.home.packages == [ "hello" ];
  };
  checks =
    extensionChecks
    // homeChecks
    // {
      sourceFiles =
        lib.any (lib.hasInfix "fixtures/standalone-hm/home.nix") home.options.home.sessionVariables.files
        && lib.any (lib.hasInfix "fixtures/standalone-hm/packages.nix") home.options.home.packages.files;
      invalidTypeRejected =
        !(builtins.tryEval (
          (invalid ./fixtures/standalone-hm/invalid.nix)
          .homeConfigurations."assembly-tester@assembly-host".activationPackage.drvPath
        )).success;
      conflictRejected =
        !(builtins.tryEval (
          (invalid ./fixtures/standalone-hm/conflict.nix)
          .homeConfigurations."assembly-tester@assembly-host".activationPackage.drvPath
        )).success;
    };
  failed = builtins.attrNames (lib.filterAttrs (_: passed: !passed) checks);
  activationPackage = activationHome.activationPackage;
  profile = activationHome.config.home.profileDirectory;
  testers = home.pkgs.testers;
in
assert lib.assertMsg (
  failed == [ ]
) "Host assembly checks failed: ${lib.concatStringsSep ", " failed}";
testers.runNixOSTest {
  name = "host-assembly";
  nodes.machine =
    {
      config,
      lib,
      options,
      pkgs,
      ...
    }:
    {
      users.users.assembly-tester.isNormalUser = true;
      virtualisation = {
        memorySize = 1024;
        diskSize = 4096;
      };
      swapDevices = lib.mkVMOverride [
        {
          device = "/swapfile";
          size = 2048;
        }
      ];
      environment.etc."host-assembly-checks.json".text = builtins.toJSON checks;
      environment.etc."standalone-hm-activate".source = "${activationPackage}/activate";
      nix.settings.experimental-features = [
        "nix-command"
        "flakes"
      ];
      assertions = [
        {
          assertion = !options.user.name.isDefined && !config.home.enable && config.home-manager.users == { };
          message = "Standalone HM must use the existing OS account independently";
        }
        {
          assertion =
            !config.hardware.isGraphic && !pkgs.isGraphic && !config.hardware.isLaptop && !pkgs.isLaptop;
          message = "The HM package test runner must keep node roles independent";
        }
      ];
    };
  testScript = ''
    import json

    def activate_home():
        status, output = machine.execute("su - assembly-tester -c /etc/standalone-hm-activate")
        assert status == 0, (
            f"Home Manager activation exited {status}:\n{output}\n"
            + machine.succeed("journalctl -b --no-pager -n 150")
        )

    start_all()
    machine.wait_for_unit("multi-user.target")
    machine.succeed("grep -q '^/swapfile[[:space:]]' /proc/swaps")
    checks = json.loads(machine.succeed("cat /etc/host-assembly-checks.json"))
    assert all(checks.values()), checks
    assert "nixbld" not in machine.succeed("id -nG assembly-tester").split()
    uid_before = machine.succeed("id -u assembly-tester").strip()
    machine.succeed("su - assembly-tester -c 'echo retained > ~/existing-file'")
    activate_home()
    machine.succeed("test ! -d /home/assembly-tester/.config/transmission-daemon")
    machine.succeed("su - assembly-tester -c '${profile}/bin/hello' | grep -Fx 'Hello, world!'")
    machine.succeed("su - assembly-tester -c '${profile}/bin/rg --type-list' | grep -Fx 'cin: Config.in'")
    machine.succeed("test -e /home/assembly-tester/.toprc")
    machine.succeed("test ! -e /home/assembly-tester/.config/niri/config.kdl")
    activate_home()
    assert machine.succeed("id -u assembly-tester").strip() == uid_before
    machine.succeed("grep -Fx retained /home/assembly-tester/existing-file")
    machine.succeed("test -e /home/assembly-tester/.toprc")
  '';
}
