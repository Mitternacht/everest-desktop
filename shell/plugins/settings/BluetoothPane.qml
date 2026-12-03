import QtQuick
import Quickshell
import Quickshell.Bluetooth
import qs.Commons as Commons
import qs.Ui
import "../panels/bluetooth/Model.js" as BluetoothModel

// Bluetooth through Quickshell's adapter state and omarchy-bluetooth, which
// owns pairing and the persistent power switch.
SettingsPage {
  id: pane

  readonly property var adapter: Bluetooth.defaultAdapter
  readonly property bool powered: !!adapter && adapter.enabled
  property bool searching: false
  property var pending: ({})

  // Plain rows, not live device objects: BlueZ can drop a device while a
  // delegate still holds it.
  readonly property var groups: {
    var lists = BluetoothModel.deviceLists(Bluetooth.devices ? Bluetooth.devices.values : [])
    function rows(list) {
      return list.map(function(device) {
        return {
          address: String(device.address || ""),
          name: String(device.name || device.deviceName || device.address || ""),
          connected: !!device.connected,
          battery: device.batteryAvailable ? Math.round(device.battery * 100) : -1
        }
      })
    }
    return { mine: rows(lists.connected).concat(rows(lists.known)), nearby: rows(lists.discovered) }
  }

  function act(address, action) {
    var next = BluetoothModel.cloneMap(pending)
    next[address] = action
    pending = next
    pendingTimeout.restart()
    Quickshell.execDetached(["omarchy-bluetooth", action, "--", address])
  }

  function search(on) {
    searching = on
    if (adapter) adapter.discovering = on
  }

  onGroupsChanged: {
    var next = {}
    var all = groups.mine.concat(groups.nearby)
    for (var i = 0; i < all.length; i++) {
      var action = pending[all[i].address]
      var done = action === "disconnect" ? !all[i].connected : all[i].connected
      if (action && !done) next[all[i].address] = action
    }
    if (Object.keys(next).length !== Object.keys(pending).length) pending = next
  }

  // Only the scan this pane started is stopped with it.
  Component.onDestruction: if (searching && adapter) adapter.discovering = false

  Timer {
    id: pendingTimeout
    interval: 30000
    onTriggered: pane.pending = ({})
  }

  SettingsGroup {
    SettingsRow {
      label: Commons.I18n.t("settings.pane.bluetooth")
      description: !pane.adapter ? Commons.I18n.t("settings.bluetooth.unavailable")
        : pane.powered ? Commons.I18n.t("settings.on") : Commons.I18n.t("settings.off")

      SettingsSwitch {
        checked: pane.powered
        interactive: !!pane.adapter
        onToggled: Quickshell.execDetached(["omarchy-bluetooth", pane.powered ? "off" : "on"])
      }
    }
  }

  SettingsGroup {
    visible: pane.powered
    heading: Commons.I18n.t("settings.bluetooth.myDevices")
    note: pane.groups.mine.length === 0 ? Commons.I18n.t("settings.bluetooth.noDevices") : ""

    Repeater {
      model: pane.groups.mine

      SettingsRow {
        id: deviceRow
        required property var modelData
        readonly property string busy: pane.pending[modelData.address] || ""

        glyph: String.fromCodePoint(0xF00AF)
        label: modelData.name
        selected: modelData.connected
        description: busy === "disconnect" ? Commons.I18n.t("settings.bluetooth.disconnecting")
          : busy === "forget" ? Commons.I18n.t("settings.bluetooth.forgetting")
          : busy ? Commons.I18n.t("settings.bluetooth.connecting")
          : !modelData.connected ? Commons.I18n.t("settings.bluetooth.notConnected")
          : modelData.battery >= 0 ? Commons.I18n.t("settings.bluetooth.connectedBattery").arg(Commons.I18n.formatNumber(modelData.battery))
          : Commons.I18n.t("settings.connected")

        Button {
          text: deviceRow.modelData.connected ? Commons.I18n.t("settings.disconnect") : Commons.I18n.t("settings.connect")
          bordered: true
          focusable: true
          onClicked: pane.act(deviceRow.modelData.address, deviceRow.modelData.connected ? "disconnect" : "connect")
        }

        Button {
          text: Commons.I18n.t("settings.forget")
          bordered: true
          focusable: true
          onClicked: pane.act(deviceRow.modelData.address, "forget")
        }
      }
    }
  }

  SettingsGroup {
    visible: pane.powered
    heading: Commons.I18n.t("settings.bluetooth.nearby")

    SettingsRow {
      label: Commons.I18n.t("settings.bluetooth.search")
      description: pane.searching ? Commons.I18n.t("settings.bluetooth.searching") : ""

      SettingsSwitch {
        checked: pane.searching
        onToggled: pane.search(!pane.searching)
      }
    }

    Repeater {
      model: pane.searching ? pane.groups.nearby : []

      SettingsRow {
        id: nearbyRow
        required property var modelData

        glyph: String.fromCodePoint(0xF00AF)
        label: modelData.name
        description: pane.pending[modelData.address] ? Commons.I18n.t("settings.bluetooth.connecting") : ""

        Button {
          text: Commons.I18n.t("settings.bluetooth.pair")
          bordered: true
          focusable: true
          onClicked: pane.act(nearbyRow.modelData.address, "pair")
        }
      }
    }
  }
}
