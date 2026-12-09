lib: prev: {
  # Build an extensible project from initial attributes self and extension args.
  # The result retains both families, package outputs and extension methods.
  mkExtendableSystems =
    self: args:
    let
      # Append module/config lists and compose host arguments; merge specialArgs.
      # Other patch fields replace previous values.
      mergeFamily =
        previous: patch:
        previous
        // patch
        // {
          modules = previous.modules ++ (patch.modules or [ ]);
          configs = previous.configs ++ (patch.configs or [ ]);
          specialArgs = previous.specialArgs // (patch.specialArgs or { });
          hosts =
            previous.hosts
            // lib.mapAttrs (
              name: host:
              let
                inherited = previous.hosts.${name} or { };
              in
              inherited
              // host
              // {
                modules = (inherited.modules or [ ]) ++ (host.modules or [ ]);
                configs = (inherited.configs or [ ]) ++ (host.configs or [ ]);
                specialArgs = (inherited.specialArgs or { }) // (host.specialArgs or { });
              }
              // lib.optionalAttrs (host ? prefix) {
                prefix = (inherited.prefix or [ ]) ++ host.prefix;
              }
              // lib.optionalAttrs (host ? hmModules) {
                hmModules = (inherited.hmModules or [ ]) ++ host.hmModules;
              }
            ) (patch.hosts or { });
        };
      defaults = {
        modules = [ ];
        configs = [ ];
        specialArgs = { };
        hosts = { };
      };
      # Derived fields use final to observe later argument and host extensions.
      # self remains the initial input; configuration values stay lazy here.
      project = lib.makeExtensibleWithCustomName "extendAttrs" (
        final:
        let
          nixos = lib.mkNixosSystemAttrs {
            inherit final self defaults mergeFamily;
          };
          homes = lib.mkHomeSystemAttrs {
            inherit final self defaults mergeFamily;
          };
        in
        defaults
        // self
        // nixos
        // homes
        // {
          packages = lib.recursiveUpdate nixos.packages homes.packages;
        }
      );
    in
    project.extend args;
}
