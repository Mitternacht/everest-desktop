import QtQuick
import Quickshell.Io

// One kind of question to omarchy-history. Asking again while it runs drops
// the old question, so a quick walk down the timeline only reads where it ends.
Item {
  id: root

  property var pending: null

  signal answered(var data)

  function ask(args) {
    pending = args
    if (process.running) process.running = false
    else start()
  }

  function cancel() {
    pending = null
    process.running = false
  }

  function start() {
    if (!pending || process.running) return
    process.command = ["omarchy-history"].concat(pending, ["--json"])
    pending = null
    process.running = true
  }

  Process {
    id: process
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.pending) return
        var data = null
        try { data = JSON.parse(text) } catch (error) { return }
        root.answered(data)
      }
    }
    onExited: Qt.callLater(root.start)
  }
}
