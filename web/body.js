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

/**
 * style(muscle) -> {fill, stroke?, opacity?, title?}. onTap(muscle) makes muscles buttons.
 * Returns an <svg> with a front and a back figure.
 */
export function bodyMap({style, onTap, compact = false, label = 'Body map'}) {
  const svg = node('svg', {viewBox: '0 0 430 450', class: 'bodymap' + (compact ? ' compact' : ''), role: onTap ? 'group' : 'img', 'aria-label': label})
  ;[['Front', FRONT, 0], ['Back', BACK, 230]].forEach(([name, shapes, dx]) => {
    const fig = node('g', {transform: `translate(${dx} 0)`})
    // Outline first, then fill both halves over it, so no seam shows down the middle.
    for (const cls of ['bm-outline', 'bm-skin'])
      for (const flip of [false, true]) {
        const g = node('g', flip ? {transform: 'translate(200 0) scale(-1 1)'} : {})
        for (const d of SILHOUETTE) g.append(node('path', {d, class: cls}))
        fig.append(g)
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
          p.setAttribute('aria-label', s.title || LABEL[muscle])
          if (s.pressed != null) p.setAttribute('aria-pressed', s.pressed)
          p.addEventListener('click', () => onTap(muscle))
          p.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); onTap(muscle) } })
        }
        side.append(p)
      }
      fig.append(side)
    }
    const cap = node('text', {x: 100, y: 446, 'text-anchor': 'middle', class: 'bm-cap'}); cap.textContent = name.toUpperCase()
    fig.append(cap)
    svg.append(fig)
  })
  return svg
}

export const bodyLabel = m => LABEL[m] || m
