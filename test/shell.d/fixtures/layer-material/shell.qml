import QtQuick
import Quickshell
import qs.Ui
ShellRoot {
  Window {
    id: nativeWindow
    width: 640
    height: 480
    visible: false
    Item {
      id: offset
      x: 15
      y: 19
      Rectangle {
        id: card
        x: 20
        y: 30
        width: 200
        height: 100
        transform: Scale { id: cardScale; xScale: 0.5; yScale: 0.5 }
      }
    }
    LayerMaterial { id: material; layerWindow: null; regionItem: card; radius: 20; transformState: [cardScale.xScale, cardScale.yScale] }
  }
  function fail(message) {
    console.error("RESULT fail: " + message)
    Qt.quit()
  }
  property int phase: 0
  Timer {
    interval: 50
    running: true
    repeat: true
    onTriggered: {
      var rect = material.localRect
      if (phase === 0) {
        if (rect.x !== 35 || rect.y !== 49 || rect.width !== 100 || rect.height !== 50 || material.localRadius !== 10)
          return fail("initial native-window projection: " + rect + " radius=" + material.localRadius)
        offset.x = 55
        card.width = 240
        cardScale.xScale = 1.25
        cardScale.yScale = 1.25
        phase = 1
      } else {
        if (rect.x !== 75 || rect.y !== 49 || rect.width !== 300 || rect.height !== 125 || material.localRadius !== 25)
          return fail("reactive native-window projection: " + rect + " radius=" + material.localRadius)
        console.log("RESULT pass")
        running = false
        Qt.quit()
      }
    }
  }
}
