---
name: everest
description: >
  REQUIRED together with the omarchy skill whenever the desktop is Everest: OMARCHY_MACOS_PREFIX is set,
  or the user says Everest. Everest runs on Omarchy but keeps its menu bar, Dock and idle settings in
  another file, and changes to the desktop itself go through its own checkout. Triggers: Everest, menu
  bar, Dock, Control Center, Notification Center, System Settings, liquid glass, Mission Control, Spaces,
  everest apply, everest undo, everest pull.
---

# Everest

Everest is a desktop of its own on top of the installed Omarchy. If `$OMARCHY_MACOS_PREFIX` is empty, this is the Omarchy session: use the omarchy skill alone.

Inside Everest the omarchy skill applies, with these differences:

| For | In Everest |
| --- | --- |
| Menu bar, Dock, idle and lock times | `$OMARCHY_SHELL_CONFIG` (`~/.config/everest/shell.json`). `~/.config/omarchy/shell.json`, which the omarchy skill names, is only the Omarchy session's. `omarchy bar` and `omarchy dock` change the right one. |
| Shortcuts, monitors, input, look, autostart | `~/.config/hypr/{bindings,monitors,input,looknfeel,autostart}.lua`, shared with Omarchy. They override Everest's defaults, and System Settings overrides them. Blur belongs to the glass, whose colours and strength `everest_glass_prism` in `looknfeel.lua` changes. `~/.config/hypr/hyprland.lua` is not read: put window rules in `looknfeel.lua`. |
| Themes, wallpaper, fonts | Shared with Omarchy. |
| Windows, Spaces, Dock and panels right now | `omarchy-everest-action list` shows the actions, `omarchy-everest-action <action> '<json>'` runs one. |
| Updates | `omarchy update`, which updates the Omarchy underneath and its tools. Never point it at Everest's source. |

## Changing the desktop itself

Never edit `$OMARCHY_PATH`, `/opt` or `/usr/share/omarchy`: they are copies that get replaced. The source is the checkout the `everest` command belongs to:

```bash
checkout=$(realpath ~/.local/bin/everest); checkout=${checkout%/dev/macos/everest}
```

Read `EVEREST.md` there first. Edit the checkout, look at it with `everest try`, put it on the running desktop with `everest apply`, and go back with `everest undo`. In a worktree of it run that tree's own `dev/macos/everest` instead: the command on `PATH` belongs to the main checkout. Applying takes the menu bar and Dock away for a moment, so do it when the user expects it. Do not run `everest install` or `everest pull` unless the user asks.
