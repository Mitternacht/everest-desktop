import QtQuick
import qs.Commons

// The desktop's own mark is bundled with the shell, so first-login icon-theme
// activation cannot leave the menu blank. Both palettes keep it legible.
Image {
  width: Style.space(20)
  height: width
  readonly property bool lightSurface: Color.background.r * 0.2126 + Color.background.g * 0.7152 + Color.background.b * 0.0722 > 0.5
  source: lightSurface ? Qt.resolvedUrl("assets/everest-peak-light.svg") : Qt.resolvedUrl("assets/everest-peak.svg")
  sourceSize: Qt.size(width * Screen.devicePixelRatio, height * Screen.devicePixelRatio)
  fillMode: Image.PreserveAspectFit
}
