// Progress: personal bests, each exercise's history, barbell plates, and superset order.
// Warm-up sets (warmup: true) never count toward bests or volume.

export const e1rm = s => (s.weight_kg || 0) * (1 + Math.min(s.reps, 12) / 30)   // Epley, capped at 12 reps
const work = (sets, name) => sets.filter(s => s.exercise === name && !s.warmup && s.reps > 0)

// Best set per day for one exercise, oldest first: [{day, e1rm, kg, reps, volume}]
export function history(sets, name) {
  const by = new Map()
  for (const s of work(sets, name)) {
    const d = s.timestamp.slice(0, 10), b = by.get(d) || {day: d, e1rm: 0, kg: 0, reps: 0, volume: 0}
    b.volume += (s.weight_kg || 0) * s.reps
    if (e1rm(s) > b.e1rm || (!s.weight_kg && s.reps > b.reps)) Object.assign(b, {e1rm: e1rm(s), kg: s.weight_kg || 0, reps: s.reps})
    by.set(d, b)
  }
  return [...by.values()].sort((a, b) => a.day.localeCompare(b.day))
}

// All-time bests for one exercise.
export function bests(sets, name) {
  const list = work(sets, name)
  if (!list.length) return null
  const max = f => list.reduce((a, s) => f(s) > f(a) ? s : a)
  return {heaviest: max(s => (s.weight_kg || 0) * 1000 + s.reps), e1rm: max(e1rm), reps: max(s => s.reps * 1000 + (s.weight_kg || 0)), volume: max(s => (s.weight_kg || 0) * s.reps)}
}

// Is `set` a new personal best compared with the earlier sets? Returns a short label or ''.
export function newBest(earlier, set) {
  if (set.warmup || !(set.reps > 0)) return ''
  const before = work(earlier, set.exercise)
  if (!before.length) return ''                                   // the first time isn't a "record"
  const kg = set.weight_kg || 0
  if (kg > 0) {
    const topKg = Math.max(...before.map(s => s.weight_kg || 0))
    if (kg > topKg) return `heaviest ${set.exercise}: ${kg} kg`
    const top = Math.max(...before.map(e1rm))
    if (e1rm(set) > top + 0.01) return `${set.exercise}: est. 1RM ${Math.round(e1rm(set))} kg`
    const atKg = before.filter(s => (s.weight_kg || 0) === kg)
    if (atKg.length && set.reps > Math.max(...atKg.map(s => s.reps))) return `${set.exercise}: ${set.reps} reps at ${kg} kg`
    return ''
  }
  return set.reps > Math.max(...before.map(s => s.reps)) ? `${set.exercise}: ${set.reps} reps` : ''
}

// Plates for each side of a barbell. Returns {plates: [25, 10, 1.25], left: unreachable remainder}.
export function plates(total, bar = 20, sizes = [25, 20, 15, 10, 5, 2.5, 1.25]) {
  let side = Math.round(((total - bar) / 2) * 100) / 100
  if (side <= 0) return {plates: [], left: 0}
  const out = []
  for (const p of sizes) while (side >= p - 1e-9) { out.push(p); side = Math.round((side - p) * 100) / 100 }
  return {plates: out, left: side}
}

// After a set of queue item i: which item comes next. Items sharing a `group` (superset) alternate:
// A1, B1, A2, B2… Warm-up sets come before an item's working sets and don't count toward `sets`.
export function nextIndex(queue, i, wasWarmup = false) {
  const q = queue[i]
  // Warm-ups, then the first working set, stay on the same exercise before a superset alternates.
  if (wasWarmup && left(q)) return i
  if (q.group) {
    const mates = queue.map((x, k) => k).filter(k => queue[k].group === q.group)
    const after = [...mates.filter(k => k > i), ...mates.filter(k => k <= i)]
    for (const k of after) if (left(queue[k])) return k
  }
  if (left(q)) return i
  const k = queue.findIndex(x => left(x))
  return k < 0 ? -1 : k
}
export const left = q => (q.done || 0) < q.sets || (q.warmDone || 0) < (q.warmup || 0)
export const isWarmup = q => (q.warmDone || 0) < (q.warmup || 0)
// Warm-up weights: about 50% then 70% (then 85%) of the working weight, rounded to 2.5 kg.
export const warmKg = (kg, n) => kg ? Math.round(kg * [0.5, 0.7, 0.85][Math.min(n, 2)] / 2.5) * 2.5 : null
