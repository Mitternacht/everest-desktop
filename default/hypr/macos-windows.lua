-- Window management for the opt-in macOS desktop: halves, quarters and Fill
-- from the keyboard, a screen edge or the green traffic light's menu; Full
-- Screen as a Space of its own; App Exposé. default.hypr.macos sets it up
-- after the Command keys and Mission Control. dev/macos/README.md documents
-- the chords.
--
-- The profile's titlebars build (dev/macos/packages/titlebars-0.57, its
-- window-management.patch) reports a window dragged against a screen edge,
-- draws the snap preview, places a frame titlebar included and flies a
-- minimized window into the Dock. What goes where is decided here.
--
-- The shell reaches this module through hyprctl dispatch, as monitor
-- workspaces' actions are reached: `everest_windows.tile("left", "0x…")`
-- returns the function hl.dispatch runs.

local M = {}
if _G.omarchy_macos_desktop ~= true then
  return M
end
_G.everest_windows = M

local SLOTS = 10
local SPACE_TAG = "everest-fullscreen-from-"
local SHIFT_TAG = "everest-fullscreen-shifted-"

-- Where each zone sits on a two-by-two grid: column, row, columns, rows.
local GRID = {
  left = { 0, 0, 1, 2 },
  right = { 1, 0, 1, 2 },
  top = { 0, 0, 2, 1 },
  bottom = { 0, 1, 2, 1 },
  ["top-left"] = { 0, 0, 1, 1 },
  ["top-right"] = { 1, 0, 1, 1 },
  ["bottom-left"] = { 0, 1, 1, 1 },
  ["bottom-right"] = { 1, 1, 1, 1 },
  fill = { 0, 0, 2, 2 },
}
M.zones = GRID

-- What a half takes when its chord is pressed again: two thirds, a third, and
-- the half once more.
local HALVES = { left = true, right = true, top = true, bottom = true }
local SHARES = { 1 / 2, 2 / 3, 1 / 3 }

-- A window's content box before it was tiled, and the zone it was tiled to,
-- by address. A config reload forgets them; the windows stay where they are.
local remembered = {}
local tiled = {}
-- Full-screen Spaces by window address: { origin, space, shifted }.
local spaces = {}
-- Spaces waiting to be removed before the ones moved along for them go back.
local closing = {}
-- What the Dock publishes per monitor name: its edge, the band it keeps out
-- along it, and its app icons by window address.
local docks = {}
-- Windows tiled straight out of zoom, which the Dock tucks itself away for:
-- what puts each back in its place, by address, once the Dock says it is back.
local waiting = {}

local function plugin(name)
  local plugins = type(hl.plugin) == "table" and hl.plugin or {}
  return type(plugins.hyprbars) == "table" and plugins.hyprbars[name] or nil
end

local function selector(window)
  return "address:" .. window.address
end

-- Splits a span into two cells with a gap between them, in whole pixels, and
-- a margin at each end: { { from, to }, { from, to } }. `share` is the first
-- cell's part of it.
local function cells(start, length, outer, inner, share)
  local first = start + outer
  local last = start + length - outer
  local split = first + math.floor((last - first - inner) * share)
  return { { first, split }, { split + inner, last } }
end

-- The frame, titlebar included, a zone gives a window in an area. A Mac keeps
-- a margin around tiled windows and between them; these follow the gaps. A
-- half takes `share` of the area where one is given.
function M.frame(area, zone, gaps, share)
  local spec = GRID[zone]
  if not spec or not area then
    return nil
  end

  local across, down = 1 / 2, 1 / 2
  if share and HALVES[zone] then
    local first = (zone == "left" or zone == "top") and share or 1 - share
    if zone == "left" or zone == "right" then across = first else down = first end
  end
  local columns = cells(area.x, area.width, gaps.outer, gaps.inner, across)
  local rows = cells(area.y, area.height, gaps.outer, gaps.inner, down)
  local x1, x2 = columns[spec[1] + 1][1], columns[spec[1] + spec[3]][2]
  local y1, y2 = rows[spec[2] + 1][1], rows[spec[2] + spec[4]][2]
  return { x = x1, y = y1, w = x2 - x1, h = y2 - y1 }
end

