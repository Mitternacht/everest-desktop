import QtQuick
import "IconColors.js" as IconColors

// An app's own icon, given the tile, grid and light of ours by the shader
// (shaders/icon/picture.vert and .frag). The counterpart of IconStack for an
// app the layered set has no icon for; the art itself stays as it is.
Item {
  id: root

  // The picture, and the plain tiles of layers.json.
  property url picture
  property var plain: null
  // The tiles' colors before a theme switch, and how far on it is.
  property var before: null
  property real blend: 1
  property int texels: 128
  property bool asynchronous: true

  property real spread: 1
  property real tiltX: 0
  property real tiltY: 0
  property real travel: 0
  property real lightX: -0.24
  property real lightY: -0.97
  property real shine: 1
  property real glowX: 0.5
  property real glowY: 0.2
  property real glow: 0

  readonly property int status: art.status
  readonly property bool ready: art.status === Image.Ready

  function shade(name) { return plain ? IconColors.between(before ? before[name] : undefined, plain[name], blend) : "transparent" }

  Image {
    id: art
    visible: false
    source: root.picture
    sourceSize: Qt.size(root.texels, root.texels)
    fillMode: Image.PreserveAspectFit
    asynchronous: root.asynchronous
    mipmap: true
  }

  ShaderEffect {
    anchors.fill: parent
    visible: root.ready && !!root.plain

    readonly property var source: art
    readonly property real longest: Math.max(art.implicitWidth, art.implicitHeight, 1)
    readonly property real uTexels: longest
    readonly property real uMono: root.plain && root.plain.mono ? 1 : 0
    readonly property real uShine: root.shine
    readonly property real uShade: 1
    readonly property real uSpread: root.spread
    readonly property point uSides: Qt.point(Math.max(art.implicitWidth, 1) / longest, Math.max(art.implicitHeight, 1) / longest)
    readonly property point uTilt: Qt.point(root.tiltX * root.travel, root.tiltY * root.travel)
    readonly property point uLight: Qt.point(root.lightX, root.lightY)
    readonly property vector4d uGlow: Qt.vector4d(root.glowX, root.glowY, 0.42, root.glow)
    readonly property color uTop: root.shade("top")
    readonly property color uBottom: root.shade("bottom")
    readonly property color uOtherTop: root.shade("otherTop")
    readonly property color uOtherBottom: root.shade("otherBottom")
    readonly property color uShadow: root.shade("shadow")
    readonly property color uMark: root.shade("mark")
    readonly property color uInk: root.shade("ink")

    vertexShader: Qt.resolvedUrl("shaders/icon/picture.vert.qsb")
    fragmentShader: Qt.resolvedUrl("shaders/icon/picture.frag.qsb")
  }
}
