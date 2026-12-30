// Checks a change before it is committed (staged files), or a whole pull request (--base <ref>, used by CI).
// No packages needed. It catches mistakes; it can't judge whether a change is a good idea.
import { spawnSync } from 'node:child_process'
import { readdirSync } from 'node:fs'
import { basename, posix } from 'node:path'
import { compileFunction } from 'node:vm'

const at = process.argv.indexOf('--base'), base = at > 0 ? process.argv[at + 1] : null
const range = base ? [`${base}...HEAD`] : ['--cached']
const run = (cmd, args, input) => spawnSync(cmd, args, { input, encoding: 'utf8', maxBuffer: 1 << 28 })
const git = (...args) => { const r = run('git', args); if (r.status !== 0) { console.error(r.stderr); process.exit(1) } return r.stdout }
const read = path => git('show', `${base ? 'HEAD' : ''}:${path}`)
const problems = [], fail = (where, what) => problems.push(`${where}: ${what}`)

const files = git('diff', ...range, '--name-only', '-z', '--diff-filter=ACMR').split('\0').filter(Boolean)
const SELF = /^\.githooks\//   // holds the patterns below

// Files that shouldn't be in a public repo.
const MB = 1024 * 1024
for (const f of files) {
  const name = basename(f)
  if (/^motion-.*\.csv$|^repwave-.*\.csv$|^set-[0-9a-f-]{36}\.json$|^RepWave backup.*\.json$/i.test(name)) fail(f, 'looks like a personal workout or motion recording. To donate one, attach it to a discussion instead')
  if (/^\.env|\.(p12|p8|pem|key|jks|keystore|mobileprovision)$/i.test(name)) fail(f, 'looks like a key or signing file')
  const entry = base ? `HEAD:${f}` : `:${f}`
  if (git('cat-file', '-t', entry).trim() === 'blob' && +git('cat-file', '-s', entry) > 3 * MB) fail(f, 'is over 3 MB')
}

// Lines this change adds.
const SECRET = /sk-ant-[\w-]{20,}|\bsk-(proj-)?[\w-]{32,}|\bgh[pousr]_\w{30,}|github_pat_\w{30,}|\bAKIA[0-9A-Z]{16}\b|\bhf_[A-Za-z]{30,}|\bAIza[\w-]{35}|BEGIN [A-Z ]*PRIVATE KEY/
const LEFTOVER = /as an ai (language )?model|^\W*(certainly|sure|of course)[!,] here('s| is| are)|\.\.\. ?(rest of|existing|remaining|other) .*(code|function|method|file|implementation)|(rest of|existing) (the )?code (remains|stays|here|unchanged)|(your|add) (code|implementation|logic) here\b|contentReference\[oaicite|turn\d+(search|view)\d+/i
let file = '', line = 0, added = 0
for (const l of git('diff', ...range, '-U0', '--no-color', '--no-ext-diff', '--diff-filter=ACMR').split('\n')) {
  if (l.startsWith('+++ ')) { file = l.slice(4).replace(/^"?b\//, '').replace(/"$/, ''); continue }
  const hunk = l.match(/^@@ .*\+(\d+)/)
  if (hunk) { line = +hunk[1] - 1; continue }
  if (!l.startsWith('+')) continue
  line++; added++
  const text = l.slice(1), where = `${file}:${line}`
  if (SELF.test(file)) continue
  if (SECRET.test(text)) fail(where, 'looks like a secret key. If it is real, revoke it as well')   // never print it
  if (/^(<{7}|>{7}) /.test(text)) fail(where, 'merge conflict marker')
  if (text.length < 2000 && LEFTOVER.test(text)) fail(where, 'leftover chat text or a placeholder instead of code')
}

// Does it parse? Scripts injected into other pages are function bodies, not modules.
// strava-pages.js holds several of them, each under a "//# name" line.
const body = src => { try { for (const part of src.split(/^\/\/# .*$/m)) compileFunction(`return async () => {${part}\n}`); return true } catch { return false } }
for (const f of files) {
  let r
  if (/\.m?js$/.test(f)) { const src = read(f); if (!body(src)) r = run(process.execPath, ['--input-type=module', '--check', '-'], src) }
  else if (f.endsWith('.sh')) r = run('bash', ['-n'], read(f))
  else if (f.endsWith('.py')) r = run('python3', ['-I', '-c', 'import ast,sys; ast.parse(sys.stdin.buffer.read())'], read(f))
  else if (/\.(json|webmanifest)$/.test(f)) { try { JSON.parse(read(f)) } catch (e) { fail(f, e.message) } }
  if (r?.error?.code === 'ENOENT') console.warn(`Skipped ${f}: ${r.error.path} isn't installed. CI will check it.`)
  else if (r && r.status !== 0) fail(f, r.stderr.trim().split('\n').filter(x => /Error|error|line/.test(x)).slice(-2).join(' ') || 'does not parse')
}

// The offline app installs all or nothing: one missing file breaks it for everyone.
const shell = s => { const m = s.match(/const SHELL = (\[[\s\S]*?\])/); return m ? m[1].match(/'([^']+)'/g).map(x => x.slice(1, -1)) : [] }
const version = s => s.match(/repwave-v(\d+)/)?.[1]
const tracked = new Set((base ? git('ls-tree', '-r', '--name-only', '-z', 'HEAD') : git('ls-files', '-z')).split('\0'))
const now = read('sw.js')
for (const p of shell(now)) if (!tracked.has(p === './' || p.endsWith('/') ? `${p.replace('./', '')}index.html` : p)) fail('sw.js', `lists ${p}, which isn't in the repo`)
const before = run('git', ['show', `${base ? git('merge-base', base, 'HEAD').trim() : 'HEAD'}:sw.js`]).stdout
if (before && shell(before).join() !== shell(now).join() && version(before) === version(now)) fail('sw.js', 'the offline file list changed, so raise the number in CACHE')

// Imports between the web app's own files must lead somewhere.
for (const f of tracked) if (/^web\/[^/]+\.js$/.test(f)) for (const m of read(f).matchAll(/(?:from|import|import\()\s*['"](\.\.?\/[^'"?]+)/g)) {
  const target = posix.join('web', m[1])
  if (!tracked.has(target)) fail(f, `imports ${target}, which isn't in the repo`)
}

// Tests use the files on disk. All of them together take about a second.
if (git('diff', ...range, '--name-only')) for (const t of readdirSync('Tests').filter(f => f.endsWith('.mjs'))) {
  const r = run(process.execPath, [`Tests/${t}`])
  if (r.status !== 0) fail(`Tests/${t}`, `failed\n${(r.stderr || r.stdout).trim().split('\n').slice(0, 12).map(x => '    ' + x).join('\n')}`)
}

if (added > 800) console.warn(`This change adds ${added} lines. Smaller changes are much easier to review.`)
if (problems.length) {
  console.error(`\n${problems.length} problem${problems.length > 1 ? 's' : ''} found:\n` + problems.map(p => `  ${p}`).join('\n'))
  process.exit(1)
}
console.log(`Checks passed (${files.length} file${files.length === 1 ? '' : 's'}).`)
