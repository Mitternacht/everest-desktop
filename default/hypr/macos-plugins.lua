-- Optional native code belongs only to the explicitly selected test session.
-- The packaged plugin also checks the active compositor commit before hooks.
-- Each exact compositor build maps to the material geometry API it speaks:
-- 1 card shapes, 2 adds the clip flag, 3 adds the clear/regular glass type,
-- 4 adds shape groups and the liquid glass finish.
local stacks = {
  ["0.56.2"] = {
    packages = { ["0.56.2-4"] = "1", ["0.56.2-4.1"] = "1" },
    hymission = "0.11.0",
    source = "91326b304b165b5aa54d98c06baa186c6851de82",
    commit = "efb50993780079460b0cbed1363e2166a2de1d9f",
  },
  ["0.57.2"] = {
    packages = { ["0.57.2-1.1"] = "2", ["0.57.2-1.2"] = "3", ["0.57.2-1.3"] = "3", ["0.57.2-1.4"] = "4", ["0.57.2-1.5"] = "4" },
    hymission = "0.13.0",
    source = "8eec039db1b6f22a7ea569ec62e484daa5a44ae3",
    commit = "11cbc6c577b84ffb1edf4df3fc5b6128c3ae6947",
  },
}
local stack = stacks[hl.version()]
if _G.omarchy_macos_desktop ~= true or not stack then
  return false
end

local prefix = os.getenv("OMARCHY_MACOS_PREFIX") or ""
local manifest = io.open(prefix .. "/usr/share/omarchy-hymission/compatibility", "r")
if not manifest then
  return false
end
local values = {}
for line in manifest:lines() do
  local key, value = line:match("^([^=]+)=(.+)$")
  if key then
    values[key] = value
  end
end
manifest:close()

if not stack.packages[values.hyprland] or values.hymission ~= stack.hymission or values.profile_api ~= "1" or values.source ~= stack.source or values.hyprland_commit ~= stack.commit then
  return false
end

hl.plugin.load(prefix .. "/usr/lib/omarchy-hymission/hymission.so")
local material_api = stack.packages[values.hyprland]
hl.env("OMARCHY_MATERIAL_GEOMETRY_API", material_api)
-- The same level for Lua: default.hypr.macos-materials sets only the options
-- this build has.
_G.everest_material_api = tonumber(material_api)

-- Everest's glass finish (the narrow edge lit from one side and, from 1.4, the
-- liquid glass path) is a shader the compositor reads from the checkout at
-- start. 1.4 and later build the same file in; the copy here stays the
-- override, so shader work needs no rebuild. It matches these builds' uniforms,
-- so only they load it.
local glass_edge_builds = { ["0.57.2-1.3"] = true, ["0.57.2-1.4"] = true, ["0.57.2-1.5"] = true }
local omarchy_path = os.getenv("OMARCHY_PATH")
if glass_edge_builds[values.hyprland] and omarchy_path then
  hl.on("hyprland.start", function()
    hl.exec_cmd("hyprctl reloadshaders '" .. omarchy_path .. "/default/hypr/shaders'")
  end)
end
-- Earlier plugin releases share one manifest. Record an exact loaded build
-- when provided; acceptance reports can distinguish it from installed files.
hl.env("OMARCHY_HYMISSION_BUILD", (values.package or "unrecorded") .. " motion_policy=" .. (values.motion_policy or "unknown"), true)
return true
