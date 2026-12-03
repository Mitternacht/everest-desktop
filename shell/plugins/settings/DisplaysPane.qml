import QtQuick
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "PaneModel.js" as Model
import "../panels/monitor/Model.js" as MonitorModel

// Displays through the monitor helpers the display panel uses, which apply and
// remember each choice, and the shell's Night Light service.
SettingsPage {
  id: pane

  property var displays: []

  readonly property var nightlight: shell ? shell.firstPartyServiceFor("omarchy.nightlight") : null
  readonly property var scalePresets: ["1", "1.25", "1.6", "2", "3", "4"]

  function refresh() { stateRead.refresh() }

  function selectedScale(display) {
    var presets = MonitorModel.availableScales(scalePresets, display.width, display.height)
    var index = MonitorModel.matchingScaleIndex(presets, display.scale, display.width, display.height)
    return index >= 0 ? String(presets[index]) : String(display.scale)
  }

  CommandRead {
    id: stateRead
    command: ["omarchy-monitor-state"]
    onRead: function(text) { pane.displays = Model.monitorStateDisplays(text) }
  }

  CommandQueue {
    id: queue
    onFinished: pane.refresh()
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name === "monitoradded" || event.name === "monitorremoved" || event.name === "configreloaded") pane.refresh()
    }
  }

  Component.onCompleted: if (nightlight) nightlight.refresh()

  SettingsMessage {
    visible: stateRead.loaded && pane.displays.length === 0
    glyph: String.fromCodePoint(0xF0379)
    title: Commons.I18n.t("settings.displays.none")
  }

  Repeater {
    model: pane.displays

    SettingsGroup {
      id: group
      required property var modelData
      readonly property var resolutions: MonitorModel.resolutionOptions(modelData.availableModes, modelData.width, modelData.height)
      readonly property var rates: MonitorModel.refreshOptions(modelData.availableModes, modelData.width, modelData.height)
      readonly property string resolution: modelData.width + "x" + modelData.height

      heading: MonitorModel.displayTitle(modelData, Commons.I18n.t("settings.displays.builtIn")) || modelData.name

      SettingsRow {
        visible: group.modelData.enabled === false
        label: Commons.I18n.t("settings.displays.disabled")
      }

      SettingsRow {
        visible: group.modelData.enabled !== false && group.resolutions.length > 0
        label: Commons.I18n.t("settings.displays.resolution")

        Dropdown {
          showLabel: false
          width: Style.space(200)
          value: group.resolution
          options: group.resolutions.map(function(size) { return { value: size, label: size.replace("x", " × ") } })
          onChanged: function(value) {
            if (value !== group.resolution) queue.run(["omarchy-hyprland-monitor-resolution", "--monitor", group.modelData.name, value])
          }
        }
      }

      SettingsRow {
        visible: group.modelData.enabled !== false && group.rates.length > 0
        label: Commons.I18n.t("settings.displays.refreshRate")

        Dropdown {
          showLabel: false
          width: Style.space(200)
          value: {
            var current = Math.round(group.modelData.refreshRate)
            for (var i = 0; i < group.rates.length; i++)
              if (Number(group.rates[i].label) === current) return group.rates[i].rate
            return ""
          }
          options: group.rates.map(function(rate) { return { value: rate.rate, label: Commons.I18n.t("settings.displays.hertz").arg(Commons.I18n.formatNumber(rate.label)) } })
          onChanged: function(value) { queue.run(["omarchy-hyprland-monitor-resolution", "--monitor", group.modelData.name, group.resolution + "@" + value]) }
        }
      }

      SettingsRow {
        visible: group.modelData.enabled !== false
        label: Commons.I18n.t("settings.displays.scale")
        description: Commons.I18n.t("settings.displays.scaleHint")

        Dropdown {
          showLabel: false
          width: Style.space(200)
          value: pane.selectedScale(group.modelData)
          options: MonitorModel.availableScales(pane.scalePresets, group.modelData.width, group.modelData.height).map(function(scale) {
            return { value: String(scale), label: Commons.I18n.formatNumber(scale) + "×" }
          })
          onChanged: function(value) { queue.run(["omarchy-hyprland-monitor-scaling", "--monitor", group.modelData.name, value]) }
        }
      }

      SettingsRow {
        visible: group.modelData.enabled !== false && group.modelData.brightness !== null && group.modelData.brightness !== undefined
        label: Commons.I18n.t("settings.displays.brightness")

        SettingsSlider {
          value: Number(group.modelData.brightness || 0) / 100
          onReleased: function(value) {
            queue.run(["omarchy-brightness-display", "--no-osd", "--monitor", group.modelData.name, Math.max(1, Math.round(value * 100)) + "%"])
          }
        }
      }
    }
  }

  SettingsGroup {
    visible: !!pane.nightlight
    heading: Commons.I18n.t("settings.displays.nightLight")

    SettingsRow {
      label: Commons.I18n.t("settings.displays.nightLight")
      description: Commons.I18n.t("settings.displays.nightLightHint")

      SettingsSwitch {
        checked: !!pane.nightlight && pane.nightlight.enabled
        onToggled: pane.nightlight.setNightlight(!pane.nightlight.enabled)
      }
    }
  }
}
