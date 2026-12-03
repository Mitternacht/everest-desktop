#!/bin/bash
set -euo pipefail
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

# --- System Settings: pane search, names, and what the panes decide ---

run_node_test <<'JS'
const settings = requireFromRoot('shell/plugins/settings/SettingsModel.js')
const panes = requireFromRoot('shell/plugins/settings/PaneModel.js')
const ids = (list) => list.map((pane) => pane.id)

assertDeepEqual(ids(settings.filterPanes('dock'))[0], 'desktop-dock', 'a title match leads the search')
assertDeepEqual(ids(settings.filterPanes('night light')), ['displays'], 'search finds a pane by what is in it, every word counting')
assertDeepEqual(ids(settings.filterPanes('zzz')), [], 'a search nothing matches is empty')
assertEqual(settings.filterPanes('  ').length, settings.PANES.length, 'a blank search lists every pane')
const german = (key, english) => key === 'settings.pane.sound' ? 'Ton' : english
assertEqual(ids(settings.filterPanes('ton', german))[0], 'sound', 'search matches translated titles')
assert(ids(settings.filterPanes('sound', german)).includes('sound'), 'English search still works in another language')
assertEqual(settings.resolvePane('Desktop Dock'), 'desktop-dock', 'pane names ignore case and spaces')
assertEqual(settings.resolvePane('network'), 'wifi', 'the bar panel names open their pane')
assertEqual(settings.resolvePane('constructor'), '', 'an unknown name opens nothing, object keys included')
assertEqual(settings.neighbourPane(settings.filterPanes('wi'), 'battery', 1), settings.filterPanes('wi')[0].id, 'arrows restart at the top when the current pane is filtered out')

assertDeepEqual(panes.sortNetworks([{ ssid: 'far', signal: 20 }, { ssid: 'near', signal: 90 }, { ssid: 'home', signal: 10, known: true }, { ssid: 'now', signal: 5, connected: true, known: true }, { ssid: '' }]).map((n) => n.ssid),
  ['now', 'home', 'near', 'far'], 'networks list the connected one, saved ones, then by signal, without hidden names')
assertDeepEqual(['WPA2', 'WPA2 802.1X', 'open', '', 'OWE'].map((security) => panes.needsPassword({ security })), [true, true, false, false, false], 'only secured networks ask for a password')
assertEqual(panes.needsPassword({ security: 'WPA2', known: true }), false, 'a saved network joins without asking')
assertEqual(panes.needsIdentity({ security: 'WPA2 802.1X' }), true, 'enterprise networks ask for a user name')

const state = ['50', 'eDP-1', '', 'eDP-1', '', 'eDP-1', '1', '[{"name":"eDP-1","width":1920}]', ''].join('\n')
assertDeepEqual(panes.monitorStateDisplays(state).map((d) => d.name), ['eDP-1'], 'displays are read from omarchy-monitor-state')
assertDeepEqual(panes.monitorStateDisplays(''), [], 'no state means no displays')

assertDeepEqual(panes.dockSize({ iconSize: 48, slotSize: 64 }, 56), { iconSize: 56, slotSize: 72 }, 'resizing the Dock keeps the room around its icons')
assertDeepEqual(panes.dockSize({}, 40), { iconSize: 40 }, 'a Dock without a slot size gets none')
assertDeepEqual(panes.dockSize({}, 500), { iconSize: 96 }, 'the size stays within what the Dock draws')
assertEqual(panes.dockVisibility({ autohide: true }), 'hidden', 'the older autohide switch reads as automatically hidden')
assertEqual(panes.dockBackground({ backdrop: false }), 'none', 'the older backdrop switch reads as clear')
assertDeepEqual(panes.wallpapers('/a/two.png\n/a/clip.mp4\n/a/one.JPG\n/a/two.png\n'), ['/a/one.JPG', '/a/two.png'], 'wallpaper tiles are the images, once each')
assertDeepEqual(panes.choices([15, 30], 22), [15, 22, 30], 'a repeat rate from the user configuration stays selectable')
JS

# --- omarchy-hyprland-input: only validated values reach the Lua Hyprland runs ---

test_home=$(mktemp -d)
trap 'rm -rf "$test_home"' EXIT
mkdir -p "$test_home/bin"
printf '#!/bin/bash\nexit 0\n' >"$test_home/bin/hyprctl"
printf '#!/bin/bash\nexit 0\n' >"$test_home/bin/omarchy-restart-hyprctl"
chmod +x "$test_home/bin/"*
settings_file="$test_home/.local/state/omarchy/toggles/hypr/input-settings.lua"

input() {
  HOME="$test_home" PATH="$test_home/bin:$PATH" "$ROOT/bin/omarchy-hyprland-input" "$@"
}

for bad in 'repeat-rate 0' 'repeat-rate 101' 'repeat-delay 50' 'pointer-speed 1.5' 'tap-to-click yes' 'unknown 1'; do
  read -r setting value <<<"$bad"
  ! input set "$setting" "$value" >/dev/null 2>&1 || fail "input rejects $bad"
done
! input set repeat-rate '30 } }) os.execute("id") --' >/dev/null 2>&1 || fail "input rejects Lua in a value"
[[ ! -e $settings_file ]] || fail "a rejected value writes nothing"
pass "input rejects values out of range and anything that is not a value"

input set repeat-rate 30
input set tap-to-click false
input set repeat-rate 50
[[ $(<"$settings_file") == "hl.config({ input = { touchpad = { tap_to_click = false } } }) -- tap-to-click
hl.config({ input = { repeat_rate = 50 } }) -- repeat-rate" ]] || fail "input keeps one line per setting, replacing the earlier choice" "$(<"$settings_file")"
pass "input keeps one line per setting, replacing the earlier choice"

input reset repeat-rate
[[ $(<"$settings_file") == "hl.config({ input = { touchpad = { tap_to_click = false } } }) -- tap-to-click" ]] || fail "reset drops only its setting" "$(<"$settings_file")"
input reset tap-to-click
[[ ! -e $settings_file ]] || fail "resetting the last setting removes the file"
pass "input removes its file with the last setting"
