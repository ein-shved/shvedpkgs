{
  config,
  options,
  lib,
  specialArgs,
  ...
}:
let
  active = config.home.enable && options.user.name.isDefined;
  # The standalone builder supplies the sole native target lazily.
  standalone = specialArgs ? standaloneHome;
  name = config.user.name;
in
{
  options = {
    home.enable = lib.mkEnableOption "the primary user's Home Manager environment";
    hm = lib.mkOption {
      description = "Deferred declarations for the primary Home Manager environment.";
      type = lib.types.deferredModule;
      default = { };
      apply =
        _:
        if standalone then
          specialArgs.standaloneHome.config
        else if active then
          config.home-manager.users.${name}
        else
          throw "config.hm: the primary Home Manager environment is not active.";
    };
  };
  config = {
    security.sudo.enable = lib.mkIf standalone (lib.mkDefault false);
    assertions = [
      {
        assertion = config.home.enable -> options.user.name.isDefined;
        message = "home.enable requires a configured user.name.";
      }
    ];
    hm.home.stateVersion = lib.mkDefault config.system.stateVersion;
    home-manager = lib.mkIf (!standalone && active) {
      useGlobalPkgs = true;
      # Forward raw definitions with their sources and merge priority.
      # The projected config.hm value must not feed its own destination.
      users.${name} = lib.mkMerge (
        map (
          def: lib.mkOverride options.hm.highestPrio (lib.setDefaultModuleLocation def.file def.value)
        ) options.hm.definitionsWithLocations
      );
    };
  };
}
