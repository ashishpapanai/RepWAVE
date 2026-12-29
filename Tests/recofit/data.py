# Step 1: reads Microsoft's file and writes one 50 Hz array per session (accelerometer in g, gyroscope in deg/s) and the list of labelled sets.
import sys,json,re,numpy as np,scipy.io as sio
m=sio.loadmat(sys.argv[1],squeeze_me=True,struct_as_record=False); meta=[]
for s in m['subject_data']:
    for r in np.atleast_1d(s):
        if not hasattr(r,'data'): continue
        A=np.asarray(r.data.accelDataMatrix,float);G=np.asarray(r.data.gyroDataMatrix,float); t=np.arange(max(A[0,0],G[0,0]),min(A[-1,0],G[-1,0]),.02)
        X=np.column_stack([np.interp(t,A[:,0],A[:,k]) for k in(1,2,3)]+[np.interp(t,G[:,0],G[:,k]) for k in(1,2,3)]).astype('f4')
        i=len(meta);np.save(f'{sys.argv[2]}/s{i}.npy',X);L=[]
        for row in np.atleast_2d(r.activityStartMatrix):
            try:n=int(row[4])
            except Exception:n=-1
            L.append([str(row[0]),float(row[1]),float(row[2]),n])
        meta.append(dict(i=i,subject=int(r.subjectID),t0=float(t[0]),n=len(t),maxgap=float(np.diff(A[:,0]).max()),labels=L))
json.dump(meta,open(sys.argv[2]+'/meta.json','w'))
people=sorted({x['subject'] for x in meta});sets=[]
for x in meta:
    for name,a,b,reps in x['labels']:      # sets done with the other arm, or labelled across both arms, cannot be counted on the right arm
        if reps>0 and not re.search('left arm|spans both',name):sets.append(dict(id=len(sets),session=x['i'],t0=x['t0'],name=name,subject=x['subject'],fold=people.index(x['subject'])%5,truth=reps,a=a,b=b))
json.dump(sets,open(sys.argv[2]+'/sets.json','w'));print(len(meta),'sessions',len(people),'people',len(sets),'sets')
