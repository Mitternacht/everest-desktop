import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "CenterModel.js" as CenterModel
import "../../notifications/Markup.js" as Markup
import "../../notifications/Security.js" as Security
import "../../notifications/Store.js" as Store

// One notification in the center. A live one is the card still held by the
// notification service, with its sender's buttons; a stored one comes from
// history and keeps only Omarchy's own --action buttons.
BorderSurface {
  id: root

  property var row: ({})
  property var service: null
  property var appLibrary: null
  property double now: Date.now()
  property bool hasCursor: false
  // Behind it, in a collapsed group, more of the same app's notifications.
  property bool stacked: false
  // The card stands on see-through glass. Its fill and its buttons' then stay
  // as faint as the Control Center's tiles, so that together they lift the
  // glass behind their text no more than Style.glassFillLimit, and its
  // secondary text keeps most of its ink.
  property bool glass: false

  // A click on the card or one of its buttons did something; the center
  // gets out of the way of whatever it opened.
  signal acted()
  // The card asks to be opened instead (a collapsed stack).
  signal openRequested()

  readonly property bool live: row.live === true
  readonly property bool redacted: Store.redacted(row)
  readonly property bool critical: Number(row.urgency) === 2
  readonly property string summaryText: redacted ? Commons.I18n.t("notifications.redactedSummary") : String(row.summary || "")
  readonly property string bodyText: redacted ? Commons.I18n.t("notifications.redactedBody") : String(row.bodyLine || Markup.oneLine(row.body || ""))
  readonly property var senderActions: live && service ? service.actionsOf(String(row.key), service.refsRevision) : []
  readonly property var execActions: Security.parseExecActions(row.execActions) || []
  readonly property var deeds: {
    var out = []
    for (var i = 0; i < senderActions.length; i++) out.push({ sender: true, id: senderActions[i].id, text: senderActions[i].text })
    for (var j = 0; j < execActions.length; j++) out.push({ sender: false, index: j, text: String(execActions[j].label || "") })
    return out.filter(function(deed) { return deed.text !== "" })
  }
  readonly property bool hovered: mouse.containsMouse || clearMouse.containsMouse || hasCursor
  readonly property var formatLocale: Qt.locale(Commons.I18n.formatLocale)

  function ageText() {
    var age = CenterModel.age(row.ts, now)
    var then = new Date(Number(row.ts || 0) * 1000)
    if (age.kind === "now") return Commons.I18n.t("notificationCenter.now")
    if (age.kind === "minutes") return Commons.I18n.t("notifications.minutesAgo").arg(Commons.I18n.formatNumber(age.minutes))
    if (age.kind === "time") return formatLocale.toString(then, "HH:mm")
    if (age.kind === "yesterday") return Commons.I18n.t("notifications.yesterday")
    if (age.kind === "day") return formatLocale.toString(then, "ddd")
    return ""
  }

  function activate() {
    if (!service) return
    if (live) service.activate(String(row.key))
    else service.activateStored(String(row.key))
    acted()
  }

  function runDeed(deed) {
    if (!service) return
    if (deed.sender) service.invokeAction(String(row.key), deed.id)
    else if (live) service.runExecAction(String(row.key), deed.index)
    else service.runStoredAction(String(row.key), deed.index)
    acted()
  }

  function clear() {
    if (service) service.clearFromCenter([String(row.key)])
  }

  implicitHeight: content.implicitHeight + Style.space(22)
  radius: Style.space(16)
  color: Util.alpha(Commons.Color.foreground, glass ? (hovered ? 0.07 : 0.04) : hovered ? 0.11 : 0.075)
  borderSpec: root.hasCursor ? Border.flat(Util.alpha(Commons.Color.accent, 0.8), 1)
    : root.critical ? Border.flat(Util.alpha(Commons.Color.urgent, 0.55), 1)
    : Border.none()

  Behavior on color {
    ColorAnimation { duration: Style.duration(120); easing.type: Easing.InOutQuad }
  }

  Accessible.role: Accessible.Button
  Accessible.name: summaryText + ", " + bodyText

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.stacked ? root.openRequested() : root.activate()
  }

  Row {
    id: content
    x: Style.space(11)
    y: Style.space(11)
    width: parent.width - Style.space(22)
    spacing: Style.space(10)

    AppGlyph {
      id: glyph
      row: root.row
      appLibrary: root.appLibrary
      size: Style.space(30)
    }

    Column {
      width: parent.width - glyph.width - parent.spacing
      spacing: Style.space(2)

      Item {
        width: parent.width
        height: summary.implicitHeight

        Text {
          id: summary
          anchors.left: parent.left
          anchors.right: age.left
          anchors.rightMargin: Style.space(8)
          textFormat: Text.PlainText
          text: root.summaryText !== "" ? root.summaryText : root.bodyText
          color: Commons.Color.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.letterSpacing: Style.tracking(Style.font.bodySmall)
          font.weight: Font.DemiBold
          elide: Text.ElideRight
        }

        Text {
          id: age
          anchors.right: parent.right
          anchors.baseline: summary.baseline
          textFormat: Text.PlainText
          text: root.ageText()
          visible: !root.hovered
          color: Commons.Color.foreground
          opacity: Style.secondaryOpacity(root.glass, 0.55)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.letterSpacing: Style.tracking(Style.font.caption)
        }

        // Clear this one: where its age was, while the pointer is on it.
        Rectangle {
          id: clearButton
          anchors.right: parent.right
          anchors.verticalCenter: summary.verticalCenter
          width: Style.space(18)
          height: width
          radius: width / 2
          visible: root.hovered
          color: Util.alpha(Commons.Color.foreground, clearMouse.containsMouse ? 0.24 : 0.12)

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "󰅖"
            color: Commons.Color.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.letterSpacing: Style.tracking(Style.font.caption)
          }

          MouseArea {
            id: clearMouse
            anchors.fill: parent
            anchors.margins: -Style.space(3)
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.clear()
          }

          PanelToolTip {
            visible: clearMouse.containsMouse
            text: Commons.I18n.t("notificationCenter.clear")
          }
        }
      }

      Text {
        width: parent.width
        visible: root.summaryText !== "" && root.bodyText !== ""
        textFormat: Text.PlainText
        text: root.bodyText
        color: Commons.Color.foreground
        opacity: Style.secondaryOpacity(root.glass, 0.78)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.letterSpacing: Style.tracking(Style.font.bodySmall)
        wrapMode: Text.Wrap
        maximumLineCount: root.stacked ? 2 : 4
        elide: Text.ElideRight
      }

      Flow {
        width: parent.width
        visible: root.deeds.length > 0 && !root.stacked
        topPadding: Style.space(6)
        spacing: Style.space(6)

        Repeater {
          model: root.deeds

          delegate: Rectangle {
            id: deedButton
            required property var modelData
            width: deedLabel.implicitWidth + Style.space(20)
            height: Style.space(24)
            radius: height / 2
            color: Util.alpha(Commons.Color.foreground, root.glass ? (deedMouse.containsMouse ? 0.07 : 0.04) : deedMouse.containsMouse ? 0.2 : 0.11)

            Text {
              id: deedLabel
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: deedButton.modelData.text
              color: Commons.Color.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.letterSpacing: Style.tracking(Style.font.caption)
              font.weight: Font.DemiBold
            }

            MouseArea {
              id: deedMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.runDeed(deedButton.modelData)
            }
          }
        }
      }
    }
  }
}
