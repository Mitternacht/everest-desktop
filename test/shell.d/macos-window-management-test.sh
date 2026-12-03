#!/bin/bash

source "$(dirname "${BASH_SOURCE[0]}")/base-test.sh"
require_command lua

if ! lua - "$ROOT" <<'LUA'
local root = arg[1]
local module = root .. "/default/hypr/macos-windows.lua"

local dispatched, handlers, timers, bindings = {}, {}, {}, {}
local workspaces, windows = {}, {}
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
  get_workspace = function(id) return workspaces[tonumber(id)] and { id = tonumber(id) } or nil end,
  get_windows = function() return {} end,
  get_window = function(selector) return windows[selector:gsub("^address:", "")] end,
  get_workspace_windows = function() return {} end,
  dsp = {
    window = {
      move = function(spec) return event("move", spec) end,
      resize = function(spec) return event("resize", spec) end,
      fullscreen = function(spec) return event("fullscreen", spec) end,
      tag = function(spec) return event("tag", spec) end,
    },
    workspace = { change_id = function(spec) return event("renumber", spec) end },
    focus = function(spec) return event("focus", spec) end,
  },
}
o = { bind = function(chord, description, fn) bindings[chord] = fn end, bind_expressions = {} }

local M = dofile(module)
assert(next(M) == nil and everest_windows == nil, "the opt-out session acquired window management")

omarchy_macos_desktop = true
M = dofile(module)
M.setup({})
assert(everest_windows == M, "the shell cannot reach the window management entry points")
assert(bindings["SUPER + CTRL + ALT + LEFT"] and bindings["SUPER + CTRL + ALT + K"], "halves and quarters have no chords")
assert(not bindings["ALT + F3"], "App Exposé was bound without Mission Control")

-- App Exposé opens through Hymission's app filter, for the focused app or a
-- named one, and never with a class that could carry other arguments.
local opened, toggled, gestures = {}, {}, {}
M.setup({ overview = {
  open = function(args) table.insert(opened, args) end,
  toggle = function(args) table.insert(toggled, args) end,
  gesture = function(spec) table.insert(gestures, spec) end,
} })
bindings["ALT + F3"]()
assert(toggled[1] == "forceall,activeapp", "App Exposé does not show the focused app on every Space")
assert(#gestures == 1 and gestures[1].fingers == 4 and gestures[1].direction == "down" and gestures[1].args == "forceall,activeapp", "App Exposé has no four-finger swipe down")
M.expose("org.gnome.Nautilus")()
M.expose("foot,forceall")()
assert(#opened == 1 and opened[1] == "forceall,class:org.gnome.Nautilus", "Show All Windows did not filter by the named app alone")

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
M.dock("DP-1", "bottom", 0, {})()
assert(M.area(monitor).height == 1052, "a hidden Dock still took room")

-- Full screen takes the Space to the right, moving the taken ones along.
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
local back = M.plan_return({ 3, 4 }, set(1, 3, 4, 6))
assert(#back == 2 and back[1].from == 3 and back[1].to == 2 and back[2].from == 4, "the Spaces did not move back")
assert(#M.plan_return({ 3, 4 }, set(1, 2, 3, 4)) == 0, "a Space moved back onto one still there")

-- The whole round trip, through the compositor's events.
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

workspaces = set(1, 2, 3)
local video = { address = "0xa", fullscreen = 2, workspace = { id = 1, special = false }, tags = {} }
windows["0xa"] = video
dispatched = {}
handlers["window.fullscreen"](video)
-- An off-and-on pair, as a move or Mission Control makes, settles where it was.
video.fullscreen = 0
handlers["window.fullscreen"](video)
video.fullscreen = 2
drain()
local renumbered = find("renumber")
assert(#renumbered == 2 and renumbered[1].workspace == "3" and renumbered[1].id == 4 and renumbered[2].workspace == "2" and renumbered[2].id == 3, "the Spaces were not moved along for full screen")
local moves = find("move")
assert(#moves == 1 and moves[1].workspace == "2" and moves[1].follow == true and moves[1].window == video, "the window did not go to the Space to the right")

workspaces = set(1, 2, 3, 4)
video.workspace = { id = 2, special = false }
dispatched = {}
handlers["window.move_to_workspace"](video, { id = 2 })
video.fullscreen = 0
handlers["window.fullscreen"](video)
drain()
moves = find("move")
assert(#moves == 1 and moves[1].workspace == "1" and moves[1].follow == true, "leaving full screen did not bring the window back")
assert(#find("renumber") == 0, "the Spaces moved back before the full-screen one had gone")
workspaces = set(1, 3, 4)
handlers["workspace.removed"]({ id = 2 })
renumbered = find("renumber")
assert(#renumbered == 2 and renumbered[1].workspace == "3" and renumbered[1].id == 2 and renumbered[2].workspace == "4" and renumbered[2].id == 3, "the Spaces did not move back once it had gone")
LUA
then
  fail "Halves, quarters and full-screen Spaces lay out and move Spaces as on a Mac"
fi
pass "Halves, quarters and full-screen Spaces lay out and move Spaces as on a Mac"
