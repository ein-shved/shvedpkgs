{
  debian-vm,
  name ? "debian-gnome-vm",
  hostname ? "testHm",
  user ? { },
  packages ? [ ],
  scripts ? [ ],
}:
debian-vm.override (old: {
  inherit name hostname;
  user = (old.user or { }) // user;
  packages =
    (old.packages or [ ])
    ++ [
      "task-gnome-desktop"
      "git"
    ]
    ++ packages;
  scripts = [
    "systemctl set-default graphical.target"
  ]
  ++ (old.scripts or [ ])
  ++ scripts;
})
