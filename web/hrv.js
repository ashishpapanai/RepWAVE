// Readiness from your own heart data: HRV and resting heart rate compared with your personal
// baseline (the previous 30 days). Higher HRV and lower resting heart rate than usual suggest
// you've recovered; the reverse suggests stress, poor sleep, illness or hard training.
// It only ever compares you with yourself, so different watches (SDNN on Apple, RMSSD on
// Health Connect) both work. General wellness guidance, not a medical measurement.

const DAY = 864e5
const mean = a => a.reduce((x, y) => x + y, 0) / a.length
const sd = a => { const m = mean(a); return Math.sqrt(mean(a.map(v => (v - m) ** 2))) || 1 }

/** Readings [{time: ISO or ms, value}] → one average per local day: Map(dayKey → value). */
export function daily(readings) {
  const days = new Map()
  for (const r of readings) {
    const d = new Date(typeof r.time === 'number' ? r.time : Date.parse(r.time)); d.setHours(0, 0, 0, 0)
    const k = d.getTime(); days.set(k, [...(days.get(k) || []), r.value])
  }
  return new Map([...days].map(([k, v]) => [k, mean(v)]))
}

/**
 * @returns null without enough history (needs a reading in the last 36 h and 5+ earlier days), else
 *   {status: 'good'|'normal'|'low'|'very low', factor, hrv, usualHrv, rhr?, usualRhr?, score}
 *   where factor (0.7–1) scales the muscle readiness on Home.
 */
export function readiness(hrvReadings, rhrReadings = [], now = Date.now()) {
  const today = new Date(now); today.setHours(0, 0, 0, 0)
  const split = (readings) => {
    const days = daily(readings), latest = [...days].filter(([k]) => k >= today - DAY && k <= now).sort((a, b) => b[0] - a[0])[0]
    const base = [...days].filter(([k]) => k < (latest?.[0] ?? today) && k >= today - 31 * DAY).map(([, v]) => v)
    return latest && base.length >= 5 ? {now: latest[1], base} : null
  }
  const h = split(hrvReadings)
  if (!h) return null
  const r = split(rhrReadings)
  const zHrv = (h.now - mean(h.base)) / sd(h.base)
  const zRhr = r ? (r.now - mean(r.base)) / sd(r.base) : 0
  const score = zHrv - 0.5 * zRhr
  const status = score >= 0.5 ? 'good' : score >= -0.75 ? 'normal' : score >= -1.5 ? 'low' : 'very low'
  return {
    status, score: Math.round(score * 100) / 100,
    factor: {good: 1, normal: 1, low: 0.85, 'very low': 0.7}[status],
    hrv: Math.round(h.now), usualHrv: Math.round(mean(h.base)),
    ...(r ? {rhr: Math.round(r.now), usualRhr: Math.round(mean(r.base))} : {}),
  }
}

export const advice = {
  good: 'Your heart says you’ve recovered well. A good day to push.',
  normal: 'Within your usual range. Train as planned.',
  low: 'Lower than usual. Keep it moderate, or go a little lighter.',
  'very low': 'Well below your usual. Consider an easy day, mobility or rest.',
}

// ---------- sleep ----------
/**
 * Sleep segments [{start, end}] (asleep time only) → last night vs your usual.
 * A night belongs to the day it ends on. Needs last night and 3+ earlier nights for "usual".
 * @returns null or {hours, usual, factor, status: 'rested'|'normal'|'short'|'very short'}
 */
export function sleep(segments, now = Date.now()) {
  // Merge overlapping segments first: a phone and a watch (or two apps) often record the same
  // night, and adding both would double it. Real awake gaps between segments stay uncounted.
  const spans = segments.map(s => [Date.parse(s.start), Date.parse(s.end)]).filter(([a, b]) => b > a).sort((x, y) => x[0] - y[0])
  const merged = []
  for (const [a, b] of spans) {
    const last = merged.at(-1)
    if (last && a <= last[1]) last[1] = Math.max(last[1], b)
    else merged.push([a, b])
  }
  const nights = new Map()
  for (const [a, b] of merged) {
    const d = new Date(b); d.setHours(0, 0, 0, 0)
    nights.set(d.getTime(), (nights.get(d.getTime()) || 0) + (b - a) / 36e5)
  }
  const today = new Date(now); today.setHours(0, 0, 0, 0)
  const last = nights.get(today.getTime())
  if (last == null) return null
  const before = [...nights].filter(([k]) => k < today.getTime() && k >= today - 31 * DAY).map(([, v]) => v)
  const usual = before.length >= 3 ? mean(before) : 7.5
  const short = usual - last
  const status = last < 5 || short > 1.5 ? 'very short' : last < 6 || short > 0.75 ? 'short' : last >= usual + 0.5 ? 'rested' : 'normal'
  return {hours: Math.round(last * 10) / 10, usual: Math.round(usual * 10) / 10, status,
    factor: {rested: 1, normal: 1, short: 0.9, 'very short': 0.8}[status]}
}

// ---------- workouts from other apps ----------
// Runs, rides, swims and other workouts recorded by other apps also tire muscles. Each is turned
// into "sets" for the muscles it works (about one hard set per 20 minutes, less for easy activity)
// so the recovery model counts them.
const ACTIVITY = {
  running: [['quadriceps', 'hamstrings', 'calves'], ['glutes'], 1],
  hiking: [['quadriceps', 'calves'], ['glutes', 'hamstrings'], 0.6],
  walking: [['calves'], ['quadriceps', 'glutes'], 0.25],
  cycling: [['quadriceps'], ['hamstrings', 'glutes', 'calves'], 0.8],
  swimming: [['lats', 'shoulders'], ['triceps', 'chest', 'middle back'], 0.8],
  rowing: [['lats', 'middle back', 'quadriceps'], ['biceps', 'hamstrings', 'glutes'], 0.9],
  hiit: [['quadriceps'], ['glutes', 'shoulders', 'abdominals', 'calves'], 1],
  strength: [[], ['chest', 'lats', 'shoulders', 'quadriceps', 'hamstrings', 'glutes'], 1],
  sports: [['quadriceps', 'calves'], ['hamstrings', 'glutes', 'shoulders'], 0.8],
}
export const ACTIVITY_NAME = {running: 'Run', hiking: 'Hike', walking: 'Walk', cycling: 'Ride', swimming: 'Swim', rowing: 'Row', hiit: 'HIIT', strength: 'Strength', sports: 'Sport'}

/** Workouts [{start, end, type}] → pseudo sets the recovery model understands. */
export function outsideSets(workouts) {
  const out = []
  for (const w of workouts) {
    const a = ACTIVITY[w.type]; if (!a) continue
    const minutes = (Date.parse(w.end) - Date.parse(w.start)) / 60e3
    const n = Math.min(4, Math.round(minutes / 20 * a[2] * 2) / 2)
    if (!(n > 0)) continue
    out.push({timestamp: new Date(Date.parse(w.end)).toISOString(), muscles: {primary: a[0], secondary: a[1]}, load: n, outside: w.type})
  }
  return out
}
