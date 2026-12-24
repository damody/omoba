# 遊戲骨架上刀的實際方向（diag axes.x）：播放段（start→contact）總掃過角、最大舉刀格→contact 的揮砍角、命中仰角、命中後回升。python -I gamesweep.py <片>:<start>:<contact>:<end>
import json,sys,numpy as np
for a in sys.argv[1:]:
    c,s,k,e=a.split(':'); s,k,e=(round(float(v)*30) for v in (s,k,e))
    d=json.load(open(f'target/flowhmr/diag/Fh_SasakiKojiro_{c}-sasaki_kojiro/render.json',encoding='utf-8'))['diag_armed']
    x=np.array([np.subtract(d[str(i)]['max_x'],d[str(i)]['min_x']) for i in range(s,e+1)],float); x/=np.linalg.norm(x,axis=1)[:,None]; n=k-s
    st=np.degrees(np.arccos((x[1:]*x[:-1]).sum(1).clip(-1,1))); el=np.degrees(np.arcsin(x[:,2]))
    far=int(np.argmax([np.degrees(np.arccos(np.clip(x[i]@x[n],-1,1))) for i in range(n)]))
    z=np.array([d[str(i)]['max_x'][2] for i in range(s,e+1)]); sh=np.array([(d[str(i)]['bones']['upperarm_l']['p'][2]+d[str(i)]['bones']['upperarm_r']['p'][2])/2 for i in range(s,e+1)])
    # 揮砍：從最後一個「幾乎不動」的格（<8°/格）之後到 contact
    j=n
    while j>0 and st[j-1]>=8: j-=1
    print(f"{c:8s} 播放段總掃 {st[:n].sum():.1f}° | 揮砍段（第{j}→{n}格）{st[j:n].sum():.1f}° | 命中仰角 {el[n]:.0f}° 刀尖-肩 {z[n]-sh[n]:.0f} | 命中後最低 {el[n:].min():.0f}° 回升 {max(el[i]-el[n:i+1].min() for i in range(n,len(el))):.0f}° | 逐格",' '.join(f'{v:.0f}' for v in st))
