import QtQuick
import qs.Commons

// The clock of a liquid glass morph. `value` follows `target` the way a drop
// of liquid follows a pull: it shoots off, runs a little past, and settles in
// a wobble or two. Glass geometry rides it (a shape's `grow`, a group's
// `merge`); text, icons and controls never do, they keep the shell's own
// motion. A retarget mid-flight carries the speed on, so open-close-open
// neither jumps nor restarts.
Item {
  id: root

  property real target: 0
  // How hard the value is pulled, and how quickly the wobble dies. These are
  // the house wobble, measured on a bar panel: nine tenths of the way a tenth
  // of a second after it sets off, 7.6% past at about 180 ms, half a percent
  // short on the rebound at about 350 ms, and still within half a second.
  property real pull: 5.4
  property real damping: 0.34
  // The way back (`target` below `value`) has a pull and a damping of its own:
  // liquid that leaves goes without a show. By default it is pulled as hard as
  // on the way out and damped until it no longer runs past.
  property real pullBack: pull
  property real dampingBack: 0.46
  // Off, or with animations turned off, the value is simply the target.
  property bool enabled: true

  property real value: target
  readonly property bool settled: !motion.running
  // Which of the two ways the value is on. It is decided before the value is
  // sent off, because the spring reads its pull and damping as it starts.
  property bool returning: false

  visible: false

  onTargetChanged: {
    returning = target < value
    value = target
  }

  Behavior on value {
    enabled: root.enabled && !Style.reduceMotion
    SpringAnimation {
      id: motion
      spring: root.returning ? root.pullBack : root.pull
      damping: root.returning ? root.dampingBack : root.damping
      // Fine enough that the last settle is under a tenth of a pixel on any
      // travel the shell has.
      epsilon: 0.0004
    }
  }
}
