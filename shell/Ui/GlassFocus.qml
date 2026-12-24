import QtQuick
import qs.Commons
import qs.Commons as Commons

// Where the keyboard is, on a glass control: a ring of the accent that comes
// out of the control's edge. The glass alone cannot say it: a fill or a rim a
// shade brighter is what the pointer does, and over a white page neither is
// seen. The pointer's own hover shows no ring, so whoever has both passes
// `shown` for the keyboard alone.
Item {
  id: root

  property bool shown: false
  property color accent: Commons.Color.accent
  property real corner: height / 2
  // How far its outer edge stands off the control. 2 lies against it; 3 leaves
  // a gap, for a control filled with the accent itself. A control that is a
  // piece of the compositor's glass takes 0: past its edge is the bare desktop.
  property real gap: 2
  readonly property real value: ring.value

  anchors.fill: parent

  GlassSpring {
    id: ring
    springs: Style.glassControls
    target: root.shown ? 1 : 0
    rate: target > 0 ? 24 : 30
    firmness: target > 0 ? 0.5 : 1
    precision: 0.01
  }

  Rectangle {
    readonly property real reach: root.gap * ring.value
    visible: ring.value > 0.01
    anchors.fill: parent
    anchors.margins: -reach
    radius: root.corner + reach
    color: "transparent"
    border.width: 2
    border.color: Util.alpha(Style.focusInk(root.accent), Math.max(0, Math.min(1, ring.value)))
  }
}
