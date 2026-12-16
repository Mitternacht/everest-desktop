import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../dock/DockModel.js" as DockModel
import "AppSwitchModel.js" as Model

Item {
  id: root
  property var shell: null
  property bool opened: false
  property var session: null
  // The near-clear card stands on glass the compositor draws behind it. With
  // blur off (Low Power Mode) nothing is drawn there, and the card keeps its
  // solid fill.
  readonly property bool opticalMaterial: Style.glassDrawn && !!shell && !!shell.shellConfig && !!shell.shellConfig.materials && shell.shellConfig.materials.layerGeometry === true
  readonly property var appLibrary: shell ? shell.appLibrary : null
  // App Exposé on Down needs the macOS profile's window management.
  readonly property bool windowManagement: Quickshell.env("EVEREST_WINDOW_MANAGEMENT") === "1"

  readonly property var terminalEntries: {
    var entries = DesktopEntries.applications.values
    var out = []
    for (var i = 0; i < entries.length; i++) {
      var entry = entries[i]
      if (entry.runInTerminal || String(entry.execString || "").indexOf("--app-id=") >= 0)
        out.push({ id: entry.id, execString: entry.execString, command: entry.command, runInTerminal: entry.runInTerminal })
    }
    return out
  }

  function entryFor(appId) {
    var entry = DesktopEntries.heuristicLookup(appId)
    if (entry) return entry
    var id = DockModel.claimingEntryId(appId, root.terminalEntries)
    return id ? DesktopEntries.byId(id) : null
  }

  readonly property var windows: {
    var out = []
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var client = toplevels[i]
      var window = client.wayland
      if (!window || !window.appId) continue
      var entry = root.entryFor(window.appId)
      var workspace = client.workspace
      var ipc = client.lastIpcObject || {}
      out.push({ appId: window.appId, desktopId: entry ? entry.id : "", address: client.address,
        name: entry ? entry.name : window.appId, icon: entry && entry.icon ? entry.icon : window.appId,
        parent: !!window.parent, workspaceId: workspace ? workspace.id : -1,
        minimized: !!workspace && DockModel.isMinimizedWorkspace(workspace.name),
        focusOrder: ipc.focusHistoryID !== undefined ? Number(ipc.focusHistoryID) : 999999,
        toplevel: window })
    }
    return out
  }

  readonly property var groups: Model.buildGroups(root.windows, Hyprland.activeToplevel ? Hyprland.activeToplevel.address : "")
  readonly property var selectedGroup: Model.selectedGroup(root.session, root.groups)
  readonly property int selectedIndex: session ? session.keys.indexOf(session.selectedKey) : -1

  onGroupsChanged: {
    if (!root.opened) return
    root.session = Model.reconcile(root.session, root.groups)
    if (root.session.keys.length === 0) root.cancel()
    else root.revealSelection()
  }

  function revealSelection() {
    Qt.callLater(function() {
      if (root.opened && root.selectedIndex >= 0) list.positionViewAtIndex(root.selectedIndex, ListView.Contain)
    })
  }

  function step(direction) {
    if (root.groups.length === 0) return
    root.session = Model.cycle(root.opened ? root.session : null, root.groups, direction)
    root.opened = true
    root.revealSelection()
    Qt.callLater(function() { if (root.opened) keyCatcher.forceActiveFocus() })
  }
  function next() { step(1) }
  function previous() { step(-1) }
  function open(payloadJson) {
    var payload = {}
    try { payload = JSON.parse(payloadJson || "{}") } catch (error) {}
    step(payload.direction < 0 ? -1 : 1)
  }
  function close() { cancel() }
  function cancel() { root.opened = false; root.session = null }

  // Down shows the selected application's windows in App Exposé, through the
  // macOS profile's window management, instead of switching to it.
  function expose() {
    if (!root.opened || !root.windowManagement) return
    var group = Model.selectedGroup(root.session, root.groups)
    var window = group && group.windows.length > 0 ? group.windows[0] : null
    root.cancel()
    if (!window || !/^[A-Za-z0-9._-]+$/.test(String(window.appId || ""))) return
    root.dismissOverlays()
    Hyprland.dispatch("everest_windows.expose(\"" + window.appId + "\")")
  }

  // Other exclusive overlays can remain mapped underneath this switcher.
  // Release those grabs before the asynchronous native focus dispatch; cancel
  // deliberately leaves the underlying overlay available to its user.
  function dismissOverlays() {
    var host = root.shell
    if (!host) return
    if (typeof host.isPluginOpen === "function" && typeof host.hide === "function") {
      ["omarchy.menu", "omarchy.clipboard", "omarchy.emojis", "omarchy.image-picker"].forEach(function(id) {
        if (host.isPluginOpen(id)) host.hide(id)
      })
    }
    var dock = typeof host.serviceFor === "function" ? host.serviceFor("omarchy.dock") : null
    if (dock && typeof dock.closeApps === "function") dock.closeApps()
  }

  function commit() {
    if (!root.opened) return
    var group = Model.selectedGroup(root.session, root.groups)
    var window = group && group.windows.length > 0 ? group.windows[0] : null
    root.cancel()
    if (!window) return
    root.dismissOverlays()
    // The dock already implements targeted focus, z-order and minimized
    // restoration. Share that path when it is available.
    var dock = root.shell ? root.shell.serviceFor("omarchy.dock") : null
    if (dock && typeof dock.bringForward === "function") {
      dock.bringForward(window)
      return
    }
    var address = Model.address(window.address)
    if (!address) return
    var target = "window = \"address:" + address + "\""
    var steps = []
    if (window.minimized) {
      var workspace = Hyprland.focusedWorkspace
      if (!workspace || workspace.id < 1) return
      steps.push("hl.dsp.window.move({ workspace = \"" + workspace.id + "\", " + target + " })")
    }
    steps.push("hl.dsp.focus({ " + target + " })")
    steps.push("hl.dsp.window.alter_zorder({ mode = \"top\", " + target + " })")
    Util.execArgv(["hyprctl", "--batch", steps.map(function(step) { return "dispatch " + step }).join("; ")])
  }

  function iconFor(group) {
    return group && root.appLibrary ? root.appLibrary.iconSource(group.icon) : ""
  }
  function groupFor(key) {
    for (var i = 0; i < root.groups.length; i++) if (root.groups[i].key === key) return root.groups[i]
    return null
  }
  function stateJson() {
    return JSON.stringify({ open: root.opened, selectedKey: root.session ? root.session.selectedKey : "",
      order: root.session ? root.session.keys : [], apps: root.groups.map(function(group) {
        return { key: group.key, name: group.name, windows: group.windows.map(function(window) { return Model.address(window.address) }),
          targetAddress: group.windows.length > 0 ? Model.address(group.windows[0].address) : "",
          minimized: group.windows.filter(function(window) { return window.minimized }).map(function(window) { return Model.address(window.address) }) }
      }) })
  }

  // Native model updates and socket events keep MRU and minimized membership
  // current. There is no timer and no background process while idle.
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (["activewindowv2", "openwindow", "closewindow", "movewindowv2", "windowtitlev2"].indexOf(event.name) >= 0)
        Hyprland.refreshToplevels()
    }
  }

  // qmllint disable unresolved-type
  GlobalShortcut { appid: "everest.app-switcher"; name: "next"; description: Commons.I18n.t("appSwitcher.next"); onPressed: root.next() }
  GlobalShortcut { appid: "everest.app-switcher"; name: "previous"; description: Commons.I18n.t("appSwitcher.previous"); onPressed: root.previous() }
  GlobalShortcut {
    appid: "everest.app-switcher"
    name: "commit"
    description: Commons.I18n.t("appSwitcher.activateSelected")
    onPressed: root.commit()
    // A global dispatcher invoked by a compositor release binding forwards
    // the released signal, including when the overlay has not mapped yet.
    onReleased: root.commit()
  }
  GlobalShortcut { appid: "everest.app-switcher"; name: "cancel"; description: Commons.I18n.t("appSwitcher.cancel"); onPressed: root.cancel() }
  GlobalShortcut { appid: "everest.app-switcher"; name: "expose"; description: Commons.I18n.t("appSwitcher.expose"); onPressed: root.expose() }
  // qmllint enable unresolved-type

  ShellIpc {
    target: "everest.app-switcher"
    function next(): void { root.next() }
    function previous(): void { root.previous() }
    function commit(): void { root.commit() }
    function cancel(): void { root.cancel() }
    function expose(): void { root.expose() }
    function state(): string { return root.stateJson() }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "everest-app-switcher"

    MouseArea { anchors.fill: parent; onClicked: root.cancel() }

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
      anchors.centerIn: parent
      width: Math.min(panel.width - Style.space(64), Math.max(Style.space(176), list.contentWidth + Style.space(32)))
      height: Style.space(156)
      radius: Style.space(24)
      color: Util.alpha(Commons.Color.pick("glass.tint", Commons.Color.background), root.opticalMaterial ? Commons.Color.pickAlpha("glass.panel-alpha", 0.86) : 0.94)
      borderSpec: root.opticalMaterial ? Border.none()
        : Border.surfaceSpec("menu", "border", Commons.Color.menu.border, Math.max(1, Style.space(1)))

      GlassRim { anchors.fill: parent; radius: parent.radius; visible: root.opticalMaterial && !cardMaterial.liquid }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true
        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          if (event.key === Qt.Key_Escape) root.cancel()
          else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.commit()
          else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)
            root.step(event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier) ? -1 : 1)
          else if (event.key === Qt.Key_Left) root.previous()
          else if (event.key === Qt.Key_Right) root.next()
          else if (event.key === Qt.Key_Down && root.windowManagement) root.expose()
          else return
          event.accepted = true
        }
      }

      ListView {
        id: list
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Style.space(16)
        width: Math.min(card.width - Style.space(32), contentWidth)
        height: Style.space(96)
        orientation: ListView.Horizontal
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        model: root.session ? root.session.keys : []
        currentIndex: root.selectedIndex
        delegate: Item {
          id: cell
          required property string modelData
          readonly property var group: root.groupFor(modelData)
          readonly property bool selected: root.session && root.session.selectedKey === modelData
          width: Style.space(88)
          height: list.height
          Accessible.role: Accessible.Button
          Accessible.name: group ? group.name : ""
          Rectangle {
            anchors.fill: parent
            anchors.margins: Style.space(3)
            radius: Style.space(10)
            color: cell.selected ? Commons.Color.menu.selectedBackground : "transparent"
          }
          Image {
            anchors.centerIn: parent
            width: Style.space(64)
            height: width
            sourceSize: Qt.size(width * 2, height * 2)
            source: root.iconFor(cell.group)
            fillMode: Image.PreserveAspectFit
            smooth: true
            mipmap: true
          }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              root.session = { keys: root.session.keys, selectedKey: cell.modelData }
              root.commit()
            }
          }
        }
      }

      Text {
        anchors.top: list.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Style.space(16)
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: root.selectedGroup ? root.selectedGroup.name : ""
        color: Commons.Color.menu.text
        font.family: Style.font.menuFamily
        font.pixelSize: Style.font.body
        font.letterSpacing: Style.tracking(Style.font.body)
        elide: Text.ElideRight
      }
    }
  }
}
