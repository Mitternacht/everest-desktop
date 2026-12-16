import QtQuick
import qs.Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "omarchy.system-update"

  readonly property var updateService: bar && bar.shell ? bar.shell.firstPartyServiceFor("omarchy.system-update") : null
  readonly property bool updateAvailable: !!(updateService && updateService.updateAvailable)

  function runUpdate() {
    if (root.bar) root.bar.run("omarchy-launch-floating-terminal-with-presentation omarchy-update")
  }

  // "action": "window" on the bar entry opens the Software Update window,
  // which offers the update itself; right-click still starts it straight away.
  readonly property bool opensWindow: setting("action", "") === "window"

  function press(pressed) {
    var shell = root.bar ? root.bar.shell : null
    if (!opensWindow || pressed === Qt.RightButton || !shell || typeof shell.toggle !== "function") runUpdate()
    else shell.toggle("everest.software-update", "{}")
  }

  visible: updateAvailable
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\uf021"
    slotSize: Style.bar.statusSlot
    tooltipText: I18n.t("bar.pendingUpdates")
    onPressed: function(button) { root.press(button) }
  }
}
