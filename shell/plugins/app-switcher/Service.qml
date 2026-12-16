import QtQuick

// First-party services are discovered at startup. Keep the experimental
// switcher entirely dormant unless its entry is explicitly present in plugins.
Item {
  id: root
  property var shell: null
  property var manifest: null
  property string omarchyPath: ""

  readonly property bool optedIn: {
    var plugins = shell && shell.shellConfig ? shell.shellConfig.plugins : []
    for (var i = 0; i < (plugins || []).length; i++) {
      if (plugins[i] && plugins[i].id === "everest.app-switcher") return true
    }
    return false
  }

  function next() { if (instance.item) instance.item.next() }
  function previous() { if (instance.item) instance.item.previous() }
  function commit() { if (instance.item) instance.item.commit() }
  function cancel() { if (instance.item) instance.item.cancel() }
  function open(payloadJson) { if (instance.item) instance.item.open(payloadJson) }
  function close() { cancel() }

  Loader {
    id: instance
    active: root.optedIn
    sourceComponent: Component {
      Switcher { shell: root.shell }
    }
  }
}
