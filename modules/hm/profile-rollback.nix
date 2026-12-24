{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.home.profileRollback;
  external = config.submoduleSupport.externalPackageInstall;
in
{
  options.home.profileRollback.enable =
    lib.mkEnableOption "automatic restoration of Nix profiles after a failed Home Manager activation"
    // {
      default = !external && config.home.activationGenerateGcRoot;
      defaultText = lib.literalExpression ''
        !config.submoduleSupport.externalPackageInstall && config.home.activationGenerateGcRoot
      '';
    };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !external;
        message = "home.profileRollback requires Home Manager to install the user packages.";
      }
      {
        assertion = config.home.activationGenerateGcRoot;
        message = "home.profileRollback requires Home Manager's successful-generation GC root.";
      }
    ];
    home.activation.profileRollback = lib.hm.dag.entryBefore (lib.remove "profileRollback" (builtins.attrNames config.home.activation)) ''
      hmProfileRollbackNixEnv=${lib.escapeShellArg (lib.getExe' pkgs.nix "nix-env")}
      hmProfileRollbackNixStore=${lib.escapeShellArg (lib.getExe' pkgs.nix "nix-store")}
      hmProfileRollbackPackageProfile=${lib.escapeShellArg config.home.profileDirectory}
      source ${./profile-rollback.sh}
    '';
  };
}
