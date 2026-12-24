import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import "LayerMaterialWire.js" as Wire

// Private geometry channel for the matching opt-in native material package.
// Geometry is layer-local logical pixels; the compositor applies output scale.
// One shape for one card; several shapes that merge are a LayerMaterialGroup.
Item {
  id: root

  required property var layerWindow
  required property Item regionItem
  property var shell: null
  property real radius: 0
  property real roundingPower: 2
  // Only opt in when every material pixel in this layer belongs to the card.
  // Shared-surface menus/tooltips temporarily need the unrestricted fallback.
  property bool clipToRegion: true
  // "regular" frosted glass, or "clear" glass that shows the sharp backdrop
  // and dims it over bright content. Sent only to compositors that know it.
  property string glass: "regular"
  // Liquid glass only, ignored below it. `strength` materializes the glass:
  // 0 is the untouched backdrop, 1 the full lens, rim and shadow. `thickness`
  // scales the bezel and how far it bends. The compositor follows the cursor
  // for the pointer light itself; this is only how bright it is, 0 to 1.
  property real strength: 1.0
  property real thickness: 1.0
  property bool shadow: true
  property real pointerIntensity: 0
  // Liquid glass only. The shape grows out of `originRect`, given in the
  // layer's own logical pixels like everything published: at `grow` 0 the
  // glass sits on `originRect` with `originRadius`, at 1 on its item, and
  // between the two each edge and the radius travel in a straight line. Past
  // 1 the same line carries on, so a LiquidSpring's overshoot swells the glass
  // beyond its item, the far edges most; below 0 it stays on the origin. With
  // no origin (an empty rect) the item's own geometry is all there is.
  property rect originRect: Qt.rect(0, 0, 0, 0)
  property real originRadius: 0
  property real grow: 1
  // The two axes may run out of step, each on a clock of its own: the left
  // and right edges are at `growX` of their way, the top and bottom at
  // `growY`. Both follow `grow` unless set.
  property real growX: grow
  property real growY: grow
  // What the way past 1 respects. No edge leaves `growBounds`, a rect in the
  // layer's own logical pixels (the screen, say): one with that wall close by
  // slows into it. Empty, there is no wall. With `keepCover` an edge that
  // came from outside the item stops on it instead of cutting into it, so
  // what stands on the item is never left bare.
  property rect growBounds: Qt.rect(0, 0, 0, 0)
  property bool keepCover: false
  // How round the glass stays on its way, 0 to 1: at 0 the radius is on its
  // straight line, at 1 the shape is the pill its rect allows until it is most
  // of the way, a drop that squares off as it lands.
  property real roundness: 0
  readonly property int geometryApi: Number(Quickshell.env("OMARCHY_MATERIAL_GEOMETRY_API") || 0)
  readonly property bool boundedApi: geometryApi >= 2
  readonly property bool glassApi: geometryApi >= 3
  readonly property bool groupApi: geometryApi >= 4
  // TransformWatcher tracks item geometry, but not properties on custom
  // Scale/Rotation objects. Callers with those transforms supply their state.
  property var transformState: null
  property bool active: true
  // For a layer that dims the whole screen behind its card. With layer geometry
  // switched off in Settings it has no blur at all, instead of one over
  // everything it dims (LayerMaterialGroup has the same).
  property bool onlyShapes: false
  readonly property bool holding: onlyShapes && !geometryEnabled && !Style.reduceMotion && mapped && groupApi && Style.liquidGlass
  readonly property bool geometryEnabled: !Style.reduceMotion && Util.layerGeometry(shell)
  // Liquid glass can be drawn here at all, and is being drawn for this card:
  // the compositor then draws its rim, its shadow and its lens, so whoever
  // owns the card hides the rim and shadow the shell paints. Below `liquid`
  // nothing changes.
  readonly property bool liquidAvailable: groupApi && geometryEnabled && Style.liquidGlass
  readonly property bool liquid: liquidAvailable && active
  // How far past the shape the compositor's shadow falls, in logical pixels.
  // The layer surface has to reach at least that far beyond the card, or the
  // material sets `shadow` to false.
  readonly property int shadowReach: 40
  readonly property string layerNamespace: layerWindow ? layerWindow.WlrLayershell.namespace : ""
  readonly property string monitorName: layerWindow && layerWindow.screen ? layerWindow.screen.name : ""
  readonly property bool mapped: !!layerWindow && layerWindow.visible && root.active
  // An OverlayWindow keeps its content transparent for its first frames, until
  // it has its output's size and scale (`contentRevealed`). Liquid glass holds
  // back with it at strength 0, and then for the frame that shows the content:
  // a shape reaches the compositor at once and the content only with the
  // surface's next frame, so glass sent with the reveal stands there empty for
  // a frame. A window without that property shows its content at once, and
  // nothing waits. Below liquid glass the layer rules blur only the layer's own
  // pixels, so nothing shows meanwhile either.
  readonly property bool revealGated: !!layerWindow && layerWindow.contentRevealed !== undefined
  readonly property bool layerRevealed: !revealGated || layerWindow.contentRevealed === true
  property bool revealArmed: false
  property bool revealSynced: false
  property bool revealDrawn: false
  readonly property bool revealWaiting: revealGated && layerRevealed && !revealDrawn
  readonly property bool contentDrawn: !revealGated || (layerRevealed && revealDrawn)
  property string publishedKey: ""
  property string publishedCommand: ""
  property bool updateQueued: false
  property bool destroying: false

  visible: false

  // KeyboardPanel intentionally aliases contentItem to its lazy children.
  // Use the real Qt window root so that alias never enters the coordinate API.
  readonly property Item surfaceItem: regionItem && regionItem.Window.window ? regionItem.Window.window.contentItem : null
  readonly property var surfaceWindow: regionItem ? regionItem.Window.window : null

  // The frame that shows the content is the first one synchronized after the
  // reveal; one swapped before it, such as the surface's very first, is still
  // empty. It is watched for at every reveal, liquid glass or not, so glass
  // that turns liquid later finds the content already there. The frame is
  // asked for, and not waited on for long.
  // afterAnimating runs on this thread as the frame after the reveal is
  // polished; afterSynchronizing and frameSwapped come from the render thread
  // in the order it emits them. A transparent frame still being drawn at the
  // reveal reports its swap before the next frame is synchronized, so it is
  // not taken for the content's frame.
  onRevealWaitingChanged: {
    revealArmed = false
    revealSynced = false
    if (revealWaiting && surfaceWindow) surfaceWindow.update()
  }
  onLayerRevealedChanged: revealDrawn = false
  Connections {
    target: root.surfaceWindow
    enabled: root.revealWaiting
    function onAfterAnimating() { root.revealArmed = true }
    function onAfterSynchronizing() { if (root.revealArmed) root.revealSynced = true }
    function onFrameSwapped() { if (root.revealSynced) root.revealDrawn = true }
  }
  Timer {
    interval: 100
    running: root.revealWaiting
    onTriggered: root.revealDrawn = true
  }

  TransformWatcher {
    id: geometryWatcher
    a: root.surfaceItem
    b: root.regionItem
  }

  readonly property rect localRect: {
    // Read only to re-run when the item moves or the layer reshapes.
    // qmllint disable confusing-expression-statement
    geometryWatcher.transform
    root.transformState
    // qmllint enable confusing-expression-statement
    if (!regionItem || !surfaceItem) return Qt.rect(0, 0, 0, 0)
    return regionItem.mapToItem(surfaceItem, Qt.rect(0, 0, regionItem.width, regionItem.height))
  }
  readonly property real localRadius: regionItem && regionItem.width > 0 && regionItem.height > 0
    ? Math.max(0, radius) * Math.min(localRect.width / regionItem.width, localRect.height / regionItem.height) : 0

  readonly property bool growing: liquidAvailable && (growX !== 1 || growY !== 1) && originRect.width > 0 && originRect.height > 0
  // What is published: the item's place, or the way there from the origin.
  readonly property rect shapeRect: {
    if (!growing) return localRect
    var at = Wire.grownRect(originRect, localRect, growX, growY, { bounds: growBounds, cover: keepCover })
    return Qt.rect(at.x, at.y, at.width, at.height)
  }
  readonly property real shapeRadius: growing ? Wire.grownRadius(originRadius, localRadius, Math.min(growX, growY), shapeRect, roundness) : localRadius

  function clear() {
    if (!publishedKey) return
    Hyprland.dispatch(Wire.clearCommand(publishedKey))
    publishedKey = ""
    publishedCommand = ""
  }

  function publish() {
    updateQueued = false
    if (destroying) return
    var key = Wire.key(layerNamespace, monitorName)
    var shape = { x: shapeRect.x, y: shapeRect.y, width: shapeRect.width, height: shapeRect.height,
                  radius: shapeRadius, power: roundingPower }
    if ((!geometryEnabled && !holding) || !mapped || !layerNamespace || !monitorName || !Wire.validShape(shape)) {
      clear()
      return
    }
    if (publishedKey && publishedKey !== key) clear()
    // Both verbs write the same entry, so going liquid or back needs no clear.
    var command = holding ? Wire.groupCommand(key, {}, [])
      : liquidAvailable
      ? Wire.groupCommand(key, { clip: clipToRegion, glass: glass, strength: contentDrawn ? strength : 0,
                                 thickness: thickness, shadow: shadow, pointer: pointerIntensity }, [shape])
      : Wire.shapeCommand(key, shape, { api: geometryApi, clip: clipToRegion, glass: glass })
    if (command === publishedCommand) return
    Hyprland.dispatch(command)
    publishedKey = key
    publishedCommand = command
  }

  function queueUpdate() {
    if (updateQueued || destroying) return
    updateQueued = true
    Qt.callLater(root.publish)
  }

  onGeometryEnabledChanged: queueUpdate()
  onHoldingChanged: queueUpdate()
  // Going away clears at once and publishing waits a turn, so a material that
  // hands its layer to another in the same turn never erases what that one
  // publishes.
  onMappedChanged: {
    if (!mapped) clear()
    queueUpdate()
  }
  onLayerNamespaceChanged: queueUpdate()
  onMonitorNameChanged: queueUpdate()
  onShapeRectChanged: queueUpdate()
  onShapeRadiusChanged: queueUpdate()
  onRoundingPowerChanged: queueUpdate()
  onClipToRegionChanged: queueUpdate()
  onBoundedApiChanged: queueUpdate()
  onGlassChanged: queueUpdate()
  onGlassApiChanged: queueUpdate()
  onLiquidAvailableChanged: queueUpdate()
  // Only the liquid form carries these; an animated strength costs nothing below it.
  onStrengthChanged: if (liquidAvailable) queueUpdate()
  onContentDrawnChanged: if (liquidAvailable) queueUpdate()
  onThicknessChanged: if (liquidAvailable) queueUpdate()
  onShadowChanged: if (liquidAvailable) queueUpdate()
  onPointerIntensityChanged: if (liquidAvailable) queueUpdate()
  Component.onCompleted: queueUpdate()
  Component.onDestruction: {
    destroying = true
    clear()
  }
}
