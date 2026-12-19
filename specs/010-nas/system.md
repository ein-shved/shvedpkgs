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

### Secret generation

[REQ-001](requirements.md#req-001-declarative-authelia-accounts).

| Secret option within an instance | Type and default |
| --- | --- |
| `secrets.generate.enable` | Boolean; `false`. |
| `secrets.jwtSecretFile` | Nullable path; `null`. |
| `secrets.storageEncryptionKeyFile` | Nullable path; `null`. |

Key generation applies only when the instance and
`secrets.generate.enable` are enabled, independently of `users`.
Otherwise it adds no effects or generator dependencies.

## Configuration synchronization

[REQ-001](requirements.md#req-001-declarative-authelia-accounts).

Account changes restart Authelia. Native `preStart` runs a Rust helper built
with `rustPlatform.buildRustPackage`; it uses `serde_yaml` to apply Nix
accounts, retain password hashes and remove undeclared logins.

## NAS authentication service

[REQ-001](requirements.md#req-001-declarative-authelia-accounts).

| Interface or name | Value |
| --- | --- |
| Public entry point | `https://home.shved.org/auth` |
| Native backend address | `tcp://127.0.0.1:9092/auth` |
| Authelia instance | `nas` |
| Native access default | `one_factor` |

| Initial account setting | Value |
| --- | --- |
| Declared group and membership | `admin` |
| Enabled | `true` |
| Login | `config.user.name` |
| Display name | `config.user.humanName` |
| Email | `config.user.mail` |

`config.user.mail` must be a nonempty string.
