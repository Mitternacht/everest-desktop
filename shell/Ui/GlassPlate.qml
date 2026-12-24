import QtQuick
import QtQuick.Window
import Quickshell
import qs.Commons
import qs.Commons as Commons

// A pane of frosted glass lying on what its own window has drawn: a tooltip, a
// dropdown's list, a dialog, the lock screen's field. The compositor's glass
// stands behind a whole layer and never sees the layer's own content, so what
// lies on that content draws its glass here. Goes under the content it carries,
// as large as the pane; the shadow falls outside.
//
// It is the frosted face of Liquid Glass UI (shaders/liquid-glass.glsl): its
// frost, its rim that bends what is behind like the edge of a thick pane, its
// light from above, and its tone, which draws whatever is behind towards smoke
// (milk on a light theme) just as far as the words on it need.
//
// It takes its picture live while it is on show, a ninth of the size, and
// nothing at all while it is hidden.
Item {
  id: root

  property real corner: Style.cornerRadius
  // What lies under the pane. By itself it is the window's content that `from`
  // is part of; the pane must not be inside it, or it would see itself. Null
  // where there is no such item: the pane then stands on its backing.
  property Item from: null
  property Item behind: null
  // A dimming laid over that content, beside the pane, that its picture lacks.
  property color veil: "transparent"
  property color base: Commons.Color.popups.background
  property real shadow: lightInk ? 0.3 : 0.2
  // The shadow's deviation: a tooltip's is small, a dialog's wide.
  property real shadowSize: 12
  // How soft the picture behind it is, in pixels of deviation.
  property real frost: 10
  // Where the pane is now, for one on its way: by itself all of this item.
  property rect pane: Qt.rect(0, 0, width, height)
  // The control the pane pours out of, while it does: where it lies from here,
  // its corner, how soft the bridge between the two still is and how wide its
  // neck. The picture is taken once for the whole way.
  property bool pouring: false
  property rect origin: Qt.rect(0, 0, 0, 0)
  property real originCorner: 0
  property real bridge: 0
  property real neck: 1

  readonly property bool available: Style.liquidGlass && GraphicsInfo.shaderType === GraphicsInfo.RhiShader && !failed
  property bool failed: false
  readonly property bool lightInk: Util.luminance(base) < 0.5
  readonly property real pixel: Style.hairline(Window.window ? Window.window.devicePixelRatio : 1)
  // Room for the shadow, and for the control it still hangs on.
  readonly property int shadowRoom: Math.ceil(2.4 * shadowSize) + 8
  readonly property int room: pouring ? Math.ceil(Math.max(shadowRoom, -origin.x, -origin.y, origin.right - width, origin.bottom - height) + 12) : shadowRoom

  // The window's child that `from` is in. A popup or tooltip is drawn in an
  // overlay beside it, so the pane never is.
  function contentOf(item) {
    var top = item && item.Window.window ? item.Window.window.contentItem : null
    while (item && item.parent && item.parent !== top) item = item.parent
    return item
  }
  function holds(item) {
    for (var it = root; it; it = it.parent) if (it === item) return true
    return false
  }
  readonly property Item picture: {
    if (!visible || !available) return null
    var item = behind || contentOf(from)
    return item && !holds(item) ? item : null
  }

  // What the glass itself shows of black, as the compositor's does: smoke on a
  // dark theme, two thirds of white on a light one (the library has half,
  // where a label over black would miss 4.5:1), leaning to the theme's colour.
  readonly property color tone: {
    var ink = Util.alpha(base, 1)
    var luma = 0.2126 * ink.r + 0.7152 * ink.g + 0.0722 * ink.b
    var want = lightInk ? Math.min(0.09, luma + 0.02) : 0.66
    var share = want / Math.max(luma, 0.02)
    return Qt.rgba(Math.min(1, ink.r * share), Math.min(1, ink.g * share), Math.min(1, ink.b * share), 1)
  }

  TransformWatcher {
    id: place
    a: root.picture
    b: root.picture ? root : null
  }

  Loader {
    anchors.fill: parent
    anchors.margins: -root.room
    active: root.visible && root.available && root.width > 0 && root.height > 0

    sourceComponent: ShaderEffect {
      readonly property ShaderEffectSource uBack: ShaderEffectSource {
        sourceItem: root.picture
        sourceRect: {
          // Read only to re-run when the pane moves.
          // qmllint disable confusing-expression-statement
          place.transform
          // qmllint enable confusing-expression-statement
          if (!root.picture) return Qt.rect(0, 0, 1, 1)
          return root.mapToItem(root.picture, Qt.rect(-root.room, -root.room, root.width + 2 * root.room, root.height + 2 * root.room))
        }
        textureSize: Qt.size(Math.max(8, Math.ceil(root.width + 2 * root.room) / 3), Math.max(8, Math.ceil(root.height + 2 * root.room) / 3))
        smooth: true
        mipmap: true
      }
      readonly property real shorter: Math.max(1, Math.min(root.pane.width, root.pane.height))
      readonly property point middle: Qt.point(root.pane.x + root.pane.width / 2, root.pane.y + root.pane.height / 2)

      readonly property real uDevicePx: root.pixel
      readonly property size uSize: Qt.size(width, height)
      readonly property point uCenter: Qt.point(root.room + middle.x, root.room + middle.y)
      readonly property size uHalf: Qt.size(root.pane.width / 2, root.pane.height / 2)
      readonly property real uRadius: Math.min(root.corner, shorter / 2)
      readonly property real uFrostBlur: root.frost
      // The library's faceOf: how wide the rim is and how far it looks in.
      readonly property real uBend: Math.min(20, shorter * 0.25)
      readonly property real uRefract: shorter / 2 * Math.min(1, 120 / shorter)
      readonly property vector4d uFace: root.lightInk
        ? Qt.vector4d(0.62, 0.34, 1.15, 0.13) : Qt.vector4d(0.38, 0.03, 0.6, 0)
      readonly property color uFaceTone: root.tone
      readonly property vector4d uFaceLight: root.lightInk
        ? Qt.vector4d(0.275, 0.0825, 0.75, 0) : Qt.vector4d(0.297, 0.099, 0, 0)
      readonly property color uBacking: Util.alpha(root.base, 0.97)
      readonly property color uVeil: root.veil
      readonly property vector4d uBlob: Qt.vector4d(root.origin.x + root.origin.width / 2 - middle.x,
        root.origin.y + root.origin.height / 2 - middle.y, root.origin.width / 2, root.origin.height / 2)
      readonly property vector4d uBlobShape: Qt.vector4d(root.originCorner, root.pouring ? root.bridge : 0, root.pouring ? 1 : 0, root.neck)
      readonly property real uShadow: root.shadow
      readonly property real uShadowSoft: root.shadowSize
      readonly property real uShadowOffset: 8
      readonly property real uHairline: root.lightInk ? 0.46 : 0.3
      readonly property real uPrism: root.lightInk ? 0.5 : 0.6
      readonly property vector4d uGlow: Qt.vector4d(0, 0, 1, 0)
      readonly property vector4d uLight: Qt.vector4d(0, 0, 1, 0)
      readonly property color uSurface: Util.alpha(root.base, 1)
      readonly property color uPrismFrom: Style.prismFrom
      readonly property color uPrismVia: Style.prismVia
      readonly property color uPrismTo: Style.prismTo
      // Read by the lens and the button only.
      readonly property point uLightDir: Qt.point(0, -1)
      readonly property real uLightMix: 0
      readonly property real uBevel: 1
      readonly property real uRim: 0
      readonly property real uInner: 0
      readonly property real uTopRefl: 0
      readonly property real uCaustic: 0

      fragmentShader: "file://" + Quickshell.env("OMARCHY_PATH") + "/shell/Ui/shaders/glass-plate.frag.qsb"
      onStatusChanged: if (status === ShaderEffect.Error) root.failed = true
    }
  }
}
