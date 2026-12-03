#!/bin/bash

# everest_actions: the compositor module against a stand-in compositor, the
# shell's model, and the two places that quote caller text into Lua the
# compositor evaluates.

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

require_command lua
require_command node
require_command python3

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

cat >"$WORK/compositor.lua" <<'LUA'
local root = os.getenv("OMARCHY_PATH")
package.path = root .. "/?.lua;" .. package.path

-- A stand-in compositor: dispatches change the windows the way Hyprland would.
local monitor = { name = "eDP-1", x = 0, y = 0, width = 2560, height = 1600, scale = 1.6, transform = 0,
  reserved = { top = 28, bottom = 0, left = 0, right = 0 }, focused = true }
local function space(id) return { id = id, name = tostring(id), special = false, monitor = monitor } end
local spaces = { [1] = space(1), [2] = space(2) }
monitor.active_workspace = spaces[1]
local minimized_space = { id = -97, name = "special:minimized", special = true, monitor = monitor }

local function window(address, class, ws)
  return { address = address, class = class, title = class, workspace = ws, monitor = monitor, tags = {}, mapped = true,
    floating = true, fullscreen = 0, stable_id = 402653185, at = { x = 10, y = 40 }, size = { x = 800, y = 600 } }
end
local windows = { window("0xaa", "foot", spaces[1]), window("0xbb", "chromium", spaces[1]) }
local active = windows[1]
local executed, dispatched = {}, 0

local function target(spec)
  local address = tostring(spec.window or ""):match("^address:(.+)$")
  for _, w in ipairs(windows) do
    if w.address == address then return w end
  end
end

local dsp = setmetatable({ window = {} }, { __index = function(_, name)
  return function(spec) return { name = name, spec = spec } end
end })
for _, name in ipairs({ "close", "float", "fullscreen", "move", "resize", "tag", "center", "alter_zorder" }) do
  dsp.window[name] = function(spec) return { name = "window." .. name, spec = spec } end
end

hl = {
  dsp = dsp,
  get_windows = function() return windows end,
  get_window = function(selector) return target({ window = selector }) end,
  get_active_window = function() return active end,
  get_active_monitor = function() return monitor end,
  get_monitors = function() return { monitor } end,
  get_workspaces = function() return { spaces[2], spaces[1] } end,
  get_workspace = function(id) return spaces[tonumber(id)] end,
  exec_cmd = function(command) table.insert(executed, command) end,
  dispatch = function(d)
    dispatched = dispatched + 1
    local w = d.spec and target(d.spec)
    if d.name == "window.tag" then
      local sign, tag = d.spec.tag:sub(1, 1), d.spec.tag:sub(2)
      if sign == "+" then
        table.insert(w.tags, tag)
      else
        for i = #w.tags, 1, -1 do
          if w.tags[i] == tag then table.remove(w.tags, i) end
        end
      end
    elseif d.name == "window.move" and d.spec.workspace then
      w.workspace = d.spec.workspace == "special:minimized" and minimized_space or spaces[tonumber(d.spec.workspace)]
    elseif d.name == "window.move" then
      w.at = { x = d.spec.x, y = d.spec.y }
    elseif d.name == "window.resize" then
      w.size = { x = d.spec.x, y = d.spec.y }
    elseif d.name == "focus" and d.spec.workspace then
      monitor.active_workspace = spaces[tonumber(d.spec.workspace)]
    elseif d.name == "focus" then
      active = w
    end
    return { ok = true }
  end,
}

local actions = require("default.hypr.everest-actions")
local json = actions.json

local function check(ok, message)
  if not ok then
    io.stderr:write("not ok - " .. message .. "\n")
    os.exit(1)
  end
  print("ok - " .. message)
end
local function ok(name, args)
  local answer = actions.run(name, args)
  if not answer.ok then
    check(false, name .. " runs: " .. json.encode(answer))
  end
  return answer.result
end
local function refused(name, args, code, message)
  local answer = actions.run(name, args)
  local matched = not answer.ok and answer.error.code == code
  check(matched, matched and message or message .. ": " .. json.encode(answer))
