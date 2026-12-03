#!/bin/bash
set -euo pipefail
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

# What the Notification Center lists, from the notification service's cards
# and history. The service's own side (clearing leaves no history) is in
# notifications/logic.cjs.
run_node_test <<'JS'
const model = requireFromRoot('shell/plugins/panels/notification-center/CenterModel.js')

const live = [
  { key: 'c2', groupKey: 'app:chat', app: 'Chat', summary: 'Lunch?', ts: 300 },
  { key: 'gone', groupKey: 'app:chat', app: 'Chat', summary: 'Leaving', ts: 250 },
  { key: 'placeholder-x', groupKey: 'toast:placeholder-x', app: 'omarchy-action', ts: 400 },
]
const history = [
  { key: 'c2', groupKey: 'app:chat', app: 'Chat', summary: 'Lunch? (older copy)', ts: 300, closed_reason: 'expired' },
  { key: 'm1', groupKey: 'web:mail.example.com', app: 'Chromium', source: 'mail.example.com', summary: 'Invoice', ts: 280, closed_reason: 'dismissed' },
  { key: 'u1', groupKey: 'toast:u1', app: 'omarchy-action', summary: 'Update ready', ts: 270, closed_reason: 'expired' },
  { key: 'u2', groupKey: 'toast:u2', app: 'notify-send', summary: 'Build done', ts: 200, closed_reason: 'dnd' },
  { key: 'c1', groupKey: 'app:chat', app: 'Chat', summary: 'Morning', ts: 100, closed_reason: 'expired' },
  { key: 'clicked', groupKey: 'app:chat', app: 'Chat', summary: 'Opened already', ts: 290, closed_reason: 'activated' },
  { key: 'cleared', groupKey: 'app:chat', app: 'Chat', summary: 'Cleared already', ts: 295, closed_reason: 'cleared' },
]

const entries = model.entries(live, { gone: 'dismissed' }, history)
assertDeepEqual(entries.map(row => row.key), ['c2', 'm1', 'u1', 'u2', 'c1'],
  'the center lists cards on screen and history newest first, without cards on their way out, clicked or cleared rows, or the empty-history notice')
assertEqual(entries[0].live, true, 'a key both on screen and in history is the live card, which still has its sender')
assertEqual(entries[0].summary, 'Lunch?', 'the live card wins over its older stored copy')
assertEqual(entries[1].live, false, 'a stored row is marked as such, so its click and buttons go through history')

const groups = model.groups(entries)
assertDeepEqual(groups.map(group => group.key), ['app:chat', 'web:mail.example.com', 'system'],
  'groups follow their newest notification, and Omarchy toasts and bare notify-send share one system group')
assertDeepEqual(groups[0].rows.map(row => row.key), ['c2', 'c1'], 'a group keeps its rows newest first')
assertDeepEqual(groups.map(group => group.label), ['Chat', 'mail.example.com', ''], 'apps go by their name, sites by their host, and the system group is named by the QML')
assertDeepEqual(model.visibleRows(groups[0], false).map(row => row.key), ['c2'], 'a collapsed group shows its newest notification')
assertDeepEqual(model.visibleRows(groups[0], true).map(row => row.key), ['c2', 'c1'], 'an expanded group shows them all')
assertDeepEqual(model.keysOf(groups[2].rows), ['u1', 'u2'], 'clearing a group clears every row in it')
assertDeepEqual(model.entries([], {}, []), [], 'nothing to show is an empty list')

const now = Date.UTC(2026, 11, 3, 15, 0, 0)
assertEqual(model.age(now / 1000 - 20, now).kind, 'now', 'under a minute reads as now')
assertDeepEqual(model.age(now / 1000 - 600, now), { kind: 'minutes', minutes: 10 }, 'under an hour reads in minutes')
assertEqual(model.age(now / 1000 - 3 * 86400, now).kind, 'day', 'older than yesterday reads as the weekday')
assertEqual(model.age(0, now).kind, '', 'a row with no time shows none')

// 23:30 UTC: Tokyo is already tomorrow, Los Angeles is still today, from London.
const late = Date.UTC(2026, 11, 3, 23, 30, 0)
const zones = [{ label: 'Tokyo', id: 'Asia/Tokyo' }, { label: 'Los Angeles', id: 'America/Los_Angeles' }, { label: 'Nowhere', id: 'Etc/Unknown' }]
const probe = { 'Asia/Tokyo': { offsetMinutes: 540 }, 'America/Los_Angeles': { offsetMinutes: -480 } }
const world = model.worldRows(zones, probe, late, 0, 4)
assertDeepEqual(world.map(row => [row.label, row.hours, row.minutes, row.dayShift, row.offsetMinutes]),
  [['Tokyo', 8, 30, 1, 540], ['Los Angeles', 15, 30, 0, -480]],
  'world clock rows tick from the probed offsets, say whether it is tomorrow there, and skip zones the probe did not answer')
assertEqual(model.worldRows(zones, probe, late, 600, 4)[1].dayShift, -1, 'a city behind the date line from here is still yesterday')
assertEqual(model.worldRows(zones, probe, late, 0, 1).length, 1, 'the world clock keeps to its row limit')
JS
