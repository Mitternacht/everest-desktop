import QtQuick

import Quickshell

// First-party services are discovered at startup. Keep the guide dormant
// unless the macOS profile's window management is loaded (it sets
// EVEREST_WINDOW_MANAGEMENT) or its entry is present in plugins.
Item {
  id: root
  property var shell: null
  property var manifest: null
  property string omarchyPath: ""

  readonly property bool optedIn: {
    if (Quickshell.env("EVEREST_WINDOW_MANAGEMENT") === "1") return true
    var plugins = shell && shell.shellConfig ? shell.shellConfig.plugins : []
    for (var i = 0; i < (plugins || []).length; i++) {
      if (plugins[i] && plugins[i].id === "everest.window-control") return true
    }
    return false
  }

  Loader {
    active: root.optedIn
    sourceComponent: Component {
      WindowControl { shell: root.shell }
    }
  }
}
