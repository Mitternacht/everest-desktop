-- Optional: load only after enabling everest.app-switcher in shell.json and
-- after default/personal bindings. This file is never loaded by the defaults.
local submap = "everest-app-switcher"
local key_watch = nil
local release_check_queued = false
local chord_generation = 0

local function action(name)
  return hl.dsp.global("everest.app-switcher:" .. name)
end

local function switching()
  return hl.get_current_submap() == submap
end

local function super_down()
  return hl.is_key_down("Super_L") or hl.is_key_down("Super_R")
end

local function finish(name)
  chord_generation = chord_generation + 1
  release_check_queued = false
  if key_watch then
    key_watch:remove()
    key_watch = nil
  end
  if switching() then hl.dispatch(hl.dsp.submap("reset")) end
  hl.dispatch(action(name))
end

-- This event runs before native key-state maintenance. Defer one coalesced
-- check after releases so Super-up commits even with Tab still held. Events
-- propagate untouched; this is a finite one-shot, never a polling loop.
local function on_key(_, _, state)
  if not super_down() then
    finish("commit")
    return
  end
  if state ~= 0 or release_check_queued then return end
  release_check_queued = true
  local generation = chord_generation
  hl.timer(function()
    if generation ~= chord_generation then return end
    release_check_queued = false
    if switching() and not super_down() then finish("commit") end
  end, { timeout = 1, type = "oneshot" })
end

-- Keep the described global binding separate: dispatching a global from a
-- Lua callback also schedules that callback on release. This callback only
-- enters the chord's keymap and therefore runs once on the initial press.
local function begin()
  if super_down() and not switching() then
    chord_generation = chord_generation + 1
    release_check_queued = false
    hl.dispatch(hl.dsp.submap(submap))
    key_watch = key_watch or hl.on("input.keyboard.key", on_key)
  end
end

o.rebind("SUPER + TAB", "Next application", hl.dsp.global("everest.app-switcher:next"), { repeating = true })
o.rebind("SUPER + SHIFT + TAB", "Previous application", hl.dsp.global("everest.app-switcher:previous"), { repeating = true })
hl.bind("SUPER + TAB", begin)
hl.bind("SUPER + SHIFT + TAB", begin)

-- A held chord owns its keys. Global desktop shortcuts must not close or
-- launch windows underneath it, and Escape must retain its ordinary System
-- menu binding outside the chord. Do not rebind inside a submap: unbind matches
-- a display key across all submaps, independent of case and whitespace.
hl.define_submap(submap, function()
  hl.bind("SUPER + TAB", action("next"), { repeating = true })
  hl.bind("SUPER + SHIFT + TAB", action("previous"), { repeating = true })
  hl.bind("SUPER + RIGHT", action("next"), { repeating = true })
  hl.bind("SUPER + LEFT", action("previous"), { repeating = true })
  hl.bind("SUPER + Return", function() if switching() then finish("commit") end end)
  -- Down shows the selected app's windows where App Exposé exists.
  if _G.everest_windows then
    hl.bind("SUPER + DOWN", function() if switching() then finish("expose") end end)
  end
  hl.bind("SUPER + Escape", function() if switching() then finish("cancel") end end)
  hl.bind("catchall", function()
    -- Recover a chord left behind by a shell/config restart without trapping
    -- the first ordinary key. Super releases normally reset it below.
    if not super_down() then
      finish("commit")
      return { pass_event = true }
    end
  end, { ignore_mods = true })
end)

-- Observe releases without swallowing Super from ordinary applications. During
-- a release callback the current key is still listed as down, so check only
-- the other Super key: holding both keeps the chord alive until both are up.
-- Transparent observers must not be shadowed by the consumed Tab binding.
for _, keys in ipairs({ { "Super_L", "Super_R" }, { "Super_R", "Super_L" } }) do
  local key, other = keys[1], keys[2]
  hl.bind(key, function()
    if switching() and not hl.is_key_down(other) then
      finish("commit")
    end
  end, { release = true, ignore_mods = true, non_consuming = true, transparent = true, submap_universal = true, description = "Commit application switcher" })
end

hl.layer_rule({ name = "everest-app-switcher-material", match = { namespace = "^everest-app-switcher$" }, blur = true, ignore_alpha = 0.2, no_anim = true })
