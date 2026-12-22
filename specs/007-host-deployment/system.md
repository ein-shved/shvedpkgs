# System Specification

## External Interface

`nixos` is a CLI for building and deploying NixOS systems and standalone
Home Manager environments. NixOS supports local and remote deployment;
HM deployment is local.

### Target and operation

Without a target name, the command uses its configured local target.
A name selects a target from the shared catalog; its kind selects the
NixOS or HM backend.

```sh
nixos build
nixos switch
nixos work switch --flake /path/to/another-source
```

`work` must be a catalog entry or the actual OS hostname.
`--flake` selects only the source; it never supplies targets or their kind.

HM commands and arguments pass unchanged to the native `home-manager` CLI.
It owns their syntax, validation, help and command effects.
NixOS retains the existing [CLI contract](#cli-and-argument-forwarding).

HM target identity follows the
[home configuration](../001-project-architecture/system.md#hm-host-and-user).

[REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host),
[REQ-004](requirements.md#req-004-deploy-standalone-home-manager-environments-with-nixos).

### Configuration source

Native Home Manager owns source selection, including its `HOME` and
`XDG_CONFIG_HOME` defaults and explicit `--file` or `--flake` options.
The backend preserves the user's arguments and environment unchanged.

Explicit sources retain their original values, including fragments.
Without a fragment, native HM selects its user or user-and-host key,
matching the [canonical home exports](../001-project-architecture/system.md#hm-host-and-user).

Catalog names select a backend, not a Home Manager configuration key.

NixOS retains the `nixos-rebuild` source-selection rules.

[REQ-004](requirements.md#req-004-deploy-standalone-home-manager-environments-with-nixos).

### Module options

NixOS and HM use the same `programs.nixos-cli` declarations, defined under
[Nix Integration](#nix-integration). Installation uses the common
[package adapter](../001-project-architecture/system.md#shared-modules).

[REQ-004](requirements.md#req-004-deploy-standalone-home-manager-environments-with-nixos).

### HM command effects

| Command | Effect |
| --- | --- |
| `build` | Build the activation package |
| `switch` | Build and activate through native HM |
| Help and completion | Describe the selected backend |

Other HM commands retain their upstream effects.
`build` never runs activation hooks.

[REQ-004](requirements.md#req-004-deploy-standalone-home-manager-environments-with-nixos).

## Host deployment

`cli::parse` produces `Invocation { target, command, tail }`.
`tail` contains only the opaque words following `command`, preserving their
order and OS representation. This stage parses no host-specific grammar.

`Target` distinguishes local selection and a named catalog host.
A leading `--` remains the delimiter under the existing
[CLI contract](#cli-and-argument-forwarding), without another target kind.

`config::Catalog::resolve_invocation` consumes the generic invocation and
returns one owned `ResolvedInvocation { name, host, invocation }`.
`host` is the selected `HostConfig`; `invocation` retains the parsed input.

The resolver supplies the exact catalog key, using the cached local name
for default target selection. Home Manager owns configuration selection.

`main` matches `host.kind` and calls only `home::run` or `deployment::run`,
passing the complete resolved invocation.

The HM backend forwards `Invocation.command_line()` to `home-manager`
in its original order and OS representation. It adds no arguments and
does not interpret the upstream command or tail.

A manually configured remote HM target returns a not-implemented error
before launching upstream or making host changes. Wrapper help remains
local; selected local HM help belongs to the native CLI.

[REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host),
[REQ-002](requirements.md#req-002-compatibility-with-nixos-rebuild-arguments),
[REQ-004](requirements.md#req-004-deploy-standalone-home-manager-environments-with-nixos).

### Selected home generation

Native HM resolves the selected configuration and builds its generation.
That generation contains `activate`, including the activation steps
enabled by the selected HM configuration.

[REQ-004](requirements.md#req-004-deploy-standalone-home-manager-environments-with-nixos).

### HM switch

`home::run` replaces the utility process with `home-manager` from `PATH`
as the current user. Native HM owns building, profile management and
activation, including backup options and dry-run behavior.

Process replacement preserves upstream exit status and signals.
A failed replacement returns a launch error.

The independent HM module exposes `home.bootstrap.enable`, default `false`.
Enabling it requires `home.emptyActivationPath = false`, checked by an
HM assertion. CLI installation does not enable bootstrap.

Its `home.activation.bootstrap` step follows `writeBoundary` and precedes
`linkGeneration` and `installPackages`.

Native HM dry-run handling skips bootstrap execution.

`pkgs.mkHmBootstrap` compiles a ready-to-run script from native HM GPU
settings, optional selected session data and `commands`, default `[]`.
It owns their independent readiness checks and required setup.

Each command entry has `command` and optional `package`, defaulting to
`command`. A command may be an executable name or an absolute path;
an absent command selects installation of its apt package.

The native module supplies the selected Niri desktop entry when enabled.
Bootstrap installs it under `/usr/local/share/wayland-sessions` using a
per-user project filename and the selected package's `niri-session` path.

`home.bootstrap.debianIntegration`, default `false`, selects installation
of the Debian `swaylock` and `fuse3` packages when their required distro
helpers are absent. Standard apt refresh and installation preserve PAM.

Session and Debian preparation also apply when GPU integration is disabled.
A script with no selected preparation is a no-op.

The activation step invokes the compiled script without arguments.
Bootstrap data and the activator follow the selected source and key.

Bootstrap uses ordinary sudo for the selected setup when needed.
The distribution's sudo policy determines authentication and prompting.
The HM backend does not consume the CLI's sudo settings.

The script checks selected preparation, runs required setup and rechecks.
Only setup children use administrative privileges; activation stays in
the user's native HM process.

Matching setup requires the selected driver's `/run/opengl-driver` link,
the upstream tmpfiles configuration and its persistent GC root.
Only mismatches run the selected upstream `non-nixos-gpu-setup` executable.

A failed bootstrap stops subsequent activation steps and can be retried.

Bootstrap invokes `sudo` through `PATH`.
A missing executable stops subsequent activation steps.

[REQ-004](requirements.md#req-004-deploy-standalone-home-manager-environments-with-nixos).

### Target configuration and completion

`HostConfig` owns the connection, account and sudo settings once.
`Kind::Home` identifies the HM backend without additional settings.
Local targets have no remote address.

NixOS sudo settings are booleans with enabled defaults,
including for bare commands.

Legacy catalog entries remain NixOS targets. HM JSON uses `kind = "home"`.
Account, address and sudo fields remain common settings.

Kind names `home` and `nixos` are case-insensitive. Omission selects NixOS;
unknown names are rejected. Omitted sudo fields keep enabled defaults.

`NIXOS_CLI_CONFIG` identifies the flat [target catalog](#env-and-target-catalog).
The module supplies both sudo flags for every installation,
with local HM kind selection.

The [runtime hostname entry](#local-name-at-runtime) selects the default
backend from the same catalog as named targets.

Only catalog names and the runtime hostname select targets.
Other words remain opaque for both backends and reach upstream unchanged.
Informational commands perform no host preparation or activation.

Completion supplies catalog candidates and forwards adjusted shell context
to the selected backend's native Bash or Zsh provider. HM grammar belongs
to the pinned Home Manager provider, NixOS grammar to `nixos-rebuild`.

[REQ-004](requirements.md#req-004-deploy-standalone-home-manager-environments-with-nixos).

## Architecture Overview

The `nixos` command is implemented as a Rust CLI crate. Like other local
packages, its code lives in `pkgs by-name`. A Nix wrapper passes the path
to a host catalog JSON file to the executable through ENV;
the external `nixos-rebuild` performs the update.
Basis: [REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host).

### Modules and APIs

- **`cli`**
  - Composition and responsibility: defines the utility's own arguments,
    selects the target and preserves opaque arguments for the backend.
  - API: takes argv and catalog names; returns the three-field `Invocation`
    defined under [Host deployment](#host-deployment), without evaluation.
  - Main crate: [clap](https://docs.rs/clap/latest/clap/).
  - Basis:
    [REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host),
    [REQ-002](requirements.md#req-002-compatibility-with-nixos-rebuild-arguments),
    [REQ-004](requirements.md#req-004-deploy-standalone-home-manager-environments-with-nixos).
- **`config`**
  - Composition and responsibility: reads the host catalog from a JSON file,
    selects access and update settings, and adds the local name.
  - API: loads the ENV catalog and [local name](#local-name-at-runtime),
    exposes names for parsing/completion, and resolves `Invocation` into
    `ResolvedInvocation` under [Host deployment](#host-deployment).
  - Main crates: [serde](https://serde.rs/) and
    [serde\_json](https://docs.rs/serde_json/latest/serde_json/).
  - Basis:
    [REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host).
- **`deployment`**
  - Composition and responsibility: adapts target settings into a
    `nixos-rebuild` invocation and starts the process.
  - API: takes `ResolvedInvocation`, replacing
    the process with `nixos-rebuild`; a failed launch returns an error.
    An absent remote address means local execution.
  - Dependencies: process execution uses `std::process` from the Rust standard library.
  - Basis:
    [REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host),
    [REQ-002](requirements.md#req-002-compatibility-with-nixos-rebuild-arguments).
- **`home`**
  - Composition and responsibility: delegates a local home command to HM.
  - API: takes `ResolvedInvocation` and replaces the process with native
    `home-manager`, preserving the command and tail under
    [Host deployment](#host-deployment).
  - Basis:
    [REQ-004](requirements.md#req-004-deploy-standalone-home-manager-environments-with-nixos).
- **`mkHmBootstrap` package constructor**
  - Composition and responsibility: compiles preactivation checks and setup.
  - API: takes native HM GPU settings, optional session data and the
    command selections defined under [HM switch](#hm-switch).
    It produces `hm-bootstrap`, which returns without activating the home.
  - Basis:
    [REQ-004](requirements.md#req-004-deploy-standalone-home-manager-environments-with-nixos).
- **`completion`**
  - Composition and responsibility: provides host names, completes the
    utility's own arguments, and adapts native backend completion.
  - API: `complete(words, cursor, catalog) → Candidates` provides suggestions
    for the current command line position. Uses the CLI definition from `cli`
    and the catalog from `config`.
  - Main crate:
    [clap\_complete](https://docs.rs/clap_complete/latest/clap_complete/)
    for the utility's own arguments; a separate adapter handles upstream.
  - Basis:
    [REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host),
    [REQ-002](requirements.md#req-002-compatibility-with-nixos-rebuild-arguments),
    [REQ-004](requirements.md#req-004-deploy-standalone-home-manager-environments-with-nixos).

The APIs describe operations and the data they exchange. The entry point connects
the modules into two flows: command execution and completion output.

### Nix Integration

NixOS and HM import the same CLI module through their aggregators.
The Nix side consists of shared option declarations, catalog generation,
a regular Rust package, and a wrapper.

[REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host),
[REQ-004](requirements.md#req-004-deploy-standalone-home-manager-environments-with-nixos).

The module declares the `programs.nixos-cli` options regardless of their values:

- `enable`: boolean. When enabled, the module generates the catalog
  and installs the configured package in `environment.systemPackages`.
- `remoteAddress`: nullable nonempty string, default `null`.
  A configured address publishes a NixOS host as a remote target under
  the [catalog generation rules](#remote-catalog-generation),
  independently of `enable` and the host's role.
- `useSudo`: boolean, default `true`. Use sudo when updating the host.
- `askSudoPassword`: boolean, defaults to the target host's
  `config.security.sudo.wheelNeedsPassword`.
  Request the sudo password.

`mkExtendableSystems` adds NixOS configurations to
`extensions.nixosConfigurations`, and the module builds the catalog from them.

HM bootstrap follows the privilege boundary under [HM switch](#hm-switch).

Remote catalog entries come from NixOS configurations in
[host assembly](../001-project-architecture/system.md#host-assembly).

#### Remote Catalog Generation

For [REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host),
remote catalog generation selects hosts with a configured
`config.programs.nixos-cli.remoteAddress`.

Each selected target uses two names:

- The host's key in `nixosConfigurations`.
- `config.networking.hostName`, if it differs from the key.

User settings come from the corresponding host's configuration under the
[catalog entry contract](#env-and-target-catalog).
`programs.nixos-cli.useSudo` and `programs.nixos-cli.askSudoPassword`
map to the `use_sudo` and `ask_sudo_password` fields, respectively.
Both names publish the same settings for one target.
Key names are overlaid on hostname aliases and take precedence.
Hostname alias collisions are resolved by the standard attrset merge
provided by `nixpkgs.lib`, without a separate collision check.

#### Package and Wrapper

For [REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host),
the module writes the [target catalog](#env-and-target-catalog) as JSON.
It installs `pkgs.nixos-cli.override { catalog = <path to JSON>; }`.

The Rust package uses `rustPlatform.buildRustPackage`.
`makeWrapper` exposes `nixos-rebuild` and the CLI built from the project's
pinned Home Manager input through `PATH`. It sets `NIXOS_CLI_CONFIG` to
the catalog path read by [Rust `config`](#env-and-target-catalog).

The invoking configuration adds an addressless entry under its declared
hostname. This entry overlays published targets and supplies local settings.

[REQ-004](requirements.md#req-004-deploy-standalone-home-manager-environments-with-nixos).

The package remains a regular member of the package set under the
[`pkgs` boundary](../001-project-architecture/system.md#pkgs).
Command installation policy belongs to
[Development Host Tooling](../005-development-host-tooling/system.md#development-host-tooling)
([that section's REQ-001](../005-development-host-tooling/requirements.md#req-001-development-hosts-expose-required-workflow-tools)).
Policy in `config/` selects module enablement for development hosts.
The module supports explicit enablement and disablement independently of role;
update targets are determined by the catalog.

### Main Interactions

1. The wrapper passes the file path through ENV; `config` reads the catalog
   and adds the [local name](#local-name-at-runtime). `cli::parse` receives
   the names and argv; `config` resolves its parsed invocation ([REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host)).
2. `main` matches the resolved host's `kind` and calls `home::run` for
   [HM deployment](#host-deployment) or `deployment::run` for the
   [NixOS execution rules](#update-execution)
   ([REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host),
   [REQ-002](requirements.md#req-002-compatibility-with-nixos-rebuild-arguments),
   [REQ-004](requirements.md#req-004-deploy-standalone-home-manager-environments-with-nixos)).
3. During completion, `completion` receives command line context from the shell,
   target names from `config`, the utility's own argument definitions from `cli`,
   and upstream suggestions through the selected backend's shell provider
   ([REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host),
   [REQ-002](requirements.md#req-002-compatibility-with-nixos-rebuild-arguments),
   [REQ-004](requirements.md#req-004-deploy-standalone-home-manager-environments-with-nixos)).

## CLI and Argument Forwarding

`clap` parses arguments using a shared CLI definition with dynamically
added host subcommands
([REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host),
[REQ-002](requirements.md#req-002-compatibility-with-nixos-rebuild-arguments)).

```text
nixos [<host>] [--] [<nixos-rebuild arguments>...]
```

- The first argument selects a host on an exact name match and is removed
  from upstream. Otherwise, the target is local and the argument remains
  in upstream. This rule also applies to `help`
  ([REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host)).
- Wrapper options apply before the first upstream argument or `--`.
  A leading `--` disables host selection and is reserved as a separator.
  Only the boundary `--` is removed; subsequent separators and options
  remain in upstream
  ([REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host),
  [REQ-002](requirements.md#req-002-compatibility-with-nixos-rebuild-arguments)).
- `-h`/`--help` and `-V`/`--version` are also available after the host;
  empty upstream arguments show help. After successful catalog initialization,
  including [local name](#local-name-at-runtime) handling,
  these invocations exit with code 0.
  Help reflects the available hosts and generates valid examples for them
  ([REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host),
  [REQ-002](requirements.md#req-002-compatibility-with-nixos-rebuild-arguments)).
- Upstream arguments retain their order, values, and OS representation.
  Explicit arguments take precedence over catalog settings
  ([REQ-002](requirements.md#req-002-compatibility-with-nixos-rebuild-arguments)).

## ENV and Target Catalog

`NIXOS_CLI_CONFIG` selects one JSON file mapping host names to target settings:

```json
{"machine": {"use_sudo": false}, "remote": {"target_host": "server"}}
```

The entry matching the current OS hostname supplies local settings.
An omitted `target_host` means local execution; an omitted `kind` selects
NixOS. Both sudo flags default to enabled.

[REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host),
[REQ-004](requirements.md#req-004-deploy-standalone-home-manager-environments-with-nixos).

If no path is set in ENV, the catalog is empty. After loading it,
the [local name is added](#local-name-at-runtime).
An inaccessible file or invalid configuration stops the invocation.

[REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host).

A target entry contains:

- `target_host`: optional remote address obtained from `remoteAddress`.
  `user`: optional connection user; when absent, SSH settings apply
  ([REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host)).
- `use_sudo`: whether sudo is needed; defaults to yes
  ([REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host)).
- `ask_sudo_password`: whether to request the sudo password; defaults to yes
  when absent. The password itself is not stored in the configuration
  ([REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host)).

`nixos-rebuild` selects the source configuration for the update
([REQ-002](requirements.md#req-002-compatibility-with-nixos-rebuild-arguments)).

### Local Name at Runtime

For [REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host),
[REQ-004](requirements.md#req-004-deploy-standalone-home-manager-environments-with-nixos),
`config` obtains the current OS hostname after loading the catalog.

If that name is absent, it adds local settings only in process memory.
The `os-release` ID `nixos` selects NixOS; other or unavailable IDs use
the HM default.

`/etc/os-release` takes precedence; `/usr/lib/os-release` is used only
when the primary file is missing. Other read failures keep the HM default.

An existing entry keeps its settings; its omitted kind still selects NixOS.
Failure to obtain the hostname causes the invocation to fail.

Default target selection and explicit hostname selection resolve the same
catalog entry. All catalog names participate in CLI help and completion.
An inserted default entry is never written to the JSON file.

The declared hostname must match the OS hostname for local settings to apply.
Sharing the local hostname with a different remote target is an invalid
configuration.

## Update Execution

- For a named remote target, `deployment` adds `--target-host` with the address
  and user from the catalog; SSH determines an unspecified user.
  A local target does not add this argument. An explicit `--target-host`
  fully replaces catalog access settings; sudo for that target is specified
  explicitly. `nixos-rebuild` handles the SSH connection
  ([REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host),
  [REQ-002](requirements.md#req-002-compatibility-with-nixos-rebuild-arguments)).
- Building is local by default; an explicit `--build-host` moves it elsewhere.
  The `nixos-rebuild` operation determines whether the selected target is activated
  ([REQ-002](requirements.md#req-002-compatibility-with-nixos-rebuild-arguments)).
- If `--target-host` is not specified explicitly, a local target with UID ≠ 0
  receives `--sudo`. A named remote target with sudo enabled receives
  `--ask-sudo-password` when password prompting is enabled, otherwise `--sudo`;
  when sudo is disabled, neither argument is added automatically.
  `--ask-sudo-password` already implies sudo; `nixos-rebuild` handles the prompt.
  Explicit arguments take precedence; an explicit `--sudo` preserves the selected
  password prompting mode
  ([REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host),
  [REQ-002](requirements.md#req-002-compatibility-with-nixos-rebuild-arguments)).
- `deployment` always adds `--recreate-lock-file` and
  `--no-write-lock-file` to `nixos-rebuild` for [REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host).
  Nix resolves inputs afresh without writing the system-flake lock.
- `deployment` replaces the current process with `nixos-rebuild`, passing
  separate arguments while preserving the environment, working directory,
  and standard streams. The upstream exit code or signal becomes the result of `nixos`
  ([REQ-002](requirements.md#req-002-compatibility-with-nixos-rebuild-arguments)).

## Completion

Completion supports Bash and Zsh through the selected backend's native
provider, with catalog names and the utility's own options supplied by
`completion`, `config` and `cli`.

[REQ-001](requirements.md#req-001-updating-the-local-or-a-named-remote-host),
[REQ-002](requirements.md#req-002-compatibility-with-nixos-rebuild-arguments),
[REQ-004](requirements.md#req-004-deploy-standalone-home-manager-environments-with-nixos).

The package installs `share/bash-completion/completions/nixos` and
`share/zsh/site-functions/_nixos`. Standard Bash completion and Zsh
`compinit` load these adapters.

They query the installed wrapper in its ENV completion mode, passing
shell words and cursor position. This mode returns completion context
and candidates without executing a deployment backend.

In the first position, catalog names, wrapper options and upstream
operations are combined. After target selection, host names are no longer
suggested. Wrapper boundaries follow the [CLI rules](#cli-and-argument-forwarding).

Each shell adapter uses the provider from the same package as its backend
CLI. It removes the selected host and boundary delimiter, substitutes the
native command name and adjusts the cursor, retaining other arguments.

Bash uses `COMP_WORDS` and `COMP_CWORD`, returning `COMPREPLY`.
Zsh uses `words` and `CURRENT` with native Zsh completion output.
Upstream owns command, option and contextual value suggestions.
