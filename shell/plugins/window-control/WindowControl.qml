import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The guide to window control: while the mode is on, a card above the Dock
// shows its keys, where the focused window stands and the display's Spaces.
// The keys belong to the compositor (default/hypr/macos-window-control.lua);
// this only shows. Its submap says when the mode is on, and what there is to
// show comes with a socket2 event after each change, so nothing runs between
// them. The card takes neither the keyboard nor clicks.
Item {
  id: root
  property var shell: null

  readonly property string submap: "everest-window-control"
  readonly property string reportPrefix: "everest-window-control "

  property bool active: false
  // What the compositor last reported. Kept as the card leaves.
  property var report: null
  // The mode's first report has come: the card never opens on old news.
  property bool reported: false
  readonly property bool shown: active && reported

  readonly property bool hasWindow: !!report && !!report.window
  readonly property var spaces: report && report.spaces ? report.spaces : []

  readonly property var dock: shell && typeof shell.serviceFor === "function" ? shell.serviceFor("omarchy.dock") : null
  readonly property real dockReserve: dock && typeof dock.bottomReserve === "function" ? dock.bottomReserve(panel.screen) : 0

  readonly property var entry: {
    var applications = DesktopEntries.applications.values
    return hasWindow && report.app && applications ? DesktopEntries.heuristicLookup(report.app) : null
  }
  readonly property string appName: !hasWindow ? t("windowControl.noWindow") : entry ? entry.name : String(report.app || "")
  readonly property url appIcon: hasWindow && shell && shell.appLibrary
    ? shell.appLibrary.iconSource(entry && entry.icon ? entry.icon : String(report.app || "")) : ""

  function t(key) { return Commons.I18n.t(key) }

  // Where the window stands, in words: "Left Half", or "Left, Two Thirds".
  readonly property string standing: {
    if (!hasWindow) return ""
    var state = String(report.state || "")
    var zone = root.zones[state]
    if (!zone) return ({ fill: t("windowControl.filled"), center: t("windowControl.centered"), zoomed: t("windowControl.zoomed"), fullscreen: t("windowControl.fullScreen"), tiled: t("windowControl.tiled") })[state] || t("windowControl.floating")
    if (report.share === 67) return t("windowControl.twoThirds").arg(zone)
    if (report.share === 33) return t("windowControl.oneThird").arg(zone)
    return zone
  }
  readonly property var zones: ({
    "left": t("windowMenu.left"), "right": t("windowMenu.right"),
    "top": t("windowMenu.top"), "bottom": t("windowMenu.bottom"),
    "top-left": t("windowMenu.topLeft"), "top-right": t("windowMenu.topRight"),
    "bottom-left": t("windowMenu.bottomLeft"), "bottom-right": t("windowMenu.bottomRight")
  })

  // The keys that place a window, standing on the little screen where they
  // put it.
  readonly property var placing: [
    { key: "U", zone: "top-left" }, { key: "↑", zone: "top" }, { key: "I", zone: "top-right" },
    { key: "←", zone: "left" }, { key: "↵", zone: "fill" }, { key: "→", zone: "right" },
    { key: "J", zone: "bottom-left" }, { key: "↓", zone: "bottom" }, { key: "K", zone: "bottom-right" }
  ]
  readonly property string arrows: "← ↑ ↓ →"
  // What the keys do. A row marked `window` needs one, and is faint without.
  readonly property var groups: [
    { title: t("windowControl.size"), rows: [
      { keys: [root.arrows], label: t("windowControl.halves"), window: true },
      { keys: ["↵"], label: t("windowMenu.fill"), window: true },
      { keys: [t("windowControl.key.space")], label: t("windowMenu.center"), window: true },
      { keys: ["⌫"], label: t("windowControl.previousSize"), window: true },
      { keys: [t("windowControl.key.shift"), root.arrows], label: t("windowControl.move"), window: true },
      { keys: [t("windowControl.key.alt"), root.arrows], label: t("windowControl.resize"), window: true }
    ] },
    { title: t("windowControl.window"), rows: [
      { keys: [t("windowControl.key.tab")], label: t("windowControl.nextWindow"), window: true },
      { keys: ["F"], label: t("windowControl.fullScreen"), window: true },
      { keys: ["Z"], label: t("windowControl.zoom"), window: true },
      { keys: ["T"], label: t("windowControl.floatTile"), window: true },
      { keys: ["M"], label: t("windowControl.minimize"), window: true },
      { keys: [t("windowControl.key.shift"), "M"], label: t("windowControl.bringBack") }
    ] },
    { title: t("windowControl.spaces"), strip: true, rows: [
      { keys: [t("windowControl.key.ctrl"), "← →"], label: t("windowControl.switchSpace") },
      { keys: ["1 – 0"], label: t("windowControl.goToSpace") },
      { keys: ["N"], label: t("windowControl.newSpace") },
      // With any of the three above.
      { keys: [t("windowControl.key.shift")], label: t("windowControl.withWindow"), window: true },
      { keys: ["X"], label: t("windowControl.closeSpace") }
    ] },
    { title: t("windowControl.desktop"), rows: [
      { keys: [t("windowControl.key.ctrl"), "↑"], label: t("windowControl.missionControl") },
      { keys: [t("windowControl.key.ctrl"), "↓"], label: t("windowControl.appWindows") },
      { keys: ["D"], label: t("windowControl.showDesktop") },
      { keys: [t("windowControl.key.esc")], label: t("windowControl.done") }
    ] }
  ]

  function handle(event) {
    var name = event ? String(event.name) : ""
    if (name === "submap") {
      root.active = String(event.data) === root.submap
      if (!root.active) root.reported = false
    } else if (name === "custom" && String(event.data).indexOf(root.reportPrefix) === 0) {
      try {
        root.report = JSON.parse(String(event.data).slice(root.reportPrefix.length))
      } catch (error) {
        return
      }
      root.active = true
      root.reported = true
      // It comes up on the display in use, and follows to the next one.
      if (panel.contentRevealed && root.report.screen && panel.screen && panel.screen.name !== root.report.screen) panel.remap()
    }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) { root.handle(event) }
  }
  // The mode does not outlast the session it was begun in.
  readonly property bool locked: !!shell && shell.sessionLocked === true
  onLockedChanged: if (locked && active) Hyprland.dispatch("everest_control.leave")

  // The mode may have been on before this shell was.
  Component.onCompleted: {
    if (Quickshell.env("EVEREST_WINDOW_MANAGEMENT") === "1") Hyprland.dispatch("everest_control.report")
  }

  ShellIpc {
    target: "everest.window-control"
    function state(): string { return JSON.stringify({ shown: root.shown, report: root.report }) }
  }

  component Label: Text {
    property int size: Style.font.body
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.menuFamily
    font.pixelSize: size
    font.letterSpacing: Style.tracking(size)
    elide: Text.ElideRight
    maximumLineCount: 1
  }

  // A raised key with a lit top edge, as in the menu's footer. A lit one is
  // where the window stands now.
  component Keycap: Rectangle {
    property alias label: keyLabel.text
    property bool lit: false
    // Stands on a colour, and brings ground of its own to be read on.
    property bool grounded: false
    implicitWidth: Math.max(implicitHeight, Math.ceil(keyLabel.implicitWidth) + Style.space(10))
    implicitHeight: Style.space(20)
    radius: Style.space(5)
    color: lit ? Commons.Color.accent
      : grounded ? Util.alpha(Commons.Color.background, 0.6) : Util.alpha(Commons.Color.popups.text, 0.12)

    Rectangle {
      x: parent.radius
      y: 1
      width: Math.max(0, parent.width - parent.radius * 2)
      height: 1
      color: Util.alpha(Commons.Color.popups.text, 0.14)
    }

    Label {
      id: keyLabel
      anchors.centerIn: parent
      color: parent.lit ? Commons.Color.background : Commons.Color.popups.text
      size: Style.font.bodySmall
      font.weight: Font.Medium
    }
  }

  component Heading: Label {
    height: Style.space(20)
    verticalAlignment: Text.AlignVCenter
    color: Style.secondaryInk(Commons.Color.popups.text)
    size: Style.font.caption
    font.weight: Font.DemiBold
  }

  component KeyGroup: Column {
    id: group
    required property var spec
    spacing: Style.space(6)

    Row {
      spacing: Style.space(8)
      Heading { text: group.spec.title }
      // The display's Spaces by number, the current one filled and the empty
      // ones fainter.
      Row {
        visible: !!group.spec.strip
        spacing: Style.space(3)
        Repeater {
          model: group.spec.strip ? root.spaces : []
          delegate: Keycap {
            required property var modelData
            implicitWidth: Style.space(20)
            radius: height / 2
            label: Commons.I18n.formatNumber(modelData[0])
            lit: !!root.report && modelData[0] === root.report.space
            opacity: lit || modelData[1] ? 1 : 0.6
          }
        }
      }
    }

    GridLayout {
      columns: 2
      columnSpacing: Style.space(10)
      rowSpacing: Style.space(4)

      Repeater {
        model: group.spec.rows
        delegate: Row {
          required property var modelData
          required property int index
          Layout.row: index
          Layout.column: 0
          Layout.alignment: Qt.AlignRight
          spacing: Style.space(3)
          opacity: modelData.window && !root.hasWindow ? 0.45 : 1
          Repeater {
            model: parent.modelData.keys
            delegate: Keycap { required property string modelData; label: modelData }
          }
        }
      }
      Repeater {
        model: group.spec.rows
        delegate: Label {
          required property var modelData
          required property int index
          Layout.row: index
          Layout.column: 1
          text: modelData.label
          opacity: modelData.window && !root.hasWindow ? 0.45 : 1
        }
      }
    }
  }

  OverlayWindow {
    id: panel
    shown: root.shown || glass.present
    shownKeyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "everest-window-control"
    mask: Region {}

    OverlayGlass {
      id: glass
      layerWindow: panel
      shell: root.shell
      shown: root.shown
      quick: true
      GlassCard { item: card; radius: card.radius }
    }

    BorderSurface {
      id: card
      readonly property int pad: Style.space(18)
      // A screen too narrow for the guide gets all of it, smaller.
      readonly property real fit: Math.min(1, (panel.width - Style.space(32) - pad * 2) / Math.max(1, content.implicitWidth))
      width: Math.ceil(content.implicitWidth * fit) + pad * 2
      height: Math.ceil(content.implicitHeight * fit) + pad * 2
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: root.dockReserve > 0 ? root.dockReserve + Style.space(12) : Style.space(67)
      visible: root.shown || glass.present
      color: glass.fill(Commons.Color.popups.background)
      borderSpec: glass.border(Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2))))
      radius: glass.corner(Style.cornerRadius, Style.space(24))
      Accessible.role: Accessible.HelpBalloon
      Accessible.name: Commons.I18n.t("windowControl.title")

      Row {
        id: content
        x: card.pad
        y: card.pad
        transformOrigin: Item.TopLeft
        scale: card.fit
        spacing: Style.space(28)
        opacity: glass.reveal

        Column {
          spacing: Style.space(8)

          Row {
            spacing: Style.space(8)
            AppIcon {
              visible: String(source) !== ""
              width: Style.space(20)
              height: width
              source: root.appIcon
            }
            Label {
              width: Math.min(implicitWidth, map.width - standing.width - Style.space(36))
              height: Style.space(20)
              verticalAlignment: Text.AlignVCenter
              text: root.appName
              font.weight: Font.DemiBold
            }
            Label {
              id: standing
              height: Style.space(20)
              verticalAlignment: Text.AlignVCenter
              text: root.standing
            }
          }

          // The screen, its windows on it and the keys over the places they
          // lead to. A place on a screen is not a direction of reading.
          Rectangle {
            id: map
            LayoutMirroring.enabled: false
            LayoutMirroring.childrenInherit: true
            height: Style.space(136)
            width: Math.round(height * Math.max(1, Math.min(2, panel.height > 0 ? panel.width / panel.height : 1.6)))
            radius: Style.space(8)
            color: Util.alpha(Commons.Color.popups.text, 0.05)
            border.width: 1
            border.color: Util.alpha(Commons.Color.popups.text, 0.3)
            clip: true

            component Pane: Rectangle {
              property var box: [0, 0, 0, 0]
              x: box[0] / 1000 * map.width
              y: box[1] / 1000 * map.height
              width: box[2] / 1000 * map.width
              height: box[3] / 1000 * map.height
              radius: Style.space(4)
              border.width: 1
            }

            Repeater {
              model: root.report && root.report.windows ? root.report.windows : []
              delegate: Pane {
                required property var modelData
                box: modelData
                color: Util.alpha(Commons.Color.popups.text, 0.06)
                border.color: Util.alpha(Commons.Color.popups.text, 0.3)
              }
            }

            Pane {
              id: focusedPane
              // It travels with its window, and starts afresh on another's.
              property string window: ""
              property bool travels: false
              visible: root.hasWindow && !!root.report.focused
              color: Util.alpha(Commons.Color.accent, 0.3)
              border.color: Commons.Color.accent

              Connections {
                target: root
                function onReportChanged() {
                  var next = root.hasWindow ? String(root.report.window) : ""
                  focusedPane.travels = root.shown && next !== "" && next === focusedPane.window
                  focusedPane.window = next
                  if (root.hasWindow && root.report.focused) focusedPane.box = root.report.focused
                }
              }
              Behavior on x { enabled: focusedPane.travels; NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
              Behavior on y { enabled: focusedPane.travels; NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
              Behavior on width { enabled: focusedPane.travels; NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
              Behavior on height { enabled: focusedPane.travels; NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
            }

            Repeater {
              model: root.placing
              delegate: Keycap {
                id: place
                required property var modelData
                required property int index
                x: Math.round((index % 3 + 0.5) / 3 * map.width - width / 2)
                y: Math.round((Math.floor(index / 3) + 0.5) / 3 * map.height - height / 2)
                label: modelData.key
                lit: root.hasWindow && root.report.state === modelData.zone
                grounded: root.hasWindow
                opacity: root.hasWindow ? 1 : 0.45
              }
            }
          }
        }

        Repeater {
          model: root.groups
          delegate: KeyGroup { required property var modelData; spec: modelData }
        }
      }
    }
  }
}
