-- Everest daily desktop: a macOS-like layer on stock Omarchy.
-- Loaded LAST from hyprland.lua, after Omarchy defaults, personal files and
-- toggles, so it wins. Floating-by-default lives in
-- ~/.local/state/omarchy/workspace-layouts/default.lua (Appearance > Workspace
-- Layout), which also makes the Dock show.
--
-- Super acts as Command. Remove the require("hypr.everest") line in
-- hyprland.lua to go back to stock behavior.

------------------------------------------------------------------------------
-- Look and feel
------------------------------------------------------------------------------
hl.config({
  input = {
    -- Click to focus, like macOS. Scrolling still reaches the window under
    -- the pointer.
    follow_mouse = 0,
    float_switch_override_focus = 0,
    focus_on_close = 2,
    touchpad = {
      natural_scroll = true,
      clickfinger_behavior = true,
    },
  },
  cursor = {
    no_warps = true,
  },
  general = {
    border_size = 1,
    resize_on_border = true,
    extend_border_grab_area = 8,
    col = {
      -- Hairline edges: the shadow separates windows, the border only defines them.
      active_border = "rgba(ffffff26)",
      inactive_border = "rgba(ffffff0f)",
    },
  },
  decoration = {
    rounding = 12,
    rounding_power = 2.4,
    shadow = {
      enabled = true,
      range = 30,
      render_power = 3,
      color = "rgba(00000080)",
      color_inactive = "rgba(00000045)",
      offset = { 0, 8 },
    },
    -- Frosted glass behind see-through surfaces such as the Command+Tab
    -- switcher. Windows on floating workspaces stay fully opaque.
    blur = {
      enabled = true,
      size = 6,
      passes = 3,
      new_optimizations = true,
      xray = false,
      noise = 0.01,
      contrast = 1.0,
      brightness = 0.8,
      vibrancy = 0.2,
      -- Bar popups (clock, audio, the app menu...) are popup surfaces of the
      -- bar's layer: blur behind them too, only where they are drawn.
      popups = true,
      popups_ignorealpha = 0.2,
    },
  },
  misc = {
    focus_on_activate = true,
  },
})

------------------------------------------------------------------------------
-- Mission Control (Hymission)
------------------------------------------------------------------------------
-- A native plugin built by everest/daily/build-mission-control for exactly
-- this Hyprland. It runs inside the compositor, so it is only loaded on the
-- version it was built for, and never when the off switch exists:
--   touch ~/.local/state/everest-daily/mission-control-off
local home = os.getenv("HOME")
local mission_control = home .. "/.local/lib/everest/hymission/hymission.so"
local mission_control_built_for = "0.56.2"
local function exists(path)
  local file = io.open(path, "r")
  if file then
    file:close()
    return true
  end
  return false
end
if hl.version() == mission_control_built_for and exists(mission_control)
    and not exists(home .. "/.local/state/everest-daily/mission-control-off") then
  -- Like the titlebar plugin: loading reloads the config, and that pass finds
  -- hl.plugin.hymission below.
  hl.plugin.load(mission_control)
end
local overview = hl.plugin and hl.plugin.hymission

if overview then
  hl.config({
    plugin = {
      hymission = {
        only_active_workspace = 1,
        only_active_monitor = 0,
        show_special = 0,
        workspace_strip_thickness = 130,
        workspace_strip_gap = 20,
        workspace_strip_force_show = 1,
        workspace_change_keeps_overview = 1,
        hide_bar_when_strip = 0,
        hide_hyprbars_during_overview = 1,
        outer_padding_bottom = 104,
        search_auto_open = 0,
        search_top_margin = 180,
        gesture_invert_vertical = 0,
        toggle_switch_mode = 0,
        overview_focus_follows_mouse = 0,
        selected_expand_scale = 1,
        hover_expand_scale = 1,
        backdrop_color = "rgba(07080a52)",
        backdrop_blur = 1,
      },
    },
  })
end

------------------------------------------------------------------------------
-- Spaces, as on a Mac
------------------------------------------------------------------------------
-- Hyprland deletes a workspace the moment it is empty and will not swipe past
-- an empty last one or before the first. With every window on one workspace,
-- a three-finger swipe therefore worked once per direction. Keep a fixed row
-- of Spaces on every monitor, inside that monitor's Omarchy block of ten, so a
-- swipe always has somewhere to go; swiping stops at either end, as on a Mac.
local SPACES = 5

