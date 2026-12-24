import QtQuick
import Quickshell.Io
import Quickshell.Services.UPower
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "CenterModel.js" as CenterModel
import "../clock/Model.js" as ClockModel
import "../clock" as Clock
import "../elsewhen/Model.js" as ElsewhenModel

// The menu-bar clock, and what clicking it opens: a glass column on the right
// with the notifications grouped by app over a Today column of widgets.
//
// Nothing here keeps state of its own. The notifications are the live cards
// and the history the notification service already holds, Do Not Disturb is
// that service's (the Control Center shows the same switch), and the widgets
// read the clock, weather, Elsewhen, media and UPower services as they are.
Panel {
  id: root
  moduleName: "everest.notification-center"
  ipcTarget: "everest.notification-center"

  readonly property bool vertical: bar ? bar.vertical : false
  readonly property var shellHost: bar ? bar.shell : null
  // The near-clear card stands on glass the compositor draws behind it. With
  // blur off (Low Power Mode) nothing is drawn there, so the card keeps its
  // solid fill. On the glass, secondary text keeps most of its ink and the
  // fills under text stay faint (Style.glassFillLimit).
  readonly property bool opticalMaterial: Style.glassDrawn && !!shellHost && !!shellHost.shellConfig && !!shellHost.shellConfig.materials && shellHost.shellConfig.materials.layerGeometry === true
  readonly property var notificationService: shellHost && typeof shellHost.firstPartyServiceFor === "function" ? shellHost.firstPartyServiceFor("omarchy.notifications") : null
  readonly property var mediaService: shellHost && typeof shellHost.firstPartyServiceFor === "function" ? shellHost.firstPartyServiceFor("omarchy.media") : null
  readonly property var appLibrary: shellHost ? shellHost.appLibrary : null

  // Another bar widget's shell.json entry, so the widgets follow the settings
  // the user gave the clock, the weather and Elsewhen even with those widgets
  // off the bar.
  function layoutEntry(id) {
    var config = shellHost ? shellHost.shellConfig : null
    var layout = config && config.bar ? config.bar.layout : null
    if (!layout) return null
    for (var section in layout) {
      var list = layout[section]
      if (!Array.isArray(list)) continue
      for (var i = 0; i < list.length; i++) {
        var entry = list[i]
        if (entry === id) return { id: id }
        if (entry && typeof entry === "object" && entry.id === id) return entry
      }
    }
    return null
  }

  // ---- The clock label, drawn and cycled as omarchy.clock draws it.
  readonly property string configuredFormat: vertical
    ? setting("verticalFormat", "HH\n—\nmm")
    : setting("format", "dddd HH:mm")
  readonly property string configuredAltFormat: vertical
    ? setting("verticalFormatAlt", "dd\nMMM\n'W'ww\n''yy")
    : setting("formatAlt", "d MMMM 'W'ww yyyy")
  readonly property var formatRing: ClockModel.clockFormatRing(configuredFormat, configuredAltFormat, ClockModel.clockFormats(vertical))
  readonly property bool showsSeconds: ClockModel.clockNeedsSeconds(configuredFormat)
  readonly property var formatLocale: Qt.locale(Commons.I18n.formatLocale)
  readonly property string displayText: formatted(clock.date)
  readonly property var verticalLines: displayText.split("\n")

  function formatted(date) {
    var week = ClockModel.isoWeekLiteral(date.getFullYear(), date.getMonth(), date.getDate())
    week = week.split("").map(function(digit) { return Commons.I18n.formatNumber(digit) }).join("")
    return date.toLocaleString(root.formatLocale, configuredFormat.replace(/ww/g, week))
  }

  function cycleFormat() {
    var current = String(configuredFormat)
    var next = ClockModel.nextClockFormat(formatRing, current)
    if (next === "" || next === current) return
    var entry = { id: root.moduleName }
    for (var key in root.settings) if (key !== "id") entry[key] = root.settings[key]
    entry[vertical ? "verticalFormat" : "format"] = next
    root.settings = entry
    if (shellHost && typeof shellHost.updateEntryInline === "function")
      shellHost.updateEntryInline(root.moduleName, entry)
  }

  function resync() { clock.resync() }

  Clock.WallClock {
    id: clock
    step: root.showsSeconds ? 1000 : 60000
  }

  // The wake hook and the timezone menu speak to omarchy.clock. Standing in
  // for it on this bar, this widget answers them; beside it, the clock does.
  readonly property bool standsInForClock: !layoutEntry("omarchy.clock")
  ShellIpc {
    target: root.standsInForClock ? "omarchy.clock" : ""

    function refresh(): void { root.broadcastClock("resync") }
    function resync(): void { root.broadcastClock("resync") }
    function cycleFormat(): void { root.cycleFormat() }
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
  }

  function broadcastClock(method) {
    var items = bar && typeof bar.moduleWidgets === "function" ? bar.moduleWidgets(moduleName) : [root]
    for (var i = 0; i < items.length; i++)
      if (items[i] && typeof items[i][method] === "function") items[i][method]()
  }

  // ---- Notifications: the cards on screen and the history, by app.
  property int cardsRevision: 0
  Connections {
    target: root.notificationService ? root.notificationService.cards : null
    function onCountChanged() { root.cardsRevision += 1 }
    function onDataChanged() { root.cardsRevision += 1 }
  }

  readonly property var liveRows: {
    var revision = root.cardsRevision
    var model = notificationService ? notificationService.cards : null
    var out = []
    for (var i = 0; model && i < model.count; i++) {
      var r = model.get(i)
      out.push({ key: r.key, app: r.app, appIcon: r.appIcon, summary: r.summary, body: r.body, bodyLine: r.bodyLine,
                 source: r.source, groupKey: r.groupKey, image: r.image, glyph: r.glyph, urgency: r.urgency, ts: r.ts,
                 execArgv: r.execArgv, execActions: r.execActions, senderPid: r.senderPid })
    }
    return out
  }
  readonly property var entries: notificationService
    ? CenterModel.entries(liveRows, notificationService.leaving, notificationService.historyEntries) : []
  readonly property var groups: CenterModel.groups(entries)
  property var expandedGroups: ({})
  readonly property bool doNotDisturb: !!notificationService && notificationService.doNotDisturb

  function toggleGroup(key) {
    var next = {}
    for (var k in expandedGroups) next[k] = expandedGroups[k]
    next[key] = !next[key]
    expandedGroups = next
  }

  function clearAll() {
    if (notificationService) notificationService.clearFromCenter(CenterModel.keysOf(entries))
  }

  function setDoNotDisturb(value) {
    if (notificationService) notificationService.setDoNotDisturb(value)
  }

  // The deck steps aside while the center lists its cards.
  onOpenedChanged: {
    if (notificationService) notificationService.setCenterOpen(root, opened)
    if (!opened) return
    expandedGroups = ({})
    cursorActive = false
    cursorIndex = 0
    clock.resync()
    if (!worldProbe.running) worldProbe.running = true
  }
  Component.onDestruction: if (notificationService) notificationService.setCenterOpen(root, false)

  // ---- Keyboard: Up/Down walk the groups, Enter opens one or its only
  //      notification, Delete clears it.
  property bool cursorActive: false
  property int cursorIndex: 0

  function moveCursor(step) {
    if (groups.length === 0) return
    if (!cursorActive) { cursorActive = true; cursorIndex = 0; return }
    cursorIndex = Math.max(0, Math.min(groups.length - 1, cursorIndex + step))
  }

  function cursorGroup() {
    return cursorActive && cursorIndex < groups.length ? groups[cursorIndex] : null
  }

  function activateCursor() {
    var group = cursorGroup()
    if (!group) { moveCursor(0); return }
    if (group.rows.length > 1) toggleGroup(group.key)
    else if (notificationService) {
      var row = group.rows[0]
      if (row.live) notificationService.activate(String(row.key))
      else notificationService.activateStored(String(row.key))
      close()
    }
  }

  function clearCursor() {
    var group = cursorGroup()
    if (group && notificationService) notificationService.clearFromCenter(CenterModel.keysOf(group.rows))
  }

  onGroupsChanged: if (cursorIndex >= groups.length) cursorIndex = Math.max(0, groups.length - 1)

  // ---- Weather: the weather panel itself, built while the center is open
  //      so it fetches then and not on a timer of ours. Its last reading is
  //      kept, so reopening shows it while the next one comes in.
  Loader {
    id: weatherAdapter
    active: root.opened
    visible: false
    source: Qt.resolvedUrl("../weather/Panel.qml")
    onLoaded: {
      item.ipcTarget = ""
      item.bar = Qt.binding(function() { return root.bar })
      item.settings = Qt.binding(function() { return root.layoutEntry("omarchy.weather") || ({}) })
      item.visible = false
    }
  }
  readonly property var weatherPanel: weatherAdapter.item
  readonly property var liveWeather: weatherPanel ? {
    icon: weatherPanel.label, temp: weatherPanel.reportTempNum, unit: weatherPanel.tempUnit,
    location: weatherPanel.reportLocation, feels: weatherPanel.reportFeels, wind: weatherPanel.reportWind
  } : null
  property var keptWeather: ({})
  onLiveWeatherChanged: if (liveWeather && String(liveWeather.temp || "") !== "") keptWeather = liveWeather
  readonly property var weatherReading: liveWeather && String(liveWeather.temp || "") !== "" ? liveWeather : keptWeather

  // ---- World clock: Elsewhen's cities, else its first-run three. One date
  //      probe per opening gives their offsets; the label clock ticks them.
  readonly property var elsewhenEntry: layoutEntry("omarchy.elsewhen") || ({})
  readonly property var worldZones: {
    var zones = ElsewhenModel.parseCities(elsewhenEntry.cities, elsewhenEntry.zones || "")
    return zones.length > 0 ? zones : ElsewhenModel.parseZones(ElsewhenModel.DEFAULT_ZONES)
  }
  readonly property bool worldHour24: ElsewhenModel.resolveHour24(elsewhenEntry.hour24 === undefined ? "" : elsewhenEntry.hour24,
    ElsewhenModel.usesTwentyFourHour(formatLocale.timeFormat(Locale.ShortFormat)))
  property var worldOffsets: ({})
  readonly property var worldRows: CenterModel.worldRows(worldZones, worldOffsets, clock.date.getTime(), -clock.date.getTimezoneOffset(), 4)

  Process {
    id: worldProbe
    command: ElsewhenModel.probeCommand(root.worldZones.map(function(zone) { return zone.id }), false)
    stdout: StdioCollector {
      onStreamFinished: root.worldOffsets = ElsewhenModel.parseProbe(text)
    }
  }

  readonly property bool batteryPresent: !!UPower.displayDevice && UPower.displayDevice.isPresent

  // ---- The bar button.
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight
  readonly property real openPanelIndicatorWidth: button.labelWidth
  readonly property real openPanelIndicatorHeight: Math.max(Style.space(10), Math.round(Style.bar.iconSlot * 0.55))

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.vertical ? "" : root.displayText
    labelVisible: !root.vertical
    hasVisualContent: root.vertical ? root.verticalLines.length > 0 : text !== ""
    fixedHeight: root.vertical ? root.verticalLines.length * Style.bar.iconSlot : -1
    horizontalMargin: 8.75
    verticalPadding: 8.75
    tooltipText: Commons.I18n.t("notificationCenter.title")
    // Text to read rather than an icon to press: the panel is the feedback.
    pressFeedbackButtons: Qt.NoButton

    onPressed: function(b) {
      if (b === Qt.RightButton) root.cycleFormat()
      else if (b === Qt.MiddleButton) { if (root.bar) root.bar.run("omarchy-menu-timezone") }
      else root.toggle()
    }

    Column {
      visible: root.vertical
      anchors.fill: parent

      Repeater {
        model: root.verticalLines

        OpticalGlyph {
          required property string modelData
          width: button.width
          height: Style.bar.iconSlot
          text: modelData
          fontFamily: button.fontFamily
          fontSize: modelData.length > 3 ? button.fontSize * 0.9 : button.fontSize
          color: button.foreground
        }
      }
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(372))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)
    cardBackground: Util.alpha(Commons.Color.pick("glass.tint", Commons.Color.background), root.opticalMaterial ? Commons.Color.pickAlpha("glass.panel-alpha", 0.86) : 0.92)
    cardRadius: Style.space(26)
    materialRim: root.opticalMaterial
    borderSpec: root.opticalMaterial ? Border.none() : Border.flat(Util.alpha(Commons.Color.foreground, 0.09), 1)
    padding: Style.space(14)
    WlrLayershell.namespace: "everest-notification-center"

    content: PanelKeyCatcher {
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      onMoveRequested: function(dx, dy) { root.moveCursor(dy !== 0 ? dy : dx) }
      onActivateRequested: root.activateCursor()
      onDeleteRequested: root.clearCursor()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Flickable {
        id: scroller
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
          id: column
          width: scroller.width
          spacing: Style.space(10)

          Item {
            width: parent.width
            height: Style.space(30)

            Text {
              anchors.left: parent.left
              anchors.leftMargin: Style.space(4)
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: Commons.I18n.t("notificationCenter.heading")
              color: Commons.Color.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.title
              font.letterSpacing: Style.tracking(Style.font.title)
              font.weight: Font.DemiBold
            }

            Row {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(6)

              HeaderPill {
                visible: root.entries.length > 0
                text: Commons.I18n.t("notificationCenter.clearAll")
                onClicked: root.clearAll()
              }

              HeaderPill {
                glyph: "󰂛"
                text: Commons.I18n.t("controlCenter.doNotDisturb")
                checked: root.doNotDisturb
                enabled: !!root.notificationService
                tooltipText: Commons.I18n.t("notificationCenter.doNotDisturbHint")
                onClicked: root.setDoNotDisturb(!root.doNotDisturb)
              }
            }
          }

          TodayCard {
            width: parent.width
            visible: root.groups.length === 0
            glass: root.opticalMaterial

            Column {
              width: parent.width
              spacing: Style.space(2)

              Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: Commons.I18n.t("notificationCenter.empty")
                color: Commons.Color.foreground
                opacity: Style.secondaryOpacity(root.opticalMaterial, 0.7)
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.letterSpacing: Style.tracking(Style.font.bodySmall)
                font.weight: Font.DemiBold
              }

              Text {
                width: parent.width
                visible: root.doNotDisturb
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: Commons.I18n.t("notificationCenter.quietHint")
                color: Commons.Color.foreground
                opacity: Style.secondaryOpacity(root.opticalMaterial, 0.55)
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.letterSpacing: Style.tracking(Style.font.caption)
                wrapMode: Text.Wrap
              }
            }
          }

          Repeater {
            model: root.groups

            delegate: NotificationGroup {
              required property var modelData
              required property int index
              width: column.width
              group: modelData
              glass: root.opticalMaterial
              expanded: root.expandedGroups[modelData.key] === true
              service: root.notificationService
              appLibrary: root.appLibrary
              now: clock.date.getTime()
              hasCursor: root.cursorActive && root.cursorIndex === index
              onToggleRequested: root.toggleGroup(modelData.key)
              onActed: root.close()
              onPointed: root.cursorIndex = index
            }
          }

          Text {
            topPadding: Style.space(6)
            leftPadding: Style.space(4)
            textFormat: Text.PlainText
            text: Commons.I18n.t("notificationCenter.today")
            color: Commons.Color.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.title
            font.letterSpacing: Style.tracking(Style.font.title)
            font.weight: Font.DemiBold
          }

          CalendarCard {
            width: parent.width
            glass: root.opticalMaterial
            today: clock.date
            weekStartSetting: root.setting("weekStartDay", (root.layoutEntry("omarchy.clock") || {}).weekStartDay)
          }

          Row {
            width: parent.width
            spacing: Style.space(10)

            WeatherCard {
              glass: root.opticalMaterial
              width: root.batteryPresent ? (parent.width - parent.spacing) / 2 : parent.width
              height: Math.max(implicitHeight, batteryCard.visible ? batteryCard.implicitHeight : 0)
              reading: root.weatherReading
            }

            BatteryCard {
              id: batteryCard
              glass: root.opticalMaterial
              visible: root.batteryPresent
              width: (parent.width - parent.spacing) / 2
              height: Math.max(implicitHeight, Style.space(96))
            }
          }

          WorldClockCard {
            width: parent.width
            glass: root.opticalMaterial
            rows: root.worldRows
            hour24: root.worldHour24
          }

          NowPlayingCard {
            width: parent.width
            glass: root.opticalMaterial
            media: root.mediaService
          }
        }
      }
    }
  }

  // A small rounded switch in the header: Clear All, and Do Not Disturb,
  // which lights in the active colour while on.
  component HeaderPill: Rectangle {
    id: pill
    property string text: ""
    property string glyph: ""
    property string tooltipText: ""
    property bool checked: false
    signal clicked()

    readonly property color activeColor: Style.legibleFill(Commons.Color.pick("glass.active", Commons.Color.accent), "#FFFFFF")
    width: pillRow.implicitWidth + Style.space(18)
    height: Style.space(26)
    radius: height / 2
    opacity: enabled ? 1 : 0.5
    readonly property color tone: checked ? activeColor : Util.alpha(Commons.Color.foreground, pillMouse.containsMouse ? (root.opticalMaterial ? Style.glassFillLimit : 0.18) : 0.1)
    color: pillPad.glass ? "transparent" : tone
    Behavior on color {
      ColorAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
    }

    GlassPad {
      id: pillPad
      visible: glass
      mouse: pillMouse
      fill: pill.tone
      Behavior on fill { ColorAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
    }

    Accessible.role: pill.glyph !== "" ? Accessible.CheckBox : Accessible.Button
    Accessible.name: pill.text
    Accessible.checkable: pill.glyph !== ""
    Accessible.checked: pill.checked

    Row {
      id: pillRow
      anchors.centerIn: parent
      spacing: Style.space(5)

      Text {
        visible: pill.glyph !== ""
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: pill.glyph
        color: pill.checked ? "#FFFFFF" : Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.letterSpacing: Style.tracking(Style.font.bodySmall)
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: pill.text
        color: pill.checked ? "#FFFFFF" : Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.letterSpacing: Style.tracking(Style.font.caption)
        font.weight: Font.DemiBold
      }
    }

    MouseArea {
      id: pillMouse
      anchors.fill: parent
      hoverEnabled: true
      enabled: pill.enabled
      cursorShape: Qt.PointingHandCursor
      onClicked: pill.clicked()
    }

    PanelToolTip {
      visible: pillMouse.containsMouse && pill.tooltipText !== ""
      text: pill.tooltipText
    }
  }
}
