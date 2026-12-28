// What a Strava post says: same rules as the iPhone app (stravaTitle and stravaText in Apple/Phone/Sessions.swift).
import {listed} from './card.js'

const GROUP = {lats: 'Back', 'middle back': 'Back', 'lower back': 'Back', traps: 'Back', quadriceps: 'Legs', hamstrings: 'Legs',
  glutes: 'Legs', calves: 'Legs', adductors: 'Legs', abductors: 'Legs'}

/** Main muscle groups, most-worked first: at most three, for a title. load: {muscle: 0..1} */
export function topMuscles(load, label) {
  const best = {}
  for (const [m, v] of Object.entries(load)) if (v >= 0.5) { const g = GROUP[m] || label(m); best[g] = Math.max(best[g] || 0, v) }
  return Object.entries(best).sort((a, b) => b[1] - a[1] || (a[0] < b[0] ? -1 : 1)).slice(0, 3).map(([g]) => g)
}

/** "Wednesday Afternoon: Chest, Shoulders & Triceps" */
export function title(w, muscles) {
  const hour = w.start.getHours()
  const when = w.start.toLocaleDateString('en', {weekday: 'long'}) + (hour < 12 ? ' Morning' : hour < 17 ? ' Afternoon' : ' Evening')
  return muscles.length ? `${when}: ${listed(muscles)}` : `${when} Strength`
}

/** Totals, then every exercise set by set. w comes from sessions(); kcal is an estimate. */
export function text(w, muscles, kcal) {
  const all = w.exercises.flatMap(e => e.sets), beats = all.map(s => s.hr_avg).filter(Boolean), top = []
  if (w.volume) top.push(`TVL: ${w.volume.toLocaleString()} kg`)
  top.push('Duration: ' + (w.minutes >= 60 ? `${Math.floor(w.minutes / 60)}h ${w.minutes % 60}m` : `${w.minutes}m`))
  if (kcal) top.push(`Calories: ~${kcal}`)
  if (beats.length) top.push(`Heart rate: avg ${Math.round(beats.reduce((a, b) => a + b, 0) / beats.length)}, max ${Math.round(Math.max(...beats, ...all.map(s => s.hr_max || 0)))} bpm`)
  top.push(`Exercises: ${w.exercises.length}`)
  if (muscles.length) top.push('Muscles: ' + muscles.join(', '))
  const list = w.exercises.map(e => {
    let n = 0
    return [e.name, ...e.sets.map(s => (s.warmup ? 'Warm-up' : `Set ${++n}`) + `: ${s.reps} reps` + (s.weight_kg > 0 ? ` x ${s.weight_kg.toLocaleString()} kg` : ''))].join('\n')
  })
  return [top.join('\n'), ...list, 'Tracked with RepWave'].join('\n\n')
}

/** 3.5 MET: resistance training, several exercises, 8-15 reps (Compendium of Physical Activities). */
export const calories = (minutes, bodyweight) => bodyweight > 0 ? Math.round(3.5 * bodyweight * minutes / 60) : null

/** Which workouts are on Strava, by day (kept on this phone): {day: {id, done, skip}}. */
export function postLog(store, key = 'repwave.posts') {
  const read = () => { try { return JSON.parse(store.getItem(key)) || {} } catch { return {} } }
  const change = (day, v) => { const all = read(); all[day] = {...all[day], ...v}; try { store.setItem(key, JSON.stringify(all)) } catch {} }
  return {
    posted: day => read()[day]?.id || null,
    save: (day, id) => change(day, {id: id || null, done: false}),
    /** Title, text and picture are on Strava too, not only the file. */
    finish: day => change(day, {done: true}),
    /** Strava already had something at that time (another app's copy): left alone by "Post all". */
    skip: day => change(day, {skip: true}),
    waiting: day => { const p = read()[day]; return !p?.done && !p?.skip },
  }
}
