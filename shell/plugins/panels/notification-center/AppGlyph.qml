import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "CenterModel.js" as CenterModel
import "../../notifications/Icons.js" as Icons
import "../../notifications/Security.js" as Security

// A notification's picture, found the way a toast finds it: the sender's own
// image while it is live, then the icon theme and the desktop entries under
// the names Icons.candidates gives, then the glyph an Omarchy sender asked
// for, then the desktop's own mark for the system group (Omarchy's own
// notices and bare notify-send, whose sender's letter read as a stray "O"
// under the group's "System"), then the first letter of its source.
Item {
  id: root

  property var row: ({})
  property var appLibrary: null
  // A group's header shows the app, never one message's picture.
  property bool appOnly: false
  property real size: Style.space(32)

  implicitWidth: size
  implicitHeight: size

  function entryIcon(icon) {
    var value = String(icon || "")
    if (value.charAt(0) === "/") return Util.fileUrl(value)
    if (!value) return ""
    var library = root.appLibrary
    var indexed = library && library.iconIndex && Object.prototype.hasOwnProperty.call(library.iconIndex, value)
      ? library.iconIndex[value] : ""
    if (indexed && library.userIconsPath && indexed.indexOf(library.userIconsPath) === 0)
      return library.iconSource(value)
    var themed = Quickshell.iconPath(value, true)
    if (themed) return themed
    return indexed ? library.iconSource(value) : ""
  }

  function firstOf(names, look) {
    for (var i = 0; i < names.length; i++) {
      var found = look(names[i])
      if (found) return found
    }
    return ""
  }

  // A live card's pixels die with its sender, and a stored row never keeps an
  // image at all, so only a live row can offer one.
  readonly property string sent: {
    if (root.appOnly || !root.row || !root.row.live) return ""
    var image = String(root.row.image || "")
    return /^image:\/\/qsimage\/[0-9]+\/[0-9]+$/.test(image) ? image : Security.localImageUrl(image)
  }
  readonly property var sources: {
    var appsRevision = DesktopEntries.applications.values.length
    var want = Icons.candidates(root.row)
    var found = [root.sent,
      root.firstOf(want.themed, function(name) { return root.entryIcon(name) }),
      root.firstOf(want.entries, function(name) {
        var entry = DesktopEntries.heuristicLookup(name)
        return entry ? root.entryIcon(entry.icon) : ""
      })]
    return found.filter(function(url, i) { return url && found.indexOf(url) === i })
  }
  readonly property string sourcesKey: sources.join("\n")
  property int failed: 0
  onSourcesKeyChanged: failed = 0
  function skip(url) { if (url === best && failed < sources.length) failed += 1 }
  readonly property string best: sources[failed] || ""
  // An app's own icon, drawn as the Dock draws it, and not a message's picture.
  readonly property bool faced: best !== "" && best !== sent && !Icons.isSymbolic(best)
  readonly property bool pictured: (faced ? face.status : picture.status) === Image.Ready && best !== ""
  readonly property string glyph: String(root.row && root.row.glyph || "")
  readonly property bool systemMark: !root.pictured && root.glyph === "" && CenterModel.groupKey(root.row) === "system"

  AppIcon {
    id: face
    anchors.fill: parent
    visible: root.pictured && root.faced
    source: root.faced ? root.best : ""
    // Once this status has settled: changing the source while it does is a loop.
    onStatusChanged: if (status === Image.Error) Qt.callLater(root.skip, root.best)
  }

  Image {
    id: picture
    anchors.fill: parent
    source: root.faced ? "" : root.best
    sourceSize.width: Math.round(root.size * 2)
    sourceSize.height: Math.round(root.size * 2)
    fillMode: Image.PreserveAspectFit
    asynchronous: true
    smooth: true
    visible: root.pictured && !root.faced
    onStatusChanged: if (status === Image.Error && root.failed < root.sources.length) root.failed += 1
  }

  // The desktop itself speaking, under a layered icon set.
  AppIcon {
    id: ownFace
    anchors.fill: parent
    visible: root.systemMark && layered
    icon: root.systemMark ? "peak" : ""
  }

  Rectangle {
    anchors.fill: parent
    visible: !root.pictured && !ownFace.visible
    radius: width * 0.28
    color: Util.alpha(Commons.Color.foreground, 0.12)

    MountainMark {
      anchors.centerIn: parent
      visible: root.systemMark
      width: Math.round(root.size * 0.62)
      height: width
    }

    Text {
      anchors.centerIn: parent
      visible: !root.systemMark
      textFormat: Text.PlainText
      text: root.glyph !== "" ? root.glyph
        : String(root.row && (root.row.source || root.row.app) || "•").substring(0, 1).toUpperCase()
      color: Commons.Color.foreground
      opacity: 0.8
      font.family: Style.font.family
      font.pixelSize: Math.round(root.size * 0.5)
      font.letterSpacing: Style.tracking(Math.round(root.size * 0.5))
      font.weight: Font.DemiBold
    }
  }
}
