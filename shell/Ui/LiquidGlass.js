.pragma library

// The motion and the material of Liquid Glass UI, ported from its TypeScript
// (components/liquid-glass: engine.ts, controls/glass/physics.ts).
// Copyright (c) 2026 Bilal Abdullah Gürşen, MIT: shaders/LICENSE.liquid-glass.
// Its numbers stand as they are; what Everest adds is marked. Springs are
// `omega` (how fast, radians a second) and `zeta` (how soon it dies: 1 does not
// run past).

var SPRINGS = {
  // A press, a glass opening into a lens, a surface landing.
  press: { omega: 16, zeta: 0.6 },
  // Under the pointer width and height bounce out of step: the glass wobbles
  // like a drop.
  hoverX: { omega: 17, zeta: 0.42 },
  hoverY: { omega: 12, zeta: 0.34 },
  // A droplet leaving the body, and melting back in.
  dropletOut: { omega: 5, zeta: 0.72 },
  dropletIn: { omega: 13, zeta: 0.7 },
  // A lens on its way to the choice just made, and one under a finger.
  slide: { omega: 14, zeta: 0.75 },
  drag: { omega: 40, zeta: 0.999 },
  // A switch's knob crossing over; a slider's thumb following its value.
  knob: { omega: 15, zeta: 0.7 },
  value: { omega: 30, zeta: 1 },
  // The bridge between a surface and the control it comes out of: while they
  // hold on, and as it thins into a thread and snaps.
  attach: { omega: 28, zeta: 1 },
  snap: { omega: 5.6, zeta: 1 },
  // Glass let go after it was pulled.
  release: { omega: 2 * Math.PI / 0.5, zeta: 0.58 }
}

// The light a press lets in: how much of it, how far it reaches at first and
// how much further it spreads (times the glass's height), and its springs. A
// small control keeps it close and lets it come up slower.
var GLOW = {
  amount: 3.55, reach: 1.65, spread: 3, hold: 0.2,
  rise: { omega: 60, zeta: 1 }, fade: { omega: 5.5, zeta: 1 }, spreading: { omega: 5, zeta: 1 },
  small: { reach: 0.7, spread: 0.7, rise: { omega: 24, zeta: 1 } }
}

// The soft white of a held press: how white on a light and on a dark desktop,
// its radius as a share of the longer side and its bounds in pixels.
var LIGHT = {
  strength: 0.3, strengthDark: 0.16, size: 0.9, sizeMin: 36, sizeMax: 180,
  rise: { omega: 2 * Math.PI / 0.24, zeta: 0.8 }, fade: { omega: 2 * Math.PI / 0.42, zeta: 1 }
}

// Glass that a held pointer pulls after itself, through a rubber band.
var PULL = {
  smallUntil: 72, smallReach: 4, smallReachPerPx: 0.15,
  reach: 3, reachPerPx: 0.04, reachMax: 10, resistance: 0.55,
  follow: 0.18, followPerPx: 5e-4,
  stretch: 0.5, stretchPerSpeed: 7e-5, smallStretchMax: 0.2, stretchMax: 0.12
}

// Its optics are made for a lens this many units tall.
var DESIGN_HEIGHT = 120

var LENS = {
  refraction: 37, restRefraction: 6, bevelWidth: 62, restBevel: 0.42,
  dispersion: 0.12, blurCenter: 0.35, blurEdge: 2.2, frostBlur: 4,
  rim: 0.55, topReflection: 0.3, inner: 0.1, caustic: 0.08,
  shadow: 0.12, shadowSoftness: 34, shadowOffset: 22,
  // Device pixels per unit of the lens its blur was chosen on.
  blurReference: 2.27
}

function clamp(value, least, most) { return Math.max(least, Math.min(most, value)) }
function lerp(a, b, t) { return a + (b - a) * t }

// One step of a damped spring, solved exactly rather than added up in fixed
// ticks, so the wobble is the same at 60 and at 120 frames a second and after
// a dropped frame. `offset` is how far the value is from its target.
function step(offset, speed, omega, zeta, seconds) {
  if (zeta > 0.9995) {
    var pull = speed + omega * offset
    var fade = Math.exp(-omega * seconds)
    return { offset: (offset + pull * seconds) * fade, speed: (speed - omega * pull * seconds) * fade }
  }
  var wd = omega * Math.sqrt(1 - zeta * zeta)
  var b = (speed + zeta * omega * offset) / wd
  var e = Math.exp(-zeta * omega * seconds)
  var cos = Math.cos(wd * seconds)
  var sin = Math.sin(wd * seconds)
  var x = (offset * cos + b * sin) * e
  return { offset: x, speed: e * wd * (b * cos - offset * sin) - zeta * omega * x }
}

