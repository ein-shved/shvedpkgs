# Project architecture and SpecD

This project uses the SpecD workflow for architectural changes.

1. Before making changes, use `specd project context --format text` to
   understand the project rules and architecture. Read the relevant specs
   with `specd specs show <specId>`, starting with `default:000-sdd-process`
   and `default:001-project-architecture`.
2. Ask the user whether to follow the SpecD workflow for this task and wait
   for their answer before editing. If they have already made that choice
   for this task, follow it.
3. If the user opts in, follow the `$specd` workflow. Otherwise, make the
   requested changes directly and leave everything under `specs/` unchanged.

# Git commits

Follow the [nixpkgs commit conventions](https://github.com/NixOS/nixpkgs/blob/master/CONTRIBUTING.md#commit-conventions).
Keep each commit focused on one logical change. Write in English and follow
the 50/72 rule. Limit the subject to 50 characters including the prefix,
omit the trailing period, and separate the body with a blank line. Wrap
the body at 72 characters and explain why the change is needed.

Choose the prefix by the area changed.

| Area | Prefix | Example |
| --- | --- | --- |
| Package in `pkgs/` | `<package>:` | `swaylock-monitor-wrapper: init at 0.1.0` |
| Reusable module in `modules/` | `modules:` | `modules: move steam options to separate module` |
| Configuration in `config/` | `config:` | `config: chromium: force dark theme` |
| Repository maintenance | `chore:` | `chore: bump dependencies` |

Use the package attribute name for `<package>`. For version updates, use
`<package>: <old version> -> <new version>`.

## Author identity in the sandbox

If sandbox restrictions prevent Git from reading the configured author
identity, use the author name and email from the previous commit (`HEAD`).
Apply them only to the current command. Leave Git configuration unchanged.

```sh
git -c user.name="$(git log -1 --format=%an HEAD)" \
    -c user.email="$(git log -1 --format=%ae HEAD)" commit
```
