-- Optical material experiment: requires the matched 0.57 test stack and
-- explicit card geometry from the shell's LayerMaterial helpers.
if _G.omarchy_macos_desktop ~= true or hl.version() ~= "0.57.0" then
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
      variant = "acrylic",
      size = 5,
      passes = 2,
      noise = 0.008,
      contrast = 1,
      brightness = 1,
      acrylic = {
        refraction = 24,
        bulb = 28,
        clarity = 0.04,
        aberration = 0.014,
        tint = "rgba(d9ebf30d)",
      },
    },
  },
})