// The material between a small resting pill and the big clear lens it opens
// into. `press` runs from 0 to 1, `rest` is the pill's height as a share of the
// lens's, `frost` how frosted it is at rest.
function pressedLens(press, rest, frost) {
  var pc = clamp(press, 0, 1)
  var frosted = frost * (1 - pc)
  var clear = 1 - frosted
  return {
    bevel: Math.max(lerp(rest * DESIGN_HEIGHT * LENS.restBevel, LENS.bevelWidth, pc), 2),
    refract: lerp(LENS.restRefraction, LENS.refraction, pc) * lerp(0.06, 1, clear),
    dispersion: LENS.dispersion * clear,
    blurCenter: lerp(LENS.blurCenter, LENS.frostBlur, frosted),
    blurEdge: lerp(LENS.blurEdge, LENS.frostBlur, frosted),
    frost: frosted,
    rim: LENS.rim * lerp(0.04, 1, clear),
    caustic: LENS.caustic * clear,
    inner: LENS.inner * clear,
    topReflection: LENS.topReflection * clear,
    shadow: LENS.shadow * lerp(0.55, 1, pc) * clear,
    shadowSoftness: LENS.shadowSoftness * lerp(0.6, 1, pc),
    shadowOffset: LENS.shadowOffset * lerp(0.5, 1, pc)
  }
}

// The gooey popup: a surface that swells out of its control as one body of
// glass, holds on by a neck that thins and snaps. `open` runs from 0 to 1 and
// past it, `bridge` from 1 while they hold on down to 0; `control` and `panel`
// are the two boxes, `radius` the panel's corner. Gives the panel's box and
// corner now, the bridge's softness and how wide its neck is.
var GOOEY = {
  detachAt: 0.1, neckSoftness: 50, neckPull: 11, nearEdge: 0.3,
  smallNeckSoftness: 14, smallNeckWide: 1.2, smallNeck: 0.6
}
function smooth(from, to, value) {
  var t = clamp((value - from) / (to - from), 0, 1)
  return t * t * (3 - 2 * t)
}
function gooey(open, bridge, control, panel, radius) {
  var below = panel.y + panel.height / 2 >= control.y + control.height / 2
  var dir = below ? 1 : -1
  var y = clamp(open, -0.04, 1.08)
  var t = clamp(y, 0, 1)
  var b = clamp(bridge, 0, 1.1)
  var edge = below ? control.y + control.height : control.y
  var panelNear = below ? panel.y : panel.y + panel.height
  var panelFar = below ? panel.y + panel.height : panel.y
  var near = lerp(edge - dir * 6, panelNear - dir * GOOEY.neckPull * b, smooth(0, GOOEY.nearEdge, t))
  var far = lerp(edge - dir, panelFar, y)
  var width = lerp(control.width * 0.6, panel.width, y)
  var middle = lerp(control.x + control.width / 2, panel.x + panel.width / 2, t)
  var tall = Math.max(Math.abs(far - near), 1)
  var small = 1 - smooth(2, 2.4, control.width / Math.max(control.height, 1))
  return {
    x: middle - width / 2, y: Math.min(near, far), width: width, height: tall,
    radius: Math.min(lerp(radius, radius * 1.8, b), width / 2, tall / 2),
    softness: lerp(GOOEY.neckSoftness, GOOEY.smallNeckSoftness, small) * b * smooth(0, 90, dir * (far - edge)),
    neck: Math.max(control.width * lerp(0.2, 0.6, clamp(b, 0, 1)), small * control.height * lerp(GOOEY.smallNeck, GOOEY.smallNeckWide, clamp(b, 0, 1)))
  }
}

// A scroll view's rubber band: how far something gives, pulled by `offset`,
// that never goes further than `limit`.
function rubberBand(offset, limit) {
  if (limit <= 0) return 0
  return Math.sign(offset) * limit * (1 - 1 / (PULL.resistance * Math.abs(offset) / limit + 1))
}

// How far glass this long goes along with a pull of `offset`.
function pulled(offset, longer) {
  var small = longer <= PULL.smallUntil
  return rubberBand(offset, small ? PULL.smallReach + PULL.smallReachPerPx * longer
    : Math.min(PULL.reachMax, PULL.reach + PULL.reachPerPx * longer))
}

// Everest: how much longer a lens gets from moving at `speed` (its own lengths
// a second), as a share of its length: a drop drawn along its way. It thins by
// half as much across, and never grows by more than `most`.
function stretch(speed, most) {
  var drawn = Math.abs(speed) * 0.012
  return most * drawn / (drawn + most)
}
