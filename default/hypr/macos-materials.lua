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
      -- What liquid glass (below) takes instead. Regular glass is a smoked
      -- slab, as the Nox Glaze widget's dark one: a denser dark tint, the
      -- full dim over a bright backdrop, and the shader's smoke (as strong as
      -- depth below) darker still away from the light, so light text keeps
      -- about 4.6:1 over a white page where the slab is lightest (a card's
      -- lit top-left corner) and more elsewhere. At saturation 1.3 a pink
      -- backdrop turned the smoke deep magenta where Glaze's slab stays near
      -- neutral; 1.15 takes a tenth off the slab's colour. The compositor has
      -- one saturation for both kinds of glass, so clear glass shows its backdrop
      -- less vivid as well: by up to about 25/255 where the colour is strong
      -- (a bright blue, the desktop's swatches), at most 5/255 over a night
      -- sky and not at all over grey. The ring light the prism adds stays as
      -- bright as it was, on average within 0.2/255. Clear glass keeps its
      -- own light tint and dim.
      liquid = {
        brightness = 1.1, saturation = 1.15,
        tint = "rgba(0c0d1259)", dim = 1,
        lens_tint = "rgba(0c0d1214)", lens_dim = 0.15,
      },
    },
    light = {
      brightness = 1.12, vibrancy = 0.55, vibrancy_darkness = 0.1,
      tint = "rgba(f4f6fa99)", dim = 0.5,
      lens_tint = "rgba(f4f6fa66)", lens_dim = 0.3, clarity = 0.4,
      -- Liquid glass carries its own light, so the heavy white tint that
      -- kept acrylic from going grey would make it milky: a thin
      -- warm-neutral veil instead, as the Nox Glaze widget's light slab,
      -- that lets the frosted scene show through, with the dim lifting what
      -- is dark enough to cost dark text its contrast. Over black, labels
      -- keep about 5.3:1 at worst and secondary text, which the shell
      -- draws at 0.95 on glass, at least 4.6:1. A dim of 0.45 let the
      -- Control Center's power-profile choices fall to 4.3:1; 0.6 would
      -- hide a fifth more of the scene. More light and more colour as well.
      liquid = {
        brightness = 1.25, saturation = 1.4,
        tint = "rgba(f6f5f226)", dim = 0.5,
        lens_tint = "rgba(f4f6fa1a)", lens_dim = 0.15,
      },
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

-- The theme in use: its colours say which appearance this is, and can colour
-- the prism below. A theme switch reloads the compositor configuration. Read
-- as omarchy-theme-color reads colors.toml, single or double quotes, with the
-- same light/dark rule: `mode`, then `theme_type`, then a light.mode file
-- beside it, then a light background.
local theme_dir = require("default.hypr.paths").state_home .. "/omarchy/current/theme"
local function theme_colors()
  local colors = {}
  local file = io.open(theme_dir .. "/colors.toml", "r")
  if not file then
    return colors
  end
  for line in file:lines() do
    local key, value = line:match("^%s*[\"']?([%w_]+)[\"']?%s*=%s*(.-)%s*$")
    if key and value then
      colors[key] = value:match("^[\"']([^\"']*)[\"']") or value
    end
  end
  file:close()
  return colors
end

local theme = theme_colors()
local function theme_light()
  local mode = theme.mode or theme.theme_type
  if mode then
    return mode == "light"
  end
  local marker = io.open(theme_dir .. "/light.mode", "r")
  if marker then
    marker:close()
    return true
  end
  local r, g, b = (theme.background or ""):match("^#(%x%x)(%x%x)(%x%x)$")
  return r ~= nil and tonumber(r, 16) + tonumber(g, 16) + tonumber(b, 16) > 382
end
local glass = everest_glass[_G.everest_glass_style == "tinted" and "tinted" or "clear"][theme_light() and "light" or "dark"]

-- The prism: coloured light rising inside liquid glass from its lower edge, as
-- in a recorder's glass bar, never past the middle of a shape. Its colours run
-- across each group of glass like a border gradient's, angle 0 running left to
-- right and 90 top to bottom. A thin glow in the lower rim of regular glass,
-- which carries text, and the lower half of clear glass (the Dock and beads).
-- To change it, set everest_glass_prism before this module loads:
--   everest_glass_prism = { colors = { "rgb(ff5f6d)", "rgb(ffc371)" }, angle = 0, regular = 0.4, clear = 0.55 }
-- colors = "theme" takes the theme's own warm-to-cool colours, and
-- everest_glass_prism = false turns it off.
local everest_prism = {
  -- The recorder's light: amber, peach, pink, orchid, lavender, periwinkle, azure.
  colors = { "rgb(ff8f2b)", "rgb(ff9f7f)", "rgb(ff79aa)", "rgb(f07af2)", "rgb(b78dff)", "rgb(8b9dff)", "rgb(18a4f5)" },
  angle = 0,
  regular = 0.4,
  -- 0.85 made the dark Dock read as a neon bar, the first thing the eye
  -- landed on; at 0.55 it is light inside the glass.
  clear = 0.55,
}

-- The theme's colours, warm to cool: orange, then the bright shade of red,
-- magenta, blue and cyan where it has one. A theme with only the sixteen
-- terminal colours (color0..color15) or purple and yellow for magenta and
-- orange gives them as omarchy-theme-color does.
local function theme_prism_colors()
  local list = {}
  for _, keys in ipairs({
    { "orange", "yellow", "color3" },
    { "bright_red", "color9", "red", "color1" },
    { "bright_magenta", "bright_purple", "color13", "magenta", "purple", "color5" },
    { "bright_blue", "color12", "blue", "color4" },
    { "bright_cyan", "color14", "cyan", "color6" },
  }) do
    for _, key in ipairs(keys) do
      local hex = (theme[key] or ""):match("^#(%x%x%x%x%x%x)$")
      if hex then
        list[#list + 1] = "rgb(" .. hex .. ")"
        break
      end
    end
  end
  return #list >= 2 and list or nil
end

local function prism_settings()
  local asked = _G.everest_glass_prism
  if asked == false then
    return { colors = everest_prism.colors, angle = 0, regular = 0, clear = 0 }
  end
  asked = type(asked) == "table" and asked or {}
  local colors = asked.colors == "theme" and theme_prism_colors() or asked.colors
  if type(colors) ~= "table" or #colors == 0 then
    colors = everest_prism.colors
  end
  return {
    colors = colors,
    angle = tonumber(asked.angle) or everest_prism.angle,
    regular = tonumber(asked.regular) or everest_prism.regular,
    clear = tonumber(asked.clear) or everest_prism.clear,
  }
end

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

-- Everest liquid glass: the same cards drawn from a reduced-resolution backdrop
-- with one lens pass per layer. In this mode refraction is the inward shift at
-- the edge in pixels, bulb the bezel width, clarity the share of the clear
-- (half-resolution) layer and aberration the rim colour split.
local material_api = tonumber(_G.everest_material_api) or 0
local liquid_switch = os.getenv("EVEREST_GLASS_LIQUID")
if material_api >= 4 then
  -- The 1.4 core draws it unless EVEREST_GLASS_LIQUID=0. Older builds do not
  -- know levels, shadow, shadow_size, shadow_offset, rim, glow, saturation,
  -- caustic, magnify or depth, and an unknown key is a config error, so they
  -- are set only here. The prism came later than the rest of 1.4: it is set
  -- only where the core knows it.
  if liquid_switch ~= "0" then
    local liquid = glass.liquid or {}
    local prism = hl.get_config("decoration.blur.acrylic.prism") ~= nil and prism_settings() or {}
    hl.config({
      decoration = {
        blur = {
          brightness = liquid.brightness or glass.brightness,
          acrylic = {
            liquid = true,
            -- The frosted layer comes up from 1/8 resolution (1/16 on outputs
            -- at scale 1.5 and up, which take one level more). Behind regular
            -- glass that is one softened picture of the scene, its shapes
            -- still there as on the Nox Glaze widget and no edge or line of
            -- text left in it; a level deeper it was a flat haze. The level is
            -- shared: clear glass reads it only for the light it pools in its
            -- far rim, which now gathers a little more locally (up to 19/255
            -- over the desktop's colour swatches, about 1/255 over a night
            -- sky). blur.passes above keeps its value for the acrylic path.
            levels = 3,
            -- Regular glass carries text: a fully frosted slab (clarity 0,
            -- so none of the sharp layer shows through as ghost text) whose
            -- polished edge bends the backdrop, with a soft lit rim and no
            -- colour fringe; aberration only matters below a frost of 0.85.
            -- The bezel is 14 px: at 28 the lit edge of a Control Center
            -- module ran 20 px into it at the top and read as a thick border
            -- rather than an edge. Refraction stays at clear glass's 24: the
            -- compositor bounds every sampling shift by the larger of the
            -- two (times 1.5), so more here would bend clear glass further
            -- as well; the narrower bezel caps the bend itself.
            refraction = 24, bulb = 14, clarity = 0, aberration = 0.02,
            tint = liquid.tint or glass.tint,
            dim = liquid.dim or glass.dim,
            -- The lens pass draws the shadow below the glass along the merged
            -- outline: its alpha, blur radius and downward offset (logical
            -- pixels).
            shadow = 0.24, shadow_size = 28, shadow_offset = 8,
            -- The lit rim line, the glow across the bezel and the backdrop's
            -- saturation inside the glass.
            rim = 0.6, glow = 0.12, saturation = liquid.saturation or 1.3,
            -- Thick lens glass: the backdrop's light pooled inside the far
            -- rim, the face enlarging what is behind it a little, and the
            -- glass's own shade inside the lit rim.
            caustic = 0.6, magnify = 0.14, depth = 0.6,
            -- The prism (above): strength, how far it rises in logical
            -- pixels, and its colours. On regular glass it is a coloured
            -- edge, 6 px: at 14 it was a band at the foot of every panel.
            prism = prism.regular, prism_reach = prism.colors and 6,
            prism_colors = prism.colors and { colors = prism.colors, angle = prism.angle },
            -- Clear glass, for things without text (the Dock, beads): the
            -- backdrop stays nearly sharp and the rim does the work, a
            -- bezel of 20 px (28 read as a frame round the Dock).
            clear = {
              refraction = 24, bulb = 20, clarity = 0.9, aberration = 0.025,
              tint = liquid.lens_tint or glass.lens_tint,
              dim = liquid.lens_dim or glass.lens_dim,
              prism = prism.clear, prism_reach = prism.colors and 90,
            },
          },
        },
      },
    })
  end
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
  "omarchy-osd",
  "omarchy-keyboard-card-.+",
}) do
  hl.layer_rule({ name = "everest-glass-cutoff-" .. namespace:gsub("[^%w-]", ""), match = { namespace = "^" .. namespace .. "$" }, blur = true, ignore_alpha = 0.02 })
end
