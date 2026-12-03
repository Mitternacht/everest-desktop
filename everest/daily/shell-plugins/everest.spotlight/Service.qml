import QtQuick

// A personal plugin is live exactly while its id is listed in
// ~/.config/omarchy/shell.json.
Item {
  id: root
  property var shell: null
  property var manifest: null

  function open(payloadJson) { spotlight.open() }
  function close() { spotlight.close() }
  function toggle() { spotlight.toggle() }

  Spotlight { id: spotlight; shell: root.shell }
}
