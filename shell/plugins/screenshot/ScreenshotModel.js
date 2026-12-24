// The picker's geometry and choices, apart from the shell so that
// test/shell.d/screenshot-test.sh can hold them to what a Mac does. A
// rectangle is { x, y, w, h } in a screen's own logical pixels.

function clamp(value, low, high) {
  return Math.max(low, Math.min(high, value))
}

// ---- Dragging a selection (Command+Shift+4)

function beginDrag(x, y) {
  return { anchorX: x, anchorY: y, headX: x, headY: y, pointerX: x, pointerY: y, axis: "" }
}

// The selection a drag has made so far. Option grows it out of its middle.
function dragRect(drag, bounds, fromMiddle) {
  var left = fromMiddle ? 2 * drag.anchorX - drag.headX : drag.anchorX
  var top = fromMiddle ? 2 * drag.anchorY - drag.headY : drag.anchorY
  var x1 = clamp(Math.min(left, drag.headX), 0, bounds.w), x2 = clamp(Math.max(left, drag.headX), 0, bounds.w)
  var y1 = clamp(Math.min(top, drag.headY), 0, bounds.h), y2 = clamp(Math.max(top, drag.headY), 0, bounds.h)
  return { x: x1, y: y1, w: x2 - x1, h: y2 - y1 }
}

// The pointer went on to x, y. With Space held the selection goes along as it
// is, up to the screen's edges; with Shift held only the side the pointer first
// went for changes.
function moveDrag(drag, x, y, bounds, held) {
  var dx = x - drag.pointerX, dy = y - drag.pointerY
  var next = { anchorX: drag.anchorX, anchorY: drag.anchorY, headX: drag.headX, headY: drag.headY, pointerX: x, pointerY: y, axis: "" }
  if (held.space) {
    var rect = dragRect(drag, bounds, held.option)
    dx = clamp(dx, -rect.x, bounds.w - rect.x - rect.w)
    dy = clamp(dy, -rect.y, bounds.h - rect.y - rect.h)
    next.anchorX += dx
    next.anchorY += dy
  } else if (held.shift) {
    next.axis = drag.axis || (dx === 0 && dy === 0 ? "" : Math.abs(dx) >= Math.abs(dy) ? "x" : "y")
    if (next.axis !== "x") dx = 0
    if (next.axis !== "y") dy = 0
  }
  next.headX += dx
  next.headY += dy
  return next
}

// ---- The frame that stays (Command+Shift+5)

var smallest = 16

// What of the frame is at x, y: a corner or side such as "nw" or "e", "move"
// inside it, or "" away from it.
function handleAt(rect, x, y, reach) {
  if (!rect || x < rect.x - reach || y < rect.y - reach || x > rect.x + rect.w + reach || y > rect.y + rect.h + reach) return ""
  // A small frame keeps an inside to be moved by.
  var insideX = Math.min(reach, rect.w / 4), insideY = Math.min(reach, rect.h / 4)
  var vertical = y < rect.y + insideY ? "n" : y > rect.y + rect.h - insideY ? "s" : ""
  var horizontal = x < rect.x + insideX ? "w" : x > rect.x + rect.w - insideX ? "e" : ""
  return vertical + horizontal || "move"
}

// The frame after `handle` went dx, dy from where it stood at `rect`.
function adjust(rect, handle, dx, dy, bounds) {
  if (handle === "move") {
    return { x: clamp(rect.x + dx, 0, bounds.w - rect.w), y: clamp(rect.y + dy, 0, bounds.h - rect.h), w: rect.w, h: rect.h }
  }
  var x1 = rect.x, y1 = rect.y, x2 = rect.x + rect.w, y2 = rect.y + rect.h
  if (handle.indexOf("w") >= 0) x1 = clamp(x1 + dx, 0, x2 - smallest)
  if (handle.indexOf("e") >= 0) x2 = clamp(x2 + dx, x1 + smallest, bounds.w)
  if (handle.indexOf("n") >= 0) y1 = clamp(y1 + dy, 0, y2 - smallest)
  if (handle.indexOf("s") >= 0) y2 = clamp(y2 + dy, y1 + smallest, bounds.h)
  return { x: x1, y: y1, w: x2 - x1, h: y2 - y1 }
}

// The frame to begin with: the last one if it is to be remembered and still
// fits, else one in the middle.
function firstFrame(saved, screen, bounds) {
  var usable = saved && saved.screen === screen && saved.w >= smallest && saved.h >= smallest
    && saved.x >= 0 && saved.y >= 0 && saved.x + saved.w <= bounds.w && saved.y + saved.h <= bounds.h
  if (usable) return { x: saved.x, y: saved.y, w: saved.w, h: saved.h }
  var w = Math.round(bounds.w * 0.4), h = Math.round(bounds.h * 0.4)
  return { x: Math.round((bounds.w - w) / 2), y: Math.round((bounds.h - h) / 2), w: w, h: h }
}

// ---- Windows

function boxOf(list) {
  return { x: list[0], y: list[1], w: list[2], h: list[3] }
}

function overlap(a, b) {
  return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h
}

