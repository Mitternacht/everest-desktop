#!/bin/bash

source "$(dirname "${BASH_SOURCE[0]}")/base-test.sh"
require_command lua

config=$(mktemp -d)
trap 'rm -rf "$config"' EXIT
export XDG_CONFIG_HOME="$config"
mkdir -p "$config/omarchy"

if ! lua - "$ROOT" <<'LUA'
local root = arg[1]
package.path = root .. "/?.lua;" .. package.path
local module = root .. "/default/hypr/macos-windows.lua"

-- Workspaces by id, with whether each is showing; windows by address. The
-- renumbering goes through o.workspaces.renumber, as monitor-workspaces
-- provides it in the session.
local dispatched, handlers, timers, renumbers = {}, {}, {}, {}
local workspaces, windows, modes = {}, {}, {}
local function event(kind, spec) return { kind = kind, spec = spec } end
hl = {
  get_config = function(key)
    if key == "general.gaps_out" then return { top = 10, right = 10, bottom = 10, left = 10 } end
    if key == "general.gaps_in" then return { top = 5, right = 5, bottom = 5, left = 5 } end
  end,
  dispatch = function(value) table.insert(dispatched, value) end,
  timer = function(callback) table.insert(timers, callback) end,
  on = function(name, handler) handlers[name] = handler end,
  notification = { create = function(spec) error("unexpected notification: " .. spec.text) end },
  get_workspaces = function()
    local list = {}
    for id in pairs(workspaces) do table.insert(list, { id = id, special = false }) end
    return list
  end,
  get_workspace = function(id)
    id = tonumber(id)
    return workspaces[id] ~= nil and { id = id, visible = workspaces[id] } or nil
  end,
  get_windows = function() return {} end,
  get_window = function(selector) return windows[selector:gsub("^address:", "")] end,
  get_workspace_windows = function(id)
    local list = {}
    for _, window in pairs(windows) do
      if window.workspace.id == tonumber(id) then table.insert(list, window) end
    end
    return list
  end,
  dsp = {
    window = {
      move = function(spec) return event("move", spec) end,
      resize = function(spec) return event("resize", spec) end,
      fullscreen = function(spec) return event("fullscreen", spec) end,
      tag = function(spec) return event("tag", spec) end,
    },
    focus = function(spec) return event("focus", spec) end,
  },
}
o = {
  bind = function() end,
  bind_expressions = {},
  workspaces = {
    renumber = function(workspace, id)
      table.insert(renumbers, workspace.id .. ">" .. id)
      workspaces[id], workspaces[workspace.id] = workspaces[workspace.id], nil
      for _, window in pairs(windows) do
        if window.workspace.id == workspace.id then window.workspace = { id = id } end
      end
    end,
  },
}
package.loaded["default.hypr.workspace-modes"] = { has_mode = function(id) return modes[id] == true end }

local M = dofile(module)
assert(next(M) == nil and everest_windows == nil, "the opt-out session acquired window management")

omarchy_macos_desktop = true
M = dofile(module)
M.setup()
assert(everest_windows == M, "the shell cannot reach the window management entry points")

-- Halves and quarters share the margin between them and at the screen's edges.
local gaps = { outer = 10, inner = 10 }
local area = { x = 1920, y = 28, width = 1920, height = 1052 }
local left, right = M.frame(area, "left", gaps), M.frame(area, "right", gaps)
assert(left.x == 1930 and left.y == 38 and left.h == 1032, "the left half lost its margin")
assert(right.x == left.x + left.w + 10 and right.x + right.w == 3830, "the halves do not meet with one gap between them")
assert(math.abs(left.w - right.w) <= 1, "the halves are not even")
local top, bottom_right = M.frame(area, "top", gaps), M.frame(area, "bottom-right", gaps)
assert(top.w == 1900 and bottom_right.x == right.x and bottom_right.y == top.y + top.h + 10 and bottom_right.y + bottom_right.h == 1070, "a quarter is not the corner of the halves")
local fill = M.frame(area, "fill", gaps)
assert(fill.x == 1930 and fill.y == 38 and fill.w == 1900 and fill.h == 1032, "fill does not cover the area within its margin")
assert(M.frame(area, "middle", gaps) == nil, "an unknown zone produced a frame")

