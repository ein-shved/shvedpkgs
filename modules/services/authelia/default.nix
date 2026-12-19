{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkOption types;
  cfg = config.services.authelia;

  userOptions =
    { name, ... }:
    {
      options = {
        displayname = mkOption {
          type = types.nonEmptyStr;
          default = name;
          description = "Display name for this Authelia account.";
        };
        email = mkOption {
          type = types.str;
          default = "";
          description = ''
            Optional email address; native password reset requires one.
          '';
        };
        groups = mkOption {
          type = types.listOf types.nonEmptyStr;
          default = [ ];
          description = "Memberships in this instance's declared groups.";
        };
        enable = lib.mkEnableOption "this Authelia account";
      };
    };

  synchronizer = pkgs.rustPlatform.buildRustPackage {
    pname = "authelia-sync-users";
    version = "0.1.0";
    src = ./sync-users;
    cargoLock.lockFile = ./sync-users/Cargo.lock;
    doCheck = false;
    meta.mainProgram = "authelia-sync-users";
  };

  serviceName =
    instance:
    "authelia" + lib.optionalString (instance.name != "") "-${instance.name}";

  backend = instance: instance.settings.authentication_backend or { };
  filePath = instance: (backend instance).file.path or null;
in
{
  options.services.authelia.instances = mkOption {
    type = types.attrsOf (
      types.submodule ({ config, ... }: {
        options = {
          users = mkOption {
            type = types.nullOr (types.attrsOf (types.submodule userOptions));
            default = null;
            description = ''
              Authoritative accounts; null leaves account management upstream.

              Metadata is public in the Nix store; passwords stay in the native
              file backend. Other configuration sources must not override its
              backend or settings.authentication_backend.file.path.
            '';
          };
          groups = mkOption {
            type = types.listOf types.nonEmptyStr;
            default = [ ];
            description = "Declared group names for managed Authelia accounts.";
          };
        };
        config = {
          settings = lib.mkIf (config.enable && config.users != null) {
            authentication_backend.file.path = lib.mkDefault (
              "/var/lib/${serviceName config}/users.yaml"
            );
          };
        };
      })
    );
  };

  config = {
    assertions = lib.concatLists (
      lib.mapAttrsToList (
        name: instance:
        let
          prefix = "services.authelia.instances.${name}";
          path = filePath instance;
        in
        [
          {
            assertion =
              if instance.enable && instance.users != null then
                instance.users != { }
              else
                true;
            message = "${prefix}.users must be nonempty when managed.";
          }
          {
            assertion =
              if instance.enable && instance.users != null then
                lib.all (
                  user:
                  lib.all (group: lib.elem group instance.groups) user.groups
                ) (lib.attrValues instance.users)
              else
                true;
            message = "${prefix}.users memberships must use declared groups.";
          }
          {
            assertion =
              if instance.enable && instance.users != null then
                builtins.isString path
                && path != ""
                && ((backend instance).ldap or null) == null
              else
                true;
            message = ''
              ${prefix}: managed accounts require the native file backend and
              settings.authentication_backend.file.path as a runtime string.
            '';
          }
        ]
      ) cfg.instances
    );

    systemd.services = lib.mapAttrs' (
      _: instance:
      let
        manifest = pkgs.writeText "authelia-users.json" (
          builtins.toJSON {
            users = lib.mapAttrs (_: user: {
              inherit (user) displayname email groups;
              disabled = !user.enable;
            }) instance.users;
          }
        );
      in
      lib.nameValuePair (serviceName instance) (
        lib.mkIf (instance.enable && instance.users != null) {
          path = [ instance.package ];
          restartTriggers = [ manifest ];
          preStart = lib.mkBefore ''
            ${lib.getExe synchronizer} ${
              lib.escapeShellArgs [
                manifest
                (filePath instance)
              ]
            }
          '';
        }
      )
    ) cfg.instances;
  };
}
