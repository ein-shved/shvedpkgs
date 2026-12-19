# Requirements

## REQ-001: Declarative Authelia accounts

Authelia users, groups and memberships must be defined authoritatively in
Nix, while passwords remain managed by Authelia at runtime.
Passwords and hashes must stay outside public Nix configuration.

### Scenario: Initial account provisioning

- WHEN a managed instance starts without an account database
- THEN its database contains the declared users and group memberships
- AND it can start without passwords declared in Nix

### Scenario: Authoritative Nix account configuration

- WHEN a managed instance starts after Nix configuration is applied
- THEN users, groups and memberships match that configuration
- AND undeclared users are removed

### Scenario: Runtime password preservation

- WHEN a declared user's password changes at runtime
- AND the managed instance restarts
- THEN the current password hash is preserved
- AND the configured metadata and group memberships stay unchanged
- AND passwords and hashes remain outside public Nix configuration
