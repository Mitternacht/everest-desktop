import QtQuick
import qs.Commons
import qs.Commons as Commons
import "LiquidGlass.js" as Liquid

// Bare on/off switch: a track with a sliding knob and no label. This is the
// switch `Toggle` parks at the end of its labeled row, factored out so panel
// headers and other compact controls render the identical thing.
//
// The caller owns the value: bind `checked` to real state and flip it in
// response to `toggled()`. Services that already track a desired state
// optimistically (see the Tailscale service's `_desired`) get an instant knob
// throw for free, because `checked` is already the optimistic value.
//
// `busy` marks an operation in flight and swallows further clicks, but leaves
// hover, cursor, and tooltips alone so the control does not flicker every time
// a background refresh runs.
//
// The cursor is a ring drawn outside the track rather than a state on the
// track itself: themes give normal chrome a stronger border than hover-cursor
// (0.4 vs 0.25 by default), which is right for controls that are borderless at
// rest but would make a bordered track go *fainter* under the cursor. On the
// panel background the ring reads immediately. `cursorRing` follows
// `interactive` — a switch whose surrounding row owns the click owns the
// cursor too.
//
// On liquid glass the track is a pill and the knob a white one that clears into
// a lens as it crosses, bending the track under it; it can be dragged or
// flicked across as well as clicked. The track's color goes with the knob.
//
// `rounded` auto-detects from Style.cornerRadius so the switch follows the
// theme: pill shape when Hyprland corners are rounded, square on sharp.
Item {
  id: root

  property bool checked: false
  property bool busy: false
  // The knob is placed by x, so a mirrored (right-to-left) layout throws it
  // toward the left when on.
  readonly property bool mirrored: LayoutMirroring.enabled

  // Off when the surrounding row owns the click, as in `Toggle`.
  property bool interactive: true

  // Panel-cursor flag. Same role as Button.hasCursor: panels with their own
  // keyboard cursor bind this to drive the highlight separately from hover.
  property bool hasCursor: false

  property bool cursorRing: interactive
  property int cursorPad: Style.space(6)
  property bool rounded: Style.cornerRadius > 0
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent

  signal toggled()
  signal hovered(bool isHovered)

  readonly property alias containsMouse: mouse.containsMouse
  readonly property bool hot: hasCursor || mouse.containsMouse

  // `trackHeight` is settable so a compact placement — a switch riding a panel
  // section header, say — can ask for a genuinely smaller control instead of
  // scaling a big one down, which lands the track and knob on fractional pixels
  // and blurs their edges. The derived sizes only carry floors low enough to
  // stay out of an override's way; at the default track height each one is
  // already above its floor, so nothing about the normal switch changes.
  property int trackHeight: Math.max(22, Math.round(Style.spacing.controlHeight * 0.55))
  property int trackWidth: Math.round(trackHeight * 1.9)
  // Derive knobSize from trackHeight - 2 * knobInset so top/bottom/left/right
  // gaps are always exact integers and the knob never touches the track border
  // at compact header sizes (e.g. 12–14px trackHeight).
  property int knobInset: Math.max(
    Math.ceil(Math.max(track.borderTop, 1)) + 1,
    Math.round((trackHeight - Math.round(trackHeight * 0.72)) / 2)
  )
  property int knobSize: Math.max(4, trackHeight - knobInset * 2)

  readonly property int _pad: cursorRing ? cursorPad : 0

  onCheckedChanged: if (glass && clearing.lively) crossing.restart()

  readonly property bool glass: Style.glassControls && lens.available
  readonly property color _onColor: Style.glassAccent(accent)
  // The glass knob is wider than tall and stands a little closer to the edge.
  readonly property real _glassInset: Math.max(1.5, Math.round(trackHeight * 0.09))
  readonly property real _glassHeight: trackHeight - 2 * _glassInset
  readonly property real _glassWidth: Math.round(trackWidth * 0.57)
  readonly property real _travel: trackWidth - _glassWidth - 2 * _glassInset

  implicitWidth: trackWidth + _pad * 2
  implicitHeight: trackHeight + _pad * 2

  BorderSurface {
    anchors.fill: parent
    visible: root.cursorRing && root.hot && !root.glass
    color: "transparent"
    radius: Style.cornerRadius
    borderSpec: Border.controlSpec("hover-cursor", root.foreground, root.accent)
  }

  // Glass answers the pointer itself, by swelling; the ring is the keyboard's.
  // A theme whose hover-cursor has no border needs it without glass too.
  Item {
    visible: root.glass || !Border.controlHasWidth("hover-cursor")
    width: root.trackWidth
    height: root.trackHeight
    anchors.centerIn: parent

    GlassFocus {
      shown: root.cursorRing && root.hasCursor && !mouse.containsMouse
      accent: root.accent
      corner: root.rounded ? height / 2 : 0
      gap: 4
    }
  }

  BorderSurface {
    id: track
    visible: !root.glass
    width: root.trackWidth
    height: root.trackHeight
    anchors.centerIn: parent
    radius: root.rounded ? height / 2 : 0
    color: root.checked
      ? Style.selectedFillFor(root.foreground, root.accent)
      : Style.normalFillFor(root.foreground, root.accent)
    borderSpec: Border.controlSpec(root.checked ? "selected" : "normal", root.foreground, root.accent)

    Behavior on color { ColorAnimation { duration: Style.duration(120) } }

    Rectangle {
      width: root.knobSize
      height: root.knobSize
      radius: root.rounded ? height / 2 : 0
      x: root.checked !== root.mirrored ? track.width - width - root.knobInset : root.knobInset
      y: root.knobInset
      color: root.checked ? Style.selectedStateColor(root.foreground, root.accent) : Qt.darker(root.foreground, 1.25)

      Behavior on x { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
      Behavior on color { ColorAnimation { duration: Style.duration(120) } }
    }
  }

  Item {
    id: glassTrack
    visible: root.glass
    width: root.trackWidth
    height: root.trackHeight
    anchors.centerIn: parent

    Rectangle {
      anchors.fill: parent
      radius: height / 2
      color: Util.mix(Util.alpha(root.foreground, Util.luminance(root.foreground) > 0.5 ? 0.18 : 0.28), root._onColor, Math.max(0, Math.min(1, place.value)))
    }
  }

  // 0 off, 1 on.
  GlassSpring {
    id: place
    springs: root.glass
    target: mouse.dragging ? mouse.dragged : root.checked ? 1 : 0
    like: mouse.dragging ? Liquid.SPRINGS.drag : Liquid.SPRINGS.knob
    precision: 0.002
  }
  GlassSpring {
    id: clearing
    // Only a knob someone is working clears: a panel that learns its real
    // state as it opens just moves the pill over.
    readonly property bool lively: mouse.containsMouse || root.hasCursor || !root.interactive
    springs: root.glass
    target: mouse.pressed || mouse.dragging || (lively && (place.gap > 0.08 || crossing.running)) ? 1 : 0
  }
  // A quick click still shows the glass: long enough to have cleared.
  Timer {
    id: crossing
    interval: 240
  }
  GlassSpring {
    id: swell
    springs: root.glass
    target: mouse.containsMouse && !root.busy ? 1 : 0
    like: Liquid.SPRINGS.hoverX
    precision: 0.02
  }

  GlassLens {
    id: lens
    readonly property real drawn: Liquid.stretch(place.speed * root._travel / root._glassWidth, 0.2)
    visible: root.glass
    under: glassTrack
    awake: root.glass && (clearing.target > 0 || !clearing.settled)
    open: clearing.value
    centerX: root._glassInset + root._glassWidth / 2 + root._travel * (root.mirrored ? 1 - place.value : place.value)
    centerY: root.trackHeight / 2
    restHeight: root._glassHeight
    lensHeight: root._glassHeight * 1.55
    // Half as large again as the knob, it stands out over the track: the
    // track's own edge shows bent inside it.
    glassWidth: (root._glassWidth * (1 + 0.55 * clearing.value) + swell.value) * (1 + drawn)
    glassHeight: (root._glassHeight * (1 + 0.55 * clearing.value) + swell.value) * (1 - drawn / 2)
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    enabled: root.interactive
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onContainsMouseChanged: root.hovered(containsMouse)

    // Glass can be taken across by hand: `dragged` is where the pointer has
    // the knob, 0 to 1. Let go, it falls to the nearer side, or the way it was
    // flicked.
    property bool dragging: false
    property real dragged: 0
    property real from: 0
    property real grabbed: 0
    property real flick: 0
    preventStealing: dragging
    onPressed: function(mouse) {
      from = mouse.x
      grabbed = place.value
      flick = 0
    }
    onPositionChanged: function(mouse) {
      if (!pressed || !root.glass || root.busy) return
      var way = root.mirrored ? from - mouse.x : mouse.x - from
      if (!dragging && Math.abs(way) < 4) return
      var next = Math.max(0, Math.min(1, grabbed + way / root._travel))
      if (dragging) flick = flick * 0.5 + (next - dragged) * 0.5
      dragged = next
      dragging = true
    }
    onReleased: function(mouse) {
      if (!dragging) {
        if (containsMouse && !root.busy) root.toggled()
        return
      }
      var on = Math.abs(flick) > 0.04 ? flick > 0 : dragged > 0.5
      dragging = false
      if (on !== root.checked && !root.busy) root.toggled()
    }
    onCanceled: dragging = false
  }
}
