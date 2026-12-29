{
  lib,
  rustPlatform,
  clippy,
  pkg-config,
  gtk3,
  gtk-layer-shell,
  wrapGAppsHook3,
}:
rustPlatform.buildRustPackage {
  pname = "waybar-calendar";
  version = "0.1.0";

  src = lib.cleanSource ./src;
  cargoLock.lockFile = ./src/Cargo.lock;

  nativeBuildInputs = [
    pkg-config
    wrapGAppsHook3
  ];
  buildInputs = [
    gtk3
    gtk-layer-shell
  ];
  nativeCheckInputs = [ clippy ];
  preCheck = ''
    cargo clippy --offline --locked --all-targets \
      -j "$NIX_BUILD_CORES" -- -D warnings
  '';

  meta = {
    description = "Localized Waybar clock with three-month and year calendars";
    mainProgram = "waybar-calendar";
    platforms = lib.platforms.linux;
  };
}
