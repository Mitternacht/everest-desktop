// The dispatcher strings LayerMaterial and LayerMaterialGroup send to the
// native material package, where a shape stands while it grows out of its
// origin, and what is left of it where its item is cropped. Nothing else: no
// Quickshell in here, so Node can hold the format to what the compositor
// parses. Geometry is layer-local logical pixels, kept to four decimals;
// strengths and the other small scalars to three.

var SHAPE_VERB = "everest:material_shape"
var GROUP_VERB = "everest:material_group"
// The compositor folds at most this many shapes into one group.
var MAX_SHAPES = 16

function geometry(value) {
  return Number(Number(value).toFixed(4))
}

function bounded(value, min, max, fallback, digits) {
  var n = typeof value === "number" && isFinite(value) ? value : fallback
  return Number(Math.max(min, Math.min(max, n)).toFixed(digits))
}

// The registry key: one entry per layer namespace and output.
function key(layerNamespace, monitor) {
  return layerNamespace + "," + monitor
}

function glassName(glass) {
  return glass === "clear" ? "clear" : "regular"
}

// Erases the entry, in the form every material package reads.
function clearCommand(entryKey) {
  return SHAPE_VERB + " " + entryKey + ",0,0,0,0,0,2"
}

// A shape the compositor would take: finite numbers within the coordinates it
// reads, and a rect that is still there once rounded. One it refuses would
// cost the whole command.
function validShape(shape) {
  if (!shape) return false
  var values = [shape.x, shape.y, shape.width, shape.height, shape.radius, shape.power]
  for (var i = 0; i < values.length; i++) {
    if (typeof values[i] !== "number" || !isFinite(values[i])) return false
  }
  if (Math.abs(shape.x) > 32768 || Math.abs(shape.y) > 32768 || shape.width > 32768 || shape.height > 32768) return false
  return geometry(shape.width) > 0 && geometry(shape.height) > 0
}

// The single-shape form, read by every material package since the first:
// the clip flag from API 2, the glass variant from API 3. Empty for a shape
// that cannot be sent.
function shapeCommand(entryKey, shape, options) {
  if (!validShape(shape)) return ""
  var command = SHAPE_VERB + " " + entryKey + ","
    + [shape.x, shape.y, shape.width, shape.height, shape.radius, shape.power].map(geometry).join(",")
  var api = options && options.api || 0
  if (api >= 2) command += "," + (options.clip ? "1" : "0")
  if (api >= 3) command += "," + glassName(options.glass)
  return command
}

// Members in the order the compositor folds them: ascending `order`, then the
// order they registered in. The fold depends on it where three shapes meet,
// so the same members always come out the same way round.
function orderShapes(shapes) {
  var list = []
  for (var i = 0; i < (shapes || []).length; i++) {
    if (validShape(shapes[i])) list.push({ shape: shapes[i], index: i })
  }
  list.sort(function(a, b) {
    return ((a.shape.order || 0) - (b.shape.order || 0))
      || ((a.shape.sequence || 0) - (b.shape.sequence || 0))
      || (a.index - b.index)
  })
  return list.map(function(entry) { return entry.shape })
}

// The group form, API 4: a header of nine fields, then up to MAX_SHAPES shapes
// of seven, each after a "|" (hyprctl splits a batch on ";"). No shapes at all
// is "registered-empty": the layer is known and has no glass right now.
function groupCommand(entryKey, options, shapes) {
  var o = options || {}
  var command = GROUP_VERB + " " + entryKey + "," + [
    o.clip ? "1" : "0",
    glassName(o.glass),
    bounded(o.merge, 0, 256, 0, 4),
    bounded(o.strength, 0, 1, 1, 3),
    bounded(o.thickness, 0.25, 2, 1, 3),
    o.shadow === false ? "0" : "1",
    bounded(o.pointer, 0, 1, 0, 3)
  ].join(",")
  var list = orderShapes(shapes).slice(0, MAX_SHAPES)
  for (var i = 0; i < list.length; i++) {
    var shape = list[i]
    command += "|" + [
      geometry(shape.x), geometry(shape.y), geometry(shape.width), geometry(shape.height),
      geometry(Math.max(0, Math.min(shape.radius, shape.width / 2, shape.height / 2))),
      bounded(shape.power, 1, 16, 2, 4),
      bounded(shape.strength, 0, 1, 1, 3)
    ].join(",")
  }
  return command
}

