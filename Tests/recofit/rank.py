# Step 6: small decision trees choose among the proposed counts.
import sys,json,re,numpy as np
from collections import defaultdict
from scipy.signal import butter,sosfiltfilt
from sklearn.ensemble import HistGradientBoostingClassifier as H
D,k=sys.argv[1],int(sys.argv[2]);R=[r for i in range(5) for r in json.load(open(f'{D}/votes{i}.json'))];E=sys.argv[3] if len(sys.argv)>3 else None
for r in R:r['dir']=D
if E:                                   # apply to another dataset; its sets never enter training or the exercise statistics
    for i in range(5):R+=[{**r,'dir':E,'fold':k,'subject':'x'+str(r['subject'])} for r in json.load(open(f'{E}/votes{i}.json'))]
sos=butter(2,[.15,3],'band',fs=50,output='sos');fast=butter(2,[.15,8],'band',fs=50,output='sos');cache={}
def sig(r,a,b):
    q=(r['dir'],r['session'])
    if q not in cache:cache.clear();cache[q]=np.load(f"{q[0]}/s{q[1]}.npy")
    x=cache[q][max(0,round((a-r['t0'])*50)):round((b-r['t0'])*50)];y=sosfiltfilt(fast,x,axis=0,padlen=min(150,len(x)-1))[::2];x=sosfiltfilt(sos,x,axis=0,padlen=min(150,len(x)-1))[::2];o=[]
    for q in(x[:,:3],x[:,3:],y[:,:3],y[:,3:]):
        c=q-q.mean(0);_,v=np.linalg.eigh(c.T@c);o+=[c@v[:,-1],c@v[:,-2]]
    return o
def ac(p):
    n=len(p);f=np.fft.rfft(p,2*n);s=np.fft.irfft(np.abs(f)**2)[:n];c=np.concatenate([[0],np.cumsum(p*p)]);L=np.arange(n);return s/np.sqrt(np.maximum(c[n-L]*(c[n]-c[L]),1e-12))
def base(r,mode):
    a0,b=r[mode]['a'],r[mode]['b'];v=np.array(r[mode]['v']);S=sig(r,a0,b);dur=b-a0;A=[ac(p) for p in S];W=[np.abs(np.fft.rfft(p*np.hanning(len(p)),4096))**2 for p in S];W=[w/w.sum() for w in W]
    C={int(c) for x in set(v) for c in(x-1,x,x+1,2*x-1,2*x,2*x+1,round(x/2)) if c>=1};rows=[]
    md=np.median(v)
    for n in sorted(C):
        P=dur/n;f=[n,P,(v==n).mean(),(abs(v-n)<=1).mean(),(abs(v-n/2)<=1).mean(),(abs(v-2*n)<=1).mean(),n-md,n/max(md,1),v.std()/max(md,1)]
        for g in range(0,90,6):f.append((abs(v[g:g+6]-n)<=.5).mean())
        for a,w in zip(A,W):
            at=lambda q:a[min(len(a)-1,max(1,round(q*25)))] if q*25<len(a)*.8 else 0
            pk=lambda q:max(at(q*s) for s in(.9,.95,1,1.05,1.1));f+=[pk(P),pk(P/2),pk(2*P)]
            h=lambda fr:w[max(0,int(fr*.88*4096/25)):int(fr*1.12*4096/25)+1].sum();f+=[h(1/P),h(2/P),h(.5/P)]
        rows.append((n,f))
    return dur,rows
MODES=('known','live0','live5');prep={m:[base(r,m) if m in r and (m=='known' or (m=='jit')==(r['fold']!=k)) else None for r in R] for m in('known','jit','live0','live5')}
# The candidate count itself is deliberately not an input: the trees would learn that people like sets of 10, 15 and 20.
def table(mode,idx,ban):   # exercise statistics never include the person being described, nor the scored fold
    T=defaultdict(list)
    for r in R:
        if r['fold']!=ban:T[r['name']].append((r['subject'],(r['known']['b']-r['a'])/r['truth'],r['truth']/max(1,np.median(r['known']['v']))))
    X,Y,G,N=[],[],[],[]
    for i in idx:
        r=R[i];q=[t for t in T[r['name']] if t[0]!=r['subject']] or [(0,2.5,1)];lp=np.log([t[1] for t in q]);mp,sp=np.median(lp),max(.15,lp.std());u=np.median([t[2] for t in q])
        for n,f in prep[mode][i][1]:X.append(f[1:]+[(f[1] and (np.log(f[1])-mp)/sp),np.exp(mp),u,f[7]/u]);Y.append(n==r['truth']);G.append(i);N.append(n)
    return np.array(X,'f4'),np.array(Y),np.array(G),np.array(N)
tr=[i for i,r in enumerate(R) if r['fold']!=k];te=[i for i,r in enumerate(R) if r['fold']==k];out={R[i]['id']:{} for i in te}
A=[table(m,tr,k) for m in('known','jit')]       # trained on true and randomly shifted boundaries only
m=H(max_iter=200,learning_rate=.05,max_leaf_nodes=15,min_samples_leaf=30,l2_regularization=1,early_stopping=False,random_state=0).fit(np.concatenate([a[0] for a in A]),np.concatenate([a[1] for a in A]))
for mode in MODES:
    te=[i for i in te if prep[mode][i]]
    if not te:continue
    X,Y,G,N=table(mode,te,k);p=m.predict_proba(X)[:,1]
    for i in te:j=np.where(G==i)[0];b=j[p[j].argmax()];out[R[i]['id']][mode]=[int(N[b]),float(p[b])]
json.dump(out,open(f'{E or D}/rank{max(k,0)}.json','w'))
