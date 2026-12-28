var modifiers = ["SUPER", "CTRL", "ALT", "SHIFT"]
var keys = ["LEFT", "RIGHT", "UP", "DOWN", "RETURN", "BACKSPACE", "SPACE", "TAB", "DELETE"]
  .concat("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789".split(""))
  .concat(["F1","F2","F3","F4","F5","F6","F7","F8","F9","F10","F11","F12"])

function parse(text, fallback) {
  try { return JSON.parse(text) || fallback } catch (_) { return fallback }
}

function validBox(b) {
  return Array.isArray(b) && b.length === 4 && b.every(function(n) {
    return Number.isInteger(n) && n >= 0 && n <= 12
  }) && b[0] < b[2] && b[1] < b[3]
}

function rectangle(x, y, endX, endY) {
  function cell(n) { return Math.min(11, Math.max(0, Math.floor(n * 12))) }
  var a = cell(x), b = cell(y), c = cell(endX), d = cell(endY)
  return [Math.min(a, c), Math.min(b, d), Math.max(a, c) + 1, Math.max(b, d) + 1]
}

function load(items, saved) {
  var result = {}
  items.forEach(function(item) {
    var entry = saved[item.id] || {}
    var key = typeof entry.key === "string" ? entry.key : item.key
    result[item.id] = { key: key, box: item.box && validBox(entry.box) ? entry.box : item.box }
  })
  return result
}

// Hyprland reports modifiers as XKB masks. Ignore this pane's own live binds
// so moving a shortcut between actions in a single edit is possible.
function conflict(items, draft, binds) {
  var used = {}
  var own = items.map(function(item) { return item.description })
  for (var i = 0; i < items.length; i++) {
    var id = items[i].id
    var chord = draft[id].key
    if (!chord) continue
    var parts = chord.split(" + ")
    var key = parts.pop()
    var mask = 0
    var canonical = modifiers.filter(function(m, index) {
      if (parts.indexOf(m) < 0) return false
      mask |= [64, 4, 8, 1][index]
      return true
    })
    if (!(mask & 76) || keys.indexOf(key) < 0 || canonical.join(" + ") !== parts.join(" + "))
      return { kind: "invalid", id: id }
    if (used[chord]) return { kind: "duplicate", id: id, other: used[chord] }
    used[chord] = id
    if (binds.some(function(b) {
      return !b.submap && b.modmask === mask && String(b.key).toUpperCase() === key && own.indexOf(b.description) < 0
    })) return { kind: "reserved", id: id }
  }
  return null
}

if (typeof module !== "undefined") module.exports = { rectangle, load, conflict, validBox }
