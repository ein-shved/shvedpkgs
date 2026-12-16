# Debian GNOME VM

Launch from a Linux desktop with KVM and working OpenGL:

```sh
nix run .#debian-gnome-vm
```

The first invocation builds a prepared image with standard Debian 13 GNOME,
Git and native Debian Nix through the
[shared Debian VM](../debian-vm/README.md).

The prepared image is also available as `.#debian-gnome-vm.image`.

Launching opens the prepared graphical login screen without installing
packages. The account and its login and sudo password are all `user`.

The guest starts without Home Manager, a repository checkout or access to
the host's Nix store. Debian supplies GDM, PAM, graphics and system services.
The guest has two CPUs, 3 GiB of RAM, 4 GiB of swap and a 64 GiB disk.

Log in to GNOME, open a terminal and clone the repository revision you want
to try. From that checkout, deploy the standalone profile:

```sh
HOME_MANAGER_BACKUP_EXT=before-hm \
  nix run .#hm.testHm.nixos-cli -- switch --flake .#user@testHm
```

The first switch backs up existing shell files with the `.before-hm` suffix.
Enter `user` when sudo asks for the password. Log out of GNOME, select the
account, choose Niri in GDM's session menu, and log in again.

Shut down Debian normally. Running the same command opens the same disk;
changes and the installed environment persist between runs.

The persistent disk, base-image GC root and console log live under
`${XDG_STATE_HOME:-$HOME/.local/state}/shvedpkgs/debian-gnome-vm`.
Set `DEBIAN_VM_STATE` to use a different directory and a fresh VM.
Only one VM can use the default SSH forwarding port at a time.

Ordinary SSH access is available on localhost:

```sh
ssh -p 2222 user@127.0.0.1
```

Additional launcher arguments are passed to QEMU.

Standalone HM hosts also expose `hm.<host>.debian-vm`,
`hm.<host>.debian-gnome-vm`, `hm.<host>.debian-hm-vm` and
`hm.<host>.debian-gnome-hm-vm`.

The HM variants contain the selected profile already activated;
each host and variant has its own persistent disk.
