-- Optional native code belongs only to the explicitly selected test session.
-- The packaged plugin also checks the active compositor commit before hooks.
if _G.omarchy_macos_desktop ~= true or hl.version() ~= "0.56.2" then
  return false
end

local manifest = io.open("/usr/share/omarchy-hymission/compatibility", "r")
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

local supported_package = values.hyprland == "0.56.2-4" or values.hyprland == "0.56.2-4.1"
if not supported_package or values.hymission ~= "0.11.0" or values.profile_api ~= "1" or values.source ~= "91326b304b165b5aa54d98c06baa186c6851de82" or values.hyprland_commit ~= "efb50993780079460b0cbed1363e2166a2de1d9f" then
  return false
end

hl.plugin.load("/usr/lib/omarchy-hymission/hymission.so")
return true
