# Offline Debian packages

The factory supplies requested Debian package names. `default.nix` resolves
their dependencies using native APT, the exact base image's dpkg status and
pinned Debian indexes from [debian13.json](../debian13.json).

`resolve-packages.py` runs APT against those inputs in isolated directories.
It reads archive URLs and SHA256 hashes from `apt-get --print-uris` and
writes a small JSON plan. These hashes come from the pinned package indexes.

`default.nix` imports that plan and fetches each archive with `fetchurl`,
which verifies its expected SHA256. The index SHA256 pins therefore fix
the archive hashes, while the pinned base image fixes the installed state.

The selected archives become an offline APT repository with `Packages` and
`pool/`. The image builder installs from that repository without network
access. `.packageRepository` can be built independently of the VM image.

Status extraction, index fetching and the small resolution plan use Nix
import from derivation during evaluation. Archive fetching, repository
construction and VM preparation remain separate later build stages.

The earlier static archive list was replaced so callers can select Debian
package names and let native APT resolve their dependencies automatically.
