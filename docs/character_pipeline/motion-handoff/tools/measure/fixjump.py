# 躍射：動補把人放回地上；用畫面腳底（bbox 下緣）離地的像素換算公尺，加回動作 npz 的高度（y 軸）。重跑 compose 會蓋掉，要再跑一次。
import numpy as np,sys,shutil
n='Fh_Inahime_R32CritB';p=f'target/flowhmr/motions/{n}.npz'
z=dict(np.load(p,allow_pickle=True));bb=np.load(f'third_party/flowhmr/output/{n}/{n}_bbox.npz')['bbox']
ground=np.median(bb[[0,1,2,-3,-2,-1],3]);s=1.55/(bb[0,3]-bb[0,1])
lift=np.clip(ground-bb[:,3]-15,0,None)*s
assert 'om_jump_lift' not in z,'already lifted'
z['trans']=z['trans'].copy();z['trans'][:,1]+=lift
for k in ('smooth_root_pos','pelvis_world'):
    if k in z and z[k].shape[:1]==lift.shape and z[k].ndim==2: z[k]=z[k].copy();z[k][:,1]+=lift
if 'foot_contacts' in z: fc=z['foot_contacts'].copy();fc[lift>0.05]=0;z['foot_contacts']=fc
z['om_jump_lift']=lift;np.savez(p,**z);print('lift m',np.round(lift,2))
