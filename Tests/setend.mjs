import assert from 'node:assert/strict'
import {Counter, SetEnd} from '../Zepp/page/counter.js'

// 50 Hz synthetic wrist motion (g, gravity removed). Reps: a sine on x. Returns [end time, reason, reps].
function run(segments, height = 0.3) {
  const c = new Counter(height, 0.6), e = new SetEnd()
  let t = 0
  for (const seg of segments) {
    const stop = t + seg.dur
    for (; t < stop; t += 0.02) {
      const v = seg.f(t)
      c.push(t, v[0], v[1], v[2])
      const why = e.check(t, c)
      if (why) return {t, why, reps: e.kept}
    }
  }
  return {t, why: '', reps: e.kept}
}
const reps = (period, n) => ({dur: period * n, f: t => [0.7 * Math.sin(2 * Math.PI * t / period), 0.03 * Math.sin(t * 7), 0.02]})
const still = d => ({dur: d, f: () => [0.005, 0.004, 0.003]})
const walk = d => ({dur: d, f: t => [0.04 * Math.sin(t * 9), 0.05, 0.6 * Math.sin(2 * Math.PI * t / 0.55)]})
const setup = d => ({dur: d, f: t => [0.02, 0.03 * Math.sin(t * 3), 0.01]})

// Steady 2 s reps then the arm stops: done about 4.4 s after the last rep, all 10 reps kept
let r = run([reps(2, 10), still(20)])
assert.equal(r.why, 'idle'); assert.equal(r.reps, 10)
assert.ok(r.t > 20 && r.t < 26, `idle end at ${r.t.toFixed(1)}`)

// Reps then walking away (motion on another axis): ends as well, and walking adds no reps
r = run([reps(2, 10), walk(20)])
assert.ok(r.why, 'walking off must end the set'); assert.equal(r.reps, 10)
assert.ok(r.t < 28, `different end at ${r.t.toFixed(1)}`)

// Slow 4 s reps never end the set early
r = run([reps(4, 8), still(30)])
assert.equal(r.reps, 8); assert.ok(r.t >= 32, `slow set ended early at ${r.t.toFixed(1)}`)

// Getting into position for 20 s before the first rep: the set keeps waiting
r = run([setup(20), reps(2, 5), still(20)])
assert.equal(r.reps, 5); assert.ok(r.t > 30, `ended during setup at ${r.t.toFixed(1)}`)

// A single rep then nothing: ends after 8 s
r = run([reps(2, 1), still(20)])
assert.equal(r.why, 'idle'); assert.ok(r.t >= 9 && r.t < 11, `single rep end at ${r.t.toFixed(1)}`)

// Putting the weight down after the set: late or much weaker "reps" at the end are dropped
{
  const c = new Counter(0.2, 1), e = new SetEnd()
  c.raw = true
  const peaks = [...Array.from({length: 8}, (_, i) => [1 + 2 * i, 0.7]), [17.5, 0.35], [21, 0.7]]
  let why = '', t = 0
  for (; t < 40 && !why; t += 0.02) {
    c.push(t, peaks.reduce((v, [at, size]) => v + size * Math.exp(-(((t - at) / 0.25) ** 2)), 0), 0, 1)
    why = e.check(t, c)
  }
  assert.ok(why); assert.ok(c.reps > 8, 'the stray movements do cross the threshold'); assert.equal(e.kept, 8)
}

// Within a set, small wobbles and a second jolt soon after each rep are not extra reps
{
  const c = new Counter(0.12, 1.15)
  c.raw = true
  const bumps = Array.from({length: 10}, (_, i) => [[2 + 3 * i, 0.6], ...(i > 2 ? [[2 + 3 * i + 1.5, 0.33]] : [])]).flat()
  for (let t = 0; t < 34; t += 0.02) c.push(t, bumps.reduce((v, [at, size]) => v + size * Math.exp(-(((t - at) / 0.25) ** 2)), 0), 0, 1)
  assert.equal(c.reps, 10)
}

console.log('Auto-end checks passed')
