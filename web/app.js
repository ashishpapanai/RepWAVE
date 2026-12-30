import {Counter, SetEnd} from '../Zepp/page/counter.js'
import {find, rows, details} from './search.js'
import * as ai from './coach.js'
import {initPlan} from './plan.js'
import {recovery, READY} from './recovery.js'
import {days, summary, tcx, deliver, shareText, nativeShare, base64} from './share.js'
import {fitFile, exerciseCodes, nearest} from './fit.js'
import {topMuscles, title as postTitle, text as postText, calories as burned, postLog} from './post.js'
import {readiness as heartReadiness, advice as heartAdvice, sleep as sleepReadiness, outsideSets, ACTIVITY_NAME} from './hrv.js'
import * as setHr from './sethr.js'
import * as prog from './progress.js'
import {drawCard, stats as dayStats, duration as fmtDuration} from './card.js'
import {makeStrava} from './strava.js'
import {shortlist, planPrompt, planGrammar, parsePlan, slots, swapOptions, swapPrompt, swapGrammar, parseSwap} from './ai-plan.js'
import config from './config.js'
import {suggest as suggestWeight, GOALS} from './weights.js'
import {makeCalibration, fit as fitCounter, KEEP as CALIB_SETS} from './calibrate.js'
import {due as dueWorkouts} from './health.js'
import * as cloud from './cloud.js'
import {bodyMap, bodyLabel} from './body.js'
import {sessions, week as weekStats, muscleLoad, muscleChart} from './sessions.js'
import {suggest as suggestMoves, mainMuscles} from './stretches.js'

const $ = id => document.getElementById(id)
const el = (tag, props = {}, ...kids) => {
  const n = document.createElement(tag)
  for (const [k, v] of Object.entries(props)) k.includes('-') ? n.setAttribute(k, v) : (n[k] = v)
  n.append(...kids.filter(k => k != null))
  return n
}

// ---------- storage (shared "repwave" key with simulator.html) ----------
const read = (key, fallback) => { try { return JSON.parse(localStorage.getItem(key)) ?? fallback } catch { return fallback } }
const write = (key, value) => { try { localStorage.setItem(key, JSON.stringify(value)); return true } catch { return false } }
let sets = read('repwave', [])
if (!Array.isArray(sets)) sets = []
const prefs = Object.assign({gear: ['body only', 'dumbbell'], current: null, queue: [], mode: 'sensor'}, read('repwave.web', {}))
// Personal counter tuning from before the counter used gravity doesn't fit the new signal: learn again.
if (prefs.calibVersion !== 2) { prefs.calib = {}; prefs.calibVersion = 2 }
const savePrefs = () => write('repwave.web', prefs)
const saveSets = () => { if (!write('repwave', sets)) toast('Storage unavailable. Export CSV before leaving.') }

let toastTimer
function toast(text) {
  const t = $('toast'); t.textContent = text; t.hidden = false
  clearTimeout(toastTimer); toastTimer = setTimeout(() => { t.hidden = true }, 3200)
}
const css = name => getComputedStyle(document.documentElement).getPropertyValue(name).trim()

// ---------- tabs ----------
function go(tab) {
  if (!['home', 'coach', 'train', 'mine', 'log'].includes(tab)) tab = 'home'
  document.querySelectorAll('[data-tab]').forEach(s => { s.hidden = s.id !== tab })
  document.querySelectorAll('[data-go]').forEach(b => b.setAttribute('aria-selected', b.dataset.go === tab))
  if (location.hash.slice(1) !== tab) history.replaceState(null, '', '#' + tab)
  if (tab === 'log') renderLog()
  if (tab === 'coach') renderMuscles()
  if (tab === 'home') renderHome()
  if (tab === 'train') sizeCanvas($('wave'))
  scrollTo(0, 0)
}
document.querySelectorAll('[data-go]').forEach(b => b.onclick = () => go(b.dataset.go))
addEventListener('hashchange', () => go(location.hash.slice(1)))

// ---------- exercise details ----------
// Start and end photos (Free Exercise DB, public domain) looped like a GIF. Tap to pause.
// With reduced motion the two positions sit side by side instead.
// A few exercises have no photos of their own. These show a close match, and the caption says so.
const SIMILAR = {'Standing band curl': 'Standing Biceps Cable Curl', 'Kettlebell Overhead Triceps Extension': 'Standing Dumbbell Triceps Extension', 'Kettlebell deadlift': 'Barbell Deadlift'}
function photos(r) {
  const own = r.image || lookup(r.name)?.image, like = own ? null : SIMILAR[r.name], id = own || (like && lookup(like)?.image)
  return id ? {like, src: n => `web/img/${encodeURIComponent(id)}/${n}.webp`} : null
}
function demo(r, small = false) {
  const pic = photos(r)
  if (!pic) return null
  const {src, like} = pic
  const box = el('figure', {className: 'demo' + (small ? ' small' : ''), title: 'Tap to pause'})
  box.append(el('img', {src: src(0), alt: `${like || r.name}: start position`, loading: 'lazy', decoding: 'async'}),
    el('img', {src: src(1), alt: `${like || r.name}: end position`, loading: 'lazy', decoding: 'async'}),
    el('figcaption', {}, el('span', {textContent: 'Start'}), el('span', {textContent: 'End'})))
  if (like) box.append(el('small', {className: 'like', textContent: 'Similar move: ' + like}))
  box.onclick = () => box.classList.toggle('paused')
  return box
}
// Small looping demo for exercise lists. Opens the full one below its row.
function thumb(r, props = {}) {
  const pic = photos(r)
  if (!pic && !r.instructions?.length) return el('span', {className: 'noimg'})
  const img = n => el('img', {src: pic.src(n), alt: '', loading: 'lazy', decoding: 'async'})
  return el('button', {className: 'thumb', type: 'button', 'aria-label': `Show how to do ${r.name}`, 'aria-expanded': 'false', title: 'Show the movement', ...props},
    ...(pic ? [img(0), img(1)] : [el('span', {className: 'noimg', textContent: 'Steps'})]), el('span', {className: 'zoomicon', textContent: '⤢'}))
}
const steps = (r, open = false) => r.instructions?.length ? el('details', {className: 'steps', open}, el('summary', {textContent: 'How to do it'}),
  el('ol', {}, ...r.instructions.map(s => el('li', {textContent: s}))),
  r.mistake ? el('p', {className: 'muted', textContent: 'Watch for: ' + r.mistake}) : '') : null
// Opens or closes the row under a list item; one open row per list.
function toggleZoom(btn, ...kids) {
  const li = btn.closest('li'), list = li.parentElement, open = li.nextElementSibling?.classList.contains('zoom')
  list.querySelectorAll('li.zoom').forEach(z => z.remove())
  list.querySelectorAll('.thumb[aria-expanded=true]').forEach(t => t.setAttribute('aria-expanded', 'false'))
  if (open) return
  btn.setAttribute('aria-expanded', 'true')
  const z = el('li', {className: 'zoom'}, ...kids.filter(Boolean))
  li.after(z); z.scrollIntoView({block: 'nearest', behavior: 'smooth'})
}
const howThumb = r => thumb(r, {onclick: e => toggleZoom(e.currentTarget, demo(r), steps(r, true))})
// Warm-up moves or stretches for the exercises of a session: a closed list, each move opens to photos and steps.
const MOVES = {
  warm: ['Warm-up moves', 'About 30 seconds each, easy and controlled. Then do lighter sets of your first exercise.'],
  cool: ['Stretches for after', 'Optional. Hold each for 15–30 seconds on both sides. Mild tension is fine, pain is not.'],
}
function moveList(kind, names, open = false) {
  const list = suggestMoves(kind, mainMuscles(names.map(lookup)))
  if (!list.length) return null
  const [title, hint] = MOVES[kind]
  return el('details', {className: 'moves', open}, el('summary', {textContent: `${title} · ${list.length}`}),
    el('p', {className: 'muted', style: 'font-size:13.5px', textContent: hint}),
    ...list.map(r => el('details', {className: 'move'}, el('summary', {textContent: r.name}),
      demo(r, true), el('ol', {}, ...r.instructions.map(s => el('li', {textContent: s}))))))
}
const profileLabel = p => p === 'manual' ? 'Count manually' : 'Sensor counting'
function exerciseCard(hit, note) {
  const r = details(hit)
  const box = el('div', {className: 'result'})
  box.append(el('h2', {textContent: r.name}))
  if (note) box.append(el('p', {className: 'muted', textContent: note}))
  const pills = el('div')
  for (const t of [r.equipment, r.level, ...(r.primaryMuscles || []), profileLabel(r.profile)].filter(Boolean))
    pills.append(el('span', {className: 'tag', textContent: t}))
  box.append(pills)
  const d0 = demo(r); if (d0) box.append(d0)
  if (r.primaryMuscles?.length) {
    const prim = r.primaryMuscles, sec = r.secondaryMuscles || []
    box.append(bodyMap({compact: true, label: 'Muscles worked: ' + [...prim, ...sec].join(', '),
      style: m => prim.includes(m) ? {fill: css('--tint'), title: NAME[m] + ' · primary'} : sec.includes(m) ? {fill: css('--tint'), opacity: .4, title: NAME[m] + ' · secondary'} : null}),
      el('div', {className: 'legend', style: 'justify-content:flex-start'},
        el('span', {}, el('i', {style: 'background:var(--tint)'}), 'Primary'),
        ...(sec.length ? [el('span', {}, el('i', {style: 'background:var(--tint);opacity:.4'}), 'Secondary')] : [])))
  }
  box.append(el('p', {textContent: r.cue}))
  if (r.motion) box.append(el('p', {className: 'muted', textContent: 'Wrist motion: ' + r.motion}))
  if (r.mistake) box.append(el('p', {className: 'muted', textContent: 'Watch for: ' + r.mistake}))
  if (r.instructions?.length) {
    const d = el('details', {}, el('summary', {textContent: 'Full instructions'}))
    d.append(el('ol', {}, ...r.instructions.map(s => el('li', {textContent: s}))))
    box.append(d)
  }
  const actions = el('div', {className: 'row', style: 'margin-top:10px'})
  actions.append(el('button', {className: 'primary', textContent: 'Train this', onclick: () => { setCurrent(r); go('train') }}))
  actions.append(el('button', {className: 'ghost', textContent: 'Add to session', onclick: () => { addToQueue(r); toast(r.name + ' added to session') }}))
  const fav = el('button', {className: 'ghost', textContent: myPlan.isFavorite(r.name) ? 'Saved ✓' : 'Save', onclick: () => {
    fav.textContent = myPlan.toggleFavorite(r.name) ? 'Saved ✓' : 'Save'
  }})
  actions.append(fav)
  box.append(actions)
  if (r.alternatives?.length) {
    box.append(el('h3', {textContent: 'Related'}))
    const alt = el('div', {className: 'row'})
    for (const name of [...r.alternatives, r.progression].filter(Boolean))
      alt.append(el('button', {className: 'chip', textContent: name, onclick: () => show(rows.find(x => x.name === name))}))
    box.append(alt)
  }
  if (r.source?.startsWith('https')) box.append(el('small', {}, el('a', {href: r.source, target: '_blank', rel: 'noopener', textContent: 'Source: Free Exercise DB'})))
  return box
}
const show = (hit, note) => $('answer').replaceChildren(exerciseCard(hit, note))

function choiceList(hits, title) {
  const box = el('div', {className: 'result'}, el('p', {className: 'muted', textContent: title}))
  const list = el('div', {className: 'row'})
  for (const h of hits) list.append(el('button', {className: 'chip', textContent: h.name, onclick: () => show(h)}))
  box.append(list)
  return box
}

// ---------- find ----------
const EXAMPLES = ['standing arm exercise with a resistance band', 'rear delts with dumbbells without a bench', 'squats with no equipment', 'standing dumbbell shoulder exercise']
for (const q of EXAMPLES) $('examples').append(el('button', {className: 'chip', textContent: q, onclick: () => { $('ask').value = q; ask() }}))

async function ask() {
  const q = $('ask').value.trim()
  const out = $('answer')
  if (!q) return
  let {hits, reason} = find(q)
  if (!hits.length && q.length > 3) {
    const words = q.toLowerCase().split(/\s+/)
    hits = rows.filter(r => words.every(w => r.name.toLowerCase().includes(w))).slice(0, 9)
    if (hits.length) reason = undefined
  }
  if (reason === 'medical') return out.replaceChildren(el('div', {className: 'result'}, el('p', {className: 'warn', textContent: 'For pain, injury or a medical condition, check with a qualified professional first. You can still describe the movement and equipment, for example "seated band row".'})))
  if (!hits.length) return out.replaceChildren(el('div', {className: 'result'}, el('p', {textContent: 'No clear match. Name a movement or muscle and your equipment, for example "dumbbell row" or "bodyweight squat". Or browse the Library.'})))
  if (hits.length === 1) return show(hits[0])
  if (hits.length > 9) return out.replaceChildren(choiceList(hits.slice(0, 9), `${hits.length} matches. Add equipment or position to narrow it down, or pick one:`))
  if (!ai.ready()) {
    const box = choiceList(hits, `${hits.length} matches. Pick one, or load the on-device AI to choose for you.`)
    return out.replaceChildren(box)
  }
  out.replaceChildren(el('div', {className: 'result'}, el('p', {className: 'muted', textContent: 'Thinking on this device…'})))
  try {
    const i = await ai.choose(q, hits)
    if (i < 0) return out.replaceChildren(choiceList(hits, 'The model wasn\'t sure. Pick one:'))
    out.replaceChildren(exerciseCard(hits[i], 'Picked by the on-device model from ' + hits.length + ' catalog matches.'),
      choiceList(hits.filter((_, j) => j !== i), 'Other matches'))
  } catch (e) {
    out.replaceChildren(choiceList(hits, 'The model failed (' + e.message + '). Pick one:'))
  }
}
$('askForm').onsubmit = e => { e.preventDefault(); ask() }

// ---------- on-device model ----------
function aiUi(state, progress) {
  $('aiState').textContent = state
  $('aiBar').hidden = progress == null
  if (progress != null) $('aiBar').firstElementChild.style.width = Math.round(progress * 100) + '%'
  $('aiLoad').hidden = ai.ready()
  $('aiRemove').hidden = !ai.ready()
}
const isCloud = () => !!cloud.PROVIDERS[prefs.model]
const tierOf = () => ai.MODELS[prefs.model] ? prefs.model : 'standard'
$('aiModel').append(el('optgroup', {label: 'On this device (offline)'}, ...Object.entries(ai.MODELS).map(([k, m]) => el('option', {value: k, textContent: `${m.label} · ${m.size}`}))),
  el('optgroup', {label: 'Your API key (online)'}, ...Object.entries(cloud.PROVIDERS).map(([k, m]) => el('option', {value: k, textContent: m.label}))))
