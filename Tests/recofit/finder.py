# Step 3: RecoFit's linear set-finder (L2 linear SVM on 224 features). One model per fold, trained without that fold's people.
import sys,json,re,numpy as np
from sklearn.svm import LinearSVC
D,fold=sys.argv[1],int(sys.argv[2]);meta=json.load(open(D+'/meta.json'))
people=sorted({s['subject'] for s in meta});fo={p:i%5 for i,p in enumerate(people)}
NEG=re.compile(r'^(Non-Exercise|Device on Table|Walk|Static stretch|<Initial Activity>|Tap .*|Rest|Arm Band Adjustment)$|^Static Stretch')
def kind(n,c):
    if re.search('left arm|spans both',n):return -1      # other arm works: not scored
    if c>0:return 1
    return 0 if NEG.search(n) else -1                    # cardio, planks, dynamic stretching, notes: not scored
def lab(s,n):
    t=s['t0']+np.arange(n)*.5+2.5;y=np.full(n,-1)
    for a,b,e,c in s['labels']:y[(t>=b)&(t<e)]=kind(a,c)
    return y
X,Y=[],[]
for s in meta:
    if fo[s['subject']]==fold:continue
    f=np.load(f"{D}/f{s['i']}.npy",mmap_mode='r')[::3];y=lab(s,99999)[:len(f)*3][::3][:len(f)];X.append(f[y>=0]);Y.append(y[y>=0])
X=np.concatenate(X);Y=np.concatenate(Y);mu,sd=X.mean(0),X.std(0)+1e-6;X=(X-mu)/sd
m=LinearSVC(C=.01,dual=False,max_iter=300,tol=1e-3).fit(X,Y);w=m.coef_[0]/sd;b=m.intercept_[0]-(mu*w).sum()
np.savez(f'{D}/w_{fold}.npz',w=w,b=b)
print('fold',fold,'training windows',len(Y))
