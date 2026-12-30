// Offline shell for the web app. The language model is cached separately by wllama.
const CACHE = 'repwave-v50'
const SHELL = ['./', 'index.html', 'blog/', 'blog/blog.css', 'blog/matching-recofit.html', 'blog/rep-counting.html', 'blog/training-models.html', 'blog/fit-files.html', 'blog/recognising-exercises.html', 'app.html', 'privacy.html', 'web/app.js', 'web/search.js', 'web/coach.js', 'web/data.js', 'web/icon.svg', 'web/icon-180.png', 'web/icon-192.png', 'web/icon-512.png', 'web/theme.css', 'web/plan.js', 'web/recovery.js', 'web/stretches.js', 'web/stretch-data.js', 'web/share.js', 'web/body.js', 'web/strava.js', 'web/config.js', 'web/ai-plan.js', 'web/cloud.js', 'web/weights.js', 'web/calibrate.js', 'web/health.js', 'web/card.js', 'web/fit.js', 'web/post.js', 'Apple/Phone/FitExercises.json', 'web/hrv.js',
  'Zepp/page/counter.js', 'manifest.webmanifest', 'Directory.html', 'simulator.html']
self.addEventListener('install', e => e.waitUntil(caches.open(CACHE).then(c => c.addAll(SHELL)).then(() => self.skipWaiting())))
self.addEventListener('activate', e => e.waitUntil(caches.keys().then(keys =>
  Promise.all(keys.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim())))
// Add cross-origin isolation headers to our own pages (GitHub Pages can't set headers), so the
// on-device model can use several CPU threads. Cross-origin requests (model weights, wllama) use CORS.
function isolate(res) {
  if (!res || res.type !== 'basic' || res.status === 0) return res
  const h = new Headers(res.headers)
  h.set('Cross-Origin-Opener-Policy', 'same-origin')
  h.set('Cross-Origin-Embedder-Policy', 'require-corp')
  h.set('Cross-Origin-Resource-Policy', 'same-origin')
  return new Response(res.body, {status: res.status, statusText: res.statusText, headers: h})
}
// Network first for our own files so updates arrive, cache when offline.
self.addEventListener('fetch', e => {
  const url = new URL(e.request.url)
  if (e.request.method !== 'GET' || url.origin !== location.origin) return
  e.respondWith(fetch(e.request).then(res => {
    if (res.ok) { const copy = res.clone(); caches.open(CACHE).then(c => c.put(e.request, copy)) }
    return isolate(res)
  }).catch(() => caches.match(e.request, {ignoreSearch: true}).then(isolate)))
})
// Reminder notifications open (or focus) the app.
self.addEventListener('notificationclick', e => {
  e.notification.close()
  const url = new URL(e.notification.data?.url || './', self.registration.scope).href
  e.waitUntil(self.clients.matchAll({type: 'window', includeUncontrolled: true}).then(list => {
    for (const c of list) if (c.url.startsWith(self.registration.scope)) { c.navigate?.(url); return c.focus() }
    return self.clients.openWindow(url)
  }))
})
