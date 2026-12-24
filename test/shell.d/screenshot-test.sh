#!/bin/bash

set -euo pipefail

source "$(dirname "$0")/base-test.sh"

run_node_test <<'JS'
const model = require(root + '/shell/plugins/screenshot/ScreenshotModel.js')
const bounds = { w: 1000, h: 600 }
const go = (drag, x, y, held) => model.moveDrag(drag, x, y, bounds, held || {})
const rect = (drag, middle) => { const r = model.dragRect(drag, bounds, middle); return [r.x, r.y, r.w, r.h] }

// Space moves the selection as it is, also against the edge of the screen, and
// the drag goes on from there once it is let go.
let drag = go(model.beginDrag(100, 100), 300, 200)
assertDeepEqual(rect(drag), [100, 100, 200, 100], 'a drag selects from where it began')
drag = go(drag, 350, 260, { space: true })
assertDeepEqual(rect(drag), [150, 160, 200, 100], 'Space held moves the selection')
drag = go(drag, 5000, 260, { space: true })
assertDeepEqual(rect(drag), [800, 160, 200, 100], 'a selection moved to the edge keeps its size')
assertDeepEqual(rect(go(drag, 4950, 260)), [800, 160, 150, 100], 'the drag goes on once Space is let go')

// Shift keeps to the side the pointer went for first.
drag = go(model.beginDrag(100, 100), 300, 200)
drag = go(drag, 340, 210, { shift: true })
drag = go(drag, 345, 400, { shift: true })
assertDeepEqual(rect(drag), [100, 100, 245, 100], 'Shift held changes one side only')
assertDeepEqual(rect(go(model.beginDrag(500, 300), 560, 340), true), [440, 260, 120, 80], 'Option grows the selection from its middle')

const frame = { x: 100, y: 100, w: 200, h: 100 }
assertEqual(model.handleAt(frame, 98, 203, 8), 'sw', 'a corner is taken from a little outside it')
assertEqual(model.handleAt(frame, 200, 150, 8), 'move', 'the inside moves the frame')
assertEqual(model.handleAt(frame, 400, 150, 8), '', 'away from the frame nothing is taken')
assertDeepEqual(model.adjust(frame, 'w', 900, 0, bounds), { x: 284, y: 100, w: 16, h: 100 }, 'a side stops before the one across from it')
assertDeepEqual(model.adjust(frame, 'move', 5000, -5000, bounds), { x: 800, y: 0, w: 200, h: 100 }, 'the frame stays on the screen')
const kept = Object.assign({ screen: 'A' }, frame)
assertDeepEqual(model.firstFrame(kept, 'A', bounds), frame, 'the last frame comes back')
assert(model.firstFrame(kept, 'A', { w: 250, h: 600 }).w <= 250, 'a frame that no longer fits is not used')

// A covered window goes into the picture with its own contents, and with its
// titlebar only where that is in sight.
const screen = { x: 1000, y: 0, w: 1000, h: 600 }
const back = { id: 'a', app: 'back', square: false, frame: [1100, 70, 400, 330], contents: [1100, 100, 400, 300] }
const below = { id: 'b', app: 'below', square: false, frame: [1200, 200, 400, 300], contents: [1200, 230, 400, 270] }
const above = { id: 'c', app: 'above', square: false, frame: [1050, 60, 100, 100], contents: [1050, 90, 100, 70] }
assertEqual(model.windowAt([back, below], 1250, 250).app, 'below', 'the window in front is the one picked')
assertDeepEqual(model.windowPlan([back], back, screen), { rect: { x: 100, y: 70, w: 400, h: 330 }, contents: null, square: false }, 'a window in front is cut from the still')
assertDeepEqual(model.windowPlan([back, below], back, screen), { rect: { x: 100, y: 70, w: 400, h: 330 }, contents: { id: 'a', x: 0, y: 30 }, square: false }, 'a covered window brings its own contents under its titlebar')
assertDeepEqual(model.windowPlan([back, above], back, screen).rect, { x: 100, y: 100, w: 400, h: 300 }, 'a covered titlebar is left out')

