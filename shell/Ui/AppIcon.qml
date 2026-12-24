import QtQuick
import qs.Commons

// An app's icon, wherever the shell shows one. Give it the URL the app library
// found (`source`), or the name of one of the set's own icons (`icon`).
//
// Under a layered icon set it is drawn live: the layers of the set's icon, or
// the app's own picture on the same tile, lit by a shader and following the
// theme's colors. Under a plain set it is that picture and nothing more, so
// every other look in Omarchy stays as it was.
//
// It answers to how it is held: `hovered` with the pointer's place on it tilts
// the layers and brings the light along, `pressed` lays them flat, `launching`
// parts them until the app is there, and notice() lifts them once. At rest it
// is a still picture kept in a texture, and costs what an Image does.
Item {
  id: root

  property url source
  // An icon of the layered set by its own name, shown ahead of `source` when
  // the set has it: one the shell draws for itself, such as the Dock's Trash.
  property string icon: ""

  // The largest it is ever drawn, in times its own size, and whether something
  // scales it right now, so that it is kept large enough to stay sharp.
  property real largest: 1
  property bool scaled: false
  property bool asynchronous: true

  property bool hovered: false
  property bool pressed: false
  // Where the pointer is on it, from 0 to 1 along each side.
  property real pointerX: 0.5
  property real pointerY: 0.5
  property bool launching: false
  // The live parts of a layered icon by name: how far each is moved (x, y, in
  // icon widths), turned and grown, and how much of it shows.
  property var parts: ({})
  property var levels: ({})

  function notice() { if (!Style.reduceMotion) noticing.restart() }

  readonly property string key: IconLayers.has(icon) ? icon : IconLayers.behind(source)
  readonly property bool layered: key !== ""
  // A picture on our tile. A symbolic icon is a glyph, not a picture.
  readonly property bool tiled: !layered && IconLayers.active && String(source) !== "" && !/-symbolic\b/.test(String(source))
  readonly property int status: current.item ? current.item.status : Image.Null

  readonly property int texels: Math.max(16, Math.ceil(Math.max(width, height) * largest * Screen.devicePixelRatio))

  // What to draw now. The icon on screen stays until its successor has loaded,
  // rather than blanking while it loads, and the new one fades in over it like
  // the bar's palette. The same icon in another theme's colors has nothing to
  // load, and its colors run over in place.
  readonly property var wanted: layered
    ? { kind: "stack", id: key, picture: IconLayers.sheet(key), colors: IconLayers.entry(key) }
    : tiled ? { kind: "picture", id: String(source), picture: source, colors: IconLayers.plain }
    : { kind: "flat", id: String(source), picture: source, colors: null }

  function draw() {
    var old = current.look, next = root.wanted
    if (old && old.kind === next.kind && old.id === next.id) {
      if (old.colors === next.colors && String(old.picture) === String(next.picture)) return
      current.before = old.colors
      current.look = next
      current.blend = 0
      recolor.restart()
      return
    }
    recolor.stop()
    fadeIn.stop()
    // Taken over while the current one still holds its picture, so it comes
    // from the cache. One still loading leaves the icon on screen where it is.
    if (root.status === Image.Ready) previous.look = old
    current.before = null
    current.blend = 1
    current.opacity = previous.look ? 0 : 1
    current.look = next
    root.reveal()
  }

  function reveal() {
    if (previous.look && root.status !== Image.Loading) fadeIn.restart()
  }

  onWantedChanged: draw()
  // Not at once: see the layer below on what a load may be in the middle of.
  onStatusChanged: Qt.callLater(root.reveal)
  Component.onCompleted: draw()

  // Coming and going are animated, and in between the pointer has it directly,
  // as it does the Dock's magnifier.
  property real hold: hovered && !Style.reduceMotion ? 1 : 0
  property real press: pressed && !Style.reduceMotion ? 1 : 0
  property real launch: 0
  property real attention: 0
  Behavior on hold { NumberAnimation { duration: Style.duration(root.hovered ? 160 : 120); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
  Behavior on press { NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }

  // Something true the icon shows: the time, the day, the charge.
  readonly property string live: layered && current.look ? String(IconLayers.entry(key).live || "") : ""
  Loader {
    id: life
    active: root.live !== "" && root.visible
    sourceComponent: IconLife { live: root.live }
  }

  function partOf(name) {
    if (parts[name] !== undefined) return parts[name]
    if (life.item && life.item.parts[name] !== undefined) return life.item.parts[name]
    // Gears run against each other: by a tooth each under the pointer (they have
    // ten and eight), and by two a round while the app starts. Those are counted
    // from the nearest whole tooth: it looks the same, and leaves half a tooth at
    // most to turn back when the app is there.
    var turned = (orbit - restAngle) / Math.PI
    var teeth = hold + launch * (turned - Math.round(turned))
    if (name === "gear") return Qt.vector4d(0, 0, teeth * Math.PI / 5, 0)
    if (name === "wheel") return Qt.vector4d(0, 0, -teeth * Math.PI / 4, 0)
    return Qt.vector4d(0, 0, 0, 0)
  }
  function levelOf(name) {
    if (levels[name] !== undefined) return levels[name]
    return life.item && life.item.levels[name] !== undefined ? life.item.levels[name] : 1
  }

  // Which way the layers lean, and how far apart they stand. An icon being
  // launched leans round after the light; one that calls for attention lifts.
  readonly property real leanX: Math.max(-1, Math.min(1, pointerX * 2 - 1)) * hold + 1.3 * launch * Math.sin(orbit)
  readonly property real leanY: Math.max(-1, Math.min(1, pointerY * 2 - 1)) * hold - 1.3 * launch * Math.cos(orbit) - 1.7 * attention
  readonly property real spread: Math.max(0.25, 1 + 0.30 * hold - 0.85 * press + 0.20 * launch + 0.25 * attention)
  // How far a layer one step up moves at a full lean, in icon widths. Little:
  // the pieces of one thing must not come apart.
  readonly property real travel: 0.011
  // Where the light comes from: a little to the left of straight up at rest.
  // It swings toward the pointer, and travels round the icon as its app starts.
  readonly property real restAngle: -0.24
  readonly property point light: {
    var angle = restAngle + 0.85 * Math.max(-1, Math.min(1, pointerX * 2 - 1)) * hold + 0.7 * attention
    var x = Math.sin(angle) * (1 - launch) + Math.sin(orbit) * launch
    var y = -Math.cos(angle) * (1 - launch) - Math.cos(orbit) * launch
    var far = Math.max(0.001, Math.hypot(x, y))
    return Qt.point(x / far, y / far)
  }
  readonly property bool still: hold === 0 && press === 0 && launch === 0 && attention === 0 && current.blend >= 1 && !fadeIn.running

  // The light goes round for as long as the app is on its way. With animations
  // off it holds still rather than spinning through zero-length steps.
  readonly property bool starting: launching && !Style.reduceMotion && visible
  property real orbit: restAngle
  onStartingChanged: {
    launchEase.to = starting ? 1 : 0
    launchEase.duration = Style.duration(starting ? 250 : 160)
    launchEase.restart()
  }
  NumberAnimation { id: launchEase; target: root; property: "launch"; easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
  NumberAnimation {
    target: root
    property: "orbit"
    from: root.restAngle
    to: root.restAngle + 2 * Math.PI
    duration: Style.duration(1200)
    easing.type: Easing.Linear
    loops: Animation.Infinite
    // Not while it eases out: a round that ended then would snap the gears.
    running: root.starting
  }

  SequentialAnimation {
    id: noticing
    NumberAnimation { target: root; property: "attention"; to: 1; duration: Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    NumberAnimation { target: root; property: "attention"; to: 0; duration: Style.duration(260); easing.type: Easing.InOutSine }
  }

  component Face: Loader {
    id: face

    property var look: null
    property var before: null
    property real blend: 1

    anchors.fill: parent
    visible: !!look && opacity > 0
    sourceComponent: !look ? null : look.kind === "stack" ? stack : look.kind === "picture" ? picture : flat
    // A shader's work is kept while the icon itself is still: pixel for pixel
    // at its own size, or once at the largest while something scales it, as
    // magnification does to a whole Dock of them every frame. Never by whether
    // it is visible: a window that learns its screen's scale has its icons load
    // again, an owner that hides one meanwhile would drop the layer here, and Qt
    // deletes it on the spot while it is still going through the window's items.
    layer.enabled: !!look && look.kind !== "flat" && root.still
    layer.smooth: true
    layer.textureSize: root.scaled ? Qt.size(root.texels, root.texels) : Qt.size(0, 0)
  }

  Face { id: previous }
  Face { id: current }

  NumberAnimation {
    id: recolor
    target: current
    property: "blend"
    to: 1
    duration: Style.duration(250)
    easing.type: Easing.OutCubic
    onFinished: current.before = null
  }

  NumberAnimation {
    id: fadeIn
    target: current
    property: "opacity"
    to: 1
    duration: Style.duration(250)
    easing.type: Easing.OutCubic
    onFinished: previous.look = null
  }

  Component {
    id: stack

    IconStack {
      readonly property Loader face: parent
      readonly property var look: face ? face.look : null

      entry: look ? look.colors : null
      picture: look ? look.picture : ""
      before: face ? face.before : null
      blend: face ? face.blend : 1
      texels: root.texels
      asynchronous: root.asynchronous
      spread: root.spread
      tiltX: root.leanX
      tiltY: root.leanY
      travel: root.travel
      lightX: root.light.x
      lightY: root.light.y
      glowX: 0.5 + 0.5 * root.leanX
      glowY: 0.35 + 0.5 * root.leanY
      glow: 0.16 * root.hold + 0.14 * root.press + 0.12 * root.launch + 0.20 * root.attention
      moves: layers.map(function(layer) { return root.partOf(layer.part) })
      levels: layers.map(function(layer) { return root.levelOf(layer.part) })

      // The day of the month, lying where the drawing has its little days.
      Text {
        readonly property var ink: parent.layers.filter(function(layer) { return layer.part === "days" })[0]
        visible: !!ink && text !== "" && parent.ready
        textFormat: Text.PlainText
        text: life.item ? life.item.number : ""
        color: ink ? ink.fill[0] : "transparent"
        font.family: Style.font.family
        font.pixelSize: Math.max(1, Math.round(parent.width * 0.40))
        font.weight: Font.DemiBold
        // An outline of nothing, for the plain drawing that comes with it: the
        // usual one has colored fringes meant for a flat screen, and drawn as
        // curves a digit shows a seam where the strokes of the font overlap.
        renderType: Text.QtRendering
        style: Text.Outline
        styleColor: "transparent"
        x: (parent.width - width) / 2 + parent.width * parent.travel * root.leanX * root.spread
        y: parent.height * 0.622 - height / 2 + parent.height * parent.travel * root.leanY * root.spread
      }
    }
  }

  Component {
    id: picture

    IconPicture {
      readonly property Loader face: parent
      readonly property var look: face ? face.look : null

      plain: look ? look.colors : null
      picture: look ? look.picture : ""
      before: face ? face.before : null
      blend: face ? face.blend : 1
      texels: root.texels
      asynchronous: root.asynchronous
      spread: root.spread
      tiltX: root.leanX
      tiltY: root.leanY
      travel: root.travel
      lightX: root.light.x
      lightY: root.light.y
      glowX: 0.5 + 0.5 * root.leanX
      glowY: 0.35 + 0.5 * root.leanY
      glow: 0.16 * root.hold + 0.14 * root.press + 0.12 * root.launch + 0.20 * root.attention
    }
  }

  Component {
    id: flat

    Image {
      readonly property Loader face: parent
      source: face && face.look ? face.look.picture : ""
      sourceSize: Qt.size(root.texels, root.texels)
      fillMode: Image.PreserveAspectFit
      asynchronous: root.asynchronous
      smooth: true
      mipmap: true
    }
  }
}
