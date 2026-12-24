import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// What the media service has chosen as the active player: art, title and
// artist, with its previous, play/pause and next.
TodayCard {
  id: root

  property var media: null

  readonly property var player: media ? media.activePlayer : null
  readonly property bool hasMedia: !!media && media.hasMedia === true
  readonly property bool playing: !!player && player.isPlaying === true

  title: hasMedia && String(media.identity || "") !== "" ? String(media.identity) : Commons.I18n.t("notificationCenter.nowPlaying")

  Item {
    width: parent.width
    height: hasMediaRow.visible ? hasMediaRow.height : idle.implicitHeight

    Row {
      id: hasMediaRow
      visible: root.hasMedia
      width: parent.width
      height: Style.space(46)
      spacing: Style.space(10)

      Rectangle {
        id: artFrame
        width: parent.height
        height: width
        radius: Style.space(10)
        color: Util.alpha(Commons.Color.foreground, 0.12)
        clip: true

        Image {
          anchors.fill: parent
          source: root.hasMedia ? String(root.media.artUrl || "") : ""
          sourceSize.width: Math.round(width * 2)
          sourceSize.height: Math.round(height * 2)
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
          visible: status === Image.Ready
        }

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "󰝚"
          color: Commons.Color.foreground
          opacity: root.secondary(0.6)
          font.family: Style.font.family
          font.pixelSize: Style.font.iconLarge
        }
      }

      Column {
        width: parent.width - artFrame.width - controls.width - parent.spacing * 2
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2)

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.hasMedia ? String(root.media.title || "") : ""
          color: Commons.Color.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.letterSpacing: Style.tracking(Style.font.bodySmall)
          font.weight: Font.DemiBold
          elide: Text.ElideRight
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.hasMedia ? String(root.media.artist || "") : ""
          color: Commons.Color.foreground
          opacity: root.secondary(0.65)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.letterSpacing: Style.tracking(Style.font.caption)
          elide: Text.ElideRight
        }
      }

      Row {
        id: controls
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2)

        MediaButton { glyph: "󰒮"; tooltipText: Commons.I18n.t("media.previous"); onClicked: root.media.runAction("previous", false) }
        MediaButton {
          glyph: root.playing ? "󰏤" : "󰐊"
          tooltipText: root.playing ? Commons.I18n.t("media.pause") : Commons.I18n.t("media.play")
          onClicked: root.media.runAction("playPause", false)
        }
        MediaButton { glyph: "󰒭"; tooltipText: Commons.I18n.t("media.next"); onClicked: root.media.runAction("next", false) }
      }
    }

    Text {
      id: idle
      visible: !root.hasMedia
      textFormat: Text.PlainText
      text: Commons.I18n.t("media.nothingPlaying")
      color: Commons.Color.foreground
      opacity: root.secondary(0.6)
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      font.letterSpacing: Style.tracking(Style.font.bodySmall)
    }
  }

  component MediaButton: Rectangle {
    id: mediaButton
    property string glyph: ""
    property string tooltipText: ""
    signal clicked()

    width: Style.space(30)
    height: width
    radius: width / 2
    color: Util.alpha(Commons.Color.foreground, mediaMouse.containsMouse && !mediaPad.glass ? 0.16 : 0)

    GlassPad {
      id: mediaPad
      visible: glass
      mouse: mediaMouse
      rim: mediaMouse.containsMouse ? 1 : 0
      fill: Util.alpha(Commons.Color.foreground, mediaMouse.containsMouse ? Style.glassHoverFill : 0)
      Behavior on fill { ColorAnimation { duration: Style.duration(120); easing.type: Easing.InOutQuad } }
    }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: mediaButton.glyph
      color: Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.iconLarge
    }

    MouseArea {
      id: mediaMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: mediaButton.clicked()
    }

    PanelToolTip {
      visible: mediaMouse.containsMouse
      text: mediaButton.tooltipText
    }
  }
}
