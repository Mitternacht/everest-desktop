-- Windows and Spaces from the keyboard, for the opt-in macOS desktop: the
-- chords for Spaces, and window control, a mode in which single keys place,
-- move and size the focused window and work the Spaces while a guide
-- (shell/plugins/window-control) shows them. default.hypr.macos sets it up
-- last. dev/macos/README.md documents the keys.
--
-- Where a window goes is decided in default.hypr.macos-windows, whose chords
-- (Super+Ctrl+Alt) keep their keys inside the mode. The guide follows the
-- compositor's submap event and the reports sent below: nothing polls, and
-- nothing is sent while the mode is off.

local M = {}
if _G.omarchy_macos_desktop ~= true then
  return M
end
_G.everest_control = M

local windows = require("default.hypr.macos-windows")
local json = require("default.hypr.everest-json")

local SLOTS = 10
local SUBMAP = "everest-window-control"
local REPORT = "everest-window-control "
local MINIMIZED = "special:minimized"
-- One press moves or sizes a window by this many logical pixels; holding the
-- key repeats it.
local STEP = 40
local MIN_WIDTH, MIN_HEIGHT = 240, 160
-- The compositor cuts an event off at 1024 bytes, about this many windows.
local MAX_WINDOWS = 24

-- Which way each key points: the compositor's name for it, the axis and size
-- it works on, and the sign.
local TOWARDS = {
  left = { side = "l", at = "x", size = "w", length = "width", sign = -1 },
  right = { side = "r", at = "x", size = "w", length = "width", sign = 1 },
  up = { side = "u", at = "y", size = "h", length = "height", sign = -1 },
  down = { side = "d", at = "y", size = "h", length = "height", sign = 1 },
}

-- As in macos-windows: the keybindings menu replays a bind through the
-- expression that builds it.
local function action(fn, expression)
  if o.bind_expressions then
    o.bind_expressions[fn] = "everest_control." .. expression
  end
  return fn
end

local function selector(window)
  return "address:" .. window.address
end

local function fullscreen(window)
  return (window.fullscreen or 0) >= 2
end

-- Moving and sizing --------------------------------------------------------

local function copy(frame)
  return { x = frame.x, y = frame.y, w = frame.w, h = frame.h }
end

-- A frame one step further towards a side. It stops at the area's margin and
-- is never pulled back from beyond it; `open` lets it pass, for a side another
-- display lies on.
function M.nudged(frame, area, towards, margin, open)
  local to = TOWARDS[towards]
  local moved = copy(frame)
  local target = frame[to.at] + to.sign * STEP
  if not open then
    if to.sign < 0 then
      target = math.max(target, math.min(frame[to.at], area[to.at] + margin))
    else
      target = math.min(target, math.max(frame[to.at], area[to.at] + area[to.length] - margin - frame[to.size]))
    end
  end
  moved[to.at] = target
  return moved
end

-- A frame one step larger (right, down) or smaller (left, up). The edge that
-- moves is the right or lower one, or the other where the window stands
-- against that side of the screen and only that side: a window tiled to the
-- right half grows to the left.
-- `limits` is the least size an application is known to take.
function M.resized(frame, area, towards, margin, limits)
  local to = TOWARDS[towards]
  local first, last = area[to.at] + margin, area[to.at] + area[to.length] - margin
  local start, stop = frame[to.at], frame[to.at] + frame[to.size]
  local smallest = math.min(frame[to.size], math.max(to.size == "w" and MIN_WIDTH or MIN_HEIGHT, limits and limits[to.size] or 0))
  local held = stop >= last - 1 and start > first + 1

  if held then
    start = math.min(start - to.sign * STEP, stop - smallest)
    start = to.sign > 0 and math.max(start, first) or start
  else
    stop = math.max(stop + to.sign * STEP, start + smallest)
    stop = to.sign > 0 and math.max(math.min(stop, last), frame[to.at] + frame[to.size]) or stop
  end

  local sized = copy(frame)
  sized[to.at], sized[to.size] = start, stop - start
  return sized, held
end

-- A zoomed window comes out of zoom to be moved or sized; a full-screen one
-- stays as it is.
local function adjustable()
  local window = hl.get_active_window()
  if not window or fullscreen(window) then
    return nil
  end
  if (window.fullscreen or 0) == 1 then
    hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "unset", window = window }))
    window = hl.get_window(selector(window))
  end
  return window, window and windows.area(window.monitor)
