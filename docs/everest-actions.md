# everest_actions

The Everest desktop's window, Space, Dock and panel actions have stable names and answer in JSON, so scripts and coding agents can see and arrange the desktop without scraping `hyprctl` output or guessing keybindings. [`default/everest/actions.json`](../default/everest/actions.json) is the catalog: every action's name, owner, capability and arguments. Every transport reads it.

## Transports

| From | Call | Answers with |
| --- | --- | --- |
| A terminal or script | `omarchy-everest-action windows.tile '{"region": "left"}'` | the result envelope; exit 0 on success, 1 on a refused action |
| The compositor | `hyprctl repl 'return everest_actions.call("windows.list")'` | the result envelope |
| The compositor, fire and forget | `hyprctl eval 'everest_actions.call("spaces.switch", { space = 2 })'` | `ok` (the action ran; `eval` prints no return value) |
| The shell | `omarchy-shell everest.actions call panels.open '{"panel": "omarchy.audio"}'` | the result envelope |
| A coding agent | the MCP server, `omarchy-everest-mcp` | MCP tool results |

`omarchy-everest-action list` and `omarchy-shell everest.actions list` print the catalog; `everest_actions.list()` returns it inside the compositor.

Each action has one owner. The compositor's Lua module ([`default/hypr/everest-actions.lua`](../default/hypr/everest-actions.lua)) owns windows, Spaces, monitors, Mission Control, quitting apps and key presses. The shell's `everest.actions` service ([`shell/plugins/everest-actions/`](../shell/plugins/everest-actions/)) owns apps, the Dock, panels and notifications. Window screenshots and typing are host actions and run in the caller's process.

`omarchy-everest-action` and the MCP server reach every owner and return its real result. The compositor and shell transports hand each other's actions over without waiting and answer `{"forwarded": "shell"}` or `{"forwarded": "compositor"}`; host actions answer `host_only` there.

The compositor module loads with the macOS profile (`default.hypr.macos`). On a session without it, `omarchy-everest-action` loads it on first use.

## Results

Every call answers one envelope:

```json
{"ok": true, "action": "windows.focus", "result": {}}
{"ok": false, "action": "windows.focus", "error": {"code": "not_found", "message": "No window 0xdead"}}
```

| Code | Meaning |
| --- | --- |
| `unknown_action` | No action of that name |
| `invalid_args` | Arguments are not a JSON object, or one is unknown, missing or out of range |
| `not_found` | The window, app or panel does not exist |
| `invalid_state` | The window is in no state for it, such as resizing a tiled window |
| `unavailable` | A component is missing: the compositor or shell did not answer, the Dock is off, Mission Control is not loaded |
| `host_only` | Ask `omarchy-everest-action` or the MCP server instead |
| `denied` | MCP only: the user has not allowed that capability |
| `failed` | The compositor or a tool refused |

A window is:

```json
{"id": "0x55d1c0a3b2f0", "stable_id": "18000003", "app": "foot", "title": "build", "pid": 4242,
 "space": 1, "special": null, "minimized": false, "minimized_from": null, "monitor": "eDP-1",
 "x": 8, "y": 36, "width": 948, "height": 1036, "floating": true, "fullscreen": "none",
 "focused": true, "pinned": false, "xwayland": false}
```

`id` is the window's address and is what `window` arguments take; `"active"` names the focused window. `windows.list` orders windows by how recently they were focused. A minimized window has `space: null`, `minimized: true` and the Space it left in `minimized_from`. `fullscreen` is `none`, `zoom` or `fullscreen`. Positions and sizes are layout pixels, as `monitors.list` reports each monitor's `usable` area.

## Actions

A `?` marks an optional argument.

| Action | Arguments | Capability | Owner | Does |
| --- | --- | --- | --- | --- |
| `windows.list` | `space`?, `include_minimized`? | read | compositor | Every mapped window, minimized ones included, in focus order |
| `windows.active` | — | read | compositor | The focused window |
| `windows.focus` | `window` | arrange | compositor | Focus and raise a window, switching to its Space and restoring it from the Dock |
| `windows.move` | `window`?, `space`? or `x` and `y` | arrange | compositor | Move a window to another Space without following it, or place a floating window |
| `windows.resize` | `window`?, `width`, `height` | arrange | compositor | Resize a floating window |
| `windows.tile` | `window`?, `region` | arrange | compositor | `left`, `right`, `top`, `bottom`, the four corners, `fill`, `center`, or `grid` (the tiling layout) |
| `windows.minimize` | `window`? | arrange | compositor | Minimize to the Dock |
| `windows.restore` | `window` | arrange | compositor | Bring a minimized window back to the Space it left |
| `windows.fullscreen` | `window`?, `mode`?, `state`? | arrange | compositor | `mode` `fullscreen` or `zoom`; `state` `toggle`, `on` or `off` |
| `windows.close` | `window` | close | compositor | Close a window, as its close button would |
| `windows.screenshot` | `window`?, `max_width`? | capture | host | PNG of one window's own contents, never what overlaps it |
| `spaces.list` | — | read | compositor | Every Space with its monitor, layout and window count |
| `spaces.switch` | `space` | arrange | compositor | Show a Space |
| `monitors.list` | — | read | compositor | Geometry, scale and usable area of every monitor |
| `overview.toggle` | — | ui | compositor | Mission Control |
| `apps.list` | `query`? | read | shell | Installed apps as the launcher shows them, with running and pinned state |
| `apps.launch` | `app` | launch | shell | Start an app by desktop id |
| `apps.quit` | `app` | close | compositor | Close every window of a window class |
| `dock.state` | — | read | shell | Position, visibility, pins and each item's windows |
| `dock.app_grid` | `open`? | ui | shell | Open or close the app grid |
| `dock.pin`, `dock.unpin` | `app` | settings | shell | Keep an app in the Dock, or take it out |
| `panels.list` | — | read | shell | Panels, menus and overlays, and whether each is open |
| `panels.open`, `panels.close` | `panel` | ui | shell | For example `everest.control-center`, `omarchy.audio` |
| `notifications.recent` | `limit`? | notifications | shell | Notifications on screen and closed in the last 24 hours, newest first |
| `notifications.center` | `open`? | ui | shell | Open or close the Notification Center |
| `notifications.clear` | `id`? or `all`? | settings | shell | Clear one notification, or every one with `all: true`; they do not come back |
| `notifications.set_dnd` | `on` | settings | shell | Do Not Disturb |
| `input.shortcut` | `window`?, `mods`?, `key` | input | compositor | Press a chord in a window |
| `input.type` | `text` | input | host | Type text into the focused window |

