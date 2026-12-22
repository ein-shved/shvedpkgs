# Validation Configurations

A validation configuration is a NixOS configuration used to evaluate and plan
builds for repository validation when the corresponding deployable host
configuration requires private or machine-specific values that are not present
in the public checkout.

Validation configurations MUST be separate from deployable host configurations.
They MUST NOT be exposed through `nixosConfigurations`.

The flake exposes validation configurations through:

```nix
nixosValidationConfigurations.<host>
```

Each `nixosValidationConfigurations.<host>` entry is a NixOS configuration
object for the same host as `nixosConfigurations.<host>`, evaluated with the
same base modules and host modules plus repository-owned test-only validation
stub modules.

Validation stub modules live under the repository `tests/` tree, in the
test-only module support area. The initial private-value validation stubs live
under `tests/modules/stubs/private-values/`. They provide non-secret substitute
values only for evaluation and build-planning purposes. They MUST NOT contain
real credentials, private domains, private keys, or machine-local secret
material.

Validation stub modules MAY define ordinary NixOS module options when that is
the normal interface consumed by the system. They SHOULD use existing option
interfaces instead of bypassing module ownership. For example, an age secret
substitute is provided through `age.secrets.<name>.file`, not by assigning a
computed secret `path` directly.

The initial validation stub set covers the private dependencies currently
observed to block active-host toplevel evaluation in the public checkout:

- `age.secrets.cloudflare.file`
- `age.secrets.lastfm-navidrome.file`

This list is not a complete inventory of every private, secret, or
machine-specific value that may exist in the repository or in downstream
private extensions. Additional validation substitutes may be added when a
validation target exposes another missing private dependency.

The validation configuration contract guarantees that these commands can be
used for secret-dependent active hosts:

```sh
nix eval --raw .#nixosValidationConfigurations.<Hostname>.config.system.build.toplevel.drvPath
nix build --dry-run --no-link .#nixosValidationConfigurations.<Hostname>.config.system.build.toplevel
```

The corresponding deployable host output remains:

```nix
nixosConfigurations.<host>
```

and it MUST NOT import validation stub modules implicitly.

Traceability:

