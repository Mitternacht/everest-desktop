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

hl.config({
  decoration = {
    blur = {
      enabled = hl.get_config("animations.enabled") ~= false,
      -- Liquid glass: a frosted body that lets colour through, a thin lensing
      -- edge that bends what is behind it, and the shader's rim light and
      -- fresnel on that edge. The shell adds only a light tint for legibility.
      variant = "acrylic",
      size = 9,
      passes = 3,
      noise = 0.01,
      contrast = 0.95,
      brightness = 1,
      vibrancy = 0.45,
      vibrancy_darkness = 0.2,
      acrylic = {
        refraction = 22,
        bulb = 18,
        clarity = 0,
        aberration = 0.03,
        tint = "rgba(0c0d1259)",
        -- Clear glass, for cards that ask for it (the Dock): a third of the
        -- sharp backdrop shows through (more doubles fine text), a narrow lens
        -- edge bends hard, and the glass darkens over bright content so what
        -- sits on it stays readable.
        clear = {
          refraction = 26,
          bulb = 12,
          clarity = 0.35,
          aberration = 0.02,
          tint = "rgba(0c0d1226)",
          dim = 0.3,
        },
      },
    },
  },
})

-- Over this material the Dock draws only a 5-10% frost, below the profile's
-- 0.2 blur cutoff, which left its glass clear. Here the shell registers the
-- Dock's card shape and blur stays inside it, so a lower cutoff is safe.
hl.layer_rule({ name = "macos-dock-material", match = { namespace = "^omarchy-dock$" }, blur = true, ignore_alpha = 0.02 })
