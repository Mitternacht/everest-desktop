import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A Control Center slider module: title and reading over a slider, with its
// glyph before it. With canToggle the glyph is a button (mute).
BorderSurface {
  id: root

  property var bar: null
  property string title: ""
  property string icon: ""
  property string reading: ""
  property real value: 0
  property real maximum: 1
  property real step: 0.05
  property bool available: false
  property bool hasCursor: false
  property bool canToggle: false
  property string toggleHint: ""
  // The module is a piece of liquid glass and keeps only a faint tint.
  property bool glass: false

  signal moved(real value)
  signal released(real value)
  signal toggled()
  signal pointed()

  implicitHeight: Style.space(82)
  radius: Style.space(18)
  color: root.glass ? Style.glassWash(0.04) : Util.alpha(Commons.Color.foreground, 0.07)
  borderSpec: root.hasCursor ? Border.flat(Style.focusInk(Commons.Color.accent), 2) : Border.none()

  HoverHandler {
    onHoveredChanged: if (hovered) root.pointed()
  }

  Column {
    anchors.fill: parent
    anchors.margins: Style.space(14)
    spacing: Style.space(8)

    Item {
      width: parent.width
      height: Style.space(16)

      Text {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.title
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.letterSpacing: Style.tracking(Style.font.bodySmall)
        font.weight: Font.DemiBold
      }

      Text {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.available ? root.reading : Commons.I18n.t("common.unavailable")
        color: Commons.Color.foreground
        opacity: Style.secondaryOpacity(root.glass, 0.6)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.letterSpacing: Style.tracking(Style.font.caption)
      }
    }

    Item {
      width: parent.width
      height: Style.space(30)
      opacity: root.available ? 1 : 0.45

      PanelActionButton {
        id: glyph
        anchors.left: parent.left
        anchors.leftMargin: -Style.space(6)
        anchors.verticalCenter: parent.verticalCenter
        size: Style.space(30)
        iconText: root.icon
        tooltipText: root.toggleHint
        visible: root.canToggle
        enabled: root.available
        onClicked: root.toggled()
      }
      Text {
        anchors.centerIn: glyph
        visible: !root.canToggle
        textFormat: Text.PlainText
        text: root.icon
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.icon
      }

      PanelSlider {
        anchors.left: glyph.right
        anchors.leftMargin: Style.space(2)
        anchors.right: parent.right
        height: parent.height
        enabled: root.available
        value: root.value
        maximum: root.maximum
        step: root.step
        trackColor: Util.alpha(Commons.Color.foreground, 0.16)
        fillColor: Commons.Color.pick("glass.active", Commons.Color.accent)
        onMoved: function(value) { root.moved(value) }
        onReleased: function(value) { root.released(value) }
        onRightClicked: if (root.canToggle) root.toggled()
      }
    }
  }
}
