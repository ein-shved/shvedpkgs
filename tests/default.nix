{
  lib,
  callPackage,
}:
let
  cases = [
    ./modules/project-arguments.nix
    ./modules/host-assembly.nix
    ./modules/graphical-home.nix
    ./modules/hm-bootstrap.nix
    ./modules/hm-agenix.nix
    ./modules/hm-profile-rollback.nix
    ./modules/niri-awww.nix
    ./modules/niri-swaylock.nix
    ./modules/nixos-cli-module.nix
    ./modules/codex-service.nix
    ./modules/codex-config.nix
    ./modules/codex-selection.nix
    ./modules/opencode.nix
    ./modules/freecad-mcp
    ./modules/prusaslicer-mcp
    ./modules/cifs-keyutils.nix
    ./modules/avr.nix
    ./modules/stm32.nix
    ./modules/power-wakeup.nix
    ./modules/drive-standby.nix
    ./modules/home-manager.nix
    ./modules/home-manager-declarations.nix
    ./modules/home-manager-merge.nix
    ./modules/home-manager-force.nix
    ./modules/home-manager-default.nix
    ./modules/home-manager-inactive.nix
    ./modules/home-manager-independent.nix
    ./modules/home-manager-independent-primary.nix
    ./modules/home-manager-user-packages.nix
    ./modules/primary-user-defaults.nix
    ./modules/primary-user-customization.nix
    ./modules/git-identity.nix
    ./modules/ssh-config.nix
    ./modules/kitty-config.nix
    ./modules/top-config.nix
    ./modules/pass.nix
    ./modules/keyring-storage.nix
    ./modules/kl-trust.nix
    ./modules/kl-nss-certificates.nix
    ./modules/nss-token-cleanup.nix
    ./modules/browser-firefox.nix
    ./modules/browser-chromium.nix
    ./modules/chromium-policy-activation.nix
    ./modules/gaming.nix
    ./modules/gaming-steam-disabled.nix
    ./modules/cntlm.nix
    ./modules/klvpn.nix
    ./modules/printing3d.nix
    ./modules/transmission.nix
    ./modules/transmission-disabled.nix
    ./pkgs/specd.nix
    ./pkgs/specd-bootstrap.nix
    ./pkgs/nixos-cli.nix
    ./pkgs/nixos-cli-home.nix
    ./pkgs/nixos-cli-home-first-deployment.nix
  ];
  tests = builtins.listToAttrs (
    map (file: {
      name = lib.removeSuffix ".nix" (builtins.baseNameOf file);
      value = callPackage file { };
    }) cases
  );
in
tests
// {
  checks = tests;
}
