import QtQuick
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../panels/power/Model.js" as PowerModel
import "PaneModel.js" as Model

// Charge from UPower, power profiles and the charge limit through the commands
// the power panel uses, and Low Power Mode where that command exists.
SettingsPage {
  id: pane

  property var profiles: []
  property string activeProfile: ""
  property var limit: ({})
  property string lowPower: ""

  readonly property var battery: UPower.displayDevice
  readonly property bool hasBattery: !!battery && battery.isPresent && battery.isLaptopBattery
  readonly property bool discharging: UPower.onBattery
  // omarchy-battery-limit tells the battery service whenever it changes the limit.
  readonly property var batteryService: shell ? shell.firstPartyServiceFor("omarchy.battery") : null

  function profileLabel(name) {
    if (name === "power-saver") return Commons.I18n.t("settings.battery.powerSaver")
    if (name === "balanced") return Commons.I18n.t("settings.battery.balanced")
    if (name === "performance") return Commons.I18n.t("settings.battery.performance")
    return name
  }

  function refresh() {
    profileRead.refresh()
    limitRead.refresh()
    lowPowerRead.refresh()
  }

  CommandRead {
    id: profileRead
    command: ["omarchy-powerprofiles-list", "--active-state"]
    onRead: function(text) {
      var parsed = PowerModel.parseProfiles(text, 0)
      pane.profiles = parsed.profiles
      pane.activeProfile = parsed.activeProfile
    }
  }

  CommandRead {
    id: limitRead
    command: ["omarchy-battery-limit", "status", "--shell"]
    onRead: function(text) { pane.limit = PowerModel.parseKeyValue(text) }
  }

  CommandRead {
    id: lowPowerRead
    command: ["bash", "-c", "command -v omarchy-toggle-low-power >/dev/null && omarchy-toggle-low-power status"]
    onRead: function(text) { pane.lowPower = text.trim() }
  }

  CommandQueue {
    id: queue
    onFinished: pane.refresh()
  }

  Connections {
    target: UPower
    function onOnBatteryChanged() { pane.refresh() }
  }

  Connections {
    target: pane.batteryService
    function onChargeLimitSignalsChanged() { limitRead.refresh() }
  }

  Connections {
    target: pane.battery
    function onStateChanged() { limitRead.refresh() }
  }

  Connections {
    target: PowerProfiles
    function onProfileChanged() { pane.refresh() }
  }

  SettingsGroup {
    SettingsRow {
      label: pane.hasBattery ? Commons.I18n.t("settings.pane.battery") : Commons.I18n.t("settings.battery.none")
      description: pane.discharging ? Commons.I18n.t("settings.battery.onBattery") : Commons.I18n.t("settings.battery.onPower")

      Text {
        textFormat: Text.PlainText
        visible: pane.hasBattery
        text: pane.hasBattery ? Commons.I18n.t("settings.battery.percent").arg(Commons.I18n.formatNumber(Math.round(pane.battery.percentage * 100))) : ""
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.title
        font.weight: Font.DemiBold
      }
    }
  }

  SettingsGroup {
    visible: pane.lowPower !== "" || pane.profiles.length > 0

    SettingsRow {
      visible: pane.lowPower !== ""
      label: Commons.I18n.t("settings.battery.lowPower")

      SettingsSwitch {
        checked: pane.lowPower === "on"
        busy: queue.busy
        onToggled: queue.run(["omarchy-toggle-low-power", pane.lowPower === "on" ? "off" : "on"])
      }
    }

    SettingsRow {
      visible: pane.profiles.length > 0
      label: Commons.I18n.t("settings.battery.profile")
      description: pane.discharging ? Commons.I18n.t("settings.battery.profileBattery") : Commons.I18n.t("settings.battery.profilePower")

      ButtonGroup {
        options: pane.profiles.map(function(name) { return { value: name, label: pane.profileLabel(name) } })
        value: pane.activeProfile
        onChanged: function(value) { queue.run(["omarchy-powerprofiles-set", pane.discharging ? "battery" : "ac", value]) }
      }
    }
  }

  SettingsGroup {
    visible: limitRead.loaded
    note: pane.limit.supported === "1" ? "" : Commons.I18n.t("settings.battery.limitUnsupported")

    SettingsRow {
      visible: pane.limit.supported === "1"
      label: Commons.I18n.t("settings.battery.limit")
      description: pane.limit.state === "once" ? Commons.I18n.t("settings.battery.toppingUp") : Commons.I18n.t("settings.battery.limitHint")

      SettingsSwitch {
        checked: Model.chargeLimitOn(pane.limit.state)
        busy: queue.busy
        onToggled: queue.run(["omarchy-battery-limit", Model.chargeLimitRequest(pane.limit.state)])
      }
    }
  }
}
