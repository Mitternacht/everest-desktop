import QtQuick
import qs.Commons
import qs.Commons as Commons

// The weather panel's current reading: its icon, temperature and place, with
// what it feels like and the wind under them.
TodayCard {
  id: root

  // { icon, temp, unit, location, feels, wind }, from the weather panel's own
  // report. Empty until it has one.
  property var reading: ({})

  readonly property bool ready: String(reading.temp || "") !== ""

  title: root.ready && String(reading.location || "") !== "" ? String(reading.location) : Commons.I18n.t("notificationCenter.weather")

  Column {
    width: parent.width
    spacing: Style.space(2)

    Row {
      spacing: Style.space(8)
      visible: root.ready

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: String(root.reading.icon || "")
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.displayLarge
        font.letterSpacing: Style.tracking(Style.font.displayLarge)
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: String(root.reading.temp || "") + String(root.reading.unit || "")
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.displayLarge
        font.letterSpacing: Style.tracking(Style.font.displayLarge)
        font.weight: Font.Light
      }
    }

    Text {
      width: parent.width
      visible: root.ready && String(root.reading.feels || "") !== ""
      textFormat: Text.PlainText
      text: Commons.I18n.t("weather.feels") + " " + String(root.reading.feels || "")
      color: Commons.Color.foreground
      opacity: root.secondary(0.65)
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.letterSpacing: Style.tracking(Style.font.caption)
      elide: Text.ElideRight
    }

    Text {
      width: parent.width
      visible: root.ready && String(root.reading.wind || "") !== ""
      textFormat: Text.PlainText
      text: Commons.I18n.t("weather.wind") + " " + String(root.reading.wind || "")
      color: Commons.Color.foreground
      opacity: root.secondary(0.65)
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.letterSpacing: Style.tracking(Style.font.caption)
      elide: Text.ElideRight
    }

    Text {
      width: parent.width
      visible: !root.ready
      textFormat: Text.PlainText
      text: Commons.I18n.t("weather.fetching")
      color: Commons.Color.foreground
      opacity: root.secondary(0.6)
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      font.letterSpacing: Style.tracking(Style.font.bodySmall)
      wrapMode: Text.Wrap
    }
  }
}
