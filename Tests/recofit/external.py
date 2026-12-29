# Converts wrist datasets to the benchmark's format. Usage: external.py cara <repo folder> <out> | external.py mmfit <folder> <out> <l|r>
import sys,os,re,csv,json,glob,numpy as np
kind,src,out=sys.argv[1:4];os.makedirs(out,exist_ok=True);meta,sets=[],[]
def grid(t,x):                      # irregular samples -> 50 Hz
    o=np.argsort(t,kind='stable');t,x=t[o],x[o];k=np.concatenate([[True],np.diff(t)>0]);t,x=t[k],x[k];g=np.arange(t[0],t[-1],.02);return g,np.column_stack([np.interp(g,t,x[:,i]) for i in range(x.shape[1])])
def smooth(x):return np.column_stack([np.convolve(np.pad(c,1,'edge'),[.25,.5,.25],'valid') for c in x.T])   # 100 Hz -> 50 Hz without aliasing
def session(t0,X,labels,subject):
    i=len(meta);np.save(f'{out}/s{i}.npy',X.astype('f4'));meta.append(dict(i=i,subject=subject,t0=float(t0),n=len(X),labels=labels))
    for n,a,b,c in labels:sets.append(dict(id=len(sets),session=i,t0=float(t0),name=n,subject=subject,fold=-1,truth=c,a=a,b=b))
G=9.80665;DEG=180/np.pi
if kind=='cara':
    M={'Squat':'Squat (arms in front of body, parallel to ground)','Lunge':'Lunge (alternating both legs, weight optional)','Pushup':'Pushups','Jumpingjack':'Jumping Jacks','Crunch':'Crunch'}   # the actions RecoFit also has
    for f in sorted(glob.glob(src+'/CaRa dataset/*/*/P*/Session */*.csv')):
        m=re.match(r'\d+_(P\d+)_(\w+)_(\d+)\.csv$',os.path.basename(f))
        if not m or m[2] not in M:continue
        x=np.array([[float(v) for v in r[:7]] for r in csv.reader(open(f)) if len(r)>=7]);c=int(m[3]);dur=(x[-1,0]-x[0,0])/1000
        if dur/c<.3:print('skipped, impossible label',os.path.basename(f));continue
        t,y=grid((x[:,0]-x[0,0])/1000,smooth(x[:,1:7]));y[:,:3]/=G;y[:,3:]*=DEG;session(0,y,[[M[m[2]],0.,float(t[-1]),c]],m[1])
else:
    M={'squats':'Squat (arms in front of body, parallel to ground)','lunges':'Lunge (alternating both legs, weight optional)','pushups':'Pushups','situps':'Sit-ups','jumping_jacks':'Jumping Jacks','tricep_extensions':'Overhead Triceps Extension','dumbbell_rows':'Dumbbell Row (knee on bench) (right arm)','dumbbell_shoulder_press':'Shoulder Press (dumbbell)','lateral_shoulder_raises':'Lateral Raise','bicep_curls':'Two-arm Dumbbell Curl (both arms, not alternating)'}
    side=sys.argv[4]
    for d in sorted(glob.glob(src+'/**/w[0-9][0-9]',recursive=True)):
        w=os.path.basename(d);A=np.load(f'{d}/{w}_sw_{side}_acc.npy').astype(float);W=np.load(f'{d}/{w}_sw_{side}_gyr.npy').astype(float);z=min(A[0,1],W[0,1])
        ta,a=grid((A[:,1]-z)/1000,smooth(A[:,2:5]));tg,g=grid((W[:,1]-z)/1000,smooth(W[:,2:5]));t=np.arange(max(ta[0],tg[0]),min(ta[-1],tg[-1]),.02)
        X=np.column_stack([np.interp(t,ta,a[:,i])/G for i in range(3)]+[np.interp(t,tg,g[:,i])*DEG for i in range(3)]);at=lambda f:float((np.interp(f,A[:,0],A[:,1])-z)/1000);L=[]
        for r in csv.reader(open(f'{d}/{w}_labels.csv')):
            c=int(r[2]);c=(c+1)//2 if r[3]=='bicep_curls' else c      # arms alternate: one wrist does half
            L.append([M[r[3]],at(int(r[0])),at(int(r[1])),c])
        session(t[0],X,L,w)
json.dump(meta,open(out+'/meta.json','w'));json.dump(sets,open(out+'/sets.json','w'));print(kind,len(meta),'recordings',len(sets),'sets; median |acc| in g',round(float(np.median(np.linalg.norm(np.load(out+'/s0.npy')[:,:3],axis=1))),2))
