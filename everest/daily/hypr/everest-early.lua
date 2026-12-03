-- Everest daily desktop, early hook. Loaded from hyprland.lua BEFORE
-- require("default.hypr.omarchy").
--
-- Omarchy's floating workspaces add three square titlebar buttons on the
-- right (close, maximize, minimize). The titlebar plugin has no way to remove
-- buttons once added, so we intercept the add call and put macOS-style
-- traffic lights there instead: close, minimize, zoom, in that order.

local bars = hl.plugin and hl.plugin.hyprbars
if not (bars and bars.add_button) or bars.everest_wrapped then
  return
end

local add = bars.add_button
local added = false
local window = [[window = "address:%WINDOW%"]]

local lights = {
  -- First button sits nearest the left edge.
  { color = "rgb(ff5f57)", icon = "×", action = "hyprctl dispatch 'hl.dsp.window.close({ " .. window .. " })'" },
  { color = "rgb(febc2e)", icon = "−", action = "omarchy-hyprland-window-minimize %WINDOW%" },
  -- Zoom between the top bar and the Dock; everest_zoom lives in everest.lua.
  { color = "rgb(28c840)", icon = "+", action = "hyprctl eval 'everest_zoom(\"%WINDOW%\")'" },
}

bars.add_button = function(_)
  if added then
    return
  end
  added = true
  for _, light in ipairs(lights) do
    add({ bg_color = light.color, fg_color = "rgba(00000099)", size = 13, icon = light.icon, action = light.action })
  end
end
bars.everest_wrapped = true
