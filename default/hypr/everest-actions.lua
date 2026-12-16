-- everest_actions: the Everest desktop's window, Space, Dock and panel actions
-- under stable names, answered as JSON. docs/everest-actions.md is the
-- reference; default/everest/actions.json is the catalog every transport
-- (this module, the shell's everest.actions IPC target, omarchy-everest-action
-- and the MCP server) reads names, arguments and capabilities from.
--
-- From outside the compositor:
--   hyprctl repl 'return everest_actions.call("windows.list")'
--   hyprctl repl 'return everest_actions.call("windows.tile", { region = "left" })'
--   hyprctl eval 'everest_actions.call("spaces.switch", "{\"space\": 2}")'
-- `repl` prints what the call returns; `eval` runs it and prints only "ok".
--
-- Actions the shell owns are passed on to it and answered with
-- { forwarded = "shell" }; actions that run in the caller's own process
-- (window screenshots, typing) are refused here with code "host_only".

local json = require("default.hypr.everest-json")
local paths = require("default.hypr.paths")

local M = { version = 1, json = json }

local MINIMIZED = "special:minimized"
local MINIMIZED_TAG = "omarchy-minimized-from-"
-- Space between a tiled window and the screen edge, and between two tiles.
local TILE_GAP = 8

-- Catalog -------------------------------------------------------------------

local function read_file(path)
  local file = io.open(path, "r")
  if not file then
    return nil
  end
  local text = file:read("a")
  file:close()
  return text
end

M.catalog_path = paths.omarchy_path .. "/default/everest/actions.json"

local catalog, by_name = nil, {}

local function load_catalog()
  if catalog then
    return catalog
  end
  local text = read_file(M.catalog_path)
  local ok, decoded = pcall(json.decode, text or "")
  if not ok or type(decoded) ~= "table" or type(decoded.actions) ~= "table" then
    catalog = { version = 1, capabilities = {}, actions = json.array() }
  else
    catalog = decoded
  end
  for _, action in ipairs(catalog.actions) do
    by_name[action.name] = action
  end
  return catalog
end

-- Errors --------------------------------------------------------------------

local function raise(code, message)
  error({ everest = true, code = code, message = message }, 0)
end

-- A dispatch reports failure in its result instead of raising.
local function dispatch(dispatcher)
  local result = hl.dispatch(dispatcher)
  if type(result) == "table" and result.ok == false then
    raise("failed", tostring(result.error or "the compositor refused the action"))
  end
  return result
end

-- Arguments ------------------------------------------------------------------

local function validate(spec, args)
  local fields = spec.args or {}
  for key, given in pairs(args) do
    local field = fields[key]
    if type(key) ~= "string" or not field then
      raise("invalid_args", "unknown argument " .. tostring(key) .. " for " .. spec.name)
    end
    -- Loop variables are constants in Lua 5.5.
    local value = given
    local kind = field.type
    if kind == "integer" then
      if type(value) == "string" and value:match("^-?%d+$") then
        value = math.tointeger(tonumber(value))
      end
      if type(value) ~= "number" or value % 1 ~= 0 then
        raise("invalid_args", key .. " must be a whole number")
      end
      args[key] = math.tointeger(value)
    elseif kind == "boolean" then
      if value == "true" or value == "false" then
        value = value == "true"
      end
      if type(value) ~= "boolean" then
        raise("invalid_args", key .. " must be true or false")
      end
      args[key] = value
    elseif kind == "string" then
      if type(value) ~= "string" then
        raise("invalid_args", key .. " must be text")
      end
    end
    if field.enum then
      local allowed = false
      for _, option in ipairs(field.enum) do
        allowed = allowed or option == args[key]
      end
      if not allowed then
        raise("invalid_args", key .. " must be one of: " .. table.concat(field.enum, ", "))
      end
    end
  end
  for key, field in pairs(fields) do
    if field.required and args[key] == nil then
      raise("invalid_args", spec.name .. " needs " .. key)
    end
  end
  return args
end

-- Shapes -----------------------------------------------------------------------

local function hex_id(value)
  if type(value) == "number" then
    return string.format("%x", math.tointeger(value) or 0)
  end
  return value ~= nil and tostring(value) or json.null
end

