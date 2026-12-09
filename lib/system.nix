lib: prev: {
  # Build an extensible project from initial attributes self and extension args.
  # The result retains both families, package outputs and extension methods.
  mkExtendableSystems =
    self: args:
    let
      # Append module/config lists; merge specialArgs and replace same-name hosts.
      # Other patch fields replace previous values.
      mergeFamily =
        previous: patch:
        previous
        // patch
        // {
          modules = previous.modules ++ (patch.modules or [ ]);
          configs = previous.configs ++ (patch.configs or [ ]);
          specialArgs = previous.specialArgs // (patch.specialArgs or { });
          hosts = previous.hosts // (patch.hosts or { });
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
