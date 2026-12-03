import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import "ActionsModel.js" as Model

// The shell's side of everest_actions (docs/everest-actions.md): the IPC
// target everest.actions answers the apps, Dock, panel and notification
// actions from the shell's own state, and hands window and Space actions to
// the compositor's Lua module. It runs nothing until called.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string omarchyPath: ""

  // Read on the first call, not at startup.
  FileView {
    id: catalogFile
    path: root.omarchyPath ? root.omarchyPath + "/default/everest/actions.json" : ""
    blockLoading: true
    preload: false
  }

  property var loadedCatalog: null

  function catalog() {
    if (!root.loadedCatalog) {
      try {
        root.loadedCatalog = JSON.parse(catalogFile.text())
      } catch (error) {
        console.warn("everest.actions: the action catalog could not be read: " + error)
        return { version: 1, capabilities: {}, actions: [] }
      }
    }
    return root.loadedCatalog
  }

  function lookupService(id) {
    return root.shell && typeof root.shell.serviceFor === "function" ? root.shell.serviceFor(id) : null
  }

  function dock() {
    var value = root.lookupService("omarchy.dock")
    if (!value) Model.raise("unavailable", "The Dock is not running")
    return value
  }

  function entry(id) {
    var value = DesktopEntries.byId(String(id || ""))
    if (!value) Model.raise("not_found", "No app " + id + "; apps.list names them")
    return value
  }

  // Every panel a summon can open, with whether it is open now.
  function panels() {
    var registry = root.shell ? root.shell.pluginRegistry : null
    var plugins = registry ? registry.installedPlugins : {}
    var out = []
    for (var id in plugins) {
      // A clone standing in for a first-party plugin is the user's code.
      if (!registry.isEnabled(id) || registry.resolveEnabledId(id) !== id) continue
      var inBar = typeof registry.inBar === "function" && registry.inBar(id)
      var kind = Model.openableKind(id, plugins[id].kinds, inBar, plugins[id].__isFirstParty === true)
      if (!kind) continue
      // Not every widget on the bar has a panel to open.
      var bar = root.shell.bar
      if (kind === "bar-widget" && (!bar || typeof bar.findPanelWidget !== "function" || !bar.findPanelWidget(id))) continue
      out.push({ id: id, name: String(plugins[id].name || id), kind: kind, open: root.shell.isPluginOpen(id) === true })
    }
    out.sort(function(left, right) { return left.id < right.id ? -1 : left.id > right.id ? 1 : 0 })
    return out
  }

  function openablePanel(id) {
    var list = root.panels()
    for (var i = 0; i < list.length; i++) {
      if (list[i].id === id) return list[i]
    }
    Model.raise("not_found", "No panel " + id + "; panels.list names them")
  }

  function dockItems(dock) {
    var out = []
    var items = dock.items || []
    for (var i = 0; i < items.length; i++) {
      var windows = items[i].windows || []
      out.push({
        app: items[i].key,
        pinned: items[i].pinned === true,
        windows: windows.map(function(window) { return String(window.address || "") }),
        minimized: windows.filter(function(window) { return window.minimized }).map(function(window) { return String(window.address || "") })
      })
    }
    return out
  }

  readonly property var handlers: ({
    "apps.list": function(args) {
      var library = root.shell ? root.shell.appLibrary : null
      if (!library) Model.raise("unavailable", "The app library is not loaded")
      var running = {}
      var pinned = {}
      var dock = root.lookupService("omarchy.dock")
      if (dock) {
        var items = root.dockItems(dock)
        for (var i = 0; i < items.length; i++) {
          if (items[i].windows.length > 0) running[items[i].app] = true
          if (items[i].pinned) pinned[items[i].app] = true
        }
      }
      var rows = library.sortedEntries(args.query || "")
      return rows.map(function(row) {
        var entry = row.entry
        return {
          id: String(entry.id || ""),
          name: library.entryName(entry),
          description: String(entry.genericName || entry.comment || ""),
          terminal: entry.runInTerminal === true,
          running: running[entry.id] === true,
          pinned: pinned[entry.id] === true
        }
      })
    },
    "apps.launch": function(args) {
      var value = root.entry(args.app)
      var library = root.shell ? root.shell.appLibrary : null
      if (!library) Model.raise("unavailable", "The app library is not loaded")
      library.launch(value.id, library.entryName(value))
      return { app: value.id, name: library.entryName(value) }
    },
    "dock.state": function() {
      var dock = root.dock()
      return {
        position: dock.position,
        visibility: dock.visibility,
        pinned: (dock.pinnedKeys || []).slice(),
        items: root.dockItems(dock)
      }
    },
    "dock.app_grid": function(args) {
      var dock = root.dock()
      if (args.open === false) dock.closeApps()
      else dock.openApps()
      return { open: args.open !== false }
    },
    "dock.pin": function(args) {
      var dock = root.dock()
      root.entry(args.app)
      if (!dock.isPinned(args.app)) dock.setPinned(args.app, true)
      return { pinned: (dock.pinnedKeys || []).slice() }
    },
    "dock.unpin": function(args) {
      var dock = root.dock()
      if (!dock.isPinned(args.app)) Model.raise("not_found", args.app + " is not pinned")
      dock.setPinned(args.app, false)
      return { pinned: (dock.pinnedKeys || []).slice() }
    },
    "panels.list": function() {
      return root.panels()
    },
    "panels.open": function(args) {
      root.openablePanel(args.panel)
      if (!root.shell.summon(args.panel, "{}")) Model.raise("failed", "The shell could not open " + args.panel)
      return { panel: args.panel, open: true }
    },
    "panels.close": function(args) {
      root.openablePanel(args.panel)
      root.shell.hide(args.panel)
      return { panel: args.panel, open: false }
    },
    "notifications.recent": function(args) {
      var notifications = root.lookupService("omarchy.notifications")
      if (!notifications) Model.raise("unavailable", "Notifications are not running")
      return Model.recentNotifications(notifications.liveEntries, notifications.historyEntries, args.limit)
    },
    "notifications.center": function(args) {
      var id = "everest.notification-center"
      root.openablePanel(id)
      if (args.open === false) root.shell.hide(id)
      else if (!root.shell.summon(id, "{}")) Model.raise("failed", "The Notification Center could not open")
      return { open: args.open !== false }
    },
    "notifications.clear": function(args) {
      var notifications = root.lookupService("omarchy.notifications")
      if (!notifications || typeof notifications.clearFromCenter !== "function")
        Model.raise("unavailable", "Notifications cannot be cleared")
      var cards = []
      for (var i = 0; notifications.cards && i < notifications.cards.count; i++) cards.push(notifications.cards.get(i).key)
      var keys = Model.clearTargets(notifications.liveEntries, notifications.historyEntries, cards, args)
      notifications.clearFromCenter(keys)
      return { cleared: keys.length }
    },
    "notifications.set_dnd": function(args) {
      var notifications = root.lookupService("omarchy.notifications")
      if (!notifications) Model.raise("unavailable", "Notifications are not running")
      notifications.setDoNotDisturb(args.on)
      return { dnd: notifications.doNotDisturb === true }
    }
  })

  // Window and Space actions run in the compositor. The shell has no answer to
  // give back from there, so it reports the hand-off; hyprctl repl or
  // omarchy-everest-action return the compositor's own result.
  function forward(name, args) {
    var code = "function() (everest_actions or require(\"default.hypr.everest-actions\")).run("
      + Model.luaString(name) + ", " + Model.luaString(JSON.stringify(args)) + ") end"
    Hyprland.dispatch(code)
    return { forwarded: "compositor" }
  }

  function run(name, argsJson) {
    var spec = Model.index(root.catalog())[name]
    if (!spec) return Model.failure(name, "unknown_action", "No action " + name + "; everest.actions list names them all")
    try {
      var args = Model.validate(spec, Model.parseArgs(argsJson))
      if (spec.owner === "compositor") return Model.envelope(name, root.forward(name, args))
      if (spec.owner === "host" || !root.handlers[name])
        Model.raise("host_only", name + " runs in the caller's process: use omarchy-everest-action " + name)
      return Model.envelope(name, root.handlers[name](args))
    } catch (error) {
      if (Model.isActionError(error)) return Model.failure(name, error.code, error.message)
      return Model.failure(name, "failed", String(error))
    }
  }

  ShellIpc {
    target: "everest.actions"

    function ping(): string { return "ok" }

    // The catalog: every action's name, owner, capability and arguments.
    function list(): string { return JSON.stringify(root.catalog()) }

    // Runs an action; argsJson is a JSON object ("{}" for none).
    function call(name: string, argsJson: string): string { return JSON.stringify(root.run(name, argsJson)) }
  }
}
