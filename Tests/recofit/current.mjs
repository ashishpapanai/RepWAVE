// Step 7: the counter the apps ship today, on the same sets, tapped at the first rep.
import {readFileSync,writeFileSync} from 'node:fs'
import {Counter,SetEnd} from '../../Zepp/page/counter.js'
const D=process.argv[2],k=+process.argv[3],meta=JSON.parse(readFileSync(D+'/meta.json')),out={}
// Thresholds per exercise follow the profiles in Data/build.py.
const T=n=>/squat|lunge|deadlift/i.test(n)&&!/rack shoulder/i.test(n)?[.18,1.3]:/curl|fly|raise|kickback|extension/i.test(n)?[.2,1]:/press/i.test(n)?[.12,1.15]:/row|lawnmower/i.test(n)?[.2,1]:[.2,1.1]
const npy=p=>{const b=readFileSync(p),h=b.readUInt16LE(8);return new Float32Array(b.buffer.slice(b.byteOffset+10+h,b.byteOffset+b.length))}
for(const g of JSON.parse(readFileSync(D+'/sets.json'))){if(g.session%5!==k)continue
 const s=meta[g.session],X=npy(`${D}/s${g.session}.npy`),next=Math.min(...s.labels.filter(l=>l[1]>g.b&&l[3]>0).map(l=>l[1]),g.b+30,s.t0+s.n/50),c=new Counter(...T(g.name)),e=new SetEnd();c.raw=true
 for(let i=Math.round((g.a-s.t0)*50);i/50+s.t0<next&&6*i+5<X.length;i++){c.push(i/50,X[6*i],X[6*i+1],X[6*i+2]);if(e.check(i/50,c))break}
 out[g.id]=e.kept}
writeFileSync(`${D}/current${k}.json`,JSON.stringify(out))
