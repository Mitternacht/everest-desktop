import QtQuick
import Quickshell
import Quickshell.Io
import "../settings/WindowLayouts.js" as Layouts
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The green traffic light's menu, as on a Mac: resting the pointer on the
// button shows where the window can go, and a click on the button itself
// still enters full screen. The titlebars build posts hyprbarsbutton events
// as the pointer arrives on and leaves a button that names this menu; the
// choices dispatch to default/hypr/macos-windows.lua. Nothing runs while the
// pointer is elsewhere: no timer but the open and close delays, no process.
Item {
  id: root
  property var shell: null

  property string address: ""
  property string monitorName: ""
  property rect button: Qt.rect(0, 0, 0, 0)
  property bool overButton: false
  property bool shown: false
  // The near-clear card stands on glass the compositor draws behind it. With
  // blur off (Low Power Mode) nothing is drawn there, and the card keeps its
  // solid fill.
  readonly property bool opticalMaterial: Style.glassDrawn && !!shell && !!shell.shellConfig && !!shell.shellConfig.materials && shell.shellConfig.materials.layerGeometry === true

  readonly property var targetScreen: {
    var screens = Quickshell.screens
    for (var i = 0; i < screens.length; i++) {
      if (screens[i].name === root.monitorName) return screens[i]
    }
    return null
  }

  FileView {
    id: layoutFile
    path: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/omarchy/window-layouts.json"
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
  }
  readonly property var layouts: Layouts.parse(layoutFile.text(), {})
  function preview(spec) {
    var entry = layouts[spec.zone]
    if (!entry || !Layouts.validBox(entry.box)) return spec
    var b = entry.box
    return { zone: spec.zone, label: spec.label, x: b[0] / 12, y: b[1] / 12,
      w: (b[2] - b[0]) / 12, h: (b[3] - b[1]) / 12 }
  }

  // Each tile shows its zone on a little screen, as fractions of it, and is
  // named for assistive technology.
  readonly property var halves: [
    { zone: "left", label: Commons.I18n.t("windowMenu.left"), x: 0, y: 0, w: 0.5, h: 1 },
    { zone: "right", label: Commons.I18n.t("windowMenu.right"), x: 0.5, y: 0, w: 0.5, h: 1 },
    { zone: "top", label: Commons.I18n.t("windowMenu.top"), x: 0, y: 0, w: 1, h: 0.5 },
    { zone: "bottom", label: Commons.I18n.t("windowMenu.bottom"), x: 0, y: 0.5, w: 1, h: 0.5 }
  ]
  readonly property var quarters: [
    { zone: "top-left", label: Commons.I18n.t("windowMenu.topLeft"), x: 0, y: 0, w: 0.5, h: 0.5 },
    { zone: "top-right", label: Commons.I18n.t("windowMenu.topRight"), x: 0.5, y: 0, w: 0.5, h: 0.5 },
    { zone: "bottom-left", label: Commons.I18n.t("windowMenu.bottomLeft"), x: 0, y: 0.5, w: 0.5, h: 0.5 },
    { zone: "bottom-right", label: Commons.I18n.t("windowMenu.bottomRight"), x: 0.5, y: 0.5, w: 0.5, h: 0.5 }
  ]
  readonly property var thirds: [
    { zone: "left-third", label: Commons.I18n.t("settings.windows.leftThird"), x: 0, y: 0, w: 1/3, h: 1 },
    { zone: "middle-third", label: Commons.I18n.t("settings.windows.middleThird"), x: 1/3, y: 0, w: 1/3, h: 1 },
    { zone: "right-third", label: Commons.I18n.t("settings.windows.rightThird"), x: 2/3, y: 0, w: 1/3, h: 1 },
    { zone: "left-wide", label: Commons.I18n.t("settings.windows.leftWide"), x: 0, y: 0, w: 2/3, h: 1 },
    { zone: "right-wide", label: Commons.I18n.t("settings.windows.rightWide"), x: 1/3, y: 0, w: 2/3, h: 1 }
  ]
  readonly property var arrangements: [
    { zone: "fill", label: Commons.I18n.t("windowMenu.fill"), x: 0, y: 0, w: 1, h: 1 },
    { zone: "center", label: Commons.I18n.t("windowMenu.center"), x: 0.2, y: 0.2, w: 0.6, h: 0.6 }
  ]

  // The pointer rests a moment before the menu comes, so passing over the
  // button on the way to the close or minimize one does not open it.
  Timer { id: openDelay; interval: 350; onTriggered: if (root.overButton) root.shown = true }
  // Long enough to cross from the button into the menu below it.
  Timer { id: closeDelay; interval: 250; onTriggered: if (!root.overButton && !cardHover.hovered) root.shown = false }

  function handle(data) {
    var parts = String(data).split(",")
    if (parts[1] !== "window") return
    if (parts[0] === "enter" && parts.length >= 8) {
      if (root.shown && root.address !== parts[2]) root.shown = false
      root.address = parts[2]
      root.monitorName = parts[3]
      root.button = Qt.rect(Number(parts[4]), Number(parts[5]), Number(parts[6]), Number(parts[7]))
      root.overButton = true
      closeDelay.stop()
      if (!root.shown) openDelay.restart()
    } else if (parts[0] === "leave" && parts[2] === root.address) {
      root.overButton = false
      openDelay.stop()
      closeDelay.restart()
    }
  }

  // For scripted checks: { address, monitor, x, y, w, h } of a green button.
  function open(payloadJson) {
    var payload = {}
    try { payload = JSON.parse(payloadJson || "{}") } catch (error) {}
    if (!/^0x[0-9a-fA-F]+$/.test(String(payload.address || ""))) return
    root.address = String(payload.address)
    root.monitorName = String(payload.monitor || "")
    root.button = Qt.rect(Number(payload.x) || 0, Number(payload.y) || 0, Number(payload.w) || 12, Number(payload.h) || 12)
    root.overButton = false
    root.shown = true
  }

  function pick() {
    if (root.shown) return root.close()
    var window = Hyprland.activeToplevel
    var monitor = Hyprland.focusedMonitor
    if (!window || !monitor) return
    root.monitorName = monitor.name
    if (!root.targetScreen) return
    root.open(JSON.stringify({ address: "0x" + window.address, monitor: monitor.name,
      x: (root.targetScreen.width - card.width) / 2 + Style.space(10),
      y: (root.targetScreen.height - card.height) / 2 - Style.space(8) - 12 }))
  }

  function close() {
    openDelay.stop()
    closeDelay.stop()
    root.shown = false
  }

  function act(what) {
    var address = root.address
    root.close()
    if (!/^0x[0-9a-fA-F]+$/.test(address)) return
    Hyprland.dispatch("everest_windows.tile(\"" + what + "\", \"" + address + "\")")
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "hyprbarsbutton") root.handle(event.data)
      // The window the menu is for went away, or another took focus.
      else if (root.shown && (name === "closewindow" || name === "activewindowv2")
               && "0x" + String(event.data).split(",")[0] !== root.address) root.close()
    }
  }

  ShellIpc {
    target: "everest.window-menu"
    function open(payloadJson: string): void { root.open(payloadJson) }
    function pick(): void { root.pick() }
    function close(): void { root.close() }
    function state(): string { return JSON.stringify({ shown: root.shown, address: root.address, monitor: root.monitorName }) }
  }

  component ZoneTile: Item {
    id: tile
    required property var spec
    width: Style.space(36)
    height: Style.space(28)
    Accessible.role: Accessible.Button
    Accessible.name: spec.label

    Rectangle {
      anchors.fill: parent
      radius: Style.space(6)
      color: tileMouse.containsMouse ? Commons.Color.menu.selectedBackground : "transparent"
    }

    Rectangle {
      id: miniScreen
      anchors.centerIn: parent
      width: Style.space(24)
      height: Style.space(16)
      radius: Style.space(3)
      color: "transparent"
      border.width: 1
      border.color: Util.alpha(Commons.Color.menu.text, 0.6)

      Rectangle {
        readonly property real inset: Style.space(2)
        x: inset + tile.spec.x * (miniScreen.width - inset * 2)
        y: inset + tile.spec.y * (miniScreen.height - inset * 2)
        width: Math.max(1, tile.spec.w * (miniScreen.width - inset * 2))
        height: Math.max(1, tile.spec.h * (miniScreen.height - inset * 2))
        radius: Style.space(1)
        color: tileMouse.containsMouse ? Commons.Color.menu.selectedText : Commons.Color.menu.text
      }
    }

    MouseArea {
      id: tileMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.act(tile.spec.zone)
    }

  }

  component SectionLabel: Text {
    width: parent ? parent.width : implicitWidth
    textFormat: Text.PlainText
    color: Style.secondaryInk(Commons.Color.menu.text)
    font.family: Style.font.menuFamily
    font.weight: Font.DemiBold
    font.pixelSize: Style.font.caption
    font.letterSpacing: Style.tracking(Style.font.caption)
    elide: Text.ElideRight
  }

  component ActionRow: Item {
    id: row
    property string label: ""
    property string what: ""
    implicitWidth: rowText.implicitWidth + Style.space(16)
    width: parent ? parent.width : implicitWidth
    height: Style.space(26)
    Accessible.role: Accessible.MenuItem
    Accessible.name: row.label

    Rectangle {
      anchors.fill: parent
      radius: Style.space(6)
      color: rowMouse.containsMouse ? Commons.Color.menu.selectedBackground : "transparent"
    }
    Text {
      id: rowText
      anchors.verticalCenter: parent.verticalCenter
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      textFormat: Text.PlainText
      text: row.label
      color: rowMouse.containsMouse ? Commons.Color.menu.selectedText : Commons.Color.menu.text
      font.family: Style.font.menuFamily
      font.pixelSize: Style.font.body
      font.letterSpacing: Style.tracking(Style.font.body)
      elide: Text.ElideRight
    }
    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.act(row.what)
    }
  }

  PanelWindow {
    id: popup
    screen: root.targetScreen
    visible: !!root.targetScreen && (root.shown || card.opacity > 0 || popup.pouring)
    color: "transparent"
    WlrLayershell.namespace: "everest-window-menu"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    // A closing menu stays mapped until its fade ends, or its glass is back in
    // the button, without taking clicks.
    mask: Region { item: root.shown ? card : null }

    anchors {
      top: true
      left: true
    }
    // Under the button, its left edge level with the button's, kept on the
    // screen.
    readonly property int cardLeft: Math.max(0, Math.min(Math.round(root.button.x - Style.space(10)), (root.targetScreen ? root.targetScreen.width : 0) - card.width))
    readonly property int cardTop: Math.max(0, Math.min(Math.round(root.button.y + root.button.height + Style.space(8)), (root.targetScreen ? root.targetScreen.height : 0) - card.height))
    // The layer reaches past the card for its hairline, and at liquid glass
    // for the shadow the compositor draws inside the layer, with the glass a
    // little past the card as it lands; only the card takes input.
    readonly property int room: popup.liquid ? cardMaterial.shadowReach + Style.space(16) : root.opticalMaterial ? 2 : 0
    // Where the layer starts on the screen: the card's place less that room.
    readonly property int layerLeft: Math.max(0, popup.cardLeft - popup.room)
    readonly property int layerTop: Math.max(0, popup.cardTop - popup.room)
    // qmllint disable unresolved-type
    margins {
      left: popup.layerLeft
      top: popup.layerTop
    }
    // qmllint enable unresolved-type
    implicitWidth: card.x + card.width + popup.room
    implicitHeight: card.y + card.height + popup.room

    // Liquid glass pours out of the button the menu hangs from: a bead on the
    // button grows into the card on the house wobble, a little past it and
    // back, and returns to the button without one, thinning out as it gets
    // there. The choices never ride that. They wait until the glass is under
    // them and fade in where they stand, and are gone at once as it leaves.
    readonly property bool liquid: cardMaterial.liquidAvailable
    readonly property bool pouring: liquid && pour.value > 0.03
    readonly property bool covers: !liquid || (root.shown && pour.value >= 0.9)
    property real reveal: 1
    onCoversChanged: {
      if (covers) {
        revealIn.restart()
      } else {
        revealIn.stop()
        reveal = 0
      }
    }
    Component.onCompleted: reveal = covers ? 1 : 0

    NumberAnimation {
      id: revealIn
      target: popup
      property: "reveal"
      to: 1
      duration: Style.duration(120)
      easing.type: Easing.OutCubic
    }

    // The way back is the panels': pulled twice as hard as the way out and
    // damped dead, so the glass is in the button within a fifth of a second.
    LiquidSpring {
      id: pour
      target: root.shown ? 1 : 0
      enabled: popup.liquid
      pullBack: 10
      dampingBack: 0.62
    }

    LayerMaterial {
      id: cardMaterial
      layerWindow: popup
      regionItem: card
      shell: root.shell
      radius: card.radius
      active: root.shown || popup.pouring
      strength: Math.max(0, Math.min(1, pour.value * 5))
      // The button, in the layer's own coordinates.
      originRect: Qt.rect(card.x + root.button.x - popup.cardLeft, card.y + root.button.y - popup.cardTop,
                          root.button.width, root.button.height)
      originRadius: Math.min(root.button.width, root.button.height) / 2
      grow: pour.value
      // A drop on its way, squaring off as it lands. Running past, it swells
      // away from the button and stays on the screen, and its top edge, which
      // came down from the button, stops on the card's.
      roundness: 1
      keepCover: true
      growBounds: Qt.rect(0, 0,
                          Math.min(popup.width, (root.targetScreen ? root.targetScreen.width : 0) - popup.layerLeft),
                          Math.min(popup.height, (root.targetScreen ? root.targetScreen.height : 0) - popup.layerTop))
    }

    // The card's fill in liquid glass. It has the glass's shape at every
    // moment, so it swells and settles with it, and comes up with the choices.
    Rectangle {
      visible: popup.liquid && cardMaterial.active
      x: cardMaterial.shapeRect.x
      y: cardMaterial.shapeRect.y
      width: cardMaterial.shapeRect.width
      height: cardMaterial.shapeRect.height
      radius: cardMaterial.shapeRadius
      color: card.fill
      opacity: popup.reveal
    }

    // Liquid glass brings its own rim, hairline and shadow from the compositor.
    CardShadow {
      anchors.fill: card
      visible: root.opticalMaterial && !cardMaterial.liquid
      casts: false
      radius: card.radius
      opacity: card.opacity
      scale: card.scale
      transformOrigin: Item.TopLeft
    }

    BorderSurface {
      id: card
      x: popup.cardLeft - popup.layerLeft
      y: popup.cardTop - popup.layerTop
      width: content.width + Style.space(20)
      height: content.implicitHeight + Style.space(20)
      radius: Style.space(12)
      readonly property color fill: Util.alpha(Commons.Color.pick("glass.tint", Commons.Color.background), root.opticalMaterial ? Commons.Color.pickAlpha("glass.panel-alpha", 0.86) : 0.94)
      color: popup.liquid ? "transparent" : fill
      borderSpec: root.opticalMaterial ? Border.none()
        : Border.surfaceSpec("menu", "border", Commons.Color.menu.border, Math.max(1, Style.space(1)))

      // It grows out of the button it hangs from, and leaves faster than it
      // came. In liquid glass the growing is the glass's: the card stays its
      // size and only fades in.
      transformOrigin: Item.TopLeft
      opacity: popup.liquid ? popup.reveal : root.shown ? 1 : 0
      scale: popup.liquid || root.shown ? 1 : 0.97
      Behavior on opacity {
        enabled: !popup.liquid
        NumberAnimation { duration: Style.duration(root.shown ? 180 : 120); easing.type: Easing.OutCubic }
      }
      Behavior on scale {
        enabled: !popup.liquid
        NumberAnimation { duration: Style.duration(root.shown ? 180 : 120); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
      }

      GlassRim { anchors.fill: parent; radius: parent.radius; visible: root.opticalMaterial && !cardMaterial.liquid }

      HoverHandler {
        id: cardHover
        onHoveredChanged: {
          if (hovered) closeDelay.stop()
          else if (!root.overButton) closeDelay.restart()
        }
      }

      Column {
        id: content
        x: Style.space(10)
        y: Style.space(10)
        // As wide as the tiles or the longest choice, whichever is wider.
        width: Math.max(tiles.width, fullScreenRow.implicitWidth, restoreRow.implicitWidth, pairRow.implicitWidth, gridRow.implicitWidth)
        spacing: Style.space(4)

        SectionLabel { text: Commons.I18n.t("windowMenu.moveResize") }
        Column {
          id: tiles
          spacing: Style.space(2)
          Row {
            spacing: Style.space(4)
            Repeater { model: root.halves; delegate: ZoneTile { required property var modelData; spec: root.preview(modelData) } }
          }
          Row {
            spacing: Style.space(4)
            Repeater { model: root.quarters; delegate: ZoneTile { required property var modelData; spec: root.preview(modelData) } }
          }
          Row {
            spacing: Style.space(4)
            Repeater { model: root.thirds; delegate: ZoneTile { required property var modelData; spec: root.preview(modelData) } }
          }
        }
        SectionLabel { text: Commons.I18n.t("windowMenu.fillArrange") }
        Row {
          spacing: Style.space(4)
          Repeater { model: root.arrangements; delegate: ZoneTile { required property var modelData; spec: root.preview(modelData) } }
        }
        Rectangle { width: parent.width; height: 1; color: Util.alpha(Commons.Color.menu.text, 0.12) }
        ActionRow { id: pairRow; label: Commons.I18n.t("settings.windows.pair"); what: "pair" }
        ActionRow { id: gridRow; label: Commons.I18n.t("settings.windows.grid"); what: "grid" }
        ActionRow { id: fullScreenRow; label: Commons.I18n.t("windowMenu.fullScreen"); what: "fullscreen" }
        ActionRow { id: restoreRow; label: Commons.I18n.t("windowMenu.restore"); what: "restore" }
      }
    }
  }
}
