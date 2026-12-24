import QtQuick
import qs.Commons
import qs.Commons as Commons

// The liquid glass of a card that comes up over the desktop: a picker, a
// password prompt, a reminder. Its pieces are GlassCards declared inside, one
// under each card, and near ones flow into each other. They swell into place as
// the overlay is shown, on the house wobble, and what stands on them fades in
// as they land (`reveal`). Closing, they pour back the way they came: keep the
// window up while `present`, without keyboard or clicks, or the compositor is
// left blurring the whole layer around a card that has lost its glass. Where
// it draws no liquid glass `liquid` is false and the cards keep their own fill,
// border and way in.
LayerMaterialGroup {
  id: root

  // The overlay is on show. An OverlayWindow says when its content is up.
  property bool shown: false
  // For what a key opens many times a day, the menu and the pickers: the glass
  // comes less far and faster, and the words come with it.
  property bool quick: false
  readonly property bool landed: shown && (!layerWindow || layerWindow.contentRevealed === undefined || layerWindow.contentRevealed === true)
  property alias arrival: pour.value
  // Some of the glass is still to be seen.
  readonly property bool present: liquidAvailable && pour.value > 0.03
  // Never quite 0 while shown: Qt draws nothing at all for an item at 0, and the
  // first frame with the words in it would be a slow one, right in the pour.
  readonly property real reveal: liquid ? Math.max(shown ? 0.002 : 0, Math.min(1, (pour.value - (quick ? 0.12 : 0.5)) / 0.35)) : 1

  // The colours a card on this glass wears: hardly a tint, no border. With no
  // glass there is no blur behind it either, so it is as good as solid.
  function fill(color) { return liquidAvailable ? Util.alpha(Commons.Color.foreground, 0.03) : Style.surfaceFill(color, false) }
  function border(spec) { return liquidAvailable ? Border.none() : spec }
  function corner(radius, own) { return liquidAvailable ? own : radius }
  // A dimmed desktop would show through the glass as a dull one, so little of
  // the dimming is left behind it, less still behind milk, which it greys, and
  // it comes in with the glass.
  readonly property real dimming: Util.luminance(Commons.Color.foreground) > 0.5 ? 0.18 : 0.08
  function scrim(color) { return liquidAvailable ? Util.alpha(color, Math.min(color.a, dimming) * Math.max(0, Math.min(1, pour.value))) : color }

  // Gone at once, for a choice that acts: what it starts may be a picture of
  // the screen.
  function vanish() {
    pour.enabled = false
    pour.enabled = Qt.binding(function() { return root.liquidAvailable })
  }

  active: shown || present
  onlyShapes: true
  strength: liquid ? Math.max(0, Math.min(1, pour.value * 3)) : 1
  merge: Style.space(12)

  LiquidSpring {
    id: pour
    target: root.landed ? 1 : 0
    enabled: root.liquidAvailable
    pull: root.quick ? 9 : 6.2
    damping: root.quick ? 0.5 : 0.4
    pullBack: 10
    dampingBack: 0.62
  }
}
