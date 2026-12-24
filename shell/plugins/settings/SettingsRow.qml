import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// One line of a settings card: a label with an optional description on the
// left, controls on the right. `below` holds anything that needs the row's
// whole width, such as a password field.
Item {
  id: row

  property string label: ""
  property string description: ""
  property string glyph: ""
  property bool selected: false
  property bool clickable: false
  default property alias content: controls.data
  property alias below: extra.data

  signal clicked()

  readonly property int inset: Style.space(14)

  width: parent ? parent.width : 0
  implicitHeight: head.height + (extra.implicitHeight > 0 ? extra.implicitHeight + inset : 0)

  activeFocusOnTab: clickable
  Keys.onReturnPressed: if (clickable) clicked()
  Keys.onSpacePressed: if (clickable) clicked()

  // A hairline above every row but the first in its card.
  Rectangle {
    visible: row.y > 0
    x: row.inset
    width: parent.width - row.inset * 2
    height: 1
    color: Util.alpha(Commons.Color.foreground, 0.08)
  }

  Rectangle {
    anchors.fill: parent
    anchors.margins: Style.space(3)
    radius: Style.space(7)
    readonly property bool glass: Style.glassControls && light.available
    visible: row.clickable && (glass || hover.hovered || row.activeFocus)
    color: glass ? "transparent" : Util.alpha(Commons.Color.foreground, row.activeFocus ? 0.09 : 0.05)

    GlassPad {
      id: light
      visible: parent.glass
      hovered: hover.hovered
      pressed: tap.pressed
      pressX: tap.point.position.x
      pressY: tap.point.position.y
      swells: false
      corner: Style.space(11)
      rim: hover.hovered || row.activeFocus ? 0.6 : 0
      fill: Util.alpha(Commons.Color.foreground, row.activeFocus ? 0.09 : hover.hovered ? 0.05 : 0)
      Behavior on fill { ColorAnimation { duration: Style.duration(120); easing.type: Easing.InOutQuad } }
    }
  }

  HoverHandler {
    id: hover
    cursorShape: row.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
  }

  Item {
    id: head
    width: parent.width
    height: Math.max(Style.space(44), texts.implicitHeight + Style.space(18), controls.implicitHeight + Style.space(12))

    TapHandler {
      id: tap
      enabled: row.clickable
      onTapped: row.clicked()
    }

    Text {
      id: icon
      textFormat: Text.PlainText
      visible: row.glyph !== ""
      anchors.left: parent.left
      anchors.leftMargin: row.inset
      anchors.verticalCenter: parent.verticalCenter
      width: visible ? Style.space(26) : 0
      text: row.glyph
      color: row.selected ? Commons.Color.accent : Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.iconLarge
    }

    Column {
      id: texts
      anchors.left: icon.right
      anchors.leftMargin: row.glyph !== "" ? Style.space(6) : 0
      anchors.right: controls.left
      anchors.rightMargin: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)

      Text {
        textFormat: Text.PlainText
        width: parent.width
        text: row.label
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        elide: Text.ElideRight
      }

      Text {
        textFormat: Text.PlainText
        visible: row.description !== ""
        width: parent.width
        text: row.description
        color: Style.secondaryInk(Commons.Color.foreground)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }
    }

    Row {
      id: controls
      anchors.right: parent.right
      anchors.rightMargin: row.inset
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(8)
    }
  }

  Column {
    id: extra
    anchors.top: head.bottom
    x: row.inset
    width: parent.width - row.inset * 2
    spacing: Style.space(8)
  }
}
