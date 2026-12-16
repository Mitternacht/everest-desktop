#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

tmp_dir=$(mktemp -d)
trap 'rm -rf "${tmp_dir:?}"' EXIT

mkdir -p "$tmp_dir/bin" "$tmp_dir/home"

cat >"$tmp_dir/bin/powerprofilesctl" <<'STUB'
#!/bin/bash
case $1 in
list) printf '  power-saver:\n* balanced:\n  performance:\n' ;;
get) cat "$PROFILE" ;;
set) printf '%s\n' "$2" >"$PROFILE" ;;
esac
STUB
cat >"$tmp_dir/bin/busctl" <<'STUB'
#!/bin/bash
echo "b ${ON_BATTERY:-false}"
STUB
cat >"$tmp_dir/bin/hyprctl" <<'STUB'
#!/bin/bash
case "$*" in
"monitors all -j") echo '[{"name":"eDP-1"}]' ;;
"monitors -j")
  read -r width height rate <"$PANEL"
  printf '[{"name":"eDP-1","width":%s,"height":%s,"refreshRate":%s,"availableModes":["2880x1800@120.00Hz","2880x1800@60.00Hz","1920x1200@120.00Hz","1920x1200@90.00Hz","1920x1200@60.00Hz"]}]\n' "$width" "$height" "$rate"
  ;;
"animations -j")
  echo '[[{"name":"windows","overridden":true,"bezier":"ease","enabled":true,"speed":2.00,"style":"popin 95%"},
    {"name":"fade","overridden":false,"bezier":"","enabled":true,"speed":0.00,"style":""}],[{"name":"ease"}]]'
  ;;
eval\ *) printf '%s\n' "$2" >>"$EVALS" ;;
esac
STUB
printf '#!/bin/bash\n' >"$tmp_dir/bin/omarchy-shell"
printf '#!/bin/bash\n' >"$tmp_dir/bin/omarchy-restart-hyprctl"
chmod +x "$tmp_dir"/bin/*

export HOME="$tmp_dir/home" PROFILE="$tmp_dir/profile" EVALS="$tmp_dir/evals" PANEL="$tmp_dir/panel"
echo "2880 1800 120.00000" >"$PANEL"
export OMARCHY_POWERPROFILES_STATE_DIR="$tmp_dir/profiles"
export PATH="$tmp_dir/bin:$ROOT/bin:$PATH"
low_power="$ROOT/bin/omarchy-toggle-low-power"
flag="$HOME/.local/state/omarchy/toggles/hypr/low-power.lua"

# Running a profile that differs from the one remembered for AC, with nothing
# remembered for battery.
mkdir -p "$OMARCHY_POWERPROFILES_STATE_DIR"
printf 'performance\n' >"$OMARCHY_POWERPROFILES_STATE_DIR/ac"
echo balanced >"$PROFILE"

"$low_power" on
[[ $(<"$PROFILE") == "power-saver" ]] || fail "low power selects power-saver"
grep -qF 'low_refresh = "eDP-1",' "$flag" ||
  fail "low power asks for 60 Hz on the panel" "$(<"$flag")"
if grep -qF '2880' "$flag"; then
  fail "low power keeps no resolution in its toggle" "$(<"$flag")"
fi
grep -qF '{ leaf = "windows", enabled = true, speed = 1.2, bezier = "ease", style = "popin 95%" },' "$flag" ||
  fail "low power shortens the configured animations" "$(<"$flag")"
if grep -qF 'leaf = "fade"' "$flag"; then
  fail "low power leaves inherited animations alone" "$(<"$flag")"
fi
pass "low power applies power-saver, 60 Hz and shorter animations"

# A second "on" must not record Low Power Mode's own settings as the previous ones.
echo "2880 1800 60.00000" >"$PANEL"
"$low_power" on
"$low_power" off
[[ $(<"$PROFILE") == "balanced" ]] || fail "low power restores the running profile" "$(<"$PROFILE")"
[[ $(<"$OMARCHY_POWERPROFILES_STATE_DIR/ac") == "performance" ]] || fail "low power restores the remembered AC profile"
[[ ! -e $OMARCHY_POWERPROFILES_STATE_DIR/battery ]] || fail "low power forgets a battery profile that was never remembered"
grep -qF 'mode = "2880x1800@120"' "$EVALS" || fail "low power restores the panel's refresh rate" "$(<"$EVALS")"
[[ ! -e $flag && $("$low_power" status) == "off" ]] || fail "low power removes its toggle"
pass "low power restores exactly what was there before"

# Unplugged while on: the profile remembered for battery applies, not the AC one.
printf 'balanced\n' >"$OMARCHY_POWERPROFILES_STATE_DIR/battery"
echo performance >"$PROFILE"
"$low_power" on
ON_BATTERY=true "$low_power" off
[[ $(<"$PROFILE") == "balanced" ]] || fail "low power follows a change of power source" "$(<"$PROFILE")"
pass "low power restores for the power source in use"

# The user picks another resolution while the mode is on: it stays, and gets
# the old rate back only while it still runs at Low Power Mode's 60 Hz.
echo "2880 1800 120.00000" >"$PANEL"
"$low_power" on
echo "1920 1200 60.00000" >"$PANEL"
: >"$EVALS"
"$low_power" off
[[ $(<"$EVALS") == 'hl.monitor({ output = "eDP-1", mode = "1920x1200@120" })' ]] ||
  fail "low power restores the rate at the resolution the user picked" "$(<"$EVALS")"

echo "2880 1800 120.00000" >"$PANEL"
"$low_power" on
echo "1920 1200 90.00000" >"$PANEL"
: >"$EVALS"
"$low_power" off
[[ ! -s $EVALS ]] || fail "low power leaves a rate the user picked alone" "$(<"$EVALS")"
pass "low power never restores a resolution"

# The compositor half works out the 60 Hz mode from the size the panel has when
# it applies.
if ! lua - "$ROOT" <<'LUA'
local root = arg[1]
local handlers, applied = {}, {}
local panel = { width = 2880, height = 1800, refresh_rate = 120, available_modes = {
  { width = 2880, height = 1800, refresh_rate = 60 },
  { width = 1920, height = 1200, refresh_rate = 59.95 },
} }
hl = {
  config = function() end,
  animation = function() end,
  on = function(event, handler) handlers[event] = handler end,
  timer = function(callback) callback() end,
  get_monitor = function() return panel end,
  monitor = function(rule) table.insert(applied, rule.mode) end,
}
dofile(root .. "/default/hypr/low-power.lua").apply({ low_refresh = "eDP-1" })
handlers["config.reloaded"]()
panel.width, panel.height = 1920, 1200
handlers["config.reloaded"]()
panel.refresh_rate = 59.95
handlers["config.reloaded"]()
assert(table.concat(applied, " ") == "2880x1800@60.00 1920x1200@59.95", table.concat(applied, " "))
LUA
then
  fail "low power applies 60 Hz at the panel's current size"
fi
pass "low power applies 60 Hz at the panel's current size"
