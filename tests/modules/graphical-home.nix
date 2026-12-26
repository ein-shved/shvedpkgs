{
  lib,
  extensions,
  pkgs,
  testers,
  callPackage,
}:
let
  flake = extensions.flake-inputs.self;
  passFixture = callPackage ./stubs/credential-storage/pass-fixture.nix { };
  pinentry = callPackage ./stubs/credential-storage/pinentry.nix { };
  home =
    (flake.extendHomes {
      hosts.graphical = {
        system = "x86_64-linux";
        configs = [
          ./fixtures/standalone-hm/graphical.nix
          {
            networking.hostName = "graphical-host";
            programs.pass = {
              gpgid = passFixture.key;
              giturl = passFixture.repository;
            };
            programs.gnupg.agent.pinentryPackage = lib.mkForce pinentry;
            hm.systemd.user.systemctlPath = "/usr/bin/systemctl";
            hm.xdg.enable = true;
            hm.xdg.dataHome = "/home/fixture/.local/hm-share";
          }
        ];
      };
    }).homeConfigurations."fixture@graphical-host";
  cfg = home.config;
  codexClient = import ./stubs/codex-config-client.nix {
    pkgs = home.pkgs;
    inherit lib;
  };
  codexPreferences = pkgs.writeText "debian-codex-preferences.toml" ''
    model_verbosity = "low"
    [tui]
    vim_mode_default = false
  '';
  policyPython = pkgs.python3.withPackages (python: [ python.websocket-client ]);
  screenCastPage = pkgs.writeTextDir "index.html" (
    builtins.readFile ./fixtures/standalone-hm/screencast.html
  );
  screenCastProbe = ./fixtures/standalone-hm/screencast.py;
  checks = {
    desktop =
      cfg.programs.niri.enable
      && cfg.programs.kitty.enable
      && cfg.programs.waybar.enable
      && cfg.programs.anyrun.enable;
    session =
      builtins.elem home.pkgs.niri cfg.systemd.user.packages
      && cfg.programs.waybar.systemd.targets == [ "niri.service" ];
    graphics = cfg.targets.genericLinux.enable && cfg.targets.genericLinux.gpu.enable;
    fixtureRoles =
      home.pkgs.isLaptop && home.pkgs.isDevelopment && cfg.home.stateVersion == "25.11";
    development = cfg.systemd.user.services.codex.Install.WantedBy == [ "default.target" ];
    credentials =
      cfg.programs.gpg.enable && cfg.services.gpg-agent.enable && !cfg.services.gnome-keyring.enable;
    prerequisites =
      cfg.xdg.dataFile ? "shvedpkgs/distribution/README"
      && cfg.home.activation ? checkDistributionPrerequisites;
    shell =
      cfg.programs.bash.enable
      && cfg.programs.bash.shellAliases.gs == "git status"
      && cfg.programs.starship.enable;
    portableFiles =
      cfg.programs.kitty.settings.allow_remote_control == "yes"
      && cfg.programs.niri.settings.input.keyboard.xkb.layout == "us,ru";
  };
  preparePass = pkgs.writeShellScript "prepare-debian-pass-fixture" ''
    export PATH=${lib.makeBinPath passFixture.node.systemd.services.pass-fixture.path}:$PATH
    ${passFixture.node.systemd.services.pass-fixture.script}
  '';
  registration = pkgs.closureInfo {
    rootPaths = [
      home.activationPackage
      cfg.targets.genericLinux.gpu.setupPackage
      policyPython
      preparePass
    ];
  };
  prepare = pkgs.writeShellScript "prepare-debian-home-test" ''
    set -eux
    if [[ ! -e /var/lib/hm-debian-fixture/ready ]]; then
      /usr/bin/nix-store --load-db < ${registration}/registration
      mkdir -p /var/lib/hm-debian-fixture
      touch /var/lib/hm-debian-fixture/ready
    fi
    touch /run/hm-debian-ready
  '';
  makeDebian = import ./fixtures/standalone-hm/debian.nix { inherit lib; };
  policyProbe = pkgs.writeText "effective-browser-policy.py" ''
    import json
    import time
    import urllib.request
    import websocket

    targets = json.load(urllib.request.urlopen("http://127.0.0.1:9222/json"))
    print("DevTools targets:", json.dumps(targets), flush=True)
    target = next(t for t in targets if t.get("type") == "page")
    print("Browser target:", target["url"], flush=True)
    connection = websocket.create_connection(target["webSocketDebuggerUrl"], suppress_origin=True)
    print("DevTools connected", flush=True)
    connection.send(json.dumps({"id": 0, "method": "Page.navigate",
      "params": {"url": "chrome://policy"}}))
    while True:
        navigation = json.loads(connection.recv())
        if navigation.get("id") == 0:
            break
    print("Policy navigation:", json.dumps(navigation), flush=True)
    assert "error" not in navigation, navigation
    assert not navigation.get("result", {}).get("errorText"), navigation
    expression = """(() => {
      const rows = [];
      function visit(root) {
        for (const element of root.querySelectorAll('*')) {
          if (element.tagName === 'POLICY-ROW')
            rows.push((element.shadowRoot || element).textContent);
          if (element.shadowRoot) visit(element.shadowRoot);
        }
      }
      visit(document);
      return rows;
    })()"""
    expected = {
        "PasswordManagerEnabled": "false",
        "DefaultSearchProviderEnabled": "true",
        "DefaultSearchProviderName": "DuckDuckGo",
        "DefaultSearchProviderSearchURL": "https://duckduckgo.com/?q={searchTerms}",
        "DefaultSearchProviderSuggestURL": "https://duckduckgo.com/ac/?q={searchTerms}&type=list",
    }
    for request_id in range(1, 61):
        connection.send(json.dumps({"id": request_id, "method": "Runtime.evaluate",
          "params": {"expression": expression, "returnByValue": True}}))
        while True:
            result = json.loads(connection.recv())
            if result.get("id") == request_id:
                break
        if request_id == 1:
            print("First policy evaluation:", json.dumps(result), flush=True)
        rows = result.get("result", {}).get("result", {}).get("value", [])
        matching = {}
        for row in rows:
            fields = row.split()
            if fields and fields[0] in expected:
                matching[fields[0]] = " ".join(fields)
        if expected.keys() <= matching.keys():
            for name, value in expected.items():
                row = matching[name]
                print(row)
                assert value in row and "Platform" in row and "OK" in row, row
            break
        time.sleep(1)
    else:
        print("Last policy evaluation:", json.dumps(result), flush=True)
        raise AssertionError("Effective browser policies were not displayed")
  '';
