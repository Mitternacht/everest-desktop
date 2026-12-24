import QtQuick
import Quickshell
import Quickshell.Services.UPower

// What keeps a layered icon that shows something true: a clock its time, a
// calendar its day, a battery its charge. The icon's source names what it shows
// (data-live) and the parts that show it (data-part); this works out how those
// stand now. It exists only while such an icon is on screen, and hears of a
// new minute or a new charge rather than looking for one.
Item {
  id: root

  property string live: ""

  readonly property var parts: {
    if (live !== "clock") return ({})
    var now = clock.date, minutes = now.getMinutes(), hours = now.getHours() % 12 + minutes / 60
    // The drawing shows ten past ten.
    return { hour: turned(hours * 30 - 305), minute: turned(minutes * 6 - 60) }
  }
  readonly property var levels: {
    if (live === "calendar") return { days: 0, today: 0 }
    if (live === "battery") return { charge: battery && battery.ready ? 0.258 + 0.416 * battery.percentage : 1 }
    return ({})
  }
  // What is written on it, and under which part's color.
  readonly property string number: live === "calendar" ? String(clock.date.getDate()) : ""

  readonly property var battery: live === "battery" ? UPower.displayDevice : null

  function turned(degrees) { return Qt.vector4d(0, 0, degrees * Math.PI / 180, 0) }

  SystemClock {
    id: clock
    precision: root.live === "clock" ? SystemClock.Minutes : SystemClock.Hours
    enabled: root.visible && root.live !== "battery"
  }
}
