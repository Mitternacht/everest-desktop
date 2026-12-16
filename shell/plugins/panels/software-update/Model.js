// What the Software Update window reads: the pending packages, the update
// check's verdict, the last full upgrade from pacman's log and the restore
// points. Pure and Qt-free, so test/shell.d/software-update-test.sh runs it
// under node.

function lines(text) {
  return String(text || "").split("\n").map(function(line) { return line.trim() }).filter(Boolean)
}

// "name 1.0-1 -> 1.1-1", as checkupdates and omarchy-update-available print it,
// and omarchy-update-available's "omarchy-dev-checkout 3 new commits on origin/x".
function parsePackages(text) {
  var out = []
  lines(text).forEach(function(line) {
    var package_ = /^(\S+)\s+(\S+)\s+->\s+(\S+)/.exec(line)
    if (package_) {
      out.push({ name: package_[1], from: package_[2], to: package_[3], commits: 0 })
      return
    }
    var checkout = /^(omarchy-dev-checkout)\s+(\d+)\s+new\s+commits?\s+on\s+(\S+)/.exec(line)
    if (checkout) out.push({ name: checkout[1], from: "", to: checkout[3], commits: Number(checkout[2]) })
  })
  return out
}

// The repository list, plus whatever only omarchy-update-available knows about
// (a development checkout's new commits).
function pendingList(repository, reported) {
  var seen = ({})
  repository.forEach(function(entry) { seen[entry.name] = true })
  return reported.filter(function(entry) { return !seen[entry.name] }).concat(repository)
}

// The Omarchy release waiting, if the check named it.
function omarchyUpdate(entries) {
  for (var i = 0; i < entries.length; i++) {
    var name = entries[i].name
    if (name === "omarchy" || name === "omarchy-dev" || name === "omarchy-dev-checkout") return entries[i]
  }
  return null
}

// The check's output: "SYNCED AVAILABLE", the exit codes of checkupdates and
// omarchy-update-available, then each one's lines around a "--" line.
function parseCheck(text) {
  var all = String(text || "").split("\n")
  var codes = (all.shift() || "").split(" ")
  var split = all.indexOf("--")
  var synced = Number(codes[0])
  var available = codes[1] === "0"
  var repository = parsePackages(all.slice(0, split).join("\n"))
  var reported = parsePackages(all.slice(split + 1).join("\n"))
  return {
    available: available,
    // checkupdates exits 2 when there is nothing to update.
    packagesFailed: split < 0 || (synced !== 0 && synced !== 2),
    packages: pendingList(repository, reported),
    omarchy: available ? omarchyUpdate(reported) : null
  }
}

// available: omarchy-update-available exited 0, which is what lights the
// menu-bar indicator. packagesFailed: checkupdates could not sync, in which
// case "up to date" from the same check means nothing.
function verdict(state) {
  if (state.checking) return "checking"
  if (state.available) return "available"
  if (state.packageCount > 0) return "packages"
  if (state.packagesFailed) return "unknown"
  return "current"
}

function parseLogTime(stamp) {
  var time = Date.parse(String(stamp).replace(/([+-]\d\d)(\d\d)$/, "$1:$2"))
  return isNaN(time) ? 0 : time
}

// When the last full system upgrade in pacman.log completed, in milliseconds,
// or 0. Only a completed transaction counts: an upgrade a hook blocked starts
// none, and a failed or interrupted one doesn't complete. The next pacman run
// ends an upgrade's turn, so its transaction isn't taken for the upgrade's.
function lastUpgrade(text) {
  var last = 0
  var upgrading = false
  lines(text).forEach(function(line) {
    var match = /^\[([^\]]+)\] \[(?:PACMAN|ALPM)\] (starting full system upgrade$|Running '|transaction (?:completed|failed|interrupted)$)/.exec(line)
    if (!match) return
    if (match[2] === "starting full system upgrade") {
      upgrading = true
      return
    }
    if (upgrading && match[2] === "transaction completed") last = parseLogTime(match[1]) || last
    upgrading = false
  })
  return last
}

// RFC 4180 enough for snapper's --csvout: quoted fields, doubled quotes.
function csvFields(line) {
  var fields = [""]
  var quoted = false
  for (var i = 0; i < line.length; i++) {
    var c = line[i]
    if (quoted) {
      if (c !== '"') fields[fields.length - 1] += c
      else if (line[i + 1] === '"') { fields[fields.length - 1] += '"'; i++ }
      else quoted = false
    } else if (c === '"') quoted = true
    else if (c === ",") fields.push("")
    else fields[fields.length - 1] += c
  }
  return fields
}

// "2026-12-03 13:05:14", snapper --iso's local time.
function parseSnapperDate(text) {
  var match = /^(\d{4})-(\d\d)-(\d\d) (\d\d):(\d\d):(\d\d)$/.exec(String(text))
  if (!match) return 0
  return new Date(+match[1], match[2] - 1, +match[3], +match[4], +match[5], +match[6]).getTime()
}

// The record omarchy-snapshot keeps of `snapper --csvout list
// --columns number,date,description`, newest first. Number 0 is the running
// system, not a snapshot.
function parseSnapperCsv(text) {
  var rows = lines(text)
  if (rows.length === 0) return []
  var header = csvFields(rows[0])
  var number = header.indexOf("number")
  var date = header.indexOf("date")
  var description = header.indexOf("description")
  if (number < 0) return []
  return rows.slice(1).map(function(row) {
    var fields = csvFields(row)
    return {
      number: Number(fields[number]),
      time: parseSnapperDate(fields[date]),
      description: fields[description] || ""
    }
  }).filter(function(entry) { return entry.number > 0 })
    .sort(function(a, b) { return b.number - a.number })
}

// systemd-boot's `omarchy-snapshot list`: "NUMBER<TAB>TITLE", newest first.
function parseBootEntries(text) {
  var seen = ({})
  var out = []
  lines(text).forEach(function(line) {
    var match = /^(\d+)\t(.+)$/.exec(line)
    if (!match || seen[match[1]]) return
    seen[match[1]] = true
    out.push({ number: Number(match[1]), time: 0, description: match[2] })
  })
  return out
}

// The snapshot probe's output: the boot loader on the first line, then that
// loader's listing. "norecord" means nothing has recorded Limine's snapshots
// yet, which is not the same as there being none.
function parseSnapshots(text) {
  var all = String(text || "").split("\n")
  var backend = (all.shift() || "").trim()
  var body = all.join("\n")
  // Only these two put snapshots in a boot menu. Anything else has none to
  // list and no steps to recover with.
  var bootable = backend === "limine" || backend === "systemd-boot"
  if (!bootable) return { backend: backend, bootable: false, recorded: true, entries: [] }
  if (body.trim() === "norecord") return { backend: backend, bootable: true, recorded: false, entries: [] }
  return {
    backend: backend,
    bootable: true,
    recorded: true,
    entries: backend === "systemd-boot" ? parseBootEntries(body) : parseSnapperCsv(body)
  }
}

if (typeof module !== "undefined") {
  module.exports = {
    parsePackages: parsePackages,
    pendingList: pendingList,
    omarchyUpdate: omarchyUpdate,
    parseCheck: parseCheck,
    verdict: verdict,
    lastUpgrade: lastUpgrade,
    parseSnapperCsv: parseSnapperCsv,
    parseBootEntries: parseBootEntries,
    parseSnapshots: parseSnapshots
  }
}
