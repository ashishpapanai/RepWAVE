// AI session building and exercise swaps for a small on-device model.
// The model decides which exercises, their order, sets and reps. It can only answer in a grammar
// of numbers that index a shortlist of real catalog exercises, so it can't invent exercises or advice.
// Code only builds the shortlist (equipment you have) and checks the answer fits your time.

const NAMES = {abdominals: 'abs', 'lower back': 'lower back', 'middle back': 'mid back'}
const mname = m => NAMES[m] || m
const gearName = e => e === 'body only' ? 'bodyweight' : e

/** Spread a pool across muscles: up to `per` options each, beginner and sensor-countable first. */
export function shortlist(rows, {gear, size = 30, avoid = [], seed = 1}) {
  let s = seed >>> 0 || 1
  const rand = () => ((s = Math.imul(s, 1664525) + 1013904223 >>> 0) / 4294967296)
  const ok = rows.filter(r => gear.includes(r.equipment) && r.level !== 'expert' && r.primaryMuscles?.length)
  const by = new Map()
  for (const r of ok) { const m = r.primaryMuscles[0]; by.has(m) ? by.get(m).push(r) : by.set(m, [r]) }
  for (const list of by.values()) {
    const score = r => (r.profile !== 'manual') * 2 + (r.level === 'beginner') + (r.image ? .5 : 0) + rand() * 1.5
    list.splice(0, list.length, ...list.map(r => [score(r), r]).sort((a, b) => b[0] - a[0]).map(x => x[1]))
  }
  // round robin over muscles; recovering muscles go last so they are less likely to be cut
  const muscles = [...by.keys()].sort((a, b) => avoid.includes(a) - avoid.includes(b))
  const out = []
  for (let round = 0; out.length < size; round++) {
    let added = false
    for (const m of muscles) { const r = by.get(m)[round]; if (r && out.length < size) { out.push(r); added = true } }
    if (!added) break
  }
  return out
}

const line = (r, i) => `${i + 1}. ${r.name} (${mname(r.primaryMuscles[0])}; ${gearName(r.equipment)})`

/** Number alternatives 1..n as a GBNF rule body. */
const numbers = n => Array.from({length: n}, (_, i) => `"${i + 1}"`).join(' | ')

export const REPS = [5, 6, 8, 10, 12, 15, 20]
export const SETS = [2, 3, 4]
export const slots = minutes => ({20: 3, 30: 4, 45: 5, 60: 6}[minutes] || Math.max(2, Math.min(8, Math.round(minutes / 8))))

export function planPrompt(request, pool, {minutes, avoid = []}) {
  const n = slots(minutes)
  const system = `You are a strength coach. Build one workout from the numbered exercises only. ` +
    `Pick ${n - 1} to ${n} exercises that match the request, big compound lifts first, no two the same. ` +
    `Give each sets (2-4) and reps (5-20): fewer reps for heavy compound lifts, more for small muscles. ` +
    `Reply with JSON only, for example {"items":[{"n":7,"sets":4,"reps":6},{"n":2,"sets":3,"reps":10},{"n":12,"sets":3,"reps":15}]} ` +
    `(a heavy compound lift, then a medium one, then a light isolation move).`
  const user = `Request: ${request || 'a balanced full-body workout'}\nTime: ${minutes} minutes` +
    (avoid.length ? `\nStill recovering, avoid if possible: ${avoid.map(mname).join(', ')}` : '') +
    `\nExercises:\n${pool.map(line).join('\n')}`
  return {system, user}
}

export function planGrammar(n, max) {
  // root -> {"items":[item(,item){0,max-1}]} with nesting so it works on any llama.cpp grammar engine
  let tail = ''
  for (let i = 1; i < max; i++) tail = `("," item ${tail})?`
  return [
    `root ::= "{\\"items\\":[" item ${tail} "]}"`,
    `item ::= "{\\"n\\":" num ",\\"sets\\":" sets ",\\"reps\\":" reps "}"`,
    `num ::= ${numbers(n)}`,
    `sets ::= ${SETS.map(s => `"${s}"`).join(' | ')}`,
    `reps ::= ${REPS.map(s => `"${s}"`).join(' | ')}`,
  ].join('\n')
}

/** Minutes a plan takes: about 40 s of work plus rest per set, plus a minute to set up each exercise. */
export const minutesFor = items => items.reduce((t, i) => t + 1 + i.sets * (i.reps <= 6 ? 2.6 : 2), 0)

/** Parse and check the model's answer. Throws if it's unusable. */
export function parsePlan(text, pool, minutes) {
  let json
  try { json = JSON.parse(text) } catch { throw new Error('The model gave an incomplete plan') }
  const seen = new Set(), items = []
  for (const it of json.items || []) {
    const r = pool[it.n - 1]
    if (!r || seen.has(r.name) || !SETS.includes(it.sets) || !REPS.includes(it.reps)) continue
    seen.add(r.name); items.push({row: r, sets: it.sets, reps: it.reps})
  }
  if (!items.length) throw new Error('The model picked no usable exercises')
  while (items.length > 1 && minutesFor(items) > minutes * 1.15) items.pop()
  return items
}

/** Swap candidates: same primary muscle, equipment you have, catalog alternatives first. */
export function swapOptions(row, rows, {gear, size = 12}) {
  const m = row.primaryMuscles?.[0]
  const pick = rows.filter(r => r.name !== row.name && r.primaryMuscles?.[0] === m && r.level !== 'expert')
  const alt = new Set(row.alternatives || [])
  const score = r => (alt.has(r.name)) * 3 + gear.includes(r.equipment) * 4 + (r.equipment === row.equipment) +
    (r.secondaryMuscles || []).filter(x => (row.secondaryMuscles || []).includes(x)).length * .5 + (r.image ? .3 : 0) + (r.level === 'beginner') * .3
  return pick.map(r => [score(r), r]).sort((a, b) => b[0] - a[0]).slice(0, size).map(x => x[1])
}

export function swapPrompt(reason, row, options) {
  return {
    system: 'You are a strength coach. Choose the 3 best replacement exercises from the numbered list for the reason given. Reply with three different numbers separated by commas, best first.',
    user: `Replace: ${row.name} (${mname(row.primaryMuscles[0])}; ${gearName(row.equipment)})\nReason: ${reason || 'I want a different exercise'}\nOptions:\n${options.map(line).join('\n')}`,
  }
}
export const swapGrammar = n => `root ::= num "," num "," num\nnum ::= ${numbers(n)}`
export function parseSwap(text, options) {
  const out = []
  for (const t of String(text).split(',')) { const r = options[parseInt(t, 10) - 1]; if (r && !out.includes(r)) out.push(r) }
  return out
}
