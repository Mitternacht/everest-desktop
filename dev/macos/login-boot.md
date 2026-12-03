# Everest boot splash, login screen and login session

This makes Everest look like one product from power-on: a Plymouth theme and an SDDM theme, both called `everest`, and an "Everest" Wayland session that starts the patched compositor for the daily user. Status: staged and tested without installing; no reboot, real login or physical hardware run has happened yet.

## Install and revert

Install the reviewed native bundle at `/opt/everest-macos` first ([laptop preview](laptop-preview.md)). Then, as the daily user:

```bash
dev/macos/install-login-boot
```

It writes only a new staging directory under `~/.cache/everest-login-boot/` and prints the sudo commands, in order, with the matching revert. The same text is saved as `COMMANDS.md` there; keep it for reverting. `--avatar PATH` sets the login picture (otherwise `~/.face.icon` or `~/.face`, otherwise an initial). To reinstall, run the previous revert first.

The commands add `/usr/share/plymouth/themes/everest`, `/usr/share/sddm/themes/everest`, `/opt/everest-session`, `/usr/local/share/wayland-sessions/everest.desktop`, one systemd user drop-in, and optionally two files in `/etc/sddm.conf.d/`. No packaged file is edited. The native bundle is only read, so the separate-account preview keeps working.

Omarchy signs the daily user in automatically. The login screen then appears only after logging out, unless the optional autologin override is installed, in which case boot asks for the account password after the disk passphrase.

## The session

`/opt/everest-session/start` runs `uwsm start` with the bundle's `start-hyprland` and the session's own root-owned `hyprland.lua`. That configuration loads the bundle's source tree with the macOS profile, then the user's `~/.config/hypr/{monitors,input,bindings,looknfeel,autostart}.lua`; one that fails to load is skipped and reported by a notification. It does not read `~/.config/hypr/hyprland.lua`, so the daily layer's `everest.lua` stays with the Omarchy session. Environment changes reach uwsm through an `XDG_CONFIG_DIRS` entry that exists only in this session, and `uwsm finalize` records exported variables so logout restores the user manager's old values.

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

If the session fails to start, the login screen returns; choose "Omarchy". Its output is in `~/.local/share/sddm/wayland-session.log`.

### What is shared, and what is not done

- Theme, wallpaper, `~/.config/omarchy/shell.json` and workspace layout are the daily user's. Changing them in Everest changes Omarchy too.
- The session runs the source frozen into the installed bundle, not this checkout. Restage the bundle to update it.
- The preview's toolkit activation is not run: GTK settings are shared with the Omarchy session, where the private `Everest-Dark` GTK theme does not exist.
- Interactive shells load the packaged Omarchy bootstrap, which sets `OMARCHY_PATH=/usr/share/omarchy`. An `omarchy` command typed in a terminal therefore acts from the packaged tree and may not reach the Everest shell. Key bindings and the menu are unaffected.
- An Omarchy update can set the Plymouth theme back to `omarchy`. If a future Omarchy replaces SDDM with greetd, the login theme and session picker go with it.

## Checking changes

```bash
python3 dev/macos/test-login-boot.py
```

It runs the Plymouth script through Plymouth's own parser and interpreter against a stand-in display, loads the login screen in Qt offscreen, loads the session environment through uwsm's real loader, and checks the guard and revert commands. To draw the login screen to a picture, point `dev/macos/login-boot/preview-greeter.qml` at a staged theme directory (usage is at the top of the file). A staged theme can also be opened with `sddm-greeter-qt6 --test-mode --theme DIR`.
