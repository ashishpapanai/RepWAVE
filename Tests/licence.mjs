// Licence gate: trial countdown, activation against a fake Lemon Squeezy, product checks, recheck.
import assert from 'node:assert/strict'
import {makeLicence, TRIAL_DAYS} from '../web/licence.js'

const mem = () => { const m = new Map(); return {getItem: k => m.has(k) ? m.get(k) : null, setItem: (k, v) => m.set(k, String(v)), removeItem: k => m.delete(k)} }
const config = {lemonStoreId: '11', lemonProductId: '22', lemonCheckoutUrl: 'https://x.lemonsqueezy.com/buy/abc'}
let t = Date.UTC(2026, 0, 1)
const now = () => t, day = 864e5
const calls = []
const keys = {'GOOD-KEY-1234': {store_id: 11, product_id: 22}, 'OTHER-PRODUCT-1': {store_id: 11, product_id: 99}}
let refunded = false
const post = async (url, f) => {
  calls.push([url.split('/').pop(), f])
  const meta = keys[f.license_key]
  if (url.endsWith('activate')) return meta ? {activated: true, meta, instance: {id: 'inst-1'}} : {activated: false, error: 'license_key not found.'}
  return refunded ? {valid: false, license_key: {status: 'disabled'}} : {valid: true, license_key: {status: 'active'}}
}

// Not configured: free, no trial.
assert.equal(makeLicence({store: mem(), post, config: {}, now}).state().status, 'free')

const store = mem(), lic = makeLicence({store, post, config, now})
assert.deepEqual(lic.state(), {status: 'trial', daysLeft: TRIAL_DAYS})
t += 6.5 * day; assert.deepEqual(lic.state(), {status: 'trial', daysLeft: 1})
t += 1 * day; assert.equal(lic.state().status, 'expired')

await assert.rejects(lic.activate('nope'), /doesn’t look like/)
await assert.rejects(lic.activate('MISSING-KEY-1'), /wasn’t found/)
await assert.rejects(lic.activate('OTHER-PRODUCT-1'), /different product/)
assert.equal(lic.state().status, 'expired')
assert.equal((await lic.activate(' GOOD-KEY-1234 ')).status, 'licensed')
assert.equal(calls.at(-1)[1].license_key, 'GOOD-KEY-1234')

// Recheck is rate limited, survives network errors, and removes refunded keys.
const before = calls.length
await lic.recheck(); assert.equal(calls.length, before)
t += 31 * day
const offline = makeLicence({store, post: async () => { throw new Error('offline') }, config, now})
assert.equal((await offline.recheck()).status, 'licensed')
refunded = true
assert.equal((await lic.recheck()).status, 'expired')

// A clock set backwards doesn't extend the trial forever: the start resets to now, never later.
const s2 = mem(); s2.setItem('repwave.trial', String(t + 50 * day))
assert.equal(makeLicence({store: s2, post, config, now}).state().daysLeft, TRIAL_DAYS)
console.log('Licence checks passed')
