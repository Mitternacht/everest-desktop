import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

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

  signal triggered()
  signal detailRequested()
  signal pointed()

  implicitHeight: Style.space(root.compact ? 88 : 80)
  radius: Style.space(12)
  color: checked ? Util.alpha(Commons.Color.accent, 0.1) : "transparent"
  borderSpec: Border.flat(Util.alpha(Commons.Color.accent, hasCursor ? 0.8 : 0), hasCursor ? 1 : 0)
  opacity: available ? 1 : 0.78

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

  Column {
    anchors.fill: parent
    anchors.margins: Style.space(root.compact ? 10 : 12)
    spacing: Style.space(root.compact ? 4 : 5)

    Text {
      textFormat: Text.PlainText
      text: root.icon
      color: root.checked ? Commons.Color.accent : Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: root.compact ? Style.font.icon : Style.font.heading
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: root.title
      color: Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: root.compact ? Style.font.bodySmall : Style.font.body
      font.weight: Font.Medium
      wrapMode: root.compact ? Text.Wrap : Text.NoWrap
      maximumLineCount: root.compact ? 2 : 1
      elide: Text.ElideRight
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: root.subtitle
      color: Commons.Color.foreground
      opacity: 0.75
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }
  }

  PanelToolTip {
    visible: mouse.containsMouse && root.tooltipText !== ""
    text: root.tooltipText
  }
}
