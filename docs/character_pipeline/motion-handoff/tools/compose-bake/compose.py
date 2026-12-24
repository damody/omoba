# B 12-16：照格表把一支原片重排成新片段（影片／骨架／相機／sam2d／刀標記同一張格表），給「快斬前面要撐住舉刀」的普攻用。
# python -I compose.py <base短名> <seg短名> <格表，如 231x13,232-243> ；格表存 hitfix/compose_<seg>.json。只寫新片段自己的檔，已存在就停。
import sys,json,os,shutil,cv2,numpy as np,subprocess
import os; P=os.environ['PFX']; b,s,spec=P+sys.argv[1],P+sys.argv[2],sys.argv[3]
F=[]
for x in spec.split(','):
    if 'x' in x: a,n=x.split('x'); F+=[int(a)]*int(n)
    elif '-' in x: a,e=x.split('-'); F+=list(range(int(a),int(e)+1))
    else: F.append(int(x))
O='third_party/flowhmr/output/'; o=O+s
force='--force' in sys.argv
assert force or not os.path.exists(f'target/flowhmr/motions/{s}.npz'),'exists'
os.makedirs(o,exist_ok=True)
def npz(src,dst,N):
    z=np.load(src,allow_pickle=True); out={}
    for k in z.files:
        v=z[k]; out[k]=v[F] if v.ndim and v.shape[0]==N else (np.array(len(F),v.dtype) if k=='num_frames' else v)
    np.savez(dst,**out)
c=cv2.VideoCapture(f'{O}{b}/{b}_30fps.mp4'); V=[]
while True:
    ok,f=c.read()
    if not ok: break
    V.append(f)
N=len(V); h,w=V[0].shape[:2]
v30=f'{o}/{s}_30fps.mp4'
ff=shutil.which('ffmpeg') or 'ffmpeg'
p=subprocess.Popen([ff,'-y','-v','error','-f','rawvideo','-pix_fmt','bgr24','-s',f'{w}x{h}','-r','30','-i','-','-c:v','libx264','-crf','10','-pix_fmt','yuv420p',v30],stdin=subprocess.PIPE)
for i in F: p.stdin.write(V[i].tobytes())
p.stdin.close(); assert p.wait()==0
shutil.copyfile(v30,f'target/flowhmr/videos/{s}.mp4')
npz(f'target/flowhmr/motions/{b}.npz',f'target/flowhmr/motions/{s}.npz',N)
for n in (f'{b}_bbox.npz',f'{b}_static_camera.npz','flowhmr_latest.npz'):
    if os.path.exists(f'{O}{b}/{n}'): npz(f'{O}{b}/{n}',f'{o}/{n.replace(b,s)}',N)
d=json.load(open(f'target/flowhmr/sam2d/{b}.json')); d['frames']={str(i):d['frames'][str(f)] for i,f in enumerate(F) if str(f) in d['frames']}
d['video_mtime']=os.path.getmtime(f'target/flowhmr/videos/{s}.mp4'); json.dump(d,open(f'target/flowhmr/sam2d/{s}.json','w'))
h_='scripts/flowhmr_prop_hints.json'; raw=open(h_,encoding='utf-8').read(); H=json.loads(raw)
e=dict(H.get(b) or {}); m=e.get('_marks') or {}
new={'_marks':{str(i):m[str(f)] for i,f in enumerate(F) if str(f) in m}}
le=e.get('_lean') or {}
if le: new['_lean']={str(i):le[str(f)] for i,f in enumerate(F) if str(f) in le and str(f) in m}
print('base hint keys',[k for k in e if k!='_marks'][:10],'frames',len(F),'sam2d',len(d['frames']),'marks',len(new['_marks']))
H[s]=new; open(h_,'w',encoding='utf-8',newline='').write(json.dumps(H,ensure_ascii=False,indent=1)+('\n' if raw.endswith('\n') else ''))
json.dump(F,open(f'target/flowhmr/land/b-placeholder/combat15/reel39/hf/compose_{P}{sys.argv[2]}.json','w'))