function M.gaps()
  local outer = hl.get_config("general.gaps_out")
  local inner = hl.get_config("general.gaps_in")
  outer = type(outer) == "table" and (outer.top or 0) or tonumber(outer) or 0
  inner = type(inner) == "table" and (inner.top or 0) or tonumber(inner) or 0
  return { outer = outer, inner = inner * 2 }
end
local gaps = M.gaps

-- A monitor's whole rect in layout coordinates.
function M.screen(monitor)
  if not monitor or not monitor.width then
    return nil
  end

  local width = math.floor(monitor.width / monitor.scale)
  local height = math.floor(monitor.height / monitor.scale)
  if (monitor.transform or 0) % 2 == 1 then
    width, height = height, width
  end
  return { x = monitor.x or 0, y = monitor.y or 0, width = width, height = height }
end

-- The part of a monitor a tiled window may cover: clear of the bar's
-- reserved edge and of a Dock that stays out. The Dock reserves nothing (it
-- places itself from the reserved edges), so windows the user drags under it
-- stay there; one that is tiled, or opens, does not go under it.
function M.area(monitor)
  local screen = M.screen(monitor)
  if not screen then
    return nil
  end

  local reserved = monitor.reserved or {}
  local area = {
    x = screen.x + (reserved.left or 0),
    y = screen.y + (reserved.top or 0),
    width = screen.width - (reserved.left or 0) - (reserved.right or 0),
    height = screen.height - (reserved.top or 0) - (reserved.bottom or 0),
  }

  local dock = docks[monitor.name]
  local band = dock and tonumber(dock.band) or 0
  if band > 0 then
    if dock.edge == "bottom" then
      area.height = area.height - band
    elseif dock.edge == "left" then
      area.x = area.x + band
      area.width = area.width - band
    elseif dock.edge == "right" then
      area.width = area.width - band
    end
  end
  return area
end

local function content_box(window)
  return { x = window.at.x, y = window.at.y, w = window.size.x, h = window.size.y }
end

local function set_content_box(window, box)
  hl.dispatch(hl.dsp.window.resize({ x = box.w, y = box.h, relative = false, window = window }))
  hl.dispatch(hl.dsp.window.move({ x = box.x, y = box.y, relative = false, window = window }))
end

-- Where a window stands now, titlebar included.
local function frame_of(window)
  local framed = plugin("frame")
  return framed and framed({ window = selector(window) }) or content_box(window)
end

local function put(window, frame)
  local placed = plugin("place")
  if placed and placed({ window = selector(window), x = frame.x, y = frame.y, w = frame.w, h = frame.h }) then
    return
  end
  set_content_box(window, frame)
end

-- Where a window belongs whose application did not go as small as `asked`.
-- The compositor gives it its least size around the middle of that frame, so
-- half of what it is larger goes to each side; it belongs at the frame's left
-- and top, or against the far side of an axis in `far`. Nil when it took the
-- size, or went elsewhere since.
function M.held(asked, now, far)
  local frame = { x = asked.x, y = asked.y, w = now.w, h = now.h }
  local refused = false
  for at, size in pairs({ x = "w", y = "h" }) do
    local over = now[size] - asked[size]
    if over < -1 or math.abs(now[at] - (asked[at] - over / 2)) > 1.5 then
      return nil
    end
    refused = refused or over > 1
    if far and far[at] then
      frame[at] = asked[at] - over
    end
  end
  return refused and frame or nil
end

-- The least size each window has shown to take, for the keyboard not to ask
-- for less again and again. Forgotten each time window control begins, since
-- an application may change it.
local limits = {}
function M.limits(window)
  return limits[window.address]
end
function M.forget_limits()
  limits = {}
end

-- An application says no only when it draws the new size, and nothing tells of
-- it: these are the moments, in milliseconds, to look.
local ANSWERS = { 40, 120, 400 }
-- What a window was last asked to shrink to, { frame, far }, until it answers.
local asked = {}

local function refusal(window)
  local request = asked[window.address]
  local now = request and frame_of(window)
  local belongs = request and M.held(request.frame, now, request.far)
  if belongs then
    local least = limits[window.address] or {}
    limits[window.address] = least
    for _, size in ipairs({ "w", "h" }) do
      least[size] = now[size] > request.frame[size] + 1 and now[size] or least[size]
    end
  end
  return belongs
end

