// Turns LaTeX in the posts into MathML, so pages need no script or web font. The LaTeX stays inside each formula as an annotation.
// Write $$...$$ for a display formula or \(...\) inline, then: npm i --no-save katex && node blog/math.mjs
import {readdirSync, readFileSync, writeFileSync} from 'node:fs'
const katex = (await import(process.env.KATEX ?? 'katex')).default
const plain = s => s.replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&amp;', '&')
const tex = (s, displayMode) => katex.renderToString(plain(s).trim(), {displayMode, output: 'mathml', throwOnError: true, strict: 'error'})
const dir = new URL('.', import.meta.url)
for (const f of readdirSync(dir).filter(f => f.endsWith('.html'))) {
  const old = readFileSync(new URL(f, dir), 'utf8')
  const now = old.split(/(<pre[\s\S]*?<\/pre>|<script[\s\S]*?<\/script>|<code>[\s\S]*?<\/code>)/).map((s, i) => i % 2 ? s : s
    .replace(/\$\$([\s\S]+?)\$\$/g, (_, x) => `<div class="math">${tex(x, true)}</div>`).replace(/\\\(([\s\S]+?)\\\)/g, (_, x) => tex(x, false))).join('')
  if (now !== old) { writeFileSync(new URL(f, dir), now); console.log(f, now.split('<math').length - 1, 'formulas') }
}
