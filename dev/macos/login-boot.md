# Everest as the everyday desktop: login and session

On a machine where greetd signs in (every current Omarchy), `dev/macos/install-everest` makes this checkout's Everest the desktop the daily user signs in to. The installed Omarchy stays underneath: it supplies the system, its updates, and the desktop you get whenever Everest cannot start. A machine still on SDDM gets an "Everest" session entry, an `everest` SDDM theme and an `everest` Plymouth theme instead, see [Machines on SDDM](#machines-on-sddm).

## Install, update and go back

Build the native packages first with `dev/macos/build-native`; the result is expected in `../native/packages`, or name it with `--artifacts`. Then, as the daily user, never with sudo:

```bash
dev/macos/install-everest
```

It stages under `~/.cache/everest/<time>`, which needs no privileges, and asks for sudo once. `--stage` stops after staging and `--from DIR` installs what was staged. The first install needs a restart, because greetd reads its configuration only when it starts; later ones take effect at the next login. Day-to-day changes to the desktop do not need it: `everest apply` puts them on the running desktop ([Everest and Omarchy](../../EVEREST.md)).

If the screen ever stays black, wait a minute and a half: Omarchy follows by itself. Or press Ctrl+Alt+F2, sign in and run `echo omarchy > ~/.config/everest/session`, then restart. `everest default everest` takes that back later.

| To | Run or do |
| --- | --- |
| Use Omarchy for one login | Log out and choose "Omarchy" at the login screen. |
| Make Omarchy the default, keeping Everest installed | `everest default omarchy`, and `everest default everest` to return. |
| Go back to the Everest installed before this one | `sudo /opt/everest-session/manage rollback`, which also drops what `everest apply` put on top |
| Undo an `everest apply` when the desktop is unusable | Press Ctrl+Alt+F2, sign in and run `everest undo` |
| Delete Everest | From the Omarchy desktop: `sudo /opt/everest-session/manage remove` |

`omarchy update` works as usual inside Everest and updates the Omarchy underneath.

## What it changes

As root, through `login-boot/manage`, which is also installed as `/opt/everest-session/manage`:

- `/opt/everest-macos` holds the native bundle and the frozen source, `/opt/everest-session` the session's own files. The ones they replace stay beside them as `.previous`.
- `/etc/greetd/config.toml`: the login screen's and the autologin's command. Both still run Omarchy's own when the file they name is gone, so deleting `/opt/everest-session` by hand cannot lock anyone out. The original is kept in `/opt/everest-session/greetd.omarchy.toml`. Staging refuses a configuration that is not the one Omarchy writes for this user, and installing refuses one that changed since staging. Running `omarchy-system-login` rewrites the file for Omarchy; install Everest again after it.

As the user: a line in `~/.bashrc` (the old file is `~/.bashrc.before-everest`), so terminals inside Everest act on Everest's tree, and one hook each in `~/.config/omarchy/hooks/post-boot.d` and `post-update.d`. They do nothing once Everest is gone. `~/.local/bin/everest` is a link to the checkout's `dev/macos/everest`. Coding agents that have Omarchy's skills get an `everest` one beside them (`dev/macos/agent-skill`), because Omarchy's names files Everest does not read. `dev/macos/adopt-source`, run at login and by `everest apply`, gives you the shell layout, brings toggles that are on up to date, and links Everest's themes into `~/.config/omarchy/themes`. A shell layout you changed is left as it is; one you did not change follows the shipped one. No packaged file is edited, and greetd is never restarted, because that would end the running session.

## How a login decides

greetd runs `login`, from autologin or with the login screen's choice. It starts Omarchy's own `login-session` instead of Everest when:

- Omarchy was chosen, at the login screen or in `~/.config/everest/session`.
- `start --check` fails, for example because an update removed a library Everest needs.
- The last start never reached a desktop, for example because the machine was switched off on a black screen. This happens once; the login after that tries Everest again.
- Everest failed to start twice in a row. Omarchy then stays until Everest is picked at the login screen, `everest default everest` is run, or it is installed again.
- It cannot write its state, because then a failed start would go unnoticed.

