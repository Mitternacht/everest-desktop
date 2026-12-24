import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "ScreenshotModel.js" as Model

// The picture just taken, small in the corner for a few seconds, as on a Mac:
// a click opens it to be marked up, dragging it takes the file into an
// application, and throwing it off to the right puts it away. It waits while
// the pointer is on it. The picture itself is saved already.
OverlayWindow {
  id: window

  required property var picker
  property string path: ""
  property bool copied: false
  property bool up: false
  property bool menuOpen: false
  readonly property bool menuUp: up && menuOpen
  readonly property bool menuShown: menuUp && !carried.Drag.active
  // How far it has been thrown to the right.
  property real thrown: 0

  shown: up || glass.present
  shownKeyboardFocus: WlrKeyboardFocus.None
  WlrLayershell.namespace: "everest-screenshot-thumbnail"
  mask: Region {
    item: window.up ? card : null
    Region { item: window.menuShown ? menuCard : null }
  }

  readonly property real margin: Style.space(16)

  function show(shot) {
    window.menuOpen = false
    window.copied = shot.copied === true
    // Even where the name is an earlier one's.
    window.path = ""
    window.path = String(shot.path)
    throwing.stop()
    window.thrown = 0
    window.up = true
    linger.restart()
  }

  function dismiss() {
    window.menuOpen = false
    window.up = false
  }

  function vanish() {
    window.dismiss()
    glass.vanish()
  }

  function edit() {
    var path = window.path
    window.dismiss()
    Util.execArgv(["omasnap", "--file", path])
  }

  function copy() {
    Util.execArgv(["bash", "-c", "wl-copy --type image/png <\"$1\"", "bash", window.path])
    window.dismiss()
  }

  function reveal() {
    Util.execArgv(["omarchy-launch-app", "--", "folio", window.path])
    window.dismiss()
  }

  function discard() {
    Util.execArgv(["gio", "trash", "--", window.path])
    window.dismiss()
  }

  function throwOff() {
    throwing.to = card.width + window.margin * 2
    throwing.start()
  }

  readonly property bool kept: hover.hovered || grip.pressed || window.menuOpen || carried.Drag.active
  onKeptChanged: if (!kept && up) linger.restart()

  Timer {
    id: linger
    interval: 5000
    onTriggered: if (!window.kept) window.dismiss()
  }

  // A click anywhere else puts the menu away, as with the Dock's. The keyboard
  // is the menu's for as long: any key does the same, for typing to go on.
  HyprlandFocusGrab {
    active: window.menuUp
    windows: [window]
    onCleared: window.menuOpen = false
  }
  Item {
    focus: true
    Keys.onPressed: function(event) {
      window.menuOpen = false
      event.accepted = true
    }
  }

  NumberAnimation {
    id: throwing
    target: window
    property: "thrown"
    duration: Style.duration(160)
    easing.type: Easing.Bezier
    easing.bezierCurve: Style.easeOut
    onFinished: if (window.thrown > 0) window.vanish()
  }

  OverlayGlass {
    id: glass
    layerWindow: window
    shell: window.picker.shell
    shown: window.up
    quick: true
    GlassCard { item: card; radius: card.radius }
    GlassCard { item: menuCard; radius: menuCard.radius }
  }

  BorderSurface {
    id: card
    readonly property int pad: Style.space(6)
    // As wide as a Mac's, and a tall picture no taller than that.
    readonly property real most: Style.space(200)
    readonly property real shape: picture.implicitWidth > 0 ? picture.implicitHeight / picture.implicitWidth : 0.625
    readonly property real pictureWidth: Math.max(Style.space(72), Math.round(shape > 1 ? most / shape : most))
    readonly property real pictureHeight: Math.max(Style.space(40), Math.round(Math.min(most, pictureWidth * shape)))
    LayoutMirroring.enabled: false
    LayoutMirroring.childrenInherit: true
    width: pictureWidth + pad * 2
    height: pictureHeight + pad * 2
    x: parent.width - width - window.margin + window.thrown
    y: parent.height - height - window.margin
    visible: window.up || glass.present
    color: glass.fill(Commons.Color.popups.background)
    borderSpec: glass.border(Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2))))
    radius: glass.corner(Style.cornerRadius, Style.space(14))
    Accessible.role: Accessible.Button
    Accessible.name: window.copied ? Commons.I18n.t("screenshot.copied") : Commons.I18n.t("screenshot.saved")
    Accessible.onPressAction: window.edit()

    Item {
      id: carried
      x: card.pad
      y: card.pad
      width: card.pictureWidth
      height: card.pictureHeight
      opacity: glass.reveal

      Drag.dragType: Drag.Automatic
      Drag.supportedActions: Qt.CopyAction
      Drag.mimeData: ({ "text/uri-list": Util.fileUrl(window.path) + "\r\n" })
      Drag.imageSource: grip.carriedImage
      Drag.hotSpot.x: grip.startX
      Drag.hotSpot.y: grip.startY
      // Whether it was dropped on something does not come back here, so it
      // stays its few seconds either way. A menu that was open is only hidden
      // until then: the compositor lets go of the buttons as its grab ends,
      // which would end the drag as it starts.
      Drag.onDragFinished: {
        carried.Drag.active = false
        window.menuOpen = false
      }

      ClippingRectangle {
        anchors.fill: parent
        color: "transparent"
        radius: Math.max(0, card.radius - card.pad)
        Image {
          id: picture
          anchors.fill: parent
          source: window.path !== "" ? Util.fileUrl(window.path) : ""
          cache: false
          asynchronous: true
          fillMode: Image.PreserveAspectFit
          // Decoded once at twice the size it is shown at.
          sourceSize.width: Style.space(200) * 2
          mipmap: true
        }
      }
    }

    HoverHandler { id: hover }

    MouseArea {
      id: grip
      property real startX: 0
      property real startY: 0
      property string going: ""
      property url carriedImage: ""
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      cursorShape: Qt.PointingHandCursor
      preventStealing: true

      onPressed: function(event) {
        going = ""
        startX = event.x
        startY = event.y
        if (event.button === Qt.LeftButton) carried.grabToImage(function(result) { grip.carriedImage = result.url })
      }
      onPositionChanged: function(event) {
        if (!(pressedButtons & Qt.LeftButton)) return
        // The card moves under the pointer, and its own coordinates with it.
        var dx = event.x + window.thrown - startX, dy = event.y - startY
        if (going === "") going = Model.pull(dx, dy)
        if (going === "swipe") window.thrown = Math.max(0, dx)
        else if (going === "drag" && !carried.Drag.active) carried.Drag.active = true
      }
      onReleased: function(event) {
        if (event.button === Qt.RightButton) {
          window.menuOpen = !window.menuOpen
        } else if (going === "swipe") {
          if (window.thrown > card.width / 4) window.throwOff()
          else { throwing.to = 0; throwing.start() }
        } else if (going === "" && window.menuOpen) {
          window.menuOpen = false
        } else if (going === "") {
          window.edit()
        }
      }
    }

    // Two fingers to the side, too.
    WheelHandler {
      property real travelled: 0
      acceptedDevices: PointerDevice.TouchPad
      orientation: Qt.Horizontal
      onActiveChanged: travelled = 0
      onWheel: function(event) {
        travelled += Math.abs(event.pixelDelta.x)
        if (travelled > Style.space(60) && !throwing.running) window.throwOff()
      }
    }
  }

  BorderSurface {
    id: menuCard
    readonly property int pad: Style.space(6)
    width: Math.max(Style.space(170), Math.ceil(menuColumn.widest) + pad * 2)
    height: Math.ceil(menuColumn.implicitHeight) + pad * 2
    x: parent.width - width - window.margin
    y: card.y - height - Style.space(10)
    visible: window.menuShown
    color: glass.fill(Commons.Color.popups.background)
    borderSpec: glass.border(Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2))))
    radius: glass.corner(Style.cornerRadius, Style.space(15))
    Accessible.role: Accessible.PopupMenu
    Accessible.name: Commons.I18n.t("screenshot.options")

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
      PopupMenuRow { text: Commons.I18n.t("screenshot.markUp"); onTriggered: window.edit() }
      PopupMenuRow { visible: !window.copied; text: Commons.I18n.t("screenshot.copy"); onTriggered: window.copy() }
      PopupMenuRow { visible: !window.copied; text: Commons.I18n.t("screenshot.showInFiles"); onTriggered: window.reveal() }
      PopupMenuRow { visible: !window.copied; text: Commons.I18n.t("screenshot.trash"); onTriggered: window.discard() }
      PopupMenuRow { text: Commons.I18n.t("screenshot.close"); onTriggered: window.dismiss() }
    }
  }
}
