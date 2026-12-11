{
  lib,
  rustPlatform,
  torrentng,
  makeWrapper,
  libGL,
  libxkbcommon,
  wayland,
  xorg,
}:
rustPlatform.buildRustPackage {
  pname = "torrentng-desktop";
  inherit (torrentng) version src;
  cargoRoot = "crates/torrentng-desktop";
  buildAndTestSubdir = "crates/torrentng-desktop";
  cargoHash = "sha256-u+0tLYx0trvQnbeBOzNMgn0J9/RXv2BErX80KFZcmls=";
  nativeBuildInputs = [ makeWrapper ];
  TORRENTNGD_BIN = lib.getExe torrentng;

  postInstall = ''
    wrapProgram $out/bin/torrentng-desktop \
      --prefix LD_LIBRARY_PATH : ${
        lib.makeLibraryPath [
          libGL
          libxkbcommon
          wayland
          xorg.libX11
          xorg.libXcursor
          xorg.libXi
          xorg.libXrandr
        ]
      } \
      --prefix PATH : ${lib.makeBinPath [ torrentng ]}
  '';

  meta = {
    description = "Native desktop client for a local or remote TorrentNG server";
    homepage = "https://github.com/snapetech-org/TorrentNG";
    license = lib.licenses.agpl3Plus;
    mainProgram = "torrentng-desktop";
    platforms = lib.platforms.linux;
  };
}
