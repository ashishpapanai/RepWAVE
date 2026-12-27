import assert from 'node:assert/strict'
import {history, bests, newBest, plates, nextIndex, warmKg, e1rm} from '../web/progress.js'
const s = (d, kg, reps, extra = {}) => ({timestamp: `2026-12-${d}T10:00:00Z`, exercise: 'Bench', weight_kg: kg, reps, ...extra})
const log = [s(10, 60, 8), s(10, 60, 7), s(10, 20, 10, {warmup: true}), s(14, 62.5, 6), s(14, 100, 1, {warmup: true})]

const h = history(log, 'Bench')
assert.deepEqual(h.map(x => x.day), ['2026-12-10', '2026-12-14'])
assert.equal(h[0].kg, 60); assert.equal(h[0].reps, 8); assert.equal(h[0].volume, 60 * 15)   // warm-up left out
assert.equal(bests(log, 'Bench').heaviest.weight_kg, 62.5)                               // 100 kg warm-up ignored

assert.equal(newBest(log, s(20, 65, 3)), 'heaviest Bench: 65 kg')
assert.match(newBest(log, s(20, 60, 10)), /est\. 1RM 80 kg/)
assert.equal(newBest(log, s(20, 50, 5)), '')
assert.equal(newBest(log, s(20, 70, 5, {warmup: true})), '')
assert.equal(newBest([], s(20, 60, 8)), '')                                                // first ever: no record
assert.equal(newBest([s(1, 0, 10)], s(2, 0, 12)), 'Bench: 12 reps')
// More reps at the same weight, but not a higher 1RM (capped at 12 reps)
assert.equal(newBest([s(1, 40, 13)], s(2, 40, 14)), 'Bench: 14 reps at 40 kg')

assert.deepEqual(plates(100), {plates: [25, 15], left: 0})
assert.deepEqual(plates(62.5), {plates: [20, 1.25], left: 0})
assert.deepEqual(plates(21), {plates: [], left: 0.5})
assert.deepEqual(plates(20), {plates: [], left: 0})

// Superset A+B alternates, then C
const q = [{name: 'A', sets: 2, done: 0, group: 'x'}, {name: 'B', sets: 2, done: 0, group: 'x'}, {name: 'C', sets: 1, done: 0}]
const order = []
for (let i = 0, n = 0; i >= 0 && n < 10; n++) { order.push(q[i].name); q[i].done++; i = nextIndex(q, i) }
assert.deepEqual(order, ['A', 'B', 'A', 'B', 'C'])
// Warm-ups first, then working sets
const w = [{name: 'Squat', sets: 2, done: 0, warmup: 2, warmDone: 0}]
assert.equal(nextIndex(w, 0), 0); assert.equal(warmKg(100, 0), 50); assert.equal(warmKg(100, 1), 70)
assert.ok(Math.abs(e1rm(s(1, 60, 10)) - 80) < 1e-9)
const ss = [{name: 'A', sets: 1, done: 0, warmup: 1, warmDone: 1, group: 'x'}, {name: 'B', sets: 1, done: 0, group: 'x'}]
assert.equal(nextIndex(ss, 0, true), 0)      // just finished A's warm-up: A's working set next
assert.equal(nextIndex(ss, 0, false), 1)
console.log('Progress, plates and superset checks passed')
