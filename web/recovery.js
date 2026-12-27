// Estimated muscle recovery from the local log. A heuristic, not a physiological measurement:
// each set adds fatigue to its primary muscle (secondary muscles get half), scaled by effort (RPE),
// and that fatigue fades linearly over a recovery window that is longer for large muscle groups.

const WINDOW_H = {quadriceps: 72, hamstrings: 72, glutes: 72, 'lower back': 72, chest: 60, lats: 60, 'middle back': 60}
const DEFAULT_H = 48
const FULL = 4      // about four hard sets leave a muscle fully fatigued
export const READY = 80

const effort = rpe => rpe == null ? 0.75 : Math.min(1, Math.max(0.4, (rpe - 4) / 5))

export function recovery(sets, rows, now = Date.now()) {
  const byName = new Map(rows.map(r => [r.name.toLowerCase(), r]))
  const hits = []   // [muscle, load, time]
  for (const s of sets) {
    if (s.warmup) continue
    const t = Date.parse(s.timestamp)
    if (!(now - t < 7 * 864e5) || t > now) continue
    // Workouts from other apps (runs, rides…) arrive as {muscles: {primary, secondary}, load}.
    const r = s.muscles ? {primaryMuscles: s.muscles.primary, secondaryMuscles: s.muscles.secondary} : byName.get(String(s.exercise).toLowerCase())
    if (!r) continue
    const load = s.muscles ? s.load : effort(s.rpe)
    for (const m of r.primaryMuscles) hits.push([m, load, t])
    for (const m of r.secondaryMuscles) hits.push([m, load / 2, t])
  }
  const fatigueAt = (muscle, at) => hits.reduce((sum, [m, load, t]) => {
    if (m !== muscle) return sum
    const h = (at - t) / 36e5, window = WINDOW_H[m] || DEFAULT_H
    return sum + load * Math.max(0, 1 - h / window)
  }, 0)
  const pct = f => Math.round(100 * (1 - Math.min(1, f / FULL)))
  const out = {}
  for (const m of new Set(hits.map(h => h[0]))) {
    const now_pct = pct(fatigueAt(m, now))
    let readyIn = 0
    if (now_pct < READY) for (let h = 1; h <= 96; h++) if (pct(fatigueAt(m, now + h * 36e5)) >= READY) { readyIn = h; break }
    out[m] = {pct: now_pct, readyIn, last: Math.max(...hits.filter(x => x[0] === m).map(x => x[2]))}
  }
  return out   // muscles not in the map haven't been trained in 7 days: fully recovered
}
