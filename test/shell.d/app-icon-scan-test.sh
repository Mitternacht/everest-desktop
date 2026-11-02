#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

run_node_test <<'JS'
const fs = require('fs')
const os = require('os')
const { spawnSync } = require('child_process')
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'app-icon-scan-'))
process.on('exit', () => fs.rmSync(scratch, { recursive: true, force: true }))

const home = path.join(scratch, 'home')
const local = path.join(scratch, 'local share')
const system = path.join(scratch, 'system')
const pixmaps = path.join(scratch, 'pixmaps')
const files = [
  [home, '.icons/theme/apps/shared.png'],
  [home, '.icons/theme/apps/local.svg'],
  [home, '.local/share/icons/theme/devices/printer.svg'],
  ...['32x32', '256x256', '24x24', '128x128', '48x48'].map(size => [home, `.local/share/icons/hicolor/${size}/apps/steam_icon_1.png`]),
  [local, 'icons/theme/apps/shared.svg'],
  [local, 'icons/theme/apps/pngonly.png'],
  [system, 'icons/theme/apps/shared.svg'],
  [system, 'icons/theme/apps/pngonly.png'],
  [system, 'icons/theme/apps/name with spaces.png'],
  [system, 'icons/theme/actions/excluded.svg'],
  [system, 'icons/HighContrast/256x256/mimetypes/application-x-executable.png'],
  [system, 'icons/Adwaita/16x16/mimetypes/application-x-executable.png'],
  [system, 'icons/Adwaita/scalable/mimetypes/application-x-executable.svg'],
  [system, 'icons/AdwaitaLegacy/48x48/mimetypes/application-x-executable.png'],
  [system, 'icons/Adwaita/scalable/mimetypes/text-x-generic.svg'],
  [pixmaps, 'fallback.png']
]
for (const [base, relative] of files) {
  const file = path.join(base, relative)
  fs.mkdirSync(path.dirname(file), { recursive: true })
  fs.writeFileSync(file, '')
}

// Redirect the fixed pixmaps path into the fixture; traverse real icon trees.
const stubDir = path.join(scratch, 'bin')
const calls = path.join(scratch, 'find-calls')
fs.mkdirSync(stubDir)
fs.writeFileSync(path.join(stubDir, 'find'), `#!/bin/bash
printf '%s\\n' "$1" >> "$FIND_CALLS"
if [[ $1 == "/usr/share/pixmaps" ]]; then
  shift
  /usr/bin/find "$PIXMAPS" "$@"
else
  /usr/bin/find "$@"
fi
`, { mode: 0o755 })

const qml = fs.readFileSync(path.join(root, 'shell/services/AppLibrary.qml'), 'utf8')
const body = qml.split('  function iconIndexScanCommand() {')[1].split('\n  function indexIconLine(')[0].replace(/\n  }\s*$/, '')
const command = new Function(body)()
const result = spawnSync('bash', ['-c', command], {
  encoding: 'utf8',
  env: { ...process.env, HOME: home, XDG_DATA_DIRS: `${local}:${system}`, PATH: `${stubDir}:${process.env.PATH}`, FIND_CALLS: calls, PIXMAPS: pixmaps }
})
assertEqual(result.status, 0, 'icon scan completes')
const lines = result.stdout.trim().split('\n')
const expectedUnique = ['local', 'printer', 'shared', 'steam_icon_1', 'pngonly', 'name with spaces', 'application-x-executable', 'fallback']
assertEqual(lines.length, expectedUnique.length, 'scan emits one winning entry per app/device icon and application-x-executable while excluding action and other mimetype icons')
const firstPng = lines.findIndex(value => value.endsWith('.png'))
assert(lines.slice(0, firstPng).every(value => value.endsWith('.svg')), 'SVG icons are emitted before PNG icons')
assert(lines.slice(firstPng).every(value => value.endsWith('.png')), 'no SVG icons follow PNG icons')
assertDeepEqual(lines.filter(value => path.basename(value).startsWith('shared.')), [path.join(local, 'icons/theme/apps/shared.svg')], 'scan prefers SVG over PNG and earlier XDG directories')
assertDeepEqual(
  lines.filter(value => path.basename(value).startsWith('application-x-executable.')),
  [path.join(system, 'icons/AdwaitaLegacy/48x48/mimetypes/application-x-executable.png')],
  'scan picks the largest Adwaita/AdwaitaLegacy PNG for application-x-executable over 16x16, HighContrast, and QtSvg-broken Adwaita SVG'
)
assertDeepEqual(lines.filter(value => path.basename(value) === 'pngonly.png'), [path.join(local, 'icons/theme/apps/pngonly.png')], 'scan preserves directory precedence for PNG-only icons')
assertDeepEqual(lines.filter(value => path.basename(value) === 'steam_icon_1.png').map(value => value.split('/').at(-3)), ['256x256'], 'PNG-only icons pick their largest size')
assert(lines.includes(path.join(system, 'icons/theme/apps/name with spaces.png')), 'scan preserves spaces in filenames')
assert(lines.includes(path.join(pixmaps, 'fallback.png')), 'scan includes pixmaps fallback')
const roots = fs.readFileSync(calls, 'utf8').trim().split('\n')
assertEqual(new Set(roots).size, 5, 'scan visits all icon roots and pixmaps')
assertEqual(roots.length, 5, 'scan visits each root only once')

