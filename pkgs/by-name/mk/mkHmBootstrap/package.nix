{
  lib,
  writeShellApplication,
  coreutils,
  diffutils,
}:
{
  gpu,
  session ? null,
  commands ? [ ],
}:
writeShellApplication {
  name = "hm-bootstrap";
  meta.mainProgram = "hm-bootstrap";
  runtimeInputs = [ coreutils diffutils ];
  text =
    lib.optionalString (commands != [ ]) ''
      apt_updated=false
      ensure_command() {
        if ! command -v "$1" >/dev/null 2>&1; then
          if [[ $apt_updated == false ]]; then
            sudo -- apt-get update
            apt_updated=true
          fi
          sudo -- apt-get install --yes --no-install-recommends "$2"
          if ! command -v "$1" >/dev/null 2>&1; then
            echo "bootstrap did not install required command: $1" >&2
            exit 1
          fi
        fi
      }

      ${lib.concatMapStringsSep "\n"
        ({ command, package ? command }:
          "ensure_command ${lib.escapeShellArgs [ command package ]}")
        commands}
    ''
    + lib.optionalString gpu.enable
      ''
        bootstrap_ready() {
          [[ "$(readlink /run/opengl-driver 2>/dev/null)" == \
            ${lib.escapeShellArg (toString gpu.drivers)} ]] &&
            [[ "$(readlink /etc/tmpfiles.d/non-nixos-gpu.conf 2>/dev/null)" == \
              ${
                lib.escapeShellArg
                  "${gpu.setupPackage}/lib/tmpfiles.d/non-nixos-gpu.conf"
              } ]] &&
            [[ "$(readlink ${
              lib.escapeShellArg
                "${gpu.nixStateDirectory}/gcroots/non-nixos-gpu.conf"
            } 2>/dev/null)" == /etc/tmpfiles.d/non-nixos-gpu.conf ]]
        }

        if ! bootstrap_ready; then
          sudo -- ${lib.escapeShellArg (lib.getExe gpu.setupPackage)}
          if ! bootstrap_ready; then
            echo "bootstrap did not install the selected integration" >&2
            exit 1
          fi
        fi
      ''
    + lib.optionalString (session != null) (
      let
        source = lib.escapeShellArg (toString session.source);
        target = lib.escapeShellArg
          "/usr/local/share/wayland-sessions/${session.name}.desktop";
      in
      ''
        if ! cmp -s ${source} ${target}; then
          sudo -- install -D -m 0644 ${source} ${target}
          if ! cmp -s ${source} ${target}; then
            echo "bootstrap did not register the selected Niri session" >&2
            exit 1
          fi
        fi
      ''
    )
    + lib.optionalString
      (!gpu.enable && session == null && commands == [ ]) ":";
}
