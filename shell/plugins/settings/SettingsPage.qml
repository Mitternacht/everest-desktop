import QtQuick
import QtQuick.Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The scrolling column every pane is built on. A pane is created when it is
// selected and destroyed when another one is, so whatever it reads, watches or
// scans lasts only while it is on screen.
Flickable {
  id: page

  property var shell: null
  property string omarchyPath: ""

  default property alias content: column.data
  readonly property color foreground: Commons.Color.foreground

  contentWidth: width
  contentHeight: column.implicitHeight + Style.space(40)
  boundsBehavior: Flickable.StopAtBounds
  clip: true

  readonly property var focusItem: Window.window ? Window.window.activeFocusItem : null

  onFocusItemChanged: {
    for (var item = focusItem; item; item = item.parent)
      if (item === column) return reveal(focusItem)
  }

  // Keyboard focus moving down the pane brings the control into view.
  function reveal(item) {
    if (!item) return
    var top = item.mapToItem(column, 0, 0).y
    var bottom = top + item.height
    if (top < contentY) contentY = Math.max(0, top - Style.space(12))
    else if (bottom > contentY + height) contentY = Math.min(Math.max(0, contentHeight - height), bottom - height + Style.space(24))
  }

  ScrollBar.vertical: ScrollBar { }

  WheelScroll {
    flickable: page
    stepHeight: Style.space(56)
  }

  Column {
    id: column
    x: Math.max(Style.space(24), (page.width - width) / 2)
    y: Style.space(8)
    width: Math.min(Style.space(640), page.width - Style.space(48))
    spacing: Style.space(18)
  }
}
