lib: prev:
let
  inherit (lib) flake-inputs;
  inherit (flake-inputs) nixpkgs unstable;
in
{
  # Build NixOS for system, falling back to the required defaultSystem argument.
  # modules precede policy configs; specialArgs supplies module arguments.
  # prefix is forwarded to nixosSystem.
  mkSystem =
    {
      system ? defaultSystem,
      specialArgs ? { },
      modules ? [ ],
      configs ? [ ],
      prefix ? [ ],
      defaultSystem,
    }:
    let
      extensions = (specialArgs.extensions or { }) // {
        inherit modules configs flake-inputs;
        pkgsUnstable = import unstable { inherit system; };
      };
    in
    nixpkgs.lib.nixosSystem {
      inherit system prefix;
      modules = modules ++ configs;
      specialArgs = specialArgs // {
        inherit extensions flake-inputs lib;
        inherit (extensions) pkgsUnstable;
      };
    };

  # Export host configurations as per-system package namespaces plus images.
  # default selects the host whose packages also become short package aliases.
  transformNixosPackages =
    nixosConfigurations:
    {
      default ? "generic",
    }:
    let
      packages-lists = lib.mapAttrsToList (name: host: {
        inherit name;
        system = host.pkgs.stdenv.hostPlatform.system;
        pkgs = host.pkgs // {
          images = host.config.formats;
        };
      }) nixosConfigurations;

      packages = lib.foldl' (
        prev:
        {
          system,
          name,
          pkgs,
        }:
        prev
        // {
          ${system} =
            (prev.${system} or { })
            // {
              ${name} = pkgs;
            }
            // lib.optionalAttrs (name == default) pkgs;
        }
      ) { } packages-lists;

    in
    packages;

  # Build project.hosts with lib.mkSystem; extraModules follow all configs.
  # Host lists come first; project specialArgs take precedence over host values.
  mkNixosConfigurations =
    project: extraModules:
    builtins.mapAttrs (
      name: host:
      let
        hostSpecialArgs = host.specialArgs or { };
      in
      lib.mkSystem (
        {
          inherit (project) defaultSystem;
        }
        // host
        // {
          specialArgs =
            hostSpecialArgs
            // project.specialArgs
            // {
              extensions =
                (hostSpecialArgs.extensions or { })
                // (project.specialArgs.extensions or { })
                // {
                  inherit (project) nixosConfigurations homeConfigurations;
                };
            };
          modules = (host.modules or [ ]) ++ project.modules;
          configs = (host.configs or [ ]) ++ project.configs ++ extraModules;
          prefix = (host.prefix or [ ]) ++ project.prefix;
        }
      )
    ) project.hosts;

  # Return NixOS fields for final, using self for initial defaults.
  # mergeFamily supplies shared argument merging to the extend method.
  mkNixosSystemAttrs =
    {
      final,
      self,
      mergeFamily,
      ...
    }:
    {
      prefix = self.prefix or [ ];
      validationModules = self.validationModules or [ ];
      checks = self.checks or { };

      nixosConfigurations = lib.mkNixosConfigurations final [ ];
      # Validation-only modules never enter the deployable configurations.
      nixosValidationConfigurations = lib.mkNixosConfigurations final final.validationModules;
      packages = lib.transformNixosPackages final.nixosConfigurations {
        default = final.defaultHost;
      };

      # Apply a NixOS patch to the whole project. Initial checks are system-keyed;
      # patch.checks is flat and merges under the selected defaultSystem.
      extend =
        patch:
        final.extendAttrs (
          _: previous:
          mergeFamily previous patch
          // {
            prefix = previous.prefix ++ (patch.prefix or [ ]);
            # Omission adds the legacy stubs; an explicit [] adds nothing.
            validationModules =
              previous.validationModules
              ++ (patch.validationModules or [
                ../tests/modules/stubs/private-values
              ]
              );
            checks = previous.checks // {
              ${patch.defaultSystem or previous.defaultSystem} =
                (previous.checks.${patch.defaultSystem or previous.defaultSystem} or { }) // (patch.checks or { });
            };
          }
        );
    };
}
