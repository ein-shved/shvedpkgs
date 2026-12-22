# Requirements

## REQ-001: Updating the local or a named remote host

The project's `nixos` utility must let users update an installed NixOS system
through `nixos-rebuild`. The local host is the default target; a remote host
is selected by name without repeating connection and update settings.

### Scenario: Local target by default

- GIVEN NixOS is installed on the local host
- WHEN the user invokes `nixos` to update without selecting another target
- THEN the local host is updated

### Scenario: Remote target by name

- GIVEN access and updates are configured for a remote host running NixOS
- AND the remote host is reachable
- WHEN the user selects that host by name when invoking `nixos` to update
- THEN the selected remote host is updated
- AND the user does not need to supply additional connection or update flags

### Scenario: Remote update with a sudo password

- GIVEN a reachable remote host is configured to update using sudo with a password
- WHEN the user selects that host by name when invoking `nixos` to update
- THEN the sudo password is requested when needed
- AND the selected host is updated after the correct password is entered
- AND the user does not need to supply additional connection or update flags

### Scenario: Current local repository inputs

- GIVEN the system flake refers to a local repository
- AND its lock file is absent or records an older repository revision
- WHEN the user updates the system
- THEN the update uses the revision selected by the repository source reference
- AND no newly generated system-flake lock is persisted

## REQ-002: Compatibility with nixos-rebuild arguments

This requirement applies to NixOS targets.

The `nixos` utility must support all `nixos-rebuild` arguments, preserving
their meaning, and allow them to be used together with its own arguments.
Exceptions for `switch` and `test` on hosts that require a reboot are defined
in [REQ-003](#req-003-updating-hosts-that-require-a-reboot).

The fixed flake-input policy in
[REQ-001](#req-001-updating-the-local-or-a-named-remote-host)
is an additional exception.

### Scenario: Preserving the meaning of nixos-rebuild arguments

- GIVEN the user has selected a valid `nixos-rebuild` operation and arguments
- WHEN the user passes them through `nixos`
- THEN the operation and arguments retain their `nixos-rebuild` meaning,
  subject to the exceptions above

### Scenario: Combining arguments

- WHEN the user invokes `nixos` with the utility's own arguments and `nixos-rebuild` arguments
- THEN the utility's own arguments apply as intended
- AND the `nixos-rebuild` arguments retain their meaning,
  subject to the exceptions above

## REQ-003: Updating hosts that require a reboot

This requirement applies to NixOS targets.

The `nixos` utility must support hosts that, because of memory constraints,
can apply a new configuration only after a reboot.

### Scenario: Switch applies the configuration through a reboot

- GIVEN the selected host is configured to apply configurations only after a reboot
- WHEN the user invokes `nixos <host> switch`
- THEN the new configuration is prepared for the next boot
- AND the host reboots after successful preparation
- AND the new configuration is applied only after the reboot

### Scenario: Preparation failure does not trigger a reboot

- GIVEN the selected host is configured to apply configurations only after a reboot
- WHEN the user invokes `nixos <host> switch`, but preparing the configuration for boot fails
- THEN the invocation fails
- AND the host does not reboot

### Scenario: Test is unavailable for a host that requires a reboot

- GIVEN the selected host is configured to apply configurations only after a reboot
- WHEN the user invokes `nixos <host> test`
- THEN the invocation fails
- AND the new configuration is not activated and the host does not reboot

### Scenario: Other operations retain their meaning

- GIVEN the selected host is configured to apply configurations only after a reboot
- WHEN the user selects an operation other than `switch` or `test`
- THEN the operation retains its `nixos-rebuild` meaning
- AND an explicit `boot` only prepares the configuration for the next boot without rebooting

## REQ-004: Deploy standalone Home Manager environments with nixos

The nixos utility must build and apply a selected standalone HM environment
locally for its existing primary account, preserving the
established NixOS deployment interface and behavior.

### Scenario: Apply the selected HM configuration

- GIVEN Nix and the target account already exist
- WHEN the user selects an HM configuration and its source through nixos
- THEN the selected configuration can be built and applied
- AND activation runs as the configured user

### Scenario: Installed HM target is the local default

- GIVEN the HM environment installs its configured nixos command
- WHEN that user invokes nixos switch without selecting another target
- THEN the configured local HM environment is selected
- AND an explicit source overrides configured source defaults

### Scenario: Native Home Manager arguments

- GIVEN a local HM target and a valid Home Manager command and arguments
- WHEN the user passes that command and its arguments through nixos
- THEN they retain their native Home Manager meaning
- AND backup options and other upstream options are accepted unchanged
- AND an explicit flake source retains native configuration selection,
  including when no configuration fragment is supplied

### Scenario: Remote HM deployment is not implemented

- GIVEN a remote HM target is configured
- WHEN the user selects that target through nixos to build or apply its home
- THEN the invocation fails with an explicit not-implemented error
- AND no build, remote connection, host preparation or activation is attempted

### Scenario: Build does not apply the environment

- WHEN the user builds a local HM configuration through nixos
- THEN its activation package is built without activation or host setup

### Scenario: NixOS updates retain their established behavior

- WHEN the selected target is NixOS
- THEN its local and remote updates retain their established semantics
- AND upstream argument forwarding remains governed by REQ-002

### Scenario: First application prepares the host

- GIVEN the selected HM environment enables bootstrap
- AND required graphics integration is absent
- WHEN the user applies the graphical HM environment through nixos
- THEN the host receives the required preparation
- AND requests administrative access when needed
- AND successful preparation is retained across reboots
- AND successful preparation allows user-environment activation

### Scenario: Existing preparation is reused

- GIVEN the selected HM environment enables bootstrap
- AND graphics integration already matches the selected configuration
- WHEN the environment is applied again, including after reboot
- THEN privileged preparation is not repeated

### Scenario: Required preparation fails

- GIVEN the selected HM environment enables bootstrap
- AND required graphics preparation cannot complete
- WHEN the user applies the graphical HM environment through nixos
- THEN the invocation fails and subsequent activation steps do not run
- AND a later invocation can retry the preparation

### Scenario: Informational commands leave the host untouched

- WHEN the user requests help or completion
- THEN the utility does not perform graphics preparation or activation
