#!/bin/bash

source "$(dirname "${BASH_SOURCE[0]}")/base-test.sh"

require_command lua

# Load every default binding and print one normalized line per bind:
# signature, keys as written, description. The signature sorts modifiers and
# resolves code:N to the keysym it produces, so "SUPER + code:10" and
# "SUPER + 1" collide the way they do on a real keyboard.
list_bindings() {
  local home="$1"
  local epilogue="${2:-}"

  HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" OMARCHY_PATH="$ROOT" OMARCHY_BINDING_EPILOGUE="$epilogue" lua - <<'LUA'
package.path = os.getenv("HOME") .. "/.config/?.lua;" .. os.getenv("OMARCHY_PATH") .. "/?.lua;" .. package.path

local function proxy()
  return setmetatable({}, {
    __index = function(self, key)
      local value = proxy()
      rawset(self, key, value)
      return value
    end,
    __call = function()
      return {}
    end,
  })
end

local bindings = {}
local current_submap = ""

hl = setmetatable({
  dsp = proxy(),
  version = function() return "0.57.0" end,
  bind = function(keys, dispatcher, opts)
    opts = opts or {}
    table.insert(bindings, {
      keys = keys,
      description = opts.description or "(no description)",
      release = opts.release == true,
      submap = current_submap,
      callback_kind = type(dispatcher),
    })
  end,
  define_submap = function(name, callback)
    local previous = current_submap
    current_submap = name
    callback()
    current_submap = previous
  end,
  -- Hyprland unbinds by the chord as written, ignoring case and spaces.
  unbind = function(keys)
    local function normalized(chord)
      return chord:gsub("%s", ""):lower()
    end
    for index = #bindings, 1, -1 do
      if normalized(bindings[index].keys) == normalized(keys) then
        table.remove(bindings, index)
      end
    end
  end,
  config = function() end,
  env = function() end,
  monitor = function() end,
  window_rule = function() end,
  workspace_rule = function() end,
  layer_rule = function() end,
  gesture = function() end,
  animation = function() end,
  curve = function() end,
  exec_cmd = function() end,
  dispatch = function() end,
  on = function() end,
  timer = function() end,
  get_config = function() return nil end,
  get_active_window = function() return nil end,
}, {
  __index = function()
    return function()
      return {}
    end
  end,
})

require("default.hypr.omarchy")

local epilogue = os.getenv("OMARCHY_BINDING_EPILOGUE") or ""
if epilogue ~= "" then
  assert(load(epilogue))()
end

-- X11 keycodes are evdev codes plus 8. Only the rows Omarchy binds by code
-- need naming; anything else keeps its code: form and still compares exactly.
local keycode_keysyms = {
  [10] = "1", [11] = "2", [12] = "3", [13] = "4", [14] = "5",
  [15] = "6", [16] = "7", [17] = "8", [18] = "9", [19] = "0",
  [20] = "MINUS", [21] = "EQUAL",
  [34] = "BRACKETLEFT", [35] = "BRACKETRIGHT",
  [47] = "SEMICOLON", [48] = "APOSTROPHE", [49] = "GRAVE", [51] = "BACKSLASH",
  [59] = "COMMA", [60] = "PERIOD", [61] = "SLASH",
}

local function signature(binding)
  local parts = {}
  for raw in (binding.keys .. "+"):gmatch("([^+]*)%+") do
    local part = raw:match("^%s*(.-)%s*$")
    if part ~= "" then
      table.insert(parts, part)
    end
  end

  local key = table.remove(parts) or ""
  local code = tonumber(key:match("^[Cc][Oo][Dd][Ee]:(%d+)$") or "")
  if code and keycode_keysyms[code] then
    key = keycode_keysyms[code]
  end

  for index, modifier in ipairs(parts) do
    parts[index] = modifier:upper()
  end
  table.sort(parts)
  table.insert(parts, key:upper())

  local scope = binding.submap ~= "" and (binding.submap .. ":") or ""
  return scope .. table.concat(parts, "+") .. (binding.release and " (release)" or "")
end

for _, binding in ipairs(bindings) do
  print(signature(binding) .. "\t" .. binding.keys .. "\t" .. binding.description .. "\t" .. binding.callback_kind)
end
LUA
}

duplicate_signatures() {
  cut -f1 | sort | uniq -d
}

