// Step 5: simple counters (5 signals x 3 filters x 3 shortest rep times x 2 directions) each propose a count.
import {readFileSync,writeFileSync,existsSync} from 'node:fs'
import {filt,counts,project} from './counter.mjs'
const D=process.argv[2],k=+process.argv[3],GT=JSON.parse(readFileSync(D+'/sets.json')),REF=process.argv[4]?JSON.parse(readFileSync(process.argv[4]+'/sets.json')):GT   // argv[4]: take rep times from this dataset
const E=Object.assign({},...[0,1,2,3,4].filter(i=>existsSync(`${D}/end${i}.json`)).map(i=>JSON.parse(readFileSync(`${D}/end${i}.json`))))
const rows=[]
const q=(a,p)=>{const b=[...a].sort((x,y)=>x-y);return b[Math.round(p*(b.length-1))]}
const npy=p=>{const b=readFileSync(p),h=b.readUInt16LE(8);return new Float32Array(b.buffer.slice(b.byteOffset+10+h,b.byteOffset+b.length))}
const half=p=>{const o=new Float64Array(p.length>>1);for(let i=0;i<o.length;i++)o[i]=p[2*i];return o}
const lim=(P,mn,mx)=>[mn*q(P,.02),mx*q(P,.98)]
const SRC=['accPC','accX','accMag','gyrPC','gyrX'],LP=[3,2,8],MIN=[.5,.7,.9]
let X,at=-1
for(const g of GT){if(g.session%5!==k)continue;if(at!==g.session)X=npy(`${D}/s${at=g.session}.npy`);const s={t0:g.t0}
  const p0=REF.filter(o=>o.name===g.name&&o.fold!==g.fold).map(o=>(o.b-o.a)/o.truth).filter(x=>x<8),P=p0.length?p0:[1.5,2.5,4]   // rep times of other people only
  const votes=(a,b)=>{const A=Math.max(0,Math.round((a-s.t0)*50)),B=Math.min(X.length/6,Math.round((b-s.t0)*50)),ch=[0,1,2,3,4,5].map(c=>Float64Array.from({length:B-A},(_,i)=>X[6*(A+i)+c])),acc=ch.slice(0,3),gyr=ch.slice(3),mag=acc[0].map((_,i)=>Math.hypot(acc[0][i],acc[1][i],acc[2][i])),r=[]
   for(const src of SRC)for(const lp of LP){const F=v=>filt(v,lp);let p=src==='accPC'?project(acc.map(F)).p:src==='accX'?F(acc[0]):src==='accMag'?F(mag):src==='gyrPC'?project(gyr.map(F)).p:F(gyr[0]);p=half(p);const n=p.map(v=>-v)
    for(const mn of MIN){const L=lim(P,mn,1.3);r.push(counts(p,...L,false,[1])[0][1],counts(n,...L,false,[1])[0][1])}}return r}
  const id=g.id,h=n=>{const x=Math.sin(id*127.1+n*311.7)*43758.5453;return x-Math.floor(x)},gs=n=>Math.sqrt(-2*Math.log(h(n)+1e-9))*Math.cos(6.2832*h(n+1))   // seeded noise
  const r={...g,known:{a:g.a,b:g.b,v:votes(g.a,g.b)}},put=(m,a,b)=>{a=Math.max(g.t0,a);b=Math.max(b,a+2.5);r[m]={a,b,v:votes(a,b)}}
  put('jit',g.a+.8*gs(1),g.b+gs(3))
  if(E[id])for(const e of['0','5']){const o=E[id][e],[st,en]=o.ends[1];put('live'+e,st==null||st<=o.tap+3?o.tap:st,en)}
  rows.push(r)}
writeFileSync(`${D}/votes${k}.json`,JSON.stringify(rows))
