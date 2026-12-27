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
console.log('HRV readiness checks passed')
