// The counting step of RecoFit (Morris et al., CHI 2014): main axis, peaks, local rep time by autocorrelation, weak peaks dropped.
// Different from the paper: smoother zero-delay filters, both directions of the axis, and gaps of two rep times are filled.
import {readFileSync} from 'node:fs'
const F=JSON.parse(readFileSync(new URL('./filters.json',import.meta.url)))
function run(v,sos){let x=v;for(const[b0,b1,b2,,a1,a2]of sos){const y=new Float64Array(x.length);
 const g=(b0+b1+b2)/(1+a1+a2);let z2=x[0]*(b2-a2*g),z1=x[0]*(b1-a1*g)+z2   // start settled on the first sample
 for(let i=0;i<x.length;i++){const o=b0*x[i]+z1;z1=b1*x[i]-a1*o+z2;z2=b2*x[i]-a2*o;y[i]=o}x=y}return x}
export function filt(v,lp){const n=v.length,p=Math.min(n-1,150),e=new Float64Array(n+2*p)   // both directions: no delay
 for(let i=0;i<p;i++){e[i]=2*v[0]-v[p-i];e[n+p+i]=2*v[n-1]-v[n-2-i]}e.set(v,p)
 const s=[...F.hp,...F[lp]];return run(run(e,s).reverse(),s).reverse().slice(p,n+p)}
export function signal(axes,lp){const{p,skew}=project(axes.map(a=>filt(a,lp)));const q=new Float64Array(p.length>>1);for(let i=0;i<q.length;i++)q[i]=p[2*i];return{q,skew}} // 25 Hz
const HZ=25
function spaced(c,p,d){const k=[];for(const i of[...c].sort((a,b)=>p[b]-p[a]))if(k.every(j=>Math.abs(i-j)>=d(i)))k.push(i);return k}
function curve(p,at,lo,hi){const a=Math.max(0,at-hi),b=Math.min(p.length,at+hi),r=[];for(let L=lo;L<=Math.min(hi,b-a-1);L++){let s=0;for(let i=a;i<b-L;i++)s+=p[i]*p[i+L];r.push(s)}return r}
// Returns counts for every rho x fill combination on one signal.
export function counts(p,min,max,edge,rhos){
 const lo=Math.max(2,Math.round(min*HZ)),hi=Math.max(lo+2,Math.round(max*HZ)),n=p.length,c=[]
 for(let i=0;i<n;i++){const l=i?p[i-1]:-Infinity,r=i<n-1?p[i+1]:-Infinity;if(p[i]>0&&p[i]>=l&&p[i]>r&&(edge||(i&&i<n-1)))c.push(i)}
 const first=spaced(c,p,()=>lo),cur=new Map(first.map(i=>[i,curve(p,i,lo,hi)]))
 return rhos.map(rho=>{
  const P=new Map();for(const[i,r]of cur){let m=Math.max(...r),k=r.indexOf(m)
   if(rho<1)for(let j=1;j<r.length-1;j++)if(r[j]>=r[j-1]&&r[j]>r[j+1]&&r[j]>=rho*m){k=j;break}   // shortest period that is nearly as good
   P.set(i,lo+Math.max(0,k))}
  let k=spaced(first,p,i=>.75*P.get(i));if(!k.length)return[0,0]
  const h=k.map(i=>p[i]).sort((a,b)=>a-b),ref=h[Math.floor(.4*(h.length-1))];k=k.filter(i=>p[i]>=.5*ref).sort((a,b)=>a-b)
  let add=0;if(k.length>3){const g=k.slice(1).map((x,i)=>x-k[i]),md=[...g].sort((a,b)=>a-b)[g.length>>1]
   for(let i=1;i<k.length;i++)if(k[i]-k[i-1]>1.6*md&&first.some(j=>j>k[i-1]+.6*md&&j<k[i]-.6*md&&p[j]>=.3*ref))add++}
  return[k.length,k.length+add]})}
export function project(axes) {
  const n = axes[0].length
  const c = axes.map(a => { let m = 0; for (const v of a) m += v; m /= n; return a.map(v => v - m) })
  const C = c.map(a => c.map(b => { let s = 0; for (let i = 0; i < n; i++) s += a[i] * b[i]; return s / n }))
  let w = [0, 1, 2].map(i => C[i][i] + 1e-9)       // power iteration
  for (let k = 0; k < 60; k++) {
    const u = C.map(r => r[0] * w[0] + r[1] * w[1] + r[2] * w[2]), l = Math.hypot(...u) || 1
    w = u.map(v => v / l)
  }
  const p = new Float64Array(n); let m3 = 0
  for (let i = 0; i < n; i++) { p[i] = c[0][i] * w[0] + c[1][i] * w[1] + c[2][i] * w[2]; m3 += p[i] ** 3 }
  return {p, skew: m3}
}
