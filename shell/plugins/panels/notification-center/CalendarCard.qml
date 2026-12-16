import QtQuick
import qs.Commons
import qs.Commons as Commons
import "../clock/Model.js" as ClockModel

// Today's date beside this month's grid, from the clock's own calendar math.
// The week start follows the clock widget's setting when it has one, else the
// language's.
TodayCard {
  id: root

  property date today: new Date()
  property var weekStartSetting: null

  readonly property var labelLocale: Qt.locale(Commons.I18n.formatLocale)
  readonly property int weekStart: ClockModel.normalizedWeekStart(weekStartSetting, labelLocale.firstDayOfWeek)
  readonly property var weekdays: ClockModel.weekdayOrder(weekStart)
  readonly property var weeks: {
    var all = ClockModel.monthGrid(today.getFullYear(), today.getMonth(), weekStart, ClockModel.keyForDate(today))
    // Six rows always fit; a month that needs five leaves the last empty.
    return all.filter(function(week) {
      return week.days.some(function(day) { return day.inMonth })
    })
  }
  readonly property real cell: Style.space(25)

  Row {
    width: parent.width
    spacing: Style.space(12)

    Column {
      id: dayColumn
      width: Style.space(96)
      spacing: Style.space(2)

      Text {
        textFormat: Text.PlainText
        text: Util.capitalized(root.labelLocale.dayName(root.today.getDay(), Locale.LongFormat))
        // The accent, lightened or deepened as far as the card's background
        // asks (Style.legibleInk).
        color: Style.legibleInk(Commons.Color.accent, Commons.Color.foreground, root.glass)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.letterSpacing: Style.tracking(Style.font.caption)
        font.weight: Font.DemiBold
      }

      Text {
        textFormat: Text.PlainText
        text: Commons.I18n.formatNumber(root.today.getDate())
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.displayLarge * 1.5
        font.letterSpacing: Style.tracking(Style.font.displayLarge * 1.5)
        font.weight: Font.Light
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: Commons.I18n.t("clock.monthYear")
          .arg(root.labelLocale.standaloneMonthName(root.today.getMonth(), Locale.LongFormat))
          .arg(root.today.toLocaleDateString(root.labelLocale, "yyyy"))
        color: Commons.Color.foreground
        opacity: root.secondary(0.6)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.letterSpacing: Style.tracking(Style.font.caption)
        elide: Text.ElideRight
      }
    }

    Column {
      width: parent.width - dayColumn.width - parent.spacing
      spacing: Style.space(1)

      Row {
        anchors.right: parent.right
        Repeater {
          model: root.weekdays
          delegate: Text {
            required property int modelData
            width: root.cell
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: root.labelLocale.dayName(modelData, Locale.NarrowFormat)
            color: Commons.Color.foreground
            opacity: root.secondary(0.5)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.letterSpacing: Style.tracking(Style.font.caption)
            font.weight: Font.DemiBold
          }
        }
      }

      Repeater {
        model: root.weeks
        delegate: Row {
          id: weekRow
          required property var modelData
          anchors.right: parent.right

          Repeater {
            model: weekRow.modelData.days
            delegate: Item {
              id: dayCell
              required property var modelData
              width: root.cell
              height: root.cell * 0.84

              Rectangle {
                anchors.centerIn: parent
                width: Math.min(parent.width, parent.height) - Style.space(1)
                height: width
                radius: width / 2
                visible: dayCell.modelData.today
                color: Style.legibleFill(Commons.Color.pick("glass.active", Commons.Color.accent), "#FFFFFF")
              }

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: Commons.I18n.formatNumber(dayCell.modelData.day)
                color: dayCell.modelData.today ? "#FFFFFF" : Commons.Color.foreground
                // The days of the months either side only fill out the
                // first and last week, and stay faint.
                opacity: dayCell.modelData.inMonth ? (dayCell.modelData.weekend && !dayCell.modelData.today ? root.secondary(0.6) : 1) : 0.25
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.letterSpacing: Style.tracking(Style.font.caption)
                font.weight: dayCell.modelData.today ? Font.Bold : Font.Normal
              }
            }
          }
        }
      }
    }
  }
}
