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
  echo '[{"name":"eDP-1","width":2880,"height":1800,"refreshRate":120.00000,
    "availableModes":["2880x1800@120.00Hz","2880x1800@60.00Hz","1920x1200@60.00Hz"]}]'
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

export HOME="$tmp_dir/home" PROFILE="$tmp_dir/profile" EVALS="$tmp_dir/evals"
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
grep -qF 'monitor = { output = "eDP-1", mode = "2880x1800@60" }' "$flag" ||
  fail "low power drops the panel to 60 Hz at its own size" "$(<"$flag")"
grep -qF '{ leaf = "windows", enabled = true, speed = 1.2, bezier = "ease", style = "popin 95%" },' "$flag" ||
  fail "low power shortens the configured animations" "$(<"$flag")"
if grep -qF 'leaf = "fade"' "$flag"; then
  fail "low power leaves inherited animations alone" "$(<"$flag")"
fi
pass "low power applies power-saver, 60 Hz and shorter animations"

# A second "on" must not record Low Power Mode's own settings as the previous ones.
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
