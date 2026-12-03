import QtQuick
import qs.Ui

// The kit's switch as a Tab stop, flipped with Space or Return.
ToggleSwitch {
  id: control

  function activate() {
    if (interactive && !busy) toggled()
  }

  activeFocusOnTab: interactive
  hasCursor: activeFocus
  Keys.onSpacePressed: activate()
  Keys.onReturnPressed: activate()
  Keys.onEnterPressed: activate()
}
