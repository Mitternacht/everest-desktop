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

-- The source `everest apply` chose, or the installed one (see environment). It
-- is read again at every reload, so applying needs no logout.
local home = os.getenv("HOME")
local source = "@@PREFIX@@/source/omarchy"
-- `everest apply` asks for a check of another one with EVEREST_APPLIED.
local applied = io.open(os.getenv("EVEREST_APPLIED") or home .. "/.local/share/everest/applied")
if applied then
  local path = applied:read("l") or ""
  applied:close()
  local shell = io.open(path .. "/shell/shell.qml")
  if shell then
    shell:close()
    source = path
  end
end
everest_getenv = everest_getenv or os.getenv
os.getenv = function(name)
  if name == "OMARCHY_PATH" then
    return source
  end
  return everest_getenv(name)
end
dofile(source .. "/default/hypr/bootstrap.lua")

-- What the systemd and D-Bus activation environments need so launched apps see
-- this session. uwsm records each one and restores the old values at logout,
-- so nothing of Everest's carries into a later Omarchy session.
local session_variables = table.concat({
  "OMARCHY_PATH", "OMARCHY_MACOS_PREFIX", "PATH", "XDG_DATA_DIRS", "XKB_CONFIG_EXTRA_PATH",
  "XDG_CURRENT_DESKTOP", "XDG_SESSION_DESKTOP", "XDG_SESSION_TYPE",
  "GDK_BACKEND", "GDK_SCALE", "GSK_RENDERER", "QT_QPA_PLATFORM", "QT_QPA_PLATFORMTHEME",
  "MOZ_ENABLE_WAYLAND", "ELECTRON_OZONE_PLATFORM_HINT", "OZONE_PLATFORM",
  "XCOMPOSEFILE", "XCURSOR_PATH", "XCURSOR_THEME", "XCURSOR_SIZE",
  "LIBVA_DRIVER_NAME", "NVD_BACKEND", "__GLX_VENDOR_LIBRARY_NAME",
  "OMARCHY_UI_FONT", "OMARCHY_MENU_FONT", "OMARCHY_MATERIAL_GEOMETRY_API", "OMARCHY_HYMISSION_BUILD",
  "OMARCHY_STARTUP_CURSOR_SESSION", "OMARCHY_STARTUP_CURSOR_THEME",
}, " ")
local personal_failures = {}

-- Replaces Omarchy's autostart: no provisioning or migrations run from the
-- private source tree against the daily user's files. Repairs an Omarchy update
-- queued for the next login still run, from the installed Omarchy (see
-- system-command), and so do the daily user's own post-boot hooks.
package.preload["default.hypr.autostart"] = function()
  hl.on("hyprland.start", function()
    hl.exec_cmd("uwsm finalize " .. session_variables)
    hl.exec_cmd("omarchy-launch-shell")
    hl.exec_cmd("@@SESSION@@/confirm")
    hl.exec_cmd("omarchy-powerprofiles-init")
    hl.exec_cmd(o.launch("omarchy-hyprland-monitor-watch"))
    hl.exec_cmd("omarchy-provision-next-boot; sleep 2 && systemctl --user start omarchy-browser-prewarm.service")
    hl.exec_cmd("sleep 2 && " .. o.launch("omarchy-drive-automount"))
    hl.exec_cmd("sleep 2 && " .. o.launch("omarchy-hook post-boot"))
    if #personal_failures > 0 then
      hl.exec_cmd("sleep 3 && omarchy-notification-send 'Everest skipped part of your Hyprland setup' '" .. table.concat(personal_failures, ", ") .. "'")
    end
  end)
end

-- One of the daily user's own files. They are written for the installed Omarchy,
-- so one that this older or newer tree cannot run is reported and skipped
-- instead of taking the desktop down with it.
local function personal(name)
  local loaded, problem = pcall(require, name)
  if not loaded then
    print("everest session: " .. name .. ": " .. tostring(problem))
    personal_failures[#personal_failures + 1] = name:gsub("%.", "/") .. ".lua"
  end
end

-- As in the Omarchy session, the user's files override the defaults, here
-- Everest's too, and what was chosen in System Settings overrides the files.
-- The glass comes last: it takes its options (everest_glass_prism) from them.
require("default.hypr.omarchy")
personal("hypr.monitors")
require("default.hypr.toggles")
require("default.hypr.macos-plugins")
local macos = require("default.hypr.macos")
require("default.hypr.macos-shell")
for _, name in ipairs({ "hypr.input", "hypr.bindings", "hypr.looknfeel", "hypr.autostart" }) do
  personal(name)
end
if macos.apply_settings then
  macos.apply_settings()
end
if @@MATERIALS@@ then
  require("default.hypr.macos-materials")
end

-- The shared defaults prepend source/bin. Keep the private native wrappers
-- ahead of it for dispatcher-launched applications, once, however often this
-- reloads.
local path = { "@@SESSION@@/bin", source .. "/bin" }
local ours = { [path[1]] = true, [path[2]] = true, ["@@PREFIX@@/source/omarchy/bin"] = true }
local sources = home .. "/.local/share/everest/sources/"
for entry in (os.getenv("PATH") or "/usr/local/bin:/usr/bin"):gmatch("[^:]+") do
  if not ours[entry] and entry:sub(1, #sources) ~= sources then
    path[#path + 1] = entry
  end
end
hl.env("PATH", table.concat(path, ":"))
