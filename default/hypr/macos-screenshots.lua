-- What the screenshot picker (shell/plugins/screenshot) needs from the
-- compositor: where the windows stand, front ones last, a pointer that stays
-- out of the picture, and layers that come and go in one frame. The chords are
-- in macos-keys.lua.
--
--   hyprctl repl 'return everest_screenshots.scene()'

local json = require("default.hypr.everest-json")
local windows = require("default.hypr.macos-windows")

local M = {}

-- As grim and hyprctl name a window for a capture of its contents.
local function capture_id(window)
  local id = window.stable_id
  return type(id) == "number" and string.format("%x", math.tointeger(id) or 0) or id ~= nil and tostring(id) or json.null
end

-- The windows on show, back to front, as the picker takes them: the frame
-- with its titlebar, and the contents inside it. A window in full screen has
-- neither a titlebar nor round corners. The menu bar can be taken like one,
-- where no window in full screen hides it.
function M.scene()
  local showing, filled = {}, {}
  for _, monitor in ipairs(hl.get_monitors()) do
    for rank, workspace in pairs({ monitor.active_workspace or false, monitor.active_special_workspace or false }) do
      if workspace then
        showing[workspace.id] = rank
      end
    end
  end

  local found = {}
  for index, window in ipairs(hl.get_windows()) do
    local place = window.workspace and showing[window.workspace.id] or window.pinned and 1
    if place and window.mapped ~= false and window.hidden ~= true and window.visible ~= false then
      local full = (window.fullscreen or 0) >= 2
      if full and window.monitor then
        filled[window.monitor.name] = true
      end
      local contents = { x = window.at.x, y = window.at.y, w = window.size.x, h = window.size.y }
      local frame = window.floating and not full and windows.frame_of(window) or contents
      -- The hairline around it lets through what is behind, and stays out.
      local hairline = math.max(0, contents.x - frame.x)
      frame = { x = frame.x + hairline, y = frame.y + hairline, w = frame.w - 2 * hairline, h = frame.h - 2 * hairline }
      table.insert(found, {
        -- Tiled windows lie under floating ones, and pinned ones on top.
        rank = place * 100000000 + (window.pinned and 2 or window.floating and 1 or 0) * 1000000 + index,
        entry = {
          id = capture_id(window),
          app = (window.class or ""):sub(1, 120),
          monitor = window.monitor and window.monitor.name or json.null,
          square = full,
          frame = json.array({ frame.x, frame.y, frame.w, frame.h }),
          contents = json.array({ contents.x, contents.y, contents.w, contents.h }),
        },
      })
    end
  end
  table.sort(found, function(a, b) return a.rank < b.rank end)

  local list = json.array()
  for _, window in ipairs(found) do
    table.insert(list, window.entry)
  end
  for _, layer in ipairs(hl.get_layers()) do
    if layer.namespace == "omarchy-bar" and layer.monitor and not filled[layer.monitor.name] then
      local box = json.array({ layer.x, layer.y, layer.w, layer.h })
      table.insert(list, { id = json.null, app = "menu-bar", monitor = layer.monitor.name, square = true, frame = box, contents = box })
    end
  end
  return json.encode({ windows = list, rounding = tonumber(hl.get_config("decoration.rounding")) or 0 })
end

-- The pointer stays out of a picture, also where it is drawn into the screen
-- itself, as on a laptop with an NVIDIA card. A chord hides it already, but a
-- layer going away brings it back unless this was set before; a click does not
-- hide it, and then this takes the compositor up to half a second. Should the
-- shell never call show_pointer, it comes back by itself.
local hidings = 0

function M.hide_pointer()
  if hl.get_config("cursor.invisible") then
    return
  end
  hl.config({ cursor = { invisible = true } })
  hidings = hidings + 1
  local mine = hidings
  hl.timer(function()
    if hidings == mine then
      M.show_pointer()
    end
  end, { timeout = 4000, type = "oneshot" })
end

-- Also brings back the pointer a chord's keys hid: it would not show as a
-- crosshair before the mouse is moved.
function M.show_pointer()
  hidings = hidings + 1
  if hl.get_config("cursor.invisible") then
    hl.config({ cursor = { invisible = false } })
  end
  local at = hl.get_cursor_pos()
  if at then
    hl.dispatch(hl.dsp.cursor.move({ x = at.x, y = at.y }))
  end
end

-- For a still that is to have the pointer in it: letting go of the chord's keys
-- would hide it again before the still is taken.
local kept = 0
function M.keep_pointer()
  local hides = hl.get_config("cursor.hide_on_key_press")
  if hides then
    hl.config({ cursor = { hide_on_key_press = false } })
  end
  if hides or kept > 0 then
    kept = kept + 1
    local mine = kept
    hl.timer(function()
      if kept == mine then
        kept = 0
        hl.config({ cursor = { hide_on_key_press = true } })
      end
    end, { timeout = 1000, type = "oneshot" })
  end
  M.show_pointer()
end

function M.setup()
  -- The picker is a still of the screen or lies clear over it, and has to be
  -- off the screen before the shot, so it does not fade. Its toolbar and the
  -- thumbnail are in the shell's own rule (apps/omarchy-shell.lua).
  hl.layer_rule({ name = "everest-screenshot-still", match = { namespace = "^everest-screenshot-picker$" }, no_anim = true })
end

_G.everest_screenshots = M

return M