-- The Space in a minimized-from tag; dynamic tags carry a trailing "*".
local function tag_space(tag)
  local plain = tostring(tag):gsub("%*$", "")
  if plain:sub(1, #MINIMIZED_TAG) ~= MINIMIZED_TAG then
    return nil, plain
  end
  return math.tointeger(tonumber(plain:sub(#MINIMIZED_TAG + 1):match("^%d+$") or "")), plain
end

local function minimized_from(window)
  for _, tag in ipairs(window.tags or {}) do
    local space = tag_space(tag)
    if space then
      return space
    end
  end
  return nil
end

local FULLSCREEN = { [0] = "none", [1] = "zoom", [2] = "fullscreen", [3] = "fullscreen" }

local function space_mode(id)
  local loaded = package.loaded["default.hypr.workspace-modes"]
  if type(loaded) == "table" and type(loaded.mode) == "function" then
    local mode = loaded.mode(id)
    if mode then
      return mode
    end
  end
  return nil
end

function M.window_json(window)
  local active = hl.get_active_window()
  local workspace = window.workspace
  local minimized = workspace ~= nil and workspace.name == MINIMIZED
  local special = workspace ~= nil and workspace.special == true
  local at, size = window.at or {}, window.size or {}
  return {
    id = window.address,
    stable_id = hex_id(window.stable_id),
    app = window.class or "",
    title = window.title or "",
    pid = window.pid or json.null,
    space = (workspace and not special) and workspace.id or json.null,
    special = special and not minimized and workspace.name or json.null,
    minimized = minimized,
    minimized_from = minimized and (minimized_from(window) or json.null) or json.null,
    monitor = window.monitor and window.monitor.name or json.null,
    x = at.x or json.null,
    y = at.y or json.null,
    width = size.x or json.null,
    height = size.y or json.null,
    floating = window.floating == true,
    fullscreen = FULLSCREEN[window.fullscreen or 0] or "none",
    focused = active ~= nil and active.address == window.address,
    pinned = window.pinned == true,
    xwayland = window.xwayland == true,
  }
end

local function usable_area(monitor)
  local scale = monitor.scale or 1
  local width = math.floor((monitor.width or 0) / scale)
  local height = math.floor((monitor.height or 0) / scale)
  if (monitor.transform or 0) % 2 == 1 then
    width, height = height, width
  end
  local reserved = monitor.reserved or {}
  return {
    x = math.floor((monitor.x or 0) + (reserved.left or 0)),
    y = math.floor((monitor.y or 0) + (reserved.top or 0)),
    width = math.floor(width - (reserved.left or 0) - (reserved.right or 0)),
    height = math.floor(height - (reserved.top or 0) - (reserved.bottom or 0)),
  }
end
M.usable_area = usable_area

local function monitor_json(monitor)
  local scale = monitor.scale or 1
  local width = math.floor((monitor.width or 0) / scale)
  local height = math.floor((monitor.height or 0) / scale)
  if (monitor.transform or 0) % 2 == 1 then
    width, height = height, width
  end
  return {
    name = monitor.name,
    description = monitor.description or "",
    x = monitor.x or 0,
    y = monitor.y or 0,
    width = width,
    height = height,
    scale = scale,
    focused = monitor.focused == true,
    space = monitor.active_workspace and monitor.active_workspace.id or json.null,
    usable = usable_area(monitor),
  }
end

-- Where a window goes when tiled into a region of its monitor's usable area.
function M.tile_area(area, region)
  local gap = TILE_GAP
  local x, y = area.x + gap, area.y + gap
  local width, height = area.width - 2 * gap, area.height - 2 * gap
  local half_width = math.floor((width - gap) / 2)
  local half_height = math.floor((height - gap) / 2)
  local right_x = x + half_width + gap
  local lower_y = y + half_height + gap
  local regions = {
    fill = { x, y, width, height },
    left = { x, y, half_width, height },
    right = { right_x, y, width - half_width - gap, height },
    top = { x, y, width, half_height },
    bottom = { x, lower_y, width, height - half_height - gap },
    ["top-left"] = { x, y, half_width, half_height },
    ["top-right"] = { right_x, y, width - half_width - gap, half_height },
    ["bottom-left"] = { x, lower_y, half_width, height - half_height - gap },
    ["bottom-right"] = { right_x, lower_y, width - half_width - gap, height - half_height - gap },
  }
  local spot = regions[region]
  if not spot then
    return nil
  end
  return { x = spot[1], y = spot[2], width = spot[3], height = spot[4] }
end

-- Windows ----------------------------------------------------------------------

local function selector(window)
  return "address:" .. window.address
end

local function find_window(id)
  if type(id) ~= "string" or not id:match("^0x%x+$") then
    raise("invalid_args", "window must be a window id such as 0x55d1c0a3b2f0, or \"active\"")
  end
  local window = hl.get_window("address:" .. id)
  if not window then
    raise("not_found", "No window " .. id)
  end
  return window
end

local function resolve_window(args, required)
  local id = args.window
  if id == nil or id == "" then
    if required then
      raise("invalid_args", "needs window")
    end
    id = "active"
  end
  if id == "active" then
    local window = hl.get_active_window()
    if not window then
      raise("not_found", "No window is focused")
    end
    return window
  end
  return find_window(id)
end

local function refreshed(window)
  return hl.get_window(selector(window)) or window
end

local function is_minimized(window)
  return window.workspace ~= nil and window.workspace.name == MINIMIZED
end

local function forget_minimized(window)
  for _, tag in ipairs(window.tags or {}) do
    local space, plain = tag_space(tag)
    if space then
      dispatch(hl.dsp.window.tag({ tag = "-" .. plain, window = selector(window) }))
    end
  end
end

local function focused_space()
  local monitor = hl.get_active_monitor()
  local workspace = monitor and monitor.active_workspace
  return workspace and workspace.id or nil
end

-- Back on the Space it was minimized from, or the one in front of the user.
local function restore(window)
  local space = minimized_from(window) or focused_space()
  if not space or space < 1 then
    raise("unavailable", "No Space to restore the window to")
  end
  forget_minimized(window)
  dispatch(hl.dsp.window.move({ workspace = tostring(space), window = selector(window) }))
  dispatch(hl.dsp.focus({ window = selector(window) }))
  dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = selector(window) }))
end

-- Without a Dock there is nowhere to bring a minimized window back from.
local function dock_off()
  local override = os.getenv("OMARCHY_SHELL_CONFIG")
  local text = read_file((override and override ~= "") and override or paths.config_home .. "/omarchy/shell.json")
  if not text then
    return false
  end
  local ok, config = pcall(json.decode, text)
  return ok and type(config) == "table" and type(config.dock) == "table" and config.dock.visibility == "off"
end

local handlers = {}
M.handlers = handlers

handlers["windows.list"] = function(args)
  local include_minimized = args.include_minimized ~= false
  local windows = {}
  for _, window in ipairs(hl.get_windows()) do
    local keep = window.mapped ~= false
    if keep and args.space then
      keep = window.workspace ~= nil and window.workspace.id == args.space
    end
    if keep and not include_minimized then
      keep = not is_minimized(window)
    end
    if keep then
      table.insert(windows, window)
    end
  end
  -- Most recently focused first; windows never focused go last.
  table.sort(windows, function(a, b)
    local left, right = a.focus_history_id or -1, b.focus_history_id or -1
    if left < 0 then left = math.huge end
    if right < 0 then right = math.huge end
    if left == right then
      return tostring(a.address) < tostring(b.address)
    end
    return left < right
  end)
  local list = json.array()
  for _, window in ipairs(windows) do
    table.insert(list, M.window_json(window))
  end
  return list
end

handlers["windows.active"] = function()
  local window = hl.get_active_window()
  return window and M.window_json(window) or json.null
end

handlers["windows.focus"] = function(args)
  local window = resolve_window(args, true)
  if is_minimized(window) then
    restore(window)
  else
    dispatch(hl.dsp.focus({ window = selector(window) }))
    dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = selector(window) }))
  end
  return M.window_json(refreshed(window))
