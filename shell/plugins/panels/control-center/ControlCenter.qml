import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Bluetooth
import Quickshell.Services.UPower
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../power/Model.js" as PowerModel

Panel {
  id: root
  moduleName: "everest.control-center"
  ipcTarget: "everest.control-center"
  // The near-clear card stands on glass the compositor draws behind it. With
  // blur off (Low Power Mode) nothing is drawn there, so the panel keeps the
  // solid card it has with animations off rather than text on bare desktop.
  readonly property bool opticalMaterial: Style.glassDrawn && !!bar && !!bar.shell && !!bar.shell.shellConfig && !!bar.shell.shellConfig.materials && bar.shell.shellConfig.materials.layerGeometry === true

  // Liquid glass: every module is a piece of glass of its own, and the panel
  // opens as one drop that parts into them. The drop is the panel's bead under
  // the bar icon. Each piece pours out of it on a spring of its own
  // (ModuleGlass), the near ones ahead of the far ones, and while they are on
  // their way the merge distance holds them together as one body. Every piece
  // runs past its place, swelling over the next one, and as it draws back the
  // seam between the two opens: the neck across it stretches, thins and
  // snaps, one seam after another, because the pieces wobble out of step. On
  // the way out the content fades and the pieces drain into the bead as one
  // body again, without a wobble. What stands on a module shows once its
  // glass has landed and never moves with it.
  //
  // The widest gap between two modules. Two pieces stay joined by a neck only
  // while the merge distance is more than twice the gap between them.
  readonly property real glassGap: Style.space(10)
  // The merge distance while the body is on its way: one drop whatever the
  // gaps. Once the pieces have landed: enough to hold a neck across a seam
  // until it has opened most of the way, and not enough to keep one at rest.
  // And at rest.
  readonly property real glassMergeFused: 6 * glassGap
  readonly property real glassMergeNecks: 1.7 * glassGap
  readonly property real glassMergeRest: 0
  // What a module keeps of its own fill on the glass. ControlTile and
  // SliderCard hold theirs, with the tile's hover and pressed steps.
  readonly property color glassFill: Util.alpha(Commons.Color.foreground, 0.04)

  // The merge distance rides a clock of its own, slow and without a wobble,
  // so no seam opens while a piece still moves fast: the body lets go of its
  // drop shape over the first part of the clock, holds the necks through the
  // middle, and calms over the last. On the bead there is nothing to merge.
  LiquidSpring {
    id: glassCalm
    target: panel.pourTarget
    enabled: panel.pourLive
    pull: 1.3
    damping: 0.29
    // Back at once: the pieces are one body again by the time they move.
    pullBack: 30
    dampingBack: 0.9
  }
  function glassEase(value, from, to) {
    var s = Math.max(0, Math.min(1, (value - from) / (to - from)))
    return s * s * (3 - 2 * s)
  }
  readonly property real glassMerge: glassMergeRest + Math.max(0, Math.min(1, panel.pour / 0.3))
    * ((glassMergeFused - glassMergeNecks) * (1 - glassEase(glassCalm.value, 0.15, 0.6))
       + (glassMergeNecks - glassMergeRest) * (1 - glassEase(glassCalm.value, 0.82, 0.94)))

  readonly property var idleService: bar?.shell?.firstPartyServiceFor("omarchy.idle")
  readonly property var nightlightService: bar?.shell?.firstPartyServiceFor("omarchy.nightlight")
  readonly property var notificationService: bar?.shell?.firstPartyServiceFor("omarchy.notifications")
  readonly property var batteryService: bar?.shell?.firstPartyServiceFor("omarchy.battery")

  // Reuse the existing device resolution, DSP volume routing, serialized
  // writes and hardware availability. A lazy adapter covers layouts that
  // remove the separate Audio or Display icon after enabling this widget.
  readonly property var primaryAudioPanel: bar && bar.findPanelWidget ? bar.findPanelWidget("omarchy.audio") : null
  readonly property var primaryMonitorPanel: bar && bar.findPanelWidget ? bar.findPanelWidget("omarchy.monitor") : null
  readonly property var audioPanel: primaryAudioPanel || audioAdapter.item
  readonly property var monitorPanel: primaryMonitorPanel || monitorAdapter.item
  property bool adaptersReady: false

  Loader {
    id: audioAdapter
    active: root.adaptersReady && !root.primaryAudioPanel
    visible: false
    // A URL load keeps the existing panel's inline component types local to
    // its own document. Importing the directory with an alias breaks those
    // inline types on Qt 6.12 even when this fallback is never instantiated.
    source: Qt.resolvedUrl("../audio/Panel.qml")
    onLoaded: {
      item.bar = Qt.binding(function() { return root.bar })
      item.manageIpc = false
      item.visible = false
    }
  }

  Loader {
    id: monitorAdapter
    active: root.adaptersReady && !root.primaryMonitorPanel
    visible: false
    source: Qt.resolvedUrl("../monitor/Panel.qml")
    onLoaded: {
      item.bar = Qt.binding(function() { return root.bar })
      item.visible = false
      if (root.opened) item.refresh()
    }
  }

  Component.onCompleted: Qt.callLater(function() { root.adaptersReady = true })

  readonly property var devices: Networking.devices ? Networking.devices.values : []
  readonly property var wifiDevice: {
    var fallback = null
    for (var i = 0; i < devices.length; i++) {
      if (!devices[i] || devices[i].type !== DeviceType.Wifi) continue
      if (devices[i].connected) return devices[i]
      if (!fallback) fallback = devices[i]
    }
    return fallback
  }
  readonly property bool wifiAvailable: Networking.backend === NetworkBackendType.NetworkManager && !!wifiDevice
  readonly property string wifiStatus: {
    if (!wifiAvailable) return Commons.I18n.t("network.noWifiAdapter")
    if (!Networking.wifiEnabled) return Commons.I18n.t("common.off")
    var networks = wifiDevice.networks ? wifiDevice.networks.values : []
    for (var i = 0; i < networks.length; i++) {
      if (networks[i] && networks[i].connected) return networks[i].ssid || Commons.I18n.t("network.connected")
    }
    return Commons.I18n.t("network.noConnection")
  }
  readonly property var bluetoothAdapter: Bluetooth.defaultAdapter
  readonly property string bluetoothStatus: {
    if (!bluetoothAdapter) return Commons.I18n.t("bluetooth.noAdapter")
    if (!bluetoothAdapter.enabled) return Commons.I18n.t("common.off")
    var devices = Bluetooth.devices ? Bluetooth.devices.values : []
    var connected = []
    for (var i = 0; i < devices.length; i++) {
      if (devices[i] && devices[i].connected) connected.push(devices[i].name || devices[i].deviceName || Commons.I18n.t("bluetooth.device"))
    }
    return connected.length > 0 ? connected.join(", ") : Commons.I18n.t("common.on")
  }

  readonly property bool outputAvailable: !!audioPanel && audioPanel.hasOutput
  readonly property real outputVolume: outputAvailable ? audioPanel.outputVolume : 0
  readonly property bool outputMuted: outputAvailable && audioPanel.outputMuted
  readonly property bool brightnessAvailable: !!monitorPanel && monitorPanel.brightnessAvailable
  readonly property int brightness: brightnessAvailable ? monitorPanel.brightnessPercent : 0
  property int pendingBrightness: 0
  property string pendingBrightnessMonitor: ""

  function previewBrightness(value) {
    if (!brightnessAvailable) return
    root.pendingBrightness = Math.max(0, Math.min(100, Math.round(value)))
    root.pendingBrightnessMonitor = monitorPanel.focusedMonitor
    monitorPanel.showBrightness(pendingBrightnessMonitor, pendingBrightness)
    brightnessWrite.restart()
  }

  function commitBrightness(value) {
    brightnessWrite.stop()
    if (brightnessAvailable) monitorPanel.setDisplayBrightness(pendingBrightnessMonitor || monitorPanel.focusedMonitor, value)
    pendingBrightnessMonitor = ""
  }

  Timer {
    id: brightnessWrite
    interval: 180
    onTriggered: root.commitBrightness(root.pendingBrightness)
  }

  property var profiles: []
  property string profileReadback: ""
  readonly property string activeProfile: batteryService && batteryService.activePowerProfile
    ? batteryService.activePowerProfile : profileReadback
  property int profileIndex: 0

  function refreshProfiles() {
    if (!profilesProc.running) profilesProc.running = true
  }

  function setProfile(profile) {
    if (profiles.indexOf(profile) < 0 || profileWrite.running) return
    profileWrite.command = ["omarchy-powerprofiles-set", UPower.onBattery ? "battery" : "ac", profile]
    profileWrite.running = true
  }

  Process {
    id: profilesProc
    command: ["omarchy-powerprofiles-list", "--active-state"]
    stdout: StdioCollector {
      onStreamFinished: {
        var parsed = PowerModel.parseProfiles(text, root.profileIndex)
        root.profiles = parsed.profiles
        root.profileReadback = parsed.activeProfile
        var current = root.profiles.indexOf(root.activeProfile)
        root.profileIndex = current >= 0 ? current : parsed.profileIndex
      }
    }
  }

  Process {
    id: profileWrite
    onExited: root.refreshProfiles()
  }

  property bool lowPower: false

  function toggleLowPower() {
    if (lowPowerWrite.running) return
    lowPowerWrite.command = ["omarchy-toggle-low-power", lowPower ? "off" : "on"]
    lowPowerWrite.running = true
  }

  Process {
    id: lowPowerRead
    command: ["omarchy-toggle-low-power", "status"]
    stdout: StdioCollector {
      onStreamFinished: root.lowPower = text.trim() === "on"
    }
  }

  Process {
    id: lowPowerWrite
    onExited: {
      lowPowerRead.running = true
      root.refreshProfiles()
    }
  }

  Connections {
    target: UPower
    function onOnBatteryChanged() { if (root.opened) root.refreshProfiles() }
  }

  property bool cursorActive: false
  property int cursorIndex: 0

  function pointAt(index) { cursorActive = true; cursorIndex = index }

  function moveCursor(dx, dy) {
    if (!cursorActive) { pointAt(0); return }
    if (dx !== 0 && cursorIndex === 5 && outputAvailable) {
      audioPanel.setOutputVolume(outputVolume + dx * 0.05)
    } else if (dx !== 0 && cursorIndex === 6 && brightnessAvailable) {
      commitBrightness(brightness + dx * 5)
    } else if (dx !== 0 && cursorIndex === 7 && profiles.length > 0) {
      profileIndex = Math.max(0, Math.min(profiles.length - 1, profileIndex + dx))
    } else {
      cursorIndex = Math.max(0, Math.min(9, cursorIndex + (dy !== 0 ? dy : dx)))
    }
  }

  function toggleBluetooth() {
    if (bluetoothAdapter) Quickshell.execDetached(["omarchy-bluetooth-power", bluetoothAdapter.enabled ? "off" : "on"])
  }

  function activateCursor() {
    if (!cursorActive) { pointAt(0); return }
    if (cursorIndex === 0 && wifiAvailable) Networking.wifiEnabled = !Networking.wifiEnabled
    else if (cursorIndex === 1) toggleBluetooth()
    else if (cursorIndex === 2 && nightlightService) nightlightService.toggle()
    else if (cursorIndex === 3 && idleService) idleService.setIdleEnabled(idleService.stayAwake)
    else if (cursorIndex === 4 && notificationService) notificationService.setDoNotDisturb(!notificationService.doNotDisturb)
    else if (cursorIndex === 5 && outputAvailable) audioPanel.toggleOutputMute()
    else if (cursorIndex === 7 && profiles.length > 0) setProfile(profiles[profileIndex])
    else if (cursorIndex === 8) toggleLowPower()
    else if (cursorIndex === 9) showNotifications()
  }

  function showDetails(id) {
    if (!bar || !bar.shell || !bar.findPanelWidget(id)) return
    close()
    bar.shell.summon(id, "{}")
  }

  function showNotifications() {
    if (!notificationService) return
    close()
    notificationService.replayHistory()
  }

  onOpenedChanged: {
    if (!opened) return
    cursorActive = false
    cursorIndex = 0
    if (monitorPanel) monitorPanel.refresh()
    if (nightlightService) nightlightService.refresh()
    refreshProfiles()
    if (!lowPowerWrite.running) lowPowerRead.running = true
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    tooltipText: Commons.I18n.t("controlCenter.title")
    onPressed: root.toggle()
    symbol: "settings-2"
    iconComponent: Item {
      implicitWidth: 20
      implicitHeight: 20
      Rectangle { x: 1; y: 5; width: 18; height: 2; radius: 1; color: root.barForeground }
      Rectangle { x: 1; y: 13; width: 18; height: 2; radius: 1; color: root.barForeground }
      Rectangle { x: 5; y: 2; width: 5; height: 8; radius: 2.5; color: root.barForeground }
      Rectangle { x: 12; y: 10; width: 5; height: 8; radius: 2.5; color: root.barForeground }
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(360))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)
    cardBackground: Util.alpha(Commons.Color.pick("glass.tint", Commons.Color.background), root.opticalMaterial ? Commons.Color.pickAlpha("glass.panel-alpha", 0.86) : 0.92)
    cardRadius: Style.space(26)
    materialRim: root.opticalMaterial
    borderSpec: root.opticalMaterial ? Border.none() : Border.flat(Util.alpha(Commons.Color.foreground, 0.09), 1)
    padding: Style.space(14)
    // On liquid glass the modules are the glass (`glassGroup` in the content),
    // and the card behind them steps aside.
    contentMaterial: true
    WlrLayershell.namespace: "everest-control-center"

    content: PanelKeyCatcher {
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      onMoveRequested: function(dx, dy) { root.moveCursor(dx, dy) }
      onActivateRequested: root.activateCursor()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.moveCursor(0, direction) }

      Column {
        id: column
        width: parent.width
        spacing: Style.space(10)

        // The heading has no module under it. On liquid glass, where the card
        // behind everything is gone, it sits on a capsule of glass that hugs
        // it; below that it is the bare row it always was.
        Rectangle {
          id: heading
          readonly property real padX: glassGroup.liquid ? Style.space(14) : 0
          readonly property real padY: glassGroup.liquid ? Style.space(8) : 0
          width: headingRow.width + padX * 2
          height: headingRow.height + padY * 2
          radius: glassGroup.liquid ? height / 2 : 0
          color: glassGroup.liquid ? root.glassFill : "transparent"
          opacity: headingGlass.reveal

          Row {
            id: headingRow
            x: heading.padX
            y: heading.padY
            spacing: Style.space(10)
            bottomPadding: glassGroup.liquid ? 0 : Style.space(4)

            MountainMark {
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(20)
              height: width
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              text: Commons.I18n.t("controlCenter.heading")
              textFormat: Text.PlainText
              color: Commons.Color.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.title
              font.letterSpacing: Style.tracking(Style.font.title)
              font.weight: Font.DemiBold
            }
          }
        }

        Row {
          width: parent.width
          spacing: Style.space(10)
          ControlTile {
            id: wifiTile
            glass: glassGroup.liquid
            reveal: wifiGlass.reveal
            width: (parent.width - parent.spacing) / 2
            title: Commons.I18n.t("network.wifiTitle")
            subtitle: root.wifiStatus
            icon: "󰤨"
            available: root.wifiAvailable
            checked: root.wifiAvailable && Networking.wifiEnabled
            hasCursor: root.cursorActive && root.cursorIndex === 0
            onPointed: root.pointAt(0)
            onTriggered: Networking.wifiEnabled = !Networking.wifiEnabled
            onDetailRequested: root.showDetails("omarchy.network")
          }
          ControlTile {
            id: bluetoothTile
            glass: glassGroup.liquid
            reveal: bluetoothGlass.reveal
            width: (parent.width - parent.spacing) / 2
            title: Commons.I18n.t("bluetooth.title")
            subtitle: root.bluetoothStatus
            icon: "󰂯"
            available: !!root.bluetoothAdapter
            checked: !!root.bluetoothAdapter && root.bluetoothAdapter.enabled
            hasCursor: root.cursorActive && root.cursorIndex === 1
            onPointed: root.pointAt(1)
            onTriggered: root.toggleBluetooth()
            onDetailRequested: root.showDetails("omarchy.bluetooth")
          }
        }

        Row {
          width: parent.width
          spacing: Style.space(8)
          ControlTile {
            id: nightLightTile
            glass: glassGroup.liquid
            reveal: nightLightGlass.reveal
            width: (parent.width - parent.spacing * 2) / 3
            compact: true
            title: Commons.I18n.t("bar.nightLight")
            subtitle: !root.nightlightService ? Commons.I18n.t("common.unavailable") : Commons.I18n.t(root.nightlightService.enabled ? "common.on" : "common.off")
            icon: "󰔎"
            available: !!root.nightlightService
            checked: !!root.nightlightService && root.nightlightService.enabled
            hasCursor: root.cursorActive && root.cursorIndex === 2
            onPointed: root.pointAt(2)
            onTriggered: root.nightlightService.toggle()
          }
          ControlTile {
            id: stayAwakeTile
            glass: glassGroup.liquid
            reveal: stayAwakeGlass.reveal
            width: (parent.width - parent.spacing * 2) / 3
            compact: true
            title: Commons.I18n.t("bar.stayAwake")
            subtitle: !root.idleService ? Commons.I18n.t("common.unavailable") : Commons.I18n.t(root.idleService.stayAwake ? "common.on" : "common.off")
            icon: ""
            available: !!root.idleService && root.idleService.stayAwakeStateLoaded
            checked: !!root.idleService && root.idleService.stayAwake
            hasCursor: root.cursorActive && root.cursorIndex === 3
            onPointed: root.pointAt(3)
            onTriggered: root.idleService.setIdleEnabled(root.idleService.stayAwake)
          }
          ControlTile {
            id: doNotDisturbTile
            glass: glassGroup.liquid
            reveal: doNotDisturbGlass.reveal
            width: (parent.width - parent.spacing * 2) / 3
            compact: true
            title: Commons.I18n.t("controlCenter.doNotDisturb")
            subtitle: !root.notificationService ? Commons.I18n.t("common.unavailable") : Commons.I18n.t(root.notificationService.doNotDisturb ? "common.on" : "common.off")
            tooltipText: Commons.I18n.t("controlCenter.doNotDisturb")
            icon: "󰂛"
            available: !!root.notificationService
            checked: !!root.notificationService && root.notificationService.doNotDisturb
            hasCursor: root.cursorActive && root.cursorIndex === 4
            onPointed: root.pointAt(4)
            onTriggered: root.notificationService.setDoNotDisturb(!root.notificationService.doNotDisturb)
          }
        }

        SliderCard {
          id: volumeCard
          glass: glassGroup.liquid
          opacity: volumeGlass.reveal
          width: parent.width
          bar: root.bar
          title: Commons.I18n.t("audio.title")
          icon: root.outputMuted ? "" : "󰕾"
          reading: root.outputMuted ? Commons.I18n.t("audio.level.muted") : Commons.I18n.formatNumber(Math.round(root.outputVolume * 100)) + "%"
          value: root.outputVolume
          available: root.outputAvailable
          canToggle: true
          toggleHint: root.outputMuted ? Commons.I18n.t("audio.unmute") : Commons.I18n.t("audio.mute")
          hasCursor: root.cursorActive && root.cursorIndex === 5
          onPointed: root.pointAt(5)
          onMoved: function(value) { if (root.outputAvailable) root.audioPanel.setOutputVolume(value) }
          onToggled: if (root.outputAvailable) root.audioPanel.toggleOutputMute()
        }

        SliderCard {
          id: brightnessCard
          glass: glassGroup.liquid
          opacity: brightnessGlass.reveal
          width: parent.width
          bar: root.bar
          title: Commons.I18n.t("monitor.display")
          icon: "󰃠"
          reading: Commons.I18n.formatNumber(root.brightness) + "%"
          value: root.brightness
          maximum: 100
          step: 5
          available: root.brightnessAvailable
          hasCursor: root.cursorActive && root.cursorIndex === 6
          onPointed: root.pointAt(6)
          onMoved: function(value) { root.previewBrightness(value) }
          onReleased: function(value) { root.commitBrightness(value) }
        }

        BorderSurface {
          id: powerBlock
          width: parent.width
          height: powerColumn.implicitHeight + Style.space(28)
          radius: Style.space(18)
          color: glassGroup.liquid ? root.glassFill : Util.alpha(Commons.Color.foreground, 0.07)
          opacity: powerGlass.reveal
          borderSpec: root.cursorActive && root.cursorIndex === 7 ? Border.flat(Util.alpha(Commons.Color.accent, 0.8), 1) : Border.none()

          Column {
            id: powerColumn
            anchors.fill: parent
            anchors.margins: Style.space(14)
            spacing: Style.space(10)

            Text {
              textFormat: Text.PlainText
              text: Commons.I18n.t("power.powerProfile")
              color: Commons.Color.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.letterSpacing: Style.tracking(Style.font.bodySmall)
              font.weight: Font.DemiBold
            }

            // A segmented capsule: the active profile is a raised pill.
            Rectangle {
              width: parent.width
              height: Style.space(30)
              radius: height / 2
              color: Util.alpha(Commons.Color.foreground, 0.08)
              visible: root.profiles.length > 0

              Row {
                anchors.fill: parent
                anchors.margins: Style.space(2)
                Repeater {
                  model: root.profiles
                  delegate: Rectangle {
                    id: segment
                    required property string modelData
                    required property int index
                    readonly property bool selected: root.activeProfile === modelData
                    readonly property bool cursor: root.cursorActive && root.cursorIndex === 7 && root.profileIndex === index
                    width: parent.width / Math.max(1, root.profiles.length)
                    height: parent.height
                    radius: height / 2
                    color: selected ? Util.alpha("#FFFFFF", 0.18) : segmentMouse.containsMouse ? Util.alpha("#FFFFFF", 0.06) : "transparent"
                    border.width: cursor ? 1 : 0
                    border.color: Util.alpha(Commons.Color.accent, 0.8)

                    Behavior on color {
                      ColorAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
                    }

                    Text {
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: PowerModel.profileLabel(segment.modelData, Commons.I18n.t)
                      color: Commons.Color.foreground
                      // Full ink under the pointer on glass, where the hover
                      // fill lifts the glass behind it.
                      opacity: segment.selected || glassGroup.liquid && segmentMouse.containsMouse ? 1
                        : Style.secondaryOpacity(glassGroup.liquid, 0.7)
                      font.family: Style.font.family
                      font.pixelSize: Style.font.bodySmall
                      font.letterSpacing: Style.tracking(Style.font.bodySmall)
                      font.weight: segment.selected ? Font.DemiBold : Font.Normal
                    }

                    MouseArea {
                      id: segmentMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      enabled: !profileWrite.running
                      cursorShape: Qt.PointingHandCursor
                      onEntered: { root.pointAt(7); root.profileIndex = segment.index }
                      onClicked: root.setProfile(segment.modelData)
                    }
                  }
                }
              }
            }

            Row {
              width: parent.width
              visible: root.profiles.length === 0
              Text {
                text: Commons.I18n.t("common.unavailable")
                textFormat: Text.PlainText
                color: Commons.Color.foreground
                opacity: Style.secondaryOpacity(glassGroup.liquid, 0.5)
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.letterSpacing: Style.tracking(Style.font.bodySmall)
              }
            }
          }
        }

        ControlTile {
          id: lowPowerTile
          glass: glassGroup.liquid
          reveal: lowPowerGlass.reveal
          width: parent.width
          title: Commons.I18n.t("controlCenter.lowPower")
          subtitle: Commons.I18n.t(root.lowPower ? "common.on" : "common.off")
          tooltipText: Commons.I18n.t("controlCenter.lowPowerHint")
          icon: "󰌪"
          checked: root.lowPower
          hasCursor: root.cursorActive && root.cursorIndex === 8
          onPointed: root.pointAt(8)
          onTriggered: root.toggleLowPower()
        }

        Button {
          id: historyButton
          background: glassGroup.liquid ? root.glassFill : "transparent"
          opacity: historyGlass.reveal
          width: parent.width
          text: Commons.I18n.t("controlCenter.notificationHistory")
          iconText: "󰂚"
          radius: Style.space(18)
          enabled: !!root.notificationService
          hasCursor: root.cursorActive && root.cursorIndex === 9
          onHovered: function(hovered) { if (hovered) root.pointAt(9) }
          onClicked: root.showNotifications()
        }
      }

      // The modules as liquid glass: one shape each, in one group so they can
      // flow into each other. It lives and goes with the content, which the
      // panel keeps once built, so it is there through the way out. Below
      // liquid it publishes nothing and the card behind the modules is the
      // glass, as it was. Every shape pours out of the panel's bead onto its
      // module's own rectangle and radius.
      LayerMaterialGroup {
        id: glassGroup
        layerWindow: panel
        shell: panel.materialShell
        active: panel.liquid
        strength: panel.materialProgress
        merge: root.glassMerge

        ModuleGlass { id: headingGlass; host: panel; item: heading; radius: heading.radius; order: 0 }
        ModuleGlass { id: wifiGlass; host: panel; item: wifiTile; radius: wifiTile.radius; order: 1 }
        ModuleGlass { id: bluetoothGlass; host: panel; item: bluetoothTile; radius: bluetoothTile.radius; order: 2 }
        ModuleGlass { id: nightLightGlass; host: panel; item: nightLightTile; radius: nightLightTile.radius; order: 3 }
        ModuleGlass { id: stayAwakeGlass; host: panel; item: stayAwakeTile; radius: stayAwakeTile.radius; order: 4 }
        ModuleGlass { id: doNotDisturbGlass; host: panel; item: doNotDisturbTile; radius: doNotDisturbTile.radius; order: 5 }
        ModuleGlass { id: volumeGlass; host: panel; item: volumeCard; radius: volumeCard.radius; order: 6 }
        ModuleGlass { id: brightnessGlass; host: panel; item: brightnessCard; radius: brightnessCard.radius; order: 7 }
        ModuleGlass { id: powerGlass; host: panel; item: powerBlock; radius: powerBlock.radius; order: 8 }
        ModuleGlass { id: lowPowerGlass; host: panel; item: lowPowerTile; radius: lowPowerTile.radius; order: 9 }
        ModuleGlass { id: historyGlass; host: panel; item: historyButton; radius: historyButton.radius; order: 10 }
      }
    }
  }
}
