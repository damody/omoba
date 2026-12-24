# 5 秒連續攻擊分格（巡檢 12-19）：python -I strip5.py <Actor> <run> <out.jpg>；從第二次出招前 0.2 秒起 5 秒、每 0.25 秒一格，20 格 5×4
import json,re,sys,cv2,numpy as np
from PIL import Image,ImageDraw,ImageFont
actor,run,outp=sys.argv[1:4];D=run+'/p1/';FT=ImageFont.truetype('C:/Windows/Fonts/msjhbd.ttc',22)
F=[json.loads(l) for l in open(D+'spotlight-frames-p1/frames.jsonl',encoding='utf-8')];T=np.array([f['t'] for f in F]);t0=None;S=[]
for l in open(D+'ue-p1.log',encoding='utf-8',errors='replace'):
    m=re.match(r'\[\d+\.\d+\.\d+-(\d+)\.(\d+)\.(\d+):(\d+)\]',l)
    if not m:continue
    t=int(m[1])*3600+int(m[2])*60+int(m[3])+int(m[4])/1000
    if 'OM_SPOTLIGHT recording' in l:t0=t
    if t0 is not None and f'switch {actor}' in l:
        s=re.search(r'-> (\S+) inst',l)
        if s and (s[1].startswith('attack') or s[1].startswith('critical')):S.append(t-t0)
S=[s for s in S if s>6];st=(S[1] if len(S)>1 else S[0])-0.2;ims=[]
for k in range(20):
    tt=st+0.25*k;j=int(np.argmin(abs(T-tt)));g=cv2.imread(D+f"spotlight-frames-p1/frame_{F[j]['frame']:06d}.jpg")[80:820,380:1500];g=cv2.resize(g,(448,296))
    im=Image.fromarray(cv2.cvtColor(g,cv2.COLOR_BGR2RGB));dr=ImageDraw.Draw(im);dr.rectangle([0,0,120,28],fill=(0,0,0));dr.text((6,2),f'{tt-st:.2f}s',font=FT,fill=(255,255,255));ims.append(cv2.cvtColor(np.array(im),cv2.COLOR_RGB2BGR))
g=np.vstack([np.hstack(ims[i:i+5]) for i in range(0,20,5)]);cv2.imencode('.jpg',g)[1].tofile(outp);print('strip',outp,f'{st:.2f}s')
