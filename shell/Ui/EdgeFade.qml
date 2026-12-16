import QtQuick
import QtQuick.Effects
import qs.Commons

// A scrolled list fading out at an edge it can still scroll past, so a row is
// never sliced by the edge of the list's window. On glass the glass shows
// through the fade; a band of colour (EdgeMist) would tint it. Use it as the
// list's layer effect, only while the list can scroll:
//   layer.enabled: list.contentHeight > list.height
//   layer.effect: EdgeFade { list: networkList }
MultiEffect {
  id: root

  property Flickable list
  // How far in from the edge the fade runs.
  property real reach: Style.space(24)

  readonly property bool fadeTop: !!root.list && !root.list.atYBeginning
  readonly property bool fadeBottom: !!root.list && !root.list.atYEnd
  readonly property real share: Math.min(0.45, root.reach / Math.max(root.height, 1))

  maskEnabled: true
  maskSource: mask
  // The mask's alpha passes through smoothstep(t(1 + s) - s, t(1 + s), alpha):
  // at 0.5 and 1 that is smoothstep(0, 1, alpha), the gradient below as drawn.
  maskThresholdMin: 0.5
  maskSpreadAtMin: 1

  Item {
    id: mask
    width: root.width
    height: root.height
    visible: false
    layer.enabled: true

    Rectangle {
      anchors.fill: parent
      gradient: Gradient {
        GradientStop { position: 0; color: root.fadeTop ? "transparent" : "black" }
        GradientStop { position: root.share; color: "black" }
        GradientStop { position: 1 - root.share; color: "black" }
        GradientStop { position: 1; color: root.fadeBottom ? "transparent" : "black" }
      }
    }
  }
}
