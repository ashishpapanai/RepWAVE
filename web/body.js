// Front and back body map drawn as SVG, so muscle groups can be shown and tapped instead of read.
// Shapes are drawn for one side and mirrored. Muscle keys are the catalog's primaryMuscles names.
const NS = 'http://www.w3.org/2000/svg'

// Base silhouette (one half, x 0..100 with the spine at x = 100).
const SILHOUETTE = [
  'M100 16C88 16 80 26 80 39C80 50 86 58 92 61L91 70C82 74 70 77 60 80C50 83 44 92 43 104C42 118 44 132 44 146C42 160 40 172 38 182C35 200 32 222 31 246C30 258 30 268 33 278C36 284 42 284 44 276C45 266 46 258 48 248C52 226 57 204 60 186C62 172 63 160 64 148C66 162 68 176 69 190C68 204 66 220 66 234C64 262 66 296 70 330C70 348 70 368 72 390C73 404 72 416 70 426C70 432 78 434 86 432C90 430 90 424 89 416C89 398 91 378 92 358C93 344 94 332 95 318C96 300 98 272 100 252Z',
]
const FRONT = {
  traps: 'M91 66L100 70L100 76C90 77 79 80 70 84C77 77 85 71 91 66Z',
  shoulders: 'M66 82C55 82 47 90 46 102C46 110 49 116 53 119C57 107 62 97 71 90Z',
  chest: 'M99 88L99 128C89 135 75 133 67 125C63 115 64 99 71 91C80 86 90 86 99 88Z',
  biceps: 'M51 120C47 132 46 150 49 166C53 171 59 169 61 160C63 144 61 129 57 117Z',
  forearms: 'M47 177C41 196 37 220 36 244L45 247C49 224 54 201 59 178Z',
  abdominals: 'M99 132L99 202L86 205C82 187 82 161 84 135ZM82 137C78 160 78 184 82 204L73 196C70 176 70 154 72 133Z',
  abductors: 'M67 212C63 222 62 236 66 248L73 236L72 212Z',
  quadriceps: 'M71 236C65 260 65 300 73 326C81 332 90 330 94 322C96 300 96 262 91 241Z',
  adductors: 'M94 242C98 254 99 272 97 294C95 281 92 263 91 248Z',
  calves: 'M74 342C70 360 72 392 78 410L84 410C84 388 85 360 81 342Z',
}
const BACK = {
  traps: 'M100 60L100 104C92 101 81 94 70 88C80 79 90 70 100 60Z',
  shoulders: FRONT.shoulders,
  'middle back': 'M100 106L100 150C95 146 89 136 87 124C85 114 87 106 91 100Z',
  lats: 'M71 106C66 128 70 160 84 190C89 182 92 166 92 150C88 140 85 126 85 112C80 108 75 106 71 106Z',
  'lower back': 'M100 154L100 202L88 202C86 188 88 170 92 158Z',
  triceps: 'M51 118C47 132 46 150 50 168L58 166C61 150 61 132 57 116Z',
  forearms: FRONT.forearms,
  glutes: 'M100 208L100 262C88 267 74 262 68 248C66 232 72 216 84 209Z',
  hamstrings: 'M71 268C66 292 68 316 74 330L94 330C96 310 96 288 94 268Z',
  calves: 'M74 340C68 356 70 380 76 398C80 404 88 402 90 394C92 376 92 356 86 340Z',
}

const LABEL = {chest: 'Chest', shoulders: 'Shoulders', triceps: 'Triceps', lats: 'Lats', 'middle back': 'Middle back',
  traps: 'Traps', biceps: 'Biceps', forearms: 'Forearms', quadriceps: 'Quads', hamstrings: 'Hamstrings', glutes: 'Glutes',
  calves: 'Calves', adductors: 'Adductors', abductors: 'Abductors', abdominals: 'Abs', 'lower back': 'Lower back', neck: 'Neck'}

const node = (tag, attrs = {}) => { const n = document.createElementNS(NS, tag); for (const k in attrs) n.setAttribute(k, attrs[k]); return n }

let uid = 0
const lastSide = new Map()   // key -> 'front' | 'back', so redraws keep the side the person turned to

// Cues that tell front from back at a glance, on a faceless figure: collarbones and a navel in
// front; hair, spine and shoulder-blade lines behind. Drawn for the full figure (x 0..200).
const FACE = [
  ['path', {d: 'M78 82Q90 78 99 83M122 82Q110 78 101 83', fill: 'none'}],
  ['circle', {cx: 100, cy: 205, r: 1.6}],
]
const NAPE = [
  ['path', {d: 'M80 38C80 22 89 15 100 15C111 15 120 22 120 38C118 32 112 28 100 28C88 28 82 32 80 38Z', class: 'bm-hair'}],
  ['path', {d: 'M100 72L100 210', fill: 'none'}], ['path', {d: 'M76 98Q84 112 80 126M124 98Q116 112 120 126', fill: 'none'}],
]

