import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "PaneModel.js" as Model
import "../bar/widgets/KeyboardLayoutModel.js" as LayoutModel

// Key repeat through omarchy-hyprland-input; layouts through Omarchy's own
// layout picker.
SettingsPage {
  id: pane

  property var keyboard: null
  property string typedKeyboard: ""

  CommandRead {
    id: devices
    command: ["hyprctl", "devices", "-j"]
    onRead: function(text) {
      var list = Model.parseJson(text, {}).keyboards || []
      var typed = list.filter(function(board) { return LayoutModel.isTypedKeyboard(board.name) })
      pane.keyboard = LayoutModel.selectKeyboard(typed, pane.typedKeyboard) || list[0] || null
    }
  }

  // Switching layouts anywhere, by key or from the bar, updates the label.
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = String(event && event.name || "")
      if (name === "activelayout") pane.typedKeyboard = LayoutModel.eventKeyboardName(event) || pane.typedKeyboard
      if (name.indexOf("activelayout") !== -1 || name === "configreloaded") devices.refresh()
    }
  }

  InputSettings {
    id: input
    onValuesChanged: devices.refresh()
  }

  SettingsGroup {
    heading: Commons.I18n.t("settings.keyboard.layout")

    SettingsRow {
      label: pane.keyboard ? String(pane.keyboard.active_keymap || pane.keyboard.layout) : ""
      description: pane.keyboard ? String(pane.keyboard.layout || "").toUpperCase() : ""

      Button {
        text: Commons.I18n.t("settings.keyboard.changeLayouts")
        bordered: true
        focusable: true
        onClicked: Quickshell.execDetached(["omarchy-setup-keyboard"])
      }
    }
  }

  SettingsGroup {
    heading: Commons.I18n.t("settings.keyboard.repeat")
    note: Commons.I18n.t("settings.keyboard.tryIt")

    SettingsRow {
      label: Commons.I18n.t("settings.keyboard.rate")

      Dropdown {
        showLabel: false
        width: Style.space(220)
        value: String(input.values.repeat_rate || "")
        options: Model.choices([15, 25, 30, 40, 50, 60], input.values.repeat_rate).map(function(rate) {
          return { value: String(rate), label: Commons.I18n.t("settings.keyboard.perSecond").arg(Commons.I18n.formatNumber(rate)) }
        })
        onChanged: function(value) { input.set("repeat-rate", value) }
      }
    }

    SettingsRow {
      label: Commons.I18n.t("settings.keyboard.delay")

      Dropdown {
        showLabel: false
        width: Style.space(220)
        value: String(input.values.repeat_delay || "")
        options: Model.choices([200, 250, 300, 400, 600, 900], input.values.repeat_delay).map(function(delay) {
          return { value: String(delay), label: Commons.I18n.t("settings.keyboard.milliseconds").arg(Commons.I18n.formatNumber(delay)) }
        })
        onChanged: function(value) { input.set("repeat-delay", value) }
      }
    }

    SettingsRow {
      label: Commons.I18n.t("settings.keyboard.test")

      TextField {
        width: Style.space(220)
        placeholderText: Commons.I18n.t("settings.keyboard.testHint")
      }
    }
  }

  Button {
    anchors.right: parent.right
    text: Commons.I18n.t("settings.resetDefaults")
    bordered: true
    focusable: true
    onClicked: input.reset(["repeat-rate", "repeat-delay"])
  }
}
