# System Specification

## External Interface

NixOS and standalone HM share the role flags and package buckets below.
For example:

```nix
hardware.isGraphic = true;
environment.graphicPackages = [ pkgs.kitty ];
```

The shared role module merges selected buckets into
`environment.systemPackages`. Standalone HM uses the
[option adapters](../001-project-architecture/system.md#shared-modules).

[REQ-005](requirements.md#req-005-host-classes-provide-package-buckets).

## Host Classification Model

NixOS and HM evaluate the same classification values for configuration and
package-set flags. Concrete hosts and profiles select their roles.

Each role defaults to disabled; its behavior applies only when enabled.

[REQ-001](requirements.md#req-001-system-classifies-hosts-by-hardware-traits-and-purpose).

## Host Role Flags

The host role flags are:

```nix
hardware.isGraphic
hardware.isLaptop
hardware.isDevelopment
hardware.isNas
```

Their meanings are:

- `hardware.isGraphic = true`: graphical behavior applies.
- `hardware.isLaptop = true`: laptop host behavior applies.
- `hardware.isDevelopment = true`: development-host behavior applies.
- `hardware.isNas = true`: NAS host behavior applies.

## Host Package Buckets

The shared role module declares these buckets:

```nix
environment.graphicPackages
environment.laptopPackages
environment.developmentPackages
environment.nasPackages
```

Selection and installation follow the
[external interface](#external-interface).

[REQ-005](requirements.md#req-005-host-classes-provide-package-buckets).

## Package-Set Host Flags

Package expressions access evaluated host classification through derived
host flags exposed in the root package set:

```nix
pkgs.isGraphic
pkgs.isLaptop
pkgs.isDevelopment
pkgs.isNas
```

The repository package-set overlay introduces these flags into `pkgs` for the
evaluated host package set.

This makes host classification available to package expressions that need
host-specific variation.

These values correspond directly to evaluated host configuration flags:

- `pkgs.isGraphic` derives from `hardware.isGraphic`.
- `pkgs.isLaptop` derives from `hardware.isLaptop`.
- `pkgs.isDevelopment` derives from `hardware.isDevelopment`.
- `pkgs.isNas` derives from `hardware.isNas`.

The package set does not define host roles independently.

## Constraints

- Host classification flags default to disabled unless explicitly set by a
  concrete host or reusable profile.
- Role-sensitive behavior applies only when the corresponding flag is true.
- `pkgs.isDesktop` is not part of the host classification interface.
