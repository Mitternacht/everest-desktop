import QtQuick
import qs.Commons
import qs.Commons as Commons

// The body of a text field, or of a trigger that looks like one, on liquid
// glass: a shallow well that lights a little under the pointer. Focus comes out
// of the rim as the keyboard's ring; the text never moves.
Item {
  id: root

  property bool hot: false
  property bool focused: false
  property bool pressed: false
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property real corner: Math.min(Style.space(10), height / 2)
  readonly property bool available: Style.glassControls && pad.available

  anchors.fill: parent
  visible: available

  GlassPad {
    id: pad
    swells: false
    hovered: root.hot
    pressed: root.pressed
    corner: root.corner
    // Under light ink every bit of it takes from the text over a white page.
    fill: Util.alpha(root.foreground, (root.hot && !root.focused ? 0.11 : 0.07) - (pad.lightInk ? 0.035 : 0))
    // The ring takes the rim's place.
    rim: 0.8 * (1 - Math.max(0, Math.min(1, ring.value)))

    Behavior on fill { ColorAnimation { duration: Style.duration(120); easing.type: Easing.InOutQuad } }
  }

  GlassFocus {
    id: ring
    shown: root.focused
    accent: root.accent
    corner: root.corner
  }
}
