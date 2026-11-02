import QtQuick
import Quickshell
import qs.Ui

BarWidget {
  id: root
  moduleName: "omarchy.menu"
  readonly property string configuredIcon: String(setting("icon", ""))

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.configuredIcon ? "" : "\ue900"
    fontFamily: "omarchy"
    iconComponent: root.configuredIcon === "everest-peak" ? peakIcon : root.configuredIcon ? themedIcon : null
    onPressed: function(button) {
      if (!root.bar) return
      if (button === Qt.RightButton) root.bar.run("xdg-terminal-exec")
      else if (!root.bar.shell || typeof root.bar.shell.toggle !== "function" || !root.bar.shell.toggle("omarchy.menu", JSON.stringify({ menu: "root" })))
        root.bar.run("omarchy-shell shell toggle omarchy.menu '{\"menu\":\"root\"}'")
    }
  }

  Component {
    id: peakIcon
    MountainMark { width: 18; height: 18 }
  }

  Component {
    id: themedIcon
    Image {
      width: 18
      height: 18
      source: Quickshell.iconPath(root.configuredIcon, true)
      fillMode: Image.PreserveAspectFit
      sourceSize: Qt.size(width * Screen.devicePixelRatio, height * Screen.devicePixelRatio)
    }
  }
}