$('aiModel').value = isCloud() ? prefs.model : tierOf()
function modelNote() {
  const c = isCloud()
  for (const id of ['aiLoad', 'aiBar']) if (c) $(id).hidden = true
  $('aiRemove').hidden = c || !ai.ready()
  $('aiKeyBox').hidden = !c
  if (c) {
    const p = cloud.PROVIDERS[prefs.model], has = cloud.saved(prefs.model)
    $('aiKey').value = ''; $('aiKey').placeholder = has ? 'Saved · paste to replace' : p.keyHint
    $('aiKeyModel').value = cloud.model(prefs.model); $('aiKeyForget').hidden = !has
    $('aiKeyLink').href = p.console
    $('aiState').textContent = has ? 'Key saved' : 'No key'
    $('aiModelNote').textContent = `Uses ${p.label} with your own key: the strongest plans and swaps, but needs internet and costs a little per request.`
    return
  }
  $('aiModelNote').textContent = tierOf() === 'large'
    ? 'Better sessions and swaps. Needs a recent phone or a laptop with 4 GB free memory; slower on older phones.'
    : 'Fast on any phone. Good for picking exercises; sessions are simpler.'
}
modelNote()
async function refreshCached() {
  if (isCloud() || (ai.ready() && ai.tier() === tierOf())) return
  const c = await ai.isCached(tierOf())
  $('aiState').textContent = c ? 'Downloaded' : 'Not loaded'
  $('aiLoad').textContent = c ? 'Load model' : `Download and load · ${ai.MODELS[tierOf()].size}`
  $('aiLoad').hidden = false; $('aiRemove').hidden = !c
}
$('aiModel').onchange = () => { prefs.model = $('aiModel').value; savePrefs(); modelNote(); if (!isCloud()) refreshCached() }
$('aiKeySave').onclick = () => {
  try { cloud.save(prefs.model, $('aiKey').value, $('aiKeyModel').value); modelNote(); toast('Key saved on this device') } catch (e) { toast(e.message) }
}
$('aiKeyForget').onclick = () => { cloud.forget(prefs.model); modelNote(); toast('Key removed') }
async function loadModel() {
  $('aiLoad').disabled = true
  aiUi('Downloading…', 0)
  try {
    await ai.load(tierOf(), p => aiUi(p < 1 ? `Downloading ${Math.round(p * 100)}%` : 'Starting…', p))
    aiUi('Ready, offline')
    toast('Model loaded. It runs only in this tab.')
    return true
  } catch (e) {
    aiUi('Failed')
    toast('Could not load the model: ' + e.message)
    return false
  } finally { $('aiLoad').disabled = false }
}
$('aiLoad').onclick = async () => { if (await loadModel() && $('ask').value.trim()) ask() }
$('aiRemove').onclick = async () => { await ai.unload(tierOf()); aiUi('Not loaded'); refreshCached(); toast('Model removed from this browser') }
refreshCached()
modelNote()
/** Make sure a model is loaded, asking before a download. */
async function needModel(what) {
  if (isCloud()) { if (cloud.saved(prefs.model)) return true; toast('Add your API key in On-device AI first'); $('aiModel').scrollIntoView({block: 'center'}); return false }
  if (ai.ready() && ai.tier() === tierOf()) return true
  const m = ai.MODELS[tierOf()]
  if (!(await ai.isCached(tierOf())) && !confirm(`${what} uses the on-device AI model (${m.label}, ${m.size} download, once). Download it now?`)) return false
  return loadModel()
}

// ---------- session builder ----------
const GEAR = [['Bodyweight', ['body only']], ['Dumbbells', ['dumbbell']], ['Bands', ['bands']], ['Kettlebells', ['kettlebells']],
  ['Barbell', ['barbell', 'e-z curl bar']], ['Cable', ['cable']], ['Machines', ['machine']]]
for (const [label, values] of GEAR) {
  const b = el('button', {className: 'chip', textContent: label, type: 'button'})
  const on = () => values.every(v => prefs.gear.includes(v))
  b.setAttribute('aria-pressed', on())
  b.onclick = () => {
    prefs.gear = on() ? prefs.gear.filter(g => !values.includes(g)) : [...prefs.gear, ...values]
    b.setAttribute('aria-pressed', on()); savePrefs()
  }
  $('gear').append(b)
}
// Muscle picker. Values are the catalog's primaryMuscles names.
const MUSCLES = [
  ['Push', [['chest', 'Chest'], ['shoulders', 'Shoulders'], ['triceps', 'Triceps']]],
  ['Pull', [['lats', 'Lats'], ['middle back', 'Middle back'], ['traps', 'Traps'], ['biceps', 'Biceps'], ['forearms', 'Forearms']]],
  ['Legs', [['quadriceps', 'Quads'], ['hamstrings', 'Hamstrings'], ['glutes', 'Glutes'], ['calves', 'Calves'], ['adductors', 'Adductors'], ['abductors', 'Abductors']]],
  ['Core', [['abdominals', 'Abs'], ['lower back', 'Lower back']]],
]
const ORDER = MUSCLES.flatMap(([, m]) => m.map(([v]) => v))
const NAME = Object.fromEntries(MUSCLES.flatMap(([, m]) => m))
// Presets list muscles in the order they're trained: big compound groups first.
const PRESETS = [
  ['Full body', ['quadriceps', 'chest', 'lats', 'shoulders', 'hamstrings', 'middle back', 'biceps', 'triceps']],
  ['Upper', ['chest', 'lats', 'shoulders', 'middle back', 'biceps', 'triceps']],
  ['Lower', ['quadriceps', 'hamstrings', 'glutes', 'calves', 'adductors']],
  ['Push', ['chest', 'shoulders', 'triceps']],
  ['Pull', ['lats', 'middle back', 'biceps', 'traps', 'forearms']],
  ['Arms', ['biceps', 'triceps', 'forearms']],
  ['Core', ['abdominals', 'lower back']],
]
if (!Array.isArray(prefs.muscles) || !prefs.muscles.length) prefs.muscles = [...PRESETS[0][1]]
function renderMuscles() {
  const box = $('muscles'), recAll = recovery(withOutside(), rows); box.replaceChildren()
  for (const [group, list] of MUSCLES) {
    const fs = el('fieldset', {}, el('legend', {textContent: group}))
    const row = el('div', {className: 'row'})
    for (const [value, label] of list) {
      const rec = recAll[value]
      const b = el('button', {className: 'chip' + (rec && rec.pct < READY ? ' tired' : ''), type: 'button', textContent: label,
        title: rec && rec.pct < READY ? `${rec.pct}% recovered, ready in about ${rec.readyIn} h` : 'Recovered'})
      b.setAttribute('aria-pressed', prefs.muscles.includes(value))
      b.onclick = () => {
        prefs.muscles = prefs.muscles.includes(value) ? prefs.muscles.filter(m => m !== value) : [...prefs.muscles, value]
        savePrefs(); renderMuscles()
      }
      row.append(b)
    }
    fs.append(row); box.append(fs)
  }
  $('musclesMap').replaceChildren(bodyMap({key: 'picker', label: 'Tap muscles to select them',
    style: m => {
      const on = prefs.muscles.includes(m), rec = recAll[m], tired = rec && rec.pct < READY
      const title = `${NAME[m] || m}${on ? ' · selected' : ''}${tired ? ` · ${rec.pct}% recovered, ready in about ${rec.readyIn} h` : ''}`
      return on ? {fill: css('--tint'), title, pressed: true} : tired ? {fill: css('--orange'), opacity: .55, title, pressed: false} : {title, pressed: false}
    },
    onTap: m => { prefs.muscles = prefs.muscles.includes(m) ? prefs.muscles.filter(x => x !== m) : [...prefs.muscles, m]; savePrefs(); renderMuscles() }}))
  $('muscleCount').textContent = `· ${prefs.muscles.length} selected`
  $('focus').querySelectorAll('button').forEach(b => {
    const set = b.textContent === 'Recovered' ? recoveredMuscles() : PRESETS.find(p => p[0] === b.textContent)[1]
    b.setAttribute('aria-pressed', set.length === prefs.muscles.length && set.every(m => prefs.muscles.includes(m)))
  })
}
// Big compound groups first, skipping anything still recovering.
function recoveredMuscles() {
  const rec = recovery(withOutside(), rows)
  return PRESETS[0][1].concat(['glutes', 'traps', 'calves', 'abdominals']).filter(m => !rec[m] || rec[m].pct >= READY)
}
$('focus').append(el('button', {className: 'chip', type: 'button', textContent: 'Recovered', title: 'Only muscles that are about 80% recovered or more', onclick: () => {
  prefs.muscles = recoveredMuscles(); savePrefs(); renderMuscles()
  toast(prefs.muscles.length ? `${prefs.muscles.length} recovered muscle groups selected` : 'Everything is still recovering. Rest day?')
}}))
for (const [label, set] of PRESETS)
  $('focus').append(el('button', {className: 'chip', type: 'button', textContent: label, onclick: () => { prefs.muscles = [...set]; savePrefs(); renderMuscles() }}))
renderMuscles()

let seed = 1, lastPlan = []
const rand = () => ((seed = Math.imul(seed, 1664525) + 1013904223 >>> 0) / 4294967296)
function plan() {
  if (!prefs.gear.length) return toast('Pick at least one type of equipment')
  if (!prefs.muscles.length) return toast('Pick at least one muscle')
  const count = {20: 3, 30: 4, 45: 5, 60: 6}[$('minutes').value], setsPer = +$('setsPer').value
  // Keep the order the person chose for presets, otherwise body order. Cycle if fewer muscles than slots.
  const picked = prefs.muscles.slice().sort((a, b) => ORDER.indexOf(a) - ORDER.indexOf(b))
  const chosenOrder = PRESETS.some(p => p[1].join() === prefs.muscles.join()) ? prefs.muscles : picked
  const targets = Array.from({length: count}, (_, i) => chosenOrder[i % chosenOrder.length])
  const chosen = [], missing = new Set()
  for (const muscle of targets) {
    const pool = rows.filter(r => r.primaryMuscles[0] === muscle && prefs.gear.includes(r.equipment) && r.level !== 'expert' && !chosen.includes(r))
    // Prefer sensor-countable, beginner-friendly lifts that also hit other selected muscles.
    const score = r => (r.profile !== 'manual') * 2 + (r.level === 'beginner') +
      0.6 * r.secondaryMuscles.filter(m => prefs.muscles.includes(m)).length + rand() * 2.5
    const best = pool.map(r => [score(r), r]).sort((a, b) => b[0] - a[0])[0]
    if (best) chosen.push(best[1]); else missing.add(muscle)
  }
  const notes = []
  if (missing.size) notes.push(`No ${[...missing].map(m => NAME[m].toLowerCase()).join(', ')} exercise with your equipment.`)
  const skipped = chosenOrder.slice(count)
  if (skipped.length) notes.push(`${count} exercises fit in ${$('minutes').value} min, so ${skipped.map(m => NAME[m].toLowerCase()).join(', ')} ${skipped.length > 1 ? 'were' : 'was'} left out. Choose more time to include them.`)
  renderPlan(chosen.map(r => ({row: r, sets: setsPer, reps: null})), notes)
  $('shuffle').hidden = false
}
function renderPlan(items, notes = [], byAI = false) {
  lastPlan = items
  const out = $('planOut')
  if (!items.length) return out.replaceChildren(el('p', {className: 'result', textContent: 'No exercises fit those muscles with that equipment. Add equipment or pick other muscles.'}))
  const list = el('ul', {className: 'plain plan-list'})
  items.forEach((it, i) => {
    const r = it.row
    list.append(el('li', {}, howThumb(r),
      el('div', {style: 'min-width:0'}, el('b', {textContent: r.name}), el('br'),
        el('span', {className: 'tag tint', textContent: NAME[r.primaryMuscles[0]] || r.primaryMuscles[0]}),
        el('small', {textContent: ` ${it.sets} × ${it.reps || (prefs.profile ? GOALS[prefs.profile.goal].range.join('–') : '8–12')}${(w => w?.kg ? ` @ ${w.kg} kg` : '')(weightFor(r))} · ${r.equipment === 'body only' ? 'bodyweight' : r.equipment}${r.profile === 'manual' ? ' · tap count' : ''}`}),
        el('div', {className: 'opts'},
          el('select', {'aria-label': 'Rest after each set', onchange: e => { it.rest = +e.target.value || null }},
            ...[['', 'Rest: usual'], ['45', 'Rest 45 s'], ['60', 'Rest 1 min'], ['90', 'Rest 90 s'], ['120', 'Rest 2 min'], ['180', 'Rest 3 min']].map(([v, t]) => el('option', {value: v, textContent: t, selected: String(it.rest || '') === v}))),
          el('button', {className: 'chip', 'aria-pressed': !!it.warmup, textContent: it.warmup ? '✓ 2 warm-ups' : '+ Warm-up', onclick: () => { it.warmup = it.warmup ? 0 : 2; renderPlan(items, notes, byAI) }}),
          ...(i < items.length - 1 ? [el('button', {className: 'chip', 'aria-pressed': !!it.group && it.group === items[i + 1].group,
            textContent: it.group && it.group === items[i + 1].group ? '✓ Superset with next' : '⇄ Superset with next',
            onclick: () => { const on = it.group && it.group === items[i + 1].group; if (on) { items[i + 1].group = null; if (!items.some((x, k) => k !== i && x.group === it.group)) it.group = null } else { const g = it.group || items[i + 1].group || 'g' + Date.now() % 1e6; it.group = items[i + 1].group = g } renderPlan(items, notes, byAI) }})] : []))),
      el('div', {className: 'acts'},
        el('button', {className: 'ghost', textContent: 'Swap', 'aria-label': 'Swap ' + r.name, onclick: () => swap(r, nr => { items[i] = {...it, row: nr}; renderPlan(items, notes, byAI) })}),
        el('button', {className: 'ghost', textContent: 'Details', onclick: () => { show(r); $('answer').scrollIntoView({behavior: 'smooth'}) }}),
        el('button', {className: 'ghost danger', textContent: '×', title: 'Remove', 'aria-label': 'Remove ' + r.name, onclick: () => { items.splice(i, 1); renderPlan(items, notes, byAI) }}))))
  })
  list.append(el('li', {className: 'add'}, el('button', {className: 'ghost', textContent: '+ Add exercise', onclick: () => addExercise(items, nr => {
    items.push({row: nr, sets: items[0]?.sets || 3, reps: items[0]?.reps}); renderPlan(items, notes, byAI)
  })})))
  const routine = () => items.map(it => ({name: it.row.name, sets: it.sets, reps: it.reps, rest: it.rest, warmup: it.warmup, group: it.group}))
  out.replaceChildren(el('div', {className: 'result'},
    byAI ? el('p', {className: 'muted', style: 'font-size:13px', textContent: `Built by ${byAI.by} from ${byAI.n} catalog exercises that fit your equipment. Swap anything you don't like.`}) : '',
    moveList('warm', items.map(it => it.row.name)), list, moveList('cool', items.map(it => it.row.name)),
    ...notes.map(n => el('p', {className: 'muted', style: 'font-size:13.5px', textContent: n})),
    el('p', {className: 'muted', style: 'font-size:13.5px', textContent: 'A general starting point: stop each set with 1–3 reps left in reserve (RPE 7–9) and rest 60–120 s. Pick a weight you can control.'}),
    el('div', {className: 'row'},
      el('button', {className: 'primary', textContent: 'Start session', style: 'min-height:52px', onclick: () => startRoutine(routine())}),
      el('button', {className: 'ghost', textContent: 'Save as routine', onclick: () => myPlan.saveRoutine(routine(), byAI ? ($('planAsk').value.trim().slice(0, 40) || 'AI session') : suggestName())}))))
}

