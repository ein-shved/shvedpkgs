{
  lib,
  pkgs,
  extensions,
}:
let
  homeManager = extensions.flake-inputs.home-manager;
  home = configuration: homeManager.lib.homeManagerConfiguration {
    inherit pkgs;
    modules = [
      ../../modules/hm/bootrstrap.nix
      {
        home.username = "fixture";
        home.homeDirectory = "/home/fixture";
        home.stateVersion = "26.05";
        targets.genericLinux.gpu.enable = false;
      }
      configuration
    ];
  };
  disabled = home { };
  enabled = home {
    home.bootstrap.enable = true;
    home.emptyActivationPath = false;
  };
  invalid = home { home.bootstrap.enable = true; };
  order = map (step: step.name)
    (homeManager.lib.hm.dag.topoSort enabled.config.home.activation).result;
  index = name: lib.lists.findFirstIndex (step: step == name) (-1) order;
in
assert !disabled.config.home.bootstrap.enable;
assert !(disabled.config.home.activation ? bootstrap);
assert !(builtins.tryEval invalid.activationPackage).success;
assert index "writeBoundary" < index "bootstrap";
assert index "bootstrap" < index "linkGeneration";
assert index "bootstrap" < index "installPackages";
pkgs.runCommand "hm-bootstrap-module" { } ''
  touch "$out"
''
