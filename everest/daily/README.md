# Everest daily desktop

A macOS-like layer for a stock Omarchy 4.5 install (Hyprland 0.56.2). It needs no root, no package changes and no restart, so it is the everyday desktop while the full Everest stack (Mission Control, glass shell, app switcher, Control Center) is rebased and hardened.

Apply or remove it from a terminal inside the session:

```bash
everest/daily/install
everest/daily/install --revert
```

Each apply backs up `~/.config/hypr`, the saved workspace layouts and the GTK button layout to `~/.local/state/everest-daily/backups/<time>/`.

The Everest look (Everest Dark or Everest light theme, the Everest icon set and the Alpenglow wallpaper) is a separate step, because it recolors every app through Omarchy's theme switcher:

```bash
everest/daily/look           # Everest Dark
everest/daily/look light     # Everest (light)
everest/daily/look --revert  # back to the previous theme (remembered on first use)
```

Icons come from the `everest-icons` package recipe (`dev/macos/design/packages/everest-icons`), installed to `~/.local/share/icons/Everest`; themes are copied to `~/.config/omarchy/themes/`. The stock shell reads the theme's colours and bar settings but not the `[glass]` tokens, which need the full Everest shell. After switching icon themes, `omarchy-restart-shell` refreshes the Dock's icons.

## What changes

- Every workspace floats by default (Omarchy's own Appearance > Workspace Layout setting), which also shows the Omarchy Dock.
- Titlebars get traffic lights on the left (close, minimize, zoom), grey when inactive, and a centered proportional title. The green light, a titlebar double-click and Super+Alt+F zoom the window to fill the space between the top bar and the Dock (not over it); zooming again returns it to its earlier frame.
- GTK apps and Chromium drop their own window buttons (`button-layout` is `appmenu:`), so the traffic lights are the only controls.
- Click to focus and natural scrolling.
- Rounded corners, hairline borders, soft shadows, and frosted blur behind see-through surfaces (switcher, OSD, notifications, menu, panels, app grid).
- Apps reopen where and as large as they were: an app's first window gets the frame its last window had (saved per app in `~/.local/state/everest-daily/frames.tsv` when the last window closes, when focus leaves a window, and at logout); further windows of the same app cascade. Only windows Omarchy's floating open rule placed are remembered, so modal dialogs and apps with float rules of their own keep their own sizes. Delete a line from that file to forget an app's frame.
- Bar popups (clock, audio, network, the app menu) are frosted: the Everest theme's popups are made 84–86 % opaque for the stock shell by `look`, and the compositor blurs behind them (`blur.popups` plus `blur_popups` on the bar's layer).
- Everest motion: windows land in about 170 ms and leave in about 110 ms with a strong ease-out and a slight scale; Spaces settle in about 260 ms after a swipe. Omarchy's reduced-motion toggle still turns animations off.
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