// AI session: the model chooses exercises, order, sets and reps from a shortlist.
$('planAI').onclick = async () => {
  if (!prefs.gear.length) return toast('Pick at least one type of equipment')
  if (!(await needModel('Building with AI'))) return
  const minutes = +$('minutes').value, m = isCloud() ? {pool: 48, label: cloud.PROVIDERS[prefs.model].label} : ai.info()
  const tired = Object.entries(recovery(withOutside(), rows, Date.now())).filter(([, r]) => r.pct < 60).map(([k]) => k)
  let request = $('planAsk').value.trim()
  if (!request && prefs.muscles.length) request = 'Focus on ' + prefs.muscles.map(x => NAME[x].toLowerCase()).join(', ')
  // keep the shortlist to muscles the request names when it names any, else everything
  const wanted = ORDER.filter(k => new RegExp('\\b(' + [k, NAME[k], ...(SYN[k] || [])].join('|') + ')', 'i').test(request))
  const gearRows = wanted.length ? rows.filter(r => wanted.includes(r.primaryMuscles[0])) : rows
  const pool = shortlist(gearRows, {gear: prefs.gear, size: m.pool, avoid: tired, seed: Date.now() & 0xffff})
  if (pool.length < 2) return toast('Not enough exercises for that with your equipment')
  const {system, user} = planPrompt(request, pool, {minutes, avoid: tired})
  const btn = $('planAI'); btn.disabled = true; $('planAINote').textContent = 'Thinking on this device…'
  try {
    const t0 = performance.now()
    const text = isCloud() ? await cloud.ask(prefs.model, system, user, cloud.planSchema(pool.length))
      : await ai.complete(ai.chat(system, user), planGrammar(pool.length, slots(minutes) + 1), 30 * (slots(minutes) + 1))
    const items = parsePlan(text, pool, minutes)
    renderPlan(items, [], {n: pool.length, by: m.label})
    $('planAINote').textContent = `Done in ${Math.round((performance.now() - t0) / 1000)} s`
    $('shuffle').hidden = true
  } catch (e) {
    $('planAINote').textContent = ''
    toast(e.message + '. Try again or use Quick build.')
  } finally { btn.disabled = false }
}
const SYN = {chest: ['pec', 'push'], shoulders: ['delt', 'shoulder', 'push', 'upper'], triceps: ['tricep', 'push', 'arm', 'upper'], biceps: ['bicep', 'curl', 'pull', 'arm', 'upper'],
  lats: ['lat', 'back', 'pull', 'upper'], 'middle back': ['back', 'row', 'pull', 'upper'], 'lower back': ['back', 'lower'], forearms: ['grip', 'forearm', 'arm'], traps: ['trap', 'upper'],
  quadriceps: ['quad', 'leg', 'squat', 'lower'], hamstrings: ['hamstring', 'leg', 'lower'], glutes: ['glute', 'butt', 'leg', 'lower'], calves: ['calf', 'calves', 'leg', 'lower'],
  abdominals: ['abs', 'core'], adductors: ['adductor', 'inner thigh', 'leg'], abductors: ['abductor', 'outer thigh', 'leg']}

// ---------- swap ----------
// Add to a planned session (Smart plan or AI coach): recovered muscles and your equipment first;
// typing searches the whole catalog by name or muscle.
function addExercise(items, onPick) {
  const dlg = $('swapDlg'), have = new Set(items.map(it => it.row.name)), rec = recovery(withOutside(), rows)
  const score = r => (rec[r.primaryMuscles[0]]?.pct ?? 100) + (prefs.gear.includes(r.equipment) ? 100 : 0)
  const base = rows.filter(r => !have.has(r.name)).sort((a, b) => score(b) - score(a))
  $('swapTitle').textContent = 'Add exercise'
  $('swapFrom').textContent = 'Exercises for recovered muscles and equipment you have come first. Type to search everything.'
  $('swapAsk').hidden = true; $('swapNote').textContent = ''
  const q = $('swapWhy'); q.value = ''; q.placeholder = 'Search, e.g. rear delt, cable, squat'
  const render = () => {
    const words = q.value.toLowerCase().split(/\s+/).filter(Boolean)
    const hits = base.filter(r => words.every(w => (r.name + ' ' + r.equipment + ' ' + r.primaryMuscles.map(m => NAME[m] || m).join(' ')).toLowerCase().includes(w))).slice(0, 40)
    $('swapList').replaceChildren(...hits.map(r => el('li', {tabIndex: 0, role: 'button',
      onclick: () => { dlg.close(); onPick(r); toast(`Added ${r.name}`) }, onkeydown: e => { if (e.key === 'Enter') e.currentTarget.click() }},
      thumb(r, {onclick: e => { e.stopPropagation(); toggleZoom(e.currentTarget, demo(r), steps(r), el('button', {className: 'primary', textContent: `Add ${r.name}`, onclick: () => { dlg.close(); onPick(r); toast(`Added ${r.name}`) }})) }, onkeydown: e => e.stopPropagation()}),
      el('div', {style: 'min-width:0'}, el('b', {textContent: r.name}), el('br'),
        el('small', {className: 'muted', textContent: `${NAME[r.primaryMuscles[0]] || r.primaryMuscles[0]} · ${r.equipment === 'body only' ? 'bodyweight' : r.equipment}${(rec[r.primaryMuscles[0]]?.pct ?? 100) < READY ? ' · still recovering' : ''}`})))))
    if (!hits.length) $('swapList').replaceChildren(el('li', {textContent: 'Nothing matches. Try another word.'}))
  }
  q.oninput = render
  render()
  dlg.showModal()
}

function swap(row, onPick) {
  $('swapTitle').textContent = 'Swap exercise'; $('swapAsk').hidden = false; $('swapWhy').oninput = null
  $('swapWhy').placeholder = 'Why? e.g. shoulder hurts, no bench'
  const dlg = $('swapDlg'), options = swapOptions(row, rows, {gear: prefs.gear})
  $('swapFrom').textContent = `Replacing ${row.name}. Same main muscle (${(NAME[row.primaryMuscles[0]] || '').toLowerCase()}), equipment you have first.`
  $('swapWhy').value = ''; $('swapNote').textContent = ai.ready() || isCloud() ? '' : 'Pick one below, or type a reason and ask the on-device AI.'
  const render = (aiPicks = []) => {
    const order = [...aiPicks, ...options.filter(o => !aiPicks.includes(o))]
    $('swapList').replaceChildren(...order.map(r => el('li', {className: aiPicks.includes(r) ? 'ai' : '', tabIndex: 0, role: 'button',
      onclick: () => { dlg.close(); onPick(r); toast(`Swapped in ${r.name}`) },
      onkeydown: e => { if (e.key === 'Enter') e.currentTarget.click() }},
      thumb(r, {onclick: e => { e.stopPropagation(); const li = e.currentTarget.closest('li'); toggleZoom(e.currentTarget, demo(r), steps(r), el('button', {className: 'primary', textContent: `Use ${r.name}`, onclick: () => li.click()})) }, onkeydown: e => e.stopPropagation()}),
      el('div', {style: 'min-width:0'}, el('b', {textContent: r.name}), el('br'),
        el('small', {className: 'muted', textContent: `${r.equipment === 'body only' ? 'bodyweight' : r.equipment} · ${r.level}${prefs.gear.includes(r.equipment) ? '' : ' · needs other equipment'}`})))))
  }
  render()
  $('swapAsk').onclick = async e => {
    e.preventDefault()
    if (!options.length) return
    if (!(await needModel('Swapping with AI'))) return
    $('swapAsk').disabled = true; $('swapNote').textContent = 'Thinking on this device…'
    try {
      const {system, user} = swapPrompt($('swapWhy').value.trim(), row, options)
      const picks = isCloud() ? (JSON.parse(await cloud.ask(prefs.model, system.replace('separated by commas', 'as JSON {"picks":[...]}'), user, cloud.swapSchema(options.length))).picks || []).map(i => options[i - 1]).filter((r, i, a) => r && a.indexOf(r) === i).slice(0, 3)
        : parseSwap(await ai.complete(ai.chat(system, user), swapGrammar(options.length), 12), options)
      render(picks); $('swapNote').textContent = picks.length ? 'AI picks are at the top. Tap one to swap.' : 'The model was unsure. Pick one below.'
    } catch (err) { $('swapNote').textContent = 'AI failed: ' + err.message + '. Pick one below.' }
    finally { $('swapAsk').disabled = false }
  }
  if (!options.length) $('swapList').replaceChildren(el('li', {textContent: 'No other exercises for this muscle in the catalog.'}))
  dlg.showModal()
}

$('plan').onclick = () => { seed = 1; plan() }
$('shuffle').onclick = () => { seed = (Date.now() & 0xffff) + 7; plan() }

// ---------- train ----------
const lookup = name => rows.find(r => r.name === name) || rows.find(r => r.name.toLowerCase() === String(name).toLowerCase())
const loadOf = list => muscleLoad(list, name => lookup(name) || nearest(name, rows))
const chartOf = list => muscleChart(loadOf(list), bodyLabel)
let current = prefs.current && lookup(prefs.current) || null
let mode = prefs.mode
let setTimes = null
let setEnd = null
let counter = null, running = false, armed = false, rawMode = false, started = 0, lastRep = 0, tick = null, wake = null, gotMotion = false, wave = []
const COUNTDOWN = 3, IDLE_END = 8, AUTOSAVE = 5
let motionGranted = false, autosaveTimer = null
// Where to wear the phone so it moves like a wrist-worn watch would.
const TIPS = {
  arc: 'Strap the phone to the forearm of the arm that moves, close to the wrist. Do one arm at a time for one-arm moves.',
  press: 'Strap the phone to your forearm, close to the wrist, on the arm that presses.',
  pull: 'Strap the phone to the forearm of the pulling arm, close to the wrist.',
  lower: 'Strap the phone to your upper arm or forearm, or wear it tight against your chest. Your torso has to carry it up and down.',
  mixed: 'Strap the phone to the forearm of the arm that moves the most, close to the wrist.',
  manual: 'The wrist barely moves in this exercise, so the sensor can miss reps. Tap to count is more reliable.',
}
const say = text => { if (!prefs.speak) return; try { speechSynthesis.cancel(); speechSynthesis.speak(new SpeechSynthesisUtterance(String(text))) } catch {} }
$('speak').checked = !!prefs.speak
if (prefs.handsFree === undefined) prefs.handsFree = true
$('handsFree').checked = prefs.handsFree
$('handsFree').onchange = () => { prefs.handsFree = $('handsFree').checked; savePrefs() }
$('restLen').value = String(prefs.rest || 60)
$('restLen').onchange = () => { prefs.rest = +$('restLen').value; savePrefs() }
$('speak').onchange = () => { prefs.speak = $('speak').checked; savePrefs(); if (prefs.speak) say('Rep count on') }
const th = $('th'), cd = $('cd')

function setCurrent(r) {
  current = lookup(r.name) || r
  prefs.current = current.name; savePrefs()
  $('tName').textContent = current.name
  $('tMeta').replaceChildren(...metaTags(current).map(([t, cls]) => el('span', {className: 'tag ' + (cls || ''), textContent: t})))
  $('tCue').textContent = current.cue || ''
  $('tDemo').replaceChildren(...[demo(current, true), steps(current)].filter(Boolean))
  const tuned = prefs.calib?.[current.name]
  th.value = tuned?.th ?? current.threshold ?? 0.2; cd.value = tuned?.cd ?? current.cooldown ?? 1.1
  try { renderCalib() } catch {}   // not ready yet during startup
  syncSliders()
  $('strapTip').textContent = (TIPS[current.profile] || TIPS.mixed) + ' A phone lying on the bench or loose in a pocket can\'t count reps.'
  setMode(current.profile === 'manual' ? 'tap' : prefs.mode)
  if (typeof renderSuggest === 'function' && $('tSuggest')) try { renderSuggest() } catch {}
  if (current.profile === 'manual') $('tCue').textContent += ' The wrist barely moves in this exercise, so tap to count (or try the sensor anyway).'
  renderQueue()
}
const REGION = {quadriceps: 'Lower body', hamstrings: 'Lower body', glutes: 'Lower body', calves: 'Lower body', adductors: 'Lower body', abductors: 'Lower body',
  abdominals: 'Core', 'lower back': 'Core', neck: 'Upper body'}
// Compact catalog facts for the train card, e.g. LOWER BODY · UNILATERAL · BARBELL · SENSOR
function metaTags(r) {
  const muscle = r.primaryMuscles?.[0]
  const tags = []
  if (muscle) tags.push([REGION[muscle] || 'Upper body'])
  if (/one.?arm|one.?leg|single|alternat|unilateral|split squat|lunge|step.?up/i.test(r.name)) tags.push(['Unilateral'])
  if (r.equipment && r.equipment !== 'other') tags.push([r.equipment === 'body only' ? 'Bodyweight' : r.equipment])
  tags.push(r.profile === 'manual' ? ['Tap to count'] : ['Sensor counting', 'tint'])
  return tags
}
function syncSliders() { $('thOut').textContent = (+th.value).toFixed(2); $('cdOut').textContent = (+cd.value).toFixed(2) }
th.oninput = cd.oninput = () => { syncSliders(); if (!running) drawWave() }
// Three ways to count: strap the phone on (sensor), a compatible watch, or manual (tap or type).
function setMode(m) {
  mode = m
  document.querySelectorAll('[data-mode]').forEach(b => b.setAttribute('aria-pressed', b.dataset.mode === m))
  const watch = m === 'watch'
  $('watchPanel').hidden = !watch
  for (const id of ['gauge', 'tStart', 'tEnd']) { const e = $(id); if (e) (id === 'gauge' ? e.closest('.split') : e).hidden = watch }
  $('tStart').closest('.actions').hidden = watch
  $('tType').hidden = m !== 'tap' || running
  if (watch) { $('strap').hidden = true; $('tapPad').hidden = true; renderWatchPanel(); return }
  $('tapPad').hidden = m !== 'tap'
  $('tapPad').textContent = running ? 'Tap for each rep' : 'Start the set, then tap here for each rep'
  $('wave').hidden = m === 'tap'
  $('strap').hidden = m === 'tap' || running
  $('scopeAxis').textContent = m === 'tap' ? 'Tap' : 'Live'
  if (m !== 'tap') requestAnimationFrame(() => { sizeCanvas($('wave')); drawWave() })
}
function renderWatchPanel() {
  const t = $('wpText'), b = $('tWatch')
  if (typeof WEAR === 'undefined' || !WEAR) {
    b.hidden = true
    t.textContent = window.Capacitor?.isNativePlatform?.() ? 'Connecting to your watch…'
      : /iphone|ipad|mac/i.test(navigator.userAgent) ? 'Apple Watch counting is in the RepWave iPhone app. In the browser, strap your phone on or log manually.'
      : 'Watch counting needs the RepWave Android app with a Wear OS watch (Pixel Watch, Galaxy Watch…). In the browser, strap your phone on or log manually.'
    return
  }
  if ($('tWatch').dataset.state === 'none' || !wearName) { b.hidden = true; t.textContent = 'No watch connected. Install RepWave on a Wear OS watch and keep it near this phone. The install guide is on the RepWave website.'; return }
  b.hidden = false
  t.textContent = wearMissing ? `RepWave isn't on ${wearName} yet.` : `${wearName} counts the reps, the set ends by itself, and it shows up here live.`
}
document.querySelectorAll('[data-mode]').forEach(b => b.onclick = () => {
  if (running) return
  prefs.mode = b.dataset.mode; savePrefs(); setMode(b.dataset.mode)
})
$('tPick').onclick = () => { go('coach'); $('ask').focus() }
// Manual: skip counting and type the set.
$('tType').onclick = () => {
  if (!current) return toast('Pick an exercise first')
  const last = [...sets].reverse().find(s => s.exercise === current.name), w = weightFor(current)
  setTimes = null
  $('rReps').value = ''; $('rKg').value = (w?.kg ?? last?.weight_kg) ?? ''; $('rRpe').value = ''
  $('review').hidden = false; $('rReps').focus(); $('review').scrollIntoView({behavior: 'smooth', block: 'center'})
}

