// Warm-up and stretch suggestions: every pick exists with its photos, and none is a catalog exercise.
import assert from 'node:assert/strict'
import {existsSync} from 'node:fs'
import {suggest, mainMuscles, PICKS} from '../web/stretches.js'
import data from '../web/stretch-data.js'
import {rows} from '../web/search.js'

const ids = new Set(data.map(r => r.image)), used = new Set()
for (const kind of ['warm', 'cool']) {
  for (const m of new Set(rows.map(r => r.primaryMuscles[0]))) assert.ok(PICKS[kind][m]?.length, `${kind}: nothing for ${m}`)
  for (const id of Object.values(PICKS[kind]).flat()) { assert.ok(ids.has(id), id); used.add(id) }
}
assert.equal(used.size, data.length, 'no unused moves shipped')
const catalog = new Set(rows.map(r => r.name))
for (const r of data) {
  assert.ok(!catalog.has(r.name), `${r.name} would mix with the catalog`)
  assert.ok(r.instructions.length && !/partner/i.test(r.instructions.join(' ')), r.name)
  for (const n of [0, 1]) assert.ok(existsSync(new URL(`../web/img/${r.image}/${n}.webp`, import.meta.url)), `${r.image}/${n}`)
}

assert.deepEqual(mainMuscles([{primaryMuscles: ['chest']}, undefined, {primaryMuscles: ['lats']}, {primaryMuscles: ['lats']}, {}]), ['lats', 'chest'])
const names = l => l.map(r => r.image)
assert.deepEqual(names(suggest('cool', ['chest', 'triceps', 'shoulders'])), ['Elbows_Back', 'Triceps_Stretch', 'Shoulder_Stretch', 'Tricep_Side_Stretch'], 'every muscle before a second round')
assert.deepEqual(names(suggest('warm', ['chest', 'middle back'])), ['Dynamic_Chest_Stretch', 'Arm_Circles', 'Dynamic_Back_Stretch'], 'no repeats')
assert.deepEqual(suggest('warm', []), [])
assert.deepEqual(suggest('cool', ['unknown']), [])
console.log('Warm-up and stretch suggestions passed')
