import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A widget's platter in the Today column: the Control Center's raised glass
// tile, with a semibold title over whatever the widget draws.
BorderSurface {
  id: root

  property string title: ""
  property string titleGlyph: ""
  property real inset: Style.space(13)
  // The card stands on see-through glass (the center's card is near-clear
  // over it): its secondary text keeps most of its ink there.
  property bool glass: false
  default property alias body: holder.data

  // The opacity of secondary text (Style.secondaryOpacity).
  function secondary(opacity) {
    return Style.secondaryOpacity(glass, opacity)
  }

  implicitHeight: column.implicitHeight + inset * 2
  radius: Style.space(18)
  color: Util.alpha(Commons.Color.foreground, 0.07)

  Column {
    id: column
    x: root.inset
    y: root.inset
    width: root.width - root.inset * 2
    spacing: Style.space(8)

    Row {
      visible: root.title !== ""
      spacing: Style.space(6)

      Text {
        visible: root.titleGlyph !== ""
        textFormat: Text.PlainText
        text: root.titleGlyph
        color: Commons.Color.foreground
        opacity: root.secondary(0.6)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.letterSpacing: Style.tracking(Style.font.caption)
      }

      Text {
        textFormat: Text.PlainText
        text: root.title
        color: Commons.Color.foreground
        opacity: root.secondary(0.6)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.letterSpacing: Style.tracking(Style.font.caption)
        font.weight: Font.DemiBold
      }
    }

    Item {
      id: holder
      width: parent.width
      implicitHeight: childrenRect.height
      height: implicitHeight
    }
  }
}
