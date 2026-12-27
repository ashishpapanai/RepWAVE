import assert from 'node:assert/strict'
import {window, wanted, ranges, apply} from '../web/sethr.js'

const T = Date.parse('2026-12-20T10:00:00Z'), iso = ms => new Date(ms).toISOString()
const samples = []
for (let t = T - 3600e3; t < T + 3600e3; t += 2000) samples.push({time: iso(t), bpm: 80})
// a hard set from 10:00:00 to 10:00:40 at 130-150 bpm (2 s sampling, like the Fitbit Edge)
for (let t = T; t <= T + 40e3; t += 2000) samples.find(p => p.time === iso(t)).bpm = t === T + 30e3 ? 150 : 130

// Set with a recorded start and end
let sets = [{timestamp: iso(T + 40e3), start: iso(T), end: iso(T + 40e3), exercise: 'Curl', reps: 10}]
let want = wanted(sets, T - 86400e3)
assert.equal(want.length, 1)
assert.equal(apply(sets, want, samples), 1)
assert.equal(sets[0].hr_max, 150)
assert.ok(sets[0].hr_avg === 127, `avg ${sets[0].hr_avg}`)   // includes the 5 s slack at 80

// Already has heart rate (from a watch): left alone
assert.equal(wanted(sets, 0).length, 0)

// Typed in afterwards: never matched
assert.equal(window({timestamp: iso(T), manual: true}), null)

// Older set without a start: the 75 s before saving, but not before the previous set
const prev = {timestamp: iso(T - 30e3)}
const w = window({timestamp: iso(T + 40e3)}, prev)
assert.equal(w.start, T - 30e3)
assert.equal(window({timestamp: iso(T + 40e3)}, null).start, T + 40e3 - 75e3)

// No readings for the time (band not worn): nothing filled
sets = [{timestamp: iso(T + 86400e3 * 2), start: iso(T + 86400e3 * 2 - 40e3), exercise: 'Row', reps: 8}]
assert.equal(apply(sets, wanted(sets, 0), samples), 0)
assert.equal(sets[0].hr_avg, undefined)

// Old sets outside the look-back are skipped
assert.equal(wanted([{timestamp: iso(T), start: iso(T - 40e3)}], T + 1).length, 0)

// One read per day
const many = [0, 1, 2].map(k => ({timestamp: iso(T + k * 300e3), start: iso(T + k * 300e3 - 40e3)}))
  .concat([{timestamp: iso(T + 86400e3), start: iso(T + 86400e3 - 40e3)}])
assert.equal(ranges(wanted(many, 0)).length, 2)

// Bad samples ignored
sets = [{timestamp: iso(T + 40e3), start: iso(T)}]
apply(sets, wanted(sets, 0), [{time: iso(T + 1e3), bpm: 0}, {time: 'x', bpm: 120}, ...samples])
assert.equal(sets[0].hr_max, 150)

console.log('Per-set heart rate checks passed')
