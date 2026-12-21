# 用 OM_ANIM_TRACE pose 的 seq time 找實機畫面：python pose_at.py run_dir actor seq_sub out.jpg t1 t2 ...
import re,sys,json,cv2,numpy as np
run,actor,seq,out=sys.argv[1:5];want=[float(x) for x in sys.argv[5:]]
D=run+'/p1/';F=[json.loads(l) for l in open(D+'spotlight-frames-p1/frames.jsonl',encoding='utf-8')];T=np.array([f['t'] for f in F])
t0=None;occ=[];cur=None;prev=9
for l in open(D+'ue-p1.log',encoding='utf-8',errors='replace'):
    m=re.match(r'\[\d+\.\d+\.\d+-(\d+)\.(\d+)\.(\d+):(\d+)\]',l)
    if not m:continue
    w=int(m[1])*3600+int(m[2])*60+int(m[3])+int(m[4])/1000
    if 'OM_SPOTLIGHT recording' in l:t0=w
    if t0 is None or 'OM_ANIM_TRACE pose '+actor not in l or seq not in l:continue
    tm=float(re.search(r' time=([-0-9.]+)',l)[1])
    if tm<prev:cur=[];occ.append(cur)
    prev=tm;cur.append((tm,w-t0))
rows=[]
for o in occ[1:3]:
    row=[]
    for wt in want:
        tm,wall=min(o,key=lambda x:abs(x[0]-wt));i=int(np.argmin(abs(T-wall)))
        im=cv2.imread(D+f"spotlight-frames-p1/frame_{F[i]['frame']:06d}.jpg")[80:820,380:1500];im=cv2.resize(im,(448,296))
        cv2.putText(im,f'seq {tm:.3f}s',(8,28),cv2.FONT_HERSHEY_SIMPLEX,0.8,(0,0,255),2);row.append(im)
    rows.append(np.hstack(row))
cv2.imwrite(out,np.vstack(rows));print(out,len(occ),'occurrences')
