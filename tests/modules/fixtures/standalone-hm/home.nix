{
  config,
  lib,
  pkgs,
  testSystem,
  ...
}:
{
  user.name = "assembly-tester";
  networking.hostName = "assembly-host";
  nixpkgs.hostPlatform = testSystem;
  system.stateVersion = "26.05";
  imports = [ ./packages.nix ];
  hardware.isGraphic = true;
  environment.graphicPackages = [ pkgs.hello ];
  environment.laptopPackages = [ pkgs.cowsay ];
  environment.systemPackages = [
    (pkgs.hello.overrideAttrs { pname = "assembly-second"; })
  ];
  hm = {
    imports = [ ./imported.nix ];
    home.stateVersion = "26.05";
    home.sessionPath = [ "/normal" ];
    home.sessionVariables = {
      PRIORITY = lib.mkDefault "default";
      PROJECTED_HOME = config.hm.home.sessionVariables.IMPORTED_HOME;
      SHARED_PACKAGE = pkgs.hello.drvPath;
      PACKAGE_ORDER = lib.concatStringsSep ":" (
        map lib.getName (
          lib.filter (
            package: lib.hasPrefix "assembly-" (lib.getName package)
          ) config.environment.systemPackages
        )
      );
    };
  };
}
