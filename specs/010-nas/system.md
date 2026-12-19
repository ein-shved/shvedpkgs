# System Specification

## External Interface

The account module extends `services.authelia.instances.<name>` alongside
the upstream NixOS module.

Reference:
[REQ-001](requirements.md#req-001-declarative-authelia-accounts).

| Option within an instance | Type and default |
| --- | --- |
| `users` | Nullable user attribute set; `null`. |
| `groups` | List of declared group names; `[]`. |

Each `users.<login>` record has these Nix fields:

| Field | Type and default |
| --- | --- |
| `displayname` | Nonempty string; the login. |
| `email` | String; `""`. |
| `groups` | List of declared group names; `[]`. |
| `enable` | Boolean; `false`. |

## Declarative Authelia account module

[REQ-001](requirements.md#req-001-declarative-authelia-accounts).

- Management applies when the native instance is enabled and `users != null`.
  The managed set must be nonempty; memberships use declared groups.

- Nix owns accounts and groups; Authelia owns private password state.
  Public `enable` maps to native `disabled = !user.enable`.
  Disabling a declared login preserves its record and hash.

- Managed accounts use the file backend and path declared in `settings`.
  Other sources, including `settingsFiles`, must not replace either.

- A new login gets a private hash of an unknown random password from
  Authelia's CLI. Native password reset requires an email address; without
  one, the login cannot complete the initial reset.

## Configuration synchronization

[REQ-001](requirements.md#req-001-declarative-authelia-accounts).

Account changes restart Authelia. Native `preStart` runs a Rust helper built
with `rustPlatform.buildRustPackage`; it uses `serde_yaml` to apply Nix
accounts, retain password hashes and remove undeclared logins.
