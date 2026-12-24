-- Command semantics for the opt-in macOS desktop: Super is the Command key.
-- Loaded by default.hypr.macos, after the default and personal bindings, so
-- the chords below replace Omarchy's window-manager actions on them. The keymap
-- is documented in dev/macos/README.md.
if _G.omarchy_macos_desktop ~= true then
  return
end

-- The same split press as bindings/clipboard.lua: explicit modifiers reach the
-- focused surface past the physically held Super, and the release follows on a
-- timer because send_shortcut can leave synthetic key state stuck.
local function send(mods, key)
  hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "down" }))
  hl.timer(function()
    hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "up" }))
  end, { timeout = 50, type = "oneshot" })
end

-- The terminal tag from default/hypr/apps/terminals.lua. Dynamic tags carry a
-- trailing "*".
local function is_terminal(window)
  for _, tag in ipairs(window and window.tags or {}) do
    if tag:gsub("%*$", "") == "terminal" then
      return true
    end
  end

  return false
end

-- Command+key reaches the application as Control+key. A terminal reads
-- Control+letter as a control character (^S stops output, ^Z suspends the
-- job), so there the chord runs its terminal action, or does nothing.
local function command(mods, key, in_terminal)
  return function()
    local window = hl.get_active_window()
    if not is_terminal(window) then
      send(mods, key)
    elseif in_terminal then
      in_terminal(window)
    end
  end
end

local function close(window)
  hl.dispatch(hl.dsp.window.close({ window = window }))
end

-- Command+Q quits the application: every window of the active one's class,
-- minimized ones included, the way the Dock's Quit does. Nothing is focused,
-- nothing quits.
local function quit_application()
  local active = hl.get_active_window()
  if not active or (active.class or "") == "" then
    return
  end

  for _, window in ipairs(hl.get_windows()) do
    if window.class == active.class then
      close(window)
    end
  end
end

