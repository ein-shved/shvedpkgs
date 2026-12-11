{
  lib,
  buildNpmPackage,
  torrentng,
}:
buildNpmPackage {
  pname = "torrentng-webui";
  inherit (torrentng) version src;
  sourceRoot = "${torrentng.src.name}/webui";
  npmDepsHash = "sha256-yydDGm6Cesf7kPPQjhc8ywsTQga4ALhp4NU0H3JHhl0=";
  npmFlags = [ "--ignore-scripts" ];
  TNG_WEBUI_OUT_DIR = "dist";
  installPhase = ''
    runHook preInstall
    mkdir -p $out
    cp -r dist/. $out/
    runHook postInstall
  '';

  meta = {
    description = "Web interface for TorrentNG";
    homepage = "https://github.com/snapetech-org/TorrentNG";
    license = lib.licenses.agpl3Plus;
    platforms = lib.platforms.all;
  };
}