local function keep_spaces(monitor)
  if not (monitor and o.workspaces and o.workspaces.workspace_id) then
    return
  end
  for slot = 1, SPACES do
    hl.workspace_rule({ workspace = tostring(o.workspaces.workspace_id(monitor, slot)), monitor = monitor.name, persistent = true })
  end
end

for _, monitor in ipairs(hl.get_monitors()) do
  keep_spaces(monitor)
end
hl.on("hyprland.start", function()
  for _, monitor in ipairs(hl.get_monitors()) do
    keep_spaces(monitor)
  end
end)
hl.on("monitor.added", keep_spaces)

hl.config({
  gestures = {
    workspace_swipe_distance = 300,
    workspace_swipe_cancel_ratio = 0.5,
    workspace_swipe_min_speed_to_force = 30,
    -- Past the last Space, a swipe from a Space with windows adds a new one.
    workspace_swipe_create_new = true,
    workspace_swipe_forever = false,
    workspace_swipe_direction_lock = false,
    workspace_swipe_use_r = false,
  },
})

-- Keyboard: Super+Ctrl+Left / Right step one Space without wrapping around.
local function step_space(step)
  return function()
    local monitor = hl.get_active_monitor()
    local workspace = hl.get_active_workspace()
    if not (monitor and workspace) or workspace.special or workspace.id < 1 then
      return
    end
    local base = o.workspaces.workspace_id(monitor, 0)
    local slot = workspace.id - base
    local target = slot + step
    if target < 1 or target > 10 or (target > SPACES and workspace.windows == 0) then
      return
    end
    hl.dispatch(hl.dsp.focus({ workspace = tostring(base + target) }))
  end
end
o.rebind("SUPER + CTRL + RIGHT", "Next Space", step_space(1))
o.rebind("SUPER + CTRL + LEFT", "Previous Space", step_space(-1))

------------------------------------------------------------------------------
-- Show Desktop
------------------------------------------------------------------------------
-- Spread thumb and three fingers (or Super+F3) to move this Space's windows
-- aside; pinch or Super+F3 again brings them back where they were.
local DESKTOP = "special:everest-desktop"
local FROM = "everest-desktop-from-"

