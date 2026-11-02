-- See https://wiki.hypr.land/Configuring/Basics/Window-Rules/

-- Floating desktop sessions let applications use their own maximize controls.
-- This must be selected before defaults load: suppress_event rules accumulate.
if _G.omarchy_macos_desktop ~= true then
  o.window(".*", { suppress_event = "maximize" })
end

-- Fix some dragging issues with XWayland.
o.window(
  {
    class = "^$",
    title = "^$",
    xwayland = true,
    float = true,
    fullscreen = false,
    pin = false,
  },
  { no_focus = true }
)

-- App-specific tweaks and terminal tags.
require("default.hypr.apps")

-- Terminals (including TUIs) and these desktop apps opt in to transparency.
o.transparent_window({ tag = "terminal" })
o.transparent_window("(omawrite|1[pP]assword|com\\.onepassword\\.OnePassword|org\\.gnome\\.Nautilus|folio)")

-- The transparency hotkey opts otherwise opaque windows in with this tag.
o.transparent_window({ tag = "transparent" })
