{
  osConfig,
  lib,
  pkgs,
  ...
}:
let
  pipewire = osConfig.services.pipewire;
  pulse = osConfig.services.pulseaudio;
  files = osConfig.environment.etc;
  units =
    lib.optionals pulse.enable [
      "pulseaudio.service"
      "pulseaudio.socket"
    ]
    ++ lib.optionals pipewire.enable [
      "pipewire.service"
      "pipewire.socket"
      "pipewire-pulse.service"
      "pipewire-pulse.socket"
    ]
    ++ lib.optional (pipewire.enable && pipewire.wireplumber.enable) "wireplumber.service";
  sourceUnits = files."systemd/user".source;
  # Copy selected rendered leaves, preserving vendor units, drop-ins and masks.
  # Linking the whole source directory would retain unrelated OS user units.
  audioUnits = pkgs.runCommand "standalone-audio-units" { } ''
    mkdir -p "$out"
    for unit in ${lib.escapeShellArgs units}; do
      cp -P "${sourceUnits}/$unit" "$out/$unit"
      if [[ -d "${sourceUnits}/$unit.d" ]]; then
        cp -rP "${sourceUnits}/$unit.d" "$out/$unit.d"
      fi
      if [[ "$(readlink -f "${sourceUnits}/$unit")" == /dev/null ]]; then
        continue
      fi
      for relation in wants requires upholds; do
        for link in "${sourceUnits}"/*."$relation"/"$unit"; do
          if [[ -L "$link" ]]; then
            directory="$(basename "$(dirname "$link")")"
            mkdir -p "$out/$directory"
            cp -P "$link" "$out/$directory/$unit"
          fi
        done
      done
    done
  '';
in
{
  assertions = [
    {
      assertion = !pulse.enable || !pulse.systemWide;
      message = "Standalone audio requires per-user PulseAudio.";
    }
    {
      assertion = !pipewire.enable || !pipewire.systemWide;
      message = "Standalone audio requires per-user PipeWire.";
    }
    {
      assertion =
        !pipewire.enable
        || !(
          pipewire.audio.enable || pipewire.pulse.enable || pipewire.alsa.enable || pipewire.jack.enable
        );
      message = "Standalone audio supports compositor-only PipeWire; PulseAudio supplies sound.";
    }
  ];

  home.file.".asoundrc" = lib.mkIf pulse.enable {
    source = files."alsa/conf.d/99-pulseaudio.conf".source;
  };
  xdg.configFile = lib.mkMerge [
    (lib.mkIf (units != [ ]) {
      "systemd/user" = {
        source = audioUnits;
        recursive = true;
      };
    })
    (lib.mkIf pulse.enable {
      "pulse/client.conf".source = files."pulse/client.conf".source;
      "pulse/daemon.conf".source = files."pulse/daemon.conf".source;
      "pulse/default.pa".source = files."pulse/default.pa".source;
      "alsoft.conf".source = files."openal/alsoft.conf".source;
    })
    (lib.mkIf pipewire.enable { "pipewire".source = files.pipewire.source; })
  ];
}