-- As frame_of, or where the window is about to be put back to.
function M.frame_of(window)
  return refusal(window) or frame_of(window)
end

local function settle(address, request, look)
  if not ANSWERS[look] then
    return
  end
  hl.timer(function()
    local window = asked[address] == request and hl.get_window("address:" .. address)
    if not window or not window.floating or (window.fullscreen or 0) ~= 0 then
      return
    end
    local belongs = refusal(window)
    if belongs then
      asked[address] = nil
      put(window, belongs)
    else
      settle(address, request, look + 1)
    end
  end, { type = "oneshot", timeout = ANSWERS[look] - (ANSWERS[look - 1] or 0) })
end

-- Gives a floating window a frame. The titlebars build allows for the
-- titlebar; without it there is none to allow for. An application that does
-- not go that small keeps the frame's left and top, or the far side of an axis
-- in `far`.
local function place(window, frame, far)
  local before = frame_of(window)
  put(window, frame)
  asked[window.address] = nil
  if frame.w < before.w or frame.h < before.h then
    asked[window.address] = { frame = frame, far = far }
    settle(window.address, asked[window.address], 1)
  end
end

-- The sides a zone lies against: `far` for a window put in it.
local function far_sides(zone)
  return { x = zone:find("right") ~= nil, y = zone:find("bottom") ~= nil }
end

-- Moves or sizes a window by hand from the keyboard. It is no longer tiled,
-- but Return to Previous Size still knows what it was before.
function M.adjust(window, frame, far)
  remembered[window.address] = remembered[window.address] or content_box(window)
  tiled[window.address] = nil
  place(window, frame, far)
end

-- The zone a floating window fills, and its share of the area where that zone
-- is a half: "left", 2 / 3. Read off where the window stands, so it holds for
-- windows dropped at an edge and stops holding once one is moved. Nil for a
-- window that stands freely.
function M.zone_of(window)
  local area = window and window.floating and (window.fullscreen or 0) == 0 and M.area(window.monitor)
  if not area then
    return nil
  end

  local frame, spacing = frame_of(window), gaps()
  local function fits(zone, share)
    local spot = M.frame(area, zone, spacing, share)
    return math.abs(spot.x - frame.x) <= 2 and math.abs(spot.y - frame.y) <= 2
      and math.abs(spot.w - frame.w) <= 2 and math.abs(spot.h - frame.h) <= 2
  end
  for zone in pairs(GRID) do
    for _, share in ipairs(HALVES[zone] and SHARES or { 1 / 2 }) do
      if fits(zone, share) then
        return zone, share
      end
    end
  end
  return nil
end

