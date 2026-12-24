# Everest Nocturne laptop preview

Status: an isolated VM has passed a real dedicated-account PAM/UWSM login/logout, private compositor/plugin loading, Mission Control, client library isolation and seed/restore checks. The final bundle must match the committed source and package hashes. Hardware installation and physical touchpad/GPU/power validation remain separate steps; the daily host has not received this bundle.

The assembler extracts six exact source-pinned packages into a private prefix: Hyprland, its private hyprutils, both matched native plugins, Everest GTK and the original Everest icons. It freezes the fork's source beside them, generates a dedicated-user configuration and checks native dependency resolution against the host. It never invokes pacman installation or modifies `/etc/omarchy.conf`. Hyprland runs as its own executable, because plugins find their hook targets by reading the compositor's symbols through `/proc/self/exe`; its launcher passes the private library directory in `LD_LIBRARY_PATH`, and the preview configuration clears that variable before Hyprland starts any client. `hyprctl`, `start-hyprland` and the search helper use the dynamic loader's `--library-path` for their own process. The private library directory is not exported to Quickshell or ordinary applications.

Run from the fork after the source and VM candidate have been accepted:

```bash
dev/macos/stage-laptop-preview \
  --artifacts /path/to/native/packages \
  --destdir /path/to/new/work/laptop-preview \
  --user everest-preview
```

The optional `--materials` flag enables both the native optical material module and shell layer geometry; this combination has passed the VM rendering checks documented in the motion report. Omit it for a behavior-only preview. Super remains the Command key; no Control/Super XKB swap is installed. The fork's compose/caps XKB files live under the private prefix and are selected by this account's `XKB_CONFIG_EXTRA_PATH`; `/etc/xkb` stays unchanged. The QEMU alpha-format workaround is not enabled for this hardware profile.

The dedicated profile uses the shared `dev/macos/profile-shell.json` layout and the charcoal `everest-dark` Nocturne theme, mountain wallpaper, peak menu mark and command menu. It seeds the explicit Everest toolkit marker, GTK dark settings, original Everest application/folder/file artwork, a private XCompose include and the floating-workspace state. The icon theme inherits Adwaita and hicolor, retaining truthful installed application branding when Everest does not supply an icon. App content stays opaque; the old whole-window Glassy toggle is omitted. The first graphical start runs the normal serialized theme activation inside this account's D-Bus session, so GTK4 imports resolve through the private prefix. Theme changes use private wrappers that skip system-wide browser-policy writes and shared keyboard-lighting changes. The paired live GTK imports require GTK 4.20 or newer; both staging and the installed `check-runtime` verify the actual library version.

Only the dedicated account's Chromium `browser.custom_chrome_frame` preference is set to `false`, giving the compositor one native traffic-light row. Existing JSON preferences are backed up and merged, not replaced by a minimal document. Seed and restore refuse a running Chromium process. No live user's Chromium configuration is read or edited by assembly.

