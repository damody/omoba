# 每支：FlowHMR 世界裡（0°＝畫面左＝目標，+＝遠離鏡頭）骨盆朝向（起點／命中）、命中時手向、刀向。python -I yaw.py <片>:<first>:<contact格(片段)>
import sys,json,numpy as np
for a in sys.argv[1:]:
    c,f,k=a.split(':'); f=int(f); k=f+int(k); z=np.load(f'target/flowhmr/motions/Fh_SasakiKojiro_{c}.npz'); J=z['local_joints_positions']+z['trans'][:,None,:]
    R=json.load(open(f'target/flowhmr/prop/Fh_SasakiKojiro_{c}.json'))['rows']
    ang=lambda v: round(float(np.degrees(np.arctan2(v[2],v[0]))),0)
    def pel(i):
        r=J[i,2]-J[i,1]; return ang(np.cross(r,[0,1,0])) , ang(np.cross([0,1,0],r))
    b=json.load(open(f'target/flowhmr/baked/Fh_SasakiKojiro_{c}.json'))
    h=(J[k,20]+J[k,21])/2-(J[k,16]+J[k,17])/2
    print(c,'骨盆起點',pel(f),'命中',pel(k),'手',ang(h),'刀',ang(R[k]['world']),'刀前一格',ang(R[k-1]['world']),'bake facing',round(b['facing_deg'],1),b.get('face_turn'))
