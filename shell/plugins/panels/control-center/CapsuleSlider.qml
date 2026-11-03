import QtQuick
import qs.Commons
import qs.Commons as Commons

// A thick capsule slider: the fill is the value, and the glyph sits inside its
// left end. With canToggle, pressing the glyph toggles instead of setting.
Item {
  id: root

  property real value: 0
  property real maximum: 1
  property real step: 0.05
  property string icon: ""
  property bool canToggle: false
  property bool dragging: false
  property real liveValue: value
  readonly property real progress: Math.max(0, Math.min(1, liveValue / Math.max(0.0001, maximum)))
  readonly property real capWidth: height
  readonly property bool mirrored: LayoutMirroring.enabled

  signal moved(real value)
  signal released(real value)
  signal toggled()
  signal rightClicked()

  implicitHeight: Style.space(30)

  onValueChanged: if (!dragging) liveValue = value

  Rectangle {
    id: track
    anchors.fill: parent
    radius: height / 2
    color: Util.alpha(Commons.Color.foreground, 0.12)
    border.width: 1
    border.color: Util.alpha(Commons.Color.foreground, 0.06)
  }

  Rectangle {
    id: fill
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    radius: height / 2
    width: root.capWidth + (root.width - root.capWidth) * root.progress
    color: Util.alpha("#FFFFFF", root.enabled ? 0.92 : 0.4)

    Behavior on width {
      enabled: !root.dragging
      NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
    }
  }

  Text {
    width: root.capWidth
    height: root.height
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    textFormat: Text.PlainText
    text: root.icon
    color: "#16171A"
    font.family: Style.font.family
    font.pixelSize: Style.font.icon
  }

  MouseArea {
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    property bool onGlyph: false

    function valueFromX(x) {
      var span = Math.max(1, root.width - root.capWidth)
      var fraction = Math.max(0, Math.min(1, (x - root.capWidth / 2) / span))
      if (root.mirrored) fraction = 1 - fraction
      return fraction * root.maximum
    }

    onPressed: function(mouse) {
      if (mouse.button !== Qt.LeftButton) return
      onGlyph = root.canToggle && mouse.x < root.capWidth
      if (onGlyph) return
      root.dragging = true
      root.liveValue = valueFromX(mouse.x)
      root.moved(root.liveValue)
    }
    onClicked: function(mouse) {
      if (mouse.button === Qt.RightButton) root.rightClicked()
      else if (onGlyph) root.toggled()
    }
    onPositionChanged: function(mouse) {
      if (!root.dragging) return
      root.liveValue = valueFromX(mouse.x)
      root.moved(root.liveValue)
    }
    onReleased: function(mouse) {
      if (mouse.button !== Qt.LeftButton || !root.dragging) return
      root.dragging = false
      root.released(root.liveValue)
      root.liveValue = root.value
    }
    onWheel: function(wheel) {
      var next = Math.max(0, Math.min(root.maximum, root.liveValue + (wheel.angleDelta.y > 0 ? root.step : -root.step)))
      root.liveValue = next
      root.moved(next)
      root.released(next)
    }
  }
}
