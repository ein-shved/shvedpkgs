lib: prev:
let
  splitNameAt =
    name: index:
    let
      splitted = lib.splitString " " name;
      hasIndex = index < builtins.length splitted;
    in
    if hasIndex then builtins.elemAt splitted index else "";
in
{
  hm = lib.flake-inputs.home-manager.lib.hm;
  mkHmExtra = section: value: [ { inherit section value; } ];
  mkOverlay = fn: { nixpkgs.overlays = [ (self: super: fn super) ]; };
  mkOverlaySelf = fn: { nixpkgs.overlays = [ (self: super: fn self) ]; };
  getFirstName = name: splitNameAt name 0;
  getSurname = name: splitNameAt name 1;

  # Resolve a relative module path in pinned nixpkgs.
  # Example: lib.nixosModule "programs/bash/bash-completion.nix"
  nixosModule = path: lib.flake-inputs.nixpkgs + "/nixos/modules/${path}";

  # Select only a module function's or importable path's own .options.
  # Use this evaluation's arguments; upstream imports and config are ignored.
  # Non-overlapping selectors: dotted strings or component lists for literal dots.
  # Example: lib.importOptions niriModule [ [ "programs" "niri" ] ]
  importOptions =
    source: selectors: args@{ config, ... }:
    let
      upstream = if lib.isFunction source then source else import source;
      upstreamArgs = lib.mapAttrs (
        name: _: args.${name} or config._module.args.${name}
      ) (lib.functionArgs upstream);
      upstreamOptions = (
        if lib.isFunction upstream then upstream (args // upstreamArgs) else upstream
      ).options;
    in
    {
      # Keep collection independent of source; pkgs may come from _module.args.
      imports = map (
        selector:
        let
          path = if builtins.isString selector then lib.splitString "." selector else selector;
        in
        {
          options = lib.setAttrByPath path (lib.getAttrFromPath path upstreamOptions);
        }
      ) selectors;
    };

  # Select declarations from pinned nixpkgs's NixOS modules.
  # Example: lib.importOptionsNixos "programs/nix-index.nix" [ "programs.nix-index" ]
  importOptionsNixos =
    path: selectors: lib.importOptions (lib.nixosModule path) selectors;

  mkBynameOverlayModule =
    root:
    let
      by-name-overlay = import "${lib.flake-inputs.nixpkgs}/pkgs/top-level/by-name-overlay.nix";
    in
    {
      nixpkgs.overlays = [
        (
          final: prev:
          (lib.optionalAttrs (!(prev ? pkgsOrigin)) {
            pkgsOrigin = prev;
          })
          // (by-name-overlay root final prev)
        )
      ];
    };
}
