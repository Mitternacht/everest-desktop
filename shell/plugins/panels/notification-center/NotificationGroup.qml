import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "CenterModel.js" as CenterModel

// One app's notifications. Shut, the newest sits on a stack of the rest;
// open, they are all listed. The header names the app and holds the
// collapse and clear buttons for the whole group.
Column {
  id: root

  property var group: ({ key: "", label: "", rows: [] })
  property bool expanded: false
  property var service: null
  property var appLibrary: null
  property double now: Date.now()
  property bool hasCursor: false
  // The group stands on see-through glass: its cards and buttons keep their
  // fills faint and its secondary text keeps most of its ink.
  property bool glass: false

  signal toggleRequested()
  signal acted()
  signal pointed()

  readonly property int count: group && group.rows ? group.rows.length : 0
  readonly property bool stackable: count > 1
  readonly property var shown: CenterModel.visibleRows(group, expanded)
  readonly property string label: group.key === "system" ? Commons.I18n.t("notificationCenter.system") : String(group.label || "")

  function clear() {
    if (service) service.clearFromCenter(CenterModel.keysOf(group.rows))
  }

  spacing: Style.space(6)

  HoverHandler { onHoveredChanged: if (hovered) root.pointed() }

  Item {
    width: parent.width
    height: Style.space(24)

    Row {
      anchors.left: parent.left
      anchors.leftMargin: Style.space(4)
      anchors.right: buttons.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(7)

      AppGlyph {
        anchors.verticalCenter: parent.verticalCenter
        row: root.group.rows && root.group.rows.length ? root.group.rows[0] : ({})
        appLibrary: root.appLibrary
        appOnly: true
        size: Style.space(16)
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, parent.width - Style.space(60))
        textFormat: Text.PlainText
        text: root.label
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.letterSpacing: Style.tracking(Style.font.bodySmall)
        font.weight: Font.DemiBold
        elide: Text.ElideRight
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        visible: root.stackable
        textFormat: Text.PlainText
        text: Commons.I18n.formatNumber(root.count)
        color: Commons.Color.foreground
        opacity: Style.secondaryOpacity(root.glass, 0.5)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.letterSpacing: Style.tracking(Style.font.caption)
      }
    }

    Row {
      id: buttons
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(6)

      GroupButton {
        visible: root.stackable
        text: root.expanded ? Commons.I18n.t("notificationCenter.showLess") : Commons.I18n.t("notificationCenter.showAll").arg(Commons.I18n.formatNumber(root.count))
        onClicked: root.toggleRequested()
      }

      GroupButton {
        glyph: "󰅖"
        tooltipText: Commons.I18n.t("notificationCenter.clearGroup")
        highlighted: root.hasCursor
        onClicked: root.clear()
      }
    }
  }

  // Shut, the plates under the newest card say how many wait behind it.
  Item {
    width: parent.width
    visible: !root.expanded
    readonly property int plates: Math.min(2, root.count - 1)
    readonly property real peek: Style.space(6)
    height: front.implicitHeight + plates * peek

    // Only each plate's lower edge shows, under the card: the card is glass,
    // and a plate drawn behind it would show through as a band.
    Item {
      id: plateStrip
      y: front.implicitHeight
      width: parent.width
      height: parent.plates * parent.peek
      clip: true

      Repeater {
        model: plateStrip.parent.plates
        delegate: Rectangle {
          required property int index
          readonly property real inset: Style.space(9) * (index + 1)
          x: inset
          width: plateStrip.width - inset * 2
          height: Style.space(28)
          y: plateStrip.parent.peek * (index + 1) - height
          z: -index
          radius: Style.space(14)
          color: Util.alpha(Commons.Color.foreground, index === 0 ? 0.09 : 0.05)
        }
      }
    }

    NotificationRow {
      id: front
      width: parent.width
      height: implicitHeight
      row: root.count > 0 ? root.group.rows[0] : ({})
      service: root.service
      appLibrary: root.appLibrary
      now: root.now
      glass: root.glass
      hasCursor: root.hasCursor && !root.expanded
      stacked: root.stackable
      onOpenRequested: root.toggleRequested()
      onActed: root.acted()
    }
  }

  Repeater {
    model: root.expanded ? root.shown : []

    delegate: NotificationRow {
      id: rowCard
      required property var modelData
      required property int index
      width: root.width
      height: implicitHeight
      row: modelData
      service: root.service
      appLibrary: root.appLibrary
      now: root.now
      glass: root.glass
      onActed: root.acted()

      // Opening a group lays its cards out from under the newest one.
      opacity: 0
      scale: 0.97
      Component.onCompleted: arrival.start()
      ParallelAnimation {
        id: arrival
        NumberAnimation { target: rowCard; property: "opacity"; to: 1; duration: Style.duration(180); easing.type: Easing.OutCubic }
        NumberAnimation { target: rowCard; property: "scale"; to: 1; duration: Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
      }
    }
  }

  component GroupButton: Rectangle {
    id: button
    property string text: ""
    property string glyph: ""
    property string tooltipText: ""
    property bool highlighted: false
    signal clicked()

    width: glyph !== "" ? height : label.implicitWidth + Style.space(16)
    height: Style.space(22)
    radius: height / 2
    readonly property color tone: Util.alpha(Commons.Color.foreground, buttonMouse.containsMouse ? (root.glass ? Style.glassFillLimit : 0.2) : 0.1)
    color: buttonPad.glass ? "transparent" : tone
    border.width: highlighted ? 1 : 0
    border.color: Util.alpha(Commons.Color.accent, 0.8)

    GlassPad {
      id: buttonPad
      visible: glass
      mouse: buttonMouse
      fill: button.tone
    }

    Text {
      id: label
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: button.glyph !== "" ? button.glyph : button.text
      color: Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.letterSpacing: Style.tracking(Style.font.caption)
      font.weight: Font.DemiBold
    }

    MouseArea {
      id: buttonMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: button.clicked()
    }

    PanelToolTip {
      visible: buttonMouse.containsMouse && button.tooltipText !== ""
      text: button.tooltipText
    }
  }
}
