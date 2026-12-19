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
  sqlitePath = instance: instance.settings.storage.local.path or null;
  keyFiles = instance: [
    instance.secrets.jwtSecretFile
    instance.secrets.storageEncryptionKeyFile
  ];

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
          secrets = mkOption {
            type = types.submodule {
              options.generate.enable = lib.mkEnableOption (
                "initial JWT and encryption key generation for local SQLite"
              );
            };
          };
        };
        config = {
          settings = lib.mkIf (config.enable && config.users != null) {
            authentication_backend.file.path = lib.mkDefault (
              "/var/lib/${serviceName config}/users.yaml"
            );
          };
          secrets = {
            jwtSecretFile =
              lib.mkIf (config.enable && config.secrets.generate.enable)
              (lib.mkDefault (
                "/var/lib/${serviceName config}/jwt.secret"
              ));
            storageEncryptionKeyFile =
              lib.mkIf (config.enable && config.secrets.generate.enable)
              (lib.mkDefault (
                "/var/lib/${serviceName config}/storage.secret"
              ));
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
          sqlite = sqlitePath instance;
          storage = instance.settings.storage or { };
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
          {
            assertion =
              if instance.enable && instance.secrets.generate.enable then
                lib.all (file: file != null) (keyFiles instance)
              else
                true;
            message = "${prefix}: both secret file paths are required.";
          }
          {
            assertion =
              if instance.enable && instance.secrets.generate.enable then
                builtins.isString sqlite
                && sqlite != ""
                && (storage.mysql or null) == null
                && (storage.postgres or null) == null
              else
                true;
            message = "${prefix}: a local SQLite storage path is required.";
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
      lib.nameValuePair (serviceName instance) (lib.mkMerge [
        (lib.mkIf (instance.enable && instance.users != null) {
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
        })
        (lib.mkIf (instance.enable && instance.secrets.generate.enable) {
          path = [ pkgs.openssl ];
          preStart = lib.mkOrder 400 ''
            set +x
            umask 077
            sqlite_file=${lib.escapeShellArg (sqlitePath instance)}
            key_files=(
              ${lib.escapeShellArgs (keyFiles instance)}
            )

            if [[ -e "$sqlite_file" || -L "$sqlite_file" ]]; then
              for key_file in "''${key_files[@]}"; do
                if [[ ! -e "$key_file" ]]; then
                  echo "Authelia: missing secret for existing SQLite" >&2
                  exit 1
                fi
              done
            fi

            temporary_key=""
            trap '
              if [[ -n "$temporary_key" ]]; then
                rm -f -- "$temporary_key"
              fi
            ' EXIT
            for key_file in "''${key_files[@]}"; do
              if [[ -e "$key_file" || -L "$key_file" ]]; then
                continue
              fi
              temporary_key=$(
                mktemp \
                  --tmpdir="$(dirname -- "$key_file")" \
                  .authelia-key.XXXXXX
              )
              openssl rand -hex 64 > "$temporary_key"
              mv -nT -- "$temporary_key" "$key_file"
              rm -f -- "$temporary_key"
              temporary_key=""
            done
          '';
        })
      ])
    ) cfg.instances;
  };
}