# Deliberate stacking: Hyprland runs both dispatchers, so cycling to the next
# window also raises it. Anything else sharing a chord is a collision.
allowed_duplicates=(
  "ALT+SHIFT+TAB"
  "ALT+TAB"
)

is_allowed_duplicate() {
  local signature="$1" allowed

  for allowed in "${allowed_duplicates[@]}"; do
    [[ $signature == "$allowed" ]] && return 0
  done

  return 1
}

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT

# A fresh home keeps the preinstalled app bindings on, and a stub Voxtype adds
# its conditional ones, so the check covers the largest set a user can get.
home="$tmpdir/home"
stub_bin="$tmpdir/bin"
mkdir -p "$home/.config/omarchy/defaults" "$stub_bin"
printf 'voxtype\n' > "$home/.config/omarchy/defaults/dictation"
# The dictation keys are bound only once the selected backend is installed.
printf '#!/bin/bash\nexit 0\n' > "$stub_bin/voxtype"
chmod +x "$stub_bin/voxtype"

bindings=$(PATH="$stub_bin:$PATH" list_bindings "$home")
[[ -n $bindings ]] || fail "default bindings load for the conflict check"

grep -Fq $'SUPER + RETURN\tTerminal' <<<"$bindings" || fail "conflict check sees the essential bindings"
grep -Fq $'SUPER + SHIFT + ALT + A\tGrok' <<<"$bindings" || fail "conflict check sees the preinstalled bindings"
grep -Fq $'ALT + SPACE\tToggle dictation' <<<"$bindings" || fail "conflict check sees the Voxtype bindings"
pass "conflict check covers the full default binding set"

duplicates=$(duplicate_signatures <<<"$bindings")

while read -r signature; do
  [[ -n $signature ]] || continue
  is_allowed_duplicate "$signature" && continue
  fail "no two default bindings claim the same chord" \
    "$(awk -F'\t' -v signature="$signature" '$1 == signature { print $2 " -> " $3 }' <<<"$bindings")"
done <<<"$duplicates"
pass "no two default bindings claim the same chord"

for allowed in "${allowed_duplicates[@]}"; do
  grep -Fqx "$allowed" <<<"$duplicates" ||
    fail "every allowed duplicate chord is still stacked on purpose" "$allowed"
done
pass "allowed duplicate chords are still stacked on purpose"

# The press and release halves of a push-to-talk key are separate binds, not a
# collision.
(( $(grep -c $'^ALT+ALT_R\t' <<<"$bindings") == 1 )) ||
  fail "press and release bindings on one key do not read as a conflict"
(( $(grep -c $'^ALT+ALT_R (release)\t' <<<"$bindings") == 1 )) ||
  fail "release bindings keep their own signature"
pass "press and release bindings on one key do not read as a conflict"

# Guard the guard: a keysym that lands on an already bound keycode has to be
# caught, or the check above passes by simply not looking.
probe=$(PATH="$stub_bin:$PATH" list_bindings "$home" \
  'o.bind("SUPER + 1", "Conflict probe", "true")' | duplicate_signatures)
grep -Fqx "SUPER+1" <<<"$probe" ||
  fail "the conflict check catches a keysym colliding with a bound keycode"

# Modifier order is cosmetic; Hyprland binds the same chord either way.
probe=$(PATH="$stub_bin:$PATH" list_bindings "$home" \
  'o.bind("SUPER + ALT + SHIFT + RIGHT", "Conflict probe", "true")' | duplicate_signatures)
grep -Fqx "ALT+SHIFT+SUPER+RIGHT" <<<"$probe" ||
  fail "the conflict check ignores modifier order"
pass "the conflict check catches collisions across keycodes and modifier order"

rebound=$(PATH="$stub_bin:$PATH" list_bindings "$home" \
  'o.rebind("SUPER + SHIFT + F", "Flea", { launch = "flea" })' | \
  awk -F'\t' '$1 == "SHIFT+SUPER+F" { print $1 "\t" $2 "\t" $3 }')
[[ $rebound == $'SHIFT+SUPER+F\tSUPER + SHIFT + F\tFlea' ]] ||
  fail "rebinding replaces the default file manager without stacking actions" "$rebound"
pass "rebinding replaces the default file manager without stacking actions"

rebound=$(PATH="$stub_bin:$PATH" list_bindings "$home" \
  'o.rebind("ALT + SPACE", "Dictation on release", "voxtype record toggle", { release = true })' | \
  awk -F'\t' '$2 == "ALT + SPACE" { print $1 "\t" $2 "\t" $3 }')
