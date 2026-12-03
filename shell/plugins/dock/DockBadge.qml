import QtQuick
import qs.Commons
import qs.Commons as Commons
import "DockExtrasModel.js" as Extras

// The red count on an app's icon, over its top trailing corner.
Rectangle {
  id: badge

  property int count: 0
  property real iconSize: 0
  // The count last shown, kept while the badge fades out.
  property int shownCount: count

  onCountChanged: if (count > 0) shownCount = count

  visible: opacity > 0
  opacity: count > 0 ? 1 : 0
  scale: count > 0 ? 1 : 0.96
  height: Math.max(Style.space(14), Math.round(iconSize * 0.38))
  width: Math.max(height, Math.ceil(label.implicitWidth + height * 0.55))
  radius: height / 2
  x: parent ? parent.width - width + Math.round(height * 0.22) : 0
  y: -Math.round(height * 0.18)
  color: Commons.Color.pick("dock.badge", "#e5484d")

  Behavior on opacity { NumberAnimation { duration: Style.duration(badge.count > 0 ? 180 : 120); easing.type: Easing.OutCubic } }
  Behavior on scale { NumberAnimation { duration: Style.duration(badge.count > 0 ? 180 : 120); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }

  Text {
    id: label
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: Extras.badgeText(badge.shownCount)
    color: "#ffffff"
    font.family: Style.font.family
    font.pixelSize: Math.round(badge.height * 0.64)
    font.weight: Font.DemiBold
  }
}
