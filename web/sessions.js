// A workout ("session") is one day's sets, grouped into exercises with their sets and reps. Same rule
// as Health Connect, Strava and the share image, and the iPhone app (Apple/Shared/Sessions.swift).

const dayKey = iso => { const d = new Date(iso); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}` }

// Newest first: [{day, start, end, minutes, sets, reps, volume, exercises: [{name, sets: [set+index]}]}]
// Each set keeps `index`, its position in the full list, so it can be edited or deleted.
export function sessions(all) {
  const by = new Map()
  all.forEach((s, index) => { const k = dayKey(s.timestamp); if (!by.has(k)) by.set(k, []); by.get(k).push({...s, index}) })
  return [...by].map(([day, list]) => {
    list.sort((a, b) => a.timestamp.localeCompare(b.timestamp))
    const ex = new Map()
    for (const s of list) { if (!ex.has(s.exercise)) ex.set(s.exercise, []); ex.get(s.exercise).push(s) }
    const t0 = Date.parse(list[0].start || list[0].timestamp), t1 = Date.parse(list.at(-1).timestamp)
    return {
      day, start: new Date(t0), end: new Date(t1),
      minutes: Math.max(1, Math.round((t1 - t0) / 60e3) + 2),
      // Warm-up sets are listed but don't count toward sets, reps or volume.
      sets: list.filter(s => !s.warmup).length, reps: list.reduce((a, s) => a + (s.warmup ? 0 : s.reps || 0), 0),
      volume: Math.round(list.reduce((a, s) => a + (s.warmup ? 0 : (s.weight_kg || 0) * (s.reps || 0)), 0)),
      exercises: [...ex].map(([name, sets]) => ({name, sets})),
    }
  }).sort((a, b) => b.day.localeCompare(a.day))
}

// This calendar week (Monday first): number of sessions, sets and kg lifted.
export function week(all, now = new Date()) {
  const monday = new Date(now); monday.setHours(0, 0, 0, 0); monday.setDate(monday.getDate() - (monday.getDay() + 6) % 7)
  const next = new Date(monday); next.setDate(next.getDate() + 7)
  const list = all.filter(s => { const t = new Date(s.timestamp); return !s.warmup && t >= monday && t < next })
  return {
    sessions: new Set(list.map(s => dayKey(s.timestamp))).size,
    sets: list.length,
    volume: Math.round(list.reduce((a, s) => a + (s.weight_kg || 0) * (s.reps || 0), 0)),
  }
}

// How hard each muscle worked in these sets, 0..1 (1 = the most-worked one). A set counts fully
// for its exercise's main muscles and half for the helpers. lookup(name) -> catalog row or null.
export function muscleLoad(list, lookup) {
  const load = {}
  for (const s of list) {
    if (s.warmup) continue
    const r = lookup(s.exercise)
    if (!r) continue
    for (const m of r.primaryMuscles || []) load[m] = (load[m] || 0) + 1
    for (const m of r.secondaryMuscles || []) load[m] = (load[m] || 0) + 0.5
  }
  const top = Math.max(0, ...Object.values(load))
  for (const m in load) load[m] = top ? load[m] / top : 0
  return load
}

// The muscle chart as text, for Strava's description and share text (Strava's API can't attach pictures):
//   Chest       ●●●●●
//   Triceps     ●●●○○
export function muscleChart(load, label, max = 5) {
  return Object.entries(load).sort((a, b) => b[1] - a[1]).slice(0, max)
    .map(([m, v]) => { const n = Math.max(1, Math.round(v * 5)); return `${label(m).padEnd(11)} ${'●'.repeat(n)}${'○'.repeat(5 - n)}` })
}