-- The share a half's chord gives a window: half, or the next one along when
-- the window already stands there.
function M.next_share(zone, now, share)
  if not HALVES[zone] or zone ~= now then
    return SHARES[1]
  end
  for index, candidate in ipairs(SHARES) do
    if candidate == share then
      return SHARES[index % #SHARES + 1]
    end
  end
  return SHARES[1]
end

-- A box from one display's area at the same place in another's: as far along
-- the room around it, and no larger than fits there.
function M.fitted(box, from, to, margin)
  local function along(at, size, first, length, other_first, other_length)
    local fitting = math.min(size, other_length - margin * 2)
    local room = length - margin * 2 - size
    local share = room > 0 and math.max(0, math.min(1, (at - first - margin) / room)) or 0
    return other_first + margin + math.floor((other_length - margin * 2 - fitting) * share), fitting
  end
  local x, w = along(box.x, box.w, from.x, from.width, to.x, to.width)
  local y, h = along(box.y, box.h, from.y, from.height, to.y, to.height)
  return { x = x, y = y, w = w, h = h }
end

-- Takes a floating window to another display with `cross`. A window in a zone
-- fills the same zone there, and any other one fits; so does the size it
-- returns to.
function M.cross(window, cross)
  local from = window and window.floating and (window.fullscreen or 0) == 0 and M.area(window.monitor)
  local origin, frame, zone, share
  if from then
    origin, frame = window.monitor.name, frame_of(window)
    zone, share = M.zone_of(window)
  end
  cross()

  local moved = from and hl.get_window(selector(window))
  local to = moved and moved.monitor and moved.monitor.name ~= origin and M.area(moved.monitor)
  if not to then
    return
  end
  local spacing = gaps()
  local previous = remembered[moved.address]
  remembered[moved.address] = previous and M.fitted(previous, from, to, spacing.outer)
  if zone then
    place(moved, M.frame(to, zone, spacing, share), far_sides(zone))
  else
    place(moved, M.fitted(frame, from, to, spacing.outer))
  end
end

-- A window that opens floating where the Dock stays out ends above it: one
-- reaching into the Dock's band is lifted clear, and shortened only when it
-- would not fit between the bar and the Dock. Only as it opens; the user may
-- still drag a window under the Dock.
function M.keep_clear(window)
  if not window or not window.floating or (window.fullscreen or 0) ~= 0 or not window.monitor then
    return false
  end
  local dock = docks[window.monitor.name]
  local area = dock and (tonumber(dock.band) or 0) > 0 and M.area(window.monitor)
  if not area then
    return false
  end

  local frame = frame_of(window)
  local margin = gaps().outer
  local target = { x = frame.x, y = frame.y, w = frame.w, h = frame.h }
  if dock.edge == "bottom" then
    local limit = area.y + area.height - margin
    if frame.y + frame.h <= limit then
      return false
    end
    target.y = math.max(area.y + margin, limit - frame.h)
    target.h = math.min(frame.h, limit - target.y)
  else
    local first, limit = area.x + margin, area.x + area.width - margin
    if (dock.edge == "left" and frame.x >= first) or (dock.edge == "right" and frame.x + frame.w <= limit) then
      return false
    end
    target.x = dock.edge == "left" and first or math.max(first, limit - frame.w)
    target.w = math.min(frame.w, limit - target.x)
  end
  place(window, target)
  return true
end

-- Tiles only floating windows: a tiled workspace already lays its windows out.
-- A zoomed window comes out of zoom first; a full-screen one stays.
local function tile(window, zone, monitor, share)
  if not window or not window.floating or (window.fullscreen or 0) >= 2 then
    return false
  end

  local frame = M.frame(M.area(monitor or window.monitor), zone, gaps(), share)
  if not frame then
    return false
  end

  waiting[window.address] = nil
  if (window.fullscreen or 0) == 1 then
    hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "unset", window = window }))
    waiting[window.address] = function(current)
      if tiled[current.address] == zone then
        tile(current, zone, nil, share)
      end
    end
  end
  if not tiled[window.address] then
    remembered[window.address] = content_box(window)
  end
  tiled[window.address] = zone
  place(window, frame, far_sides(zone))
  return true
end

-- On a tiled Space the layout decides how large a window is, so a zone means
-- the side of the layout the window goes to, and Fill zooms it.
local SIDES = {
  left = { "l" },
  right = { "r" },
  top = { "u" },
  bottom = { "d" },
  ["top-left"] = { "l", "u" },
  ["top-right"] = { "r", "u" },
  ["bottom-left"] = { "l", "d" },
  ["bottom-right"] = { "r", "d" },
}
M.sides = SIDES

local function arrange(window, what)
  local mode = window.fullscreen or 0
  if mode >= 2 then
    return
  end
  if what == "fill" or what == "restore" then
    if (mode == 1) ~= (what == "fill") then
      hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = what == "fill" and "set" or "unset", window = window }))
    end
    return
  end

  if mode == 1 and SIDES[what] then
    hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "unset", window = window }))
  end
  for _, side in ipairs(SIDES[what] or {}) do
    hl.dispatch(hl.dsp.window.move({ direction = side, window = window }))
  end
end

local function unzoom(window)
  hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "unset", window = window }))
end

-- Return to Previous Size: the box the window had before it was first tiled.
-- For a zoomed window that is the one it had before the zoom.
local function restore(window)
  local mode = window and window.fullscreen or 0
  if mode ~= 0 then
    if mode == 1 then
      unzoom(window)
    end
    return mode == 1
  end
  local box = window and remembered[window.address]
  if not box then
    return false
  end
  remembered[window.address] = nil
  tiled[window.address] = nil
  set_content_box(window, box)
  return true
end

