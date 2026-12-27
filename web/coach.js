// On-device language models, run in the browser with wllama (llama.cpp compiled to WebAssembly).
// Every answer is constrained by a grammar to numbers that point into the catalog, so the UI only
// ever shows catalog text. Weights come from pinned commits of the official Qwen releases (Apache 2.0)
// and are cached by the browser after the first download.
const WLLAMA = 'https://cdn.jsdelivr.net/npm/@wllama/wllama@3.13.0/esm/index.js'
const WASM = {default: 'https://cdn.jsdelivr.net/npm/@wllama/wllama@3.13.0/esm/wasm/wllama.wasm'}

export const MODELS = {
  standard: {label: 'Standard · Qwen2.5 0.5B', size: '491 MB', bytes: 491400032, ctx: 1024, pool: 18,
    url: 'https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/9217f5db79a29953eb74d5343926648285ec7e67/qwen2.5-0.5b-instruct-q4_k_m.gguf'},
  large: {label: 'Large · Qwen2.5 1.5B', size: '1.1 GB', bytes: 1117320736, ctx: 2048, pool: 32,
    url: 'https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/91cad51170dc346986eccefdc2dd33a9da36ead9/qwen2.5-1.5b-instruct-q4_k_m.gguf'},
}
export const MODEL_URL = MODELS.standard.url

let engine = null, loading = null, active = null

export const ready = () => !!engine
export const tier = () => active
export const info = () => MODELS[active] || MODELS.standard

const file = t => MODELS[t].url.split('/').pop()

export async function isCached(t = 'standard') {
  try {
    const {Wllama} = await import(WLLAMA)
    return (await new Wllama(WASM).cacheManager.list()).some(f => f.name.endsWith(file(t)) && f.size > MODELS[t].bytes * .9)
  } catch { return false }
}

export function load(t = 'standard', onProgress) {
  if (engine && active === t) return Promise.resolve()
  if (loading && active === t) return loading
  const prev = engine; engine = null; active = t
  loading = (async () => {
    try { await prev?.exit() } catch {}
    const {Wllama} = await import(WLLAMA)
    const w = new Wllama(WASM)
    await w.loadModelFromUrl(MODELS[t].url, {
      n_ctx: MODELS[t].ctx, n_batch: 512, useCache: true,
      progressCallback: ({loaded, total}) => onProgress?.(total ? loaded / total : 0),
    })
    engine = w
  })().catch(e => { loading = null; active = null; throw e })
  return loading
}

/** Unload and delete the downloaded weights of one tier (default: the active one). */
export async function unload(t = active || 'standard') {
  if (t === active) { try { await engine?.exit() } catch {} engine = null; loading = null; active = null }
  try {
    const {Wllama} = await import(WLLAMA)
    await new Wllama(WASM).cacheManager.delete(MODELS[t].url)
  } catch {}
}

/** Qwen chat format. User text cannot open a new turn. */
export function chat(system, user) {
  const clean = s => String(s).replaceAll('<|', '< |')
  return `<|im_start|>system\n${clean(system)}<|im_end|>\n<|im_start|>user\n${clean(user)}<|im_end|>\n<|im_start|>assistant\n`
}

/** Raw constrained completion. */
export async function complete(prompt, grammar, maxTokens = 64) {
  if (!engine) throw new Error('Model not loaded')
  const out = await engine.createCompletion({prompt, max_tokens: maxTokens, temp: 0, temperature: 0, top_k: 1, grammar})
  return out.choices?.[0]?.text ?? ''
}

/** Returns the index into candidates, or -1 if the model abstains. */
export async function choose(request, candidates) {
  const prompt = chat('Select the best matching exercise. Reply with its number only. Choose 0 if none fits.',
    request + candidates.map((c, i) => `\n${i + 1}. ${c.name}`).join(''))
  const n = parseInt((await complete(prompt, `root ::= [0-${candidates.length}]`, 1)).trim(), 10)
  return n >= 1 && n <= candidates.length ? n - 1 : -1
}
