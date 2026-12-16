import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "PaneModel.js" as Model

// The Dock's shell.json settings, written through `omarchy dock` where it has a
// setter, and hot corners where that plugin is installed.
SettingsPage {
  id: pane

  readonly property var config: shell && shell.shellConfig ? shell.shellConfig : ({})
  readonly property var dock: config.dock || ({})
  readonly property var hotCorners: config.hotCorners || ({})
  readonly property bool hotCornersInstalled: {
    if (!shell || !shell.pluginRegistry) return false
    var revision = shell.pluginRegistry.registryRevision
    return !!shell.pluginRegistry.installedPlugins["everest.hot-corners"]
  }

  // Offered once the Dock itself can magnify.
  readonly property var dockService: shell ? shell.firstPartyServiceFor("omarchy.dock") : null
  readonly property bool canMagnify: !!dockService && dockService.magnification !== undefined

  readonly property var cornerRows: [
    { corner: "top-left", label: Commons.I18n.t("settings.dock.topLeft") },
    { corner: "top-right", label: Commons.I18n.t("settings.dock.topRight") },
    { corner: "bottom-left", label: Commons.I18n.t("settings.dock.bottomLeft") },
    { corner: "bottom-right", label: Commons.I18n.t("settings.dock.bottomRight") }
  ]

  readonly property var cornerActions: [
    { value: "off", label: Commons.I18n.t("settings.off") },
    { value: "mission-control", label: Commons.I18n.t("settings.dock.missionControl") },
    { value: "show-desktop", label: Commons.I18n.t("settings.dock.showDesktop") },
    { value: "notification-center", label: Commons.I18n.t("settings.dock.notificationCenter") },
    { value: "lock", label: Commons.I18n.t("settings.dock.lock") },
    { value: "screensaver", label: Commons.I18n.t("settings.dock.screensaver") }
  ]

  function setSize(value) {
    var next = Model.dockSize(pane.dock, value)
    shell.mutateShellConfig(function(copy) {
      var dock = copy.dock || {}
      for (var key in next) dock[key] = next[key]
      copy.dock = dock
    })
  }

  CommandQueue { id: queue }

  SettingsGroup {
    heading: Commons.I18n.t("settings.dock.dock")

    SettingsRow {
      label: Commons.I18n.t("settings.dock.size")

      SettingsSlider {
        minimum: 24
        maximum: 80
        step: 2
        integer: true
        value: Number(pane.dock.iconSize) || 36
        onReleased: function(value) { pane.setSize(value) }
      }
    }

    SettingsRow {
      visible: pane.canMagnify
      label: Commons.I18n.t("settings.dock.magnification")

      SettingsSwitch {
        checked: pane.dock.magnification === true
        busy: queue.busy
        onToggled: queue.run(["omarchy-dock", "magnification", pane.dock.magnification === true ? "off" : "on"])
      }
    }

    SettingsRow {
      label: Commons.I18n.t("settings.dock.position")

      ButtonGroup {
        options: [
          { value: "left", label: Commons.I18n.t("settings.dock.left") },
          { value: "bottom", label: Commons.I18n.t("settings.dock.bottom") },
          { value: "right", label: Commons.I18n.t("settings.dock.right") },
          { value: "top", label: Commons.I18n.t("settings.dock.top") }
        ]
        value: String(pane.dock.position || "bottom")
        onChanged: function(value) { queue.run(["omarchy-dock", "position", value]) }
      }
    }

    SettingsRow {
      label: Commons.I18n.t("settings.dock.visibility")
      description: Commons.I18n.t("settings.dock.visibilityHint")

      Dropdown {
        showLabel: false
        width: Style.space(220)
        value: Model.dockVisibility(pane.dock)
        options: [
          { value: "always", label: Commons.I18n.t("settings.dock.always") },
          { value: "first-app", label: Commons.I18n.t("settings.dock.firstApp") },
          { value: "hidden", label: Commons.I18n.t("settings.dock.autoHide") },
          { value: "off", label: Commons.I18n.t("settings.off") }
        ]
        onChanged: function(value) { queue.run(["omarchy-dock", "visibility", value]) }
      }
    }

    SettingsRow {
      label: Commons.I18n.t("settings.dock.background")

      ButtonGroup {
        options: [
          { value: "auto", label: Commons.I18n.t("settings.dock.backgroundAuto") },
          { value: "glassy", label: Commons.I18n.t("settings.appearance.glassy") },
          { value: "none", label: Commons.I18n.t("settings.dock.backgroundNone") }
        ]
        value: Model.dockBackground(pane.dock)
        onChanged: function(value) { queue.run(["omarchy-dock", "background", value]) }
      }
    }
  }

  SettingsGroup {
    visible: pane.hotCornersInstalled
    heading: Commons.I18n.t("settings.dock.hotCorners")

    Repeater {
      model: pane.hotCornersInstalled ? pane.cornerRows : []

      SettingsRow {
        id: cornerRow
        required property var modelData
        label: modelData.label

        Dropdown {
          showLabel: false
          width: Style.space(220)
          value: String(pane.hotCorners[cornerRow.modelData.corner] || "off")
          options: pane.cornerActions
          onChanged: function(value) { queue.run(["omarchy-hot-corners", cornerRow.modelData.corner, value]) }
        }
      }
    }
  }
}
