{
  pkgs,
  testers,
  callPackage,
}:
let
  session = callPackage ../lib/session.nix { };
in
testers.runNixOSTest {
  name = "niri-swaylock";
  qemu.package = pkgs.qemu;
  extraPythonPackages = python: [ python.pillow ];
  nodes.machine =
    { config, pkgs, ... }:
    let
      wallpaper = pkgs.writeText "swaylock-test-wallpaper.ppm" ''
        P3
        2 2
        255
        255 0 0  0 255 0
        0 0 255  255 255 255
      '';
      blurred = pkgs.mkblur {
        src = wallpaper;
        blur = config.hm.programs.swaylock.blur;
      };
    in
    {
      imports = [
        session.node
        ../../config/desktop/niri/niri.nix
        ../../config/desktop/kitty
      ];
      home.enable = true;
      hm.programs.swaylock = {
        enable = true;
        settings = {
          color = "000000";
          show-keyboard-layout = true;
        };
      };
      # Use the shared NixOS VM policy for managed package installation.
      home-manager.useUserPackages = true;
      hardware = {
        isGraphic = true;
        monitors = {
          DP-1 = {
            inherit wallpaper;
            aliases = [ "DP-2" ];
            resolution = "1920x1080";
            position = "0x0";
          };
          default = { inherit wallpaper; };
          HDMI-A-1.wallpaper = null;
        };
      };
      environment.etc."expected-swaylock-images".text = ''
        ${blurred}
      '';
      environment.etc."expected-swaylock-backend".text = toString pkgs.swaylock;
      virtualisation = {
        memorySize = 1536;
        cores = 1;
        qemu.options = [ "-vga none -device virtio-vga-gl -display sdl,gl=on" ];
      };
    };
  testScript =
    { ... }:
    ''
      import json
      import os
      import select
      import subprocess
      from PIL import Image

      ${session.driverHelpers}

      def diagnostics():
          for command in [
              "tail -c 32768 /tmp/niri-session.log",
              "tail -c 32768 /tmp/swaylock.log",
              user("journalctl --user -b -u niri.service --no-pager -n 100"),
              "journalctl -b _COMM=unix_chkpwd --no-pager -n 30",
              "loginctl list-sessions --no-legend",
          ]:
              try:
                  status, output = machine.execute(command, timeout=15)
                  print(f"Diagnostic: {command}: exit {status}\n{output}")
              except Exception as error:
                  print(f"Diagnostic: {command}: {error}")

      # A normal virtual DRM GPU uses host Mesa software rendering.
      os.environ.update({
          "LIBGL_ALWAYS_SOFTWARE": "true",
          "LIBGL_DRIVERS_PATH": "${pkgs.mesa}/lib/dri",
          "LD_LIBRARY_PATH": "${pkgs.mesa}/lib",
          "__GLX_VENDOR_LIBRARY_NAME": "mesa",
          "__EGL_VENDOR_LIBRARY_FILENAMES": "${pkgs.mesa}/share/glvnd/egl_vendor.d/50_mesa.json",
      })
      display_read, display_write = os.pipe()
      xvfb_log = open(machine.out_dir / "host-xvfb.log", "w")
      xvfb = subprocess.Popen([
          "${pkgs.xorg-server}/bin/Xvfb", "-displayfd", str(display_write),
          "-screen", "0", "1280x800x24", "+extension", "GLX", "-ac", "-nolisten", "tcp",
      ], pass_fds=(display_write,), stdout=xvfb_log, stderr=subprocess.STDOUT)
      os.close(display_write)
      complete = False
      try:
          assert select.select([display_read], [], [], 15)[0], "Xvfb did not publish its display"
          display = os.read(display_read, 32).decode().strip()
          assert display.isdecimal() and xvfb.poll() is None, "Xvfb failed; see host-xvfb.log"
          os.environ["DISPLAY"] = ":" + display

          machine.start()
          machine.wait_for_unit("home-manager-fixture.service")
          machine.succeed(user("niri validate -c /home/fixture/.config/niri/config.kdl"))
          rendered = machine.succeed("cat /home/fixture/.config/niri/config.kdl")
          assert 'output "DP-1"' in rendered and 'output "DP-2"' in rendered
          assert 'mode "1920x1080"' in rendered
          assert 'Mod+Q { close-window; }' in rendered
          machine.succeed("grep -Fx color=000000 /home/fixture/.config/swaylock/config")
          machine.succeed("grep -Fx show-keyboard-layout /home/fixture/.config/swaylock/config")
          machine.fail(
              "grep '^image=' /home/fixture/.config/swaylock/config"
          )

          login()
          machine.wait_until_tty_matches("1", "fixture@machine", timeout=30)
          machine.send_chars("niri-session >/tmp/niri-session.log 2>&1\n")
          machine.wait_until_succeeds(user("systemctl --user is-active niri.service"), timeout=120)
          uid = machine.succeed("id -u fixture").strip()
          find_socket = user(f"find /run/user/{uid} -maxdepth 1 -type s -name 'niri*'")
          machine.wait_until_succeeds(find_socket + " | grep .", timeout=30)
          socket = machine.succeed(find_socket).strip()
          assert socket and "\n" not in socket, socket

          def niri(command):
              return user("env NIRI_SOCKET=" + shlex.quote(socket) + " niri msg " + command)

          outputs = json.loads(machine.succeed(niri("--json outputs")))
          assert any(output.get("current_mode") is not None for output in outputs.values()), outputs
          terminal = 'printf "NIRI_RUNTIME_READY\\n"; IFS= read -r answer; printf "%s\\n" "$answer" > /tmp/niri-input'
          machine.succeed(niri("action spawn -- kitty --hold --title niri-swaylock-test --override background=#204080 --override background_opacity=1 sh -c " + shlex.quote(terminal)))
          machine.wait_until_succeeds(niri("--json windows") + " | grep -F niri-swaylock-test", timeout=60)
          windows = json.loads(machine.succeed(niri("--json windows")))
          window = next(window for window in windows if window.get("title") == "niri-swaylock-test")
          assert (window.get("app_id") or "").lower() == "kitty", window
          machine.succeed(niri(f"action focus-window --id {window['id']}"))
          assert json.loads(machine.succeed(niri("--json focused-window")))["id"] == window["id"]
          machine.succeed(niri("action screenshot-screen --path /tmp/niri-rendered.png"))
          machine.wait_until_succeeds("test -s /tmp/niri-rendered.png", timeout=15)
          machine.copy_from_machine("/tmp/niri-rendered.png")
          with Image.open(machine.out_dir / "niri-rendered.png") as captured:
              image = captured.convert("RGB")
              assert image.width >= 320 and image.height >= 200, image.size
              target = (32, 64, 128)
              matching = 0
              for pixel in image.getdata():
                  assert isinstance(pixel, tuple) and len(pixel) == 3, pixel
                  if all(abs(channel - expected) <= 8 for channel, expected in zip(pixel, target)):
                      matching += 1
              fraction = matching / (image.width * image.height)
              print("Rendered Kitty background fraction:", fraction)
              assert fraction >= 0.05, fraction

          niri_pid = machine.succeed(user("systemctl --user show niri.service -p MainPID --value")).strip()
          assert niri_pid.isdecimal() and int(niri_pid) > 0, niri_pid
          session_id = machine.succeed(
              rf"tr '\0' '\n' < /proc/{niri_pid}/environ | sed -n 's/^XDG_SESSION_ID=//p'"
          ).strip()
          assert session_id and "\n" not in session_id, session_id
          locked_hint = "loginctl show-session " + shlex.quote(session_id) + " -p LockedHint --value"
          machine.succeed(locked_hint + " | grep -Fx no")
          lock = "echo $$ > /tmp/swaylock.pid; exec swaylock --debug --ready-fd 3 3>/tmp/swaylock-ready 2>/tmp/swaylock.log"
          machine.succeed(niri("action spawn -- sh -c " + shlex.quote(lock)))
          machine.wait_until_succeeds("test -s /tmp/swaylock-ready", timeout=30)
          machine.wait_until_succeeds(locked_hint + " | grep -Fx yes", timeout=30)
          locker_pid = machine.succeed("cat /tmp/swaylock.pid").strip()
          assert locker_pid.isdecimal() and int(locker_pid) > 0, locker_pid
          locker_exe = machine.succeed(f"readlink /proc/{locker_pid}/exe").strip()
          backend = machine.succeed(
              "cat /etc/expected-swaylock-backend"
          ).strip()
          assert locker_exe.startswith(backend + "/"), locker_exe
          lock_log = machine.succeed("cat /tmp/swaylock.log")
          assert "swaylock-monitor-wrapper:" not in lock_log, lock_log
          image = machine.succeed("cat /etc/expected-swaylock-images").strip()
          expected_outputs = ["*"] + [
              name for name, output in outputs.items()
              if output.get("current_mode") is not None
              and name in ("DP-1", "DP-2")
          ]
          for output in expected_outputs:
              loaded = f"Loaded image {image} for output {output}"
              assert loaded in lock_log, lock_log

          machine.send_chars("wrong-password\n")
          machine.wait_until_succeeds("grep -F 'pam_authenticate failed:' /tmp/swaylock.log", timeout=30)
          assert machine.succeed(f"readlink /proc/{locker_pid}/exe").strip() == locker_exe
          assert not machine.succeed(f"ps -p {locker_pid} -o stat=").strip().startswith("Z")
          machine.succeed(locked_hint + " | grep -Fx yes")
          machine.succeed("test ! -e /tmp/niri-input")

          machine.send_chars("fixture-login\n")
          machine.wait_until_succeeds(f"test ! -e /proc/{locker_pid}", timeout=30)
          machine.wait_until_succeeds(locked_hint + " | grep -Fx no", timeout=30)
          machine.send_chars("unlocked\n")
          machine.wait_until_succeeds("grep -Fx unlocked /tmp/niri-input", timeout=30)
          assert machine.succeed("stat -c %u /tmp/niri-input").strip() == uid
          machine.succeed(niri("action screenshot-screen --path /tmp/niri-unlocked.png"))
          machine.wait_until_succeeds("test -s /tmp/niri-unlocked.png", timeout=15)
          machine.copy_from_machine("/tmp/niri-unlocked.png")
          machine.send_key("alt-f4")
          machine.wait_until_fails(niri("--json windows") + " | grep -F niri-swaylock-test", timeout=30)
          assert not any(window.get("title") == "niri-swaylock-test" for window in json.loads(machine.succeed(niri("--json windows"))))
          machine.succeed(user("systemctl --user is-active niri.service"))
          quit_status, quit_output = machine.execute(niri("action quit --skip-confirmation") + " 2>&1", timeout=15)
          print(f"Niri quit IPC: exit {quit_status}\n{quit_output}")
          # Quit can stop the event loop before its IPC reply is written.
          assert quit_status == 0 or (
              quit_status == 1
              and "error communicating with niri" in quit_output
              and "EOF while parsing a value" in quit_output
          ), quit_output
          machine.wait_until_succeeds(user("systemctl --user show niri.service -p ActiveState --value") + " | grep -Fx inactive", timeout=30)
          assert machine.succeed(user("systemctl --user show niri.service -p Result --value")).strip() == "success"
          machine.copy_from_machine("/tmp/swaylock.log")
          machine.copy_from_machine("/tmp/niri-session.log")
          complete = True
      except Exception:
          diagnostics()
          raise
      finally:
          cleanup_errors = []
          try:
              if machine.is_up():
                  machine.shutdown()
          except Exception as error:
              print(f"VM shutdown: {error}")
              cleanup_errors.append(str(error))
          try:
              os.close(display_read)
              xvfb.terminate()
              try:
                  xvfb.wait(timeout=5)
              except subprocess.TimeoutExpired:
                  xvfb.kill()
                  xvfb.wait(timeout=5)
          except Exception as error:
              print(f"Host display cleanup: {error}")
              cleanup_errors.append(str(error))
          xvfb_log.close()
          if complete:
              assert not cleanup_errors, cleanup_errors
    '';
}
