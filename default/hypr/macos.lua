-- Experimental macOS desktop profile, for a separate test session.
-- Before require("default.hypr.omarchy"), set:
--   omarchy_macos_desktop = true
--   omarchy_default_gestures = false
-- After personal overrides and default.hypr.toggles, load this module with:
--   require("default.hypr.macos-plugins")
--   require("default.hypr.macos")
-- The floating default lives in the usual workspace-layouts state directory,
-- seeded below on first use, so the Dock and minimize helpers read the same
-- choice the compositor applies.

local M = { enabled = _G.omarchy_macos_desktop == true, overview_available = false }
if not M.enabled then
  return M
end
local paths = require("default.hypr.paths")
local effects_enabled = hl.get_config("animations.enabled") ~= false

-- Inter (the inter-font package) where it is installed, else Adwaita Sans, the
-- Inter-derived UI face Omarchy already installs.
hl.env("OMARCHY_UI_FONT", "Inter Variable, Adwaita Sans")
hl.env("OMARCHY_MENU_FONT", "Inter Variable, Adwaita Sans")
-- Shell parts of default.hypr.macos-windows: the Dock publishes where its
-- icons rest, the window menu and the switcher's App Exposé turn on.
hl.env("EVEREST_WINDOW_MANAGEMENT", "1")
if (os.getenv("OMARCHY_MACOS_PREFIX") or "") ~= "" then
  -- The compositor's launcher has already resolved its private native stack.
  -- Ordinary applications keep the system library search path.
  hl.env("LD_LIBRARY_PATH", "")
end

hl.config({
  input = {
    follow_mouse = 0,
    focus_on_close = 2,
    float_switch_override_focus = 0,
    touchpad = {
      natural_scroll = true,
      clickfinger_behavior = true,
      drag_3fg = 0,
    },
  },
  cursor = {
    no_warps = true,
    warp_on_change_workspace = 0,
  },
  general = {
    border_size = 1,
    resize_on_border = true,
    extend_border_grab_area = 6,
    gaps_workspaces = 0,
    col = {
      -- Hairline edges: the shadow separates windows, the border only defines them.
      active_border = "rgba(ffffff1c)",
      inactive_border = "rgba(ffffff0a)",
    },
  },
  decoration = {
    rounding = 16,
    rounding_power = 2.4,
    shadow = {
      enabled = effects_enabled,
      -- Soft and wide, as under the panels' glass: at half black it stood round
      -- a see-through window as a dark frame.
      range = 44,
      render_power = 3,
      color = "rgba(0000005c)",
      color_inactive = "rgba(00000038)",
      offset = { 0, 10 },
    },
    blur = {
      enabled = effects_enabled,
      size = 6,
      passes = 2,
      noise = 0.015,
      contrast = 1,
      brightness = 1,
      vibrancy = 0.18,
      new_optimizations = true,
      popups = false,
    },
  },
  render = {
    -- Lets the Intel iGPU keep 240Hz frame pacing when a frame runs long, and
    -- hands fullscreen video and games straight to the display.
    new_render_scheduling = true,
    direct_scanout = 2,
  },
  gestures = {
    workspace_swipe_distance = 300,
    workspace_swipe_invert = true,
    workspace_swipe_cancel_ratio = 0.5,
    workspace_swipe_min_speed_to_force = 30,
    workspace_swipe_direction_lock = false,
    workspace_swipe_forever = false,
    workspace_swipe_create_new = true,
  },
  misc = {
    focus_on_activate = true,
    exit_window_retains_fullscreen = false,
  },
})

-- Corners and gaps chosen under Appearance override the profile's look the way
-- they override a theme's, and so do the keyboard and trackpad choices made in
-- System Settings. Their toggles loaded before this module, so apply them again
-- on top, in the order toggles.lua loads them. A session that loads personal
-- overrides after this module calls it once more.
function M.apply_settings()
  local toggles_dir = paths.state_home .. "/omarchy/toggles/hypr"
  for _, toggle in ipairs({ "corners-rounded", "corners-sharp", "no-animations", "window-no-gaps", "input-settings" }) do
    local file = io.open(toggles_dir .. "/" .. toggle .. ".lua", "r")
    if file then
      file:close()
      dofile(toggles_dir .. "/" .. toggle .. ".lua")
    end
  end
