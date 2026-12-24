import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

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
    readonly property bool glass: Style.glassControls && plate.available
    radius: Style.space(glass ? 14 : 10)
    color: height > 0 && !glass ? Util.alpha(Commons.Color.foreground, 0.045) : "transparent"
    border.width: height > 0 && !glass ? 1 : 0
    border.color: Util.alpha(Commons.Color.foreground, 0.07)

    GlassPad {
      id: plate
      visible: parent.glass && parent.height > 0
      swells: false
      corner: parent.radius
      // A group is a shade of the slab; the light on a rim is for what can be
      // pressed.
      rim: 0.15
      fill: Util.alpha(Commons.Color.foreground, 0.065)
    }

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
