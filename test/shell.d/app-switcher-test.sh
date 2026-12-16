#!/bin/bash
set -euo pipefail
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

run_node_test <<'JS'
const model = requireFromRoot('shell/plugins/app-switcher/AppSwitchModel.js')
const window = (address, appId, focusOrder, extra = {}) => Object.assign({ address, appId, focusOrder, workspaceId: 1 }, extra)
const windows = [
  window('a1', 'Google-chrome', 4, { desktopId: 'google-chrome', name: 'Chrome' }),
  window('b1', 'foot', 0, { desktopId: 'foot', name: 'Terminal' }),
  window('a2', 'google-chrome', 1, { desktopId: 'google-chrome', name: 'Chrome' }),
  window('c1', 'org.gnome.Nautilus', 2, { desktopId: 'org.gnome.Nautilus', name: 'Files' }),
  window('a3', 'google-chrome', 3, { desktopId: 'google-chrome', parent: true }),
  window('d1', 'scratchpad', 5, { workspaceId: -2 }),
  window('e1', 'UnlistedApp', 6, { minimized: true, workspaceId: -99 }),
  window('f1', '', 7)
]
const groups = model.buildGroups(windows, '')
assertDeepEqual(groups.map(group => group.key), ['desktop:foot', 'desktop:google-chrome', 'desktop:org.gnome.Nautilus', 'app:UnlistedApp'],
  'switcher groups desktop aliases by identity in focus order, excludes dialogs and scratchpads, and retains minimized unknown apps')
assertDeepEqual(groups[1].windows.map(window => window.address), ['a2', 'a1'], 'an application targets its most recently focused window')
assertDeepEqual(model.buildGroups(windows, '0xA1').map(group => group.key),
  ['desktop:google-chrome', 'desktop:foot', 'desktop:org.gnome.Nautilus', 'app:UnlistedApp'],
  'the live active window outranks an older native focus snapshot')
assertDeepEqual(windows.map(window => window.address), ['a1', 'b1', 'a2', 'c1', 'a3', 'd1', 'e1', 'f1'], 'grouping does not reorder the source model')

const minimized = model.buildGroups([
  window('aa', 'editor', 0, { minimized: true, workspaceId: -99 }), window('ab', 'editor', 4)
], '')
assertEqual(minimized[0].windows[0].address, 'ab', 'switching to an app with a running window does not restore another window the user minimized')
assertEqual(model.buildGroups([windows[6]], '')[0].windows[0].address, 'e1', 'an app with only minimized windows can be restored')
assertEqual(model.applicationKey(window('11', 'first', 0, { title: 'Same title' })), 'app:first', 'unclaimed applications keep their actual app id')
assertEqual(model.applicationKey(window('12', 'second', 1, { title: 'Same title' })), 'app:second', 'equal titles never merge different applications')
assertEqual(model.address('1; exec unsafe'), '', 'native targets reject a malformed window address')

let session = model.begin(groups, 1)
assertEqual(session.selectedKey, 'desktop:google-chrome', 'first Super+Tab selects the previous app rather than another window of the current app')
assertEqual(model.begin(groups, -1).selectedKey, 'app:UnlistedApp', 'the first reverse chord starts at the other end')
session = model.cycle(session, groups, 1)
assertEqual(session.selectedKey, 'desktop:org.gnome.Nautilus', 'repeated Tab advances one application group')
assertEqual(model.cycle(session, groups, -1).selectedKey, 'desktop:google-chrome', 'Shift reverses within the same chord')
assertEqual(model.cycle(model.begin(groups, -1), groups, 1).selectedKey, 'desktop:foot', 'cycling wraps at the last app')

const reordered = [groups[3], groups[2], groups[1], groups[0], { key: 'app:new', windows: [] }]
const reconciled = model.reconcile(session, reordered)
assertDeepEqual(reconciled.keys, groups.map(group => group.key).concat('app:new'), 'live focus changes do not reshuffle an open switcher; a new app joins at the end')
assertEqual(reconciled.selectedKey, session.selectedKey, 'the selected app survives a live model refresh')
const removed = model.reconcile(session, groups.filter(group => group.key !== session.selectedKey))
assertEqual(removed.selectedKey, 'app:UnlistedApp', 'closing the selected application keeps the next app in its slot selected')
assertEqual(model.reconcile(session, []).selectedKey, '', 'closing all applications leaves no stale target')
assertEqual(model.begin([groups[0]], 1).selectedKey, groups[0].key, 'a single application remains a valid target')
assertEqual(model.selectedGroup(null, groups), null, 'a cancelled session has no activation target')

const fromConsoleWindows = [
  window('f0', 'org.omarchy.qconsole', 0, { workspaceId: -1 }),
  window('b2', 'chromium', 1, { desktopId: 'chromium' }),
  window('c2', 'org.gnome.Nautilus', 2, { desktopId: 'org.gnome.Nautilus' })
]
const fromConsole = model.buildGroups(fromConsoleWindows, '0xf0')
assertEqual(model.begin(fromConsole, 1).selectedKey, 'desktop:chromium', 'switching from an excluded console selects the most recent eligible app')
assertEqual(model.begin(model.buildGroups(fromConsoleWindows, ''), 1).selectedKey, 'desktop:chromium', 'a missing active address retains the special-workspace focus-history identity')
const consoleAlias = model.buildGroups([
  window('f0', 'foot', 0, { desktopId: 'foot', workspaceId: -1 }),
  window('b2', 'chromium', 1, { desktopId: 'chromium' }),
  window('f1', 'foot', 2, { desktopId: 'foot' })
], '0xf0')
assertEqual(consoleAlias[0].key, 'desktop:foot', 'a special-workspace window still identifies its running application')
assertEqual(model.begin(consoleAlias, 1).selectedKey, 'desktop:chromium', 'the first step skips the current application when an eligible alias exists')
const minimizedMru = model.buildGroups([
  window('a4', 'editor', 1, { minimized: true, workspaceId: -99 }),
  window('b4', 'foot', 0, { desktopId: 'foot' }),
  window('c4', 'chromium', 2, { desktopId: 'chromium' })
], '0xb4')
assertEqual(model.begin(minimizedMru, 1).selectedKey, 'app:editor', 'minimized applications retain the accepted MRU order and restore target')
JS
