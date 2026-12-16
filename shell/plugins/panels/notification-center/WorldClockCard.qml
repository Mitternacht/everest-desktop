import QtQuick
import qs.Commons
import qs.Commons as Commons

// Elsewhen's cities, each with its time and whether it is already tomorrow
// or still yesterday there. The offsets come from the date probe the center
// runs when it opens; the times tick with the menu-bar clock.
TodayCard {
  id: root

  // CenterModel.worldRows: [{ label, hours, minutes, dayShift, offsetMinutes }]
  property var rows: []
  property bool hour24: true

  readonly property var formatLocale: Qt.locale(Commons.I18n.formatLocale)

  // Digit by digit, as the clock localizes its week number: formatting "05"
  // as a number would drop the leading zero.
  function digits(text) {
    return String(text).split("").map(function(digit) { return Commons.I18n.formatNumber(digit) }).join("")
  }

  function timeText(row) {
    var minutes = (row.minutes < 10 ? "0" : "") + row.minutes
    if (hour24) return digits((row.hours < 10 ? "0" : "") + row.hours) + ":" + digits(minutes)
    var hours = row.hours % 12 === 0 ? 12 : row.hours % 12
    return digits(hours) + ":" + digits(minutes) + " " + (row.hours < 12 ? formatLocale.amText : formatLocale.pmText)
  }

  function dayText(row) {
    if (row.dayShift > 0) return Commons.I18n.t("elsewhen.tomorrow")
    if (row.dayShift < 0) return Commons.I18n.t("elsewhen.yesterday")
    return Commons.I18n.t("notificationCenter.today")
  }

  function offsetText(row) {
    var minutes = row.offsetMinutes
    if (minutes === 0) return ""
    var sign = minutes > 0 ? "+" : "−"
    var whole = Math.abs(minutes)
    var hours = Math.floor(whole / 60)
    var rest = whole % 60
    return sign + Commons.I18n.t("elsewhen.hoursShort").arg(Commons.I18n.formatNumber(hours))
      + (rest ? " " + Commons.I18n.t("elsewhen.minutesShort").arg(Commons.I18n.formatNumber(rest)) : "")
  }

  title: Commons.I18n.t("elsewhen.worldClock")

  Column {
    width: parent.width
    spacing: Style.space(6)

    Text {
      visible: root.rows.length === 0
      textFormat: Text.PlainText
      text: Commons.I18n.t("elsewhen.loadingZones")
      color: Commons.Color.foreground
      opacity: root.secondary(0.6)
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      font.letterSpacing: Style.tracking(Style.font.bodySmall)
    }

    Repeater {
      model: root.rows

      delegate: Item {
        id: city
        required property var modelData
        width: parent.width
        height: Math.max(names.implicitHeight, time.implicitHeight)

        Column {
          id: names
          anchors.left: parent.left
          anchors.right: time.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: String(city.modelData.label)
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
            text: [root.dayText(city.modelData), root.offsetText(city.modelData)].filter(function(part) { return part !== "" }).join(", ")
            color: Commons.Color.foreground
            opacity: root.secondary(0.55)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.letterSpacing: Style.tracking(Style.font.caption)
            elide: Text.ElideRight
          }
        }

        Text {
          id: time
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.timeText(city.modelData)
          color: Commons.Color.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.heading
          font.letterSpacing: Style.tracking(Style.font.heading)
          font.weight: Font.Light
        }
      }
    }
  }
}
