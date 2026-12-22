{
  lib,
  rustPlatform,
  clippy,
  makeWrapper,
  writeText,
  swaylock,
  images ? { },
}:
let
  imageMap = writeText "swaylock-images.json" (builtins.toJSON images);
in
rustPlatform.buildRustPackage {
  pname = "swaylock-monitor-wrapper";
  version = "0.1.0";

  src = lib.cleanSource ./src;
  cargoLock.lockFile = ./src/Cargo.lock;

  nativeBuildInputs = [ makeWrapper ];
  nativeCheckInputs = [ clippy ];
  preCheck = ''
    cargo clippy --offline --locked --all-targets \
      -j "$NIX_BUILD_CORES" -- -D warnings
  '';

  postInstall = ''
    makeWrapper $out/bin/swaylock-monitor-wrapper $out/bin/swaylock \
      --prefix PATH : ${lib.makeBinPath [ swaylock ]} \
      --add-flags "--images ${imageMap} --"
  '';

  meta = {
    description = "Resolve stable monitor selectors before running swaylock";
    mainProgram = "swaylock";
    platforms = lib.platforms.linux;
  };
}
