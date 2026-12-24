# 火槍出手量法（遊戲骨架）：python -I shot.py <片>:<開槍格>:<結束格> ...
# 開槍格：槍管仰角、偏向（對出手方向）。後座：開槍後 0.5 秒內槍口上揚、上身後仰（骨盆→頸）、骨盆位移、腳位移、槍口行程；起動＝上揚 ≥3° 的第一格。
import json,sys,numpy as np
for a in sys.argv[1:]:
    c,k,e=a.split(':');k,e=int(k),int(e);d=json.load(open(f'target/flowhmr/diag/Fh_SaikaMagoichi_R28{c}-saika_magoichi/render.json',encoding='utf-8'))['diag_armed'];e=min(e,len(d)-1)
    f=json.load(open(f'target/flowhmr/baked/Fh_SaikaMagoichi_R28{c}.json',encoding='utf-8'))['facing_deg']-270
    B=lambda b: np.array([d[str(i)]['bones'][b]['p'] for i in range(e+1)],float)
    x=np.array([np.subtract(d[str(i)]['max_x'],d[str(i)]['min_x']) for i in range(e+1)],float);x/=np.linalg.norm(x,axis=1)[:,None]
    el=np.degrees(np.arcsin(x[:,2]));yw=[round(-((np.degrees(np.arctan2(v[1],v[0]))-f+180)%360-180)) for v in x]
    p=B('pelvis');n=B('neck_01' if 'neck_01' in d['0']['bones'] else 'head' if 'head' in d['0']['bones'] else 'upperarm_r');fw=x[k].copy();fw[2]=0;fw/=np.linalg.norm(fw)
    t=n-p;pit=-np.degrees(np.arctan2(t@fw,t[:,2]));tip=np.array([d[str(i)]['max_x'] for i in range(e+1)],float)
    up=el[k:]-el[k];st=next((i for i,v in enumerate(up) if v>=3),None);mv=lambda q: np.linalg.norm(q[k:]-q[k],axis=1).max()
    pre=lambda q: np.linalg.norm(q[:k+1]-q[0],axis=1).max()
    print(f"{c:8s} 開槍格 仰角{el[k]:.0f}° 偏{yw[k]}°（前兩格{[round(float(v)) for v in el[k-2:k]]}）｜後座 槍口上揚{up.max():.0f}°（第+{int(up.argmax())}格，起動+{st}） 上身後仰{(pit[k:]-pit[k]).max():.0f}° 骨盆{mv(p):.0f} 腳{max(mv(B('foot_l')),mv(B('foot_r'))):.0f} 槍口行程{np.linalg.norm(np.diff(tip[k:],axis=0),axis=1).sum():.0f}｜前搖 骨盆{pre(p):.0f} 腳{max(pre(B('foot_l')),pre(B('foot_r'))):.0f}")
