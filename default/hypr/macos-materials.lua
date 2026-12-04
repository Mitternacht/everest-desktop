-- Optical material experiment: requires the matched 0.57.2 Everest stack and
-- explicit card geometry from the shell's LayerMaterial helpers.
if _G.omarchy_macos_desktop ~= true or hl.version() ~= "0.57.2" then
  return
end

-- Virtio scanout can omit alpha formats while its renderer can composite
-- them. Keep the workaround confined to the explicitly marked test VM.
if _G.omarchy_macos_vm == true then
  hl.config({ quirks = { skip_non_kms_dmabuf_formats = false } })
end

-- Liquid glass comes in two strengths, as on a Mac: clear (the default), which
-- takes its colour from what is behind it and darkens only over bright content,
-- and tinted, which is more opaque for legibility. Each has a set for the dark
-- and the light appearance. Set everest_glass_style = "tinted" before this
-- module loads to pick the other; Settings will switch it in a later phase.
local everest_glass = {
  clear = {
    dark = {
      brightness = 1.08, vibrancy = 0.7, vibrancy_darkness = 0.3,
      tint = "rgba(0c0d1226)", dim = 0.9,
      lens_tint = "rgba(0c0d1214)", lens_dim = 0.4, clarity = 0.45,
    },
    light = {
      brightness = 1.12, vibrancy = 0.55, vibrancy_darkness = 0.1,
      tint = "rgba(f4f6fa99)", dim = 0.5,
      lens_tint = "rgba(f4f6fa66)", lens_dim = 0.3, clarity = 0.4,
    },
  },
  tinted = {
    dark = {
      brightness = 1, vibrancy = 0.5, vibrancy_darkness = 0.25,
      tint = "rgba(0c0d128c)", dim = 0.92,
      lens_tint = "rgba(0c0d1273)", lens_dim = 0.7, clarity = 0.15,
    },
    light = {
      brightness = 1.12, vibrancy = 0.4, vibrancy_darkness = 0.1,
      tint = "rgba(f4f6fad9)", dim = 0.7,
      lens_tint = "rgba(f4f6fabf)", lens_dim = 0.6, clarity = 0.15,
    },
  },
}

-- The theme in use says which appearance this is; a theme switch reloads the
-- compositor configuration.
local function appearance()
  local paths = require("default.hypr.paths")
  local file = io.open(paths.state_home .. "/omarchy/current/theme/colors.toml", "r")
  if not file then
    return "dark"
  end
  local colors = file:read("*a")
  file:close()
  return colors:match('\n%s*mode%s*=%s*"light"') and "light" or "dark"
end

local glass = everest_glass[_G.everest_glass_style == "tinted" and "tinted" or "clear"][appearance()]

hl.config({
  decoration = {
    blur = {
      enabled = hl.get_config("animations.enabled") ~= false,
      -- A soft body that lets colour through with more saturation and light,
      -- a thin lensing edge that bends what is behind it, and the shader's rim
      -- light and fresnel on that edge. The shell adds no tint of its own.
      variant = "acrylic",
      size = 9,
      passes = 3,
      noise = 0.01,
      contrast = 0.95,
      brightness = glass.brightness,
      vibrancy = glass.vibrancy,
      vibrancy_darkness = glass.vibrancy_darkness,
      acrylic = {
        refraction = 24,
        bulb = 20,
        clarity = 0,
        aberration = 0.03,
        tint = glass.tint,
        -- Darkens toward the tint only where the backdrop is bright, so text
        -- on the glass stays readable over a white page.
        dim = glass.dim,
        -- The rim refracts as a thick glass edge (Snell's law), bending hardest
        -- just inside the edge, instead of the smooth hand-tuned curve. A wide
        -- rim reads as a thick slab; a narrow one barely shows the bend.
        lens = "glass",
        -- Clear glass, for cards that ask for it (the Dock): more of the sharp
        -- backdrop shows through (much more doubles fine text), its thick rim
        -- bends hard, and the glass darkens over bright content.
        clear = {
          refraction = 36,
          bulb = 24,
          clarity = glass.clarity,
          aberration = 0.02,
          tint = glass.lens_tint,
          dim = glass.lens_dim,
          lens = "glass",
        },
      },
    },
  },
})

-- Everest liquid glass (research prototype on everest/liquid-glass): the same
-- cards drawn from a reduced-resolution backdrop with one lens pass each. In
-- this mode refraction is the inward shift at the edge in pixels, bulb the
-- bezel width, clarity the share of the clear (half-resolution) layer and
-- aberration the rim colour split. Off unless EVEREST_GLASS_LIQUID=1.
if os.getenv("EVEREST_GLASS_LIQUID") == "1" then
  hl.config({
    decoration = {
      blur = {
        -- Five levels: the frosted layer comes up from 1/32 resolution, so regular
        -- glass stays frosted over text; the extra levels cost almost nothing.
        passes = 5,
        acrylic = {
          liquid = true,
          refraction = 14, bulb = 22, clarity = 0, aberration = 0.02,
          clear = { refraction = 22, bulb = 28, clarity = 0.6, aberration = 0.025 },
        },
      },
    },
  })
end

-- Over this material the Dock draws only a 5-10% frost, below the profile's
-- 0.2 blur cutoff, which left its glass clear. Here the shell registers the
-- Dock's card shape and blur stays inside it, so a lower cutoff is safe.
hl.layer_rule({ name = "macos-dock-material", match = { namespace = "^omarchy-dock$" }, blur = true, ignore_alpha = 0.02 })

-- Cards the shell registers with the compositor draw hardly any fill of their
-- own, so their layers need the same low cutoff. Blur stays inside each card's
-- shape, which keeps their shadows sharp.
for _, namespace in ipairs({
  "everest-control-center",
  "everest-notification-center",
  "omarchy-menu",
  "omarchy-dock-apps",
  "everest-window-menu",
  "everest-software-update",
  "everest-app-switcher",
  "omarchy-keyboard-card-.+",
}) do
  hl.layer_rule({ name = "everest-glass-cutoff-" .. namespace:gsub("[^%w-]", ""), match = { namespace = "^" .. namespace .. "$" }, blur = true, ignore_alpha = 0.02 })
end
