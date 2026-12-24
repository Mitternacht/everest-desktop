import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The kit's slider in the window's colors, a Tab stop that Left and Right move.
PanelSlider {
  id: control

  function nudge(direction) {
    var next = Math.max(minimum, Math.min(maximum, value + direction * step))
    if (integer) next = Math.round(next)
    moved(next)
    released(next)
  }

  implicitWidth: Style.space(220)
  trackColor: Util.alpha(Commons.Color.foreground, 0.14)
  fillColor: glass ? Style.glassAccent(Commons.Color.accent) : Commons.Color.accent
  knobColor: Commons.Color.foreground
  tickColor: Commons.Color.background
  activeFocusOnTab: true
  Keys.onPressed: function(event) {
    var key = Util.readingKey(event, true)
    if (key !== Qt.Key_Left && key !== Qt.Key_Right) return
    nudge(key === Qt.Key_Left ? -1 : 1)
    event.accepted = true
  }
}
