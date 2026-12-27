// Health Connect sync: one workout per day, saved when finished, updated when sets are added.
import assert from 'node:assert/strict'
import {workouts, due} from '../web/health.js'

const at = (h, m) => new Date(2026, 11, 27, h, m).toISOString()
const sets = [
  {timestamp: at(9, 0), exercise: 'Barbell Squat', reps: 8, weight_kg: 60},
  {timestamp: at(9, 4), exercise: 'Barbell Squat', reps: 8, weight_kg: 60},
  {timestamp: at(9, 10), exercise: 'Pushups', reps: 15, weight_kg: null},
  {timestamp: new Date(2026, 11, 26, 18, 0).toISOString(), exercise: 'Pushups', reps: 12},
]
const w = workouts(sets)
assert.equal(w.length, 2)
const today = w.find(x => x.day === '2026-12-27')
assert.equal(today.version, 3); assert.equal(today.id, 'repwave-2026-12-27')
assert.match(today.notes, /Barbell Squat: 8 × 60 kg, 8 × 60 kg/)
assert.match(today.notes, /Pushups: 15\n/)
assert.equal(new Date(today.end) - new Date(at(9, 10)), 2 * 60e3)

const now = new Date(2026, 11, 27, 9, 15).getTime()
assert.deepEqual(due(sets, {}, now).map(x => x.day), ['2026-12-26'])          // today still in progress
assert.deepEqual(due(sets, {}, now, true).map(x => x.day).sort(), ['2026-12-26', '2026-12-27'])
const later = new Date(2026, 11, 27, 9, 31).getTime()
assert.deepEqual(due(sets, {'2026-12-26': 1}, later).map(x => x.day), ['2026-12-27'])
assert.deepEqual(due(sets, {'2026-12-26': 1, '2026-12-27': 3}, later), [])   // nothing new
console.log('Health Connect sync checks passed')