Only these panels can be listed and opened: `everest.control-center`, `everest.notification-center`, `omarchy.menu`, `omarchy.audio`, `omarchy.monitor`, `omarchy.power` and `omarchy.clock`. Third-party plugins, user clones and every other panel are refused; the allowlist is in `ActionsModel.js`.

Notifications come from the shell's stored rows, so a verification code reads as redacted and click commands and buttons are never included.

## The MCP server

`omarchy-everest-mcp` is a [Model Context Protocol](https://modelcontextprotocol.io/) server over stdio. The agent starts it as a child process; it opens no network socket and nothing registers it until you do:

```bash
omarchy-everest-mcp install claude
```

```bash
omarchy-everest-mcp install codex
```

The first runs `claude mcp add --scope user everest -- omarchy-everest-mcp`. The second runs `codex mcp add` and then adds `env_vars` to the server's table in Codex's `config.toml`, because Codex starts servers with only a few variables of its own environment. Any other MCP client takes the command `omarchy-everest-mcp` and needs the desktop session's environment.

Each action is a tool named with underscores (`windows_tile`). `windows_screenshot` returns the PNG as an image.

### What an agent may do

Capabilities are set in `~/.config/omarchy/everest/agent-access.json`. The file is optional, and only a literal `true` or `false` changes a capability:

```json
{
  "capabilities": {
    "capture": true,
    "notifications": true
  },
  "notify_on_capture": true,
  "audit": true
}
```

| Capability | Default | Covers |
| --- | --- | --- |
| `read` | on | Listing windows, Spaces, monitors, apps, panels and the Dock |
| `arrange` | on | Focus, move, resize, tile, minimize, restore, full screen, switching Spaces |
| `ui` | on | Opening and closing panels, Mission Control, the app grid |
| `capture` | **off** | Screenshots of a single window |
| `notifications` | **off** | Reading recent notifications |
| `launch` | **off** | Starting applications |
| `close` | **off** | Closing windows and quitting applications |
| `input` | **off** | Key presses and typing |
| `settings` | **off** | Dock pins, Do Not Disturb, clearing notifications |

Tools of a switched-off capability are neither listed nor run, and a call to one answers `denied` without reaching the desktop. A file that is not valid JSON leaves the defaults in force and says so on stderr. The server reads the file when it starts, so restart the agent after changing it; `omarchy-everest-mcp status` prints what is in force.

The first screenshot of a window in a couple of minutes raises a notification naming the agent and the window (`notify_on_capture`). Every call is appended to `~/.local/state/omarchy/everest/agent-actions.log` (`audit`), with typed text recorded only by its length. Screenshots are written to `$XDG_RUNTIME_DIR/everest/captures`, readable only by you, cleared after an hour and gone at logout.

These switches limit what an agent can do *through this server*. They are not a sandbox: an agent that may run shell commands in your session can call `hyprctl` or `omarchy-everest-action` directly, and its own permission settings are what stop that. Whatever an agent reads (titles, screenshots, notifications) goes wherever that agent sends its conversation, so a cloud model sees it.

## Asking the agent from the keyboard

On the macOS profile:

- `Super + Shift + A`, **Ask about this window**: takes the focused window's own contents, reads its text with tesseract (the OCR `omarchy capture text` uses; set `OMARCHY_OCR_LANGS` for other languages), and opens the default agent in a floating terminal with the text and the screenshot's path.
- `Super + Shift + Alt + A`, **Explain clipboard**: the same for the clipboard's text or image. Content a password manager marked secret is refused before anything is written.

Both run `omarchy-agent-ask`, which works on any Omarchy session (`omarchy agent ask window`). Pressing the key is the consent: the text and image go to your default agent and wherever it sends them. With no default agent chosen, the agents panel opens and the prompt waits on the clipboard. The files live in `$XDG_RUNTIME_DIR/everest/ask`, readable only by you and gone at logout.

The screenshot and clipboard are untrusted content, and text in them can try to instruct the agent. So the ask flow starts it with `omarchy-agent --supervised`, never in the auto-approve mode other launches use: Claude Code, Cursor, Copilot, Grok, Antigravity, Qwen and Kilo start in plan mode, Codex in a read-only sandbox that asks, and Pi with only its reading tools and no extensions or MCP servers. Any other agent is not started, and a notification says so. Your own agent configuration (allow rules, MCP servers) still applies inside those modes.

## Adding an action

Add it to the catalog with its owner and capability, then implement it where the owner lives: a handler in `everest-actions.lua`, in `Service.qml`, or a host method in [`default/everest/everest_actions.py`](../default/everest/everest_actions.py). Names are `noun.verb`; an existing name keeps its meaning. Anything that destroys work, injects input, starts programs or changes settings goes under a capability that is off by default.
