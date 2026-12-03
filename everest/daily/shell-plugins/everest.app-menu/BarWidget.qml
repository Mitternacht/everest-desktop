import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The active application's name in the top bar, bold, as on a Mac. Clicking it
// opens the app menu: hide, window commands, Spaces, Spotlight and quit. The
// actions go through the Everest layer's Lua functions (everest.lua), against
// the window that was active when the menu opened.
BarWidget {
  id: root
  moduleName: "everest.app-menu"

  property bool popupOpen: false
  property string address: ""
  property string appName: ""
  property int workspaceId: -1

  readonly property var toplevel: ToplevelManager.activeToplevel
  readonly property var entry: toplevel && toplevel.appId ? DesktopEntries.heuristicLookup(toplevel.appId) : null
  readonly property string name: toplevel ? (entry ? entry.name : (toplevel.appId || "")) : ""

  function close() { popupOpen = false }

  visible: name !== "" && !vertical
  implicitWidth: visible ? label.implicitWidth + Style.space(16) : 0
  implicitHeight: barSize

  Text {
    id: label
    anchors.centerIn: parent
    text: root.name
    textFormat: Text.PlainText
    color: root.bar ? root.bar.barForeground : Commons.Color.foreground
    font.family: "Adwaita Sans"
    font.pixelSize: Style.font.body
    font.weight: Font.Bold
  }

  function toggleMenu() {
    if (root.popupOpen) {
      root.popupOpen = false
      return
    }
    // The Hyprland window behind the active Wayland toplevel: its address
    // and Space are what the actions need.
    var active = null
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      if (toplevels[i].wayland && toplevels[i].wayland === root.toplevel) active = toplevels[i]
    }
    if (!active) active = Hyprland.activeToplevel
    root.address = active ? String(active.address || "") : ""
    if (root.address && root.address.indexOf("0x") !== 0) root.address = "0x" + root.address
    root.workspaceId = active && active.workspace ? active.workspace.id : -1
    root.appName = root.name
    root.popupOpen = root.address !== ""
  }

  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: root.toggleMenu()
  }

  // Opens the menu without a pointer, for testing:
  //   omarchy-shell everest.app-menu toggle
  // Only the bar on the focused monitor answers.
  ShellIpc {
    target: "everest.app-menu"
    enabled: !!root.QsWindow.window && !!root.QsWindow.window.screen && !!Hyprland.focusedMonitor
      && root.QsWindow.window.screen.name === Hyprland.focusedMonitor.name
    function toggle(): void { root.toggleMenu() }
    function state(): string { return JSON.stringify({ name: root.name, open: root.popupOpen, address: root.address }) }
    // Picks a menu item by its label's first words, e.g. "Minimize" or "Space 2".
    function choose(label: string): void {
      if (!root.popupOpen) root.toggleMenu()
      var space = /^Space (\d)$/.exec(label)
      if (space) {
        root.moveToSpace(Number(space[1]))
        return
      }
      for (var i = 0; i < root.items.length; i++) {
        var item = root.items[i]
        if (item.label && item.label.indexOf(label) === 0 && item.command) {
          root.run(item.command())
          return
        }
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Actions

  function dispatch(step) { return "hyprctl dispatch " + Util.shellQuote(step) }
  function evaluate(code) { return "hyprctl eval " + Util.shellQuote(code) }
  function target() { return "window = \"address:" + root.address + "\"" }
  // Act on the app's window: focus it first, then run the command, once the
  // popup has closed.
  function run(command) {
    root.popupOpen = false
    Util.execDetached("sleep 0.12; " + root.dispatch("hl.dsp.focus({ " + root.target() + " })") + " && " + command)
  }

  readonly property var items: [
    { label: "Hide " + root.appName, keys: "⌘H", command: function() { return root.evaluate("everest_actions.hide()") } },
    { label: "Hide Others", keys: "⌥⌘H", command: function() { return root.evaluate("everest_actions.hide_others()") } },
    { separator: true },
    { label: "New Window", keys: "⌘N", command: function() { return root.evaluate("everest_actions.new_window()") } },
    { label: "Close Window", keys: "⌘W", command: function() { return root.dispatch("hl.dsp.window.close({ " + root.target() + " })") } },
    { label: "Minimize", keys: "⌘M", command: function() { return "omarchy-hyprland-window-minimize " + Util.shellQuote(root.address) } },
    { label: "Zoom", keys: "⌥⌘F", command: function() { return root.evaluate("everest_zoom(\"" + root.address + "\")") } },
    { label: "Enter Full Screen", keys: "⌃⌘F", command: function() { return root.dispatch("hl.dsp.window.fullscreen({ mode = \"fullscreen\", action = \"toggle\", " + root.target() + " })") } },
    { separator: true },
    { spaces: true },
    { separator: true },
    { label: "Search Actions…", keys: "⌘Space", command: function() { return "omarchy-shell everest.spotlight open" } },
    { separator: true },
    { label: "Quit " + root.appName, keys: "⌘Q", command: function() { return root.evaluate("everest_actions.quit()") } }
  ]

  // Spaces are numbered within the monitor's Omarchy block of ten.
  function moveToSpace(slot) {
    var base = root.workspaceId >= 1 ? Math.floor((root.workspaceId - 1) / 10) * 10 : 0
    root.run(root.dispatch("hl.dsp.window.move({ workspace = \"" + (base + slot) + "\", " + root.target() + " })"))
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: Style.space(260)
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: 0

      Repeater {
        model: root.items

        delegate: Item {
          id: row
          required property var modelData
          width: column.width
          height: modelData.separator ? Style.space(9) : modelData.spaces ? Style.space(52) : Style.space(30)

          Rectangle {
            visible: !!row.modelData.separator
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: Style.space(6)
            height: 1
            color: Qt.rgba(1, 1, 1, 0.1)
          }

          // Move to Space 1-5.
          Column {
            visible: !!row.modelData.spaces
            anchors.fill: parent
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(10)
            spacing: Style.space(4)

            Text {
              text: "Move to Space"
              color: Commons.Color.muted
              font.family: "Adwaita Sans"
              font.pixelSize: Style.space(11)
            }
            Row {
              spacing: Style.space(6)
              Repeater {
                model: 5
                delegate: Rectangle {
                  id: spaceButton
                  required property int index
                  readonly property int slot: index + 1
                  readonly property bool current: root.workspaceId >= 1 && ((root.workspaceId - 1) % 10) + 1 === slot
                  width: Style.space(36)
                  height: Style.space(24)
                  radius: Style.space(6)
                  color: spaceMouse.containsMouse ? Util.alpha(Commons.Color.accent, 0.85) : current ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.06)
                  Text {
                    anchors.centerIn: parent
                    text: String(spaceButton.slot)
                    color: spaceMouse.containsMouse ? "white" : Commons.Color.popups.text
                    font.family: "Adwaita Sans"
                    font.pixelSize: Style.space(12)
                    font.weight: Font.Medium
                  }
                  MouseArea {
                    id: spaceMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    enabled: !spaceButton.current
                    onClicked: root.moveToSpace(spaceButton.slot)
                  }
                }
              }
            }
          }

          Rectangle {
            visible: !row.modelData.separator && !row.modelData.spaces
            anchors.fill: parent
            radius: Style.space(6)
            color: itemMouse.containsMouse ? Util.alpha(Commons.Color.accent, 0.85) : "transparent"

            Text {
              anchors.left: parent.left
              anchors.leftMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              text: row.modelData.label || ""
              textFormat: Text.PlainText
              color: itemMouse.containsMouse ? "white" : Commons.Color.popups.text
              font.family: "Adwaita Sans"
              font.pixelSize: Style.space(13)
            }
            Text {
              anchors.right: parent.right
              anchors.rightMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              text: row.modelData.keys || ""
              color: itemMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.85) : Commons.Color.muted
              font.family: "Adwaita Sans"
              font.pixelSize: Style.space(12)
            }
            MouseArea {
              id: itemMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: if (row.modelData.command) root.run(row.modelData.command())
            }
          }
        }
      }
    }
  }
}
