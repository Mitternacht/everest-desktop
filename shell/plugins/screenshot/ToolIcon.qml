import QtQuick
import QtQuick.Effects
import QtQuick.Window
import qs.Commons

// One of the picker's own symbols, in any colour and sharp at any scale.
Item {
  id: root

  property string name: ""
  property color color: "white"
  readonly property real ratio: Window.window ? Window.window.devicePixelRatio : 1

  implicitWidth: Style.space(22)
  implicitHeight: implicitWidth

  Image {
    anchors.fill: parent
    source: root.name !== "" ? Qt.resolvedUrl("icons/" + root.name + ".svg") : ""
    sourceSize: Qt.size(Math.round(root.width * root.ratio), Math.round(root.height * root.ratio))
    opacity: root.color.a
    layer.enabled: true
    layer.effect: MultiEffect {
      colorization: 1
      colorizationColor: Qt.rgba(root.color.r, root.color.g, root.color.b, 1)
    }
  }
}
