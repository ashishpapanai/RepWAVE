# Accuracy on a dataset the method was never tuned on.
import sys,os,json,numpy as np
D=sys.argv[1];R=[r for i in range(5) for r in json.load(open(f'{D}/votes{i}.json'))];O={};C={}
for k in range(5):
    if os.path.exists(f'{D}/rank{k}.json'):O.update({int(a):b for a,b in json.load(open(f'{D}/rank{k}.json')).items()})
    if os.path.exists(f'{D}/current{k}.json'):C.update({int(a):b for a,b in json.load(open(f'{D}/current{k}.json')).items()})
t=np.array([r['truth'] for r in R]);u=np.array([r['subject'] for r in R]);n=np.array([r['name'] for r in R]);P=np.unique(u);rng=np.random.default_rng(0)
def line(s,p,K=None):
    K=np.ones(len(t),bool) if K is None else K;d=abs(p-t);by=[np.where((u==x)&K)[0] for x in P];b=[(d[np.concatenate([by[i] for i in rng.integers(len(P),size=len(P))])]<=1).mean()*100 for _ in range(1000)]
    print(f"{s:32s} n={K.sum():4d} within1 {(d[K]<=1).mean()*100:.1f} ({np.percentile(b,2.5):.1f}-{np.percentile(b,97.5):.1f}) exact {(d[K]==0).mean()*100:.1f} MAE {d[K].mean():.2f}")
line('always guess 10',np.full(len(t),10))
if C:line('current app, live end',np.array([C[r['id']] for r in R]))
for m in('known','live0','live5'):
    if m in O[R[0]['id']]:
        p=np.array([O[r['id']][m][0] for r in R]);c=np.array([O[r['id']][m][1] for r in R]);line('new, '+m,p);line('  confidence >= 0.4',p,c>=.4)
        for x in np.unique(n):line('    '+x[:27],p,n==x)
