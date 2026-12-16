import QtQuick
import Quickshell.Hyprland
import "PaneModel.js" as Model

// The input values Hyprland is using, read and written through
// omarchy-hyprland-input, for the Keyboard and Trackpad panes.
Item {
  id: input

  property var values: ({})
  readonly property bool loaded: reader.loaded

  visible: false

  function set(setting, value) {
    queue.run(["omarchy-hyprland-input", "set", setting, String(value)])
  }

  // Hands the settings back to the user's configuration and the defaults.
  function reset(settings) {
    queue.run(["omarchy-hyprland-input", "reset"].concat(settings))
  }

  CommandRead {
    id: reader
    command: ["omarchy-hyprland-input", "get"]
    onRead: function(text) { input.values = Model.parseJson(text, {}) }
  }

  CommandQueue {
    id: queue
    onFinished: reader.refresh()
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) { if (event.name === "configreloaded") reader.refresh() }
  }
}
