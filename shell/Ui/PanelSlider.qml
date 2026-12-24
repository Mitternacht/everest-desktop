import QtQuick
import qs.Commons
import qs.Commons as Commons
import "LiquidGlass.js" as Liquid

// A slider: a track, the part up to the value filled, and a thumb on it. On
// liquid glass the thumb is a white pill that clears into a lens while it is
// held, bending and enlarging the track under it, and draws out along its way
// when it is thrown; elsewhere it is the flat round knob.
Item {
  id: root

  property QtObject bar: null
  property real value: 0
  property real minimum: 0
  property real maximum: 1
  property real step: 0.05
  property bool integer: false
  property color trackColor: bar ? Style.selectedFillFor(bar.foreground, Commons.Color.accent) : "#333"
  property color fillColor: glass ? Commons.Color.pick("glass.active", Commons.Color.accent) : bar ? bar.foreground : Commons.Color.foreground
  property color knobColor: bar ? bar.foreground : Commons.Color.foreground
  property bool dragging: false
  property real trackHeight: Math.max(4, Math.round(Style.spacing.controlHeight * 0.11))
  property real knobSize: Math.max(14, Math.round(Style.spacing.controlHeight * 0.38))
  property real liveValue: value

  // macOS-style notches. When > 1, that many evenly-spaced tick marks are cut
  // into the track (drawn in the panel background color, so only the part
  // crossing the track shows). Purely visual — snapping is the caller's job via
  // `integer`/`step` or an index-based value. Default 0 leaves the track plain.
  property int tickCount: 0
  property color tickColor: bar ? bar.background : Commons.Color.background

  onValueChanged: if (!dragging) liveValue = value

  signal moved(real value)
  signal released(real value)

  // Right-click is a secondary action on the whole track — audio uses it to
  // mute the channel the slider belongs to. Dragging stays left-button only.
  signal rightClicked()

  implicitWidth: Style.space(200)
  implicitHeight: Math.max(Style.space(22), knobSize + Style.spacing.md)

  readonly property real range: Math.max(0.0001, maximum - minimum)
  readonly property real progress: Math.max(0, Math.min(1, (liveValue - minimum) / range))
  readonly property bool _hot: mouseArea.containsMouse || root.dragging
  // In a mirrored (right-to-left) layout the fill starts at the right.
  readonly property bool mirrored: LayoutMirroring.enabled

  readonly property bool glass: Style.glassControls && lens.available
  // The thumb at rest and as a lens: a pill half as wide again as it is tall,
  // growing by half and standing well proud of its track.
  readonly property real thumbHeight: knobSize
  readonly property real thumbWidth: glass ? Math.round(knobSize * 1.6) : knobSize
  readonly property real _trackHeight: glass ? Math.max(6, trackHeight) : trackHeight
  // The thumb's middle runs from half a thumb in to half a thumb before the
  // end. The glass track lies under all of it, the plain one between the two.
  readonly property real travel: Math.max(0, width - thumbWidth)
  function trackX(fraction) {
    return thumbWidth / 2 + travel * (root.mirrored ? 1 - fraction : fraction)
  }

  // Where the thumb is shown. Held, it keeps up with the pointer; thrown by a
  // click or moved by a key, it glides.
  readonly property real shown: !glass ? knob.shown : dragging ? progress + behind.value : place.value

  Item {
    id: picture
    anchors.fill: parent

    Rectangle {
      id: track
      anchors.verticalCenter: parent.verticalCenter
      x: root.glass ? 0 : root.thumbWidth / 2
      width: parent.width - 2 * x
      height: root._trackHeight
      radius: height / 2
      color: root.trackColor
    }

    Rectangle {
      id: fill
      anchors.verticalCenter: track.verticalCenter
      x: root.mirrored ? track.x + track.width - width : track.x
      height: track.height
      radius: track.radius
      color: root.fillColor
      width: Math.abs(root.trackX(root.shown) - (root.mirrored ? track.x + track.width : track.x))
    }

    Repeater {
      model: root.tickCount > 1 ? root.tickCount : 0
      Rectangle {
        required property int index
        width: Math.max(1, Style.space(2))
        height: root._trackHeight + Style.space(4)
        radius: 1
        color: root.tickColor
        anchors.verticalCenter: track.verticalCenter
        x: root.trackX(index / (root.tickCount - 1)) - width / 2
      }
    }
  }

  BorderSurface {
    id: knob
    property real shown: root.progress
    visible: !root.glass
    width: root.knobSize
    height: root.knobSize
    radius: root.knobSize / 2
    color: root.knobColor
    borderSpec: Border.flat(root.bar ? root.bar.background : "#101315", Math.max(1, Style.space(2)))
    anchors.verticalCenter: parent.verticalCenter
    x: root.trackX(shown) - width / 2
    scale: root._hot ? 1.15 : 1.0

    Behavior on shown {
      enabled: !root.dragging && !root.glass
      NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
    }

    Behavior on scale {
      NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic }
    }
  }

  GlassSpring {
    id: place
    springs: root.glass
    target: root.progress
    like: root.dragging ? Liquid.SPRINGS.drag : Liquid.SPRINGS.value
    precision: 0.05 / Math.max(1, root.travel)
  }
  // Held, the thumb is under the pointer, frame by frame. What a press on the
  // track still has to catch up is what it lags `behind`, and that runs out on
  // a spring while the pointer goes on moving it.
  GlassSpring {
    id: behind
    springs: root.glass
    like: Liquid.SPRINGS.value
    precision: 0.05 / Math.max(1, root.travel)
  }
  onDraggingChanged: {
    if (dragging || !glass) return
    place.value = progress + behind.value
    place.follow()
  }
  // From notch to notch it glides.
  property real notch: 0
  onProgressChanged: {
    if (glass && dragging && integer) {
      behind.jump(behind.value + notch - progress)
      behind.follow()
    }
    notch = progress
  }
  GlassSpring {
    id: clearing
    springs: root.glass
    // A tap shows the lens too: it stays up for a moment, and for as long as
    // the thumb is still on its way to a click.
    target: root.dragging || tap.running || (tap.thrown && place.gap * root.travel > root.thumbWidth / 2) ? 1 : 0
  }
  GlassSpring {
    id: swell
    springs: root.glass
    target: root._hot && !root.dragging ? 1 : 0
    like: Liquid.SPRINGS.hoverX
    precision: 0.02
  }
  GlassSpring {
    id: swellTall
    springs: root.glass
    target: swell.target
    like: Liquid.SPRINGS.hoverY
    precision: 0.02
  }
  Timer {
    id: tap
    property bool thrown: false
    interval: 220
    // The click has been answered: a key or the wheel after it opens no lens.
    onTriggered: if (place.settled) thrown = false
  }
  Connections {
    target: place
    function onSettledChanged() { if (place.settled && !tap.running) tap.thrown = false }
  }

  GlassLens {
    id: lens
    readonly property real drawn: Liquid.stretch(place.speed * root.travel / root.thumbWidth, 0.14)
    // Open, it stands a little behind the value, so the end of the filled part
    // shows inside it.
    readonly property real lead: 22 / Liquid.DESIGN_HEIGHT * lensHeight * cleared
    visible: root.glass
    under: picture
    awake: root.glass && (root.dragging || tap.running || clearing.target > 0 || !clearing.settled)
    open: clearing.value
    restHeight: root.thumbHeight
    lensHeight: root.thumbHeight * 1.76
    centerX: Liquid.clamp(root.trackX(root.shown) + (root.mirrored ? lead : -lead), root.thumbWidth / 2, root.width - root.thumbWidth / 2)
    centerY: picture.height / 2
    // From a pill to a lens 1.86 times as long and 1.76 times as tall.
    glassWidth: (root.thumbWidth * (1 + 0.86 * clearing.value) + 2 * swell.value) * (1 + drawn)
    glassHeight: (root.thumbHeight * (1 + 0.76 * clearing.value) + 1.5 * swellTall.value) * (1 - drawn / 2)
    glowX: Math.max(-glassWidth / 2, Math.min(glassWidth / 2, mouseArea.mouseX - centerX))
    glowY: mouseArea.mouseY - centerY
  }

  // As a Tab stop, the keyboard's ring is round the thumb.
  Item {
    visible: !root.dragging
    x: (root.glass ? lens.centerX : root.trackX(root.shown)) - width / 2
    anchors.verticalCenter: parent.verticalCenter
    width: root.thumbWidth
    height: root.thumbHeight

    GlassFocus {
      shown: root.activeFocus
      gap: 3
    }
  }

  MouseArea {
    id: mouseArea
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton

    // Taken by the thumb, it stays where it was taken: how far off its middle.
    property real grip: 0

    function valueFromX(x) {
      if (root.travel <= 0) return root.minimum
      var fraction = Math.max(0, Math.min(1, (x - grip - root.thumbWidth / 2) / root.travel))
      if (root.mirrored) fraction = 1 - fraction
      var raw = root.minimum + fraction * root.range
      if (root.integer) raw = Math.round(raw)
      return Math.max(root.minimum, Math.min(root.maximum, raw))
    }

    onPressed: function(mouse) {
      if (mouse.button !== Qt.LeftButton) return
      var off = mouse.x - root.trackX(root.shown)
      var taken = root.glass && Math.abs(off) <= root.thumbWidth / 2
      grip = taken ? off : 0
      tap.thrown = !taken
      tap.restart()
      var from = root.shown
      var next = valueFromX(mouse.x)
      root.liveValue = next
      behind.jump(from - root.progress)
      behind.follow()
      root.dragging = true
      root.moved(next)
    }
    onClicked: function(mouse) {
      if (mouse.button === Qt.RightButton) root.rightClicked()
    }
    onPositionChanged: function(mouse) {
      if (!root.dragging) return
      var next = valueFromX(mouse.x)
      root.liveValue = next
      root.moved(next)
    }
    onReleased: function(mouse) {
      if (mouse.button !== Qt.LeftButton) return
      root.dragging = false
      root.released(root.liveValue)
      root.liveValue = root.value
    }
    onCanceled: {
      if (!root.dragging) return
      root.dragging = false
      root.liveValue = root.value
    }
    onWheel: function(wheel) {
      if (wheel.angleDelta.y === 0) return
      var delta = wheel.angleDelta.y > 0 ? root.step : -root.step
      var next = Math.max(root.minimum, Math.min(root.maximum, root.liveValue + delta))
      if (root.integer) next = Math.round(next)
      root.liveValue = next
      root.moved(next)
      root.released(next)
    }
  }
}
