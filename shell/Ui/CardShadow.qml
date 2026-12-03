import QtQuick
import QtQuick.Effects
import QtQuick.Window
import qs.Commons

// Depth around a floating card: a dark hairline just outside the edge and, for
// a card that casts them, a wide soft shadow and a tight contact shadow. Both
// shadows are cut out under the card, which is glass, so they never darken what
// shows through it. Fill the card with this (as a child behind it, or as a
// sibling that follows it); it paints outside its own bounds, so the surface
// needs room around the card. Static: it renders again only on a size change.
//
// The compositor blurs every pixel of a layer above that layer rule's alpha
// cutoff, shadows included. A card with hardly any fill needs a cutoff near
// zero, so it cannot cast a shadow in its own layer (it would turn into a
// frosted halo): those set `casts` to false until the compositor draws card
// shadows itself.
Item {
  id: root

  property real radius: 20
  property bool casts: true
  // Scales the shadows, to keep them below the layer rule's blur cutoff.
  property real strength: 0.55
  property real hairlineAlpha: 0.4
  // How far the shadows reach beyond the card: their offset plus their blur.
  readonly property int reach: 64
  readonly property real pixel: Style.hairline(Window.window ? Window.window.devicePixelRatio : 1)

  Item {
    id: shadows
    // Nothing to render for a card that only wants its hairline.
    layer.enabled: root.casts
    x: -root.reach
    y: -root.reach
    width: root.width + root.reach * 2
    height: root.height + root.reach * 2
    visible: false

    RectangularShadow {
      x: root.reach
      y: root.reach
      width: root.width
      height: root.height
      radius: root.radius
      offset: Qt.vector2d(0, 16)
      blur: 48
      color: Qt.rgba(0, 0, 0, 0.33 * root.strength)
    }

    RectangularShadow {
      x: root.reach
      y: root.reach
      width: root.width
      height: root.height
      radius: root.radius
      offset: Qt.vector2d(0, 2)
      blur: 6
      color: Qt.rgba(0, 0, 0, 0.2 * root.strength)
    }
  }

  Item {
    id: cutout
    x: shadows.x
    y: shadows.y
    width: shadows.width
    height: shadows.height
    visible: false
    layer.enabled: root.casts

    Rectangle {
      x: root.reach
      y: root.reach
      width: root.width
      height: root.height
      radius: root.radius
      color: "black"
    }
  }

  MultiEffect {
    visible: root.casts
    x: shadows.x
    y: shadows.y
    width: shadows.width
    height: shadows.height
    source: shadows
    autoPaddingEnabled: false
    maskEnabled: true
    maskSource: cutout
    maskInverted: true
    maskThresholdMin: 0.5
    maskSpreadAtMin: 1
  }

  Rectangle {
    anchors.fill: parent
    anchors.margins: -root.pixel
    radius: root.radius + root.pixel
    color: "transparent"
    border.pixelAligned: false
    border.width: root.pixel
    border.color: Qt.rgba(0, 0, 0, root.hairlineAlpha)
  }
}
