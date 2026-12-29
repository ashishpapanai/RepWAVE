# Step 8: accuracy with 95% intervals from resampling people.
import sys,json,re,numpy as np
D=sys.argv[1];R=[r for i in range(5) for r in json.load(open(f'{D}/votes{i}.json'))];O={int(a):b for k in range(5) for a,b in json.load(open(f'{D}/rank{k}.json')).items()}
app=np.array([not re.search(r'push.?up|\bdip\b|crunch|sit.up|v-up|twist|punch|jumping jacks|box jump',r['name'],re.I) for r in R]);t=np.array([r['truth'] for r in R]);u=np.array([r['subject'] for r in R]);P=np.unique(u);rng=np.random.default_rng(0);names=np.array([r['name'] for r in R])
def line(n,p,K):
    d=abs(p-t);b=[]
    by=[np.where((u==x)&K)[0] for x in P]
    for _ in range(2000):j=np.concatenate([by[i] for i in rng.integers(len(P),size=len(P))]);b.append((d[j]<=1).mean()*100)
    print(f"{n:34s} n={K.sum():4d} within1 {(d[K]<=1).mean()*100:.1f} ({np.percentile(b,2.5):.1f}-{np.percentile(b,97.5):.1f}) exact {(d[K]==0).mean()*100:.1f} within2 {(d[K]<=2).mean()*100:.1f} MAE {d[K].mean():.2f}")
C={int(a):b for k in range(5) for a,b in json.load(open(f'{D}/current{k}.json')).items()}
print('RecoFit paper, Table 5, this dataset, boundaries known: within1 93, exact 70, within2 97, MAE 0.49')
odd=np.isin(names,['Fast Alternating Punches','Russian Twist'])   # labelled one rep per cycle in some sets and two in others
line('always guess 10, all',np.full(len(R),10),app|True);line('current app, live end, RepWave',np.array([C[r['id']] for r in R]),app)
for m,n in(('known','boundaries known'),('live0','live end, tap on first rep'),('live5','live end, tap 5 s early')):
    p=np.array([O[r['id']][m][0] for r in R]);c=np.array([O[r['id']][m][1] for r in R])
    line(n+', all',p,app|True);line('  without punches, Russian twists',p,~odd);line('  RepWave exercises',p,app);line('  RepWave, confidence >= 0.4',p,app&(c>=.4))
