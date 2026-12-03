import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import "Model.js" as Model

// Hot corners: resting the pointer in a screen corner runs the action chosen
// for it in shell.json's hotCorners. A corner without an action has no
// surface, and neither does any corner under a fullscreen window.
Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property var config: shell && shell.shellConfig && shell.shellConfig.hotCorners ? shell.shellConfig.hotCorners : ({})
  readonly property var corners: Model.activeCorners(config)
  readonly property int delay: Model.dwellDelay(config)

  readonly property var surfaces: {
    var screens = Quickshell.screens
    var out = []
    for (var i = 0; i < screens.length; i++) {
      for (var j = 0; j < corners.length; j++)
        out.push({ screen: screens[i], corner: corners[j].corner, action: corners[j].action })
    }
    return out
  }

  // Hyprland's window list does not follow fullscreen on its own.
  function refresh() {
    if (corners.length === 0) return
    Hyprland.refreshWorkspaces()
    Hyprland.refreshToplevels()
  }

  onCornersChanged: refresh()
  Component.onCompleted: refresh()

  Connections {
    target: Hyprland
    enabled: root.corners.length > 0
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "fullscreen" || name === "configreloaded") root.refresh()
    }
  }

  // 1 is maximized, which leaves the corners in reach; 2 and 3 are fullscreen.
  function fullscreenOn(screen) {
    var monitor = Hyprland.monitorFor(screen)
    var workspace = monitor ? monitor.activeWorkspace : null
    if (!workspace) return false
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var toplevel = toplevels[i]
      if (!toplevel.workspace || toplevel.workspace.id !== workspace.id) continue
      var ipc = toplevel.lastIpcObject
      if (ipc && ipc.fullscreen >= 2) return true
    }
    return false
  }

  function run(action, screenName) {
    if (action === "mission-control")
      Hyprland.dispatch(Model.missionControlDispatch(I18n.t("hotCorners.missionControlUnavailable")))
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
      visible: !root.fullscreenOn(modelData.screen)
      onTriggered: {
        if (!root.fullscreenOn(modelData.screen)) root.run(modelData.action, modelData.screen.name)
      }
    }
  }
}
