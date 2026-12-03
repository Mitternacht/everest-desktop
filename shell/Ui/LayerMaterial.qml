import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons

// Private geometry channel for the matching opt-in native material package.
// Geometry is layer-local logical pixels; the compositor applies output scale.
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
  readonly property int geometryApi: Number(Quickshell.env("OMARCHY_MATERIAL_GEOMETRY_API") || 0)
  readonly property bool boundedApi: geometryApi >= 2
  readonly property bool glassApi: geometryApi >= 3
  // TransformWatcher tracks item geometry, but not properties on custom
  // Scale/Rotation objects. Callers with those transforms supply their state.
  property var transformState: null
  property bool active: true
  readonly property bool geometryEnabled: !Style.reduceMotion && !!shell && !!shell.shellConfig
    && !!shell.shellConfig.materials && shell.shellConfig.materials.layerGeometry === true
  readonly property string layerNamespace: layerWindow ? layerWindow.WlrLayershell.namespace : ""
  readonly property string monitorName: layerWindow && layerWindow.screen ? layerWindow.screen.name : ""
  readonly property bool mapped: !!layerWindow && layerWindow.visible && root.active
  property string publishedKey: ""
  property string publishedCommand: ""
  property bool updateQueued: false
  property bool destroying: false

  visible: false

  // KeyboardPanel intentionally aliases contentItem to its lazy children.
  // Use the real Qt window root so that alias never enters the coordinate API.
  readonly property Item surfaceItem: regionItem && regionItem.Window.window ? regionItem.Window.window.contentItem : null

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

  function clear() {
    if (!publishedKey) return
    Hyprland.dispatch("everest:material_shape " + publishedKey + ",0,0,0,0,0,2")
    publishedKey = ""
    publishedCommand = ""
  }

  function publish() {
    updateQueued = false
    if (destroying) return
    var key = layerNamespace + "," + monitorName
    if (!geometryEnabled || !mapped || !layerNamespace || !monitorName || localRect.width <= 0 || localRect.height <= 0) {
      clear()
      return
    }
    if (publishedKey && publishedKey !== key) clear()
    var values = [localRect.x, localRect.y, localRect.width, localRect.height, localRadius, roundingPower]
    if (!values.every(function(value) { return isFinite(value) })) {
      clear()
      return
    }
    var command = "everest:material_shape " + key + "," + values.map(function(value) { return Number(value.toFixed(4)) }).join(",")
    if (boundedApi) command += "," + (clipToRegion ? "1" : "0")
    if (glassApi) command += "," + (glass === "clear" ? "clear" : "regular")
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
  onMappedChanged: queueUpdate()
  onLayerNamespaceChanged: queueUpdate()
  onMonitorNameChanged: queueUpdate()
  onLocalRectChanged: queueUpdate()
  onLocalRadiusChanged: queueUpdate()
  onRoundingPowerChanged: queueUpdate()
  onClipToRegionChanged: queueUpdate()
  onBoundedApiChanged: queueUpdate()
  onGlassChanged: queueUpdate()
  onGlassApiChanged: queueUpdate()
  Component.onCompleted: queueUpdate()
  Component.onDestruction: {
    destroying = true
    clear()
  }
}
