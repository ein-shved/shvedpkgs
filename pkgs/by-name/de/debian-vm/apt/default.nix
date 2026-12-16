{
  lib,
  fetchurl,
  runCommand,
  writeText,
  linkFarm,
  _7zz,
  apt,
  python3,
  dpkg,
  baseImage,
  metadata,
  packages,
}:
let
  status =
    runCommand "debian-13-dpkg-status"
      {
        nativeBuildInputs = [ _7zz ];
      }
      ''
        7zz x -so ${baseImage} 0.img | cp --sparse=always /dev/stdin root.img
        7zz x -so root.img var/lib/dpkg/status > "$out"
        test -s "$out"
      '';
  indexes = map (index: {
    path = fetchurl { inherit (index) url sha256; };
    origin = builtins.head (lib.splitString "/dists/" index.url);
  }) metadata.indexes;
  indexInputs = writeText "debian-indexes.json" (builtins.toJSON indexes);
  requested = writeText "debian-requested.json" (builtins.toJSON packages);
  plan =
    runCommand "debian-13-package-plan.json"
      {
        nativeBuildInputs = [
          apt
          dpkg
          python3
        ];
      }
      ''
        python3 ${./resolve-packages.py} ${status} ${indexInputs} \
          ${requested} "$out"
      '';
  archives = builtins.fromJSON (builtins.readFile plan);
  debs = linkFarm "debian-13-package-debs" (
    map (archive: {
      name = builtins.baseNameOf archive.url;
      path = fetchurl { inherit (archive) url sha256; };
    }) archives
  );
in
runCommand "debian-13-package-repository" { nativeBuildInputs = [ dpkg ]; } ''
  mkdir -p "$out/pool"
  for archive in ${debs}/*; do
    ln -s "$archive" "$out/pool/$(basename "$archive")"
  done
  cd "$out"
  dpkg-scanpackages --multiversion pool /dev/null > Packages
''
