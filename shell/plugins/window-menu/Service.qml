import QtQuick

// First-party services are discovered at startup. Keep the window menu
// dormant unless its entry is explicitly present in plugins.
Item {
  id: root
  property var shell: null
  property var manifest: null
  property string omarchyPath: ""

  readonly property bool optedIn: {
    var plugins = shell && shell.shellConfig ? shell.shellConfig.plugins : []
    for (var i = 0; i < (plugins || []).length; i++) {
      if (plugins[i] && plugins[i].id === "everest.window-menu") return true
    }
    return false
  }

  function open(payloadJson) { if (instance.item) instance.item.open(payloadJson) }
  function close() { if (instance.item) instance.item.close() }

  Loader {
    id: instance
    active: root.optedIn
    sourceComponent: Component {
      WindowMenu { shell: root.shell }
    }
  }
}
