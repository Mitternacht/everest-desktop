# Window menu

The green traffic light's menu for the macOS desktop profile, as on a Mac: resting the pointer on the button opens Move & Resize (halves, quarters and thirds), Fill & Arrange (Fill, Center, Split Pair, Grid), Enter Full Screen and Return to Previous Size. A click on the button itself still enters full screen. The profile's titlebars build posts `hyprbarsbutton` socket2 events as the pointer arrives on and leaves a button added with `menu = "window"`; the choices dispatch to `everest_windows.tile(...)` in `default/hypr/macos-windows.lua`. Nothing runs while the pointer is elsewhere.

The menu is one glass card in its own layer, `everest-window-menu`. With `materials.layerGeometry` on, the layer is 2 px larger than the card on each side for the card's hairline. Where the compositor draws liquid glass, it is larger by the material's `shadowReach` (40 px) plus 16 px instead, because the compositor draws the card's shadow inside the layer and the glass runs a little past the card as it lands; the shell's own rim and hairline are not painted then. Only the card takes input either way.

In liquid glass the card's glass pours out of the button the menu hangs from. It starts as a bead on the button and grows into the card on the house `LiquidSpring`: a drop that squares off as it lands, nine tenths of the way in about 120 ms, some 7% past its right and bottom edges (16 px for the full menu), one small rebound, at rest within half a second. It stays on the screen, and its top edge stops on the card's. Closing sends it back into the button with no wobble in under 200 ms (pull 10, damping 0.62), thinning out over the last fifth. The choices never ride the spring and never show outside the glass: they fade in over 120 ms once the glass is nine tenths of the way, with the card's fill, which follows the glass's shape, and are gone at once when the menu closes. The layer stays mapped until the glass is back in the button. Without liquid glass the card fades and grows from 0.97 as before.

It remains dormant unless the macOS profile's window management is loaded, which sets `EVEREST_WINDOW_MANAGEMENT=1` for the shell, or its entry is in the `plugins` array of `~/.config/omarchy/shell.json`:

```json
{ "id": "everest.window-menu" }
```

For scripted checks, IPC opens it under a given button and reports its state:

```bash
omarchy-shell everest.window-menu open '{"address":"0x…","monitor":"eDP-1","x":71,"y":50,"w":12,"h":12}'
omarchy-shell everest.window-menu pick
omarchy-shell everest.window-menu state
omarchy-shell everest.window-menu close
```
