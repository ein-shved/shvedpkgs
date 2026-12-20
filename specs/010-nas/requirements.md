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

## REQ-002: API-key generation portal

The NAS must provide a portal for generating API keys for different services.

### Scenario: Key generation for a selected service

- GIVEN a service is connected to the portal
- WHEN an authorized user requests an API key for that service
- THEN the portal provides a key usable by that service

### Scenario: Central authentication

- WHEN a user signs in to the portal
- THEN the central authentication server authenticates the user
- AND successful authentication returns the user to the portal

## REQ-003: Music service

The NAS must provide a music service.

### Scenario: Music playback

- WHEN a user selects music available on the NAS
- THEN the music service lets the user listen to that music

### Scenario: Web interface with SSO

- WHEN a user opens the music service in a browser
- THEN the service provides a web interface
- AND the configured SSO authenticates the user
- AND the user need not manually obtain or enter an API key

### Scenario: Last.fm synchronization

- WHEN a user enables Last.fm synchronization in the music web interface
- THEN they can connect their Last.fm account there
- AND their subsequent music listens are scrobbled to that account
