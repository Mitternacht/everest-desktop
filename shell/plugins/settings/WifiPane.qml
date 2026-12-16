import QtQuick
import Quickshell.Networking
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "PaneModel.js" as Model
import "../panels/network/Model.js" as NetworkModel

// Wi-Fi through omarchy-network-wifi, which owns the NetworkManager profiles.
SettingsPage {
  id: pane

  property var status: ({})
  property var networks: []
  property string openSsid: ""
  property string busySsid: ""
  property string failedSsid: ""
  property string failure: ""
  property string forgetSsid: ""
  // What has been typed for the open network, kept here because a scan landing
  // mid-way rebuilds the rows.
  property string typedPassword: ""
  property string typedIdentity: ""

  onOpenSsidChanged: {
    typedPassword = ""
    typedIdentity = ""
  }

  readonly property bool available: status.available === true
  readonly property bool radioOn: status.radio === "on"

  function refresh(rescan) {
    statusRead.refresh()
    if (rescan) scanRead.refresh()
    else listRead.refresh()
  }

  function connect(network, password, identity) {
    if (queue.busy) return
    busySsid = network.ssid
    failedSsid = ""
    var command = ["omarchy-network-wifi", "connect"]
    if (password) command.push("--password-stdin")
    if (identity) command.push("--identity", identity)
    command.push("--", network.ssid)
    queue.run(command, password)
  }

  function choose(network) {
    if (network.connected) return
    if (Model.needsPassword(network)) {
      openSsid = openSsid === network.ssid ? "" : network.ssid
    } else {
      connect(network, "", "")
    }
  }

  CommandRead {
    id: statusRead
    command: ["omarchy-network-wifi", "status", "--json"]
    onRead: function(text) { pane.status = Model.parseJson(text, {}) }
  }

  CommandRead {
    id: listRead
    command: ["omarchy-network-wifi", "list", "--json"]
    onRead: function(text) { pane.networks = Model.sortNetworks(Model.parseJson(text, [])) }
  }

  CommandRead {
    id: scanRead
    autostart: false
    command: ["omarchy-network-wifi", "list", "--rescan", "--json"]
    onRead: function(text) { pane.networks = Model.sortNetworks(Model.parseJson(text, [])) }
  }

  Component.onCompleted: scanRead.refresh()

  CommandQueue {
    id: queue
    onFinished: function(command, code, error) {
      var ssid = pane.busySsid
      pane.busySsid = ""
      if (code === 0) {
        if (pane.openSsid === ssid) pane.openSsid = ""
      } else if (ssid) {
        pane.failedSsid = ssid
        pane.openSsid = ssid
        pane.failure = error.split("\n").pop()
      }
      pane.refresh(false)
    }
  }

  Connections {
    target: Networking
    function onConnectivityChanged() { pane.refresh(false) }
    function onWifiEnabledChanged() { pane.refresh(false) }
  }

  SettingsGroup {
    SettingsRow {
      label: Commons.I18n.t("settings.pane.wifi")
      description: !statusRead.loaded ? ""
        : !pane.available ? Commons.I18n.t("settings.wifi.unavailable")
        : !pane.radioOn ? Commons.I18n.t("settings.off")
        : pane.status.connected ? Commons.I18n.t("settings.wifi.connectedTo").arg(pane.status.ssid)
        : Commons.I18n.t("settings.wifi.notConnected")

      SettingsSwitch {
        checked: pane.radioOn
        interactive: pane.available
        busy: queue.busy
        onToggled: queue.run(["omarchy-network-wifi", pane.radioOn ? "off" : "on"])
      }
    }

    SettingsRow {
      visible: pane.status.connected === true && !!pane.status.ip
      label: Commons.I18n.t("settings.wifi.address")

      Text {
        textFormat: Text.PlainText
        text: String(pane.status.ip || "")
        color: Style.secondaryInk(Commons.Color.foreground)
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }
    }
  }

  SettingsGroup {
    visible: pane.available && pane.radioOn
    heading: Commons.I18n.t("settings.wifi.networks")
    note: scanRead.busy ? Commons.I18n.t("settings.wifi.scanning")
      : listRead.loaded && pane.networks.length === 0 ? Commons.I18n.t("settings.wifi.noNetworks") : ""

    Repeater {
      model: pane.networks

      SettingsRow {
        id: networkRow
        required property var modelData
        readonly property bool expanded: pane.openSsid === modelData.ssid
        readonly property bool enterprise: Model.needsIdentity(modelData)

        glyph: NetworkModel.wifiIconFor(modelData.signal)
        label: modelData.ssid
        selected: modelData.connected === true
        clickable: !modelData.connected
        description: pane.busySsid === modelData.ssid ? Commons.I18n.t("settings.wifi.connecting")
          : modelData.connected ? Commons.I18n.t("settings.connected")
          : modelData.known ? Commons.I18n.t("settings.wifi.saved")
          : Model.isOpen(modelData) ? Commons.I18n.t("settings.wifi.open") : String(modelData.security)
        onClicked: pane.choose(modelData)

        Button {
          visible: networkRow.modelData.connected === true
          text: Commons.I18n.t("settings.disconnect")
          bordered: true
          focusable: true
          onClicked: queue.run(["omarchy-network-wifi", "disconnect"])
        }

        Button {
          visible: NetworkModel.canForgetNetwork(networkRow.modelData) && pane.forgetSsid !== networkRow.modelData.ssid
          text: Commons.I18n.t("settings.forget")
          bordered: true
          focusable: true
          onClicked: pane.forgetSsid = networkRow.modelData.ssid
        }

        below: [
          SettingsConfirm {
            visible: pane.forgetSsid === networkRow.modelData.ssid
            question: Commons.I18n.t("settings.wifi.forgetQuestion").arg(networkRow.modelData.ssid)
            action: Commons.I18n.t("settings.forget")
            onCanceled: {
              pane.forgetSsid = ""
              pane.forceActiveFocus()
            }
            onAccepted: {
              pane.forgetSsid = ""
              queue.run(Model.forgetNetworkCommand(networkRow.modelData.ssid))
            }
          },
          Text {
            textFormat: Text.PlainText
            visible: pane.failedSsid === networkRow.modelData.ssid
            width: parent.width
            text: pane.failure || Commons.I18n.t("settings.wifi.failed")
            color: Style.legibleInk(Commons.Color.urgent, Commons.Color.foreground, false)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          },
          TextField {
            id: identityField
            visible: networkRow.expanded && networkRow.enterprise
            width: parent.width
            placeholderText: Commons.I18n.t("settings.wifi.username")
            Component.onCompleted: if (networkRow.expanded) text = pane.typedIdentity
            onTextEdited: pane.typedIdentity = text
            // Escape leaves the field, not the window.
            Keys.onEscapePressed: {
              pane.openSsid = ""
              pane.forceActiveFocus()
            }
          },
          Row {
            visible: networkRow.expanded
            spacing: Style.space(8)

            TextField {
              id: passwordField
              width: networkRow.width - networkRow.inset * 2 - joinButton.width - Style.space(8)
              password: true
              placeholderText: Commons.I18n.t("settings.wifi.password")
              onVisibleChanged: if (visible) forceActiveFocus(); else text = ""
              Component.onCompleted: if (networkRow.expanded) {
                text = pane.typedPassword
                forceActiveFocus()
              }
              onTextEdited: pane.typedPassword = text
              Keys.onEscapePressed: {
              pane.openSsid = ""
              pane.forceActiveFocus()
            }
              onAccepted: joinButton.clicked()
            }

            Button {
              id: joinButton
              text: Commons.I18n.t("settings.wifi.join")
              bordered: true
              focusable: true
              onClicked: if (passwordField.text.length > 0)
                pane.connect(networkRow.modelData, passwordField.text, networkRow.enterprise ? identityField.text : "")
            }
          }
        ]
      }
    }
  }

  Button {
    visible: pane.available && pane.radioOn
    anchors.right: parent.right
    text: Commons.I18n.t("settings.wifi.scan")
    bordered: true
    focusable: true
    onClicked: pane.refresh(true)
  }
}
