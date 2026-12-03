-- Low Power Mode's compositor half. omarchy-toggle-low-power writes the toggle
-- that calls this, with the shortened animation speeds and, for a fast laptop
-- panel, its 60 Hz mode. Turning the mode off removes the toggle and reloads,
-- which brings the configured values back.
local M = {}

function M.apply(settings)
  local function apply()
    hl.config({ decoration = { blur = { enabled = false }, shadow = { enabled = false } } })
    -- Mission Control blurs its backdrop whatever decoration.blur says.
    if hl.plugin and hl.plugin.hymission then
      pcall(hl.config, { plugin = { hymission = { backdrop_blur = 0 } } })
    end
    for _, animation in ipairs(settings.animations or {}) do
      pcall(hl.animation, animation)
    end
    if settings.monitor then
      hl.monitor(settings.monitor)
    end
  end

  -- Once the whole config has loaded: toggles load first, and the monitor
  -- settings and desktop profiles after them set the same options.
  hl.on("config.reloaded", apply)
  hl.on("hyprland.start", apply)
  -- A laptop panel coming back takes its saved mode first.
  hl.on("monitor.added", function()
    hl.timer(apply, { timeout = 100, type = "oneshot" })
  end)
end

return M
