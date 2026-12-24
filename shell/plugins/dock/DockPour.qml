import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

// A piece of the Dock's liquid glass that pours out of a bead and flows back
// into it: a menu out of the Dock's edge at its icon, a submenu out of the row
// that opened it, a label out of the edge over its icon. The glass rides a
// LiquidSpring, so it runs a little past its plate and settles in a wobble,
// and goes back without one. What stands on the plate keeps the shell's own
// motion and never rides the spring: it fades in by `reveal` once the glass is
// under it.
Item {
  id: pour

  // The Dock's glass, and the item that fills its layer. Every rect here is in
  // that item's coordinates, which are the layer's own.
  required property LayerMaterialGroup group
  required property Item surface
  property bool shown: false
  // Where the glass comes to rest, and the bead it grows out of. Both are read
  // only while shown: glass on its way back keeps the pair it left with, since
  // the menu or label they described has gone or moved on by then.
  property rect landing: Qt.rect(0, 0, 0, 0)
  property rect source: Qt.rect(0, 0, 0, 0)
  // The slot a label stands over, and where that is now. The Dock moves its
  // slots whenever an app joins or leaves it, and mapToItem alone tells no
  // binding: worked out from it once, a label's glass stayed behind by half a
  // slot. Followed only while shown.
  property Item over: null
  readonly property point overAt: {
    // Read only to re-run when the slot, or anything it stands in, moves.
    // qmllint disable confusing-expression-statement
    overWatcher.transform
    pour.shown
    // qmllint enable confusing-expression-statement
    return over && surface ? over.mapToItem(surface, 0, 0) : Qt.point(0, 0)
  }
  // The pour this one comes out of, as a submenu comes out of its menu. Bead
  // and plate then ride that one's glass, so the two flow back together.
  property DockPour within: null
  property real radius: Style.cornerRadius
  property int order: 1
  // The plate's own fill. It has the glass's shape at every moment, so it
  // swells and settles with it, and comes up with what stands on the plate:
  // while the glass shoots out it is drawn a frame ahead of the shell, and a
  // fill would show as a second, smaller plate inside it.
  property color tint: "transparent"
  // How far past its plate the wobble may take the glass, where that is less
  // than the layer allows. A label out of a Dock at the side swells at its far
  // end alone, and a long one's showed there as an empty piece of glass.
  property real swell: 0
  // The spring, for a small thing that should be done sooner than the house
  // wobble takes.
  property alias spring: clock

  // Whether the Dock's glass is liquid at all. Where it is not, nothing here
  // moves and `reveal` stays at 1.
  readonly property bool liquid: !!group && group.liquid
  readonly property real value: clock.value
  // Where the glass is now.
  readonly property rect glassRect: shape.shapeRect
  // The glass has reached far enough for what stands on the plate to show.
  readonly property bool covers: !liquid || (shown && clock.value >= 0.9)
  property real reveal: 1

  // The pair the glass travels between, kept from the last time it was shown.
  // With a host both are also kept as shares of the host's plate, and ride
  // the host's glass from there: a submenu's glass stays on its menu's while
  // that swells, and goes back into the Dock as part of it, not as a drop of
  // its own left hanging beside it.
  property rect plateRect: Qt.rect(0, 0, 0, 0)
  property rect beadRect: Qt.rect(0, 0, 0, 0)
  property rect plateShare: Qt.rect(0, 0, 0, 0)
  property DockPour host: null
  function ride(share) {
    var on = host.glassRect
    return Qt.rect(on.x + share.x * on.width, on.y + share.y * on.height, share.width * on.width, share.height * on.height)
  }
  readonly property rect bead: host ? ride(beadRect) : beadRect
  readonly property rect plateNow: host && host.value !== 1 ? ride(plateShare) : plateRect

  // A turn after the change, when everything a menu's place hangs on has
  // settled. A menu that closes or moves to another icon in one turn is
  // already not shown by then, and leaves the pair alone.
  function keep() {
    if (!shown || landing.width <= 0 || landing.height <= 0) return
    plateRect = landing
    var on = within ? within.plateRect : Qt.rect(0, 0, 0, 0)
    function share(of) {
      return Qt.rect((of.x - on.x) / on.width, (of.y - on.y) / on.height, of.width / on.width, of.height / on.height)
    }
    if (within && on.width > 0 && on.height > 0) {
      host = within
      beadRect = share(source)
      plateShare = share(landing)
    } else {
      host = null
      beadRect = source
    }
  }

  onShownChanged: Qt.callLater(pour.keep)
  onLandingChanged: if (shown) Qt.callLater(pour.keep)
  onSourceChanged: if (shown) Qt.callLater(pour.keep)
  onWithinChanged: if (shown) Qt.callLater(pour.keep)
  onCoversChanged: {
    if (covers) {
      revealIn.restart()
    } else {
      revealIn.stop()
      reveal = 0
    }
  }
  Component.onCompleted: {
    reveal = covers ? 1 : 0
    keep()
  }

  visible: false

  TransformWatcher {
    id: overWatcher
    a: pour.shown && pour.over ? pour.surface : null
    b: pour.over
  }

  // The house wobble on the way out. The way back is the panels': pulled
  // twice as hard and damped dead, so the glass is back in its bead within a
  // fifth of a second.
  LiquidSpring {
    id: clock
    target: pour.shown ? 1 : 0
    enabled: pour.liquid
    pullBack: 10
    dampingBack: 0.62
  }

  NumberAnimation {
    id: revealIn
    target: pour
    property: "reveal"
    to: 1
    duration: Style.duration(90)
    easing.type: Easing.OutCubic
  }

  Item {
    id: plate
    parent: pour.surface
    x: pour.plateNow.x
    y: pour.plateNow.y
    width: pour.plateNow.width
    height: pour.plateNow.height
  }

  LayerMaterialShape {
    id: shape
    group: pour.group
    // Out of the group again once the last of it is nearly back in the bead:
    // what is left by then is a pixel or two at a fraction of its strength,
    // and the spring's tail would hold it there for another tenth of a second.
    active: (pour.shown || clock.value > 0.03) && pour.bead.width > 0 && pour.bead.height > 0
    item: active ? plate : null
    radius: pour.radius
    order: pour.order
    originRect: pour.bead
    originRadius: Math.min(pour.bead.width, pour.bead.height) / 2
    grow: clock.value
    // A drop on its way, squaring off as it lands. Running past, it swells
    // away from the bead, never off the layer and never in from the edge the
    // bead is at, so what stands on the plate is not left bare.
    roundness: 1
    keepCover: true
    growBounds: pour.swell > 0
      ? Qt.rect(pour.plateNow.x - pour.swell, pour.plateNow.y - pour.swell, pour.plateNow.width + pour.swell * 2, pour.plateNow.height + pour.swell * 2)
      : pour.surface ? Qt.rect(0, 0, pour.surface.width, pour.surface.height) : Qt.rect(0, 0, 0, 0)
    // The lens comes up over the first fifth of the way and thins out over
    // the last on the way back.
    strength: Math.max(0, Math.min(1, clock.value * 5))
  }

  Rectangle {
    parent: pour.surface
    z: -1
    visible: pour.liquid && shape.publishable && pour.tint.a > 0
    x: shape.shapeRect.x
    y: shape.shapeRect.y
    width: shape.shapeRect.width
    height: shape.shapeRect.height
    radius: shape.shapeRadius
    color: pour.tint
    opacity: pour.reveal
  }
}
