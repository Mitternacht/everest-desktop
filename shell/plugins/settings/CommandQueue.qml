import QtQuick
import Quickshell.Io

// Runs commands one at a time, in order. `input`, when given, is written to the
// command's stdin followed by a newline, which keeps secrets out of argv.
Item {
  id: queue

  property var pending: []
  property bool running: false
  property string secret: ""
  readonly property bool busy: running || pending.length > 0

  signal finished(var command, int code, string error)

  visible: false

  function run(command, input) {
    pending = pending.concat([{ command: command, input: input === undefined ? "" : String(input) }])
    next()
  }

  function next() {
    if (running || pending.length === 0) return
    var job = pending[0]
    pending = pending.slice(1)
    running = true
    secret = job.input
    process.command = job.command
    process.running = true
  }

  Process {
    id: process
    stdinEnabled: true
    stderr: StdioCollector { id: errors; waitForEnd: true }
    onStarted: {
      if (queue.secret !== "") write(queue.secret + "\n")
      queue.secret = ""
    }
    onExited: function(code) {
      var command = process.command
      var error = String(errors.text || "").trim()
      queue.running = false
      queue.finished(command, code, error)
      Qt.callLater(queue.next)
    }
  }
}
