import QtQuick
import QtQuick.Window
import Quickshell
import qs.Commons
import qs.Commons as Commons
import "LiquidGlass.js" as Liquid

// The body of a button on liquid glass, laid under its label: Liquid Glass UI's
// button, on its own shader and springs (shaders/liquid-glass.glsl,
// LiquidGlass.js). Under the pointer the glass swells by a few pixels, its
// width and its height each on a spring of its own, which is the wobble;
// pressed, it swells a little more, light spreads in it from where the press
// landed, and dragged it gives like gel and swings back. The button keeps its
// size in its layout: only this drawing reaches past it. A label rides along
// with a pull (`slip`), so the glass never slides out from under it.
Item {
  id: root

  // The pointer is over the button, and holds it down at pressX, pressY. A
  // button with a MouseArea gives that alone.
  property MouseArea mouse: null
  property bool hovered: !!mouse && mouse.containsMouse
  property bool pressed: !!mouse && mouse.pressed
  property real pressX: mouse ? mouse.mouseX : width / 2
  property real pressY: mouse ? mouse.mouseY : height / 2
  property real corner: height / 2
  // What it is filled with: a faint tint of the foreground, or a color that
  // carries meaning. Text stands on it, so on a panel it keeps to
  // Style.glassFillLimit or is as good as solid.
  property color fill: "transparent"
  // How bright the light on its rim is: 0 for a button that is only a glyph
  // until the pointer reaches it.
  property real rim: 1
  // Whether it swells at all. A row or a full-width button only lights up.
  property bool swells: true

  readonly property bool glass: Style.glassControls && available
  readonly property bool available: GraphicsInfo.shaderType === GraphicsInfo.RhiShader && !failed
  property bool failed: false
  readonly property bool lightInk: Util.luminance(Commons.Color.foreground) > 0.5
  readonly property real pixel: Style.hairline(Window.window ? Window.window.devicePixelRatio : 1)
  // Pixels, not a share: an icon and a wide button are the same glass.
  readonly property real swell: swells ? Math.min(2.5, height * 0.08) : 0
  readonly property real longer: Math.max(width, height)
  readonly property bool small: width <= 2 * height
  readonly property real room: 14
  // How far it stands out past the button now. Where the compositor draws the
  // rim (a Control Center module), its shape swells along by these.
  readonly property real reachX: swell * (wide.value + 0.6 * push.value)
  readonly property real reachY: swell * (0.8 * tall.value + 0.6 * push.value)
  // A faint fill gives way to the light of a press, so the two together lay no
  // more over the glass than Style.glassFillLimit allows under a light label.
  // On dark ink light only helps; on a solid tint the label is white.
  readonly property bool faint: fill.a < 0.5
  readonly property color shownFill: faint && lightInk ? Util.alpha(fill, fill.a * (1 - 0.55 * light.value)) : fill
  // How white LIGHT makes it, and how much of the library's GLOW it takes: the
  // whole of it where the light helps the label, a tenth under light ink.
  readonly property real white: faint && !lightInk ? Liquid.LIGHT.strength : 0.09
  readonly property real flash: Liquid.GLOW.amount * (faint && !lightInk ? 1 : 0.1)

  // Where the press landed, kept for as long as its light lasts: it follows
  // nothing.
  property real litX: width / 2
  property real litY: height / 2
  // Held, the glass goes a little way after the pointer, through a rubber band.
  readonly property bool pulls: swells && pressed
  readonly property real dragX: pulls ? Liquid.pulled(pressX - litX, longer) : 0
  readonly property real dragY: pulls ? Liquid.pulled(pressY - litY, longer) : 0
  readonly property real most: longer <= Liquid.PULL.smallUntil ? Liquid.PULL.smallStretchMax : Liquid.PULL.stretchMax
  function drawn(pull, size, speed) {
    return Math.min(most, Liquid.PULL.stretch * Math.abs(pull) / Math.max(1, size) + Liquid.PULL.stretchPerSpeed * Math.abs(speed))
  }
  readonly property point slip: Qt.point(slipX.value, slipY.value)
  readonly property real alongX: drawn(slipX.value, width, slipX.speed)
  readonly property real alongY: drawn(slipY.value, height, slipY.speed)

  anchors.fill: parent
  enabled: false

  GlassSpring {
    id: wide
    springs: root.glass
    target: root.hovered || root.pressed ? 1 : 0
    like: Liquid.SPRINGS.hoverX
    precision: 0.02
  }
  GlassSpring {
    id: tall
    springs: root.glass
    target: wide.target
    like: Liquid.SPRINGS.hoverY
    precision: 0.02
  }
  GlassSpring {
    id: push
    springs: root.glass
    target: root.pressed || flashing.running ? 1 : 0
    precision: 0.02
  }
  GlassSpring {
    id: light
    springs: root.glass
    target: push.target
    like: target > 0 ? Liquid.LIGHT.rise : Liquid.LIGHT.fade
    precision: 0.01
  }
  GlassSpring {
    id: glow
    springs: root.glass
    target: push.target
    like: target > 0 ? (root.small ? Liquid.GLOW.small.rise : Liquid.GLOW.rise) : Liquid.GLOW.fade
    precision: 0.01
  }
  // The light spreads as it fades.
  GlassSpring {
    id: spread
    springs: root.glass
    like: Liquid.GLOW.spreading
    precision: 0.01
  }
  GlassSpring {
    id: slipX
    springs: root.glass
    target: root.dragX
    rate: root.pulls ? 2 * Math.PI / (Liquid.PULL.follow + Liquid.PULL.followPerPx * root.longer) : Liquid.SPRINGS.release.omega
    firmness: root.pulls ? 1 : Liquid.SPRINGS.release.zeta
    precision: 0.05
  }
  GlassSpring {
    id: slipY
    springs: root.glass
    target: root.dragY
    rate: slipX.rate
    firmness: slipX.firmness
    precision: 0.05
  }
  // The light stays for at least this long, so a quick click is seen too.
  Timer {
    id: flashing
    interval: Liquid.GLOW.hold * 1000
  }
  onPressedChanged: {
    if (!pressed) return
    litX = pressX
    litY = pressY
    flashing.restart()
    spread.jump(0)
    spread.target = 0
  }
  Connections {
    target: push
    function onTargetChanged() { if (push.target === 0) spread.target = 1 }
  }

  Loader {
    active: root.glass && root.width > 0 && root.height > 0 && (root.fill.a > 0 || root.rim > 0 || light.value > 0 || glow.value > 0)
    anchors.fill: parent
    anchors.margins: -root.room

    sourceComponent: ShaderEffect {
      // One of the library's units, in logical pixels. Its buttons are at most
      // about 44 tall; a pane or a group of rows is not a larger button but
      // the same glass, with the same thin rim.
      readonly property real unit: Math.min(root.height, root.width, 40) / Liquid.DESIGN_HEIGHT
      readonly property real halfWidth: (root.width / 2 + root.reachX) * (1 + root.alongX) / Math.sqrt(1 + root.alongY)
      readonly property real halfHeight: (root.height / 2 + root.reachY) * (1 + root.alongY) / Math.sqrt(1 + root.alongX)
      readonly property real grown: halfHeight / (root.height / 2)
      readonly property real round: Math.min(root.corner * grown, halfWidth, halfHeight) / unit
      readonly property real reach: root.height * ((root.small ? Liquid.GLOW.small.reach : Liquid.GLOW.reach)
        + (root.small ? Liquid.GLOW.small.spread : Liquid.GLOW.spread) * spread.value)

      readonly property real uDevicePx: root.pixel / unit
      readonly property size uSize: Qt.size(width / unit, height / unit)
      readonly property point uCenter: Qt.point((width / 2 + slipX.value) / unit, (height / 2 + slipY.value) / unit)
      readonly property size uHalf: Qt.size(halfWidth / unit, halfHeight / unit)
      readonly property real uRadius: round
      readonly property point uLightDir: Qt.point(0, -1)
      readonly property real uLightMix: 0
      // Square corners keep the shading bands inside the corner, or they would
      // meet in seams along its diagonal.
      readonly property real uBevel: Math.min(Liquid.lerp(Liquid.DESIGN_HEIGHT * Liquid.LENS.restBevel, Liquid.LENS.bevelWidth, push.value), Math.max(round * 1.2, 8))
      readonly property real uRim: Liquid.LENS.rim * root.rim
      // The library's shades are made for a dark page. On a light one they show
      // as grey bands, an embossed button: glass there is all but clear.
      readonly property real uInner: Liquid.LENS.inner * root.rim * (root.lightInk ? 1 : 0.16)
      readonly property real uTopRefl: Liquid.LENS.topReflection * root.rim * (!root.faint ? 0.5 : root.lightInk ? 1 : 0.15)
      readonly property real uCaustic: Liquid.LENS.caustic * root.rim * (1 + light.value)
      readonly property real uShadow: 0
      readonly property real uShadowSoft: Liquid.LENS.shadowSoftness
      readonly property real uShadowOffset: Liquid.LENS.shadowOffset
      readonly property real uHairline: root.rim * (root.lightInk ? 0.14 : 0.1)
      readonly property real uPrism: root.lightInk ? 0.7 : 0.9
      readonly property vector4d uGlow: Qt.vector4d((root.litX - root.width / 2) / unit, (root.litY - root.height / 2) / unit, reach / unit, glow.value * root.flash)
      readonly property vector4d uLight: Qt.vector4d(uGlow.x, uGlow.y,
        Liquid.clamp(Liquid.LIGHT.size * root.longer, Liquid.LIGHT.sizeMin, Liquid.LIGHT.sizeMax) / unit, light.value * root.white)
      readonly property color uSurface: Util.alpha(Commons.Color.popups.background, 1)
      readonly property color uPrismFrom: Style.prismFrom
      readonly property color uPrismVia: Style.prismVia
      readonly property color uPrismTo: Style.prismTo
      readonly property color uColor: root.shownFill
      readonly property real uEdgeClear: root.faint ? 0.2 : 0

      fragmentShader: "file://" + Quickshell.env("OMARCHY_PATH") + "/shell/Ui/shaders/glass-pad.frag.qsb"
      onStatusChanged: if (status === ShaderEffect.Error) root.failed = true
    }
  }
}
