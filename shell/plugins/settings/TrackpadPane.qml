import QtQuick
import Quickshell
import qs.Commons as Commons
import qs.Ui

// Trackpad behaviour through omarchy-hyprland-input, and the touchpad switch
// through omarchy-device-touchpad.
SettingsPage {
  id: pane

  property string device: ""

  CommandRead {
    id: detect
    command: ["omarchy-hw-touchpad"]
    onRead: function(text) { pane.device = text.trim() }
  }

  InputSettings { id: input }

  SettingsGroup {
    note: detect.loaded && pane.device === "" ? Commons.I18n.t("settings.trackpad.none") : ""

    SettingsRow {
      label: Commons.I18n.t("settings.trackpad.tapToClick")

      SettingsSwitch {
        checked: input.values.tap_to_click === true
        onToggled: input.set("tap-to-click", input.values.tap_to_click !== true)
      }
    }

    SettingsRow {
      label: Commons.I18n.t("settings.trackpad.naturalScroll")
      description: Commons.I18n.t("settings.trackpad.naturalScrollHint")

      SettingsSwitch {
        checked: input.values.natural_scroll === true
        onToggled: input.set("natural-scroll", input.values.natural_scroll !== true)
      }
    }

    SettingsRow {
      label: Commons.I18n.t("settings.trackpad.speed")
      description: Commons.I18n.t("settings.trackpad.speedHint")

      SettingsSlider {
        minimum: -1
        maximum: 1
        step: 0.1
        tickCount: 5
        value: Number(input.values.pointer_speed) || 0
        onReleased: function(value) { input.set("pointer-speed", value.toFixed(2)) }
      }
    }
  }

  Button {
    anchors.right: parent.right
    text: Commons.I18n.t("settings.resetDefaults")
    bordered: true
    focusable: true
    onClicked: input.reset(["tap-to-click", "natural-scroll", "pointer-speed"])
  }

  SettingsGroup {
    visible: pane.device !== ""

    SettingsRow {
      label: Commons.I18n.t("settings.trackpad.toggle")
      description: pane.device

      Button {
        text: Commons.I18n.t("settings.trackpad.toggleAction")
        bordered: true
        focusable: true
        onClicked: Quickshell.execDetached(["omarchy-device-touchpad", "toggle"])
      }
    }
  }
}
