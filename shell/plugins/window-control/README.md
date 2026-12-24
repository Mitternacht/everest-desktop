# Window control

The guide to window control, the keyboard mode of the macOS desktop profile: Super+E turns it on, and while it is on single keys place, move and size the focused window and work the Spaces. A card above the Dock shows the keys, a small live map of the screen with the placing keys standing where they put the window, where the focused window is now, and the display's Spaces by number. [The keyboard section](../../../dev/macos/README.md#window-control) lists every key.

The keys are not the shell's. `default/hypr/macos-window-control.lua` binds them in a compositor submap, so they work whether or not the guide is up, and the guide takes neither the keyboard nor clicks. The one thing it tells the compositor is that the screen has locked, which ends the mode. Its layer is `everest-window-control`.

It follows two socket2 events and nothing polls. `submap` says when the mode turns on and off. `custom` carries a report after each change while it is on, `everest-window-control ` followed by JSON:

| Field | Meaning |
| --- | --- |
| `window`, `app` | Address and class of the focused window, null without one |
| `state`, `share` | `fullscreen`, `zoomed`, `tiled`, `free` or the zone it fills, and for a half its share of the screen in percent |
| `focused`, `windows` | The focused window's box and the others' from back to front, `[x, y, width, height]` in thousandths of the screen |
| `spaces`, `space` | The display's Spaces as `[number, 1 when it holds windows]`, and the current one |
| `screen` | The display in use; the guide moves there when it changes |

The compositor cuts an event off at 1024 bytes, so a report holds at most 24 windows.

The card is an `OverlayGlass` with `quick` set, as the menu is. On a screen too narrow for it the whole guide gets smaller. It remains dormant unless the profile's window management is loaded, which sets `EVEREST_WINDOW_MANAGEMENT=1` for the shell, or its entry is in the `plugins` array of `~/.config/omarchy/shell.json`:

```json
{ "id": "everest.window-control" }
```

For scripted checks, IPC reports whether it shows and the last report:

```bash
omarchy-shell everest.window-control state
```
