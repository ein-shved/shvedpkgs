# Run: nix eval --impure --json --file tests/lib/extendable-systems.nix
let
  flake = builtins.getFlake "git+file://${toString ../..}";
  lib = import ../../lib flake.inputs;
  base = lib.mkExtendableSystems {
    inherit (flake) mkSystem;
    defaultSystem = "x86_64-linux";
    defaultHost = "probe";
    modules = [
      {
        options.probe = {
          values = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
          };
          setting = lib.mkOption {
            type = lib.types.str;
            default = "default";
          };
          arguments = lib.mkOption {
            type = lib.types.attrsOf lib.types.str;
            default = { };
          };
          validation = lib.mkOption {
            type = lib.types.bool;
            default = false;
          };
        };
      }
    ];
    hosts = {
      probe = {
        system = "aarch64-linux";
        prefix = [ "inherited" ];
        specialArgs = {
          retained = "inherited";
          selected = "old";
        };
        modules = [
          ({ retained, selected, ... }: {
            probe.arguments = { inherit retained selected; };
            probe.values = [ "base-module" ];
            probe.setting = lib.mkDefault "base-default";
            nixpkgs.overlays = [
              (_: prev: {
                hello = prev.hello.overrideAttrs (_: {
                  pname = "base-probe";
                });
              })
            ];
          })
        ];
        configs = [ { probe.values = [ "base-config" ]; } ];
      };
      untouched.configs = [ { probe.setting = "untouched"; } ];
    };
  } { validationModules = [ ]; };
  extended = base.extend {
    hosts = {
      probe = {
        prefix = [ "supplied" ];
        specialArgs = {
          selected = "new";
          added = "supplied";
        };
        modules = [
          ({ added, ... }: {
            probe.arguments = { inherit added; };
            probe.values = [ "extension-module" ];
            probe.setting = "extension";
            nixpkgs.overlays = lib.mkAfter [
              (_: prev: {
                hello = prev.hello.overrideAttrs (_: {
                  pname = "${prev.hello.pname}-extended";
                });
              })
            ];
          })
        ];
        configs = [ { probe.values = [ "extension-config" ]; } ];
      };
      added.configs = [ { probe.setting = "added"; } ];
    };
    validationModules = [ { probe.validation = true; } ];
  };
  chained = extended.extend {
    hosts.probe.configs = [ { probe.values = [ "chained-config" ]; } ];
    validationModules = [ ];
  };
  forced = chained.extend {
    hosts.probe.configs = [ { probe.setting = lib.mkForce "forced"; } ];
  };
  conflicting = chained.extend {
    hosts.probe.configs = [ { probe.setting = "conflict"; } ];
  };
  platform = base.extend { hosts.probe.system = "x86_64-linux"; };
  public = flake.extend {
    hosts.generic.configs = [ { networking.extraHosts = "127.0.0.1 extension-probe"; } ];
  };
  cfg = chained.nixosConfigurations.probe.config;
  checks = {
    contributions =
      cfg.probe.values == [
        "chained-config"
        "extension-config"
        "base-config"
        "extension-module"
        "base-module"
      ];
    defaultOverride = cfg.probe.setting == "extension";
    forcedOverride = forced.nixosConfigurations.probe.config.probe.setting == "forced";
    scalarConflict =
      !(builtins.tryEval conflicting.nixosConfigurations.probe.config.probe.setting).success;
    arguments =
      cfg.probe.arguments == {
        retained = "inherited";
        selected = "new";
        added = "supplied";
      };
    prefix =
      chained.hosts.probe.prefix == [
        "inherited"
        "supplied"
      ];
    inheritedPlatform =
      chained.nixosConfigurations.probe.pkgs.stdenv.hostPlatform.system == "aarch64-linux";
    overriddenPlatform =
      platform.nixosConfigurations.probe.pkgs.stdenv.hostPlatform.system == "x86_64-linux";
    addedHost = chained.nixosConfigurations.added.config.probe.setting == "added";
    untouchedHost = chained.nixosConfigurations.untouched.config.probe.setting == "untouched";
    isolatedBase = base.nixosConfigurations.probe.config.probe.setting == "base-default";
    emptyExtension =
      (chained.extend { }).nixosConfigurations.probe.config.probe.values == cfg.probe.values;
    validationContributions =
      chained.nixosValidationConfigurations.probe.config.probe.values == cfg.probe.values;
    validationOnly =
      chained.nixosValidationConfigurations.probe.config.probe.validation && !cfg.probe.validation;
    packageComposition = chained.packages.aarch64-linux.probe.hello.pname == "base-probe-extended";
    packageExport =
      chained.packages.aarch64-linux.probe.hello.drvPath
      == chained.nixosConfigurations.probe.pkgs.hello.drvPath;
    defaultPackage =
      chained.packages.aarch64-linux.hello.drvPath == chained.packages.aarch64-linux.probe.hello.drvPath;
    publicHost =
      public.nixosConfigurations.generic.config.hardware.isGraphic
      && public.nixosConfigurations.generic.config.user.name == "NixOS"
      && public.nixosConfigurations.generic.config.networking.extraHosts == "127.0.0.1 extension-probe";
  };
in
assert lib.assertMsg (lib.all (value: value) (builtins.attrValues checks))
  "Failed host-extension checks: ${
    lib.concatStringsSep ", " (builtins.attrNames (lib.filterAttrs (_: value: !value) checks))
  }";
checks