assertEqual(model.crop({ x: 0.4, y: 10, w: 100, h: 50 }, 1.6, { w: 2560, h: 1440 }), '160x80+1+16', 'a selection is cut in whole pixels at a fractional scale')
assertEqual(model.crop({ x: 990, y: 590, w: 10, h: 10 }, 1.5, { w: 1499, h: 899 }), '14x14+1485+885', 'a cut stays inside the still')

const options = model.parse('{"to":"nowhere","delay":7,"pointer":true,"tool":"window","thumbnail":"no","frame":{"screen":"A","x":1}}')
assertDeepEqual(options, Object.assign(model.defaults(), { pointer: true, tool: 'window' }), 'only choices the toolbar offers are taken from its file')
assertDeepEqual(model.parse('{'), model.defaults(), 'a broken file means the defaults')
JS
pass "the screenshot picker selects, frames and takes windows as on a Mac"

tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' EXIT
export HOME="$tmp_dir/home" XDG_RUNTIME_DIR="$tmp_dir/run"
unset OMARCHY_SCREENSHOT_DIR OMASNAP_SCREENSHOT_DIR XDG_PICTURES_DIR
umask 022
mkdir -p "$HOME" "$XDG_RUNTIME_DIR/everest/screenshot"
still="$XDG_RUNTIME_DIR/everest/screenshot/one.DP-1.ppm"
{ printf 'P6 40 20 255\n'; head -c 2400 /dev/zero; } >"$still"
helper="$ROOT/bin/omarchy-everest-screenshot"

for ((i = 0; i < 3; i++)); do
  "$helper" shot --run=one --output=DP-1 --crop=12x8+4+2 >>"$tmp_dir/shots"
done
mapfile -t saved < <(jq -r .path "$tmp_dir/shots" | sort -u)
((${#saved[@]} == 3)) || fail "shots in the same second each keep a file" "$(<"$tmp_dir/shots")"
[[ ${saved[0]} == "$HOME/Pictures/Screenshots/screenshot-"*.png ]] || fail "shots go to the Screenshots folder" "${saved[0]}"
[[ $(stat -c %a "${saved[0]}") == "644" ]] || fail "a saved shot has the user's own permissions" "$(stat -c %a "${saved[0]}")"
[[ $(od -An -tu1 -j16 -N8 "${saved[0]}" | tr -s ' ') == " 0 0 0 12 0 0 0 8" ]] || fail "a shot is exactly the selection"
if "$helper" shot --run=one --output=DP-1 "--crop=12x8+4+2 -write /tmp/x" >/dev/null 2>&1; then
  fail "only a plain crop is passed on"
fi
"$helper" forget one
[[ ! -e $still ]] || fail "the still is removed once the shot is taken"
pass "a shot is cut to size, named without overwriting and leaves no still behind"

# Command+Shift+3 with one display that cannot be frozen, twice at once.
mkdir -p "$tmp_dir/bin"
cat >"$tmp_dir/bin/grim" <<'SH'
#!/bin/bash
[[ " $* " == *" DP-1 "* ]] || exit 1
{ printf 'P6 40 20 255\n'; head -c 2400 /dev/zero; } >"${!#}"
SH
printf '#!/bin/bash\n' >"$tmp_dir/bin/hyprctl"
chmod +x "$tmp_dir/bin/grim" "$tmp_dir/bin/hyprctl"
for run in 1 2; do
  PATH="$tmp_dir/bin:$PATH" "$helper" screens GONE-1 DP-1 >"$tmp_dir/screens-$run" &
done
wait
mapfile -t saved < <(cat "$tmp_dir"/screens-? | jq -r .path | sort -u)
((${#saved[@]} == 2)) || fail "two pictures at once each keep a file of the display that is there" "$(cat "$tmp_dir"/screens-?)"
[[ $(stat -c %a "${saved[0]}") == "644" ]] || fail "a picture of the whole screen has the user's own permissions" "$(stat -c %a "${saved[0]}")"
[[ -z $(ls "$XDG_RUNTIME_DIR/everest/screenshot") ]] || fail "no still is left behind" "$(ls "$XDG_RUNTIME_DIR/everest/screenshot")"
pass "a display that is gone does not cost the others their picture, and two at once keep a file each"
