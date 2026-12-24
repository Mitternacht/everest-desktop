-- Load after default.hypr.macos only in the separate desktop test session.
if _G.omarchy_macos_desktop ~= true then
  return
end

-- The reserved strip has only wallpaper behind it. A low tint over it reads as
-- glass at no cost; a full-width acrylic lens bends light along the bar's
-- edges into a bright band. Liquid glass turns the blur back on for the
-- capsules under the bar's widgets (macos-materials.lua).
hl.layer_rule({ name = "everest-quiet-bar", match = { namespace = "^omarchy-bar$" }, blur = false, no_anim = true })

hl.layer_rule({ name = "everest-osd-material", match = { namespace = "^omarchy-osd$" }, blur = true, ignore_alpha = 0.2, no_anim = true })

-- Toasts own their slide in QML; the compositor only supplies the glass.
hl.layer_rule({
  name = "everest-notification-material",
  match = { namespace = "^omarchy-notifications$" },
  blur = true,
  ignore_alpha = 0.2,
  no_anim = true,
})

hl.layer_rule({
  name = "everest-control-center-material",
  match = { namespace = "^everest-control-center$" },
  blur = true,
  ignore_alpha = 0.2,
  no_anim = true,
})

hl.layer_rule({
  name = "everest-notification-center-material",
  match = { namespace = "^everest-notification-center$" },
  blur = true,
  ignore_alpha = 0.2,
  no_anim = true,
})

-- The Downloads stack, the Trash's menu and its question: they fade in QML.
hl.layer_rule({
  name = "everest-dock-popup-material",
  match = { namespace = "^everest-dock-popup$" },
  blur = true,
  ignore_alpha = 0.2,
  no_anim = true,
})

hl.layer_rule({
  name = "everest-software-update-material",
  match = { namespace = "^everest-software-update$" },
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

-- The Dock's Apps grid: a card of glass like the command menu.
hl.layer_rule({
  name = "everest-apps-material",
  match = { namespace = "^omarchy-dock-apps$" },
  blur = true,
  ignore_alpha = 0.2,
  no_anim = true,
})

-- The green traffic light's window menu (shell/plugins/window-menu).
hl.layer_rule({
  name = "everest-window-menu-material",
  match = { namespace = "^everest-window-menu$" },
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

-- A bar widget's card, and the bar's tooltips (shell/Ui/GlassPopup.qml).
hl.layer_rule({
  name = "everest-popup-material",
  match = { namespace = "^everest-(popup-.+|bar-tooltip)$" },
  blur = true,
  ignore_alpha = 0.2,
  no_anim = true,
})

hl.layer_rule({
  name = "everest-file-history-material",
  match = { namespace = "^everest-file-history$" },
  blur = true,
  ignore_alpha = 0.35,
  no_anim = true,
})

dofile(os.getenv("OMARCHY_PATH") .. "/shell/plugins/app-switcher/bindings.lua")
o.rebind("SUPER + M", "Minimize window to the dock", "omarchy-hyprland-window-minimize")
