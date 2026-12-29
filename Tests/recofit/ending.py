# Step 4: finds the end of a set live, using only motion up to the moment it decides.
# "Is this set still going?" Each 5 s window is described by its RecoFit features and by how far they moved from the set's own first seconds.
import sys,json,re,numpy as np
from sklearn.ensemble import HistGradientBoostingClassifier as H
D,k=sys.argv[1],int(sys.argv[2]);meta={s['i']:s for s in json.load(open(D+'/meta.json'))};R=json.load(open(D+'/sets.json'))
E=sys.argv[3] if len(sys.argv)>3 else None    # optional other dataset to apply the model to (use fold -1: train on everyone)
def stream(r,early):          # windows that lie fully after the tap; stops at the next set or 30 s after the end
    s=meta[r['session']];g=r['b'];prev=max([l[2] for l in s['labels'] if l[2]<=r['a']+.05 and l[3]>0],default=s['t0']);tap=max(r['a']-early,prev,s['t0'])
    until=min([l[1] for l in s['labels'] if l[1]>g and l[3]>0]+[g+30,s['t0']+s['n']/50]);f=np.load(f"{D}/f{s['i']}.npy",mmap_mode='r')
    i0=int(np.ceil((tap-s['t0'])/.5));i1=min(len(f),int((until-s['t0']-5)/.5)+1);return tap,until,s['t0']+np.arange(i0,i1)*.5,np.array(f[i0:i1])
def feat(t,f,z):              # reference: first 4 windows the linear set-finder calls exercise; causal
    n=len(t);ref=np.zeros_like(f);idx=[];cur=f[0] if n else None
    for i in range(n):
        if len(idx)<4 and z[i]>0:idx.append(i);cur=f[idx].mean(0)
        ref[i]=cur
    return np.concatenate([f,f-ref,z[:,None]],1)
def build(r,early):
    tap,until,t,f=stream(r,early);z=np.nan_to_num(f.astype('f8'))@Wk['w']+Wk['b']   # linear set-finder that never saw fold k
    return tap,until,t,(feat(t,f,z.astype('f4')) if len(t) else f)
Wk=np.load(f'{D}/w_{k}.npz')
X,Y=[],[];rng=np.random.default_rng(0)
for r in R:
    if r['fold']==k:continue
    _,_,t,x=build(r,float(rng.choice([0,3,6])))
    if len(t):s=slice(int(rng.integers(3)),None,3);X.append(x[s].astype('f4'));Y.append(((t+2.5>=r['a'])&(t+2.5<r['b']))[s])
X=np.concatenate(X);Y=np.concatenate(Y);m=H(max_iter=150,learning_rate=.08,max_leaf_nodes=15,min_samples_leaf=60,l2_regularization=1,early_stopping=False,random_state=0,max_features=.3).fit(X,Y)
def decide(t,p,acc,until):    # RecoFit's accumulator
    M=round(acc/.5);v=0;on=False;st=mark=None
    for i in range(len(t)):
        q=v;v=min(M,v+1) if p[i]>.5 else max(0,v-1)
        if not on:
            if q==0 and v==1:st=t[i]+2.5
            if v==M:on=True
        else:
            if q==M and v==M-1:mark=t[i]+2.5
            if v==M:mark=None
            if v==0:return st,mark,t[i]+5
    return st,(mark or until) if on else until,until
if E:D=E;meta={s['i']:s for s in json.load(open(D+'/meta.json'))};R=json.load(open(D+'/sets.json'))
out={}
for j,r in enumerate(R):
    if r['fold']!=k:continue
    out[j]={}
    for e in(0,5):
        tap,until,t,x=build(r,e);p=m.predict_proba(x)[:,1] if len(t) else []
        out[j][str(e)]=dict(tap=tap,until=until,ends=[decide(t,p,a,until) for a in(4,6,8)])
json.dump(out,open(f'{D}/end{max(k,0)}.json','w'))
