# Debian VM

`debian-vm` builds a prepared Debian 13 image with the native Debian Nix
daemon and launches a persistent VM. The default login and sudo password
are `user` / `user`. The guest provides an ordinary Debian system.

`debian-gnome-vm` uses the same preparation and adds Debian GNOME, GDM and
Git. Both packages accept the same ordinary Nix overrides:

```nix
debian-vm.override (old: {
  name = "example-debian-vm";
  hostname = "example";
  user = (old.user or { }) // {
    name = "example";
    homedir = "/home/example";
    plain_text_passwd = "example";
  };
  packages = (old.packages or [ ]) ++ [ "git" "curl" ];
  scripts = [ ''echo prepared > /etc/example'' ] ++ (old.scripts or [ ]);
})
```

Callbacks explicitly merge fields and extend existing lists. Optional
arguments may be absent from `old`, so these examples use `or` defaults.

For HM variants, place preparation before `old.scripts` to keep activation
last. Their activation account and generation come from the source profile.

`user` extends the native cloud-init user record. Debian packages are
additional names; the preset's native Nix and desktop packages remain.

Root scripts run in order after the account and packages are ready.
Nix store references in scripts are copied with their closure into the
guest before execution. Public VMs use their own store at runtime.

Each package exposes `.image` and `.packageRepository`. The latter contains
the selected offline APT repository and can be built without the image.

Package names resolve automatically against pinned Debian metadata using
native APT and the base image's exact dpkg status. This uses Nix import
from derivation during evaluation; the image build itself has no network.

The [APT implementation](apt/README.md) explains resolution, hash checks
and the offline repository.

Run the package from a Linux desktop with KVM and working OpenGL. The VM
has two CPUs, 3 GiB of RAM, 4 GiB of swap and a 64 GiB disk.

Its writable disk persists under
`${XDG_STATE_HOME:-$HOME/.local/state}/shvedpkgs/<name>`.
Set `DEBIAN_VM_STATE` to select another state directory.

Only one VM can use the default localhost SSH port at a time:

```sh
ssh -p 2222 user@127.0.0.1
```

Additional launcher arguments are passed to QEMU. Shut down Debian
normally before reusing its disk.
