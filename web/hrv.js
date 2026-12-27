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