-- Center keeps the window's size and puts its frame, titlebar included, in
-- the middle of the area, its top never above the area's. As for a zone, a
-- zoomed window comes out of zoom first and a full-screen one stays.
local function center(window)
  local area = window and window.floating and (window.fullscreen or 0) < 2 and M.area(window.monitor)
  if not area then
    return false
  end
  local zoomed = (window.fullscreen or 0) == 1
  if zoomed then
    unzoom(window)
  end
  remembered[window.address] = remembered[window.address] or content_box(window)
  local frame = frame_of(window)
  local middle = {
    x = area.x + math.floor((area.width - frame.w) / 2),
    y = area.y + math.max(0, math.floor((area.height - frame.h) / 2)),
    w = frame.w,
    h = frame.h,
  }
  place(window, middle)
  waiting[window.address] = zoomed and function(current)
    local now = frame_of(current)
    if math.abs(now.x - middle.x) <= 1 and math.abs(now.y - middle.y) <= 1 then
      center(current)
    end
  end or nil
  return true
end

-- A tiled window dragged by its titlebar takes back its own size first, under
-- the pointer at the same place along its width, as on a Mac.
local function drag_start(window)
  if not window then
    return
  end
  if not tiled[window.address] then
    remembered[window.address] = nil
    return
  end
  local box = remembered[window.address]
  remembered[window.address] = nil
  tiled[window.address] = nil
  if not box then
    return
  end

  local cursor = hl.get_cursor_pos() or { x = window.at.x, y = window.at.y }
  local along = (cursor.x - window.at.x) / math.max(1, window.size.x)
  set_content_box(window, { x = math.floor(cursor.x - box.w * along), y = window.at.y, w = box.w, h = box.h })
end

-- Full screen ------------------------------------------------------------

