pragma Singleton

import QtQuick
import Quickshell

// The layered icon set in use, as bin/omarchy-theme-icon-layers left it for the
// shell: which names it draws, and each icon's colors and depths in the current
// theme. Empty while the set in use is a plain one. Ui/AppIcon draws from it.
Singleton {
  id: root

  readonly property string home: Quickshell.env("HOME")
  readonly property string folder: home + "/.local/state/omarchy/current/icon-layers"
  // Where the set's finished drawings are linked for other apps to read.
  readonly property var linkedFrom: [(Quickshell.env("XDG_DATA_HOME") || home + "/.local/share") + "/icons/", home + "/.local/state/omarchy/current/"]

  readonly property var data: {
    try { return JSON.parse(file.text) || null } catch (e) { return null }
  }
  readonly property bool active: !!data && !!data.icons
  readonly property var plain: active ? data.plain : null
  // What the icons are drawn as: default, dark, clear or tinted.
  readonly property string appearance: active ? String(data.appearance) : ""

  readonly property WatchedFile file: WatchedFile { path: root.folder + "/layers.json" }
  // The folder comes and goes with a layered set, and a file in one that is not
  // there cannot be watched. This one is written last on every switch.
  readonly property WatchedFile revision: WatchedFile {
    path: root.home + "/.local/state/omarchy/current/icons.revision"
    onTextChanged: root.file.reread()
  }

  function has(icon) { return active && Object.prototype.hasOwnProperty.call(data.icons, icon) }

  // The layered icon behind an icon name, or "".
  function named(name) {
    return active && Object.prototype.hasOwnProperty.call(data.names, name) ? data.names[name] : ""
  }

  // The layered icon behind an icon's URL, or "": one the theme lookup found by
  // name, or one of the set's own drawings.
  function behind(url) {
    if (!active) return ""
    var value = String(url || "")
    if (value.indexOf("image://icon/") === 0) return named(value.slice(13).split("?")[0])
    if (value.indexOf("file://") !== 0) return ""
    var path = decodeURIComponent(value.slice(7).split("?")[0])
    if (!linkedFrom.some(function(folder) { return path.indexOf(folder) === 0 })) return ""
    var file = path.slice(path.lastIndexOf("/") + 1)
    return file.slice(-4) === ".svg" ? named(file.slice(0, -4)) : ""
  }

  function entry(icon) { return has(icon) ? data.icons[icon] : null }
  function sheet(icon) { return has(icon) ? Util.fileUrl(folder + "/sheets/" + icon + ".svg") + "?" + data.icons[icon].sheet : "" }
}
