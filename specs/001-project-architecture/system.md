# System Concepts

## External Interface

The project is a Nix flake with these main output attributes:

| Attribute | Value |
| --- | --- |
| `nixosConfigurations.<host>` | NixOS configuration objects |
| `homeConfigurations."<user>@<hostname>"` | Native HM configurations |
| `packages.<system>` | Host package sets and default package aliases |
| `checks.<system>` | Project build checks |

HM package sets use `packages.<system>.hm.<host>`, including `pkgsUnstable`.
Here `<host>` is the key in `homes.hosts`; HM configuration names follow
the [host and user identity](#hm-host-and-user).

NixOS package paths and defaults follow the
[existing package interface](#public-package-interface).

[Hosts](requirements.md#req-007-manage-user-environments-on-an-existing-linux-system),
[packages](requirements.md#req-004-obtain-host-available-packages-with-a-simple-command),
[checks](../003-testing-infrastructure/requirements.md#req-003-preserve-existing-package-and-test-use).

### Extension attributes

- `extend args`: adjust NixOS assembly arguments.
- `extendHomes args`: adjust HM assembly arguments.

Both return the complete flake outputs, retaining custom fields and methods.
[Argument composition](#assembly-arguments) applies within each family.

[REQ-007](requirements.md#req-007-manage-user-environments-on-an-existing-linux-system).

## Host assembly

Separate NixOS and HM builders populate the flake outputs. HM derives
its source configuration through `nixpkgs.lib.nixosSystem`, then builds
a native home through `home-manager.lib.homeManagerConfiguration`.

Nixpkgs `makeExtensibleWithCustomName "extendAttrs"` provides the common
recursive object and its raw overlay interface.
The existing `mkExtendableSystems` entry remains compatible.

Both builders reuse the project's NixOS module and policy composition.
Native HM modules and adapters form the separate target composition.
Builders and option adaptation follow the boundaries below.

[REQ-007](requirements.md#req-007-manage-user-environments-on-an-existing-linux-system),
[REQ-006](requirements.md#req-006-reusable-modules-are-optional-and-disabled-by-default).

### HM host and user

An HM `hosts.<key>` record accepts `system`, `modules`, `configs`,
`hmModules` and `specialArgs`. Its key selects the host's package namespace.

Native homes are published as `homeConfigurations."<user>@<hostname>"`,
using `home.username` and the source's `networking.hostName`.

These names support Home Manager's standard current-account selection.
Each home has one public configuration name, without host-key aliases.

| Project option | HM meaning |
| --- | --- |
| `user.name` | `home.username` of the existing account |
| `user.home` | `home.homeDirectory` |
| `user.mail` | Personal email metadata |

Account creation, passwords and system groups belong to the OS.
The existing primary-account and home-alias sections below describe NixOS.

[REQ-002](requirements.md#req-002-hosts-select-a-primary-user-for-user-facing-behavior),
[REQ-007](requirements.md#req-007-manage-user-environments-on-an-existing-linux-system).

### Shared modules

HM's source is a full NixOS configuration with the upstream option graph
and the project's existing modules and policy. Shared code keeps its
NixOS option names, declarations, defaults and configuration effects.

Native HM adapters read that source and select user-level effects:

| Shared option | HM destination |
| --- | --- |
| `environment.systemPackages` | `home.packages` |

The package mapping includes the source's complete selected package list,
including NixOS baseline packages. Computing OS configuration does not
activate its services, create accounts or deploy its system closure.

Backend-specific integration stays at the adapter boundary.
OS responsibilities follow the
[environment boundary](../006-graphical-hosts/system.md#environment-boundary).

[REQ-007](requirements.md#req-007-manage-user-environments-on-an-existing-linux-system).

### Assembly arguments

The project keeps NixOS arguments at the top level and HM arguments in
`homes`. `extend` updates the former; `extendHomes` updates the latter.
`extendAttrs` accepts a nixpkgs overlay over the complete project object.

```nix
project.extendHomes {
  hosts.work.configs = [ {
    user.name = "tester";
    hm.home.stateVersion = "26.05";
  } ];
}
```

Both families accept `modules`, `configs`, `hosts` and `specialArgs`.
NixOS also retains `prefix`, `validationModules`, `defaultHost` and
flat `checks` extension arguments; initial checks remain system-keyed.

HM source lists combine host additions, the canonical project lists,
then `homes` additions. HM `specialArgs` combine host, project and home
arguments in that precedence order, with home arguments taking priority.

`homes.hmModules` and each HM host's `hmModules` contain native HM modules.
Host native modules precede family native modules; family and host
extensions append native lists alongside source module and config lists.

`defaultSystem` supplies either family's omitted host platform.
`lib.mkSystem` and `lib.mkHome` receive merged host arguments and build
their respective configuration objects.

Modules and configs append and special arguments merge, both for family
arguments and repeated host records. Later scalar fields replace earlier
values.

Unrelated project fields survive either family extension; both configuration
families remain in the result.

HM package namespaces export each final native home's evaluated `pkgs`,
retaining their `homes.hosts` keys independently of configuration names.

NixOS default aliases and validation configurations retain their existing
construction and separation from deployable hosts.

Virtual source hosts remain internal to HM assembly. HM-exported project
test runners retain the canonical NixOS interfaces and final project
configurations as their context, independently of HM host additions.

[REQ-007](requirements.md#req-007-manage-user-environments-on-an-existing-linux-system),
[packages](requirements.md#req-004-obtain-host-available-packages-with-a-simple-command),
[validation](../003-testing-infrastructure/requirements.md#req-001-validate-secret-dependent-hosts-without-private-material).

### Standalone module boundary

`mkHome` evaluates the full source with the selected platform and shared
arguments. Its source defaults `home.enable` to true for home-dependent
policy; this source flag does not select or remove the native output.

The home bridge owns `hm` in both backends. For standalone assembly,
`config.hm` projects the sole native target and the bridge adds no primary
`home-manager.users` entry. Ordinary NixOS alias behavior remains.

Native declarations belong under `hm`, including `hm.home.stateVersion`,
or in `hmModules`. Raw deferred `hm` definitions feed the target;
their evaluated `config.hm` projection never feeds its own input.

Native modules receive the evaluated source as `osConfig`. They use
their own HM `config` for target dependencies; raw declaration metadata
stays inside the builder's forwarding boundary.

The bridge preserves raw declaration sources, priorities and list order,
including package definitions. It maps identity and packages into HM
using the exact source package set, with the same role overlays.

Native `home.stateVersion` defaults to the source's `system.stateVersion`.

HM and adapter assertions validate the target. Source assertions, warnings
and `system.build.toplevel` are not forced or copied wholesale; consumed
source options retain ordinary evaluation and type errors.

Each `homeConfigurations` value is the native HM object. Its `config.home`
exposes the mapped username and home directory; package configuration
and role selection belong to the shared project options.

[REQ-002](requirements.md#req-002-hosts-select-a-primary-user-for-user-facing-behavior),
[REQ-006](requirements.md#req-006-reusable-modules-are-optional-and-disabled-by-default),
[REQ-007](requirements.md#req-007-manage-user-environments-on-an-existing-linux-system).

## Graphical home

HM desktop policy and OS integration belong to
[Graphical home](../006-graphical-hosts/system.md#graphical-home).

[REQ-003](../006-graphical-hosts/requirements.md#req-003-provide-a-graphical-user-environment-through-standalone-hm).

## Host deployment

CLI target selection and HM activation belong to
[Host Deployment](../007-host-deployment/system.md#external-interface).

[REQ-004](../007-host-deployment/requirements.md#req-004-deploy-standalone-home-manager-environments-with-nixos).

## Primary User

`modules/home/user.nix` owns the optional primary account for each host.
User-facing guarantees apply to that account; other accounts are configured
independently.

References: [REQ-002](requirements.md#req-002-hosts-select-a-primary-user-for-user-facing-behavior).

### Selection and identity

`user.name` is a login string with no default. The module tests
`options.user.name.isDefined` to select account creation without evaluating
the login. No separate `user.enable` option exists.

A configured login creates `users.users.<login>` as a normal account with a
home directory and the fields below. An undefined login creates neither.
Reading an undefined login or a login-dependent default reports the standard
missing-option-value error. Defaults stay lazy until consumed; no placeholder
or additional dependency assertion replaces that error.

### Account fields

| Option under `user` | Type | Default and use |
| --- | --- | --- |
| `humanName` | string | Login; account description. |
| `home` | string | `/home/<login>`; account home directory. |
| `password` | nullable string | `null`; forwarded to the NixOS account password option with its store-visibility semantics. |
| `extraGroups` | list of strings | Empty; extends the default supplementary groups. |
| `mail` | nullable string | `null`; email metadata for consumers. |
| `domainName` | string | `user.domainNameMaker user.humanName`. |
| `domainNameMaker` | string → string | Lowercases the human name and selects its surname using repository name helpers. |

Default supplementary groups are `wheel`, `tty`, `dialout`, `keys`, `audio`,
`adbusers`, `docker`, `input` and `nixbld`. Creating the account does not enable
additional services.

## Primary User Home Manager Integration

`flake.nix` imports the pinned Home Manager NixOS module, whose input follows
the repository's nixpkgs input. `modules/home/homedir.nix` connects its per-user
interface to the primary account through `home.enable` and the `hm` alias.

References: [REQ-002](requirements.md#req-002-hosts-select-a-primary-user-for-user-facing-behavior),
[REQ-006](requirements.md#req-006-reusable-modules-are-optional-and-disabled-by-default).

### Module boundary and enablement

`home.enable` is a boolean defaulting to `false`. A NixOS assertion requires
`home.enable -> options.user.name.isDefined`. Profile creation and alias reads
use both conditions, so an undefined login cannot fail before that assertion.

| State | Integration contribution |
| --- | --- |
| Active: enabled with a login | `home-manager.users.<login>`, `home-manager.useGlobalPkgs = true`, and `home.stateVersion` defaulting to `system.stateVersion`. HM obtains username and home from the NixOS account. |
| Inactive | No primary HM entry, activation or global-package selection. Independently configured HM users remain available through the upstream interface. |

Package installation follows upstream Home Manager configuration.
The integration keeps `home-manager.useUserPackages` at its default, `false`.

The shared `hosts/tests/vm/configuration.nix` enables
`home-manager.useUserPackages`. NixOS builds its HM packages through
`users.users.<login>.packages`.

### Alias contract

`hm` is a statically declared `types.deferredModule` with an empty declaration
default. It accepts attribute definitions, function modules and imports.
Writing it declares home configuration; enablement belongs to the integration.

| Operation | Active environment | Inactive environment |
| --- | --- | --- |
| Write `hm` | Forward raw definitions to `home-manager.users.<login>` for evaluation together with direct HM definitions. | Retain unapplied declarations without evaluating nested values or module bodies, validating HM options, or forwarding to any user. |
| Read `config.hm` | Project the final merged destination, including direct-only definitions. | Report the central inactive-primary-environment error. Independently configured HM entries, including one with the primary login, do not make the alias readable. |

Forwarding preserves definition priorities (`mkDefault`, `mkForce`), list order
and original source files. Type errors identify the declaring module; conflicts
identify both alias and direct sources, subject to normal Nix line-number
limitations. Forwarding MUST NOT use the evaluated `config.hm`; keeping the
read projection separate prevents a cycle through the destination.

Inactive declarations create no dummy or empty-name account, HM entry or
activation. Reads nested in unapplied declarations stay lazy; HM option
validation occurs when those declarations are applied. Destination construction
never forces an undefined login or substitutes an empty one.

`lib.hm` exposes HM library helpers independently of environment enablement.

### Consumers and repository policy

Consumers may write `hm.*` without account-presence or home-enablement
wrappers. Feature and role conditions still select their contributions when
active and may remain inside home declarations. Application and laziness
follow the alias contract above.

System-side reads of `config.hm` or `config.user.*` are dependencies of their
owning functionality and follow [module enablement](#modules). Missing enabled
dependencies report ordinary evaluation or option errors; consumers add no
dependency assertions or guards that silently omit enabled behavior. The
integration's login assertion is the explicit exception.

Mixed modules retain independently selected system packages, certificates and
services when home integration is off. System policy specifically providing a
primary-home workflow may follow `home.enable`.

Named hosts and boot/test profiles select `home.enable` individually.
`hosts/nixos.nix` keeps shared primary-user defaults separate.
The synthetic `generic` host selects home integration alongside its roles.

## Project Layers

Shared definitions and host policy are separated into the following layers.
Changes SHOULD preserve these boundaries unless the layer model is explicitly
revised.

References: [REQ-001](requirements.md#req-001-project-supports-multiple-personal-host-configurations),
[REQ-003](requirements.md#req-003-host-environments-are-selected-by-purpose-and-capability).

### lib

Reusable Nix helpers assemble and transform flake outputs and NixOS system
sets. They MUST NOT encode host-specific policy.

### pkgs

Package definitions and package-set extensions are exposed through a by-name
overlay. `pkgsOrigin` supplies the upstream package set before this overlay;
definitions SHOULD use it when extending or wrapping an upstream package.

Packages SHOULD remain ordinary package-set members. They may expose override
arguments but MUST NOT select user or host policy. User-facing configuration
belongs in modules or configuration policy, leaving the package usable by
unrelated consumers.

### modules

Reusable NixOS and HM interfaces own options and their behavior.
Files own or introduce options rather than apply broad repository policy;
imports and option declarations remain independent of evaluated config.

Each optional capability defaults off and permits explicit disabling.
Selection may be a flag or an explicitly supplied value, such as a login;
collection modules and fragments share their capability's condition.

Disabled functionality contributes no effects and does not evaluate
feature-only dependencies. Enabled dependencies retain ordinary evaluation
errors; deferred home declarations follow the [alias contract](#alias-contract).

`config/` and host/profile modules select these interfaces without changing
reusable defaults; roles belong to
[Host Classification](../002-host-classification/system.md).

Reference:
[REQ-006](requirements.md#req-006-reusable-modules-are-optional-and-disabled-by-default).

### config

Repository policy consumes options from NixOS, Home Manager, nixpkgs modules
and this repository's `modules` layer. Files SHOULD NOT introduce reusable
options; a needed interface belongs in `modules` and is consumed here.

## Reusable Module Selection

Defaults and dependencies follow the [module boundary](#modules) and
[HM alias contract](#alias-contract). Repository policy in `config/default.nix`
and `config/services/default.nix` uses overrideable `lib.mkDefault` values.

### Power

Source: [modules/hardware/power/default.nix](../../modules/hardware/power/default.nix).

Purpose: TBD.

Selection: `hardware.power.wakeOnPowerButtonOnly.enable`.
Repository policy: `hardware.isDevelopment`; logind policy follows that role independently.

Reference: [REQ-006](requirements.md#req-006-reusable-modules-are-optional-and-disabled-by-default).

### CIFS/keyutils

Source: [modules/os-specific/linux/keyutils/default.nix](../../modules/os-specific/linux/keyutils/default.nix).

Purpose: TBD.

Selection: `services.cifsKeyutils.enable`; reusable default: `false`.

Reference: [REQ-006](requirements.md#req-006-reusable-modules-are-optional-and-disabled-by-default).

### AVR

Source: [modules/hardware/development/programmers/avr/default.nix](../../modules/hardware/development/programmers/avr/default.nix).

Purpose: TBD.

Selection: `hardware.programmers.avr.enable`.
Repository policy: `hardware.isDevelopment`.

Reference: [REQ-006](requirements.md#req-006-reusable-modules-are-optional-and-disabled-by-default).

### STM32

Source: [modules/hardware/development/programmers/stm32/default.nix](../../modules/hardware/development/programmers/stm32/default.nix).

Purpose: TBD.

Selection: `hardware.programmers.stm32.enable`.
Repository policy: `hardware.isDevelopment`.

Reference: [REQ-006](requirements.md#req-006-reusable-modules-are-optional-and-disabled-by-default).

### KL certificates and tokens

Source: [modules/security/ca.nix](../../modules/security/ca.nix).

Purpose: TBD.

Selection: `kl.trust.enable`, `kl.nss.certificates.enable`, `kl.nss.tokens.enable`.
Repository policy: Trust: `kl.enable`; NSS: `kl.enable && hardware.isGraphic`.

Reference: [REQ-006](requirements.md#req-006-reusable-modules-are-optional-and-disabled-by-default).

KL system trust is independent of Home Manager activation.

### Image formats

Source: [config/hardware/bootable/default.nix](../../config/hardware/bootable/default.nix).

Purpose: TBD.

Selection: `formatConfigs.<format>`.
Repository policy: Image customization is imported through `config/nixos.nix`.

Reference: [REQ-006](requirements.md#req-006-reusable-modules-are-optional-and-disabled-by-default).

### Gerrit

Source: [modules/services/gerrit/default.nix](../../modules/services/gerrit/default.nix).

Purpose: TBD.

Selection: Final `services.gerrit.enable`.
Repository policy: Explicit host/profile configuration.

The canonical URL defaults to `https://${config.networking.fqdnOrHostName}`.
Set `services.gerrit.settings.gerrit.canonicalWebUrl` to override it.

Reference: [REQ-006](requirements.md#req-006-reusable-modules-are-optional-and-disabled-by-default).

### Drive standby

Source: [modules/hardware/hdparm/default.nix](../../modules/hardware/hdparm/default.nix).

Purpose: TBD.

Selection: `hardware.drives.<device>.standby.enable`.
Repository policy: Per-device selection.

Reference: [REQ-006](requirements.md#req-006-reusable-modules-are-optional-and-disabled-by-default).

### Gaming

Source: [modules/applications/misc/gaming/default.nix](../../modules/applications/misc/gaming/default.nix).

Purpose: TBD.

Selection: `environment.gaming.enable`; Steam additions also require final `programs.steam.enable`.
Repository policy: Selected by host policy.

Reference: [REQ-006](requirements.md#req-006-reusable-modules-are-optional-and-disabled-by-default).

## Packages sources

### Nixpkgs stable

The stable source uses a numeric stable branch of `NixOS/nixpkgs`. Its branch
selection policy remains unspecified.

### Nixpkgs unstable

The `unstable` flake input is pinned by `flake.lock` and imported for the host's
selected system. Host modules receive this package set as `pkgsUnstable`; the
public package interface exposes the same set with its revision and import
settings preserved.

Reference: [REQ-004](requirements.md#req-004-obtain-host-available-packages-with-a-simple-command).

## Public Package Interface

The flake exports host package sets through `packages.<system>.<host>`, where
`<system>` is the host package platform.

Reference: [REQ-004](requirements.md#req-004-obtain-host-available-packages-with-a-simple-command).

### Host package namespaces

Each namespace exports the host's `pkgs`, including overlays, host-specific
variants and the `pkgsUnstable` namespace. Every published package resolves to
the corresponding host package derivation. Stable and unstable packages remain
separately addressable.

`images` contains the host's configured image formats and takes precedence over
an identically named package-set attribute.

### Default host aliases

The default host's package namespace is also exposed directly under
`packages.<system>`, including `pkgsUnstable`. Defaults are `generic` and
`x86_64-linux`. Selecting another default host changes these aliases while
retaining other host namespaces on their platforms.

### Generic package-export host

`generic` is a synthetic NixOS configuration that applies repository modules
and overlays to obtain the default package set. Its exported packages support
individual builds and runs. Its system, VM and image builds, deployment and
boot are unsupported targets.

### Command interface

`<package>` may be a nested attribute path within the selected package set.

| Package source | Named host | Default host |
| --- | --- | --- |
| Host `pkgs` | `.#<host>.<package>` | `.#<package>` |
| Host `pkgsUnstable` | `.#<host>.pkgsUnstable.<package>` | `.#pkgsUnstable.<package>` |

Use these installables with `nix build`, or `nix run` for runnable packages:

```sh
nix build .#ShvedGaming.hello
nix run .#pkgsUnstable.hello
```

Short paths use the Nix command's selected platform. An explicit platform uses
the full output path, for example
`.#packages.x86_64-linux.ShvedGaming.pkgsUnstable.hello`. Builds and execution
still require suitable builders and compatible execution environments.
Package support and licensing follow the selected package set's settings.

### Output construction

`mkSystem` supplies `pkgsUnstable` through NixOS `specialArgs`.
`pkgs/default.nix` publishes it alongside the by-name overlay using:

```nix
final: prev: { inherit pkgsUnstable; }
```

`transformNixosPackages` in `lib/nixos-system.nix` exports `host.pkgs`, carrying
this namespace into host outputs and default aliases, including systems assembled
through `extend`. Exporting a package does not select it for installation.