end

-- A tiled window changes places with its neighbour instead.
function M.move(towards)
  return action(function()
    local window, area = adjustable()
    if not window or not area then
      return
    end
    local side = TOWARDS[towards].side
    if window.floating then
      windows.adjust(window, M.nudged(windows.frame_of(window), area, towards, windows.gaps().outer, hl.get_monitor(side) ~= nil))
    else
      hl.dispatch(hl.dsp.window.swap({ direction = side, window = window }))
    end
  end, "move(\"" .. towards .. "\")")
end

function M.resize(towards)
  return action(function()
    local window, area = adjustable()
    if not window or not area then
      return
    end
    local to = TOWARDS[towards]
    if not window.floating then
      local step = to.sign * STEP
      hl.dispatch(hl.dsp.window.resize({ x = to.at == "x" and step or 0, y = to.at == "y" and step or 0, relative = true, window = window }))
      return
    end

    local frame, held = M.resized(windows.frame_of(window), area, towards, windows.gaps().outer, windows.limits(window))
    windows.adjust(window, frame, held and { [to.at] = true } or nil)
  end, "resize(\"" .. towards .. "\")")
end

-- Spaces -------------------------------------------------------------------

-- The Space beside `current` among a display's Spaces: the nearest one that
-- way or, past the last of them, the empty slot next to it. There is no such
-- slot beyond the display's own ten, nor when `current` would be left empty,
-- since that only trades one empty Space for another. Nil then. The Spaces in
-- `full`, taken by a full-screen window, are passed over.
function M.beside(current, ids, step, first, last, stays, full)
  full = full or {}
  local nearest
  for _, id in ipairs(ids) do
    if not full[id] and (id - current) * step > 0 and (not nearest or (nearest - id) * step > 0) then
      nearest = id
    end
  end
  local slot = current + step
  while full[slot] do
    slot = slot + step
  end
  if not nearest and stays and slot >= first and slot <= last then
    return slot
  end
  return nearest
end

-- The slot a new Space takes: after the display's last one, or the first free
-- one when its ten slots are used to the end. Nil when all are taken.
function M.fresh(ids, first, last)
  local taken, highest = {}, first - 1
  for _, id in ipairs(ids) do
    taken[id] = true
    if id >= first and id <= last and id > highest then
      highest = id
    end
  end
  if highest < last then
    return highest + 1
  end
  for id = first, last do
    if not taken[id] then
      return id
    end
  end
  return nil
end

-- The Space in front of the user and the ones on its display.
local function here()
  local monitor = hl.get_active_monitor()
  local workspace = monitor and monitor.active_workspace
  if not workspace or workspace.special or workspace.id < 1 then
    return nil
  end

  local ids, counts = {}, {}
  for _, other in ipairs(hl.get_workspaces()) do
    if not other.special and other.id > 0 and other.monitor and other.monitor.name == monitor.name then
      table.insert(ids, other.id)
      counts[other.id] = other.windows or 0
    end
  end
  table.sort(ids)

  local first = o.workspaces.workspace_id(monitor, 1)
  return { monitor = monitor, id = workspace.id, ids = ids, counts = counts, first = first, last = first + SLOTS - 1 }
end

-- Which of them a full-screen window has to itself. No window is taken there:
-- it would lie over that window, or end its full screen.
local function full_screens(ids)
  local full = {}
  for _, id in ipairs(ids) do
    full[id] = windows.fullscreen_window(id) ~= nil
    for _, window in ipairs(hl.get_workspace_windows(tostring(id))) do
      full[id] = full[id] or fullscreen(window)
    end
  end
  return full
end

local function go(id)
  hl.dispatch(hl.dsp.focus({ workspace = tostring(id) }))
end

local function take(window, id)
  hl.dispatch(hl.dsp.window.move({ workspace = tostring(id), follow = true, window = window }))
end

-- The next Space, or the one before. In a window group the chord goes through
-- the group's windows first, as it always has, and on from its last one.
function M.space(towards)
  local to = TOWARDS[towards]
  return action(function()
    local window = hl.get_active_window()
    local group = window and window.group
    local index = group and (group.size or 0) > 1 and (group.current_index or 1) + to.sign
    if index and index >= 1 and index <= group.size then
      hl.dispatch(to.sign > 0 and hl.dsp.group.next() or hl.dsp.group.prev())
      return
    end

    local space = here()
    local id = space and M.beside(space.id, space.ids, to.sign, space.first, space.last, space.counts[space.id] > 0)
    if id then
      go(id)
    end
  end, "space(\"" .. towards .. "\")")
