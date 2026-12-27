// Strava connection. Two ways to connect, both keep tokens only in this browser (localStorage key
// `repwave.strava`, left out of backups) and send workouts straight from this device to Strava:
//  - shared: the site's own Strava app (web/config.js). Strava requires the app secret to stay off the
//    client, so code and refresh tokens are swapped by a stateless relay (Server/strava-worker.js)
//    that stores and logs nothing. Anyone can connect with one tap once Strava approves the app.
//  - own app: a person pastes the Client ID and Secret of their own free Strava API app; no relay at all.

export const KEY = 'repwave.strava'
const OAUTH = 'https://www.strava.com/oauth'
const API = 'https://www.strava.com/api/v3'

/**
 * @param {object} o
 * @param {Storage} o.store  localStorage-like
 * @param {typeof fetch} o.fetch
 * @param {() => number} [o.now] ms clock
 * @param {(ms:number) => Promise<void>} [o.sleep]
 */
export function makeStrava({store, fetch, shared = null, now = Date.now, sleep = ms => new Promise(r => setTimeout(r, ms))}) {
  const read = () => { try { return JSON.parse(store.getItem(KEY)) || {} } catch { return {} } }
  const write = s => store.setItem(KEY, JSON.stringify(s))
  const form = o => { const f = new URLSearchParams(); for (const [k, v] of Object.entries(o)) f.set(k, v); return f }

  async function json(res) {
    let body = null
    try { body = await res.json() } catch {}
    if (!res.ok) {
      const why = body?.errors?.map(e => `${e.field || e.resource} ${e.code}`).join(', ') || body?.message || res.statusText
      throw Object.assign(new Error(`Strava: ${why || res.status}`), {status: res.status, body})
    }
    return body
  }

  // Swap a code or refresh token: through the relay for the shared app, directly for an own app.
  async function exchange(s, grant) {
    if (s.mode === 'shared') {
      if (!shared?.tokenUrl) throw new Error('This site has no Strava relay configured')
      return json(await fetch(shared.tokenUrl, {method: 'POST', headers: {'Content-Type': 'application/json'}, body: JSON.stringify(grant)}))
    }
    return json(await fetch(`${OAUTH}/token`, {method: 'POST', body: form({client_id: s.clientId, client_secret: s.clientSecret, ...grant})}))
  }

  function consent(clientId, redirectUri, nonce) {
    const q = new URLSearchParams({client_id: clientId, redirect_uri: redirectUri, response_type: 'code', approval_prompt: 'auto', scope: 'activity:write', state: nonce})
    return `${OAUTH}/authorize?${q}`
  }

  function saveTokens(t) {
    const s = read()
    Object.assign(s, {access: t.access_token, refresh: t.refresh_token, expires: t.expires_at * 1000})
    if (t.athlete) s.athlete = [t.athlete.firstname, t.athlete.lastname].filter(Boolean).join(' ')
    write(s)
  }

  return {
    state: read,
    /** keys entered but not yet authorised, or fully connected */
    status() { const s = read(); return s.access ? 'connected' : s.clientId ? 'keys' : 'none' },
    /** true when this site offers one-tap Connect through its own Strava app */
    hasShared: () => !!(shared?.clientId && shared?.tokenUrl),

    /** Consent URL for the site's shared app. */
    sharedUrl(redirectUri, nonce) {
      if (!this.hasShared()) throw new Error('One-tap Strava is not set up on this site')
      write({...read(), mode: 'shared', clientId: String(shared.clientId), clientSecret: undefined, nonce})
      return consent(String(shared.clientId), redirectUri, nonce)
    },

    /** Store the person's app keys and return the Strava consent URL to open. */
    authorizeUrl(clientId, clientSecret, redirectUri, nonce) {
      clientId = String(clientId).trim(); clientSecret = String(clientSecret).trim()
      if (!/^\d+$/.test(clientId)) throw new Error('Client ID is the number shown on your Strava API page')
      if (!/^[0-9a-f]{40}$/i.test(clientSecret)) throw new Error('Client Secret is the 40-character code on your Strava API page')
      write({...read(), mode: 'own', clientId, clientSecret, nonce})
      return consent(clientId, redirectUri, nonce)
    },

    /** Finish the redirect back from Strava. Returns null when the URL is not a Strava callback. */
    async handleRedirect(search) {
      const q = new URLSearchParams(search)
      if (!q.has('state') || !(q.has('code') || q.has('error'))) return null
      const s = read()
      if (!s.nonce || q.get('state') !== s.nonce) throw new Error('Strava sign-in did not match this browser. Try Connect again.')
      delete s.nonce; write(s)
      if (q.get('error')) throw new Error('Strava access was not granted')
      if (!(q.get('scope') || '').includes('activity:write')) throw new Error('Tick “Upload your activities” on Strava so RepWave can upload')
      saveTokens(await exchange(s, {grant_type: 'authorization_code', code: q.get('code')}))
      return read().athlete || 'your account'
    },

    async token() {
      const s = read()
      if (!s.access) throw new Error('Connect Strava first')
      if (s.expires - now() > 60e3) return s.access
      const t = await exchange(s, {grant_type: 'refresh_token', refresh_token: s.refresh})
      saveTokens(t)
      return t.access_token
    },

    /**
     * Upload one day as a Weight Training activity. Resolves to {id, duplicate}.
     * externalId makes repeats detectable: Strava rejects a second upload with the same file.
     */
    async upload({tcx, name, description, externalId, onStatus = () => {}}) {
      const auth = {Authorization: `Bearer ${await this.token()}`}
      const body = new FormData()
      body.append('file', new Blob([tcx], {type: 'application/vnd.garmin.tcx+xml'}), `${externalId}.tcx`)
      body.append('data_type', 'tcx'); body.append('name', name); body.append('description', description); body.append('external_id', externalId)
      onStatus('Uploading…')
      let up = await json(await fetch(`${API}/uploads`, {method: 'POST', headers: auth, body}))
      for (let i = 0; !up.activity_id && !up.error && i < 20; i++) {
        onStatus('Strava is processing…'); await sleep(1500)
        up = await json(await fetch(`${API}/uploads/${up.id}`, {headers: auth}))
      }
      if (up.error) {
        const dup = /duplicate of .*?(\d+)/i.exec(up.error) || /duplicate of/i.exec(up.error)
        if (dup) return {id: dup[1] ? +dup[1] : null, duplicate: true}
        throw new Error(`Strava: ${up.error}`)
      }
      if (!up.activity_id) throw new Error('Strava is still processing. Check your Strava feed in a minute.')
      // TCX has no strength sport; set it after upload (best effort).
      try {
        await json(await fetch(`${API}/activities/${up.activity_id}`, {method: 'PUT', headers: {...auth, 'Content-Type': 'application/json'}, body: JSON.stringify({sport_type: 'WeightTraining', name, description})}))
      } catch {}
      const s = read(); s.uploaded = {...s.uploaded, [externalId]: up.activity_id}; write(s)
      return {id: up.activity_id, duplicate: false}
    },

    /** Revoke on Strava (best effort) and forget keys and tokens here. */
    async disconnect() {
      const s = read()
      if (s.access) { try { await fetch(`${OAUTH}/deauthorize`, {method: 'POST', body: form({access_token: s.access})}) } catch {} }
      store.removeItem(KEY)
    },
  }
}
