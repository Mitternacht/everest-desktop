import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "SpotlightModel.js" as Model

// Spotlight for Everest: one search box on Command+Space for applications,
// open windows, a calculator, every Omarchy setting and action, files and
// folders from the localsearch index, and a web search. Return opens the
// selected row, Ctrl+Return shows a file in Files, Escape closes.
Item {
  id: root
  property var shell: null
  property bool opened: false
  property string query: ""
  property int selected: -1
  property var results: []
  property var fileResults: []
  property int fileRevision: 0
  property var menuDefault: ({})
  property var menuUser: ({})

  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string omarchyPath: Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"
  readonly property var appLibrary: shell ? shell.appLibrary : null
  readonly property var menuRows: Model.menuRows([root.menuDefault, root.menuUser])
  readonly property int rowHeight: Style.space(44)
  readonly property int headerHeight: Style.space(26)

  // Opens empty, or with `initial` already typed (used by the search IPC).
  function open(initial) {
    var text = String(initial || "")
    root.results = []
    root.fileResults = []
    root.selected = -1
    root.opened = true
    field.text = text
    root.query = text
    Qt.callLater(function() { field.forceActiveFocus() })
  }
  function close() { root.opened = false }
  function toggle() { if (root.opened) root.close(); else root.open() }

  // ---------------------------------------------------------------------------
  // Sources

  FileView {
    path: root.omarchyPath + "/default/omarchy/omarchy-menu.jsonc"
    watchChanges: true
    printErrors: false
    onLoaded: root.menuDefault = Model.parseMenu(text())
    onFileChanged: reload()
  }
  FileView {
    path: root.home + "/.config/omarchy/extensions/omarchy-menu.jsonc"
    watchChanges: true
    printErrors: false
    onLoaded: root.menuUser = Model.parseMenu(text())
    onLoadFailed: root.menuUser = ({})
    onFileChanged: reload()
  }

  function iconFor(name, fallback) {
    var value = String(name || "")
    if (root.appLibrary && typeof root.appLibrary.iconSource === "function" && value) return root.appLibrary.iconSource(value)
    if (value.charAt(0) === "/") return "file://" + value
    var themed = value ? Quickshell.iconPath(value, true) : ""
    return themed.length > 0 ? themed : Quickshell.iconPath(fallback || "application-x-executable", true)
  }

  function fileIcon(file) {
    if (file.folder_) return root.iconFor("folder")
    var ext = (file.name.split(".").pop() || "").toLowerCase()
    if (/^(png|jpe?g|gif|webp|svg|heic|bmp|tiff?)$/.test(ext)) return root.iconFor("image-x-generic", "text-x-generic")
    if (/^(mp3|flac|ogg|wav|m4a|opus)$/.test(ext)) return root.iconFor("audio-x-generic", "text-x-generic")
    if (/^(mp4|mkv|webm|mov|avi)$/.test(ext)) return root.iconFor("video-x-generic", "text-x-generic")
    if (ext === "pdf") return root.iconFor("application-pdf", "text-x-generic")
    if (/^(zip|tar|gz|zst|xz|7z|rar)$/.test(ext)) return root.iconFor("package-x-generic", "text-x-generic")
    if (/^(js|ts|py|sh|lua|qml|c|cpp|h|rs|go|swift|json|html|css|toml|ya?ml)$/.test(ext)) return root.iconFor("text-x-script", "text-x-generic")
    return root.iconFor("text-x-generic")
  }

  function rebuild() {
    var q = root.query.trim()
    var rows = []
    if (!q) {
      root.results = rows
      root.selected = -1
      return
    }

    var candidates = []

    // Applications.
    var entries = DesktopEntries.applications.values
    for (var i = 0; i < entries.length; i++) {
      var entry = entries[i]
      if (entry.noDisplay) continue
      var s = Model.bestScore(q, [entry.name, { text: entry.genericName || "", weight: 0.7 }, { text: entry.keywords || [], weight: 0.6 }, { text: entry.id, weight: 0.5 }])
      if (s >= 20) candidates.push({ kind: "app", score: s + 5, title: entry.name, subtitle: entry.genericName || "Application", icon: root.iconFor(entry.icon), entry: entry })
    }

    // Open windows, minimized ones included.
    var toplevels = Hyprland.toplevels.values
    for (var w = 0; w < toplevels.length; w++) {
      var client = toplevels[w]
      var window = client.wayland
      if (!window || !window.appId || window.parent) continue
      var workspace = client.workspace
      if (workspace && workspace.name && workspace.name.indexOf("special:") === 0 && workspace.name !== "special:minimized") continue
      var appEntry = DesktopEntries.heuristicLookup(window.appId)
      var appName = appEntry ? appEntry.name : window.appId
      var ws = Model.bestScore(q, [window.title || "", { text: appName, weight: 0.8 }])
      if (ws >= 40) candidates.push({ kind: "window", score: ws - 5, title: window.title || appName,
        subtitle: appName + (workspace && workspace.name === "special:minimized" ? " · minimized" : workspace ? " · Space " + workspace.name : ""),
        icon: root.iconFor(appEntry ? appEntry.icon : window.appId), address: client.address, minimized: !!workspace && workspace.name === "special:minimized" })
    }

    // Omarchy settings and actions.
    var menu = root.menuRows
    for (var m = 0; m < menu.length; m++) {
      var row = menu[m]
      var ms = Model.bestScore(q, [row.label, { text: row.keywords, weight: 0.7 }, { text: row.path, weight: 0.4 }])
      if (ms >= 50) candidates.push({ kind: "menu", score: ms - 8 - (row.penalty || 0), title: row.label, subtitle: row.path ? row.path : "Omarchy", glyph: row.icon, id: row.id })
    }

    candidates.sort(function(a, b) { return b.score - a.score })

    var calc = Model.calculate(q)
    if (calc !== null) {
      rows.push({ header: "Calculator" })
      rows.push({ kind: "calc", title: Model.formatNumber(calc), subtitle: q + " — Return copies the result", glyph: "=" })
    }

    if (candidates.length > 0 && calc === null) {
      rows.push({ header: "Top Hit" })
      rows.push(candidates[0])
    }
    var groups = [
      { kind: "app", header: "Applications", limit: 5 },
      { kind: "window", header: "Windows", limit: 4 },
      { kind: "menu", header: "Settings & Actions", limit: 5 }
    ]
    for (var g = 0; g < groups.length; g++) {
      var group = groups[g]
      var picked = candidates.filter(function(c, index) { return c.kind === group.kind && !(calc === null && index === 0) }).slice(0, group.limit)
      if (picked.length === 0) continue
      rows.push({ header: group.header })
      for (var p = 0; p < picked.length; p++) rows.push(picked[p])
    }

    var folders = root.fileResults.filter(function(f) { return f.folder_ }).slice(0, 3)
    var files = root.fileResults.filter(function(f) { return !f.folder_ }).slice(0, 6)
    if (folders.length + files.length > 0) {
      rows.push({ header: "Files" })
      folders.concat(files).forEach(function(f) {
        rows.push({ kind: "file", title: f.name, subtitle: Model.shortenHome(f.folder, root.home), icon: root.fileIcon(f), path: f.path })
      })
    }

    rows.push({ header: "Web" })
    rows.push({ kind: "web", title: "Search the web for “" + q + "”", subtitle: "DuckDuckGo", icon: root.iconFor("web-browser", "applications-internet"), query: q })

    root.results = rows
    root.selected = root.firstSelectable(0, 1)
  }

  function firstSelectable(from, step) {
    for (var i = from; i >= 0 && i < root.results.length; i += step) if (!root.results[i].header) return i
    return -1
  }

  function move(step) {
    if (root.results.length === 0) return
    var next = root.selected
    for (var n = 0; n < root.results.length; n++) {
      next = (next + step + root.results.length) % root.results.length
      if (!root.results[next].header) break
    }
    root.selected = next
    list.positionViewAtIndex(Math.max(0, next - (step < 0 ? 1 : 0)), ListView.Contain)
  }

  onQueryChanged: {
    root.rebuild()
    root.fileRevision++
    if (root.query.trim().length >= 2) fileTimer.restart()
    else root.fileResults = []
  }
  onFileResultsChanged: if (root.opened) root.rebuild()

  // File search runs once typing pauses, never while idle.
  Timer {
    id: fileTimer
    interval: 140
    repeat: false
    onTriggered: {
      fileProc.revision = root.fileRevision
      fileProc.collected = ""
      fileProc.command = ["sh", "-c", "localsearch search -s -l 4 -- \"$1\"; echo '--files--'; localsearch search -f -l 8 -- \"$1\"", "sh", root.query.trim()]
      fileProc.running = true
    }
  }
  Process {
    id: fileProc
    property int revision: 0
    property string collected: ""
    stdout: SplitParser { onRead: function(data) { fileProc.collected += data + "\n" } }
    onExited: {
      if (fileProc.revision !== root.fileRevision || !root.opened) return
      var parts = fileProc.collected.split("--files--")
      var folders = Model.parseFiles(parts[0]).map(function(f) { f.folder_ = true; return f })
      var seen = {}
      folders.forEach(function(f) { seen[f.path] = true })
      // A folder can match both queries; list it once, as a folder.
      var files = Model.parseFiles(parts[1] || "").filter(function(f) { return !seen[f.path] })
      root.fileResults = folders.concat(files)
    }
  }

  // ---------------------------------------------------------------------------
  // Actions

  function run(command) { Util.execDetached(command) }

  function activate(index, reveal) {
    var row = root.results[index]
    if (!row || row.header) return
    root.close()
    if (row.kind === "app") {
      var entry = row.entry
      if (root.appLibrary && typeof root.appLibrary.launch === "function") root.appLibrary.launch(entry.id, entry.name)
      else if (entry.runInTerminal) root.run("omarchy-launch-tui " + (entry.command || []).filter(function(w) { return !/^%[a-zA-Z]$/.test(String(w)) }).map(function(w) { return Util.shellQuote(w) }).join(" "))
      else root.run("uwsm-app -- gtk-launch " + Util.shellQuote(entry.id + ".desktop"))
    } else if (row.kind === "window") {
      var address = String(row.address || "")
      if (address.indexOf("0x") !== 0) address = "0x" + address
      var target = "window = \"address:" + address + "\""
      var steps = []
      if (row.minimized && Hyprland.focusedWorkspace) steps.push("hl.dsp.window.move({ workspace = \"" + Hyprland.focusedWorkspace.id + "\", " + target + " })")
      steps.push("hl.dsp.focus({ " + target + " })")
      steps.push("hl.dsp.window.alter_zorder({ mode = \"top\", " + target + " })")
      root.run(steps.map(function(step) { return "hyprctl dispatch " + Util.shellQuote(step) }).join(" && "))
    } else if (row.kind === "calc") {
      root.run("printf %s " + Util.shellQuote(row.title) + " | wl-copy")
    } else if (row.kind === "menu") {
      root.run("omarchy-menu summon " + Util.shellQuote(row.id))
    } else if (row.kind === "file") {
      if (reveal) root.run("uwsm-app -- nautilus --select " + Util.shellQuote(row.path))
      else root.run("uwsm-app -- xdg-open " + Util.shellQuote(row.path))
    } else if (row.kind === "web") {
      root.run("uwsm-app -- xdg-open " + Util.shellQuote("https://duckduckgo.com/?q=" + encodeURIComponent(row.query)))
    }
  }

  function stateJson() {
    return JSON.stringify({ open: root.opened, query: root.query, selected: root.selected,
      results: root.results.map(function(r) { return r.header ? { header: r.header } : { kind: r.kind, title: r.title, subtitle: r.subtitle } }) })
  }

  GlobalShortcut { appid: "everest.spotlight"; name: "toggle"; description: "Spotlight"; onPressed: root.toggle() }

  ShellIpc {
    target: "everest.spotlight"
    function toggle(): void { root.toggle() }
    function open(): void { root.open() }
    function close(): void { root.close() }
    function search(text: string): void { root.open(text) }
    function move(step: int): void { root.move(step) }
    function activate(): void { root.activate(root.selected, false) }
    function state(): string { return root.stateJson() }
  }

  // ---------------------------------------------------------------------------
  // Overlay

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "everest-spotlight"

    MouseArea { anchors.fill: parent; onClicked: root.close() }

    BorderSurface {
      id: card
      anchors.horizontalCenter: parent.horizontalCenter
      y: Math.round(panel.height * 0.2)
      width: Math.min(panel.width - Style.space(64), Style.space(680))
      height: fieldRow.height + (root.results.length > 0 ? divider.height + Math.min(list.contentHeight, Style.space(460)) + Style.space(8) : 0)
      radius: Style.space(22)
      color: Util.alpha(Commons.Color.pick("glass.tint", Commons.Color.background), 0.86)
      borderSpec: Border.flat(Qt.rgba(1, 1, 1, 0.14), 1)

      // Swallow clicks so only clicks outside the card close it.
      MouseArea { anchors.fill: parent }

      Item {
        id: fieldRow
        width: parent.width
        height: Style.space(58)

        Text {
          id: glass
          anchors.left: parent.left
          anchors.leftMargin: Style.space(20)
          anchors.verticalCenter: parent.verticalCenter
          text: "⌕"
          color: Commons.Color.muted
          font.pixelSize: Style.space(24)
        }

        TextInput {
          id: field
          anchors.left: glass.right
          anchors.leftMargin: Style.space(12)
          anchors.right: parent.right
          anchors.rightMargin: Style.space(20)
          anchors.verticalCenter: parent.verticalCenter
          color: Commons.Color.menu.text
          selectionColor: Util.alpha(Commons.Color.accent, 0.4)
          font.family: "Adwaita Sans"
          font.pixelSize: Style.space(22)
          clip: true
          focus: true
          onTextChanged: root.query = text

          Text {
            anchors.fill: parent
            verticalAlignment: Text.AlignVCenter
            visible: field.text.length === 0
            text: "Spotlight Search"
            color: Commons.Color.muted
            font: field.font
          }

          Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) root.close()
            else if (event.key === Qt.Key_Down || (event.key === Qt.Key_Tab && !(event.modifiers & Qt.ShiftModifier))) root.move(1)
            else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) root.move(-1)
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.activate(root.selected, (event.modifiers & Qt.ControlModifier) !== 0)
            else return
            event.accepted = true
          }
        }
      }

      Rectangle {
        id: divider
        anchors.top: fieldRow.bottom
        width: parent.width
        height: root.results.length > 0 ? 1 : 0
        color: Qt.rgba(1, 1, 1, 0.08)
      }

      ListView {
        id: list
        anchors.top: divider.bottom
        anchors.topMargin: Style.space(4)
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Style.space(8)
        height: Math.min(contentHeight, Style.space(460))
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: root.results

        delegate: Item {
          id: rowItem
          required property var modelData
          required property int index
          readonly property bool isHeader: !!modelData.header
          readonly property bool isSelected: index === root.selected
          width: list.width
          height: isHeader ? root.headerHeight : root.rowHeight

          Text {
            visible: rowItem.isHeader
            anchors.left: parent.left
            anchors.leftMargin: Style.space(12)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Style.space(4)
            text: rowItem.modelData.header || ""
            color: Commons.Color.muted
            font.family: "Adwaita Sans"
            font.pixelSize: Style.space(11)
            font.weight: Font.DemiBold
          }

          Rectangle {
            visible: !rowItem.isHeader
            anchors.fill: parent
            radius: Style.space(10)
            color: rowItem.isSelected ? Util.alpha(Commons.Color.accent, 0.85) : (rowMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.06) : "transparent")
          }

          Item {
            id: iconBox
            visible: !rowItem.isHeader
            anchors.left: parent.left
            anchors.leftMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(28)
            height: width

            Image {
              anchors.fill: parent
              visible: !!rowItem.modelData.icon
              source: rowItem.modelData.icon || ""
              sourceSize: Qt.size(width * 2, height * 2)
              fillMode: Image.PreserveAspectFit
              smooth: true
              mipmap: true
            }
            Text {
              anchors.centerIn: parent
              visible: !rowItem.modelData.icon && !!rowItem.modelData.glyph
              text: rowItem.modelData.glyph || ""
              color: rowItem.isSelected ? "white" : Commons.Color.menu.text
              font.family: Style.font.menuFamily
              font.pixelSize: Style.space(18)
            }
          }

          Column {
            visible: !rowItem.isHeader
            anchors.left: iconBox.right
            anchors.leftMargin: Style.space(12)
            anchors.right: parent.right
            anchors.rightMargin: Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(1)

            Text {
              width: parent.width
              text: rowItem.modelData.title || ""
              color: rowItem.isSelected ? "white" : Commons.Color.menu.text
              font.family: "Adwaita Sans"
              font.pixelSize: Style.space(14)
              font.weight: Font.Medium
              elide: Text.ElideRight
              textFormat: Text.PlainText
            }
            Text {
              width: parent.width
              visible: text.length > 0
              text: rowItem.modelData.subtitle || ""
              color: rowItem.isSelected ? Qt.rgba(1, 1, 1, 0.8) : Commons.Color.muted
              font.family: "Adwaita Sans"
              font.pixelSize: Style.space(11)
              elide: Text.ElideMiddle
              textFormat: Text.PlainText
            }
          }

          MouseArea {
            id: rowMouse
            anchors.fill: parent
            enabled: !rowItem.isHeader
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: function(mouse) { root.activate(rowItem.index, (mouse.modifiers & Qt.ControlModifier) !== 0) }
          }
        }
      }
    }
  }
}
