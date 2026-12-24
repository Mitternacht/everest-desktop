import QtQuick
import qs.Commons
import "LiquidGlass.js" as Liquid

// The background of a list that drops out of a field or a button: Liquid Glass
// UI's gooey popup. The pane swells out of its trigger as one body of glass,
// holds on by a neck that thins into a thread and snaps, and lands a little
// past its place. Closing, it pours back into the trigger. The list on it waits
// for the glass: bind its opacity to `reveal`. For a Qt Quick Controls Popup's
// `background`; the popup's `exit` lasts `leaving` milliseconds.
Item {
  id: root

  // The Popup, and what it hangs from.
  required property var popup
  required property Item trigger
  property real triggerCorner: Math.min(Style.space(10), trigger.height / 2)
  property real corner: Style.space(12)
  property alias base: plate.base

  readonly property bool available: plate.available
  readonly property bool moving: available && !Style.reduceMotion
  readonly property real reveal: !moving ? 1 : Math.max(0, Math.min(1, (pour.value - 0.9) / 0.06))
  readonly property int leaving: moving ? 170 : available ? 110 : 0

  GlassSpring {
    id: pour
    springs: root.moving
    rate: target > 0 ? like.omega : 34
    firmness: target > 0 ? like.zeta : 1
  }
  GlassSpring {
    id: hold
    springs: root.moving
    target: pour.value > 0 && pour.value < Liquid.GOOEY.detachAt ? 1 : 0
    like: target > 0 ? Liquid.SPRINGS.attach : Liquid.SPRINGS.snap
    precision: 0.004
  }
  Connections {
    target: root.popup
    function onAboutToShow() {
      pour.jump(0)
      hold.jump(1)
      pour.target = 1
    }
    function onAboutToHide() { pour.target = 0 }
    function onClosed() {
      pour.target = 0
      pour.jump(0)
    }
  }

  GlassPlate {
    id: plate
    // Where the trigger is from here. The popup says where it stands; the scene
    // does not know yet while it opens.
    readonly property rect hung: {
      if (still || !root.popup.parent) return Qt.rect(0, 0, 0, 0)
      var at = root.popup.parent.mapFromItem(root.trigger, 0, 0)
      return Qt.rect(at.x - root.popup.x, at.y - root.popup.y, root.trigger.width, root.trigger.height)
    }
    readonly property bool still: !root.moving || (pour.value === 1 && pour.target === 1 && hold.value === 0)
    readonly property var now: still ? null : Liquid.gooey(pour.value, hold.value, hung, Qt.rect(0, 0, root.width, root.height), root.corner)

    anchors.fill: parent
    visible: available
    from: root.trigger
    corner: now ? now.radius : root.corner
    pane: now ? Qt.rect(now.x, now.y, now.width, now.height) : Qt.rect(0, 0, width, height)
    origin: hung
    originCorner: root.triggerCorner
    bridge: now ? now.softness : 0
    neck: now ? now.neck : 1
    // It comes out from under the trigger, which keeps its own face.
    pouring: !still
  }
}
