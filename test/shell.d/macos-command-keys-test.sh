#!/bin/bash

source "$(dirname "${BASH_SOURCE[0]}")/base-test.sh"
require_command lua

if ! lua - "$ROOT" <<'LUA'
local root = arg[1]
local profile = root .. "/default/hypr/macos-keys.lua"
local bindings, events, timers = {}, {}, {}
local active, windows = nil, {}
local function event(kind, spec)
  return { kind = kind, spec = spec }
end
hl = {
  get_active_window = function() return active end,
  get_windows = function() return windows end,
  get_workspace_windows = function() return windows end,
  dispatch = function(value) table.insert(events, value) end,
  timer = function(callback) table.insert(timers, callback) end,
  exec_cmd = function(command) table.insert(events, event("exec", command)) end,
  unbind = function(chord) bindings[chord] = nil end,
  dsp = {
    send_key_state = function(spec) return event("key", spec) end,
    focus = function(spec) return event("focus", spec) end,
    window = {
      close = function(spec) return event("close", spec) end,
      alter_zorder = function(spec) return event("raise", spec) end,
      float = function() end,
      move = function() end,
    },
    workspace = { toggle_special = function() end },
  },
}
o = {
  rebind = function(chord, description, callback) bindings[chord] = callback end,
  bind = function(chord, description, callback) bindings[chord] = callback end,
  launch_terminal = function() return function() table.insert(events, event("terminal", active)) end end,
  workspaces = { move_window = function(slot) return function() table.insert(events, event("move", slot)) end end },
}
local function reset() events, timers = {}, {} end
local function press(chord)
  reset()
  assert(type(bindings[chord]) == "function", "missing Command chord: " .. chord)
  bindings[chord]()
end
dofile(profile)
assert(next(bindings) == nil, "the opt-out session acquired Command bindings")
omarchy_macos_desktop = true
dofile(profile)

active = { address = "0x1", class = "browser", tags = {}, workspace = { id = 1 }, stable_id = "1" }
for _, key in ipairs({ "W", "N", "T", "S", "O", "P", "F", "Z", "R", "L", "comma" }) do
  press("SUPER + " .. key)
  assert(#events == 1 and events[1].kind == "key" and events[1].spec.mods == "CTRL" and events[1].spec.key == key and events[1].spec.state == "down", "GUI Command shortcut did not send its Control press: " .. key)
  assert(#timers == 1, "the synthetic key has no release")
  timers[1]()
  assert(#events == 2 and events[2].spec.state == "up", "the synthetic key was left held")
end
-- Moving windows leaves Super+Shift+digit without taking the screenshot chords.
-- They still take one while the shell and its picker are not running.
assert(bindings["SUPER + SHIFT + code:12"] == "omarchy-shell everest.screenshot take screen file || omarchy-capture-screenshot fullscreen", "Command+Shift+3 lost its screenshot")
assert(bindings["SUPER + SHIFT + code:13"] == "omarchy-shell everest.screenshot take selection file || omarchy-capture-screenshot smart", "Command+Shift+4 lost its screenshot")
press("CTRL + SHIFT + code:12")
assert(events[1].kind == "move" and events[1].spec == 3, "Ctrl+Shift+3 does not move the window to Space 3")
press("SUPER + SHIFT + Z")
assert(events[1].spec.mods == "CTRL SHIFT" and events[1].spec.key == "Z", "redo lost Shift")

active.tags = { "terminal*" }
for _, key in ipairs({ "T", "S", "O", "P", "F", "Z", "R", "L", "comma", "SHIFT + Z" }) do
  press("SUPER + " .. key)
  assert(#events == 0 and #timers == 0, "Command sent a control character to a terminal: " .. key)
end
press("SUPER + W")
assert(#events == 1 and events[1].kind == "close" and events[1].spec.window == active, "terminal Command+W did not close its own window")
press("SUPER + N")
assert(#events == 1 and events[1].kind == "terminal", "terminal Command+N did not use the directory-aware launcher")

local second = { address = "0x2", class = "browser", workspace = { id = 1 }, stable_id = "2" }
local third = { address = "0x3", class = "browser", workspace = { id = 1 }, stable_id = "a" }
local minimized = { address = "0x4", class = "browser", workspace = { id = -1 }, stable_id = "b" }
local other = { address = "0x5", class = "editor", workspace = { id = 1 }, stable_id = "3" }
windows = { third, other, second, active, minimized }
press("SUPER + Q")
assert(#events == 4, "quit did not include every application window")
for _, value in ipairs(events) do
  assert(value.kind == "close" and value.spec.window.class == "browser", "quit affected another application")
end
windows = { third, other, second, active }
press("SUPER + code:49")
assert(events[1].kind == "focus" and events[1].spec.window == second and events[2].kind == "raise", "window cycle ignored creation order or failed to raise")
press("SUPER + SHIFT + code:49")
assert(events[1].spec.window == third, "reverse application cycle did not wrap")
active = nil
press("SUPER + Q")
assert(#events == 0, "quit without an active application closed windows")
press("SUPER + comma")
assert(#events == 1 and events[1].kind == "exec" and events[1].spec == "omarchy-shell everest.settings open", "Command+comma on the desktop did not open System Settings")
LUA
then
  fail "Command keys reach GUI apps, protect terminal jobs, and target the active application"
fi
pass "Command keys reach GUI apps, protect terminal jobs, and target the active application"
