import QtQuick
import QtQuick.Controls
import qs.Commons
import qs.Commons as Commons

// Styled wrapper around Qt Quick Controls ToolTip. Drop-in: declare inside
// the hovered item and bind `visible` to the hover state, e.g.
//   PanelToolTip {
//     visible: mouse.containsMouse
//     text: "Forget network"
//   }
//
// Defaults pull from [tooltip] in shell.toml via Commons.Color.tooltip.*. Override
// the panel* properties per-instance only when you need a tooltip that
// intentionally diverges from the theme.
//
// Property names are prefixed `panel*` to avoid clashing with ToolTip's
// built-in `background`/`font` properties.
ToolTip {
  id: root

  property color panelForeground: Commons.Color.tooltip.text
  property color panelBackground: Commons.Color.tooltip.background
  property color panelBorder: Commons.Color.tooltip.border
  property string fontFamily: Style.font.family
  property real fontSize: Style.font.bodySmall

  readonly property var panelBorderSpec: Border.localOrSurfaceSpec("tooltip", "border", panelBorder, Commons.Color.tooltip.border, Style.normalBorderWidth)

  delay: 400
  padding: 0

  background: BorderSurface {
    readonly property bool glass: plate.available
    color: glass ? "transparent" : root.panelBackground
    borderSpec: glass ? Border.none() : root.panelBorderSpec
    radius: glass ? Math.min(height / 2, Style.space(12)) : Style.cornerRadius

    GlassPlate {
      id: plate
      anchors.fill: parent
      from: root.parent
      corner: parent.radius
      base: root.panelBackground
      shadowSize: 6
    }
  }

  // The glass swells into place under the words, and both only fade out.
  enter: Transition {
    NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Style.duration(plate.available ? 120 : 0); easing.type: Easing.OutCubic }
    NumberAnimation { target: plate; property: "scale"; from: 0.9; to: 1; duration: Style.duration(plate.available ? 260 : 0); easing.type: Easing.OutBack; easing.overshoot: 1.6 }
  }
  exit: Transition {
    NumberAnimation { property: "opacity"; from: 1; to: 0; duration: Style.duration(plate.available ? 90 : 0); easing.type: Easing.OutCubic }
  }

  contentItem: Text {
    textFormat: Text.PlainText
    text: root.text
    color: root.panelForeground
    font.family: root.fontFamily
    font.pixelSize: root.fontSize
    font.letterSpacing: Style.tracking(root.fontSize)
    // Wraps only once an instance caps the tooltip's width.
    wrapMode: Text.WordWrap
    leftPadding: Border.left(root.panelBorderSpec) + Style.spacing.controlPaddingX
    rightPadding: Border.right(root.panelBorderSpec) + Style.spacing.controlPaddingX
    topPadding: Border.top(root.panelBorderSpec) + Style.spacing.controlPaddingY
    bottomPadding: Border.bottom(root.panelBorderSpec) + Style.spacing.controlPaddingY
  }
}
