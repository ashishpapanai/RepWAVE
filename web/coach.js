// On-device exercise picker. Same model and prompt as Apple/Phone/Inference.cpp, run in the browser
// with wllama (llama.cpp compiled to WebAssembly). The model only returns a number; the UI shows
// catalog text verbatim.
const WLLAMA = 'https://cdn.jsdelivr.net/npm/@wllama/wllama@3.13.0/esm/index.js'
const WASM = {default: 'https://cdn.jsdelivr.net/npm/@wllama/wllama@3.13.0/esm/wasm/wllama.wasm'}
// Pinned commit of the official Qwen2.5 0.5B Instruct GGUF release (Q4_K_M, about 491 MB).
export const MODEL_URL = 'https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/9217f5db79a29953eb74d5343926648285ec7e67/qwen2.5-0.5b-instruct-q4_k_m.gguf'

let engine = null, loading = null

export const ready = () => !!engine

export async function isCached() {
  try {
    const {Wllama} = await import(WLLAMA)
    const probe = new Wllama(WASM)
    return (await probe.cacheManager.list()).some(f => f.name.endsWith('qwen2.5-0.5b-instruct-q4_k_m.gguf') && f.size > 4e8)
  } catch { return false }
}

export function load(onProgress) {
  if (engine) return Promise.resolve()
  loading ||= (async () => {
    const {Wllama} = await import(WLLAMA)
    const w = new Wllama(WASM)
    await w.loadModelFromUrl(MODEL_URL, {
      n_ctx: 1024, n_batch: 1024, useCache: true,
      progressCallback: ({loaded, total}) => onProgress?.(total ? loaded / total : 0),
    })
    engine = w
  })().catch(e => { loading = null; throw e })
  return loading
}

export async function unload() {
  try { await engine?.exit() } catch {}
  engine = null; loading = null
  try {
    const {Wllama} = await import(WLLAMA)
    await new Wllama(WASM).cacheManager.delete(MODEL_URL)
  } catch {}
}

/** Returns the index into candidates, or -1 if the model abstains. */
export async function choose(request, candidates) {
  if (!engine) throw new Error('Model not loaded')
  let prompt = '<|im_start|>system\nSelect the best matching exercise. Reply with its number only. Choose 0 if none fits.<|im_end|>\n<|im_start|>user\n'
  prompt += request.replaceAll('<|', '< |')
  candidates.forEach((c, i) => { prompt += `\n${i + 1}. ${c.name}` })
  prompt += '<|im_end|>\n<|im_start|>assistant\n'
  const out = await engine.createCompletion({
    prompt, max_tokens: 1, temp: 0, temperature: 0, top_k: 1,
    grammar: `root ::= [0-${candidates.length}]`,
  })
  const n = parseInt(out.choices?.[0]?.text?.trim(), 10)
  return n >= 1 && n <= candidates.length ? n - 1 : -1
}