end

-- The pointer comes along when a key leads to another display: whatever closes
-- over the desktop next, the guide or the volume's card, would otherwise hand
-- the focus back to the display the pointer stayed on.
local function bring_pointer()
  local screen = windows.screen(hl.get_active_monitor())
  local pointer = hl.get_cursor_pos()
  if not screen or not pointer or (pointer.x >= screen.x and pointer.x < screen.x + screen.width
    and pointer.y >= screen.y and pointer.y < screen.y + screen.height) then
    return
  end
  local window = hl.get_active_window()
  local frame = window and windows.frame_of(window) or { x = screen.x, y = screen.y, w = screen.width, h = screen.height }
  hl.dispatch(hl.dsp.cursor.move({ x = math.floor(frame.x + frame.w / 2), y = math.floor(frame.y + frame.h / 2) }))
end

-- Takes the focused window along: to the display on that side or, where there
-- is none, to the Space on that side.
function M.carry(towards)
  local to = TOWARDS[towards]
  local across = o.workspaces.move_window_to_monitor(to.side)
  return action(function()
    if hl.get_monitor(to.side) then
      windows.cross(hl.get_active_window(), across)
      bring_pointer()
      return
    end
    local window = to.at == "x" and hl.get_active_window()
    local space = window and here()
    local id = space and M.beside(space.id, space.ids, to.sign, space.first, space.last, space.counts[space.id] > 1, full_screens(space.ids))
    if id then
      take(window, id)
    end
  end, "carry(\"" .. towards .. "\")")
end

-- A new Space after the last one, empty or with the focused window on it. A
-- Space that is empty, or has only that window, is as good as new already.
function M.new_space(with_window)
  return action(function()
    local space = here()
    local window = with_window and hl.get_active_window() or nil
    if not space or (with_window and not window) or space.counts[space.id] <= (with_window and 1 or 0) then
      return
    end
    local id = M.fresh(space.ids, space.first, space.last)
    if not id then
      return
    end
    if window then
      take(window, id)
    else
      go(id)
    end
  end, "new_space(" .. (with_window and "true" or "") .. ")")
end

-- Closes the Space in front of the user, as Mission Control does on a Mac: its
-- windows go to the Space before it, or after it for the first one, and the
-- view with them. The compositor drops a Space once it is empty and hidden.
-- Other Spaces keep their numbers. A window's own full-screen Space closes by
-- the window leaving full screen, and the only Space besides those stays.
function M.close_space()
  return action(function()
    local space = here()
    if not space then
      return
    end
    local screen = windows.fullscreen_window(space.id)
    if screen then
      hl.dispatch(hl.dsp.window.fullscreen({ mode = "fullscreen", action = "unset", window = screen }))
      return
    end

    local full = full_screens(space.ids)
    local id = M.beside(space.id, space.ids, -1, space.first, space.last, false, full)
      or M.beside(space.id, space.ids, 1, space.first, space.last, false, full)
    if not id then
      return
    end
    local focused = hl.get_active_window()
    for _, window in ipairs(hl.get_workspace_windows(tostring(space.id))) do
      if not window.pinned then
        hl.dispatch(hl.dsp.window.move({ workspace = tostring(id), follow = false, window = window }))
      end
    end
    go(id)
    if focused and hl.get_window(selector(focused)) then
      hl.dispatch(hl.dsp.focus({ window = selector(focused) }))
    end
  end, "close_space()")
end

-- Brings back the minimized window that was used last, to the Space in front
-- of the user, as the Dock does.
function M.unminimize()
  return action(function()
    local space = here()
    local last
    for _, window in ipairs(hl.get_windows()) do
      if window.workspace and window.workspace.name == MINIMIZED
        and (not last or (window.focus_history_id or math.huge) < (last.focus_history_id or math.huge)) then
        last = window
      end
    end
    if not space or not last then
      return
    end

    for _, name in ipairs(last.tags or {}) do
      local plain = name:gsub("%*$", "")
      if plain:match("^omarchy%-minimized%-from%-") or plain == "omarchy-show-desktop" then
        hl.dispatch(hl.dsp.window.tag({ tag = "-" .. plain, window = last }))
      end
    end
    take(last, space.id)
    hl.dispatch(hl.dsp.focus({ window = selector(last) }))
    if last.floating then
      hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = last }))
    end
  end, "unminimize()")
