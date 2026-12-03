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

  signal triggered()
  signal detailRequested()
  signal pointed()

  implicitHeight: Style.space(root.compact ? 106 : 64)
  radius: Style.space(18)
  color: Util.alpha(Commons.Color.foreground, mouse.containsMouse && root.available ? 0.12 : 0.07)
  borderSpec: root.hasCursor ? Border.flat(Util.alpha(Commons.Color.accent, 0.8), 1) : Border.none()
  opacity: available ? 1 : 0.6

  Accessible.role: Accessible.CheckBox
  Accessible.name: title + ", " + subtitle
  Accessible.checkable: true
  Accessible.checked: checked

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
    x: Style.space(root.compact ? 12 : 13)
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
    anchors.left: root.compact ? parent.left : well.right
    anchors.leftMargin: Style.space(root.compact ? 13 : 11)
    anchors.right: parent.right
    anchors.rightMargin: Style.space(10)
    anchors.top: root.compact ? well.bottom : undefined
    anchors.topMargin: root.compact ? Style.space(9) : 0
    anchors.verticalCenter: root.compact ? undefined : parent.verticalCenter
    spacing: Style.space(1)

    Text {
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
      width: parent.width
      textFormat: Text.PlainText
      text: root.subtitle
      color: Commons.Color.foreground
      opacity: 0.6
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
