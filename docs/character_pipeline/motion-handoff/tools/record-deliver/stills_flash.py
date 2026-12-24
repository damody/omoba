# 12-21：無命中記錄時用動畫時間找出手格（§10.5 第 4 條）。六招定格取命中閃光格（巡檢 12-19）：python -I stills_flash.py <Actor> <普攻run> <爆擊run> <out.jpg> 招名1 … 招名6
# 每招取第二次出招（避開開場），找該次出招後第一個 OM_STRIKE（命中閃光觸發），取觸發後 +DT 秒那格；同時另存觸發後 0～0.2 秒的 5 格條帶供核對。
import json,os,re,sys,cv2,numpy as np
from PIL import Image,ImageDraw,ImageFont
FT=ImageFont.truetype('C:/Windows/Fonts/msjhbd.ttc',34);DT=0.0
actor,ra,rc,outp=sys.argv[1:5];names=sys.argv[5:11]
M=list(zip(('attack','attack_2','attack_3','critical','critical_2','critical_3'),names))
def load(run):
    D=run+'/p1/';F=[json.loads(l) for l in open(D+'spotlight-frames-p1/frames.jsonl',encoding='utf-8')];T=np.array([f['t'] for f in F]);t0=None;S=[];K=[];Q.clear()
    for l in open(D+'ue-p1.log',encoding='utf-8',errors='replace'):
        m=re.match(r'\[\d+\.\d+\.\d+-(\d+)\.(\d+)\.(\d+):(\d+)\]',l)
        if not m:continue
        t=int(m[1])*3600+int(m[2])*60+int(m[3])+int(m[4])/1000
        if 'OM_SPOTLIGHT recording' in l:t0=t
        if t0 is None:continue
        if f'switch {actor}' in l:
            s=re.search(r'-> (\S+) inst',l)
            if s:S.append((t-t0,s[1]))
        if 'OM_STRIKE' in l:K.append(t-t0)
        if 'OM_ANIM_TRACE pose '+actor in l:
            q=re.search(r' time=([-0-9.]+)',l)
            if q:Q.append((t-t0,float(q[1])))
    return D,F,T,S,K
Q=[];cache={};QC={}
out=[];strip=[];info=[]
for slot,name in M:
    run=rc if slot.startswith('critical') else ra
    if run not in cache:cache[run]=load(run);QC[run]=list(Q)
    D,F,T,S,K=cache[run]
    starts=[t for t,s in S if s==slot and t>6 and t<T[-1]-1.5]  # 12-21：錄影結束後的出招不取（逐格已停，會拿到凍結畫面）
    pick=None
    for st in starts[1:]+starts[:1]:
        ks=[k for k in K if st<k<st+1.2]
        if ks:pick=(st,ks[0]);break
    if pick is None and os.environ.get('CONTACT') and starts:  # 記錄裡沒有命中行：從命中時間前 0.05 秒起找閃光
        pick=(starts[1:]+starts[:1])[0];qa=[w for w,s_ in QC[run] if w>pick and s_>=float(os.environ['CONTACT'])];pick=(pick,qa[0] if qa and qa[0]<pick+1.5 else pick+float(os.environ['CONTACT'])-0.05);name=name+'（無命中記錄，畫面找閃光）'
    if False:
        st=(starts[1:]+starts[:1])[0];k=st+float(os.environ['CONTACT']);i=int(np.argmin(abs(T-k)))
        g=cv2.imread(D+f"spotlight-frames-p1/frame_{F[i]['frame']:06d}.jpg")[80:820,380:1500];info.append(f'{slot} 沒有命中閃光特效，取出招後 {os.environ["CONTACT"]}s（命中時間）{T[i]:.2f}s')
        name=name+'（無閃光特效，取命中時間）'
        row=[]
        for dt in (0.3,0.4,0.5,0.6,0.7):
            j=int(np.argmin(abs(T-st-dt)));row.append(cv2.resize(cv2.imread(D+f"spotlight-frames-p1/frame_{F[j]['frame']:06d}.jpg")[80:820,380:1500],(560,370)))
        strip.append(np.hstack(row))
    elif pick is None:
        g=np.zeros((740,1120,3),np.uint8);info.append(f'{slot} 沒有命中閃光')
    else:
        st,k=pick
        def flash(j):
            im_=cv2.imread(D+f"spotlight-frames-p1/frame_{F[j]['frame']:06d}.jpg")[80:820,380:1500];h_=cv2.cvtColor(im_,cv2.COLOR_BGR2HSV)
            return int(np.count_nonzero((h_[...,0]>=15)&(h_[...,0]<=35)&(h_[...,1]>=110)&(h_[...,2]>=225))),im_
        cand=[j for j in range(len(T)) if k-0.05<=T[j]<=k+0.3]
        sc=[(flash(j)[0],j) for j in cand];mx_=max(sc)[0] if sc else 0
        best=next(((v,j) for v,j in sc if v>=0.25*mx_ and v>2000),(0,int(np.argmin(abs(T-k)))))  # 閃光剛出現那格（亮點達最亮的 25%）
        i=best[1];g=flash(i)[1]
        info.append(f'{slot} 出招 {st:.2f}s 命中記錄 {k:.2f}s 閃光出現格 {T[i]:.2f}s（亮點 {best[0]}）')
        row=[]
        for dt in (-0.1,-0.05,0,0.05,0.1):
            j=int(np.argmin(abs(T-T[i]-dt)));row.append(cv2.resize(cv2.imread(D+f"spotlight-frames-p1/frame_{F[j]['frame']:06d}.jpg")[80:820,380:1500],(560,370)))
        strip.append(np.hstack(row))
    im=Image.fromarray(cv2.cvtColor(g,cv2.COLOR_BGR2RGB));dr=ImageDraw.Draw(im);dr.rectangle([0,0,im.width,52],fill=(0,0,0));dr.text((12,6),name,font=FT,fill=(255,255,255))
    out.append(cv2.cvtColor(np.array(im),cv2.COLOR_RGB2BGR))
g=np.vstack([np.hstack(out[:3]),np.hstack(out[3:])]);cv2.imencode('.jpg',g)[1].tofile(outp)
if strip:cv2.imencode('.jpg',np.vstack(strip))[1].tofile(outp.replace('.jpg','_閃光前後0.1秒.jpg'))
print('\n'.join(info))
