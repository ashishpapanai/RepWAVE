// JavaScript port of catalog::find in Apple/Phone/Catalog.hpp. Keep the two in step.
import data from './data.js'

const has = (tags, word) => (' ' + tags + ' ').includes(' ' + word + ' ')
const SKIP = 'exercise movement resistance small space workout please me show give my a for with an to in using at home the'
const MEDICAL = 'injury injured pain painful rehab surgery medical pregnant'
const NEGATE = 'no without avoid excluding not'
const GEAR = 'band dumbbell kettlebell bench barbell bodyweight cable machine rack ball'
const ALIAS = {db:'dumbbell', bicep:'biceps', tricep:'triceps', calves:'calf', posterior:'rear',
  deltoids:'delt', deltoid:'delt', romanian:'rdl', pushups:'push', pushup:'push', flies:'fly'}

export const priority = data.priority
export const rows = data.rows

/** Returns {hits, reason}. reason is 'medical' or 'unclear' when hits is empty. */
export function find(query) {
  for (const list of [priority, rows]) {
    const exact = list.find(e => e.name === query)
    if (exact) return {hits: [exact]}
  }
  const words = query.replace(/[^A-Za-z0-9]/g, ' ').toLowerCase().split(/\s+/).filter(Boolean)
  const required = [], excluded = []
  let negate = false, focus = false
  for (let word of words) {
    if (has(SKIP, word)) continue
    if (has(MEDICAL, word)) return {hits: [], reason: 'medical'}
    if (has(NEGATE, word)) { negate = true; continue }
    if (negate && has('equipment weights gear', word)) { word = 'bodyweight'; negate = false }
    word = ALIAS[word] || word
    if (word.length > 2 && word.endsWith('s') && !has('abs biceps triceps press', word)) word = word.slice(0, -1)
    const gear = has(GEAR, word), position = has('seated standing floor', word)
    const known = gear || position || has('plank burpee snatch swing dip pullup', word) ||
      priority.some(e => has(e.tags, word)) || rows.some(e => has(e.tags, word))
    if (!known) continue
    if (!negate && !gear && !position) focus = true
    ;(negate ? excluded : required).push(word)
    negate = false
  }
  if (!focus || negate) return {hits: [], reason: 'unclear'}
  const match = e => required.every(w => has(e.tags, w)) && !excluded.some(w => has(e.tags, w))
  let hits = priority.filter(match)
  if (!hits.length) hits = rows.filter(match)
  return {hits, reason: hits.length ? undefined : 'unclear'}
}

/** Full catalog row for a hit, when the hit is a priority template that also exists in the catalog. */
export const details = hit => rows.find(r => r.name.toLowerCase() === hit.name.toLowerCase()) || hit
