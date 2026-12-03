import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import "Model.js" as Model
import "../bar/BarModel.js" as BarModel

// Hot corners: resting the pointer in a screen corner runs the action chosen
// for it in shell.json's hotCorners. A corner without an action has no
// surface, and neither does any corner under a fullscreen window or while the
// session is locked.
Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property var config: shell && shell.shellConfig && shell.shellConfig.hotCorners ? shell.shellConfig.hotCorners : ({})
  readonly property var corners: Model.activeCorners(config)
  readonly property int delay: Model.dwellDelay(config)
  readonly property bool locked: !!shell && shell.sessionLocked === true

  readonly property var surfaces: {
    var screens = Quickshell.screens
    var out = []
    for (var i = 0; i < screens.length; i++) {
      for (var j = 0; j < corners.length; j++)
        out.push({ screen: screens[i], corner: corners[j].corner, action: corners[j].action })
    }
    return out
  }

  // Hyprland's window and monitor snapshots do not follow fullscreen or a
  // special workspace on their own.
  function refresh() {
    if (corners.length === 0) return
    Hyprland.refreshMonitors()
    Hyprland.refreshWorkspaces()
    Hyprland.refreshToplevels()
  }

  onCornersChanged: refresh()
  Component.onCompleted: refresh()

  Connections {
    target: Hyprland
    enabled: root.corners.length > 0
    function onRawEvent(event) {
      switch (event ? String(event.name) : "") {
      case "fullscreen": case "configreloaded": case "activespecial": case "movewindowv2": case "workspacev2": case "monitoraddedv2":
        root.refresh()
      }
    }
  }

  function fullscreenOn(screen) {
    var monitor = Hyprland.monitorFor(screen)
    var workspace = monitor ? monitor.activeWorkspace : null
    var ipc = monitor ? monitor.lastIpcObject : null
    if (!workspace || !ipc) return false
    var special = ipc.specialWorkspace
    return BarModel.fullscreenOn(Hyprland.toplevels.values, workspace.id, workspace.hasFullscreen,
      special ? special.name : null, { x: ipc.x, y: ipc.y, width: screen.width, height: screen.height })
  }

  function run(action, screenName) {
    var overview = Model.overviewArgument(action)
    if (overview)
      Hyprland.dispatch(Model.overviewDispatch(overview, I18n.t("hotCorners.overviewUnavailable")))
    else
      Util.execArgv(Model.command(action, screenName))
  }

  Variants {
    model: root.surfaces

    CornerWindow {
      required property var modelData

      screen: modelData.screen
      corner: modelData.corner
      delay: root.delay
      visible: !root.locked && !root.fullscreenOn(modelData.screen)
      onTriggered: {
        if (!root.locked && !root.fullscreenOn(modelData.screen)) root.run(modelData.action, modelData.screen.name)
      }
    }
  }
}
