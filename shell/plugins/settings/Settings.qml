import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "SettingsModel.js" as Model

// Everest System Settings: one ordinary floating window, so it has titlebar
// traffic lights, minimizes to the Dock and switches like any app. The window
// stays unmapped and its content unbuilt until it is opened, and each pane lives
// only while it is selected.
Item {
  id: root

  property string omarchyPath: ""
  property var shell: null
  property var manifest: null

  property bool opened: false
  property string pane: Model.DEFAULT_PANE
  property bool closingFromHost: false
  readonly property var paneEntry: Model.paneById(pane)

  // The shell's panel lifecycle: `shell summon everest.settings '{"pane":"sound"}'`.
  function open(payloadJson) {
    var requested = ""
    try {
      requested = Model.resolvePane(JSON.parse(String(payloadJson || "{}")).pane)
    } catch (error) {
      requested = ""
    }
    show(requested)
  }

  function show(requested) {
    closingFromHost = false
    var wasOpen = opened
    opened = true
    if (requested !== "") pick(requested)
    if (wasOpen && !(Model.paneById(requested) || {}).opens) raise()
  }

  // Shows a pane the user asked for, and the window of its own if it has one.
  function pick(requested) {
    pane = requested
    var plugin = (Model.paneById(requested) || {}).opens
    if (plugin && shell && shell.pluginRegistry && shell.pluginRegistry.installedPlugins[plugin])
      Qt.callLater(function() { root.shell.summon(plugin, "{}") })
  }

  // A window already open comes forward, back from the Dock if it was
  // minimized there, as an application's settings window does on a Mac.
  function raise() {
    var title = Commons.I18n.t("settings.title")
    var windows = Hyprland.toplevels.values
    for (var i = 0; i < windows.length; i++) {
      var window = windows[i]
      // Among the shell's own windows, told apart by app id from any other
      // program's, the title says which one this is.
      if (!window.wayland || window.wayland.appId !== "org.quickshell" || window.title !== title) continue
      var selector = "window = \"address:0x" + window.address + "\""
      if (window.workspace && window.workspace.name === "special:minimized" && Hyprland.focusedWorkspace)
        Hyprland.dispatch("hl.dsp.window.move({ workspace = \"" + Hyprland.focusedWorkspace.id + "\", " + selector + " })")
      Hyprland.dispatch("hl.dsp.focus({ " + selector + " })")
      Hyprland.dispatch("hl.dsp.window.alter_zorder({ mode = \"top\", " + selector + " })")
      return
    }
  }

  function close() {
    closingFromHost = true
    opened = false
    closingFromHost = false
  }

  function requestClose() {
    if (shell && typeof shell.hide === "function") shell.hide("everest.settings")
    else close()
  }

  ShellIpc {
    target: "everest.settings"

    function open(pane: string): string {
      var requested = Model.resolvePane(pane)
      if (pane !== "" && requested === "") return "unknown pane"
      if (root.shell) root.shell.summon("everest.settings", JSON.stringify({ pane: requested }))
      else root.show(requested)
      return "ok"
    }

    function close(): string {
      root.requestClose()
      return "ok"
    }

    function current(): string {
      return root.opened ? root.pane : ""
    }
  }

  LazyLoader {
    active: root.opened

    FloatingWindow {
      id: window
      title: Commons.I18n.t("settings.title")
      // The window is one slab of the compositor's glass, titlebar and all
      // (macos-materials.lua), with the sidebar a pane of its own lying on it.
      // The pane side keeps more of the theme's background, as it is read
      // rather than glanced at. Without liquid glass that side is opaque and
      // only the sidebar is see-through; with blur off (Low Power Mode) the
      // sidebar is nearly solid too.
      color: "transparent"
      implicitWidth: 960
      implicitHeight: 680
      minimumSize: Qt.size(760, 480)

      onVisibleChanged: if (!visible && !root.closingFromHost && root.opened) root.requestClose()

      Binding { target: window.contentItem; property: "LayoutMirroring.enabled"; value: Commons.I18n.rightToLeft }
      Binding { target: window.contentItem; property: "LayoutMirroring.childrenInherit"; value: true }

      FocusScope {
        id: content
        anchors.fill: parent
        focus: true

        // Command chords reach an application as Control chords.
        Shortcut { sequences: ["Ctrl+W", "Ctrl+Q"]; onActivated: root.requestClose() }
        Shortcut { sequence: "Ctrl+F"; onActivated: sidebar.focusSearch() }
        Keys.onEscapePressed: root.requestClose()

        Component.onCompleted: sidebar.focusSearch()

        Rectangle {
          id: glass
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          anchors.left: parent.left
          width: Style.space(236)
          readonly property bool slab: Style.glassControls && sidePane.available
          color: slab ? body.color : Style.surfaceFill(Util.alpha(Commons.Color.pick("glass.tint", Commons.Color.background), Commons.Color.pickAlpha("glass.panel-alpha", 0.78)), Style.glassDrawn)

          GlassPad {
            id: sidePane
            visible: glass.slab
            anchors.margins: Style.space(8)
            swells: false
            corner: Style.space(16)
            rim: 0.35
            fill: Util.alpha(Commons.Color.foreground, 0.055)
          }

          Sidebar {
            id: sidebar
            anchors.fill: parent
            anchors.margins: glass.slab ? Style.space(8) : 0
            clip: glass.slab
            current: root.pane
            onPicked: function(pane) { root.pick(pane) }
            onWalked: function(pane) { root.pane = pane }
          }

          Rectangle {
            visible: !glass.slab
            anchors.right: parent.right
            width: 1
            height: parent.height
            color: Util.alpha(Commons.Color.foreground, 0.1)
          }
        }

        Rectangle {
          id: body
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          anchors.left: glass.right
          anchors.right: parent.right
          color: glass.slab ? Util.alpha(Commons.Color.background, 0.4) : Commons.Color.background

          Text {
            id: heading
            textFormat: Text.PlainText
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: Style.space(24)
            anchors.topMargin: Style.space(16)
            horizontalAlignment: Text.AlignLeft
            text: Model.paneTitle(root.pane, Commons.I18n.t)
            color: Commons.Color.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
            font.weight: Font.DemiBold
            elide: Text.ElideRight
          }

          Loader {
            id: paneLoader
            anchors.top: heading.bottom
            anchors.topMargin: Style.space(10)
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom

            property string shown: ""

            function load() {
              var entry = root.paneEntry
              if (!entry || shown === entry.id) return
              shown = entry.id
              var properties = { shell: root.shell, omarchyPath: root.omarchyPath }
              if (!entry.page) properties.glyph = String.fromCodePoint(entry.glyph)
              setSource(Qt.resolvedUrl((entry.page || "ComingSoonPane") + ".qml"), properties)
            }

            Component.onCompleted: load()

            Connections {
              target: root
              function onPaneChanged() { paneLoader.load() }
            }
          }
        }
      }
    }
  }
}
