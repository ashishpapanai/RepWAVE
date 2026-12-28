// "My plan": saved exercises, routines and reminders. Everything lives in this browser's storage.
// There is no server: notifications fire only while RepWave is open (or installed and running), and
// calendar export lets the person's own calendar app deliver reminders when RepWave is closed.

const KEY = 'repwave.plan'
const DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']
const ICS_DAYS = ['SU', 'MO', 'TU', 'WE', 'TH', 'FR', 'SA']
const read = () => { try { return JSON.parse(localStorage.getItem(KEY)) || {} } catch { return {} } }

import {deliver} from './share.js'

export function initPlan({$, el, toast, rows, startRoutine, train}) {
  const data = Object.assign({favorites: [], routines: [], reminders: [], fired: {}}, read())
  const save = () => { try { localStorage.setItem(KEY, JSON.stringify(data)) } catch { toast('Storage unavailable on this device') } }
  const id = () => Math.random().toString(36).slice(2, 10)

  // ---------- saved exercises ----------
  const isFavorite = name => data.favorites.includes(name)
  function toggleFavorite(name) {
    data.favorites = isFavorite(name) ? data.favorites.filter(n => n !== name) : [...data.favorites, name]
    save(); render()
    return isFavorite(name)
  }

  // ---------- routines ----------
  function saveRoutine(items, suggested) {
    if (!items.length) return toast('Nothing to save yet')
    const name = prompt('Name this routine', suggested || 'My routine')?.trim()
    if (!name) return
    data.routines.push({id: id(), name: name.slice(0, 60), items: items.map(i => ({name: i.name, sets: i.sets || 3}))})
    save(); render(); toast(`Saved “${name}” to My plan`)
  }

  // ---------- reminders ----------
  const pad = n => String(n).padStart(2, '0')
  const dayKey = d => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`
  function at(day, time) { const [h, m] = time.split(':').map(Number); const d = new Date(day); d.setHours(h, m, 0, 0); return d }
  function next(r, from = new Date()) {
    for (let i = 0; i < 8; i++) {
      const d = new Date(from); d.setDate(d.getDate() + i)
      if (r.days.includes(d.getDay())) { const t = at(d, r.time); if (t > from) return t }
    }
    return null
  }
  const label = r => r.routineId ? (data.routines.find(x => x.id === r.routineId)?.name || 'Workout') : 'Workout'
  const permission = () => typeof Notification === 'undefined' ? 'unsupported' : Notification.permission

  async function notify(r) {
    const title = `Time for ${label(r)}`, body = 'Open RepWave to start. Your plan stays on this device.'
    if (permission() === 'granted') {
      try {
        const reg = await navigator.serviceWorker?.getRegistration()
        if (reg) return reg.showNotification(title, {body, tag: r.id, icon: 'web/icon.svg', data: {url: './#mine'}})
        return new Notification(title, {body, tag: r.id, icon: 'web/icon.svg'})
      } catch {}
    }
    banner(r, title)
  }
  function banner(r, title) {
    const box = $('dueBanner')
    box.hidden = false
    box.replaceChildren(el('div', {style: 'min-width:0'}, el('b', {textContent: title}), el('br'),
      el('small', {textContent: `Planned for ${r.time} today`})),
      el('div', {className: 'row', style: 'gap:4px'},
        el('button', {className: 'primary', textContent: 'Start', onclick: () => { box.hidden = true; startPlanned(r) }}),
        el('button', {className: 'ghost', textContent: 'Dismiss', onclick: () => { box.hidden = true }})))
  }
  function startPlanned(r) {
    const routine = data.routines.find(x => x.id === r.routineId)
    if (routine) startRoutine(routine.items); else train()
  }
  // Fire anything due today that hasn't fired yet. Reminders missed while the page was closed
  // show as an in-app banner for the rest of that day instead of a late notification.
  function check() {
    const now = new Date(), today = dayKey(now)
    for (const r of data.reminders) {
      if (!r.enabled || !r.days.includes(now.getDay()) || data.fired[r.id] === today) continue
      const due = at(now, r.time)
      if (due > now) continue
      data.fired[r.id] = today; save()
      if (now - due < 5 * 60e3) notify(r); else banner(r, `Missed: ${label(r)}`)
    }
  }

  // ---------- calendar export (.ics) ----------
  const esc = t => String(t).replace(/[\\;,]/g, m => '\\' + m).replace(/\n/g, '\\n')
  const stamp = d => `${d.getFullYear()}${pad(d.getMonth() + 1)}${pad(d.getDate())}T${pad(d.getHours())}${pad(d.getMinutes())}00`
  function ics(r) {
    const start = next(r) || at(new Date(), r.time)
    const routine = data.routines.find(x => x.id === r.routineId)
    const desc = routine ? routine.items.map(i => `${i.name} (${i.sets} sets)`).join('\n') : 'Strength workout'
    const utc = new Date().toISOString().replace(/[-:]/g, '').replace(/\.\d+/, '')
    return ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//RepWave//Local plan//EN', 'CALSCALE:GREGORIAN',
      'BEGIN:VEVENT', `UID:${r.id}@repwave.local`, `DTSTAMP:${utc}`, `DTSTART:${stamp(start)}`, `DURATION:PT${r.minutes || 45}M`,
      `RRULE:FREQ=WEEKLY;BYDAY=${r.days.map(d => ICS_DAYS[d]).join(',')}`,
      `SUMMARY:${esc('RepWave: ' + label(r))}`, `DESCRIPTION:${esc(desc)}`,
      'BEGIN:VALARM', 'ACTION:DISPLAY', `DESCRIPTION:${esc('Time for ' + label(r))}`, `TRIGGER:-PT${r.lead || 0}M`, 'END:VALARM',
      'END:VEVENT', 'END:VCALENDAR'].join('\r\n') + '\r\n'
  }
  function download(name, text, type) {
    const a = el('a', {href: URL.createObjectURL(new Blob([text], {type})), download: name})
    document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 1000)
  }

  // ---------- render ----------
  function render() {
    // notification consent
    const p = permission()
    $('notifyState').textContent = {granted: 'Allowed', denied: 'Blocked', default: 'Not asked', unsupported: 'Not supported'}[p]
    $('notifyState').className = 'tag ' + (p === 'granted' ? 'volt' : p === 'denied' ? '' : 'cyan')
    $('notifyAsk').hidden = p !== 'default'
    $('notifyDenied').hidden = p !== 'denied'

    // backup status: nudge when there's data and no recent backup
    const logged = (() => { try { return (JSON.parse(localStorage.getItem('repwave')) || []).length } catch { return 0 } })()
    const age = data.lastBackup ? (Date.now() - Date.parse(data.lastBackup)) / 864e5 : Infinity
    $('backupState').textContent = data.lastBackup ? `LAST BACKUP · ${new Date(data.lastBackup).toLocaleDateString()}` : 'NO BACKUP YET'
    $('backupState').style.color = logged && age > 7 ? 'var(--red)' : 'var(--label-3)'
    if (logged && age > 7) $('backupState').textContent += ` · ${logged} sets only on this device`

    // favorites
    const fav = $('favorites')
    fav.replaceChildren(...(data.favorites.length ? data.favorites.map(name => el('li', {},
      el('span', {textContent: name}),
      el('div', {className: 'acts'},
        el('button', {className: 'ghost', textContent: 'Train', onclick: () => { const r = rows.find(x => x.name === name); if (r) startRoutine([{name, sets: 3}], true) }}),
        el('button', {className: 'ghost danger', textContent: 'Remove', 'aria-label': 'Remove ' + name, onclick: () => toggleFavorite(name)}))))
      : [el('li', {className: 'muted', textContent: 'Tap “Save” on any exercise to keep it here.'})]))

    // routines
    $('routines').replaceChildren(...(data.routines.length ? data.routines.map(r => el('li', {},
      el('div', {style: 'min-width:0'}, el('b', {textContent: r.name}), el('br'),
        el('small', {textContent: r.items.map(i => i.name).join(' · ')})),
      el('div', {className: 'acts'},
        el('button', {className: 'ghost', textContent: 'Start', onclick: () => startRoutine(r.items)}),
        el('button', {className: 'ghost danger', textContent: 'Delete', 'aria-label': 'Delete ' + r.name, onclick: () => {
          if (!confirm(`Delete routine “${r.name}”? Reminders for it become general workout reminders.`)) return
          data.routines = data.routines.filter(x => x !== r)
          data.reminders.forEach(x => { if (x.routineId === r.id) x.routineId = '' })
          save(); render()
        }}))))
      : [el('li', {className: 'muted', textContent: 'Build a session in Coach, then tap “Save as routine”.'})]))

    // reminder form routine options
    const sel = $('remWhat'), keep = sel.value
    sel.replaceChildren(el('option', {value: '', textContent: 'Any workout'}), ...data.routines.map(r => el('option', {value: r.id, textContent: r.name})))
    sel.value = data.routines.some(r => r.id === keep) ? keep : ''

    // reminders
    $('reminders').replaceChildren(...(data.reminders.length ? data.reminders.map(r => {
      const n = next(r)
      const toggle = el('input', {type: 'checkbox', checked: r.enabled, onchange: () => { r.enabled = toggle.checked; save(); render() }})
      toggle.setAttribute('aria-label', 'Reminder on')
      return el('li', {className: r.enabled ? '' : 'off'},
        el('label', {className: 'check', style: 'min-width:0;flex:1'}, toggle,
          el('span', {style: 'min-width:0'}, el('b', {textContent: label(r)}), el('br'),
            el('small', {className: 'mono', textContent: `${r.days.map(d => DAYS[d]).join(' ')} · ${r.time}` + (r.enabled && n ? ` · next ${n.toLocaleDateString(undefined, {weekday: 'short'})} ${r.time}` : '')}))),
        el('div', {className: 'acts'},
          el('button', {className: 'ghost', textContent: 'Calendar', title: 'Download a calendar file with an alert', onclick: () => download(`repwave-${label(r).replace(/\W+/g, '-').toLowerCase()}.ics`, ics(r), 'text/calendar')}),
          el('button', {className: 'ghost danger', textContent: 'Delete', 'aria-label': 'Delete reminder', onclick: () => { data.reminders = data.reminders.filter(x => x !== r); delete data.fired[r.id]; save(); render() }})))
    }) : [el('li', {className: 'muted', textContent: 'No reminders yet.'})]))
  }

  // ---------- wire up ----------
  const dayBox = $('remDays'), chosenDays = new Set([1, 3, 5])
  DAYS.forEach((d, i) => {
    const b = el('button', {className: 'chip', type: 'button', textContent: d})
    b.setAttribute('aria-pressed', chosenDays.has(i))
    b.onclick = () => { chosenDays.has(i) ? chosenDays.delete(i) : chosenDays.add(i); b.setAttribute('aria-pressed', chosenDays.has(i)) }
    dayBox.append(b)
  })
  $('remAdd').onclick = () => {
    const time = $('remTime').value
    if (!chosenDays.size) return toast('Pick at least one day')
    if (!/^\d\d:\d\d$/.test(time)) return toast('Pick a time')
    data.reminders.push({id: id(), routineId: $('remWhat').value, days: [...chosenDays].sort(), time, enabled: true, lead: +$('remLead').value || 0})
    save(); render()
    toast(permission() === 'granted' ? 'Reminder added' : 'Reminder added. Allow notifications or add it to your calendar to be alerted.')
  }
  $('notifyAsk').onclick = async () => {
    if (permission() === 'unsupported') return toast('This browser does not support notifications. Use Calendar instead.')
    await Notification.requestPermission()
    render()
    if (permission() === 'granted') notifyTest()
  }
  async function notifyTest() {
    try {
      const reg = await navigator.serviceWorker?.getRegistration()
      const opts = {body: 'Reminders are on. They stay on this device.', icon: 'web/icon.svg', tag: 'repwave-test'}
      reg ? reg.showNotification('RepWave', opts) : new Notification('RepWave', opts)
    } catch {}
  }

  // full backup / restore / delete: the data is the person's, so they can take it or wipe it
  const KEYS = ['repwave', 'repwave.web', KEY]
  $('backup').onclick = async () => {
    const all = {}; for (const k of KEYS) { try { all[k] = JSON.parse(localStorage.getItem(k)) } catch { all[k] = null } }
    const how = await deliver(`repwave-backup-${dayKey(new Date())}.json`, JSON.stringify({app: 'repwave', version: 1, exported: new Date().toISOString(), data: all}, null, 2), 'application/json')
    if (how === 'cancelled') return
    data.lastBackup = new Date().toISOString(); save(); render()
    toast(how === 'shared' ? 'Backup handed to your chosen app' : how === 'saved' ? 'Backup saved' : 'Backup downloaded. Move it to iCloud Drive or Google Drive to keep it safe.')
  }
  $('restore').onchange = async e => {
    const file = e.target.files[0]; e.target.value = ''
    if (!file) return
    try {
      const json = JSON.parse(await file.text())
      if (json.app !== 'repwave' || !json.data) throw new Error('not a RepWave backup')
      if (!confirm('Replace everything on this device with this backup?')) return
      for (const k of KEYS) if (k in json.data) localStorage.setItem(k, JSON.stringify(json.data[k]))
      location.reload()
    } catch (err) { toast('Could not restore: ' + err.message) }
  }
  $('wipe').onclick = () => {
    if (!confirm('Delete your log, routines, reminders and settings from this device? This cannot be undone. Export a backup first if you want to keep them.')) return
    for (const k of [...KEYS, 'repwave.strava', 'repwave.posts', 'repwave.keys', 'repwave.calib']) { try { localStorage.removeItem(k) } catch {} }
    location.reload()
  }

  render(); check()
  setInterval(check, 30e3)
  document.addEventListener('visibilitychange', () => { if (!document.hidden) { check(); render() } })
  return {isFavorite, toggleFavorite, saveRoutine, render}
}