Super chords belong to the app unless the desktop owns them, as on a Mac. App chords reach the app as Ctrl; terminals get the matching readline key or nothing, never a stray control character. Number and punctuation chords are sent by physical key, so they follow the active layout (this laptop uses German QWERTZ: Super+- / Super++ zoom, Super+< cycles an app's windows).

### Desktop

| Chord | Action |
| --- | --- |
| Super+Tab / Shift+Tab | Application switcher: hold Super, press Tab to step, release to switch (Escape cancels, arrows also step) |
| Super+\` or Super+< / add Shift | Next / previous window of the same application |
| Super+Q | Quit the application (all its windows) |
| Super+W | Close tab (apps) or window (terminals) |
| Super+M | Minimize to the Dock |
| Super+H / Super+Alt+H | Hide the application / hide the other applications on this Space; Command+Tab to the app brings all its hidden windows back |
| Super+Ctrl+F / Super+Alt+F | Full screen / zoom above the Dock |
| Super+Shift+3 / 4 / 5 | Screenshot of the screen / of a region or clicked window / capture menu (recording, text, QR). Add Ctrl to copy without saving |
| Ctrl+1…0 / Ctrl+Shift+1…0 | Go to Space N / move the window to Space N |
| Super+Ctrl+Left / Right | Previous / next Space (no wrap-around) |
| F3 / Super+F3 | Mission Control / Show Desktop |
| Super+Space | Spotlight: apps, open windows, calculator, every Omarchy setting, files, web |
| Super+Alt+Space | Omarchy menu (also on the bar's logo) |

### Apps and text

| Chord | Action |
| --- | --- |
| Super+C / V / X / A | Copy / paste / cut / select all (Omarchy default) |
| Super+N T S O P F Z R L , | New window, new tab, save, open, print, find, undo, reload, location bar, settings |
| Super+any other letter | Ctrl+letter in the app (bold, bookmark, find next, links...) |
| Super+Shift+letter | Ctrl+Shift+letter in the app: reopen tab (T), private window / new folder (N), save as (S), command palette (P), redo (Z)... In Files, Super+Shift+G is Go to folder and Super+Shift+. shows hidden files |
| Super+1…9 / Super+0 | Tab N / actual size |
| Super+- / Super++ (Super+= on US) | Zoom out / in |
| Super+Left / Right | Line start / end (terminals: Home / End) |
| Super+Up / Down | Document start / end (Files: enclosing folder / open) |
| Alt+Left / Right | Previous / next word (terminals: Esc b / Esc f) |
| Add Shift to the four above | Select instead of move |
| Alt+Backspace | Delete the previous word (terminals: Ctrl+W) |
| Super+Backspace | Delete to the line start (terminals: Ctrl+U; Files: move to Trash) |

Browser back and forward: two-finger swipe, or the mouse side buttons. Alt+Left is word navigation now, as on a Mac.

### Where Omarchy's shortcuts went

| Omarchy action | Was | Now |
| --- | --- | --- |
| App launchers (Browser, Editor, Files, Music, Calendar, Email...) | Super+Shift+letter | Super+Ctrl+Shift+letter (ChatGPT and Signal: from the launcher, their chords are Agent and Google Messages) |
| Activity (btop) / Passwords | Super+Shift+T / Super+Shift+/ | Super+Ctrl+Shift+T / Super+Ctrl+Shift+/ |
| Switch / move to workspace N | Super+N / Super+Shift+N | Ctrl+N / Ctrl+Shift+N |
| Close window, float toggle, pop out | Super+W, T, O | Super+Alt+W, T, O |
| Scratchpad, Quake console | Super+S, Super+\` | Super+Ctrl+Alt+S, Super+Alt+\` |
| Window grouping / split | Super+G / J | Super+Ctrl+G / J |
| Keybindings help | Super+K | Super+Ctrl+Alt+K |
| Input language (back) | Super+I (Shift) | Super+Alt+I (Shift) |
| Monitor scaling up | Super+/ | Super+Ctrl+/ |
| Transparency toggle | Super+Backspace | Super+Alt+Backspace |
| Focus / swap window by direction | Super(+Shift)+arrows | Super+Ctrl+Alt(+Shift)+arrows |
| Resize by 100 px | Super(+Shift)+- / = | Super+Ctrl+Alt(+Shift)+- / = |
| Notification action, layout cycle | Super+comma, Super+L | Super+Alt+comma, Super+Alt+L |

`hyprctl eval 'everest_keys.run("ALT + LEFT")'` replays any of these chords against the focused window, for testing without a keyboard.

## How the traffic lights work

`everest-early.lua` loads before Omarchy's defaults and wraps the titlebar plugin's `add_button`. Omarchy's floating-workspace code then adds its three square buttons as usual; the wrapper swaps them for the three traffic lights in macOS order. `everest.lua` loads last and sets the titlebar style, look and keys. The chord functions are exposed as `everest_actions` so they can be exercised with `hyprctl eval` (synthetic `wtype` chords do not reach Hyprland binds reliably: its keymap remaps them).

## App menu in the top bar

`everest.app-menu` is a personal bar widget placed right after the Omarchy logo; the Space numbers move to the start of the bar's right side (`install` does both in `shell.json`, `install --revert` puts them back). It shows the active app's name in bold, as on a Mac. Clicking it opens the app menu: Hide *App* (⌘H), Hide Others (⌥⌘H), New Window, Close Window, Minimize, Zoom, Enter Full Screen, Move to Space 1–5, Search Actions… (Spotlight) and Quit *App* (⌘Q), each with its shortcut. Real global app menus (File, Edit...) are not possible here: GTK 4 no longer exports menus, Chromium and Electron only do so on X11, and Hyprland has no app-menu protocol.

Test it without a pointer: `omarchy-shell everest.app-menu toggle`, `... state`, `... choose "Minimize"` (or `"Space 2"`, `"Hide"`, `"Quit"`).

## Spotlight

`everest.spotlight` is a personal shell plugin (in `shell-plugins/`, installed and listed in `shell.json` by `install`). Super+Space opens a search card; results come as you type:

- **Top Hit**, then **Applications** (name, generic name, keywords), **Windows** (open and minimized, by title or app), **Settings & Actions** (every entry of the Omarchy menu, with its place in the menu: "Theme — Appearance"; On/Off pairs like Nightlight appear once as a toggle; Remove and Install entries rank below everyday settings), **Files** (folders and files from the `localsearch` index, after a short pause in typing) and **Web** (DuckDuckGo).
- A **Calculator** row for arithmetic: `+ - * / % ^`, parentheses, `sqrt sin cos tan ln log abs round`, `pi`, `e`; `,` or `.` as the decimal point. Return copies the result.
- Up/Down or Tab move, Return opens, Ctrl+Return shows a file in Files (Super+Return stays the terminal), Escape or a click outside closes.

Test it without a keyboard: `omarchy-shell everest.spotlight search "theme"`, `... state`, `... move 1`, `... activate`. The matching and parsing logic is in `SpotlightModel.js`, which `node` can load directly.

## How the switcher works

`hypr/everest-switcher.lua` (ported from the Everest branch's `shell/plugins/app-switcher/bindings.lua`) enters a compositor submap on Super+Tab, so the held chord owns its keys, and commits when the last Super key is released. The plugin groups windows by the desktop entry that claims them, orders applications by focus history, freezes that order during one chord, and restores minimized windows the way the Dock does. A personal plugin cannot call the Dock service, so it dispatches the Dock's steps itself. If the plugin is not installed, Super+Tab falls back to cycling windows on the current Space.

Drive it without a keyboard: `omarchy-shell everest.app-switcher next|previous|commit|cancel|state`. Quickshell caches a plugin's inner QML files, so after editing `Switcher.qml` run `omarchy-restart-shell`.

## Omarchy updates

The layer is written against Omarchy 4.5 and checked against upstream `quattro` (4.6 release candidates). It adapts without changes when 4.6 arrives:

- Titlebar buttons: 4.6 draws button symbols as shapes and adds a fourth "tile" button. The traffic-light wrapper still replaces Omarchy's buttons with three lights and passes the shapes (close, minimize, maximize) along when the plugin supports them.
- Titlebar options are only set when the loaded plugin knows them, so a renamed or dropped option cannot stop `everest.lua` from loading.
- 4.6 gives apps that frame themselves (Chromium and other `o.self_framed_apps`) no compositor titlebar. When that list exists, their own window buttons are shown on the left in macOS order (`button-layout` `close,minimize,maximize:`); on 4.5 they stay hidden because the compositor titlebar already has the lights.
- Zoom recognises 4.6's `omarchy-titlebar` tag and the Dock's `visibility` setting (`hidden` and `first-app` give zoom the full height).
- 4.6 stops forcing click-to-focus on floating workspaces; the layer sets it for every workspace anyway.

A Hyprland package update disables Mission Control until `build-mission-control` is re-pinned and rebuilt for the new version.

## Known limits

- Holding Super and releasing it to switch has not been exercised with a physical keyboard here; IPC next/previous/commit/cancel, minimized restore and grouping were tested live.
- Swipes were verified through Hyprland's gesture manager with the probe (three and four fingers, both directions, repeatedly, and right after config reloads) but not on the physical trackpad. Pinch gestures cannot be injected by the probe; their actions were tested directly.
- Mission Control was loaded into the live session, opened and closed repeatedly (window geometry unchanged afterwards), but selecting a window by click and the swipe were not exercised with physical input.
- The Dock's height for zoom is a measured constant (`DOCK_BAND = 54` in `everest.lua`) for the Dock's default icon size; change it if the Dock is resized. An auto-hiding Dock is read from `shell.json` and gets the full height.
- Clicking a hidden app in the Dock brings back one window per click (the first-party Dock restores like minimize); Command+Tab restores all of them.
- Hide Others stays on the current Space, because the Dock restores windows to the Space in front of you.
- The stock Dock has no background of its own (a glass Dock arrives with Omarchy 4.6 or the full Everest shell), and the `[glass]` theme tokens are ignored by the stock shell.
