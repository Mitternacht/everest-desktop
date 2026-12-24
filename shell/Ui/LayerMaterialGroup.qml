import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import "LayerMaterialWire.js" as Wire

// Several glass shapes in one layer, drawn by the native material package as
// one piece of liquid glass: where two of them come within reach of `merge`
// they flow into each other. Each shape is a LayerMaterialShape, declared in
// here or anywhere else with `group` set. Liquid glass only: below
// `liquidAvailable` a group publishes nothing, and a card that should keep
// today's glass there keeps a LayerMaterial of its own, active only then. Two
// materials never write the same layer on the same output at once.
Item {
  id: root

  required property var layerWindow
  property var shell: null
  // "regular" or "clear", for every shape in the group.
  property string glass: "regular"
  // At liquid nothing outside the shapes is blurred, so every glass plate the
  // layer paints is a shape of its own, or keeps its own fill and edge.
  property bool clipToRegion: true
  property bool active: true
  // How far the shapes reach for each other, in logical pixels. Two facing
  // edges a gap apart join only while merge is more than twice that gap.
  property real merge: 0
  // Materializes the whole group: 0 is the untouched backdrop, 1 the full
  // lens, rim and shadow. Each shape has a strength of its own on top.
  property real strength: 1.0
  property real thickness: 1.0
  property bool shadow: true
  // The compositor follows the cursor itself; this is only how bright, 0 to 1.
  property real pointerIntensity: 0
  // With no shape to show, tell the compositor the layer has no glass right
  // now instead of forgetting the layer, which would hand it back to the
  // layer rule's blur. Only while liquid glass is available.
  property bool keepRegistered: false
  // The same for a layer that covers more than its glass, a strip or a whole
  // screen, and has a blur rule only for the sake of these shapes: as long as
  // it is up it has glass inside them or none, whether the group is active and
  // even with layer geometry switched off in Settings.
  property bool onlyShapes: false

  readonly property int geometryApi: Number(Quickshell.env("OMARCHY_MATERIAL_GEOMETRY_API") || 0)
  readonly property bool groupApi: geometryApi >= 4
  readonly property bool geometryEnabled: !Style.reduceMotion && Util.layerGeometry(shell)
  // As on LayerMaterial: `liquid` is true exactly when the compositor draws
  // the rim, shadow and lens of this group's shapes.
  readonly property bool liquidAvailable: groupApi && geometryEnabled && Style.liquidGlass
  readonly property bool liquid: liquidAvailable && active
  // How far past a shape the compositor's shadow falls, in logical pixels.
  // The layer surface has to reach at least that far beyond every shape, or
  // the group sets `shadow` to false.
  readonly property int shadowReach: 40
  readonly property string layerNamespace: layerWindow ? layerWindow.WlrLayershell.namespace : ""
  readonly property string monitorName: layerWindow && layerWindow.screen ? layerWindow.screen.name : ""
  readonly property bool onScreen: !!layerWindow && layerWindow.visible
  readonly property bool mapped: onScreen && root.active
  readonly property bool drawing: liquidAvailable && mapped
  readonly property bool holding: onlyShapes && onScreen && groupApi && Style.liquidGlass
  property string publishedKey: ""
  property string publishedCommand: ""
  property bool updateQueued: false
  property bool destroying: false
  property bool capWarned: false
  // { shape, sequence } for every LayerMaterialShape attached to this group.
  property var members: []
  property int registrations: 0

  visible: false

  // Called by LayerMaterialShape.
  function register(shape) {
    if (destroying || !shape) return
    for (var i = 0; i < members.length; i++) {
      if (members[i].shape === shape) return
    }
    registrations += 1
    members.push({ shape: shape, sequence: registrations })
    queueUpdate()
  }

  function unregister(shape) {
    if (destroying) return
    for (var i = 0; i < members.length; i++) {
      if (members[i].shape !== shape) continue
      members.splice(i, 1)
      queueUpdate()
      return
    }
  }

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
    if ((!drawing && !holding) || !layerNamespace || !monitorName) {
      clear()
      return
    }
    if (publishedKey && publishedKey !== key) clear()

    var shapes = []
    for (var i = 0; drawing && i < members.length; i++) {
      var member = members[i].shape
      if (!member || !member.publishable) continue
      var rect = member.shapeRect
      shapes.push({ x: rect.x, y: rect.y, width: rect.width, height: rect.height,
                    radius: member.shapeRadius, power: member.roundingPower, strength: member.strength,
                    order: member.order, sequence: members[i].sequence })
    }
    shapes = Wire.orderShapes(shapes)
    if (shapes.length === 0 && !keepRegistered && !holding) {
      clear()
      return
    }
    if (shapes.length > Wire.MAX_SHAPES && !capWarned) {
      capWarned = true
      console.warn("LayerMaterialGroup: " + shapes.length + " shapes in " + layerNamespace + ", the compositor draws the first " + Wire.MAX_SHAPES)
    }

    var command = Wire.groupCommand(key, { clip: clipToRegion, glass: glass, merge: merge, strength: strength,
                                           thickness: thickness, shadow: shadow, pointer: pointerIntensity }, shapes)
    if (command === publishedCommand) return
    Hyprland.dispatch(command)
    publishedKey = key
    publishedCommand = command
  }

  // Every change in a turn, from the group or any shape, is one dispatch.
  // Below liquid there is nothing to send and nothing of ours to take back.
  function queueUpdate() {
    if (updateQueued || destroying) return
    if (!liquidAvailable && !holding && !publishedKey) return
    updateQueued = true
    Qt.callLater(root.publish)
  }

  // Going away clears at once and publishing waits a turn, so a group that
  // hands its layer to a LayerMaterial in the same turn (or takes it from
  // one) never erases what the other publishes.
  onLiquidAvailableChanged: {
    if (!liquidAvailable && !holding) clear()
    queueUpdate()
  }
  onMappedChanged: {
    if (!mapped && !holding) clear()
    queueUpdate()
  }
  onHoldingChanged: {
    if (!holding && !drawing) clear()
    queueUpdate()
  }
  onLayerNamespaceChanged: queueUpdate()
  onMonitorNameChanged: queueUpdate()
  onGlassChanged: queueUpdate()
  onClipToRegionChanged: queueUpdate()
  onMergeChanged: queueUpdate()
  onStrengthChanged: queueUpdate()
  onThicknessChanged: queueUpdate()
  onShadowChanged: queueUpdate()
  onPointerIntensityChanged: queueUpdate()
  onKeepRegisteredChanged: queueUpdate()
  Component.onCompleted: queueUpdate()
  Component.onDestruction: {
    destroying = true
    // A shape that outlives its group lets go of it now, while the group can
    // still be called.
    for (var i = 0; i < members.length; i++) {
      if (members[i].shape) members[i].shape.registeredGroup = null
    }
    members = []
    clear()
  }
}
