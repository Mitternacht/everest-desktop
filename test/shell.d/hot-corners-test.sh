#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

ROOT="$ROOT" run_node_test <<'JS'
const corners = requireFromRoot('shell/plugins/hot-corners/Model.js')

assertDeepEqual(corners.activeCorners({}), [], 'hot corners are all off by default')
assertDeepEqual(
  corners.activeCorners({ 'top-left': 'app-expose', 'top-right': 'off', 'bottom-left': 'rm -rf', delay: 5 }),
  [{ corner: 'top-left', action: 'app-expose' }],
  'only a corner with a known action gets a surface'
)
assertEqual(corners.dwellDelay({}), 250, 'hot corners dwell by default')
assertEqual(corners.dwellDelay({ delay: -1 }), 250, 'a negative delay falls back')
assertEqual(corners.dwellDelay({ delay: 60000 }), 2000, 'a long delay is capped')
assertDeepEqual(corners.command('show-desktop', 'DP-1'), ['omarchy-hyprland-show-desktop', 'DP-1'], 'show desktop acts on the corner screen')
assertEqual(corners.overviewArgument('app-expose'), 'forceall,activeapp', 'App Expose shows the active application')
assertEqual(corners.overviewArgument('lock'), '', 'other actions are commands')

const screen = { x: 1920, y: 0, width: 1280, height: 720 }
assert(corners.inCorner('3199, 719', 'bottom-right', screen), 'a pointer resting in the corner is in it')
assert(!corners.inCorner('3000, 400', 'bottom-right', screen), 'a pointer that moved off is out of it')
assert(!corners.inCorner('1919, 0', 'top-right', screen), "another screen's edge is not this corner")
assert(corners.inCorner('', 'top-left', screen), 'an unreadable position does not re-arm a corner')
JS

home=$(mktemp -d)
trap 'rm -rf "${home:?}"' EXIT
mkdir -p "$home/bin"
printf '#!/bin/bash\n' >"$home/bin/omarchy-shell"
chmod +x "$home/bin/omarchy-shell"
hot_corners() { HOME="$home" PATH="$home/bin:$ROOT/bin:$PATH" omarchy-hot-corners "$@"; }

[[ $(hot_corners top-left) == "off" ]] || fail "an unset corner reads off"
hot_corners top-left app-expose >/dev/null
[[ $(hot_corners top-left) == "app-expose" ]] || fail "a corner's action is saved"
for arguments in "" "middle lock" "top-left explode" "top-left lock extra"; do
  if hot_corners $arguments >/dev/null 2>&1; then
    fail "omarchy-hot-corners rejects: '$arguments'"
  fi
done
[[ $(hot_corners top-left) == "app-expose" ]] || fail "a rejected call changes nothing"
pass "omarchy-hot-corners checks its arguments"
