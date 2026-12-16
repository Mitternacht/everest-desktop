import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import qs.Commons
import "DockExtrasModel.js" as Extras

// The two folders the Dock shows. The home trash is watched for as long as the
// Dock shows it; Downloads is read only while its stack is open. One of these
// serves every screen's Dock.
Item {
  id: root

  property bool trashEnabled: false
  property bool downloadsEnabled: false

  readonly property string home: Quickshell.env("HOME")
  readonly property string dataHome: Quickshell.env("XDG_DATA_HOME") || (home + "/.local/share")
  readonly property string trashDir: dataHome + "/Trash"
  readonly property string downloadsDir: home + "/Downloads"

  // A list pointed at a missing folder shows the working directory instead, so
  // each is built only once its folder is known to be there.
  //
  // The trash: which folder is being watched, by device, inode and birth, since
  // one removed and made again is another folder, and the old watch is dead.
  property string trashIdentity: ""
  property bool trashWatched: false
  property bool trashChanged: false
  property int trashCount: 0
  readonly property bool trashFull: trashCount > 0

  // What has the Downloads stack open.
  property var downloadsHolders: []
  readonly property bool downloadsWanted: downloadsEnabled && downloadsHolders.length > 0
  property bool downloadsReady: false
  readonly property bool downloadsLoaded: !!downloadsLoader.item && downloadsLoader.item.loaded
  property int revision: 0

  function holdDownloads(holder, held) {
    var rest = root.downloadsHolders.filter(function(other) { return other !== holder })
    if (held) rest.push(holder)
    root.downloadsHolders = rest
  }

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

  // Looks at the trash folder again, making it if it is gone, and starts a new
  // watch and list if it is not the one watched so far.
  function checkTrash() {
    if (!root.trashEnabled) return
    if (trashProbe.running) root.trashChanged = true
    else trashProbe.running = true
  }

  function trash(urls) {
    var paths = Extras.trashablePaths(urls, root.home, root.trashDir)
    if (paths.length === 0) return false
    Util.execArgv(["gio", "trash", "--"].concat(paths))
    return true
  }

  function emptyTrash() {
    Util.execArgv(["gio", "trash", "--empty"])
  }

  function openTrash() {
    Util.execArgv(["omarchy-dock", "open-trash"])
  }

  function openDownloads() {
    root.openFile(root.downloadsDir)
  }

  function openFile(path) {
    Util.execArgv(["omarchy-launch-app", "--", "xdg-open", path])
  }

  onTrashEnabledChanged: {
    if (trashEnabled) {
      checkTrash()
    } else {
      trashWatched = false
      trashIdentity = ""
      trashCount = 0
    }
  }
  onDownloadsWantedChanged: {
    if (downloadsWanted) downloadsProbe.running = true
    else downloadsReady = false
  }
  Component.onCompleted: checkTrash()

  Process {
    id: trashProbe
    command: ["bash", "-c", "[[ -d $1 ]] || mkdir -p -- \"$1\" && stat -c %d:%i:%.9W -- \"$1\"", "omarchy-dock-trash", root.trashDir + "/files"]
    stdout: StdioCollector { id: identity }
    onExited: function(code) {
      var found = identity.text.trim()
      if (code === 0 && root.trashEnabled && found !== root.trashIdentity) {
        root.trashWatched = false
        root.trashIdentity = found
        root.trashWatched = true
      }
      if (!root.trashChanged) return
      root.trashChanged = false
      // Deferred: the process still reports running while it signals exit.
      Qt.callLater(root.checkTrash)
    }
  }

  Process {
    id: downloadsProbe
    command: ["mkdir", "-p", "--", root.downloadsDir]
    onExited: function(code) { root.downloadsReady = code === 0 && root.downloadsWanted }
  }

  // Fires as the folder's entries change, and as it is removed.
  FileView {
    path: root.trashWatched ? root.trashDir + "/files" : ""
    watchChanges: true
    preload: false
    printErrors: false
    onFileChanged: root.checkTrash()
  }

  Loader {
    active: root.trashWatched
    sourceComponent: Item {
      FolderListModel {
        id: trashed
        folder: Util.fileUrl(root.trashDir + "/files")
        showDirs: true
        showHidden: true
        showDotAndDotDot: false
        // Taken only once read, so a new list does not show an empty trash
        // while it looks.
        function report() {
          if (status !== FolderListModel.Ready) return
          var emptied = count === 0 && root.trashCount > 0
          root.trashCount = count
          // The whole trash removed takes both watches with it, and this is
          // the only sign of it: look, and make it again if so.
          if (emptied) root.checkTrash()
        }
        onStatusChanged: report()
        onCountChanged: report()
      }
    }
  }

  Loader {
    id: downloadsLoader
    active: root.downloadsWanted && root.downloadsReady
    sourceComponent: Item {
      property alias list: newest
      readonly property bool loaded: newest.status === FolderListModel.Ready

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
