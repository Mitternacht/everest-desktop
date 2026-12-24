import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import "ScreenshotModel.js" as Model

// The picker on one display: the crosshair over a still of it, or the
// toolbar's frame and window picking over the live screen. What is picked is
// lit; the toolbar's selection dims the rest.
PanelWindow {
  id: surface

  required property var modelData
  required property var picker
  readonly property string name: modelData ? modelData.name : ""
  readonly property var bounds: ({ w: width, h: height })
  readonly property bool main: picker.mainScreen === name
  // Pixels of the picture for each logical one.
  readonly property real scale: still.sourceSize.width > 0 && width > 0 ? still.sourceSize.width / width : devicePixelRatio

  screen: modelData
  anchors { top: true; left: true; bottom: true; right: true }
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "everest-screenshot-picker"
  WlrLayershell.layer: WlrLayer.Overlay
  // The toolbar has the keyboard where there is one.
  WlrLayershell.keyboardFocus: picker.frozen && main ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

  // ---- Where the pointer is, and what is under it

  readonly property bool pointed: mouse.containsMouse || mouse.pressed
  readonly property real pointerX: mouse.mouseX
  readonly property real pointerY: mouse.mouseY
  readonly property bool dragging: picker.drag !== null && picker.dragScreen === name
  readonly property var hit: picker.target === "window" && pointed
    ? Model.windowAt(picker.windows, modelData.x + pointerX, modelData.y + pointerY) : null
  readonly property var lit: {
    if (picker.target === "screen") return pointed || main ? { x: 0, y: 0, w: width, h: height } : null
    return hit ? Model.onScreen(Model.boxOf(hit.frame), { x: modelData.x, y: modelData.y, w: modelData.width, h: modelData.height }) : null
  }
  readonly property var frame: picker.frame && picker.frame.screen === name ? picker.frame : null
  // The selection being dragged out, or the toolbar's frame.
  readonly property var chosen: picker.target !== "selection" ? null
    : dragging ? Model.dragRect(picker.drag, bounds, picker.held.option) : picker.frozen ? null : frame

  // What of the frame a press took hold of, and where it all stood then.
  property string grip: ""
  property var gripped: null

  function pixels(length) { return Commons.I18n.formatNumber(Math.round(length * surface.scale)) }

  function press(x, y) {
    if (picker.menuOpen) { picker.menuOpen = false; surface.grip = "none"; return }
    surface.grip = ""
    if (picker.target !== "selection") return
    if (!picker.frozen && surface.frame) {
      surface.grip = Model.handleAt(surface.frame, x, y, Style.space(8))
      surface.gripped = { x: x, y: y, rect: surface.frame }
      if (surface.grip !== "") return
    }
    picker.held = { space: false, shift: false, option: picker.held.option }
    picker.dragScreen = surface.name
    picker.drag = Model.beginDrag(x, y)
  }

  function move(x, y) {
    if (surface.grip !== "" && surface.grip !== "none") {
      var from = surface.gripped
      picker.frame = Object.assign({ screen: surface.name }, Model.adjust(from.rect, surface.grip, x - from.x, y - from.y, surface.bounds))
    } else if (surface.dragging) {
      picker.drag = Model.moveDrag(picker.drag, x, y, surface.bounds, picker.held)
    }
  }

  function release(modifiers) {
    var grip = surface.grip
    surface.grip = ""
    if (grip !== "") return
    var bare = (modifiers & Qt.AltModifier) !== 0
    // Control held as the shot is made copies it, as the chords' does.
    if (picker.frozen && (modifiers & Qt.ControlModifier)) picker.toClipboard = true
    if (surface.dragging) {
      var rect = Model.dragRect(picker.drag, surface.bounds, picker.held.option)
      var empty = rect.w < 2 || rect.h < 2
      picker.drag = null
      if (picker.frozen) {
        // A click that drew nothing ends it, as on a Mac.
        if (empty) picker.cancel()
        else picker.capture({ kind: "selection", screen: surface.name, scale: surface.scale, rect: rect })
      } else if (rect.w >= Model.smallest && rect.h >= Model.smallest) {
        picker.frame = Object.assign({ screen: surface.name }, rect)
      }
    } else if (picker.target === "window" && surface.hit) {
      picker.capture({ kind: "window", screen: surface.name, scale: surface.scale, window: surface.hit, bare: bare })
    } else if (picker.target === "screen") {
      picker.capture({ kind: "screen", screen: surface.name, scale: surface.scale })
    }
  }

  // ---- What it shows

  Item {
    id: scene
    anchors.fill: parent
    focus: true
    // Clear until the still is in, so that the picker never blinks.
    opacity: !surface.picker.frozen || still.status === Image.Ready ? 1 : 0
    Keys.onPressed: function(event) { surface.picker.key(event, true) }
    Keys.onReleased: function(event) { surface.picker.key(event, false) }

    Image {
      id: still
      anchors.fill: parent
      visible: surface.picker.frozen
      source: surface.picker.frozen && surface.name !== ""
        ? Util.fileUrl(surface.picker.runtime + "/" + surface.picker.run + "." + surface.name.replace(/[^A-Za-z0-9._-]/g, "_") + ".ppm") : ""
      cache: false
      asynchronous: true
      // One pixel of it for one of the screen's.
      smooth: false
      onStatusChanged: if (status === Image.Error && surface.picker.frozen) { surface.picker.cancel(); surface.picker.failed() }
    }

    // Around the toolbar's frame.
    component Dim: Rectangle {
      visible: !!surface.chosen && !surface.picker.frozen
      color: Qt.rgba(0, 0, 0, 0.38)
    }
    readonly property var hole: surface.chosen || { x: 0, y: 0, w: 0, h: 0 }
    Dim { width: parent.width; height: scene.hole.y }
    Dim { y: scene.hole.y + scene.hole.h; width: parent.width; height: Math.max(0, parent.height - y) }
    Dim { y: scene.hole.y; width: scene.hole.x; height: scene.hole.h }
    Dim { x: scene.hole.x + scene.hole.w; y: scene.hole.y; width: Math.max(0, parent.width - x); height: scene.hole.h }
    Dim { anchors.fill: parent; visible: !surface.picker.frozen && surface.picker.target === "selection" && !surface.chosen }

    // The window or display a click would take.
    Rectangle {
      visible: !!surface.lit
      x: surface.lit ? surface.lit.x : 0
      y: surface.lit ? surface.lit.y : 0
      width: surface.lit ? surface.lit.w : 0
      height: surface.lit ? surface.lit.h : 0
      radius: surface.hit && !surface.hit.square ? surface.picker.rounding : 0
      color: Util.alpha(Commons.Color.accent, surface.picker.target === "screen" ? (surface.pointed ? 0.16 : 0) : 0.32)
      border.width: surface.picker.target === "screen" ? Style.space(3) : 2
      border.color: Commons.Color.accent
    }

    // The selection: light in a dark edge, to show on any picture.
    Rectangle {
      visible: !!surface.chosen
      x: scene.hole.x - 1
      y: scene.hole.y - 1
      width: scene.hole.w + 2
      height: scene.hole.h + 2
      color: surface.picker.frozen ? Qt.rgba(0.5, 0.5, 0.5, 0.18) : "transparent"
      border.width: 1
      border.color: Qt.rgba(0, 0, 0, 0.55)

      Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        color: "transparent"
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.9)
      }

      Repeater {
        model: surface.picker.frozen ? [] : [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [1, 0.5], [0, 1], [0.5, 1], [1, 1]]
        delegate: Rectangle {
          required property var modelData
          x: Math.round(modelData[0] * (parent.width - 1) - width / 2)
          y: Math.round(modelData[1] * (parent.height - 1) - height / 2)
          width: Style.space(9)
          height: width
          radius: width / 2
          color: "white"
          border.width: 1
          border.color: Qt.rgba(0, 0, 0, 0.55)
        }
      }
    }

    // The place of the crosshair, and its selection's size once there is one,
    // in the picture's pixels.
    Rectangle {
      id: readout
      readonly property bool sizes: !!surface.chosen && (surface.dragging || surface.grip !== "")
      visible: surface.picker.target === "selection" && (surface.picker.frozen ? surface.pointed : sizes)
      readonly property real away: Style.space(10)
      x: surface.pointerX + away + width > parent.width ? surface.pointerX - away - width : surface.pointerX + away
      y: surface.pointerY + away + height > parent.height ? surface.pointerY - away - height : surface.pointerY + away
      width: numbers.implicitWidth + Style.space(10)
      height: numbers.implicitHeight + Style.space(6)
      radius: Style.space(5)
      // Its own ground, to be readable on any picture.
      color: Qt.rgba(0, 0, 0, 0.62)
      Text {
        id: numbers
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: readout.sizes ? surface.pixels(surface.chosen.w) + "\n" + surface.pixels(surface.chosen.h)
          : surface.pixels(surface.pointerX) + "\n" + surface.pixels(surface.pointerY)
        color: "white"
        font.family: Style.font.menuFamily
        font.pixelSize: Style.font.bodySmall
        font.weight: Font.Medium
        font.features: { "tnum": 1 }
        lineHeight: 0.95
      }
    }

    // The camera a click with takes a window.
    Item {
      visible: surface.picker.target === "window" && surface.pointed
      x: Math.round(surface.pointerX - width / 2)
      y: Math.round(surface.pointerY - height / 2)
      width: Style.space(26)
      height: width
      Repeater {
        model: [[-1, 0], [1, 0], [0, -1], [0, 1]]
        delegate: ToolIcon {
          required property var modelData
          x: modelData[0]
          y: modelData[1]
          width: parent.width
          height: parent.height
          name: "camera"
          color: Qt.rgba(0, 0, 0, 0.6)
        }
      }
      ToolIcon { anchors.fill: parent; name: "camera"; color: "white" }
    }
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton
    cursorShape: {
      if (surface.picker.target === "window") return Qt.BlankCursor
      if (surface.picker.target === "screen") return Qt.ArrowCursor
      if (surface.picker.frozen || surface.dragging || !surface.frame) return Qt.CrossCursor
      var grip = surface.grip && surface.grip !== "none" ? surface.grip : Model.handleAt(surface.frame, mouseX, mouseY, Style.space(8))
      return ({ nw: Qt.SizeFDiagCursor, se: Qt.SizeFDiagCursor, ne: Qt.SizeBDiagCursor, sw: Qt.SizeBDiagCursor,
        n: Qt.SizeVerCursor, s: Qt.SizeVerCursor, w: Qt.SizeHorCursor, e: Qt.SizeHorCursor,
        move: surface.grip === "move" ? Qt.ClosedHandCursor : Qt.OpenHandCursor })[grip] || Qt.CrossCursor
    }
    onPressed: function(event) { surface.press(event.x, event.y) }
    onPositionChanged: function(event) { if (pressed) surface.move(event.x, event.y) }
    onReleased: function(event) { surface.move(event.x, event.y); surface.release(event.modifiers) }
    onCanceled: { surface.grip = ""; surface.picker.drag = null }
  }
}