function sizeCanvas(c) {
  const r = c.getBoundingClientRect(), d = devicePixelRatio || 1
  if (r.width) { c.width = r.width * d; c.height = r.height * d }
}
// Oscilloscope view of the dominant axis: grid, crimson threshold + 55% release lines,
// cyan-to-volt trace with glow, volt dots on counted peaks.
function drawWave() {
  const c = $('wave'), g = c.getContext('2d'), d = devicePixelRatio || 1
  if (!c.width) sizeCanvas(c)
  const W = c.width, H = c.height, thr = +th.value
  const max = Math.max(thr * 2.2, 0.3, ...wave.map(v => Math.abs(v) * 1.15))
  if (!W || !H) return
  g.fillStyle = css('--card-2'); g.fillRect(0, 0, W, H)
  g.strokeStyle = css('--separator'); g.globalAlpha = .35; g.lineWidth = 1
  for (let x = 0; x < W; x += 24 * d) { g.beginPath(); g.moveTo(x + .5, 0); g.lineTo(x + .5, H); g.stroke() }
  for (let yy = 0; yy < H; yy += 24 * d) { g.beginPath(); g.moveTo(0, yy + .5); g.lineTo(W, yy + .5); g.stroke() }
  g.globalAlpha = 1
  const y = v => H / 2 - (v / max) * (H / 2 - 8 * d)
  g.strokeStyle = css('--separator'); g.beginPath(); g.moveTo(0, y(0)); g.lineTo(W, y(0)); g.stroke()
  const red = css('--red')
  g.setLineDash([6 * d, 5 * d]); g.strokeStyle = red; g.lineWidth = 1.5 * d
  g.beginPath(); g.moveTo(0, y(thr)); g.lineTo(W, y(thr)); g.stroke()
  g.setLineDash([2 * d, 4 * d]); g.globalAlpha = .55; g.lineWidth = 1 * d
  g.beginPath(); g.moveTo(0, y(thr * .55)); g.lineTo(W, y(thr * .55)); g.stroke()
  g.setLineDash([]); g.globalAlpha = 1
  g.font = `${12 * d}px ${css('--sans')}`; g.fillStyle = red; g.textAlign = 'right'
  g.fillText(`${thr.toFixed(2)} g`, W - 6 * d, y(thr) - 5 * d)
  if (wave.length > 1) {
    g.strokeStyle = css('--tint'); g.lineWidth = 2.5 * d; g.lineJoin = 'round'; g.lineCap = 'round'
    g.beginPath(); wave.forEach((v, i) => { const x = i / 249 * W; i ? g.lineTo(x, y(v)) : g.moveTo(x, y(v)) }); g.stroke()
    for (const i of peaks) {
      const x = i / 249 * W, py = y(wave[i])
      g.fillStyle = css('--green')
      g.beginPath(); g.arc(x, py, 5 * d, 0, 7); g.fill()
      g.strokeStyle = css('--card-2'); g.lineWidth = 2 * d; g.stroke()
    }
  } else {
    g.fillStyle = css('--label-2'); g.textAlign = 'center'; g.font = `${15 * d}px ${css('--sans')}`
    g.fillText(running ? 'Waiting for motion…' : 'Start a set to see your motion', W / 2, H / 2 + 24 * d)
  }
}
let peaks = [], rec = [], lastRec = null
function ring() { $('gauge').style.setProperty('--p', Math.min(100, (+$('tCount').textContent || 0) / 12 * 100)) }
function pulse() { const n = $('gauge'); ring(); n.classList.remove('pulse'); void n.offsetWidth; n.classList.add('pulse') }

function onMotion(e) {
  if (!running || mode !== 'sensor') return
  // The counter works on motion with gravity in it. Without that, gravity-free motion is a weaker fallback.
  const full = e.accelerationIncludingGravity
  const useRaw = !!(full && full.x != null)
  const a = useRaw ? full : e.acceleration
  if (!a || a.x == null) return
  if (!gotMotion) { gotMotion = true; rawMode = useRaw; counter.raw = useRaw }
  if (!armed) return
  const G = 9.80665
  const t = performance.now() / 1000
  counter.push(t, a.x / G, a.y / G, a.z / G)
  // Hands-free end: the reps stopped, or the arm is doing something else now (same rule as the watches).
  const why = setEnd.check(t, counter)
  if (why) { $('tStatus').textContent = why === 'different' ? 'Movement changed, set done' : 'Set done'; counter.reps = setEnd.kept; $('tCount').textContent = setEnd.kept
    // Personal tuning learns from the set itself, not from what the arm did afterwards.
    while (rec.length && rec[rec.length - 4] > setEnd.run.end + 1) rec.length -= 4
    return end()
  }
  if (rec.length < 6000 * 4) rec.push(t, a.x / G, a.y / G, a.z / G)
  const axes = counter.axes
  let best = 0
  for (let i = 1; i < 3; i++) if (axes[i].energy > axes[best].energy) best = i
  wave.push(axes[best].smooth)
  if (wave.length > 250) { wave.shift(); peaks = peaks.map(i => i - 1).filter(i => i >= 0) }
  if (+$('tCount').textContent < setEnd.kept) {
    $('tCount').textContent = setEnd.kept; lastRep = Date.now(); navigator.vibrate?.(30); say(setEnd.kept); pulse()
    // Mark the highest point of the recent stretch as the counted peak.
    const from = Math.max(0, wave.length - 75); let at = from
    for (let i = from; i < wave.length; i++) if (wave[i] > wave[at]) at = i
    peaks.push(at)
  }
}
addEventListener('devicemotion', onMotion)

async function start() {
  if (!current) { toast('Pick an exercise first'); return go('coach') }
  // iOS only allows this prompt from a tap, so ask once and reuse it for auto-started sets.
  if (mode === 'sensor' && !motionGranted && typeof DeviceMotionEvent !== 'undefined' && typeof DeviceMotionEvent.requestPermission === 'function') {
    try {
      if (await DeviceMotionEvent.requestPermission() !== 'granted') { toast('Motion access denied. Using tap mode.'); setMode('tap') }
      else motionGranted = true
    } catch { toast('Motion access unavailable. Using tap mode.'); setMode('tap') }
  }
  cancelAutosave()
  counter = new Counter(+th.value, +cd.value); setEnd = new SetEnd()
  running = true; gotMotion = false; wave = []; peaks = []; $('tDemo').parentElement.classList.toggle('counting', running)
  // In sensor mode give the person time to strap the phone on before counting starts.
  armed = mode !== 'sensor'
  started = Date.now() + (armed ? 0 : COUNTDOWN * 1000); lastRep = started
  $('tCount').textContent = '0'; ring(); $('tStatus').textContent = armed ? 'Tap each rep' : `Strap your phone on… ${COUNTDOWN}`
  if (!armed) say('Strap your phone on')
  $('tStart').disabled = true; $('tEnd').disabled = false; $('review').hidden = true; stopRest()
  setMode(mode)
  try { if (!wake || wake.released) wake = await navigator.wakeLock?.request('screen') } catch {}
  tick = setInterval(() => {
    if (!armed) {
      const left = Math.ceil((started - Date.now()) / 1000)
      if (!gotMotion && Date.now() > started - (COUNTDOWN - 2) * 1000) {
        toast('No motion sensor found on this device. Switched to tap mode.')
        armed = true; started = Date.now(); setMode('tap'); $('tStatus').textContent = 'Tap each rep'; return
      }
      if (left > 0) { $('tStatus').textContent = `Strap your phone on… ${left}`; return }
      armed = true; lastRep = Date.now(); counter = new Counter(+th.value, +cd.value); counter.raw = rawMode; setEnd = new SetEnd(); rec = []
      $('tStatus').textContent = 'Go! Counting with phone motion'; navigator.vibrate?.(200); beep(); say('Go')
    }
    const s = Math.floor((Date.now() - started) / 1000)
    $('tTimer').textContent = `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`
    if (mode === 'sensor') drawWave()
    if (mode === 'sensor' && !gotMotion && s >= 2) { toast('No motion sensor found on this device. Switched to tap mode.'); setMode('tap'); $('tStatus').textContent = 'Tap each rep' }
    if (s >= 600) end()
  }, 100)
}
function end() {
  if (!running) return
  if (mode === 'sensor' && setEnd && setEnd.kept < counter.reps) counter.reps = setEnd.kept
  running = false; armed = false; clearInterval(tick); $('tDemo').parentElement.classList.toggle('counting', running)
  setTimes = {start: new Date(Math.min(started, Date.now())).toISOString(), end: new Date().toISOString()}
  lastRec = mode === 'sensor' && rec.length ? {name: current.name, samples: rec, raw: rawMode, counted: counter.reps} : null; rec = []
  say(counter.reps ? `Set done. ${counter.reps} reps` : 'Set done')
  // Keep the screen awake between sets of a hands-free session.
  if (!(prefs.handsFree && prefs.queue.length)) { try { wake?.release() } catch {} }
  $('tStart').disabled = false; $('tEnd').disabled = true; setMode(mode)
  if (!$('tStatus').textContent.startsWith('No reps')) $('tStatus').textContent = 'Set ended'
  const last = [...sets].reverse().find(s => s.exercise === current.name)
  $('rReps').value = counter.reps || ''
  const w = weightFor(current)
  // Today's last weight if you've already done a set, otherwise the suggestion.
  const today = last && new Date(last.timestamp).toDateString() === new Date().toDateString()
  $('rKg').value = (today ? last.weight_kg : w?.kg ?? last?.weight_kg) ?? ''
  $('rRpe').value = ''
  $('review').hidden = false
  $('review').scrollIntoView({behavior: 'smooth', block: 'center'})
  navigator.vibrate?.([60, 60, 60])
  if (prefs.handsFree && counter.reps > 0) startAutosave()
}
// Auto-save the reviewed set unless the person touches the review card.
function startAutosave() {
  let left = AUTOSAVE
  const label = () => { $('rSave').textContent = `Save set · auto in ${left}s` }
  label(); cancelAutosave(false)
  autosaveTimer = setInterval(() => { if (--left <= 0) { cancelAutosave(); $('rSave').click() } else label() }, 1000)
}
function cancelAutosave(reset = true) {
  clearInterval(autosaveTimer); autosaveTimer = null
  if (reset) $('rSave').textContent = 'Save set'
}
// Only a real edit stops the auto-save: with the phone strapped on, skin or a sleeve can touch the screen.
for (const ev of ['input', 'change']) $('review').addEventListener(ev, () => cancelAutosave())
$('tStart').onclick = start
$('tEnd').onclick = end
$('tapPad').onclick = () => { if (running) { counter.reps++; $('tCount').textContent = counter.reps; navigator.vibrate?.(20); pulse() } }
addEventListener('keydown', e => { if (e.code === 'Space' && running && mode === 'tap' && !$('train').hidden) { e.preventDefault(); $('tapPad').click() } })

function numberOrNull(v, min, max) { if (v === '') return null; const n = +v; return Number.isFinite(n) && n >= min && n <= max ? n : NaN }
$('rSave').onclick = () => {
  const reps = Math.round(+$('rReps').value), kg = numberOrNull($('rKg').value, 0, 1000), rpe = numberOrNull($('rRpe').value, 1, 10)
  if (!(reps >= 1)) return toast('Enter the number of reps')
  if (Number.isNaN(kg)) return toast('Weight must be 0 kg or more')
  if (Number.isNaN(rpe) || (rpe != null && rpe * 2 % 1)) return toast('RPE is 1–10 in half steps')
  const qi = prefs.queue.findIndex(x => x.name === current.name), q = prefs.queue[qi]
  const warm = !!q && prog.isWarmup(q)
  const set = {timestamp: new Date().toISOString(), exercise: current.name, reps, weight_kg: kg, rpe, ...(setTimes || {}), ...(warm ? {warmup: true} : {})}
  const best = prog.newBest(sets, set)
  sets.push(set); setTimes = null
  saveSets()
  learnCounter(reps)
  $('review').hidden = true; $('tCount').textContent = '0'; $('tStatus').textContent = 'Saved'
  celebrate(best)
  let rest = +prefs.rest || 60
  if (q) {
    if (warm) q.warmDone = (q.warmDone || 0) + 1; else q.done = (q.done || 0) + 1
    rest = warm ? Math.min(rest, 60) : (q.rest || rest)
    const k = prog.nextIndex(prefs.queue, qi, warm)
    // Superset: go straight to the partner exercise with only a short rest.
    const partner = k >= 0 && k !== qi && q.group && prefs.queue[k].group === q.group
    if (partner) rest = 15
    const next = k >= 0 ? prefs.queue[k] : null
    prefs.queue = prefs.queue.filter(prog.left)
    if (!next) { prefs.cooldown = new Date().toDateString(); if (!best) toast('Session complete. Nice work.'); if (typeof syncHealth === 'function') syncHealth(true) }
    else {
      prefs.queue.unshift(...prefs.queue.splice(prefs.queue.indexOf(next), 1))
      if (next.name !== current.name) { setCurrent(lookup(next.name)); if (!best) toast((partner ? 'Superset: ' : 'Next: ') + next.name) }
      else if (!best) toast(warm ? 'Warm-up saved' : 'Set saved')
    }
  } else if (!best) toast('Set saved')
  savePrefs(); renderQueue(); startRest(rest)
}
// ---------- body weight ----------
// From Health Connect (Android) and anything typed in here. The latest keeps smart weights current.
prefs.bodyweights ||= []
const bodyweights = () => [...prefs.bodyweights, ...(vitals?.weight || [])]
  .map(w => ({t: Date.parse(w.time), kg: +w.kg})).filter(w => w.t && w.kg > 20 && w.kg < 400).sort((a, b) => a.t - b.t)
