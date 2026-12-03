# Everest daily desktop

A macOS-like layer for a stock Omarchy 4.5 install (Hyprland 0.56.2). It needs no root, no package changes and no restart, so it is the everyday desktop while the full Everest stack (Mission Control, glass shell, app switcher, Control Center) is rebased and hardened.

Apply or remove it from a terminal inside the session:

```bash
everest/daily/install
everest/daily/install --revert
```

Each apply backs up `~/.config/hypr`, the saved workspace layouts and the GTK button layout to `~/.local/state/everest-daily/backups/<time>/`.

## What changes

- Every workspace floats by default (Omarchy's own Appearance > Workspace Layout setting), which also shows the Omarchy Dock.
- Titlebars get traffic lights on the left (close, minimize, zoom), grey when inactive, and a centered proportional title. The green light, a titlebar double-click and Super+Alt+F zoom the window to fill the space between the top bar and the Dock (not over it); zooming again returns it to its earlier frame.
- GTK apps and Chromium drop their own window buttons (`button-layout` is `appmenu:`), so the traffic lights are the only controls.
- Click to focus and natural scrolling.
- Rounded corners, hairline borders, soft shadows, and frosted blur behind see-through surfaces.
- A Command+Tab application switcher: the personal shell plugin `everest.app-switcher` (in `shell-plugins/`, installed to `~/.config/omarchy/plugins/` and listed in `shell.json`).

## Trackpad

| Gesture | Action |
| --- | --- |
| Three or four fingers left / right | Move between Spaces, one per swipe, stopping at the first and last |
| Three fingers up / down | Open / close Mission Control (F3 too). Without Hymission, swipe up opens the app switcher instead |
| Four-finger pinch in | Launchpad: the Dock's grid of every app; after Show Desktop, brings the windows back |
| Thumb and three fingers spread | Show Desktop (Super+F3 too); spread or pinch again to bring the windows back |
| Two fingers left / right in Chromium | Back / forward (Omarchy's `TouchpadOverscrollHistoryNavigation` flag) |
| Two-finger pinch | Zoom, in apps that support it |
| Tap / two-finger tap or click | Click / right click (Omarchy defaults) |

### Spaces

Hyprland deletes a workspace as soon as it is empty and will not swipe past an empty last workspace or before the first, so with every window on one workspace a swipe used to work only once per direction. The layer keeps five Spaces on every monitor (inside that monitor's Omarchy block of ten, so an external monitor gets 11-15), so swipes always have somewhere to go. Swiping right from a last Space that has windows adds a new one, as Mission Control's + does. Change `SPACES` in `everest.lua` for more or fewer.

### Verifying gestures without a trackpad

`dev/macos/gesture-probe` builds a tiny test plugin that feeds begin/update/end swipe events into Hyprland's real trackpad gesture manager. Load it only for a test and unload it afterwards; it is not part of the layer:

```bash
dev/macos/gesture-probe/build.sh /tmp/probe.so && hyprctl plugin load /tmp/probe.so
hyprctl eval 'hl.plugin.macos_probe.begin(3)'; hyprctl eval 'hl.plugin.macos_probe.update(-400, 0)'; hyprctl eval 'hl.plugin.macos_probe.finish(false)'
hyprctl plugin unload /tmp/probe.so
```

## Mission Control

Mission Control is Hymission 0.11.0, a native Hyprland plugin, built for exactly the installed Hyprland by:

```bash
everest/daily/build-mission-control
```

It needs no root: the pinned source is checksum-checked, the patches come from `dev/macos/packages/hymission` (including an ABI guard that makes the plugin refuse to load into any other Hyprland build), `cmake` comes from PyPI through `uv`, and the result goes to `~/.local/lib/everest/hymission/`. `everest.lua` loads it only on Hyprland 0.56.2 and configures it: windows of the current Space spread out, a Spaces strip on the left (with + for a new Space), titlebars hidden during the overview, no automatic search box, and room for the Dock. Click a window to go to it; F3 or a three-finger swipe opens and closes it.

The plugin runs inside the compositor, so a bug in it can take the desktop down. To turn it off without editing anything (also from a text console, Ctrl+Alt+F2):

```bash
mkdir -p ~/.local/state/everest-daily && touch ~/.local/state/everest-daily/mission-control-off
```

Delete that file to turn it back on. After a Hyprland update the version check skips the plugin; rebuild it once the pins in the build script and `everest.lua` have been checked against the new version.

## Keyboard (Super is Command)

| Chord | Action |
| --- | --- |
| Super+C / V / X / A | Copy / paste / cut / select all (Omarchy default) |
| Super+Q | Quit the application (all its windows) |
| Super+W | Close tab (apps) or window (terminals) |
| Super+N / T | New window / new tab |
| Super+S / O / P / F | Save / open / print / find |
| Super+Z / Shift+Z | Undo / redo |
| Super+R / L / comma | Reload / location bar / settings |
| Super+Tab / Shift+Tab | Application switcher: hold Super, press Tab to step, release to switch (Escape cancels, arrows also step) |
| Super+\` | Next window of the same application |
| Super+M | Minimize to the Dock |
| Super+H / Super+Alt+H | Hide the application (all its windows) / hide the other applications on this Space; Command+Tab to the app brings all its hidden windows back |
| Super+Shift+3 / 4 / 5 | Screenshot of the screen / of a region or clicked window / capture menu (recording, text, QR). Add Ctrl to copy without saving |
| Ctrl+Shift+1…0 | Move the window to Space N (Omarchy had this on Super+Shift+N) |
| Super+Ctrl+F / Super+Alt+F | Full screen / zoom above the Dock |
| Super+Ctrl+Left / Right | Previous / next Space (no wrap-around) |
| F3 / Super+F3 | Mission Control / Show Desktop |
| Super+Space | Omarchy launcher |

Displaced Omarchy actions: close window Super+Alt+W, float toggle Super+Alt+T, pop out Super+Alt+O, scratchpad Super+Ctrl+Alt+S, Quake console Super+Alt+\`, notification action Super+Alt+comma, layout cycle Super+Alt+L.

## How the traffic lights work

`everest-early.lua` loads before Omarchy's defaults and wraps the titlebar plugin's `add_button`. Omarchy's floating-workspace code then adds its three square buttons as usual; the wrapper swaps them for the three traffic lights in macOS order. `everest.lua` loads last and sets the titlebar style, look and keys. The chord functions are exposed as `everest_actions` so they can be exercised with `hyprctl eval` (synthetic `wtype` chords do not reach Hyprland binds reliably: its keymap remaps them).

## How the switcher works

`hypr/everest-switcher.lua` (ported from the Everest branch's `shell/plugins/app-switcher/bindings.lua`) enters a compositor submap on Super+Tab, so the held chord owns its keys, and commits when the last Super key is released. The plugin groups windows by the desktop entry that claims them, orders applications by focus history, freezes that order during one chord, and restores minimized windows the way the Dock does. A personal plugin cannot call the Dock service, so it dispatches the Dock's steps itself. If the plugin is not installed, Super+Tab falls back to cycling windows on the current Space.

Drive it without a keyboard: `omarchy-shell everest.app-switcher next|previous|commit|cancel|state`. Quickshell caches a plugin's inner QML files, so after editing `Switcher.qml` run `omarchy-restart-shell`.

## Known limits

- Holding Super and releasing it to switch has not been exercised with a physical keyboard here; IPC next/previous/commit/cancel, minimized restore and grouping were tested live.
- Swipes were verified through Hyprland's gesture manager with the probe (three and four fingers, both directions, repeatedly, and right after config reloads) but not on the physical trackpad. Pinch gestures cannot be injected by the probe; their actions were tested directly.
- Mission Control was loaded into the live session, opened and closed repeatedly (window geometry unchanged afterwards), but selecting a window by click and the swipe were not exercised with physical input.
- The Dock's height for zoom is a measured constant (`DOCK_BAND = 54` in `everest.lua`) for the Dock's default icon size; change it if the Dock is resized. An auto-hiding Dock is read from `shell.json` and gets the full height.
- Clicking a hidden app in the Dock brings back one window per click (the first-party Dock restores like minimize); Command+Tab restores all of them.
- Hide Others stays on the current Space, because the Dock restores windows to the Space in front of you.
- Theme is still the active Omarchy theme (tokyo-night), not Everest.
