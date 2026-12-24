import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "DockExtrasModel.js" as Extras

// The end of the Dock: a divider, the Downloads stack and the Trash. A right
// click on the divider opens the Dock's settings, as on a Mac.
Grid {
  id: extras

  property var dockWindow: null
  readonly property var dock: dockWindow ? dockWindow.dock : null
  readonly property var folders: dock ? dock.folders : null
  readonly property bool showDownloads: !!dock && dock.showDownloads
  readonly property bool showTrash: !!dock && dock.showTrash
  readonly property bool vertical: !!dockWindow && dockWindow.vertical
  readonly property real dividerLength: Style.space(13)

  // The slots at rest from the divider on, and which of them hold an icon,
  // for magnification to reckon with.
  readonly property var restSlots: !visible || !dockWindow ? []
    : [dividerLength].concat(showDownloads ? [dockWindow.slotSize] : [], showTrash ? [dockWindow.slotSize] : [])
  readonly property var restGrows: restSlots.map(function(length, index) { return index > 0 })
  // The divider's place among the Dock's slots.
  property int firstIndex: 0

  // What is open from here: "", "downloads", "trash" for its menu, or
  // "confirm". drawn stays set while the popup leaves.
  property string mode: ""
  property string drawn: ""
  property rect anchor
  readonly property bool open: mode !== ""
  // A file being dragged over the Trash keeps a hidden Dock out.
  property bool dragOver: false
  readonly property bool busy: open || dragOver

  function openFrom(slot, what) {
    if (!dockWindow || !folders) return
    dockWindow.closeMenu()
    folders.checkTrash()
    anchor = dockWindow.screenRect(slot)
    drawn = what
    mode = what
  }

  function show(what) {
    drawn = what
    mode = what
  }

  function dismiss() {
    if (mode === "") return
    mode = ""
    if (dockWindow) dockWindow.resumeAutohide()
  }

  // Downloads is read for as long as the stack is drawn, closing included.
  readonly property bool drawsStack: drawn === "downloads"
  onDrawsStackChanged: if (folders) folders.holdDownloads(extras, drawsStack)
  Component.onDestruction: if (folders) folders.holdDownloads(extras, false)

  Connections {
    target: extras.dockWindow
    function onContentShownChanged() { if (!extras.dockWindow.contentShown) extras.dismiss() }
  }

  visible: showDownloads || showTrash
  columns: vertical ? 1 : 3

  Item {
    id: divider

    readonly property bool hovered: dividerMouse.containsMouse
    width: extras.vertical ? extras.dockWindow.slotSize : extras.dividerLength
    height: extras.vertical ? extras.dividerLength : (extras.dockWindow ? extras.dockWindow.slotSize : 0)

    Rectangle {
      anchors.centerIn: parent
      width: extras.vertical ? Math.round(parent.width * 0.62) : 1
      height: extras.vertical ? 1 : Math.round(parent.height * 0.62)
      color: Util.alpha(Commons.Color.foreground, 0.22)
    }

    MouseArea {
      id: dividerMouse
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.RightButton
      onClicked: {
        extras.dismiss()
        extras.dockWindow.openSettingsMenu(divider)
      }
    }

    // The glass of the Dock's settings when the divider opened them, as each
    // app's slot holds the glass of its own menu.
    DockPour {
      id: dividerPour
      group: extras.dockWindow ? extras.dockWindow.glassGroup : null
      surface: extras.dockWindow ? extras.dockWindow.contentItem : null
      shown: !!extras.dockWindow && extras.dockWindow.menuShown && extras.dockWindow.menuSlot === divider
      landing: extras.dockWindow ? extras.dockWindow.menuRect : Qt.rect(0, 0, 0, 0)
      source: shown ? extras.dockWindow.beadAt(divider) : Qt.rect(0, 0, 0, 0)
      tint: extras.dockWindow ? extras.dockWindow.menuFill : "transparent"
      onShownChanged: if (shown) extras.dockWindow.menuPour = dividerPour
    }
  }

  ExtraSlot {
    id: downloadsSlot

    visible: extras.showDownloads
    magIndex: extras.firstIndex + 1
    label: Commons.I18n.t("dock.downloads")
    layeredIcon: "folder-downloads"
    icon: extras.dock ? extras.dock.themedIcon(["folder-download", "folder-downloads", "folder"]) : ""

    mouse.onClicked: {
      if (extras.mode === "downloads") extras.dismiss()
      else extras.openFrom(downloadsSlot, "downloads")
    }
  }

  ExtraSlot {
    id: trashSlot

    visible: extras.showTrash
    magIndex: extras.firstIndex + (extras.showDownloads ? 2 : 1)
    label: Commons.I18n.t("dock.trash")
    // A layered Trash fills with paper, and lifts its lid for what is dragged
    // over it. Under a plain icon set it is the Dock's own art: an icon theme
    // may draw its full and empty trash alike, and here the difference is the
    // point.
    layeredIcon: "trash"
    property real paper: extras.folders && extras.folders.trashFull ? 1 : 0
    property real ajar: extras.dragOver ? 1 : 0
    Behavior on paper { NumberAnimation { duration: Style.duration(250); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
    Behavior on ajar { NumberAnimation { duration: Style.duration(extras.dragOver ? 180 : 120); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
    levels: ({ paper: -paper })
    parts: ({ lid: Qt.vector4d(0.045 * ajar, -0.01 * ajar, 0.26 * ajar, -0.04 * ajar), paper: Qt.vector4d(0, 0.10 * (1 - paper), 0, 0) })
    icon: Qt.resolvedUrl(extras.folders && extras.folders.trashFull ? "assets/trash-full.svg" : "assets/trash-empty.svg")
    raised: extras.dragOver

    mouse.onClicked: function(event) {
      if (event.button === Qt.RightButton) {
        extras.openFrom(trashSlot, "trash")
        return
      }
      extras.dismiss()
      extras.dockWindow.closeMenu()
      extras.folders.openTrash()
    }

    DropArea {
      anchors.fill: parent
      onEntered: function(drag) {
        drag.accepted = drag.hasUrls
        extras.dragOver = drag.hasUrls
      }
      onExited: {
        extras.dragOver = false
        extras.dockWindow.resumeAutohide()
      }
      // Taken as a copy: the Dock moves the files itself, so the application
      // they came from must not delete them as well.
      onDropped: function(drop) {
        extras.dragOver = false
        var urls = Extras.droppedUrls(drop.urls, drop.formats, drop.text)
        if (extras.folders.trash(urls)) drop.accept(Qt.CopyAction)
        extras.dockWindow.resumeAutohide()
      }
    }
  }

  LazyLoader {
    active: extras.drawn !== ""

    DockPopup {
      tray: extras
      screen: extras.dockWindow.screen
    }
  }

  component ExtraSlot: Item {
    id: slot

    property int magIndex: 0
    property string label: ""
    property url icon
    // The layered icon set's own icon for it, and how its live parts stand.
    property string layeredIcon: ""
    property var parts: ({})
    property var levels: ({})
    property bool raised: false
    property alias mouse: area
    readonly property bool hovered: area.containsMouse && !extras.open
    readonly property real extra: extras.dockWindow ? extras.dockWindow.magnifier.extraAt(magIndex) : 0
    readonly property real magScale: extras.dockWindow ? extras.dockWindow.magnifier.scaleAt(magIndex) : 1
    readonly property real size: extras.dockWindow ? extras.dockWindow.slotSize : 0

    width: extras.vertical ? size : size + extra
    height: extras.vertical ? size + extra : size

    MouseArea {
      id: area
      anchors.fill: parent
      // Over the part of a magnified icon that stands out of the Dock too.
      anchors.topMargin: extras.dockWindow && extras.dockWindow.position === "bottom" ? -slot.extra : 0
      anchors.bottomMargin: extras.dockWindow && extras.dockWindow.position === "top" ? -slot.extra : 0
      anchors.leftMargin: extras.dockWindow && extras.dockWindow.position === "right" ? -slot.extra : 0
      anchors.rightMargin: extras.dockWindow && extras.dockWindow.position === "left" ? -slot.extra : 0
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      acceptedButtons: Qt.LeftButton | Qt.RightButton
    }

    AppIcon {
      readonly property real side: extras.dockWindow ? extras.dockWindow.iconSize : 0
      readonly property point under: mapFromItem(area, area.mouseX, area.mouseY)
      x: Math.round((slot.width - side) / 2)
      y: Math.round((slot.height - side) / 2)
      width: side
      height: side
      source: slot.icon
      icon: slot.layeredIcon
      parts: slot.parts
      levels: slot.levels
      hovered: slot.hovered || slot.raised
      pressed: area.pressed
      pointerX: slot.raised ? 0.5 : under.x / width
      pointerY: slot.raised ? 0.5 : under.y / height
      largest: extras.dockWindow && extras.dockWindow.magnifier.active ? extras.dockWindow.magnifiedScale : 1.15
      scaled: scale !== 1
      transformOrigin: extras.dockWindow ? extras.dockWindow.popOrigin : Item.Bottom
      property real pop: slot.raised || (slot.hovered && !(extras.dockWindow && extras.dockWindow.magnifier.active)) ? 1.15 : 1
      scale: pop * slot.magScale

      Behavior on pop { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    }

    PanelToolTip {
      id: tip
      property bool countedVisible: false
      onVisibleChanged: {
        if (visible === countedVisible) return
        extras.dockWindow.visibleTooltips += visible ? 1 : -1
        countedVisible = visible
      }
      Component.onDestruction: {
        if (!countedVisible) return
        countedVisible = false
        extras.dockWindow.visibleTooltips--
      }
      visible: !!extras.dockWindow && extras.dockWindow.glass && slot.hovered && !extras.dockWindow.menuOpen && extras.dockWindow.contentShown
      text: slot.label
      x: extras.dockWindow ? extras.dockWindow.popupX(slot, tip) - slot.mapToItem(extras.dockWindow.contentItem, 0, 0).x : 0
      y: extras.dockWindow ? extras.dockWindow.popupY(slot, tip) - slot.mapToItem(extras.dockWindow.contentItem, 0, 0).y : 0
    }

    Binding { target: tip.contentItem; property: "opacity"; value: tipPour.reveal }
    Binding { target: tip.background; property: "opacity"; value: tipPour.reveal }

    // In liquid glass the label is a small piece of the Dock's glass that
    // grows out of its edge, as the apps' labels do.
    DockPour {
      id: tipPour
      group: extras.dockWindow ? extras.dockWindow.glassGroup : null
      surface: extras.dockWindow ? extras.dockWindow.contentItem : null
      shown: tip.visible
      landing: extras.dockWindow ? Qt.rect(extras.dockWindow.popupX(slot, tip), extras.dockWindow.popupY(slot, tip), tip.width, tip.height) : Qt.rect(0, 0, 0, 0)
      source: shown ? extras.dockWindow.beadAt(slot) : Qt.rect(0, 0, 0, 0)
      order: 3
      spring.pull: 9
      spring.damping: 0.45
    }
  }
}
