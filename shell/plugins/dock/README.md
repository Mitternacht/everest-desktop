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

With the matching experimental Hyprland material package, `materials.layerGeometry: true` enables native material geometry for the glass body. The ordinary Dock appearance and compositor remain unchanged unless that flag and matching package are explicitly selected.
