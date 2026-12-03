import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "omarchy.active-window"
  readonly property bool applicationMode: setting("display", "title") === "application"
  readonly property var currentToplevel: ToplevelManager.activeToplevel
  property var lastApplicationToplevel: null
  onCurrentToplevelChanged: if (currentToplevel) lastApplicationToplevel = currentToplevel
  readonly property var toplevel: currentToplevel || (applicationMode && ToplevelManager.toplevels.values.indexOf(lastApplicationToplevel) >= 0 ? lastApplicationToplevel : null)
  // The entry list is read too, so the name follows entries that load or change
  // after the window took focus.
  readonly property var desktopEntry: toplevel && DesktopEntries.applications.values ? DesktopEntries.heuristicLookup(toplevel.appId || "") : null
  readonly property string title: applicationMode
    ? (desktopEntry ? desktopEntry.name : toplevel ? (toplevel.appId || Commons.I18n.t("bar.desktop")) : Commons.I18n.t("bar.desktop"))
    : toplevel ? (toplevel.title || toplevel.appId || "") : ""
  readonly property int maxLabelWidth: Number(setting("maxWidth", 280))
  readonly property bool tooltipHovered: visible && opacity > 0 && mouseArea.containsMouse

  visible: title !== "" && !vertical
  implicitWidth: visible ? Math.min(maxLabelWidth, labelMetrics.width) + Style.spacing.controlPaddingX * 2 : 0
  implicitHeight: barSize

  TextMetrics {
    id: labelMetrics
    font: labelText.font
    text: root.title
  }

  Behavior on implicitWidth {
    NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
  }

  Item {
    anchors.fill: parent
    anchors.leftMargin: Style.space(8)
    anchors.rightMargin: Style.space(8)
    clip: true

    Text {
      id: labelText
      textFormat: Text.PlainText
      anchors.verticalCenter: parent.verticalCenter
      anchors.left: parent.left
      width: parent.width
      text: root.title
      color: root.bar ? root.bar.barForeground : Commons.Color.foreground
      font.family: root.bar ? root.bar.fontFamily : Style.font.family
      font.pixelSize: Style.font.body
      font.letterSpacing: Style.tracking(Style.font.body)
      // The application's name is bold in the menu bar, as on a Mac.
      font.weight: root.applicationMode ? Font.Bold : Font.Normal
      elide: Text.ElideRight
      opacity: root.applicationMode ? 1 : 0.85
    }
  }

  MouseArea {
    id: mouseArea
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: root.applicationMode ? Qt.LeftButton : Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
    cursorShape: Qt.PointingHandCursor

    onClicked: function(mouse) {
      if (!root.toplevel) return
      if (mouse.button === Qt.MiddleButton) {
        root.toplevel.close()
      } else if (mouse.button === Qt.RightButton) {
        root.toplevel.close()
      } else {
        root.toplevel.activate()
      }
    }
    onEntered: if (root.bar) root.bar.showTooltip(root, root.title)
    onExited: if (root.bar) root.bar.hideTooltip(root)
  }
}
