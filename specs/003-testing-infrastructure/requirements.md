# Requirements

## REQ-001: Validate Secret-Dependent Hosts Without Private Material

The repository must support evaluation and build-planning validation for host
configurations that normally depend on private secrets or downstream private
values, without requiring those private inputs to be present in the public
checkout.

Validation support must make it possible to identify the host system build in a
test context. It must not replace or weaken the final host configurations used
for deployment.

### Rationale

- SDD changes need reproducible validation commands that work from the public
  repository state.
- Some active hosts intentionally depend on private or machine-specific values.
- Missing private values should not prevent validating unrelated structural
  changes when safe test substitutes are sufficient.
- Test substitutes must remain clearly separated from deployable host
  configurations.

### Scenario: Secret-dependent host build is identifiable in validation

- WHEN a host normally depends on private secrets or downstream private values
- THEN validation can identify the host system build without requiring the real private inputs to be present in the public checkout
- AND the validation path remains suitable for reproducible SDD checks from public repository state

### Scenario: Validation substitutes do not affect deployment configuration

- WHEN validation uses substitutes for private or machine-specific values
- THEN those substitutes do not implicitly affect final deployable host configurations
- AND deployment configurations remain separate from validation-only support

### Scenario: Validation substitutes are stored as test support

- WHEN substitutes are needed to evaluate or build-plan a secret-dependent host in a test context
- THEN the substitutes are stored in repository test support files
- AND they are not embedded in production host configuration

### Scenario: Validation substitutes are visibly test-only

- WHEN a developer or agent inspects validation substitutes
- THEN the substitutes are explicitly identifiable as test-only values
- AND they cannot be mistaken for real private material required for deployment

## REQ-002: Exercise project capabilities in NixOS tests

Test authors must be able to use the project's reusable NixOS module
capabilities in test nodes without reconstructing the project's shared module
environment separately for each test.

Tests need to exercise the project capabilities themselves rather than
maintain substitute definitions that may diverge from the project.

### Scenario: Use a reusable project capability in a test

- GIVEN an author selects any reusable project NixOS module capability.
- AND the author supplies the settings and inputs intrinsic to that
  capability.
- WHEN the author configures a test node to exercise it.
- THEN the capability is available in the node without the author
  reconstructing the project's shared module environment.

### Scenario: Exercise the project's behavior

- GIVEN a project capability is configured in a test node and in a project
  system with equivalent relevant settings and inputs.
- WHEN the test exercises that capability.
- THEN it exercises the same project behavior rather than a substitute
  definition maintained for the test.

### Scenario: Keep a minimal test minimal

- GIVEN a minimal NixOS test selects no project capability.
- WHEN project capabilities are made available to its node.
- THEN their availability alone does not add project-specific packages,
  services, user accounts, trust settings, or hardware policy.
- AND the author is not required to supply feature-specific inputs for
  unselected capabilities, such as a user identity, host hardware details, or
  private values.

### Scenario: Select only the behavior needed by a test

- GIVEN an author selects a project capability and supplies its necessary
  settings and inputs.
- WHEN the node is configured for that test.
- THEN it gains the selected capability and its necessary dependencies
  without requiring unrelated capabilities to be active.
- AND the configuration supplied for the test determines the project
  behavior exercised, without requiring project-wide application policy or a
  concrete deployed host's configuration.
- AND the author does not need to supply feature-specific inputs for
  unrelated capabilities.

## REQ-003: Preserve existing package and test use

Existing packages and ordinary NixOS package tests must remain usable
without selecting project capabilities in tests.

### Scenario: Continue using an existing package

- GIVEN an existing usable package.
- WHEN a consumer uses the package without selecting project capabilities
  in tests.
- THEN the package remains usable without opting into project-aware testing.

### Scenario: Continue using an ordinary package test

- GIVEN an existing NixOS package test that does not request project
  capabilities.
- WHEN the author runs the test using its existing definition.
- THEN its existing definition remains usable and its expected behavior is
  preserved.
- AND the author does not need to add project-specific configuration or
  unrelated inputs to use that definition.

## REQ-004: Customize shared Debian environments

Each standalone HM host needs base and graphical Debian environments,
each with or without that host's already activated HM profile, for
automated tests and interactive use.

All four variants must share a configuration interface for user settings,
distribution packages and additional preparation scripts.

### Scenario: Obtain a host's variants

- WHEN a consumer selects a standalone HM host's Debian environments
- THEN base and graphical packages are available with and without HM
- AND the HM variants start with that host's profile already activated

### Scenario: Configure either environment

- WHEN a consumer supplies user settings, packages and preparation scripts
  for any of the four Debian variants
- THEN the selected environment applies those settings through the same
  configuration interface

### Scenario: Share common preparation

- WHEN common Debian preparation behavior changes
- THEN automated test environments and the interactive graphical variant
  inherit that behavior from the shared base
- AND each consumer retains its own additional preparation
