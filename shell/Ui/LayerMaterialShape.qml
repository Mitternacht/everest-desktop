import QtQuick
import Quickshell
import "LayerMaterialWire.js" as Wire

// One shape of a LayerMaterialGroup: the glass under `item`. Declared inside
// the group, or anywhere else (a Repeater delegate, say) with `group` set. It
// follows its item the way LayerMaterial follows a card, in layer-local
// logical pixels, and the group sends every shape together.
Item {
  id: root

  // The group this shape belongs to; unset, the group it is declared in.
  property LayerMaterialGroup group: null
  property Item item: null
  property real radius: 0
  property real roundingPower: 2
  // Materializes this shape alone, on top of the group's strength.
  property real strength: 1.0
  property bool active: true
  // TransformWatcher tracks item geometry, but not properties on custom
  // Scale/Rotation objects, on the item or above it. Callers with those
  // transforms supply their state.
  property var transformState: null
  // Where the shape comes in the group: lower first, then the order shapes
  // attached in. Past the sixteenth the compositor draws none.
  property int order: 0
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
  // How far the glass stands out past its item on every side, in logical
  // pixels: a module that swells under the pointer. The item itself stays.
  property real swellX: 0
  property real swellY: 0
  // What crops the item, a parent with `clip` say. The glass is cut to its
  // rect, after any grow, so none stands where the item is cropped away, and
  // a shape with nothing left inside is not sent. The cut keeps the shape's
  // corners; only a sliver too thin for them rounds off.
  property Item clipItem: null
  // Set, the shape stays here, whatever becomes of its item: a card on its way
  // out whose content is already gone.
  property rect heldRect: Qt.rect(0, 0, 0, 0)
  property real heldRadius: 0
  readonly property bool held: heldRect.width > 0 && heldRect.height > 0

  readonly property LayerMaterialGroup resolvedGroup: group ? group : (parent as LayerMaterialGroup)
  // The group it is attached to. A group that is destroyed first clears this
  // itself, so a shape never calls into one that is already going.
  property LayerMaterialGroup registeredGroup: null
  property bool destroying: false
  // Nothing is measured while the group has no liquid glass to draw.
  readonly property bool tracking: !!registeredGroup && registeredGroup.liquidAvailable

  visible: false

  // KeyboardPanel intentionally aliases contentItem to its lazy children.
  // Use the real Qt window root so that alias never enters the coordinate API.
  readonly property Item surfaceItem: tracking && item && item.Window.window ? item.Window.window.contentItem : null

  TransformWatcher {
    id: geometryWatcher
    a: root.surfaceItem
    b: root.item
  }

  readonly property rect localRect: {
    // Read only to re-run when the item moves or the layer reshapes.
    // qmllint disable confusing-expression-statement
    geometryWatcher.transform
    root.transformState
    // qmllint enable confusing-expression-statement
    if (held) return heldRect
    if (!item || !surfaceItem) return Qt.rect(0, 0, 0, 0)
    return item.mapToItem(surfaceItem, Qt.rect(0, 0, item.width, item.height))
  }
  readonly property real localRadius: held ? heldRadius : item && item.width > 0 && item.height > 0
    ? Math.max(0, radius) * Math.min(localRect.width / item.width, localRect.height / item.height) : 0
  readonly property bool growing: (growX !== 1 || growY !== 1) && originRect.width > 0 && originRect.height > 0
  // The glass before any cut: the item's place, or the way there from the
  // origin.
  readonly property rect fullRect: {
    var at = growing ? Wire.grownRect(originRect, localRect, growX, growY, { bounds: growBounds, cover: keepCover }) : localRect
    return Qt.rect(at.x - swellX, at.y - swellY, at.width + 2 * swellX, at.height + 2 * swellY)
  }
  readonly property real fullRadius: growing ? Wire.grownRadius(originRadius, localRadius, Math.min(growX, growY), fullRect, roundness)
    : localRadius > 0 ? localRadius + Math.min(swellX, swellY) : 0

  TransformWatcher {
    id: clipWatcher
    a: root.clipItem ? root.surfaceItem : null
    b: root.clipItem
  }

  readonly property rect clipRect: {
    // Read only to re-run when the clip item moves.
    // qmllint disable confusing-expression-statement
    clipWatcher.transform
    // qmllint enable confusing-expression-statement
    if (!clipItem || !surfaceItem) return Qt.rect(0, 0, 0, 0)
    return clipItem.mapToItem(surfaceItem, Qt.rect(0, 0, clipItem.width, clipItem.height))
  }
  // What is published: the glass, less what `clipItem` crops away.
  readonly property rect shapeRect: {
    if (!clipItem) return fullRect
    var at = Wire.cutRect(fullRect, clipRect)
    return Qt.rect(at.x, at.y, at.width, at.height)
  }
  readonly property real shapeRadius: clipItem ? Math.min(fullRadius, shapeRect.width / 2, shapeRect.height / 2) : fullRadius
  // What the group sends: a shape that is on show and has somewhere to be.
  readonly property bool publishable: active && !!item && (item.visible || held) && strength > 0
    && localRect.width > 0 && localRect.height > 0
    && (!clipItem || (shapeRect.width > 0 && shapeRect.height > 0))

  function attach() {
    var next = destroying ? null : resolvedGroup
    if (registeredGroup === next) return
    if (registeredGroup) registeredGroup.unregister(root)
    registeredGroup = next
    if (next) next.register(root)
  }

  function touch() {
    if (registeredGroup) registeredGroup.queueUpdate()
  }

  onResolvedGroupChanged: attach()
  onPublishableChanged: touch()
  onShapeRectChanged: touch()
  onShapeRadiusChanged: touch()
  onRoundingPowerChanged: touch()
  onStrengthChanged: touch()
  onOrderChanged: touch()
  Component.onCompleted: attach()
  Component.onDestruction: {
    destroying = true
    attach()
  }
}
