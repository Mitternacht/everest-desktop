import QtQuick
import QtQuick.Effects
import qs.Commons
import qs.Commons as Commons
import "LiquidGlass.js" as Liquid

// Pick one of a few, on liquid glass: one track with a raised pill under the
// choice. The pill clears into a lens as it travels to another choice, bending
// and enlarging the labels it passes, and can be taken along by hand.
// ButtonGroup shows this for its options on glass; use ButtonGroup.
Item {
  id: root

  // [{ value, label, icon, tooltip }], all strings.
  property var options: []
  property int current: -1
  // The keyboard's place, -1 for none.
  property int cursor: -1
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property string fontFamily: Style.font.family
  property real fontSize: Style.font.body

  signal picked(int index)
  signal hovered(int index, bool isHovered)

  readonly property bool available: lens.available
  readonly property int inset: 3
  readonly property bool lightInk: Util.luminance(foreground) > 0.5

  implicitWidth: row.naturalWidth + 2 * inset
  implicitHeight: Math.round(measure.implicitHeight + 2 * Style.spacing.controlPaddingY) + 2

  // Where a place between the choices lies: `at` counts choices, so 1.5 is
  // halfway from the second to the third. Past either end it runs on.
  function segment(index) {
    return repeater.count > 0 && repeater.made >= 0 ? repeater.itemAt(Math.max(0, Math.min(repeater.count - 1, index))) : null
  }
  function middle(at) {
    var near = Math.max(0, Math.min(repeater.count - 1, Math.floor(at)))
    var a = segment(near)
    var b = segment(near + 1)
    if (!a) return 0
    if (at < 0 || a === b || !b) return a.x + a.width / 2 + (at - near) * a.width * (LayoutMirroring.enabled ? -1 : 1)
    return a.x + a.width / 2 + (at - near) * (b.x + b.width / 2 - a.x - a.width / 2)
  }
  function span(at) {
    var near = Math.floor(at)
    var a = segment(near)
    var b = segment(near + 1)
    return !a ? 0 : !b ? a.width : a.width + Math.max(0, Math.min(1, at - near)) * (b.width - a.width)
  }
  // The place under a pointer at x.
  function placeAt(x) {
    var best = 0
    for (var i = 0; i < repeater.count; i++) {
      var here = segment(i)
      if (here && x >= here.x && x < here.x + here.width) best = i
    }
    var first = segment(0), last = segment(repeater.count - 1)
    if (!first || !last) return -1
    var mirrored = LayoutMirroring.enabled
    if (mirrored ? x >= first.x + first.width : x < first.x) return 0
    if (mirrored ? x < last.x : x >= last.x + last.width) return repeater.count - 1
    return best
  }
  function glideAt(x) {
    var here = placeAt(x)
    if (here < 0) return 0
    var from = middle(here)
    var next = here + ((x > from) !== LayoutMirroring.enabled ? 1 : -1)
    if (next < 0 || next >= repeater.count) return here
    return here + (next - here) * Math.min(1, Math.abs(x - from) / Math.max(1, Math.abs(middle(next) - from)))
  }

  Text {
    id: measure
    visible: false
    textFormat: Text.PlainText
    text: "X"
    font.family: root.fontFamily
    font.pixelSize: root.fontSize
  }

  Item {
    id: picture
    anchors.fill: parent

    Rectangle {
      anchors.fill: parent
      radius: height / 2
      color: Util.alpha(root.foreground, Style.glassRestFill)
    }

    // Under the pointer, a choice not taken.
    Rectangle {
      readonly property Item over: mouse.over >= 0 && mouse.over !== root.current && !mouse.taken ? root.segment(mouse.over) : null
      visible: over !== null
      x: over ? over.x : 0
      y: root.inset
      width: over ? over.width : 0
      height: parent.height - 2 * root.inset
      radius: height / 2
      color: Util.alpha(root.foreground, 0.05)
    }

    // The pill, gone while the lens is clear.
    Item {
      visible: root.current >= 0 && opacity > 0
      opacity: 1 - lens.cleared
      x: lens.centerX - width / 2
      y: lens.centerY - height / 2
      width: lens.glassWidth
      height: lens.glassHeight
      RectangularShadow {
        anchors.fill: parent
        radius: height / 2
        offset.y: 1
        blur: 5
        color: Qt.rgba(0, 0, 0, 0.18)
      }
      Rectangle {
        anchors.fill: parent
        radius: height / 2
        // As good as solid, so its label reads the same over any page.
        color: root.lightInk ? "#5f656e" : "#ffffff"
        border.width: lens.pixel
        border.color: root.lightInk ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(0, 0, 0, 0.1)
      }
    }

    Row {
      id: row
      readonly property real naturalWidth: {
        var total = 0
        for (var i = 0; repeater.made >= 0 && i < repeater.count; i++) {
          var choice = repeater.itemAt(i)
          if (choice) total += choice.naturalWidth
        }
        return total
      }
      x: root.inset
      width: parent.width - 2 * root.inset
      height: parent.height

      Repeater {
        id: repeater
        model: root.options

        // Created in the background with the page around them, the choices come
        // after the count: whoever asks for one asks again when it is there.
        property int made: 0
        onItemAdded: made++

        delegate: Item {
          id: choice
          required property var modelData
          required property int index
          // The one the pill is over is the one in bold, mid-flight too.
          readonly property bool chosen: root.current >= 0 && Math.round(place.value) === index
          readonly property real naturalWidth: Math.ceil(icon.room + (modelData.label ? bold.implicitWidth : 0)) + 2 * (Style.spacing.controlPaddingX + 2)
          // Laid out wider than they need, the choices share the spare room;
          // narrower, each gives way by the same measure.
          width: row.width >= row.naturalWidth ? naturalWidth + (row.width - row.naturalWidth) / Math.max(1, repeater.count)
            : naturalWidth * row.width / row.naturalWidth
          height: row.height

          Text {
            id: bold
            visible: false
            textFormat: Text.PlainText
            text: choice.modelData.label
            font.family: root.fontFamily
            font.pixelSize: root.fontSize
            font.letterSpacing: Style.tracking(root.fontSize)
            font.weight: Font.DemiBold
          }

          Row {
            anchors.centerIn: parent
            spacing: Style.spacing.xs

            Text {
              id: icon
              readonly property real room: visible ? implicitWidth + (choice.modelData.label ? parent.spacing : 0) : 0
              visible: choice.modelData.icon !== ""
              textFormat: Text.PlainText
              text: choice.modelData.icon
              color: label.color
              font.family: root.fontFamily
              font.pixelSize: Style.font.icon
              anchors.verticalCenter: parent.verticalCenter
            }
            Text {
              id: label
              visible: choice.modelData.label !== ""
              textFormat: Text.PlainText
              text: choice.modelData.label
              color: choice.chosen || mouse.over === choice.index ? root.foreground : Style.secondaryInk(root.foreground)
              width: Math.min(implicitWidth, choice.width - Style.spacing.controlPaddingX - icon.room)
              fontSizeMode: Text.HorizontalFit
              minimumPixelSize: Math.round(root.fontSize * 0.75)
              elide: Text.ElideRight
              font.family: root.fontFamily
              font.pixelSize: root.fontSize
              font.letterSpacing: Style.tracking(root.fontSize)
              font.weight: choice.chosen ? Font.DemiBold : Font.Normal
              anchors.verticalCenter: parent.verticalCenter
            }
          }

          PanelToolTip {
            visible: choice.modelData.tooltip !== "" && mouse.over === choice.index && !mouse.pressed
            text: choice.modelData.tooltip
            fontFamily: root.fontFamily
          }
        }
      }
    }
  }

  // Counts choices, not pixels: a label that changes its width does not set
  // the pill off, only another choice does.
  GlassSpring {
    id: place
    springs: root.visible
    target: mouse.taken ? mouse.along : Math.max(0, root.current)
    like: mouse.taken ? Liquid.SPRINGS.drag : Liquid.SPRINGS.slide
    precision: 0.002
  }
  GlassSpring {
    id: clearing
    springs: root.visible
    // Only for whoever is working it: a panel that learns the choice as it
    // opens just shows it.
    readonly property bool lively: mouse.containsMouse || root.cursor >= 0
    target: mouse.taken || (lively && (place.gap > 0.08 || crossing.running)) ? 1 : 0
    rate: target > 0 ? 24 : 16
  }
  Timer {
    id: crossing
    interval: 220
  }
  onCurrentChanged: {
    if (last < 0) place.jump(Math.max(0, current))
    else if (clearing.lively) crossing.restart()
    last = current
  }
  property int last: -1

  GlassLens {
    id: lens
    readonly property real drawn: Liquid.stretch(place.speed, 0.16)
    visible: root.current >= 0 || mouse.taken
    under: picture
    solid: false
    awake: clearing.target > 0 || !clearing.settled
    open: clearing.value
    centerX: row.x + root.middle(place.value)
    centerY: root.height / 2
    glassWidth: (root.span(place.value) + root.height * 0.28 * clearing.value) * (1 + drawn)
    glassHeight: (root.height - 2 * root.inset) * (1 + 0.52 * clearing.value) * (1 - drawn / 2)
    restHeight: root.height - 2 * root.inset
    lensHeight: restHeight * 1.52
    // A passing label is enlarged by an eighth and only its ends curl.
    magnify: 0.12
    bend: 0.8
    glowX: Math.max(-glassWidth / 2, Math.min(glassWidth / 2, mouse.mouseX - centerX))
  }

  // The keyboard's place.
  Rectangle {
    readonly property Item over: root.cursor >= 0 ? root.segment(root.cursor) : null
    visible: over !== null
    x: row.x + (over ? over.x : 0)
    y: root.inset
    width: over ? over.width : 0
    height: root.height - 2 * root.inset
    radius: height / 2
    color: "transparent"
    border.width: 2
    border.color: Style.focusInk(root.accent)
  }

  MouseArea {
    id: mouse
    property int over: containsMouse || pressed ? root.placeAt(mouseX - row.x) : -1
    // Taken along by hand: held for a moment, or dragged off.
    property bool taken: false
    property real along: 0
    property real from: 0
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    preventStealing: taken
    onOverChanged: {
      if (last >= 0) root.hovered(last, false)
      if (over >= 0) root.hovered(over, true)
      last = over
    }
    property int last: -1
    function take() {
      along = root.glideAt(mouseX - row.x)
      taken = true
    }
    pressAndHoldInterval: 160
    onPressAndHold: take()
    onPressed: function(event) { from = event.x }
    onPositionChanged: function(event) {
      if (pressed && (taken || Math.abs(event.x - from) > 5)) take()
    }
    onReleased: {
      var index = root.placeAt(mouseX - row.x)
      var dragged = taken
      if (!dragged && !containsMouse) return
      crossing.restart()
      root.picked(index)
      taken = false
    }
    onCanceled: taken = false
  }
}