An Everest that crashes on the way up, or has no desktop after 90 seconds, is stopped and followed by Omarchy in the same login. When it was running a source from `everest apply`, that source is set aside as `~/.local/share/everest/applied.failed` and the installed Everest is tried first. `everest apply` puts the checkout in place again. The login screen shows "Session: Default" and passes on a session only when one was picked there; otherwise the rules above decide. Everest counts as started once `confirm`, run by its own desktop, sees the shell report `desktopReady`. The state is in `~/.local/state/everest`. The Omarchy desktop then shows a notification with the reason, and the journal has all of it: `journalctl -t everest-session`, and `-t everest-greeter` for the login screen.

The login screen is Omarchy's greeter from the bundle, drawn with the Everest [appearance](../../docs/boot-splash.md#appearance) by the system's Hyprland. If the system's Hyprland no longer accepts its configuration, if it shows nothing within 20 seconds, or if it exits without handing greetd a session, the installed Omarchy's login screen takes over. The boot splash, `omarchy-splashd`, takes only the theme's colors, so the look starts at the login screen.

## Living with Omarchy's updates

- The bundle carries its own copies of the libraries that change with nearly every release (`PRIVATE` in `laptop-preview/check-native.py`), so an update of those cannot stop Everest. Others, such as Qt, Mesa and the C library, stay the system's.
- After each `omarchy update`, the `post-update` hook runs the same check as the login and says at once if Everest needs a rebuild: `dev/macos/build-native`, then `dev/macos/install-everest`.
- Commands that update, migrate or configure the system run the installed Omarchy's own copies, also inside Everest (`SYSTEM_COMMANDS` in `install_login_boot.py`). Everest's copies would take it for a development checkout and move the system to Omarchy's edge channel. Every other `omarchy` command there is Everest's.
- Everest's source is newer than the release underneath, so some features wait for the update that brings their system half: their menu rows are hidden and their commands say so (`NEWER_COMMANDS`). TPM disk unlock is one, and refuses by itself as long as the installed boot files cannot unlock with it.
- An update that puts a new widget on Omarchy's bar cannot do so while Everest runs. Add it in the Omarchy session with `omarchy bar put`.
- `omarchy reinstall` resets `~/.bashrc` too. Run `install-everest` again after it.
- Everest's own changes from Omarchy arrive by merging `upstream/quattro` into this repository with `everest pull`, not through the update.

## The session

`start` runs `uwsm start` with the bundle's `start-hyprland` and the session's own root-owned `hyprland.lua`. That configuration loads the bundle's source tree with the macOS profile, then the user's `~/.config/hypr/{monitors,input,bindings,looknfeel,autostart}.lua`, then what was chosen in System Settings, and last the glass, so each overrides the ones before it. A file of the user's that fails to load is skipped and reported by a notification. The glass sets the blur; `everest_glass_prism` in `looknfeel.lua` changes it. It does not read `~/.config/hypr/hyprland.lua`, so the daily layer's `everest.lua` stays with the Omarchy session. Environment changes reach uwsm through an `XDG_CONFIG_DIRS` entry that exists only in this session, and `uwsm finalize` records exported variables so logout restores the user manager's old values.

Omarchy's development branch has replaced uwsm with units of its own (`omarchy-system-session`). No release has them yet, so Everest keeps uwsm and `bin/omarchy-system-session` in the session ends it through uwsm. Move to those units once a release ships them. Until then `start` orders the packaged services that will wait for those units, such as the lock before sleep, after uwsm's own; otherwise they would silently never run. `confirm` warns on the desktop when the lock before sleep is not running.

`everest apply` and `undo` restart that service too, because it keeps the source it started with and would ask a shell that is gone to lock the screen. A new long-running user service that uses `$OMARCHY_PATH` belongs in the same line of `switch_running`.

### Safety checks carried over from the preview

| Preview check | In the daily session |
| --- | --- |
| `session/guard`: refuse root | Kept. |
| `session/guard`: only the dedicated account, never the daily UID | Inverted: only the account that staged the session. Staging refuses the preview account. |
| `session/guard`: prefix root-owned and not writable | Kept, for both `/opt/everest-macos` and `/opt/everest-session`, and also refusing group- or world-writable modes. |
| `session/guard`: private environment, no exported `LD_LIBRARY_PATH` | Kept. `PATH` and `XDG_DATA_DIRS` are prepended to the user's own rather than replaced, and `XDG_*_HOME` are left alone. |
| `session/start`: refuse while a compositor session is active | Kept. One user manager runs one graphical session. |
| `session/start`: `check-native.py` before every start | Kept: mixed library sonames, unresolved symbols, or a library that should come from the bundle but comes from the system refuse the start. Staging runs it too. |
| `session/start`: `seed-user.py` | Dropped. It replaces the account's configuration, which here is the daily user's. A start changes only what `adopt-source` names. |
| `session/gpu-exec.py` (added when the laptop bundle was installed) | Used whenever the bundle has it. It pins the Intel GPU and refuses to start without the internal `eDP-2` panel or with NVIDIA/PRIME overrides, so displays wired to the NVIDIA GPU stay dark in this session. |
| Preview autostart override (no provisioning, migrations or update checks) | Kept, except that queued next-boot repairs run, from the installed Omarchy. |
| No-op browser-policy and keyboard-lighting theme wrappers | Dropped. These are the daily user's own browser and keyboard. |

