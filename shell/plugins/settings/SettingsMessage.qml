import QtQuick
import qs.Commons
import qs.Commons as Commons

// A centered glyph with a title and one line under it: a pane with nothing to
// offer, such as one still to come or hardware this machine lacks.
Column {
  id: message

  property string glyph: ""
  property string title: ""
  property string detail: ""

  width: parent ? parent.width : 0
  topPadding: Style.space(60)
  spacing: Style.space(10)

  Text {
    textFormat: Text.PlainText
    anchors.horizontalCenter: parent.horizontalCenter
    text: message.glyph
    color: Style.secondaryInk(Commons.Color.foreground)
    font.family: Style.font.family
    font.pixelSize: Style.font.displayLarge * 1.6
  }

  Text {
    textFormat: Text.PlainText
    width: parent.width
    horizontalAlignment: Text.AlignHCenter
    text: message.title
    color: Commons.Color.foreground
    font.family: Style.font.family
    font.pixelSize: Style.font.title
    font.weight: Font.DemiBold
    wrapMode: Text.WordWrap
  }

  Text {
    textFormat: Text.PlainText
    width: parent.width
    horizontalAlignment: Text.AlignHCenter
    text: message.detail
    color: Style.secondaryInk(Commons.Color.foreground)
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    wrapMode: Text.WordWrap
  }
}
