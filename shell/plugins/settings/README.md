# System Settings

`everest.settings` is Everest's one settings window: a searchable sidebar of panes beside the selected pane. It is an ordinary floating window of the shell process, so it has titlebar traffic lights, minimizes to the Dock and appears in the application switcher.

Open it from **System Settings…** in the Omarchy menu, with Command+comma while no window is focused, or from the command line. `open` takes a pane id or one of the bar panels' names; without one it shows the pane it last showed.

```bash
omarchy-shell everest.settings open
omarchy-shell everest.settings open sound
omarchy-shell everest.settings close
```

In the window, Command+F returns to the search field, Up and Down walk the panes from there, Tab moves through a pane's controls, and Command+W, Command+Q or Escape close it.

## Panes and their backends

A pane owns no settings. It reads and writes what the rest of Omarchy already uses, is created when selected and destroyed when another is, and the window builds nothing while closed.

| Pane | Backend |
| --- | --- |
| Wi-Fi | `omarchy-network-wifi`; passwords go to its stdin |
| Bluetooth | `Quickshell.Bluetooth` and `omarchy-bluetooth` |
| Notifications | the notification service's Do Not Disturb; it has no per-app rules |
| Sound | Pipewire, `omarchy-audio-*-set-default` |
| Appearance | `omarchy-theme-*`, `omarchy-hyprland-window-transparency`, `omarchy-toggle-animations`, `materials.layerGeometry` in `shell.json`; the accent comes from the theme |
| Desktop & Dock | `omarchy-dock` (with `magnification` once the Dock has it), the `dock` icon size in `shell.json`, and `omarchy-hot-corners` where the hot corners plugin is installed |
| Window Management | The Everest macOS profile reads the saved regions and keybindings on each Hyprland load. |
| Displays | `omarchy-monitor-state`, the `omarchy-hyprland-monitor-*` helpers and the Night Light service; resolution, refresh rate and scale are tried first (see below) |
| Battery | UPower, `omarchy-powerprofiles-*`, `omarchy-battery-limit`, and `omarchy-toggle-low-power` where it exists |
| Keyboard | `omarchy-hyprland-input` for key repeat, `omarchy-setup-keyboard` for layouts |
| Trackpad | `omarchy-hyprland-input`, `omarchy-device-touchpad` |

General, Accessibility, Privacy & Security and Users & Groups show **Coming soon**, as does Software Update until the `everest.software-update` plugin is installed; picking it then opens that window.

## Window Management

Open **Window Management** or run `omarchy-shell everest.settings open windows`. Choose an action, select modifiers and a key, or clear the shortcut. Drag over the 12 × 12 grid to set the region. The numbered previews for Split Pair and Grid link to the individual regions they use. Choose **Reset action** to restore its defaults. **Apply** saves all pending edits to `$XDG_CONFIG_HOME/omarchy/window-layouts.json` (normally `~/.config/omarchy/window-layouts.json`) and reloads Hyprland. Switching panes before applying discards pending edits.

The macOS desktop profile uses these regions for floating windows. Super + Ctrl + Alt + Space opens the layout menu. With the same modifiers, 1–3 select thirds, 4–5 select two thirds, M centers, P pairs and G arranges up to four windows. With three windows, Grid uses the left half and both right corners. With one it uses Fill. These defaults live in `default/everest/window-layouts.json`. Saved preferences survive restarts. The previous window size used by Restore lasts until a configuration reload.

## Trying a display change

A change of resolution, refresh rate or scale runs with `OMARCHY_MONITOR_NO_SAVE=1`, which makes `omarchy-hyprland-monitor-persist` save nothing. **Keep changes** runs the same command again without it. **Revert**, 15 seconds without an answer, or leaving the pane reloads Hyprland, which brings back what is saved and configured.

A pane is a QML file named in `SettingsModel.js`, built on `SettingsPage`, `SettingsGroup` and `SettingsRow`. Logic that can be wrong on its own lives in `SettingsModel.js` and `PaneModel.js`, which `test/shell.d/settings-test.sh` runs under Node.

## Material

The sidebar is the theme's `glass.tint` at `glass.panel-alpha` over the compositor's window blur. `LayerMaterial` is not used: it publishes shapes for layer-shell surfaces, and this is a toplevel window.

## Names

Every window of the shell has the class `org.quickshell`, and titlebars, the menu bar, the Dock and the launcher name a window by its class's desktop entry. The Everest profile therefore ships `dev/macos/applications/org.quickshell.desktop` as "System Settings" ahead of Quickshell's own entry.
