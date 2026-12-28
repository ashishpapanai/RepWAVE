// The workout as a Garmin FIT file, the same as the iPhone app's (Apple/Phone/FitFile.swift; keep the two in step).
// Strava fills its own exercise log from the "set" records in it. The exercise numbers come from
// Apple/Phone/FitExercises.json: catalog name -> [category, exercise].
const SIZE = {0: 1, 2: 1, 0x84: 2, 0x86: 4, 0x8C: 4}, INVALID = {0: 0xFF, 2: 0xFF, 0x84: 0xFFFF, 0x86: 0xFFFFFFFF, 0x8C: 0}
const ENUM = 0, U8 = 2, U16 = 0x84, U32 = 0x86, U32Z = 0x8C

function crc(bytes) {
  let c = 0
  for (const b of bytes) { c ^= b; for (let i = 0; i < 8; i++) c = c & 1 ? (c >> 1) ^ 0xA001 : c >> 1 }
  return c
}
const le = (v, n) => Array.from({length: n}, (_, i) => Math.floor(v / 2 ** (8 * i)) & 0xFF)

function writer() {
  const body = [], layouts = []
  return {
    // fields: [number, type, value or null]
    add(message, fields) {
      const layout = message + ':' + fields.map(f => f[0] + '/' + f[1]).join()
      let local = layouts.indexOf(layout)
      if (local < 0) {
        local = layouts.push(layout) - 1
        body.push(0x40 | local, 0, 0, ...le(message, 2), fields.length)
        for (const [n, t] of fields) body.push(n, SIZE[t], t)
      }
      body.push(local)
      for (const [, t, value] of fields) {
        const v = value == null ? NaN : Math.round(value)
        body.push(...le(v >= 0 && v < (INVALID[t] || 0xFFFFFFFF) ? v : INVALID[t], SIZE[t]))
      }
    },
    data() {
      const head = [14, 0x10, ...le(2132, 2), ...le(body.length, 4), 0x2E, 0x46, 0x49, 0x54]
      const all = [...head, ...le(crc(head), 2), ...body]
      return Uint8Array.from([...all, ...le(crc(all), 2)])
    },
  }
}
const time = iso => Math.round(Date.parse(iso) / 1000) - 631065600   // seconds since 31 December 1989 UTC

/** daySets oldest first; exercise(name) -> [category, exercise] or null (Strava shows those as unknown). */
export function fitFile(daySets, exercise, {kcal = null} = {}) {
  const f = writer(), sets = daySets, t0 = time(sets[0].timestamp)
  // A set runs from its timestamp for about 3 s a rep, but never into the next one.
  const spans = []; let cursor = t0
  sets.forEach((s, i) => {
    const from = Math.max(time(s.timestamp), cursor)
    let length = Math.min(120, Math.max(15, s.reps * 3))
    if (i + 1 < sets.length) { const gap = time(sets[i + 1].timestamp) - from; if (gap >= 5) length = Math.min(length, gap) }
    spans.push([s, from, from + length]); cursor = from + length
  })
  const t1 = Math.max(time(sets.at(-1).timestamp) + 120, cursor, t0 + 60), ms = (t1 - t0) * 1000
  const beats = sets.map(s => s.hr_avg).filter(Boolean), avg = beats.length ? beats.reduce((a, b) => a + b, 0) / beats.length : null
  const peak = beats.length ? Math.max(...beats, ...sets.map(s => s.hr_max || 0)) : null

  f.add(0, [[0, ENUM, 4], [1, U16, 255], [2, U16, 0], [3, U32Z, t0], [4, U32, t0]])   // file_id: activity
  f.add(49, [[0, U16, 100]])   // file_creator
  f.add(21, [[253, U32, t0], [0, ENUM, 0], [1, ENUM, 0]])   // timer start
  // No "record" messages: Strava refuses a handful of them as "too few data points".
  f.add(23, [[253, U32, t0], [0, U8, 0], [2, U16, 255], [3, U32Z, t0], [4, U16, 0], [5, U16, 100]])   // device_info
  let index = 0, last = null
  const set = (from, to, s) => {
    const ex = s && exercise(s.exercise)
    f.add(225, [[254, U32, to], [0, U32, (to - from) * 1000], [3, U16, s && s.reps], [4, U16, s && (s.weight_kg || 0) * 16], [5, U8, s ? 1 : 0], [6, U32, from],
      [7, U16, s && (ex?.[0] ?? 65534)], [8, U16, ex?.[1]], [9, U16, s && 1], [10, U16, index++]])
  }
  for (const [s, from, to] of spans) {
    if (last != null && from - last >= 1) set(last, from, null)   // rest
    set(from, to, s); last = to
  }
  f.add(21, [[253, U32, t1], [0, ENUM, 0], [1, ENUM, 4]])   // timer stop
  f.add(19, [[254, U16, 0], [253, U32, t1], [0, ENUM, 9], [1, ENUM, 1], [2, U32, t0], [7, U32, ms], [8, U32, ms], [11, U16, kcal], [15, U8, avg], [16, U8, peak],
    [25, ENUM, 10], [39, ENUM, 20]])   // lap: training, strength
  f.add(18, [[254, U16, 0], [253, U32, t1], [0, ENUM, 8], [1, ENUM, 1], [2, U32, t0], [5, ENUM, 10], [6, ENUM, 20], [7, U32, ms], [8, U32, ms], [11, U16, kcal],
    [16, U8, avg], [17, U8, peak], [25, U16, 0], [26, U16, 1]])   // session
  f.add(34, [[253, U32, t1], [0, U32, ms], [1, U16, 1], [2, ENUM, 0], [3, ENUM, 26], [4, ENUM, 1],
    [5, U32, t1 - new Date(sets[0].timestamp).getTimezoneOffset() * 60]])   // activity
  return f.data()
}

