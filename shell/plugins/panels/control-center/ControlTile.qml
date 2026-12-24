import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A Control Center module: a raised platter with a round glyph well that
// fills with the active colour when the control is on.
BorderSurface {
  id: root

  property string title: ""
  property string subtitle: ""
  property string icon: ""
  property bool available: true
  property bool checked: false
  property bool hasCursor: false
  property bool compact: false
  property bool busy: false
  property string tooltipText: ""
  readonly property color activeColor: Commons.Color.pick("glass.active", Commons.Color.accent)
  // The platter is a piece of liquid glass: of its own fill it keeps only a
  // faint tint, which the pointer and a press still lift. The press stops at
  // the dark theme's pressed fill: at 0.17 the lifted glass took the dark
  // appearance's titles over a white page to 4.2:1, at this about 4.5:1.
  property bool glass: false
  // What stands on the platter fades in by this once its glass has landed.
  property real reveal: 1
  readonly property bool hot: mouse.containsMouse && available
  // Under the pointer the glass swells, and lights up where it is pressed; the
  // compositor's shape of the tile swells along by these.
  readonly property bool lively: glass && Style.glassControls && pad.available
  readonly property real swellX: lively ? pad.reachX : 0
  readonly property real swellY: lively ? pad.reachY : 0
  readonly property real fillAlpha: !glass ? (hot ? 0.12 : 0.07)
    : hot && mouse.pressed ? 0.14 : hot ? 0.11 : 0.04
  // A compact tile's title and state sit on its lower edge, so the states of a
  // row share one line whether or not a title wraps ("Do Not Disturb" takes
  // two lines, and hung under the icon its "Off" fell below its neighbours').
  // Every compact tile is as tall as a two-line title needs, and the margin
  // keeps the state off the glass's 14 px bezel, where the lit rim and the
  // prism's light are (macos-materials.lua).
  readonly property real compactBottom: Style.space(14)
  readonly property real compactHeight: Math.max(Style.space(106),
    Style.space(12) + Style.space(34) + Style.space(9)
      + 2 * titleText.implicitHeight / Math.max(1, titleText.lineCount)
      + column.spacing + subtitleText.implicitHeight + compactBottom)

  signal triggered()
  signal detailRequested()
  signal pointed()

  implicitHeight: root.compact ? root.compactHeight : Style.space(64)
  radius: Style.space(18)
  color: root.glass ? Style.glassWash(root.lively ? 0 : root.fillAlpha) : Util.alpha(Commons.Color.foreground, root.fillAlpha)
  borderSpec: root.hasCursor ? Border.flat(Style.focusInk(Commons.Color.accent), 2) : Border.none()
  opacity: (available ? 1 : 0.6) * reveal

  Accessible.role: Accessible.CheckBox
  Accessible.name: title + ", " + subtitle
  Accessible.checkable: true
  Accessible.checked: checked

  GlassPad {
    id: pad
    visible: root.lively
    hovered: root.hot
    pressed: root.hot && mouse.pressed && !root.busy
    pressX: mouse.mouseX
    pressY: mouse.mouseY
    corner: root.radius
    fill: Util.alpha(Commons.Color.foreground, root.hot ? 0.065 : 0.03)
    rim: 0

    Behavior on fill { ColorAnimation { duration: Style.duration(120); easing.type: Easing.InOutQuad } }
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    cursorShape: root.available && !root.busy ? Qt.PointingHandCursor : Qt.ArrowCursor
    onEntered: root.pointed()
    onClicked: function(event) {
      if (event.button === Qt.RightButton) root.detailRequested()
      else if (root.available && !root.busy) root.triggered()
    }
  }

  Rectangle {
    id: well
    width: Style.space(root.compact ? 34 : 38)
    height: width
    radius: width / 2
    anchors.left: parent.left
    anchors.leftMargin: Style.space(root.compact ? 12 : 13)
    y: root.compact ? Style.space(12) : Math.round((root.height - height) / 2)
    color: root.checked ? root.activeColor : Util.alpha(Commons.Color.foreground, 0.12)
    Behavior on color {
      ColorAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
    }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: root.icon
      color: root.checked ? "#FFFFFF" : Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.icon
    }
  }

  Column {
    id: column
    anchors.left: root.compact ? parent.left : well.right
    anchors.leftMargin: Style.space(root.compact ? 13 : 11)
    anchors.right: parent.right
    anchors.rightMargin: Style.space(10)
    anchors.bottom: root.compact ? parent.bottom : undefined
    anchors.bottomMargin: root.compact ? root.compactBottom : 0
    anchors.verticalCenter: root.compact ? undefined : parent.verticalCenter
    spacing: Style.space(1)

    Text {
      id: titleText
      width: parent.width
      textFormat: Text.PlainText
      text: root.title
      color: Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      font.letterSpacing: Style.tracking(Style.font.bodySmall)
      font.weight: Font.DemiBold
      wrapMode: root.compact ? Text.Wrap : Text.NoWrap
      maximumLineCount: root.compact ? 2 : 1
      elide: Text.ElideRight
    }

    Text {
      id: subtitleText
      width: parent.width
      textFormat: Text.PlainText
      text: root.subtitle
      color: Commons.Color.foreground
      // On glass the pointer's fill lifts the glass behind the subtitle, just
      // when it is read after a click, so it takes full ink then.
      opacity: root.glass && root.hot ? 1 : Style.secondaryOpacity(root.glass, 0.6)
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.letterSpacing: Style.tracking(Style.font.caption)
      elide: Text.ElideRight
    }
  }

  PanelToolTip {
    visible: mouse.containsMouse && root.tooltipText !== ""
    text: root.tooltipText
  }
}