function syncBodyweight() {
  const list = bodyweights(), last = list.at(-1)
  if (last && prefs.profile && Date.now() - last.t < 60 * 864e5 && Math.abs((prefs.profile.bw || 0) - last.kg) >= 0.5) {
    prefs.profile.bw = Math.round(last.kg * 10) / 10; savePrefs(); renderSuggest?.()
  }
  renderBodyweight()
}
function renderBodyweight() {
  const list = bodyweights(), last = list.at(-1)
  $('bwNow').textContent = last ? `${last.kg.toFixed(1)} kg` : '–'
  const old = list.find(w => w.t >= Date.now() - 30 * 864e5)
  const d = last && old && old !== last ? last.kg - old.kg : null
  $('bwTrend').textContent = last ? (d == null ? `Logged ${new Date(last.t).toLocaleDateString(undefined, {day: 'numeric', month: 'short'})}` : `${d > 0 ? '+' : ''}${d.toFixed(1)} kg in 30 days`) : 'Add your weight to track it here and keep suggested weights right.'
  const pts = list.filter(w => w.t >= Date.now() - 90 * 864e5)
  if (pts.length > 1) {
    const lo = Math.min(...pts.map(p => p.kg)), hi = Math.max(...pts.map(p => p.kg)), span = hi - lo || 1, t0 = pts[0].t, tn = pts.at(-1).t || 1
    const path = pts.map((p, i) => `${i ? 'L' : 'M'}${(4 + (p.t - t0) / (tn - t0 || 1) * 192).toFixed(1)} ${(36 - (p.kg - lo) / span * 32).toFixed(1)}`).join('')
    $('bwSpark').innerHTML = `<svg viewBox="0 0 200 40" aria-hidden="true"><path d="${path}" fill="none" stroke="var(--tint)" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/></svg>`
  } else $('bwSpark').replaceChildren()
}
$('bwAdd').onclick = () => {
  const kg = +$('bwIn').value
  if (!(kg > 20 && kg < 400)) return toast('Enter your weight in kg')
  prefs.bodyweights.push({time: new Date().toISOString(), kg}); prefs.bodyweights = prefs.bodyweights.slice(-400)
  savePrefs(); $('bwIn').value = ''; syncBodyweight(); toast('Weight saved')
}

// One exercise over time: best set per workout as a chart, all-time bests, and recent workouts.
function openHistory(name) {
  const h = prog.history(sets, name), b = prog.bests(sets, name)
  if (!b) return
  const weighted = h.some(x => x.kg > 0), val = x => weighted ? x.e1rm : x.reps
  $('hxTitle').textContent = name
  $('hxWhat').textContent = weighted ? 'Estimated one-rep max from your best set of each workout' : 'Most reps in a set, each workout'
  const W = 320, H = 150, P = 26, pts = h.slice(-30)
  const lo = Math.min(...pts.map(val)), hi = Math.max(...pts.map(val)), span = hi - lo || 1
  const x = i => P + (pts.length < 2 ? (W - 2 * P) / 2 : i * (W - 2 * P) / (pts.length - 1)), y = v => H - P - (v - lo) / span * (H - 2 * P)
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg')
  svg.setAttribute('viewBox', `0 0 ${W} ${H}`); svg.setAttribute('role', 'img')
  svg.setAttribute('aria-label', `${name}: from ${Math.round(val(pts[0]))} to ${Math.round(val(pts.at(-1)))}${weighted ? ' kg' : ' reps'}`)
  const line = pts.map((p, i) => `${i ? 'L' : 'M'}${x(i).toFixed(1)} ${y(val(p)).toFixed(1)}`).join('')
  svg.innerHTML = `<path d="${line}" fill="none" stroke="var(--tint)" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>` +
    pts.map((p, i) => `<circle cx="${x(i)}" cy="${y(val(p))}" r="${val(p) === hi ? 5 : 3.5}" fill="${val(p) === hi ? 'var(--orange)' : 'var(--tint)'}"><title>${p.day}: ${weighted ? `${p.kg} kg × ${p.reps} (≈${Math.round(p.e1rm)} kg 1RM)` : p.reps + ' reps'}</title></circle>`).join('') +
    `<text x="${P}" y="14" font-size="11" fill="var(--label-2)">${Math.round(hi)}${weighted ? ' kg' : ''}</text><text x="${P}" y="${H - 6}" font-size="11" fill="var(--label-2)">${pts[0].day.slice(5)} → ${pts.at(-1).day.slice(5)}</text>`
  $('hxChart').replaceChildren(svg)
  const fmt = s => s.weight_kg ? `${s.weight_kg} kg × ${s.reps}` : `${s.reps} reps`
  $('hxBests').replaceChildren(...[
    ...(weighted ? [['Heaviest', fmt(b.heaviest)], ['Best est. 1RM', `${Math.round(prog.e1rm(b.e1rm))} kg (${fmt(b.e1rm)})`], ['Biggest set', `${Math.round(b.volume.weight_kg * b.volume.reps)} kg (${fmt(b.volume)})`]] : []),
    ['Most reps', fmt(b.reps)]].map(([k, v]) => el('div', {}, el('small', {textContent: k}), el('b', {textContent: v}))))
  $('hxRecent').replaceChildren(...h.slice(-6).reverse().map(x => el('li', {}, el('span', {textContent: new Date(x.day).toLocaleDateString(undefined, {day: 'numeric', month: 'short'})}),
    el('b', {textContent: weighted ? `${x.kg} kg × ${x.reps}` : `${x.reps} reps`}), el('small', {textContent: x.volume ? `${Math.round(x.volume).toLocaleString()} kg total` : ''}))))
  $('histDlg').showModal()
}

// A new personal best: a toast, a buzz and a cheer.
function celebrate(label) {
  if (!label) return
  toast('🏆 New best: ' + label); navigator.vibrate?.([60, 60, 60, 60, 180]); say('New personal best')
}
$('rDiscard').onclick = () => { cancelAutosave(); $('review').hidden = true; $('tCount').textContent = '0' }

// ---------- rest timer ----------
let restEnd = 0, restTick = null
function startRest(sec) {
  restEnd = Date.now() + sec * 1000; $('rest').hidden = false
  clearInterval(restTick); restTick = setInterval(renderRest, 250); renderRest()
}
function stopRest() { clearInterval(restTick); $('rest').hidden = true }
function renderRest() {
  const s = Math.max(0, Math.ceil((restEnd - Date.now()) / 1000))
  $('restTime').textContent = `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`
  if (s === 0) {
    stopRest(); beep(); navigator.vibrate?.([200, 100, 200])
    // Hands-free: roll straight into the next set of the session.
    if (prefs.handsFree && prefs.queue.length && current && !running) { toast('Next set: ' + current.name); say('Next set'); start() }
    else toast('Rest over. Ready for the next set.')
  }
}
function beep() {
  try {
    const ctx = new AudioContext(), o = ctx.createOscillator(), g = ctx.createGain()
    o.frequency.value = 880; g.gain.value = 0.15; o.connect(g).connect(ctx.destination); o.start(); o.stop(ctx.currentTime + 0.25)
  } catch {}
}
$('restSkip').onclick = stopRest
$('restPlus').onclick = () => { restEnd += 15000; renderRest() }
$('restMinus').onclick = () => { restEnd -= 15000; renderRest() }

// ---------- session queue ----------
function startRoutine(items) {
  const known = items.filter(i => lookup(i.name))
  if (!known.length) return toast('None of these exercises are in the catalog')
  prefs.queue = known.map(i => ({name: i.name, sets: i.sets || 3, reps: i.reps || null, done: 0, rest: i.rest || null, warmup: i.warmup || 0, warmDone: 0, group: i.group || null}))
  savePrefs(); setCurrent(lookup(known[0].name)); renderQueue(); go('train')
}
function suggestName() {
  const p = PRESETS.find(p => p[1].join() === prefs.muscles.join())
  return p ? `${p[0]} day` : prefs.muscles.slice(0, 3).map(m => NAME[m]).join(' + ')
}
$('queueSave').onclick = () => myPlan.saveRoutine(prefs.queue, 'My routine')
function addToQueue(r) { prefs.queue.push({name: r.name, sets: 3, done: 0}); savePrefs(); renderQueue() }
function renderQueue() {
  $('queueCard').hidden = !prefs.queue.length
  // Warm-up moves until the first set is saved, stretches once the session is done.
  const training = sets.some(s => Date.now() - Date.parse(s.timestamp) < 36e5)
  const warm = prefs.queue.length && !training ? moveList('warm', prefs.queue.map(q => q.name)) : null
  $('queueWarm').replaceChildren(...(warm ? [warm] : []))
  const today = new Date().toDateString()
  const cool = !prefs.queue.length && prefs.cooldown === today
    ? moveList('cool', sets.filter(s => !s.warmup && new Date(s.timestamp).toDateString() === today).map(s => s.exercise), true) : null
  $('coolCard').hidden = !cool
  $('coolMoves').replaceChildren(...(cool ? [cool] : []))
  $('queue').replaceChildren(...prefs.queue.map((q, i) => el('li', {className: current && q.name === current.name ? 'current' : ''}, howThumb(lookup(q.name) || q),
    el('div', {style: 'min-width:0'}, el('b', {textContent: q.name}), el('br'),
      el('span', {className: 'prog', textContent: `${q.done} of ${q.sets} sets${q.reps ? ` · ${q.reps} reps` : ''}${q.warmup ? ` · warm-up ${Math.min(q.warmDone || 0, q.warmup)}/${q.warmup}` : ''}${q.rest ? ` · rest ${q.rest} s` : ''}`}),
      ...(q.group ? [el('span', {className: 'tag tint', textContent: 'Superset'})] : []),
      el('span', {className: 'dots'}, ...Array.from({length: q.sets}, (_, k) => el('i', {className: k < q.done ? 'on' : ''})))),
    el('div', {className: 'acts'},
      el('button', {className: 'ghost', textContent: 'Train', onclick: () => { prefs.queue.unshift(...prefs.queue.splice(i, 1)); setCurrent(lookup(q.name) || q); savePrefs(); renderQueue() }}),
      el('button', {className: 'ghost', textContent: 'Swap', 'aria-label': 'Swap ' + q.name, onclick: () => { const r = lookup(q.name); if (r) swap(r, nr => {
        const wasCurrent = current && current.name === q.name
        prefs.queue[i] = {...q, name: nr.name}; savePrefs(); if (wasCurrent) setCurrent(nr); renderQueue() }) }}),
      el('button', {className: 'ghost danger', textContent: 'Remove', 'aria-label': 'Remove ' + q.name, onclick: () => { prefs.queue.splice(i, 1); savePrefs(); renderQueue() }})))))
}
$('coolDone').onclick = () => { prefs.cooldown = null; savePrefs(); renderQueue() }
$('queueClear').onclick = () => { prefs.queue = []; savePrefs(); renderQueue() }

