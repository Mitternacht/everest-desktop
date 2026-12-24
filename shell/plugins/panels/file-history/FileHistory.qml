import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "HistoryModel.js" as Model

// Time Machine-style history of the home folder, as a centred glass card: the
// snapshot timeline of a folder, that folder as it was, and a preview of one
// item with its versions and a restore that never replaces anything.
//
// Everything is read through omarchy-history when the panel opens or the user
// moves; nothing runs while it is closed.
//
// Summon payload: {"path": "/home/me/Documents"}, a folder or a file.
Item {
  id: root

  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null

  property bool opened: false
  property string home: Quickshell.env("HOME")
  property string mount: ""
  property string folder: ""
  property var snapshots: []
  property int snapshot: -1
  property var entries: []
  property bool showHidden: false
  property string selectedName: ""
  property var details: null
  property var versions: []
  property bool loadingTimeline: false
  property bool loadingFolder: false
  // The item and snapshot a restore was last started for.
  property string requested: ""
  // A file the panel was opened on jumps to its newest earlier version once.
  property bool seekEarlier: false
  property string errorCode: ""

  readonly property var shownEntries: Model.visibleEntries(entries, showHidden)
  readonly property int selectedIndex: Model.indexOfName(shownEntries, selectedName)
  readonly property var selectedEntry: selectedIndex >= 0 ? shownEntries[selectedIndex] : null
  readonly property string selectedPath: selectedName === "" || folder === "" ? "" : folder + "/" + selectedName
  readonly property string restoreKey: selectedPath + "@" + snapshot
  readonly property int snapshotIndex: {
    for (var i = 0; i < snapshots.length; i++) {
      if (snapshots[i].number === snapshot) return i
    }
    return -1
  }
  readonly property var snapshotRow: snapshotIndex >= 0 ? snapshots[snapshotIndex] : null
  readonly property bool canGoUp: folder !== "" && mount !== "" && folder !== mount
  readonly property var formatLocale: Qt.locale(Commons.I18n.formatLocale)
  readonly property bool needsSetup: errorCode === "not-configured" || errorCode === "no-permission"
  // The card stands on glass the compositor draws behind it (the profile's
  // layer material, with blur on): its secondary text keeps most of its ink
  // there, as the scene shows through (Style.secondaryOpacity).
  readonly property bool glass: Style.glassDrawn && !!shell && !!shell.shellConfig && !!shell.shellConfig.materials
    && shell.shellConfig.materials.layerGeometry === true
  function secondary(opacity) {
    return Style.secondaryOpacity(glass, opacity)
  }

  function open(payloadJson) {
    var payload = {}
    try { payload = JSON.parse(payloadJson || "{}") || {} } catch (error) {}
    var path = String(payload.path || root.home).replace(/(.)\/+$/, "$1")
    root.opened = true
    root.mount = ""
    root.showHidden = false
    root.requested = ""
    root.snapshot = -1
    openFolder(path, "")
    Qt.callLater(function() { if (root.opened) keys.forceActiveFocus() })
  }

  function close() {
    root.opened = false
    timelineQuery.cancel()
    folderQuery.cancel()
    previewQuery.cancel()
    versionsQuery.cancel()
    root.snapshots = []
    root.entries = []
    root.details = null
    root.versions = []
    root.folder = ""
    root.selectedName = ""
  }

  function dismiss() {
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "everest.file-history")
    else close()
  }

  function openFolder(path, name) {
    root.folder = path
    root.selectedName = name
    root.seekEarlier = name !== ""
    root.entries = []
    root.snapshots = []
    root.details = null
    root.versions = []
    root.errorCode = ""
    root.loadingTimeline = true
    folderQuery.cancel()
    previewQuery.cancel()
    versionsQuery.cancel()
    timelineQuery.ask(["snapshots", path])
  }

  function goUp() {
    if (!root.canGoUp) return
    var child = Model.baseName(root.folder)
    openFolder(Model.parentOf(root.folder), "")
    root.selectedName = child
  }

  function showSnapshot(number) {
    if (number < 0) return
    root.snapshot = number
    root.entries = []
    root.details = null
    root.errorCode = ""
    root.loadingFolder = true
    folderQuery.ask(["ls", root.folder, "--snapshot", String(number)])
  }

  function stepSnapshot(older) {
    var index = root.snapshotIndex
    for (var i = index + older; i >= 0 && i < root.snapshots.length; i += older) {
      if (!root.snapshots[i].exists) continue
      showSnapshot(root.snapshots[i].number)
      timelineList.positionViewAtIndex(i, ListView.Contain)
      return
    }
  }

  function select(name) {
    if (name !== root.selectedName) {
      root.selectedName = name
      root.versions = []
      root.requested = ""
      if (name !== "") versionsQuery.ask(["versions", root.folder + "/" + name])
    }
    loadPreview()
  }

  function moveSelection(step) {
    var count = root.shownEntries.length
    if (count === 0) return
    var index = root.selectedIndex < 0 ? (step > 0 ? 0 : count - 1)
      : Math.max(0, Math.min(count - 1, root.selectedIndex + step))
    select(root.shownEntries[index].name)
    entryList.positionViewAtIndex(index, ListView.Contain)
  }

  function enter(entry) {
    if (entry && entry.kind === "folder") openFolder(entry.path, "")
  }

  function loadPreview() {
    root.details = null
    if (!root.selectedEntry) {
      previewQuery.cancel()
      return
    }
    previewQuery.ask(["preview", root.selectedPath, "--snapshot", String(root.snapshot)])
  }

  // Runs apart from the panel, which may be closed long before a large copy
  // ends; the command says how it went in a notification.
  function restore() {
    if (!root.selectedEntry || root.requested === root.restoreKey) return
    root.requested = root.restoreKey
    Quickshell.execDetached(["omarchy-history", "restore", root.selectedPath, "--snapshot", String(root.snapshot), "--notify"])
  }

  function setUp() {
    Util.execArgv(["omarchy-launch-floating-terminal-with-presentation", "omarchy-history-setup"])
    dismiss()
  }

  function fail(data) {
    root.errorCode = String(data.error || "")
  }

  // The command's own messages are English; the panel words its codes itself.
  function errorMessage(code) {
    if (code === "") return ""
    if (code === "outside-home") return Commons.I18n.t("fileHistory.errorOutsideHome")
    if (code === "not-found" || code === "no-snapshot") return Commons.I18n.t("fileHistory.errorNotFound")
    if (code === "unreadable") return Commons.I18n.t("fileHistory.errorUnreadable")
    return Commons.I18n.t("fileHistory.errorGeneric")
  }

  function sizeText(bytes) {
    var size = Model.sizeUnit(bytes)
    return Commons.I18n.formatNumber(size.value, size.decimals) + " " + size.unit
  }

  function timeText(seconds) {
    return new Date(seconds * 1000).toLocaleTimeString(root.formatLocale, Locale.ShortFormat)
  }

  function dayText(seconds) {
    return new Date(seconds * 1000).toLocaleDateString(root.formatLocale, Commons.I18n.t("fileHistory.dayFormat"))
  }

  function momentText(seconds) {
    return new Date(seconds * 1000).toLocaleString(root.formatLocale, Locale.ShortFormat)
  }

  function glyphFor(kind) {
    return kind === "folder" ? "" : kind === "symlink" ? "" : ""
  }

  HistoryQuery {
    id: timelineQuery
    onAnswered: function(data) {
      if (!root.opened) return
      root.loadingTimeline = false
      if (data.error) {
        root.fail(data)
        return
      }
      root.mount = data.mount
      // The command resolves links on the way, so take its spelling.
      root.folder = data.path
      // Opened on a file: show its folder with the file picked.
      if (!data.folder && data.path !== data.mount) {
        root.openFolder(Model.parentOf(data.path), Model.baseName(data.path))
        return
      }
      if (root.selectedName !== "") {
        if (root.selectedName.charAt(0) === ".") root.showHidden = true
        versionsQuery.ask(["versions", root.folder + "/" + root.selectedName])
      }
      root.snapshots = data.snapshots
      root.showSnapshot(Model.pickSnapshot(data.snapshots, root.snapshot))
    }
  }

  HistoryQuery {
    id: folderQuery
    onAnswered: function(data) {
      if (!root.opened || data.snapshot !== root.snapshot || data.path !== root.folder) return
      root.loadingFolder = false
      if (data.error) {
        root.fail(data)
        return
      }
      root.entries = data.entries
      if (root.selectedIndex >= 0) {
        root.loadPreview()
        Qt.callLater(function() { entryList.positionViewAtIndex(root.selectedIndex, ListView.Contain) })
      }
    }
  }

  HistoryQuery {
    id: previewQuery
    onAnswered: function(data) {
      if (!root.opened || data.snapshot !== root.snapshot || data.path !== root.selectedPath) return
      if (!data.error) root.details = data
    }
  }

  HistoryQuery {
    id: versionsQuery
    onAnswered: function(data) {
      if (!root.opened || data.error || data.path !== root.selectedPath) return
      root.versions = data.versions
      if (!root.seekEarlier) return
      root.seekEarlier = false
      var earlier = Model.earlierVersion(data.versions)
      if (earlier >= 0 && earlier !== root.snapshot) root.showSnapshot(earlier)
    }
  }

  OverlayWindow {
    id: window
    shown: root.opened
    WlrLayershell.namespace: "everest-file-history"

    Rectangle {
      anchors.fill: parent
      color: Qt.rgba(0, 0, 0, 0.3)
      MouseArea {
        anchors.fill: parent
        onClicked: root.dismiss()
      }
    }

    BorderSurface {
      id: card
      anchors.centerIn: parent
      width: Math.min(Style.space(1040), window.width - Style.gapsOut * 4)
      height: Math.min(Style.space(640), window.height - Style.gapsOut * 8)
      radius: Style.space(24)
      // With no glass drawn behind it (Low Power Mode, Liquid Glass off) the
      // card is nearly solid where the theme's fill counts on it.
      color: cardMaterial.liquidAvailable ? Style.glassCard(Commons.Color.popups.background) : Style.plainFill(Commons.Color.popups.background)
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))

      // Liquid glass brings its own rim from the compositor. On whether it is
      // available rather than drawn right now: the material is active whenever
      // this card shows, and the rim is not rebuilt on every open.
      Loader {
        anchors.fill: parent
        active: Style.glassDrawn && !cardMaterial.liquidAvailable
        sourceComponent: GlassRim { radius: card.radius }
      }

      LayerMaterial {
        id: cardMaterial
        layerWindow: window
        regionItem: card
        shell: root.shell
        radius: card.radius
        active: root.opened
      }

      // Clicks on the card stay on it.
      MouseArea { anchors.fill: parent }

      PanelKeyCatcher {
        id: keys
        anchors.fill: parent
        anchors.margins: Style.space(20)
        onCloseRequested: root.dismiss()
        onMoveRequested: function(dx, dy) {
          if (dy !== 0) root.moveSelection(dy)
          else root.stepSnapshot(-dx)
        }
        onReturnRequested: root.enter(root.selectedEntry)
        onTextKey: function(text) {
          if (text === "\b") root.goUp()
          else if (text === ".") root.showHidden = !root.showHidden
          else if (text === "r") root.restore()
        }

        // ---- Header
        Item {
          id: header
          width: parent.width
          height: Style.space(36)

          Button {
            id: up
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            iconText: Commons.I18n.rightToLeft ? "" : ""
            tooltipText: Commons.I18n.t("fileHistory.up")
            foreground: Commons.Color.popups.text
            enabled: root.canGoUp
            opacity: enabled ? 1 : 0.35
            onClicked: root.goUp()
          }

          Column {
            anchors.left: up.right
            anchors.leftMargin: Style.space(10)
            anchors.right: headerActions.left
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: Commons.I18n.t("fileHistory.title")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.title
              font.weight: Font.DemiBold
              elide: Text.ElideRight
            }
            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: Model.displayPath(root.folder, root.home)
              color: Commons.Color.popups.text
              opacity: root.secondary(0.6)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              elide: Text.ElideMiddle
            }
          }

          Row {
            id: headerActions
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)

            Button {
              text: Commons.I18n.t("fileHistory.hiddenFiles")
              selected: root.showHidden
              bordered: true
              foreground: Commons.Color.popups.text
              visible: !root.needsSetup
              onClicked: root.showHidden = !root.showHidden
            }
            Button {
              iconText: ""
              tooltipText: Commons.I18n.t("fileHistory.close")
              foreground: Commons.Color.popups.text
              onClicked: root.dismiss()
            }
          }
        }

        // ---- Not set up
        Column {
          visible: root.needsSetup
          anchors.centerIn: parent
          width: Math.min(Style.space(440), parent.width)
          spacing: Style.space(14)

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: Commons.I18n.t("fileHistory.notSetUp")
            color: Commons.Color.popups.text
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
            font.weight: Font.DemiBold
          }
          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: Commons.I18n.t("fileHistory.notSetUpBody")
            color: Commons.Color.popups.text
            opacity: root.secondary(0.65)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
          Button {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Commons.I18n.t("fileHistory.setUp")
            bordered: true
            selected: true
            foreground: Commons.Color.popups.text
            onClicked: root.setUp()
          }
        }

        // ---- Timeline, folder, preview
        Item {
          id: body
          visible: !root.needsSetup
          anchors.top: header.bottom
          anchors.topMargin: Style.space(12)
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: footer.top
          anchors.bottomMargin: Style.space(8)

          ListView {
            id: timelineList
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Style.space(200)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            spacing: Style.space(2)
            model: root.snapshots

            WheelScroll { flickable: timelineList }

            delegate: Column {
              id: moment
              required property var modelData
              required property int index
              readonly property bool newDay: index === 0 || root.dayText(root.snapshots[index - 1].time) !== root.dayText(modelData.time)
              width: ListView.view.width

              Text {
                visible: moment.newDay
                width: parent.width
                topPadding: moment.index === 0 ? 0 : Style.space(8)
                bottomPadding: Style.space(3)
                leftPadding: Style.space(8)
                textFormat: Text.PlainText
                text: root.dayText(moment.modelData.time)
                color: Commons.Color.popups.text
                opacity: root.secondary(0.55)
                elide: Text.ElideRight
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.weight: Font.DemiBold
              }

              HistoryRow {
                width: parent.width
                glass: root.glass
                title: root.timeText(moment.modelData.time)
                detail: !moment.modelData.exists ? Commons.I18n.t("fileHistory.notThere") : ""
                dimmed: !moment.modelData.exists
                mark: moment.modelData.changed && moment.modelData.exists ? Commons.Color.accent : "transparent"
                selected: moment.modelData.number === root.snapshot
                enabled: moment.modelData.exists
                onClicked: root.showSnapshot(moment.modelData.number)
              }
            }
          }

          Rectangle {
            id: firstRule
            anchors.left: timelineList.right
            anchors.leftMargin: Style.space(10)
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 1
            color: Util.alpha(Commons.Color.popups.text, 0.1)
          }

          ListView {
            id: entryList
            anchors.left: firstRule.right
            anchors.leftMargin: Style.space(10)
            anchors.right: secondRule.left
            anchors.rightMargin: Style.space(10)
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            spacing: Style.space(2)
            model: root.shownEntries

            WheelScroll { flickable: entryList }

            delegate: HistoryRow {
              id: item
              required property var modelData
              width: ListView.view.width
              glass: root.glass
              glyph: root.glyphFor(modelData.kind)
              title: modelData.name
              detail: modelData.state === "deleted" ? Commons.I18n.t("fileHistory.deleted")
                : modelData.state === "changed" ? Commons.I18n.t("fileHistory.changed")
                : modelData.kind === "file" ? root.sizeText(modelData.size) : ""
              mark: modelData.state === "deleted" ? Commons.Color.urgent
                : modelData.state === "changed" ? Commons.Color.accent : "transparent"
              selected: modelData.name === root.selectedName
              onClicked: root.select(modelData.name)
              onDoubleClicked: root.enter(modelData)
            }
          }

          Text {
            anchors.centerIn: entryList
            width: entryList.width - Style.space(20)
            visible: root.shownEntries.length === 0
            textFormat: Text.PlainText
            text: root.errorCode !== "" ? root.errorMessage(root.errorCode)
              : root.loadingTimeline || root.loadingFolder ? Commons.I18n.t("fileHistory.loading")
              : root.snapshot < 0 ? Commons.I18n.t("fileHistory.noSnapshots")
              : Commons.I18n.t("fileHistory.emptyFolder")
            color: Commons.Color.popups.text
            opacity: root.secondary(0.55)
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          Rectangle {
            id: secondRule
            anchors.right: preview.left
            anchors.rightMargin: Style.space(10)
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 1
            color: Util.alpha(Commons.Color.popups.text, 0.1)
          }

          Item {
            id: preview
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Math.min(Style.space(340), Math.round(parent.width * 0.38))

            Text {
              anchors.centerIn: parent
              width: parent.width
              visible: root.selectedName === ""
              textFormat: Text.PlainText
              text: Commons.I18n.t("fileHistory.selectItem")
              color: Commons.Color.popups.text
              opacity: root.secondary(0.55)
              wrapMode: Text.Wrap
              horizontalAlignment: Text.AlignHCenter
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }

            Column {
              id: summary
              visible: root.selectedName !== ""
              width: parent.width
              spacing: Style.space(3)

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: root.selectedName
                color: Commons.Color.popups.text
                elide: Text.ElideMiddle
                font.family: Style.font.family
                font.pixelSize: Style.font.subtitle
                font.weight: Font.DemiBold
              }
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: !root.selectedEntry ? (root.loadingFolder ? "" : Commons.I18n.t("fileHistory.notInSnapshot"))
                  : Commons.I18n.t("fileHistory.modified").arg(root.momentText(root.selectedEntry.modified))
                    + (root.selectedEntry.kind === "file" ? " · " + root.sizeText(root.selectedEntry.size) : "")
                color: Commons.Color.popups.text
                opacity: root.secondary(0.6)
                wrapMode: Text.Wrap
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
            }

            Rectangle {
              id: frame
              visible: !!root.selectedEntry
              anchors.top: summary.bottom
              anchors.topMargin: Style.space(8)
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: versionsBox.top
              anchors.bottomMargin: Style.space(8)
              radius: Style.space(12)
              color: Util.alpha(Commons.Color.popups.text, 0.05)
              clip: true

              readonly property string type: root.details ? root.details.preview : ""

              Image {
                anchors.fill: parent
                anchors.margins: Style.space(8)
                visible: frame.type === "image"
                source: frame.type === "image" ? Util.fileUrl(root.details.source) : ""
                sourceSize.width: Style.space(680)
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
              }

              Text {
                anchors.fill: parent
                anchors.margins: Style.space(10)
                visible: frame.type === "text" || frame.type === "link"
                textFormat: Text.PlainText
                text: visible ? root.details.text : ""
                color: Commons.Color.popups.text
                wrapMode: Text.WrapAnywhere
                elide: Text.ElideRight
                maximumLineCount: 200
                clip: true
                LayoutMirroring.enabled: false
                horizontalAlignment: Text.AlignLeft
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }

              Column {
                anchors.centerIn: parent
                visible: frame.type === "folder" || frame.type === "binary"
                spacing: Style.space(8)

                Text {
                  anchors.horizontalCenter: parent.horizontalCenter
                  textFormat: Text.PlainText
                  text: root.selectedEntry ? root.glyphFor(root.selectedEntry.kind) : ""
                  color: Commons.Color.popups.text
                  opacity: root.secondary(0.7)
                  font.family: Style.font.family
                  font.pixelSize: Style.space(44)
                }
                Text {
                  anchors.horizontalCenter: parent.horizontalCenter
                  textFormat: Text.PlainText
                  text: frame.type === "folder" ? Commons.I18n.tn("fileHistory.items", root.details.count).arg(Commons.I18n.formatNumber(root.details.count))
                    : Commons.I18n.t("fileHistory.noPreview")
                  color: Commons.Color.popups.text
                  opacity: root.secondary(0.6)
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                }
              }
            }

            Column {
              id: versionsBox
              visible: root.selectedName !== ""
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: restoreButton.top
              anchors.bottomMargin: Style.space(8)
              spacing: Style.space(4)

              Text {
                visible: root.versions.length > 0
                textFormat: Text.PlainText
                text: Commons.I18n.t("fileHistory.versions")
                color: Commons.Color.popups.text
                opacity: root.secondary(0.55)
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.weight: Font.DemiBold
              }

              ListView {
                id: versionList
                width: parent.width
                height: Math.min(contentHeight, Style.space(134))
                clip: true
                // Rows past either end fade out instead of being cut off (Ui/EdgeFade).
                layer.enabled: versionList.contentHeight > versionList.height
                layer.effect: EdgeFade { list: versionList }
                boundsBehavior: Flickable.StopAtBounds
                spacing: Style.space(2)
                model: root.versions

                WheelScroll { flickable: versionList }

                delegate: HistoryRow {
                  required property var modelData
                  width: ListView.view.width
                  glass: root.glass
                  implicitHeight: Style.space(26)
                  title: root.momentText(modelData.time)
                  detail: modelData.current ? Commons.I18n.t("fileHistory.sameAsNow")
                    : modelData.kind === "file" ? root.sizeText(modelData.size) : ""
                  selected: modelData.snapshots.indexOf(root.snapshot) >= 0
                  onClicked: {
                    root.seekEarlier = false
                    root.showSnapshot(modelData.snapshot)
                  }
                }
              }
            }

            Button {
              id: restoreButton
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              visible: root.selectedName !== ""
              enabled: !!root.selectedEntry && root.requested !== root.restoreKey
              opacity: enabled ? 1 : 0.4
              bordered: true
              selected: true
              text: Commons.I18n.t("fileHistory.restore")
              foreground: Commons.Color.popups.text
              onClicked: root.restore()
            }
          }
        }

        // ---- Footer: what a restore does, or that one is under way.
        Text {
          id: footer
          visible: !root.needsSetup
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          height: Style.space(30)
          verticalAlignment: Text.AlignVCenter
          textFormat: Text.PlainText
          text: root.requested !== "" && root.requested === root.restoreKey
            ? Commons.I18n.t("fileHistory.restoreStarted") : Commons.I18n.t("fileHistory.restoreHint")
          color: Commons.Color.popups.text
          opacity: root.requested !== "" && root.requested === root.restoreKey ? 1 : root.secondary(0.5)
          elide: Text.ElideRight
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }
    }
  }
}
