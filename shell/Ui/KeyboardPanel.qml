import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// Layer-shell popup attached to a bar widget icon, designed for
// click-driven AND keyboard-driven panels (e.g. SUPER+CTRL+W summon).
//
// Built on PanelWindow with a brief WlrKeyboardFocus.Exclusive prime followed
// by OnDemand rather than PopupWindow (xdg-popup). The prime acquires focus
// both when the surface maps and when it reopens while still mapped for its
// fade-out. xdg-popups don't get that — they only receive keys after a
// click/hover routes focus through their parent surface — so keyboard-summoned
// popups fell flat without it.
//
// Exclusive would also grant map-time focus, but it makes Hyprland route
// *every* pointer event to the exclusive surface no matter which output
// the cursor is over, which leaves clicks on any other monitor unable to
// reach the dismissal surfaces below.
//
// API is a subset of Common.PopupCard: anchorItem, owner, bar, open,
// padding, margin, contentWidth/Height, centerOnBar, default contentItem.
// Missing on purpose (for now): triggerMode ("hover"), containsMouse.
//
// Positioning: full-screen layer-shell with the card placed inside at
// `cardOrigin`. We use the bar strip's thickness for the perpendicular
// axis (away-from-bar) because mapToItem on the anchor returns
// bar-content-relative coords with internal layout offsets baked in
// (e.g. ~13px from the bar's vertical centering of its widget row). The
// parallel axis (along-the-bar) uses the anchor's content x/y since the
// bar window spans the full screen on that axis.
//
// Outside-click dismissal: an overlay MouseArea catches clicks, with the
// QsWindow.mask subtracting the bar strip so clicks on the bar still
// reach the bar widgets (activePopout coordinator hands off to another
// popup if the user clicks a different bar icon).
PanelWindow {
  id: root

  required property Item anchorItem
  required property QtObject bar
  property var owner: null
  property int margin: Style.gapsOut
  property int padding: Style.spacing.popupPadding
  property int contentWidth: Style.space(280)
  property int contentHeight: Style.space(200)
  // A card the compositor draws glass under: it gets a light tint of its own,
  // light on its edge and its shadows, and no outline. Without glass (Liquid
  // Glass off, or blur off in Low Power Mode) the card keeps the theme's fill,
  // made nearly solid where that counts on glass behind it: plain blur keeps
  // a white page white under the text.
  readonly property bool glassCard: materialRequested && materialOwnerName !== "" && Style.glassDrawn
    && WlrLayershell.namespace !== "omarchy-keyboard-panel"
  property color cardBackground: glassCard
    ? Util.alpha(Commons.Color.pick("glass.tint", Commons.Color.background), Commons.Color.pickAlpha("glass.panel-alpha", Commons.Color.popups.background.a))
    : Style.surfaceFill(Commons.Color.popups.background, false)
  property real cardRadius: Style.cornerRadius
  property bool materialRim: false
  readonly property var materialShell: bar && bar.shell ? bar.shell : null
  readonly property bool materialRequested: !!materialShell && !!materialShell.shellConfig && !!materialShell.shellConfig.materials && materialShell.shellConfig.materials.layerGeometry === true
  readonly property string materialOwnerName: owner && owner.moduleName ? String(owner.moduleName).replace(/[^A-Za-z0-9_.-]/g, "-") : ""

  // Liquid glass can be drawn under this panel: the compositor then draws the
  // card's rim and shadow, so the card paints neither, and the glass pours out
  // of the bar instead of only fading (the liquid glass section below).
  readonly property bool liquid: cardMaterial.liquidAvailable && WlrLayershell.namespace !== "omarchy-keyboard-panel"
  // A panel whose content is the glass: it sets this and declares a
  // LayerMaterialGroup of its own (`layerWindow` this panel, `active` its
  // `liquid`) for the pieces of its content. While that is liquid the card
  // steps aside: no material, veil, rim, shadow or crop of its own. Below
  // liquid the card and its material are what they always were.
  property bool contentMaterial: false
  readonly property bool contentGlass: contentMaterial && liquid
  // The card's grow and fade, 0 to 1. It drives a Scale that a content
  // shape's TransformWatcher cannot see: pass it as `transformState`.
  readonly property real shownProgress: card.shown
  // How far the glass has materialized: the card's own fade, and on a switch
  // from another panel the content's. On liquid glass it follows the pour
  // instead: the bead comes up as it sets off and thins out as it drains back,
  // and a panel giving way to another fades where it stands.
  readonly property real materialProgress: !liquid ? card.shown * Math.min(1, morph * 1.6)
    : gaveWay ? card.shown
    : Math.max(beadShown, Math.min(1, (pour - 0.03) / 0.22)) * Math.min(1, morph * 1.6)

  // The card's height on screen. Content that arrives after the panel is up
  // (a Wi-Fi scan, Bluetooth devices turning up) grows the card toward it
  // rather than snapping it taller, cropping the new rows as it goes. Just
  // after opening it snaps, while freshly built content first measures itself.
  property real drawnHeight: liquid && !open && heldHeight > 0 ? heldHeight : contentHeight
  property bool heightLive: false
  Behavior on drawnHeight {
    enabled: root.heightLive && root.morph >= 1
    NumberAnimation {
      duration: Style.duration(200)
      easing.type: Easing.Bezier
      easing.bezierCurve: Style.easeOut
    }
  }

  Timer {
    id: heightSettle
    interval: 60
    onTriggered: root.heightLive = root.open
  }
  property var borderSpec: glassCard || contentGlass ? Border.none()
    : Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))
  property bool centerOnBar: false
  property bool open: false
  property int gap: Style.gapsOut  // distance between bar edge and panel
  property bool popoutSwitching: false
  property bool popoutSwitchClosing: false
  property bool focusPrimed: false

  // A panel waiting on something that may open a window of its own, such as
  // a password manager asking to approve a key: the panel stays on show but
  // steps aside, so that window can take the keyboard and the pointer. Only
  // the card takes clicks, a click elsewhere doesn't close the panel, and
  // the keyboard comes back to the panel when it stops waiting.
  property bool yielding: false
  onYieldingChanged: {
    if (yielding || !open) return
    focusPrimed = false
    beginFocusPrime()
    if (focusTarget) Qt.callLater(function() {
      if (root.open && !root.yielding && root.focusTarget) root.focusTarget.forceActiveFocus()
    })
  }

  // Item that should take keyboard focus once the panel maps. Typically a
  // PanelKeyCatcher inside the panel content. Layer-shell grants focus to the
  // surface during the Exclusive prime, but Qt still needs an active-focus
  // target inside the surface for Keys.onPressed handlers to fire. Schedule
  // the focus through Qt.callLater so it runs after the surface is fully
  // mapped and child items have completed layout.
  property Item focusTarget: null

  default property alias contentItem: contentHolder.children

  // Lazy content. A panel that sets `content` to a Component gets it built
  // the first time the panel opens instead of at shell startup, which is
  // where most of a bar's memory and load time went: every panel's tree was
  // built on every monitor whether or not it was ever opened. The content
  // stays loaded after that first open, so reopening is instant and any
  // state the content holds (scroll position, an edit in progress) survives
  // a close. Root-level panel code reaches into it through `loadedContent`,
  // which is null until then, so anything that must run while the panel is
  // closed (timers, data, IPC) belongs outside the content. Panels that
  // declare children directly keep the old eager behaviour.
  property Component content: null
  property bool contentRequested: false
  readonly property Item loadedContent: contentLoader.item
  readonly property real loadedContentHeight: contentLoader.item ? contentLoader.item.implicitHeight : 0

  // Build the content without opening the panel, for callers that need to
  // reach it first.
  function ensureContent() {
    if (content) contentRequested = true
    return contentLoader.item
  }

  readonly property var coordinatorKey: owner || root
  readonly property var anchorWindow: anchorItem ? anchorItem.QsWindow.window : null
  readonly property string barPos: bar ? bar.position : "top"

  function close() {
    if (owner && "close" in owner) owner.close()
    else root.open = false
  }

  function beginFocusPrime() {
    if (open && backingWindowVisible) focusPrimeTimer.restart()
  }

  // --- screen + lifetime ---------------------------------------------------

  screen: anchorWindow ? anchorWindow.screen : null
  visible: open || card.opacity > 0 || popoutSwitching || (liquid && materialProgress > 0)
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore

  WlrLayershell.namespace: materialRequested && materialOwnerName ? "omarchy-keyboard-card-" + materialOwnerName : "omarchy-keyboard-panel"
  WlrLayershell.layer: WlrLayer.Overlay
  // Keyboard focus follows `open` (NOT `visible`). The window remains
  // mapped during the fade-out so the opacity animation has something to
  // animate, but keyboard/click ownership must release the moment the
  // logical close fires — otherwise the user is locked out until it ends.
  //
  // Prime with Exclusive on every open, then settle on OnDemand. Hyprland
  // focuses OnDemand when a surface first maps, but not when an already-mapped
  // fade-out surface changes from None back to OnDemand. Exclusive also takes
  // focus when the previously focused application has constrained the pointer.
  // The brief prime covers both cases; OnDemand then releases compositor-wide
  // pointer hit-testing so clicks can reach the dismissal windows below.
  WlrLayershell.keyboardFocus: open && !yielding
    ? (focusPrimed ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive)
    : WlrKeyboardFocus.None

  onBackingWindowVisibleChanged: beginFocusPrime()

  // Full-screen layer-shell. The visible card is positioned inside via
  // `cardOrigin`. The `mask` below makes the bar area click-through (so
  // the user can click another bar icon while the panel is open and the
  // activePopout coordinator swaps to that popup); everywhere else, the
  // overlay catches the click and dismisses via the MouseArea below.
  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }

  // Clickable region is the whole screen. Clicks in the bar strip are
  // forwarded to registered bar buttons so switching between panel icons
  // works in one click even when the overlay surface is above the bar.
  // Yielding, only the card is: the rest reaches the windows beneath.
  readonly property real _barStripSize: bar ? barThickness + gap : 0
  mask: Region {
    item: root.yielding ? card : null
    width: root.screenW
    height: root.screenH
  }

  // Track every layout change between the bar's contentItem and the
  // anchor item. `transform` updates whenever any item in that chain
  // moves/resizes, which is what makes the position binding below
  // actually reactive — mapToItem on its own is a one-shot.
  TransformWatcher {
    id: anchorWatcher
    a: anchorWindow ? anchorWindow.contentItem : null
    b: anchorItem
  }

  // Anchor item's position within the bar's content surface. For a
  // full-width top bar, the content x maps directly to screen x; the y
  // returned here has the bar's internal padding baked in (e.g. ~13px
  // from vertical centering of the widget row), which is why `cardOrigin`
  // below uses `barThickness` for the perpendicular axis instead of this y.
  readonly property point anchorScreenPos: {
    const _ = anchorWatcher.transform  // reactive dependency
    if (!anchorItem || !anchorWindow) return Qt.point(0, 0)
    return anchorItem.mapToItem(anchorWindow.contentItem, 0, 0)
  }
  readonly property real anchorW: anchorItem ? anchorItem.width : 0
  readonly property real anchorH: anchorItem ? anchorItem.height : 0
  readonly property real screenW: screen ? screen.width : 0
  readonly property real screenH: screen ? screen.height : 0
  readonly property real availableCardWidth: screenW > 0
    ? Math.max(120, screenW - ((barPos === "left" || barPos === "right") ? barThickness + gap + margin : margin * 2))
    : 0
  readonly property real availableCardHeight: screenH > 0
    ? Math.max(120, screenH - ((barPos === "top" || barPos === "bottom") ? barThickness + gap + margin : margin * 2))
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

  // Desired top-left of the card in screen coordinates. For the
  // perpendicular axis (away-from-bar) we anchor to the bar strip's edge
  // directly — not the anchor item's y/x — because mapToItem(barContent)
  // returns coordinates in the bar's content space, which can be offset
  // from the strip's screen-anchored corner by internal layout (centering
  // wrappers, padding). The bar window's size trails the strip while it
  // settles into a new edge or thickness; the strip itself hugs the bar's
  // anchored screen edge at the bar's thickness for this screen
  // (notch floor included), so `barThickness` gives the strip's inner edge
  // regardless of how the bar's internal widgets are positioned. For the
  // parallel axis (along the bar) the anchor item's reported position is
  // still consistent with the bar content origin, so it's accurate for
  // centering the card under the icon.
  readonly property real barThickness: !bar ? 0
    : (typeof bar.barSizeFor === "function" && screen ? bar.barSizeFor(screen.name) : bar.barSize)
  // Bar window dimensions, only for mapping overlay coordinates into
  // bar-window content coordinates in barPoint() below.
  readonly property real barW: anchorWindow ? anchorWindow.width : screenW
  readonly property real barH: anchorWindow ? anchorWindow.height : 0
  readonly property string sectionAlign: {
    const _ = [open, bar ? bar.layoutConfig : null, anchorWatcher.transform]
    return bar && typeof bar.popoutAlignOf === "function" ? bar.popoutAlignOf(coordinatorKey) : ""
  }
  readonly property point cardOrigin: {
    if (!anchorItem || !bar) return Qt.point(margin, margin)
    var x = 0, y = 0
    if (centerOnBar && (barPos === "top" || barPos === "bottom")) {
      x = screenW / 2 - contentWidth / 2
      y = barPos === "bottom" ? screenH - barThickness - drawnHeight - gap : barThickness + gap
    } else if (centerOnBar) {
      x = barPos === "left" ? barThickness + gap : screenW - barThickness - contentWidth - gap
      y = screenH / 2 - drawnHeight / 2
    } else if (barPos === "left" || barPos === "right") {
      x = barPos === "left" ? barThickness + gap : screenW - barThickness - contentWidth - gap
      y = sectionAlign === "start" ? margin
        : (sectionAlign === "end" ? screenH - drawnHeight - margin
          : anchorScreenPos.y + anchorH / 2 - drawnHeight / 2)
    } else { // "top" (default) or "bottom"
      x = sectionAlign === "start" ? margin
        : (sectionAlign === "end" ? screenW - contentWidth - margin
          : anchorScreenPos.x + anchorW / 2 - contentWidth / 2)
      y = barPos === "bottom" ? screenH - barThickness - drawnHeight - gap : barThickness + gap
    }
    x = Math.max(margin, Math.min(x, screenW - contentWidth - margin))
    y = Math.max(margin, Math.min(y, screenH - drawnHeight - margin))
    return Qt.point(Math.round(x), Math.round(y))
  }

  // Where the card grows from, in its own coordinates: the point on its
  // bar-facing edge nearest the icon it hangs from.
  readonly property point growOrigin: {
    var x = Math.max(0, Math.min(anchorScreenPos.x + anchorW / 2 - cardOrigin.x, contentWidth))
    var y = Math.max(0, Math.min(anchorScreenPos.y + anchorH / 2 - cardOrigin.y, drawnHeight))
    if (barPos === "bottom") return Qt.point(x, drawnHeight)
    if (barPos === "left") return Qt.point(0, y)
    if (barPos === "right") return Qt.point(contentWidth, y)
    return Qt.point(x, 0)
  }


  // --- popout coordination (same-bar single-popout model) -----------------

  // Coordinate on `open`, not `visible`. `visible` lags into the fade-out
  // animation, which made ownership transfer to a sibling popup race.
  onOpenChanged: {
    heightLive = false
    if (open) {
      gaveWay = false
      contentCleared = false
      Qt.callLater(root.holdHeight)
      heightSettle.restart()
      if (content) contentRequested = true
      focusPrimed = false
      beginFocusPrime()
      if (focusTarget) Qt.callLater(function() {
        if (root.open && root.focusTarget) root.focusTarget.forceActiveFocus()
      })
    } else {
      focusPrimeTimer.stop()
      focusPrimed = false
    }
    if (!bar) return
    if (open) {
      popoutSwitchClosing = false
      popoutSwitching = bar.activePopout && bar.activePopout !== coordinatorKey
      if (popoutSwitching) morphFromLastCard()
      bar.requestPopout(coordinatorKey)
      publishCard()
      if (popoutSwitching) popoutSwitchTimer.restart()
    } else {
      popoutSwitchClosing = !!(owner && owner.popoutSwitchClosing)
      gaveWay = liquid && popoutSwitchClosing
      popoutSwitching = false
      if (bar.activePopout === coordinatorKey) bar.releasePopout(coordinatorKey)
      if (popoutSwitchClosing) closeSwitchTimer.restart()
    }
  }

  Timer {
    id: focusPrimeTimer
    // Leave enough time for multiple Qt/Wayland commit cycles after the
    // backing window becomes visible while keeping the compositor-wide
    // Exclusive phase imperceptibly short. This interval is covered by the
    // immediate hide/re-summon acceptance case.
    interval: 75
    onTriggered: if (root.open) root.focusPrimed = true
  }

  Timer {
    id: popoutSwitchTimer
    // Outlasts the morph, so the card stays shown until it has landed.
    interval: 250
    onTriggered: root.popoutSwitching = false
  }

  // --- switching between panels --------------------------------------------

  // One card, not two: a panel taking over from another in the same section of
  // the bar starts its card where the last one stood, at its size, and morphs
  // it into its own place while the new content fades in. Each panel tells the
  // bar where its card is, at the height it's drawn, so a switch while it's
  // still growing starts from what's on screen. Across sections the new panel
  // opens fresh.
  readonly property rect cardTarget: Qt.rect(cardOrigin.x, cardOrigin.y, contentWidth, drawnHeight)
  onCardTargetChanged: publishCard()

  function publishCard() {
    if (!open || !bar || !screen || typeof bar.notePopoutCard !== "function") return
    bar.notePopoutCard({ screen: screen.name, x: cardTarget.x, y: cardTarget.y,
                         width: cardTarget.width, height: cardTarget.height })
  }

  // Already true as `open` flips, before onOpenChanged marks the switch, so
  // the card never starts growing in on top of the morph. Only a takeover in
  // the same section morphs; across sections the card grows in as usual.
  readonly property bool takingOver: !!bar && !!bar.activePopout && bar.activePopout !== coordinatorKey
    && typeof bar.popoutCardFor === "function" && !!bar.popoutCardFor(coordinatorKey)

  property rect morphFrom: Qt.rect(0, 0, 0, 0)
  property real morph: 1

  function morphFromLastCard() {
    var last = bar && typeof bar.popoutCardFor === "function" ? bar.popoutCardFor(coordinatorKey) : null
    if (!last || !screen || last.screen !== screen.name) return
    morphFrom = Qt.rect(last.x, last.y, last.width, last.height)
    morphRun.restart()
  }

  NumberAnimation {
    id: morphRun
    target: root; property: "morph"; from: 0; to: 1
    duration: Style.duration(220)
    easing.type: Easing.Bezier
    easing.bezierCurve: Style.easeOut
  }

  function morphed(from, to) {
    return morph >= 1 ? to : from + (to - from) * morph
  }

  Timer {
    id: closeSwitchTimer
    interval: 1
    onTriggered: root.popoutSwitchClosing = false
  }

  // --- liquid glass ---------------------------------------------------------

  // On liquid glass the panel pours out of the bar. Its glass starts as a
  // bead, a drop the size of a bar button that hangs from the card's
  // bar-facing edge under the icon, and runs into the card on `pour`: a little
  // past it, the edges furthest from the bead most, and back in a wobble or
  // two. It spreads along the bar on a stiffer spring than it pours away from
  // it, so the two wobbles are out of step and the drop squashes and
  // stretches as it settles. The bar-facing edge never moves, so nothing pokes
  // into the bar. The way out is the same line without the wobble: the content
  // fades first, then the glass drains into the bead and thins out as it goes.
  //
  // Only the glass rides the spring. The content keeps its place and the
  // shell's own motion, and shows once the glass is under it. A panel taking
  // over from another in the same section still morphs its card and gets no
  // bead, and the panel giving way to it fades where it stands.
  //
  // The bead, in the layer's own logical pixels: the `originRect` and
  // `originRadius` of the card's glass, and of any shape the content publishes
  // itself.
  readonly property real beadSize: Style.space(24)
  readonly property rect beadRect: {
    var size = Math.min(beadSize, contentWidth, drawnHeight)
    return Qt.rect(cardOrigin.x + Math.max(0, Math.min(growOrigin.x - size / 2, contentWidth - size)),
                   cardOrigin.y + Math.max(0, Math.min(growOrigin.y - size / 2, drawnHeight - size)), size, size)
  }
  readonly property real beadRadius: Math.min(beadRect.width, beadRect.height) / 2
  // The morph clock: 0 on the bead, 1 at rest, past 1 while the glass runs
  // over. Content with glass of its own gives each shape a LiquidSpring that
  // heads for `pourTarget` and is `enabled` only while `pourLive`, so it sets
  // off, turns back and jumps exactly when the card's glass would.
  readonly property real pour: pourClock.value
  // The same for the edges that spread along the bar.
  readonly property real pourSpread: spreadClock.value
  readonly property real pourTarget: ((open || popoutSwitching) && backingWindowVisible) || gaveWay || contentHeld ? 1 : 0
  readonly property bool pourLive: liquid && !takingOver && morph >= 1 && !pourJump
  // The walls no glass runs through on its way past: the edges of the screen.
  readonly property rect glassBounds: Qt.rect(0, 0, screenW, screenH)
  // The way back into the bead: pulled far harder than the way out and damped
  // dead, so the glass is gone an eighth of a second after it lets go.
  readonly property real pourPullBack: 14
  readonly property real pourDampingBack: 0.7

  // Giving way to another panel: the glass stays on the card and fades with
  // it. Once the layer is off screen the clock jumps back to the bead, ready
  // for the next pour. A turn late, because `visible` hangs on the very
  // progress this changes.
  property bool gaveWay: false
  property bool pourJump: false
  onVisibleChanged: if (!visible && gaveWay) Qt.callLater(root.dropGlass)
  function dropGlass() {
    if (visible || !gaveWay) return
    pourJump = true
    gaveWay = false
    pourJump = false
  }

  // The bead is there before it moves: it comes up at once as the panel
  // opens, and the pour sets off when the layer is on screen to show it.
  property real beadShown: open || popoutSwitching ? 1 : 0
  Behavior on beadShown {
    enabled: root.liquid
    NumberAnimation { duration: Style.duration(60); easing.type: Easing.OutCubic }
  }

  // A panel whose content shrinks as it closes (a list that empties, say)
  // keeps the height it had while open until it is gone, so the glass drains
  // from where it stood. Taken a turn late: content that shrinks because the
  // panel closes finds it closed by then, and the height stays. Taken below
  // liquid glass too, where `drawnHeight` does not read it, so glass that
  // turns liquid while the panel is open or closing drains from its height now.
  property real heldHeight: 0
  function holdHeight() {
    if (open) heldHeight = contentHeight
  }
  onContentHeightChanged: Qt.callLater(root.holdHeight)

  // The glass is far enough for the content to show. Content that is the
  // glass decides that piece by piece.
  readonly property bool glassCovers: contentGlass || Math.min(pour, pourSpread) >= 0.92
  // On the way out the glass waits for the content to fade, and then for the
  // frame that shows it gone. A shape reaches the compositor at once and the
  // content only with the surface's next frame, so glass that left sooner
  // would leave the last of the content standing outside it. A surface that
  // is not on screen has no frame to wait for.
  readonly property bool contentHeld: liquid && !open && backingWindowVisible && (card.opacity > 0 || !contentCleared)
  property bool contentCleared: true
  readonly property var cardWindow: card.Window.window
  readonly property bool contentClearing: liquid && !open && !contentCleared && card.opacity === 0
  // Nothing else may be changing in the surface, so the frame is asked for.
  // It is not waited on for long: now and then one takes its time, and glass
  // standing empty is worse than a faint last frame outside it.
  onContentClearingChanged: if (contentClearing && cardWindow) cardWindow.update()
  Connections {
    target: root.cardWindow
    enabled: root.contentClearing
    function onFrameSwapped() { root.contentCleared = true }
  }
  Timer {
    interval: 48
    running: root.contentClearing
    onTriggered: root.contentCleared = true
  }
  // The content's fade on liquid glass: later than the card's own and
  // quicker, in once the glass is under it and out ahead of it.
  property real contentFade: (open || popoutSwitching) && glassCovers ? 1 : 0
  Behavior on contentFade {
    id: contentFading
    enabled: root.liquid && !root.takingOver && !(root.popoutSwitching && root.morph < 1)
    NumberAnimation {
      duration: Style.duration(contentFading.targetValue > 0 ? 110 : 60)
      easing.type: Easing.OutCubic
    }
  }

  LiquidSpring {
    id: pourClock
    target: root.pourTarget
    enabled: root.pourLive
    pullBack: root.pourPullBack
    dampingBack: root.pourDampingBack
  }

  // Stiffer by half, with the damping that keeps the same share of overshoot.
  LiquidSpring {
    id: spreadClock
    target: root.pourTarget
    enabled: root.pourLive
    pull: pourClock.pull * 1.5
    damping: pourClock.damping * Math.sqrt(1.5)
    pullBack: root.pourPullBack
    dampingBack: root.pourDampingBack
  }

  // --- outside-click dismissal --------------------------------------------

  // Catches clicks anywhere in the clickable region (i.e. everywhere on
  // screen except the bar strip, which is masked out). The card has its
  // own MouseArea below so clicks on it don't bubble up here. Disabled
  // during the fade-out so the dying overlay doesn't swallow clicks that
  // were meant for the apps behind it.
  MouseArea {
    id: dismissArea
    anchors.fill: parent
    enabled: root.open
    acceptedButtons: Qt.AllButtons
    hoverEnabled: true
    property bool hoveringBar: false
    cursorShape: hoveringBar ? Qt.PointingHandCursor : Qt.ArrowCursor

    function inBarRegion(px, py) {
      if (root.barPos === "bottom") return py >= root.screenH - root._barStripSize
      if (root.barPos === "left") return px <= root._barStripSize
      if (root.barPos === "right") return px >= root.screenW - root._barStripSize
      return py <= root._barStripSize
    }

    function barPoint(px, py) {
      if (root.barPos === "bottom") return Qt.point(px, py - (root.screenH - root.barH))
      if (root.barPos === "right") return Qt.point(px - (root.screenW - root.barW), py)
      return Qt.point(px, py)
    }

    function pressTargetAt(px, py) {
      if (!root.anchorWindow || !root.anchorWindow.contentItem || !root.bar || !root.bar.clickTargets) return null
      var p = barPoint(px, py)
      var targets = root.bar.clickTargets
      for (var i = targets.length - 1; i >= 0; i--) {
        var target = targets[i]
        if (!target || !target.triggerPress || target.visible === false || target.opacity === 0 || !target.mapToItem) continue
        if (root.bar.targetBelongsToWindow && !root.bar.targetBelongsToWindow(target, root.anchorWindow)) continue
        if (Util.itemContainsPoint(target, root.anchorWindow.contentItem, p.x, p.y)) return target
      }
      return null
    }

    function forwardBarClick(px, py, button) {
      if (button !== Qt.LeftButton && button !== Qt.RightButton && button !== Qt.MiddleButton) return false
      var target = pressTargetAt(px, py)
      if (!target) return false
      target.triggerPress(button)
      return true
    }

    // This overlay takes presses on the bar strip too, so the bar button under
    // the pointer never sees itself held; it's told, for its press feedback,
    // the way the bar's own press handler tells it.
    property var heldTarget: null
    function hold(target, button) {
      if (heldTarget && heldTarget !== target && "heldButtons" in heldTarget) heldTarget.heldButtons = Qt.NoButton
      heldTarget = target && "heldButtons" in target ? target : null
      if (heldTarget) heldTarget.heldButtons = button
    }

    // Every button still down, so a second button pressed or let go mid-hold
    // leaves the first one's feedback alone.
    onPressed: function(mouse) {
      hold(root.focusPrimed && inBarRegion(mouse.x, mouse.y) ? pressTargetAt(mouse.x, mouse.y) : null, mouse.buttons)
    }
    onReleased: function(mouse) { hold(mouse.buttons ? heldTarget : null, mouse.buttons) }
    onCanceled: hold(null)
    onEnabledChanged: if (!enabled) hold(null)

    onPositionChanged: function(mouse) { hoveringBar = inBarRegion(mouse.x, mouse.y) }
    onExited: hoveringBar = false
    onClicked: function(mouse) {
      // While Exclusive is priming, Hyprland may route a click from another
      // output here with translated coordinates. Never interpret that as a
      // click on this output's bar.
      if (root.focusPrimed && inBarRegion(mouse.x, mouse.y) && forwardBarClick(mouse.x, mouse.y, mouse.button)) return
      root.close()
    }
  }

  // The panel surface only spans the anchor's screen, and the compositor
  // hit-tests pointer input per output, so `dismissArea` above can never see
  // a click on another monitor. Give every other output a transparent twin
  // whose only job is to catch that click. They exist only while the panel is
  // logically open (not during the fade-out, matching `dismissArea.enabled`).
  //
  // Keyboard focus is None: these must catch the pointer without taking focus
  // from the panel when the cursor merely crosses onto their output.
  Variants {
    model: root.open && !root.yielding ? Quickshell.screens : []

    delegate: Component {
      PanelWindow {
        required property var modelData

        screen: modelData
        // Compare by output name: the anchor screen must be known before any
        // twin maps, or a twin would cover the panel's own output.
        visible: root.open && !!root.screen && modelData.name !== root.screen.name
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore

        WlrLayershell.namespace: "omarchy-keyboard-panel-dismiss"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        anchors {
          top: true
          bottom: true
          left: true
          right: true
        }

        MouseArea {
          anchors.fill: parent
          acceptedButtons: Qt.AllButtons
          onPressed: root.close()
        }
      }
    }
  }

  // The optional native material uses the drawn card, including its scale
  // transform during open/close, rather than this full-screen input surface.
  // It stands down while the content publishes the layer's glass itself: two
  // materials never write one layer.
  LayerMaterial {
    id: cardMaterial
    layerWindow: root
    regionItem: card
    shell: root.bar && root.bar.shell ? root.bar.shell : null
    radius: root.cardRadius
    active: root.WlrLayershell.namespace !== "omarchy-keyboard-panel" && !root.contentGlass
    strength: root.materialProgress
    originRect: root.beadRect
    originRadius: root.beadRadius
    grow: root.liquid ? root.pour : 1
    growX: !root.liquid ? 1 : root.barPos === "left" || root.barPos === "right" ? root.pour : root.pourSpread
    growY: !root.liquid ? 1 : root.barPos === "left" || root.barPos === "right" ? root.pourSpread : root.pour
    growBounds: root.glassBounds
    roundness: 1

    transformState: card.shown
  }

  // The card's tint, laid over its glass. On liquid glass it has the glass's
  // shape, the run past the card included, so the card itself paints none. It
  // comes and goes with the content: this surface's frame reaches the screen
  // one behind the shape, which would show as a second outline on glass that
  // is still moving fast.
  Rectangle {
    visible: root.liquid && !root.contentGlass
    x: cardMaterial.shapeRect.x
    y: cardMaterial.shapeRect.y
    width: cardMaterial.shapeRect.width
    height: cardMaterial.shapeRect.height
    radius: cardMaterial.shapeRadius
    color: root.cardBackground
    opacity: root.gaveWay ? root.materialProgress : Math.min(root.contentFade, root.materialProgress)
  }

  // --- card ----------------------------------------------------------------

  // Beside the card rather than in it, so a card cropping its content as it
  // grows does not crop its shadow too.
  CardShadow {
    visible: root.glassCard && !root.liquid
    casts: false
    x: card.x
    y: card.y
    width: card.width
    height: card.height
    radius: root.cardRadius
    opacity: card.opacity
    transform: Scale {
      origin.x: root.growOrigin.x
      origin.y: root.growOrigin.y
      xScale: 0.97 + 0.03 * card.shown
      yScale: 0.97 + 0.03 * card.shown
    }
  }

  BorderSurface {
    id: card
    // On whole physical pixels, so the card's edges and hairline stay sharp.
    x: Style.snap(root.morphed(root.morphFrom.x, root.cardOrigin.x), root.devicePixelRatio)
    y: Style.snap(root.morphed(root.morphFrom.y, root.cardOrigin.y), root.devicePixelRatio)
    width: root.morphed(root.morphFrom.width, root.contentWidth)
    height: root.morphed(root.morphFrom.height, root.drawnHeight)
    // While it morphs or grows, the content keeps its own size and the card
    // crops it. Glass the content publishes is not cropped, so neither is the
    // content on it.
    clip: !root.contentGlass && (root.morph < 1 || root.drawnHeight < root.contentHeight - 0.5)
    color: root.liquid ? "transparent" : root.cardBackground
    borderSpec: root.borderSpec
    padding: root.padding
    radius: root.cardRadius

    Loader {
      anchors.fill: parent
      active: (root.materialRim || root.glassCard) && Style.glassDrawn && !root.liquid
      sourceComponent: GlassRim { radius: root.cardRadius }
    }

    // The card fades in as it grows out of the bar from just under full size,
    // toward the icon it hangs from, and goes in two thirds of the time. On a
    // switch within a section of the bar it doesn't: the card morphs over from
    // the last one.
    property real shown: root.open || root.popoutSwitching ? 1 : 0
    Behavior on shown {
      id: showing
      // The card giving way on a switch still fades out, briefly over the one
      // taking its place, so there's no empty frame while that one maps.
      enabled: !root.takingOver && !(root.popoutSwitching && root.morph < 1)
      NumberAnimation {
        duration: Style.duration(showing.targetValue > 0 ? 180 : 120)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }
    opacity: root.liquid ? root.contentFade : shown
    transform: Scale {
      origin.x: root.growOrigin.x
      origin.y: root.growOrigin.y
      xScale: 0.97 + 0.03 * card.shown
      yScale: 0.97 + 0.03 * card.shown
    }

    // Swallow clicks on the card so they don't bubble to the dismissal
    // MouseArea behind us.
    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.AllButtons
    }

    Item {
      id: contentHolder
      anchors.top: parent.top
      anchors.left: parent.left
      width: root.contentWidth - card.contentLeftInset - card.contentRightInset
      height: root.contentHeight - card.contentTopInset - card.contentBottomInset
      // Right-to-left languages read the card mirrored; the card itself
      // stays where the bar puts it.
      LayoutMirroring.enabled: Commons.I18n.rightToLeft
      LayoutMirroring.childrenInherit: true
      anchors.topMargin: card.contentTopInset
      anchors.leftMargin: card.contentLeftInset
      // Fades in with the morph, done by the time the card has mostly landed.
      opacity: Math.min(1, root.morph * 1.6)

      Loader {
        id: contentLoader
        anchors.fill: parent
        focus: true
        active: !!root.content && (root.open || root.contentRequested)
        sourceComponent: root.content
      }

    }
  }
}