end

-- Every compositor action in the catalog is implemented here.
local missing = {}
for _, spec in ipairs(json.decode(actions.list()).actions) do
  if spec.owner == "compositor" and not actions.handlers[spec.name] then
    table.insert(missing, spec.name)
  end
end
check(#missing == 0, "the compositor implements every compositor action " .. table.concat(missing, " "))

-- Dynamic tags from the compositor carry a trailing "*"; the minimized-from
-- tag has to be read back, or restore lands on whatever Space is in front.
windows[1].tags = { "omarchy-floating-workspace", "omarchy-titlebar*" }
local result = ok("windows.minimize", { window = "0xaa" })
check(result.minimized and result.minimized_from == 1, "a minimized window remembers its Space")
monitor.active_workspace = spaces[2]
result = ok("windows.restore", { window = "0xaa" })
check(not result.minimized and result.space == 1, "restore returns it to that Space, not the one in front")
check(#windows[1].tags == 2, "restore forgets the minimized-from tag")

-- Tiles share the usable area below the bar with one gap between them.
local left = ok("windows.tile", { window = "0xaa", region = "left" }).area
local right = ok("windows.tile", { window = "0xbb", region = "right" }).area
check(left.y == 36 and left.height == 1000 - 28 - 16, "a tile sits below the bar")
check(right.x == left.x + left.width + 8 and right.x + right.width == 1600 - 8, "halves meet with a gap and fill the width")

result = ok("windows.list", {})
check(#result == 2 and result[1].stable_id == "18000001", "window stable ids are given in the hex grim -T takes")

-- Arguments: refused before anything happens.
local before = dispatched
refused("windows.tile", { region = "middle" }, "invalid_args", "an unknown region is refused")
refused("windows.close", {}, "invalid_args", "closing needs the window named")
refused("windows.focus", { window = "title:foot" }, "invalid_args", "only window ids are selectors")
refused("windows.focus", { window = "0xdead" }, "not_found", "a window that is gone is not found")
refused("windows.move", { space = 1.5 }, "invalid_args", "a fractional Space is refused")
refused("windows.list", "[1", "invalid_args", "broken JSON arguments are refused")
refused("windows.screenshot", {}, "host_only", "screenshots are left to the caller's process")
check(dispatched == before, "refused calls dispatch nothing")

-- Shell actions are handed to the shell as one quoted argument.
ok("panels.open", [[{"panel": "it's; rm -rf ~"}]])
local quoted = executed[1] == [[omarchy-shell -q everest.actions call 'panels.open' '{"panel":"it'\''s; rm -rf ~"}']]
check(quoted, "a shell action reaches omarchy-shell with its arguments quoted" .. (quoted and "" or ": " .. tostring(executed[1])))

local text = "line\nbreak \"quoted\" \\ \1 é 😀"
check(json.decode(json.encode({ t = text, list = json.array() })).t == text, "JSON text round-trips")
LUA

lua "$WORK/compositor.lua" || fail "the compositor actions"
pass "compositor actions minimize, restore, tile and refuse as documented"

# Caller text reaches the compositor inside generated Lua. Both generators
# must deliver it as data whatever brackets it holds.
cat >"$WORK/receive.lua" <<'LUA'
local json = dofile(os.getenv("OMARCHY_PATH") .. "/default/hypr/everest-json.lua")
everest_actions = {
  call = function(name, args) io.write(json.decode(args).text) return "{}" end,
  run = function(name, args) io.write(json.decode(args).text) end,
}
os.execute = function() error("injected code ran") end
local code = io.read("a")
local chunk = assert(load(code))
local value = chunk()
-- The shell's form is a dispatcher function, which hl.dispatch then calls.
if type(value) == "function" then value() end
LUA

hostile=']] .. os.execute("x") .. [[ ]=] ]==] "quotes" \ and
newlines'

HOSTILE="$hostile" python3 - >"$WORK/python.lua" <<'PY'
import json, os, sys
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(os.environ["OMARCHY_PATH"], "default", "everest"))
from everest_actions import lua_string
print("return everest_actions.call(" + lua_string("apps.list") + ", " + lua_string(json.dumps({"text": os.environ["HOSTILE"]})) + ")")
PY
got=$(lua "$WORK/receive.lua" <"$WORK/python.lua") || fail "the CLI's generated Lua evaluates" "$(cat "$WORK/python.lua")"
[[ $got == "$hostile" ]] || fail "the CLI quotes arguments into Lua as data" "$got"
pass "the CLI quotes arguments into Lua as data"

HOSTILE="$hostile" node - >"$WORK/shell.lua" <<'JS'
const model = require(process.env.OMARCHY_PATH + '/shell/plugins/everest-actions/ActionsModel.js')
process.stdout.write('return function() everest_actions.run(' + model.luaString('windows.focus') + ', ' +
  model.luaString(JSON.stringify({ text: process.env.HOSTILE })) + ') end')
JS
got=$(lua "$WORK/receive.lua" <"$WORK/shell.lua") || fail "the shell's generated Lua evaluates" "$(cat "$WORK/shell.lua")"
[[ $got == "$hostile" ]] || fail "the shell quotes arguments into Lua as data" "$got"
pass "the shell quotes arguments into Lua as data"

run_node_test <<'JS'
const model = requireFromRoot('shell/plugins/everest-actions/ActionsModel.js')
const catalog = requireFromRoot('default/everest/actions.json')
const source = require('fs').readFileSync(path.join(root, 'shell/plugins/everest-actions/Service.qml'), 'utf8')
const missing = catalog.actions.filter(a => a.owner === 'shell' && !source.includes('"' + a.name + '": function')).map(a => a.name)
assertDeepEqual(missing, [], 'the shell implements every shell action in the catalog')

const row = { key: 'k1', app: 'Mail', summary: 'Hi', body: 'there', urgency: 2, ts: 1796325594, execArgv: '["rm","-rf"]',
  execActions: '[]', closed_ts: 1796325600, closed_reason: 'dismissed' }
const shown = model.recentNotifications([row], [Object.assign({}, row, { key: 'k0' })], 10)
assertDeepEqual(shown.map(n => [n.id, n.on_screen, n.urgency]), [['k1', true, 'critical'], ['k0', false, 'critical']],
  'recent notifications list the ones on screen before history')
assert(!JSON.stringify(shown).includes('rm'), 'click commands never leave the shell with a notification')
const targets = args => { try { return model.clearTargets([{ key: 'a' }], [{ key: 'b' }, { key: 'a' }], ['c'], args) } catch (e) { return e.code } }
assertDeepEqual([targets({ all: true }), targets({ id: 'b' }), targets({}), targets({ all: false }), targets({ id: 'z' })],
  [['a', 'b', 'c'], ['b'], 'invalid_args', 'invalid_args', 'not_found'], 'clearing everything must be asked for outright')
assertEqual(model.recentNotifications([row, row], [row], 0).length, 3, 'a zero limit means the default, not everything or nothing')

const selfStarting = ['omarchy.speedtest', 'omarchy.disk-speedtest', 'omarchy.fingerprint', 'omarchy.wifiqr']
assertDeepEqual(selfStarting.filter(id => model.openableKind(id, ['panel'], false)), [],
  'panels that start a test, enrollment or show a password as they open cannot be opened by an action')
assertEqual(model.openableKind('omarchy.audio', ['bar-widget'], false), '', 'a widget off the bar has no panel to open')

const spec = { name: 'windows.tile', args: { region: { type: 'string', enum: ['left', 'right'], required: true } } }
const fail_ = args => { try { model.validate(spec, args); return '' } catch (e) { return model.isActionError(e) ? e.code : 'crash' } }
assertEqual(fail_({ region: 'left' }), '', 'valid arguments pass')
assertEqual(fail_({ region: 'up' }), 'invalid_args', 'a value outside the enum is refused')
assertEqual(fail_({ region: 'left', extra: 1 }), 'invalid_args', 'an unknown argument is refused')
assertEqual(fail_({}), 'invalid_args', 'a missing required argument is refused')
JS