// The part of a rectangle on the screen, from the desktop's coordinates into
// the screen's own.
function onScreen(rect, screen) {
  var x1 = Math.max(rect.x, screen.x), y1 = Math.max(rect.y, screen.y)
  var x2 = Math.min(rect.x + rect.w, screen.x + screen.w), y2 = Math.min(rect.y + rect.h, screen.y + screen.h)
  return x2 <= x1 || y2 <= y1 ? null : { x: x1 - screen.x, y: y1 - screen.y, w: x2 - x1, h: y2 - y1 }
}

// The front window at a point of the desktop. `windows` run from back to front.
function windowAt(windows, x, y) {
  for (var i = (windows || []).length - 1; i >= 0; i--) {
    var frame = boxOf(windows[i].frame)
    if (x >= frame.x && y >= frame.y && x < frame.x + frame.w && y < frame.y + frame.h) return windows[i]
  }
  return null
}

function byId(windows, id) {
  for (var i = 0; i < (windows || []).length; i++) if (windows[i].id === id) return windows[i]
  return null
}

function coveredBox(windows, window, box) {
  for (var i = windows.indexOf(window) + 1; i < windows.length; i++) {
    if (overlap(boxOf(windows[i].frame), box)) return true
  }
  return false
}

// How to take a window: which part of the still, and with other windows over
// it, its own contents set into that. The titlebar is the compositor's drawing
// and has no copy of its own: where that is covered too, the contents go
// without it.
function windowPlan(windows, window, screen) {
  var frame = boxOf(window.frame), contents = boxOf(window.contents)
  var covered = coveredBox(windows, window, frame)
  var whole = onScreen(frame, screen)
  var plan = { rect: whole, contents: null, square: window.square === true }
  // Partly off the screen it is cut there, and only the still can say how.
  var cut = !whole || whole.w < frame.w || whole.h < frame.h
  if (!covered || cut || !window.id) return plan
  var title = { x: contents.x, y: frame.y, w: contents.w, h: contents.y - frame.y }
  var top = title.h > 0 && !coveredBox(windows, window, title) ? title.y : contents.y
  plan.rect = onScreen({ x: contents.x, y: top, w: contents.w, h: contents.y + contents.h - top }, screen)
  plan.contents = { id: window.id, x: 0, y: contents.y - top }
  return plan
}

// ---- Pixels

// A selection in the still's own pixels, for ImageMagick.
function crop(rect, scale, pixels) {
  var x1 = clamp(Math.round(rect.x * scale), 0, pixels.w - 1), y1 = clamp(Math.round(rect.y * scale), 0, pixels.h - 1)
  var x2 = clamp(Math.round((rect.x + rect.w) * scale), x1 + 1, pixels.w), y2 = clamp(Math.round((rect.y + rect.h) * scale), y1 + 1, pixels.h)
  return (x2 - x1) + "x" + (y2 - y1) + "+" + x1 + "+" + y1
}

// As the recorder takes a region: whole pixels of the desktop.
function region(rect, screen) {
  return Math.max(2, Math.round(rect.w)) + "x" + Math.max(2, Math.round(rect.h))
    + "+" + Math.round(screen.x + rect.x) + "+" + Math.round(screen.y + rect.y)
}

// ---- What the toolbar remembers

var tools = ["screen", "window", "selection", "record-screen", "record-window", "record-selection"]
var places = ["screenshots", "documents", "downloads", "clipboard"]
var delays = [0, 5, 10]

function defaults() {
  return { tool: "selection", to: "screenshots", delay: 0, thumbnail: true, remember: true, pointer: false, microphone: false, sound: false, frame: null }
}

// The choices in a saved file, with the default for whatever is missing or is
// not one of them.
function parse(text) {
  var options = defaults(), saved = null
  try { saved = JSON.parse(text || "{}") } catch (error) {}
  if (!saved || typeof saved !== "object") return options
  if (tools.indexOf(saved.tool) >= 0) options.tool = saved.tool
  if (places.indexOf(saved.to) >= 0) options.to = saved.to
  if (delays.indexOf(saved.delay) >= 0) options.delay = saved.delay
  var switches = ["thumbnail", "remember", "pointer", "microphone", "sound"]
  for (var i = 0; i < switches.length; i++) {
    if (typeof saved[switches[i]] === "boolean") options[switches[i]] = saved[switches[i]]
  }
  var frame = saved.frame
  if (frame && typeof frame.screen === "string" && [frame.x, frame.y, frame.w, frame.h].every(function(side) { return typeof side === "number" && isFinite(side) })) {
    options.frame = { screen: frame.screen, x: frame.x, y: frame.y, w: frame.w, h: frame.h }
  }
  return options
}

// ---- The thumbnail

// Which way a press on the thumbnail goes: thrown off to the right as on a
// Mac, or taken along as a file. "" until it has gone far enough to tell.
function pull(dx, dy) {
  if (Math.max(Math.abs(dx), Math.abs(dy)) < 8) return ""
  return dx > 0 && dx >= Math.abs(dy) ? "swipe" : "drag"
}

if (typeof module !== "undefined") {
  module.exports = { beginDrag: beginDrag, dragRect: dragRect, moveDrag: moveDrag, handleAt: handleAt, adjust: adjust,
    firstFrame: firstFrame, windowAt: windowAt, byId: byId, windowPlan: windowPlan, onScreen: onScreen, boxOf: boxOf, crop: crop,
    region: region, defaults: defaults, parse: parse, pull: pull }
}
