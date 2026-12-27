// Strava connector against a fake Strava: OAuth state check, token exchange and refresh,
// upload polling, sport update and duplicate handling. No network.
import assert from 'node:assert/strict'
import {makeStrava, KEY} from '../web/strava.js'

const mem = new Map(), store = {getItem: k => mem.get(k) ?? null, setItem: (k, v) => mem.set(k, String(v)), removeItem: k => mem.delete(k)}
let clock = 1_700_000_000_000, polls = 0, calls = []
const reply = (body, status = 200) => ({ok: status < 400, status, statusText: '', json: async () => body})
async function fake(url, opt = {}) {
  calls.push([opt.method || 'GET', url])
  const f = opt.body instanceof URLSearchParams ? Object.fromEntries(opt.body) : null
  if (url.endsWith('/oauth/token')) {
    assert.equal(f.client_secret, 'a'.repeat(40))
    if (f.grant_type === 'authorization_code') { assert.equal(f.code, 'CODE'); return reply({access_token: 'A1', refresh_token: 'R1', expires_at: clock / 1000 + 3600, athlete: {firstname: 'Sam'}}) }
    assert.equal(f.refresh_token, 'R1'); return reply({access_token: 'A2', refresh_token: 'R2', expires_at: clock / 1000 + 7200})
  }
  if (url.endsWith('/uploads') && opt.method === 'POST') {
    assert.ok(opt.headers.Authorization.startsWith('Bearer '))
    assert.equal(opt.body.get('data_type'), 'tcx')
    return opt.body.get('external_id') === 'repwave-dup' ? reply({id: 9, error: null}) : reply({id: 7, activity_id: null, error: null})
  }
  if (url.endsWith('/uploads/7')) return reply(++polls < 2 ? {id: 7, activity_id: null} : {id: 7, activity_id: 4242})
  if (url.endsWith('/uploads/9')) return reply({id: 9, error: 'repwave-dup.tcx duplicate of <a href=\'/activities/555\'>activity 555</a>'})
  if (url.endsWith('/activities/4242')) { assert.equal(JSON.parse(opt.body).sport_type, 'WeightTraining'); return reply({id: 4242}) }
  if (url.endsWith('/oauth/deauthorize')) return reply({})
  throw new Error('unexpected ' + url)
}
const s = makeStrava({store, fetch: fake, now: () => clock, sleep: async () => {}})

assert.equal(s.status(), 'none')
assert.throws(() => s.authorizeUrl('abc', 'x', 'https://x/', 'n'), /Client ID/)
const url = new URL(s.authorizeUrl(' 123 ', 'a'.repeat(40), 'https://me.github.io/RepWAVE/', 'nonce1'))
assert.equal(url.searchParams.get('scope'), 'activity:write')
assert.equal(url.searchParams.get('redirect_uri'), 'https://me.github.io/RepWAVE/')
assert.equal(s.status(), 'keys')
assert.equal(await s.handleRedirect('?foo=1'), null)
await assert.rejects(s.handleRedirect('?state=evil&code=CODE&scope=read,activity:write'), /did not match/)
s.authorizeUrl('123', 'a'.repeat(40), 'https://me.github.io/RepWAVE/', 'nonce2')
assert.equal(await s.handleRedirect('?state=nonce2&code=CODE&scope=read,activity:write'), 'Sam')
assert.equal(s.status(), 'connected')

const r = await s.upload({tcx: '<x/>', name: 'Strength', description: 'd', externalId: 'repwave-2026-12-27'})
assert.deepEqual(r, {id: 4242, duplicate: false})
assert.equal(s.state().uploaded['repwave-2026-12-27'], 4242)
assert.deepEqual(await s.upload({tcx: '<x/>', name: 'S', description: 'd', externalId: 'repwave-dup'}), {id: 555, duplicate: true})

clock += 3600e3                      // token expired: refreshed before the next call
assert.equal(await s.token(), 'A2')
await s.disconnect()
assert.equal(mem.has(KEY), false)
assert.ok(calls.some(([, u]) => u.endsWith('/deauthorize')))
// shared site app: no secret in the browser, exchange goes through the relay
const relayed = []
const sh = makeStrava({store, fetch: async (url, opt = {}) => {
  if (url === 'https://relay.example/token') { const g = JSON.parse(opt.body); relayed.push(g); assert.equal(g.client_secret, undefined)
    return reply({access_token: 'S1', refresh_token: 'SR', expires_at: clock / 1000 + 3600, athlete: {firstname: 'Ana'}}) }
  throw new Error('unexpected ' + url) }, shared: {clientId: '999', tokenUrl: 'https://relay.example/token'}, now: () => clock})
assert.equal(sh.hasShared(), true)
const su = new URL(sh.sharedUrl('https://me.github.io/RepWAVE/', 'n3'))
assert.equal(su.searchParams.get('client_id'), '999')
assert.equal(sh.state().clientSecret, undefined)
assert.equal(await sh.handleRedirect('?state=n3&code=C&scope=activity:write'), 'Ana')
assert.deepEqual(relayed[0], {grant_type: 'authorization_code', code: 'C'})
assert.equal(makeStrava({store, fetch: fake}).hasShared(), false)
console.log('Strava connector checks passed')
