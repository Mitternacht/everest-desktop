import QtQuick
import QtQuick.Shapes
import QtQuick.Window
import qs.Commons
import qs.Commons as Commons
import "../Commons/BorderGeometry.js" as Geometry

// Light on the edge of a glass card, from the upper left: one physical pixel,
// brightest along the lit corner and the top edge, fading out down the sides,
// with nothing along the bottom. No all-round outline: the compositor draws
// the rest of the rim. Static: no texture capture, shader pass or clock.
Item {
  id: root
  property real radius: 20
  property color highlight: Commons.Color.pick("glass.highlight", Commons.Color.foreground)
  property real strength: 1
  readonly property real pixel: Style.hairline(Window.window ? Window.window.devicePixelRatio : 1)
  // How far down the sides the light reaches.
  readonly property real reach: Math.min(height * 0.85, Math.max(radius * 2.4, 56))

  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer
    visible: root.width > 0 && root.height > 0

    ShapePath {
      fillRule: ShapePath.WindingFill
      strokeWidth: -1
      fillGradient: LinearGradient {
        // Mostly downward, leaning right, so the upper left corner leads.
        x1: 0
        y1: 0
        x2: root.reach * 0.22
        y2: root.reach
        GradientStop { position: 0; color: Util.alpha(root.highlight, 0.46 * root.strength) }
        GradientStop { position: 0.14; color: Util.alpha(root.highlight, 0.22 * root.strength) }
        GradientStop { position: 0.5; color: Util.alpha(root.highlight, 0.07 * root.strength) }
        GradientStop { position: 1; color: Util.alpha(root.highlight, 0) }
      }
      PathSvg {
        path: Geometry.ringPath(root.width, root.height, root.radius,
          { top: root.pixel, right: root.pixel, bottom: root.pixel, left: root.pixel })
      }
    }
  }
}
