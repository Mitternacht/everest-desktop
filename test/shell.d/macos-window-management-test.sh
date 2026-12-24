#!/bin/bash

source "$(dirname "${BASH_SOURCE[0]}")/base-test.sh"
require_command lua

if ! lua - "$ROOT" <<'LUA'
local root = arg[1]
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

-- The same half again steps through its shares, and any other key starts over
-- at half.
assert(M.next_share("left", nil, nil) == 1 / 2 and M.next_share("left", "left", 1 / 2) == 2 / 3, "the first press is not a half, or the second not two thirds")
assert(M.next_share("left", "left", 2 / 3) == 1 / 3 and M.next_share("left", "left", 1 / 3) == 1 / 2, "the shares do not come round again")
assert(M.next_share("right", "left", 2 / 3) == 1 / 2 and M.next_share("fill", "fill", 1 / 2) == 1 / 2, "another zone did not start at half")
local wide, narrow = M.frame(area, "left", gaps, 2 / 3), M.frame(area, "right", gaps, 1 / 3)
assert(wide.x == 1930 and narrow.x == wide.x + wide.w + 10 and narrow.x + narrow.w == 3830, "two thirds and a third do not fill the screen together")
assert(math.abs(wide.w - 2 * narrow.w) <= 12, "the shares are not thirds")

