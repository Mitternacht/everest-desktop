#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

# What LayerMaterial and LayerMaterialGroup send must be what the native
# material package parses (dev/macos/packages/hyprland-0.57): a field out of
# place, a seventeenth shape or a ";" and the compositor refuses the whole
# command, which shows as a card with no glass. Nothing here reaches a
# compositor.
run_node_test <<'JS'
const wire = requireFromRoot('shell/Ui/LayerMaterialWire.js')
const key = wire.key('omarchy-dock', 'eDP-1')
const card = { x: 35.00004, y: 49, width: 100.123456, height: 50.5, radius: 10.00006, power: 2 }

assertEqual(wire.shapeCommand(key, card, { api: 1, clip: true, glass: 'clear' }),
  'everest:material_shape omarchy-dock,eDP-1,35,49,100.1235,50.5,10.0001,2',
  'the first material package gets eight fields, geometry to four decimals')
assertEqual(wire.shapeCommand(key, card, { api: 2, clip: false, glass: 'clear' }),
  'everest:material_shape omarchy-dock,eDP-1,35,49,100.1235,50.5,10.0001,2,0',
  'API 2 adds the clip flag')
assertEqual(wire.shapeCommand(key, card, { api: 3, clip: true, glass: 'clear' }),
  'everest:material_shape omarchy-dock,eDP-1,35,49,100.1235,50.5,10.0001,2,1,clear',
  'API 3 adds the glass variant')
assertEqual(wire.shapeCommand(key, Object.assign({}, card, { width: NaN }), { api: 3 }), '',
  'a shape with a number that is not finite is never sent')
assertEqual(wire.clearCommand(key), 'everest:material_shape omarchy-dock,eDP-1,0,0,0,0,0,2',
  'clearing is the eight-field form every package reads')

const shape = (x, extra) => Object.assign({ x, y: 4, width: 60, height: 40, radius: 18, power: 2, strength: 1 }, extra)
const options = { clip: true, glass: 'clear', merge: 12.34567, strength: 0.33333, thickness: 1.2, shadow: true, pointer: 0.25 }
assertEqual(wire.groupCommand(key, options, [shape(200, { order: 1, sequence: 1, strength: 0.5556 }), shape(10.25, { sequence: 2 })]),
  'everest:material_group omarchy-dock,eDP-1,1,clear,12.3457,0.333,1.2,1,0.25|10.25,4,60,40,18,2,1|200,4,60,40,18,2,0.556',
  'a group is nine header fields, then seven per shape after a "|", strengths to three decimals')

const fold = (shapes) => wire.groupCommand(key, {}, shapes).split('|').slice(1).map(part => Number(part.split(',')[0]))
assertDeepEqual(fold([shape(1, { order: 2, sequence: 1 }), shape(2, { order: 0, sequence: 3 }), shape(3, { order: 0, sequence: 2 }), shape(4, { order: 1, sequence: 4 })]),
  [3, 2, 4, 1], 'shapes fold in ascending order, then in the order they registered')

const many = []
for (let i = 0; i < 20; i++) many.push(shape(100 + i, { order: 20 - i, sequence: i }))
assertDeepEqual(fold(many), many.slice(4).reverse().map(entry => entry.x),
  'a seventeenth shape is dropped from the end of the fold order, not of the list')

assertEqual(wire.groupCommand(key, { clip: false, glass: 'frosted', merge: 999, strength: 7, thickness: 0, shadow: false, pointer: -1 },
    [shape(0, { width: 0 }), shape(0, { height: 0.00001 }), shape(Infinity)]),
  'everest:material_group omarchy-dock,eDP-1,0,regular,256,1,0.25,0,0',
  'scalars are held to the ranges the compositor accepts, and no usable shape leaves the registered-empty form')
assertEqual(wire.groupCommand(key, {}, [shape(5, { radius: 999, power: 99, strength: 4 })]).split('|')[1], '5,4,60,40,20,16,1',
  'a pill radius, the rounding power and a shape strength are held to their ranges too')

const widest = []
for (let i = 0; i < 16; i++) widest.push({ x: -12345.67891, y: -12345.67891, width: 12345.67891, height: 12345.67891, radius: 1234.56789, power: 15.12345, strength: 0.3333, sequence: i })
const longest = wire.groupCommand(wire.key('omarchy-keyboard-card-' + 'x'.repeat(64), 'HDMI-A-1-unusually-long-name'),
  { clip: true, glass: 'regular', merge: 123.45678, strength: 0.3333, thickness: 1.3333, shadow: true, pointer: 0.3333 }, widest)
assert(longest.length <= 2048 && !longest.includes(';'), 'sixteen shapes at full precision fit the 2048 bytes the compositor reads, with no ";" for hyprctl to split on',
  `length ${longest.length}`)
JS

# A shape on its way from an origin (a bead, a tile) to its place: where its
# edges stand along the way and past the end of it, which is the whole of a
# liquid morph's geometry.
run_node_test <<'JS'
const wire = requireFromRoot('shell/Ui/LayerMaterialWire.js')
const bead = { x: 100, y: 0, width: 20, height: 20 }
const card = { x: 20, y: 0, width: 200, height: 300 }
const box = (rect) => [rect.x, rect.y, rect.width, rect.height].map(value => Math.round(value * 100) / 100)

