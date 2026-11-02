-- Dedicated test login: never shared with the daily user's systemd manager.
-- The private libraries belong to the compositor process alone. Clear them
-- first, so no client or activation environment inherits them, even when a
-- later module fails to load.
hl.env("LD_LIBRARY_PATH", "")
omarchy_macos_desktop = true
omarchy_default_gestures = false
dofile(os.getenv("OMARCHY_PATH") .. "/default/hypr/bootstrap.lua")

-- Skip first-run provisioning, update notifications and account integrations.
-- Only the desktop components needed for this hardware preview start here.
package.preload["default.hypr.autostart"] = function()
  require("default.hypr.startup-cursor")
  hl.on("hyprland.start", function()
    if omarchy_startup_cursor_pending then
      hl.env("XCURSOR_PATH", omarchy_startup_cursor.path)
      hl.env("XCURSOR_THEME", omarchy_startup_cursor.xcursor)
    end
    hl.exec_cmd("uwsm finalize")
    hl.exec_cmd("dbus-update-activation-environment --systemd --all")
    hl.exec_cmd(os.getenv("OMARCHY_MACOS_PREFIX") .. "/session/activate-toolkit")
    hl.exec_cmd("omarchy-launch-shell")
    hl.exec_cmd(o.launch("omarchy-hyprland-monitor-watch"))
  end)
end

require("default.hypr.omarchy")
require("hypr.monitors")
require("hypr.input")
require("hypr.bindings")
require("hypr.looknfeel")
require("hypr.autostart")
require("default.hypr.toggles")
require("default.hypr.macos-plugins")
require("default.hypr.macos")
require("default.hypr.macos-shell")
if @@MATERIALS@@ then
  require("default.hypr.macos-materials")
end

-- The shared defaults prepend source/bin. Keep private native wrappers and
-- the isolated theme policy ahead of it for dispatcher-launched applications.
hl.env("PATH", os.getenv("OMARCHY_MACOS_PREFIX") .. "/session/bin:" .. os.getenv("OMARCHY_PATH") .. "/bin:" .. os.getenv("HOME") .. "/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/bin")