-- Where a window stands is read off its frame, and taking it to a display of
-- another size keeps its zone and share, and the size it returns to fits.
local small = { name = "DP-2", x = 3840, y = 0, width = 1280, height = 800, scale = 1, transform = 0, reserved = { left = 0, top = 28, right = 0, bottom = 0 } }
local spot = M.frame(M.area(monitor), "right", gaps, 2 / 3)
local travels = { address = "0xe", floating = true, fullscreen = 0, monitor = monitor, at = { x = 2000, y = 100 }, size = { x = 1500, y = 900 } }
windows["0xe"] = travels
-- Tiled from its own size, as a first press would.
M.tile("right", "0xe")()
travels.at, travels.size = { x = spot.x, y = spot.y }, { x = spot.w, y = spot.h }
local zone, share = M.zone_of(travels)
assert(zone == "right" and share == 2 / 3, "the zone and share of a tiled window were not recognised")
dispatched = {}
M.cross(travels, function() travels.monitor = small end)
spot = M.frame(M.area(small), "right", gaps, 2 / 3)
assert(dispatched[1].spec.x == spot.w and dispatched[1].spec.y == spot.h and dispatched[2].spec.x == spot.x, "a tiled window lost its zone on the other display")
dispatched = {}
M.tile("restore", "0xe")()
assert(dispatched[1].spec.x == 1260 and dispatched[1].spec.y == 752 and dispatched[2].spec.x == 3850, "Return to Previous Size sent the window back to the display it left, or did not fit it")
dispatched = {}
M.cross(travels, function() end)
assert(#dispatched == 0, "a window that stayed on its display was moved")
-- An application that refuses the size there keeps to the zone's own edge.
timers = {}
spot = M.frame(M.area(monitor), "right", gaps)
travels.monitor, travels.at, travels.size = monitor, { x = spot.x, y = spot.y }, { x = spot.w, y = spot.h }
M.cross(travels, function() travels.monitor = small end)
spot = M.frame(M.area(small), "right", gaps)
travels.size = { x = 900, y = spot.h }
travels.at = { x = spot.x - (900 - spot.w) / 2, y = spot.y }
dispatched = {}
timers[1]()
assert(#dispatched == 2 and dispatched[2].spec.x == spot.x + spot.w - 900, "a window too wide for its half of the other display hung over the display's edge")
timers = {}
windows["0xe"] = nil

-- Window control: where the keys take a window and which Space they lead to.
o.workspaces.move_window_to_monitor = function() return function() end end
local C = dofile(root .. "/default/hypr/macos-window-control.lua")
local function box(x, y, w, h) return { x = x, y = y, w = w, h = h } end

assert(C.nudged(box(2000, 100, 400, 300), area, "left", 10).x == 1960, "a step to the left is not a step")
assert(C.nudged(box(1950, 100, 400, 300), area, "left", 10).x == 1930, "a window did not stop at the margin")
assert(C.nudged(box(1900, 100, 400, 300), area, "left", 10).x == 1900, "a window beyond the margin was pulled back")
assert(C.nudged(box(1950, 100, 400, 300), area, "left", 10, true).x == 1910, "a window stopped at an edge another display lies beyond")

local sized = C.resized(box(2000, 100, 400, 300), area, "right", 10)
assert(sized.x == 2000 and sized.w == 440, "a window in the open did not grow to the right")
sized = C.resized(box(3430, 100, 400, 300), area, "right", 10)
assert(sized.x == 3390 and sized.x + sized.w == 3830, "a window against the right edge did not grow to the left")
sized = C.resized(box(3430, 100, 400, 300), area, "left", 10)
assert(sized.x == 3470 and sized.x + sized.w == 3830, "a window against the right edge left it as it shrank")
sized = C.resized(box(2000, 100, 260, 300), area, "left", 10)
assert(sized.w == 240, "a window shrank below the least size")
assert(C.resized(box(2000, 100, 200, 300), area, "left", 10).w == 200, "a window already smaller than that was made larger")

assert(C.beside(3, { 1, 3, 6 }, 1, 1, 10, true) == 6 and C.beside(3, { 1, 3, 6 }, -1, 1, 10, true) == 1, "the next Space is not the nearest one")
assert(C.beside(6, { 1, 3, 6 }, 1, 1, 10, true) == 7, "there is no way past the last Space")
assert(C.beside(6, { 1, 3, 6 }, 1, 1, 10, false) == nil, "an empty Space led to another empty one")
assert(C.beside(10, { 10 }, 1, 1, 10, true) == nil and C.beside(11, { 11 }, -1, 11, 20, true) == nil, "a step left the display's own Spaces")
assert(C.fresh({ 11, 13 }, 11, 20) == 14 and C.fresh({ 11, 12, 20 }, 11, 20) == 13, "a new Space did not come after the last, or in the first gap")
assert(C.fresh({ 1, 2, 3 }, 1, 3) == nil, "a new Space was made where none is free")

-- An application that stays larger than it was asked to be: the compositor
-- gives it its least size around the middle, and it goes back to its edge.
local put = M.held(box(1000, 100, 860, 600), box(980, 100, 900, 600), {})
assert(put.x == 1000 and put.w == 900, "a window that refused a size did not keep its left edge")
put = M.held(box(1000, 100, 860, 600), box(980, 100, 900, 600), { x = true })
assert(put.x == 960 and put.x + put.w == 1860, "a window that refused a size did not keep its right edge")
assert(M.held(box(1000, 100, 860, 600), box(1000, 100, 860, 600), {}) == nil, "a window that took its size was moved")
assert(M.held(box(1000, 100, 860, 600), box(1400, 300, 900, 600), {}) == nil, "a window that was moved since was pulled back")
sized = C.resized(box(2000, 100, 900, 600), area, "left", 10, { w = 900 })
assert(sized.x == 2000 and sized.w == 900, "a window was asked again for less than it takes")

-- No window is taken into a full-screen window's Space: closing the Space
-- beside it goes further, or does nothing.
local desk = { name = "DP-1", active_workspace = { id = 2 } }
hl.get_active_monitor = function() return desk end
hl.get_active_window = function() return nil end
hl.get_workspaces = function()
  local list = {}
  for id in pairs(workspaces) do table.insert(list, { id = id, special = false, windows = 1, monitor = desk }) end
  return list
end
o.workspaces.workspace_id = function(_, slot) return slot end
local note = { address = "0x1", fullscreen = 0, workspace = { id = 2 }, tags = {} }
local film = { address = "0x2", fullscreen = 2, workspace = { id = 3 }, tags = {} }
local mail = { address = "0x3", fullscreen = 0, workspace = { id = 4 }, tags = {} }
windows = { ["0x1"] = note, ["0x2"] = film, ["0x3"] = mail }
workspaces = { [2] = true, [3] = false, [4] = false }
dispatched = {}
C.close_space()()
moves = find("move")
assert(#moves == 1 and moves[1].window == note and moves[1].workspace == "4", "a closed Space's window did not pass over the full-screen one")
windows["0x3"], workspaces[4] = nil, nil
dispatched = {}
C.close_space()()
assert(#dispatched == 0, "a Space with only a full-screen one beside it was closed")
assert(C.beside(2, { 2, 3 }, 1, 1, 10, true, { [3] = true }) == 4, "a window was not taken past the full-screen Space")

-- The mode as the compositor runs it: its binds, and which of them a key runs,
-- after Hyprland's keybinds/Bind.cpp and Manager.cpp.
local submap, defining, binds, mode, layers = "", "", {}, {}, {}
local MODIFIERS = { super = "SUPER", ctrl = "CTRL", alt = "ALT", shift = "SHIFT" }
local KEYS = {
  Super_L = { code = 133, modifier = "SUPER" }, Super_R = { code = 134, modifier = "SUPER" }, Control_L = { code = 37, modifier = "CTRL" },
  E = { code = 26 }, L = { code = 46 }, W = { code = 25 }, Y = { code = 52 }, Left = { code = 113 },
}
for name, key in pairs(KEYS) do key.name = name:lower() end
hl.unbind = function() end
hl.bind = function(keys, run, options)
  options = options or {}
  if defining ~= "" then mode[keys] = { run = run, options = options } end
  local bind = { submap = defining, modifiers = {}, run = run, options = options }
  for part in keys:lower():gmatch("[^%s+]+") do
    if MODIFIERS[part] then bind.modifiers[MODIFIERS[part]] = true else bind.key = part end
  end
  for _, key in pairs(KEYS) do bind.sided = bind.sided or (key.modifier and bind.key == key.name) end
  table.insert(binds, bind)
end
hl.define_submap = function(name, define) defining = name; define(); defining = "" end
hl.get_current_submap = function() return submap end
hl.get_layers = function() return layers end
hl.dsp.submap = function(name) return function() submap = name == "reset" and "" or name end end
hl.dispatch = function(value) if type(value) == "function" then value() else table.insert(dispatched, value) end end
hl.get_cursor_pos = function() end
hl.dsp.window = setmetatable(hl.dsp.window, { __index = function(_, kind) return function(spec) return event(kind, spec) end end })

local held, shadowed = {}, {}
local function is(bind, key) return bind.key == key.name or bind.key == "code:" .. key.code end
hl.is_key_down = function(wanted)
  for _, input in ipairs(held) do
    if input.key.code == wanted or input.key.name == tostring(wanted):lower() then return true end
  end
  return false
end
local function modifiers()
  local list = {}
  for _, input in ipairs(held) do if input.key.modifier then list[input.key.modifier] = true end end
  return list
end
-- "partly" keeps the catchall from a key without running anything.
local function matches(bind, input, pressed)
  if not bind.options.submap_universal and bind.submap ~= input.submap then return end
  if not bind.options.ignore_mods then
    local now = pressed and modifiers() or input.modifiers
    for _, modifier in pairs(MODIFIERS) do
      if (bind.modifiers[modifier] or false) ~= (now[modifier] or modifier == input.key.modifier) then return end
    end
  end
  if not is(bind, input.key) then return end
  if bind.sided then
    for _, other in ipairs(held) do if not other.key.modifier then return "partly" end end
  end
  if bind.options.release then return pressed and "partly" or "fully" end
  return pressed and "fully" or nil
end
local function shadow(but)
  shadowed = {}
  for _, bind in ipairs(binds) do
    for _, input in ipairs(held) do
      if input ~= but and not bind.options.transparent and matches(bind, input, not bind.options.release) == "fully" then shadowed[bind] = true end
    end
  end
end
local function handle(input, pressed)
  local found, hits, consumed = false, {}, false
  for _, bind in ipairs(binds) do
    local match = not shadowed[bind] and matches(bind, input, pressed)
    found = found or match
    if match == "fully" then table.insert(hits, bind) end
  end
  if not found and pressed then
    for _, bind in ipairs(binds) do if bind.key == "catchall" and bind.submap == input.submap then table.insert(hits, bind) end end
  end
  for _, bind in ipairs(hits) do
    bind.run()
    consumed = consumed or not bind.options.non_consuming
  end
  return consumed
end
local function down(name)
  local input = { key = KEYS[name], submap = submap, modifiers = modifiers() }
  table.insert(held, input)
  if handle(input, true) then shadow(input) end
end
local function up(name)
  for index, input in ipairs(held) do
    if input.key == KEYS[name] then
      handle(input, false)
      table.remove(held, index)
      return shadow()
    end
  end
end

o.bind = function() end
o.rebind = function(keys, _, run) if type(run) == "function" then hl.bind(keys, run) end end
o.workspaces.focus = function() return function() end end
o.workspaces.move_window = o.workspaces.focus
C.setup()
local ran = {}
for keys in pairs({ ["SUPER + W"] = true, ["SUPER + CTRL + L"] = true }) do hl.bind(keys, function() ran[keys] = (ran[keys] or 0) + 1 end) end

local toggle = C.mode()
toggle()
assert(submap ~= "", "window control did not begin")
for _, input in ipairs({ "mouse:272", "mouse:274", "mouse_up", "mouse_down" }) do
  assert(mode[input] and mode[input].options.non_consuming and mode[input].options.ignore_mods, input .. " does not reach the applications in the mode")
end
C.leave()

-- Every shortcut works at once from the mode, and leaves the next Super+E its
-- meaning, in whatever order its keys come and go: with either Super, the one
-- that Super+E was pressed with too, and with a key of the mode still held.
local function orders(list)
  if #list < 2 then return { list } end
  local all = {}
  for index, first in ipairs(list) do
    local rest = { table.unpack(list) }
    table.remove(rest, index)
    for _, order in ipairs(orders(rest)) do table.insert(all, { first, table.unpack(order) }) end
  end
  return all
end
local function each(list, act) for _, name in ipairs(list) do act(name) end end
local function control(super) each({ super, "E" }, down); each({ "E", super }, up) end
for _, super in ipairs({ "Super_L", "Super_R" }) do
  for keys, chord in pairs({ ["SUPER + W"] = { { super }, "W" }, ["SUPER + CTRL + L"] = { { super, "Control_L" }, "L" } }) do
    for _, pressed in ipairs(orders(chord[1])) do
      for _, released in ipairs(orders({ chord[2], table.unpack(chord[1]) })) do
        for _, kept in ipairs({ "none", "Left", "Y", "Super" }) do
          local case = keys .. ": " .. table.concat(pressed, ", ") .. " down, " .. table.concat(released, ", ") .. " up, " .. kept .. " held before"
          ran = {}
          if kept == "Super" then
            each({ super, "E" }, down)
            up("E")
          else
            control(super)
            assert(submap ~= "", "Super+E did not begin the mode")
            if kept ~= "none" then down(kept) end
          end
          each(pressed, function(name) if name ~= super or kept ~= "Super" then down(name) end end)
          down(chord[2])
          assert(ran[keys] == 1, case .. ": the shortcut did not work")
          each(released, up)
          if kept ~= "none" and kept ~= "Super" then up(kept) end
          assert((submap ~= "") == (kept == "Super"), case .. ": the mode was left or kept wrongly")
          control(super)
          assert((submap == "") == (kept == "Super"), case .. ": the next Super+E did the wrong thing")
          C.leave()
        end
      end
    end
  end
  for _, released in ipairs(orders({ super, "E" })) do
    each({ super, "E" }, down)
    each(released, up)
    assert(submap ~= "", "Super+E did not begin the mode")
    each({ super, "E" }, down)
    each(released, up)
    assert(submap == "", "Super+E did not leave the mode")
  end
  -- Again without letting Super go.
  each({ super, "E" }, down)
  up("E")
  down("E")
  each({ "E", super }, up)
  assert(submap == "", "a second E with the same Super did not leave the mode")
end
-- And from the keybindings menu, where no Super is pressed for it.
control("Super_L")
each({ "Super_L", "W" }, down)
each({ "Super_L", "W" }, up)
toggle()
assert(submap ~= "", "the menu did not begin the mode after a shortcut had ended it")

-- What asks for the keyboard gets the keys, whether it opens so or asks later.
dispatched = {}
layers = { { mapped = true, keyboard_interactivity = 1 } }
local passed = mode["X"].run()
assert(submap == "" and passed and passed.pass_event and #dispatched == 0, "a letter for a password prompt worked the windows")
layers = {}
toggle()
handlers["layer.opened"]({ keyboard_interactivity = 0 })
assert(submap ~= "", "a notification ended the mode")
handlers["layer.opened"]({ keyboard_interactivity = 1 })
assert(submap == "", "a password prompt did not end the mode")
LUA
then
  fail "Halves, quarters and full-screen Spaces lay out and move Spaces as on a Mac"
fi
pass "Halves, quarters and full-screen Spaces lay out and move Spaces as on a Mac"

# In a mode the compositor runs only the mode's own binds and those marked for
# every submap. Without that mark a closed lid would not lock the laptop.
if ! HOME="$(mktemp -d)" OMARCHY_PATH="$ROOT" lua - <<'LUA'
package.path = os.getenv("OMARCHY_PATH") .. "/?.lua;" .. package.path
local anywhere = {}
hl = setmetatable({
  dsp = setmetatable({}, { __index = function() return function() return {} end end }),
  bind = function(keys, _, options)
    if options.locked then anywhere[keys] = options.submap_universal == true end
  end,
}, { __index = function() return function() return {} end end })
omarchy_macos_desktop = true
require("default.hypr.helpers")
require("default.hypr.bindings.media")
require("default.hypr.bindings.utilities")
assert(anywhere["switch:on:Lid Switch"] ~= nil and anywhere["XF86AudioMute"] ~= nil, "the lid or the volume keys are no longer bound for the lock screen")
for keys, works in pairs(anywhere) do assert(works, keys .. " does nothing while window control is on") end
LUA
then
  fail "The lid and the hardware keys work while window control is on"
fi
pass "The lid and the hardware keys work while window control is on"
