# System Specification

## External Interface

### Select the HM desktop

In an HM host's source NixOS configuration:

```nix
hardware.isGraphic = true;
```

[REQ-003](requirements.md#req-003-provide-a-graphical-user-environment-through-standalone-hm).

### Statusbar

Waybar's built-in modules and CSS provide per-monitor Niri window titles
and workspace pagers, a tray and a PulseAudio slider revealed on click.

Waybar uses nm-applet for network controls, SwayNC for notifications
and pavucontrol for full audio settings.

Left-clicking the clock opens a three-month popup. Escape or an outside
click closes it. Right-clicking opens a separate tiled window with all
twelve months and arrows to change the year.

Both views arrange localized `gtk::Calendar` widgets in a `gtk::Grid`
and highlight today.

[REQ-004](requirements.md#req-004-provide-a-statusbar-on-graphical-hosts).

### Environment boundary

| Part | Managed by |
| --- | --- |
| Niri, Kitty, Waybar | HM |
| Fonts, XDG and user-session configuration | HM |
| Portable applications and shell configuration | HM |
| User audio daemons, units and configuration | HM |
| Kernel GPU driver and device permissions | Distribution |
| Login and privileged session services | Distribution |
| Required PAM and system keyring integration | Distribution |

The delivered profile documents its distribution prerequisites.

[REQ-003](requirements.md#req-003-provide-a-graphical-user-environment-through-standalone-hm).

The existing NixOS mechanisms below retain their NixOS scope.

## Graphical home

The full source NixOS configuration evaluates shared desktop policy.
Native HM adapters read its selected values and generated user artifacts.

Composition follows the
[shared-module interface](../001-project-architecture/system.md#shared-modules).

Optional native HM bootstrap provides host preparation through
[Host Deployment](../007-host-deployment/system.md#hm-switch).

[REQ-003](requirements.md#req-003-provide-a-graphical-user-environment-through-standalone-hm).

### Desktop and session configuration

The native desktop adapter translates source font, Qt, Niri and XDG portal
settings into native HM declarations and retains the selected session applet.
Shared native `hm` modules retain portable desktop and application policy.

Native `niri-flake.homeModules.niri` is composed directly into HM and
provides configuration helpers, the session package and portal integration.

Shared Niri policy obtains helpers inside its deferred `hm` module from
`config.lib.niri`, independently of the checked outer HM result.

The configured Niri session starts Waybar and the existing application
workflow. The distribution supplies a working systemd user session, D-Bus,
logind device access, NetworkManager and a polkit authority.

HM supplies user fonts, themes, application associations and portal policy.
Source display-manager, locale and privileged-service effects retain their
NixOS scope. The distribution owns its display manager and login policy.

Optional HM bootstrap registers the selected native Niri session in the
system login menu. Its per-user project entry preserves distribution and
other users' session entries; GDM and PAM remain distribution-managed.

The shell adapter maps selected source aliases, completion, VTE and prompt
settings to native HM modules. HM generates their shell integration once;
portable custom hooks use native `hm` or `hmModules` declarations.

[REQ-003](requirements.md#req-003-provide-a-graphical-user-environment-through-standalone-hm).

### Session locking

`pkgs.swaylock-monitor-wrapper` takes a selected `swaylock` package and an
`images` map through `.override`. Map keys are monitor selectors, with
`default` selecting the fallback image; values are prepared image paths.

A reusable module extends native `programs.swaylock` with `blur`, an
ImageMagick geometry string defaulting to `0x20`. It preserves native
enablement and wraps only enabled, non-null selected packages.

The shared HM bridge supplies source `hardware.wallpaperMonitors` to this
module. It applies `pkgs.mkblur` at build time; desktop policy selects
enablement and native settings. The wrapper performs no runtime blur.

The Rust wrapper takes a bounded read-only `wlr-output-management` v2
snapshot. Connector names, descriptions and space-joined make/model/serial
strings select current head names; composite matching needs all three fields.

Resolved image options precede the unchanged native argument tail. Exec uses
the selected backend through PATH. Discovery failures warn and use the
default image while delegating locking and authentication to that backend.

Standalone HM retains the distribution PAM-aware backend described under
[Credentials and distribution prerequisites](#credentials-and-distribution-prerequisites).

[REQ-003](requirements.md#req-003-provide-a-graphical-user-environment-through-standalone-hm).

### User audio

The source evaluates the existing PipeWire and PulseAudio policy files.
The native audio adapter selects their generated user configuration and
complete user units, including vendor definitions and source overrides.

PulseAudioFull remains the sound server with its shared extra configuration.
PipeWire retains disabled audio, PulseAudio and ALSA compatibility modes;
WirePlumber follows that compositor-only selection.

Native unit links and target dependencies participate in HM activation.
The distribution supplies kernel devices, access permissions and privileged
audio integration, including realtime scheduling.

[REQ-003](requirements.md#req-003-provide-a-graphical-user-environment-through-standalone-hm).

### Generic Linux graphics

The HM profile enables upstream `targets.genericLinux` and its GPU
integration. Its `gpu.setupPackage` owns the persistent tmpfiles driver
link; HM activation reports when that setup is absent or outdated.

Kernel driver selection and device permissions remain distribution-owned.
Proprietary Nvidia configurations supply the exact distribution driver
version and matching hash through the upstream HM GPU options.

[REQ-003](requirements.md#req-003-provide-a-graphical-user-environment-through-standalone-hm).

### Credentials and distribution prerequisites

The shared pass module supplies pass-otp and private setup. Its GnuPG agent
selection and computed settings map to HM's user GPG agent; setup keeps
the existing runtime ordering described in [GPG runtime](#gpg-runtime).

[REQ-001](requirements.md#req-001-full-access-to-pass).

The distribution provides GNOME Keyring and its normal-login PAM unlock.
HM uses that same persistent Secret Service, with matching login and
keyring passwords. Session locking uses the distribution's PAM-aware swaylock.

[REQ-002](requirements.md#req-002-persistent-password-storage-for-applications).

The profile selects source Chromium policy and native-messaging artifacts
for distribution installation. The distribution installs those artifacts
at their original paths; activation reports missing policy.

[REQ-002](requirements.md#req-002-persistent-password-storage-for-applications).

The profile's prerequisites document identifies required distribution
services, permissions, login integration and browser-policy locations.
Activation reports these external dependencies and detected missing files.

Explicit Debian bootstrap can install its required distro swaylock and
FUSE3 packages under the
[bootstrap contract](../007-host-deployment/system.md#hm-switch).

[REQ-003](requirements.md#req-003-provide-a-graphical-user-environment-through-standalone-hm).

## Pass integration

Reference: [REQ-001](requirements.md#req-001-full-access-to-pass).

The pass module owns `programs.pass`. Enabling it installs upstream pass with
pass-otp and enables the NixOS GnuPG agent. Package and agent integration work
without graphical services or Home Manager. Host policy selects this feature.

Private host configuration supplies these optional inputs:

- `programs.pass.gpgid`: GPG key file. Setup identifies the key by its
  machine-readable fingerprint and imports it if the secret key is absent.
- `programs.pass.giturl`: password repository URL. With both inputs, setup
  clones it into the user's pass store, following the repository's default
  branch. An existing Git-backed store is retained.

Key import precedes repository preparation. A missing input skips its dependent
setup. Private setup applies with active [primary Home Manager integration](../001-project-architecture/system.md#primary-user-home-manager-integration)
and uses the [primary account](../001-project-architecture/system.md#primary-user). Its execution belongs to
[GPG runtime](#gpg-runtime).

## GPG runtime

Reference: [REQ-001](requirements.md#req-001-full-access-to-pass).

The pass module declares `pass-setup.service` in the primary user's HM
environment. This user oneshot is wanted by `default.target` and ordered after
`sockets.target`. HM activation installs the unit; the user manager runs private
setup in its runtime environment. Successful completion marks setup ready and
keeps the unit active with `RemainAfterExit=yes`. HM's normal service reload
applies changed setup commands during an existing session. Setup and later pass
commands share the user's runtime socket directory.

This avoids a pre-login keyboxd retaining the database lock while later clients
use a different socket.

## Application password storage

Reference:
[REQ-002](requirements.md#req-002-persistent-password-storage-for-applications).

For the [graphical role](../002-host-classification/system.md#host-role-flags), desktop policy enables
`services.gnome.gnome-keyring.enable`. The login and configured Lemurs PAM
services enable `pam_gnome_keyring` startup and unlocking. Automatic unlock
requires matching account and keyring passwords.

## Browser password policy

Reference:
[REQ-002](requirements.md#req-002-persistent-password-storage-for-applications).

Graphical host browser policy selects ungoogled-chromium and sets the managed
`PasswordManagerEnabled = false` policy for Brave, Chromium and Google Chrome.
Additional browser configurations must supply an equivalent managed policy
disabling built-in website password saving.

## FreeCAD MCP bridge

`environment.printing3d.enable` installs the customized FreeCAD GUI.
[Joint selection](../005-development-host-tooling/system.md#freecad-connection)
adds its MCP bridge for
[REQ-004](../005-development-host-tooling/requirements.md#req-004-use-3d-modeling-and-printing-tools-through-codex).

### Delivery

- The normal by-name package `pkgs.freecad-mcp` supplies the server and
  addon from one pinned `neka-nat/freecad-mcp` revision. Its patch phase
  configures addon startup.
- `pkgs.freecad-mcp.addon` is a small derivation linking its root to the
  package's `share/freecad/Mod/FreeCADMCP`. Joint selection supplies this
  field through `freecad-wayland.customize.modules`.
- The server uses its own Python environment; no runtime download is needed.

### Startup

- The packaged addon sets `auto_start_rpc = true` using upstream
  `load_settings` / `save_settings` before the upstream autostart callback
  on each GUI launch.
- Settings use `FreeCAD.getUserAppDataDir()/freecad_mcp_settings.json`.
  Other fields and writable user preferences are preserved.
- FreeCAD loads `InitGui.py` at startup, so the first normal GUI launch
  starts the bridge without workbench selection. Its default listener
  is loopback port 9875.