-- Tiled windows stay clear of the bar and of a Dock that stays out.
local monitor = { name = "DP-1", x = 1920, y = 0, width = 3840, height = 2160, scale = 2, transform = 0, reserved = { left = 0, top = 28, right = 0, bottom = 0 } }
local plain = M.area(monitor)
assert(plain.x == 1920 and plain.y == 28 and plain.width == 1920 and plain.height == 1052, "the area ignores scale or the bar")
M.dock("DP-1", "bottom", 92, {})()
assert(M.area(monitor).height == 960, "a Dock that stays out was covered")
local opening = { address = "0xd", floating = true, fullscreen = 0, monitor = monitor, at = { x = 2100, y = 400 }, size = { x = 900, y = 620 } }
dispatched = {}
handlers["window.open"](opening)
assert(#dispatched == 2 and dispatched[1].spec.y == 620 and dispatched[2].spec.y == 358, "a window opening under the Dock was not lifted above it")
dispatched = {}
opening.at.y = 100
handlers["window.open"](opening)
assert(#dispatched == 0, "a window already clear of the Dock was moved")
M.dock("DP-1", "bottom", 0, {})()
assert(M.area(monitor).height == 1052, "a hidden Dock still took room")

-- Pair uses the active window first, skipping fullscreen windows.
opening.workspace = { id = 1 }
local second = { address = "0xb", workspace = { id = 1 }, monitor = monitor,
  floating = true, at = { x = 1, y = 2 }, size = { x = 500, y = 400 } }
windows = { [opening.address] = opening, [second.address] = second }
M.tile("pair", opening.address)()
assert(#dispatched == 4 and dispatched[2].spec.x == left.x and dispatched[4].spec.x == right.x, "split missed the second window")
M.tile("restore", second.address)()
assert(dispatched[6].spec.x == 1 and dispatched[6].spec.y == 2, "split lost the previous position")
windows, dispatched = {}, {}

-- App Exposé for a named app goes through Hymission's app filter once the
-- profile found it, and never with a class that could carry other arguments.
local opened = {}
hl.plugin = { hymission = { open = function(args) table.insert(opened, args) end } }
M.expose("org.gnome.Nautilus")()
assert(#opened == 0, "App Exposé opened without Mission Control")
package.loaded["default.hypr.macos"] = { overview_available = true }
M.expose("org.gnome.Nautilus")()
M.expose("foot,forceall")()
assert(#opened == 1 and opened[1] == "forceall,class:org.gnome.Nautilus", "Show All Windows did not filter by the named app alone")

-- Full screen takes the Space to the right, moving the taken ones along, but
-- never one with a layout of its own.
local function set(...)
  local map = {}
  for _, id in ipairs({ ... }) do map[id] = true end
  return map
end
local plan = M.plan_space(1, set(1, 2, 3, 5))
assert(plan.space == 2 and #plan.shifts == 2 and plan.shifts[1].from == 3 and plan.shifts[1].to == 4 and plan.shifts[2].from == 2, "the Spaces after were not moved along from the far end")
assert(#M.plan_space(1, set(1, 3)).shifts == 0, "a free Space to the right was moved anyway")
assert(M.plan_space(10, set(10)) == nil, "full screen left the monitor's block")
assert(M.plan_space(14, set(14, 15, 16, 17, 18, 19, 20)) == nil, "a full block was overrun")
assert(M.plan_space(1, set(1, 2, 3), set(3)) == nil, "a Space with a layout of its own was moved")
local back = M.plan_return({ 3, 4 }, set(1, 3, 4, 6))
assert(#back == 2 and back[1].from == 3 and back[1].to == 2 and back[2].from == 4, "the Spaces did not move back")
assert(#M.plan_return({ 3, 4 }, set(1, 2, 3, 4)) == 0, "a Space moved back onto one still there")
assert(#M.plan_return({ 3, 4 }, set(1, 3, 4), set(3)) == 0, "a Space that took a layout of its own moved back")

-- The round trip through the compositor's events.
local function drain()
  local pending = timers
  timers = {}
  for _, timer in ipairs(pending) do timer() end
end
local function find(kind)
  local found = {}
  for _, value in ipairs(dispatched) do
    if value.kind == kind then table.insert(found, value.spec) end
  end
  return found
end
local function fullscreen(window, mode)
  window.fullscreen = mode
  handlers["window.fullscreen"](window)
  drain()
  -- The compositor carries the window where it was sent.
  for _, move in ipairs(find("move")) do
    if move.window == window then window.workspace = { id = tonumber(move.workspace) } end
    workspaces[tonumber(move.workspace)] = workspaces[tonumber(move.workspace)] or (move.follow == true)
  end
end
-- Hyprland removes a Space once it is empty and out of sight.
local function close(id)
  assert(#hl.get_workspace_windows(id) == 0 and not workspaces[id], "Space " .. id .. " is not empty and hidden")
  workspaces[id] = nil
  handlers["workspace.removed"]({ id = id })
end

workspaces = { [1] = true, [2] = false, [3] = false }
local video = { address = "0xa", fullscreen = 0, workspace = { id = 1 }, tags = {} }
windows = { ["0xa"] = video }
dispatched, renumbers = {}, {}
handlers["window.fullscreen"]({ address = "0xa" })
-- An off-and-on pair, as a move or Mission Control makes, settles where it was.
video.fullscreen = 2
handlers["window.fullscreen"](video)
drain()
assert(table.concat(renumbers, " ") == "3>4 2>3", "the Spaces were not moved along for full screen: " .. table.concat(renumbers, " "))
local moves = find("move")
assert(#moves == 1 and moves[1].workspace == "2" and moves[1].follow == true and moves[1].window == video, "the window did not go to the Space to the right")
video.workspace = { id = 2 }
workspaces = { [1] = false, [2] = true, [3] = false, [4] = false }

dispatched, renumbers = {}, {}
handlers["window.move_to_workspace"](video, { id = 2 })
fullscreen(video, 0)
moves = find("move")
assert(#moves == 1 and moves[1].workspace == "1" and moves[1].follow == true, "leaving full screen did not bring the window back")
assert(#renumbers == 0, "the Spaces moved back before the full-screen one had gone")
workspaces[1], workspaces[2] = true, false
close(2)
assert(table.concat(renumbers, " ") == "3>2 4>3", "the Spaces did not move back once it had gone: " .. table.concat(renumbers, " "))

-- Two apps from the same Space: foot goes full screen from 1 to 2, then
-- Chromium from 1, which moves foot's Space to 3. foot leaving full screen
-- must empty its own Space, not Chromium's.
workspaces = { [1] = true }
local foot = { address = "0xf", fullscreen = 0, workspace = { id = 1 }, tags = {} }
local chromium = { address = "0xc", fullscreen = 0, workspace = { id = 1 }, tags = {} }
windows = { ["0xf"] = foot, ["0xc"] = chromium }
dispatched, renumbers = {}, {}
fullscreen(foot, 2)
assert(foot.workspace.id == 2, "foot did not get a Space of its own")
workspaces[1], workspaces[2] = false, true
dispatched = {}
workspaces[1], workspaces[2] = true, false
fullscreen(chromium, 2)
assert(table.concat(renumbers, " ") == "2>3" and foot.workspace.id == 3 and chromium.workspace.id == 2, "Chromium's Space did not move foot's along")
workspaces[2], workspaces[1], workspaces[3] = false, false, true

dispatched, renumbers = {}, {}
fullscreen(foot, 0)
moves = find("move")
assert(#moves == 1 and moves[1].window == foot and moves[1].workspace == "1" and moves[1].follow == true, "foot's way back moved another window or went elsewhere")
assert(chromium.workspace.id == 2, "Chromium was moved out of its Space")
workspaces[3], workspaces[1] = false, true
close(3)
assert(#renumbers == 0, "a Space moved back for a Space that never moved it")

-- Chromium leaves full screen while another Space is showing: it goes home
-- without pulling the view along.
dispatched, renumbers = {}, {}
fullscreen(chromium, 0)
moves = find("move")
assert(#moves == 1 and moves[1].window == chromium and moves[1].workspace == "1" and moves[1].follow == false, "leaving full screen out of sight moved the view")
assert(#find("focus") == 0, "leaving full screen out of sight focused another Space")
LUA
then
  fail "Halves, quarters and full-screen Spaces lay out and move Spaces as on a Mac"
fi
pass "Halves, quarters and full-screen Spaces lay out and move Spaces as on a Mac"


# Start with a saved mapping, including an unassigned chord and a bad rectangle.
cat > "$config/omarchy/window-layouts.json" <<'JSON'
{"left":{"key":"CTRL + ALT + Y","box":[0,0,8,12]},"right":{"key":"","box":[9,0,3,12]}}
JSON
if ! lua - "$ROOT" <<'LUA'
package.path = arg[1] .. "/?.lua;" .. package.path
omarchy_macos_desktop = true
local keys = {}
o = { bind = function(key, _, action) keys[key] = action end, bind_expressions = {} }
hl = { on = function() end, get_windows = function() return {} end }
local M = require("default.hypr.macos-windows")
M.setup()
assert(keys["CTRL + ALT + Y"] and not keys["SUPER + CTRL + ALT + LEFT"] and not keys["SUPER + CTRL + ALT + RIGHT"])
local area, gaps = { x = 0, y = 0, width = 1200, height = 720 }, { outer = 0, inner = 0 }
assert(M.frame(area, "left", gaps).w == 800 and M.frame(area, "right", gaps).w == 600)
LUA
then
  fail "a new session reads saved window shortcuts and validates regions"
fi
pass "a new session reads saved window shortcuts and validates regions"
