import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons

// The card of a bar widget: the media player, a tray menu. It stands on a layer
// of its own (GlassPopup), so it is glass like the panels and pours out of the
// widget it belongs to.
GlassPopup {
  id: root

  required property Item anchorItem
  required property QtObject bar
  property var owner: null
  property int margin: Style.gapsOut
  property int contentWidth: Style.space(280)
  property int contentHeight: Style.space(200)
  property color borderColor: Commons.Color.popups.border
  borderSpec: Border.localOrSurfaceSpec("popups", "border", borderColor, Commons.Color.popups.border, Math.max(1, Style.space(2)))
  property bool open: false
  property bool centerOnBar: false
  // "click" — uses HyprlandFocusGrab so clicking outside dismisses the popup.
  // "hover" — passive overlay; the owning widget controls open via hover.
  property string triggerMode: "click"

  readonly property var coordinatorKey: owner || root
  readonly property var anchorWindow: anchorItem ? anchorItem.QsWindow.window : null
  readonly property var popupScreen: anchorWindow ? anchorWindow.screen : null
  readonly property real screenW: popupScreen ? popupScreen.width : 0
  readonly property real screenH: popupScreen ? popupScreen.height : 0
  // Thickness of the painted bar strip on this screen, notch floor
  // included. The bar window's size trails the strip while it settles into
  // a new edge or thickness, so the window can lag the bar.
  readonly property real barThickness: !bar ? 0
    : (typeof bar.barSizeFor === "function" && popupScreen ? bar.barSizeFor(popupScreen.name) : bar.barSize)
  readonly property real availableCardWidth: screenW > 0
    ? Math.max(120, screenW - ((bar && (bar.position === "left" || bar.position === "right")) ? barThickness : 0) - root.margin * 2)
    : 0
  readonly property real availableCardHeight: screenH > 0
    ? Math.max(120, screenH - ((bar && (bar.position === "top" || bar.position === "bottom")) ? barThickness : 0) - root.margin * 2)
    : 0
  readonly property real verticalContentInset: padding * 2 + Border.top(borderSpec) + Border.bottom(borderSpec)

  function fittedContentWidth(width, cap) {
    var desired = Math.max(1, Number(width) || 1)
    var maxWidth = root.availableCardWidth > 0 ? root.availableCardWidth : desired
    if (cap !== undefined && Number(cap) > 0) maxWidth = Math.min(maxWidth, Number(cap))
    return Math.round(Math.min(desired, maxWidth))
  }

  function fittedContentHeight(implicitHeight, cap) {
    var desired = Math.max(root.verticalContentInset, (Number(implicitHeight) || 0) + root.verticalContentInset)
    var maxHeight = root.availableCardHeight > 0 ? root.availableCardHeight : desired
    if (cap !== undefined && Number(cap) > 0) maxHeight = Math.min(maxHeight, Number(cap))
    return Math.round(Math.min(desired, maxHeight))
  }

  function cappedContentHeight(height) {
    var desired = Math.max(root.padding * 2, Number(height) || root.padding * 2)
    var maxHeight = root.availableCardHeight > 0 ? root.availableCardHeight : desired
    return Math.round(Math.min(desired, maxHeight))
  }

  function close() {
    if (owner && "close" in owner) owner.close()
    else root.open = false
  }

  // Where the widget stands. The bar's window lies along its edge of the
  // screen, and any other window the widget is in tells where it lies itself.
  function screenRectOf(item) {
    var window = item ? item.QsWindow.window : null
    if (!window) return Qt.rect(0, 0, 0, 0)
    var at = window.contentItem.mapFromItem(item, 0, 0)
    var x = window.layerLeft !== undefined ? window.layerLeft : bar && bar.position === "right" ? screenW - window.width : 0
    var y = window.layerTop !== undefined ? window.layerTop : bar && bar.position === "bottom" ? screenH - window.height : 0
    return Qt.rect(x + at.x, y + at.y, item.width, item.height)
  }

  TransformWatcher {
    id: widgetPlace
    a: root.anchorWindow ? root.anchorWindow.contentItem : null
    b: root.anchorItem
  }
  // Follows the widget while the card is open and stays put on its way out.
  readonly property rect widgetNow: {
    // Read only to re-run when the widget moves.
    // qmllint disable confusing-expression-statement
    widgetPlace.transform
    // qmllint enable confusing-expression-statement
    return screenRectOf(anchorItem)
  }
  property rect widgetRect: Qt.rect(0, 0, 0, 0)
  Binding on widgetRect { when: root.open; value: root.widgetNow; restoreMode: Binding.RestoreNone }

  screen: popupScreen
  shell: bar && bar.shell ? bar.shell : null
  beside: anchorWindow
  // Each card has a layer name of its own, or two of them on their way in and
  // out would write each other's glass.
  property string part: ""
  surface: "everest-popup-" + (triggerMode === "hover" ? "hover-" : "card-")
    + String(owner && owner.moduleName ? owner.moduleName : "widget").replace(/[^A-Za-z0-9_.-]/g, "-") + (part ? "-" + part : "")
  shown: open
  padding: Style.spacing.popupPadding
  corner: Math.max(Style.cornerRadius, Style.liquidGlass ? Style.space(14) : 0)
  cardWidth: contentWidth
  cardHeight: contentHeight
  from: !bar || bar.position === "top" ? Item.Top
    : bar.position === "bottom" ? Item.Bottom
    : bar.position === "left" ? Item.Left : Item.Right
  // A bead on the widget, no larger than the bar is thick.
  origin: {
    var size = Math.min(widgetRect.width, widgetRect.height)
    return Qt.rect(widgetRect.x + (widgetRect.width - size) / 2, widgetRect.y + (widgetRect.height - size) / 2, size, size)
  }

  readonly property bool besideBar: !!bar && (bar.position === "left" || bar.position === "right")
  cardX: {
    if (!bar) return 0
    var x = bar.position === "left" ? barThickness + margin
      : bar.position === "right" ? screenW - barThickness - margin - contentWidth
      : centerOnBar ? (screenW - contentWidth) / 2
      : widgetRect.x + (widgetRect.width - contentWidth) / 2
    return Math.round(besideBar ? x : Math.max(margin, Math.min(x, screenW - contentWidth - margin)))
  }
  cardY: {
    if (!bar) return 0
    var y = bar.position === "top" ? barThickness + margin
      : bar.position === "bottom" ? screenH - barThickness - margin - contentHeight
      : centerOnBar ? (screenH - contentHeight) / 2
      : widgetRect.y + (widgetRect.height - contentHeight) / 2
    return Math.round(besideBar ? Math.max(margin, Math.min(y, screenH - contentHeight - margin)) : y)
  }

  onOpenChanged: {
    if (!bar) return
    if (open) bar.requestPopout(coordinatorKey)
    else if (bar.activePopout === coordinatorKey) bar.releasePopout(coordinatorKey)
  }

  // Outside-click dismissal via Hyprland's focus grab. While `active`, input
  // is routed only to the listed windows; clicking anywhere else clears the
  // grab and we close the popup. Skipped for hover-mode popups so the cursor
  // can move freely between the trigger and the popup.
  HyprlandFocusGrab {
    active: root.open && root.triggerMode === "click"
    windows: root.anchorWindow ? [root, root.anchorWindow] : [root]
    onCleared: root.close()
  }
}
