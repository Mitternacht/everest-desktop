-- Low Power Mode's compositor half. omarchy-toggle-low-power writes the toggle
-- that calls this, with the shortened animation speeds and, for a fast laptop
-- panel, its connector name. Turning the mode off removes the toggle and
-- reloads, which brings the configured values back.
local M = {}

-- Drops a panel to 60 Hz at whatever size it has now, so a resolution picked
-- while the mode is on stays picked.
local function lower_refresh(output)
  local monitor = hl.get_monitor(output)
  if not monitor or monitor.is_mirror or monitor.refresh_rate <= 61 then
    return
  end

  local rate
  for _, mode in ipairs(monitor.available_modes or {}) do
    if mode.width == monitor.width and mode.height == monitor.height
        and mode.refresh_rate >= 58 and mode.refresh_rate <= 61 and (not rate or mode.refresh_rate > rate) then
      rate = mode.refresh_rate
    end
  end

  if rate then
    hl.monitor({ output = output, mode = string.format("%dx%d@%.2f", monitor.width, monitor.height, rate) })
  end
end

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
    if settings.low_refresh then
      -- After the monitor has taken the mode its own rules give it.
      hl.timer(function()
        lower_refresh(settings.low_refresh)
      end, { timeout = 100, type = "oneshot" })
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
