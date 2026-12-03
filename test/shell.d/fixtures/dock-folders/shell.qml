import QtQuick
import Quickshell
import Quickshell.Io
import "plugins/dock"

// The real DockFolders against real folders in the fixture's HOME: the Trash
// keeps following its folder after that is removed and made again, and
// Downloads is listed only while its stack is held open.
ShellRoot {
  id: root

  readonly property string resultPath: Quickshell.env("OMARCHY_QML_TEST_RESULT")
  readonly property string files: Quickshell.env("HOME") + "/.local/share/Trash/files"
  readonly property string downloads: Quickshell.env("HOME") + "/Downloads"
  property var failures: []
  property int step: 0
  property int waited: 0

  // Each step runs a command, if any, then waits for its condition.
  readonly property var steps: [
    { name: "an empty trash", until: function() { return folders.trashIdentity !== "" && !folders.trashFull } },
    { name: "a trashed file fills it", run: "touch \"$1/a\"", until: function() { return folders.trashCount === 1 } },
    { name: "removing the folder empties it", run: "rm -rf \"$1\"", until: function() { return !folders.trashFull } },
    { name: "the folder made again is followed", run: "mkdir -p \"$1\" && touch \"$1/b\" \"$1/c\"", until: function() { return folders.trashCount === 2 } },
    { name: "a folder replaced at once is followed", run: "rm -rf \"$1\" && mkdir -p \"$1\" && sleep 0.5 && touch \"$1/d\"", until: function() { return folders.trashCount === 1 } },
    { name: "removing the whole trash empties it", run: "rm -rf \"$(dirname \"$1\")\"", until: function() { return !folders.trashFull } },
    { name: "the whole trash made again is followed", run: "mkdir -p \"$1\" && touch \"$1/e\" \"$1/f\" \"$1/g\"", until: function() { return folders.trashCount === 3 } },
    { name: "Downloads is not read while closed", run: "mkdir -p \"$2\" && touch \"$2/report.pdf\"", until: function() { return !folders.downloadsLoaded && folders.recent(5).length === 0 } },
    { name: "Downloads is read while open", hold: true, until: function() { return folders.recent(5).length === 1 } },
    { name: "Downloads is let go once closed", hold: false, until: function() { return !folders.downloadsLoaded && folders.recent(5).length === 0 } },
    { name: "Downloads turned off is not read", disable: true, hold: true, until: function() { return !folders.downloadsLoaded } }
  ]

  function begin() {
    var next = steps[step]
    if (next.disable) folders.downloadsEnabled = false
    if (next.hold !== undefined) folders.holdDownloads(root, next.hold)
    if (next.run) {
      shell.command = ["bash", "-c", next.run, "_", files, downloads]
      shell.running = true
    }
    waited = 0
    poll.restart()
  }

  function finish() {
    poll.stop()
    var payload = JSON.stringify({ ok: failures.length === 0, failures: failures })
    Quickshell.execDetached(["bash", "-c", 'printf "%s" "$1" > "$2"', "_", payload, resultPath])
  }

  DockFolders {
    id: folders
    trashEnabled: true
    downloadsEnabled: true
  }

  Process { id: shell }

  Timer {
    id: poll
    interval: 100
    repeat: true
    onTriggered: {
      // Give a wrong answer time to show before taking a right one.
      if (++root.waited < 4 || shell.running) return
      var current = root.steps[root.step]
      if (!current.until()) {
        if (root.waited < 60) return
        root.failures = root.failures.concat([current.name])
        root.finish()
        return
      }
      if (++root.step === root.steps.length) root.finish()
      else root.begin()
    }
  }

  Component.onCompleted: begin()
}