/** The catalog exercise a name means: the exact one, else the shortest whose name contains every word. */
export function nearest(name, rows) {
  const lower = String(name).toLowerCase(), exact = rows.find(r => r.name.toLowerCase() === lower)
  if (exact) return exact
  const said = lower.split(' ').filter(Boolean).map(w => w.length > 3 && w.endsWith('s') ? w.slice(0, -1) : w)
  if (!said.length) return null
  return rows.filter(r => { const n = r.name.toLowerCase(); return said.every(w => n.includes(w)) })
    .reduce((a, r) => !a || r.name.length < a.name.length ? r : a, null)
}

/** codes: FitExercises.json. Returns name -> [category, exercise] or null. */
export function exerciseCodes(codes, rows) {
  const seen = new Map()
  const look = name => {
    if (codes[name]) return codes[name]
    const said = words(name)
    const known = COMMON.find(([w, , more]) => w.every(x => said.has(x)) && (more || said.size === w.length))
    if (known) return known[1]
    const row = nearest(name, rows)
    return (row && codes[row.name]) || closest(said, codes)
  }
  return name => { if (!seen.has(name)) seen.set(name, look(name)); return seen.get(name) }
}
// Your own names: the catalog exercise that shares the most words, as long as the movement itself is one of them.
function closest(mine, codes) {
  const moves = new Set([...mine].filter(w => MOVES.has(w)))
  if (!moves.size) return null
  let best = null
  for (const other of Object.keys(codes)) {
    const theirs = [...words(other)]
    if (!theirs.some(w => moves.has(w))) continue
    const shared = theirs.filter(w => mine.has(w))
    const score = shared.length + shared.filter(w => moves.has(w)).length - 0.3 * (theirs.length - shared.length)
    if (!best || score > best.score || (score === best.score && other < best.name)) best = {score, name: other}
  }
  return best && codes[best.name]
}
// Everyday names that are too general for the catalog, or missing from it. true: extra words are fine.
const COMMON = [[['bench', 'press'], [0, 1]], [['bicep', 'curl'], [7, 37]], [['curl'], [7, 37]],
  [['shoulder', 'press'], [24, 15]], [['overhead', 'press'], [24, 14]], [['overhead', 'shoulder', 'press'], [24, 14]],
  [['row'], [23, 2]], [['squat'], [28, 6]], [['deadlift'], [8, 0]], [['fly'], [9, 2]], [['chest', 'fly'], [9, 2]],
  [['pec', 'dec'], [9, 0], true], [['pec', 'fly'], [9, 0], true], [['butterfly', 'fly'], [9, 0]], [['machine', 'fly'], [9, 0], true],
  [['hip', 'thrust'], [10, 1], true], [['nordic'], [15, 0], true], [['chest', 'supported', 'row'], [23, 19], true]]
const MOVES = new Set(('curl row press squat deadlift raise fly pulldown pullup chinup pushup dip lunge extension crunch situp plank shrug pushdown kickback ' +
  'pullover thrust bridge swing clean snatch jerk twist stepup crossover adduction abduction thruster carry walk neck').split(' '))
const SPELL = [[' ohp ', ' overhead shoulder press '], [' rdl ', ' romanian deadlift '], [' db ', ' dumbbell '], [' bb ', ' barbell '], [' kb ', ' kettlebell '], [' pec deck ', ' butterfly fly '],
  [' lat pull ', ' lat pulldown '], [' pull down', ' pulldown'], [' push down', ' pushdown'], [' pull up', ' pullup'], [' chin up', ' chinup'], [' push up', ' pushup'],
  [' sit up', ' situp'], [' step up', ' stepup'], [' cross over', ' crossover'], [' dead lift', ' deadlift']]
const SAME = {flye: 'fly', flyes: 'fly', flies: 'fly', flys: 'fly', biceps: 'bicep', triceps: 'tricep', presses: 'press', crunches: 'crunch'}
export function words(name) {
  let s = ' ' + String(name).toLowerCase().replace(/[^\p{L}\p{N}]/gu, ' ') + ' '
  for (const [a, b] of SPELL) s = s.replaceAll(a, b)
  return new Set(s.split(' ').filter(Boolean).map(w => SAME[w] || (w.length > 3 && w.endsWith('s') && !w.endsWith('ss') ? w.slice(0, -1) : w)))
}
