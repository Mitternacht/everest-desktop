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
      GradientStop { position: 0; color: Util.alpha(root.highlight, 0.07) }
      GradientStop { position: 0.28; color: "transparent" }
      GradientStop { position: 1; color: Util.alpha(root.highlight, 0.025) }
    }
    border.width: 1
    border.color: Util.alpha(root.highlight, 0.16)
  }

  Rectangle {
    anchors.fill: parent
    anchors.margins: 1
    radius: Math.max(0, root.radius - 1)
    color: "transparent"
    border.width: 1
    border.color: Util.alpha(root.highlight, 0.05)
  }

  Rectangle {
    x: root.radius * 0.6
    y: 0
    width: Math.max(0, parent.width - root.radius * 1.2)
    height: 1
    gradient: Gradient {
      orientation: Gradient.Horizontal
      GradientStop { position: 0; color: "transparent" }
      GradientStop { position: 0.3; color: Util.alpha(root.highlight, 0.55) }
      GradientStop { position: 0.74; color: Util.alpha(root.alpenglow, 0.28) }
      GradientStop { position: 1; color: "transparent" }
    }
  }
}
