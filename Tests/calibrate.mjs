// Calibration: a curl-like signal with two jolts per rep double counts at the defaults,
// and fitting on the confirmed counts fixes it, also on a new set it hasn't seen.
import assert from 'node:assert/strict'
import {count, fit, makeCalibration, KEEP} from '../web/calibrate.js'

// Linear acceleration (gravity removed) on one axis: a strong jolt lifting, a weaker one lowering.
function curlSet(reps, period, seed = 1) {
  let r = seed; const rand = () => ((r = (r * 16807) % 2147483647) / 2147483647 - 0.5)
  const out = [], hz = 60
  for (let i = 0; i < (reps * period + 2) * hz; i++) {
    const t = i / hz, ph = ((t - 1) / period) % 1
    let a = 0
    if (t > 1 && t < 1 + reps * period) a = 0.45 * Math.exp(-(((ph - 0.12) / 0.06) ** 2)) + 0.3 * Math.exp(-(((ph - 0.62) / 0.06) ** 2))
    out.push(t, a + rand() * 0.04, rand() * 0.04, rand() * 0.04)
  }
  return out
}
const defaults = {th: 0.25, cd: 0.9}
const sets = [curlSet(8, 2.6, 1), curlSet(10, 2.4, 2), curlSet(12, 2.8, 3)]
const truths = [8, 10, 12]
const before = sets.map(s => count(s, defaults.th, defaults.cd, false))
assert.ok(before.reduce((a, b) => a + b) >= 1.4 * 30, 'defaults over count: ' + before)

const t0 = performance.now()
const f = fit(sets.map((s, i) => ({samples: s, truth: truths[i], raw: false})), defaults)
const ms = performance.now() - t0
assert.equal(f.err, 0, JSON.stringify(f))
assert.ok(f.before > 10)
const unseen = curlSet(9, 2.5, 7)
assert.equal(count(unseen, f.th, f.cd, false), 9, 'generalises to a new set')
assert.ok(ms < 3000, `fit took ${ms} ms`)

// Storage keeps only the latest recordings per exercise.
const m = new Map(), store = {getItem: k => m.get(k) ?? null, setItem: (k, v) => m.set(k, v)}
const cal = makeCalibration(store)
for (let i = 0; i < KEEP + 2; i++) assert.ok(cal.add('Curl', curlSet(5, 2.5, i + 1), 5, false))
assert.equal(cal.recordings('Curl').length, KEEP)
assert.equal(cal.add('Curl', [0, 0, 0, 0], 5, false), false)   // too short
cal.forget('Curl'); assert.equal(cal.recordings('Curl').length, 0)
console.log(`Calibration checks passed (fit in ${Math.round(ms)} ms, th ${f.th} g, cooldown ${f.cd} s)`)
