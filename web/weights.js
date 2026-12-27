// Smart weights: a starting weight for any catalog exercise from five answers, then progression
// from what you actually logged. General guidance for healthy adults, not medical advice.
//
// Start: estimate a one-rep max (1RM) as a fraction of body weight for the movement pattern,
// scaled by experience and sex, then pick a weight you could lift for the target reps with about
// two reps in reserve, minus 10% for a first session, rounded down to the plates you have.
// Progress ("double progression"): work inside a rep range; when every set reaches the top of the
// range without being near failure, go up one step; if you fall below the range or hit failure,
// come down; otherwise keep the weight and add reps.

export const GOALS = {
  strength: {label: 'Get stronger', range: [4, 6], rest: 150},
  muscle: {label: 'Build muscle', range: [8, 12], rest: 90},
  endurance: {label: 'Tone and endurance', range: [12, 20], rest: 60},
}
export const LEVELS = {new: 0.55, some: 0.8, experienced: 1}

// 1RM as a multiple of body weight for an intermediate man, on a barbell or machine stack.
const PATTERNS = [
  ['hinge', /romanian|stiff.?leg|hip thrust|glute bridge|pull.?through|good morning/i, 1.2, 'lower'],
  ['deadlift', /deadlift|rack pull/i, 1.5, 'lower'],
  ['legpress', /leg press|hack squat/i, 2.0, 'lower'],
  ['squat', /squat/i, 1.25, 'lower'],
  ['lunge', /lunge|split|step.?up/i, 0.6, 'lower'],
  ['legext', /leg extension|leg curl|hamstring curl/i, 0.6, 'lower'],
  ['calf', /calf/i, 1.0, 'lower'],
  ['overhead', /shoulder press|overhead press|military|arnold|push press|standing.*press|seated.*(dumbbell|barbell) press$/i, 0.6, 'upper'],
  ['bench', /bench press|chest press|floor press|incline.*press|decline.*press|dumbbell press/i, 1.0, 'upper'],
  ['row', /row/i, 0.8, 'upper'],
  ['pulldown', /pulldown|pull-down|pullover/i, 0.8, 'upper'],
  ['fly', /fly|flye|crossover|pec deck/i, 0.35, 'upper'],
  ['raise', /raise|rear delt|face pull/i, 0.18, 'upper'],
  ['curl', /curl/i, 0.4, 'upper'],
  ['triceps', /tricep|extension|pushdown|kickback|skull|dip/i, 0.4, 'upper'],
  ['shrug', /shrug/i, 1.2, 'upper'],
]
const SEX = {female: {upper: 0.6, lower: 0.75}, male: {upper: 1, lower: 1}, other: {upper: 0.8, lower: 0.87}}

export function pattern(row) {
  for (const [name, re, ratio, half] of PATTERNS) if (re.test(row.name)) return {name, ratio, half}
  const lower = ['quadriceps', 'hamstrings', 'glutes', 'calves', 'adductors', 'abductors'].includes(row.primaryMuscles?.[0])
  return {name: 'other', ratio: lower ? 0.6 : 0.3, half: lower ? 'lower' : 'upper'}
}

// Weight lifted for `reps` with `rir` reps in reserve, from a 1RM (Epley).
const forReps = (orm, reps, rir = 2) => orm / (1 + (reps + rir) / 30)

const loaded = row => !['body only', 'bands', 'other', 'foam roll', 'medicine ball', 'exercise ball'].includes(row.equipment)
const perHand = row => ['dumbbell', 'kettlebells'].includes(row.equipment)
// Smallest sensible jump: dumbbells go per hand, barbells add a plate each side.
const stepFor = (row, profile) => perHand(row) ? Math.max(1, profile.step) : row.equipment === 'barbell' ? Math.max(2.5, profile.step * 2) : Math.max(2.5, profile.step)
const roundDown = (kg, step) => Math.max(step, Math.floor(kg / step + 1e-9) * step)
const round = (kg, step) => Math.max(step, Math.round(kg / step) * step)
export const target = profile => GOALS[profile?.goal]?.range || GOALS.muscle.range

export function startWeight(row, profile) {
  if (!profile?.bw || !loaded(row)) return null
  const p = pattern(row), sex = SEX[profile.sex] || SEX.other
  let orm = profile.bw * p.ratio * (LEVELS[profile.level] ?? 0.8) * sex[p.half]
  if (perHand(row)) orm *= /one.?arm|single|alternat/i.test(row.name) ? 0.45 : 0.4   // each dumbbell
  if (row.equipment === 'cable' && ['fly', 'raise', 'curl', 'triceps', 'other'].includes(p.name)) orm *= 0.7
  if (row.equipment === 'kettlebells') orm *= 0.9
  const [lo, hi] = target(profile)
  const step = stepFor(row, profile)
  const kg = roundDown(forReps(orm, Math.round((lo + hi) / 2)) * 0.9, step)
  return row.equipment === 'barbell' ? Math.max(20, kg) : kg   // an empty Olympic bar weighs 20 kg
}

// What to lift next time for `row`, given the log. Returns {kg, reps:[lo,hi], action, why} or null.
export function suggest(row, sets, profile) {
  const [lo, hi] = target(profile)
  if (!loaded(row)) return {kg: null, reps: [lo, hi], action: 'bodyweight', why: 'Bodyweight: add reps, then slow the tempo or try a harder variation.'}
  const step = stepFor(row, profile || {step: 2})
  const mine = sets.filter(s => s.exercise === row.name && s.weight_kg > 0)
  if (!mine.length) {
    const kg = startWeight(row, profile)
    return kg == null ? null : {kg, reps: [lo, hi], action: 'start', why: 'Starting weight from your answers. Adjust if the first set feels too easy or too hard.'}
  }
  // The most recent session for this exercise (sets on the same day as the latest one).
  const latest = mine.reduce((a, s) => s.timestamp > a.timestamp ? s : a)
  const day = latest.timestamp.slice(0, 10)
  const session = mine.filter(s => s.timestamp.slice(0, 10) === day)
  const kg = Math.max(...session.map(s => s.weight_kg))
  const top = session.filter(s => s.weight_kg === kg)
  const minReps = Math.min(...top.map(s => s.reps)), maxRpe = Math.max(...top.map(s => s.rpe ?? 7.5))
  if (minReps >= hi && maxRpe <= 8.5)
    return {kg: kg + step, reps: [lo, hi], action: 'up', why: `You hit ${hi}+ reps on every set at ${kg} kg. Time to go up.`}
  if (minReps < lo || maxRpe >= 10) {
    const down = Math.min(kg - step, round(kg * 0.9, step))
    return {kg: Math.max(step, down), reps: [lo, hi], action: 'down',
      why: minReps < lo ? `${minReps} reps is below your ${lo}–${hi} range. A bit lighter builds back up.` : 'That was to failure. Go a little lighter and keep 1–2 reps in reserve.'}
  }
  return {kg, reps: [lo, hi], action: 'keep', why: `Stay at ${kg} kg and aim for ${Math.min(hi, minReps + 1)}+ reps on each set.`}
}