### What is shared, and what is not done

- Theme, wallpaper and workspace layout are the daily user's. Changing them in Everest changes Omarchy too. The menu bar and Dock layout are not shared: Everest's is `~/.config/everest/shell.json`.
- The session never runs from this checkout, but from the copy `everest apply` made of it or the one frozen into the installed bundle.
- The preview's toolkit activation is not run: GTK settings are shared with the Omarchy session, where the private `Everest-Dark` GTK theme does not exist.
- The startup cover between unlock and desktop, and the Plymouth shutdown screen, keep Omarchy's look.
- The greetd appearance has its own colors; changing the desktop theme does not retint it.

## Machines on SDDM

Install the bundle at `/opt/everest-macos` first ([laptop preview](laptop-preview.md)), then run `dev/macos/install-login-boot`. It writes only a staging directory under `~/.cache/everest-login-boot/` and prints the sudo commands this machine needs, in order, with the matching revert; `COMMANDS.md` there keeps them. `--avatar PATH` sets the login picture (otherwise `~/.face.icon` or `~/.face`, otherwise an initial). To reinstall, run the previous revert first. There is no automatic fallback here: if the session fails to start, the login screen returns, and "Omarchy" can be chosen. Its output is in `~/.local/share/sddm/wayland-session.log`.

The Plymouth theme is offered only where Plymouth is in the boot hooks and `omarchy-boot-rebuild` is installed, the only rebuild ever printed ([boot](../../docs/boot.md)). An Omarchy update can set it back to `omarchy`. Omarchy signs the daily user in automatically, so the login screen appears only after logging out, unless the optional "show the login screen at boot" step is taken.

Before moving to greetd, run the revert, then `install-everest` after the migration. This fork's `omarchy-system-login --from-sddm` keeps the autologin override: a later SDDM file with an empty `[Autologin] User=` leaves greetd asking for the password. An Omarchy without that change reads only `autologin.conf`, so after such a migration run `sudo omarchy-system-login "$USER"` to turn autologin off again.

## Checking changes

Render only inside a hidden nested preview, one at a time, and stop it afterwards; a greeter or compositor run on the desktop itself can crash there.

```bash
dev/macos/nested-preview --run ../native/nested-login start --hidden
dev/macos/nested-preview --run ../native/nested-login run timeout 9 sddm-greeter-qt6 --test-mode --theme DIR
dev/macos/nested-preview --run ../native/nested-login stop
```

Take `shot FILE.png` while the greeter runs. For the greetd screen, run `quickshell -p default/splash/ui/greeter.qml` the same way, with `OMARCHY_LOGIN_APPEARANCE` set to a staged appearance, `OMARCHY_GREETER_USER`, and `OMARCHY_GREETER_SESSIONS="omarchy everest"`.

```bash
python3 dev/macos/test-login-boot.py
```

It runs `manage` on a stand-in system, `login` against stand-ins for both desktops, the Plymouth script through Plymouth's own parser and interpreter, the SDDM theme in Qt offscreen, and the session environment through uwsm's real loader. The shell tests `system-login`, `boot-splash-hook` and `boot-splash-password` cover the changes to Omarchy's own screens.

These do not start a session. On 24 December 2026 the staged files were also run whole in a sealed container (bubblewrap, a systemd user manager of its own, a hidden nested compositor as the screen, a stand-in greetd): login, logout, a logout before the desktop is up, a crash, a hang, a missing library, a leftover start, the login screen with a wrong and a right password, a broken and a blank login screen, updates asked for inside Everest, `everest apply` and `undo` with good and broken sources, and `manage` on copies of `/opt` and `/etc/greetd`. What no container shows is the handover on the real display, the GPU, touchpad and suspend.
