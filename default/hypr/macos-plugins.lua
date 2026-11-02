-- Optional native code belongs only to the explicitly selected test session.
-- The packaged plugin also checks the active compositor commit before hooks.
local stacks = {
  ["0.56.2"] = {
    packages = { ["0.56.2-4"] = true, ["0.56.2-4.1"] = true },
    hymission = "0.11.0",
    source = "91326b304b165b5aa54d98c06baa186c6851de82",
    commit = "efb50993780079460b0cbed1363e2166a2de1d9f",
  },
  ["0.57.0"] = {
    packages = { ["0.57.0-1.2"] = true, ["0.57.0-1.3"] = true },
    hymission = "0.12.0",
    source = "d5b69aeae908719fd32a265d7ee715ac2ce9f042",
    commit = "0aa6745f705f2c4b0a5004eb019ef76e5bbdb426",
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
hl.env("OMARCHY_MATERIAL_GEOMETRY_API", values.hyprland == "0.57.0-1.3" and "2" or "1")
-- Earlier plugin releases share one manifest. Record an exact loaded build
-- when provided; acceptance reports can distinguish it from installed files.
hl.env("OMARCHY_HYMISSION_BUILD", (values.package or "unrecorded") .. " motion_policy=" .. (values.motion_policy or "unknown"), true)
return true
