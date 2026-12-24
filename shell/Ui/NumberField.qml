import QtQuick
import QtQuick.Controls as QQC
import qs.Commons
import qs.Commons as Commons

Column {
  id: root

  property string label: ""
  property int value: 0
  property int from: 0
  property int to: 100
  property int stepSize: 1
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property string fontFamily: Style.font.family
  property real fontSize: Style.font.body
  property real fieldWidth: Style.spacing.numberFieldWidth
  property bool hasCursor: false
  property bool _hovered: false
  property alias field: spin

  signal modified(int value)
  signal hovered(bool on)

  spacing: Style.spacing.md

  Text {
    textFormat: Text.PlainText
    visible: root.label !== ""
    text: root.label
    color: Style.secondaryInk(root.foreground)
    font.family: root.fontFamily
    font.pixelSize: Style.font.bodySmall
  }

  QQC.SpinBox {
    id: spin
    width: root.fieldWidth
    implicitHeight: Math.max(Style.spacing.controlHeight, root.fontSize + Style.spacing.controlPaddingY * 2)
    from: root.from
    to: root.to
    stepSize: root.stepSize
    value: root.value
    editable: true
    font.family: root.fontFamily
    font.pixelSize: root.fontSize

    readonly property bool _focused: spin.activeFocus
    readonly property bool _hot: root._hovered || root.hasCursor
    readonly property var _borderSpec: Border.controlSpec(_focused ? "focus" : (_hot ? "hover-cursor" : "normal"), root.foreground, root.accent)

    // On glass focus is a ring outside the field, so its number stays put.
    readonly property var _edge: body.available ? Border.none() : _borderSpec

    leftPadding: Border.left(_edge) + Style.spacing.controlPaddingX
    rightPadding: Border.right(_edge) + Style.spacing.controlPaddingX
    topPadding: Border.top(_edge)
    bottomPadding: Border.bottom(_edge)

    onValueModified: root.modified(value)

    background: BorderSurface {
      color: body.available ? "transparent" : Style.controlFill(spin._focused, spin._hot, root.foreground, root.accent)
      borderSpec: body.available ? Border.none() : spin._borderSpec
      radius: Style.cornerRadius

      GlassField {
        id: body
        hot: spin._hot
        focused: spin._focused
        foreground: root.foreground
        accent: root.accent
      }

      HoverHandler {
        onHoveredChanged: {
          root._hovered = hovered
          root.hovered(hovered)
        }
      }
    }

    // In the field's own ink: the style's arrows are black on every theme.
    component Arrow: Item {
      id: arrow
      property var button
      property alias glyph: sign.text
      x: spin.mirrored ? 0 : spin.width - width
      implicitWidth: Style.space(22)
      implicitHeight: spin.height / 2

      Text {
        id: sign
        textFormat: Text.PlainText
        anchors.centerIn: parent
        color: root.foreground
        opacity: !arrow.enabled ? 0.35 : arrow.button.hovered || arrow.button.pressed ? 1 : 0.7
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }
    }
    up.indicator: Arrow { button: spin.up; glyph: "󰅃" }
    down.indicator: Arrow { button: spin.down; glyph: "󰅀"; y: spin.height / 2 }

    contentItem: TextInput {
      text: spin.displayText
      font: spin.font
      color: root.foreground
      selectionColor: Style.selectionFillFor(root.foreground, root.accent)
      selectedTextColor: root.foreground
      horizontalAlignment: Qt.AlignHCenter
      verticalAlignment: Qt.AlignVCenter
      readOnly: !spin.editable
      validator: spin.validator
      inputMethodHints: Qt.ImhFormattedNumbersOnly
    }
  }
}
