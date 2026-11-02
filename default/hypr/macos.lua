-- Experimental macOS desktop profile, for a separate test session.
-- Before require("default.hypr.omarchy"), set:
--   omarchy_macos_desktop = true
--   omarchy_default_gestures = false
-- After personal overrides and default.hypr.toggles, load this module with:
--   require("default.hypr.macos-plugins")
--   require("default.hypr.macos")
-- Save o.workspace_mode({ default = "floating" }) in the usual workspace-layouts
-- state directory as well, so the dock and minimize helpers share the choice.

local M = { enabled = _G.omarchy_macos_desktop == true, overview_available = false }
if not M.enabled then
  return M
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
      active_border = "rgba(ffffff38)",
      inactive_border = "rgba(00000030)",
    },
  },
  decoration = {
    rounding = 12,
    rounding_power = 2,
    shadow = {
      enabled = true,
      range = 28,
      render_power = 3,
      color = "rgba(00000055)",
      color_inactive = "rgba(00000030)",
      offset = { 0, 6 },
    },
    blur = {
      enabled = true,
      size = 6,
      passes = 2,
      noise = 0.015,
      contrast = 1,
      brightness = 1,
      vibrancy = 0.18,
    },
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

hl.curve("macos-settle", { type = "bezier", points = { { 0.22, 1 }, { 0.36, 1 } } })
hl.animation({ leaf = "workspaces", enabled = true, speed = 4, bezier = "macos-settle", style = "slide" })
hl.animation({ leaf = "windows", enabled = true, speed = 3.5, bezier = "macos-settle" })

hl.layer_rule({ name = "macos-dock-material", match = { namespace = "^omarchy-dock$" }, blur = true, ignore_alpha = 0.2 })

-- Reuse the fork's first-frame placement, dialog exclusions, cascade, window
-- tags, titlebars and restoration when a workspace returns to a tiled mode.
local workspace_modes = require("default.hypr.workspace-modes")
o.workspace_mode({ default = "floating" })
workspace_modes.apply()

o.rebind("SUPER + CTRL + F", "Toggle full screen", hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }))
o.rebind("SUPER + ALT + F", "Toggle maximize", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))

-- Package/runtime guards belong in the session's loader, before dlopen. This
-- module only uses a matching, already-loaded plugin; it never loads a DSO.
local hymission
for _, plugin in ipairs(hl.get_loaded_plugins()) do
  if plugin.name == "hymission" and plugin.version == "0.11.0" and hl.version() == "0.56.2" then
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
        backdrop_color = "rgba(10142038)",
        backdrop_blur = 1,
      },
    },
  })
  hymission.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
  hymission.gesture({ fingers = 3, direction = "vertical", action = "toggle", args = "onlycurrentworkspace" })
  o.rebind("F3", "Mission Control", function() hymission.toggle("onlycurrentworkspace") end)
else
  M.overview_reason = "Mission Control needs the matching experimental Hymission package and macos-plugins loader in this test session."
  hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
  o.rebind("F3", "Mission Control unavailable", function()
    hl.notification.create({ text = M.overview_reason, timeout = 5000, icon = 0 })
  end)
end

return M
