import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "DockModel.js" as DockModel

// One screen's dock. Mapped only while this screen is on a workspace that has
// one, so a session with the tiled dock turned off holds no live layer surface
// and dmabuf swapchain on its tiled workspaces. Under a fullscreen window it
// stays mapped and as it was, since the compositor keeps it out of sight:
// mapping it again would bring the dock in several frames late on the way
// back to a workspace that shows it.
PanelWindow {
  id: window
  visible: window.present
  // Right-to-left languages read this window mirrored.
  Binding { target: window.contentItem; property: "LayoutMirroring.enabled"; value: Commons.I18n.rightToLeft }
  Binding { target: window.contentItem; property: "LayoutMirroring.childrenInherit"; value: true }


  property var dock: null

  readonly property string position: dock ? dock.position : "bottom"
  readonly property bool vertical: dock ? dock.vertical : false
  readonly property bool glass: !!dock && dock.glass
  readonly property bool materialConfigured: !!dock && !!dock.shell && !!dock.shell.shellConfig && !!dock.shell.shellConfig.materials && dock.shell.shellConfig.materials.layerGeometry === true
  // The near-clear shelf stands on glass the compositor draws behind it.
  // With blur off (Low Power Mode) nothing is drawn there, and the shelf
  // keeps its solid fill.
  readonly property bool opticalMaterial: Style.glassDrawn && materialConfigured
  readonly property var appearanceConfig: dock && dock.dockConfig ? dock.dockConfig : ({})
  readonly property int surfaceInset: glass ? Math.max(0, Number(appearanceConfig.padding ?? Style.space(6))) : 0
  readonly property int surfaceRadius: Math.max(Style.cornerRadius, Number(appearanceConfig.radius ?? Style.space(22)))
  readonly property bool showApps: appearanceConfig.showApps !== false
  readonly property var monitor: Hyprland.monitorFor(screen)
  readonly property var workspace: monitor ? monitor.activeWorkspace : null
  readonly property int workspaceId: workspace ? workspace.id : -1
  // The most fullscreen window on the workspace, as Hyprland counts it: 1 is
  // maximized, and 2 or 3 fullscreen.
  readonly property int fullscreenMode: currentFullscreenMode()

  function currentFullscreenMode() {
    var mode = 0
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var toplevel = toplevels[i]
      if (!toplevel.workspace || toplevel.workspace.id !== workspaceId) continue
      var ipc = toplevel.lastIpcObject
      mode = Math.max(mode, ipc && ipc.fullscreen ? ipc.fullscreen : 0)
    }
    return mode
  }

  // Whether a fullscreen window is over the dock, worked out afresh: asked in
  // the middle of a switch of workspace, the properties above may not have
  // caught up with it yet.
  function covered() {
    return currentFullscreenMode() >= 2
  }
  readonly property bool floating: !!dock && dock.isFloating(workspaceId)
  // Whether the workspace has a window on it. One minimized to the dock waits
  // on a workspace of its own, so it does not count.
  readonly property bool occupied: {
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      if (toplevels[i].workspace && toplevels[i].workspace.id === workspaceId) return true
    }
    return false
  }
  // An auto dock is glassy once its workspace has a window, and clear on
  // the wallpaper of an empty one.
  readonly property bool glassy: !!dock && (dock.background === "glassy" || (dock.background === "auto" && occupied))
  readonly property bool present: !!dock && dock.visibility !== "off" && (floating || !!workspace)
  readonly property bool shown: present && fullscreenMode < 2
  // A hidden dock waits off screen until the pointer reaches its edge, and
  // stays while the pointer, a menu, or a drag still needs it. As it comes, the
  // dock stays out on an empty workspace, where it is the way to start
  // something, and hides once the workspace has a window. It can also be set to
  // stay out always or to hide always. A maximized window hides it either way,
  // so it can still be called up.
  readonly property bool autohide: !!dock && (dock.visibility === "hidden" || fullscreenMode === 1 || (dock.visibility === "first-app" && occupied))
  property bool revealed: false
  readonly property bool menuOpen: menuItem !== null || settingsMenu
  readonly property bool tucked: autohide && !(revealed || menuOpen || extras.busy || dragging || movingDock || holdOpen || insertIndex >= 0)
  readonly property bool contentShown: shown && !tucked

  readonly property int gap: glass ? Math.max(0, Number(appearanceConfig.margin ?? Style.space(8))) : Style.spacing.xs
  readonly property int iconSize: Math.max(16, Math.min(96, Math.round(Number(appearanceConfig.iconSize) || 36 * Style.fontScale)))
  // Each app has a square slot with its icon in the middle, and the slots run
  // straight to the edge of the dock. Each slot also includes the gap at the
  // screen edge. These offsets keep the icons, the shelf and the glass inset
  // when the extra space comes before them.
  readonly property int slotSize: Math.max(iconSize, Math.round(Number(appearanceConfig.slotSize) || iconSize + Style.spacing.md * 2))
  readonly property int iconInset: Math.round((slotSize - iconSize) / 2)
  readonly property int leftInset: position === "left" ? gap : 0
  readonly property int topInset: position === "top" ? gap : 0
  // How large magnification makes the icon under the pointer.
  readonly property real magnifiedScale: Math.max(1, Math.min(128, Number(appearanceConfig.magnifiedSize) || iconSize * 1.6) / iconSize)
  // An app that is starting pulses down to this.
  readonly property real pulseOpacity: 0.7
  // Room inward of the dock for its menus, the tallest of which, the Dock's
  // settings, has five rows, and for icons magnification raises out of it.
  readonly property int popupRoom: Style.spacing.popupRowHeight * 5 + Style.spacing.sm * 2 + Style.normalBorderWidth * 2 + gap * 2 + dockMagnifier.room
  // Liquid glass casts its shadows inside this layer, so the layer reaches
  // that much further inward than the menus do. It goes by liquid glass being
  // there to draw, not by a menu being open: the layer keeps one size.
  readonly property int shadowRoom: glass && dockGlass.liquidAvailable ? dockGlass.shadowReach : 0
  property alias magnifier: dockMagnifier
  // The Dock's liquid glass, for what stands in this layer from another file.
  property alias glassGroup: dockGlass
  // The app slots' places among the Dock's slots, after the apps button.
  readonly property int appBase: showApps ? 1 : 0
  // A submenu opens beside the menu, which a vertical dock needs the width for.
  // It is as wide as the widest choice any of the submenus holds, so none is
  // clipped by the window, and the window does not resize as one opens.
  readonly property int submenuRoom: Math.max(Style.space(140), Math.ceil(submenu.widestOf(false))) + Style.spacing.sm * 2 + Style.normalBorderWidth * 2 + gap
  // Icons pop away from the screen edge.
  readonly property int popOrigin: position === "top" ? Item.Top
    : position === "left" ? Item.Left
    : position === "right" ? Item.Right
    : Item.Bottom

  // The app being dragged along the dock, how far the pointer has taken it,
  // and the slot it would land in.
  property int dragIndex: -1
  property int dropIndex: -1
  property real dragOffset: 0
  readonly property bool dragging: dragIndex >= 0
  // Off while a drop resets the slots: they snap to where the reorder puts
  // them rather than sliding back from where they stepped aside. Set before
  // the drag state changes, so the slots never see the reset animated.
  property bool animateShifts: true
  // After a drop the slots have moved under a pointer that has not, so what
  // they think is hovered is stale until it moves again.
  property bool hoverStale: false
  property point dropPoint
  // Where an app dragged in from the app grid would land, or -1.
  property int insertIndex: -1
  // The apps button dragged toward another screen edge moves the dock there,
  // to any edge but the bar's.
  property bool movingDock: false
  // A dock that has just moved stays out a moment, auto-hide or not, so it is
  // seen to have arrived rather than vanishing as it lands.
  property bool holdOpen: false

  function holdOpenBriefly() {
    window.holdOpen = true
    holdTimer.restart()
  }

  // A move asked for here: by the drag or the Position menu. The saved
  // position lands a moment later, so the dock is held open from the request
  // and again from its arrival. A position that arrives unasked, as the saved
  // one does at startup, holds nothing open.
  property bool moveRequested: false

  function moveTo(edge) {
    window.moveRequested = true
    window.holdOpenBriefly()
    Util.execDetached("omarchy-dock position " + edge)
  }

  onPositionChanged: {
    if (!window.moveRequested) return
    window.moveRequested = false
    window.holdOpenBriefly()
  }

  Timer {
    id: holdTimer
    interval: 1000
    onTriggered: {
      window.holdOpen = false
      if (window.autohide) hideTimer.restart()
    }
  }

  // The edge the pointer is nearest while the dock is dragged, shown by the
  // outline that previews the move.
  function trackMove(point) {
    if (!window.dock) return
    window.dock.moveScreen = window.screen
    window.dock.moveLength = window.restLength
    window.dock.moveThickness = window.slotSize
    window.dock.moveEdge = DockModel.nearestEdge(point.x, point.y, window.screen.width, window.screen.height, window.barEdge)
  }

  function endMove() {
    window.movingDock = false
    if (!window.dock) return
    window.dock.moveEdge = ""
    window.dock.moveScreen = null
  }
  // The bar's edge, which the dock keeps off. A hidden bar holds none.
  readonly property string barEdge: dock && dock.shell && dock.shell.bar && !dock.shell.bar.barHidden ? String(dock.shell.bar.position || "top") : ""

  // Where this window sits on its screen, which a point from the app grid's
  // fullscreen surface is given in: against its edge, clear of the space
  // other surfaces such as the bar reserve. Hyprland lists that space as
  // left, top, right, bottom.
  function origin() {
    var reserved = monitor && monitor.lastIpcObject && monitor.lastIpcObject.reserved ? monitor.lastIpcObject.reserved : [0, 0, 0, 0]
    var left = reserved[0] || 0, top = reserved[1] || 0, right = reserved[2] || 0, bottom = reserved[3] || 0
    var x = window.position === "right" ? screen.width - right - window.width : left
    var y = window.position === "bottom" ? screen.height - bottom - window.height : top
    return Qt.point(x, y)
  }

  // The dock's length at rest. body is as long as magnification has made it,
  // which changes with every move of the pointer, so whatever tells of the
  // dock's geometry goes by this and restX and restY.
  readonly property real restLength: {
    var length = window.surfaceInset * 2
    for (var i = 0; i < dockMagnifier.slots.length; i++) length += dockMagnifier.slots[i]
    return length
  }
  readonly property real restX: window.vertical ? body.x : Math.round((window.width - restLength) / 2)
  readonly property real restY: window.vertical ? Math.round((window.height - restLength) / 2) : body.y

  // The macOS desktop flies a minimized window into its app's icon and keeps
  // tiled windows clear of a dock that stays out (default/hypr/
  // macos-windows.lua). It is told where the icons rest, out of their tuck,
  // whenever that changes: the slots run straight from the dock's inset, so
  // their places follow from the slot count and sizes without reading items.
  readonly property bool publishesLayout: !!dock && dock.windowManagement
  readonly property string layoutDispatch: publishesLayout && screen ? layoutLiteral() : ""
  onLayoutDispatchChanged: if (layoutDispatch) Qt.callLater(window.publishLayout)
  // Also when the dock comes up (below), and after a config reload, which
  // starts the compositor's Lua afresh and forgets what was published.

  Connections {
    target: window.publishesLayout ? Hyprland : null
    function onRawEvent(event) {
      if (event && String(event.name) === "configreloaded") Qt.callLater(window.publishLayout)
    }
  }

  function publishLayout() {
    if (window.layoutDispatch) Hyprland.dispatch(window.layoutDispatch)
  }

  function layoutLiteral() {
    var at = window.origin()
    // At rest, not as magnified: body grows with the pointer, and a report
    // per pointer move would flood the compositor.
    var thickness = window.slotSize + window.surfaceInset * 2
    var restX = window.position === "left" ? window.gap
      : window.position === "right" ? window.width - thickness - window.gap
      : Math.round((window.width - window.restLength) / 2)
    var restY = window.position === "top" ? window.gap
      : window.position === "bottom" ? window.height - thickness - window.gap
      : Math.round((window.height - window.restLength) / 2)
    var x0 = screen.x + at.x + restX + window.surfaceInset + window.iconInset
    var y0 = screen.y + at.y + restY + window.surfaceInset + window.iconInset
    var icons = []
    var model = window.dock ? window.dock.itemModel : null
    var count = model ? appRepeater.count : 0
    for (var i = 0; i < count && model && i < model.count; i++) {
      var item = window.dock.itemFor(model.get(i).key)
      var along = ((window.showApps ? 1 : 0) + i) * window.slotSize
      var rect = "{ x = " + Math.round(x0 + (window.vertical ? 0 : along)) + ", y = " + Math.round(y0 + (window.vertical ? along : 0))
        + ", w = " + window.iconSize + ", h = " + window.iconSize + " }"
      var windows = item ? item.windows : []
      for (var j = 0; j < windows.length; j++) {
        var address = String(windows[j].address || "").toLowerCase()
        if (address.indexOf("0x") !== 0) address = "0x" + address
        if (/^0x[0-9a-f]+$/.test(address)) icons.push("[\"" + address + "\"] = " + rect)
      }
    }
    var band = !window.shown || window.autohide ? 0 : window.gap + window.slotSize + window.surfaceInset * 2
    return "everest_windows.dock(" + JSON.stringify(screen.name) + ", " + JSON.stringify(window.position) + ", " + band + ", { " + icons.join(", ") + " })"
  }

  // An app from the app grid lands where the pointer is, once it is over the
  // dock or close to it on the inward side.
  function moveExternalDrag(screenX, screenY) {
    var at = window.origin()
    var point = Qt.point(screenX - at.x - window.restX, screenY - at.y - window.restY)
    var reach = window.slotSize
    var along = window.vertical ? point.y : point.x
    var across = window.vertical ? point.x : point.y
    var length = window.restLength
    var depth = window.vertical ? body.width : body.height
    var near = along >= -window.slotSize && along <= length + window.slotSize && across >= -reach && across <= depth + reach
    if (window.shown && window.autohide && near) window.revealed = true
    window.insertIndex = window.shown && near ? window.slotIndexAt(point) : -1
  }

  function dropExternalDrag(screenX, screenY, key) {
    window.moveExternalDrag(screenX, screenY)
    window.settleShifts()
    if (window.insertIndex >= 0 && key && window.dock) window.dock.pinAt(key, window.insertIndex)
    window.endExternalDrag()
  }

  function endExternalDrag() {
    window.insertIndex = -1
    if (window.autohide) hideTimer.restart()
  }

  // The slot a point along the dock falls before, counting from the first app,
  // which comes after the apps button.
  function slotIndexAt(point) {
    var along = (window.vertical ? point.y : point.x) - window.surfaceInset
    var first = window.showApps ? window.slotSize : 0
    var count = window.dock ? window.dock.itemModel.count : 0
    return Math.max(0, Math.min(count, Math.round((along - first) / window.slotSize)))
  }
  // Where a slot is on the screen, as deep as the Dock and whatever stands
  // out of it, for what opens beside it.
  function screenRect(slot) {
    var at = window.origin()
    var center = slot.mapToItem(window.contentItem, slot.width / 2, slot.height / 2)
    var out = dockMagnifier.overflow
    if (window.vertical)
      return Qt.rect(at.x + body.x - (window.position === "right" ? out : 0), at.y + center.y - slot.height / 2, body.width + out, slot.height)
    return Qt.rect(at.x + center.x - slot.width / 2, at.y + body.y - (window.position === "bottom" ? out : 0), slot.width, body.height + out)
  }

  function resumeAutohide() {
    if (window.autohide) hideTimer.restart()
  }

  property var menuItem: null
  property Item menuSlot: null
  // The apps button's menu: where the dock sits, the layout, and when the dock
  // is out. Each opens its choices in a submenu beside it, on hover as a menu
  // bar's do, or on a click.
  property bool settingsMenu: false
  property string openSubmenu: ""
  // Whether the submenu opens on the near side of the menu, for the rows'
  // marks to point that way.
  readonly property bool submenuBefore: submenu.x < menu.x
  property int visibleTooltips: 0
  // The glass of the menu that is open, or of the last one that was: the pour
  // of the slot it came out of. The menu's place and whether it is up, for the
  // slots, which each hold the glass of the menu opened from them.
  property DockPour menuPour: null
  readonly property bool menuShown: menu.visible
  readonly property rect menuRect: Qt.rect(menu.x, menu.y, menu.width, menu.height)
  // How much of the theme's frost the body keeps. Liquid glass is tinted by the
  // compositor, so the frost that kept acrylic from going grey would flatten it.
  readonly property real bodyFrost: dockGlass.liquid ? 0.35 : 1

  // What the menus are filled with. In liquid glass they are pieces of the
  // Dock's clear glass, which leaves the backdrop sharp and a little enlarged:
  // a fill thinner than this lets a bright page's text compete with the rows.
  readonly property color menuFill: {
    var fill = Commons.Color.popups.background
    return dockGlass.liquid ? Util.alpha(fill, Math.max(fill.a, 0.82)) : fill
  }

  onWorkspaceIdChanged: if (dock) dock.readMode(workspaceId)
  onShownChanged: {
    if (shown) return
    closeMenu()
    endMove()
    window.revealed = false
  }
  Component.onCompleted: {
    if (dock) dock.readMode(workspaceId)
    if (layoutDispatch) Qt.callLater(window.publishLayout)
  }

  function openMenu(item, slot) {
    window.settingsMenu = false
    window.menuItem = item
    window.menuSlot = slot
  }

  function openSettingsMenu(slot) {
    window.menuItem = null
    window.openSubmenu = ""
    window.settingsMenu = true
    window.menuSlot = slot
  }

  // The layout picked here goes to the workspace the dock is on and becomes
  // the default every workspace uses, as under Appearance > Workspace Layout.
  // Other workspaces with windows on them keep the layout they have. The
  // layout commands act on the focused workspace, so a choice on another
  // screen's dock focuses that screen first. The default is saved only when
  // it changes, as saving it reloads Hyprland, and not at all for a workspace
  // that cannot take a layout, such as a named one.
  function setLayout(mode) {
    var command = "omarchy-hyprland-workspace-layout-toggle " + mode
      + " && if [[ $(omarchy-hyprland-workspace-layout-default) != \"" + mode + "\" ]]; then omarchy-hyprland-workspace-layout-default " + mode + "; fi"
    if (window.monitor && !window.monitor.focused)
      command = "hyprctl dispatch " + Util.shellQuote("hl.dsp.focus({ monitor = \"" + window.monitor.name + "\" })") + " >/dev/null && { " + command + "; }"
    Util.execDetached(command)
  }

  function settleShifts() {
    window.animateShifts = false
    Qt.callLater(function() { window.animateShifts = true })
  }

  function endDrag() {
    window.settleShifts()
    window.hoverStale = true
    window.dragIndex = -1
    window.dropIndex = -1
    window.dragOffset = 0
  }

  function closeMenu() {
    window.menuItem = null
    window.settingsMenu = false
    window.openSubmenu = ""
    window.menuSlot = null
    if (window.autohide) hideTimer.restart()
  }

  // Places the menu inward of the dock, centered on a slot.
  function popupX(slot, popup) {
    if (!slot) return 0
    var center = slot.mapToItem(window.contentItem, slot.width / 2, 0).x
    if (window.position === "left") return body.x + body.width + dockMagnifier.overflow + window.gap
    if (window.position === "right") return body.x - dockMagnifier.overflow - window.gap - popup.width
    return Math.max(window.gap, Math.min(window.width - popup.width - window.gap, center - popup.width / 2))
  }

  // A submenu sits beside the menu, away from the dock, with its first row
  // level with the row that opened it, as far as the room inward of the dock
  // allows. It overlaps the menu by a border, as macOS's do, so the two share
  // one edge rather than standing a sliver apart.
  function submenuX(popup) {
    var after = menu.x + menu.width - Style.normalBorderWidth
    var before = menu.x - popup.width + Style.normalBorderWidth
    if (window.position === "left") return after
    if (window.position === "right") return before
    if (Commons.I18n.rightToLeft) return before >= window.gap ? before : after
    return after + popup.width <= window.width - window.gap ? after : before
  }

  function submenuY(row, popup) {
    if (!row) return 0
    var top = menu.y + menuColumn.y + row.y - popup.contentTopInset
    // The layer's inward edge is past the room kept for the glass's shadow.
    var low = window.position === "top" ? body.y + body.height + window.gap
      : window.gap + (window.position === "bottom" ? window.shadowRoom : 0)
    var high = window.position === "bottom" ? body.y - window.gap - popup.height
      : window.height - popup.height - window.gap - (window.position === "top" ? window.shadowRoom : 0)
    return Math.max(low, Math.min(high, top))
  }

  // The bead of glass a menu or a label pours out of: just inside the Dock's
  // inward edge, under the middle of its slot, where the Dock hides it until
  // it grows.
  function beadAt(slot) {
    if (!slot) return Qt.rect(0, 0, 0, 0)
    var center = slot.mapToItem(window.contentItem, slot.width / 2, slot.height / 2)
    var along = Math.round(window.iconSize * 0.6), across = Style.space(12)
    if (window.vertical)
      return Qt.rect(window.position === "left" ? body.x + body.width - across : body.x, center.y - along / 2, across, along)
    return Qt.rect(center.x - along / 2, window.position === "top" ? body.y + body.height - across : body.y, along, across)
  }

  // The same for a submenu: a bead inside the menu, at the end of the row
  // that opened it on the side the submenu stands.
  function rowBead(row) {
    if (!row) return Qt.rect(0, 0, 0, 0)
    var across = Style.space(12), along = Math.round(row.height * 0.6)
    var left = menu.x + menuColumn.x + row.x
    return Qt.rect(window.submenuBefore ? left : left + row.width - across,
                   menu.y + menuColumn.y + row.y + (row.height - along) / 2, across, along)
  }

  function popupY(slot, popup) {
    if (!slot) return 0
    var center = slot.mapToItem(window.contentItem, 0, slot.height / 2).y
    if (window.position === "top") return body.y + body.height + dockMagnifier.overflow + window.gap
    if (window.position === "bottom") return body.y - dockMagnifier.overflow - window.gap - popup.height
    return Math.max(window.gap, Math.min(window.height - popup.height - window.gap, center - popup.height / 2))
  }

  color: "transparent"
  WlrLayershell.namespace: "omarchy-dock"
  WlrLayershell.layer: WlrLayer.Top
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  // Kept clear of the bar's reserved edge, without reserving one of its own:
  // floating windows go where they are put.
  exclusionMode: ExclusionMode.Normal
  exclusiveZone: 0

  anchors {
    top: window.position !== "bottom"
    bottom: window.position !== "top"
    left: window.position !== "right"
    right: window.position !== "left"
  }

  implicitWidth: window.vertical ? window.gap + window.slotSize + window.surfaceInset * 2 + window.popupRoom + window.submenuRoom + window.shadowRoom : 0
  implicitHeight: window.vertical ? 0 : window.gap + window.slotSize + window.surfaceInset * 2 + window.popupRoom + window.shadowRoom

  mask: Region {
    item: window.contentShown ? body : null

    Region { item: window.contentShown && dockMagnifier.overflow > 0 ? magnifiedZone : null }
    Region { item: window.shown && window.autohide ? edgeTrigger : null }
    Region { item: menu.visible ? menu : null }
    Region { item: submenu.visible ? submenu : null }
  }

  onAutohideChanged: window.revealed = false

  Timer {
    id: hideTimer
    // Long enough to cross a gap between the edge and the icons, no longer.
    interval: 150
    onTriggered: {
      if (!bodyHover.hovered && !edgeHover.hovered && !window.menuOpen && !extras.busy && !window.dragging && !window.movingDock && !window.holdOpen) window.revealed = false
    }
  }

  // Keep the native shape attached until the existing tuck animation has
  // carried the body fully off screen. Workspace changes hide it at once.
  readonly property bool materialShown: glass && shown && body.tuck < slotSize + surfaceInset * 2 + gap

  // The Dock's glass wherever liquid glass is not drawn. The group below has
  // the layer when it is, and the two never hold it together.
  LayerMaterial {
    layerWindow: window
    regionItem: bodySurface
    shell: window.dock ? window.dock.shell : null
    radius: window.surfaceRadius
    // Qt ToolTip and the context menu paint into this same layer outside body.
    // Keep their existing blur while the pointer/menu owns that extra area.
    clipToRegion: !bodyHover.hovered && !window.menuOpen && window.visibleTooltips === 0
    // Icons on clear glass, as on a Mac: the backdrop stays recognisable.
    glass: "clear"
    active: window.materialShown && !dockGlass.liquidAvailable
  }

  // Liquid glass draws the Dock and what opens from it as one piece: the body,
  // the menu and its submenu, and the label over an icon. Nothing outside a
  // shape is blurred there, so the clip always holds. Only the body is a shape
  // here; a menu, a submenu and a label are each a DockPour, which grows out
  // of the Dock and flows back into it.
  // An open menu is joined to the Dock by a neck of glass across the gap
  // between them, which magnification widens: two edges join only while merge
  // is more than twice what parts them. The neck rides a spring of its own, in
  // step with the menu's glass: it stretches as that runs past its plate and
  // settles with it.
  LayerMaterialGroup {
    id: dockGlass

    // The light under the pointer comes up as it reaches the Dock or an icon
    // raised out of it, and leaves a little quicker.
    readonly property bool lit: liquid && window.contentShown && (bodyHover.hovered || magnifyHover.hovered)

    layerWindow: window
    shell: window.dock ? window.dock.shell : null
    glass: "clear"
    clipToRegion: true
    active: window.materialShown
    merge: Math.max(neck.reach, bud.reach) * 2.5 * (window.gap + dockMagnifier.overflow)
    pointerIntensity: lit ? 1 : 0

    Behavior on pointerIntensity {
      enabled: dockGlass.liquidAvailable
      NumberAnimation { duration: Style.duration(dockGlass.lit ? 160 : 110); easing.type: Easing.OutCubic }
    }

    // Thins with the body while the dock is dragged to another edge.
    LayerMaterialShape { item: bodySurface; radius: window.surfaceRadius; strength: body.opacity }
  }

  LiquidSpring {
    id: neck

    // How far the glass reaches for the menu, as a share of the reach at
    // rest. It is most of the way there while the menu's glass is still a
    // bead, so the bead stands on the Dock with a fillet rather than a crease,
    // and past 1 it follows the spring, so the neck thickens as the menu runs
    // past its plate.
    readonly property real reach: {
      var v = Math.max(0, value)
      return v < 1 ? 1 - Math.pow(1 - v, 3) : v
    }

    target: window.menuOpen ? 1 : 0
    enabled: dockGlass.liquid
    // Back as the menu's glass goes back.
    pullBack: 10
    dampingBack: 0.62
  }

  // A label buds off the Dock. It comes to rest clear of it, so the glass
  // reaches for it only on the way: from nothing, to a neck the label hangs on
  // as it leaves the Dock's edge, to nothing again. This spring is slower than
  // the label's own, so the neck stretches and lets go after the label has
  // landed; on the way back the two keep step, and the label is caught as it
  // nears the Dock.
  LiquidSpring {
    id: bud

    readonly property real reach: {
      var v = Math.max(0, Math.min(1, value))
      return 4 * v * (1 - v)
    }

    target: window.visibleTooltips > 0 ? 1 : 0
    enabled: dockGlass.liquid
    pull: 3
    pullBack: 10
    dampingBack: 0.62
  }

  // The submenu's glass comes out of the menu's, at the row that opened it,
  // and moves with its choices from one row's to the next.
  DockPour {
    id: submenuPour
    group: dockGlass
    surface: window.contentItem
    shown: submenu.visible
    landing: Qt.rect(submenu.x, submenu.y, submenu.width, submenu.height)
    source: shown ? window.rowBead(submenu.row) : Qt.rect(0, 0, 0, 0)
    within: window.menuPour
    radius: submenu.radius
    order: 2
    tint: window.menuFill
  }

  // The zone that brings an auto-hidden dock back and keeps it out. Tucked, it
  // is a strip along the screen edge, running past both ends of the dock so a
  // pointer aimed at the last icon still lands in it. Out, it reaches around
  // the dock by half its depth, so a pointer straying just off the icons does
  // not send the dock away.
  Item {
    id: edgeTrigger

    readonly property int margin: Math.round((window.slotSize + window.gap) / 2)
    readonly property int depth: window.tucked ? (window.gap + Style.spacing.xxs) * 2 : window.gap + window.slotSize + margin
    readonly property int length: (window.vertical ? body.height : body.width) + margin * 2

    x: window.position === "left" ? 0 : window.position === "right" ? window.width - depth : body.x - margin
    y: window.position === "top" ? 0 : window.position === "bottom" ? window.height - depth : body.y - margin
    width: window.vertical ? depth : length
    height: window.vertical ? length : depth

    // A file dragged to the edge brings a hidden Dock out, to be dropped on
    // the Trash.
    DropArea {
      anchors.fill: parent
      enabled: extras.showTrash && window.autohide
      onEntered: window.revealed = true
      onExited: hideTimer.restart()
    }

    HoverHandler {
      id: edgeHover
      onHoveredChanged: {
        if (hovered) window.revealed = true
        else hideTimer.restart()
      }
    }
  }

  DockMagnifier {
    id: dockMagnifier

    active: !!window.dock && window.dock.magnification
    hovered: magnifyHover.hovered && window.contentShown
    held: window.menuOpen || extras.open
    flat: window.dragging || window.movingDock || window.insertIndex >= 0 || extras.dragOver
    iconSize: window.iconSize
    slotSize: window.slotSize
    headroom: window.iconInset + window.surfaceInset
    maxScale: window.magnifiedScale
    slots: {
      var out = []
      var count = window.appBase + appRepeater.count
      for (var i = 0; i < count; i++) out.push(window.slotSize)
      return out.concat(extras.restSlots)
    }
    grows: {
      var out = []
      var count = window.appBase + appRepeater.count
      for (var i = 0; i < count; i++) out.push(true)
      return out.concat(extras.restGrows)
    }
  }

  // The room above the Dock that raised icons stand in.
  Item {
    id: magnifiedZone

    x: window.position === "left" ? body.x + body.width : window.position === "right" ? body.x - width : body.x
    y: window.position === "top" ? body.y + body.height : window.position === "bottom" ? body.y - height : body.y
    width: window.vertical ? dockMagnifier.overflow : body.width
    height: window.vertical ? body.height : dockMagnifier.overflow
  }

  HyprlandFocusGrab {
    active: window.menuOpen
    windows: [window]
    onCleared: window.closeMenu()
  }

  // A glassy dock stands its icons on a see-through shelf of the theme's
  // background, which Hyprland blurs behind (the dock-glassy toggle, as for a
  // glassy bar); a clear one leaves them bare on whatever is under them. An
  // auto dock goes by its workspace having a window and not by what the
  // dock is over: any choice made by that was wrong on some window.
  //
  // The shelf belongs to the dock, and slides and dims with it. It wraps the
  // icons and not the slots the icons sit in, so it is slim and stands clear
  // of the screen edge, with more room past the ends than across: equal
  // room looks tighter at the ends, where the icons' own shapes fall away.
  // Along a side it is as wide as the slots: icons are as wide as they get
  // more often than as tall, and a slim shelf pinches them.
  Rectangle {
    readonly property int inset: window.iconInset - Style.spacing.sm
    readonly property int past: Style.spacing.xxs

    id: shelf

    // The window that makes an auto dock glassy can also send the dock
    // off, and the shelf would flash onto it as it left. A dock on its way out
    // stays as it was, and has the shelf the next time it comes. Asked once
    // everything the window changes has settled, in whichever order the
    // bindings update.
    property bool on: false
    readonly property bool leaving: window.tucked && body.tuck < body.tuckTarget

    function place() {
      if (!(window.glassy && leaving)) on = window.glassy
    }

    onLeavingChanged: place()
    Component.onCompleted: place()

    Connections {
      target: window
      function onGlassyChanged() { Qt.callLater(shelf.place) }
    }

    visible: !window.glass && on && window.present && body.tuck < window.slotSize + window.gap
    opacity: body.opacity
    color: Util.alpha(Commons.Color.background, 0.35)
    radius: Math.round(window.slotSize * 0.2)
    x: window.vertical ? body.x + window.leftInset : body.x - past
    y: window.vertical ? body.y - past : body.y + window.topInset + inset
    width: window.vertical ? window.slotSize : body.width + past * 2
    height: window.vertical ? body.height + past * 2 : window.slotSize - inset * 2
  }

  Item {
    id: body

    // Dimmed while the dock is being dragged to another edge.
    opacity: window.movingDock ? 0.45 : 1
    Behavior on opacity { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

    // The strip keeps its order in every language, like the bar: drags and
    // drops reckon slots along x from the first app. Only the menu mirrors.
    LayoutMirroring.enabled: false
    LayoutMirroring.childrenInherit: true

    // Across, it is a slot with its gap deep whatever slots it holds: the
    // Downloads stack and the Trash take no gap of their own.
    width: window.vertical ? window.slotSize + window.gap + window.surfaceInset * 2 : slots.implicitWidth + window.surfaceInset * 2
    height: window.vertical ? slots.implicitHeight + window.surfaceInset * 2 : window.slotSize + window.gap + window.surfaceInset * 2
    // How far the dock is tucked past its edge. Auto-hide slides it, but only
    // on the workspace it was already out on: a dock that was not shown, or
    // one arriving with a switch of workspace, is where it belongs at once.
    // Switching happens all day, and a dock sliding off as the windows come
    // in says nothing about where either went.
    readonly property real tuckTarget: window.tucked ? window.slotSize + window.surfaceInset * 2 + window.gap : 0
    property real tuck: 0
    // The workspace the dock has been placed on. It follows a switch only
    // once everything the switch changes has settled, so whatever comes of
    // the switch finds the two apart, in whichever order the bindings update.
    property int tuckWorkspace: -1

    // Under a fullscreen window the dock is out of sight and stays where it
    // was on the workspace before. The compositor brings a layer it hid back
    // as last drawn, some frames before the shell can draw it again, and the
    // workspace gone back to is most often the one just left: tucked here, the
    // wallpaper would stand without its dock for those frames.
    function placeTuck() {
      if (window.covered()) return
      tuckMotion.stop()
      if (window.present && tuckWorkspace === window.workspaceId) {
        tuckMotion.to = tuckTarget
        tuckMotion.start()
      } else {
        tuck = tuckTarget
      }
    }

    function catchUpTuck() {
      if (window.covered()) return
      tuckMotion.stop()
      tuck = tuckTarget
    }

    function settleWorkspace() {
      tuckWorkspace = window.workspaceId
    }

    onTuckTargetChanged: placeTuck()
    Component.onCompleted: {
      settleWorkspace()
      tuck = tuckTarget
    }

    Connections {
      target: window
      function onWorkspaceIdChanged() { Qt.callLater(body.settleWorkspace) }
      function onShownChanged() { body.catchUpTuck() }
    }

    // Tucking away is quicker than coming back, though not so quick that the
    // dock seems to vanish rather than slide off. A gentler curve than
    // Style.easeOut, which crosses the short slide in a frame or two.
    NumberAnimation {
      id: tuckMotion
      target: body
      property: "tuck"
      duration: Style.duration(tuckMotion.to > 0 ? 156 : 180)
      easing.type: Easing.OutCubic
    }

    x: window.position === "left" ? -tuck
      : window.position === "right" ? window.width - width + tuck
      : Math.round((window.width - width) / 2 + dockMagnifier.shift)
    y: window.position === "top" ? -tuck
      : window.position === "bottom" ? window.height - height + tuck
      : Math.round((window.height - height) / 2 + dockMagnifier.shift)

    // What is drawn of the Dock: body less the gap at the screen edge, which
    // the slots take only to be clicked at the edge.
    Item {
      id: bodySurface

      x: window.leftInset
      y: window.topInset
      width: body.width - (window.vertical ? window.gap : 0)
      height: body.height - (window.vertical ? 0 : window.gap)

      // The translucent tint lets the compositor's layer blur supply the
      // background material. The highlight is shell chrome, not refraction.
      // Liquid glass brings its own rim, hairline and shadow from the compositor.
      CardShadow {
        anchors.fill: parent
        visible: window.glass && window.opticalMaterial && !dockGlass.liquid
        radius: window.surfaceRadius
        casts: false
      }

      BorderSurface {
        anchors.fill: parent
        visible: window.glass
        radius: window.surfaceRadius
        borderSpec: window.opticalMaterial ? Border.none() : Border.flat(Util.alpha(Commons.Color.foreground, 0.10), 1)
        gradient: Gradient {
          // Over native glass the Dock is a light frost, so it reads as glass
          // rather than a dark hole on a dark wallpaper.
          GradientStop { position: 0; color: window.opticalMaterial ? Util.alpha(Commons.Color.pick("glass.highlight", Commons.Color.foreground), window.bodyFrost * Commons.Color.pickAlpha("glass.dock-top-alpha", 0.1)) : Util.alpha(Commons.Color.pick("glass.tint", Commons.Color.background), window.materialConfigured ? 0.94 : 0.76) }
          GradientStop { position: 1; color: window.opticalMaterial ? Util.alpha(Commons.Color.pick("glass.highlight", Commons.Color.foreground), window.bodyFrost * Commons.Color.pickAlpha("glass.dock-bottom-alpha", 0.05)) : Util.alpha(Commons.Color.pick("glass.tint", Commons.Color.background), window.materialConfigured ? 0.94 : 0.58) }
        }

        Rectangle {
          anchors.fill: parent
          anchors.margins: 1
          visible: !window.opticalMaterial
          radius: Math.max(0, parent.radius - 1)
          color: "transparent"
          border.width: 1
          border.color: Util.alpha(Commons.Color.foreground, 0.03)
        }

        // On whether liquid glass is available rather than drawn right now: it
        // is drawn whenever the body is in sight, and the rim is not built and
        // thrown away again each time an auto-hidden dock comes and goes.
        Loader { anchors.fill: parent; active: window.opticalMaterial && !dockGlass.liquidAvailable; sourceComponent: GlassRim { radius: window.surfaceRadius } }
      }
    }

    // Follows the pointer for magnification, over raised icons too, which
    // stand out of the Dock.
    HoverHandler {
      id: magnifyHover
      enabled: dockMagnifier.active
      margin: dockMagnifier.overflow
      onPointChanged: {
        if (!hovered) return
        // Reckoned against the Dock at rest, so the answer does not feed
        // back into where the pointer seems to be.
        var at = point.scenePosition
        dockMagnifier.track((window.vertical ? at.y - window.restY : at.x - window.restX) - window.surfaceInset)
      }
    }

    HoverHandler {
      id: bodyHover
      onHoveredChanged: if (!hovered && window.autohide) hideTimer.restart()
      // Only a real move clears it: the release itself reports the pointer too.
      onPointChanged: {
        if (!window.hoverStale || window.dragging) return
        var at = point.position
        if (Math.hypot(at.x - window.dropPoint.x, at.y - window.dropPoint.y) > Style.space(4)) window.hoverStale = false
      }
    }

    // The slots stand on the glass's inset on the side away from the screen
    // edge, and so do the ones without a gap of their own.
    Grid {
      id: slots
      x: window.position === "left" ? body.width - window.surfaceInset - width : window.surfaceInset
      y: window.position === "top" ? body.height - window.surfaceInset - height : window.surfaceInset
      horizontalItemAlignment: window.position === "left" ? Grid.AlignRight : Grid.AlignLeft
      verticalItemAlignment: window.position === "top" ? Grid.AlignBottom : Grid.AlignTop
      columns: window.vertical ? 1 : Math.max(1, appRepeater.count + (window.showApps ? 1 : 0) + (extras.visible ? 1 : 0))

      AppsSlot { visible: window.showApps }

      Repeater {
        id: appRepeater
        model: window.dock ? window.dock.itemModel : null

        delegate: AppSlot {}
      }

      DockExtras {
        id: extras
        dockWindow: window
        firstIndex: window.appBase + appRepeater.count
      }
    }
  }

  component Slot: Item {
    id: slot

    // Only the dragged icon is lifted while a drag is on; none of the others
    // pop as it passes over them.
    property bool hovered: mouse.containsMouse && !window.hoverStale && !window.dragging
    property bool pressed: mouse.pressed
    property string label: ""
    property alias mouse: mouse
    // The slot's place among the Dock's slots, and how magnification has
    // raised it: its icon's scale, and the length that takes.
    property int magIndex: 0
    readonly property real magScale: dockMagnifier.scaleAt(magIndex)
    readonly property real extra: dockMagnifier.extraAt(magIndex)

    width: window.vertical ? window.slotSize + window.gap : window.slotSize + extra
    height: window.vertical ? window.slotSize + extra : window.slotSize + window.gap

    MouseArea {
      id: mouse
      anchors.fill: parent
      // Over the part of a magnified icon that stands out of the Dock too,
      // and through the glass's inset to the screen edge.
      anchors.topMargin: window.position === "bottom" ? -slot.extra : window.position === "top" ? -window.surfaceInset : 0
      anchors.bottomMargin: window.position === "top" ? -slot.extra : window.position === "bottom" ? -window.surfaceInset : 0
      anchors.leftMargin: window.position === "right" ? -slot.extra : window.position === "left" ? -window.surfaceInset : 0
      anchors.rightMargin: window.position === "left" ? -slot.extra : window.position === "right" ? -window.surfaceInset : 0
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
    }

    PanelToolTip {
      id: appTooltip
      property bool countedVisible: false
      onVisibleChanged: {
        if (visible === countedVisible) return
        window.visibleTooltips += visible ? 1 : -1
        countedVisible = visible
      }
      Component.onDestruction: {
        if (!countedVisible) return
        countedVisible = false
        window.visibleTooltips--
      }
      visible: window.glass && slot.hovered && !window.menuOpen && window.contentShown && slot.label.length > 0
      text: slot.label
      x: window.popupX(slot, appTooltip) - slot.mapToItem(window.contentItem, 0, 0).x
      y: window.popupY(slot, appTooltip) - slot.mapToItem(window.contentItem, 0, 0).y
    }

    // The label and its fill wait for the glass to be under them. On the two
    // items and not on the popup, whose own opacity it puts back as it closes.
    Binding { target: appTooltip.contentItem; property: "opacity"; value: labelPour.reveal }
    Binding { target: appTooltip.background; property: "opacity"; value: labelPour.reveal }

    // In liquid glass the label is a small piece of the Dock's glass, under
    // its own fill and border: a bead on the Dock's edge over the icon that
    // grows into the label, quicker than a menu does and with less of a wobble.
    DockPour {
      id: labelPour
      group: dockGlass
      surface: window.contentItem
      shown: appTooltip.visible
      landing: Qt.rect(window.popupX(slot, appTooltip), window.popupY(slot, appTooltip), appTooltip.width, appTooltip.height)
      source: shown ? window.beadAt(slot) : Qt.rect(0, 0, 0, 0)
      order: 3
      spring.pull: 9
      spring.damping: 0.45
    }

    // The glass of the menu opened from this slot. It stays the slot's own as
    // it flows back, so a menu opened from another icon meanwhile pours out of
    // that one with glass of its own.
    DockPour {
      id: menuPour
      group: dockGlass
      surface: window.contentItem
      shown: window.menuShown && window.menuSlot === slot
      landing: window.menuRect
      source: shown ? window.beadAt(slot) : Qt.rect(0, 0, 0, 0)
      radius: menu.radius
      tint: window.menuFill
      onShownChanged: if (shown) window.menuPour = menuPour
    }
  }

  component AppsSlot: Slot {
    id: appsSlot

    magIndex: 0

    label: Commons.I18n.t("dock.searchApps")
    property real displayedShift: window.insertIndex >= 0 ? -window.slotSize / 2 : 0
    property point pressPoint
    property bool dragged: false

    mouse.cursorShape: window.movingDock ? Qt.ClosedHandCursor : Qt.PointingHandCursor

    // Where the pointer is on the screen, which the dock's edge is chosen by.
    function screenPoint(event) {
      var at = window.origin()
      var point = appsSlot.mapToItem(window.contentItem, event.x, event.y)
      return Qt.point(at.x + point.x, at.y + point.y)
    }

    // Only the left button drags; another pressed meanwhile is no part of it.
    // A drag dropped away from the button is followed by no click to clear
    // its mark, so any press outside a drag starts clean.
    mouse.onPressed: function(event) {
      if (!window.movingDock) appsSlot.dragged = false
      if (event.button === Qt.LeftButton) appsSlot.pressPoint = Qt.point(event.x, event.y)
    }

    // Past a short way from where it was pressed, the press is a move of the
    // whole dock rather than a click. From then on the dock dims and an
    // outline shows the edge it would land on.
    mouse.onPositionChanged: function(event) {
      if (!(appsSlot.mouse.pressedButtons & Qt.LeftButton)) return
      if (!window.movingDock) {
        if (Math.hypot(event.x - appsSlot.pressPoint.x, event.y - appsSlot.pressPoint.y) < Style.space(6)) return
        window.closeMenu()
        appsSlot.dragged = true
        window.movingDock = true
      }
      window.trackMove(appsSlot.screenPoint(event))
    }

    mouse.onReleased: function(event) {
      if (!window.movingDock || event.button !== Qt.LeftButton) return
      window.trackMove(appsSlot.screenPoint(event))
      var edge = window.dock ? window.dock.moveEdge : ""
      window.endMove()
      if (edge && edge !== window.position) window.moveTo(edge)
      else if (window.autohide) hideTimer.restart()
    }

    mouse.onCanceled: {
      window.endMove()
      if (window.autohide) hideTimer.restart()
    }

    Behavior on displayedShift {
      enabled: window.animateShifts
      NumberAnimation { duration: Style.duration(150); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    transform: Translate {
      x: window.vertical ? 0 : appsSlot.displayedShift
      y: window.vertical ? appsSlot.displayedShift : 0
    }

    mouse.onClicked: function(event) {
      // A drag ends in a release over the button, which is not a click on it.
      if (appsSlot.dragged) {
        appsSlot.dragged = false
        return
      }
      if (event.button === Qt.RightButton) {
        window.openSettingsMenu(appsSlot)
        return
      }
      window.closeMenu()
      if (window.dock) window.dock.openApps()
    }

    // A grid of app squares reads as "all apps" in any icon theme. Drawn
    // rather than taken from a font, so its edges stay crisp on the
    // transparent dock and it fills its slot like the app icons beside it.
    Item {
      x: window.vertical ? window.leftInset + window.iconInset : Math.round((appsSlot.width - width) / 2)
      y: window.vertical ? Math.round((appsSlot.height - height) / 2) : window.topInset + window.iconInset
      width: window.iconSize
      height: window.iconSize
      // The hover pop eases; magnification, which takes its place, follows
      // the pointer as it is.
      property real pop: appsSlot.hovered && !dockMagnifier.active ? 1.15 : 1
      scale: pop * appsSlot.magScale
      transformOrigin: window.popOrigin

      Behavior on pop { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

      Grid {
        // Snapped to device pixels, so a scaled display can use its half steps.
        readonly property real square: Math.round(window.iconSize * 0.185 * Screen.devicePixelRatio) / Screen.devicePixelRatio
        // A theme change fades it with the bar's palette.
        property color tint: Commons.Color.bar.text

        Behavior on tint { ColorAnimation { duration: Style.duration(250); easing.type: Easing.OutCubic } }

        anchors.centerIn: parent
        columns: 3
        spacing: Math.round(window.iconSize * 0.09)

        Repeater {
          model: 9

          delegate: Rectangle {
            width: parent.square
            height: parent.square
            radius: Math.max(1, Math.round(parent.square * 0.2))
            color: parent.tint
          }
        }
      }
    }
  }

  component AppSlot: Slot {
    id: appSlot

    required property int index
    required property string key
    magIndex: window.appBase + index
    readonly property var modelData: window.dock ? window.dock.itemFor(key) : null
    readonly property bool launching: !!window.dock && window.dock.isLaunching(key)
    readonly property bool lifted: window.dragIndex === index
    property point pressPoint
    property bool dragged: false
    readonly property int windowCount: modelData ? modelData.windows.length : 0
    readonly property bool active: {
      var windows = modelData ? modelData.windows : []
      for (var i = 0; i < windows.length; i++) {
        if (windows[i].toplevel.activated) return true
      }
      return false
    }
    label: {
      var entry = window.dock ? window.dock.entryFor(modelData) : null
      return entry ? entry.name : key
    }
    property real pulse: 1

    // Slots between where the dragged app was and where it would land step
    // aside to make room; the dragged one follows the pointer.
    readonly property real shift: window.insertIndex >= 0 ? (index >= window.insertIndex ? 1 : -1) * window.slotSize / 2
      : !window.dragging ? 0
      : lifted ? window.dragOffset
      : (window.dragIndex < index && index <= window.dropIndex) ? -window.slotSize
      : (window.dropIndex <= index && index < window.dragIndex) ? window.slotSize
      : 0
    property real displayedShift: shift

    // Only while dragging: once the drop reorders the slots, they are already
    // where they were shown.
    Behavior on displayedShift {
      enabled: window.animateShifts && ((window.dragging && !appSlot.lifted) || window.insertIndex >= 0)
      NumberAnimation { duration: Style.duration(150); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    z: lifted ? 1 : 0

    // The slot, and the pointer handling in it, stays where it is; only the
    // icon moves. Reading the pointer through a slot that moves with it would
    // feed each move back into the next.
    // Taken in the window: magnification moves the Dock itself as a drag
    // begins and flattens it.
    function bodyPoint(event) {
      return appSlot.mapToItem(window.contentItem, event.x, event.y)
    }

    mouse.onPressed: function(event) {
      appSlot.dragged = false
      if (event.button === Qt.LeftButton) appSlot.pressPoint = appSlot.bodyPoint(event)
    }

    mouse.onPositionChanged: function(event) {
      if (!(appSlot.mouse.pressedButtons & Qt.LeftButton)) return
      var point = appSlot.bodyPoint(event)
      var delta = window.vertical ? point.y - appSlot.pressPoint.y : point.x - appSlot.pressPoint.x
      // A press that wanders is a drag in the making, not a click.
      if (Math.hypot(point.x - appSlot.pressPoint.x, point.y - appSlot.pressPoint.y) > Style.space(4)) appSlot.dragged = true
      if (!window.dragging) {
        if (Math.abs(delta) < Style.space(6)) return
        window.closeMenu()
        // The landing slot first: with the dragged slot set and no landing
        // slot yet, every slot before it would count as in between and step
        // aside for a moment.
        window.dropIndex = appSlot.index
        window.dragIndex = appSlot.index
      }
      if (!appSlot.lifted) return
      window.dragOffset = delta
      window.dropIndex = DockModel.dropIndex(appSlot.index, delta, window.slotSize, appRepeater.count)
    }

    mouse.onReleased: function(event) {
      if (!appSlot.lifted) return
      window.dropPoint = appSlot.mapToItem(body, event.x, event.y)
      var from = window.dragIndex
      var to = window.dropIndex
      appSlot.dragged = true
      window.endDrag()
      window.dock.moveItem(from, to)
    }

    mouse.onCanceled: if (appSlot.lifted) window.endDrag()

    mouse.onClicked: function(event) {
      // A drag ends in a release over the app, which is not a click on it.
      if (appSlot.dragged) {
        appSlot.dragged = false
        return
      }
      if (event.button === Qt.RightButton) {
        window.openMenu(appSlot.modelData, appSlot)
        return
      }
      window.closeMenu()
      if (event.button === Qt.MiddleButton) window.dock.launch(appSlot.modelData)
      else window.dock.activate(appSlot.modelData)
    }

    // Apps are drawn in full, running or not, and one that is starting pulses.
    AppIcon {
      x: window.vertical ? window.leftInset + window.iconInset : Math.round((appSlot.width - width) / 2)
      y: window.vertical ? Math.round((appSlot.height - height) / 2) : window.topInset + window.iconInset
      width: window.iconSize
      height: window.iconSize
      source: window.dock && appSlot.modelData ? window.dock.iconFor(appSlot.modelData) : ""
      opacity: appSlot.launching ? appSlot.pulse : 1
      transform: Translate {
        x: window.vertical ? 0 : appSlot.displayedShift
        y: window.vertical ? appSlot.displayedShift : 0
      }
      property real pop: appSlot.lifted || (appSlot.hovered && !dockMagnifier.active) ? 1.15 : 1
      scale: pop * appSlot.magScale
      transformOrigin: window.popOrigin

      Behavior on pop { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

      DockBadge {
        count: window.dock ? window.dock.badgeCount(appSlot.key) : 0
        iconSize: window.iconSize
      }
    }

    // Under the icon on the screen side, inside the slot's square and not in
    // the gap it takes at the edge.
    Rectangle {
      visible: window.glass && appSlot.windowCount > 0
      width: Style.space(4)
      height: width
      radius: width / 2
      x: window.vertical
        ? (window.position === "left" ? window.leftInset + Style.space(3) : window.slotSize - width - Style.space(3))
        : (appSlot.width - width) / 2 + appSlot.displayedShift
      y: window.vertical
        ? (appSlot.height - height) / 2 + appSlot.displayedShift
        : (window.position === "top" ? window.topInset + Style.space(3) : window.slotSize - height - Style.space(3))
      color: appSlot.active ? Commons.Color.pick("glass.alpenglow", Commons.Color.accent) : Commons.Color.foreground
      opacity: appSlot.active ? 1 : 0.55
    }

    // With animations off it holds still rather than spinning through
    // zero-length steps.
    SequentialAnimation {
      running: appSlot.launching && !Style.reduceMotion
      loops: Animation.Infinite
      onRunningChanged: if (!running) appSlot.pulse = 1

      NumberAnimation { target: appSlot; property: "pulse"; from: 1; to: window.pulseOpacity; duration: Style.duration(500); easing.type: Easing.InOutSine }
      NumberAnimation { target: appSlot; property: "pulse"; to: 1; duration: Style.duration(500); easing.type: Easing.InOutSine }
    }
  }

  // A theme switch redraws Omarchy's app icons. The icon on screen stays until
  // its successor has loaded, rather than blanking while it loads, and the new
  // one fades in over it like the bar's palette.
  component AppIcon: Item {
    id: appIcon

    property url source

    function reveal() {
      if (current.status !== Image.Loading && previous.source.toString() !== "") fadeIn.restart()
    }

    onSourceChanged: {
      fadeIn.stop()
      // Set while the current image still holds it, so it comes from the
      // cache. One still loading leaves the icon on screen where it is.
      if (current.status === Image.Ready) previous.source = current.source
      current.opacity = previous.source.toString() !== "" ? 0 : 1
      current.source = appIcon.source
      appIcon.reveal()
    }
    Component.onCompleted: current.source = appIcon.source

    Image {
      id: previous
      anchors.fill: parent
      sourceSize: current.sourceSize
      fillMode: Image.PreserveAspectFit
      asynchronous: true
      smooth: true
      mipmap: true
    }

    Image {
      id: current
      anchors.fill: parent
      sourceSize: Qt.size(window.iconSize * 2, window.iconSize * 2)
      fillMode: Image.PreserveAspectFit
      asynchronous: true
      smooth: true
      mipmap: true
      onStatusChanged: appIcon.reveal()
    }

    NumberAnimation {
      id: fadeIn
      target: current
      property: "opacity"
      to: 1
      duration: Style.duration(250)
      easing.type: Easing.OutCubic
      onFinished: previous.source = ""
    }
  }

  BorderSurface {
    id: menu

    readonly property var item: window.menuItem
    readonly property bool hasEntry: !!item && !!window.dock && !!window.dock.entryFor(item)
    readonly property bool running: !!item && item.windows.length > 0

    visible: window.contentShown && (!!item || window.settingsMenu)
    width: Math.max(Style.space(140), menuColumn.implicitWidth) + padding * 2
    height: menuColumn.implicitHeight + padding * 2
    x: window.popupX(window.menuSlot, menu)
    y: window.popupY(window.menuSlot, menu)
    radius: Style.cornerRadius
    // In liquid glass the fill is the glass's own and grows with it.
    color: dockGlass.liquid ? "transparent" : window.menuFill
    borderSpec: window.opticalMaterial ? Border.none()
      : Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.normalBorderWidth)
    padding: Style.spacing.sm

    CardShadow { anchors.fill: parent; z: -1; visible: window.opticalMaterial && !dockGlass.liquid; radius: parent.radius; casts: false }
    GlassRim { anchors.fill: parent; visible: window.opticalMaterial && !dockGlass.liquid; radius: parent.radius }

    Column {
      id: menuColumn
      x: menu.contentLeftInset
      y: menu.contentTopInset
      width: menu.width - menu.contentLeftInset - menu.contentRightInset
      // The rows wait for the glass to be under them, then fade in where they
      // stand.
      opacity: window.menuPour ? window.menuPour.reveal : 1

      PopupMenuRow {
        id: positionRow
        visible: window.settingsMenu
        text: Commons.I18n.t("dock.position")
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "position"
        onHoveredChanged: if (hovered) window.openSubmenu = "position"
        onTriggered: window.openSubmenu = "position"
      }

      PopupMenuRow {
        id: layoutRow
        visible: window.settingsMenu
        text: Commons.I18n.t("dock.layout")
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "layout"
        onHoveredChanged: if (hovered) window.openSubmenu = "layout"
        onTriggered: window.openSubmenu = "layout"
      }

      PopupMenuRow {
        id: visibilityRow
        visible: window.settingsMenu
        text: Commons.I18n.t("dock.visibility")
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "visibility"
        onHoveredChanged: if (hovered) window.openSubmenu = "visibility"
        onTriggered: window.openSubmenu = "visibility"
      }

      PopupMenuRow {
        id: backgroundRow
        visible: window.settingsMenu
        text: Commons.I18n.t("dock.background")
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "background"
        onHoveredChanged: if (hovered) window.openSubmenu = "background"
        onTriggered: window.openSubmenu = "background"
      }

      // App Exposé for this app, where the macOS profile provides it.
      PopupMenuRow {
        visible: menu.running && !!window.dock && window.dock.windowManagement
        text: Commons.I18n.t("dock.showAllWindows")
        onTriggered: {
          window.dock.showAllWindows(menu.item)
          window.closeMenu()
        }
      }

      PopupMenuRow {
        visible: window.settingsMenu
        text: Commons.I18n.t("dock.magnification")
        checked: !!window.dock && window.dock.magnification
        onHoveredChanged: if (hovered) window.openSubmenu = ""
        onTriggered: {
          Util.execDetached("omarchy-dock magnification " + (window.dock.magnification ? "off" : "on"))
          window.closeMenu()
        }
      }

      PopupMenuRow {
        visible: menu.hasEntry && menu.running
        text: Commons.I18n.t("dock.newWindow")
        onTriggered: {
          window.dock.launch(menu.item)
          window.closeMenu()
        }
      }

      PopupMenuRow {
        visible: menu.hasEntry
        text: menu.item && menu.item.pinned ? Commons.I18n.t("dock.removeFromDock") : Commons.I18n.t("dock.keepInDock")
        onTriggered: {
          window.dock.setPinned(menu.item.key, !menu.item.pinned)
          window.closeMenu()
        }
      }

      PopupMenuRow {
        visible: menu.running
        text: Commons.I18n.t("dock.quit")
        onTriggered: {
          window.dock.quit(menu.item)
          window.closeMenu()
        }
      }
    }
  }

  BorderSurface {
    id: submenu

    // Wide enough for its longest choice with its tick, which a translation
    // can make longer than any in English: of the choices showing, or of every
    // submenu's.
    function widestOf(showing) {
      var width = 0
      for (var i = 0; i < submenuColumn.children.length; i++) {
        var choice = submenuColumn.children[i]
        if ((choice.visible || !showing) && choice.contentWidth > width) width = choice.contentWidth
      }
      return width
    }
    readonly property Item row: window.openSubmenu === "position" ? positionRow
      : window.openSubmenu === "layout" ? layoutRow
      : window.openSubmenu === "visibility" ? visibilityRow
      : window.openSubmenu === "background" ? backgroundRow
      : null

    visible: menu.visible && window.settingsMenu && !!row
    width: Math.max(Style.space(140), Math.ceil(widestOf(true))) + padding * 2
    height: submenuColumn.implicitHeight + padding * 2
    x: window.submenuX(submenu)
    y: window.submenuY(row, submenu)
    radius: Style.cornerRadius
    color: dockGlass.liquid ? "transparent" : window.menuFill
    borderSpec: window.opticalMaterial ? Border.none()
      : Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.normalBorderWidth)
    padding: Style.spacing.sm

    CardShadow { anchors.fill: parent; z: -1; visible: window.opticalMaterial && !dockGlass.liquid; radius: parent.radius; casts: false }
    GlassRim { anchors.fill: parent; visible: window.opticalMaterial && !dockGlass.liquid; radius: parent.radius }

    Column {
      id: submenuColumn
      x: submenu.contentLeftInset
      y: submenu.contentTopInset
      width: submenu.width - submenu.contentLeftInset - submenu.contentRightInset
      opacity: submenuPour.reveal

      Repeater {
        model: [["top", Commons.I18n.t("dock.positionTop")], ["bottom", Commons.I18n.t("dock.positionBottom")], ["left", Commons.I18n.t("dock.positionLeft")], ["right", Commons.I18n.t("dock.positionRight")]]

        // Each row acts, then closes the menu: the actions read its item.
        delegate: PopupMenuRow {
          required property var modelData

          // The bar's edge is no place for the dock, so it isn't offered.
          visible: window.openSubmenu === "position" && modelData[0] !== window.barEdge
          text: modelData[1]
          checked: window.position === modelData[0]
          onTriggered: {
            if (modelData[0] !== window.position) window.moveTo(modelData[0])
            window.closeMenu()
          }
        }
      }

      Repeater {
        model: [["dwindle", Commons.I18n.t("dock.layoutTiling")], ["floating", Commons.I18n.t("dock.layoutFloating")], ["scrolling", Commons.I18n.t("dock.layoutScrolling")]]

        delegate: PopupMenuRow {
          required property var modelData

          visible: window.openSubmenu === "layout"
          text: modelData[1]
          // The layout of the workspace being looked at, which picking one
          // switches along with the default.
          checked: !!window.dock && (window.dock.modes[window.workspaceId] || "dwindle") === modelData[0]
          onTriggered: {
            window.setLayout(modelData[0])
            window.closeMenu()
          }
        }
      }

      Repeater {
        model: [["always", Commons.I18n.t("dock.visibilityAlways")], ["first-app", Commons.I18n.t("dock.visibilityFirstApp")], ["hidden", Commons.I18n.t("dock.visibilityHidden")]]

        delegate: PopupMenuRow {
          required property var modelData

          visible: window.openSubmenu === "visibility"
          text: modelData[1]
          checked: !!window.dock && window.dock.visibility === modelData[0]
          onTriggered: {
            Util.execDetached("omarchy-dock visibility " + modelData[0])
            window.closeMenu()
          }
        }
      }

      Repeater {
        model: [["auto", Commons.I18n.t("dock.backgroundAuto")], ["glassy", Commons.I18n.t("dock.backgroundGlassy")], ["none", Commons.I18n.t("dock.backgroundClear")]]

        delegate: PopupMenuRow {
          required property var modelData

          visible: window.openSubmenu === "background"
          text: modelData[1]
          checked: !!window.dock && window.dock.background === modelData[0]
          onTriggered: {
            Util.execDetached("omarchy-dock background " + modelData[0])
            window.closeMenu()
          }
        }
      }
    }
  }
}
