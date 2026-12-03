import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import qs.Commons
import "DockExtrasModel.js" as Extras

// The two folders the Dock shows, the home trash and Downloads, kept current by
// directory watches. One of these serves every screen's Dock.
Item {
  id: root

  property bool enabled: false

  readonly property string home: Quickshell.env("HOME")
  readonly property string dataHome: Quickshell.env("XDG_DATA_HOME") || (home + "/.local/share")
  readonly property string trashDir: dataHome + "/Trash"
  readonly property string downloadsDir: home + "/Downloads"

  // A watch needs its folder to be there, and a list pointed at a missing one
  // shows the working directory instead, so the lists are built only once both
  // folders exist.
  property bool ready: false
  property int revision: 0
  readonly property int trashCount: trashLoader.item ? trashLoader.item.count : 0
  readonly property bool trashFull: trashCount > 0

  // The newest files in Downloads, read when asked; bind through revision.
  function recent(limit) {
    var model = downloadsLoader.item ? downloadsLoader.item.list : null
    if (!model) return []
    var entries = []
    for (var i = 0; i < model.count; i++) {
      entries.push({
        name: model.get(i, "fileName"),
        path: model.get(i, "filePath"),
        modified: Number(model.get(i, "fileModified")),
        isDir: model.get(i, "fileIsDir")
      })
    }
    return Extras.recentFiles(entries, limit)
  }

  // Makes either folder again if something removed it, which also ends its
  // watch. Run at startup and as the Dock is about to use them.
  function ensure() {
    if (root.enabled && !prepare.running) prepare.running = true
  }

  function trash(urls) {
    var paths = Extras.trashablePaths(urls, root.home, root.trashDir)
    if (paths.length === 0) return false
    root.ensure()
    Util.execArgv(["gio", "trash", "--"].concat(paths))
    return true
  }

  function emptyTrash() {
    Util.execArgv(["gio", "trash", "--empty"])
  }

  function openTrash() {
    Util.execArgv(["uwsm-app", "--", "nautilus", "--new-window", "trash:///"])
  }

  function openDownloads() {
    Util.execArgv(["uwsm-app", "--", "nautilus", "--new-window", root.downloadsDir])
  }

  function openFile(path) {
    Util.execArgv(["uwsm-app", "--", "xdg-open", path])
  }

  onEnabledChanged: ensure()
  Component.onCompleted: ensure()

  Process {
    id: prepare
    command: ["bash", "-c", "[[ -d $1 && -d $2 ]] && exit 0; mkdir -p -- \"$1\" \"$2\" && echo made", "omarchy-dock-folders", root.trashDir + "/files", root.downloadsDir]
    stdout: StdioCollector { id: made }
    onExited: function(code) {
      if (code !== 0) return
      // A folder made anew needs a new list, whose watch starts with it.
      if (made.text.trim() === "made") root.ready = false
      root.ready = true
    }
  }

  Loader {
    id: trashLoader
    active: root.enabled && root.ready
    sourceComponent: Item {
      readonly property int count: files.count

      FolderListModel {
        id: files
        folder: Util.fileUrl(root.trashDir + "/files")
        showDirs: true
        showHidden: true
        showDotAndDotDot: false
      }
    }
  }

  Loader {
    id: downloadsLoader
    active: root.enabled && root.ready
    sourceComponent: Item {
      property alias list: newest

      FolderListModel {
        id: newest
        folder: Util.fileUrl(root.downloadsDir)
        showDirs: true
        showDotAndDotDot: false
        sortField: FolderListModel.Time
        onCountChanged: root.revision++
        onModelReset: root.revision++
        onLayoutChanged: root.revision++
        onDataChanged: root.revision++
        onStatusChanged: root.revision++
      }
    }
  }
}
