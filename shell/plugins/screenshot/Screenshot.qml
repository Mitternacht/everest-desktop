import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "ScreenshotModel.js" as Model

// Screenshots as on a Mac. Command+Shift+3 takes every display, Command+Shift+4
// gives a crosshair and, after Space, whole windows, and Command+Shift+5 the
// toolbar. The crosshair works on a still of the screen, taken before anything
// of the picker shows, so an open menu stays in the picture; the toolbar lies
// over the live screen and takes its picture once it is off it again, after
// the timer if there is one. bin/omarchy-everest-screenshot freezes and cuts;
// the recordings are omarchy-capture-screenrecording's. Nothing here runs or is
// on the screen until a chord calls it.
Item {
  id: root
  property var shell: null

  // "" at rest; "opening" until the still or the windows are in; "picking";
  // "counting" down to a shot; "leaving" the screen before one.
  property string phase: ""
  // "selection" for the crosshair, "toolbar" for the toolbar.
  property string mode: ""
  property string tool: "selection"
  property bool toClipboard: false
  readonly property bool frozen: mode === "selection"
  readonly property bool recordsTool: tool.indexOf("record-") === 0
  // "screen", "window" or "selection", whichever is done with it.
  readonly property string target: tool.replace("record-", "")

  // One use of the picker. A reply that belongs to an earlier one is dropped.
  property string run: ""
  property var windows: []
  property real rounding: 0
  property bool recording: false
  // The display with the keyboard and the toolbar.
  property string mainScreen: ""

  property var drag: null
  property string dragScreen: ""
  property var held: ({ space: false, shift: false, option: false })
  // The toolbar's frame, { screen, x, y, w, h }.
  property var frame: null
  property bool menuOpen: false
  property int countdown: 0
  property var pending: null

  property var options: Model.defaults()
  readonly property string runtime: Quickshell.env("XDG_RUNTIME_DIR") + "/everest/screenshot"

  FileView {
    id: optionsFile
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/everest/screenshot.json"
    preload: false
    blockLoading: true
    printErrors: false
  }

  // Read on the first use, not at startup; only choose() writes them.
  property bool optionsRead: false
  function readOptions() {
    if (root.optionsRead) return
    root.options = Model.parse(optionsFile.text())
    root.optionsRead = true
  }

  function choose(name, value) {
    var next = Model.parse(JSON.stringify(root.options))
    next[name] = value
    root.options = next
    optionsFile.setText(JSON.stringify(next) + "\n")
  }

  function pickTool(name) {
    root.menuOpen = false
    root.tool = name
    if (!root.frozen) root.choose("tool", name)
  }

  // ---- What the chords call

  function take(what, to) {
    if (root.shell && root.shell.sessionLocked === true) return
    var same = root.phase !== "" && root.mode === what
    var up = root.layersUp()
    root.cancel()
    // The same chord again puts the picker away.
    if (same) return
    root.readOptions()
    root.toClipboard = to === "clipboard"
    root.run = "run-" + Date.now()
    root.mainScreen = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : Quickshell.screens[0].name
    if (what === "screen") {
      if (up > 0 && !root.options.pointer) root.pointerOut(true)
      root.clear(root.takeScreens, up)
    } else if (what === "selection") {
      root.mode = "selection"
      root.tool = "selection"
      root.phase = "opening"
      if (up > 0) root.pointerOut(true)
      root.clear(root.freeze, up)
    } else if (what === "toolbar") {
      root.mode = "toolbar"
      root.tool = root.options.tool
      root.phase = "opening"
      root.clear(root.openToolbar, up)
    }
  }

  function cancel() {
    if (root.phase !== "" && root.mode === "selection") root.forget(root.run)
    if (root.phase !== "" && root.phase !== "picking") root.pointerOut(false)
    root.rest()
  }

  function rest() {
    root.run = ""
    root.phase = ""
    root.mode = ""
    root.drag = null
    root.dragScreen = ""
    root.held = { space: false, shift: false, option: false }
    root.menuOpen = false
    root.windows = []
    root.pending = null
    root.cleared = null
  }

  function screenNames() {
    return Quickshell.screens.map(function(screen) { return screen.name })
  }

  function screenNamed(name) {
    for (var i = 0; i < Quickshell.screens.length; i++) if (Quickshell.screens[i].name === name) return Quickshell.screens[i]
    return null
  }

  function boxOf(screen) {
    return { x: screen.x, y: screen.y, w: screen.width, h: screen.height }
  }

  // Every display is a picture of its own; the clipboard holds one.
  function takeScreens() {
    var here = root.mainScreen
    var args = ["screens", "--to=" + root.place()]
    if (root.options.pointer) args.push("--pointer")
    root.ask(args.concat(root.place() === "clipboard" ? [here] : root.screenNames()), function(code, text) {
      var shots = text.trim().split("\n").map(root.read).filter(function(shot) { return !!shot })
      var mine = shots.filter(function(shot) { return shot.output === here })[0] || shots[0]
      root.pointerOut(false)
      root.taken(mine)
    })
    root.rest()
  }

  function freeze() {
    var run = root.run
    root.ask(["still", "--run=" + run].concat(root.screenNames()), function(code, text) {
      var scene = root.read(text)
      if (run !== root.run) {
        root.forget(run)
      } else if (code !== 0 || !scene) {
        root.cancel()
        root.failed()
      } else {
        root.adopt(scene)
        root.phase = "picking"
      }
    })
  }

  function openToolbar() {
    var run = root.run
    root.ask(["scene"], function(code, text) {
      if (run !== root.run) return
      root.adopt(root.read(text) || {})
      // One recording at a time: only pictures until it is stopped.
      if (root.recording) root.tool = root.target
      var screen = root.screenNamed(root.mainScreen)
      if (!screen) return root.cancel()
      var first = Model.firstFrame(root.options.remember ? root.options.frame : null, screen.name, { w: screen.width, h: screen.height })
      root.frame = { screen: screen.name, x: first.x, y: first.y, w: first.w, h: first.h }
      root.phase = "picking"
    })
  }

  onPhaseChanged: if (phase === "picking") root.pointerOut(false)

  // Neither the picker nor its timer goes on behind the lock screen.
  readonly property bool locked: !!shell && shell.sessionLocked === true
  onLockedChanged: {
    if (!locked) return
    root.cancel()
    thumbnail.menuOpen = false
  }

  // Unplugged: the display with the keyboard, without which nothing ends it.
  Connections {
    target: Quickshell
    function onScreensChanged() {
      if (root.phase !== "" && !root.screenNamed(root.mainScreen)) root.cancel()
    }
  }

  function adopt(scene) {
    root.windows = scene.windows || []
    root.rounding = Number(scene.rounding) || 0
    root.recording = scene.recording === true
  }

  function stopRecording() {
    root.cancel()
    Util.execArgv(["omarchy-capture-screenrecording", "--stop-recording"])
  }

  // ---- Clearing the screen for a picture of it

  property var cleared: null
  property int waiting: 0

  // A still shows the pointer where the compositor draws it into the screen
  // itself. A chord's keys hide it, but the layers cleared away bring it back
  // unless it is kept out before.
  function pointerOut(out) {
    Hyprland.dispatch(out ? "everest_screenshots.hide_pointer" : "everest_screenshots.show_pointer")
  }

  function layersUp() {
    return (bar.visible ? 1 : 0) + (thumbnail.visible ? 1 : 0)
      + surfaces.instances.filter(function(surface) { return surface.visible }).length
  }

  // Runs `then` once nothing of the picker is on the screen any more: `up`
  // layers were, and the compositor says when each has gone.
  function clear(then, up) {
    root.waiting = up
    root.cleared = then
    thumbnail.vanish()
    bar.vanish()
    if (root.waiting > 0) settle.restart()
    else root.proceed()
  }

  function proceed() {
    settle.stop()
    root.waiting = 0
    var then = root.cleared
    root.cleared = null
    if (then) Qt.callLater(then)
  }

  // In case the compositor never says.
  Timer { id: settle; interval: 300; onTriggered: root.proceed() }

  Connections {
    target: Hyprland
    enabled: root.waiting > 0
    function onRawEvent(event) {
      if (event && String(event.name) === "closelayer" && String(event.data).indexOf("everest-screenshot") === 0
        && --root.waiting <= 0) root.proceed()
    }
  }

  // ---- Taking what was picked

  function place() { return root.toClipboard ? "clipboard" : root.options.to }

  // `job` is { kind, screen, scale, rect, window, bare }: a selection or a
  // window is in `rect` or `window`, and `bare` leaves out a window's shadow.
  function capture(job) {
    if (root.phase !== "picking") return
    root.menuOpen = false
    job.screen = job.screen || root.mainScreen
    if (root.frozen) {
      var windows = root.windows, rounding = root.rounding, run = root.run, to = root.place()
      root.rest()
      root.cut(run, job, windows, rounding, to)
      return
    }
    if (job.kind === "selection" && root.options.remember) root.choose("frame", root.frame)
    root.pending = job
    if (root.options.delay > 0) {
      root.countdown = root.options.delay
      root.phase = "counting"
    } else {
      root.leave()
    }
  }

  function leave() {
    var up = root.layersUp()
    // After a click the pointer is still there, and takes a moment to go.
    var pictured = root.recordsTool || root.options.pointer
    if (!pictured) root.pointerOut(true)
    root.phase = "leaving"
    root.clear(pictured ? root.takePending : function() { pointerGone.restart() }, up)
  }

  Timer { id: pointerGone; interval: 520; onTriggered: if (root.phase === "leaving") root.takePending() }

  // The toolbar's button, or Return.
  function captureChosen() {
    if (root.target === "screen") root.capture({ kind: "screen", screen: root.mainScreen, scale: root.scaleOf(root.mainScreen) })
    else if (root.target === "selection" && root.frame) {
      root.capture({ kind: "selection", screen: root.frame.screen, scale: root.scaleOf(root.frame.screen),
        rect: { x: root.frame.x, y: root.frame.y, w: root.frame.w, h: root.frame.h } })
    }
  }

  function scaleOf(name) {
    var surface = surfaces.instances.filter(function(one) { return one.name === name })[0]
    return surface ? surface.scale : 1
  }

  Timer {
    interval: 1000
    repeat: true
    running: root.phase === "counting"
    onTriggered: {
      root.countdown--
      if (root.countdown <= 0) root.leave()
    }
  }

  function takePending() {
    var job = root.pending, run = root.run, to = root.place(), options = root.options
    var records = root.recordsTool
    root.rest()
    if (!job) return
    if (records) {
      root.record(job, options)
      return
    }
    var args = ["still", "--run=" + run]
    if (options.pointer) args.push("--pointer")
    root.ask(args.concat([job.screen]), function(code, text) {
      var scene = root.read(text)
      root.pointerOut(false)
      if (code !== 0 || !scene) {
        root.forget(run)
        root.failed()
        return
      }
      // Where it stands now, not where it stood when it was picked.
      // A menu bar has no id, and stays where it is.
      if (job.window && job.window.id) job.window = Model.byId(scene.windows, job.window.id) || job.window
      root.cut(run, job, scene.windows, Number(scene.rounding) || 0, to)
    })
  }

  function cut(run, job, windows, rounding, to) {
    var screen = root.screenNamed(job.screen)
    if (!screen) return root.lost(run)
    var box = root.boxOf(screen)
    var pixels = { w: Math.round(box.w * job.scale), h: Math.round(box.h * job.scale) }
    var args = ["shot", "--run=" + run, "--output=" + job.screen, "--to=" + to]
    if (job.kind === "selection") args.push("--crop=" + Model.crop(job.rect, job.scale, pixels))
    if (job.kind === "window") {
      if (windows.indexOf(job.window) < 0) windows = windows.concat([job.window])
      var plan = Model.windowPlan(windows, job.window, box)
      if (!plan.rect) return root.lost(run)
      args.push("--crop=" + Model.crop(plan.rect, job.scale, pixels), "--app=" + job.window.app)
      if (!plan.square) {
        args.push("--radius=" + Math.round(root.corner(rounding) * job.scale))
        if (!job.bare) args.push("--shadow=" + Math.round(30 * job.scale))
      }
      if (plan.contents) args.push("--window=" + plan.contents.id,
        "--window-at=" + Math.round(plan.contents.x * job.scale) + "+" + Math.round(plan.contents.y * job.scale))
    }
    root.ask(args, function(code, text) {
      root.forget(run)
      root.taken(root.read(text))
    })
  }

  // The compositor's corners are a little squarer than a circle's.
  function corner(rounding) { return rounding * 0.95 }

  function record(job, options) {
    var screen = root.screenNamed(job.screen)
    if (!screen) return
    var what = "monitor:" + job.screen
    if (job.kind !== "screen") {
      // A window's place is recorded, so what comes over it later is too.
      var rect = job.kind === "window" ? Model.onScreen(Model.boxOf(job.window.frame), root.boxOf(screen)) : job.rect
      if (!rect) return
      what = "region:" + Model.region(rect, root.boxOf(screen))
    }
    Util.execArgv(["omarchy-capture-screenrecording", "--target=" + what]
      .concat(options.microphone ? ["--with-microphone-audio"] : [])
      .concat(options.sound ? ["--with-desktop-audio"] : []))
  }

  function taken(shot) {
    if (!shot || !shot.path) root.failed()
    else if (root.options.thumbnail) thumbnail.show(shot)
  }

  // What was picked is no longer there to be cut out.
  function lost(run) {
    root.forget(run)
    root.failed()
  }

  function failed() { Util.notify(Commons.I18n.t("screenshot.failed"), "", "normal") }

  // ---- omarchy-everest-screenshot

  function read(text) {
    try { return JSON.parse(text) } catch (error) { return null }
  }

  function forget(run) {
    if (run) Quickshell.execDetached(["omarchy-everest-screenshot", "forget", run])
  }

  function ask(args, then) {
    asking.createObject(root, { command: ["omarchy-everest-screenshot"].concat(args), then: then, running: true })
  }

  Component {
    id: asking
    Process {
      id: process
      property var then: null
      property int code: -1
      stdout: StdioCollector { id: answer; waitForEnd: true }
      onExited: function(exitCode) {
        process.code = exitCode
        // The answer is all in by the next turn.
        Qt.callLater(function() {
          process.then(process.code, answer.text)
          process.destroy()
        })
      }
    }
  }

  // ---- Keys, from whichever window has the keyboard

  function key(event, pressed) {
    // Every key hides the pointer; the chord's own are let go with the picker up.
    if (!pressed && root.phase === "picking" && !root.drag) root.pointerOut(false)
    if (event.key === Qt.Key_Escape) {
      if (!pressed) return
      if (root.menuOpen) root.menuOpen = false
      else root.cancel()
    } else if (event.key === Qt.Key_Space && !event.isAutoRepeat && root.frozen) {
      if (root.drag) root.hold("space", pressed)
      else if (pressed) root.pickTool(root.tool === "window" ? "selection" : "window")
      else root.hold("space", false)
    } else if (event.key === Qt.Key_Shift && !event.isAutoRepeat) {
      root.hold("shift", pressed)
    } else if ((event.key === Qt.Key_Alt || event.key === Qt.Key_AltGr) && !event.isAutoRepeat) {
      root.hold("option", pressed)
    } else if (!pressed || root.frozen || root.phase !== "picking") {
      return
    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      root.captureChosen()
    } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
      var step = Util.readingKey(event, true) === Qt.Key_Right ? 1 : -1
      var tools = Model.tools.filter(function(tool) { return !root.recording || tool.indexOf("record-") !== 0 })
      root.pickTool(tools[(tools.indexOf(root.tool) + step + tools.length) % tools.length])
    } else {
      return
    }
    event.accepted = true
  }

  // Shift and Option count once pressed during the drag: Shift is still down
  // from the chord when it begins.
  function hold(name, down) {
    var next = { space: root.held.space, shift: root.held.shift, option: root.held.option }
    next[name] = down && (root.drag !== null || name === "option")
    root.held = next
  }

  ShellIpc {
    target: "everest.screenshot"
    // what: screen, selection or toolbar; to: clipboard, or anything else for
    // the chosen place.
    function take(what: string, to: string): void { root.take(what, to) }
    function cancel(): void { root.cancel() }
    function state(): string {
      return JSON.stringify({ phase: root.phase, mode: root.mode, tool: root.tool, frame: root.frame, windows: root.windows.length,
        countdown: root.countdown, menu: root.menuOpen, options: root.options, thumbnail: thumbnail.path })
    }
  }

  Variants {
    id: surfaces
    model: root.phase === "picking" ? Quickshell.screens : []
    delegate: PickerSurface { picker: root }
  }

  CaptureBar { id: bar; picker: root }
  Thumbnail { id: thumbnail; picker: root }
}
