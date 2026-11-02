import QtQuick
import qs.Commons
import qs.Commons as Commons

// Static edge lighting over native material: no texture capture, extra render
// target, animation clock or shader pass. The compositor owns the refraction.
Item {
  id: root
  property real radius: 20
  property color highlight: Commons.Color.pick("glass.highlight", Commons.Color.foreground)

  Rectangle {
    anchors.fill: parent
    radius: root.radius
    gradient: Gradient {
      GradientStop { position: 0; color: Util.alpha(root.highlight, 0.035) }
      GradientStop { position: 0.3; color: "transparent" }
      GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.025) }
    }
    border.width: 1
    border.color: Util.alpha(root.highlight, 0.09)
  }

  Rectangle {
    anchors.fill: parent
    anchors.margins: 1
    radius: Math.max(0, root.radius - 1)
    color: "transparent"
    border.width: 1
    border.color: Util.alpha(root.highlight, 0.02)
  }

  Rectangle {
    x: root.radius
    y: 1
    width: Math.max(0, parent.width - root.radius * 2)
    height: 1
    gradient: Gradient {
      orientation: Gradient.Horizontal
      GradientStop { position: 0; color: "transparent" }
      GradientStop { position: 0.3; color: Util.alpha(root.highlight, 0.22) }
      GradientStop { position: 1; color: "transparent" }
    }
  }
}
