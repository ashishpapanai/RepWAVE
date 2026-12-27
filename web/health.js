// Android app: saves each workout to Health Connect, where apps such as Strava or Google Fit can
// pick it up if you allow them. A workout is the sets of one day; it's saved once it looks finished
// (20 minutes without a new set, or the planned session is done) and updated if more sets follow.
export const IDLE_MIN = 20

const dayKey = iso => { const d = new Date(iso); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}` }

export function workouts(sets) {
  const by = new Map()
  for (const s of sets) {
    const k = dayKey(s.timestamp)
    by.set(k, [...(by.get(k) || []), s])
  }
  return [...by].map(([day, list]) => {
    list.sort((a, b) => a.timestamp.localeCompare(b.timestamp))
    const names = [...new Set(list.map(s => s.exercise))]
    const lines = names.map(n => {
      const l = list.filter(s => s.exercise === n)
      return `${n}: ${l.map(s => s.reps + (s.weight_kg ? ` × ${s.weight_kg} kg` : '')).join(', ')}`
    })
    const start = new Date(list[0].timestamp), last = new Date(list.at(-1).timestamp)
    return {
      id: 'repwave-' + day, day, version: list.length, last,
      start: start.toISOString(), end: new Date(last.getTime() + 2 * 60e3).toISOString(),
      title: `Strength training · ${list.length} set${list.length === 1 ? '' : 's'}`,
      notes: lines.join('\n') + '\nLogged with RepWave',
    }
  })
}

// Workouts to save now: changed since the last save and finished (or `force`).
export function due(sets, saved, now = Date.now(), force = false) {
  return workouts(sets).filter(w => (saved[w.day] || 0) < w.version && (force || now - w.last.getTime() >= IDLE_MIN * 60e3)
    && now - w.last.getTime() < 14 * 864e5)
}
