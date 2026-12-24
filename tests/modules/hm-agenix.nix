{
  lib,
  pkgs,
  extensions,
}:
let
  flake = extensions.flake-inputs.self;
  fixture = toString (
    pkgs.writeText "hm-agenix-metadata.age" "Metadata-only fixture; never decrypted."
  );
  base = flake.extendAttrs (
    _: previous: {
      defaultHost = "agenix-system";
      hosts.agenix-system = { };
      homes = previous.homes // {
        hosts = { };
      };
    }
  );
  project = base.extendHomes {
    hosts.agenixProbe.configs = [
      ({ config, lib, ... }: {
        user.name = "agenix-tester";
        networking.hostName = "agenix-probe";
        system.stateVersion = "26.05";
        programs.pass.enable = lib.mkForce true;
        programs.pass.gpgid = config.age.secrets.gpg-pass.path;
        age.secrets = {
          gpg-pass.file = fixture;
          user-owned = {
            file = fixture;
            owner = config.user.name;
            mode = "0600";
          };
          custom = {
            file = fixture;
            owner = config.user.name;
            path = "${config.user.home}/custom-secret";
          };
          root-only.file = fixture;
          disabled = {
            file = fixture;
            owner = config.user.name;
            enable = false;
          };
        };
      })
    ];
  };
  home = project.homeConfigurations."agenix-tester@agenix-probe";
  source = home._module.specialArgs.osConfig;
  cfg = home.config;
  passUnit = cfg.systemd.user.services.pass-setup;
  customDirectory =
    (project.extendHomes {
      hosts.agenixProbe.configs = [ { age.secretsDir = "/home/agenix-tester/secrets"; } ];
    }).homeConfigurations."agenix-tester@agenix-probe";
  empty =
    (base.extendHomes {
      hosts.empty.configs = [
        {
          user.name = "empty";
          networking.hostName = "empty";
          system.stateVersion = "26.05";
          age.secrets.root-only.file = fixture;
        }
      ];
    }).homeConfigurations."empty@empty";
  invalid =
    (project.extendHomes {
      hosts.agenixProbe.configs = [ { age.secrets.gpg-pass.symlink = false; } ];
    }).homeConfigurations."agenix-tester@agenix-probe";
  disabled =
    (project.extendHomes {
      hosts.agenixProbe.configs = [ { age.enable = false; } ];
    }).homeConfigurations."agenix-tester@agenix-probe";
  checks = {
    validConfiguration = (builtins.tryEval home.activationPackage.drvPath).success;
    unsafeDefaultNonSymlinkRejected = !(builtins.tryEval invalid.activationPackage.drvPath).success;
    nativeModule = home.options ? age;
    enabled = cfg.age.enable;
    secretSelection =
      builtins.attrNames cfg.age.secrets == [
        "custom"
        "gpg-pass"
        "user-owned"
      ];
    stableNamespace = cfg.age.secretsDir == "/home/agenix-tester/.local/share/agenix";
    sourceNamespace = toString source.age.secretsDir == cfg.age.secretsDir;
    passPath = toString source.programs.pass.gpgid == cfg.age.secrets.gpg-pass.path;
    runtimeStorage = cfg.age.secretsMountPoint == "\${XDG_RUNTIME_DIR}/agenix.d";
    userIdentities =
      cfg.age.identityPaths == [
        "/home/agenix-tester/.ssh/id_ed25519"
        "/home/agenix-tester/.ssh/id_rsa"
      ];
    privateMode = cfg.age.secrets.user-owned.mode == "0600";
    customPath = cfg.age.secrets.custom.path == "/home/agenix-tester/custom-secret";
    customDirectory =
      customDirectory.config.age.secretsDir == "/home/agenix-tester/secrets"
      &&
        toString customDirectory._module.specialArgs.osConfig.programs.pass.gpgid
        == customDirectory.config.age.secrets.gpg-pass.path;
    passOrdering =
      builtins.elem "agenix.service" passUnit.Unit.After
      && builtins.elem "agenix.service" passUnit.Unit.Requires
      && builtins.elem "sockets.target" passUnit.Unit.After;
    encryptedKeyRefresh = passUnit.Unit.X-Restart-Triggers == [ fixture ];
    generatedUnits =
      cfg.xdg.configFile."systemd/user/agenix.service".enable
      && cfg.xdg.configFile."systemd/user/pass-setup.service".source != null;
    parentPreparation = lib.hasInfix "/home/agenix-tester/.local/share" cfg.systemd.user.services.agenix.Service.ExecStartPre;
    unrelatedRootSecretDoesNotEnableHM =
      !empty.config.age.enable && !(empty.config.systemd.user.services ? agenix);
    sharedDisableRespected =
      !disabled.config.age.enable && !(disabled.config.systemd.user.services ? agenix);
    nixosNamespaceUnchanged =
      base.nixosConfigurations.agenix-system.config.age.secretsDir == "/run/agenix";
  };
  failed = builtins.attrNames (lib.filterAttrs (_: passed: !passed) checks);
in
assert lib.assertMsg (failed == [ ]) "HM agenix checks failed: ${lib.concatStringsSep ", " failed}";
pkgs.runCommand "hm-agenix-module"
  {
    checksJson = builtins.toJSON checks;
    passAsFile = [ "checksJson" ];
  }
  ''
    cat "$checksJsonPath" > "$out"
  ''
