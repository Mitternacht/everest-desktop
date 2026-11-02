-- Load after default.hypr.macos only in the separate desktop test session.
if _G.omarchy_macos_desktop ~= true then
  return
end

-- The reserved strip has only wallpaper behind it. A quiet tinted surface
-- keeps status legible without an ornamental full-width optical lens.
hl.layer_rule({ name = "everest-quiet-bar", match = { namespace = "^omarchy-bar$" }, blur = false, no_anim = true })

hl.layer_rule({
  name = "everest-control-center-material",
  match = { namespace = "^everest-control-center$" },
  blur = true,
  ignore_alpha = 0.2,
  no_anim = true,
})

hl.layer_rule({
  name = "everest-command-material",
  match = { namespace = "^omarchy-menu$" },
  blur = true,
  ignore_alpha = 0.2,
  no_anim = true,
})

hl.layer_rule({
  name = "everest-panel-material",
  match = { namespace = "^omarchy-keyboard-card-.+$" },
  blur = true,
  ignore_alpha = 0.2,
  no_anim = true,
})

dofile(os.getenv("OMARCHY_PATH") .. "/shell/plugins/app-switcher/bindings.lua")
o.rebind("SUPER + M", "Minimize window to the dock", "omarchy-hyprland-window-minimize")
