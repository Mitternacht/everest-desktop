import QtQuick
import qs.Commons
import "LiquidGlass.js" as Liquid

// A value that follows `target` on a spring, moved once a frame. It drives the
// glass of the small controls, where several values have to stay in step and a
// 120 Hz screen shows Qt's own SpringAnimation ticking at 60; the panels'
// morphs keep LiquidSpring. A new target carries the speed on. With `springs` off, with
// animations off, or before it is set up, the value is simply the target, and
// at rest no clock runs.
Item {
  id: root

  property real target: 0
  // One of the library's springs (LiquidGlass.js, SPRINGS), or a spring of its
  // own: how fast it swings (radians a second) and how soon the swing dies: at
  // 1 it does not run past. The press: a tenth past at 250 ms, home by 500.
  property var like: Liquid.SPRINGS.press
  property real rate: like.omega
  property real firmness: like.zeta
  // How near counts as there: a thousandth for a share, less than a tenth of a
  // pixel for a place.
  property real precision: 0.001
  property bool springs: true

  property real value: 0
  property real speed: 0
  readonly property bool settled: !clock.running
  // How far there is to go. The target is read first: while a control is being
  // set up, reading it is what sets it, and that moves the value along.
  readonly property real gap: Math.abs(target - value)

  visible: false

  // Goes to a value at once, dropping the speed.
  function jump(to) {
    clock.running = false
    speed = 0
    value = to
  }

  // Starts, or keeps, the clock while there is a way to go.
  function follow() {
    // A target that is no number, from a device still on its way in, is waited
    // out: once in the value it would never leave.
    if (!isFinite(target)) return
    if (!clock.ready || !springs || Style.reduceMotion) jump(target)
    else if (value !== target || speed !== 0) clock.running = true
  }

  onTargetChanged: follow()
  onSpringsChanged: follow()

  FrameAnimation {
    id: clock
    property bool ready: false
    running: false
    onTriggered: {
      if (!isFinite(root.target)) {
        running = false
        return
      }
      // A stall counts as one slow frame, not as time to leap through.
      var next = Liquid.step(root.value - root.target, root.speed, root.rate, root.firmness, Math.min(frameTime, 1 / 30))
      if (Math.abs(next.offset) < root.precision && Math.abs(next.speed) < root.precision * 10) {
        root.jump(root.target)
        return
      }
      root.speed = next.speed
      root.value = root.target + next.offset
    }
  }

  Component.onCompleted: {
    follow()
    clock.ready = true
  }
}
