import {Counter} from '../Zepp/page/counter.js'
import catalog from '../Zepp/page/catalog.js'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'
const apple=readFileSync('Apple/Shared/Exercises.json','utf8')
assert.equal(apple,readFileSync('Android/src/main/assets/catalog.json','utf8'))
const rows=JSON.parse(apple)
assert.equal(rows.length,585)
assert.equal(new Set(rows.map(r=>r.id)).size,585)
for(const [i,row] of rows.entries()){
  assert.deepEqual(catalog[i],[row.name,row.threshold,row.cooldown,row.profile])
  if(row.profile==='manual')continue
  for(let axis=0;axis<3;axis++)for(const raw of [false,true]){
    const c=new Counter(row.threshold,row.cooldown)
    c.raw=raw
    for(let i=0;i<=800;i++){
      const v=[0,0,raw?1:0]
      v[axis]+=.55*Math.sin(Math.PI*i/50)
      c.push(i*.02,...v)
    }
    assert.equal(c.reps,8,row.name)
  }
}
let c=new Counter(.15,.9)
c.raw=true
for(let i=0;i<500;i++)c.push(i*.02,0,0,1+.03*Math.sin(i))
assert.equal(c.reps,0)
console.log('Catalog consistency and synthetic traces passed')
