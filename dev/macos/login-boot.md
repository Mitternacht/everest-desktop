# Everest boot splash, login screen and login session

This makes Everest look like one product from power-on: the boot splash, the login screen, and an "Everest" session that starts the patched compositor for the daily user. A machine on SDDM and Plymouth gets themes called `everest`. A migrated machine, on greetd and `omarchy-splash`, gets an Everest appearance for Omarchy's login screen ([appearance](../../docs/boot-splash.md#appearance)); its boot splash, `omarchy-splashd`, takes only the theme's colors. Status: staged and tested without installing; no reboot, real login or physical hardware run has happened yet.

## Install and revert

Install the reviewed native bundle at `/opt/everest-macos` first ([laptop preview](laptop-preview.md)). Then, as the daily user:

```bash
dev/macos/install-login-boot
```

It writes only a new staging directory under `~/.cache/everest-login-boot/` and prints the sudo commands this machine needs, in order, with the matching revert. The same text is saved as `COMMANDS.md` there; keep it for reverting. `--avatar PATH` sets the login picture (otherwise `~/.face.icon` or `~/.face`, otherwise an initial). To reinstall, run the previous revert first.

| The machine runs | Printed |
| --- | --- |
| SDDM | The `everest` SDDM theme, an "Everest" Wayland session entry, and optionally an autologin override. |
| greetd | The appearance in `/var/lib/omarchy/login/appearance`, optionally Everest as the default session, and optionally `omarchy-system-login` without autologin. Only where the installed Omarchy is this fork's, which can draw the appearance and start the session. |
| Plymouth in the boot hooks | The `everest` Plymouth theme and `omarchy-boot-rebuild`. |
| `omarchy-splash` in the boot hooks | Nothing: `omarchy-splashd` draws no appearance, so the look starts at the login screen. |

`omarchy-boot-rebuild` is the only rebuild ever printed ([boot](../../docs/boot.md)). Where it is not installed, the Plymouth theme is left out altogether and no rebuild or its revert is printed; the output says so.

Every case also adds `/opt/everest-session` and one systemd user drop-in. No packaged file is edited. The native bundle is only read, so the separate-account preview keeps working.

Omarchy usually signs the daily user in automatically. The login screen then appears only after logging out, unless the optional "show the login screen at boot" step is taken, in which case boot asks for the account password after the disk passphrase.

### Moving from SDDM to greetd

Run the revert for the SDDM install before or after the migration, then stage again. This fork's `omarchy-system-login --from-sddm` keeps the autologin override: a later SDDM file with an empty `[Autologin] User=` leaves greetd asking for the password. An Omarchy without that change reads only `autologin.conf`, so after such a migration run `sudo omarchy-system-login "$USER"` to turn autologin off again.

## The session

SDDM starts `/opt/everest-session/start` from the session entry. On greetd, `default/splash/login-session` starts it when Everest is chosen at the login screen or is the default, after `start --check`, and starts Omarchy instead if that fails. It runs `uwsm start` with the bundle's `start-hyprland` and the session's own root-owned `hyprland.lua`. That configuration loads the bundle's source tree with the macOS profile, then the user's `~/.config/hypr/{monitors,input,bindings,looknfeel,autostart}.lua`; one that fails to load is skipped and reported by a notification. It does not read `~/.config/hypr/hyprland.lua`, so the daily layer's `everest.lua` stays with the Omarchy session. Environment changes reach uwsm through an `XDG_CONFIG_DIRS` entry that exists only in this session, and `uwsm finalize` records exported variables so logout restores the user manager's old values.

### Safety checks carried over from the preview

| Preview check | In the daily session |
| --- | --- |
| `session/guard`: refuse root | Kept. |
| `session/guard`: only the dedicated account, never the daily UID | Inverted: only the account that staged the session. Staging refuses the preview account. |
| `session/guard`: prefix root-owned and not writable | Kept, for both `/opt/everest-macos` and `/opt/everest-session`, and also refusing group- or world-writable modes. |
| `session/guard`: private environment, no exported `LD_LIBRARY_PATH` | Kept. `PATH` and `XDG_DATA_DIRS` are prepended to the user's own rather than replaced, and `XDG_*_HOME` are left alone. |
| `session/start`: refuse while a compositor session is active | Kept. One user manager runs one graphical session. |
| `session/start`: `check-native.py` before every start | Kept unchanged, run from the bundle: mixed library sonames, unresolved symbols, a host `libhyprutils`, or changed `aquamarine`, `hyprcursor`, `hyprgraphics`, `hyprlang` or `hyprwire` versions refuse the start and return to the login screen. Staging runs it too. |
| `session/start`: `seed-user.py` | Dropped. It replaces the account's configuration, which here is the daily user's. Nothing in `$HOME` is written at start. |
| `session/gpu-exec.py` (added when the laptop bundle was installed) | Used whenever the bundle has it. It pins the Intel GPU and refuses to start without the internal `eDP-2` panel or with NVIDIA/PRIME overrides, so displays wired to the NVIDIA GPU stay dark in this session. |
| Preview autostart override (no provisioning, migrations or update checks) | Kept. |
| No-op browser-policy and keyboard-lighting theme wrappers | Dropped. These are the daily user's own browser and keyboard. |

If the session fails to start, the login screen returns; choose "Omarchy". Its output is in `~/.local/share/sddm/wayland-session.log` under SDDM, and in the journal as `everest-session` under greetd.

### What is shared, and what is not done

- Theme, wallpaper, `~/.config/omarchy/shell.json` and workspace layout are the daily user's. Changing them in Everest changes Omarchy too.
- The session runs the source frozen into the installed bundle, not this checkout. Restage the bundle to update it.
- The preview's toolkit activation is not run: GTK settings are shared with the Omarchy session, where the private `Everest-Dark` GTK theme does not exist.
- Interactive shells load the packaged Omarchy bootstrap, which sets `OMARCHY_PATH=/usr/share/omarchy`. An `omarchy` command typed in a terminal therefore acts from the packaged tree and may not reach the Everest shell. Key bindings and the menu are unaffected.
- An Omarchy update can set the Plymouth theme back to `omarchy`. The migration to greetd and `omarchy-splash` retires both SDDM and Plymouth themes.
- The startup cover between unlock and desktop, and the Plymouth shutdown screen, keep Omarchy's look.
- The greetd appearance has its own colors; changing the desktop theme does not retint it.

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

It runs the Plymouth script through Plymouth's own parser and interpreter against a stand-in display, loads the SDDM theme in Qt offscreen, loads the session environment through uwsm's real loader, and checks the guard, the machine detection and the printed commands. The shell tests `system-login`, `boot-splash-hook` and `boot-splash-password` cover the changes to Omarchy's own screens.
