import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The toolbar of Command+Shift+5: what to take or record, the options, and the
// button that does it. While a timer runs it is a small card that counts down
// and lets the screen be used. It is a layer of its own over the picker's, so
// that only its cards are glass.
OverlayWindow {
  id: bar

  required property var picker
  readonly property bool counting: picker.phase === "counting"
  readonly property bool up: picker.mode === "toolbar" && (picker.phase === "picking" || counting)
  readonly property bool menuUp: up && picker.menuOpen && !counting
  readonly property var options: picker.options

  shown: up || glass.present
  shownKeyboardFocus: up && !counting ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
  WlrLayershell.namespace: "everest-screenshot-bar"
  mask: Region {
    item: bar.up ? card : null
    Region { item: bar.menuUp ? menuCard : null }
  }

  // Off the screen at once: what follows is a picture of it.
  function vanish() { glass.vanish() }

  readonly property var dock: picker.shell && typeof picker.shell.serviceFor === "function" ? picker.shell.serviceFor("omarchy.dock") : null
  readonly property real dockReserve: dock && typeof dock.bottomReserve === "function" ? dock.bottomReserve(bar.screen) : 0
  // Dragged out of the way of what is under it, until it is put away.
  property real shiftX: 0
  property real shiftY: 0
  onUpChanged: if (up) { shiftX = 0; shiftY = 0 }

  Item {
    anchors.fill: parent
    focus: true
    Keys.onPressed: function(event) { bar.picker.key(event, true) }
    Keys.onReleased: function(event) { bar.picker.key(event, false) }
  }

  OverlayGlass {
    id: glass
    layerWindow: bar
    shell: bar.picker.shell
    shown: bar.up
    quick: true
    GlassCard { item: card; radius: card.radius }
    GlassCard { item: menuCard; radius: menuCard.radius }
  }

  component Label: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.menuFamily
    font.pixelSize: Style.font.body
    font.letterSpacing: Style.tracking(Style.font.body)
    elide: Text.ElideRight
    maximumLineCount: 1
  }

  component Tool: Rectangle {
    id: toolButton
    required property string tool
    property string icon: tool
    property string label: ""
    property bool selected: bar.picker.tool === tool
    signal chosen()
    // The X is no tool: it puts the toolbar away.
    onChosen: if (tool !== "close") bar.picker.pickTool(tool)
    width: Style.space(38)
    height: Style.space(34)
    radius: Style.space(9)
    color: selected ? Util.alpha(Commons.Color.accent, 0.9)
      : area.containsMouse ? Util.alpha(Commons.Color.popups.text, 0.14) : "transparent"
    Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.InOutQuad } }
    Accessible.role: Accessible.RadioButton
    Accessible.name: label
    Accessible.checked: selected
    Accessible.onPressAction: chosen()

    ToolIcon {
      anchors.centerIn: parent
      name: toolButton.icon
      color: toolButton.selected ? Commons.Color.background : Commons.Color.popups.text
    }
    MouseArea {
      id: area
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: toolButton.chosen()
      onContainsMouseChanged: {
        if (containsMouse) bar.pointed = toolButton
        else if (bar.pointed === toolButton) bar.pointed = null
      }
    }
  }
  // The tool under the pointer, named above the toolbar.
  property var pointed: null

  component Push: Rectangle {
    id: push
    property alias text: pushLabel.text
    property bool strong: false
    signal clicked()
    width: Math.ceil(pushLabel.implicitWidth) + Style.space(26)
    height: Style.space(34)
    radius: Style.space(9)
    color: Util.alpha(strong ? Commons.Color.accent : Commons.Color.popups.text, strong ? (pushArea.containsMouse ? 1 : 0.9) : (pushArea.containsMouse ? 0.2 : 0.1))
    Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.InOutQuad } }
    Accessible.role: Accessible.Button
    Accessible.name: text
    Accessible.onPressAction: clicked()
    Label {
      id: pushLabel
      anchors.centerIn: parent
      color: push.strong ? Commons.Color.background : Commons.Color.popups.text
      font.weight: push.strong ? Font.DemiBold : Font.Medium
    }
    MouseArea {
      id: pushArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: push.clicked()
    }
  }

  component Rule: Rectangle {
    width: 1
    height: Style.space(22)
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    color: Util.alpha(Commons.Color.popups.text, 0.18)
  }

  BorderSurface {
    id: card
    readonly property int pad: Style.space(8)
    readonly property Item content: bar.counting ? counter : tools
    width: Math.ceil(content.implicitWidth) + pad * 2
    height: Math.ceil(content.implicitHeight) + pad * 2
    readonly property real restX: (parent.width - width) / 2
    readonly property real restY: parent.height - height - (bar.dockReserve > 0 ? bar.dockReserve + Style.space(12) : Style.space(67))
    x: Math.max(0, Math.min(parent.width - width, Math.round(restX + bar.shiftX)))
    y: Math.max(0, Math.min(parent.height - height, Math.round(restY + bar.shiftY)))
    visible: bar.up || glass.present
    color: glass.fill(Commons.Color.popups.background)
    borderSpec: glass.border(Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2))))
    radius: glass.corner(Style.cornerRadius, Style.space(17))
    Accessible.role: Accessible.ToolBar
    Accessible.name: Commons.I18n.t("screenshot.title")

    MouseArea {
      // From the pointer's place on the screen: at the screen's edge the
      // toolbar stops and the pointer goes on.
      property point from: Qt.point(0, 0)
      anchors.fill: parent
      onPressed: function(event) {
        bar.picker.menuOpen = false
        // Where it stands, not how far past an edge it was dragged before.
        bar.shiftX = card.x - card.restX
        bar.shiftY = card.y - card.restY
        var at = mapToItem(null, event.x, event.y)
        from = Qt.point(at.x - bar.shiftX, at.y - bar.shiftY)
      }
      onPositionChanged: function(event) {
        var at = mapToItem(null, event.x, event.y)
        bar.shiftX = at.x - from.x
        bar.shiftY = at.y - from.y
      }
    }

    Row {
      id: tools
      x: card.pad
      y: card.pad
      visible: !bar.counting
      opacity: glass.reveal
      spacing: Style.space(8)

      Tool {
        tool: "close"
        width: Style.space(30)
        selected: false
        label: Commons.I18n.t("screenshot.close")
        onChosen: bar.picker.cancel()
      }
      Rule {}
      Row {
        spacing: Style.space(2)
        Tool { tool: "screen"; label: Commons.I18n.t("screenshot.screen") }
        Tool { tool: "window"; label: Commons.I18n.t("screenshot.window") }
        Tool { tool: "selection"; label: Commons.I18n.t("screenshot.selection") }
      }
      Rule {}
      Row {
        spacing: Style.space(2)
        visible: !bar.picker.recording
        Tool { tool: "record-screen"; label: Commons.I18n.t("screenshot.recordScreen") }
        Tool { tool: "record-window"; label: Commons.I18n.t("screenshot.recordWindow") }
        Tool { tool: "record-selection"; label: Commons.I18n.t("screenshot.recordSelection") }
      }
      Push {
        visible: bar.picker.recording
        text: Commons.I18n.t("screenshot.stopRecording")
        onClicked: bar.picker.stopRecording()
      }
      Rule {}
      Push {
        id: optionsButton
        text: Commons.I18n.t("screenshot.options")
        onClicked: bar.picker.menuOpen = !bar.picker.menuOpen
      }
      // It keeps its place and width under every tool, or the tools would move
      // from under the pointer. A window is taken by clicking it.
      Push {
        id: go
        readonly property string capture: Commons.I18n.t("screenshot.capture")
        readonly property string record: Commons.I18n.t("screenshot.record")
        width: Math.ceil(Math.max(captureWidth.width, recordWidth.width)) + Style.space(26)
        strong: true
        enabled: bar.picker.target !== "window"
        opacity: enabled ? 1 : 0.4
        text: bar.picker.recordsTool ? record : capture
        onClicked: bar.picker.captureChosen()
        TextMetrics { id: captureWidth; text: go.capture; font.family: Style.font.menuFamily; font.pixelSize: Style.font.body; font.weight: Font.DemiBold }
        TextMetrics { id: recordWidth; text: go.record; font.family: Style.font.menuFamily; font.pixelSize: Style.font.body; font.weight: Font.DemiBold }
      }
    }

    Row {
      id: counter
      x: card.pad
      y: card.pad
      visible: bar.counting
      spacing: Style.space(8)
      Label {
        width: Style.space(38)
        height: Style.space(34)
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        text: Commons.I18n.formatNumber(bar.picker.countdown)
        font.pixelSize: Style.font.title
        font.weight: Font.DemiBold
        font.features: { "tnum": 1 }
      }
      Push { text: Commons.I18n.t("screenshot.cancel"); onClicked: bar.picker.cancel() }
    }
  }

  // What the tool under the pointer does, or how to take a window.
  Rectangle {
    readonly property string text: bar.pointed ? bar.pointed.label
      : bar.picker.target === "window" ? (bar.picker.recordsTool ? Commons.I18n.t("screenshot.clickToRecord") : Commons.I18n.t("screenshot.clickToCapture")) : ""
    visible: bar.up && !bar.counting && !bar.menuUp && text !== ""
    anchors.horizontalCenter: card.horizontalCenter
    anchors.bottom: card.top
    anchors.bottomMargin: Style.space(8)
    width: Math.ceil(hint.implicitWidth) + Style.space(18)
    height: Style.space(24)
    radius: height / 2
    opacity: glass.reveal
    color: Util.alpha(Commons.Color.background, 0.88)
    Label { id: hint; anchors.centerIn: parent; text: parent.text; color: Commons.Color.foreground; font.pixelSize: Style.font.bodySmall }
  }

  component Section: Label {
    height: Style.space(24)
    verticalAlignment: Text.AlignVCenter
    leftPadding: Style.spacing.controlPaddingX
    color: Style.secondaryInk(Commons.Color.popups.text)
    font.pixelSize: Style.font.caption
    font.weight: Font.DemiBold
  }

  component Switch: PopupMenuRow {
    required property string option
    checked: bar.options[option] === true
    onTriggered: bar.picker.choose(option, !checked)
  }

  BorderSurface {
    id: menuCard
    readonly property int pad: Style.space(6)
    // Which parts show, before they do: a picture is saved, a recording heard.
    readonly property bool stills: !bar.picker.recordsTool
    width: Math.max(Style.space(210), Math.ceil(menuColumn.widest) + pad * 2)
    height: Math.ceil(menuColumn.implicitHeight) + pad * 2
    x: Math.max(Style.space(8), Math.min(parent.width - width - Style.space(8), Math.round(card.x + tools.x + optionsButton.x + optionsButton.width / 2 - width / 2)))
    y: card.y - height - Style.space(10) >= Style.space(8) ? card.y - height - Style.space(10) : card.y + card.height + Style.space(10)
    visible: bar.menuUp
    color: glass.fill(Commons.Color.popups.background)
    borderSpec: glass.border(Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2))))
    radius: glass.corner(Style.cornerRadius, Style.space(15))
    Accessible.role: Accessible.PopupMenu
    Accessible.name: Commons.I18n.t("screenshot.options")

    MouseArea { anchors.fill: parent }

    Column {
      id: menuColumn
      x: menuCard.pad
      y: menuCard.pad
      width: menuCard.width - menuCard.pad * 2
      readonly property real widest: {
        var most = 0
        for (var i = 0; i < children.length; i++) most = Math.max(most, children[i].contentWidth || 0)
        return most
      }

      Section { visible: menuCard.stills; text: Commons.I18n.t("screenshot.saveTo") }
      Repeater {
        model: menuCard.stills ? [
          { value: "screenshots", label: Commons.I18n.t("screenshot.toScreenshots") }, { value: "documents", label: Commons.I18n.t("screenshot.toDocuments") },
          { value: "downloads", label: Commons.I18n.t("screenshot.toDownloads") }, { value: "clipboard", label: Commons.I18n.t("screenshot.toClipboard") }
        ] : []
        delegate: PopupMenuRow {
          required property var modelData
          text: modelData.label
          checked: bar.options.to === modelData.value
          onTriggered: bar.picker.choose("to", modelData.value)
        }
      }

      Section { text: Commons.I18n.t("screenshot.timer") }
      Repeater {
        model: [0, 5, 10]
        delegate: PopupMenuRow {
          required property int modelData
          text: modelData === 0 ? Commons.I18n.t("screenshot.noTimer") : Commons.I18n.tn("screenshot.seconds", modelData).arg(Commons.I18n.formatNumber(modelData))
          checked: bar.options.delay === modelData
          onTriggered: bar.picker.choose("delay", modelData)
        }
      }

      Section { visible: !menuCard.stills; text: Commons.I18n.t("screenshot.audio") }
      Switch { visible: !menuCard.stills; option: "microphone"; text: Commons.I18n.t("screenshot.microphone") }
      Switch { visible: !menuCard.stills; option: "sound"; text: Commons.I18n.t("screenshot.sound") }

      Section { text: Commons.I18n.t("screenshot.options") }
      Switch { visible: menuCard.stills; option: "thumbnail"; text: Commons.I18n.t("screenshot.thumbnail") }
      Switch { option: "remember"; text: Commons.I18n.t("screenshot.remember") }
      Switch { visible: menuCard.stills; option: "pointer"; text: Commons.I18n.t("screenshot.pointer") }
    }
  }
}
