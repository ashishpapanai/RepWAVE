// Heart rate per set from another device (a Fitbit, Pixel Watch, Galaxy Watch... via Health Connect).
// Those devices record heart rate every few seconds during a workout; this matches the samples to
// each set's time window and keeps the average and peak. Runs on this phone only.

const SEC = 1000
const LEGACY = 75 * SEC     // sets saved before start times were recorded: assume the 75 s before saving
const SLACK = 5 * SEC       // heart rate lags the effort a little

// Time window of a set, or null when it can't be placed (typed in afterwards).
export function window(s, prev) {
  if (s.manual) return null
  const end = Date.parse(s.end || s.timestamp)
  if (!Number.isFinite(end)) return null
  let start = s.start ? Date.parse(s.start) : end - LEGACY
  // Never reach back into the previous set.
  if (!s.start && prev) start = Math.max(start, Date.parse(prev.end || prev.timestamp))
  return end - start >= 5 * SEC ? {start, end: end + SLACK} : null
}

// Sets that could get heart rate: recent, placeable and still without one.
export function wanted(sets, since) {
  const out = []
  sets.forEach((s, i) => {
    if (s.hr_avg || Date.parse(s.timestamp) < since) return
    const prev = i > 0 && sets[i - 1].timestamp.slice(0, 10) === s.timestamp.slice(0, 10) ? sets[i - 1] : null
    const w = window(s, prev)
    if (w) out.push({i, ...w})
  })
  return out
}

// One range per day so the phone reads Health Connect a few times, not once per set.
export function ranges(want) {
  const days = new Map()
  for (const w of want) {
    const d = new Date(w.start).toDateString(), r = days.get(d)
    if (!r) days.set(d, {start: w.start, end: w.end})
    else { r.start = Math.min(r.start, w.start); r.end = Math.max(r.end, w.end) }
  }
  return [...days.values()]
}

// samples: [{time, bpm}] in any order. Adds hr_avg / hr_max (and hr_source) to the matching sets;
// returns how many sets were filled. Needs at least 3 readings inside a set.
export function apply(sets, want, samples) {
  const pts = samples.map(p => [Date.parse(p.time), +p.bpm]).filter(([t, b]) => Number.isFinite(t) && b > 25 && b < 250).sort((a, b) => a[0] - b[0])
  let filled = 0
  for (const w of want) {
    let lo = 0, hi = pts.length
    while (lo < hi) { const m = (lo + hi) >> 1; if (pts[m][0] < w.start) lo = m + 1; else hi = m }
    const inside = []
    for (let k = lo; k < pts.length && pts[k][0] <= w.end; k++) inside.push(pts[k][1])
    if (inside.length < 3) continue
    const s = sets[w.i]
    s.hr_avg = Math.round(inside.reduce((a, b) => a + b, 0) / inside.length)
    s.hr_max = Math.round(Math.max(...inside))
    s.hr_source = 'health'
    filled++
  }
  return filled
}
