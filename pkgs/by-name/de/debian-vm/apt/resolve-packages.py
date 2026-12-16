import json
import lzma
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys


status, metadata, requested, output = sys.argv[1:]
root = Path.cwd()
shutil.copyfile(status, root / "status")
sources = []
origins = {}
for number, index in enumerate(json.loads(Path(metadata).read_text())):
    repository = root / f"repository-{number}"
    repository.mkdir()
    with lzma.open(index["path"]) as source:
        with (repository / "Packages").open("wb") as target:
            shutil.copyfileobj(source, target)
    sources.append(f"deb [trusted=yes arch=amd64] file:{repository} ./")
    origins[f"file:{repository}/"] = index["origin"] + "/"

for directory in [
    "etc/apt.conf.d",
    "etc/sources.list.d",
    "etc/preferences.d",
    "lists/partial",
    "archives/partial",
]:
    (root / directory).mkdir(parents=True, exist_ok=True)
(root / "etc/sources.list").write_text("\n".join(sources) + "\n")
config = root / "apt.conf"
config.write_text(
    f'''
Dir::Etc "{root}/etc";
Dir::Etc::main "apt.conf";
Dir::Etc::parts "apt.conf.d";
Dir::Etc::sourcelist "sources.list";
Dir::Etc::sourceparts "sources.list.d";
Dir::State "{root}";
Dir::State::status "{root}/status";
Dir::State::extended_states "{root}/extended_states";
Dir::State::lists "{root}/lists";
Dir::Cache::archives "{root}/archives";
Dir::Cache::pkgcache "{root}/pkgcache.bin";
Dir::Cache::srcpkgcache "{root}/srcpkgcache.bin";
Dir::Log "{root}/log";
Dir::Bin::dpkg "{shutil.which('dpkg')}";
APT::Architecture "amd64";
APT::Architectures {{ "amd64"; }};
APT::Install-Recommends "true";
APT::Sandbox::User "";
Acquire::Languages "none";
Acquire::ForceHash "sha256";
'''
)
environment = os.environ | {"APT_CONFIG": str(config), "LC_ALL": "C"}
subprocess.run(["apt-get", "update"], env=environment, check=True)
plan = subprocess.run(
    [
        "apt-get",
        "--assume-yes",
        "--no-remove",
        "--print-uris",
        "install",
        *json.loads(Path(requested).read_text()),
    ],
    env=environment,
    check=True,
    text=True,
    stdout=subprocess.PIPE,
).stdout
print(plan, file=sys.stderr)
archives = []
for line in plan.splitlines():
    if not line.startswith("'"):
        continue
    uri, _, _, digest = shlex.split(line)
    algorithm, sha256 = digest.split(":", 1)
    if algorithm.upper() != "SHA256" or len(sha256) != 64:
        raise ValueError(f"APT did not provide a SHA256 archive: {line}")
    origin = next(prefix for prefix in origins if uri.startswith(prefix))
    archives.append({
        "url": origins[origin] + uri[len(origin):],
        "sha256": sha256,
    })
Path(output).write_text(json.dumps(archives, indent=2) + "\n")
