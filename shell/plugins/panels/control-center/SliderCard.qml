import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A Control Center slider module: title and reading over a capsule slider.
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
  color: Util.alpha(Commons.Color.foreground, root.glass ? 0.04 : 0.07)
  borderSpec: root.hasCursor ? Border.flat(Util.alpha(Commons.Color.accent, 0.8), 1) : Border.none()

  HoverHandler {
    onHoveredChanged: if (hovered) root.pointed()
  }

  Column {
    anchors.fill: parent
    anchors.margins: Style.space(14)
    spacing: Style.space(10)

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

    CapsuleSlider {
      width: parent.width
      icon: root.icon
      value: root.value
      maximum: root.maximum
      step: root.step
      canToggle: root.canToggle && root.available
      enabled: root.available
      opacity: enabled ? 1 : 0.45
      onMoved: function(value) { root.moved(value) }
      onReleased: function(value) { root.released(value) }
      onToggled: root.toggled()
      onRightClicked: if (root.canToggle) root.toggled()
    }
  }
}
