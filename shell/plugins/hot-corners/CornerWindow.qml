import QtQuick
import Quickshell
import Quickshell.Wayland

// An invisible patch in one corner of a screen, above the bar and the Dock.
// The pointer has to rest in it for the dwell delay, so passing through on the
// way somewhere else triggers nothing.
PanelWindow {
  id: window

  property string corner: "top-left"
  property int delay: 250

  signal triggered()

  color: "transparent"
  implicitWidth: 2
  implicitHeight: 2
  WlrLayershell.namespace: "everest-hot-corner"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  // At the screen's own corner, not inside the space the bar reserves.
  exclusionMode: ExclusionMode.Ignore

  anchors {
    top: window.corner.indexOf("top") === 0
    bottom: window.corner.indexOf("bottom") === 0
    left: window.corner.indexOf("left") > 0
    right: window.corner.indexOf("right") > 0
  }

  onVisibleChanged: if (!visible) dwell.stop()

  Timer {
    id: dwell
    interval: window.delay
    onTriggered: {
      cooldown.restart()
      window.triggered()
    }
  }

  // An action can take the pointer away and hand it straight back, as Mission
  // Control does while it opens. That is not a second visit.
  Timer {
    id: cooldown
    interval: 600
  }

  Item {
    anchors.fill: parent

    HoverHandler {
      onHoveredChanged: {
        if (hovered && !cooldown.running) dwell.restart()
        else dwell.stop()
      }
    }
  }
}
