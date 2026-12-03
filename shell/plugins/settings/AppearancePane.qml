import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "PaneModel.js" as Model

// Theme, wallpaper, window glass and motion, each through the Omarchy command
// that owns it.
SettingsPage {
  id: pane

  property var themes: []
  property var wallpapers: []
  // The background service holds what is on the desktop, however it was set.
  readonly property var background: shell ? shell.firstPartyServiceFor("omarchy.background") : null
  readonly property string currentWallpaper: background ? String(background.currentBackground || "") : ""
  property string transparency: ""

  readonly property string themeSlug: themeName.text().trim()
  readonly property string everestMode: themeSlug === "everest" ? "light" : themeSlug === "everest-dark" ? "dark" : ""
  readonly property var materials: shell && shell.shellConfig && shell.shellConfig.materials ? shell.shellConfig.materials : ({})
  readonly property bool materialSupported: Number(Quickshell.env("OMARCHY_MATERIAL_GEOMETRY_API") || 0) > 0

  function slug(name) {
    return String(name).toLowerCase().replace(/ /g, "-")
  }

  // Detached: a theme switch takes seconds, and must not be cut off by leaving
  // the pane. The theme name file reports when it has landed.
  function setTheme(name) {
    if (slug(name) !== themeSlug) Quickshell.execDetached(["omarchy-theme-set", name])
  }

  function setEdgeGlass(on) {
    shell.mutateShellConfig(function(config) {
      var next = config.materials || {}
      next.layerGeometry = on
      config.materials = next
    })
  }

  function refreshWallpapers() {
    wallpaperList.refresh()
  }

  FileView {
    id: themeName
    path: Quickshell.env("HOME") + "/.local/state/omarchy/current/theme.name"
    watchChanges: true
    printErrors: false
    blockLoading: true
    onFileChanged: reload()
    onTextChanged: pane.refreshWallpapers()
  }

  CommandRead {
    command: ["omarchy-theme-list"]
    onRead: function(text) { pane.themes = text.split("\n").filter(function(name) { return name.trim() !== "" }) }
  }

  CommandRead {
    id: wallpaperList
    command: ["bash", "-c", "state=\"$HOME/.local/state/omarchy/current\"; find -L \"$state/theme/backgrounds\" \"$HOME/.config/omarchy/backgrounds/$(<\"$state/theme.name\")\" -maxdepth 1 -type f -exec readlink -f {} + 2>/dev/null"]
    onRead: function(text) { pane.wallpapers = Model.wallpapers(text) }
  }

  CommandRead {
    id: transparencyRead
    command: ["omarchy-hyprland-window-transparency"]
    onRead: function(text) { pane.transparency = text.trim() }
  }

  // Window transparency is a Hyprland toggle, so changing it reloads the config.
  Connections {
    target: Hyprland
    function onRawEvent(event) { if (event.name === "configreloaded") transparencyRead.refresh() }
  }

  CommandQueue {
    id: queue
    onFinished: transparencyRead.refresh()
  }

  SettingsGroup {
    heading: Commons.I18n.t("settings.appearance.theme")

    SettingsRow {
      label: Commons.I18n.t("settings.appearance.mode")
      description: pane.everestMode === "" ? Commons.I18n.t("settings.appearance.modeHint") : ""

      ButtonGroup {
        options: [
          { value: "light", label: Commons.I18n.t("settings.appearance.light") },
          { value: "dark", label: Commons.I18n.t("settings.appearance.dark") }
        ]
        value: pane.everestMode
        onChanged: function(value) { pane.setTheme(value === "light" ? "Everest" : "Everest Dark") }
      }
    }

    SettingsRow {
      label: Commons.I18n.t("settings.appearance.allThemes")

      Dropdown {
        showLabel: false
        width: Style.space(220)
        value: {
          for (var i = 0; i < pane.themes.length; i++)
            if (pane.slug(pane.themes[i]) === pane.themeSlug) return pane.themes[i]
          return pane.themeSlug
        }
        options: pane.themes
        onChanged: function(value) { pane.setTheme(value) }
      }
    }

    SettingsRow {
      label: Commons.I18n.t("settings.appearance.accent")
      description: Commons.I18n.t("settings.appearance.accentHint")

      Rectangle {
        width: Style.space(20)
        height: width
        radius: width / 2
        color: Commons.Color.accent
      }
    }
  }

  SettingsGroup {
    heading: Commons.I18n.t("settings.appearance.wallpaper")

    Item {
      width: parent.width
      height: grid.implicitHeight + Style.space(24)

      Grid {
        id: grid
        x: Style.space(12)
        y: Style.space(12)
        columns: 4
        spacing: Style.space(10)
        readonly property real cell: (parent.width - x * 2 - spacing * (columns - 1)) / columns

        Repeater {
          model: pane.wallpapers

          Rectangle {
            id: tile
            required property string modelData
            // By name: the current background can point at the theme's source
            // file while the list reads its installed copy.
            readonly property bool current: modelData.split("/").pop() === pane.currentWallpaper.split("/").pop()

            width: grid.cell
            height: Math.round(width * 0.62)
            radius: Style.space(8)
            color: Util.alpha(Commons.Color.foreground, 0.08)
            border.width: current || activeFocus ? 2 : 0
            border.color: current ? Commons.Color.accent : Util.alpha(Commons.Color.foreground, 0.6)
            activeFocusOnTab: true
            Keys.onReturnPressed: queue.run(["omarchy-theme-bg-set", modelData])
            Keys.onSpacePressed: queue.run(["omarchy-theme-bg-set", modelData])

            SizedImage {
              anchors.fill: parent
              anchors.margins: 3
              crop: true
              url: Util.fileUrl(tile.modelData)
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: queue.run(["omarchy-theme-bg-set", tile.modelData])
            }
          }
        }
      }
    }

    SettingsRow {
      label: Commons.I18n.t("settings.appearance.moreWallpapers")

      Button {
        text: Commons.I18n.t("settings.choose")
        bordered: true
        focusable: true
        onClicked: Quickshell.execDetached(["omarchy-shell", "shell", "summon", "omarchy.image-picker", "{\"source\":\"backgrounds\"}"])
      }
    }
  }

  SettingsGroup {
    heading: Commons.I18n.t("settings.appearance.glass")

    SettingsRow {
      label: Commons.I18n.t("settings.appearance.windows")

      ButtonGroup {
        options: [
          { value: "opaque", label: Commons.I18n.t("settings.appearance.opaque") },
          { value: "transparent", label: Commons.I18n.t("settings.appearance.transparent") },
          { value: "glassy", label: Commons.I18n.t("settings.appearance.glassy") }
        ]
        value: pane.transparency
        onChanged: function(value) { queue.run(["omarchy-hyprland-window-transparency", value]) }
      }
    }

    SettingsRow {
      visible: pane.materialSupported
      label: Commons.I18n.t("settings.appearance.liquidGlass")
      description: Commons.I18n.t("settings.appearance.liquidGlassHint")

      SettingsSwitch {
        checked: pane.materials.layerGeometry === true
        onToggled: pane.setEdgeGlass(pane.materials.layerGeometry !== true)
      }
    }

    SettingsRow {
      label: Commons.I18n.t("settings.appearance.reduceMotion")
      description: Commons.I18n.t("settings.appearance.reduceMotionHint")

      SettingsSwitch {
        checked: Style.reduceMotion
        busy: queue.busy
        onToggled: queue.run(["omarchy-toggle-animations", Style.reduceMotion ? "on" : "off"])
      }
    }
  }
}
