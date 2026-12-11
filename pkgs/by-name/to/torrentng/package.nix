{
  lib,
  rustPlatform,
  fetchFromGitHub,
}:
rustPlatform.buildRustPackage {
  pname = "torrentng";
  version = "0.1.0-unstable-2026-12-08";
  src = fetchFromGitHub {
    owner = "snapetech-org";
    repo = "TorrentNG";
    rev = "e2ed2478d333f437a9f9beaaab860f803fca7412";
    hash = "sha256-bgH2V4rU9FNDD2tJWjxUF3pHuOVNaUCTXUzht4HnEwc=";
  };

  cargoHash = "sha256-u3d+4gYkaW0QbaBNd2gnk85MlbCVbcNZciaxtJp4t/s=";
  cargoBuildFlags = [
    "-p"
    "torrentngd"
  ];
  cargoTestFlags = [
    "-p"
    "torrentngd"
  ];
  meta = {
    description = "Native Rust BitTorrent server";
    homepage = "https://github.com/snapetech-org/TorrentNG";
    license = lib.licenses.agpl3Plus;
    mainProgram = "torrentngd";
    platforms = lib.platforms.linux;
  };
}
