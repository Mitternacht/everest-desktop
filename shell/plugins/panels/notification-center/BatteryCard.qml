import QtQuick
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import "../power/Model.js" as PowerModel

// The battery as the power panel reads it: UPower's display device, its
// glyph, its charge and whether it is charging.
TodayCard {
  id: root

  readonly property var device: UPower.displayDevice
  readonly property bool present: !!(device && device.isPresent)
  readonly property var states: ({
    Charging: UPowerDeviceState.Charging,
    Discharging: UPowerDeviceState.Discharging,
    FullyCharged: UPowerDeviceState.FullyCharged,
    PendingCharge: UPowerDeviceState.PendingCharge
  })
  readonly property real fraction: PowerModel.batteryFraction(device)
  readonly property string glyph: PowerModel.batteryIcon(device, UPower.onBattery, states, true, "")
  readonly property string mode: PowerModel.modeLabel(device, UPower.onBattery, states, Commons.I18n.t, true, "")
  readonly property bool low: present && UPower.onBattery && fraction <= 0.2

  title: Commons.I18n.t("notificationCenter.battery")

  Column {
    width: parent.width
    spacing: Style.space(6)

    Row {
      spacing: Style.space(8)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.glyph
        color: root.low ? Style.legibleInk(Commons.Color.urgent, Commons.Color.foreground, root.glass) : Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.displayLarge
        font.letterSpacing: Style.tracking(Style.font.displayLarge)
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: Commons.I18n.formatNumber(Math.round(root.fraction * 100)) + "%"
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.displayLarge
        font.letterSpacing: Style.tracking(Style.font.displayLarge)
        font.weight: Font.Light
      }
    }

    Rectangle {
      width: parent.width
      height: Style.space(5)
      radius: height / 2
      color: Util.alpha(Commons.Color.foreground, 0.12)

      Rectangle {
        width: Math.max(parent.height, parent.width * root.fraction)
        height: parent.height
        radius: parent.radius
        color: root.low ? Commons.Color.urgent : Commons.Color.pick("glass.active", Commons.Color.accent)
      }
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: root.mode
      color: Commons.Color.foreground
      opacity: root.secondary(0.65)
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.letterSpacing: Style.tracking(Style.font.caption)
      elide: Text.ElideRight
    }
  }
}
