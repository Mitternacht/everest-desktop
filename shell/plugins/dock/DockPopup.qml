import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "DockExtrasModel.js" as Extras

// What opens from the end of the Dock: the Downloads stack, the Trash's menu,
// and the question before the Trash is emptied. It covers the screen, so a
// click anywhere else puts it away.
PanelWindow {
  id: popup

  property var tray: null
  readonly property var dockWindow: tray ? tray.dockWindow : null
  readonly property var folders: tray ? tray.folders : null
  readonly property var dock: tray ? tray.dock : null
  readonly property string mode: tray ? tray.drawn : ""
  readonly property bool wanted: !!tray && tray.open
  // Set a turn after mapping, so the first frame has something to grow from.
  property bool mapped: false
  readonly property bool shown: mapped && wanted
  readonly property string position: dockWindow ? dockWindow.position : "bottom"
  readonly property rect anchorRect: tray ? tray.anchor : Qt.rect(0, 0, 0, 0)
  readonly property real gap: Style.space(10)

  readonly property bool materialConfigured: !!dockWindow && dockWindow.materialConfigured
  // The near-clear card stands on glass the compositor draws behind it. With
  // blur off (Low Power Mode) nothing is drawn there, and the card keeps its
  // solid fill.
  readonly property bool opticalMaterial: Style.glassDrawn && materialConfigured
  // The Downloads stack is the one card here that is a registered glass
  // shape: in liquid glass the compositor draws its rim, hairline and shadow.
  // The Trash's menu registers none and keeps the shell's. It goes by liquid
  // glass being there to draw, which it is for as long as the stack shows, so
  // the rim is not built for the turn before the card maps.
  readonly property bool liquidCard: mode === "downloads" && cardMaterial.liquidAvailable

  readonly property var files: {
    if (!folders || mode !== "downloads") return []
    // Read only to look again when the folder changes.
    // qmllint disable confusing-expression-statement
    folders.revision
    // qmllint enable confusing-expression-statement
    return folders.recent(12)
  }

  Binding { target: popup.contentItem; property: "LayoutMirroring.enabled"; value: Commons.I18n.rightToLeft }
  Binding { target: popup.contentItem; property: "LayoutMirroring.childrenInherit"; value: true }

  color: "transparent"
  WlrLayershell.namespace: "everest-dock-popup"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: wanted ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
  exclusionMode: ExclusionMode.Ignore
  mask: Region { item: popup.wanted ? catcher : null }

  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }

  Component.onCompleted: Qt.callLater(function() { popup.mapped = true })

  onWantedChanged: {
    if (wanted) leaveTimer.stop()
    else leaveTimer.restart()
  }

  // Unloaded once it has faded out.
  Timer {
    id: leaveTimer
    interval: Style.duration(120)
    onTriggered: if (popup.tray && !popup.wanted) popup.tray.drawn = ""
  }

  FocusScope {
    anchors.fill: parent
    focus: true

    Keys.onPressed: function(event) {
      if (popup.mode === "confirm") {
        event.accepted = confirm.handleKey(event)
      } else if (event.key === Qt.Key_Escape) {
        popup.tray.dismiss()
        event.accepted = true
      }
    }

    MouseArea {
      id: catcher
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
      onClicked: popup.tray.dismiss()
    }

    // Liquid glass comes and goes with the card's fade, thinning as it leaves,
    // rather than dropping back to the layer's plain blur for those frames.
    LayerMaterial {
      id: cardMaterial
      layerWindow: popup
      regionItem: card
      shell: popup.dock ? popup.dock.shell : null
      radius: card.radius
      transformState: card.scale
      active: popup.mode === "downloads" && (popup.shown || (cardMaterial.liquidAvailable && card.opacity > 0))
      strength: card.opacity
    }

    CardShadow {
      anchors.fill: card
      visible: card.visible && popup.opticalMaterial && !popup.liquidCard
      radius: card.radius
      opacity: card.opacity
      scale: card.scale
      transformOrigin: card.transformOrigin
    }

    BorderSurface {
      id: card

      readonly property bool stack: popup.mode === "downloads"
      readonly property real along: popup.anchorRect.x + popup.anchorRect.width / 2
      readonly property real across: popup.anchorRect.y + popup.anchorRect.height / 2

      visible: popup.mode !== "confirm"
      width: (stack ? stackColumn.implicitWidth : Math.max(Style.space(170), menuColumn.implicitWidth)) + padding * 2
      height: (stack ? stackColumn.implicitHeight : menuColumn.implicitHeight) + padding * 2
      x: popup.position === "left" ? popup.anchorRect.x + popup.anchorRect.width + popup.gap
        : popup.position === "right" ? popup.anchorRect.x - popup.gap - width
        : Math.round(Math.max(popup.gap, Math.min(popup.width - width - popup.gap, along - width / 2)))
      y: popup.position === "top" ? popup.anchorRect.y + popup.anchorRect.height + popup.gap
        : popup.position === "bottom" ? popup.anchorRect.y - popup.gap - height
        : Math.round(Math.max(popup.gap, Math.min(popup.height - height - popup.gap, across - height / 2)))
      radius: stack ? Style.space(18) : Style.cornerRadius
      padding: stack ? Style.space(12) : Style.spacing.sm
      color: !stack ? Style.surfaceFill(Style.glassCard(Commons.Color.popups.background), popup.opticalMaterial)
        : Util.alpha(Commons.Color.pick("glass.tint", Commons.Color.background), popup.opticalMaterial ? Math.max(0.24, Style.glassShade) : popup.materialConfigured ? 0.94 : 0.9)
      borderSpec: popup.opticalMaterial ? Border.none()
        : stack ? Border.flat(Util.alpha(Commons.Color.foreground, 0.1), 1)
        : Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.normalBorderWidth)

      transformOrigin: popup.position === "top" ? Item.Top
        : popup.position === "left" ? Item.Left
        : popup.position === "right" ? Item.Right
        : Item.Bottom
      opacity: popup.shown ? 1 : 0
      scale: popup.shown ? 1 : 0.96

      Behavior on opacity { NumberAnimation { duration: Style.duration(popup.wanted ? 180 : 120); easing.type: Easing.OutCubic } }
      Behavior on scale { NumberAnimation { duration: Style.duration(popup.wanted ? 180 : 120); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }

      // Clicks on the card stay with it.
      MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

      Loader { anchors.fill: parent; active: popup.opticalMaterial && !popup.liquidCard; sourceComponent: GlassRim { radius: card.radius } }

      Column {
        id: menuColumn
        visible: popup.mode === "trash"
        x: card.contentLeftInset
        y: card.contentTopInset
        width: card.width - card.contentLeftInset - card.contentRightInset

        PopupMenuRow {
          text: Commons.I18n.t("dock.open")
          onTriggered: {
            popup.tray.dismiss()
            popup.folders.openTrash()
          }
        }

        PopupMenuRow {
          readonly property bool usable: !!popup.folders && popup.folders.trashFull
          text: Commons.I18n.t("dock.emptyTrash")
          opacity: usable ? 1 : 0.4
          onTriggered: if (usable) popup.tray.show("confirm")
        }
      }

      Column {
        id: stackColumn
        visible: card.stack
        x: card.contentLeftInset
        y: card.contentTopInset
        spacing: Style.space(6)

        readonly property real cellWidth: Style.space(96)
        readonly property int columns: Math.max(2, Math.min(4, popup.files.length))

        Text {
          visible: popup.files.length === 0 && !!popup.folders && popup.folders.downloadsLoaded
          width: stackColumn.cellWidth * 2
          height: Style.space(64)
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
          textFormat: Text.PlainText
          wrapMode: Text.WordWrap
          text: Commons.I18n.t("dock.downloadsEmpty")
          color: Commons.Color.foreground
          // On the stack's see-through glass, most of its ink.
          opacity: Style.secondaryOpacity(popup.opticalMaterial, 0.7)
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.letterSpacing: Style.tracking(Style.font.body)
        }

        Grid {
          visible: popup.files.length > 0
          columns: stackColumn.columns

          Repeater {
            model: popup.files

            delegate: Rectangle {
              id: cell

              required property var modelData

              width: stackColumn.cellWidth
              height: Style.space(104)
              radius: Style.space(10)
              color: cellMouse.containsMouse ? Util.alpha(Commons.Color.foreground, 0.1) : "transparent"

              AppIcon {
                anchors.fill: thumb
                visible: !thumb.picture
                source: visible && popup.dock ? popup.dock.themedIcon(Extras.fileIconNames(cell.modelData.name, cell.modelData.isDir)) : ""
                hovered: cellMouse.containsMouse
              }

              Image {
                id: thumb
                readonly property bool picture: !cell.modelData.isDir && Extras.isImage(cell.modelData.name)
                readonly property bool failed: status === Image.Error
                anchors.horizontalCenter: parent.horizontalCenter
                y: Style.space(8)
                width: Style.space(56)
                height: width
                source: picture ? Util.fileUrl(cell.modelData.path) : ""
                sourceSize: Qt.size(width * 2, height * 2)
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                smooth: true
                mipmap: true
              }

              Text {
                anchors.top: thumb.bottom
                anchors.topMargin: Style.space(4)
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: Style.space(4)
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: cell.modelData.name
                maximumLineCount: 2
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                elide: Text.ElideRight
                color: Commons.Color.foreground
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.letterSpacing: Style.tracking(Style.font.caption)
              }

              MouseArea {
                id: cellMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  var path = cell.modelData.path
                  popup.tray.dismiss()
                  popup.folders.openFile(path)
                }
              }
            }
          }
        }

        PopupMenuRow {
          width: Math.max(stackColumn.cellWidth * stackColumn.columns, contentWidth)
          text: Commons.I18n.t("dock.openInFiles")
          onTriggered: {
            popup.tray.dismiss()
            popup.folders.openDownloads()
          }
        }
      }
    }

    LayerMaterialGroup {
      id: confirmGlass
      layerWindow: popup
      shell: popup.dock ? popup.dock.shell : null
      active: confirm.opened
    }

    ConfirmDialog {
      id: confirm
      layerGroup: confirmGlass
      anchors.fill: parent
      opened: popup.mode === "confirm" && popup.wanted
      message: Commons.I18n.t("dock.emptyTrashConfirm")
      confirmText: Commons.I18n.t("dock.emptyTrashAction")
      // Kept under the layer's blur cutoff: blurred, the whole screen would
      // turn to glass with a lens around its edges.
      scrim: Util.alpha(Commons.Color.background, 0.18)
      // Cancel is what Return answers until the other is chosen.
      onOpenedChanged: if (opened) selectedIndex = 0
      onCanceled: popup.tray.dismiss()
      onConfirmed: {
        popup.tray.dismiss()
        popup.folders.emptyTrash()
      }
    }
  }
}
