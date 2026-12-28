import {drawBody} from './body.js'
// The workout picture for Strava, Instagram, WhatsApp or anywhere else. Drawn on a canvas in the browser.

export function stats(daySets) {
  let sorted = [...daySets].filter(s => !s.warmup)
  if (!sorted.length) sorted = [...daySets]
  sorted.sort((a, b) => a.timestamp.localeCompare(b.timestamp)).sort((a, b) => a.timestamp.localeCompare(b.timestamp))
  const times = daySets.map(x => Date.parse(x.timestamp)), t0 = Math.min(...times), t1 = Math.max(...times)   // warm-ups take time too
  const minutes = Math.max(1, Math.round((t1 - t0) / 60e3) + 2)   // first set to last, plus the last set itself
  const groups = new Map()
  for (const s of sorted) groups.set(s.exercise, [...(groups.get(s.exercise) || []), s])
  const exercises = [...groups].map(([name, list]) => {
    const best = list.reduce((a, s) => (s.weight_kg || 0) * s.reps > (a.weight_kg || 0) * a.reps ? s : a)
    return {name, sets: list.length, best: best.weight_kg ? `${best.reps} × ${best.weight_kg} kg` : `${best.reps} reps`}
  })
  return {
    date: new Date(t0), minutes, sets: sorted.length,
    reps: sorted.reduce((a, s) => a + s.reps, 0),
    volume: Math.round(sorted.reduce((a, s) => a + (s.weight_kg || 0) * s.reps, 0)),
    exercises,
  }
}

export const duration = m => m >= 60 ? `${Math.floor(m / 60)} h ${m % 60} min` : `${m} min`

/**
 * The workout picture, the same as the iPhone app's (Apple/Phone/ShareCard.swift): black, one accent colour,
 * the muscles you worked and three numbers. 1080 wide: 1920 high for stories, 1350 for a feed such as Strava's.
 */
export async function drawCard(daySets, {load = {}, muscles = [], height = 1920, type = 'image/png'} = {}) {
  const s = stats(daySets), k = 1080 / 405, W = 405, H = height / k, story = H > 600   // drawn in the iPhone card's points
  const c = document.createElement('canvas'); c.width = 1080; c.height = height
  const g = c.getContext('2d'); g.scale(k, k)
  const font = (w, px) => `${w} ${px}px -apple-system, "SF Pro Display", "Segoe UI", Roboto, system-ui, sans-serif`
  const text = (t, x, y, w, px, color = '#fff') => { g.font = font(w, px); g.fillStyle = color; g.fillText(t, x, y) }
  const X = 32, room = W - 2 * X, soft = 'rgba(255,255,255,.55)'
  g.fillStyle = '#000'; g.fillRect(0, 0, W, H)

  let y = story ? 56 : 30
  text(s.date.toLocaleDateString(undefined, {weekday: 'long', day: 'numeric', month: 'long'}), X, y + 14, 500, 15, soft)
  y += 24
  const [px, lines] = wrap(g, muscles.length ? listed(muscles) : 'Strength', room, story ? 40 : 34, font)
  for (const line of lines) { text(line, X, y + px, 700, px); y += px * 1.19 }

  const bottom = H - (story ? 56 : 30), foot = bottom - 4, unit = foot - (story ? 50 : 36), value = unit - 21
  if (Object.keys(load).length) {
    const top = y + 16, h = Math.min(story ? 350 : 236, value - 38 - top), scale = h / 440, gap = story ? 34 : 44, col = (room - gap) / 2
    const colors = {skin: '#212121', idle: '#363636', line: null, lit: v => `rgba(255,46,84,${(0.35 + 0.65 * v).toFixed(2)})`}
    const at = top + (value - 38 - top - h) / 2
    ;['front', 'back'].forEach((side, i) => drawBody(g, X + i * (col + gap) + (col - 200 * scale) / 2, at, scale, load, side, colors))
  }
  const facts = [s.volume && [s.volume.toLocaleString(), 'kg'], [String(s.minutes), 'min'], [String(s.sets), s.sets === 1 ? 'set' : 'sets'],
    !s.volume && [String(s.reps), 'reps']].filter(Boolean)
  facts.forEach(([v, u], i) => {
    const x = X + i * room / facts.length
    text(v, x, value, 600, fit(g, v, room / facts.length - 8, 30, font)); text(u, x, unit, 400, 14, soft)
  })
  text('RepWave', X, foot, 600, 13, 'rgba(255,255,255,.4)')
  return new Promise(r => c.toBlob(r, type, 0.85))
}

export const listed = m => m.length < 2 ? m.join('') : m.slice(0, -1).join(', ') + ' & ' + m.at(-1)
function fit(g, text, max, px, font) { while (px > 15) { g.font = font(600, px); if (g.measureText(text).width <= max) break; px -= 1 } return px }
// At most two lines; the letters get smaller when that isn't enough.
function wrap(g, title, max, px, font) {
  for (; ; px -= 1) {
    g.font = font(700, px)
    const lines = ['']
    for (const w of title.split(' ')) {
      const longer = (lines.at(-1) + ' ' + w).trim()
      if (g.measureText(longer).width <= max || !lines.at(-1)) lines[lines.length - 1] = longer; else lines.push(w)
    }
    if (px <= 20 || (lines.length <= 2 && lines.every(l => g.measureText(l).width <= max))) return [px, lines.slice(0, 2)]
  }
}