// ---------- log ----------
const fmtDate = iso => new Date(iso).toLocaleString(undefined, {month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit'})
const volume = s => (s.weight_kg || 0) * s.reps
function renderLog() {
  try { renderBodyweight() } catch {}
  const now = Date.now(), week = sets.filter(s => now - Date.parse(s.timestamp) < 7 * 864e5)
  const days = new Set(sets.filter(s => now - Date.parse(s.timestamp) < 30 * 864e5).map(s => s.timestamp.slice(0, 10)))
  $('stats').replaceChildren(...[['Sets this week', week.length], ['kg lifted this week', Math.round(week.reduce((a, s) => a + volume(s), 0)).toLocaleString()], ['Days trained (30 d)', days.size]]
    .map(([k, v]) => el('div', {}, el('small', {textContent: k}), el('b', {textContent: v}))))
  // One card per workout: exercises, each with its sets.
  const body = $('history')
  body.replaceChildren(...sessions(sets).slice(0, 60).map((w, k) => {
    const date = w.start.toLocaleDateString(undefined, {weekday: 'short', day: 'numeric', month: 'short'})
    const det = el('details', {className: 'sess', open: k < 3},
      el('summary', {}, el('b', {textContent: date}),
        el('span', {textContent: `${fmtDuration(w.minutes)} · ${w.exercises.length} exercise${w.exercises.length === 1 ? '' : 's'} · ${w.sets} sets${w.volume ? ` · ${w.volume.toLocaleString()} kg` : ''}`})))
    for (const e of w.exercises) {
      det.append(el('div', {className: 'sess-ex'}, el('button', {className: 'exname', textContent: e.name + ' ›', title: 'Progress for ' + e.name, onclick: () => openHistory(e.name)}),
        el('ol', {}, ...e.sets.map((s, n) => el('li', {className: s.warmup ? 'warm' : ''}, el('i', {textContent: s.warmup ? 'W' : n + 1 - e.sets.slice(0, n).filter(x => x.warmup).length, title: s.warmup ? 'Warm-up' : ''}),
          el('span', {className: 'num', textContent: `${s.reps}${s.weight_kg ? ` × ${s.weight_kg} kg` : ' reps'}`}),
          el('small', {textContent: [s.rpe != null ? `RPE ${s.rpe}` : '', s.hr_avg ? `♥ ${s.hr_avg} · peak ${s.hr_max}` : ''].filter(Boolean).join(' · ')}),
          el('button', {className: 'ghost danger', textContent: '×', title: 'Delete set', 'aria-label': `Delete ${s.exercise} set, ${s.reps} reps`, onclick: () => {
            if (confirm(`Delete ${s.exercise}, ${s.reps} reps?`)) { sets.splice(s.index, 1); saveSets(); renderLog() }
          }}))))))
    }
    return det
  }))
  $('emptyLog').hidden = sets.length > 0
  const best = {}
  for (const s of sets) if (s.weight_kg > 0 && !s.warmup) {
    const e1 = s.weight_kg * (1 + Math.min(s.reps, 12) / 30)
    if (!best[s.exercise] || e1 > best[s.exercise].e1) best[s.exercise] = {e1, s}
  }
  const top = Object.entries(best).sort((a, b) => b[1].e1 - a[1].e1).slice(0, 8)
  $('bests').replaceChildren(...(top.length ? top.map(([name, {e1, s}]) => el('li', {role: 'button', tabIndex: 0, style: 'cursor:pointer', title: 'Progress for ' + name, onclick: () => openHistory(name), onkeydown: e => { if (e.key === 'Enter') openHistory(name) }}, el('span', {textContent: name + ' ›'}),
    el('span', {}, el('b', {textContent: Math.round(e1) + ' kg'}), el('small', {textContent: ` (${s.weight_kg} × ${s.reps})`}))))
    : [el('li', {className: 'muted', textContent: 'Log a set with weight to see estimates.'})]))
  drawChart(); renderRecovery(); renderShare()
}
function renderRecovery() {
  const rec = recovery(withOutside(), rows)
  $('recoveryMap').replaceChildren(bodyMap({key: 'recovery', label: 'Estimated recovery by muscle',
    style: m => {
      const r = rec[m]
      if (!r) return {fill: css('--green'), opacity: .35, title: `${NAME[m] || m} · not trained in 7 days`}
      const fill = r.pct >= READY ? css('--green') : r.pct >= 50 ? css('--orange') : css('--red')
      return {fill, title: `${NAME[m] || m} · ${r.pct}% recovered${r.pct < READY ? `, ready in about ${r.readyIn} h` : ''}`}
    }}))
  const names = ORDER.slice().sort((a, b) => (rec[a]?.pct ?? 100) - (rec[b]?.pct ?? 100))
  $('recovery').replaceChildren(...names.map(m => {
    const r = rec[m], pct = r?.pct ?? 100
    const color = pct >= READY ? css('--green') : pct >= 50 ? css('--orange') : css('--red')
    const meter = el('div', {className: 'meter'}, el('i', {style: `width:${pct}%;background:${color}`}))
    return el('div', {className: 'rec'}, el('span', {textContent: NAME[m]}),
      el('small', {style: `color:${color}`, textContent: !r ? 'fresh' : pct >= READY ? `${pct}% · ready` : `${pct}% · ~${r.readyIn} h`}), meter)
  }))
}
$('trainRecovered').onclick = () => { prefs.muscles = recoveredMuscles(); savePrefs(); renderMuscles(); go('coach'); $('plan').scrollIntoView({block: 'center'}); seed = 1; plan() }
function renderShare() {
  const list = days(sets), sel = $('shareDay'), keep = sel.value
  sel.replaceChildren(...list.map(([k, v]) => el('option', {value: k, textContent: new Date(v[0].timestamp).toLocaleDateString(undefined, {weekday: 'short', day: 'numeric', month: 'short'}) + ` · ${v.length} sets`})))
  if (list.some(([k]) => k === keep)) sel.value = keep
  const chosen = list.find(([k]) => k === sel.value)?.[1]
  $('shareText').textContent = chosen ? summary(chosen, chartOf(chosen)) : 'Log a set to share a workout.'
  for (const id of ['shareImage', 'shareSummary', 'shareStrava', 'stravaUpload', 'stravaPost', 'savePicture']) $(id).disabled = !chosen
  renderStrava(); renderPosts()
}
$('shareDay').onchange = renderShare
const shareSets = () => days(sets).find(([k]) => k === $('shareDay').value)?.[1]
const musclesOf = list => topMuscles(loadOf(list), bodyLabel)
const picture = (list, o) => drawCard(list, {load: loadOf(list), muscles: musclesOf(list), ...o})
// Story-sized picture for Instagram, X, WhatsApp… through the share sheet; downloads on desktop.
$('shareImage').onclick = async () => {
  const daySets = shareSets(); if (!daySets) return
  try {
    const r = await deliver(`repwave-${$('shareDay').value}.png`, await picture(daySets), 'image/png', summary(daySets, chartOf(daySets)))
    if (r === 'saved' || r === 'downloaded') toast('Image saved. Post it anywhere, e.g. as an Instagram story.')
  } catch (e) { toast(e.message || 'Couldn’t share the picture') }
}
$('shareSummary').onclick = async () => {
  const r = await shareText(summary(shareSets(), chartOf(shareSets())))
  toast({shared: 'Shared', copied: 'Summary copied. Paste it anywhere.', failed: 'Could not share or copy on this browser'}[r] || 'Cancelled')
}
// The workout as a .fit file: Strava fills in its own exercise log from it.
let codes = null
async function workoutFile(daySets) {
  codes ||= exerciseCodes(await (await fetch('Apple/Phone/FitExercises.json')).json(), rows)
  const list = [...daySets].sort((a, b) => a.timestamp.localeCompare(b.timestamp))
  return fitFile(list, codes, {kcal: kcalOf(sessions(list)[0])})
}
const kcalOf = w => burned(w.minutes, bodyweights().at(-1)?.kg || prefs.profile?.bw)
$('shareStrava').onclick = async () => {
  try {
    const r = await deliver(`repwave-${$('shareDay').value}.fit`, await workoutFile(shareSets()), 'application/octet-stream')
    if (r !== 'cancelled') toast(nativeShare() ? 'Workout file shared' : 'Saved. Open strava.com/upload and choose the file.')
  } catch (e) { toast(e.message || 'Couldn’t make the workout file') }
}

// ---------- post to Strava (Android app) ----------
// Same screens as the iPhone app (Apple/Phone/Strava.swift). The app's plugin drives Strava's website.
const POST = nativeShare(), posts = postLog(localStorage)
const inApp = !!window.Capacitor?.isNativePlatform?.()
for (const id of ['stravaPost', 'savePicture', 'postNote']) $(id).hidden = !POST
$('postOld').hidden = !inApp || !!POST
for (const id of ['stravaHow', 'stravaUploadPage']) $(id).hidden = inApp
for (const id of ['shareStrava', 'shareImage']) $(id).hidden = inApp && !POST
const waitingPosts = () => POST ? sessions(sets).filter(w => posts.waiting(w.day)) : []
function renderPosts() {
  const n = waitingPosts().length
  $('postAll').hidden = !n; $('postAll').textContent = `Post all to Strava (${n})`
}
$('savePicture').onclick = async () => {
  const daySets = shareSets(); if (!daySets) return
  try { await POST.savePicture({name: `repwave-${$('shareDay').value}.png`, type: 'image/png', data: await base64(await picture(daySets))}); toast('Saved to Photos') }
  catch (e) { toast(e.message || 'Couldn’t save the picture') }
}
const listOf = w => w.exercises.flatMap(e => e.sets).sort((a, b) => a.timestamp.localeCompare(b.timestamp))
async function postOf(w) {
  const list = listOf(w), m = musclesOf(list)
  return {key: w.day, title: postTitle(w, m), text: postText(w, m, kcalOf(w)), file: await base64(new Blob([await workoutFile(list)])),
    photo: await picture(list, {height: 1350, type: 'image/jpeg'})}
}
let postRun = 0   // changes when the dialog closes, so a stopped post doesn't draw into it
const postView = (cls, ...kids) => { $('postBody').className = cls; $('postBody').replaceChildren(...kids.filter(Boolean)) }
const say2 = (t, small) => el('p', {textContent: t, className: small ? 'muted' : '', style: small ? 'font-size:13px' : ''})
const orange = (t, onclick) => el('button', {className: 'strava-btn', textContent: t, onclick})
const plain = (t, onclick) => el('button', {className: 'ghost', textContent: t, onclick})
const LIMIT = 'Strava only takes a certain number of uploads a day. Try again in about 24 hours; trying sooner may use up more of them.'
const PRIVACY = 'Uses your default Strava privacy setting.'
POST?.addListener('stravaActivity', e => posts.save(e.key, e.id))
POST?.addListener('stravaStep', e => { const s = $('postStep'); if (s) s.textContent = e.text })
const send = async (p, more = {}) => POST.post({...p, photo: await base64(p.photo), activity: posts.posted(p.key) || undefined, ...more})
function closePost() { postRun++; $('postDlg').close(); POST.finish().catch(() => {}); renderPosts() }
$('postClose').onclick = closePost
$('postDlg').addEventListener('cancel', e => { e.preventDefault(); closePost() })

$('stravaPost').onclick = async () => {
  const w = sessions(sets).find(x => x.day === $('shareDay').value); if (!w) return
  const run = ++postRun
  let p; try { p = await postOf(w) } catch (e) { return toast(e.message || 'Couldn’t prepare the post') }
  const photoUrl = URL.createObjectURL(p.photo)
  $('postTitle').textContent = 'Strava'; $('postClose').textContent = 'Close'
  const review = problem => {
    const go = orange(posts.posted(w.day) ? 'Update on Strava' : 'Post to Strava', go2)
    const name = el('textarea', {rows: 2, value: p.title, oninput: () => { p.title = name.value; go.disabled = !name.value.trim() }}), old = posts.posted(w.day)
    postView('', problem && el('p', {textContent: problem, style: 'color:var(--red)'}), el('label', {}, 'Title', name), el('label', {}, 'Description'), el('pre', {textContent: p.text}),
      el('img', {src: photoUrl, alt: 'Workout picture'}),
      go,
      say2(old ? 'Updating changes the title, description and picture. To fill in Strava’s exercise log, delete the activity on Strava, then post again.' : PRIVACY, true),
      old && plain('I deleted it, post as new', () => { posts.save(w.day, null); review() }))
  }
  const go2 = async () => {
    p.title = p.title.trim()
    postView('busy', el('h3', {id: 'postStep', textContent: 'Opening Strava…'}), say2('Keep this screen open.', true))
    let r; try { r = await send(p) } catch (e) { r = {phase: 'closed', problem: e.message || 'Couldn’t post to Strava'} }
    if (run !== postRun) return
    if (r.phase === 'done') {
      posts.finish(w.day)
      postView('busy', el('h3', {textContent: '✓ On Strava'}), say2(r.photo ? p.title : 'The workout is posted, but Strava didn’t keep the picture. You can add it from Photos in the Strava app.'),
        orange('View on Strava', () => POST.view({activity: r.activity}).catch(() => {})))
    } else if (r.phase === 'duplicate') {
      postView('busy', el('h3', {textContent: 'Already on Strava'}), say2('Strava has an activity at this time.' + (r.activity ? ' You can replace its title, sport and description with this workout, and add the picture if it has none. To fill in Strava’s exercise log too, delete it on Strava and post again.' : '')),
        r.activity && orange('Update that activity', () => { posts.save(w.day, r.activity); go2() }),
        r.activity && plain('I deleted it, post again', go2),
        r.activity && plain('View it first', () => POST.view({activity: r.activity}).catch(e => toast(e.message))))
    } else if (r.phase === 'limit') postView('busy', el('h3', {textContent: 'Strava’s upload limit reached'}), say2(LIMIT + ' Your workout stays here.'))
    else review(r.problem)
  }
  review(); $('postDlg').showModal()
}

// Every workout that isn't on Strava yet, posted one after another with a single tap.
$('postAll').onclick = () => {
  const list = waitingPosts(), off = new Set(), run = ++postRun
  $('postTitle').textContent = 'Post all to Strava'; $('postClose').textContent = 'Close'
  const button = orange('', () => work()), count = () => { const n = list.length - off.size; button.textContent = `Post ${n} workout${n === 1 ? '' : 's'}`; button.disabled = !n }
  count()
  postView('', ...list.map(w => el('label', {className: 'check'},
    el('span', {}, el('b', {textContent: postTitle(w, musclesOf(listOf(w)))}), el('br'),
      el('small', {className: 'muted', textContent: `${w.start.toLocaleDateString(undefined, {day: 'numeric', month: 'short', year: 'numeric'})} · ${w.exercises.length} exercise${w.exercises.length === 1 ? '' : 's'}`})),
    el('input', {type: 'checkbox', className: 'switch', checked: true, onchange: e => { e.target.checked ? off.delete(w.day) : off.add(w.day); count() }}))),
    say2('Workouts Strava already has at the same time, from another app for example, are skipped and not changed.', true), button,
    say2(PRIVACY + ' Followers may see each one in their feed.', true))
  const work = async () => {
    const queue = list.filter(w => !off.has(w.day)).reverse()   // oldest first, so the feed is in order
    let done = 0, existing = 0, noPhoto = 0, left = 0, problem = ''
    $('postClose').textContent = 'Stop'
    for (const [i, w] of queue.entries()) {
      let r
      try {
        const p = await postOf(w)
        if (run !== postRun) return
        postView('busy', el('progress', {max: queue.length, value: i}), el('h3', {textContent: `Workout ${i + 1} of ${queue.length}`}), say2(p.title),
          el('p', {id: 'postStep', className: 'muted', textContent: 'Opening Strava…'}), say2('Keep RepWave open. The screen stays on.', true))
        r = await send(p, {canSkip: true})
      } catch (e) { r = {phase: 'closed'}; problem = e.message || 'Couldn’t post to Strava' }
      if (run !== postRun) return
      if (r.phase === 'done') { posts.finish(w.day); done++; if (!r.photo) noPhoto++ }
      else if (r.phase === 'duplicate') { posts.skip(w.day); existing++ }
      else if (r.phase === 'skipped') left++
      else { if (r.phase === 'limit') problem = LIMIT; left += queue.length - i; break }
    }
    $('postClose').textContent = 'Close'
    postView('busy', el('h3', {textContent: `${done} on Strava`}), problem && say2(problem), existing && say2(`${existing} skipped: Strava already had an activity at that time.`),
      noPhoto && say2(`${noPhoto} posted without the picture: Strava didn’t keep it.`), left && say2(`${left} not finished. Post all again to continue.`))
    renderPosts()
  }
  $('postDlg').showModal()
}
// Strava: person's own API app, keys and tokens only in this browser
const strava = makeStrava({store: localStorage, fetch: (...a) => fetch(...a), shared: {clientId: config.stravaClientId, tokenUrl: config.stravaTokenUrl}})
const nonce = () => [...crypto.getRandomValues(new Uint8Array(12))].map(b => b.toString(16).padStart(2, '0')).join('')
const here = () => location.origin + location.pathname
function renderStrava() {
  const st = strava.status(), s = strava.state()
  // The file is the default. Direct upload only shows when the site offers one-tap Connect, or for
  // someone who already linked their own Strava API app.
  $('stravaApi').hidden = !(strava.hasShared() || st !== 'none')
  $('stravaDomain').textContent = location.hostname || 'localhost'
  $('stravaState').textContent = st === 'connected' ? (s.athlete ? `Connected · ${s.athlete}` : 'Connected') : st === 'keys' ? 'Not authorised' : 'Not connected'
  $('stravaState').className = 'tag' + (st === 'connected' ? ' ok' : '')
  $('stravaUpload').hidden = st !== 'connected'
  $('stravaSetup').hidden = st === 'connected'
  $('stravaOne').hidden = st === 'connected' || !strava.hasShared()
  $('stravaOwnLabel').textContent = strava.hasShared() ? 'Use your own Strava app instead' : 'Connect Strava'
  $('stravaNote').textContent = strava.hasShared() ? 'Connect once to upload workouts with one tap. Your Strava login stays on this device; RepWave keeps no account or copy.'
    : 'Connect once to upload workouts with one tap. RepWave has no server: you use your own free Strava API app, and its keys stay in this browser.'
  $('stravaLinked').hidden = st !== 'connected'
  $('stravaNote').hidden = st === 'connected'
  if (s.clientId && !$('stravaId').value) $('stravaId').value = s.clientId
  const id = s.uploaded?.[`repwave-${$('shareDay').value}`]
  $('stravaUpload').textContent = id ? 'Uploaded to Strava ✓' : 'Upload to Strava'
  $('stravaLast').hidden = !id; if (id) $('stravaLast').href = `https://www.strava.com/activities/${id}`
}
$('stravaConnect').onclick = () => {
  try {
    location.assign(strava.authorizeUrl($('stravaId').value, $('stravaSecret').value || strava.state().clientSecret || '', here(), nonce()))
  } catch (e) { toast(e.message) }
}
$('stravaShared').onclick = () => { try { location.assign(strava.sharedUrl(here(), nonce())) } catch (e) { toast(e.message) } }
$('stravaOff').onclick = async () => {
  if (!confirm('Disconnect Strava and remove its keys from this device? Activities already on Strava stay there.')) return
  await strava.disconnect(); $('stravaId').value = ''; $('stravaSecret').value = ''; renderStrava(); toast('Strava disconnected')
}
$('stravaUpload').onclick = async () => {
  const daySets = shareSets(), day = $('shareDay').value, b = $('stravaUpload')
  b.disabled = true
  try {
    const first = summary(daySets, chartOf(daySets)).split('\n')
    const r = await strava.upload({tcx: tcx(daySets, chartOf(daySets)), name: first[0], description: first.slice(1).join('\n'), externalId: `repwave-${day}`, onStatus: t => b.textContent = t})
    toast(r.duplicate ? 'Already on Strava' : 'Uploaded to Strava as Weight Training')
  } catch (e) {
    toast(e.status === 401 ? 'Strava access expired or revoked. Connect again.' : e instanceof TypeError ? 'Could not reach Strava. Check your connection.' : e.message)
  }
  b.disabled = false; renderStrava()
}
strava.handleRedirect(location.search).then(who => {
  if (who === null) return
  history.replaceState(null, '', here() + '#log'); go('log'); renderStrava(); toast(`Strava connected · ${who}`)
}).catch(e => { history.replaceState(null, '', here() + '#log'); go('log'); renderStrava(); toast(e.message) })

function drawChart() {
  const c = $('chart'); sizeCanvas(c)
  const g = c.getContext('2d'), W = c.width, H = c.height, d = devicePixelRatio || 1
  const today = new Date(); today.setHours(0, 0, 0, 0)
  const bins = Array.from({length: 14}, (_, i) => ({day: new Date(today - (13 - i) * 864e5), v: 0}))
  for (const s of sets) {
    const t = new Date(s.timestamp); t.setHours(0, 0, 0, 0)
    const i = 13 - Math.round((today - t) / 864e5)
    if (i >= 0 && i < 14) bins[i].v += volume(s)
  }
  const max = Math.max(...bins.map(b => b.v), 1), pad = 18 * d, bw = W / 14
  g.clearRect(0, 0, W, H)
  g.font = `${11 * d}px ${css('--sans')}`; g.textAlign = 'center'
  bins.forEach((b, i) => {
    const h = (H - pad * 2) * b.v / max
    g.fillStyle = !b.v ? css('--separator') : css('--tint')
    g.beginPath(); g.roundRect(i * bw + bw * 0.18, H - pad - Math.max(h, 2 * d), bw * 0.64, Math.max(h, 2 * d), 3 * d); g.fill()
    if (i % 2 === 1 || i === 13) { g.fillStyle = css('--label-3'); g.fillText(b.day.getDate(), i * bw + bw / 2, H - 4 * d) }
  })
  g.fillStyle = css('--label-3'); g.textAlign = 'left'; g.fillText(Math.round(max).toLocaleString() + ' kg', 2 * d, 12 * d)
}
addEventListener('resize', () => { if (!$('log').hidden) drawChart(); sizeCanvas($('wave')) })

$('names').append(...rows.map(r => el('option', {value: r.name})))
$('mAdd').onclick = () => {
  const name = $('mName').value.trim(), reps = Math.round(+$('mReps').value)
  const kg = numberOrNull($('mKg').value, 0, 1000), rpe = numberOrNull($('mRpe').value, 1, 10)
  if (!name) return toast('Enter an exercise')
  if (!(reps >= 1)) return toast('Enter the number of reps')
  if (Number.isNaN(kg) || Number.isNaN(rpe) || (rpe != null && rpe * 2 % 1)) return toast('Check weight and RPE (1–10 in half steps)')
  const set = {timestamp: new Date().toISOString(), exercise: name, reps, weight_kg: kg, rpe, manual: true}, best = prog.newBest(sets, set)
  sets.push(set)
  saveSets(); renderLog(); $('mReps').value = ''; best ? celebrate(best) : toast('Set added')
}

// CSV in the shared five-column format (see sample.csv)
const cell = v => v == null ? '' : /[",\n]/.test(String(v)) ? `"${String(v).replaceAll('"', '""')}"` : String(v)
$('exportCsv').onclick = () => {
  if (!sets.length) return toast('Nothing to export yet')
  const csv = 'timestamp,exercise,reps,weight_kg,rpe\n' + sets.map(s => [s.timestamp, s.exercise, s.reps, s.weight_kg, s.rpe].map(cell).join(',')).join('\n') + '\n'
  const a = el('a', {href: URL.createObjectURL(new Blob([csv], {type: 'text/csv'})), download: 'workout.csv'})
  document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 1000)
}
function parseCsv(text) {
  const out = []; let row = [], f = '', q = false
  for (let i = 0; i < text.length; i++) {
    const ch = text[i]
    if (q) { if (ch === '"' && text[i + 1] === '"') { f += '"'; i++ } else if (ch === '"') q = false; else f += ch }
    else if (ch === '"') q = true
    else if (ch === ',') { row.push(f); f = '' }
    else if (ch === '\n' || ch === '\r') { if (ch === '\r' && text[i + 1] === '\n') i++; row.push(f); out.push(row); row = []; f = '' }
    else f += ch
  }
  if (f || row.length) { row.push(f); out.push(row) }
  return out
}
$('importCsv').onchange = async e => {
  const file = e.target.files[0]; e.target.value = ''
  if (!file) return
  const lines = parseCsv(await file.text())
  if (lines[0]?.join(',').trim() !== 'timestamp,exercise,reps,weight_kg,rpe') return toast('Expected columns: timestamp,exercise,reps,weight_kg,rpe')
  const seen = new Set(sets.map(s => s.timestamp + s.exercise)); let added = 0, bad = 0
  for (const [timestamp, exercise, reps, kg, rpe] of lines.slice(1)) {
    if (!timestamp) continue
    const s = {timestamp, exercise, reps: +reps, weight_kg: kg === '' ? null : +kg, rpe: rpe === '' || rpe == null ? null : +rpe}
    if (isNaN(Date.parse(timestamp)) || !exercise || !(s.reps >= 1) || Number.isNaN(s.weight_kg) || Number.isNaN(s.rpe)) { bad++; continue }
    if (seen.has(timestamp + exercise)) continue
    seen.add(timestamp + exercise); sets.push(s); added++
  }
  sets.sort((a, b) => Date.parse(a.timestamp) - Date.parse(b.timestamp))
  saveSets(); renderLog(); toast(`Imported ${added} sets${bad ? `, skipped ${bad} invalid rows` : ''}`)
}

// ---------- boot ----------
const myPlan = initPlan({$, el, toast, rows, startRoutine, train: () => go('train')})
if (current) setCurrent(current); else { th.value = 0.2; cd.value = 1.1; syncSliders(); setMode(mode) }
renderQueue()

// ---------- coach modes ----------
function setPlanMode(mode) {
  prefs.planMode = mode; savePrefs()
  document.querySelectorAll('.modes [data-plan]').forEach(b => b.setAttribute('aria-pressed', b.dataset.plan === mode))
  document.querySelectorAll('#coach [data-only]').forEach(n => { n.hidden = n.dataset.only !== mode })
}
document.querySelectorAll('.modes [data-plan]').forEach(b => b.onclick = () => setPlanMode(b.dataset.plan))
setPlanMode(prefs.planMode === 'ai' ? 'ai' : 'smart')

// ---------- home ----------
const MAJOR = ['chest', 'lats', 'middle back', 'shoulders', 'quadriceps', 'hamstrings', 'glutes', 'biceps', 'triceps', 'abdominals']
const dayKey = d => `${d.getFullYear()}-${d.getMonth()}-${d.getDate()}`
// Tap the readiness card: today's readiness per muscle, body signals, and what to do today.
const SPLITS = [['Push', ['chest', 'shoulders', 'triceps']], ['Pull', ['lats', 'middle back', 'biceps']], ['Legs', ['quadriceps', 'hamstrings', 'glutes']]]
function openToday() {
  if (!sets.length) return
  const rec = recovery(withOutside(), rows), body = bodyReadiness()
  const p = m => rec[m]?.pct ?? 100
  const pct = Math.round(MAJOR.reduce((a, m) => a + p(m), 0) / MAJOR.length * body.factor)
  const [bestName, bestMuscles] = SPLITS.map(([n, ms]) => [n, ms, ms.reduce((a, m) => a + p(m), 0) / ms.length]).sort((a, b) => b[2] - a[2])[0]
  const allReady = MAJOR.every(m => p(m) >= READY)
  let advice, focus = bestMuscles
  if (body.factor < 0.8) { advice = 'Easy day. Your body signals are well below usual: try mobility, a walk or light technique work. If you lift, keep it to 2–3 sets per exercise at RPE 6–7.'; focus = MAJOR.filter(m => p(m) >= READY) }
  else if (allReady) { advice = 'Everything is recovered. A full-body session or your favourite split, at normal effort.'; focus = ['chest', 'lats', 'quadriceps', 'shoulders', 'hamstrings'] }
  else advice = `${bestName} day: ${bestMuscles.map(m => `${NAME[m]} ${p(m)}%`).join(', ')}.${body.factor < 1 ? ' Go a little lighter than usual.' : ''}`
  $('tPct').textContent = pct
  $('tAdvice').textContent = advice
  $('tBody').textContent = $('hBodyText').textContent || 'Connect Apple Health or Health Connect to add HRV, resting heart rate and sleep.'
  $('tList').replaceChildren(...[...MAJOR].sort((a, b) => p(a) - p(b)).map(m => {
    const r = rec[m], v = p(m), ok = v >= READY
    return el('li', {}, el('b', {textContent: NAME[m] || m}),
      el('div', {className: 'meter'}, el('i', {style: `width:${v}%;background:${ok ? 'var(--green)' : v >= 50 ? 'var(--orange)' : 'var(--red)'}`})),
      el('small', {textContent: ok ? `${v}% · ready` : `${v}% · ready in ${r.readyIn ? (r.readyIn >= 24 ? Math.round(r.readyIn / 24) + ' d' : r.readyIn + ' h') : '4+ d'}`}))
  }))
  $('tPlan').onclick = () => { $('todayDlg').close(); setPlanMode('smart'); prefs.muscles = focus.length ? focus : recoveredMuscles(); savePrefs(); go('coach'); seed = Date.now() % 997; plan(); $('planOut').scrollIntoView({block: 'start', behavior: 'smooth'}) }
  $('todayDlg').showModal()
}
function renderHome() {
  try { renderSupport() } catch {}
  const now = new Date(), h = now.getHours()
  $('hDate').textContent = now.toLocaleDateString(undefined, {weekday: 'long', month: 'long', day: 'numeric'})
  $('hHello').textContent = h < 5 ? 'Late session?' : h < 12 ? 'Good morning' : h < 18 ? 'Good afternoon' : 'Good evening'
  const has = sets.length > 0
  if (window.Capacitor?.isNativePlatform?.()) $('hApk').closest('.card').hidden = true
  $('hIntro').hidden = has; $('hWeekCard').hidden = !has; $('hReady').hidden = !has; $('hLead').hidden = has
  $('hPwa').onclick = e => { e.preventDefault(); toast(/iphone|ipad/i.test(navigator.userAgent) ? 'Tap Share, then Add to Home Screen' : 'Use your browser menu: Install app or Add to Home Screen') }
  $('hStart').onclick = () => { setPlanMode('smart'); prefs.muscles = recoveredMuscles(); savePrefs(); go('coach'); seed = Date.now() % 997; if (prefs.muscles.length) { plan(); $('planOut').scrollIntoView({block: 'start', behavior: 'smooth'}) } else toast('Everything is still recovering. Rest day?') }
  $('hTrain').onclick = () => go('train')
  $('hReady').onclick = openToday
  $('hReady').onkeydown = e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); openToday() } }
  if (!has) { $('hStart').textContent = 'Get started'; return }
  const rec = recovery(withOutside(), rows)
  const body = bodyReadiness()
  renderHeart(body)
  const pct = Math.round(MAJOR.reduce((a, m) => a + (rec[m]?.pct ?? 100), 0) / MAJOR.length * body.factor)
  $('hRing').style.setProperty('--p', pct); $('hPct').textContent = pct
  const ready = MAJOR.filter(m => (rec[m]?.pct ?? 100) >= READY), tired = MAJOR.filter(m => (rec[m]?.pct ?? 100) < READY)
  const list = a => a.slice(0, 3).map(m => NAME[m] || m).join(', ') + (a.length > 3 ? ` +${a.length - 3}` : '')
  const low = body.factor < 1
  $('hWho').replaceChildren(el('b', {textContent: low ? 'Go easier today' : !tired.length ? 'Fully charged' : pct >= 65 ? 'Ready to train' : 'Take it easy'}), el('br'),
    document.createTextNode(ready.length ? `Ready: ${list(ready)}` : 'Most muscles are still recovering'),
    ...(tired.length ? [el('br'), el('span', {style: 'opacity:.8', textContent: `Recovering: ${list(tired)}`})] : []))
  $('hStart').textContent = ready.length ? 'Plan today' : 'Plan a light day'
  // week strip, Monday first
  const monday = new Date(now); monday.setHours(0, 0, 0, 0); monday.setDate(monday.getDate() - (monday.getDay() + 6) % 7)
  const trained = new Set(sets.map(s => dayKey(new Date(s.timestamp))))
  $('hWeek').replaceChildren(...Array.from({length: 7}, (_, i) => {
    const d = new Date(monday); d.setDate(d.getDate() + i)
    const on = trained.has(dayKey(d)), today = dayKey(d) === dayKey(now)
    return el('div', {}, document.createTextNode(d.toLocaleDateString(undefined, {weekday: 'narrow'})),
      el('i', {className: (on ? 'on' : '') + (today ? ' today' : ''), textContent: d.getDate(), title: on ? 'Trained' : ''}))
  }))
  let streak = 0
  for (const d = new Date(now); trained.has(dayKey(d)) || (streak === 0 && dayKey(d) === dayKey(now)); d.setDate(d.getDate() - 1)) if (trained.has(dayKey(d))) streak++
  const weekCount = Array.from({length: 7}, (_, i) => { const d = new Date(monday); d.setDate(d.getDate() + i); return trained.has(dayKey(d)) }).filter(Boolean).length
  $('hStreak').textContent = streak > 1 ? `🔥 ${streak}-day streak` : `${weekCount} of 7 days`
  const wk = weekStats(sets, now)
  $('hSessions').textContent = wk.sessions
  $('hSets').textContent = wk.sets
  const kg = wk.volume
  $('hVol').textContent = kg >= 10000 ? (kg / 1000).toFixed(1) + 'k' : Math.round(kg)
  // Android home screen widget (native app only).
  try { window.Capacitor?.Plugins?.RepWaveWidget?.update({readiness: pct, streak, weekSessions: wk.sessions, weekSets: wk.sets,
    focus: ready.length ? 'Ready: ' + list(ready) : 'Most muscles are recovering'}) } catch {}
  const last = sets.reduce((a, s) => !a || s.timestamp > a.timestamp ? s : a, null)
  $('hLast').textContent = last ? `Last set: ${last.exercise}, ${last.reps} reps · ${fmtDate(last.timestamp)}` : ''
}


