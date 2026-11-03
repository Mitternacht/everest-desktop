-- Motion for the opt-in desktop. Load after the normal animation defaults.
-- Durations below are deciseconds; native springs use wall-clock physics.
local M = { enabled = _G.omarchy_macos_desktop == true }
if not M.enabled then
  return M
end

hl.curve("everest-arrive", { type = "bezier", points = { { 0.23, 1 }, { 0.32, 1 } } })
hl.curve("everest-settle", { type = "bezier", points = { { 0.22, 1 }, { 0.36, 1 } } })

-- Override the child leaves too: the stock 87% pop-in otherwise survives a
-- change to `windows`. Small scaling preserves a window's visual identity.
-- Snappy: windows land in ~170ms and leave in ~110ms; the strong ease-out
-- covers most of the distance in the first few frames.
hl.animation({ leaf = "windows", enabled = true, speed = 1.7, bezier = "everest-arrive" })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 1.7, bezier = "everest-arrive", style = "popin 95%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.1, bezier = "everest-arrive", style = "popin 97%" })
hl.animation({ leaf = "fadeIn", enabled = true, speed = 1.4, bezier = "everest-arrive" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 1.0, bezier = "everest-arrive" })
hl.animation({ leaf = "fadeSwitch", enabled = false })
hl.animation({ leaf = "fadeDim", enabled = true, speed = 1.0, bezier = "everest-arrive" })
hl.animation({ leaf = "border", enabled = true, speed = 1.0, bezier = "everest-arrive" })
-- Layers without a no_anim rule (third-party popups, OSDs) fade quickly in place.
hl.animation({ leaf = "layersIn", enabled = true, speed = 1.4, bezier = "everest-arrive", style = "fade" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 1.0, bezier = "everest-arrive", style = "fade" })
hl.animation({ leaf = "fadeLayersIn", enabled = true, speed = 1.4, bezier = "everest-arrive" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 1.0, bezier = "everest-arrive" })

-- The bounded ease-out delivered more consistent presentation intervals than
-- the critical spring in the isolated VM. Keep native spring physics an
-- explicit research opt-in until it earns the default on target hardware.
-- Its speed field is required syntax, not the spring's duration.
if hl.version() == "0.57.0" and _G.omarchy_macos_spring_resize == true then
  hl.curve("everest-resize", { type = "spring", stiffness = 2500, damping = 100, mass = 1 })
  hl.animation({ leaf = "windowsMove", enabled = true, speed = 1.8, spring = "everest-resize" })
else
  hl.animation({ leaf = "windowsMove", enabled = true, speed = 1.8, bezier = "everest-settle" })
end

-- While touching the trackpad, native gestures set offsets directly. This
-- curve only settles the remaining distance after release or cancellation.
hl.animation({ leaf = "workspaces", enabled = true, speed = 2.1, bezier = "everest-settle", style = "slide" })
hl.animation({ leaf = "workspacesIn", enabled = true, speed = 2.1, bezier = "everest-settle", style = "slide" })
hl.animation({ leaf = "workspacesOut", enabled = true, speed = 2.1, bezier = "everest-settle", style = "slide" })

-- Do not set animations.enabled here: the user's reduced-motion toggle owns
-- it, and Style.duration() makes the shell follow that same global choice.
-- Shell layer rules disable native motion; QML owns its one card transform.
return M
