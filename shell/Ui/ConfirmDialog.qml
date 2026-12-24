import QtQuick
import qs.Commons
import qs.Commons as Commons

Item {
  id: root

  property bool opened: false
  property string message: ""
  property string cancelText: Commons.I18n.t("common.cancel")
  property string confirmText: Commons.I18n.t("common.confirm")
  property int selectedIndex: 1
  property color background: Commons.Color.background
  property color foreground: Commons.Color.foreground
  property color scrim: Util.alpha(Commons.Color.background, 0.7)
  property color selectedBackground: Util.alpha(Commons.Color.foreground, 0.08)
  property color selectedText: Commons.Color.accent
  property string fontFamily: Style.font.family
  property int cornerRadius: Style.cornerRadius
  // The corners of the card it dims, for a dialog over a card and not a screen.
  property real scrimRadius: 0
  // What the dialog lies on, for its glass to frost: an item that does not hold
  // the dialog itself. Without one the glass stands on the dialog's own colour.
  property Item behind: null
  // The group that draws the glass of the layer it is in, for a dialog that
  // stands over the desktop and not over content: the compositor's glass then.
  property LayerMaterialGroup layerGroup: null
  readonly property bool onLayer: !!layerGroup && layerGroup.liquid
  readonly property bool glass: onLayer || plate.available

  signal canceled()
  signal confirmed()

  onOpenedChanged: arrive()
  // What it asked stays on it while it leaves.
  property string asked: message
  Binding on asked { when: root.opened; value: root.message; restoreMode: Binding.RestoreNone }

  function handleKey(event) {
    if (!root.opened) return false

    if (event.key === Qt.Key_Escape) {
      root.canceled()
      return true
    } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Right || event.text === "h" || event.text === "l" || event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
      root.selectedIndex = root.selectedIndex === 0 ? 1 : 0
      return true
    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      if (root.selectedIndex === 0) root.canceled()
      else root.confirmed()
      return true
    }

    return false
  }

  // On its way out it takes no clicks.
  visible: opened || shown > 0.02
  enabled: opened

  // On glass it swells into place as the page dims behind it, and shrinks away
  // the same way.
  GlassSpring {
    id: arrival
    springs: root.glass
    rate: target > 0 ? 16 : 34
    firmness: target > 0 ? 0.6 : 1
  }
  function arrive() {
    if (opened && arrival.settled) arrival.jump(0)
    arrival.target = opened ? 1 : 0
  }
  Component.onCompleted: if (opened) arrive()
  readonly property real shown: !glass ? (opened ? 1 : 0) : Math.max(0, Math.min(1, arrival.value * 2))

  Rectangle {
    id: dimming
    anchors.fill: parent
    radius: root.scrimRadius
    color: Util.alpha(root.scrim, root.scrim.a * root.shown)

    MouseArea { anchors.fill: parent; onClicked: root.canceled() }

    BorderSurface {
      id: card
      width: Math.min(parent.width - Style.space(32), Style.space(370))
      // Grows with the wrapped message so narrow hosts (like the menu card)
      // don't squeeze the text into the buttons.
      height: card.contentTopInset + card.contentBottomInset + messageText.implicitHeight + Style.space(20) + Style.space(34)
      anchors.centerIn: parent
      color: root.glass ? "transparent" : root.background
      borderSpec: root.glass ? Border.none() : Border.flat(root.selectedText, Style.normalBorderWidth)
      padding: Style.space(root.glass ? 20 : 18)
      radius: root.glass ? Style.space(20) : root.cornerRadius
      opacity: root.shown
      scale: root.glass ? 0.86 + 0.14 * arrival.value : 1

      LayerMaterialShape {
        group: root.layerGroup
        item: card
        active: root.opened && root.onLayer
        radius: card.radius
        strength: root.shown
        order: 9
      }

      GlassPlate {
        id: plate
        anchors.fill: parent
        visible: available && !root.onLayer
        behind: root.behind
        veil: dimming.color
        base: Qt.rgba(root.background.r, root.background.g, root.background.b, 1)
        corner: card.radius
        shadowSize: 24
      }

      MouseArea { anchors.fill: parent; onClicked: {} }

      Item {
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset

        Text {
          id: messageText
          textFormat: Text.PlainText
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          text: root.asked
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
          wrapMode: Text.WordWrap
        }

        Row {
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          spacing: Style.space(10)

          Repeater {
            model: [root.cancelText, root.confirmText]

            BorderSurface {
              id: choice
              required property int index
              required property string modelData

              readonly property bool selected: root.selectedIndex === index
              readonly property bool destructive: index === 1

              width: root.glass ? Math.max(Style.space(88), choiceLabel.implicitWidth + Style.space(32)) : Style.space(88)
              height: Style.space(34)
              color: root.glass ? "transparent" : selected
                ? (destructive ? Util.alpha(Commons.Color.urgent, 0.22) : root.selectedBackground)
                : "transparent"
              borderSpec: root.glass ? Border.none() : Border.flat(destructive
                ? (selected ? Commons.Color.urgent : Util.alpha(Commons.Color.urgent, 0.56))
                : (selected ? root.selectedText : Util.alpha(root.foreground, 0.38)), Style.normalBorderWidth)
              radius: 0

              GlassPad {
                id: pad
                visible: root.glass
                hovered: choiceMouse.containsMouse
                pressed: choiceMouse.pressed
                pressX: choiceMouse.mouseX
                pressY: choiceMouse.mouseY
                fill: choice.selected ? Style.legibleFill(choice.destructive ? Commons.Color.urgent : Style.glassAccent(Commons.Color.accent), "#ffffff")
                  : Util.alpha(choice.destructive ? Commons.Color.urgent : root.foreground, choice.destructive ? 0.16 : 0.1)
              }

              Text {
                id: choiceLabel
                textFormat: Text.PlainText
                anchors.centerIn: parent
                transform: Translate { x: pad.slip.x; y: pad.slip.y }
                text: modelData
                color: root.glass ? (selected ? "#ffffff" : destructive ? Style.legibleInk(Commons.Color.urgent, root.foreground, true) : root.foreground) : destructive ? (selected ? Commons.Color.urgent : root.foreground) : (selected ? root.selectedText : root.foreground)
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }

              MouseArea {
                id: choiceMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.selectedIndex = index
                onClicked: {
                  if (index === 0) root.canceled()
                  else root.confirmed()
                }
              }
            }
          }
        }
      }
    }
  }
}
