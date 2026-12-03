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
- Titlebars get traffic lights on the left (close, minimize, zoom), grey when inactive, and a centered proportional title. Double-click a titlebar to zoom.
- GTK apps and Chromium drop their own window buttons (`button-layout` is `appmenu:`), so the traffic lights are the only controls.
- Click to focus, natural scrolling, three-finger horizontal swipe between Spaces.
- Rounded corners, hairline borders and soft shadows.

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
| Super+Tab / Shift+Tab | Next / previous window on this Space |
| Super+\` | Next window of the same application |
| Super+M | Minimize to the Dock |
| Super+Ctrl+F / Super+Alt+F | Full screen / zoom |
| Super+Ctrl+Left / Right | Previous / next Space |
| Super+Space | Omarchy launcher |

Displaced Omarchy actions: close window Super+Alt+W, float toggle Super+Alt+T, pop out Super+Alt+O, scratchpad Super+Ctrl+Alt+S, Quake console Super+Alt+\`, notification action Super+Alt+comma, layout cycle Super+Alt+L.

## How the traffic lights work

`everest-early.lua` loads before Omarchy's defaults and wraps the titlebar plugin's `add_button`. Omarchy's floating-workspace code then adds its three square buttons as usual; the wrapper swaps them for the three traffic lights in macOS order. `everest.lua` loads last and sets the titlebar style, look and keys. The chord functions are exposed as `everest_actions` so they can be exercised with `hyprctl eval` (synthetic `wtype` chords do not reach Hyprland binds reliably: its keymap remaps them).

## Known limits

- Super+Tab cycles windows on the current Space; it is not a visual application switcher yet.
- A zoomed window covers the Dock instead of stopping above it.
- No Mission Control: Hymission is not installed for Hyprland 0.56.2.
- Theme is still the active Omarchy theme (tokyo-night), not Everest.