// How far an edge may run past its rest place when a wall stands `room`
// beyond it: nearly all the way while the wall is far, and never through it.
function eased(past, room) {
  if (room <= 0) return 0
  var e = Math.exp(-2 * past / room)
  return room * (1 - e) / (1 + e)
}

// Where a shape that grows out of `origin` stands: on the origin at 0, on
// `rest` at 1, each edge on a straight line between the two. Past 1 the line
// carries on, so the shape swells beyond its rest place, the edges that
// travelled furthest most; below 0 it stays on the origin. The left and right
// edges are at `growX` of their way and the top and bottom at `growY`, so the
// two axes can run out of step.
//
// `options.bounds` is a rect no edge leaves on the way past: an edge with a
// wall close by slows into it. With `options.cover` the shape never uncovers
// its rest place on the way past either: an edge that came from outside it,
// and would cut into it by carrying on, stops on it.
function grownRect(origin, rest, growX, growY, options) {
  var o = options || {}
  var bounds = o.bounds && o.bounds.width > 0 && o.bounds.height > 0 ? o.bounds : null

  // `outward` is the way this edge leaves the shape: -1 for left and top.
  function edge(from, to, grow, outward, wall) {
    var t = Math.max(0, Number(grow) || 0)
    var travel = to - from
    if (t <= 1 || travel === 0) return from + travel * t
    if (travel * outward < 0) return o.cover ? to : from + travel * t
    var past = Math.abs(travel) * (t - 1)
    if (bounds) past = eased(past, (wall - to) * outward)
    return to + outward * past
  }

  var left = edge(origin.x, rest.x, growX, -1, bounds ? bounds.x : 0)
  var top = edge(origin.y, rest.y, growY, -1, bounds ? bounds.y : 0)
  var right = edge(origin.x + origin.width, rest.x + rest.width, growX, 1, bounds ? bounds.x + bounds.width : 0)
  var bottom = edge(origin.y + origin.height, rest.y + rest.height, growY, 1, bounds ? bounds.y + bounds.height : 0)
  return { x: left, y: top, width: right - left, height: bottom - top }
}

// The corner radius of a shape that stands on `rect` at `grow`: a straight
// line from the origin's radius to the rest radius, carried on past 1 like the
// edges. `roundness` (0 to 1) keeps the shape rounder than that on the way, up
// to the pill its rect allows, so it travels as a drop; it squares off over
// the last stretch and is on the line again when it lands.
function grownRadius(originRadius, restRadius, grow, rect, roundness) {
  var t = Math.max(0, Number(grow) || 0)
  var straight = Math.max(0, originRadius + (restRadius - originRadius) * t)
  var round = Math.max(0, Math.min(1, Number(roundness) || 0))
  if (round <= 0 || t >= 1) return straight
  var pill = Math.min(rect.width, rect.height) / 2
  if (pill <= straight) return straight
  var s = Math.max(0, (t - 0.55) / 0.45)
  return straight + (pill - straight) * round * (1 - s * s * (3 - 2 * s))
}

// What shows of `rect` inside `clip`, both in the same pixels: the glass of a
// shape whose item something crops, a parent with `clip` say. Nothing left is
// a rect of no size.
function cutRect(rect, clip) {
  var left = Math.max(rect.x, clip.x)
  var top = Math.max(rect.y, clip.y)
  var right = Math.min(rect.x + rect.width, clip.x + clip.width)
  var bottom = Math.min(rect.y + rect.height, clip.y + clip.height)
  return { x: left, y: top, width: Math.max(0, right - left), height: Math.max(0, bottom - top) }
}

if (typeof module !== "undefined") {
  module.exports = { SHAPE_VERB: SHAPE_VERB, GROUP_VERB: GROUP_VERB, MAX_SHAPES: MAX_SHAPES, key: key,
    clearCommand: clearCommand, validShape: validShape, shapeCommand: shapeCommand,
    orderShapes: orderShapes, groupCommand: groupCommand, grownRect: grownRect, grownRadius: grownRadius,
    cutRect: cutRect }
}
