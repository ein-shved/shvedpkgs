# Home Manager profile recovery

`home.profileRollback.enable` defaults to `true` when Home Manager installs
the user's packages itself and maintains its successful-generation GC root.
It defaults to `false` when package installation is delegated to NixOS or
nix-darwin, or that generation tracking is disabled.

The first activation block remembers the current package profile and the last
successfully activated HM generation, then installs an EXIT handler. An
activation error restores those profiles and keeps the original error code.
Successful activation keeps the new profiles. HM's temporary GC-root cleanup
still runs, and dry runs do not install the recovery handler.

This restores profile selections only. Files already linked by activation,
service restarts, bootstrap changes and other side effects remain as they are.
Only existing profiles can be restored; a first deployment may have neither
a package profile nor a previous successful HM generation.
The handler runs after HM's initialization, so failures before activation
blocks begin, abrupt process termination and power loss are outside its scope.

To disable recovery for a project host:

```nix
hm.home.profileRollback.enable = false;
```
