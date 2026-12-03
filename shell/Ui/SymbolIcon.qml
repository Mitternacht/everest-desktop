import QtQuick
import QtQuick.Effects
import QtQuick.Window
import qs.Commons

// One of the shell's thin status symbols (Lucide, see assets/status/LICENSE),
// drawn in any colour. Decoded at the window's own pixel ratio, so its strokes
// stay sharp at a fractional scale.
Item {
  id: root

  property string name: ""
  property color color: "white"
  readonly property real ratio: Window.window ? Window.window.devicePixelRatio : 1

  implicitWidth: Style.bar.iconCanvas
  implicitHeight: implicitWidth

  Image {
    anchors.fill: parent
    visible: root.name !== ""
    source: root.name !== "" ? Qt.resolvedUrl("assets/status/" + root.name + ".svg") : ""
    sourceSize: Qt.size(Math.round(root.width * root.ratio), Math.round(root.height * root.ratio))
    opacity: root.color.a
    layer.enabled: visible
    layer.effect: MultiEffect {
      colorization: 1
      colorizationColor: Qt.rgba(root.color.r, root.color.g, root.color.b, 1)
    }
  }
}
