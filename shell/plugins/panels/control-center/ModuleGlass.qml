import QtQuick
import qs.Commons
import qs.Ui

// The glass of one Control Center module: its shape in the panel's group, and
// the spring that pours it out of the panel's bead. Every module has a spring
// of its own, stiffer the nearer the bead it lands, so the near ones arrive
// first, the far ones trail, and they run past their places and wobble out of
// step. Running past, a piece swells away from the bead and never uncovers its
// module. What stands on the module never rides the spring: it fades in by
// `reveal` once the glass has landed under it.
LayerMaterialShape {
  id: root

  // The KeyboardPanel the module is in: it has the bead and says when to pour.
  required property var host
  // The spring of a piece that lands on the bead, and of one that lands in the
  // far corner of the card. The far one is damped harder as well, because its
  // run past is a share of a much longer way.
  property real pullNear: 9
  property real dampingNear: 0.44
  property real pullFar: 4.6
  property real dampingFar: 0.34

  // How far from the bead the module lands: 0 on it, 1 in the card's far corner.
  readonly property real reach: {
    var bead = host.beadRect
    var card = host.cardTarget
    if (localRect.width <= 0 || card.width <= 0 || card.height <= 0) return 0
    var x = bead.x + bead.width / 2
    var y = bead.y + bead.height / 2
    var far = Math.hypot(Math.max(x - card.x, card.x + card.width - x), Math.max(y - card.y, card.y + card.height - y))
    var away = Math.hypot(localRect.x + localRect.width / 2 - x, localRect.y + localRect.height / 2 - y)
    return far > 0 ? Math.min(1, away / far) : 0
  }

  // The glass is under the whole module, and stays there through the wobble.
  readonly property bool landed: !host.liquid || flow.value >= 0.985
  property real reveal: landed ? 1 : 0
  Behavior on reveal {
    id: revealing
    enabled: root.host.liquid
    // Out at once: by then the panel has faded everything on it anyway.
    NumberAnimation {
      duration: Style.duration(revealing.targetValue > 0 ? 110 : 0)
      easing.type: Easing.OutCubic
    }
  }

  originRect: host.beadRect
  originRadius: host.beadRadius
  grow: flow.value
  growBounds: host.glassBounds
  keepCover: true
  roundness: 1
  // The card's grow is a Scale no shape can see for itself.
  transformState: host.shownProgress

  LiquidSpring {
    id: flow
    target: root.host.pourTarget
    enabled: root.host.pourLive
    pull: root.pullNear + (root.pullFar - root.pullNear) * root.reach
    damping: root.dampingNear + (root.dampingFar - root.dampingNear) * root.reach
    pullBack: root.host.pourPullBack
    dampingBack: root.host.pourDampingBack
  }
}