end
M.apply_settings()
effects_enabled = hl.get_config("animations.enabled") ~= false

require("default.hypr.macos-motion")

hl.layer_rule({ name = "macos-dock-material", match = { namespace = "^omarchy-dock$" }, blur = true, ignore_alpha = 0.2 })

-- Reuse the fork's first-frame placement, dialog exclusions, cascade, window
-- tags, titlebars and restoration when a workspace returns to a tiled mode.
-- A default chosen under Appearance > Workspace Layout has already loaded with
-- the toggles and wins; only a session without one is seeded with floating.
local workspace_modes = require("default.hypr.workspace-modes")
local layouts_dir = paths.state_home .. "/omarchy/workspace-layouts"
local saved_default = io.open(layouts_dir .. "/default.lua", "r")
if saved_default then
  saved_default:close()
else
  os.execute("mkdir -p " .. o.shell_quote(layouts_dir))
  local seed = io.open(layouts_dir .. "/default.lua", "w")
  if seed then
    seed:write('o.workspace_mode({ default = "floating" })\n')
    seed:close()
  end
  o.workspace_mode({ default = "floating" })
end
workspace_modes.apply()

o.rebind("SUPER + CTRL + F", "Toggle full screen", hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }))
o.rebind("SUPER + ALT + F", "Toggle maximize", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))
require("default.hypr.macos-keys")
require("default.hypr.macos-windows").setup()
-- Window, Space, Dock and panel actions for scripts and agents, under stable
-- names (docs/everest-actions.md).
require("default.hypr.everest-actions")

-- Package/runtime guards belong in the session's loader, before dlopen. This
-- module only uses a matching, already-loaded plugin; it never loads a DSO.
local hymission
local required_overview = hl.version() == "0.56.2" and "0.11.0" or hl.version() == "0.57.2" and "0.13.0"
for _, plugin in ipairs(hl.get_loaded_plugins()) do
  if plugin.name == "hymission" and plugin.version == required_overview then
    hymission = hl.plugin and hl.plugin.hymission
    break
  end
end

if package.loaded["default.hypr.macos-plugins"] == true and hymission and hymission.gesture then
  M.overview_available = true
  hl.config({
    plugin = {
      hymission = {
        layout_engine = "natural",
        only_active_workspace = 1,
        only_active_monitor = 0,
        show_special = 0,
        workspace_strip_anchor = "top",
        workspace_strip_force_show = 1,
        workspace_strip_thickness = 130,
        workspace_strip_gap = 20,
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
        -- Hymission blurs its backdrop whatever decoration.blur.enabled says.
        backdrop_blur = effects_enabled and 1 or 0,
      },
    },
  })
  hymission.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
  hymission.gesture({ fingers = 3, direction = "vertical", action = "toggle", args = "onlycurrentworkspace" })
  o.rebind("F3", "Mission Control", function() hymission.toggle("onlycurrentworkspace") end)
  -- App Exposé (default.hypr.macos-windows), a variant of Mission Control:
  -- every window of the focused application, on all of its Spaces. The same
  -- chord or swipe, or Escape, leaves it. A Hymission without the app filter
  -- refuses the swipe's arguments; the rest of the profile still loads.
  o.bind("ALT + F3", "Show all windows of the application", function() hymission.toggle("forceall,activeapp") end)
  pcall(hymission.gesture, { fingers = 4, direction = "down", action = "toggle", args = "forceall,activeapp" })
else
  M.overview_reason = "Mission Control needs the matching experimental Hymission package and macos-plugins loader in this test session."
  hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
  o.rebind("F3", "Mission Control unavailable", function()
    hl.notification.create({ text = M.overview_reason, timeout = 5000, icon = 0 })
  end)
end

-- The keyboard's way round windows and Spaces, Mission Control included.
require("default.hypr.macos-window-control").setup()

-- Command+Shift+3, 4 and 5 (shell/plugins/screenshot).
require("default.hypr.macos-screenshots").setup()

return M
