# niri-awww

Keeps awww wallpapers in sync with connected Niri outputs. The shared desktop
configuration starts the watcher alongside `awww.service` and supplies
`hardware.wallpaperMonitors` as JSON directly from Nix.

```sh
niri-awww --config wallpapers.json
```

```json
{
  "eDP-1": "/path/to/laptop.png",
  "Dell Inc. DELL U2723QE 123456": "/path/to/external.png",
  "default": "/path/to/fallback.png"
}
```

Selectors match connector names first, then space-separated make/model/serial,
then `default`. Missing serials use `Unknown`. Disabled outputs are skipped;
unmatched outputs keep their existing wallpaper.

The watcher uses the official `niri-ipc` client from the same pinned revision of
`ein-shved/niri` as the compositor. `Socket`, `Request`, `Response`, and `Event`
own the IPC connection and types. It subscribes before the initial output
snapshot, then refreshes on `WorkspacesChanged` and `ConfigLoaded`. The pinned
Niri reports output additions/removals through workspace topology changes.
Unchanged outputs keep their applied image.

The awww client is supplied by the package and may be overridden with `--awww`.
After applying images, the watcher queries the daemon through awww's own IPC
crate from the matching release and checks the reported image for each output.
This verifies daemon state; it is not a compositor frame-presentation fence.
Image failures, mismatched state, and IPC disconnects exit with an error so
systemd can restart the service. The user service follows Niri and awww
lifetimes; changing the Nix config restarts it.

Inspect the running service with:

```sh
systemctl --user status niri-awww.service
journalctl --user -u niri-awww.service
```

Enter the package's development environment with `nix develop .#niri-awww`.