// Exercise the actual scan and first-hit parser against competing theme trees.
// A selected raster icon must win over an unrelated scalable application icon,
// while an action-only name in that selected theme must still be excluded.
// Only the Everest profile ranks by the selected theme.
const config = path.join(scratch, 'config')
fs.mkdirSync(path.join(config, 'gtk-3.0'), { recursive: true })
fs.mkdirSync(path.join(config, 'omarchy'), { recursive: true })
fs.writeFileSync(path.join(config, 'omarchy/everest-toolkit'), 'enabled\n')
fs.writeFileSync(path.join(config, 'gtk-3.0/settings.ini'), '[Settings]\n gtk-icon-theme-name = "Chosen Theme"\n')
for (const relative of ['Chosen Theme/apps/shared.png', 'Chosen Theme/actions/zoom.svg', 'Other/apps/shared.svg', 'Other/apps/zoom.svg']) {
  const file = path.join(system, 'icons', relative)
  fs.mkdirSync(path.dirname(file), { recursive: true })
  fs.writeFileSync(file, '')
}
const indexBody = qml.split('  function indexIconLine(path) {')[1].split('\n  function desktopEntryScanCommand(')[0].replace(/\n  }\s*$/, '')
const indexLine = new Function('root', 'path', indexBody)
function scanIndex(theme) {
  const scan = spawnSync('bash', ['-c', command], {
    encoding: 'utf8',
    timeout: 5000,
    env: { ...process.env, HOME: home, XDG_CONFIG_HOME: config, XDG_DATA_HOME: path.join(home, '.local/share'), XDG_DATA_DIRS: `${local}:${system}`, QS_ICON_THEME: theme,
      PATH: `${stubDir}:${process.env.PATH}`, FIND_CALLS: calls, PIXMAPS: pixmaps }
  })
  assertEqual(scan.status, 0, 'selected-theme scan completes')
  const state = { pendingIconIndex: {} }
  for (const line of scan.stdout.trim().split('\n')) indexLine(state, line)
  return state.pendingIconIndex
}
const selected = scanIndex('')
assertEqual(selected.shared, path.join(system, 'icons/Chosen Theme/apps/shared.png'), 'selected GTK theme PNG wins over other themes SVG')
assertEqual(selected.zoom, path.join(system, 'icons/Other/apps/zoom.svg'), 'selected theme action icon cannot replace the Zoom application icon')
assertEqual(selected.printer, path.join(home, '.local/share/icons/theme/devices/printer.svg'), 'device fallback survives the selected theme preference')
const overridden = scanIndex('Other')
assertEqual(overridden.shared, path.join(system, 'icons/Other/apps/shared.svg'), 'Quickshell icon-theme override wins over GTK settings')
const linkedTheme = path.join(system, 'icons/Linked')
fs.mkdirSync(linkedTheme)
fs.symlinkSync('../Chosen Theme/apps', path.join(linkedTheme, 'apps'))
const linked = scanIndex('Linked')
assertEqual(linked.shared, path.join(linkedTheme, 'apps/shared.png'), 'selected theme follows shared application directory links before unrelated icons')
const unavailable = scanIndex('Uninstalled')
assertEqual(unavailable.shared, path.join(local, 'icons/theme/apps/shared.svg'), 'unavailable theme keeps stock SVG and XDG fallback precedence')

