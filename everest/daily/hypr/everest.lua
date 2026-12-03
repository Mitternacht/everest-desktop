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
      popups = false,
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
if hl.plugin and hl.plugin.hyprbars then
  hl.config({
    plugin = {
      hyprbars = {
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
      },
    },
  })
end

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
_G.everest_actions = {
  quit = quit_application,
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
o.rebind("SUPER + grave", "Next window of the application", cycle_application_windows(1))
o.rebind("SUPER + SHIFT + grave", "Previous window of the application", cycle_application_windows(-1))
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

-- Full screen and zoom, as on a Mac.
o.rebind("SUPER + CTRL + F", "Toggle full screen", hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }))
o.rebind("SUPER + ALT + F", "Toggle zoom (maximize)", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))

-- Omarchy actions displaced from those chords.
o.bind("SUPER + ALT + W", "Close window", hl.dsp.window.close())
o.bind("SUPER + ALT + T", "Toggle window floating/tiling", hl.dsp.window.float({ action = "toggle" }))
o.bind("SUPER + ALT + O", "Pop window out (float & pin)", "omarchy-hyprland-window-pop")
o.bind("SUPER + CTRL + ALT + S", "Toggle scratchpad", hl.dsp.workspace.toggle_special("scratchpad"))
o.bind("SUPER + ALT + grave", "Toggle Quake console", hl.dsp.workspace.toggle_special("qconsole"))
o.bind("SUPER + ALT + comma", "Dismiss, invoke, or focus last notification", { ipc = "notifications.act" })
