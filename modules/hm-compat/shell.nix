{
  osConfig,
  lib,
  pkgs,
  ...
}:
let
  bash = osConfig.programs.bash;
  starship = osConfig.programs.starship;
  files = lib.filterAttrs (_: file: file.enable) osConfig.environment.etc;
in
{
  home.file.".inputrc" = lib.mkIf (files ? inputrc) {
    source = files.inputrc.source;
  };

  # Adapt portable settings; NixOS's compiled hooks include its OS bootstrap.
  # Custom portable hooks belong in the native hm/hmModules configuration.
  programs.bash = lib.mkIf bash.enable {
    enable = true;
    enableVteIntegration = bash.vteIntegration;
    shellAliases = lib.filterAttrs (_: value: value != null) bash.shellAliases;
    logoutExtra = bash.logout;
    # HM's built-in completion hook fixes the package to pkgs.bash-completion.
    enableCompletion = false;
    initExtra = lib.mkMerge [
      (lib.mkIf bash.completion.enable (lib.mkOrder 100 ''
        if [[ ! -v BASH_COMPLETION_VERSINFO ]]; then
          . ${bash.completion.package}/etc/profile.d/bash_completion.sh
        fi
      ''))
      (lib.mkIf bash.enableLsColors ''
        eval "$(${pkgs.coreutils}/bin/dircolors -b ${lib.optionalString (bash.lsColorsFile != null) (lib.escapeShellArg bash.lsColorsFile)})"
      '')
      (lib.mkIf bash.undistractMe.enable ''
        export LONG_RUNNING_COMMAND_TIMEOUT=${toString bash.undistractMe.timeout}
        export UDM_PLAY_SOUND=${if bash.undistractMe.playSound then "1" else "0"}
        . ${pkgs.undistract-me}/etc/profile.d/undistract-me.sh
      '')
      (lib.concatStringsSep "\n" (bash.extraCompletions or [ ]))
    ];
    bashrcExtra = lib.mkIf (starship.enable && !starship.interactiveOnly) ''
      if [[ $TERM != "dumb" ]]; then
        eval "$(${lib.getExe starship.package} init bash --print-full-init)"
      fi
    '';
  };

  programs.nix-index = {
    inherit (osConfig.programs.nix-index)
      enable
      package
      enableBashIntegration
      enableZshIntegration
      enableFishIntegration
      ;
  };
  programs.starship = lib.mkIf starship.enable {
    inherit (starship) enable package settings presets;
    enableBashIntegration = starship.interactiveOnly;
    enableInteractive = starship.interactiveOnly;
    enableTransience = starship.transientPrompt.enable;
  };
}
