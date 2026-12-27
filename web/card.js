import {drawBody} from './body.js'
// Shareable workout card, like a Strava activity image: a 1080×1920 story picture for Instagram,
// X, WhatsApp or anywhere the share sheet offers. Drawn on a canvas in the browser.

export function stats(daySets) {
  let sorted = [...daySets].filter(s => !s.warmup)
  if (!sorted.length) sorted = [...daySets]
  sorted.sort((a, b) => a.timestamp.localeCompare(b.timestamp)).sort((a, b) => a.timestamp.localeCompare(b.timestamp))
  const t0 = Date.parse(sorted[0].timestamp), t1 = Date.parse(sorted.at(-1).timestamp)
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

export async function drawCard(daySets, {icon, load = {}, label = m => m} = {}) {
  const s = stats(daySets)
  const W = 1080, H = 1920, c = document.createElement('canvas')
  c.width = W; c.height = H
  const g = c.getContext('2d')
  const font = (w, px) => `${w} ${px}px -apple-system, "SF Pro Rounded", "Segoe UI", Roboto, system-ui, sans-serif`
  // Background: the RepWave sunset with ripples.
  const bg = g.createLinearGradient(0, 0, W, H)
  bg.addColorStop(0, '#FF7A18'); bg.addColorStop(0.45, '#FF2D55'); bg.addColorStop(1, '#5B21E6')
  g.fillStyle = bg; g.fillRect(0, 0, W, H)
  const glow = g.createRadialGradient(260, 260, 0, 260, 260, 900)
  glow.addColorStop(0, 'rgba(255,255,255,.28)'); glow.addColorStop(1, 'rgba(255,255,255,0)')
  g.fillStyle = glow; g.fillRect(0, 0, W, H)
  g.strokeStyle = 'rgba(255,255,255,.09)'; g.lineWidth = 6
  for (const r of [180, 330, 490, 660]) { g.beginPath(); g.arc(W - 120, 360, r, 0, Math.PI * 2); g.stroke() }

  // Header
  if (icon) { try { const img = new Image(); img.src = icon; await img.decode(); g.save(); roundRect(g, 90, 110, 120, 120, 28); g.clip(); g.drawImage(img, 90, 110, 120, 120); g.restore() } catch {} }
  g.fillStyle = '#fff'; g.font = font(800, 60); g.fillText('RepWave', icon ? 236 : 90, 192)
  g.font = font(600, 40); g.globalAlpha = 0.85
  g.fillText(s.date.toLocaleDateString(undefined, {weekday: 'long', day: 'numeric', month: 'long'}).toUpperCase(), 90, 330)
  g.globalAlpha = 1; g.font = font(800, 104); g.fillText('Strength workout', 90, 450)

  // Big numbers
  const tiles = [[duration(s.minutes), 'time'], [String(s.sets), 'sets'], [s.reps.toLocaleString(), 'reps'], [s.volume ? s.volume.toLocaleString() + ' kg' : '—', 'volume']]
  tiles.forEach(([v, label], i) => {
    const x = 90 + (i % 2) * 460, y = 520 + Math.floor(i / 2) * 210
    g.fillStyle = 'rgba(255,255,255,.16)'; roundRect(g, x, y, 440, 190, 40); g.fill()
    g.fillStyle = '#fff'; g.font = font(800, fit(g, v, 380, 84, font)); g.fillText(v, x + 36, y + 108)
    g.font = font(600, 34); g.globalAlpha = 0.8; g.fillText(label.toUpperCase(), x + 36, y + 158); g.globalAlpha = 1
  })

  // Body figure: the muscles this workout hit, front and back, and the top ones by name.
  const worked = Object.entries(load).sort((a, b) => b[1] - a[1]).slice(0, 4)
  let y = 990
  if (worked.length) {
    drawBody(g, 90, y, 0.85, load, 'front'); drawBody(g, 290, y, 0.85, load, 'back')
    g.fillStyle = '#fff'; g.font = font(700, 40); g.globalAlpha = 0.85; g.fillText('MUSCLES WORKED', 560, y + 50); g.globalAlpha = 1
    worked.forEach(([m, v], i) => {
      const yy = y + 120 + i * 78
      g.font = font(700, 44); g.fillText(clip(g, label(m), 300), 560, yy)
      g.fillStyle = 'rgba(255,255,255,.2)'; roundRect(g, 560, yy + 18, 400, 14, 7); g.fill()
      g.fillStyle = '#FFD60A'; roundRect(g, 560, yy + 18, Math.max(24, 400 * v), 14, 7); g.fill(); g.fillStyle = '#fff'
    })
    y += 400
  }

  // Exercises
  y += 40
  g.font = font(700, 40); g.globalAlpha = 0.85; g.fillText('EXERCISES', 90, y); g.globalAlpha = 1
  y += 10
  const room = Math.max(2, Math.floor((H - 170 - y) / 74))
  const list = s.exercises.slice(0, s.exercises.length > room ? room - 1 : room)
  for (const e of list) {
    y += 74
    g.font = font(700, 40); g.fillText(clip(g, e.name, 600), 90, y)
    g.font = font(600, 36); g.globalAlpha = 0.85
    const right = `${e.sets} set${e.sets === 1 ? "" : "s"} · ${e.best}`; g.fillText(right, W - 90 - g.measureText(right).width, y); g.globalAlpha = 1
    g.fillStyle = 'rgba(255,255,255,.18)'; g.fillRect(90, y + 24, W - 180, 2); g.fillStyle = '#fff'
  }
  if (s.exercises.length > list.length) { y += 76; g.font = font(600, 38); g.globalAlpha = 0.8; g.fillText(`+ ${s.exercises.length - list.length} more`, 90, y); g.globalAlpha = 1 }

  g.font = font(600, 36); g.globalAlpha = 0.85
  g.fillText('Tracked with RepWave', 90, H - 110); g.globalAlpha = 1
  return new Promise(r => c.toBlob(r, 'image/png'))
}

function roundRect(g, x, y, w, h, r) { g.beginPath(); g.moveTo(x + r, y); g.arcTo(x + w, y, x + w, y + h, r); g.arcTo(x + w, y + h, x, y + h, r); g.arcTo(x, y + h, x, y, r); g.arcTo(x, y, x + w, y, r); g.closePath() }
function fit(g, text, max, px, font) { while (px > 40) { g.font = font(800, px); if (g.measureText(text).width <= max) break; px -= 4 } return px }
function clip(g, text, max) { if (g.measureText(text).width <= max) return text; while (text.length > 3 && g.measureText(text + '…').width > max) text = text.slice(0, -1); return text + '…' }
