import QtQuick
import qs.Commons as Commons
import qs.Ui
import "SettingsModel.js" as Model

// Updates have their own window where the Software Update plugin is installed;
// picking the pane opens it, and this brings it back. Without the plugin there
// is nothing to offer yet.
SettingsPage {
  id: pane

  readonly property bool installed: {
    if (!shell || !shell.pluginRegistry) return false
    var revision = shell.pluginRegistry.registryRevision
    return !!shell.pluginRegistry.installedPlugins["everest.software-update"]
  }

  SettingsMessage {
    glyph: String.fromCodePoint(0xF06B0)
    title: pane.installed ? Model.paneTitle("software-update", Commons.I18n.t) : Commons.I18n.t("settings.comingSoon")
    detail: pane.installed ? Commons.I18n.t("settings.softwareUpdate.ownWindow") : Commons.I18n.t("settings.comingSoonDetail")
  }

  Button {
    visible: pane.installed
    anchors.horizontalCenter: parent.horizontalCenter
    text: Commons.I18n.t("settings.softwareUpdate.open")
    bordered: true
    focusable: true
    onClicked: pane.shell.summon("everest.software-update", "{}")
  }
}
