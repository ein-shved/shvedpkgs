{
  lib,
  rustPlatform,
  fetchgit,
  clippy,
  rustfmt,
  pkg-config,
  lz4,
  makeWrapper,
  awww,
  flake-inputs,
}:
let
  dependencies = (builtins.fromTOML (builtins.readFile ./src/Cargo.toml)).dependencies;
in
assert lib.assertMsg (
  dependencies.niri-ipc.rev == flake-inputs.niri.rev
) "niri-awww: update niri-ipc's Cargo revision together with the Niri flake input.";
assert lib.assertMsg (
  dependencies.awww-ipc.tag == "v${awww.version}"
) "niri-awww: the IPC dependency must match the selected awww version.";
rustPlatform.buildRustPackage {
  pname = "niri-awww";
  version = "0.1.0";

  src = lib.cleanSource ./src;
  cargoDeps =
    (rustPlatform.importCargoLock.override {
      # Reuse the cached Nixpkgs source instead of a separate Git store path.
      fetchgit =
        args:
        if args.url == dependencies.awww-ipc.git && args.sha256 == awww.src.outputHash then
          awww.src
        else
          fetchgit args;
    })
      {
        lockFile = ./src/Cargo.lock;
        outputHashes."niri-ipc-26.4.0" = "sha256-157iQdMTPuHGHhgP+tHphYeWxRaSI1lN/m997SLgVMg=";
        outputHashes."common-0.12.1" = "sha256-owyQdC2vi0kYC119fzyVQp0J4G0t1n4xXUwryhlBbqA=";
      };

  nativeBuildInputs = [
    makeWrapper
    rustfmt
    pkg-config
  ];
  buildInputs = [ lz4 ];
  nativeCheckInputs = [ clippy ];
  preCheck = ''
    cargo clippy --offline --locked --all-targets \
      -j "$NIX_BUILD_CORES" -- -D warnings
  '';

  postInstall = ''
    wrapProgram $out/bin/niri-awww --prefix PATH : ${lib.makeBinPath [ awww ]}
  '';

  meta = {
    description = "Apply configured wallpapers as Niri monitors connect and disconnect";
    mainProgram = "niri-awww";
    platforms = lib.platforms.linux;
  };
}
