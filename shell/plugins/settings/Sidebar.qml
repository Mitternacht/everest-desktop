import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "SettingsModel.js" as Model

// The search field and the list of panes. Typing filters the list and Up and
// Down move through it without leaving the field.
Item {
  id: sidebar

  property string current: ""
  readonly property var panes: Model.filterPanes(search.text, Commons.I18n.t)

  // picked: chosen by a click or Return. walked: passed over with the arrows,
  // which shows a pane but opens nothing.
  signal picked(string pane)
  signal walked(string pane)

  function focusSearch() {
    search.forceActiveFocus()
    search.selectAll()
  }

  function clearSearch() { search.text = "" }

  function step(direction) {
    var next = Model.neighbourPane(panes, current, direction)
    if (next !== current) walked(next)
  }

  TextField {
    id: search
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.margins: Style.space(10)
    placeholderText: Commons.I18n.t("settings.search")
    Keys.onUpPressed: sidebar.step(-1)
    Keys.onDownPressed: sidebar.step(1)
    Keys.onReturnPressed: if (sidebar.panes.length > 0) sidebar.picked(Model.neighbourPane(sidebar.panes, sidebar.current, 0))
    Keys.onEnterPressed: if (sidebar.panes.length > 0) sidebar.picked(Model.neighbourPane(sidebar.panes, sidebar.current, 0))
    Keys.onEscapePressed: function(event) {
      if (text !== "") text = ""
      else event.accepted = false
    }
  }

  ListView {
    id: list
    anchors.top: search.bottom
    anchors.topMargin: Style.space(10)
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.bottomMargin: glass ? Style.space(8) : 0
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    model: sidebar.panes
    currentIndex: {
      for (var i = 0; i < sidebar.panes.length; i++)
        if (sidebar.panes[i].id === sidebar.current) return i
      return -1
    }
    highlightFollowsCurrentItem: false
    readonly property bool glass: Style.glassControls && lens.available
    readonly property color picked: Style.legibleFill(Commons.Color.pick("glass.active", Commons.Color.accent), "#ffffff")

    // The chosen pane's drop of tinted glass, which runs down the list to the
    // next one: the edge it moves toward leads, the other follows.
    Item {
      id: drop
      parent: list.contentItem
      readonly property Item row: list.currentItem
      readonly property real place: row ? row.y + row.gap + Style.space(1) : 0
      property bool down: true
      property real last: 0
      onPlaceChanged: {
        down = place >= last
        last = place
      }
      visible: list.glass && !!row
      x: Style.space(8)
      y: head.value
      width: list.width - x * 2
      height: Math.max(Style.space(24), foot.value - head.value)

      GlassSpring { id: head; target: drop.place; springs: drop.visible; rate: drop.down ? 20 : 30; firmness: drop.down ? 0.66 : 0.74; precision: 0.1 }
      GlassSpring { id: foot; target: drop.place + Style.space(32); springs: drop.visible; rate: drop.down ? 30 : 20; firmness: drop.down ? 0.74 : 0.66; precision: 0.1 }

      GlassPad {
        id: lens
        swells: false
        corner: Style.space(10)
        fill: list.picked
      }
    }
    onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)

    WheelScroll {
      flickable: list
      stepHeight: Style.space(36)
    }

    delegate: Item {
      id: entry
      required property var modelData
      required property int index
      readonly property bool selected: modelData.id === sidebar.current
      // A new group is set off by a gap.
      readonly property int gap: index > 0 && sidebar.panes[index - 1].group !== modelData.group ? Style.space(12) : 0

      width: list.width
      height: Style.space(34) + gap
      // On the pane a row on its way out of the list fades instead of being
      // cut, but only once the cut comes near its words.
      opacity: {
        if (!list.glass || selected) return 1
        var row = height - gap
        var out = Math.max(list.contentY - y - gap, y + height - list.contentY - list.height)
        return Math.max(0, Math.min(1, 1 - (out / row - 0.3) / 0.4))
      }

      Rectangle {
        x: Style.space(8)
        y: entry.gap + Style.space(1)
        width: parent.width - x * 2
        height: Style.space(32)
        radius: Style.space(8)
        color: list.glass ? "transparent"
          : entry.selected ? list.picked
          : pointer.containsMouse ? Util.alpha(Commons.Color.foreground, 0.08)
          : "transparent"

        GlassPad {
          visible: list.glass
          hovered: pointer.containsMouse
          pressed: pointer.pressed
          pressX: pointer.mouseX + pointer.x
          pressY: pointer.mouseY
          swells: false
          corner: Style.space(10)
          rim: pointer.containsMouse && !entry.selected ? 0.6 : 0
          fill: Util.alpha(Commons.Color.foreground, pointer.containsMouse && !entry.selected ? 0.07 : 0)
          Behavior on fill { ColorAnimation { duration: Style.duration(120); easing.type: Easing.InOutQuad } }
        }

        Rectangle {
          id: badge
          anchors.left: parent.left
          anchors.leftMargin: Style.space(7)
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(22)
          height: width
          radius: Style.space(6)
          color: paneIcon.layered ? "transparent" : entry.modelData.tint

          // The pane's own icon in a layered icon set. Its tile is as large as
          // the badge, inside the margin every icon has for its shadow.
          AppIcon {
            id: paneIcon
            visible: layered
            anchors.centerIn: parent
            width: Style.space(24)
            height: width
            icon: "pane-" + entry.modelData.id
            hovered: pointer.containsMouse
            pressed: pointer.pressed
            pointerX: pointer.containsMouse ? mapFromItem(pointer, pointer.mouseX, pointer.mouseY).x / width : 0.5
            pointerY: pointer.containsMouse ? mapFromItem(pointer, pointer.mouseX, pointer.mouseY).y / height : 0.5
          }

          Text {
            visible: !paneIcon.layered
            textFormat: Text.PlainText
            anchors.centerIn: parent
            text: String.fromCodePoint(entry.modelData.glyph)
            color: "#ffffff"
            font.family: Style.font.family
            font.pixelSize: Style.font.icon
          }
        }

        Text {
          textFormat: Text.PlainText
          anchors.left: badge.right
          anchors.leftMargin: Style.space(9)
          anchors.right: parent.right
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          text: Model.paneTitle(entry.modelData.id, Commons.I18n.t)
          color: entry.selected ? "#ffffff" : Commons.Color.foreground
          Behavior on color { enabled: list.glass; ColorAnimation { duration: Style.duration(120); easing.type: Easing.InOutQuad } }
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
        }

        MouseArea {
          id: pointer
          anchors.fill: parent
          // To the pane's edges.
          anchors.leftMargin: -parent.x
          anchors.rightMargin: -parent.x
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: sidebar.picked(entry.modelData.id)
        }
      }
    }
  }

  Text {
    textFormat: Text.PlainText
    anchors.top: list.top
    anchors.topMargin: Style.space(8)
    anchors.horizontalCenter: parent.horizontalCenter
    visible: sidebar.panes.length === 0
    text: Commons.I18n.t("settings.noResults")
    color: Style.secondaryInk(Commons.Color.foreground)
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }
}
