// Licence for the downloaded apps: a 7-day trial, then a one-time lifetime key sold through
// Lemon Squeezy. The website itself stays free. Nothing is stored by RepWave: the key and the
// trial start live on this device, and the key is checked with Lemon Squeezy's public licence API.
// This is honour-system protection: the code is open and anyone can build it themselves.

export const TRIAL_DAYS = 7
const KEY = 'repwave.licence', TRIAL = 'repwave.trial'
const API = 'https://api.lemonsqueezy.com/v1/licenses/'
const RECHECK_DAYS = 30

export function makeLicence({store, post, config, now = () => Date.now()}) {
  const get = k => { try { return JSON.parse(store.getItem(k)) } catch { return null } }
  const set = (k, v) => store.setItem(k, JSON.stringify(v))
  const configured = () => !!(config.lemonStoreId && config.lemonProductId)
  const trialStart = () => {
    let t = get(TRIAL)
    if (!(t > 0) || t > now()) { t = now(); set(TRIAL, t) }
    return t
  }
  const ours = meta => String(meta?.store_id) === String(config.lemonStoreId) && String(meta?.product_id) === String(config.lemonProductId)

  function state() {
    if (!configured()) return {status: 'free'}
    const lic = get(KEY)
    if (lic?.key) return {status: 'licensed', key: lic.key}
    const left = Math.ceil(TRIAL_DAYS - (now() - trialStart()) / 864e5)
    return left > 0 ? {status: 'trial', daysLeft: left} : {status: 'expired'}
  }

  async function activate(rawKey, deviceName = 'RepWave app') {
    const key = String(rawKey || '').trim()
    if (!/^[A-Za-z0-9-]{8,}$/.test(key)) throw new Error('That doesn’t look like a licence key. Copy it from your receipt email.')
    let res
    try { res = await post(API + 'activate', {license_key: key, instance_name: deviceName}) }
    catch { throw new Error('Couldn’t reach the licence server. Check your connection and try again.') }
    if (!res?.activated) {
      const msg = String(res?.error || '')
      if (/limit/i.test(msg)) throw new Error('This key is already active on the maximum number of devices.')
      throw new Error(msg && !/not found/i.test(msg) ? msg : 'That key wasn’t found. Check it matches your receipt.')
    }
    if (!ours(res.meta)) throw new Error('That key is for a different product.')
    set(KEY, {key, instance: res.instance?.id || null, checked: now()})
    return state()
  }

  // Occasionally confirm the key is still valid (e.g. not refunded). Network problems never lock anyone out.
  async function recheck() {
    const lic = get(KEY)
    if (!lic?.key || now() - (lic.checked || 0) < RECHECK_DAYS * 864e5) return state()
    try {
      const res = await post(API + 'validate', {license_key: lic.key, ...(lic.instance ? {instance_id: lic.instance} : {})})
      const status = res?.license_key?.status
      if (res && res.valid === false && ['disabled', 'expired'].includes(status)) store.removeItem(KEY)
      else set(KEY, {...lic, checked: now()})
    } catch {}
    return state()
  }

  const checkoutUrl = () => config.lemonCheckoutUrl || ''
  return {state, activate, recheck, checkoutUrl, configured}
}

// Lemon Squeezy's licence API takes form fields. Inside the Android app, requests go through the
// native HTTP plugin (no browser CORS rules); elsewhere through fetch.
export async function lemonPost(url, fields) {
  const data = new URLSearchParams(fields).toString()
  const cap = globalThis.Capacitor
  const native = cap?.isNativePlatform?.() ? (cap.Plugins?.CapacitorHttp || cap.registerPlugin?.('CapacitorHttp')) : null
  if (native) {
    const r = await native.request({url, method: 'POST', headers: {Accept: 'application/json', 'Content-Type': 'application/x-www-form-urlencoded'}, data})
    return typeof r.data === 'string' ? JSON.parse(r.data) : r.data
  }
  const r = await fetch(url, {method: 'POST', headers: {Accept: 'application/json', 'Content-Type': 'application/x-www-form-urlencoded'}, body: data})
  return r.json()
}
