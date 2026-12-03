import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import "Model.js" as Model

// An invisible patch in one corner of a screen, above the bar and the Dock.
// The pointer has to rest in it for the dwell delay, so passing through on the
// way somewhere else triggers nothing.
//
// A corner that is spent stays quiet until the pointer is seen outside it.
// Wayland reports a pointer taken away by a lock screen, a screen saver or an
// overview the same way as one that moved off, and handed back the same way as
// one that arrived, so the cursor's position settles which it was.
PanelWindow {
  id: window

  property string corner: "top-left"
  property int delay: 250
  property bool spent: true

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

  // Re-arms if the pointer is outside the corner.
  function settle() {
    if (cursor.running) cursor.again = true
    else cursor.running = true
  }

  // Newly mapped, at the start or after a lock or a fullscreen window, it may
  // sit under a pointer that never moved there.
  onVisibleChanged: {
    dwell.stop()
    spent = true
    if (visible) settle()
  }
  Component.onCompleted: if (visible) settle()

  Process {
    id: cursor
    property bool again: false
    command: ["hyprctl", "cursorpos"]
    stdout: StdioCollector {
      onStreamFinished: {
        if (!hover.hovered && !Model.inCorner(text, window.corner, window.screen)) window.spent = false
      }
    }
    onExited: {
      if (!again) return
      again = false
      Qt.callLater(window.settle)
    }
  }

  // A screen saver or another overlay going away can leave a pointer that
  // moved off meanwhile with no word of it here.
  Connections {
    target: Hyprland
    enabled: window.visible && window.spent
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "closelayer" || name === "closewindow") window.settle()
    }
  }

  Timer {
    id: dwell
    interval: window.delay
    onTriggered: {
      window.spent = true
      window.triggered()
    }
  }

  Item {
    anchors.fill: parent

    HoverHandler {
      id: hover
      onHoveredChanged: {
        if (hovered) {
          if (!window.spent) dwell.restart()
        } else {
          // Taken away or moved off: spent until the position says which.
          dwell.stop()
          window.spent = true
          window.settle()
        }
      }
    }
  }
}
