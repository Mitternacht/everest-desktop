import QtQuick
import Quickshell.Hyprland
import Quickshell.Io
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
  property string backlight: ""

  readonly property var nightlight: shell ? shell.firstPartyServiceFor("omarchy.nightlight") : null
  readonly property var scalePresets: ["1", "1.25", "1.6", "2", "3", "4"]

  function refresh() { stateRead.refresh() }

  function selectedScale(display) {
    var presets = MonitorModel.availableScales(scalePresets, display.width, display.height)
    var index = MonitorModel.matchingScaleIndex(presets, display.scale, display.width, display.height)
    return index >= 0 ? String(presets[index]) : String(display.scale)
  }

  // A new scale or size can leave the window, and the question with it, off the
  // screen or under the menu bar, so it shrinks to fit and moves to the middle.
  // It has the focus, as the choice was just made in it.
  function fitWindow() {
    var window = Window.window
    if (!window) return
    var width = Math.min(window.width, Screen.width - 40)
    var height = Math.min(window.height, Screen.height - 140)
    if (width !== window.width || height !== window.height)
      Hyprland.dispatch("hl.dsp.window.resize({ x = " + width + ", y = " + height + ", relative = false })")
    Hyprland.dispatch("hl.dsp.window.center()")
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

  DisplayTrial {
    id: trial
    onSettled: {
      pane.refresh()
      if (pending) pane.fitWindow()
    }
    onPendingChanged: if (pending) {
      pane.contentY = 0
      Qt.callLater(function() { if (revertButton.visible) revertButton.forceActiveFocus() })
    }
  }

  // Brightness changed elsewhere, by the keys or a script, shows here too. The
  // built-in panel's level is a file; other monitors are read again when the
  // window comes back into focus.
  CommandRead {
    command: ["omarchy-hw-display"]
    onRead: function(text) { pane.backlight = text.trim() }
  }

  FileView {
    path: pane.backlight ? "/sys/class/backlight/" + pane.backlight + "/brightness" : ""
    watchChanges: true
    printErrors: false
    onFileChanged: settle.restart()
  }

  Timer {
    id: settle
    interval: 300
    onTriggered: pane.refresh()
  }

  readonly property bool windowActive: !!Window.window && Window.window.active
  onWindowActiveChanged: if (windowActive && stateRead.loaded) settle.restart()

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

  SettingsGroup {
    visible: trial.pending || trial.failure !== ""
    note: trial.failure

    SettingsRow {
      visible: trial.pending
      label: Commons.I18n.t("settings.displays.keepQuestion")
      description: Commons.I18n.t("settings.displays.revertingIn").arg(Commons.I18n.formatNumber(trial.secondsLeft))

      Button {
        id: revertButton
        text: Commons.I18n.t("settings.displays.revert")
        bordered: true
        focusable: true
        enabled: !trial.busy
        onClicked: trial.revert()
      }

      Button {
        text: Commons.I18n.t("settings.displays.keep")
        bordered: true
        focusable: true
        enabled: !trial.busy
        onClicked: trial.keep()
      }
    }
  }

  Repeater {
    model: pane.displays

    SettingsGroup {
      id: group
      required property var modelData
      readonly property var resolutions: MonitorModel.resolutionOptions(modelData.availableModes, modelData.width, modelData.height)
      readonly property var rates: MonitorModel.refreshOptions(modelData.availableModes, modelData.width, modelData.height)
      readonly property string resolution: modelData.width + "x" + modelData.height

      // One change is tried at a time.
      enabled: !trial.pending && !trial.busy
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
            if (value !== group.resolution) trial.apply(["omarchy-hyprland-monitor-resolution", "--monitor", group.modelData.name, value])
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
          onChanged: function(value) { trial.apply(["omarchy-hyprland-monitor-resolution", "--monitor", group.modelData.name, group.resolution + "@" + value]) }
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
          onChanged: function(value) { if (value !== pane.selectedScale(group.modelData)) trial.apply(["omarchy-hyprland-monitor-scaling", "--monitor", group.modelData.name, value]) }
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
