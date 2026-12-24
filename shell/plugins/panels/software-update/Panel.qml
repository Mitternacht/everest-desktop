import QtQuick
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// The Software Update window: what is waiting, when the machine last updated,
// and the restore points to fall back on. It only reads. Updating and listing
// Limine's snapshots happen in a terminal, where sudo can ask for a password.
//
// State is read when the window opens, and again on signals that already
// exist: pacman writing its log, the network coming up, and omarchy-update
// clearing the menu-bar indicator (which calls `updated`).
Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool opened: false
  property bool checking: false
  property bool recheckPending: false
  property bool checked: false
  property var result: ({ available: false, packagesFailed: false, packages: [], omarchy: null })
  property double lastUpdated: 0
  property var snapshots: ({ backend: "", bootable: false, recorded: true, entries: [] })
  property bool packagesExpanded: false

  // The near-clear card stands on glass the compositor draws behind it. With
  // blur off (Low Power Mode) nothing is drawn there, and the card keeps its
  // solid fill.
  readonly property bool opticalMaterial: Style.glassDrawn && !!shell && !!shell.shellConfig && !!shell.shellConfig.materials && shell.shellConfig.materials.layerGeometry === true
  // The opacity of secondary text, on the see-through glass and on the solid
  // card (Style.secondaryOpacity).
  function secondary(opacity) {
    return Style.secondaryOpacity(opticalMaterial, opacity)
  }
  readonly property bool online: Networking.connectivity === NetworkConnectivity.Full
  // Connectivity means something only where NetworkManager checks it.
  readonly property bool offline: Networking.backend === NetworkBackendType.NetworkManager
    && Networking.canCheckConnectivity && Networking.connectivityCheckEnabled
    && Networking.connectivity !== NetworkConnectivity.Unknown && !online
  readonly property string verdict: Model.verdict({
    checking: checking || !checked,
    available: result.available,
    packageCount: result.packages.length,
    packagesFailed: result.packagesFailed
  })
  readonly property bool canUpdate: verdict === "available" || verdict === "packages"
  readonly property bool systemdBoot: snapshots.backend === "systemd-boot"

  function open(payloadJson) {
    opened = true
    packagesExpanded = false
    refresh()
    refreshRecords()
    Qt.callLater(function() { if (root.opened) keys.forceActiveFocus() })
  }

  function close() { opened = false }

  function dismiss() {
    if (shell && typeof shell.hide === "function")
      shell.hide((manifest && manifest.id) || "everest.software-update")
    else close()
  }

  // omarchy-update finished while the window was up.
  function updated() {
    if (!opened) return
    refresh()
    refreshRecords()
  }

  function refresh() {
    if (checkProc.running) recheckPending = true
    else {
      checking = true
      checkProc.running = true
    }
  }

  function refreshRecords() {
    if (!historyProc.running) historyProc.running = true
    if (!snapshotProc.running) snapshotProc.running = true
  }

  function runInTerminal(command) {
    dismiss()
    Util.execArgv(["omarchy-launch-floating-terminal-with-presentation", command])
  }

  function updateNow() { runInTerminal("omarchy-update") }
  function listSnapshots() { runInTerminal("omarchy-snapshot list") }

  function primaryAction() {
    if (canUpdate) updateNow()
    else refresh()
  }

  function formatTime(time) {
    return Qt.locale(I18n.formatLocale).toString(new Date(time), I18n.t("softwareUpdate.dateFormat"))
  }

  function headline() {
    if (verdict === "checking") return I18n.t("softwareUpdate.checking")
    if (verdict === "available") return I18n.t("softwareUpdate.available")
    if (verdict === "unknown") return I18n.t("softwareUpdate.unknown")
    if (verdict === "packages") return I18n.t("softwareUpdate.waiting")
    return I18n.t("softwareUpdate.current")
  }

  function detail() {
    if (verdict === "checking") return ""
    if (verdict === "unknown") return I18n.t("softwareUpdate.unknownDetail")
    var omarchy = result.omarchy
    if (omarchy && omarchy.commits > 0) return I18n.tn("softwareUpdate.commits", omarchy.commits).arg(I18n.formatNumber(omarchy.commits))
    if (omarchy) return I18n.t("softwareUpdate.release").replace("%1", omarchy.from).replace("%2", omarchy.to)
    if (verdict === "packages") return I18n.t("softwareUpdate.packagesDetail")
    return ""
  }

  readonly property string recoverySteps: systemdBoot ? I18n.t("softwareUpdate.recoverySystemd") : I18n.t("softwareUpdate.recoveryLimine")

  onOnlineChanged: if (online && opened) refresh()

  Process {
    id: checkProc
    // checkupdates syncs a private copy of the databases without root. Its list
    // is everything an update installs; omarchy-update-available is the verdict
    // the menu-bar indicator shows.
    command: ["bash", "-c", "packages=$(omarchy-update-checkupdates 2>/dev/null); synced=$?\n"
      + "reported=$(timeout 200 omarchy-update-available 2>/dev/null); available=$?\n"
      + "printf '%s %s\\n%s\\n--\\n%s\\n' \"$synced\" \"$available\" \"$packages\" \"$reported\""]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.result = Model.parseCheck(text)
        root.checked = true
      }
    }
    onExited: {
      if (root.recheckPending) {
        root.recheckPending = false
        Qt.callLater(root.refresh)
      } else {
        root.checking = false
      }
    }
  }

  Process {
    id: historyProc
    command: ["grep", "-E", "\\] \\[(PACMAN|ALPM)\\] (starting full system upgrade$|Running '|transaction (completed|failed|interrupted)$)", "/var/log/pacman.log"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.lastUpdated = Model.lastUpgrade(text)
    }
  }

  Process {
    id: snapshotProc
    command: ["omarchy-snapshot", "recorded"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.snapshots = Model.parseSnapshots(text)
    }
  }

  // An update, from this window or anywhere else, writes pacman's log.
  FileView {
    path: root.opened ? "/var/log/pacman.log" : ""
    preload: false
    watchChanges: true
    printErrors: false
    onFileChanged: logSettle.restart()
  }

  Timer {
    id: logSettle
    interval: 1500
    onTriggered: if (root.opened) root.refreshRecords()
  }

  component Label: Text {
    textFormat: Text.PlainText
    color: Commons.Color.foreground
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    font.letterSpacing: Style.tracking(Style.font.body)
    wrapMode: Text.WordWrap
    horizontalAlignment: Text.AlignLeft
  }

  component Module: BorderSurface {
    default property alias rows: moduleColumn.data
    width: parent ? parent.width : 0
    implicitHeight: moduleColumn.implicitHeight + Style.space(28)
    radius: Style.space(14)
    color: Util.alpha(Commons.Color.foreground, 0.065)
    borderSpec: Border.none()

    Column {
      id: moduleColumn
      x: Style.space(14)
      y: Style.space(14)
      width: parent.width - Style.space(28)
      spacing: Style.space(8)
    }
  }

  component Pill: Rectangle {
    id: pill
    property string text: ""
    property bool prominent: false
    signal clicked()

    implicitWidth: pillLabel.implicitWidth + Style.space(28)
    implicitHeight: pillLabel.implicitHeight + Style.space(14)
    radius: height / 2
    activeFocusOnTab: visible && enabled
    opacity: enabled ? 1 : 0.45
    color: pillPad.glass ? "transparent" : tone
    readonly property color tone: prominent
      ? pillPad.glass ? Style.legibleFill(Style.glassAccent(Commons.Color.accent), "#ffffff") : Util.alpha(Commons.Color.accent, pillMouse.containsMouse ? 1 : 0.88)
      // On glass, with its module's fill under it, it lifts the glass behind
      // its label no more than Style.glassFillLimit.
      : Util.alpha(Commons.Color.foreground, root.opticalMaterial ? (pillMouse.containsMouse ? 0.08 : 0.05) : pillMouse.containsMouse ? 0.18 : 0.11)
    border.width: activeFocus ? 2 : 0
    border.color: Commons.Color.foreground
    Accessible.role: Accessible.Button
    Accessible.name: text
    Keys.onReturnPressed: clicked()
    Keys.onEnterPressed: clicked()
    Keys.onSpacePressed: clicked()

    GlassPad {
      id: pillPad
      visible: glass
      mouse: pillMouse
      fill: pill.tone
    }

    Label {
      id: pillLabel
      anchors.centerIn: parent
      text: pill.text
      font.weight: Font.DemiBold
      color: !pill.prominent ? Commons.Color.foreground : pillPad.glass ? "#ffffff" : Commons.Color.background
    }

    MouseArea {
      id: pillMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: pill.clicked()
    }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "everest-software-update"

    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    LayerMaterial {
      id: cardMaterial
      layerWindow: panel
      regionItem: card
      shell: root.shell
      radius: card.radius
      active: root.opened
    }

    // Liquid glass brings its own rim, hairline and shadow from the compositor.
    CardShadow {
      anchors.fill: card
      visible: root.opticalMaterial && !cardMaterial.liquid
      casts: false
      radius: card.radius
    }

    BorderSurface {
      id: card
      readonly property real inset: Style.space(18)
      anchors.centerIn: parent
      width: Math.min(panel.width - Style.space(48), Style.space(520))
      height: Math.min(panel.height - Style.space(96), header.height + body.implicitHeight + inset * 3)
      radius: Style.space(22)
      color: Util.alpha(Commons.Color.pick("glass.tint", Commons.Color.background), root.opticalMaterial ? Commons.Color.pickAlpha("glass.panel-alpha", 0.86) : 0.95)
      borderSpec: root.opticalMaterial ? Border.none() : Border.flat(Util.alpha(Commons.Color.foreground, 0.09), 1)

      GlassRim {
        anchors.fill: parent
        radius: card.radius
        visible: root.opticalMaterial && !cardMaterial.liquid
      }

      MouseArea { anchors.fill: parent }

      Item {
        id: keys
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: root.dismiss()
        Keys.onReturnPressed: root.primaryAction()
        Keys.onEnterPressed: root.primaryAction()
        Keys.onPressed: function(event) {
          if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return
          if (event.key === Qt.Key_R) root.refresh()
          else if (event.key === Qt.Key_P) root.packagesExpanded = !root.packagesExpanded
          else return
          event.accepted = true
        }

        Item {
          id: header
          x: card.inset
          y: card.inset
          width: parent.width - card.inset * 2
          height: Math.max(title.implicitHeight, closeButton.implicitHeight)

          Label {
            id: title
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: I18n.t("softwareUpdate.title")
            font.pixelSize: Style.font.heading
            font.letterSpacing: Style.tracking(Style.font.heading)
            font.weight: Font.DemiBold
          }

          Pill {
            id: closeButton
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: I18n.t("softwareUpdate.close")
            onClicked: root.dismiss()
          }
        }

        Flickable {
          id: scroller
          x: card.inset
          y: header.y + header.height + card.inset
          width: parent.width - card.inset * 2
          height: parent.height - y - card.inset
          contentWidth: width
          contentHeight: body.implicitHeight
          boundsBehavior: Flickable.StopAtBounds
          clip: true

          Column {
            id: body
            width: scroller.width
            spacing: Style.space(10)

            Module {
              Label {
                width: parent.width
                text: root.headline()
                font.pixelSize: Style.font.title
                font.letterSpacing: Style.tracking(Style.font.title)
                font.weight: Font.DemiBold
              }

              Label {
                width: parent.width
                visible: text !== ""
                text: root.detail()
                opacity: root.secondary(0.8)
              }

              Label {
                width: parent.width
                text: root.lastUpdated > 0
                  ? I18n.t("softwareUpdate.lastUpdated").replace("%1", root.formatTime(root.lastUpdated))
                  : I18n.t("softwareUpdate.neverUpdated")
                opacity: root.secondary(0.6)
                font.pixelSize: Style.font.bodySmall
                font.letterSpacing: Style.tracking(Style.font.bodySmall)
              }

              Label {
                width: parent.width
                visible: root.offline
                text: I18n.t("softwareUpdate.offline")
                color: Style.legibleInk(Commons.Color.urgent, Commons.Color.foreground, root.opticalMaterial)
                font.pixelSize: Style.font.bodySmall
                font.letterSpacing: Style.tracking(Style.font.bodySmall)
              }

              Flow {
                width: parent.width
                spacing: Style.space(8)
                topPadding: Style.space(4)

                Pill {
                  visible: root.canUpdate
                  prominent: true
                  text: I18n.t("softwareUpdate.updateNow")
                  onClicked: root.updateNow()
                }

                Pill {
                  enabled: root.verdict !== "checking"
                  text: I18n.t("softwareUpdate.checkAgain")
                  onClicked: root.refresh()
                }
              }

              Label {
                width: parent.width
                visible: root.canUpdate
                text: I18n.t("softwareUpdate.terminalNote")
                opacity: root.secondary(0.6)
                font.pixelSize: Style.font.bodySmall
                font.letterSpacing: Style.tracking(Style.font.bodySmall)
              }
            }

            Module {
              visible: root.result.packages.length > 0

              Item {
                width: parent.width
                height: packageHeading.implicitHeight
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: packageHeading.text
                Keys.onReturnPressed: root.packagesExpanded = !root.packagesExpanded
                Keys.onSpacePressed: root.packagesExpanded = !root.packagesExpanded

                Label {
                  id: packageHeading
                  anchors.left: parent.left
                  anchors.right: chevron.left
                  text: I18n.tn("softwareUpdate.packages", root.result.packages.length).arg(I18n.formatNumber(root.result.packages.length))
                  font.weight: Font.DemiBold
                  font.underline: parent.activeFocus
                }

                Label {
                  id: chevron
                  anchors.right: parent.right
                  text: root.packagesExpanded ? I18n.t("softwareUpdate.hide") : I18n.t("softwareUpdate.show")
                  opacity: root.secondary(0.6)
                }

                MouseArea {
                  anchors.fill: parent
                  anchors.margins: -Style.space(8)
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.packagesExpanded = !root.packagesExpanded
                }
              }

              ListView {
                id: packageList
                width: parent.width
                height: Math.min(contentHeight, Style.space(180))
                visible: root.packagesExpanded
                clip: true
                // Rows past either end fade out instead of being cut off (Ui/EdgeFade).
                layer.enabled: packageList.contentHeight > packageList.height
                layer.effect: EdgeFade { list: packageList }
                boundsBehavior: Flickable.StopAtBounds
                spacing: Style.space(4)
                model: root.packagesExpanded ? root.result.packages : []

                delegate: Item {
                  id: packageRow
                  required property var modelData
                  width: ListView.view.width
                  height: packageName.implicitHeight

                  Label {
                    id: packageName
                    anchors.left: parent.left
                    width: parent.width * 0.45
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                    font.pixelSize: Style.font.bodySmall
                    font.letterSpacing: Style.tracking(Style.font.bodySmall)
                    text: packageRow.modelData.name
                  }

                  Label {
                    anchors.right: parent.right
                    width: parent.width * 0.53
                    wrapMode: Text.NoWrap
                    elide: Text.ElideMiddle
                    horizontalAlignment: Text.AlignRight
                    font.pixelSize: Style.font.bodySmall
                    font.letterSpacing: Style.tracking(Style.font.bodySmall)
                    opacity: root.secondary(0.65)
                    text: packageRow.modelData.commits > 0
                      ? I18n.tn("softwareUpdate.commits", packageRow.modelData.commits).arg(I18n.formatNumber(packageRow.modelData.commits))
                      : packageRow.modelData.from + " → " + packageRow.modelData.to
                  }
                }
              }
            }

            Module {
              visible: root.snapshots.bootable

              Label {
                width: parent.width
                text: I18n.t("softwareUpdate.restorePoints")
                font.weight: Font.DemiBold
              }

              Label {
                width: parent.width
                text: !root.snapshots.recorded ? I18n.t("softwareUpdate.restoreUnrecorded")
                  : root.snapshots.entries.length === 0 ? I18n.t("softwareUpdate.restoreNone")
                  : I18n.t("softwareUpdate.restoreExplain")
                opacity: root.secondary(0.7)
                font.pixelSize: Style.font.bodySmall
                font.letterSpacing: Style.tracking(Style.font.bodySmall)
              }

              Repeater {
                model: root.snapshots.entries.slice(0, 5)

                delegate: Item {
                  id: snapshotRow
                  required property var modelData
                  width: parent ? parent.width : 0
                  height: snapshotName.implicitHeight

                  Label {
                    id: snapshotName
                    anchors.left: parent.left
                    anchors.right: snapshotNote.left
                    anchors.rightMargin: Style.space(8)
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                    font.pixelSize: Style.font.bodySmall
                    font.letterSpacing: Style.tracking(Style.font.bodySmall)
                    text: snapshotRow.modelData.time > 0 ? root.formatTime(snapshotRow.modelData.time) : snapshotRow.modelData.description
                  }

                  Label {
                    id: snapshotNote
                    anchors.right: parent.right
                    width: Math.min(implicitWidth, parent.width * 0.45)
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                    font.pixelSize: Style.font.bodySmall
                    font.letterSpacing: Style.tracking(Style.font.bodySmall)
                    opacity: root.secondary(0.65)
                    text: (snapshotRow.modelData.time > 0 ? snapshotRow.modelData.description + "  " : "") + "#" + snapshotRow.modelData.number
                  }
                }
              }

              Pill {
                visible: !root.systemdBoot
                text: I18n.t("softwareUpdate.listSnapshots")
                onClicked: root.listSnapshots()
              }
            }

            Module {
              visible: root.snapshots.bootable

              Label {
                width: parent.width
                text: I18n.t("softwareUpdate.recoveryTitle")
                font.weight: Font.DemiBold
              }

              Label {
                width: parent.width
                text: root.recoverySteps
                opacity: root.secondary(0.8)
                font.pixelSize: Style.font.bodySmall
                font.letterSpacing: Style.tracking(Style.font.bodySmall)
                lineHeight: 1.25
              }
            }
          }
        }
      }
    }
  }
}