local function set_aside()
  local out = {}
  for _, window in ipairs(hl.get_windows()) do
    for _, tag in ipairs(window.tags or {}) do
      local clean = tag:gsub("%*$", "")
      -- A plain prefix test: "-" is a pattern operator in Lua.
      local id = clean:sub(1, #FROM) == FROM and clean:sub(#FROM + 1):match("^%d+$")
      if id then
        table.insert(out, { window = window, workspace = id, tag = clean })
        break
      end
    end
  end
  return out
end

local function desktop_shown()
  return #set_aside() > 0
end

local function show_desktop()
  local workspace = hl.get_active_workspace()
  if not workspace or workspace.special or workspace.id < 1 then
    return
  end
  for _, window in ipairs(hl.get_workspace_windows(tostring(workspace.id))) do
    hl.dispatch(hl.dsp.window.tag({ tag = "+" .. FROM .. workspace.id, window = window }))
    hl.dispatch(hl.dsp.window.move({ workspace = DESKTOP, follow = false, window = window }))
  end
end

local function restore_desktop()
  for _, entry in ipairs(set_aside()) do
    hl.dispatch(hl.dsp.window.move({ workspace = entry.workspace, follow = false, window = entry.window }))
    hl.dispatch(hl.dsp.window.tag({ tag = "-" .. entry.tag, window = entry.window }))
  end
end

local function toggle_desktop()
  if desktop_shown() then
    restore_desktop()
  else
    show_desktop()
  end
end
o.rebind("SUPER + F3", "Show Desktop", toggle_desktop)
-- Exposed for hyprctl eval checks, like everest_actions below.
_G.everest_spaces = { show_desktop = toggle_desktop, step = step_space, shown = desktop_shown }

------------------------------------------------------------------------------
-- Trackpad, as on a Mac
------------------------------------------------------------------------------
--   three or four fingers left / right   move between Spaces
--   three fingers up / down              Mission Control open / close (F3 too);
--                                        the app switcher if Hymission is absent
--   four-finger pinch in                 Launchpad (the Dock's app grid), or
--                                        bring windows back after Show Desktop
--   thumb and three fingers spread       Show Desktop
-- Tap to click, two-finger click/tap for right click and two-finger scrolling
-- are Hyprland/Omarchy defaults; Chromium's two-finger back/forward swipe is
-- enabled by Omarchy's chromium-flags.conf (TouchpadOverscrollHistoryNavigation).
if overview then
  overview.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
  overview.gesture({ fingers = 4, direction = "horizontal", action = "workspace" })
  overview.gesture({ fingers = 3, direction = "vertical", action = "toggle", args = "onlycurrentworkspace" })
  o.rebind("F3", "Mission Control", function() overview.toggle("onlycurrentworkspace") end)
else
  hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
  hl.gesture({ fingers = 4, direction = "horizontal", action = "workspace" })
  hl.gesture({ fingers = 3, direction = "up", action = function()
    hl.exec_cmd("omarchy-shell everest.app-switcher next")
  end })
end
hl.gesture({ fingers = 4, direction = "pinchin", action = function()
  if desktop_shown() then
    restore_desktop()
  else
    hl.exec_cmd("omarchy-shell omarchy.dock apps")
  end
end })
hl.gesture({ fingers = 4, direction = "pinchout", action = toggle_desktop })

-- macOS-style titlebar: traffic lights on the left (added by everest-early),
-- proportional centered title, grey lights on inactive windows.
-- Only options the loaded plugin knows are set: a plugin update that drops
-- one must not stop the rest of this file from loading.
if hl.plugin and hl.plugin.hyprbars then
  local style = {
    bar_height = 32,
    bar_text_font = "Adwaita Sans",
    bar_text_size = 12,
    bar_text_weight = "bold",
    bar_text_align = "center",
    bar_buttons_alignment = "left",
    bar_padding = 13,
    bar_button_padding = 8,
    button_rounding = -1,
    icon_on_hover = true,
    inactive_button_color = "rgba(8a8f9a55)",
  }
  local known = {}
  for option, value in pairs(style) do
    if hl.get_config("plugin.hyprbars." .. option) ~= nil then
      known[option] = value
    end
  end
  local ok, err = pcall(hl.config, { plugin = { hyprbars = known } })
  if not ok then
    hl.notification.create({ text = "Everest: titlebar style not applied: " .. tostring(err), timeout = 8000, icon = 0 })
  end
end

-- Window buttons drawn by the apps themselves (GTK headerbars, Chromium).
-- Omarchy 4.5 puts the compositor titlebar, with the traffic lights, on every
-- floating window, so the apps' own buttons would be a second set: hide them.
-- Omarchy 4.6 drops the compositor titlebar for apps that frame themselves
-- (o.self_framed_apps), so their own buttons are the only ones: show them on
-- the left in macOS order.
local button_layout = o.self_framed_apps and "close,minimize,maximize:" or "appmenu:"
hl.exec_cmd("gsettings set org.gnome.desktop.wm.preferences button-layout '" .. button_layout .. "'")

------------------------------------------------------------------------------
-- Command key (Super)
------------------------------------------------------------------------------

-- Explicit modifiers reach the focused surface past the physically held
-- Super; the release follows on a timer because send_shortcut can leave
-- synthetic key state stuck (same approach as Omarchy's clipboard bindings).
local function send(mods, key)
  hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "down" }))
  hl.timer(function()
    hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "up" }))
  end, { timeout = 50, type = "oneshot" })
end

local function is_terminal(window)
  for _, tag in ipairs(window and window.tags or {}) do
    if tag:gsub("%*$", "") == "terminal" then
      return true
    end
  end
  return false
end

-- Command+key reaches the application as Control+key. A terminal reads
-- Control+letter as a control character (^S stops output, ^Z suspends), so
-- there the chord runs its terminal action, or does nothing.
local function command(mods, key, in_terminal)
  return function()
    local window = hl.get_active_window()
    if not is_terminal(window) then
      send(mods, key)
    elseif in_terminal then
      in_terminal(window)
    end
  end
end

local function close(window)
  hl.dispatch(hl.dsp.window.close({ window = window }))
end

-- Command+Q quits the application: every window of the active one's class.
local function quit_application()
  local active = hl.get_active_window()
  if not active or (active.class or "") == "" then
    return
  end
  for _, window in ipairs(hl.get_windows()) do
    if window.class == active.class then
      close(window)
    end
  end
end