local function block_end(id)
  return ((id - 1) // SLOTS + 1) * SLOTS
end

-- Where Full Screen takes a window from the Space `origin`: the Space just to
-- its right. When that one is taken, it and the ones after it up to the first
-- free slot move one along to make room. `taken` holds the ids that exist and
-- `pinned` those with a layout of their own, which stays with its number
-- (workspace-modes keeps it by id), so a pinned Space never moves. Nil when
-- the monitor's ten slots are full from there on, or a pinned Space is in the
-- way: the window then goes full screen where it is.
function M.plan_space(origin, taken, pinned)
  pinned = pinned or {}
  local last = block_end(origin)
  local space = origin + 1
  if space > last then
    return nil
  end

  local free = space
  while taken[free] do
    if pinned[free] then
      return nil
    end
    free = free + 1
    if free > last then
      return nil
    end
  end

  local shifts = {}
  for id = free - 1, space, -1 do
    table.insert(shifts, { from = id, to = id + 1 })
  end
  return { space = space, shifts = shifts }
end

-- Once the full-screen Space has gone, the Spaces moved along for it move
-- back, each only into a slot that is free again and none that has since
-- taken a layout of its own. `shifted` lists their ids after the move, in
-- order.
function M.plan_return(shifted, taken, pinned)
  pinned = pinned or {}
  local now = {}
  for id, present in pairs(taken) do
    now[id] = present
  end

  local moves = {}
  for _, id in ipairs(shifted) do
    if now[id] and not now[id - 1] and not pinned[id] then
      table.insert(moves, { from = id, to = id - 1 })
      now[id] = nil
      now[id - 1] = true
    end
  end
  return moves
end

local function taken_in_block(id)
  local first, last = block_end(id) - SLOTS + 1, block_end(id)
  local taken = {}
  for _, workspace in ipairs(hl.get_workspaces()) do
    if not workspace.special and workspace.id >= first and workspace.id <= last then
      taken[workspace.id] = true
    end
  end
  return taken
end

local function pinned_in_block(id)
  local modes = package.loaded["default.hypr.workspace-modes"]
  local pinned = {}
  if type(modes) == "table" and modes.has_mode then
    for slot = block_end(id) - SLOTS + 1, block_end(id) do
      pinned[slot] = modes.has_mode(slot) or nil
    end
  end
  return pinned
end

local function tag(window, name, on)
  hl.dispatch(hl.dsp.window.tag({ tag = (on and "+" or "-") .. name, window = window }))
end

local function set_tags(address, record, on)
  local window = address and hl.get_window("address:" .. address)
  if window then
    tag(window, SPACE_TAG .. record.origin, on)
    tag(window, SHIFT_TAG .. #record.shifted, on)
  end
end

-- Every record of a full-screen Space, open or closing, names Spaces by id.
-- A Space moving changes its id under all of them, not only the one that
-- moved it: Chromium going full screen from Space 1 moves foot's full-screen
-- Space 2 to 3, and foot's way back must say 3.
local function each_record(fn)
  for address, record in pairs(spaces) do
    fn(record, address)
  end
  for _, record in pairs(closing) do
    fn(record, nil)
  end
end

local function renumbered(from, to)
  local moved_closing = {}
  each_record(function(record, address)
    if record.origin == from then
      set_tags(address, record, false)
      record.origin = to
      set_tags(address, record, true)
    end
    if record.space == from then
      record.space = to
    end
    for index, id in ipairs(record.shifted) do
      if id == from then
        record.shifted[index] = to
      end
    end
  end)
  for id, record in pairs(closing) do
    if id == from then
      moved_closing[to] = record
    else
      moved_closing[id] = record
    end
  end
  closing = moved_closing
end

local function renumber(from, to)
  local workspace = hl.get_workspace(from)
  if not workspace then
    return
  end
  if o.workspaces and o.workspaces.renumber then
    o.workspaces.renumber(workspace, to)
  else
    hl.dispatch(hl.dsp.workspace.change_id({ workspace = tostring(from), id = to }))
  end
  renumbered(from, to)
end

-- The record lives in the window's tags too, so a config reload, which
-- forgets this module's tables, still finds the way back.
local function remember_space(window, record)
  spaces[window.address] = record
  tag(window, SPACE_TAG .. record.origin, true)
  tag(window, SHIFT_TAG .. #record.shifted, true)
end

local function forget_space(address, record)
  set_tags(address, record, false)
  spaces[address] = nil
end

local function recover_spaces()
  for _, window in ipairs(hl.get_windows()) do
    local origin, count
    for _, name in ipairs(window.tags or {}) do
      origin = origin or tonumber(name:match("^" .. SPACE_TAG .. "(%d+)$"))
      count = count or tonumber(name:match("^" .. SHIFT_TAG .. "(%d+)$"))
    end
    local space = window.workspace and window.workspace.id
    if origin and space and space > 0 then
      local shifted = {}
      for id = space + 1, space + (count or 0) do
        table.insert(shifted, id)
      end
      spaces[window.address] = { origin = origin, space = space, shifted = shifted }
    end
  end
end

local function space_of(id)
  for address, record in pairs(spaces) do
    if record.space == id then
      return record, address
    end
  end
  return nil
end

-- The window whose full-screen Space this is, if it is one.
function M.fullscreen_window(id)
  local _, address = space_of(id)
  return address and hl.get_window("address:" .. address) or nil
end

-- A window gone full screen moves to a Space of its own, just right of the
-- one it was on, and the view slides over to it.
local function enter_space(window)
  local origin = window.workspace and window.workspace.id
  if not origin or origin < 1 or window.workspace.special or spaces[window.address] or space_of(origin) then
    return
  end

  local plan = M.plan_space(origin, taken_in_block(origin), pinned_in_block(origin))
  if not plan then
    return
  end

  for _, shift in ipairs(plan.shifts) do
    renumber(shift.from, shift.to)
  end
  -- Recorded after the moves, which renumber the other records.
  local shifted = {}
  for index = #plan.shifts, 1, -1 do
    table.insert(shifted, plan.shifts[index].to)
  end
  remember_space(window, { origin = origin, space = plan.space, shifted = shifted })
  hl.dispatch(hl.dsp.window.move({ workspace = tostring(plan.space), follow = true, window = window }))
end

-- Leaving full screen brings the window back to its Space, where it takes
-- its old frame again, with anything else opened over it. The Space empties
-- and goes; the Spaces moved along for it move back once it has. The view
-- follows only when the full-screen Space is the one showing: an app leaving
-- full screen, or closing, out of sight does not pull the view away.
local function leave_space(address, window)
  local record = spaces[address]
  if not record then
    return
  end
  local showing = hl.get_workspace(record.space)
  showing = showing and showing.visible == true
  forget_space(address, record)

  for _, other in ipairs(hl.get_workspace_windows(tostring(record.space))) do
    if other.address ~= address then
      hl.dispatch(hl.dsp.window.move({ workspace = tostring(record.origin), follow = false, window = other }))
    end
  end

  closing[record.space] = record
  if window and window.workspace and window.workspace.id == record.space then
    hl.dispatch(hl.dsp.window.move({ workspace = tostring(record.origin), follow = showing, window = window }))
  elseif showing then
    hl.dispatch(hl.dsp.focus({ workspace = tostring(record.origin) }))
  end
  if not hl.get_workspace(record.space) then
    M.space_removed(record.space)
  end
end

function M.space_removed(id)
  local record = closing[id]
  -- The Space is gone from every other record's list of moved Spaces too.
  each_record(function(other, address)
    for index = #other.shifted, 1, -1 do
      if other.shifted[index] == id then
        set_tags(address, other, false)
        table.remove(other.shifted, index)
        set_tags(address, other, true)
      end
    end
  end)
  if not record then
    return
  end
  closing[id] = nil
  for _, move in ipairs(M.plan_return(record.shifted, taken_in_block(record.origin), pinned_in_block(record.origin))) do
    renumber(move.from, move.to)
  end
end

-- Fullscreen changes come in pairs while a window is moved or Mission Control
-- shows it, off and straight back on. Only the state they settle in counts.
local function fullscreen_changed(window)
  local address = window.address
  hl.timer(function()
    local current = hl.get_window("address:" .. address)
    if not current then
      return
    end
    local mode = current.fullscreen or 0
    if spaces[address] and mode < 2 then
      leave_space(address, current)
    elseif not spaces[address] and mode >= 2 then
      enter_space(current)
    end
  end, { type = "oneshot", timeout = 1 })
end

-- A full-screen window carried to another Space by hand leaves its own
-- behind to close.
local function moved(window, workspace)
  local record = spaces[window.address]
  if record and workspace and workspace.id ~= record.space then
    forget_space(window.address, record)
    closing[record.space] = record
  end
end

local function closed(window)
  if spaces[window.address] then
    leave_space(window.address, nil)
  end
  remembered[window.address] = nil
  tiled[window.address] = nil
  waiting[window.address] = nil
  limits[window.address] = nil
  asked[window.address] = nil
end

-- Minimize ---------------------------------------------------------------

-- Called by omarchy-hyprland-window-minimize just before the window leaves:
-- its snapshot flies into its app's Dock icon, or to the middle of the
-- Dock's edge when the Dock has published none for it.
function M.minimize_flight(address)
  local fly = plugin("minimize_flight")
  local window = fly and hl.get_window("address:" .. tostring(address))
  if not window or not window.monitor then
    return false
  end

  local dock = docks[window.monitor.name] or {}
  local icon = dock.icons and dock.icons[window.address]
  if not icon then
    local area = M.area(window.monitor)
    if not area then
      return false
    end
    local size = 48
    local edge = dock.edge or "bottom"
    icon = { x = area.x + math.floor((area.width - size) / 2), y = area.y + area.height - size, w = size, h = size }
    if edge == "left" then
      icon = { x = area.x, y = area.y + math.floor((area.height - size) / 2), w = size, h = size }
    elseif edge == "right" then
      icon = { x = area.x + area.width - size, y = area.y + math.floor((area.height - size) / 2), w = size, h = size }
    end
  end
  return fly({ window = selector(window), x = icon.x, y = icon.y, w = icon.w, h = icon.h }) == true
end

-- Entry points ------------------------------------------------------------

local function target(address)
  if address then
    return hl.get_window("address:" .. address)
  end
  return hl.get_active_window()
end

-- As in monitor-workspaces: the keybindings menu replays a bind through the
-- expression that builds it.
local function action(fn, expression)
  if o.bind_expressions then
    o.bind_expressions[fn] = expression
  end
  return fn
end

local function literal(value)
  return value == nil and "nil" or string.format("%q", value)
end

-- What the green traffic light's menu and the chords do to a window: a zone,
-- "center", "restore" or "fullscreen". The menu names its window and always
-- gives it a plain half; a chord takes the focused one, and pressed again
-- gives a half its next share.
function M.tile(what, address)
  return action(function()
    local window = target(address)
    if not window then
      return
    end
    if what == "fullscreen" then
      hl.dispatch(hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle", window = window }))
    elseif not window.floating then
      arrange(window, what)
    elseif what == "restore" then
      restore(window)
    elseif what == "center" then
      center(window)
    else
      tile(window, what, nil, not address and M.next_share(what, M.zone_of(window)) or nil)
    end
  end, "everest_windows.tile(" .. literal(what) .. (address and ", " .. literal(address) or "") .. ")")
end

-- App Exposé for a named application, from the Dock's Show All Windows and
-- the application switcher's Down arrow, when default.hypr.macos found the
-- matching Hymission. Its own chord and swipe live there, beside Mission
-- Control's.
function M.expose(class)
  return function()
    local macos = package.loaded["default.hypr.macos"]
    local overview = type(macos) == "table" and macos.overview_available and type(hl.plugin) == "table" and hl.plugin.hymission
    if overview and type(class) == "string" and class:match("^[%w._-]+$") then
      overview.open("forceall,class:" .. class)
    end
  end
end

-- The Dock publishes where it stands on a monitor whenever that changes:
-- the band it keeps out along its edge (0 while it hides) and the rect of
-- each window's app icon, in layout coordinates.
function M.dock(monitor, edge, band, icons)
  return function()
    local before = docks[monitor]
    docks[monitor] = { edge = edge, band = band, icons = icons or {} }
    if (tonumber(band) or 0) <= 0 or (before and before.band == band) then
      return
    end
    for address, settled in pairs(waiting) do
      local window = hl.get_window("address:" .. address)
      if not window then
        waiting[address] = nil
      elseif window.monitor and window.monitor.name == monitor then
        waiting[address] = nil
        settled(window)
      end
    end
  end
end

local function on(event, handler)
  local ok, error = pcall(hl.on, event, handler)
  if not ok then
    hl.notification.create({ text = "Everest window management: " .. tostring(error), timeout = 5000, icon = 0 })
  end
end

-- Chords: the system's quick actions plane, with arrows for halves as a Mac's
-- Control-Globe-arrows, and the quarters, Fill and the way back where
-- window tilers on the Mac keep them.
-- Pressing a half again gives it two thirds of the screen, then a third.
local function bind_chords()
  o.bind("SUPER + CTRL + ALT + LEFT", "Tile window to the left half", M.tile("left"))
  o.bind("SUPER + CTRL + ALT + RIGHT", "Tile window to the right half", M.tile("right"))
  o.bind("SUPER + CTRL + ALT + UP", "Tile window to the top half", M.tile("top"))
  o.bind("SUPER + CTRL + ALT + DOWN", "Tile window to the bottom half", M.tile("bottom"))
  o.bind("SUPER + CTRL + ALT + U", "Tile window to the top-left quarter", M.tile("top-left"))
  o.bind("SUPER + CTRL + ALT + I", "Tile window to the top-right quarter", M.tile("top-right"))
  o.bind("SUPER + CTRL + ALT + J", "Tile window to the bottom-left quarter", M.tile("bottom-left"))
  o.bind("SUPER + CTRL + ALT + K", "Tile window to the bottom-right quarter", M.tile("bottom-right"))
  o.bind("SUPER + CTRL + ALT + RETURN", "Fill the screen with the window", M.tile("fill"))
  o.bind("SUPER + CTRL + ALT + SPACE", "Center window", M.tile("center"))
  o.bind("SUPER + CTRL + ALT + BACKSPACE", "Return window to its previous size", M.tile("restore"))
end

function M.setup()
  on("window.open", M.keep_clear)
  on("window.fullscreen", fullscreen_changed)
  on("window.move_to_workspace", moved)
  on("window.close", closed)
  on("workspace.removed", function(workspace)
    if workspace then
      M.space_removed(workspace.id)
    end
  end)
  recover_spaces()

  -- Snapping a dragged window needs the titlebars build with its events.
  if plugin("snap_preview") and hl.get_config("plugin.hyprbars.snap_zones") ~= nil then
    hl.config({ plugin = { hyprbars = { snap_zones = true } } })
    on("hyprbars.snap_zone", function(window, zone, monitor)
      local frame = zone ~= "" and M.frame(M.area(monitor), zone, gaps())
      plugin("snap_preview")(frame or nil)
    end)
    on("hyprbars.snap_drop", function(window, zone, monitor)
      tile(window, zone, monitor)
    end)
    on("hyprbars.drag_start", drag_start)
  end

  bind_chords()
end

return M
