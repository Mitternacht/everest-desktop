// Paths, sizes and which row to show, for the File History panel.

function parentOf(path) {
  var cut = String(path).lastIndexOf("/")
  return cut > 0 ? String(path).slice(0, cut) : "/"
}

function baseName(path) {
  return String(path).slice(String(path).lastIndexOf("/") + 1)
}

// The path under the home mount, as the header shows it.
function displayPath(path, home) {
  if (home && (path === home || String(path).indexOf(home + "/") === 0)) return "~" + String(path).slice(home.length)
  return path
}

function sizeUnit(bytes) {
  var units = ["B", "KB", "MB", "GB", "TB"]
  var value = Number(bytes) || 0
  var unit = 0
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024
    unit++
  }
  return { value: value, decimals: unit === 0 ? 0 : 1, unit: units[unit] }
}

// The snapshot to show after a timeline loads: the one already shown, else the
// newest that has the folder.
function pickSnapshot(rows, current) {
  var fallback = -1
  for (var i = 0; i < rows.length; i++) {
    if (!rows[i].exists) continue
    if (rows[i].number === current) return current
    if (fallback < 0) fallback = rows[i].number
  }
  return fallback
}

// The newest version that differs from today's, which is what someone looking
// for an earlier copy of a file came for.
function earlierVersion(versions) {
  for (var i = 0; i < versions.length; i++) {
    if (!versions[i].current) return versions[i].snapshot
  }
  return -1
}

function visibleEntries(entries, showHidden) {
  return showHidden ? entries : entries.filter(function(entry) { return !entry.hidden })
}

function indexOfName(entries, name) {
  for (var i = 0; i < entries.length; i++) {
    if (entries[i].name === name) return i
  }
  return -1
}