-- Command+` steps through the active application's windows on this Space.
local function cycle_application_windows(step)
  return function()
    local active = hl.get_active_window()
    if not active or not active.workspace then
      return
    end
    local windows = {}
    for _, window in ipairs(hl.get_workspace_windows(tostring(active.workspace.id))) do
      if window.class == active.class then
        table.insert(windows, window)
      end
    end
    if #windows < 2 then
      return
    end
    table.sort(windows, function(a, b)
      return (tonumber(a.stable_id, 16) or 0) < (tonumber(b.stable_id, 16) or 0)
    end)
    for index, window in ipairs(windows) do
      if window.address == active.address then
        local target = windows[(index - 1 + step) % #windows + 1]
        hl.dispatch(hl.dsp.focus({ window = target }))
        hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = target }))
        return
      end
    end
  end
end

-- Command+Tab: focus the next window and raise it.
local function switch_window(forward)
  return function()
    hl.dispatch(hl.dsp.window.cycle_next(forward and nil or { next = false }))
    hl.dispatch(hl.dsp.window.bring_to_top())
  end
end

local new_terminal = o.launch_terminal()

-- Exposed so the chords can be exercised without a physical keyboard:
--   hyprctl eval 'everest_actions.command("CTRL", "S")()'
-- Shared with everest-keys.lua.
_G.everest_keys = { send = send, is_terminal = is_terminal }

_G.everest_actions = {
  quit = quit_application,
  new_window = command("CTRL", "N", function() new_terminal() end),
  command = command,
  switch = switch_window,
  cycle = cycle_application_windows,
}

o.rebind("SUPER + Q", "Quit application", quit_application)
o.rebind("SUPER + W", "Close tab or window", command("CTRL", "W", close))
o.rebind("SUPER + N", "New window", command("CTRL", "N", function() new_terminal() end))
o.rebind("SUPER + T", "New tab", command("CTRL", "T"))
o.rebind("SUPER + S", "Save", command("CTRL", "S"))
o.rebind("SUPER + O", "Open", command("CTRL", "O"))
o.rebind("SUPER + P", "Print", command("CTRL", "P"))
o.rebind("SUPER + F", "Find", command("CTRL", "F"))
o.rebind("SUPER + Z", "Undo", command("CTRL", "Z"))
o.rebind("SUPER + SHIFT + Z", "Redo", command("CTRL SHIFT", "Z"))
o.rebind("SUPER + R", "Reload", command("CTRL", "R"))
o.rebind("SUPER + L", "Location bar", command("CTRL", "L"))
o.rebind("SUPER + comma", "Settings", command("CTRL", "comma"))
-- By physical key: the key left of 1 (` on US, ^ on German) and, as on a
-- German Mac, the < key next to the left Shift.
hl.unbind("SUPER + grave")
hl.unbind("SUPER + SHIFT + grave")
for _, code in ipairs({ "code:49", "code:94" }) do
  o.rebind("SUPER + " .. code, "Next window of the application", cycle_application_windows(1))
  o.rebind("SUPER + SHIFT + " .. code, "Previous window of the application", cycle_application_windows(-1))
end
-- Command+Tab: the application switcher overlay when its shell plugin is
-- installed, otherwise plain window cycling on this Space.
local switcher = io.open(os.getenv("HOME") .. "/.config/omarchy/plugins/everest.app-switcher/manifest.json", "r")
if switcher then
  switcher:close()
  require("hypr.everest-switcher")
else
  o.rebind("SUPER + TAB", "Switch window", switch_window(true))
  o.rebind("SUPER + SHIFT + TAB", "Switch window backwards", switch_window(false))
end

-- Command+Space: Spotlight when its shell plugin is installed. The Omarchy
-- menu moves to Super+Alt+Space (and stays on the bar's logo).
if exists(home .. "/.config/omarchy/plugins/everest.spotlight/manifest.json") then
  o.rebind("SUPER + SPACE", "Spotlight", hl.dsp.global("everest.spotlight:toggle"))
  o.rebind("SUPER + ALT + SPACE", "Omarchy menu", { menu = "root" })
end

-- Full screen and zoom, as on a Mac.
o.rebind("SUPER + CTRL + F", "Toggle full screen", hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }))
o.rebind("SUPER + ALT + F", "Toggle zoom (maximize)", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))

-- Omarchy actions displaced from those chords.
o.bind("SUPER + ALT + W", "Close window", hl.dsp.window.close())
o.bind("SUPER + ALT + T", "Toggle window floating/tiling", hl.dsp.window.float({ action = "toggle" }))
o.bind("SUPER + ALT + O", "Pop window out (float & pin)", "omarchy-hyprland-window-pop")
o.bind("SUPER + CTRL + ALT + S", "Toggle scratchpad", hl.dsp.workspace.toggle_special("scratchpad"))
o.bind("SUPER + ALT + code:49", "Toggle Quake console", hl.dsp.workspace.toggle_special("qconsole"))
o.bind("SUPER + ALT + comma", "Dismiss, invoke, or focus last notification", { ipc = "notifications.act" })

