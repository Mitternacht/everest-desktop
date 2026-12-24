import QtQuick
import QtQuick.Effects
import QtQuick.Window
import Quickshell
import qs.Commons
import qs.Commons as Commons
import "LiquidGlass.js" as Liquid

// The glass of a small control: a slider's thumb, a switch's knob, the choice
// of a segmented control. At rest it is a flat pill of `restColor`. While it is
// held or on its way it clears (`open`, 0 to 1) into a lens that lies on
// `under`, the control's own picture (its track, its labels), bends it at the
// rim and parts its colours. The compositor's glass cannot do this: it only
// sees what is behind a panel, never what the panel itself has drawn.
//
// The glass and the way it opens are Liquid Glass UI's own: its lens shader
// (shaders/liquid-glass.glsl) and its `pressedLens` (LiquidGlass.js), measured
// as there against a lens 120 units tall, which here is `lensHeight`.
//
// `awake` is raised by the control before its glass moves and dropped once
// everything has settled. Only then is there a lens at all, so an idle control
// costs what its plain rectangles cost.
Item {
  id: root

  required property Item under
  property bool awake: false
  property real open: 0
  // Where the glass lies, in `under`'s own space, and how big it is now.
  property real centerX: 0
  property real centerY: 0
  property real glassWidth: 0
  property real glassHeight: 0
  property real corner: glassHeight / 2
  // Its height at rest, and as a lens fully open: its optics are made for that.
  property real restHeight: glassHeight
  property real lensHeight: restHeight * 1.76
  // How far the lens and its shadow may reach past `under`.
  property real overhang: Math.max(10, Math.ceil(lensHeight * 1.15 - under.height / 2))
  property color restColor: "white"
  // Off where what the glass covers has to stay readable at rest: the pill then
  // belongs in `under`, below the labels, and this draws the lens alone.
  property bool solid: true
  // How much more than its size the middle of the open lens shows, and how much
  // of the library's bend there is at its rim.
  property real magnify: 0
  property real bend: 1
  // Where a press landed, from the middle of the glass: it lights up there.
  property real glowX: 0
  property real glowY: 0

  // Whether this machine can draw a lens: not on Qt's software renderer, and
  // not if the shader did not load. A control then keeps its plain look.
  readonly property bool available: GraphicsInfo.shaderType === GraphicsInfo.RhiShader && !failed
  property bool failed: false

  readonly property bool lightInk: Util.luminance(Commons.Color.foreground) > 0.5
  readonly property real cleared: Math.max(0, Math.min(1, open))
  readonly property real pixel: Style.hairline(Window.window ? Window.window.devicePixelRatio : 1)
  readonly property real rimShade: lightInk ? 0.16 : 0.13

  anchors.fill: under
  // Looked at, not touched: the control under it takes the pointer.
  enabled: false

  Item {
    visible: root.solid && !loader.active
    x: root.centerX - root.glassWidth / 2
    y: root.centerY - root.glassHeight / 2
    width: root.glassWidth
    height: root.glassHeight

    RectangularShadow {
      anchors.fill: parent
      radius: root.corner
      offset.y: 1
      blur: 5
      color: Qt.rgba(0, 0, 0, 0.22)
    }
    Rectangle {
      anchors.fill: parent
      anchors.margins: -root.pixel
      radius: root.corner + root.pixel
      color: Qt.rgba(0, 0, 0, root.rimShade)
    }
    Rectangle {
      anchors.fill: parent
      radius: root.corner
      color: root.restColor
    }
  }

  Loader {
    id: loader
    active: root.awake && root.available && root.under.width > 0 && root.under.height > 0
    anchors.fill: parent
    anchors.margins: -root.overhang

    sourceComponent: ShaderEffect {
      readonly property ShaderEffectSource uBack: ShaderEffectSource {
        sourceItem: root.under
        sourceRect: Qt.rect(-root.overhang, -root.overhang, root.under.width + 2 * root.overhang, root.under.height + 2 * root.overhang)
        hideSource: true
        smooth: true
        // The lens reads its rim softer than its middle.
        mipmap: true
      }
      // One of the library's units, in logical pixels.
      readonly property real unit: Math.max(root.lensHeight, 1) / Liquid.DESIGN_HEIGHT
      readonly property var made: Liquid.pressedLens(root.cleared, root.restHeight / Math.max(root.lensHeight, 1), root.solid ? 1 : 0)
      // A lens that belongs to the control's own pill fades in over it.
      readonly property real there: root.solid ? 1 : root.cleared

      readonly property real uDevicePx: root.pixel / unit
      readonly property size uSize: Qt.size(width / unit, height / unit)
      readonly property point uCenter: Qt.point((root.centerX + root.overhang) / unit, (root.centerY + root.overhang) / unit)
      readonly property size uHalf: Qt.size(root.glassWidth / 2 / unit, root.glassHeight / 2 / unit)
      readonly property real uRadius: Math.min(root.corner / unit, uHalf.width, uHalf.height)
      readonly property size uStretch: Qt.size(1, 1)
      readonly property point uLightDir: Qt.point(0, -1)
      readonly property real uLightMix: 0
      readonly property real uBevel: made.bevel
      readonly property real uRefract: made.refract * root.bend * there
      readonly property real uMag: root.magnify * root.cleared
      readonly property real uDisp: made.dispersion * there
      readonly property real uBlurCenter: made.blurCenter
      readonly property real uBlurEdge: made.blurEdge
      readonly property real uBlurShift: Math.log2(unit / root.pixel / Liquid.LENS.blurReference)
      readonly property real uFrost: made.frost
      readonly property color uFrostCenter: root.restColor
      readonly property color uFrostRim: Qt.darker(root.restColor, 1.08)
      readonly property real uRim: made.rim * there
      readonly property real uInner: made.inner * there * (root.lightInk ? 1 : 0.5)
      readonly property real uTopRefl: made.topReflection * there * (root.lightInk ? 1 : 0.4)
      readonly property real uCaustic: made.caustic * there * 2
      readonly property real uShadow: made.shadow * there
      readonly property real uShadowSoft: made.shadowSoftness
      readonly property real uShadowOffset: made.shadowOffset
      readonly property real uHairline: root.rimShade * there
      readonly property real uPrism: (root.lightInk ? 0.7 : 0.9) * there
      readonly property vector4d uGlow: Qt.vector4d(0, 0, 1, 0)
      readonly property vector4d uLight: Qt.vector4d(root.glowX / unit, root.glowY / unit,
        Liquid.clamp(Liquid.LIGHT.size * root.glassWidth, Liquid.LIGHT.sizeMin, Liquid.LIGHT.sizeMax) / unit,
        root.cleared * (root.lightInk ? Liquid.LIGHT.strengthDark : Liquid.LIGHT.strength))
      readonly property color uSurface: Util.alpha(Commons.Color.popups.background, 1)
      readonly property color uPrismFrom: Style.prismFrom
      readonly property color uPrismVia: Style.prismVia
      readonly property color uPrismTo: Style.prismTo

      fragmentShader: "file://" + Quickshell.env("OMARCHY_PATH") + "/shell/Ui/shaders/glass-lens.frag.qsb"
      onStatusChanged: if (status === ShaderEffect.Error) root.failed = true
    }
  }
}
