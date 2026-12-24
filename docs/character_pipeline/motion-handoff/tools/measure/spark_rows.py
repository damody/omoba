# 實錄火花格：python -I spark_rows.py <combo dir> <out.jpg>  每招逐下量火花在切換後幾秒，並出火花前1～後3格對照
import re,json,datetime,sys,cv2,numpy as np
C,out=sys.argv[1:3]; rows=[]; seen=set()
for k in ('c0','c100','c50'):
    L=open(f'{C}/run_{k}/p1/ue-p1.log',encoding='utf-8',errors='replace').read().splitlines()
    def ts(l):
        m=re.match(r'\[(\d+)\.(\d+)\.(\d+)-(\d+)\.(\d+)\.(\d+):(\d+)\]',l); return datetime.datetime(*map(int,m.groups()[:6])).timestamp()+int(m.group(7))/1000
    t0=next(ts(l) for l in L if 'OM_SPOTLIGHT recording dir=' in l); D=f'{C}/run_{k}/p1/spotlight-frames-p1/'
    ft=np.array([json.loads(l)['t'] for l in open(D+'frames.jsonl',encoding='utf-8')]); n={}
    for l in L:
        if 'OM_ANIM_TRACE switch OmHeroSasakiKojiro' not in l: continue
        s=re.search(r'-> (\S+)',l).group(1);t=ts(l)-t0
        if not s.startswith(('attack','critical')) or t<4 or n.get(s,0)>=3: continue
        prev=None
        for i in np.where((ft>=t+.2)&(ft<=t+.8))[0]:
            g=cv2.imread(D+f'frame_{i:06d}.jpg')
            if g is None: continue
            h=g[120:640].astype(int);x=int(((h[...,2]>235)&(h[...,1]>170)&(h[...,0]<150)&(h[...,2]-h[...,0]>90)).sum())
            if prev is not None and x>prev+1500:
                n[s]=n.get(s,0)+1; print(k,s,'switch %.2f spark +%.3f frame %d dt %.3f'%(t,ft[i]-t,i,ft[i]-ft[i-1]))
                if s not in seen:
                    seen.add(s);r=[]
                    for j in range(-1,4):
                        g=cv2.imread(D+f'frame_{i+j:06d}.jpg');H,W=g.shape[:2];g=cv2.resize(g[int(H*.15):int(H*.8),int(W*.28):int(W*.78)],(500,366));cv2.putText(g,f'{s} spark{j:+d}',(5,24),0,.8,(0,0,255),2);r.append(g)
                    rows.append((s,np.hstack(r)))
                break
            prev=x
cv2.imwrite(out,np.vstack([r for _,r in sorted(rows,key=lambda a:a[0])]))