------------------------------------------------------------------------------
-- Zoom (green light, titlebar double-click, Super+Alt+F)
------------------------------------------------------------------------------
-- Hyprland's maximized mode fills the whole reserved area and covers the Dock.
-- Zoom here is a frame change instead: the window fills the space between the
-- top bar and the Dock, and the frame it came from rides on a tag
-- (everest-unzoom-X_Y_W_H) so a second zoom puts it back. Moving or resizing a
-- zoomed window makes the next zoom start over from the new frame, as on a Mac.
local UNZOOM = "everest-unzoom-"
-- Height of the visible Dock above the bottom edge in logical pixels: its
-- 36 px icons in 6 px insets plus the 3 px gap, measured on this panel.
local DOCK_BAND = 54

local function dock_autohides()
  local file = io.open(home .. "/.config/omarchy/shell.json", "r")
  if not file then
    return false
  end
  local text = file:read("*a")
  file:close()
  local dock = text:match('"dock"%s*:%s*(%b{})')
  if not dock then
    return false
  end
  -- Omarchy 4.5: "autohide": true. 4.6: "visibility": "hidden", or
  -- "first-app", which hides the Dock once a window is open.
  return dock:find('"autohide"%s*:%s*true') ~= nil
    or dock:find('"visibility"%s*:%s*"hidden"') ~= nil
    or dock:find('"visibility"%s*:%s*"first%-app"') ~= nil
end
local dock_hidden = dock_autohides()

local function normalize(address)
  return (tostring(address or ""):gsub("^address:", ""):gsub("^0x", ""):lower())
end

local function window_by_address(address)
  local wanted = normalize(address)
  for _, window in ipairs(hl.get_windows()) do
    if normalize(window.address) == wanted then
      return window
    end
  end
  return nil
end

