import QtQuick
import qs.Commons
import qs.Commons as Commons

// A rounded card of rows with an optional heading above and note below, as in
// a Mac settings pane.
Column {
  id: group

  property string heading: ""
  property string note: ""
  default property alias content: rows.data

  width: parent ? parent.width : 0
  spacing: Style.space(6)

  Text {
    textFormat: Text.PlainText
    visible: group.heading !== ""
    width: parent.width
    leftPadding: Style.space(4)
    text: group.heading
    color: Commons.Color.foreground
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    font.weight: Font.DemiBold
    elide: Text.ElideRight
  }

  // An empty card draws nothing, but stays visible: hiding it would hide the
  // rows too, and a hidden row never gives the card a height again.
  Rectangle {
    width: parent.width
    height: rows.implicitHeight
    radius: Style.space(10)
    color: height > 0 ? Util.alpha(Commons.Color.foreground, 0.045) : "transparent"
    border.width: height > 0 ? 1 : 0
    border.color: Util.alpha(Commons.Color.foreground, 0.07)

    Column {
      id: rows
      width: parent.width
    }
  }

  Text {
    textFormat: Text.PlainText
    visible: group.note !== ""
    width: parent.width
    leftPadding: Style.space(4)
    text: group.note
    color: Style.secondaryInk(Commons.Color.foreground)
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
    wrapMode: Text.WordWrap
  }
}
