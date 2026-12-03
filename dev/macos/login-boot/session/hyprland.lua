-- The Everest session's compositor configuration. It is root-owned and used
-- only by this session; the stock Omarchy session keeps reading
-- ~/.config/hypr/hyprland.lua, which this one never touches.
--
-- The private libraries belong to the compositor process alone. Clear them
-- first, so no client or activation environment inherits them, even when a
-- later module fails to load.
hl.env("LD_LIBRARY_PATH", "")
omarchy_macos_desktop = true
omarchy_default_gestures = false
dofile(os.getenv("OMARCHY_PATH") .. "/default/hypr/bootstrap.lua")

-- What the systemd and D-Bus activation environments need so launched apps see
-- this session. uwsm records each one and restores the old values at logout,
-- so nothing of Everest's carries into a later Omarchy session.
local session_variables = table.concat({
  "OMARCHY_PATH", "OMARCHY_MACOS_PREFIX", "PATH", "XDG_DATA_DIRS", "XKB_CONFIG_EXTRA_PATH",
  "XDG_CURRENT_DESKTOP", "XDG_SESSION_DESKTOP", "XDG_SESSION_TYPE",
  "GDK_BACKEND", "GDK_SCALE", "QT_QPA_PLATFORM", "QT_QPA_PLATFORMTHEME",
  "MOZ_ENABLE_WAYLAND", "ELECTRON_OZONE_PLATFORM_HINT", "OZONE_PLATFORM",
  "XCOMPOSEFILE", "XCURSOR_PATH", "XCURSOR_THEME", "XCURSOR_SIZE",
  "LIBVA_DRIVER_NAME", "NVD_BACKEND", "__GLX_VENDOR_LIBRARY_NAME",
  "OMARCHY_UI_FONT", "OMARCHY_MENU_FONT", "OMARCHY_MATERIAL_GEOMETRY_API", "OMARCHY_HYMISSION_BUILD",
  "OMARCHY_STARTUP_CURSOR_SESSION", "OMARCHY_STARTUP_CURSOR_THEME",
}, " ")
local personal_failures = {}

-- Replaces Omarchy's autostart: no provisioning, migrations or update checks
-- run from the private source tree against the daily user's files.
package.preload["default.hypr.autostart"] = function()
  require("default.hypr.startup-cursor")
  hl.on("hyprland.start", function()
    if omarchy_startup_cursor_pending then
      hl.env("XCURSOR_PATH", omarchy_startup_cursor.path)
      hl.env("XCURSOR_THEME", omarchy_startup_cursor.xcursor)
    end
    hl.exec_cmd("uwsm finalize " .. session_variables)
    hl.exec_cmd("omarchy-launch-shell")
    hl.exec_cmd("omarchy-powerprofiles-init")
    hl.exec_cmd(o.launch("omarchy-hyprland-monitor-watch"))
    if #personal_failures > 0 then
      hl.exec_cmd("sleep 3 && omarchy-notification-send 'Everest skipped part of your Hyprland setup' '" .. table.concat(personal_failures, ", ") .. "'")
    end
  end)
end

require("default.hypr.omarchy")

-- The daily user's own monitor, keyboard and binding files. They are written
-- for the installed Omarchy, so one that this older or newer tree cannot run
-- is reported and skipped instead of taking the desktop down with it.
for _, name in ipairs({ "hypr.monitors", "hypr.input", "hypr.bindings", "hypr.looknfeel", "hypr.autostart" }) do
  local loaded, problem = pcall(require, name)
  if not loaded then
    print("everest session: " .. name .. ": " .. tostring(problem))
    personal_failures[#personal_failures + 1] = name:gsub("%.", "/") .. ".lua"
  end
end

require("default.hypr.toggles")
require("default.hypr.macos-plugins")
require("default.hypr.macos")
require("default.hypr.macos-shell")
if @@MATERIALS@@ then
  require("default.hypr.macos-materials")
end

-- The shared defaults prepend source/bin. Keep the private native wrappers
-- ahead of it for dispatcher-launched applications.
hl.env("PATH", "@@SESSION@@/bin:" .. os.getenv("OMARCHY_PATH") .. "/bin:" .. (os.getenv("PATH") or "/usr/local/bin:/usr/bin"))
