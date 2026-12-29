# RecoFit segmentation features: 28 per signal x 8 signals, 5 s windows. Step 0.5 s (paper: 0.2 s).
import sys,json,numpy as np,scipy.fft as F
from scipy.signal import butter,sosfilt
D=sys.argv[1];k,N=int(sys.argv[2]),int(sys.argv[3]);W=250;ST=25
sos=butter(5,5,fs=50,output='sos')          # -60 dB at 20 Hz, causal
fr=np.fft.rfftfreq(W,.02);edges=np.linspace(.1,25,11)
def pc1(w):                                 # w: n,W,d ; sign fixed by the first loading, for determinism
    c=w-w.mean(1,keepdims=True);C=np.einsum('nwi,nwj->nij',c,c);_,v=np.linalg.eigh(C);v=v[:,:,-1];j=np.abs(v).argmax(1);v=v*np.sign(v[np.arange(len(v)),j])[:,None]
    return np.einsum('nwi,ni->nw',w,v)
def f28(x):
    n=len(x);mu=x.mean(1,keepdims=True);c=x-mu;out=[]
    A=F.irfft(np.abs(F.rfft(c,512,axis=1))**2,512,axis=1)[:,:W];A=A/np.maximum(A[:,:1],1e-9);R=A[:,25:]   # lags >= 0.5 s
    m=np.zeros(R.shape,bool);m[:,1:-1]=(R[:,1:-1]>=R[:,:-2])&(R[:,1:-1]>R[:,2:])
    L=R.shape[1];ix=np.where(m,np.arange(L),-1);prev=np.maximum.accumulate(ix,1);prev=np.concatenate([np.full((n,1),-1),prev[:,:-1]],1)
    ix=np.where(m,np.arange(L),L);nxt=np.minimum.accumulate(ix[:,::-1],1)[:,::-1];nxt=np.concatenate([nxt[:,1:],np.full((n,1),L)],1)
    r=np.arange(n)[:,None];pv=np.where(prev>=0,R[r,np.maximum(prev,0)],-1);nv=np.where(nxt<L,R[r,np.minimum(nxt,L-1)],-1);pos=np.arange(L)
    dp=np.where(prev>=0,pos-prev,L);dn=np.where(nxt<L,nxt-pos,L)
    prom=m&(R>pv+.1)&(R>nv+.1)&(dp>12)&(dn>12);weak=m&(((abs(R-pv)<.1)&(dp<=12))|((abs(R-nv)<.1)&(dn<=12)))
    zc=np.cumsum(A<0,1)[:,25:]>0;first=m&zc;fi=first.argmax(1);fh=np.where(first.any(1),R[np.arange(n),fi],0)
    out+=[m.sum(1),prom.sum(1),weak.sum(1),R.max(1),fh]
    P=np.abs(F.rfft(x,axis=1))**2/W
    out+=[np.sqrt((x**2).mean(1))]+[np.log(P[:,(fr>=a)&(fr<b)].sum(1)+1e-6) for a,b in zip(edges[:-1],edges[1:])]
    out+=[mu[:,0],x.std(1),x.var(1),np.sqrt((np.cumsum(c,1)**2).mean(1))]
    for h in(x[:,:W//2],x[:,W//2:]):out+=[np.sqrt((h**2).mean(1)),h.mean(1),h.std(1),h.var(1)]
    return np.stack(out,1).astype('f4')
for s in json.load(open(D+'/meta.json')):
    if s['i']%N!=k:continue
    X=sosfilt(sos,np.load(f"{D}/s{s['i']}.npy"),axis=0);n=(len(X)-W)//ST+1;o=[]
    for a in range(0,n,2000):
        w=np.lib.stride_tricks.sliding_window_view(X[a*ST:(min(a+2000,n)-1)*ST+W],W,axis=0)[::ST].transpose(0,2,1);g=[]
        for q in(w[...,:3],w[...,3:]/100):g+=[q[...,0],np.sqrt((q**2).sum(-1)),pc1(q),pc1(q[...,1:])]
        o.append(np.concatenate([f28(z) for z in g],1))
    np.save(f"{D}/f{s['i']}.npy",np.concatenate(o))
