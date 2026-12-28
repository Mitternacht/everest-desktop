# Everest and Omarchy

Everest is a product of its own that uses Omarchy as its base. Omarchy supplies the system underneath; Everest is the desktop on top. When a rule here and one in [`AGENTS.md`](AGENTS.md) disagree, this file wins for Everest's own work.

## Who supplies what

| | Comes from | How it gets newer |
| --- | --- | --- |
| Kernel, drivers, libraries, Hyprland for the login screen, Quickshell, apps, command-line tools and coding agents | Omarchy's packages | `omarchy update`, also from inside Everest |
| The desktop: menu bar, Dock, panels, settings, windows and gestures, glass, themes, the `omarchy` commands inside Everest | This repository | Editing it, then `everest apply` |
| The compositor with Everest's patches, its plugins, the GTK theme and icons, the login screen and starter | This repository, `dev/macos/packages` and `dev/macos/login-boot` | Editing it, `dev/macos/build-native` for the compositor, then `everest install` |
| Changes Omarchy makes to its own desktop source | `upstream/quattro` | `everest pull`, never by itself |

An Omarchy update therefore never changes how Everest looks or behaves, and Everest never blocks an Omarchy update. If an update takes away something Everest needs, the update says so and the next login is Omarchy until Everest is rebuilt.

## Working on it

`everest` is `dev/macos/everest`, linked into `~/.local/bin` by the installer.

1. Edit this checkout. The running desktop does not see half-finished edits, branch switches or merges, because it never runs from the checkout.
2. `everest try` opens the checkout's desktop in a window. It follows changes to the menu bar and shared parts as they are saved; run it again after changing the Dock, a panel or the windows.
3. `everest apply` copies the checkout and switches the running desktop to the copy within seconds, without a password. Files that do not parse and window settings the compositor does not accept are refused, and a desktop that does not come up, or comes up without its lock screen, Dock or another part, is switched back. A panel that loads only when it is opened is not checked. `everest undo` returns to the copy before; while the checkout is on a branch without `dev/macos/everest`, run `/opt/everest-macos/source/omarchy/dev/macos/everest undo`.
4. `everest install` freezes a good state in `/opt` as the base everything falls back to. It is also the only way to change the parts in the third row above, and `everest apply` says when a change needs it.

The login falls back in the same order: the applied copy, the installed Everest, Omarchy ([details](dev/macos/login-boot.md)).

The [Alienware x17 R2 fan curve](dev/macos/alienware-fans/README.md) is an optional system service with its own install and removal commands. It adds cooling on Balanced, on both AC and battery.

## Keeping Omarchy's changes easy to take

Everest changes about 120 of Omarchy's files and adds about 400 of its own. Only the first kind can conflict, so:

- Put new things in files of their own: a plugin under `shell/plugins/`, a module under `default/hypr/macos-*.lua`, a component under `shell/Ui/`, tools under `dev/macos/`. In Omarchy's files, change only the lines that hook them in.
- Do not reformat, rename or move Omarchy's code, or fix its style in passing.
- An Omarchy bug that has nothing to do with Everest is best fixed upstream and pulled, not patched here.
- Everest's source may be newer than the installed Omarchy. Before calling a systemd unit, a helper in `/usr/lib/omarchy`, a policy or a package that Omarchy's source adds, check that the installed release has it (`pacman -Ql omarchy omarchy-settings`), and adapt it in `dev/macos/login-boot/session` when it does not.

`everest pull` takes Omarchy's main line only as far as the installed release was cut from it, so the source does not run further ahead of the system than it must. `--latest` takes all of it. Release tags are not merged: they carry backports of the same changes and conflict in hundreds of files. The merge happens in `../everest-pull`, away from this checkout and the desktop.

### Resolving a pull

- Read both sides' intent first: `git log --oneline HEAD...MERGE_HEAD -- FILE`.
- Take Omarchy's behaviour, fixes and new features. Keep Everest's look, layout, wording and interaction.
- Where Omarchy rewrote something Everest had changed, start from its new version and apply Everest's change to it again.
- `default/i18n/en/*.json`: keep the keys of both. Translations in other languages: take Omarchy's.
- Tests: keep both sides' cases.
- A migration that changes `shell.json`: make the same change in `dev/macos/profile-shell.json`, because migrations run on Omarchy's file only.
- A new command that manages the system, or needs a unit, package or boot file the installed release lacks: add it to `SYSTEM_COMMANDS` or `NEWER_COMMANDS` in `dev/macos/install_login_boot.py`.
- Then run the tests of every area that conflicted, `everest pull --finish`, and look at the result with `everest try` before `everest apply`.
