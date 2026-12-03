// The Dock's Trash, Downloads stack, badges and magnification, where they do
// not need Quickshell.

// Trash and Downloads come with the glass Dock; either can be turned on or off
// by name.
function showsFolder(dockConfig, name, glass) {
  var value = dockConfig ? dockConfig[name] : undefined
  return typeof value === "boolean" ? value : !!glass
}

var PARTIAL = /\.(part|crdownload|download|partial|tmp)$/i

// The newest finished files of a folder, newest first.
function recentFiles(entries, limit) {
  return (entries || []).filter(function(entry) {
    var name = String(entry && entry.name || "")
    return name && name.charAt(0) !== "." && !PARTIAL.test(name)
  }).sort(function(a, b) {
    return (Number(b.modified) || 0) - (Number(a.modified) || 0)
  }).slice(0, limit)
}

var IMAGE = /\.(png|jpe?g|gif|webp|bmp|svg)$/i

function isImage(name) {
  return IMAGE.test(String(name || ""))
}

var KINDS = [
  [/\.pdf$/i, ["application-pdf"]],
  [/\.(png|jpe?g|gif|webp|bmp|svg|heic|avif|tiff?)$/i, ["image-x-generic"]],
  [/\.(mp4|mkv|webm|mov|avi)$/i, ["video-x-generic"]],
  [/\.(mp3|flac|ogg|wav|m4a|opus)$/i, ["audio-x-generic"]],
  [/\.(zip|7z|rar|tar|gz|xz|zst|bz2|tgz)$/i, ["package-x-generic", "application-zip"]],
  [/\.(pkg\.tar\.zst|deb|rpm|appimage|iso)$/i, ["package-x-generic"]],
  [/\.(sh|py|js|ts|rb|lua|c|cpp|rs|go|qml|json)$/i, ["text-x-script"]],
  [/\.(txt|md|log|csv|conf|toml|ya?ml)$/i, ["text-x-generic"]]
]

// Theme icon names for a file, best first.
function fileIconNames(name, isDir) {
  if (isDir) return ["folder"]
  for (var i = 0; i < KINDS.length; i++) {
    if (KINDS[i][0].test(String(name || ""))) return KINDS[i][1].concat(["text-x-generic"])
  }
  return ["text-x-generic"]
}

// The URLs of a drop. Qt asks the file transfer portal first when the source
// offers it, and where that fails hands over none; such a source, GTK's
// applications among them, also gives the files' paths as plain text.
function droppedUrls(urls, formats, text) {
  if (urls && urls.length > 0) return urls
  if (!Array.prototype.some.call(formats || [], function(format) { return String(format).indexOf("application/vnd.portal.") === 0 })) return []
  return String(text || "").split(/\r?\n/).filter(function(line) {
    return line.charAt(0) === "/"
  }).map(function(path) {
    return "file://" + path.split("/").map(encodeURIComponent).join("/")
  })
}

// The local paths among dropped URLs that may go to the trash: never the root,
// the home folder, a folder holding either, or what is in the trash already.
function trashablePaths(urls, home, trashDir) {
  var out = []
  for (var i = 0; i < (urls || []).length; i++) {
    var url = String(urls[i])
    if (url.indexOf("file:///") !== 0) continue
    var path
    try {
      path = decodeURIComponent(url.substring(7))
    } catch (e) {
      continue
    }
    path = path.replace(/\/+$/, "")
    if (!path) continue
    if (home && (home === path || home.indexOf(path + "/") === 0)) continue
    if (trashDir && (path === trashDir || path.indexOf(trashDir + "/") === 0)) continue
    if (out.indexOf(path) < 0) out.push(path)
  }
  return out
}

function slug(text) {
  return String(text || "").toLowerCase().replace(/\.desktop$/, "").replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "")
}

// The names one Dock app answers to: its desktop id, that id's last part
// (org.gnome.Nautilus is Nautilus), its name and its icon.
function appNames(app) {
  var key = String(app.key || "")
  var names = [slug(key), slug(app.name), slug(app.icon)]
  var parts = key.split(".")
  if (parts.length > 2) names.push(slug(parts[parts.length - 1]))
  return names.filter(function(name) { return !!name })
}

// The Dock app a notification came from: by the site for a web app's own site,
// else by the desktop entry the sender names, else by the name it gives.
function badgeApp(notification, apps) {
  var site = String(notification.source || "").toLowerCase()
  if (/^[a-z0-9-]+(\.[a-z0-9-]+)+$/.test(site)) {
    for (var w = 0; w < apps.length; w++) {
      if (String(apps[w].startupClass || "").toLowerCase().indexOf("chrome-" + site + "__") === 0) return apps[w].key
    }
  }
  var wanted = [slug(notification.desktopEntry), slug(notification.app), slug(notification.appIcon)]
  for (var i = 0; i < wanted.length; i++) {
    if (!wanted[i]) continue
    // An exact desktop id wins over another app answering to the same name.
    for (var j = 0; j < apps.length; j++) if (slug(apps[j].key) === wanted[i]) return apps[j].key
    for (var k = 0; k < apps.length; k++) if (appNames(apps[k]).indexOf(wanted[i]) >= 0) return apps[k].key
  }
  return ""
}

// Unread notifications per Dock app, as the keys of the notifications.
function badges(apps, unread) {
  var out = {}
  for (var i = 0; i < (unread || []).length; i++) {
    var key = badgeApp(unread[i], apps || [])
    if (!key) continue
    if (!out[key]) out[key] = []
    out[key].push(unread[i].key)
  }
  return out
}

function badgeText(count) {
  return count > 99 ? "99+" : String(count)
}

// The Dock with the pointer on it. slots are the lengths of the slots at rest,
// in order, and grows says which of them hold an icon. An icon grows by how
// near the pointer is to its slot at rest, so the answer never feeds back into
// itself. shift is how far the Dock moves off center for the spot under the
// pointer to stay there.
function magnify(slots, grows, iconSize, maxScale, reach, pointer, strength) {
  var length = 0
  for (var i = 0; i < slots.length; i++) length += slots[i]
  var at = Math.max(0, Math.min(length, pointer))
  var scales = [], extra = [], growth = 0, start = 0, mapped = 0, total = 0, found = false
  for (var j = 0; j < slots.length; j++) {
    var distance = Math.abs(at - (start + slots[j] / 2)) / reach
    var near = grows[j] && distance < 1 ? (Math.cos(Math.PI * distance) + 1) / 2 : 0
    var scale = 1 + (maxScale - 1) * strength * near
    // Whole pixels, so the Dock's outline changes only when it can be seen to.
    var added = Math.round((scale - 1) * iconSize)
    scales.push(scale)
    extra.push(added)
    if (!found && (at <= start + slots[j] || j === slots.length - 1)) {
      mapped = start + growth + (slots[j] ? (at - start) / slots[j] : 0) * (slots[j] + added)
      found = true
    }
    start += slots[j]
    growth += added
  }
  total = growth
  return { scales: scales, extra: extra, shift: found ? at - mapped + total / 2 : 0 }
}

if (typeof module !== "undefined") {
  module.exports = {
    showsFolder: showsFolder,
    recentFiles: recentFiles,
    isImage: isImage,
    fileIconNames: fileIconNames,
    droppedUrls: droppedUrls,
    trashablePaths: trashablePaths,
    badgeApp: badgeApp,
    badges: badges,
    badgeText: badgeText,
    magnify: magnify
  }
}
