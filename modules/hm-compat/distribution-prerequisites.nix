{
  config,
  osConfig,
  lib,
  pkgs,
  ...
}:
let
  prefix = "shvedpkgs/distribution/etc/";
  files = lib.filterAttrs (name: file: lib.hasPrefix prefix name && file.enable) config.xdg.dataFile;
  distributionFiles = lib.mapAttrsToList (name: file: {
    target = lib.removePrefix prefix name;
    staged =
      if lib.hasPrefix "/" file.target then file.target else "${config.home.homeDirectory}/${file.target}";
    inherit (file) source;
  }) files;
  needsPrerequisites = osConfig.hardware.isGraphic || osConfig.services.codex.enable || config.age.enable;
  codexServiceEnabled = osConfig.services.codex.enable && osConfig.services.codex.service.enable;
  instruction = ''
    The standalone profile requires the distribution to provide:

    - A systemd user manager and D-Bus.

    ${lib.optionalString osConfig.hardware.isGraphic ''
      Graphical sessions additionally require:

      - Logind access to graphics/input and a kernel GPU driver.

      - /usr/bin/fusermount3 from the distribution's FUSE3 package, with
        working permissions for unprivileged mounts used by the document portal.

      - NetworkManager and a polkit authority.

      - Audio device access and privileged realtime scheduling through RTKit.
        The managed user services provide PulseAudio, PipeWire and WirePlumber.

      - GNOME Keyring started and unlocked by the normal-login PAM service.
        The login and keyring passwords must match for automatic unlocking.

      - /usr/bin/swaylock with the distribution's working PAM configuration.
    ''}

    ${lib.optionalString config.services.blueman-applet.enable ''
      Bluetooth control requires BlueZ and the system-wide Blueman D-Bus
      mechanism and polkit rules. HM provides the manager and tray applet.
    ''}

    ${lib.optionalString osConfig.hardware.isDevelopment ''
      Development commands use the distribution's Docker engine and device
      permissions for hardware development where those capabilities are used.
    ''}

    ${lib.optionalString config.age.enable ''
      Agenix uses the managed user's age.identityPaths. Encrypted secrets must
      include a recipient matching one of those identities. Plaintext generations
      stay in the user's runtime directory, reached through ${config.age.secretsDir}.
      The pass setup service waits for agenix before importing its configured key.
    ''}

    ${lib.optionalString osConfig.services.codex.enable ''
      Install the generated /etc/codex/config.toml and requirements.toml below.
      They provide native system policy for both local CLI and remote work.

      Codex uses the user's existing ${osConfig.services.codex.codexHome};
      configuration, authentication and state there remain user-owned.
    ''}

    ${lib.optionalString codexServiceEnabled ''
      Persistent Codex requires the primary user's home to be available at
      boot and a lingering systemd user manager, enabled by the administrator:

        sudo loginctl enable-linger ${lib.escapeShellArg osConfig.user.name}

      Then run systemctl --user restart codex.service to load installed policy.
    ''}

    ${lib.optionalString osConfig.hardware.isGraphic ''
      ${if config.home.bootstrap.enable &&
        (config.programs.niri.enable or false) then ''
        Bootstrap registers Niri (${config.home.username}) in the system login
        menu. Log out and select it in the distribution's display manager.
      '' else ''
        Start niri-session from a normal logged-in terminal, or make the
        package's share/wayland-sessions/niri.desktop available to the
        distribution's login manager.
      ''}
      The login shell must source the managed home profile.

      ${if config.home.bootstrap.enable then ''
        Bootstrap installs missing or outdated GPU integration; its tmpfiles
        entry survives reboot.
      '' else ''
        HM reports missing/outdated GPU setup and prints its setup command.
        Run that command with sudo once; its tmpfiles entry survives reboot.
      ''}

      ${lib.optionalString (config.home.bootstrap.enable &&
        config.home.bootstrap.debianIntegration) ''
        Bootstrap installs missing Debian swaylock/FUSE3 prerequisites through
        apt. Their PAM configuration and the login manager remain distro-owned.
      ''}

      Proprietary Nvidia needs the exact distribution driver version and hash in
      hm.targets.genericLinux.gpu.nvidia.
    ''}

    The policy files below are generated from the shared project options.
    As a temporary workaround until system-manager is used, HM activation
    installs Chromium managed policies through sudo when missing or outdated.
    Install the other files at their matching /etc paths as administrator.

    ${lib.optionalString osConfig.hardware.isGraphic ''
      Missing or outdated browser policy leaves its password-storage
      prerequisite unmet.
    ''}

    ${lib.concatMapStringsSep "\n" (file: ''
      sudo install -D -m 0644 ${lib.escapeShellArg file.staged} ${lib.escapeShellArg "/etc/${file.target}"}
    '') distributionFiles}
  '';
in
{
  xdg.dataFile = lib.optionalAttrs needsPrerequisites {
    "shvedpkgs/distribution/README".text = instruction;
  };
  home.activation.checkDistributionPrerequisites = lib.mkIf needsPrerequisites (
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      noteEcho ${lib.escapeShellArg "Distribution prerequisites: ${config.xdg.dataHome}/shvedpkgs/distribution/README"}
      if ${lib.boolToString osConfig.hardware.isGraphic} && [[ ! -x /usr/bin/swaylock ]]; then
        warnEcho "Missing distribution swaylock/PAM integration: /usr/bin/swaylock"
      fi
      if ${lib.boolToString (osConfig.hardware.isGraphic && config.xdg.portal.enable)} && [[ ! -x /usr/bin/fusermount3 ]]; then
        warnEcho "Missing distribution FUSE3 helper: /usr/bin/fusermount3"
      fi
      ${lib.optionalString codexServiceEnabled ''
        if [[ "$(${pkgs.systemd}/bin/loginctl show-user ${lib.escapeShellArg osConfig.user.name} -p Linger --value 2>/dev/null)" != yes ]]; then
          warnEcho ${lib.escapeShellArg "Persistent Codex requires distribution lingering: sudo loginctl enable-linger ${osConfig.user.name}"}
        fi
      ''}
      ${lib.concatMapStringsSep "\n" (file: ''
        if ! ${pkgs.diffutils}/bin/cmp -s ${lib.escapeShellArg (toString file.source)} ${lib.escapeShellArg "/etc/${file.target}"}; then
          warnEcho ${lib.escapeShellArg "Missing or outdated distribution policy: /etc/${file.target}"}
        fi
      '') distributionFiles}
    ''
  );
}
