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
      -- What liquid glass (below) takes instead. Its tone is the library's
      -- curve (acrylicfinish.frag, LIQUID_TONE_DARK): the tint is what the
      -- glass shows over black, the smoke's own colour (30 of 255 there; 19
      -- here, the depth of the Nox Glaze widget's smoked slab), and dim how
      -- much of the curve there is, all of it where text stands.
      -- The tint's alpha is absorption before the curve, for the tinted
      -- style. The compositor has one saturation for both kinds of glass.
      liquid = {
        brightness = 1, saturation = 1.2,
        tint = "rgba(12141a08)", dim = 1,
        lens_tint = "rgba(12141a08)", lens_dim = 0.2,
      },
    },
    light = {
      brightness = 1.12, vibrancy = 0.55, vibrancy_darkness = 0.1,
      tint = "rgba(f4f6fa99)", dim = 0.5,
      lens_tint = "rgba(f4f6fa66)", lens_dim = 0.3, clarity = 0.4,
      -- Liquid glass is milk rather than white paint: the same curve, whose
      -- lift is two thirds of this tint, so black behind it comes out a mid
      -- grey dark text still reads on, and white stays white.
      liquid = {
        brightness = 1, saturation = 1.1,
        tint = "rgba(f5f7fa08)", dim = 1,
        lens_tint = "rgba(f4f6fa08)", lens_dim = 0.2,
        -- On a white page the full shadow is a dirty edge round every module.
        shadow = 0.16,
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
--   everest_glass_prism = { colors = { "rgb(ff5f6d)", "rgb(ffc371)" }, angle = 0, regular = 0.34, clear = 0.45 }
-- colors = "theme" takes the theme's own warm-to-cool colours, and
-- everest_glass_prism = false turns it off.
local everest_prism = {
  -- The recorder's light: amber, peach, pink, orchid, lavender, periwinkle, azure.
  colors = { "rgb(ff8f2b)", "rgb(ff9f7f)", "rgb(ff79aa)", "rgb(f07af2)", "rgb(b78dff)", "rgb(8b9dff)", "rgb(18a4f5)" },
  angle = 0,
  regular = 0.34,
  -- 0.85 made the dark Dock read as a neon bar, the first thing the eye
  -- landed on; at 0.45 it is light inside the glass.
  clear = 0.45,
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
          -- The blur's own colour boost belongs to the older acrylic look:
          -- under the library's curve, which keeps colour as it takes light, a
          -- pale pink behind the glass came out crimson.
          vibrancy = 0,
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
            -- The library's pane has a rim a quarter of its shorter side wide,
            -- 20 px at most, that looks up to 60 px in. Here 18: the
            -- compositor bounds every sampling shift by 1.5 times the larger
            -- of the two, and a wider rim read as a border round a module.
            refraction = 36, bulb = 18, clarity = 0, aberration = 0.02,
            tint = liquid.tint or glass.tint,
            dim = liquid.dim or glass.dim,
            -- The lens pass draws the shadow below the glass along the merged
            -- outline: its alpha, blur radius and downward offset (logical
            -- pixels).
            shadow = liquid.shadow or 0.24, shadow_size = 28, shadow_offset = 8,
            -- The library's light: the lines on the rim (0.275 at its brightest
            -- on frosted glass, 0.55 on clear), the sheen under a frosted
            -- rim, and the backdrop's saturation inside the glass.
            rim = 0.58, glow = 0.085, saturation = liquid.saturation or 1.2,
            -- Thick lens glass: the backdrop's light pooled inside the far
            -- rim (Everest's), the face enlarging what is behind it a little,
            -- and the glass's own shade: 1 is the library's.
            caustic = 0.5, magnify = 0.1, depth = 1,
            -- The prism (above): strength, how far it rises in logical
            -- pixels, and its colours. On regular glass it is a coloured
            -- edge, 6 px: at 14 it was a band at the foot of every panel.
            prism = prism.regular, prism_reach = prism.colors and 6,
            prism_colors = prism.colors and { colors = prism.colors, angle = prism.angle },
            -- Clear glass, for things without text (the Dock, beads): the
            -- backdrop stays nearly sharp and the rim does the work, a
            -- bezel of 20 px (28 read as a frame round the Dock).
            clear = {
              refraction = 30, bulb = 20, clarity = 0.9, aberration = 0.042,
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

-- The menu bar's capsules (shell/plugins/bar/Bar.qml) and the cards that come up
-- over a dimmed desktop (shell/Ui/OverlayGlass.qml) have blur only inside the
-- shapes the shell registers, and only where the core draws such groups:
-- without them the whole bar, or the whole screen under the scrim, would blur.
if material_api >= 4 and liquid_switch ~= "0" then
  hl.layer_rule({
    name = "everest-liquid-only",
    match = { namespace = "^(omarchy-(bar|clipboard|emojis|reminders|polkit|fingerprint|recovery-key|network-qr|network-speedtest|disk-speedtest|voice|image-selector|dock-preview)|everest-(window-control|screenshot-bar|screenshot-thumbnail))$" },
    blur = true,
    ignore_alpha = 0.02,
    -- The glass pours in and out by itself.
    no_anim = true,
  })
end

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
  "everest-popup-.+",
  "everest-bar-tooltip",
}) do
  hl.layer_rule({ name = "everest-glass-cutoff-" .. namespace:gsub("[^%w-]", ""), match = { namespace = "^" .. namespace .. "$" }, blur = true, ignore_alpha = 0.02 })
end

-- System Settings is one slab of glass with its titlebar, as a terminal is
-- under Glassy (toggles/window-glassy.lua): the bar takes the see-through
-- background the window draws (shell/plugins/settings/Settings.qml), over the
-- same glass. Known only once the whole configuration has loaded, titlebars
-- plugin, animations toggle and Low Power Mode included.
local settings_bar

-- The title on that glass is the theme's text, which some themes keep too dim
-- for it. As Style.glassInk does for the shell's text, move it towards white, or
-- black for dark text, only until it is 4.7:1 on the glass at its worst. Nil
-- where the theme's own will do.
local function settings_title()
  local ink = {}
  for hex in (theme.foreground or ""):gmatch("%x%x") do ink[#ink + 1] = tonumber(hex, 16) / 255 end
  if #ink ~= 3 then return nil end
  local function luminance(color)
    local sum = 0
    for i, weight in ipairs({ 0.2126, 0.7152, 0.0722 }) do
      sum = sum + weight * (color[i] <= 0.03928 and color[i] / 12.92 or ((color[i] + 0.055) / 1.055) ^ 2.4)
    end
    return sum
  end
  local light = luminance(ink) > 0.18
  local step = 0
  local moved = ink
  while step < 100 and (light and (luminance(moved) + 0.05) / 0.15 or 0.55 / (luminance(moved) + 0.05)) < 4.7 do
    step = step + 1
    moved = {}
    for i = 1, 3 do moved[i] = ink[i] + ((light and 1 or 0) - ink[i]) * step / 100 end
  end
  if step == 0 then return nil end
  return string.format("rgb(%02x%02x%02x)", math.floor(moved[1] * 255 + 0.5), math.floor(moved[2] * 255 + 0.5), math.floor(moved[3] * 255 + 0.5))
end

local function settings_slab()
  if not settings_bar and hl.plugin and hl.plugin.hyprbars then
    local background = (theme.background or ""):match("^#(%x%x%x%x%x%x)$")
    if background then
      settings_bar = hl.window_rule({
        enabled = false,
        match = { class = "^org\\.quickshell$" },
        ["hyprbars:bar_color"] = "rgba(" .. background .. "66)",
        ["hyprbars:bar_blur"] = true,
        ["hyprbars:title_color"] = settings_title(),
      })
    end
  end
  if settings_bar then
    settings_bar:set_enabled(hl.get_config("decoration.blur.acrylic.liquid") == true
      and hl.get_config("decoration.blur.enabled") ~= false
      and hl.get_config("animations.enabled") ~= false)
  end
end
hl.on("config.reloaded", settings_slab)
hl.on("hyprland.start", settings_slab)