assertDeepEqual(box(wire.grownRect(bead, card, 0, 0)), [100, 0, 20, 20], 'at 0 the shape is its origin')
assertDeepEqual(box(wire.grownRect(bead, card, 1, 1)), [20, 0, 200, 300], 'at 1 it is the rest rect')
assertDeepEqual(box(wire.grownRect(bead, card, 0.5, 0.25)), [60, 0, 110, 90], 'each axis goes by its own progress, every edge on its own line')
assertDeepEqual(box(wire.grownRect(bead, card, 1.1, 1.1)), [12, 0, 218, 328],
  'past 1 an edge runs on by a share of its own travel, so the far edge runs furthest and one that never moved stays')

const module = { x: 150, y: 50, width: 60, height: 40 }
assertDeepEqual(box(wire.grownRect(bead, module, 1.1, 1.1)), [155, 55, 64, 42], 'an edge that travels toward the rest rect carries on into it')
assertDeepEqual(box(wire.grownRect(bead, module, 1.1, 1.1, { cover: true })), [150, 50, 69, 47], 'unless the shape has to keep its place covered')

const wall = { x: 0, y: 0, width: 225, height: 1000 }
const rightAt = (grow) => { const rect = wire.grownRect(bead, card, grow, 1, { bounds: wall }); return rect.x + rect.width }
assert(rightAt(1.1) > 220 && rightAt(1.1) < 225 && rightAt(3) <= 225, 'a wall slows a run past and is never crossed', `${rightAt(1.1)} ${rightAt(3)}`)
const pinned = wire.grownRect(bead, card, 1.5, 1, { bounds: { x: 0, y: 0, width: 220, height: 1000 } })
assertEqual(pinned.x + pinned.width, 220, 'an edge that rests on the wall stays on it')

// A shape whose item a parent crops (a toast sliding under the deck's edge).
const deck = { x: 0, y: 33, width: 500, height: 300 }
assertDeepEqual(box(wire.cutRect({ x: 250, y: 15, width: 380, height: 62 }, deck)), [250, 33, 250, 44], 'a cut keeps only what shows inside the clip')
assertDeepEqual(box(wire.cutRect({ x: 250, y: 300, width: 200, height: 62 }, deck)), [250, 300, 200, 33], 'at its far edges as at its near ones')
assertEqual(wire.cutRect({ x: 250, y: -40, width: 380, height: 62 }, deck).height, 0, 'and leaves nothing of a shape wholly outside it')

const half = wire.grownRect(bead, card, 0.5, 0.5)
assertEqual(wire.grownRadius(12, 16, 0.5, half, 0), 14, 'the radius goes in a straight line')
assertEqual(wire.grownRadius(12, 16, 0.5, half, 1), 55, 'a round shape travels as the pill its rect allows')
assertEqual(wire.grownRadius(12, 16, 1, card, 1), 16, 'and has squared off when it lands')
assert(wire.grownRadius(12, 16, 0.8, half, 1) > 14.8 && wire.grownRadius(12, 16, 0.8, half, 1) < 55, 'squaring off over the last stretch')
JS

# The controls' glass. Its shaders are compiled by hand (dev/shaders/build), so
# an edit without a build would ship the old picture.
(cd "$ROOT/shell/Ui/shaders" && sha256sum --quiet -c SOURCES.sha256) >/dev/null 2>&1 ||
  fail "the shell's compiled shaders match their sources" "run dev/shaders/build and commit the .qsb files"
pass "the shell's compiled shaders match their sources"

run_node_test <<'JS'
// Shared by every control, so it is a QML library, which Node cannot load as is.
const source = require('fs').readFileSync(path.join(root, 'shell/Ui/LiquidGlass.js'), 'utf8').replace(/^\.pragma library/, '')
const liquid = new Function(`${source}; return { SPRINGS, step, gooey }`)()
const settle = (spring, seconds) => {
  let at = { offset: -1, speed: 0 }
  let most = -1
  for (let t = 0; t < 2; t += seconds) {
    at = liquid.step(at.offset, at.speed, spring.omega, spring.zeta, seconds)
    most = Math.max(most, at.offset)
  }
  return { rest: Math.abs(at.offset), past: most }
}
for (const name of ['press', 'drag', 'slide', 'knob', 'value', 'attach']) {
  const fast = settle(liquid.SPRINGS[name], 1 / 120)
  const slow = settle(liquid.SPRINGS[name], 1 / 30)
  assert(fast.rest < 0.001 && slow.rest < 0.001, `the ${name} spring comes to rest at any frame rate`, `${fast.rest} ${slow.rest}`)
  assert(Math.abs(fast.past - slow.past) < 0.02, `the ${name} spring runs as far past at 30 frames a second as at 120`, `${fast.past} ${slow.past}`)
}

// A list pouring out of the trigger above it, and out of one below it.
const trigger = { x: 0, y: 0, width: 200, height: 30 }
const list = { x: 0, y: 34, width: 200, height: 180 }
const landed = liquid.gooey(1, 0, trigger, list, 12)
assertDeepEqual([landed.x, landed.y, landed.width, landed.height, landed.radius, landed.softness].map(Math.round), [0, 34, 200, 180, 12, 0],
  'a list that has landed is where it was laid out, and lets go of its trigger')
const first = liquid.gooey(0, 1, trigger, list, 12)
assert(first.y >= 0 && first.y + first.height <= 30, 'it starts inside the trigger', JSON.stringify(first))
const above = liquid.gooey(1, 0, { x: 0, y: 200, width: 200, height: 30 }, { x: 0, y: 16, width: 200, height: 180 }, 12)
assertDeepEqual([above.y, above.height].map(Math.round), [16, 180], 'one that opens upward lands too')
JS
