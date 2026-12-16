import QtQuick
import qs.Commons
import qs.Commons as Commons

// A row of the timeline, the folder or an item's versions.
Rectangle {
  id: row

  property string glyph: ""
  property string title: ""
  property string detail: ""
  property bool selected: false
  // A row for something that is not there, and cannot be picked: faint.
  property bool dimmed: false
  // The row stands on see-through glass: its detail keeps most of its ink.
  property bool glass: false
  property color mark: "transparent"
  signal clicked()
  signal doubleClicked()

  implicitHeight: Style.space(34)
  radius: Style.space(9)
  color: selected ? Util.alpha(Commons.Color.accent, 0.28)
    : mouse.containsMouse ? Util.alpha(Commons.Color.popups.text, 0.07) : "transparent"

  Rectangle {
    id: dot
    anchors.left: parent.left
    anchors.leftMargin: Style.space(8)
    anchors.verticalCenter: parent.verticalCenter
    width: Style.space(6)
    height: width
    radius: width / 2
    color: row.mark
  }

  Text {
    id: icon
    anchors.left: dot.right
    anchors.leftMargin: Style.space(8)
    anchors.verticalCenter: parent.verticalCenter
    width: row.glyph === "" ? 0 : Style.space(20)
    textFormat: Text.PlainText
    text: row.glyph
    color: Commons.Color.popups.text
    opacity: row.dimmed ? 0.4 : 0.8
    font.family: Style.font.family
    font.pixelSize: Style.font.icon
  }

  Text {
    anchors.left: icon.right
    anchors.leftMargin: row.glyph === "" ? 0 : Style.space(6)
    anchors.right: note.left
    anchors.rightMargin: Style.space(8)
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: row.title
    elide: Text.ElideMiddle
    color: Commons.Color.popups.text
    opacity: row.dimmed ? 0.45 : 1
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }

  Text {
    id: note
    anchors.right: parent.right
    anchors.rightMargin: Style.space(10)
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: row.detail
    color: Commons.Color.popups.text
    // Full ink on the selection's accent fill, which darkens the light
    // theme's solid card under it.
    opacity: row.dimmed ? 0.55 : row.selected ? 1 : Style.secondaryOpacity(row.glass, 0.55)
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: row.clicked()
    onDoubleClicked: row.doubleClicked()
  }
}
