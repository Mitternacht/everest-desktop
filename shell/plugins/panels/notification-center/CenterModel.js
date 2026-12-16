// What the Notification Center lists: the cards on screen and the history the
// notification service already keeps, merged and grouped by app. Pure and
// Qt-free, so test/shell.d/notification-center-test.sh runs it under node.

// A closed row that was clicked, or cleared from the center, is done with.
var GONE = { activated: true, cleared: true }

// The service's "no recent notifications" notice is not a notification.
function isPlaceholder(key) {
  return String(key || "").indexOf("placeholder") === 0
}

// Every card on screen (unless it is on its way out) and every stored entry
// that is still news, newest first. A key on screen and in history is the
// card: it still has its sender, and with it the sender's buttons.
function entries(liveRows, leaving, history) {
  var out = [], seen = Object.create(null)
  var gone = leaving || {}
  var live = liveRows || []
  for (var i = 0; i < live.length; i++) {
    var row = live[i]
    var key = String(row && row.key || "")
    if (!key || seen[key] || isPlaceholder(key) || gone[key]) continue
    seen[key] = true
    out.push(withSource(row, true))
  }
  var stored = history || []
  for (var j = 0; j < stored.length; j++) {
    var entry = stored[j]
    var storedKey = String(entry && entry.key || "")
    if (!storedKey || seen[storedKey] || isPlaceholder(storedKey) || GONE[entry.closed_reason]) continue
    seen[storedKey] = true
    out.push(withSource(entry, false))
  }
  out.sort(function(a, b) { return (Number(b.ts) || 0) - (Number(a.ts) || 0) })
  return out
}

function withSource(row, live) {
  var out = {}
  for (var k in row) out[k] = row[k]
  out.live = live
  return out
}

// One group per app. Omarchy's own toasts and bare notify-send each arrive
// grouped by their own key, which would make every one a group of one; here
// they share a single system group.
function groupKey(row) {
  var key = String(row && row.groupKey || "")
  if (!key || key.indexOf("toast:") === 0) return "system"
  return key
}

// The group's name as the sender gave it. "" for the system group, which the
// QML names in the user's language.
function groupLabel(key, row) {
  if (key === "system") return ""
  if (key.indexOf("web:") === 0) return key.substring(4)
  return String(row && (row.app || row.source) || key.replace(/^app:/, ""))
}

// Groups in the order of their newest notification.
function groups(rows) {
  var order = [], byKey = Object.create(null)
  for (var i = 0; i < (rows || []).length; i++) {
    var key = groupKey(rows[i])
    if (!byKey[key]) {
      byKey[key] = { key: key, label: groupLabel(key, rows[i]), rows: [], ts: Number(rows[i].ts) || 0 }
      order.push(key)
    }
    byKey[key].rows.push(rows[i])
  }
  return order.map(function(key) { return byKey[key] })
}

// A collapsed group shows its newest notification with the rest stacked
// behind it; an open one shows them all.
function visibleRows(group, expanded) {
  if (!group || !group.rows) return []
  return expanded ? group.rows : group.rows.slice(0, 1)
}

function keysOf(rows) {
  return (rows || []).map(function(row) { return String(row.key) })
}

// How long ago, as a kind the QML words: under a minute is "now", then
// minutes, then the clock time today, then yesterday, then the weekday.
function age(tsSeconds, nowMs) {
  var t = Number(tsSeconds || 0) * 1000
  if (!t) return { kind: "" }
  var s = Math.max(0, (nowMs - t) / 1000)
  if (s < 60) return { kind: "now" }
  if (s < 3600) return { kind: "minutes", minutes: Math.floor(s / 60) }
  var then = new Date(t), now = new Date(nowMs)
  if (then.toDateString() === now.toDateString()) return { kind: "time" }
  if (new Date(nowMs - 86400000).toDateString() === then.toDateString()) return { kind: "yesterday" }
  return { kind: "day" }
}

// The world clock's rows: each zone with its offset from the probe, the time
// there as hours and minutes, and how many days it is ahead of or behind here.
function worldRows(zones, probe, nowMs, localOffsetMinutes, limit) {
  var out = []
  for (var i = 0; i < (zones || []).length && out.length < (limit || 4); i++) {
    var zone = zones[i]
    var known = probe ? probe[zone.id] : null
    if (!known) continue
    var offset = Number(known.offsetMinutes)
    var there = new Date(nowMs + offset * 60000)
    var here = new Date(nowMs + localOffsetMinutes * 60000)
    var dayShift = Math.round((Date.UTC(there.getUTCFullYear(), there.getUTCMonth(), there.getUTCDate())
                             - Date.UTC(here.getUTCFullYear(), here.getUTCMonth(), here.getUTCDate())) / 86400000)
    out.push({ id: zone.id, label: zone.label || zone.id, hours: there.getUTCHours(), minutes: there.getUTCMinutes(),
               dayShift: dayShift, offsetMinutes: offset - localOffsetMinutes })
  }
  return out
}

if (typeof module !== "undefined") {
  module.exports = {
    entries: entries,
    groupKey: groupKey,
    groupLabel: groupLabel,
    groups: groups,
    visibleRows: visibleRows,
    keysOf: keysOf,
    age: age,
    worldRows: worldRows
  }
}