end

local function overview(arguments)
  local macos = package.loaded["default.hypr.macos"]
  local hymission = type(hl.plugin) == "table" and hl.plugin.hymission
  if type(macos) == "table" and macos.overview_available and hymission then
    hymission.toggle(arguments)
  end
end

function M.mission_control()
  return action(function() overview("onlycurrentworkspace") end, "mission_control()")
end

function M.app_windows()
  return action(function() overview("forceall,activeapp") end, "app_windows()")
end

-- Window control -------------------------------------------------------------

local function active()
  return hl.get_current_submap() == SUBMAP
end

-- The mode's keys never apply while Super is down, so that every shortcut works
-- as anywhere else, on its first press. Super+E shows the guide at once, and
-- the keys follow when Super is let go: until then the mode is `waiting`.
local waiting = false
-- Super has ended the mode and is still down.
local ended = false

local function on()
  return waiting or active()
end

-- What the guide shows, small enough for one event: the focused window and how
-- it stands, the Space's windows from back to front in thousandths of the
-- screen, and the display's Spaces by number with whether they hold windows.
function M.snapshot()
  local space = here()
  local screen = space and windows.screen(space.monitor)
  if not screen then
    return { windows = json.array(), spaces = json.array(), screen = json.null }
  end

  local focused = hl.get_active_window()
  local function box(window)
    local frame = window.floating and windows.frame_of(window) or { x = window.at.x, y = window.at.y, w = window.size.x, h = window.size.y }
    return json.array({
      math.floor((frame.x - screen.x) * 1000 / screen.width + 0.5),
      math.floor((frame.y - screen.y) * 1000 / screen.height + 0.5),
      math.floor(frame.w * 1000 / screen.width + 0.5),
      math.floor(frame.h * 1000 / screen.height + 0.5),
    })
  end

  local boxes, front = {}, nil
  for _, window in ipairs(hl.get_workspace_windows(tostring(space.id))) do
    if window.visible ~= false then
      if focused and window.address == focused.address then
        front = box(window)
      else
        table.insert(boxes, box(window))
      end
    end
  end
  local shown = json.array()
  for index = math.max(1, #boxes - MAX_WINDOWS + 2), #boxes do
    table.insert(shown, boxes[index])
  end

  local spaces = json.array()
  for _, id in ipairs(space.ids) do
    table.insert(spaces, json.array({ (id - 1) % SLOTS + 1, space.counts[id] > 0 and 1 or 0 }))
  end

  local state, share
  if focused then
    local mode = focused.fullscreen or 0
    if mode >= 2 then
      state = "fullscreen"
    elseif mode == 1 then
      state = "zoomed"
    elseif not focused.floating then
      state = "tiled"
    else
      state, share = windows.zone_of(focused)
      state = state or "free"
    end
  end
  return {
    app = focused and (focused.class or ""):sub(1, 120) or json.null,
    window = focused and focused.address or json.null,
    state = state or json.null,
    share = share and math.floor(share * 100 + 0.5) or json.null,
    focused = front or json.null,
    windows = shown,
    spaces = spaces,
    space = (space.id - 1) % SLOTS + 1,
    screen = space.monitor.name,
  }
end

-- Sent once the compositor has settled what a key or a click did, however many
-- events that took.
local queued = false
local function report()
  if queued or not on() then
    return
  end
  queued = true
  hl.timer(function()
    queued = false
    if on() then
      hl.dispatch(hl.dsp.event(REPORT .. json.encode(M.snapshot())))
    end
  end, { type = "oneshot", timeout = 1 })
end

-- For a guide that starts while the mode is on, as after a shell restart.
M.report = report

-- The guide goes by the compositor's word that the submap was reset, which it
-- gives also when there was none.
function M.leave()
  if on() then
    waiting = false
    hl.dispatch(hl.dsp.submap("reset"))
  end
end

local function begin()
  waiting = false
  hl.dispatch(hl.dsp.submap(SUBMAP))
end

-- By its name, a modifier's bind does not run while any other key is held,
-- neither as it is pressed nor as it is let go; by its place it always does.
-- Super's two, and those the keyboard's options can move it to: either Alt,
-- either Control, Caps Lock, Print Screen and Menu.
local PLACES = { 133, 134, 64, 108, 37, 105, 66, 107, 135 }
-- Where Super is held now.
local supers = {}

local function super_down()
  return hl.is_key_down("Super_L") or hl.is_key_down("Super_R")
end

local function super_held()
  for code in pairs(supers) do
    if not hl.is_key_down(code) then
      supers[code] = nil
    end
  end
  return next(supers) ~= nil
end

-- Super+E, and again to leave: its Super has ended the mode by then.
function M.mode()
  return action(function()
    if ended then
      ended = false
    elseif on() then
      M.leave()
    else
      windows.forget_limits()
      waiting = super_held()
      if not waiting then
        begin()
      end
      report()
    end
  end, "mode()")
end

local function super_pressed(code)
  supers[code] = nil
  local second = super_held()
  -- With one Super held, only both of its names tell of another.
  if not super_down() or (second and not (hl.is_key_down("Super_L") and hl.is_key_down("Super_R"))) then
    return
  end
  supers[code] = true
  if not second then
    ended = on()
    M.leave()
  end
end

local function super_released(code)
  if not supers[code] then
    return
  end
  supers[code] = nil
  if not super_held() then
    ended = false
    if waiting then
      begin()
    end
  end
end

local function bind_super()
  for _, code in ipairs(PLACES) do
    local key = "code:" .. code
    hl.bind(key, function() super_pressed(code) end, { ignore_mods = true, non_consuming = true, transparent = true, submap_universal = true })
    -- On the lock screen too, for Super+Ctrl+L.
    hl.bind(key, function() super_released(code) end, { release = true, ignore_mods = true, non_consuming = true, transparent = true, submap_universal = true, locked = true })
  end
end

-- Whether a menu, a panel or a password prompt asks for the keyboard. Its
-- typing must not work the windows.
local EXCLUSIVE = 1
local function keyboard_taken()
  for _, layer in ipairs(hl.get_layers()) do
    if layer.mapped and layer.keyboard_interactivity == EXCLUSIVE then
      return true
    end
  end
  return false
end

-- Runs a key of the mode, unless something has taken the keyboard since the
-- mode began: then the mode ends and the key goes to that instead.
local function unless_taken(run)
  return function()
    if keyboard_taken() then
      M.leave()
      return { pass_event = true }
    end
    run()
  end
end

-- A key that gives the screen to something else, which takes the keyboard.
local function leaving(run)
  return function()
    M.leave()
    run()
  end
end

local function command(line)
  return function() hl.exec_cmd(line) end
end

local function dispatches(...)
  local dispatchers = { ... }
  return function()
    for _, dispatcher in ipairs(dispatchers) do
      hl.dispatch(dispatcher)
    end
  end
end

-- The arrows place, and a modifier changes what they do to it: Shift moves,
-- Alt sizes, Ctrl is the desktop, as Super+Ctrl is outside. Letters that have
-- a Super chord mean the same here.
local function bind_mode()
  hl.define_submap(SUBMAP, function()
    local function key(chord, run, options)
      hl.bind(chord, unless_taken(function()
        run()
        bring_pointer()
        report()
      end), options)
    end
    local held = { repeating = true }

    local halves = { left = "left", right = "right", up = "top", down = "bottom" }
    for towards, zone in pairs(halves) do
      key(towards, windows.tile(zone))
      key("SHIFT + " .. towards, M.move(towards), held)
      key("ALT + " .. towards, M.resize(towards), held)
      key("CTRL + SHIFT + " .. towards, M.carry(towards))
    end
    key("CTRL + left", M.space("left"))
    key("CTRL + right", M.space("right"))
    hl.bind("CTRL + up", unless_taken(leaving(M.mission_control())))
    hl.bind("CTRL + down", unless_taken(leaving(M.app_windows())))

    for letter, zone in pairs({ U = "top-left", I = "top-right", J = "bottom-left", K = "bottom-right" }) do
      key(letter, windows.tile(zone))
    end
    key("RETURN", windows.tile("fill"))
    key("SPACE", windows.tile("center"))
    key("BACKSPACE", windows.tile("restore"))

    -- Going backwards lowers the window it leaves (bindings/tiling.lua).
    key("TAB", dispatches(hl.dsp.window.cycle_next(), hl.dsp.window.bring_to_top()), held)
    key("SHIFT + TAB", dispatches(hl.dsp.window.alter_zorder({ mode = "bottom" }), hl.dsp.window.cycle_next({ next = false })), held)
    key("F", windows.tile("fullscreen"))
    key("Z", dispatches(hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" })))
    key("T", dispatches(hl.dsp.window.float({ action = "toggle" })))
    key("M", command("omarchy-hyprland-window-minimize"))
    key("SHIFT + M", M.unminimize())

    for slot = 1, SLOTS do
      local digit = "code:" .. tostring(slot + 9)
      key(digit, o.workspaces.focus(slot))
      key("SHIFT + " .. digit, o.workspaces.move_window(slot))
    end
    key("N", M.new_space())
    key("SHIFT + N", M.new_space(true))
    key("X", M.close_space())
    key("D", command("omarchy-hyprland-show-desktop"))

    hl.bind("ESCAPE", unless_taken(M.leave), { ignore_mods = true })
    -- The menu takes the keyboard, which ends the mode. The lid and the keys
    -- that work on the lock screen work here by themselves (o.bind).
    o.bind("XF86PowerOff", nil, { menu = "system" })

    -- Seen on their way to the application, which would otherwise think a
    -- modifier is still held, and miss clicks and scrolling.
    local passing = { ignore_mods = true, non_consuming = true }
    for _, input in ipairs({ "Shift_L", "Shift_R", "Control_L", "Control_R", "Alt_L", "Alt_R", "ISO_Level3_Shift", "Caps_Lock", "Super_L", "Super_R",
      "mouse:272", "mouse:274", "mouse:275", "mouse:276", "mouse:277", "mouse_up", "mouse_down", "mouse_left", "mouse_right" }) do
      hl.bind(input, function() end, passing)
    end
    -- A right click opens a menu, which has the keys from then on.
    hl.bind("mouse:273", M.leave, passing)
    -- Every other key does nothing, so a slip does not type into the window.
    -- A Super in none of the known places still ends the mode.
    hl.bind("catchall", unless_taken(function()
      if super_down() then
        M.leave()
      end
    end), { ignore_mods = true })
  end)
end

local function bind_chords()
  o.rebind("SUPER + E", "Window control", M.mode())
  -- Super+Ctrl with an arrow is the desktop, as Control is on a Mac.
  o.rebind("SUPER + CTRL + LEFT", "Previous Space", M.space("left"))
  o.rebind("SUPER + CTRL + RIGHT", "Next Space", M.space("right"))
  o.rebind("SUPER + CTRL + UP", "Mission Control", M.mission_control())
  o.rebind("SUPER + CTRL + DOWN", "Show all windows of the application", M.app_windows())
  o.rebind("SUPER + SHIFT + CTRL + LEFT", "Move window to the display or Space on the left", M.carry("left"))
  o.rebind("SUPER + SHIFT + CTRL + RIGHT", "Move window to the display or Space on the right", M.carry("right"))
  o.rebind("SUPER + SHIFT + CTRL + UP", "Move window to up monitor", M.carry("up"))
  o.rebind("SUPER + SHIFT + CTRL + DOWN", "Move window to down monitor", M.carry("down"))
  o.rebind("SUPER + CTRL + ALT + N", "New Space", M.new_space())
  o.rebind("SUPER + SHIFT + CTRL + ALT + N", "Move window to a new Space", M.new_space(true))
  o.rebind("SUPER + CTRL + ALT + X", "Close Space", M.close_space())
  o.rebind("SUPER + ALT + M", "Bring back the last minimized window", M.unminimize())
  o.rebind("SUPER + F3", "Show desktop", "omarchy-hyprland-show-desktop")
end

function M.setup()
  bind_chords()
  bind_mode()
  bind_super()

  -- What the pointer and applications do while the mode is on shows too.
  for _, event in ipairs({ "window.open", "window.close", "window.active", "window.fullscreen", "window.move_to_workspace", "workspace.active", "workspace.removed" }) do
    hl.on(event, report)
  end
  -- Another mode, as the application switcher's, takes its place.
  hl.on("keybinds.submap", function()
    waiting = false
  end)
  -- What opens to be typed in ends the mode.
  hl.on("layer.opened", function(layer)
    if layer and (layer.keyboard_interactivity or 0) ~= 0 then
      M.leave()
    end
  end)
  -- A config reload keeps the mode, and forgets that a report was due.
  report()
end

return M