- Satisfies
  [`REQ-001: Validate Secret-Dependent Hosts Without Private Material`](requirements.md#req-001-validate-secret-dependent-hosts-without-private-material).

# Project NixOS Test Runner

The project overrides `testers` through the by-name mechanism, replacing
`runNixOSTest` with its own wrapper around the upstream function. Other
upstream helpers remain available.

Tests receive the functional modules assembled in `flake.nix`, including
modules added by external project users through `.extend { modules = [ ... ]; }`.
The wrapper imports this collection from `extensions.modules`.

Test nodes receive `extensions`, `flake-inputs` and `pkgsUnstable`.
Existing standalone module arguments remain available for compatibility.
Caller special arguments take precedence; project defaults remain available
after replacing special arguments via `extendNixOS`.

Guests default to normal NixOS package assembly (`node.pkgsReadOnly = false`)
so the shared functional modules can contribute their package overlays.

Shared support does not automatically
import host policy, concrete hosts or validation stubs. Each test selects its
capabilities and supplies their intrinsic inputs.

References: [REQ-002](requirements.md#req-002-exercise-project-capabilities-in-nixos-tests),
[REQ-003](requirements.md#req-003-preserve-existing-package-and-test-use).

# Test Suite

Registered project test derivations are published as:

```nix
checks.<defaultSystem>.<case>
packages.<defaultSystem>.projectTests.<case>
```

The test registry explicitly lists module and package test cases.
Each case accepts `callPackage` dependencies and uses `testers.runNixOSTest`.
The registry names each result after its basename without the `.nix` suffix.

The by-name `projectTests` package retains its per-case aliases.
Its `checks` member contains only the registered test derivations.
The flake publishes `projectTests.checks` as its checks for `defaultSystem`.

External `extend { checks = { ... }; }` contributions merge into these
checks, with supplied names taking precedence.

References: [REQ-002](requirements.md#req-002-exercise-project-capabilities-in-nixos-tests),
[REQ-003](requirements.md#req-003-preserve-existing-package-and-test-use).

# Debian environments

## External interface

`pkgs.debian-vm` prepares Debian with its native Nix daemon and provides
an interactive launcher. All presets accept the same ordinary overrides:

```nix
debian-vm.override (old: {
  name = "example-debian-vm";
  hostname = "example";
  user = (old.user or { }) // {
    name = "user";
    plain_text_passwd = "user";
  };
  packages = (old.packages or [ ]) ++ [ "git" ];
  scripts = [ ''echo prepared > /etc/example'' ] ++ (old.scripts or [ ]);
})
```

`user` extends native cloud-init account settings, with neutral defaults
and ordinary sudo and Nix access. `packages` adds Debian package names
to the preset. `scripts` contains ordered root preparation shell text.

Override callbacks explicitly merge user fields and extend existing lists.
HM preparation precedes `old.scripts`, keeping the activation last.

`name` identifies the persistent disk and GC root; `hostname` selects
the guest hostname. Each result exposes its prepared `.image` and the
resolved offline `.packageRepository` independently of image construction.

[REQ-004](requirements.md#req-004-customize-shared-debian-environments).

## Common image preparation

The factory uses one pinned official Debian 13 cloud image and hashed
Debian package indexes. Its native APT resolver uses the exact base dpkg
status and the same architecture and installation policy as the guest.

Standard 7-Zip extracts the pinned root partition and its status through
sparse intermediate files. APT emits a SHA256 archive plan; importing
this derivation lets Nix fetch only the selected archive closure.

The build VM installs those archives offline and configures the user
before running preparation scripts in order. Script store references
declare the Nix closure copied into the guest before script execution.

A build-only read-only 9p share supplies that closure. The guest copies
selected store paths and loads their native Nix registration; final
images retain their own store and remove the build transport and seed.

Image publication follows successful preparation, an unprivileged native
daemon check and clean shutdown. The launcher creates a persistent
overlay over that immutable image and starts ordinary QEMU.

[REQ-004](requirements.md#req-004-customize-shared-debian-environments).

## Presets

`debian-gnome-vm` adds standard Debian GNOME, Git and GDM to the common
factory. Caller packages and scripts extend these preset selections.
Launching it opens the prepared graphical guest without first-boot setup.

HM presets append real activation of the selected native generation as
their final preparation stage, after caller scripts. Its closure follows
the same script-reference transport as other Nix dependencies.

Activation runs as the source profile's user with temporary build-only sudo
authorization. Successful images restore ordinary Debian sudo policy;
the non-HM presets perform no HM activation.

[REQ-004](requirements.md#req-004-customize-shared-debian-environments).

## Host Debian variants

A standalone source module publishes `debian-vm`, `debian-gnome-vm`,
`debian-hm-vm` and `debian-gnome-hm-vm` through its package overlay.
Existing assembly exports them under `packages.<system>.hm.<key>`.

The module supplies the source account name, home directory and hostname.
HM variants select `config.hm.home.activationPackage` for the activation
stage above. Package definitions remain lazy within the host package set.

Instance names combine hostname and variant. Repeated launches reuse that
disk and GC root; the factory name override separates additional
instances with the same hostname.

[REQ-004](requirements.md#req-004-customize-shared-debian-environments).

## Consumer adapters

Test adapters use the common user, package and ordered-script interface.
They supply host-store mounts, driver transport and runtime preparation
units; test account and authentication controls remain adapter settings.

Adapter scripts install runtime unit definitions and activation inputs
before HM activation. Runtime transport starts on guest boot; common
finalization preserves the consumer's selected boot target.

Deployment checks select the base-HM variant and a separate fresh-base
case for first deployment. Graphical checks select GNOME-HM with console
startup. Public packages retain their ordinary interactive startup.

[REQ-004](requirements.md#req-004-customize-shared-debian-environments).