[[ $rebound == $'ALT+SPACE (release)\tALT + SPACE\tDictation on release' ]] ||
  fail "rebinding replaces all bindings for a key and preserves binding options" "$rebound"
pass "rebinding replaces all bindings for a key and preserves binding options"

# On the macOS desktop Super is Command: the chords apps use reach them instead
# of window-manager actions, and the actions they displace move to chords no
# other binding holds.
profile=$(PATH="$stub_bin:$PATH" list_bindings "$home" \
  'omarchy_macos_desktop = true require("default.hypr.macos-keys") require("default.hypr.macos-windows").setup() require("default.hypr.macos-window-control").setup() require("default.hypr.macos-shell")')
[[ -n $profile ]] || fail "the macOS desktop bindings load for the conflict check"

# Exactly two initial dispatchers intentionally share these two global keys:
# the described switcher action and its bare compositor chord-entry callback.
# Neither permits another action on those keys or duplicates within a submap.
is_switcher_entry_pair() {
  local signature="$1" rows="$2" description
  case "$signature" in
    "SUPER+TAB") description="Next application" ;;
    "SHIFT+SUPER+TAB") description="Previous application" ;;
    *) return 1 ;;
  esac
  awk -F'\t' -v chord="$signature" -v description="$description" '
    $1 == chord {
      count++
      if ($3 == description && $4 == "table") action++
      if ($3 == "(no description)" && $4 == "function") entry++
    }
    END { exit !(count == 2 && action == 1 && entry == 1) }
  ' <<<"$rows"
}

while read -r signature; do
  [[ -n $signature ]] || continue
  is_allowed_duplicate "$signature" && continue
  is_switcher_entry_pair "$signature" "$profile" && continue
  fail "no two macOS desktop bindings claim the same chord" \
    "$(awk -F'\t' -v signature="$signature" '$1 == signature { print $2 " -> " $3 }' <<<"$profile")"
done < <(duplicate_signatures <<<"$profile")

for signature in "SUPER+TAB" "SHIFT+SUPER+TAB"; do
  is_switcher_entry_pair "$signature" "$profile" || fail "switcher chord entry has exactly its intended action and callback" "$signature"
done
extra=$(PATH="$stub_bin:$PATH" list_bindings "$home" \
  'omarchy_macos_desktop = true require("default.hypr.macos-keys") require("default.hypr.macos-windows").setup() require("default.hypr.macos-window-control").setup() require("default.hypr.macos-shell") hl.bind("SUPER + TAB", function() end)')
if is_switcher_entry_pair "SUPER+TAB" "$extra"; then
  fail "switcher chord allowance rejects an accidental third action"
fi
pass "switcher entry permits only its explicit action and compositor callback pair"

scoped=$(PATH="$stub_bin:$PATH" list_bindings "$home" \
  'hl.define_submap("conflict-probe", function() o.bind("SUPER + 1", "Submap probe", "true") end)')
grep -Fq $'conflict-probe:SUPER+1\t' <<<"$scoped" || fail "conflict checks retain submap identity"
if duplicate_signatures <<<"$scoped" | grep -Fqx "SUPER+1"; then
  fail "a chord in a separate submap does not collide with the default keymap"
fi
pass "binding conflicts are scoped to their compositor submap"

[[ $(awk -F'\t' '$1 == "SUPER+ESCAPE" { print $3 }' <<<"$profile") == "System menu" ]] ||
  fail "the switcher preserves the ordinary System menu binding outside its chord"
grep -Fq $'everest-app-switcher:SUPER+ESCAPE\t' <<<"$profile" || fail "Escape cancellation belongs only to the switcher chord"
pass "System menu and switcher Escape bindings retain separate scopes"

for expected in $'SUPER+L\tLocation bar' $'SUPER+Q\tQuit application' $'SUPER+GRAVE\tNext window of the application'; do
  [[ $(awk -F'\t' -v chord="${expected%%$'\t'*}" '$1 == chord { print $1 "\t" $3 }' <<<"$profile") == "$expected" ]] ||
    fail "Command chords on the macOS desktop act on the application" \
      "$(awk -F'\t' -v chord="${expected%%$'\t'*}" '$1 == chord' <<<"$profile")"
done
pass "the macOS desktop keymap gives Command chords to apps without colliding"
