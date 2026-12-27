import assert from 'node:assert/strict'
import {sessions, week, muscleLoad, muscleChart} from '../web/sessions.js'

const at = (d, h, m = 0) => new Date(2026, 11, d, h, m).toISOString()
const sets = [
  {timestamp: at(21, 18, 0), exercise: 'Bench', reps: 10, weight_kg: 60},
  {timestamp: at(21, 18, 3), exercise: 'Bench', reps: 8, weight_kg: 60},
  {timestamp: at(21, 18, 10), exercise: 'Row', reps: 12, weight_kg: 40},
  {timestamp: at(23, 7, 0), exercise: 'Squat', reps: 5, weight_kg: 100},
  {timestamp: at(28, 9, 0), exercise: 'Squat', reps: 5, weight_kg: 100},
]
const s = sessions(sets)
assert.equal(s.length, 3)
assert.equal(s[0].day, '2026-12-28')               // newest first
const mon = s.find(x => x.day === '2026-12-21')
assert.deepEqual(mon.exercises.map(e => [e.name, e.sets.length]), [['Bench', 2], ['Row', 1]])
assert.equal(mon.sets, 3); assert.equal(mon.reps, 30); assert.equal(mon.volume, 60 * 18 + 40 * 12)
assert.equal(mon.minutes, 12)
assert.equal(mon.exercises[1].sets[0].index, 2)      // points back into the full list

// Week of Mon 21 Dec, seen on Sun 27th: 2 sessions, 4 sets
assert.deepEqual(week(sets, new Date(2026, 11, 27, 12)), {sessions: 2, sets: 4, volume: 60 * 18 + 480 + 500})
assert.deepEqual(week(sets, new Date(2026, 11, 28, 12)), {sessions: 1, sets: 1, volume: 500})

const rows = {Bench: {primaryMuscles: ['chest'], secondaryMuscles: ['triceps', 'shoulders']}, Row: {primaryMuscles: ['lats'], secondaryMuscles: ['biceps']}}
const load = muscleLoad(mon.exercises.flatMap(e => e.sets), n => rows[n])
assert.equal(load.chest, 1); assert.equal(load.lats, 0.5); assert.equal(load.triceps, 0.5)
const chart = muscleChart(load, m => m[0].toUpperCase() + m.slice(1))
assert.equal(chart[0], 'Chest       ●●●●●')
assert.ok(chart.every(l => /^[A-Z].{10} [●○]{5}$/.test(l)), chart.join('\n'))
console.log('Session, week and muscle chart checks passed')