local function unzoom_tag(window)
  for _, tag in ipairs(window.tags or {}) do
    local clean = tag:gsub("%*$", "")
    if clean:sub(1, #UNZOOM) == UNZOOM then
      return clean
    end
  end
  return nil
end

local function zoom_frame(window)
  local monitor = window.monitor
  local scale = monitor.scale > 0 and monitor.scale or 1
  local width, height = monitor.width / scale, monitor.height / scale
  local r = monitor.reserved
  local border = hl.get_config("general.border_size") or 1
  -- Omarchy 4.5 tags windows on floating workspaces; 4.6 tags every window
  -- that gets a titlebar.
  local floating_space = false
  for _, tag in ipairs(window.tags or {}) do
    local clean = tag:gsub("%*$", "")
    if clean == "omarchy-floating-workspace" or clean == "omarchy-titlebar" then
      floating_space = true
    end
  end
  local titlebar = floating_space and (hl.get_config("plugin.hyprbars.bar_height") or 0) or 0
  local bottom = r.bottom + (floating_space and not dock_hidden and DOCK_BAND or 0)
  local x = monitor.x + r.left + border
  local y = monitor.y + r.top + titlebar + border
  -- Round: a 1.6 scale is stored as 1.6000000238, so 2560 / scale is 1599.99998.
  local function round(value)
    return math.floor(value + 0.5)
  end
  return round(x), round(y),
    round(width - r.left - r.right - 2 * border),
    round(height - bottom - r.top - titlebar - 2 * border)
end

local function set_frame(window, x, y, w, h)
  hl.dispatch(hl.dsp.window.resize({ x = w, y = h, window = window }))
  hl.dispatch(hl.dsp.window.move({ x = x, y = y, window = window }))
end

local function zoom(window)
  if not window then
    return
  end
  -- Tiled windows and anything already in a fullscreen state keep Hyprland's
  -- own maximize.
  if not window.floating or (window.fullscreen or 0) ~= 0 then
    hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle", window = window }))
    return
  end
  local zx, zy, zw, zh = zoom_frame(window)
  local tag = unzoom_tag(window)
  local zoomed = math.abs(window.at.x - zx) <= 2 and math.abs(window.at.y - zy) <= 2
    and math.abs(window.size.x - zw) <= 2 and math.abs(window.size.y - zh) <= 2
  if tag then
    hl.dispatch(hl.dsp.window.tag({ tag = "-" .. tag, window = window }))
  end
  if tag and zoomed then
    local x, y, w, h = tag:sub(#UNZOOM + 1):match("^(%-?%d+)_(%-?%d+)_(%d+)_(%d+)$")
    if x then
      set_frame(window, tonumber(x), tonumber(y), tonumber(w), tonumber(h))
    end
    return
  end
  local from = string.format("%s%d_%d_%d_%d", UNZOOM, window.at.x, window.at.y, window.size.x, window.size.y)
  hl.dispatch(hl.dsp.window.tag({ tag = "+" .. from, window = window }))
  set_frame(window, zx, zy, zw, zh)
end

-- The titlebar buttons and double-click run shell commands; they reach the
-- zoom through this global (see everest-early.lua).
function _G.everest_zoom(address)
  zoom(address and window_by_address(address) or hl.get_active_window())
end
o.rebind("SUPER + ALT + F", "Zoom", function() zoom(hl.get_active_window()) end)
if hl.plugin and hl.plugin.hyprbars then
  hl.config({ plugin = { hyprbars = { on_double_click = "hyprctl eval 'everest_zoom(\"%WINDOW%\")'" } } })
end

------------------------------------------------------------------------------
-- Hide (Super+H) and Hide Others (Super+Alt+H)
------------------------------------------------------------------------------
-- Hidden windows go where minimized ones do, with the tag the Dock reads to
-- bring them back, plus everest-hidden so Command+Tab restores every hidden
-- window of an app at once.
local HIDDEN = "everest-hidden"

local function hide(window)
  local workspace = window.workspace
  if not workspace or workspace.special or workspace.id < 1 then
    return
  end
  for _, tag in ipairs(window.tags or {}) do
    local clean = tag:gsub("%*$", "")
    if clean:sub(1, #"omarchy-minimized-from-") == "omarchy-minimized-from-" then
      hl.dispatch(hl.dsp.window.tag({ tag = "-" .. clean, window = window }))
    end
  end
  hl.dispatch(hl.dsp.window.tag({ tag = "+omarchy-minimized-from-" .. workspace.id, window = window }))
  hl.dispatch(hl.dsp.window.tag({ tag = "+" .. HIDDEN, window = window }))
  hl.dispatch(hl.dsp.window.move({ workspace = "special:minimized", follow = false, window = window }))
end

local function hide_application()
  local active = hl.get_active_window()
  if not active or (active.class or "") == "" then
    return
  end
  local workspace = active.workspace
  for _, window in ipairs(hl.get_windows()) do
    if window.class == active.class then
      hide(window)
    end
  end
  -- Focus would otherwise stay on a hidden window.
  if workspace and not workspace.special then
    hl.dispatch(hl.dsp.focus({ workspace = tostring(workspace.id) }))
  end
end

-- Hide Others keeps to this Space: the Dock brings a minimized window back to
-- the Space in front of you, which would pile other Spaces' windows here.
local function hide_others()
  local active = hl.get_active_window()
  local workspace = hl.get_active_workspace()
  if not workspace or workspace.special then
    return
  end
  for _, window in ipairs(hl.get_workspace_windows(tostring(workspace.id))) do
    if not active or window.class ~= active.class then
      hide(window)
    end
  end
end

o.rebind("SUPER + H", "Hide application", hide_application)
o.rebind("SUPER + ALT + H", "Hide other applications", hide_others)

------------------------------------------------------------------------------
-- Screenshots, as on a Mac
------------------------------------------------------------------------------
-- Super+Shift+3 the whole screen, Super+Shift+4 a region or a clicked window,
-- Super+Shift+5 the capture menu (recording, text, QR). Add Ctrl to copy only.
-- Omarchy's "move window to workspace N" moves from Super+Shift+N to
-- Ctrl+Shift+N for every N.
for slot = 1, 10 do
  local key = "code:" .. tostring(slot + 9)
  hl.unbind("SUPER + SHIFT + " .. key)
  o.bind("CTRL + SHIFT + " .. key, "Move window to Space " .. slot, o.workspaces.move_window(slot))
end
o.bind("SUPER + SHIFT + code:12", "Screenshot of the screen", "omarchy-capture-screenshot fullscreen")
o.bind("SUPER + SHIFT + code:13", "Screenshot of a region or window", "omarchy-capture-screenshot smart")
o.bind("SUPER + SHIFT + code:14", "Capture menu", { menu = "capture" })
o.bind("SUPER + CTRL + SHIFT + code:12", "Copy the screen", "omarchy-capture-screenshot fullscreen copy")
o.bind("SUPER + CTRL + SHIFT + code:13", "Copy a region or window", "omarchy-capture-screenshot smart copy")

_G.everest_actions.zoom = zoom
_G.everest_actions.hide = hide_application
_G.everest_actions.hide_others = hide_others

------------------------------------------------------------------------------
-- Motion and materials (from the Everest branch's macos-motion.lua and
-- macos-shell.lua; works on Hyprland 0.56)
------------------------------------------------------------------------------
-- Windows land in about 170 ms and leave in about 110 ms with a strong
-- ease-out and a slight scale; Spaces settle in about 260 ms after a swipe.
-- animations.enabled stays with Omarchy's reduced-motion toggle.
hl.curve("everest-arrive", { type = "bezier", points = { { 0.23, 1 }, { 0.32, 1 } } })
hl.curve("everest-settle", { type = "bezier", points = { { 0.22, 1 }, { 0.36, 1 } } })
hl.animation({ leaf = "windows", enabled = true, speed = 1.7, bezier = "everest-arrive" })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 1.7, bezier = "everest-arrive", style = "popin 95%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.1, bezier = "everest-arrive", style = "popin 97%" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 1.8, bezier = "everest-settle" })
hl.animation({ leaf = "fadeIn", enabled = true, speed = 1.4, bezier = "everest-arrive" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 1.0, bezier = "everest-arrive" })
hl.animation({ leaf = "fadeSwitch", enabled = false })
hl.animation({ leaf = "fadeDim", enabled = true, speed = 1.0, bezier = "everest-arrive" })
hl.animation({ leaf = "border", enabled = true, speed = 1.0, bezier = "everest-arrive" })
hl.animation({ leaf = "layersIn", enabled = true, speed = 1.4, bezier = "everest-arrive", style = "fade" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 1.0, bezier = "everest-arrive", style = "fade" })
hl.animation({ leaf = "fadeLayersIn", enabled = true, speed = 1.4, bezier = "everest-arrive" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 1.0, bezier = "everest-arrive" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 2.1, bezier = "everest-settle", style = "slide" })
hl.animation({ leaf = "workspacesIn", enabled = true, speed = 2.1, bezier = "everest-settle", style = "slide" })
hl.animation({ leaf = "workspacesOut", enabled = true, speed = 2.1, bezier = "everest-settle", style = "slide" })

-- Frosted glass behind the shell's see-through surfaces. ignore_alpha keeps
-- the blur to the visible card, not the whole layer. The bar's layer covers
-- the screen because its popups (clock, audio, app menu...) are drawn on it;
-- the bar strip itself is clear in the Everest theme, so only popups blur.
hl.layer_rule({ name = "everest-quiet-bar", match = { namespace = "^omarchy-bar$" }, blur = true, blur_popups = true, ignore_alpha = 0.2 })
for name, namespace in pairs({
  osd = "^omarchy-osd$",
  notifications = "^omarchy-notifications$",
  menu = "^omarchy-menu$",
  panels = "^omarchy-keyboard-card-.+$",
  apps = "^omarchy-dock-apps$",
  spotlight = "^everest-spotlight$",
}) do
  hl.layer_rule({ name = "everest-" .. name .. "-material", match = { namespace = namespace }, blur = true, ignore_alpha = 0.2 })
end

------------------------------------------------------------------------------
-- Remembered window frames
------------------------------------------------------------------------------
-- An app's first window opens where and as large as its last one was, as on a
-- Mac; a second window of the same app falls back to Omarchy's cascade. Only
-- windows Omarchy's floating open rule placed are remembered (it already
-- leaves out modal dialogs and apps that float on their own), and a frame is
-- only reused while it still fits on a connected monitor.
-- Frames live in ~/.local/state/everest-daily/frames.tsv:
--   class <tab> x <tab> y <tab> width <tab> height   (monitor-relative x, y)
local FRAMES = home .. "/.local/state/everest-daily/frames.tsv"
local FRAME_RULE = "everest-frame-"
local frames = {}

local function load_frames()
  local file = io.open(FRAMES, "r")
  if not file then
    return
  end
  for line in file:lines() do
    local class, x, y, w, h = line:match("^([^\t]+)\t(%-?%d+)\t(%-?%d+)\t(%d+)\t(%d+)$")
    if class then
      frames[class] = { x = tonumber(x), y = tonumber(y), w = tonumber(w), h = tonumber(h) }
    end
  end
  file:close()
end

local function save_frames()
  os.execute("mkdir -p " .. o.shell_quote(home .. "/.local/state/everest-daily"))
  local file = io.open(FRAMES .. ".tmp", "w")
  if not file then
    return
  end
  local classes = {}
  for class in pairs(frames) do
    table.insert(classes, class)
  end
  table.sort(classes)
  for _, class in ipairs(classes) do
    local f = frames[class]
    file:write(string.format("%s\t%d\t%d\t%d\t%d\n", class, f.x, f.y, f.w, f.h))
  end
  file:close()
  os.rename(FRAMES .. ".tmp", FRAMES)
end

local function has_tag(window, wanted)
  for _, tag in ipairs(window.tags or {}) do
    if tag:gsub("%*$", "") == wanted then
      return true
    end
  end
  return false
end

-- A frame is worth remembering for a normal floating app window on a real
-- Space that Omarchy's open rule placed.
local function rememberable(window)
  return window and (window.class or "") ~= "" and window.floating and (window.fullscreen or 0) == 0
    and window.workspace and not window.workspace.special and window.workspace.id >= 1
    and has_tag(window, "omarchy-mode-opened")
end

local function fits(frame)
  for _, monitor in ipairs(hl.get_monitors()) do
    local scale = monitor.scale > 0 and monitor.scale or 1
    if frame.x >= 0 and frame.y >= 0 and frame.x + frame.w <= monitor.width / scale + 1
        and frame.y + frame.h <= monitor.height / scale + 1 then
      return true
    end
  end
  return false
end

local function regex_escape(text)
  return (text:gsub("([%^%$%(%)%.%[%]%*%+%-%?%{%}|\\])", "\\%1"))
end

local rule_names = {}
local function set_frame_rule(class, enabled)
  local frame = frames[class]
  local name = FRAME_RULE .. (rule_names[class] or tostring(#rule_names + 1))
  if not rule_names[class] then
    local count = 0
    for _ in pairs(rule_names) do
      count = count + 1
    end
    rule_names[class] = tostring(count + 1)
    name = FRAME_RULE .. rule_names[class]
  end
  if enabled and frame and fits(frame) then
    hl.window_rule({
      name = name,
      enabled = true,
      match = { class = "^" .. regex_escape(class) .. "$", modal = false },
      size = string.format("%d %d", frame.w, frame.h),
      move = string.format("%d %d", frame.x, frame.y),
    })
  else
    hl.window_rule({ name = name, enabled = false })
  end
end

local function open_count(class, except)
  local count = 0
  for _, window in ipairs(hl.get_windows()) do
    if window.class == class and window.address ~= except then
      count = count + 1
    end
  end
  return count
end

local function remember(window)
  if not rememberable(window) then
    return false
  end
  local monitor = window.monitor
  frames[window.class] = {
    x = math.floor(window.at.x - monitor.x + 0.5),
    y = math.floor(window.at.y - monitor.y + 0.5),
    w = math.floor(window.size.x + 0.5),
    h = math.floor(window.size.y + 0.5),
  }
  return true
end

load_frames()
-- Rules for apps with no window open now; apps already open get theirs when
-- their last window closes.
for class in pairs(frames) do
  set_frame_rule(class, open_count(class) == 0)
end

hl.on("window.open", function(window)
  if window and frames[window.class] then
    -- The first window used the frame; later ones cascade.
    set_frame_rule(window.class, false)
  end
end)

hl.on("window.close", function(window)
  if remember(window) then
    save_frames()
  end
  if window and frames[window.class] and open_count(window.class, window.address) == 0 then
    set_frame_rule(window.class, true)
  end
end)

-- Keep frames current through a crash or power loss: remember the window
-- focus is leaving, and everything at logout.
local last_active = nil
hl.on("window.active", function(window)
  if last_active and (not window or last_active ~= window.address) then
    for _, candidate in ipairs(hl.get_windows()) do
      if candidate.address == last_active and remember(candidate) then
        save_frames()
      end
    end
  end
  last_active = window and window.address or nil
end)

hl.on("hyprland.shutdown", function()
  for _, window in ipairs(hl.get_windows()) do
    remember(window)
  end
  save_frames()
end)

_G.everest_frames = { table = frames, path = FRAMES }

-- The rest of the Command key, Mac text editing, and where the displaced
-- Omarchy shortcuts went.
require("hypr.everest-keys")