-- Command+` steps through the active application's windows on this Space in
-- the order they were opened. Following focus history instead would only ever
-- swap the two most recent windows.
local function cycle_application_windows(step)
  return function()
    local active = hl.get_active_window()
    if not active or not active.workspace then
      return
    end

    local windows = {}
    for _, window in ipairs(hl.get_workspace_windows(tostring(active.workspace.id))) do
      if window.class == active.class then
        table.insert(windows, window)
      end
    end
    if #windows < 2 then
      return
    end
    -- Stable ids are hexadecimal and count up as windows are created.
    table.sort(windows, function(a, b)
      return (tonumber(a.stable_id, 16) or 0) < (tonumber(b.stable_id, 16) or 0)
    end)

    for index, window in ipairs(windows) do
      if window.address == active.address then
        local target = windows[(index - 1 + step) % #windows + 1]
        hl.dispatch(hl.dsp.focus({ window = target }))
        hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = target }))
        return
      end
    end
  end
end

local new_terminal = o.launch_terminal()

o.rebind("SUPER + Q", "Quit application", quit_application)
o.rebind("SUPER + W", "Close tab or window", command("CTRL", "W", close))
o.rebind("SUPER + N", "New window", command("CTRL", "N", function() new_terminal() end))
o.rebind("SUPER + T", "New tab", command("CTRL", "T"))
o.rebind("SUPER + S", "Save", command("CTRL", "S"))
o.rebind("SUPER + O", "Open", command("CTRL", "O"))
o.rebind("SUPER + P", "Print", command("CTRL", "P"))
o.rebind("SUPER + F", "Find", command("CTRL", "F"))
o.rebind("SUPER + Z", "Undo", command("CTRL", "Z"))
o.rebind("SUPER + SHIFT + Z", "Redo", command("CTRL SHIFT", "Z"))
o.rebind("SUPER + R", "Reload", command("CTRL", "R"))
o.rebind("SUPER + L", "Location bar", command("CTRL", "L"))
-- With no window focused the desktop is the application, and its settings are
-- System Settings. Terminals do nothing on this chord, as with the others.
o.rebind("SUPER + comma", "Settings", function()
  if hl.get_active_window() then
    command("CTRL", "comma")()
  else
    hl.exec_cmd("omarchy-shell everest.settings open")
  end
end)
-- Command+Shift+A asks the default agent about the focused window: a floating
-- terminal opens with its screenshot and the text read from it. Alt varies it,
-- as on every plane, to explain the clipboard instead. They take the chords of
-- the region's chat web app and Grok, which stay in the app launcher.
-- Screenshots as on a Mac, by key position so they hold on QWERTZ: Command+
-- Shift+3 the screen, +4 a crosshair for a portion or, after Space, a window,
-- +5 the toolbar with the recordings, the timer and where to save. Ctrl copies
-- without saving a file. The picker is the shell's (shell/plugins/screenshot);
-- while the shell is down omasnap takes the first two.
local function screenshot(what, place, instead)
  return ("omarchy-shell everest.screenshot take %s %s || %s"):format(what, place, instead)
end
o.rebind("SUPER + SHIFT + code:12", "Screenshot of the screen", screenshot("screen", "file", "omarchy-capture-screenshot fullscreen"))
o.rebind("SUPER + SHIFT + code:13", "Screenshot of a portion or window", screenshot("selection", "file", "omarchy-capture-screenshot smart"))
o.rebind("SUPER + SHIFT + code:14", "Screenshot and recording toolbar", screenshot("toolbar", "file", "omarchy-menu toggle trigger.capture"))
o.rebind("SUPER + CTRL + SHIFT + code:12", "Copy the screen", screenshot("screen", "clipboard", "omarchy-capture-screenshot fullscreen copy"))
o.rebind("SUPER + CTRL + SHIFT + code:13", "Copy a portion or window", screenshot("selection", "clipboard", "omarchy-capture-screenshot smart copy"))
o.rebind("SUPER + CTRL + ESCAPE", "Stop screen recording", "omarchy-capture-screenrecording --stop-recording")
-- Panels that are elsewhere on this desktop than on Omarchy's bar.
o.rebind("SUPER + CTRL + B", "Bluetooth", "omarchy-shell everest.settings open bluetooth")
o.rebind("SUPER + CTRL + D", "Display", "omarchy-shell everest.settings open displays")
o.rebind("SUPER + CTRL + ALT + D", "Calendar", { panel = "everest.notification-center" })
o.rebind("SUPER + SHIFT + A", "Ask about this window", "omarchy-agent-ask window")
o.rebind("SUPER + SHIFT + ALT + A", "Explain clipboard", "omarchy-agent-ask clipboard")
-- By key position, as Omarchy binds the Quake console: the key above Tab, and
-- the one left of Z, where ISO layouts such as German put it on a Mac.
for _, key in ipairs({ "code:49", "code:94" }) do
  o.rebind("SUPER + " .. key, "Next window of the application", cycle_application_windows(1))
  o.rebind("SUPER + SHIFT + " .. key, "Previous window of the application", cycle_application_windows(-1))
end

-- Omarchy's actions displaced from those chords. Tiling-only ones (pseudo) and
-- those with another chord already (Super+Ctrl+F full screen, Super+Alt+L
-- layout, Super+Ctrl+comma notifications) are not moved.
if _G.omarchy_default_bindings ~= false then
  -- Every Space's "move window here" leaves Super+Shift+digit together, not
  -- only 3, 4 and 5, so the rule stays one rule.
  for slot = 1, 10 do
    local key = "code:" .. tostring(slot + 9)
    if slot < 3 or slot > 5 then
      hl.unbind("SUPER + SHIFT + " .. key)
    end
    o.bind("CTRL + SHIFT + " .. key, "Move window to Space " .. slot, o.workspaces.move_window(slot))
  end
  o.bind("SUPER + ALT + W", "Close window", hl.dsp.window.close())
  o.bind("SUPER + ALT + T", "Toggle window floating/tiling", hl.dsp.window.float({ action = "toggle" }))
  o.bind("SUPER + ALT + O", "Pop window out (float & pin)", "omarchy-hyprland-window-pop")
  o.bind("SUPER + CTRL + ALT + S", "Toggle scratchpad", hl.dsp.workspace.toggle_special("scratchpad"))
  o.bind("SUPER + ALT + code:49", "Toggle Quake console", hl.dsp.workspace.toggle_special("qconsole"))
  o.bind("SUPER + SHIFT + ALT + code:49", "Move window to Quake console", hl.dsp.window.move({ workspace = "special:qconsole", follow = false }))
end
