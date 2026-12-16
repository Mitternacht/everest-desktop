import QtQuick
import Quickshell.Io

// Reads a command's output when asked. Asking again while it runs reads once
// more afterwards, so the answer is never older than the last request.
Item {
  id: reader

  property var command: []
  property bool autostart: true
  property bool loaded: false
  readonly property bool busy: process.running

  signal read(string text)

  property bool again: false

  visible: false

  function refresh() {
    if (process.running) again = true
    else process.running = true
  }

  Component.onCompleted: if (autostart) refresh()

  Process {
    id: process
    command: reader.command
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        reader.loaded = true
        reader.read(text)
      }
    }
    onExited: if (reader.again) {
      reader.again = false
      Qt.callLater(reader.refresh)
    }
  }
}