// Side profile, shown at a quarter turn so the body keeps its shape while rotating.
const PROFILE = 'M100 17C112 17 121 26 121 38L125 44L121 47C121 54 116 58 108 60L108 70C116 74 122 84 123 100C124 118 118 136 117 152C118 170 121 190 120 210C119 232 117 252 115 276C114 296 114 312 113 326C113 350 112 372 111 398C111 410 113 420 128 426C130 432 122 434 112 434L94 434C91 428 91 418 92 408C90 390 86 372 86 354C87 340 90 332 92 322C88 300 85 280 84 260C82 244 79 230 78 214C79 196 85 182 88 168C86 148 80 122 80 104C80 86 86 76 94 70L94 60C86 56 80 48 80 38C80 26 88 17 100 17Z'
const ARM = 'M92 80C100 76 110 80 110 92C111 120 110 150 108 176C108 204 108 232 107 256C107 266 103 272 98 270C94 268 94 260 95 252C95 226 94 200 93 176C90 150 88 120 88 96C88 88 89 83 92 80Z'

function profile() {
  const svg = node('svg', {viewBox: '0 0 200 440', class: 'bm-face bm-side', 'aria-hidden': 'true'})
  svg.append(node('path', {d: PROFILE, class: 'bm-outline'}), node('path', {d: PROFILE, class: 'bm-skin'}),
    node('path', {d: ARM, class: 'bm-skin bm-arm'}))
  return svg
}

function figure(name, shapes, cues, {style, onTap}) {
  const id = 'bm' + ++uid
  const svg = node('svg', {viewBox: '0 0 200 440', class: 'bm-face bm-' + name.toLowerCase(), 'aria-label': name})
  const defs = node('defs')
  // cylinder shading: light in the middle, darker toward the sides, so the figure reads as a body
  const grad = node('linearGradient', {id: id + 's', x1: 0, x2: 200, y1: 0, y2: 0, gradientUnits: 'userSpaceOnUse'})
  for (const [o, a] of [[0, .34], [.22, .1], [.42, 0], [.58, 0], [.78, .1], [1, .34]]) grad.append(node('stop', {offset: o, 'stop-color': '#000', 'stop-opacity': a}))
  const clip = node('clipPath', {id: id + 'c'})
  for (const flip of [false, true]) { const g = node('g', flip ? {transform: 'translate(200 0) scale(-1 1)'} : {}); for (const d of SILHOUETTE) g.append(node('path', {d})); clip.append(g) }
  defs.append(grad, clip); svg.append(defs)

  // Outline first, then fill both halves over it, so no seam shows down the middle.
  for (const cls of ['bm-outline', 'bm-skin'])
    for (const flip of [false, true]) {
      const g = node('g', flip ? {transform: 'translate(200 0) scale(-1 1)'} : {})
      for (const d of SILHOUETTE) g.append(node('path', {d, class: cls}))
      svg.append(g)
    }
  for (const flip of [false, true]) {
    const side = node('g', flip ? {transform: 'translate(200 0) scale(-1 1)'} : {})
    for (const [muscle, d] of Object.entries(shapes)) {
      const s = style(muscle) || {}
      const p = node('path', {d, class: 'bm-muscle', 'data-muscle': muscle, fill: s.fill || 'var(--bm-idle)'})
      if (s.stroke) p.setAttribute('stroke', s.stroke)
      if (s.opacity != null) p.setAttribute('fill-opacity', s.opacity)
      const t = node('title'); t.textContent = s.title || LABEL[muscle]; p.append(t)
      if (onTap) {
        p.setAttribute('tabindex', flip ? '-1' : '0'); p.setAttribute('role', 'button')
        p.setAttribute('aria-label', `${s.title || LABEL[muscle]} (${name.toLowerCase()})`)
        if (s.pressed != null) p.setAttribute('aria-pressed', s.pressed)
        p.addEventListener('click', e => { if (!p.closest('.bm3d')?.dragged) onTap(muscle) })
        p.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); onTap(muscle) } })
      }
      side.append(p)
    }
    svg.append(side)
  }
  const cue = node('g', {class: 'bm-cue', 'pointer-events': 'none'})
  for (const [tag, at] of cues) cue.append(node(tag, at))
  const shade = node('rect', {x: 0, y: 0, width: 200, height: 440, fill: `url(#${id}s)`, 'clip-path': `url(#${id}c)`, 'pointer-events': 'none'})
  svg.append(cue, shade)
  return svg
}

/**
 * A body you can turn: one figure in 3D, front with collarbones, back with hair and spine.
 * Drag or swipe to rotate, or use the Front / Back control. style(muscle) -> {fill, opacity?, title?, pressed?}.
 * side: 'front' | 'back' | 'auto' (auto shows the side with more highlighted muscles).
 */
