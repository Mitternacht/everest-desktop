import QtQuick

// An Appearance's frosted card: the pre-blurred wallpaper, drawn where the card
// sits, under a tint and a rim. A Canvas rather than a shader, since the boot
// splash renders in software.
Item {
  id: card

  // The blurred wallpaper, and the size of the screen it covers.
  property string picture
  property size screen
  property real radius: 28

  Canvas {
    id: frost
    anchors.fill: parent

    Component.onCompleted: if (card.picture !== "") loadImage(card.picture)
    onImageLoaded: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    Connections {
      target: card
      function onXChanged() { frost.requestPaint() }
      function onYChanged() { frost.requestPaint() }
    }

    onPaint: {
      const context = getContext("2d")
      context.reset()
      context.beginPath()
      context.roundedRect(0, 0, width, height, card.radius, card.radius)
      context.clip()
      if (isImageLoaded(card.picture) && probe.status === Image.Ready) {
        const iw = probe.sourceSize.width
        const ih = probe.sourceSize.height
        const cover = Math.max(card.screen.width / iw, card.screen.height / ih)
        context.drawImage(card.picture, (card.screen.width - iw * cover) / 2 - card.x, (card.screen.height - ih * cover) / 2 - card.y, iw * cover, ih * cover)
      }
      context.fillStyle = Qt.rgba(0.082, 0.102, 0.129, 0.52)
      context.fillRect(0, 0, width, height)
    }

    Image {
      id: probe
      visible: false
      source: card.picture
      onStatusChanged: frost.requestPaint()
    }
  }

  Rectangle {
    anchors.fill: parent
    radius: card.radius
    color: "transparent"
    border.width: 1
    border.color: Qt.rgba(0.85, 0.92, 0.95, 0.22)
  }
}