The generated bundle has `MANIFEST.json`, a rendered copy of this document, `opt/everest-macos/` and one additional SDDM desktop entry. The assembler opens only the exact `name-pkgver-pkgrel-arch` archive for each recipe and refuses it unless its `.BUILDINFO` `pkgbuild_sha256sum` equals the hash of the fork's PKGBUILD, which also pins every listed source and patch checksum; bump pkgrel and rebuild after any recipe change. Its manifest records archive and recipe hashes, exact package versions, source commit, uncommitted source paths and tree hash, private XKB hashes/compilation and the native library closure. Other runtime dependencies are provided by the installed Omarchy system, except the interface font: install `inter-font` (OFL, from the extra repository); without it the profile falls back to Adwaita Sans. `session/check-native.py` runs at staging, from `check-runtime` and before every preview start: it fails when one process would load two sonames of a library (such as the private `libhyprutils.so.13` beside a host `.so.14`), when an executable has an unresolved or unbound symbol, or when a library the bundle carries would come from the host instead. Staging copies those (`PRIVATE` in that file) from the host, and first refuses if the host's aquamarine, hyprcursor, hyprgraphics, hyprlang or hyprwire differs from the version the private compositor and plugins were built against (the manifest's `host_abi`, read from their `.BUILDINFO`). When it fails after a system update, rebuild and restage the native stack. Packages are extracted as data without executing install hooks. No existing preview tree is reset or overwritten.

## Reviewed installation, for later

These commands are a future manual deployment procedure. They have not been run. They require an interactive terminal and the user's password. Use a fresh private prefix; do not copy a new bundle over an active preview session.

```bash
test ! -e "@@PREFIX@@"
sudo install -d -o root -g root -m 0755 "@@PREFIX@@"
sudo cp -a --no-preserve=ownership "@@DESTDIR@@@@PREFIX@@/." "@@PREFIX@@/"
sudo chmod -R go-w "@@PREFIX@@"
sudo useradd --create-home --user-group --shell /bin/bash "@@USER@@"
sudo passwd "@@USER@@"
"@@PREFIX@@/session/check-runtime"
sudo -u "@@USER@@" test -r "@@PREFIX@@/source/omarchy/shell/shell.qml"
```

If the dedicated account already exists, inspect its UID and home instead of running `useradd` again. The launcher rejects root, the daily user's UID and every username except `@@USER@@`. The source is copied under the public root-owned prefix because the daily user's private home is not traversable by a separate account.

The stock Omarchy SDDM theme has neither a user selector nor a session selector: it submits the last user and prefers the first session whose name includes `uwsm`. A new desktop entry alone cannot expose this preview in that UI. Use the separate text-VT login below. For a greeter that already supports both selectors, the optional additional entry can be installed without changing the default session name:

```bash
sudo install -Dm644 "@@DESTDIR@@/usr/share/wayland-sessions/everest-nocturne-preview.desktop" /usr/share/wayland-sessions/everest-nocturne-preview.desktop
```

## Enter and recover

Keep the daily desktop logged in and lock it. Switch to an unused text VT, for example Ctrl+Alt+F3, and log in there as `@@USER@@` using its separate password. Start the preview with `@@PREFIX@@/session/start`. UWSM and all applications then use that account's separate user manager, runtime directory, D-Bus session, configuration and state. A selector-capable greeter can instead log in as this account with **Everest Nocturne preview** selected; the current Omarchy greeter cannot.

On first launch, the account's preview files are backed up under `~/.local/state/everest-preview/backups/<timestamp>/` before seeding. A symlink in a configuration parent is rejected before replacement. Source configuration does not run the normal first-login provisioning, migration or account-integration hooks. Per-user UWSM `99-everest-preview` and Bash startup overrides reselect the public fork after the packaged environment bootstrap. No global dev link is required. All preview files and applications belong to a distinct UID; launching a second session under the daily UID is rejected.

Exit the preview with `uwsm stop` from its terminal, then log out of its text login. Switch back to the daily user's existing VT and unlock that session. `loginctl list-sessions` and `loginctl show-session SESSION_ID -p Name -p VTNr` identify the existing session without terminating it. If the preview compositor is stuck, use a different VT and an administrator account:

```bash
sudo loginctl terminate-user "@@USER@@"
```

This targets only the dedicated account. It does not terminate the daily user's manager. A saved user-config backup can be restored from the preview account's text login while its compositor and Chromium are stopped:

```bash
python3 "@@PREFIX@@/session/seed-user.py" --restore TIMESTAMP
```

Restore retains the displaced preview files beside that backup. A later bundle with a different manifest ID requires an explicit reseed, rather than silently overwriting the test account's edits. A backup taken by a reseed also holds the seed marker it replaced, and restoring it puts that marker back: the next start keeps the restored files for the same bundle and asks for an explicit reseed for a different one. Restoring the backup taken before the first seed leaves no marker, so the next start seeds the preview again.

## Remove the preview

Exit the preview first. Retain its files and home while disabling future selection:

```bash
# Only if the optional greeter entry was installed:
sudo mv /usr/share/wayland-sessions/everest-nocturne-preview.desktop "@@PREFIX@@/session/everest-nocturne-preview.desktop.disabled"
sudo usermod --lock "@@USER@@"
sudo mv "@@PREFIX@@" "@@PREFIX@@.disabled"
```

The original `/usr/bin` packages, installed Omarchy source, SDDM configuration and daily account remain in place. Removing the retained account/home or prefix is a separate deliberate cleanup after recovery is no longer needed.

## Checks still required

Before deployment, assemble against the final design checkout, verify all generated shell/Python/Lua files, test the seed/restore round trip in a scratch account inside the VM, confirm UWSM resolves the private supervisor and libraries, confirm Hymission initializes without a hook-failure notification and Mission Control opens when Hyprland starts from the staged launcher, and inspect a complete login/logout there. Hardware validation then covers real trackpad recognition, finger-following motion, scale, hybrid GPU outputs, suspend/resume, performance and power use. VM-only input injection cannot establish those hardware behaviors.
