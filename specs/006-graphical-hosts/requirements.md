# Requirements

## REQ-001: Full access to pass

The primary user of a graphical host must be able to use the full functionality
of [pass — the standard Unix password manager](https://www.passwordstore.org/).

### Scenario: Full pass functionality is available

- WHEN the primary user of a graphical host uses pass
- THEN the user can use the full functionality provided by pass

### Scenario: Personal pass setup through private configuration

- GIVEN the user has the GPG key and access permissions required for their
  password repository
- WHEN the user specifies that key and repository in the private part of their
  host configuration
- THEN the configured system provides full pass functionality with access to
  the user's passwords using that key and repository

## REQ-002: Persistent password storage for applications

A graphical host must provide its primary user's applications with persistent
password storage. Saved passwords must remain available to later application
launches and after system restart and normal user sign-in.

### Scenario: An application saves and retrieves a password

- WHEN an application saves a password using the host's password storage
- THEN saving succeeds
- AND the application can retrieve the same password

### Scenario: A later application launch retrieves the saved password

- GIVEN an application has saved a password
- WHEN the application closes and starts again
- THEN the new application launch can retrieve the previously saved password
  unchanged

### Scenario: An application retrieves its password after system restart

- GIVEN an application has saved a password
- WHEN the host restarts and the user completes normal sign-in
- THEN a newly started application can retrieve the previously saved password
  unchanged

### Scenario: Browsers can store website passwords only in pass

- WHEN the primary user signs in to a website using a browser on a graphical
  host
- THEN the browser does not save the website password in any password storage
  other than pass

## REQ-003: Provide a graphical user environment through standalone HM

A graphical standalone HM host must provide the supported portable part
of the repository's desktop and graphical applications on its existing
Linux system.

### Scenario: Use the configured desktop

- GIVEN the distribution provides the required graphics and session access
- WHEN the primary user starts the configured graphical session
- THEN its desktop configuration, terminal and application workflow work
- AND the managed graphical applications use the supported graphics stack

### Scenario: Distribution dependencies are explicit

- WHEN a desktop capability depends on an OS-level service or permission
- THEN that prerequisite is identified for the HM host
- AND missing prerequisites are reported as limits of the HM environment

## REQ-004: Provide a statusbar on graphical hosts

A graphical host must provide a statusbar for its primary user.

### Scenario: A graphical session provides a statusbar

- WHEN the primary user uses a graphical session on a graphical host
- THEN a statusbar is available in that session

### Scenario: Linear workspace pagers per monitor

- GIVEN the desktop uses a linear workspace structure
- WHEN the primary user uses its graphical session
- THEN each monitor's statusbar shows a linear pager of its workspaces
- AND the pager follows their workspace order
- AND each pager visually identifies its monitor's active workspace
- AND workspaces requesting attention are visibly marked without taking focus

### Scenario: Window titles per monitor

- WHEN the primary user focuses a window on a monitor
- THEN that monitor's statusbar displays the window's title
- AND a monitor without focus displays the title of its last active window

### Scenario: Battery charge and charger connection on laptops

- WHEN the primary user uses a graphical session on a laptop
- THEN the statusbar displays the battery charge level
- AND it indicates whether the charger is connected

### Scenario: Localized date, time and calendars

- WHEN the primary user uses a graphical session
- THEN the statusbar displays the current date and time
- AND a calendar can show the previous, current and next months together
- AND the user can open a full calendar from the statusbar
- AND all these displays follow the user's language and regional formats

### Scenario: Audio devices and controls

- WHEN the primary user uses a graphical session
- THEN the statusbar displays the connection status of audio devices
- AND the user can open a volume control panel from the statusbar
- AND the user can open a full audio system manager from the statusbar

### Scenario: Network connection and controls

- WHEN the primary user uses a graphical session
- THEN the statusbar displays the network connection status
- AND the user can open a network management center from the statusbar

### Scenario: CPU and memory usage

- WHEN the primary user uses a graphical session
- THEN the statusbar displays the current CPU load
- AND it displays the current RAM usage

### Scenario: Current keyboard layout

- WHEN the primary user uses a graphical session
- THEN the statusbar shows the active keyboard layout
- AND the indicator updates when the layout changes

### Scenario: Notification system status

- WHEN the primary user uses a graphical session
- THEN the statusbar shows the current status of the notification system

### Scenario: Application tray icons

- WHEN an application provides a system tray icon
- THEN the statusbar displays that icon in its system tray
