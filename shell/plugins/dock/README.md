# Dock

The built-in `omarchy.dock` service shows pinned and running applications on floating workspaces. It activates and cycles application windows, restores minimized windows, launches desktop entries through the shell's application library, and supports drag ordering and the app grid.

The experimental macOS profile reuses this service. Set `dock.appearance` to `"glass"` in the guest's `~/.config/omarchy/shell.json` to add a rounded translucent surface, app-name tooltips, running indicators and an accent dot for the focused application:

```json
{
  "dock": {
    "position": "bottom",
    "appearance": "glass",
    "autohide": false,
    "pinned": ["org.gnome.Nautilus", "chromium", "foot"]
  }
}
```

Merge these fields into the existing shell configuration. Omitting `appearance` keeps the original transparent dock. The glass appearance uses theme palette and spacing tokens. Compositor blur on the `omarchy-dock` layer supplies the background blur; the shell adds tint and edge highlights. It does not implement optical refraction.

Floating mode must be applied through `o.workspace_mode` and recorded in the usual workspace-layout state files so the dock, minimize command and compositor agree. In a fresh development guest, `omarchy hyprland workspace layout default floating` establishes that saved default. Existing busy workspaces retain their previous layout and can be changed with the workspace layout command.

Validate in the development VM with a pinned application closed, one and two running windows, a minimized window, application focus switching, hover labels, drag ordering, auto-hide, fullscreen, fractional display scaling and reduced motion. Test all four dock edges if changing its geometry.

The glass Dock ends with a divider, a Downloads stack and the Trash; `dock.downloads` and `dock.trash` turn either on or off by name. The trash (`$XDG_DATA_HOME/Trash/files`) is followed by a directory watch; `~/Downloads` is listed and watched only while its stack is open. Clicking Downloads shows the newest twelve files in a glass grid; clicking the Trash runs `omarchy dock open-trash`, which opens it in the default file manager (`trash:///` for those that browse it, the trashed files' folder for Folio and others); its right-click menu empties it after asking; files dropped on it move to the trash with `gio trash`. Right-clicking the divider opens the Dock's settings, including Magnification (`omarchy dock magnification on|off`, stored as `dock.magnification`; `dock.magnifiedSize` sets the largest icon).

App icons carry a red count of unread notifications: cards on screen and ones that timed out or were silenced, until their app is in front. A notification is matched to an app by its desktop entry, its name, or for a web app its site.

With the matching experimental Hyprland material package, `materials.layerGeometry: true` enables native material geometry for the glass body. The ordinary Dock appearance and compositor remain unchanged unless that flag and matching package are explicitly selected.

Where that package draws liquid glass (material geometry API 4 with `decoration:blur:enabled` and `decoration:blur:acrylic:liquid` both on, which the shell reads as `liquidAvailable` on the material), the Dock's layer holds one `LayerMaterialGroup` of clear glass in place of the single body shape. Its shapes are the body and, each a `DockPour`, the right-click menu, the menu's submenu and the label over a hovered icon. The compositor draws their rim, hairline and shadow, so the shell hides its own `GlassRim` and `CardShadow` on the body and the menus, and nothing outside a shape is blurred: the group is always clipped to its shapes. While a menu is open the group's `merge` is 2.5 times the gap between the Dock and the menu (the Dock's margin plus what magnification raises the icons by), which joins the two with a neck of glass. A `DockPour` is glass that pours out of the Dock and flows back into it. It starts as a bead just inside the Dock's edge under the icon that was clicked or hovered, so nothing shows until it moves, and grows into the menu's or label's place on the house `LiquidSpring`: nine tenths of the way in about 100 ms, some 7% past its far edge, one small rebound, at rest within half a second. It travels as a drop and squares off as it lands, never runs off the layer, and never draws back from the edge it came from. A label's spring is stiffer (pull 9, damping 0.45: about 2 px past, at rest in 300 ms). The neck rides a spring of its own in step with the menu, so the bead stands on the Dock with a fillet and the neck thickens as the menu runs past; a label, which rests clear of the Dock, gets a neck only on its way, which stretches and lets go once it has landed. A submenu's bead sits inside its menu's glass at the row that opened it, and its glass rides the menu's, so the two go back into the Dock as one piece. The way back has no wobble and takes under 200 ms (pull 10, damping 0.62, the panels' values). Rows and labels never ride the spring and are never shown outside their glass: they fade in over 90 ms once the glass is nine tenths of the way, with the fill, which follows the glass's shape, and are gone at once when the glass leaves. Each Dock slot owns the pour for the menu opened from it, so moving the menu from one icon to another lets the old glass flow back while the new one grows. The menus' fill is raised to at least 0.82 alpha there, since clear glass leaves the backdrop sharp and a little enlarged behind their rows. The glass lights up under the pointer while it is over the Dock, over 160 ms, and the light leaves over 110 ms. The layer is 40 logical pixels deeper inward in this mode, to leave room for the shadows the compositor casts inside it. Without liquid glass (an older package, Low Power, reduced motion, `EVEREST_GLASS_LIQUID=0`) none of this applies and the Dock is drawn as before.

The Downloads stack and the app grid's card are single liquid glass shapes. The stack's glass comes and goes with the card's fade, and the grid's leaves with the card while an app is dragged out toward the Dock. The Trash's menu registers no shape and keeps the shell's rim and shadow. The app grid's right-click menu is not part of the card's glass either: it keeps its rim and hairline, with a fill of at least 0.6 alpha in liquid glass.
