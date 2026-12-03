# Window menu

The green traffic light's menu for the macOS desktop profile, as on a Mac: resting the pointer on the button opens Move & Resize (halves and quarters), Fill & Arrange (Fill, Center), Enter Full Screen and Return to Previous Size. A click on the button itself still enters full screen. The profile's titlebars build posts `hyprbarsbutton` socket2 events as the pointer arrives on and leaves a button added with `menu = "window"`; the choices dispatch to `everest_windows.tile(...)` in `default/hypr/macos-windows.lua`. Nothing runs while the pointer is elsewhere.

It remains dormant unless the macOS profile's window management is loaded, which sets `EVEREST_WINDOW_MANAGEMENT=1` for the shell, or its entry is in the `plugins` array of `~/.config/omarchy/shell.json`:

```json
{ "id": "everest.window-menu" }
```

For scripted checks, IPC opens it under a given button and reports its state:

```bash
omarchy-shell everest.window-menu open '{"address":"0x…","monitor":"eDP-1","x":71,"y":50,"w":12,"h":12}'
omarchy-shell everest.window-menu state
omarchy-shell everest.window-menu close
```
