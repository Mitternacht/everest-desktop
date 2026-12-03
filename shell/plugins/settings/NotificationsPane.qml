import QtQuick
import Quickshell
import qs.Commons as Commons
import qs.Ui

// Do Not Disturb is the notification service's own switch. The service has no
// per-app rules, so none are offered.
SettingsPage {
  id: pane

  readonly property var service: shell ? shell.firstPartyServiceFor("omarchy.notifications") : null

  SettingsGroup {
    note: Commons.I18n.t("settings.notifications.perAppSoon")

    SettingsRow {
      label: Commons.I18n.t("settings.notifications.doNotDisturb")
      description: pane.service ? Commons.I18n.t("settings.notifications.doNotDisturbHint")
        : Commons.I18n.t("settings.notifications.unavailable")

      SettingsSwitch {
        checked: !!pane.service && pane.service.doNotDisturb
        interactive: !!pane.service
        onToggled: pane.service.setDoNotDisturb(!pane.service.doNotDisturb)
      }
    }

    SettingsRow {
      label: Commons.I18n.t("settings.notifications.test")

      Button {
        text: Commons.I18n.t("settings.notifications.send")
        bordered: true
        focusable: true
        onClicked: Quickshell.execDetached(["omarchy-notification-send", Commons.I18n.t("settings.title"), Commons.I18n.t("settings.notifications.testBody")])
      }
    }
  }
}
