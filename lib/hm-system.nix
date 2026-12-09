lib: prev:
let
  inherit (lib) flake-inputs;
  inherit (flake-inputs) nixpkgs unstable home-manager;
in
{
  # Build a full NixOS source from modules/configs, then a native HM target.
  # hmModules are native modules; specialArgs reach both evaluations.
  mkHome =
    {
      system ? defaultSystem,
      defaultSystem,
      specialArgs ? { },
      modules ? [ ],
      configs ? [ ],
      hmModules ? [ ],
    }:
    let
      extensions = (specialArgs.extensions or { }) // {
        inherit flake-inputs;
        pkgsUnstable = import unstable { inherit system; };
      };
      # Use the real NixOS graph without building or activating its system.
      # Keep extensions.modules as the project's reusable test-node context.
      source = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = modules ++ configs ++ [ { home.enable = lib.mkDefault true; } ];
        specialArgs = specialArgs // {
          inherit extensions flake-inputs lib;
          inherit (extensions) pkgsUnstable;
          # Presence selects the standalone backend without forcing its result.
          standaloneHome.config = homeConfiguration.config;
        };
      };
      # Native adapters read the evaluated source through osConfig.
      homeConfiguration = home-manager.lib.homeManagerConfiguration {
        inherit lib;
        pkgs = source.pkgs;
        extraSpecialArgs = specialArgs // {
          inherit extensions flake-inputs;
          inherit (extensions) pkgsUnstable;
          osConfig = source.config;
        };
        modules = hmModules ++ [
          # Forward raw modules and their locations. config.hm projects the
          # final native result, so reading it here would create a cycle.
          (lib.types.deferredModule.merge [ "hm" ] source.options.hm.definitionsWithLocations)
          {
            # Keep source overlays/roles exact; validate the native target only.
            _module.args.pkgs = lib.mkForce source.pkgs;
            home.username = source.config.user.name;
            home.homeDirectory = source.config.user.home;
            home.stateVersion = lib.mkDefault source.config.system.stateVersion;
          }
        ]
        # Reverse definitions to compensate for native module collection order.
        # _file keeps sources; mkOverride forwards the shared option priority.
        ++ map (def: {
          _file = def.file;
          home.packages = lib.mkOverride source.options.environment.systemPackages.highestPrio def.value;
        }) (lib.reverseList source.options.environment.systemPackages.definitionsWithLocations);
      };
    in
    homeConfiguration;

  # Build project.homes.hosts with lib.mkHome and merged family arguments.
  # Source lists are host/project/home additions; hmModules are host/home lists.
  # Home specialArgs win; extensions sees final outputs and reusable OS modules.
  mkHomeConfigurations =
    project:
    builtins.mapAttrs (
      name: host:
      let
        hostSpecialArgs = host.specialArgs or { };
      in
      lib.mkHome (
        {
          inherit (project) defaultSystem;
        }
        // host
        // {
          specialArgs =
            hostSpecialArgs
            // project.specialArgs
            // project.homes.specialArgs
            // {
              extensions =
                (hostSpecialArgs.extensions or { })
                // (project.specialArgs.extensions or { })
                // (project.homes.specialArgs.extensions or { })
                // {
                  # Project-aware NixOS package tests use the NixOS interfaces.
                  inherit (project) modules nixosConfigurations homeConfigurations;
                };
            };
          modules = (host.modules or [ ]) ++ project.modules ++ project.homes.modules;
          configs = (host.configs or [ ]) ++ project.configs ++ project.homes.configs;
          hmModules = (host.hmModules or [ ]) ++ project.homes.hmModules;
        }
      )
    ) project.homes.hosts;

  # Export each native home's exact pkgs at packages.<system>.hm.<name>.
  transformHomePackages =
    homeConfigurations:
    lib.foldlAttrs (
      packages: name: home:
      let
        system = home.pkgs.stdenv.hostPlatform.system;
      in
      packages
      // {
        ${system}.hm = (packages.${system}.hm or { }) // {
          ${name} = home.pkgs;
        };
      }
    ) { } homeConfigurations;

  # Return HM fields for final, with homes initialized from self and defaults.
  # mergeFamily supplies the same append/map merge rules used by NixOS.
  mkHomeSystemAttrs =
    {
      final,
      self,
      defaults,
      mergeFamily,
    }:
    let
      homes = lib.mkHomeConfigurations final;
      names = builtins.mapAttrs (
        _: home: "${home.config.home.username}@" + home._module.specialArgs.osConfig.networking.hostName
      ) homes;
    in
    {
      homes = defaults // { hmModules = [ ]; } // (self.homes or { });
      homeConfigurations = lib.mapAttrs' (host: name: lib.nameValuePair name homes.${host}) names;
      packages = lib.transformHomePackages (
        builtins.mapAttrs (_: name: final.homeConfigurations.${name}) names
      );

      # Apply a patch only to homes and return the complete extensible project.
      extendHomes =
        patch:
        final.extendAttrs (
          _: previous: {
            homes = mergeFamily previous.homes patch // {
              hmModules = previous.homes.hmModules ++ (patch.hmModules or [ ]);
            };
          }
        );
    };
}
