{
  config,
  osConfig,
  lib,
  pkgs,
  ...
}:
let
  passKey =
    if osConfig.programs.pass.enable && osConfig.programs.pass.gpgid != null then
      toString osConfig.programs.pass.gpgid
    else
      null;
  # Include the explicitly requested pass key even when its NixOS owner is root.
  secrets = lib.filterAttrs (
    _: secret: secret.enable && (secret.owner == osConfig.user.name || secret.path == passKey)
  ) osConfig.age.secrets;
  passSecrets = lib.filterAttrs (_: secret: secret.path == passKey) secrets;
in
{
  age.enable = lib.mkIf (secrets != { }) (lib.mkDefault osConfig.age.enable);
  # Only the stable symlink lives in the home; plaintext generations stay in
  # agenix's upstream XDG_RUNTIME_DIR mount point.
  age.secretsDir = lib.mkDefault (toString osConfig.age.secretsDir);
  age.secrets = lib.mapAttrs (
    _: secret:
    lib.mapAttrs (_: value: lib.mkDefault value) (
      lib.getAttrs [ "name" "file" "path" "mode" "symlink" ] secret
    )
  ) secrets;

  assertions = lib.optionals config.age.enable (
    lib.mapAttrsToList (name: _: {
      assertion =
        config.age.secrets.${name}.symlink
        || config.age.secrets.${name}.path != "${config.age.secretsDir}/${config.age.secrets.${name}.name}";
      message = "Standalone agenix secret ${name}: symlink=false requires a custom path outside age.secretsDir.";
    }) secrets
  );

  systemd.user.services.agenix = lib.mkIf config.age.enable {
    Service.ExecStartPre = lib.escapeShellArgs [
      "${pkgs.coreutils}/bin/mkdir"
      "-p"
      "--"
      (builtins.dirOf config.age.secretsDir)
    ];
  };
  systemd.user.services.pass-setup = lib.mkIf (config.age.enable && passSecrets != { }) {
    Unit = {
      After = [ "agenix.service" ];
      Requires = [ "agenix.service" ];
      X-Restart-Triggers = lib.mapAttrsToList (_: secret: toString secret.file) passSecrets;
    };
  };
}
