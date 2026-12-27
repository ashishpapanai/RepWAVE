import assert from 'node:assert/strict'
import {readiness, daily} from '../web/hrv.js'
const now = new Date('2026-12-27T08:00:00').getTime(), D = 864e5
const hist = (fn, n = 20, from = 2) => Array.from({length: n}, (_, i) => ({time: now - (i + from) * D, value: fn(i)}))
const base = hist(i => 50 + [-5, 0, 5][i % 3])        // ~50 ms, sd ~4
assert.equal(readiness(base, [], now), null, 'needs a recent reading')
assert.equal(readiness([{time: now - 3600e3, value: 50}, ...base.slice(0, 3)], [], now), null, 'needs 5 baseline days')
const good = readiness([{time: now - 3600e3, value: 56}, ...base], [], now)
assert.equal(good.status, 'good'); assert.equal(good.factor, 1); assert.equal(good.usualHrv, 50)
const low = readiness([{time: now - 3600e3, value: 47}, ...base], [{time: now - 3600e3, value: 62}, ...hist(i => 55 + (i % 2))], now)
assert.ok(['low', 'very low'].includes(low.status), 'high resting HR lowers it: ' + low.status)
assert.equal(readiness([{time: now - 3600e3, value: 38}, ...base], [], now).status, 'very low')
assert.equal(daily([{time: now, value: 10}, {time: now + 60e3, value: 20}]).get(new Date(now).setHours(0, 0, 0, 0)), 15)
import {sleep, outsideSets} from '../web/hrv.js'
import {recovery} from '../web/recovery.js'
const night = (daysAgo, h) => { const e = new Date(now - daysAgo * D); e.setHours(7, 0, 0, 0); return {start: new Date(e - h * 36e5).toISOString(), end: e.toISOString()} }
const usual = [1, 2, 3, 4, 5].map(d => night(d, 7.5))
assert.equal(sleep(usual, now), null, 'no sleep last night')
assert.equal(sleep([night(0, 7.6), ...usual], now).status, 'normal')
assert.equal(sleep([night(0, 6.5), ...usual], now).status, 'short')
assert.equal(sleep([night(0, 4.5), ...usual], now).factor, 0.8)
// Two sources reporting the same short night must not double it.
const short = night(0, 4.5)
assert.equal(sleep([short, {...short}, ...usual], now).hours, 4.5, 'duplicate sources merged')
assert.equal(sleep([short, {...short}, ...usual], now).status, 'very short')
// Partly overlapping records count their union.
const e0 = Date.parse(short.end)
const overlap = [{start: new Date(e0 - 6 * 36e5).toISOString(), end: new Date(e0 - 2 * 36e5).toISOString()}, {start: new Date(e0 - 3 * 36e5).toISOString(), end: short.end}]
assert.equal(sleep([...overlap, ...usual], now).hours, 6)
// A real awake gap stays uncounted.
const gap = [{start: new Date(e0 - 7 * 36e5).toISOString(), end: new Date(e0 - 4 * 36e5).toISOString()}, {start: new Date(e0 - 3 * 36e5).toISOString(), end: short.end}]
assert.equal(sleep([...gap, ...usual], now).hours, 6)
// Duplicated history doesn't inflate "usual" either.
assert.equal(sleep([night(0, 7.5), ...usual, ...usual], now).usual, 7.5)
const run = outsideSets([{type: 'running', start: new Date(now - 4 * 36e5).toISOString(), end: new Date(now - 3 * 36e5).toISOString()}])
assert.equal(run[0].load, 3)
const rec = recovery(run, [], now)
assert.ok(rec.quadriceps.pct < 50 && rec.glutes.pct > rec.quadriceps.pct, 'a 1 h run tires the legs: ' + JSON.stringify(rec.quadriceps))
assert.equal(outsideSets([{type: 'yoga', start: run[0].timestamp, end: run[0].timestamp}]).length, 0)
console.log('HRV, sleep and outside-workout checks passed')
