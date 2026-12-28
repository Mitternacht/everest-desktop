import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "WindowLayouts.js" as Layouts

SettingsPage {
  id: pane
  readonly property string home: Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")
  property var items: []
  property var draft: ({})
  property var binds: []
  property string selected: "left"
  readonly property var entry: draft[selected] || { key: "" }
  readonly property var box: entry.box || []
  readonly property var members: selected === "pair" ? ["left", "right"]
    : selected === "grid" ? ["top-left", "top-right", "bottom-left", "bottom-right"] : []
  readonly property var parts: entry.key.split(" + ")
  readonly property var problem: Layouts.conflict(items, draft, binds)
  property string status: ""
  property bool writing: false
  property bool dirty: false

  readonly property var labels: ({
    "left": Commons.I18n.t("settings.windows.left"),
    "right": Commons.I18n.t("settings.windows.right"),
    "top": Commons.I18n.t("settings.windows.top"),
    "bottom": Commons.I18n.t("settings.windows.bottom"),
    "top-left": Commons.I18n.t("settings.windows.topLeft"),
    "top-right": Commons.I18n.t("settings.windows.topRight"),
    "bottom-left": Commons.I18n.t("settings.windows.bottomLeft"),
    "bottom-right": Commons.I18n.t("settings.windows.bottomRight"),
    "fill": Commons.I18n.t("settings.windows.fill"),
    "restore": Commons.I18n.t("settings.windows.restore"),
    "left-third": Commons.I18n.t("settings.windows.leftThird"),
    "middle-third": Commons.I18n.t("settings.windows.middleThird"),
    "right-third": Commons.I18n.t("settings.windows.rightThird"),
    "left-wide": Commons.I18n.t("settings.windows.leftWide"),
    "right-wide": Commons.I18n.t("settings.windows.rightWide"),
    "center": Commons.I18n.t("settings.windows.center"),
    "fullscreen": Commons.I18n.t("settings.windows.fullscreen"),
    "pair": Commons.I18n.t("settings.windows.pair"),
    "grid": Commons.I18n.t("settings.windows.grid"),
    "picker": Commons.I18n.t("settings.windows.picker"),
    "invalid": Commons.I18n.t("settings.windows.invalid"),
    "reserved": Commons.I18n.t("settings.windows.reserved"),
    "duplicate": Commons.I18n.t("settings.windows.duplicate")
  })

  function edit(key, rect) {
    var copy = Object.assign({}, draft)
    copy[selected] = { key: key, box: rect }
    draft = copy
    status = ""
    dirty = true
  }

  function toggle(mod) {
    var mods = Layouts.modifiers.filter(function(m) {
      return (pane.parts.indexOf(m) >= 0) !== (m === mod)
    })
    edit(mods.concat(parts[parts.length - 1] || "LEFT").join(" + "), entry.box)
  }

  FileView {
    id: catalog
    path: pane.omarchyPath + "/default/everest/window-layouts.json"
    blockLoading: true
  }
  FileView {
    id: config
    path: pane.home + "/omarchy/window-layouts.json"
    blockLoading: true
    atomicWrites: true
    printErrors: false
    onSaved: {
      pane.dirty = false
      reloadQueue.run(["hyprctl", "reload"])
    }
    onSaveFailed: {
      pane.writing = false
      pane.status = Commons.I18n.t("settings.windows.failed")
    }
  }
  CommandRead {
    id: currentBinds
    command: ["hyprctl", "-j", "binds"]
    onRead: function(text) {
      var data = Layouts.parse(text, [])
      pane.binds = Array.isArray(data) ? data : []
    }
  }
  CommandQueue {
    id: reloadQueue
    onFinished: function(command, code, error) {
      pane.writing = false
      pane.status = code === 0 ? Commons.I18n.t("settings.windows.saved") : Commons.I18n.t("settings.windows.restart")
      currentBinds.refresh()
    }
  }
  Component.onCompleted: {
    var list = Layouts.parse(catalog.text(), [])
    draft = Layouts.load(list, Layouts.parse(config.text(), {}))
    items = list
    if (!list.length) status = Commons.I18n.t("settings.windows.failed")
  }

  SettingsGroup {
    heading: Commons.I18n.t("settings.windows.action")
    enabled: !pane.writing && pane.items.length > 0
    SettingsRow {
      label: Commons.I18n.t("settings.windows.choose")
      Dropdown {
        showLabel: false
        width: Style.space(216)
        options: pane.items.map(function(item) { return { value: item.id, label: pane.labels[item.id] } })
        value: pane.selected
        onChanged: function(value) { pane.selected = value }
      }
    }
    SettingsRow {
      label: Commons.I18n.t("settings.windows.shortcut")
      description: pane.entry.key || Commons.I18n.t("settings.windows.off")
      Button {
        text: Commons.I18n.t("settings.windows.clear")
        focusable: true
        bordered: true
        onClicked: pane.edit("", pane.entry.box)
      }
      below: Flow {
        width: parent.width
        spacing: Style.space(6)
        Repeater {
          model: Layouts.modifiers
          delegate: Button {
            required property string modelData
            text: modelData
            focusable: true
            bordered: true
            selected: pane.parts.indexOf(modelData) >= 0
            onClicked: pane.toggle(modelData)
          }
        }
        Dropdown {
          width: Style.space(122)
          showLabel: false
          options: Layouts.keys
          value: pane.parts[pane.parts.length - 1]
          onChanged: function(value) {
            pane.edit(pane.parts.slice(0, -1).concat(value).join(" + "), pane.entry.box)
          }
        }
      }
    }
  }

  SettingsGroup {
    visible: pane.members.length > 0
    heading: Commons.I18n.t("settings.windows.region")
    note: Commons.I18n.t("settings.windows.members")
    Item {
      width: parent.width
      height: groupPreview.height + Style.space(28)
      Rectangle {
        id: groupPreview
        anchors.centerIn: parent
        width: Math.min(parent.width - Style.space(28), Style.space(384))
        height: width * 0.5625
        color: Util.alpha(Commons.Color.foreground, 0.06)
        radius: Style.space(5)
        LayoutMirroring.enabled: false
        Repeater {
          model: pane.members
          delegate: Rectangle {
            required property string modelData
            required property int index
            readonly property var region: pane.draft[modelData].box
            x: region[0] * parent.width / 12 + 2
            y: region[1] * parent.height / 12 + 2
            width: (region[2] - region[0]) * parent.width / 12 - 4
            height: (region[3] - region[1]) * parent.height / 12 - 4
            radius: Style.space(5)
            color: Util.alpha(Commons.Color.accent, hover.hovered ? 0.45 : 0.2)
            border.color: Commons.Color.accent
            Accessible.role: Accessible.Button
            Accessible.name: pane.labels[modelData]
            activeFocusOnTab: true
            Keys.onReturnPressed: pane.selected = modelData
            border.width: activeFocus ? 3 : 1
            Text {
              anchors.centerIn: parent
              color: Commons.Color.foreground
              text: parent.index + 1
              font.pixelSize: Style.font.body
            }
            HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: pane.selected = parent.modelData }
          }
        }
      }
    }
  }

  SettingsGroup {
    visible: pane.box.length === 4
    enabled: !pane.writing
    heading: Commons.I18n.t("settings.windows.region")
    note: Commons.I18n.t("settings.windows.drag")
    Item {
      width: parent.width
      height: screenGrid.height + Style.space(28)
      Rectangle {
        id: screenGrid
        anchors.centerIn: parent
        width: Math.min(parent.width - Style.space(28), Style.space(384))
        height: width * 0.5625
        color: Util.alpha(Commons.Color.foreground, 0.06)
        radius: Style.space(5)
        LayoutMirroring.enabled: false
        Repeater {
          model: pane.box.length ? 144 : 0
          delegate: Rectangle {
            required property int index
            readonly property int col: index % 12
            readonly property int row: Math.floor(index / 12)
            x: col * parent.width / 12 + 1
            y: row * parent.height / 12 + 1
            width: parent.width / 12 - 2
            height: parent.height / 12 - 2
            radius: 2
            color: col >= pane.box[0] && col < pane.box[2] && row >= pane.box[1] && row < pane.box[3]
              ? Commons.Color.accent : Util.alpha(Commons.Color.foreground, 0.1)
          }
        }
        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.CrossCursor
          preventStealing: true
          property point start
          function update(mouse) {
            pane.edit(pane.entry.key, Layouts.rectangle(start.x, start.y, mouse.x / width, mouse.y / height))
          }
          onPressed: function(mouse) { start = Qt.point(mouse.x / width, mouse.y / height); update(mouse) }
          onPositionChanged: function(mouse) { if (pressed) update(mouse) }
        }
      }
    }
  }

  SettingsGroup {
    enabled: !pane.writing
    note: pane.problem ? pane.labels[pane.problem.kind].arg(pane.labels[pane.problem.id])
      + (pane.problem.other ? " (" + pane.labels[pane.problem.other] + ")" : "") : pane.status
    SettingsRow {
      label: Commons.I18n.t("settings.windows.changes")
      Button {
        text: Commons.I18n.t("settings.windows.reset")
        bordered: true
        focusable: true
        onClicked: {
          var item = pane.items.find(function(i) { return i.id === pane.selected })
          if (item) pane.edit(item.key, item.box)
        }
      }
      Button {
        text: Commons.I18n.t("settings.windows.apply")
        selected: true
        focusable: true
        enabled: pane.dirty && !pane.problem
        onClicked: {
          pane.writing = true
          config.setText(JSON.stringify(pane.draft, null, 2) + "\n")
        }
      }
    }
  }
}
