import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A question under a row before something is thrown away. Cancel has the focus,
// so a stray Return keeps things as they are.
Column {
  id: confirm

  property string question: ""
  property string action: ""

  signal accepted()
  signal canceled()

  width: parent ? parent.width : 0
  spacing: Style.space(8)

  onVisibleChanged: if (visible) Qt.callLater(function() { if (confirm.visible) cancelButton.forceActiveFocus() })
  Component.onCompleted: if (visible) Qt.callLater(function() { if (confirm.visible) cancelButton.forceActiveFocus() })
  Keys.onEscapePressed: canceled()

  Text {
    textFormat: Text.PlainText
    width: parent.width
    text: confirm.question
    color: Commons.Color.foreground
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    wrapMode: Text.WordWrap
  }

  Row {
    anchors.right: parent.right
    spacing: Style.space(8)

    Button {
      id: cancelButton
      text: Commons.I18n.t("common.cancel")
      bordered: true
      focusable: true
      onClicked: confirm.canceled()
    }

    Button {
      text: confirm.action
      foreground: Commons.Color.urgent
      bordered: true
      focusable: true
      onClicked: confirm.accepted()
    }
  }
}
