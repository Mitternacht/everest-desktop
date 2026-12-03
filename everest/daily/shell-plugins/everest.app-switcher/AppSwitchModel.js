// Application identity comes from the desktop entry claiming the app id, with
// the actual app id as fallback. Titles and process ids never group applications.
function applicationKey(window) {
  if (!window || !window.appId) return ""
  return window.desktopId ? "desktop:" + window.desktopId : "app:" + window.appId
}

function address(value) {
  var raw = String(value || "").replace(/^0x/, "")
  return /^[0-9a-fA-F]+$/.test(raw) ? "0x" + raw.toLowerCase() : ""
}

function eligible(window) {
  return !!applicationKey(window) && !!address(window.address) && !window.parent
    && (window.workspaceId >= 1 || window.minimized === true)
}

function buildGroups(windows, activeAddress) {
  var groups = []
  var byKey = Object.create(null)
  var active = address(activeAddress)
  // The current application can be focused on an excluded special workspace.
  // Keep its identity separate so the first step only skips the actual current
  // app, rather than blindly skipping the most recent eligible one.
  var currentKey = "", latestKey = "", latest = Infinity
  for (var j = 0; j < (windows || []).length; j++) {
    var candidate = windows[j]
    var candidateKey = applicationKey(candidate)
    if (!candidateKey || !address(candidate.address)) continue
    if (active && address(candidate.address) === active) currentKey = candidateKey
    var candidateRank = Number(candidate.focusOrder)
    if (isFinite(candidateRank) && candidateRank >= 0 && candidateRank < latest) {
      latest = candidateRank
      latestKey = candidateKey
    }
  }
  if (!currentKey) currentKey = latestKey
  for (var i = 0; i < (windows || []).length; i++) {
    var window = windows[i]
    if (!eligible(window)) continue
    var key = applicationKey(window)
    var rank = Number(window.focusOrder)
    if (!isFinite(rank) || rank < 0) rank = 999999
    if (active && address(window.address) === active) rank = -1
    if (!byKey[key]) {
      byKey[key] = { key: key, name: window.name || window.appId, icon: window.icon || window.appId,
                     windows: [], rank: rank, order: i }
      groups.push(byKey[key])
    }
    byKey[key].rank = Math.min(byKey[key].rank, rank)
    byKey[key].windows.push({ window: window, rank: rank, order: i })
  }
  if (currentKey && byKey[currentKey]) byKey[currentKey].rank = -1
  groups.sort(function(a, b) { return a.rank - b.rank || a.order - b.order })
  groups.forEach(function(group) {
    group.current = group.key === currentKey
    // Prefer a running window to restoring one the user minimized. Within
    // either set, switch to this app's most recently focused window.
    group.windows.sort(function(a, b) {
      return Number(a.window.minimized === true) - Number(b.window.minimized === true)
        || a.rank - b.rank || a.order - b.order
    })
    group.windows = group.windows.map(function(entry) { return entry.window })
  })
  return groups
}

function begin(groups, direction) {
  var list = groups || []
  var keys = list.map(function(group) { return group.key })
  var start = keys.length > 1 && list[0].current ? 1 : 0
  var index = direction < 0 ? keys.length - 1 : start
  return { keys: keys, selectedKey: keys[index] || "" }
}

// Freeze order during one chord. Closing an app prunes it; new apps join at the
// end. The selected identity survives a refresh and an unrelated window closing.
function reconcile(session, groups) {
  var live = (groups || []).map(function(group) { return group.key })
  var old = session || { keys: [], selectedKey: "" }
  var keys = old.keys.filter(function(key) { return live.indexOf(key) >= 0 })
  live.forEach(function(key) { if (keys.indexOf(key) < 0) keys.push(key) })
  var selected = old.selectedKey
  if (keys.indexOf(selected) < 0) {
    var index = Math.max(0, old.keys.indexOf(selected))
    selected = keys[Math.min(index, keys.length - 1)] || ""
  }
  return { keys: keys, selectedKey: selected }
}

function cycle(session, groups, direction) {
  if (!session) return begin(groups, direction)
  var next = reconcile(session, groups)
  if (next.keys.length === 0) return next
  var index = next.keys.indexOf(next.selectedKey)
  index = (index + (direction < 0 ? -1 : 1) + next.keys.length) % next.keys.length
  return { keys: next.keys, selectedKey: next.keys[index] }
}

function selectedGroup(session, groups) {
  if (!session) return null
  for (var i = 0; i < (groups || []).length; i++) {
    if (groups[i].key === session.selectedKey) return groups[i]
  }
  return null
}


// Copied from Omarchy's dock (DockModel.js): a personal plugin cannot import
// files from another plugin's directory.
var MINIMIZED_WORKSPACE = "special:minimized"

function isMinimizedWorkspace(name) {
  return String(name || "") === MINIMIZED_WORKSPACE
}

// A terminal app's window carries the app id its launcher gave the terminal;
// the desktop entry that passes that app id claims it.
function claimingEntryId(appId, entries) {
  var id = String(appId || "")
  if (!id) return ""
  var list = entries || []
  var flag = "--app-id=" + id
  for (var i = 0; i < list.length; i++) {
    var words = String(list[i].execString || "").split(/\s+/)
    if (words.indexOf(flag) >= 0) return list[i].id
  }
  if (id.indexOf("org.omarchy.") !== 0) return ""
  var command = id.slice("org.omarchy.".length)
  for (var j = 0; j < list.length; j++) {
    var program = String((list[j].command || [])[0] || "")
    if (list[j].runInTerminal && program.slice(program.lastIndexOf("/") + 1) === command) return list[j].id
  }
  return ""
}

if (typeof module !== "undefined") {
  module.exports = { applicationKey: applicationKey, address: address, eligible: eligible,
    buildGroups: buildGroups, begin: begin, reconcile: reconcile, cycle: cycle, selectedGroup: selectedGroup,
    isMinimizedWorkspace: isMinimizedWorkspace, claimingEntryId: claimingEntryId }
}
