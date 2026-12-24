{
  config,
  lib,
  specialArgs,
  ...
}:
{
  # Shared consumers must reference the native HM secret namespace.
  config = lib.optionalAttrs (specialArgs ? standaloneHome) {
    age.secretsDir = lib.mkDefault "${config.user.home}/.local/share/agenix";
  };
}
