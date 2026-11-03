import QtQuick
import qs.Commons
import qs.Commons as Commons

// Static edge lighting over native material: no texture capture, extra render
// target, animation clock or shader pass. The compositor owns the refraction.
// The snowline is the top edge catching light like a ridge at dusk: cool white
// at its brightest, warming toward alpenglow before it fades.
Item {
  id: root
  property real radius: 20
  property color highlight: Commons.Color.pick("glass.highlight", Commons.Color.foreground)
  property color alpenglow: Commons.Color.pick("glass.alpenglow", Commons.Color.accent)

  Rectangle {
    anchors.fill: parent
    radius: root.radius
    gradient: Gradient {
      GradientStop { position: 0; color: Util.alpha(root.highlight, 0.055) }
      GradientStop { position: 0.32; color: "transparent" }
      GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.05) }
    }
    border.width: 1
    border.color: Util.alpha(root.highlight, 0.085)
  }

  Rectangle {
    anchors.fill: parent
    anchors.margins: 1
    radius: Math.max(0, root.radius - 1)
    color: "transparent"
    border.width: 1
    border.color: Util.alpha(root.highlight, 0.025)
  }

  Rectangle {
    x: root.radius * 0.6
    y: 0
    width: Math.max(0, parent.width - root.radius * 1.2)
    height: 1
    gradient: Gradient {
      orientation: Gradient.Horizontal
      GradientStop { position: 0; color: "transparent" }
      GradientStop { position: 0.34; color: Util.alpha(root.highlight, 0.34) }
      GradientStop { position: 0.72; color: Util.alpha(root.alpenglow, 0.20) }
      GradientStop { position: 1; color: "transparent" }
    }
  }
}
