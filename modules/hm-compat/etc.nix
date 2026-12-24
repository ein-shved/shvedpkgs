{
  osConfig,
  lib,
  pkgs,
  ...
}:
let
  selected =
    target:
    builtins.elem target [
      "chromium/initial_preferences"
      "codex/config.toml"
      "codex/requirements.toml"
    ]
    || lib.any (prefix: lib.hasPrefix prefix target) [
      "chromium/policies/"
      "chromium/native-messaging-hosts/"
      "opt/chrome/policies/"
      "opt/chrome/native-messaging-hosts/"
      "brave/policies/"
      "brave/native-messaging-hosts/"
    ];
  files = lib.filterAttrs (_: file: file.enable && selected file.target) osConfig.environment.etc;
  chromiumPolicies = lib.filterAttrs (
    _: file: lib.hasPrefix "chromium/policies/managed/" file.target
  ) files;
in
{
  # Stage only artifacts whose installation belongs to the distribution.
  xdg.dataFile = lib.mapAttrs' (
    _: file: lib.nameValuePair "shvedpkgs/distribution/etc/${file.target}" { inherit (file) source; }
  ) files;

  # Temporary workaround for standalone HM: install Chromium policies with sudo.
  # Remove this activation when system-manager takes over /etc policy delivery.
  home.activation.installChromiumPolicies = lib.mkIf (chromiumPolicies != { }) (
    lib.hm.dag.entryBetween
      [ "linkGeneration" "installPackages" "checkDistributionPrerequisites" ]
      [ "writeBoundary" ]
      (
        lib.concatMapStringsSep "\n" (
          file:
          let
            source = lib.escapeShellArg (toString file.source);
            target = lib.escapeShellArg "/etc/${file.target}";
          in
          ''
            if ! ${pkgs.diffutils}/bin/cmp -s ${source} ${target}; then
              noteEcho "Temporary Chromium policy installation (until system-manager): /etc/${file.target}"
              run /usr/bin/sudo -- ${pkgs.coreutils}/bin/install -D -m 0644 -- ${source} ${target}
            fi
          ''
        ) (builtins.attrValues chromiumPolicies)
      )
  );
}
