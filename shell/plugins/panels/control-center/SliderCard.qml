import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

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

  signal moved(real value)
  signal released(real value)
  signal toggled()
  signal pointed()

  implicitHeight: Style.space(76)
  radius: Style.space(12)
  color: "transparent"
  borderSpec: Border.flat(Util.alpha(Commons.Color.accent, hasCursor ? 0.8 : 0), hasCursor ? 1 : 0)

  HoverHandler {
    onHoveredChanged: if (hovered) root.pointed()
  }

  Column {
    anchors.fill: parent
    anchors.margins: Style.space(12)
    spacing: Style.space(7)

    Item {
      width: parent.width
      height: Style.space(24)

      Button {
        id: iconButton
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(24)
        height: width
        iconText: root.icon
        iconSize: Style.font.heading
        horizontalPadding: 0
        verticalPadding: 0
        enabled: root.available && root.canToggle
        visible: root.canToggle
        tooltipText: root.toggleHint
        onClicked: root.toggled()
      }

      Text {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(24)
        visible: !root.canToggle
        textFormat: Text.PlainText
        text: root.icon
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.heading
      }

      Text {
        anchors.left: iconButton.right
        anchors.leftMargin: Style.space(7)
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.title
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        font.bold: true
      }

      Text {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.available ? root.reading : Commons.I18n.t("common.unavailable")
        color: Commons.Color.foreground
        opacity: 0.65
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
    }

    PanelSlider {
      width: parent.width
      bar: root.bar
      value: root.value
      maximum: root.maximum
      step: root.step
      enabled: root.available
      opacity: enabled ? 1 : 0.35
      fillColor: Commons.Color.foreground
      knobColor: Commons.Color.foreground
      trackColor: Util.alpha(Commons.Color.foreground, 0.15)
      onMoved: function(value) { root.moved(value) }
      onReleased: function(value) { root.released(value) }
      onRightClicked: if (root.canToggle) root.toggled()
    }
  }
}
