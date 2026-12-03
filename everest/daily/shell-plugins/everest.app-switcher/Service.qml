import QtQuick

// A personal (third-party) plugin is enabled exactly when its id is listed in
// ~/.config/omarchy/shell.json, so the switcher is always live once loaded.
Item {
  id: root
  property var shell: null
  property var manifest: null

  function next() { switcher.next() }
  function previous() { switcher.previous() }
  function commit() { switcher.commit() }
  function cancel() { switcher.cancel() }
  function open(payloadJson) { switcher.open(payloadJson) }
  function close() { switcher.cancel() }

  Switcher { id: switcher; shell: root.shell }
}
