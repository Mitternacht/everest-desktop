import QtQuick
import qs.Commons
import "DockExtrasModel.js" as Extras

// Magnification for one screen's Dock: icons grow as the pointer nears them.
// The pointer drives it directly; only coming and going are animated.
Item {
  id: magnifier

  property bool active: false
  property bool hovered: false
  // Holds the Dock as it is, while a menu or stack opened from it is up.
  property bool held: false
  // Lays it flat at once, as a drag begins: drags reckon slots at rest.
  property bool flat: false
  // Where the pointer is along the Dock, from the first slot at rest.
  property real pointer: 0
  // The slots at rest, in order, and which of them hold an icon.
  property var slots: []
  property var grows: []
  property real iconSize: 0
  property real slotSize: 0
  property real maxScale: 1.6
  // How far an icon may stand out of the Dock, inward.
  property real headroom: 0

  visible: false

  // Whether the pointer has the Dock raised; left as it was while held.
  property bool engaged: false
  property real strength: active && engaged ? 1 : 0

  function sync() {
    if (!held) engaged = hovered
  }

  onHoveredChanged: sync()
  onHeldChanged: sync()

  Behavior on strength {
    NumberAnimation { duration: Style.duration(magnifier.engaged ? 160 : 120); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
  }

  readonly property var layout: strength > 0 && !flat
    ? Extras.magnify(slots, grows, iconSize, maxScale, slotSize * 2.5, pointer, strength)
    : null
  readonly property real shift: layout ? layout.shift : 0
  // The most room magnified icons take beyond the Dock, and what they take now.
  readonly property real room: active ? Math.max(0, Math.ceil((maxScale - 1) * iconSize - headroom)) : 0
  readonly property real overflow: flat ? 0 : Math.ceil(room * strength)

  function scaleAt(index) {
    return layout && index >= 0 && index < layout.scales.length ? layout.scales[index] : 1
  }

  function extraAt(index) {
    return layout && index >= 0 && index < layout.extra.length ? layout.extra[index] : 0
  }

  // A mouse reports many moves a frame, and each new layout reshapes the
  // Dock's glass in the compositor: the pointer is taken up once a frame.
  property real latest: 0

  function track(position) {
    if (held) return
    latest = position
    nextFrame.start()
  }

  FrameAnimation {
    id: nextFrame
    onTriggered: {
      stop()
      if (!magnifier.held) magnifier.pointer = magnifier.latest
    }
  }
}