end

handlers["windows.move"] = function(args)
  local window = resolve_window(args)
  if args.space ~= nil then
    if args.x ~= nil or args.y ~= nil then
      raise("invalid_args", "move to a Space or to x and y, not both")
    end
    if args.space < 1 then
      raise("invalid_args", "space must be 1 or more")
    end
    forget_minimized(window)
    dispatch(hl.dsp.window.move({ workspace = tostring(args.space), follow = false, window = selector(window) }))
  elseif args.x ~= nil and args.y ~= nil then
    if not window.floating then
      raise("invalid_state", "Only a floating window has a position of its own; tile it with windows.tile instead")
    end
    dispatch(hl.dsp.window.move({ x = args.x, y = args.y, window = selector(window) }))
  else
    raise("invalid_args", "windows.move needs space, or x and y")
  end
  return M.window_json(refreshed(window))
end

handlers["windows.resize"] = function(args)
  local window = resolve_window(args)
  if not window.floating then
    raise("invalid_state", "Only a floating window has a size of its own")
  end
  if args.width < 50 or args.height < 50 then
    raise("invalid_args", "width and height must be at least 50")
  end
  dispatch(hl.dsp.window.resize({ x = args.width, y = args.height, window = selector(window) }))
  return M.window_json(refreshed(window))
