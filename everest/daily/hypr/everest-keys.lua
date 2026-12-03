-- Everest daily desktop: the rest of the Command key, Mac text editing, and
-- new homes for the Omarchy shortcuts those chords displace. Loaded at the end
-- of everest.lua, which provides everest_keys.send / everest_keys.is_terminal.
--
-- Rule of thumb, as on a Mac: Super (Command) chords belong to the app unless
-- the desktop owns them (Tab, Space, Q, W, H, M, `, Escape, Return, Shift+3/4/5,
-- Ctrl+F, Alt+F, F3). App chords reach the app as Control; terminals get the
-- equivalent readline key or nothing, never a stray control character.

local K = _G.everest_keys
local send, is_terminal = K.send, K.is_terminal

-- Press keys one after another: { { mods, key }, ... }.
local function press(steps)
  for index, step in ipairs(steps) do
    if index == 1 then
      send(step[1], step[2])
    else
      hl.timer(function() send(step[1], step[2]) end, { timeout = (index - 1) * 80, type = "oneshot" })
    end
  end
end
K.press = press

local function key(mods, name)
  return { { mods, name } }
end

-- spec = { app = steps, terminal = steps, apps = { [class] = steps } }
local function chord(spec)
  return function()
    local window = hl.get_active_window()
    local class = window and window.class or ""
    local action = spec.apps and spec.apps[class]
    if action == nil then
      if is_terminal(window) then
        action = spec.terminal
      else
        action = spec.app
      end
    end
    if action then
      press(action)
    end
  end
end

-- Every chord goes through map(), so hyprctl eval can replay it exactly:
--   hyprctl eval 'everest_keys.run("ALT + LEFT")'
K.specs = {}
local function map(keys, description, spec)
  K.specs[keys] = spec
  o.rebind(keys, description, chord(spec))
end
function K.run(keys)
  local spec = K.specs[keys]
  if spec then
    chord(spec)()
  end
end

local FILES = "org.gnome.Nautilus"

------------------------------------------------------------------------------
-- Text editing
------------------------------------------------------------------------------
local editing = {
  { "SUPER + LEFT", "Line start", { app = key("", "Home"), terminal = key("", "Home") } },
  { "SUPER + RIGHT", "Line end", { app = key("", "End"), terminal = key("", "End") } },
  { "SUPER + UP", "Document start (Files: enclosing folder)", { app = key("CTRL", "Home"), apps = { [FILES] = key("ALT", "Up") } } },
  { "SUPER + DOWN", "Document end (Files: open)", { app = key("CTRL", "End"), apps = { [FILES] = key("", "Return") } } },
  { "SUPER + SHIFT + LEFT", "Select to line start", { app = key("SHIFT", "Home") } },
  { "SUPER + SHIFT + RIGHT", "Select to line end", { app = key("SHIFT", "End") } },
  { "SUPER + SHIFT + UP", "Select to document start", { app = key("CTRL SHIFT", "Home") } },
  { "SUPER + SHIFT + DOWN", "Select to document end", { app = key("CTRL SHIFT", "End") } },
  { "ALT + LEFT", "Previous word", { app = key("CTRL", "Left"), terminal = key("ALT", "b") } },
  { "ALT + RIGHT", "Next word", { app = key("CTRL", "Right"), terminal = key("ALT", "f") } },
  { "ALT + SHIFT + LEFT", "Select previous word", { app = key("CTRL SHIFT", "Left") } },
  { "ALT + SHIFT + RIGHT", "Select next word", { app = key("CTRL SHIFT", "Right") } },
  { "ALT + BACKSPACE", "Delete previous word", { app = key("CTRL", "BackSpace"), terminal = key("CTRL", "w") } },
  { "SUPER + BACKSPACE", "Delete to line start (Files: move to Trash)", {
    app = { { "SHIFT", "Home" }, { "", "BackSpace" } },
    terminal = key("CTRL", "u"),
    apps = { [FILES] = key("", "Delete") },
  } },
}
for _, entry in ipairs(editing) do
  map(entry[1], entry[2], entry[3])
end

------------------------------------------------------------------------------
-- Command chords that belong to the app
------------------------------------------------------------------------------
-- Super+letter. A C V X (clipboard) and N T S O P F Z R L W Q H M are
-- handled in everest.lua.
for _, letter in ipairs({ "B", "D", "E", "G", "I", "J", "K", "U", "Y" }) do
  map("SUPER + " .. letter, "Command+" .. letter, { app = key("CTRL", letter) })
end
-- Numbers and punctuation: Super+key sends Ctrl+the same physical key, so it
-- follows the active layout. Sending by key name would not: Hyprland looks a
-- name up among unshifted keys, and on German QWERTZ "/", "[", "=" and "`"
-- are all shifted or AltGr keys. Super+1-9 select tab N, Super+0 is actual
-- size, and on a German keyboard Super+- / Super++ zoom out / in (on US:
-- Super+- / Super+=).
-- Codes: 10-19 digits 1-0, 20 -/ß, 21 =/´, 34 [/ü, 35 ]/+, 47 ;/ö, 48 '/ä,
-- 51 \/#, 61 //-. Code 49 (`/^) and 94 (DE <) cycle an app's windows.
local SAME_KEY = { 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 34, 35, 47, 48, 51, 61 }
for _, code in ipairs(SAME_KEY) do
  local name = "code:" .. code
  map("SUPER + " .. name, "Command+key " .. code, { app = key("CTRL", name) })
  -- Super+Shift+3/4/5 (codes 12-14) are screenshots; Shift on the digits
  -- stays with the desktop.
  if code >= 20 then
    map("SUPER + SHIFT + " .. name, "Command+Shift+key " .. code, { app = key("CTRL SHIFT", name) })
  end
end
-- Super+Shift+letter reaches the app as Ctrl+Shift+letter: reopen tab (T),
-- private window or new folder (N), save as (S), command palette (P)...
-- Files: Go to folder (G) and hidden files (.) use their Nautilus chords.
for byte = string.byte("A"), string.byte("Z") do
  local letter = string.char(byte)
  local spec = { app = key("CTRL SHIFT", letter) }
  if letter == "G" then
    spec.apps = { [FILES] = key("CTRL", "L") }
  end
  map("SUPER + SHIFT + " .. letter, "Command+Shift+" .. letter, spec)
end
map("SUPER + SHIFT + code:60", "Command+Shift+. (Files: hidden files)", { app = key("CTRL SHIFT", "code:60"), apps = { [FILES] = key("CTRL", "H") } })
------------------------------------------------------------------------------
-- Spaces on Control+number, as on a Mac
------------------------------------------------------------------------------
for slot = 1, 10 do
  o.rebind("CTRL + code:" .. (slot + 9), "Switch to Space " .. slot, o.workspaces.focus(slot))
end

------------------------------------------------------------------------------
-- New homes for the Omarchy shortcuts displaced above
------------------------------------------------------------------------------
-- App launchers: Super+Shift+letter → Super+Ctrl+Shift+letter. Re-run Omarchy's
-- own launcher file with o.bind redirected, so the launchers stay exactly what
-- Omarchy defines. A and G stay unbound there: Super+Ctrl+Shift+A is Agent
-- and Super+Ctrl+Shift+G is Google Messages; open ChatGPT and Signal from the
-- launcher instead.
local taken = { A = true, G = true }
local bind = o.bind
o.bind = function(keys, description, dispatcher, options)
  local letter = keys:match("^SUPER %+ SHIFT %+ (%u)$")
  if letter and not taken[letter] then
    bind("SUPER + CTRL + SHIFT + " .. letter, description, dispatcher, options)
  elseif keys == "SUPER + SHIFT + SLASH" then
    bind("SUPER + CTRL + SHIFT + SLASH", description, dispatcher, options)
  end
end
local launchers = (os.getenv("OMARCHY_PATH") or "/usr/share/omarchy") .. "/default/hypr/bindings/applications.lua"
local ok, err = pcall(dofile, launchers)
o.bind = bind
if not ok then
  hl.notification.create({ text = "Everest: could not move the app launchers: " .. tostring(err), timeout = 8000, icon = 0 })
end
-- Super+Shift+Return stays the browser; Activity (btop) is defined in
-- Omarchy's utilities, not the launcher file.
o.rebind("SUPER + SHIFT + RETURN", "Browser", { omarchy = "browser" })
o.bind("SUPER + CTRL + SHIFT + T", "Activity", { tui = "btop" })
-- Super+Shift+/ (US) goes to the app with the other same-key chords above;
-- Passwords moved to Super+Ctrl+Shift+/.
hl.unbind("SUPER + SHIFT + SLASH")
o.bind("SUPER + CTRL + G", "Toggle window grouping", hl.dsp.group.toggle())
o.bind("SUPER + CTRL + J", "Toggle window split", hl.dsp.layout("togglesplit"))
o.bind("SUPER + CTRL + ALT + K", "Keybindings", "omarchy-menu-keybindings")
o.bind("SUPER + ALT + I", "Switch input language", "omarchy-input-method cycle")
o.bind("SUPER + ALT + SHIFT + I", "Switch input language back", "omarchy-input-method cycle back")
o.bind("SUPER + CTRL + SLASH", "Monitor scaling up", "omarchy-hyprland-monitor-scaling up")
o.bind("SUPER + ALT + BACKSPACE", "Toggle transparency on a window", "omarchy-hyprland-window-transparency-toggle")
for direction, name in pairs({ l = "LEFT", r = "RIGHT", u = "UP", d = "DOWN" }) do
  o.bind("SUPER + CTRL + ALT + " .. name, "Focus window " .. name:lower(), hl.dsp.focus({ direction = direction }))
  o.bind("SUPER + CTRL + ALT + SHIFT + " .. name, "Swap window " .. name:lower(), hl.dsp.window.swap({ direction = direction }))
end
o.bind("SUPER + CTRL + ALT + code:20", "Expand window left", hl.dsp.window.resize({ x = -100, y = 0, relative = true }))
o.bind("SUPER + CTRL + ALT + code:21", "Shrink window left", hl.dsp.window.resize({ x = 100, y = 0, relative = true }))
o.bind("SUPER + CTRL + ALT + SHIFT + code:20", "Shrink window up", hl.dsp.window.resize({ x = 0, y = -100, relative = true }))
o.bind("SUPER + CTRL + ALT + SHIFT + code:21", "Expand window down", hl.dsp.window.resize({ x = 0, y = 100, relative = true }))

-- For hyprctl eval checks: everest_keys.chord(spec)() acts as a key press.
K.chord = chord
