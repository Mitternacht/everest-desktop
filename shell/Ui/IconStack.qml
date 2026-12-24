import QtQuick
import "IconColors.js" as IconColors

// The drawing of one layered icon: flat layers stacked over a tile, lit by the
// shader (shaders/icon/layers.frag). It knows nothing of names, themes or
// pointers: AppIcon gives it an entry of layers.json, which
// bin/omarchy-theme-icon-layers writes, and how the icon is held.
Item {
  id: root

  // The entry, and the picture of its bare layers.
  property var entry: null
  property url picture
  // Colors on their way from another entry of the same icon, as a theme
  // switches: 0 is all `before`, 1 all `entry`.
  property var before: null
  property real blend: 1
  // How many device pixels the icon is drawn at across, at its largest.
  property int texels: 128
  property bool asynchronous: true

  // How the layers lie apart (0 flat, 1 at rest, more: parted) and which way
  // they lean, from -1 to 1 along each side.
  property real spread: 1
  property real tiltX: 0
  property real tiltY: 0
  // How far a layer one step up moves at a full lean, in icon widths.
  property real travel: 0
  // Which way the light comes from, straight up at rest, and how strong it is.
  property real lightX: -0.24
  property real lightY: -0.97
  property real shine: 1
  // Light spreading in the tile from a place on it.
  property real glowX: 0.5
  property real glowY: 0.2
  property real glow: 0
  // Live parts: by layer, how far it is moved (x, y), turned and grown, and how
  // much of it shows (IconLife.qml).
  property var moves: []
  property var levels: []

  readonly property int status: art.status
  readonly property bool ready: art.status === Image.Ready
  readonly property var layers: entry && entry.layers ? entry.layers : []

  function shade(name) { return entry ? IconColors.between(before ? before[name] : undefined, entry[name], blend) : "transparent" }
  function paint(index, end) {
    if (index >= layers.length) return "transparent"
    var old = before && before.layers[index] ? before.layers[index].fill[end] : undefined
    return IconColors.between(old, layers[index].fill[end], blend)
  }
  function depth(name) {
    var it = [0, 0, 0, 0]
    for (var i = 0; i < layers.length; i++) it[i] = layers[i][name]
    return Qt.vector4d(it[0], it[1], it[2], it[3])
  }
  function move(index) { return moves[index] || Qt.vector4d(0, 0, 0, 0) }
  function level(index) { return levels[index] === undefined ? 1 : levels[index] }

  Image {
    id: art
    visible: false
    source: root.picture
    sourceSize: Qt.size(root.texels * Math.max(1, root.layers.length), root.texels)
    asynchronous: root.asynchronous
    mipmap: true
  }

  ShaderEffect {
    anchors.fill: parent
    visible: root.ready && root.layers.length > 0

    readonly property var source: art
    readonly property real uColumns: root.layers.length
    readonly property real uTexels: root.texels
    readonly property real uTile: root.entry && root.entry.tile ? 1 : 0
    readonly property real uShine: root.shine
    readonly property real uShade: 1
    readonly property real uSpread: root.spread
    readonly property point uTilt: Qt.point(root.tiltX * root.travel, root.tiltY * root.travel)
    readonly property point uLight: Qt.point(root.lightX, root.lightY)
    readonly property vector4d uGlow: Qt.vector4d(root.glowX, root.glowY, 0.42, root.glow)
    readonly property color uTop: root.shade("top")
    readonly property color uBottom: root.shade("bottom")
    readonly property color uShadow: root.shade("shadow")
    readonly property color uFillA1: root.paint(0, 0)
    readonly property color uFillB1: root.paint(0, 1)
    readonly property color uFillA2: root.paint(1, 0)
    readonly property color uFillB2: root.paint(1, 1)
    readonly property color uFillA3: root.paint(2, 0)
    readonly property color uFillB3: root.paint(2, 1)
    readonly property color uFillA4: root.paint(3, 0)
    readonly property color uFillB4: root.paint(3, 1)
    readonly property vector4d uGlass: root.depth("glass")
    readonly property vector4d uLift: root.depth("lift")
    readonly property vector4d uThrow: root.depth("throws")
    readonly property vector4d uCut: Qt.vector4d(root.level(0), root.level(1), root.level(2), root.level(3))
    readonly property vector4d uMove1: root.move(0)
    readonly property vector4d uMove2: root.move(1)
    readonly property vector4d uMove3: root.move(2)
    readonly property vector4d uMove4: root.move(3)

    fragmentShader: Qt.resolvedUrl("shaders/icon/layers.frag.qsb")
  }
}