// Respect declared parents before unrelated themes, with finite nested/cyclic
// inheritance. Truthful hicolor brand artwork must beat an old theme's SVG.
for (const [relative, contents] of [
  ['Everest/index.theme', '[Icon Theme]\nInherits=Adwaita,hicolor\n'],
  ['Adwaita/index.theme', '[Icon Theme]\nInherits=Deep Theme\n'],
  ['Deep Theme/index.theme', '[Icon Theme]\nInherits=Everest\n'],
  ['Everest/apps/scalable/terminal.svg', ''],
  ['Everest/apps/selected-raster.png', ''],
  ['Adwaita/apps/scalable/selected-raster.svg', ''],
  ['Deep Theme/apps/scalable/nested.svg', ''],
  ['Deep Theme/apps/scalable/parent-priority.svg', ''],
  ['hicolor/apps/scalable/parent-priority.svg', ''],
  ['hicolor/48x48/apps/chromium.png', ''],
  ['hicolor/256x256/apps/chromium.png', ''],
  ['WhiteSur/apps/scalable/chromium.svg', ''],
  ['Everest/actions/zoom.svg', '']
]) {
  const file = path.join(system, 'icons', relative)
  fs.mkdirSync(path.dirname(file), { recursive: true })
  fs.writeFileSync(file, contents)
}
const inherited = scanIndex('Everest')
assertEqual(inherited.chromium, path.join(system, 'icons/hicolor/256x256/apps/chromium.png'), 'inherited hicolor brand PNG wins over unrelated SVG and prefers adequate source size')
assertEqual(inherited['selected-raster'], path.join(system, 'icons/Everest/apps/selected-raster.png'), 'selected PNG wins before a parent theme SVG')
assertEqual(inherited.nested, path.join(system, 'icons/Deep Theme/apps/scalable/nested.svg'), 'nested inheritance follows theme names containing spaces')
assertEqual(inherited['parent-priority'], path.join(system, 'icons/Deep Theme/apps/scalable/parent-priority.svg'), 'declared inheritance order remains depth first despite a cycle')
assertEqual(inherited.zoom, path.join(system, 'icons/Other/apps/zoom.svg'), 'inherited lookup continues to exclude action-only Zoom names')

// Run the actual QML scheduling methods through both orderings of process
// completion and debounce expiry. Only the process/timer event sources are
// controlled here; the pending-state and rescan decisions come from production.
const scanState = { iconIndexRefreshPending: false, pendingIconIndex: {}, iconIndex: {} }
let starts = 0
let running = false
const processState = {
  get running() { return running },
  set running(value) { if (value && !running) starts++; running = value }
}
const debounce = { running: false, restart() { this.running = true }, stop() { this.running = false } }
const later = []
const qt = { callLater(callback) { later.push(callback) } }
for (const name of ['refreshIcons', 'scheduleIconIndexScan', 'startIconIndexScan', 'finishIconIndexScan']) {
  const methodBody = qml.split(`  function ${name}() {`)[1].split('\n  }')[0]
  const method = new Function('root', 'iconIndexScan', 'iconIndexDebounce', 'Qt', methodBody)
  scanState[name] = () => method(scanState, processState, debounce, qt)
}
function expireDebounce() { debounce.running = false; scanState.startIconIndexScan() }
function finishScan(index) {
  processState.running = false
  scanState.pendingIconIndex = index
  scanState.finishIconIndexScan()
  while (later.length) later.shift()()
}

scanState.refreshIcons()
scanState.scheduleIconIndexScan()
scanState.scheduleIconIndexScan()
expireDebounce()
assertEqual(starts, 1, 'theme changes never overlap an active icon scan')
finishScan(selected)
assertEqual(starts, 2, 'theme change whose debounce expires during a scan queues exactly one successor')
assert(!scanState.iconIndexRefreshPending, 'starting the queued scan consumes the pending request')
finishScan(overridden)
assertEqual(scanState.iconIndex.shared, overridden.shared, 'the successor publishes the new theme index')
assertEqual(starts, 2, 'an idle completed scan does not schedule more work')

scanState.refreshIcons()
scanState.scheduleIconIndexScan()
finishScan(selected)
assertEqual(starts, 3, 'a scan finishing before debounce expiry preserves the debounce delay')
expireDebounce()
assertEqual(starts, 4, 'the preserved debounce starts one current-theme scan')
finishScan(overridden)
scanState.startIconIndexScan()
assertEqual(starts, 4, 'a stale debounce or callback cannot start a clean scan')
JS
