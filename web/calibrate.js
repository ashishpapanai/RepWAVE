// Personal rep-counter tuning. Each saved sensor set keeps its motion recording and the rep count
// the person confirmed. Replaying the last few recordings of an exercise through the same counter
// with other settings finds the threshold and cooldown that would have counted them right.
// Recordings stay in this browser and are never uploaded.
import {Counter} from '../Zepp/page/counter.js'

export const KEEP = 5                 // recordings per exercise
const MAX_TOTAL = 40                  // across all exercises, oldest dropped first
const MAX_SAMPLES = 6000              // about 100 s at 60 Hz
const KEY = 'repwave.calib'

export function count(samples, th, cd, raw) {
  const c = new Counter(th, cd); c.raw = raw
  for (let i = 0; i < samples.length; i += 4) c.push(samples[i], samples[i + 1], samples[i + 2], samples[i + 3])
  return c.reps
}

// Search a grid for the settings with the smallest total miscount. Ties go to the settings closest
// to the exercise's defaults, so one odd set doesn't swing them far.
export function fit(recs, defaults) {
  if (!recs.length) return null
  const miss = (th, cd, limit = Infinity) => {
    let err = 0
    for (const r of recs) { err += Math.abs(count(r.samples, th, cd, r.raw) - r.truth); if (err > limit) break }
    return err
  }
  let best = null
  const consider = (th, cd) => {
    if (th < 0.05 || th > 0.8 || cd < 0.3 || cd > 2) return
    th = +th.toFixed(2); cd = +cd.toFixed(2)
    const err = miss(th, cd, best ? best.err : Infinity)
    const dist = Math.abs(th - defaults.th) / 0.75 + Math.abs(cd - defaults.cd) / 1.7
    if (!best || err < best.err || (err === best.err && dist < best.dist)) best = {th, cd, err, dist}
  }
  consider(defaults.th, defaults.cd)
  // Coarse grid over the whole range, then a fine grid around the best point.
  for (let th = 0.05; th <= 0.8; th += 0.04) for (let cd = 0.3; cd <= 2; cd += 0.15) consider(th, cd)
  const c = {...best}
  for (let th = c.th - 0.04; th <= c.th + 0.04 + 1e-9; th += 0.01) for (let cd = c.cd - 0.15; cd <= c.cd + 0.15 + 1e-9; cd += 0.05) consider(th, cd)
  return {th: best.th, cd: best.cd, err: best.err, before: miss(defaults.th, defaults.cd), sets: recs.length}
}

export function makeCalibration(store) {
  const all = () => { try { return JSON.parse(store.getItem(KEY)) || {} } catch { return {} } }
  const save = data => { try { store.setItem(KEY, JSON.stringify(data)); return true } catch { return false } }
  return {
    recordings: name => all()[name] || [],
    // Keep a recording with the confirmed count. Samples are [t, x, y, z, t, x, y, z, ...] in seconds and g.
    add(name, samples, truth, raw) {
      if (!(truth >= 1) || samples.length < 40) return false
      const s = samples.slice(-MAX_SAMPLES * 4).map(v => Math.round(v * 1000) / 1000)
      const data = all()
      data[name] = [...(data[name] || []), {samples: s, truth, raw, at: Date.now()}].slice(-KEEP)
      // Trim the oldest recordings overall until it fits.
      for (;;) {
        const flat = Object.entries(data).flatMap(([n, l]) => l.map(r => [n, r.at]))
        if (flat.length <= MAX_TOTAL && save(data)) return true
        if (!flat.length) return false
        const [n, at] = flat.sort((a, b) => a[1] - b[1])[0]
        data[n] = data[n].filter(r => r.at !== at); if (!data[n].length) delete data[n]
      }
    },
    forget(name) { const data = all(); delete data[name]; save(data) },
  }
}
