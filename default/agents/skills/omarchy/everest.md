# Everest Desktop Actions

On the Everest desktop (the macOS-like profile: `omarchy_macos_desktop` in the Hyprland config), windows, Spaces, the Dock and panels have named actions that answer in JSON. Use them rather than parsing `hyprctl` output or sending keybindings.

```bash
omarchy-everest-action list                                  # every action and its arguments
omarchy-everest-action windows.list
omarchy-everest-action windows.tile '{"region": "left"}'     # the focused window
omarchy-everest-action windows.screenshot '{"window": "0x55d1c0a3b2f0"}'
omarchy-everest-action panels.open '{"panel": "everest.control-center"}'
```

Window ids are the `id` from `windows.list`; `"active"` is the focused window. Actions that close windows, quit apps, type, press keys, or change settings act at once: do them only when the user asked for exactly that.

The same actions are MCP tools for an agent whose user registered the server (`omarchy-everest-mcp install claude` or `codex`). Which capabilities it may use is the user's choice in `~/.config/omarchy/everest/agent-access.json`: never edit that file to grant yourself one.

The full reference is `$OMARCHY_PATH/docs/everest-actions.md` in a source checkout.