end

handlers["windows.tile"] = function(args)
  local window = resolve_window(args)
  if is_minimized(window) then
    restore(window)
    window = refreshed(window)
  end
  if (window.fullscreen or 0) ~= 0 then
    dispatch(hl.dsp.window.fullscreen({ action = "unset", window = selector(window) }))
  end
  if args.region == "grid" then
    dispatch(hl.dsp.window.float({ action = "off", window = selector(window) }))
    return { window = M.window_json(refreshed(window)), area = json.null }
  end
  if not window.floating then
    dispatch(hl.dsp.window.float({ action = "on", window = selector(window) }))
  end
  if args.region == "center" then
    dispatch(hl.dsp.window.center({ window = selector(window) }))
    return { window = M.window_json(refreshed(window)), area = json.null }
  end
  local monitor = window.monitor or hl.get_active_monitor()
  local area = M.tile_area(usable_area(monitor), args.region)
  dispatch(hl.dsp.window.resize({ x = area.width, y = area.height, window = selector(window) }))
  dispatch(hl.dsp.window.move({ x = area.x, y = area.y, window = selector(window) }))
  dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = selector(window) }))
  return { window = M.window_json(refreshed(window)), area = area }
end

handlers["windows.minimize"] = function(args)
  local window = resolve_window(args)
  if is_minimized(window) then
    return M.window_json(window)
  end
  local space = window.workspace and window.workspace.id
  if not space or space < 1 then
    raise("invalid_state", "Only a window on a Space can be minimized")
  end
  if dock_off() then
    raise("unavailable", "The Dock is off, so a minimized window could not be brought back")
  end
  forget_minimized(window)
  dispatch(hl.dsp.window.tag({ tag = "+" .. MINIMIZED_TAG .. space, window = selector(window) }))
  dispatch(hl.dsp.window.move({ workspace = MINIMIZED, follow = false, window = selector(window) }))
  -- Focus would otherwise stay with the minimized window, and the next window
  -- opened would join it on the hidden workspace.
  dispatch(hl.dsp.focus({ workspace = tostring(space) }))
  return M.window_json(refreshed(window))
end

handlers["windows.restore"] = function(args)
  local window = resolve_window(args, true)
  if not is_minimized(window) then
    raise("invalid_state", "The window is not minimized")
  end
  restore(window)
  return M.window_json(refreshed(window))
end

handlers["windows.fullscreen"] = function(args)
  local window = resolve_window(args)
  local mode = args.mode == "zoom" and "maximized" or "fullscreen"
  local action = ({ toggle = "toggle", on = "set", off = "unset" })[args.state or "toggle"]
  dispatch(hl.dsp.window.fullscreen({ mode = mode, action = action, window = selector(window) }))
  return M.window_json(refreshed(window))
end

handlers["windows.close"] = function(args)
  local window = resolve_window(args, true)
  dispatch(hl.dsp.window.close({ window = selector(window) }))
  return { closing = window.address }
end

-- Spaces and monitors -------------------------------------------------------------

handlers["spaces.list"] = function()
  local spaces = {}
  for _, workspace in ipairs(hl.get_workspaces()) do
    table.insert(spaces, workspace)
  end
  table.sort(spaces, function(a, b) return (a.id or 0) < (b.id or 0) end)
  local list = json.array()
  for _, workspace in ipairs(spaces) do
    local monitor = workspace.monitor
    local shown = monitor and monitor.active_workspace and monitor.active_workspace.id == workspace.id
    if workspace.special then
      shown = monitor and monitor.active_special_workspace and monitor.active_special_workspace.id == workspace.id
    end
    table.insert(list, {
      id = workspace.id,
      name = workspace.name or tostring(workspace.id),
      special = workspace.special == true,
      monitor = monitor and monitor.name or json.null,
      shown = shown == true,
      windows = workspace.windows or 0,
      layout = (not workspace.special and space_mode(workspace.id)) or workspace.tiled_layout or json.null,
    })
  end
  return list
