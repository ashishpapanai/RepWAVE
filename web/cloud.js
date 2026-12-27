// Optional frontier models with the person's own API key. The key stays in this browser
// (localStorage `repwave.keys`, never in backups) and requests go straight from this device to the
// provider. Only the request text and the numbered exercise list are sent; no history or recordings.
// Answers use the same JSON shapes and checks as the on-device model, so only catalog exercises appear.

export const KEY = 'repwave.keys'
const SDK = 'https://cdn.jsdelivr.net/npm/@anthropic-ai/sdk@1.25.0/+esm'

export const PROVIDERS = {
  claude: {label: 'Claude (Anthropic)', model: 'claude-opus-5-5', keyHint: 'sk-ant-…', console: 'https://platform.claude.com/settings/keys'},
  openai: {label: 'GPT (OpenAI)', model: 'gpt-4.1-mini', keyHint: 'sk-…', console: 'https://platform.openai.com/api-keys'},
}

const read = () => { try { return JSON.parse(localStorage.getItem(KEY)) || {} } catch { return {} } }
const write = v => localStorage.setItem(KEY, JSON.stringify(v))

export const saved = p => !!read()[p]?.key
export const model = p => read()[p]?.model || PROVIDERS[p].model
export function save(p, key, m) {
  key = String(key || '').trim()
  if (key && !/^[\x21-\x7e]{20,}$/.test(key)) throw new Error('That doesn\'t look like an API key')
  const all = read(), cur = all[p] || {}
  all[p] = {key: key || cur.key, model: (m || '').trim() || PROVIDERS[p].model}
  if (!all[p].key) throw new Error('Paste an API key first')
  write(all)
}
export function forget(p) { const all = read(); delete all[p]; write(all) }

let claudeClient = null
async function claude(system, user, schema) {
  const {key} = read().claude
  if (!claudeClient || claudeClient.apiKey !== key) {
    const {default: Anthropic} = await import(SDK)
    claudeClient = new Anthropic({apiKey: key, dangerouslyAllowBrowser: true})
  }
  const res = await claudeClient.messages.create({
    model: model('claude'), max_tokens: 4000, system,
    output_config: {effort: 'low', format: {type: 'json_schema', schema}},
    messages: [{role: 'user', content: user}],
  })
  if (res.stop_reason === 'refusal') throw new Error('Claude declined this request')
  const text = res.content.find(b => b.type === 'text')?.text
  if (!text) throw new Error('Claude returned no answer')
  return text
}

async function openai(system, user, schema) {
  const {key} = read().openai
  const res = await fetch('https://api.openai.com/v1/chat/completions', {
    method: 'POST', headers: {'Content-Type': 'application/json', Authorization: `Bearer ${key}`},
    body: JSON.stringify({model: model('openai'), messages: [{role: 'system', content: system}, {role: 'user', content: user}],
      response_format: {type: 'json_schema', json_schema: {name: 'answer', strict: true, schema}}}),
  })
  const body = await res.json().catch(() => ({}))
  if (!res.ok) throw new Error(body.error?.message || `OpenAI error ${res.status}`)
  return body.choices?.[0]?.message?.content || ''
}

/** Ask a provider for JSON matching `schema`. */
export async function ask(provider, system, user, schema) {
  if (!saved(provider)) throw new Error('Add an API key first')
  try { return await (provider === 'claude' ? claude : openai)(system, user, schema) }
  catch (e) {
    if (/401|authentication|invalid.*key/i.test(e.message || '')) throw new Error('The API key was rejected')
    if (e instanceof TypeError) throw new Error('Could not reach the provider. Check your connection.')
    throw e
  }
}

// JSON schemas for the two tasks (same shapes the on-device grammar produces).
export const planSchema = n => ({
  type: 'object', additionalProperties: false, required: ['items'],
  properties: {items: {type: 'array', items: {type: 'object', additionalProperties: false, required: ['n', 'sets', 'reps'],
    properties: {n: {type: 'integer', enum: Array.from({length: n}, (_, i) => i + 1)}, sets: {type: 'integer', enum: [2, 3, 4]},
      reps: {type: 'integer', enum: [5, 6, 8, 10, 12, 15, 20]}}}}},
})
export const swapSchema = n => ({
  type: 'object', additionalProperties: false, required: ['picks'],
  properties: {picks: {type: 'array', items: {type: 'integer', enum: Array.from({length: n}, (_, i) => i + 1)}}},
})
