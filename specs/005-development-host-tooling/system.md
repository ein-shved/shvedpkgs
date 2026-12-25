# System Specification

## Development Host Tooling

For every [development host](#development-host), the
[primary user](#primary-user) has these development tools available in
the command lookup path:

- `android-tools`
- `bear`
- `clang-tools`
- `docker`
- `file`
- `gdb`
- `gh`
- `gitFull`
- `git-lfs`
- `git-review`
- `gitaliases`
- `git-autofixup`
- `inotify-tools`
- `jq`
- `libclang.python`
- `man`
- `man-pages`
- `man-pages-posix`
- `niv`
- `nix-tree`
- `nixpkgs-review`
- `shunit2`
- `specd`
- `stdmanpages`

Development-host policy selects these packages through
`environment.developmentPackages`.

`specd` is provided by the repository package-set attribute
`pkgs.specd`, which packages the genuine SpecD CLI from the `@specd/cli`
project.

If a host is not a [development host](#development-host), or the user is
not the [primary user](#primary-user), these packages MAY NOT be available
in the command lookup path.

Traceability:

- Satisfies
  [`REQ-001: Development hosts expose required workflow tools`](requirements.md#req-001-development-hosts-expose-required-workflow-tools).

## Codex Service

The repository provides the NixOS service `services.codex` for
[REQ-003](requirements.md#req-003-persistent-primary-user-codex-remote-control).

| Option | Default / meaning |
| --- | --- |
| `enable` | `false`; installs the package and shared configuration. |
| `service.enable` | `true`; runs the app-server when Codex is enabled. |
| `package` | `pkgs.codex` |
| `user` | Existing account required by the app-server. |
| `home` | Selected account's home. |
| `codexHome` | `${home}/.codex`; configuration, authentication and state. |
| `settings` | `{}`; TOML-compatible shared system defaults. |
| `socketPath` | `null`: standard Unix socket; or an absolute custom path. |
| `remoteControl.enable` | `false`; enables outbound remote control. |

For `hardware.isDevelopment`, development policy enables the service and
remote control for the primary user with the repository's `pkgs.codex`.

When enabled, the module installs the selected package system-wide
([REQ-001](requirements.md#req-001-development-hosts-expose-required-workflow-tools)).

`service.enable` controls the persistent app-server independently of the
package and shared configuration, following the
[optional-capability contract](../001-project-architecture/requirements.md#req-006-reusable-modules-are-optional-and-disabled-by-default).

The enabled module renders `settings` and `requirements` to
`/etc/codex/config.toml` and `/etc/codex/requirements.toml`.
These files remain selected with `service.enable = false`.

When selected, systemd runs the package approximately as
`codex app-server [--remote-control] --listen unix://[<socketPath>]`.

It starts at boot as `user`, with `home` as working directory and `HOME`,
and `codexHome` as `CODEX_HOME`.

The service prepares the state directory, stays running after logout and
restarts on failure.

Repository policy supplies enabled Codex installations with
`model_reasoning_effort = "xhigh"` and `tui.vim_mode_default = true`,
with this ordered `tui.status_line`:

```toml
tui.status_line = ["thread-name", "project-name", "git-branch", "five-hour-limit", "weekly-limit", "used-tokens", "model-with-reasoning"]
```

Local CLI and app-server use Codex's native system configuration layer,
below `$CODEX_HOME/config.toml`; profiles, trusted project configuration
and CLI overrides retain their upstream precedence.

NixOS updates replace system defaults while preserving user configuration,
credentials and state.

## Standalone development homes

The source NixOS development policy selects the repository's workflow
tools. The [HM package bridge](../001-project-architecture/system.md#shared-modules)
delivers its configured packages to the native user environment.

[REQ-001](requirements.md#req-001-development-hosts-expose-required-workflow-tools).

The native Codex adapter consumes source `services.codex` and its computed
service command, environment and restart policy. The user unit retains the
configured primary user, home, state and control-socket selection.

The unit follows source `service.enable`. When it is false, the native
environment retains the CLI, `CODEX_HOME` and staged shared configuration.

The adapter replaces the NixOS system-profile PATH entry with the native
home profile and runs source preparation in that environment. System-user
ownership becomes the native user-manager identity.

The selected native unit starts with the user manager's `default.target`
and restarts on failure. The distribution enables lingering for that
account and makes its home available when the user manager starts at boot.

The distribution installs shared Codex defaults and requirements at their
original `/etc/codex` paths. Local and remote Codex retain native
configuration precedence and the same writable user configuration and state.

The profile's distribution prerequisites identify system-policy installation
and, when the service is selected, persistent user-manager setup.
Activation reports missing policy files and service-required lingering.

[REQ-003](requirements.md#req-003-persistent-primary-user-codex-remote-control),
[distribution integration](../006-graphical-hosts/system.md#graphical-home).

Source conditional MCP policy applies when its application capability is
selected, retaining its package and connection dependencies.

[REQ-004](requirements.md#req-004-use-3d-modeling-and-printing-tools-through-codex).

## FreeCAD connection

Codex connects to FreeCAD through `mcp_servers.freecad` in shared
`services.codex.settings`, for
[REQ-004](requirements.md#req-004-use-3d-modeling-and-printing-tools-through-codex).

- **Selection:** both `services.codex.enable` and
  `environment.printing3d.enable` must be true.
- **Launch:** Codex starts `${pkgs.freecad-mcp}/bin/freecad-mcp` over
  stdio, with `args = ["--host", "127.0.0.1"]`.
- **Connection:** the process reaches the
  [FreeCAD addon](../006-graphical-hosts/system.md#freecad-mcp-bridge)
  through local XML-RPC on port 9875.
- **Overrides:** settings are overrideable system defaults; users can
  disable the connection with `mcp_servers.freecad.enabled = false`.
- **Session:** tools remain discoverable with FreeCAD closed; opening
  FreeCAD starts its bridge automatically for modeling.

## SpecD CLI Package

The repository package set provides:

```nix
pkgs.specd
```

`pkgs.specd` is the package-set member for the genuine SpecD CLI from
the `@specd/cli` project. It MUST expose the `specd` command.

The package MAY carry repository patches for local SDD workflow integration,
such as local artifact names, local templates, or agent-instruction text.
Those patches MUST NOT turn `pkgs.specd` into a stub, placeholder, or
unrelated executable.

The package SHOULD behave like an ordinary package-set member under the
[`pkgs`](#pkgs) layer. It MUST NOT encode host-specific policy. Host
selection for installing `specd` belongs to [Development Host Tooling](#development-host-tooling).

The package contract is validated by a repository per-package NixOS test under
the `tests/pkgs/` test-support area. The test boots a minimal test machine with
`pkgs.specd` installed and verifies that invoking `specd` with valid inspection
arguments succeeds and reports behavior consistent with the genuine SpecD CLI.

## SpecD Bootstrap Support

The repository package set provides a supported SpecD bootstrap tool. The
tool exposes the user-facing command:

```text
specd-bootstrap
```

`specd-bootstrap` is implemented as a small Rust CLI. Rust is used because
the tool must safely inspect and update existing `specd.yaml` files instead
of relying on ad hoc shell text replacement. The CLI may invoke `specd init`
when a target project has no SpecD configuration yet, but it MUST NOT rely on
`specd init --force` as the normal update path for an existing project.

The Rust binary discovers external runtime inputs through its process
environment instead of embedding Nix store paths in the source code. It
invokes the `specd` command by name and relies on `PATH` resolution for the
SpecD CLI. It reads packaged schema assets and agent skill assets from
environment variables owned by the bootstrap package.

The Nix package for the bootstrap command wraps the Rust binary. The wrapper
adds the repository's `pkgs.specd` package to `PATH` and sets default values
for the bootstrap asset environment variables when the caller has not
already set them. This keeps the binary usable outside the Nix wrapper while
making the packaged command self-contained by default.

The command initializes or updates SpecD SDD setup in an existing target
project directory. The installed setup is sufficient for work to begin under
this repository's current SDD schema without extra setup actions.

The command-line interface is argument-driven and non-interactive, so
bootstrap and update operations can be used from tests, scripts, and CI. The
required invocation shape is:

```text
specd-bootstrap [--target <path>] --agent <agent> [--agent <agent> ...]
```

`--target` identifies the target project directory and defaults to the
current working directory (`.`). `--agent` is repeatable and selects one or
more agent skill packages to install or update, with supported values
including `codex`, `opencode`, and `kilocode`. The command provides
`--help` output describing supported agents, defaults, and options.

Bootstrap support is composed from these package-set contracts:

- a bootstrap command package exposing `specd-bootstrap`;
- a schema asset package containing this repository's current SDD schema
  file, artifact templates, and related schema assets;
- separate agent skill packages for `codex`, `opencode`, and `kilocode`.

The schema asset package exposes this layout:

```text
share/specd-bootstrap/schemas/sdd/schema.yaml
share/specd-bootstrap/schemas/sdd/templates/
```

The schema file references artifact templates with paths relative to the
schema file, such as `templates/requirements.md` and `templates/system.md`.

The bootstrap command materializes the schema file and its companion assets,
preserving their paths relative to the schema file.

The default schema reference is `./schemas/sdd/schema.yaml`. Existing local
schema references resolve relative to `specd.yaml` unless they are absolute.

Each agent skill package exposes this layout at its package output root:

```text
manifest.yaml
skills/
```

`manifest.yaml` declares the agent name, the source skill payload directory,
and the destination target-project directory where that agent expects its
skills. The manifest uses these fields:

```yaml
agent: <agent>
sourceSkillsDir: skills
destinationSkillsDir: <target-project-relative path>
```

`sourceSkillsDir` may be absolute or relative to the manifest file.
`destinationSkillsDir` is relative to the target project and MUST NOT escape
that project. The `skills/` tree is the rendered skill payload copied into
the declared destination directory. Keeping source and destination metadata
in a manifest prevents the bootstrap command from inferring agent-specific
filesystem layout from package names or payload directory names.

Runtime asset discovery uses these environment variables:

```text
SPECD_BOOTSTRAP_SCHEMA_ROOT
SPECD_BOOTSTRAP_AGENT_MANIFESTS
```

`SPECD_BOOTSTRAP_SCHEMA_ROOT` points at the packaged `schemas/sdd/` tree.
`SPECD_BOOTSTRAP_AGENT_MANIFESTS` contains a semicolon-separated list of
agent package manifest files. The Nix wrapper derives this list from the
configured agent package list by using each package's `$out/manifest.yaml`.
A caller may set this environment variable explicitly to replace the
wrapper default.

The bootstrap command performs these actions for a target project:

- parses an existing `specd.yaml` as YAML, preserving unrelated project
  configuration fields, though YAML formatting may be normalized;
- when the configured local schema and the packaged schema have the same
  string-valued YAML `name`, updates that schema file and its companion
  assets in place, preserving the configured reference and file name;
- if the schema names differ or cannot be determined, installs the schema
  assets at the default location and selects the default schema reference;
- when no SpecD configuration exists, installs the default schema assets
  before creating `specd.yaml` with
  `specd init --schema ./schemas/sdd/schema.yaml`;
- for each selected agent, reads that agent package manifest and
  materializes or updates the manifest-declared source skill payload at the
  manifest-declared destination directory;
- refuses unsupported agent targets instead of installing a different
  target's skills.

The schema asset package is sourced from the same local SDD schema tree used
by this repository's `specd.yaml`. When that repository schema changes, the
installable schema setup used by the bootstrap tool changes with it.

Agent skill packages share the same SDD workflow semantics for this
repository's schema, but each package owns the invocation syntax and
integration details required by its target agent. For example, Codex skills
install under `.codex/skills/` and use `$specd-*` invocation, while agents
that require slash invocation use their slash-style equivalents.

Reusable skill source is owned by the skill packages, not by this root
project's local `.codex/skills/` runtime directory. The root project's local
skills may be generated or installed from those packages, but they are not
the source of truth for reusable skill packaging.

The bootstrap support packages are ordinary package-set members. They MUST
NOT decide which concrete hosts install the bootstrap tool for workflow
reasons. Host installation policy remains separate from package definitions.

Traceability:

- Satisfies
  [`REQ-002: Bootstrap projects with the repository SDD setup`](requirements.md#req-002-bootstrap-projects-with-the-repository-sdd-setup).

## PrusaSlicer connection

Codex starts `pkgs.mcp-3d-printer-server` through
`mcp_servers.prusaslicer` in shared `services.codex.settings`, for
[REQ-004](requirements.md#req-004-use-3d-modeling-and-printing-tools-through-codex).

- **Selection:** both `services.codex.enable` and
  `environment.printing3d.enable` must be true.
- **Launch:** the pinned upstream server runs over stdio with
  `MCP_TRANSPORT=stdio`, `SLICER_TYPE=prusaslicer` and
  `SLICER_PATH` pointing to the packaged PrusaSlicer executable.
- **Slicing:** `slice_stl` accepts a local STL and an exported PrusaSlicer
  INI via `slicer_profile`, retaining the generated local G-code file.
  Neither the GUI nor printer credentials are needed for slicing.
- **Overrides:** connection settings are overrideable system defaults;
  users can set `mcp_servers.prusaslicer.enabled = false` locally.