end

handlers["spaces.switch"] = function(args)
  if args.space < 1 then
    raise("invalid_args", "space must be 1 or more")
  end
  dispatch(hl.dsp.focus({ workspace = tostring(args.space) }))
  local workspace = hl.get_workspace(tostring(args.space))
  return { space = args.space, monitor = workspace and workspace.monitor and workspace.monitor.name or json.null }
end

handlers["monitors.list"] = function()
  local list = json.array()
  for _, monitor in ipairs(hl.get_monitors()) do
    table.insert(list, monitor_json(monitor))
  end
  return list
end

handlers["overview.toggle"] = function()
  local macos = package.loaded["default.hypr.macos"]
  local hymission = hl.plugin and hl.plugin.hymission
  if type(macos) ~= "table" or not macos.overview_available or not hymission then
    raise("unavailable", "Mission Control needs the Everest compositor stack with Hymission loaded")
  end
  hymission.toggle("onlycurrentworkspace")
  return { available = true }
end

-- Applications ----------------------------------------------------------------------

handlers["apps.quit"] = function(args)
  local closing = json.array()
  for _, window in ipairs(hl.get_windows()) do
    if window.class == args.app then
      dispatch(hl.dsp.window.close({ window = selector(window) }))
      table.insert(closing, window.address)
    end
  end
  if #closing == 0 then
    raise("not_found", "No windows of " .. args.app)
  end
  return { closing = closing }
end

-- Input ------------------------------------------------------------------------------

handlers["input.shortcut"] = function(args)
  local window = resolve_window(args)
  dispatch(hl.dsp.send_shortcut({ mods = args.mods or "", key = args.key, window = selector(window) }))
  return { window = window.address }
end

-- Entry points ----------------------------------------------------------------------

local function shell_quote(value)
  return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

local function envelope(name, ok, payload)
  if ok then
    return { ok = true, action = name, result = payload == nil and json.null or payload }
  end
  return { ok = false, action = name, error = payload }
end

-- The call as a Lua table: { ok, action, result } or { ok = false, action, error = { code, message } }.
function M.run(name, args)
  load_catalog()
  if type(name) ~= "string" then
    return envelope(tostring(name), false, { code = "unknown_action", message = "Name an action, such as windows.list" })
  end
  local spec = by_name[name]
  if not spec then
    return envelope(name, false, { code = "unknown_action", message = "No action " .. name .. "; everest_actions.list() names them all" })
  end

  if type(args) == "string" then
    local ok, decoded = pcall(json.decode, args ~= "" and args or "{}")
    if not ok or type(decoded) ~= "table" then
      return envelope(name, false, { code = "invalid_args", message = "Arguments must be a JSON object: " .. tostring(decoded) })
    end
    args = decoded
  elseif args == nil then
    args = {}
  elseif type(args) ~= "table" then
    return envelope(name, false, { code = "invalid_args", message = "Arguments must be a table or a JSON object" })
  end

  local ok, result = pcall(function()
    validate(spec, args)
    if spec.owner == "shell" then
      hl.exec_cmd("omarchy-shell -q everest.actions call " .. shell_quote(name) .. " " .. shell_quote(json.encode(args)))
      return { forwarded = "shell" }
    end
    local handler = handlers[name]
    if spec.owner == "host" or not handler then
      raise("host_only", name .. " runs in the caller's process: use omarchy-everest-action " .. name)
    end
    return handler(args)
  end)
  if ok then
    return envelope(name, true, result)
  end
  if type(result) == "table" and result.everest then
    return envelope(name, false, { code = result.code, message = result.message })
  end
  return envelope(name, false, { code = "failed", message = tostring(result) })
end

-- The call as JSON text, for hyprctl repl and the shell.
function M.call(name, args)
  return json.encode(M.run(name, args))
end

-- The catalog as JSON text.
function M.list()
  return json.encode(load_catalog())
end

_G.everest_actions = M
return M