// ---------- body readiness (Health Connect: HRV, resting heart rate, sleep, other workouts) ----------
var vitals = null   // var: read by render code that can run before this line
// Workouts from other apps count toward muscle recovery, minus RepWave's own (already in the log).
function withOutside() { return vitals?.workouts?.length ? [...sets, ...outsideSets(vitals.workouts)] : sets }
function bodyReadiness() {
  const heart = vitals && heartReadiness(vitals.hrv || [], vitals.rhr || [])
  const night = vitals && sleepReadiness(vitals.sleep || [])
  const recent = (vitals?.workouts || []).filter(w => Date.now() - Date.parse(w.end) < 3 * 864e5 && ACTIVITY_NAME[w.type])
  return {heart, night, recent, factor: Math.max(0.6, (heart?.factor ?? 1) * (night?.factor ?? 1))}
}
function renderHeart(b) {
  const {heart: h, night: n, recent} = b
  $('hBody').hidden = !h && !n && !recent.length
  if ($('hBody').hidden) return
  const worst = b.factor < 0.85 ? 'very' : b.factor < 1 ? 'low' : 'good'
  const tag = $('hBodyTag'); tag.className = 'tag ' + worst
  tag.textContent = worst === 'good' ? 'Recovered' : worst === 'low' ? 'A bit run down' : 'Take it easy'
  $('hHrv').textContent = h?.hrv ?? '–'; $('hHrvUsual').textContent = h?.usualHrv ?? '–'
  $('hRhr').textContent = h?.rhr ?? '–'; $('hRhrUsual').textContent = h?.usualRhr ?? '–'
  $('hSleep').textContent = n ? fmtHours(n.hours) : '–'; $('hSleepUsual').textContent = n ? fmtHours(n.usual) : '–'
  const lines = []
  if (h) lines.push(heartAdvice[h.status])
  if (n && n.factor < 1) lines.push(n.status === 'very short' ? 'You slept much less than usual.' : 'A shorter night than usual.')
  if (recent.length) lines.push('Also counted: ' + recent.slice(-3).map(w => `${ACTIVITY_NAME[w.type]} ${Math.round((Date.parse(w.end) - Date.parse(w.start)) / 60e3)} min`).join(', ') + '.')
  if (b.factor < 1) lines.push(`Readiness lowered ${Math.round((1 - b.factor) * 100)}%.`)
  $('hBodyText').textContent = lines.join(' ')
}
const fmtHours = h => `${Math.floor(h)}h ${String(Math.round((h % 1) * 60)).padStart(2, '0')}`

