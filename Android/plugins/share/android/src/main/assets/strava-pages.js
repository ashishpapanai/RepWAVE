// Made by Tests/strava-pages.py from Apple/Phone/StravaPoster.swift. Do not edit here.
//# rememberMe
for (const box of document.querySelectorAll('input[type=checkbox][name$="remember_me"]')) {
  if (box.checked) box.dataset.repwave = '1'
  else if (!box.dataset.repwave && document.readyState === 'complete') box.click()
}
//# notFound
return /page you.re looking for doesn.t exist/i.test(document.body?.innerText || '') ? 'yes' : 'no'
//# attach
while (document.readyState === 'loading') await new Promise(r => setTimeout(r, 50))
const wait = ms => new Promise(r => setTimeout(r, ms))
const until = async (f, ms = 15000) => { for (let t = 0; t < ms; t += 100) { const v = f(); if (v) return v; await wait(100) } return null }
const shown = e => !!e && e.getClientRects().length > 0
// The browser's own setter: Strava's text boxes ignore a plain `e.value = v` made from the page's side (Android).
const set = (e, v) => { e.focus(); Object.getOwnPropertyDescriptor(Object.getPrototypeOf(e), 'value').set.call(e, v); e.dispatchEvent(new Event('input', {bubbles: true})); e.dispatchEvent(new Event('change', {bubbles: true})); e.blur() }
// Strava greys out Save & View with a class, not the attribute, and ignores clicks until the file is processed.
const ready = b => shown(b) && !b.disabled && !b.classList.contains('disabled')
const same = (a, b) => (a || '').replace(/\s+/g, ' ').trim() === (b || '').replace(/\s+/g, ' ').trim()
const input = await until(() => document.querySelector(selector))
if (!input) return 'missing'
const bytes = Uint8Array.from(atob(b64), c => c.charCodeAt(0)), data = new DataTransfer()
data.items.add(new File([bytes], name, {type}))
input.files = data.files
input.dispatchEvent(new Event('input', {bubbles: true}))
input.dispatchEvent(new Event('change', {bubbles: true}))
return 'ok'
//# uploadState
while (document.readyState === 'loading') await new Promise(r => setTimeout(r, 50))
const wait = ms => new Promise(r => setTimeout(r, ms))
const until = async (f, ms = 15000) => { for (let t = 0; t < ms; t += 100) { const v = f(); if (v) return v; await wait(100) } return null }
const shown = e => !!e && e.getClientRects().length > 0
// The browser's own setter: Strava's text boxes ignore a plain `e.value = v` made from the page's side (Android).
const set = (e, v) => { e.focus(); Object.getOwnPropertyDescriptor(Object.getPrototypeOf(e), 'value').set.call(e, v); e.dispatchEvent(new Event('input', {bubbles: true})); e.dispatchEvent(new Event('change', {bubbles: true})); e.blur() }
// Strava greys out Save & View with a class, not the attribute, and ignores clicks until the file is processed.
const ready = b => shown(b) && !b.disabled && !b.classList.contains('disabled')
const same = (a, b) => (a || '').replace(/\s+/g, ' ').trim() === (b || '').replace(/\s+/g, ' ').trim()
if (/exceeded[^.]{0,40}\buploads?\b|upload limit|too many uploads/i.test(document.body.innerText)) return 'limit'
const bad = [...document.querySelectorAll('#uploadProgress .message.error, #uploadFile .alert-message.error')].find(shown)
if (bad) {
  const link = [...bad.querySelectorAll('a')].map(a => a.pathname.match(/^\/activities\/(\d+)/)).find(Boolean)
  return 'error:' + (link ? link[1] : '') + '|' + bad.innerText.trim().slice(0, 200)
}
return shown(document.querySelector('#uploadProgress input[name=name]')) && [...document.querySelectorAll('.save-and-view')].some(ready) ? 'ready' : 'wait'
//# saveUpload
while (document.readyState === 'loading') await new Promise(r => setTimeout(r, 50))
const wait = ms => new Promise(r => setTimeout(r, ms))
const until = async (f, ms = 15000) => { for (let t = 0; t < ms; t += 100) { const v = f(); if (v) return v; await wait(100) } return null }
const shown = e => !!e && e.getClientRects().length > 0
// The browser's own setter: Strava's text boxes ignore a plain `e.value = v` made from the page's side (Android).
const set = (e, v) => { e.focus(); Object.getOwnPropertyDescriptor(Object.getPrototypeOf(e), 'value').set.call(e, v); e.dispatchEvent(new Event('input', {bubbles: true})); e.dispatchEvent(new Event('change', {bubbles: true})); e.blur() }
// Strava greys out Save & View with a class, not the attribute, and ignores clicks until the file is processed.
const ready = b => shown(b) && !b.disabled && !b.classList.contains('disabled')
const same = (a, b) => (a || '').replace(/\s+/g, ' ').trim() === (b || '').replace(/\s+/g, ' ').trim()
const root = document.querySelector('#uploadProgress')
root.querySelector('.sport-type li[data-value=WeightTraining] a')?.click()
set(root.querySelector('input[name=name]'), title)
const about = root.querySelector('[data-react-class=ActivityDescriptionEdit] textarea')
if (about) set(about, text)
await wait(300)
const save = await until(() => [...document.querySelectorAll('.save-and-view')].find(ready))
if (!save) return 'missing'
save.click()
return 'ok'
//# saveFailed
while (document.readyState === 'loading') await new Promise(r => setTimeout(r, 50))
const wait = ms => new Promise(r => setTimeout(r, ms))
const until = async (f, ms = 15000) => { for (let t = 0; t < ms; t += 100) { const v = f(); if (v) return v; await wait(100) } return null }
const shown = e => !!e && e.getClientRects().length > 0
// The browser's own setter: Strava's text boxes ignore a plain `e.value = v` made from the page's side (Android).
const set = (e, v) => { e.focus(); Object.getOwnPropertyDescriptor(Object.getPrototypeOf(e), 'value').set.call(e, v); e.dispatchEvent(new Event('input', {bubbles: true})); e.dispatchEvent(new Event('change', {bubbles: true})); e.blur() }
// Strava greys out Save & View with a class, not the attribute, and ignores clicks until the file is processed.
const ready = b => shown(b) && !b.disabled && !b.classList.contains('disabled')
const same = (a, b) => (a || '').replace(/\s+/g, ' ').trim() === (b || '').replace(/\s+/g, ' ').trim()
return [...document.querySelectorAll('.saving-error')].some(shown) ? 'yes' : 'no'
//# fillEdit
while (document.readyState === 'loading') await new Promise(r => setTimeout(r, 50))
const wait = ms => new Promise(r => setTimeout(r, ms))
const until = async (f, ms = 15000) => { for (let t = 0; t < ms; t += 100) { const v = f(); if (v) return v; await wait(100) } return null }
const shown = e => !!e && e.getClientRects().length > 0
// The browser's own setter: Strava's text boxes ignore a plain `e.value = v` made from the page's side (Android).
const set = (e, v) => { e.focus(); Object.getOwnPropertyDescriptor(Object.getPrototypeOf(e), 'value').set.call(e, v); e.dispatchEvent(new Event('input', {bubbles: true})); e.dispatchEvent(new Event('change', {bubbles: true})); e.blur() }
// Strava greys out Save & View with a class, not the attribute, and ignores clicks until the file is processed.
const ready = b => shown(b) && !b.disabled && !b.classList.contains('disabled')
const same = (a, b) => (a || '').replace(/\s+/g, ' ').trim() === (b || '').replace(/\s+/g, ' ').trim()
const about = await until(() => document.querySelector('[data-react-class=ActivityDescriptionEdit] textarea'))
const name = document.querySelector('#activity_name'), sport = document.querySelector('#activity_sport_type')
if (!about || !name) return 'missing'
if (sport && [...sport.options].some(o => o.value === 'WeightTraining')) set(sport, 'WeightTraining')
set(name, title)
set(about, text)
const kept = await until(() => same(document.querySelector('input[name="activity[description]"]')?.value, text), 3000)
return kept ? 'ok' : 'description'
//# mediaCount
try { return String((JSON.parse(document.querySelector('[data-react-class=MediaUploader]').dataset.reactProps).media || []).length) } catch { return '' }
//# photoSettled
while (document.readyState === 'loading') await new Promise(r => setTimeout(r, 50))
const wait = ms => new Promise(r => setTimeout(r, ms))
const until = async (f, ms = 15000) => { for (let t = 0; t < ms; t += 100) { const v = f(); if (v) return v; await wait(100) } return null }
const shown = e => !!e && e.getClientRects().length > 0
// The browser's own setter: Strava's text boxes ignore a plain `e.value = v` made from the page's side (Android).
const set = (e, v) => { e.focus(); Object.getOwnPropertyDescriptor(Object.getPrototypeOf(e), 'value').set.call(e, v); e.dispatchEvent(new Event('input', {bubbles: true})); e.dispatchEvent(new Event('change', {bubbles: true})); e.blur() }
// Strava greys out Save & View with a class, not the attribute, and ignores clicks until the file is processed.
const ready = b => shown(b) && !b.disabled && !b.classList.contains('disabled')
const same = (a, b) => (a || '').replace(/\s+/g, ' ').trim() === (b || '').replace(/\s+/g, ' ').trim()
const box = document.querySelector('[data-react-class=MediaUploader]')
const thumb = await until(() => [...box.querySelectorAll('img, video, [style*="background-image"]')].length > 0, 40000)
let last = -1, quiet = 0
for (let t = 0; t < 40000 && quiet < 2000; t += 500) {
  const n = performance.getEntriesByType('resource').length
  quiet = n === last && !box.querySelector('[class*=progress i], [class*=spinner i], [class*=loading i]') ? quiet + 500 : 0
  last = n
  await wait(500)
}
return thumb ? 'ok' : 'missing'
//# saveEdit
while (document.readyState === 'loading') await new Promise(r => setTimeout(r, 50))
const wait = ms => new Promise(r => setTimeout(r, ms))
const until = async (f, ms = 15000) => { for (let t = 0; t < ms; t += 100) { const v = f(); if (v) return v; await wait(100) } return null }
const shown = e => !!e && e.getClientRects().length > 0
// The browser's own setter: Strava's text boxes ignore a plain `e.value = v` made from the page's side (Android).
const set = (e, v) => { e.focus(); Object.getOwnPropertyDescriptor(Object.getPrototypeOf(e), 'value').set.call(e, v); e.dispatchEvent(new Event('input', {bubbles: true})); e.dispatchEvent(new Event('change', {bubbles: true})); e.blur() }
// Strava greys out Save & View with a class, not the attribute, and ignores clicks until the file is processed.
const ready = b => shown(b) && !b.disabled && !b.classList.contains('disabled')
const same = (a, b) => (a || '').replace(/\s+/g, ' ').trim() === (b || '').replace(/\s+/g, ' ').trim()
const save = await until(() => [...document.querySelectorAll('.btn-save-activity')].find(ready))
if (!save) return 'missing'
save.click()
return 'ok'
//# check
while (document.readyState === 'loading') await new Promise(r => setTimeout(r, 50))
const wait = ms => new Promise(r => setTimeout(r, ms))
const until = async (f, ms = 15000) => { for (let t = 0; t < ms; t += 100) { const v = f(); if (v) return v; await wait(100) } return null }
const shown = e => !!e && e.getClientRects().length > 0
// The browser's own setter: Strava's text boxes ignore a plain `e.value = v` made from the page's side (Android).
const set = (e, v) => { e.focus(); Object.getOwnPropertyDescriptor(Object.getPrototypeOf(e), 'value').set.call(e, v); e.dispatchEvent(new Event('input', {bubbles: true})); e.dispatchEvent(new Event('change', {bubbles: true})); e.blur() }
// Strava greys out Save & View with a class, not the attribute, and ignores clicks until the file is processed.
const ready = b => shown(b) && !b.disabled && !b.classList.contains('disabled')
const same = (a, b) => (a || '').replace(/\s+/g, ' ').trim() === (b || '').replace(/\s+/g, ' ').trim()
const html = await (await fetch(path, {credentials: 'same-origin'})).text()
const doc = new DOMParser().parseFromString(html, 'text/html')
const props = c => { try { return JSON.parse(doc.querySelector(`[data-react-class=${c}]`).dataset.reactProps) } catch { return null } }
const has = v => typeof v === 'string' ? same(v, text) : !!v && typeof v === 'object' && Object.values(v).some(has)
if (!same(doc.querySelector('#activity_name')?.getAttribute('value'), title) || !has(props('ActivityDescriptionEdit'))) return 'different'
return 'ok' + (props('MediaUploader')?.media || []).length
