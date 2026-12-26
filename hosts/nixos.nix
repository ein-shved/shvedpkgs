let
  userconfig =
    { lib, ... }:
    {
      user = {
        name = lib.mkDefault "shved";
        humanName = lib.mkDefault "Yury Shvedov";
        mail = lib.mkDefault "mestofel13@gmail.com";
      };
    };
  mkHost = name: {
    "${name}" = {
      configs = [
        (./. + "/${name}/configuration.nix")
        userconfig
      ];
    };
  };
  mkHosts = names: builtins.foldl' (res: name: res // mkHost name) { } names;
  tests = import ./tests;
  boots = import ./boots;
in
tests
// boots
// {
  generic = {
    configs = [
      {
        home.enable = true;
        user.name = "NixOS";
        system.stateVersion = "26.05";
        hardware.isGraphic = true;
        hardware.isDevelopment = true;
      }
    ];
  };
}
// mkHosts [
  # Shvedov and Shvedov-NB are archived in their original directories.
  "ShvedLaptop"
  "ShvedGaming"
  "ShvedMedia"
  "gerrit"
]
