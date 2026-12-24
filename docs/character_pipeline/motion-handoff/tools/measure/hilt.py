# 遊戲骨架每格：左手到刀軸的距離（cm）、左右手距離。python -I hilt.py <片短名> ...
import json,sys,numpy as np
for c in sys.argv[1:]:
    d=json.load(open(f'target/flowhmr/diag/Fh_SasakiKojiro_{c}-sasaki_kojiro/render.json',encoding='utf-8'))['diag_armed']; o=[];s=[]
    for k in sorted(d,key=int):
        r=d[k]; a,b=np.array(r['min_x'],float),np.array(r['max_x'],float); u=(b-a)/np.linalg.norm(b-a)
        L,Rr=(np.array(r['bones'][n]['p'],float) for n in('hand_l','hand_r'))
        off=lambda p:np.linalg.norm((p-a)-u*np.dot(p-a,u)); o.append(off(L)); s.append(np.linalg.norm(L-Rr))
    print(f"{c:8s} 左手離刀軸 max {max(o):.0f} 中位 {np.median(o):.0f} | 逐格",' '.join(f'{x:.0f}' for x in o),'| 兩手距',' '.join(f'{x:.0f}' for x in s))
