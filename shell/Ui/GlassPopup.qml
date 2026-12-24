import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// A card of glass on a layer of its own, anywhere on the screen, that pours
// out of the thing it belongs to: a bar icon's card, a tooltip. Everything is
// given in the screen's logical pixels. With liquid glass a bead on `origin`
// grows into the card on the house wobble and its content fades in once the
// glass is under it; without, the card grows a touch and fades, on its own fill.
PanelWindow {
  id: popup

  property var shell: null
  property bool shown: false
  property string surface: "everest-popup"
  property rect origin: Qt.rect(0, 0, 0, 0)
  property real cardX: 0
  property real cardY: 0
  property real cardWidth: 0
  property real cardHeight: 0
  property real corner: Style.space(14)
  property color base: Commons.Color.popups.background
  property var borderSpec: Border.none()
  property real padding: 0
  // The side of the card that faces its origin, for the plain way in.
  property int from: Item.Top
  // Off for something as small and quick as a tooltip, which materializes
  // where it stands.
  property bool pours: true
  // A window already up on the same screen. Every show maps a fresh surface at
  // a whole-number scale before the screen's fractional one arrives, and the
  // card waits, unseen, until the two agree.
  property var beside: null
  readonly property bool scaleReady: visible && (!beside || Math.round(devicePixelRatio * 120) === Math.round(beside.devicePixelRatio * 120))
  property bool contentRevealed: false
  // Only hiding resets it: the ratio dips for a moment after the first frame.
  onVisibleChanged: if (!visible) contentRevealed = false
  onScaleReadyChanged: if (scaleReady) Qt.callLater(function() {
    if (popup.scaleReady) popup.contentRevealed = true
  })
  readonly property bool containsMouse: cardHover.hovered
  // Whether any of it is still to be seen.
  readonly property bool lingering: shown || pouring || (!liquid && plain > 0)

  default property alias content: holder.data

  readonly property bool liquid: glass.liquidAvailable
  readonly property bool material: glass.geometryEnabled && Style.glassDrawn
  readonly property bool pouring: liquid && pour.value > 0.03
  readonly property bool covers: !liquid || (shown && pour.value >= 0.9)
  property real reveal: covers ? 1 : 0
  Behavior on reveal {
    id: revealing
    enabled: popup.liquid
    NumberAnimation { duration: Style.duration(revealing.targetValue > 0 ? 120 : 0); easing.type: Easing.OutCubic }
  }
  property real plain: shown && contentRevealed ? 1 : 0
  Behavior on plain {
    id: showing
    enabled: !popup.liquid
    NumberAnimation {
      duration: Style.duration(showing.targetValue > 0 ? 180 : 120)
      easing.type: Easing.Bezier
      easing.bezierCurve: Style.easeOut
    }
  }

  // Room for the shadow and for the glass running past the card as it lands.
  readonly property int room: liquid ? glass.shadowReach + 16 : 2
  readonly property int layerLeft: Math.max(0, Math.floor(cardX - room))
  readonly property int layerTop: Math.max(0, Math.floor(cardY - room))
  readonly property real screenWidth: screen ? screen.width : 0
  readonly property real screenHeight: screen ? screen.height : 0

  visible: lingering
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: surface
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  // A card on its way out takes no clicks meant for what is under it.
  mask: Region { item: popup.shown ? card : null }

  anchors { top: true; left: true }
  // qmllint disable unresolved-type
  margins { left: popup.layerLeft; top: popup.layerTop }
  // qmllint enable unresolved-type
  implicitWidth: Math.max(1, Math.ceil(Math.min(screenWidth - layerLeft, cardX - layerLeft + cardWidth + room)))
  implicitHeight: Math.max(1, Math.ceil(Math.min(screenHeight - layerTop, cardY - layerTop + cardHeight + room)))

  LiquidSpring {
    id: pour
    target: popup.shown && popup.contentRevealed ? 1 : 0
    enabled: popup.liquid
    pullBack: 10
    dampingBack: 0.62
  }

  LayerMaterial {
    id: glass
    layerWindow: popup
    regionItem: card
    shell: popup.shell
    radius: card.radius
    active: popup.shown || popup.pouring
    strength: Math.max(0, Math.min(1, pour.value * 5))
    originRect: popup.pours
      ? Qt.rect(popup.origin.x - popup.layerLeft, popup.origin.y - popup.layerTop, popup.origin.width, popup.origin.height)
      // Nearly its own size, so it swells into place.
      : Qt.rect(card.x + card.width * 0.08, card.y + card.height * 0.08, card.width * 0.84, card.height * 0.84)
    originRadius: popup.pours ? Math.min(popup.origin.width, popup.origin.height) / 2 : card.radius
    grow: pour.value
    roundness: 1
    keepCover: true
    growBounds: Qt.rect(0, 0, popup.width, popup.height)
  }

  CardShadow {
    anchors.fill: card
    visible: popup.material && !popup.liquid
    casts: false
    radius: card.radius
    opacity: card.opacity
    scale: card.scale
    transformOrigin: card.transformOrigin
  }

  BorderSurface {
    id: card
    x: popup.cardX - popup.layerLeft
    y: popup.cardY - popup.layerTop
    width: popup.cardWidth
    height: popup.cardHeight
    radius: popup.corner
    // Liquid glass brings its own tone, rim and shadow; it leaves the card a
    // breath of tint. Any other glass takes the panels' tint, and with none
    // the card is solid.
    color: popup.liquid ? Util.alpha(Commons.Color.foreground, 0.03)
      : popup.material ? Util.alpha(Commons.Color.pick("glass.tint", Commons.Color.background), Commons.Color.pickAlpha("glass.panel-alpha", 0.86))
      : Style.plainFill(popup.base)
    borderSpec: popup.liquid || popup.material ? Border.none() : popup.borderSpec
    padding: popup.padding
    transformOrigin: popup.from
    opacity: popup.liquid ? popup.reveal : popup.plain
    scale: popup.liquid ? 1 : 0.97 + 0.03 * popup.plain

    Loader { anchors.fill: parent; active: popup.material && !popup.liquid; sourceComponent: GlassRim { radius: card.radius } }

    Item {
      id: holder
      anchors.fill: parent
      anchors.topMargin: card.contentTopInset
      anchors.rightMargin: card.contentRightInset
      anchors.bottomMargin: card.contentBottomInset
      anchors.leftMargin: card.contentLeftInset
      // Right-to-left languages read the card mirrored; the card itself stays
      // where it was put.
      LayoutMirroring.enabled: Commons.I18n.rightToLeft
      LayoutMirroring.childrenInherit: true
    }

    HoverHandler { id: cardHover }
  }
}
