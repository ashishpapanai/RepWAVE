# Makes a copy of prepared sessions as a slower or differently worn watch would record them. Usage: degrade.py <in> <out> 25hz|flipped
import sys,os,json,shutil,numpy as np
from scipy.signal import butter,sosfiltfilt
a,b,how=sys.argv[1:];os.makedirs(b,exist_ok=True)
for f in('meta.json','sets.json'):shutil.copy(f'{a}/{f}',b)
for s in json.load(open(a+'/meta.json')):
    x=np.load(f"{a}/s{s['i']}.npy").astype(float)
    if how=='25hz':t=np.arange(len(x));y=sosfiltfilt(butter(4,11,fs=50,output='sos'),x,axis=0)[::2];x=np.column_stack([np.interp(t,t[::2],c) for c in y.T])
    elif how=='flipped':x[:,[0,1,3,4]]*=-1        # crown on the other side: half a turn around the screen's axis
    np.save(f"{b}/s{s['i']}.npy",x.astype('f4'))
