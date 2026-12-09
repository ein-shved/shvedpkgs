{
  osConfig,
  lib,
  ...
}:
let
  selected = target:
    builtins.elem target [
      "chromium/initial_preferences"
      "codex/config.toml"
      "codex/requirements.toml"
    ] || lib.any (prefix: lib.hasPrefix prefix target) [
      "chromium/policies/"
      "chromium/native-messaging-hosts/"
      "opt/chrome/policies/"
      "opt/chrome/native-messaging-hosts/"
      "brave/policies/"
      "brave/native-messaging-hosts/"
    ];
  files = lib.filterAttrs (_: file: file.enable && selected file.target) osConfig.environment.etc;
in
{
  # Stage only artifacts whose installation belongs to the distribution.
  xdg.dataFile = lib.mapAttrs' (
    _: file: lib.nameValuePair "shvedpkgs/distribution/etc/${file.target}" { inherit (file) source; }
  ) files;
}