in
testers.runNixOSTest {
  name = "graphical-home";
  # The test runner's minimal QEMU omits OpenGL and virgl support.
  qemu.package = pkgs.qemu;
  nodes.machine =
    { config, ... }:
    let
      debian = makeDebian {
        vm = home.pkgs.debian-gnome-hm-vm;
        backdoorText = config.systemd.units."backdoor.service".text;
        packages = [ "swaylock" "fuse3" ];
        scripts = [ ''
          systemctl set-default multi-user.target
          pam-auth-update --package
          cat >> /etc/pam.d/login <<'EOF'
          auth optional pam_gnome_keyring.so
          session optional pam_gnome_keyring.so auto_start
          EOF
          ${preparePass}
        '' ];
      };
    in
    {
      assertions = lib.mapAttrsToList (name: assertion: {
        inherit assertion;
        message = "Standalone graphical home contract: ${name}";
      }) checks;
      virtualisation = {
        fileSystems."/" = {
          device = "/dev/vda1";
          fsType = "ext4";
        };
        memorySize = 1536;
        cores = 1;
        directBoot.enable = false;
        useDefaultFilesystems = false;
        diskImage = "debian.qcow2";
        mountHostNixStore = true;
        qemu.forceAccel = false;
        qemu.options = [
          "-vga none -device virtio-vga-gl -display sdl,gl=on"
        ];
        additionalPaths = [
          home.activationPackage
          policyProbe
          screenCastPage
          screenCastProbe
        ];
      };
      systemd.services.backdoor.unitConfig.RequiresMountsFor = [ "/nix/store" ];
      systemd.services.backdoor.requires = [ "hm-debian-prepare.service" ];
      systemd.services.backdoor.after = [ "hm-debian-prepare.service" ];
      # Only the launch description uses NixOS. The guest boots Debian's own
      # root filesystem, kernel and init; the backdoor is fixture transport.
      system.build.debianTestImage = debian.image;
    };
  testScript =
    { nodes }:
    ''
      import atexit
      import json
      import os
      import shlex
      import shutil
      import subprocess
      import time
      from pathlib import Path

      # Host software rendering backs an ordinary virtual DRM GPU. The guest
      # runs the delivered native session and needs no renderer override.
      os.environ.update({
          "DISPLAY": ":99",
          "LIBGL_ALWAYS_SOFTWARE": "true",
          "LIBGL_DRIVERS_PATH": "${pkgs.mesa}/lib/dri",
          "LD_LIBRARY_PATH": "${pkgs.mesa}/lib",
          "__GLX_VENDOR_LIBRARY_NAME": "mesa",
          "__EGL_VENDOR_LIBRARY_FILENAMES": "${pkgs.mesa}/share/glvnd/egl_vendor.d/50_mesa.json",
      })
      with open(machine.out_dir / "host-xvfb.log", "w") as xvfb_log:
          xvfb = subprocess.Popen([
              "${pkgs.xorg-server}/bin/Xvfb", ":99", "-screen", "0",
              "1280x800x24", "+extension", "GLX", "-ac", "-nolisten", "tcp",
          ], stdout=xvfb_log, stderr=subprocess.STDOUT)

      def stop_xvfb():
          xvfb.terminate()
          try:
              xvfb.wait(timeout=5)
          except subprocess.TimeoutExpired:
              xvfb.kill()
              xvfb.wait(timeout=5)

      atexit.register(stop_xvfb)
      for attempt in range(100):
          assert xvfb.poll() is None, "Host display fixture exited; see host-xvfb.log"
          if Path("/tmp/.X11-unix/X99").is_socket():
              break
          time.sleep(0.1)
      else:
          raise AssertionError("Host display fixture did not become ready")

      subprocess.run([
          "${pkgs.qemu}/bin/qemu-img", "create", "-f", "qcow2", "-F", "qcow2",
        "-b", "${nodes.machine.system.build.debianTestImage}",
        str(machine.state_dir / "debian.qcow2")
      ], check=True)
      shutil.copyfile("${prepare}", machine.shared_dir / "hm-debian-prepare")
      start_all()
      machine.wait_until_succeeds("test -e /run/hm-debian-ready", timeout=900)
      machine.succeed(". /etc/os-release; test \"$ID:$VERSION_ID\" = debian:13")
      machine.succeed("grep -F Debian /proc/version; test -x /usr/bin/swaylock")
      machine.succeed(
          "test -L /home/fixture/.nix-profile",
          "test -f /home/fixture/.config/niri/config.kdl",
          "test ! -e /etc/sudoers.d/hm-image-*",
      )

      uid = machine.succeed("id -u fixture").strip()

      def user(command):
          environment = f"export XDG_RUNTIME_DIR=/run/user/{uid}; "
          environment += f"export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/{uid}/bus; "
          return "su - fixture -c " + shlex.quote(environment + command)

      def no_interactive_sessions(_last=False):
          # logind also lists the lingering manager itself as a session.
          sessions = json.loads(machine.succeed(
              "loginctl list-sessions --json=short"
          ))
          print("logind sessions:", sessions, flush=True)
          return all(
              session["uid"] != int(uid) or session["class"] == "manager"
              for session in sessions
          )

      login_count = 0

      def login():
          global login_count
          login_count += 1
          machine.wait_for_unit("getty@tty1.service")
          machine.wait_until_tty_matches("1", "login: ", timeout=60)
          machine.send_chars("fixture\n")
          machine.wait_until_tty_matches("1", "Password:", timeout=30)
          machine.send_chars("fixture-login\n")
          machine.wait_until_succeeds(f"systemctl is-active user@{uid}.service")
          # A lingering manager can already be active before tty login.
          shell_ready = f'$1 == {uid} && $2 == "bash" && $3 ~ /[+]/ {{ found = 1 }} END {{ exit !found }}'
          machine.wait_until_succeeds(
              "ps -t tty1 -o uid=,comm=,stat= | awk " + shlex.quote(shell_ready), timeout=60
          )
          ready = f"/run/user/{uid}/hm-tty-ready-{login_count}"
          machine.send_chars(f'test -t 0 && test "$(id -u)" = {uid} && : > {ready}\n')
          machine.wait_until_succeeds(
              f'test -f {ready} && test "$(stat -c %u {ready})" = {uid}', timeout=60
          )

      login()
      assert not no_interactive_sessions()
      machine.wait_for_unit("nix-daemon.socket")
      machine.succeed(user("NIX_REMOTE=daemon /usr/bin/nix-store --check-validity ${home.activationPackage}"))
      machine.succeed("install -d -o fixture -g fixture /home/fixture/.codex")
      machine.succeed("install -o fixture -g fixture ${codexPreferences} /home/fixture/.codex/config.toml")
      activation = machine.succeed(user("${home.activationPackage}/activate"), timeout=180)
      assert "Missing or outdated distribution policy:" in activation
      assert "Persistent Codex requires distribution lingering:" in activation
      assert "${cfg.xdg.dataHome}/shvedpkgs/distribution/README" in activation
      machine.succeed("cp -Lr ${cfg.xdg.dataHome}/shvedpkgs/distribution/etc/. /etc/")
      machine.succeed("loginctl enable-linger fixture")
      machine.succeed(user("systemctl --user restart codex.service"))
      machine.succeed("${lib.getExe cfg.targets.genericLinux.gpu.setupPackage}")
      machine.succeed("test $(readlink /run/opengl-driver) = ${cfg.targets.genericLinux.gpu.drivers}")
      machine.wait_until_succeeds(user("systemctl --user is-active pass-setup.service"))
      assert machine.succeed(user("pass show fixture")).strip() == "fixture-secret"
      machine.succeed(user("pass otp --help | grep -F 'pass otp'"))
      for command in ["adb", "bear", "clangd", "codex", "docker", "gdb", "gh", "git-clang-format", "man", "niv", "nix-tree", "nixpkgs-review", "nixos", "shunit2", "specd"]:
          machine.succeed(user("command -v " + command))
      assert machine.succeed(user("codex --version")).strip() == "codex-cli ${home.pkgs.codex.version}"
      machine.succeed(user("nixos --help"))
      machine.succeed(user("specd --version"))
      machine.succeed("busctl get-property org.freedesktop.RealtimeKit1 /org/freedesktop/RealtimeKit1 org.freedesktop.RealtimeKit1 MaxRealtimePriority")
      audio = machine.succeed(user("LC_ALL=C pactl info"))
      assert "Server Name: pulseaudio" in audio
      assert "module-switch-on-connect" in machine.succeed(user("pactl list short modules"))
      machine.succeed(user("pw-cli info 0"))
      machine.succeed(user("wpctl status"))
      for service, package in [
          ("pulseaudio", "${home.pkgs.pulseaudioFull}"),
          ("pipewire", "${home.pkgs.pipewire}"),
          ("wireplumber", "${home.pkgs.wireplumber}"),
      ]:
          machine.wait_until_succeeds(user(f"systemctl --user is-active {service}.service"))
          pid = machine.succeed(user(f"systemctl --user show {service}.service -p MainPID --value")).strip()
          assert pid != "0"
          assert machine.succeed(f"readlink /proc/{pid}/exe").strip().startswith(package + "/")
      machine.fail(user("systemctl --user is-active pipewire-pulse.service"))
      # Secret Service storage and dependent lookups remain unverified;
      # the real pass/GPG credential path above is covered separately.

      repeated = machine.succeed(user("${home.activationPackage}/activate"), timeout=180)
      assert "Missing or outdated distribution policy:" not in repeated
      assert "Persistent Codex requires distribution lingering:" not in repeated
      machine.shutdown()
      machine.start()
      machine.succeed("test $(readlink /run/opengl-driver) = ${cfg.targets.genericLinux.gpu.drivers}")

      # The real lingering manager starts the delivered service before login.
      machine.wait_until_succeeds("test -S /home/fixture/.codex/app-server-control/app-server-control.sock", timeout=120)
      assert no_interactive_sessions()
      codex_pid = machine.succeed(user("systemctl --user show codex.service -p MainPID --value")).strip()
      assert codex_pid != "0"
      assert machine.succeed(f"readlink /proc/{codex_pid}/exe").strip() == "${lib.getExe home.pkgs.codex}"
      for mode in ["local", "remote"]:
          effective = json.loads(machine.succeed(user("${codexClient} " + mode), timeout=90))
          assert effective["effort"] == "xhigh" and effective["verbosity"] == "low"
          assert effective["vim"] is False and effective["system_keys"] is not None
      machine.succeed("cmp ${codexPreferences} /home/fixture/.codex/config.toml")
      machine.succeed("test ! -e /home/fixture/.codex/auth.json")
      login()
      assert machine.succeed(user("pass show fixture")).strip() == "fixture-secret"
      machine.send_chars("exit\n")
      retry(no_interactive_sessions)
      assert machine.succeed(user("systemctl --user show codex.service -p MainPID --value")).strip() == codex_pid
      login()

      machine.succeed("test -e /dev/dri/card0 && test -e /dev/dri/renderD128")
      unit_paths = machine.succeed(user("systemctl --user show -p UnitPath --value")).split()
      assert "${cfg.xdg.dataHome}/systemd/user" in unit_paths, unit_paths
      swaync_unit = machine.succeed(
          user("systemctl --user show swaync.service -p FragmentPath --value")
      ).strip()
      assert swaync_unit

      def session_diagnostics(extra=None):
          diagnostics = {
              "session log": "tail -n 120 /tmp/niri-session.log",
              "user units": user("systemctl --user --no-pager --full status niri.service waybar.service"),
              "user journal": user("journalctl --user -b --no-pager -n 120 -u niri.service -u waybar.service"),
              "portal units": user("systemctl --user --no-pager --full status xdg-desktop-portal.service xdg-desktop-portal-gnome.service xdg-desktop-portal-gtk.service xdg-desktop-portal-wlr.service xdg-document-portal.service xdg-permission-store.service dbus.service"),
              "portal journal": user("journalctl --user -b --no-pager -n 120 -u xdg-desktop-portal.service -u xdg-desktop-portal-gnome.service -u xdg-desktop-portal-gtk.service -u xdg-desktop-portal-wlr.service -u xdg-document-portal.service -u xdg-permission-store.service -u dbus.service"),
              "host store mount": "findmnt -rn --mountpoint /nix/.ro-store -o FSTYPE,OPTIONS",
              "GNOME icon search": user(r"""pid=$(systemctl --user show xdg-desktop-portal-gnome.service -p MainPID --value); [[ "$pid" =~ ^[0-9]+$ && "$pid" -gt 0 ]] || exit 1; tr '\0' '\n' < "/proc/$pid/environ" | grep -E '^XDG_DATA_DIRS=' && sed -n '/icon-theme[.]cache/p' "/proc/$pid/maps" """),
              "root runtime search": f"find /run/user/{uid} -maxdepth 1 -type s -name 'niri*' 2>&1",
              "user runtime search": user(f"find /run/user/{uid} -maxdepth 1 -type s -name 'niri*'") + " 2>&1",
              "tty and sessions": "cat /dev/vcs1; ps -t tty1 -o pid=,ppid=,uid=,stat=,args=; loginctl list-sessions --no-legend",
          }
          diagnostics.update(extra or {})
          for label, command in diagnostics.items():
              try:
                  status, output = machine.execute(command, timeout=15)
                  print(f"Niri diagnostic {label}: exit {status}\n{output}")
              except Exception as error:
                  print(f"Niri diagnostic {label}: {error}")

      machine.send_chars("niri-session >/tmp/niri-session.log 2>&1\n")
      try:
          machine.wait_until_succeeds(user("systemctl --user is-active niri.service"), timeout=120)
      except Exception:
          session_diagnostics()
          raise
      machine.wait_until_succeeds(user("systemctl --user is-active waybar.service"), timeout=120)
      machine.wait_until_succeeds(user(f"find /run/user/{uid} -maxdepth 1 -type s -name 'niri*'") + " | grep .", timeout=120)
      socket = machine.succeed(user(f"find /run/user/{uid} -maxdepth 1 -type s -name 'niri*'")).strip()

      def niri(command):
          return user("NIRI_SOCKET=" + shlex.quote(socket) + " niri msg " + command)

      niri_pid = machine.succeed(user("systemctl --user show niri.service -p MainPID --value")).strip()
      assert niri_pid.isdecimal() and int(niri_pid) > 0
      niri_path = machine.succeed(
          rf"""tr '\0' '\n' < /proc/{niri_pid}/environ | sed -n 's/^PATH=//p'"""
      ).strip().split(":")
      assert "${cfg.home.profileDirectory}/bin" in niri_path, niri_path
      machine.succeed(niri("action spawn -- niri-integration kitty"))
      try:
          machine.wait_until_succeeds(niri("--json windows") + " | grep -i kitty", timeout=120)
      except Exception:
          session_diagnostics({
              "windows": niri("--json windows"),
              "application processes": f"ps -u {uid} -o pid=,ppid=,stat=,args=",
              "session environment": user("systemctl --user show-environment | grep -E '^(PATH|WAYLAND_DISPLAY|DISPLAY|NIRI_SOCKET|XDG_[A-Z_]+|LIBGL_[A-Z_]+|__EGL_VENDOR_LIBRARY_FILENAMES|__GLX_VENDOR_LIBRARY_NAME)='"),
              "compositor environment": user(r"""pid=$(systemctl --user show niri.service -p MainPID --value); test "$pid" -gt 0 && tr '\0' '\n' < "/proc/$pid/environ" | grep -E '^(PATH|WAYLAND_DISPLAY|DISPLAY|NIRI_SOCKET|XDG_[A-Z_]+|LIBGL_[A-Z_]+|__EGL_VENDOR_LIBRARY_FILENAMES|__GLX_VENDOR_LIBRARY_NAME)='"""),
          })
          raise
      windows = json.loads(machine.succeed(niri("--json windows")))
      assert any((window.get("app_id") or "").lower() == "kitty" for window in windows)
      machine.succeed(user("systemctl --user start xdg-desktop-portal-gtk.service"))
      machine.succeed(user("systemctl --user is-active xdg-desktop-portal-gtk.service"))
      try:
          machine.succeed(user("busctl --user call org.freedesktop.portal.Documents /org/freedesktop/portal/documents org.freedesktop.portal.Documents GetMountPoint"), timeout=30)
          filesystem = machine.succeed(f"findmnt -rn --mountpoint /run/user/{uid}/doc -o FSTYPE").strip()
          assert filesystem == "fuse.portal", filesystem
          for service in ["xdg-desktop-portal", "xdg-desktop-portal-gnome", "waybar"]:
              machine.wait_until_succeeds(user(f"systemctl --user is-active {service}.service"), timeout=90)
          screenshot_version = machine.succeed(user("busctl --user get-property org.freedesktop.portal.Desktop /org/freedesktop/portal/desktop org.freedesktop.portal.Screenshot version"), timeout=15).split()
          assert len(screenshot_version) == 2 and screenshot_version[0] == "u" and int(screenshot_version[1]) > 0, screenshot_version
          for name in ["org.freedesktop.Notifications", "org.erikreider.swaync.cc"]:
              machine.wait_until_succeeds(
                  user("busctl --user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus NameHasOwner s " + name) + " | grep -Fx 'b true'",
                  timeout=30,
              )
          notification_server = shlex.split(machine.succeed(user("busctl --user --auto-start=no call org.freedesktop.Notifications /org/freedesktop/Notifications org.freedesktop.Notifications GetServerInformation"), timeout=15))
          assert len(notification_server) == 5 and notification_server[:3] == ["ssss", "SwayNotificationCenter", "ErikReider"], notification_server
          print("Notification server:", notification_server)
          machine.succeed(user("systemctl --user is-active swaync.service"))
          swaync_exec = machine.succeed(
              user("systemctl --user show swaync.service -p ExecStart --value")
          )
          assert "${lib.getExe cfg.services.swaync.package}" in swaync_exec
      except Exception:
          session_diagnostics()
          raise
      # Browser policy covers the original post-reboot session only.
      machine.succeed(niri("action spawn -- chromium --no-sandbox --user-data-dir=/home/fixture/browser-test --remote-debugging-port=9222 chrome://policy"))
      machine.wait_until_succeeds("${policyPython}/bin/python3 -c \"import urllib.request; urllib.request.urlopen('http://127.0.0.1:9222/json')\"", timeout=120)
      try:
          machine.succeed("${policyPython}/bin/python3 -u ${policyProbe} > /tmp/browser-policy-probe.log 2>&1", timeout=90)
      except Exception:
          session_diagnostics({"policy probe log": "tail -c 65536 /tmp/browser-policy-probe.log"})
          raise
      print(machine.succeed("tail -c 65536 /tmp/browser-policy-probe.log", timeout=15))

      def screen_cast_probe(action):
          return "${policyPython}/bin/python3 -u ${screenCastProbe} " + action

      screen_cast_complete = False
      try:
          machine.succeed(user("systemd-run --user --unit=screen-cast-fixture --collect ${policyPython}/bin/python3 -m http.server 8765 --bind 127.0.0.1 --directory ${screenCastPage}"), timeout=15)
          machine.wait_until_succeeds("${policyPython}/bin/python3 -c \"import urllib.request; urllib.request.urlopen('http://127.0.0.1:8765/', timeout=5)\"", timeout=30)
          machine.succeed(screen_cast_probe("open") + " > /tmp/screencast-probe.log 2>&1", timeout=30)
          machine.wait_until_succeeds(
              niri("--json windows") + " | ${policyPython}/bin/python3 -c " + shlex.quote("import json,sys; assert any(w.get('title') == 'Screen sharing integration - Chromium' for w in json.load(sys.stdin))"),
              timeout=30,
          )
          browser_windows = json.loads(machine.succeed(niri("--json windows")))
          browser_window = next(window for window in browser_windows if window.get("title") == "Screen sharing integration - Chromium")
          machine.succeed(niri(f"action focus-window --id {browser_window['id']}"))
          machine.send_key("ret")
          chooser_expression = "any(w.get('title') == 'Share Screen' and w.get('app_id') == 'xdg-desktop-portal-gnome' for w in json.load(sys.stdin))"
          machine.wait_until_succeeds(
              niri("--json windows") + " | ${policyPython}/bin/python3 -c " + shlex.quote("import json,sys; assert " + chooser_expression),
              timeout=30,
          )
          chooser = next(window for window in json.loads(machine.succeed(niri("--json windows"))) if window.get("title") == "Share Screen" and window.get("app_id") == "xdg-desktop-portal-gnome")
          machine.succeed(niri(f"action focus-window --id {chooser['id']}"))
          machine.succeed(niri("action screenshot-screen --path /tmp/screencast-chooser.png"))
          machine.wait_until_succeeds("test -s /tmp/screencast-chooser.png", timeout=15)
          machine.copy_from_machine("/tmp/screencast-chooser.png")
          machine.send_key("alt-d")
          machine.send_key("alt-s")
          machine.wait_until_succeeds(
              niri("--json windows") + " | ${policyPython}/bin/python3 -c " + shlex.quote(f"import json,sys; assert not any(w['id'] == {chooser['id']} for w in json.load(sys.stdin))"),
              timeout=30,
          )
          machine.succeed(niri(f"action focus-window --id {browser_window['id']}"))
          machine.succeed(niri("action screenshot-screen --path /tmp/screencast-browser-chooser.png"))
          machine.wait_until_succeeds("test -s /tmp/screencast-browser-chooser.png", timeout=15)
          machine.copy_from_machine("/tmp/screencast-browser-chooser.png")
          # From the selected preview: choose another screen, Cancel, Share.
          machine.send_key("tab")
          machine.send_key("tab")
          machine.send_key("tab")
          machine.send_key("ret")
          machine.wait_until_succeeds(
              screen_cast_probe("state") + " | ${policyPython}/bin/python3 -c " + shlex.quote("import json,sys; assert json.load(sys.stdin)['phase'] == 'live'"),
              timeout=30,
          )
          indicator = f"any(w.get('pid') == {browser_window['pid']} and w.get('title') == 'http://127.0.0.1:8765 is sharing your screen.' for w in json.load(sys.stdin))"
          machine.wait_until_succeeds(
              niri("--json windows") + " | ${policyPython}/bin/python3 -c " + shlex.quote("import json,sys; assert " + indicator),
              timeout=30,
          )
          # Unfocused windows intentionally have 0.8 opacity in this profile.
          machine.succeed(niri(f"action focus-window --id {browser_window['id']}"))
          focused = json.loads(machine.succeed(niri("--json focused-window")))
          assert focused is not None and focused["id"] == browser_window["id"], focused
          for colour in ["red", "blue"]:
              if colour == "blue":
                  machine.succeed(screen_cast_probe("blue"), timeout=15)
              machine.wait_until_succeeds(screen_cast_probe("frame " + colour) + " >> /tmp/screencast-probe.log 2>&1", timeout=30)
          state = json.loads(machine.succeed(screen_cast_probe("state"), timeout=15))
          assert state["secureContext"] and state["phase"] == "live", state
          assert state["track"]["readyState"] == "live" and not state["track"]["muted"], state
          assert state["track"]["settings"]["displaySurface"] == "monitor", state
          frames = [json.loads(machine.succeed(f"cat /tmp/screencast-{colour}.json")) for colour in ["red", "blue"]]
          red, blue = frames
          assert all(frame["width"] >= 320 and frame["height"] >= 320 for frame in frames), frames
          assert blue["frames"] > red["frames"] and blue["mediaTime"] > red["mediaTime"], frames
          assert red["red"] >= 0.05 and blue["blue"] >= 0.05, frames
          assert blue["blue"] > red["blue"] + 0.05 and red["red"] > blue["red"] + 0.05, frames
          print("ScreenCast received frames:", frames, "track:", state["track"])
          for colour in ["red", "blue"]:
              machine.copy_from_machine(f"/tmp/screencast-{colour}.png")
              machine.copy_from_machine(f"/tmp/screencast-{colour}.json")
          screen_cast_complete = True
      except Exception:
          session_diagnostics({
              "ScreenCast probe log": "tail -c 65536 /tmp/screencast-probe.log",
              "ScreenCast browser state": screen_cast_probe("state"),
              "ScreenCast windows": niri("--json windows"),
          })
          try:
              machine.succeed(niri("action screenshot-screen --path /tmp/screencast-failure.png"), timeout=15)
              machine.wait_until_succeeds("test -s /tmp/screencast-failure.png", timeout=15)
              machine.copy_from_machine("/tmp/screencast-failure.png")
          except Exception as error:
              print(f"ScreenCast failure screenshot: {error}")
          raise
      finally:
          cleanup_errors = []
          for command in [screen_cast_probe("close"), user("systemctl --user stop screen-cast-fixture.service")]:
              try:
                  status, output = machine.execute(command, timeout=15)
                  print(f"ScreenCast cleanup: exit {status}\n{output}")
                  if status != 0:
                      cleanup_errors.append(output)
              except Exception as error:
                  print(f"ScreenCast cleanup: {error}")
                  cleanup_errors.append(str(error))
          if screen_cast_complete:
              assert not cleanup_errors, cleanup_errors
      session_diagnostics()
      assert machine.succeed(user("systemctl --user show waybar.service -p NRestarts --value")).strip() == "0"
      machine.succeed(niri(
          "action screenshot-screen --path /tmp/debian13-graphical-home.png"
      ))
      machine.wait_until_succeeds("test -s /tmp/debian13-graphical-home.png")
      machine.copy_from_machine("/tmp/debian13-graphical-home.png")
    '';
}