// ---------- voluntary support ----------
// RepWave is free everywhere. After someone has used it for a while (20 sets), Home shows a small,
// dismissible note with a link to chip in. Hidden for good once dismissed or tapped, and never shown
// if no support link is configured.
const native = !!window.Capacitor?.isNativePlatform?.()
// Inside the Android app, website links (About, Simulator, Docs) don't belong; keep the catalog.
if (native) document.querySelectorAll('header nav a').forEach(a => { if (!/Directory/.test(a.getAttribute('href'))) a.remove() })
function renderSupport() {
  const url = config.supportUrl, seen = localStorage.getItem('repwave.support')
  $('hSupport').hidden = !url || !!seen || sets.length < 20
  if (url) $('hSupportGo').href = url
}
$('hSupportGo').onclick = () => { localStorage.setItem('repwave.support', 'opened'); setTimeout(renderSupport, 300) }
$('hSupportX').onclick = () => { localStorage.setItem('repwave.support', 'hidden'); renderSupport() }


// ---------- smart weights ----------
const beforeToday = () => { const d = new Date(); d.setHours(0, 0, 0, 0); return sets.filter(s => new Date(s.timestamp) < d) }
const weightFor = r => prefs.profile ? suggestWeight(r, beforeToday(), prefs.profile) : null
const LABEL = {up: '↑ Go up', down: '↓ Go lighter', keep: '= Same weight', start: 'Start here'}
function renderSuggest() {
  const box = $('tSuggest')
  if (!current) { box.hidden = true; return }
  box.hidden = false
  if (!prefs.profile) {
    box.replaceChildren(el('div', {style: 'flex:1'}, el('strong', {textContent: 'Not sure what weight to use?'}), el('small', {textContent: 'Answer 5 quick questions for a starting weight that adapts as you log sets.'})),
      el('button', {className: 'primary', textContent: 'Set up', onclick: openWeights}))
    return
  }
  const w = weightFor(current)
  if (!w) { box.hidden = true; return }
  const q = prefs.queue.find(x => x.name === current.name), warm = q && prog.isWarmup(q)
  const kg = warm ? prog.warmKg(w.kg, q.warmDone || 0) : w.kg
  const reps = warm ? `warm-up ${(q.warmDone || 0) + 1} of ${q.warmup} · 8 easy reps` : `${w.reps[0]}–${w.reps[1]} reps`
  const bar = kg != null && current.equipment === 'barbell' ? prog.plates(kg) : null
  box.replaceChildren(
    el('b', {textContent: kg == null ? 'Body' : `${kg} kg`}),
    el('div', {style: 'flex:1;min-width:0'}, el('strong', {textContent: (kg != null && ['dumbbell', 'kettlebells'].includes(current.equipment) ? 'each hand · ' : '') + reps}),
      el('small', {textContent: warm ? 'Light sets to get ready. They don’t count toward volume or bests.' : w.why}),
      ...(bar && bar.plates.length ? [el('small', {className: 'plates', textContent: `Each side of a 20 kg bar: ${bar.plates.join(' + ')} kg${bar.left ? ` (+${bar.left} kg you can't make)` : ''}`})] : [])),
    ...(LABEL[w.action] && !warm ? [el('span', {className: 'arrow ' + w.action, textContent: LABEL[w.action]})] : []))
  box.title = 'Tap to change your answers'
  box.onclick = openWeights
}
function openWeights() {
  const f = $('wForm'), p = prefs.profile
  if (p) for (const k of ['goal', 'level', 'sex', 'step']) { const i = f.querySelector(`input[name=${k}][value="${p[k]}"]`); if (i) i.checked = true }
  if (p?.bw) f.elements.bw.value = p.bw
  $('wDlg').showModal()
}
$('wDlg').addEventListener('close', () => {
  if ($('wDlg').returnValue !== 'save') return
  const f = new FormData($('wForm'))
  const bw = +f.get('bw')
  if (!(bw >= 30 && bw <= 250)) return toast('Enter a body weight between 30 and 250 kg')
  prefs.profile = {goal: f.get('goal'), level: f.get('level'), sex: f.get('sex'), step: +f.get('step'), bw}
  savePrefs(); renderSuggest(); toast(`Weights set for ${GOALS[prefs.profile.goal].label.toLowerCase()}`)
})
renderSuggest()


// ---------- personal counter tuning ----------
const calibration = makeCalibration(localStorage)
prefs.calib ||= {}
const defaultsFor = r => ({th: r.threshold ?? 0.2, cd: r.cooldown ?? 1.1})
function learnCounter(truth) {
  const r = lastRec; lastRec = null
  if (!r || r.name !== current?.name || !calibration.add(r.name, r.samples, truth, r.raw)) return
  const f = fitCounter(calibration.recordings(r.name).filter(x => x.raw === r.raw), defaultsFor(lookup(r.name) || current))
  if (!f) return
  const was = prefs.calib[r.name]
  prefs.calib[r.name] = {th: f.th, cd: f.cd, sets: f.sets}
  savePrefs()
  th.value = f.th; cd.value = f.cd; syncSliders(); renderCalib()
  if (r.counted !== truth || (was && (was.th !== f.th || was.cd !== f.cd)))
    setTimeout(() => toast(f.err === 0 ? `Counter tuned to you: it would have counted ${f.sets > 1 ? `all ${f.sets} recent sets` : 'that set'} right` : `Counter tuned to you from ${f.sets} set${f.sets > 1 ? 's' : ''}`), 1600)
}
function renderCalib() {
  const c = current && prefs.calib[current.name]
  $('calibNote').replaceChildren(c
    ? document.createTextNode(`Tuned to you from ${Math.min(c.sets, CALIB_SETS)} of ${CALIB_SETS} sets of this exercise. `)
    : document.createTextNode('Learning: fix the rep count before saving and the counter tunes itself to you over your next 5 sets. '),
    ...(c ? [el('button', {className: 'ghost', type: 'button', textContent: 'Reset', style: 'min-height:0;padding:0 4px', onclick: () => {
      calibration.forget(current.name); delete prefs.calib[current.name]; savePrefs()
      const d = defaultsFor(current); th.value = d.th; cd.value = d.cd; syncSliders(); renderCalib(); toast('Counter reset to the defaults')
    }})] : []))
}
renderCalib()


// ---------- Health Connect (Android app) ----------
const HC = native ? (window.Capacitor.Plugins?.HealthConnect || window.Capacitor.registerPlugin?.('HealthConnect')) : null
prefs.hcSaved ||= {}
async function syncHealth(force = false) {
  if (!HC || !prefs.hc) return
  for (const w of dueWorkouts(sets, prefs.hcSaved, Date.now(), force)) {
    try {
      await HC.saveWorkout({id: w.id, start: w.start, end: w.end, version: w.version, title: w.title, notes: w.notes})
      prefs.hcSaved[w.day] = w.version; savePrefs()
      if (force) toast('Workout saved to Health Connect')
    } catch (e) { $('hcNote').textContent = 'Couldn’t save: ' + (e.message || e); break }
  }
}
async function loadVitals() {
  try {
    const v = await HC.readVitals({days: 31})
    vitals = {hrv: v.hrv || [], rhr: v.rhr || [], sleep: v.sleep || [], workouts: v.workouts || [], weight: v.weight || []}
    syncBodyweight()
    if (location.hash.slice(1).startsWith('home') || !location.hash) renderHome()
  } catch {}
  setHeartRates()
}
// Average and peak heart rate for recent sets, from a Fitbit or other watch that writes to Health Connect.
async function setHeartRates() {
  if (!HC?.readHeartRate) return
  const want = setHr.wanted(sets, Date.now() - 7 * 86400e3)
  if (!want.length) return
  let filled = 0
  for (const r of setHr.ranges(want)) {
    try {
      const {samples = []} = await HC.readHeartRate({start: new Date(r.start).toISOString(), end: new Date(r.end).toISOString()})
      filled += setHr.apply(sets, want.filter(w => w.start >= r.start && w.end <= r.end), samples)
    } catch {}
  }
  if (filled) { saveSets(); if (!$('log').hidden) renderLog() }
}
async function renderHealth() {
  if (!HC) return
  $('hcBox').hidden = false
  try {
    const a = await HC.availability()
    if (a.status !== 'available') { $('hcOn').checked = false; $('hcOn').disabled = a.status === 'unavailable'
      $('hcNote').textContent = a.status === 'update' ? 'Update Health Connect from the Play Store to use this.' : 'Health Connect isn’t available on this phone.'; return }
    if (prefs.hc && !a.granted) prefs.hc = false
    $('hcOn').checked = !!prefs.hc
    if (prefs.hc && a.vitals) loadVitals()
    // Connected before heart rate was read: offer to allow it (Health Connect asks; nothing is automatic).
    $('hcHeart').hidden = !(prefs.hc && a.granted && a.heart === false)
  } catch {}
}
if (HC) {
  $('hcHeart').onclick = async () => {
    try { const r = await HC.requestWrite(); $('hcHeart').hidden = !!r.heart; if (r.heart) { toast('Heart rate allowed'); loadVitals() } } catch (e) { toast(e.message || 'Couldn’t open Health Connect') }
  }
  $('hcOn').onchange = async () => {
    if (!$('hcOn').checked) { prefs.hc = false; savePrefs(); return }
    try {
      const r = (await HC.availability()).granted ? {granted: true} : await HC.requestWrite()
      prefs.hc = !!r.granted; savePrefs(); $('hcOn').checked = prefs.hc
      if (prefs.hc) { toast('Connected to Health Connect'); syncHealth(); if (r.vitals) loadVitals() }
      else toast('Health Connect access wasn’t allowed')
    } catch (e) { $('hcOn').checked = false; toast(e.message || 'Health Connect unavailable') }
  }
  renderHealth(); syncHealth()
  setInterval(syncHealth, 60e3)
  document.addEventListener('visibilitychange', () => { if (!document.hidden) { syncHealth(); renderHealth() } })
}

// ---------- Wear OS watch (Android app) ----------
// Same flow as the Apple Watch: start a set from the phone, follow it live, and the watch's saved
// sets land in this log. Only shown when a RepWave watch is connected.
var wearMissing = false, wearName = ""
var WEAR
WEAR = native ? (window.Capacitor.Plugins?.WearLink || window.Capacitor.registerPlugin?.('WearLink')) : null
prefs.wearSeen ||= []
async function wearCheck() {
  if (!WEAR) return
  try {
    const st = await WEAR.status(), w = st.watches?.[0]
    wearMissing = !!w && w.installed === false; wearName = w ? (w.name || 'your watch') : ''
    $('tWatch').dataset.state = w ? 'ok' : 'none'
    if (w) $('tWatch').textContent = wearMissing ? `⌚ Install RepWave on ${wearName}` : `⌚ Start on ${wearName}`
    // A watch running RepWave is the easiest way to count: suggest it the first time it appears.
    if (w && !wearMissing && !prefs.watchSuggested && !running) { prefs.watchSuggested = true; prefs.mode = 'watch'; savePrefs(); setMode('watch') }
  } catch { $('tWatch').dataset.state = 'none' }
  if (mode === 'watch') renderWatchPanel()
  try {
    const {sets: got = []} = await WEAR.takeSets()
    let added = 0
    for (const w of got) {
      if (!w?.id || prefs.wearSeen.includes(w.id)) continue
      const entry = {timestamp: w.timestamp, exercise: w.exercise, reps: w.reps, weight_kg: w.weight_kg || null, rpe: w.rpe ?? null,
        ...(w.hr_avg ? {hr_avg: w.hr_avg, hr_max: w.hr_max} : {}), source: 'watch'}
      celebrate(prog.newBest(sets, entry))
      sets.push(entry)
      prefs.wearSeen = [...prefs.wearSeen, w.id].slice(-500); added++
    }
    if (added) { saveSets(); savePrefs(); toast(`${added} set${added === 1 ? '' : 's'} from your watch`); go(location.hash.slice(1)) }
  } catch {}
}
if (WEAR) {
  $('tWatch').onclick = async () => {
    if (wearMissing) {
      try { await WEAR.installOnWatch(); toast('Check your watch: tap Install') }
      catch { toast('Couldn’t open the store on your watch. See the install steps on the RepWave website.') }
      return
    }
    if (!current) return toast('Pick an exercise first')
    try { await WEAR.start({exercise: current.name, cue: current.cue || '', kg: weightFor(current)?.kg || 0}); toast('Starting on your watch…') }
    catch (e) { toast(e.message || 'Couldn’t reach the watch') }
  }
  let liveTimer
  WEAR.addListener?.('live', l => {
    clearTimeout(liveTimer)
    if (l.phase === 'done') { $('liveBar').hidden = true; wearCheck(); return }
    $('liveBar').hidden = false; $('liveName').textContent = l.exercise
    $('liveState').textContent = {recording: 'Counting on your watch', review: 'Check the count on your watch', rest: 'Resting', countdown: 'Get ready…'}[l.phase] || 'Ready on your watch'
    $('liveReps').textContent = ['recording', 'review'].includes(l.phase) ? l.reps : ''
    if (mode === 'watch') $('wpTitle').textContent = l.phase === 'recording' ? `Counting on your watch · ${l.reps}` : l.phase === 'rest' ? 'Resting' : 'Count on your watch'
    $('liveHr').textContent = l.bpm ? `♥ ${l.bpm}` : ''
    if (l.phase === 'rest') wearCheck()
    liveTimer = setTimeout(() => { $('liveBar').hidden = true }, 120e3)
  })
  wearCheck(); setInterval(wearCheck, 20e3)
  document.addEventListener('visibilitychange', () => { if (!document.hidden) wearCheck() })
}

go(location.hash.slice(1))
if ('serviceWorker' in navigator && (location.protocol === 'https:' || location.hostname === 'localhost')) {
  // The first visit isn't served by the worker, so it lacks the isolation headers that let the
  // model use several threads. Reload once to pick them up, but only if the person hasn't started
  // using the page yet; otherwise it applies on the next visit.
  let touched = false
  for (const ev of ['pointerdown', 'keydown', 'input']) addEventListener(ev, () => { touched = true }, {once: true, capture: true})
  const reloadOnce = () => {
    if (crossOriginIsolated || touched || sessionStorage.getItem('repwave.isolated')) return
    sessionStorage.setItem('repwave.isolated', '1'); location.reload()
  }
  navigator.serviceWorker.register('sw.js').then(() => navigator.serviceWorker.ready).then(() => {
    if (navigator.serviceWorker.controller) reloadOnce()
    else navigator.serviceWorker.addEventListener('controllerchange', reloadOnce, {once: true})
  }).catch(() => {})
}