export function bodyMap({style, onTap, compact = false, label = 'Body map', side = 'auto', key = null}) {
  if (key && lastSide.has(key)) side = lastSide.get(key)
  const wrap = document.createElement('div')
  wrap.className = 'bm3d' + (compact ? ' compact' : '')
  wrap.setAttribute('role', onTap ? 'group' : 'img'); wrap.setAttribute('aria-label', label)
  const stage = document.createElement('div'); stage.className = 'bm-stage'
  stage.append(figure('Front', FRONT, FACE, {style, onTap}), figure('Back', BACK, NAPE, {style, onTap}), profile())

  if (side === 'auto') {
    const lit = shapes => Object.keys(shapes).filter(m => { const s = style(m) || {}; return s.fill && (s.opacity ?? 1) > .5 }).length
    side = lit(BACK) > lit(FRONT) ? 'back' : 'front'
  }
  let angle = side === 'back' ? 180 : 0
  const seg = document.createElement('div'); seg.className = 'bm-seg'
  const btn = Object.fromEntries(['Front', 'Back'].map(n => {
    const b = document.createElement('button'); b.type = 'button'; b.textContent = n
    b.onclick = () => turn(n === 'Front' ? 0 : 180, true); seg.append(b); return [n, b]
  }))
  const faces = [...stage.children]
  const apply = a => {
    angle = a
    stage.style.transform = `rotateY(${a}deg)`
    // crossfade to the side profile around a quarter turn, so no flat edge or cross-section shows
    const sin = Math.abs(Math.sin(a * Math.PI / 180)), side = Math.min(1, Math.max(0, (sin - .8) / .15))
    faces[0].style.opacity = faces[1].style.opacity = 1 - side
    faces[2].style.opacity = side
    const back = (((Math.round(a / 180) % 2) + 2) % 2) === 1
    wrap.classList.toggle('show-back', back)
    btn.Front.setAttribute('aria-pressed', !back); btn.Back.setAttribute('aria-pressed', back)
    faces[0].setAttribute('aria-hidden', back); faces[1].setAttribute('aria-hidden', !back)
    return back
  }
  let raf = 0
  const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches
  const turn = (target, animate) => {
    cancelAnimationFrame(raf)
    const done = () => { const back = apply(target); if (key) lastSide.set(key, back ? 'back' : 'front') }
    if (!animate || reduce) return done()
    const from = angle, t0 = performance.now(), ms = 550
    const step = t => {
      const k = Math.min(1, (t - t0) / ms), e = 1 - Math.pow(1 - k, 3)
      if (k < 1) { apply(from + (target - from) * e); raf = requestAnimationFrame(step) } else done()
    }
    raf = requestAnimationFrame(step)
  }
  turn(angle, false)

  // drag / swipe to rotate; a tap still selects a muscle
  let x0 = null, a0 = 0
  wrap.addEventListener('pointerdown', e => { x0 = e.clientX; a0 = angle; wrap.dragged = false })
  wrap.addEventListener('pointermove', e => {
    if (x0 == null) return
    const dx = e.clientX - x0
    if (!wrap.dragged && Math.abs(dx) < 8) return
    if (!wrap.dragged) { wrap.dragged = true; try { wrap.setPointerCapture(e.pointerId) } catch {} }
    e.preventDefault(); cancelAnimationFrame(raf); apply(a0 + dx * 0.9)
  })
  const end = () => {
    if (x0 == null) return
    x0 = null
    if (wrap.dragged) { turn(Math.round(angle / 180) * 180, true); setTimeout(() => { wrap.dragged = false }, 0) }
  }
  wrap.addEventListener('pointerup', end); wrap.addEventListener('pointercancel', end)

  wrap.append(seg, stage)
  return wrap
}

export const bodyLabel = m => LABEL[m] || m

/**
 * The same front or back figure drawn on a canvas (for the share image), with worked muscles lit up.
 * load: {muscle: 0..1}. Draws the 200×440 figure at (x, y) scaled by `scale`.
 */
export function drawBody(g, x, y, scale, load, side = 'front', colors = {}) {
  const c = {skin: 'rgba(255,255,255,.22)', line: 'rgba(255,255,255,.55)', idle: 'rgba(255,255,255,.13)',
    lit: v => `rgba(255,214,10,${(0.4 + 0.6 * v).toFixed(2)})`, ...colors}
  const shapes = side === 'back' ? BACK : FRONT
  const halves = fn => { for (const flip of [false, true]) { g.save(); if (flip) { g.translate(200, 0); g.scale(-1, 1) } fn(); g.restore() } }
  g.save(); g.translate(x, y); g.scale(scale, scale)
  g.lineWidth = 3; g.strokeStyle = c.line; g.fillStyle = c.skin
  halves(() => { for (const d of SILHOUETTE) { const p = new Path2D(d); if (c.line) g.stroke(p); g.fill(p) } })
  halves(() => {
    for (const [m, d] of Object.entries(shapes)) { g.fillStyle = load[m] ? c.lit(load[m]) : c.idle; g.fill(new Path2D(d)) }
  })
  if (!c.line) return g.restore()   // flat shapes only
  g.strokeStyle = c.line; g.lineWidth = 2
  for (const [tag, at] of side === 'back' ? NAPE : FACE) {
    if (tag === 'path' && at.class === 'bm-hair') { g.fillStyle = c.line; g.fill(new Path2D(at.d)) }
    else if (tag === 'path') g.stroke(new Path2D(at.d))
    else { g.beginPath(); g.arc(at.cx, at.cy, at.r, 0, Math.PI * 2); g.fillStyle = c.line; g.fill() }
  }
  g.restore()
}
