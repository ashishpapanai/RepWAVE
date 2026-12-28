// Sharing and backup without accounts or servers: files go wherever the person sends them
// (Strava upload, iCloud Drive, Google Drive, Files, email) through the system share sheet or a save dialog.

const pad = n => String(n).padStart(2, '0')
const xml = t => String(t).replace(/[<>&"']/g, c => ({'<': '&lt;', '>': '&gt;', '&': '&amp;', '"': '&quot;', "'": '&apos;'}[c]))
export const dayKey = d => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`

/** Sets grouped by local day, newest day first: [[dayKey, sets[]], ...] */
export function days(sets) {
  const map = new Map()
  for (const s of sets) { const k = dayKey(new Date(s.timestamp)); map.has(k) ? map.get(k).push(s) : map.set(k, [s]) }
  return [...map.entries()].sort((a, b) => b[0].localeCompare(a[0]))
}

export function summary(daySets, muscles = []) {
  const all = daySets, work = daySets.filter(s => !s.warmup), groups = new Map()   // warm-ups don't count, as in the iPhone app
  daySets = work.length ? work : all
  for (const s of daySets) groups.has(s.exercise) ? groups.get(s.exercise).push(s) : groups.set(s.exercise, [s])
  const lines = [...groups].map(([name, list]) => {
    const kg = [...new Set(list.map(s => s.weight_kg).filter(v => v > 0))]
    return `${name}: ${list.length} × ${list.map(s => s.reps).join('/')} reps${kg.length ? ' @ ' + kg.join('/') + ' kg' : ''}`
  })
  const volume = daySets.reduce((a, s) => a + (s.weight_kg || 0) * s.reps, 0)
  const date = new Date(daySets[0].timestamp).toLocaleDateString(undefined, {weekday: 'short', day: 'numeric', month: 'short'})
  const chart = muscles.length ? `\n\nMuscles worked\n${muscles.join('\n')}\n` : '\n'
  return `Strength workout · ${date}\n${lines.join('\n')}\n${daySets.length} sets${volume ? ` · ${Math.round(volume).toLocaleString()} kg total volume` : ''}${chart}Tracked with RepWave`
}

/** A Garmin TCX file Strava's "Upload activity" page accepts. No GPS or heart rate: time and notes only. */
export function tcx(daySets, muscles = []) {
  const times = daySets.map(s => Date.parse(s.timestamp)).sort((a, b) => a - b)
  const start = new Date(times[0]), end = new Date(Math.max(times.at(-1) + 120e3, times[0] + 300e3))
  const secs = Math.round((end - start) / 1000), iso = d => d.toISOString().replace(/\.\d+Z$/, 'Z')
  return `<?xml version="1.0" encoding="UTF-8"?>
<TrainingCenterDatabase xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2">
  <Activities>
    <Activity Sport="Other">
      <Id>${iso(start)}</Id>
      <Lap StartTime="${iso(start)}">
        <TotalTimeSeconds>${secs}</TotalTimeSeconds>
        <DistanceMeters>0</DistanceMeters>
        <Calories>0</Calories>
        <Intensity>Active</Intensity>
        <TriggerMethod>Manual</TriggerMethod>
        <Track>
          <Trackpoint><Time>${iso(start)}</Time><DistanceMeters>0</DistanceMeters></Trackpoint>
          <Trackpoint><Time>${iso(end)}</Time><DistanceMeters>0</DistanceMeters></Trackpoint>
        </Track>
      </Lap>
      <Notes>${xml(summary(daySets, muscles))}</Notes>
    </Activity>
  </Activities>
</TrainingCenterDatabase>
`
}

/**
 * Hand a file to the person: the share sheet on phones (Save to Files/iCloud Drive, Google Drive, Strava, mail),
 * a save dialog on desktop Chrome/Edge, otherwise a normal download. Returns how it was handled.
 */
export async function deliver(name, text, type, note) {
  const app = nativeShare()
  if (app) { await app.share({name, type, data: await base64(new Blob([text])), ...(note ? {text: note} : {})}); return 'shared' }
  const file = new File([text], name, {type})
  try {
    if (navigator.canShare?.({files: [file]})) { await navigator.share({files: [file], ...(note ? {text: note} : {title: name})}); return 'shared' }
  } catch (e) { if (e.name === 'AbortError') return 'cancelled' }
  try {
    if (window.showSaveFilePicker) {
      const ext = name.split('.').pop()
      const handle = await showSaveFilePicker({suggestedName: name, types: [{description: name, accept: {[type]: ['.' + ext]}}]})
      const w = await handle.createWritable(); await w.write(text); await w.close(); return 'saved'
    }
  } catch (e) { if (e.name === 'AbortError') return 'cancelled' }
  const a = Object.assign(document.createElement('a'), {href: URL.createObjectURL(file), download: name})
  document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 1000)
  return 'downloaded'
}

/** The Android app's own plugin (share sheet, gallery, Strava). Android's web view has no share sheet or downloads. */
export const nativeShare = () => globalThis.window?.Capacitor?.isNativePlatform?.() ? window.Capacitor.Plugins?.RepWaveShare || null : null
export async function base64(blob) {
  const b = new Uint8Array(await blob.arrayBuffer()); let s = ''
  for (let i = 0; i < b.length; i += 0x8000) s += String.fromCharCode(...b.subarray(i, i + 0x8000))
  return btoa(s)
}

export async function shareText(text) {
  const app = nativeShare()
  if (app) { try { await app.share({text}); return 'shared' } catch {} }
  try { if (navigator.share) { await navigator.share({text}); return 'shared' } } catch (e) { if (e.name === 'AbortError') return 'cancelled' }
  try { await navigator.clipboard.writeText(text); return 'copied' } catch { return 'failed' }
}
