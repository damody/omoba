# B 12-17 騎乘片段：python mclip.py 新片 來源片 "格表" [馬鞍軌跡.json:片名]。腿固定成坐姿、骨盆固定朝前，前傾轉側都移到脊椎；骨盆位置跟馬鞍。
# 軌跡：每格 [前後, 上下, 前傾弧度]，單位＝馬身長（遊戲內 131 公分）。影片／sam2d／顏色各自照格表重排。
import math,sys,json,os,shutil,cv2,subprocess,numpy as np
from scipy.spatial.transform import Rotation as R
P='Fh_DateMasamune_';Q='Fh_DateRider_';s,b=Q+sys.argv[1],P+sys.argv[2];HM=1.98;SEAT=float(os.environ.get('SEATY','0'))
F=[]
for x in sys.argv[3].split(','):
    if 'x' in x:a,n=x.split('x');F+=[int(a)]*int(n)
    elif '-' in x and x.count('-')==1:
        a,e=map(int,x.split('-'));F+=list(range(a,e+(1 if e>=a else -1),1 if e>=a else -1))
    else:F.append(int(x))
N=len(F);O='third_party/flowhmr/output/';o=O+s;os.makedirs(o,exist_ok=True)
c=cv2.VideoCapture(f'{O}{b}/{b}_30fps.mp4');V=[]
while 1:
    ok,f=c.read()
    if not ok:break
    V.append(f)
h,w=V[0].shape[:2];h0_,w0_=h,w;v=f'{o}/{s}_30fps.mp4';p=subprocess.Popen([shutil.which('ffmpeg'),'-y','-v','error','-f','rawvideo','-pix_fmt','bgr24','-s',f'{w}x{h}','-r','30','-i','-','-c:v','libx264','-crf','10','-pix_fmt','yuv420p',v],stdin=subprocess.PIPE)
for i in F:p.stdin.write(V[i].tobytes())
p.stdin.close();assert p.wait()==0;shutil.copyfile(v,f'target/flowhmr/videos/{s}.mp4')
def npz(a,d):
    z=np.load(a,allow_pickle=True);r={k:(z[k][F].copy() if z[k].ndim and z[k].shape[0]==len(V) else (np.array(N,z[k].dtype) if k=='num_frames' else z[k])) for k in z.files};
    if d:np.savez(d,**r)
    return r
for q in('{}_bbox.npz','{}_static_camera.npz','flowhmr_latest.npz'):
    if os.path.exists(f'{O}{b}/{q.format(b)}'):npz(f'{O}{b}/{q.format(b)}',f'{o}/{q.format(s)}')
r=npz(f'target/flowhmr/motions/{b}.npz',None);src=np.load(f'target/flowhmr/motions/{P}MtSword.npz',allow_pickle=True)
A=r['poses'].astype(float);L=r['local_joints_positions'].astype(float);base=np.load(f'target/flowhmr/motions/{b}.npz',allow_pickle=True)
calm=slice(*map(int,os.environ.get('CALM','15,60').split(',')));root=R.from_rotvec(base['poses'][calm,0]).mean();cur=R.from_rotvec(A[:,0])
# 人在片裡坐 3/4 側，刀槍卻朝畫面左：骨盆與腿轉到畫面左＝遊戲正前，多出來的轉角由脊椎吸收（上身動作不變）
l=base['local_joints_positions'][calm].mean(0);ax=l[1]-l[2];fw=np.cross(ax,[0,1,0]);fw[1]=0;fw/=np.linalg.norm(fw);kn=(l[4]+l[5])/2-l[0];kn[1]=0
if fw@kn<0:fw=-fw
sd=json.load(open(f'target/flowhmr/sam2d/{b}.json'))['frames'];JW=base['local_joints_positions']-base['local_joints_positions'][:,:1]+base['pelvis_world'][:,None];XX=[];YY=[]
for i in range(0,len(V),5):
    for nm,j in(('wr_r',21),('wr_l',20),('el_r',19),('el_l',18),('knee_l',4),('knee_r',5),('sh_l',16),('sh_r',17)):XX.append([*JW[i,j],1]);YY.append(sd[str(i)][nm][0])
cf=np.linalg.lstsq(np.array(XX),np.array(YY),rcond=None)[0];lf=-cf[:3].copy();lf[1]=0;lf/=np.linalg.norm(lf)
yaw=math.atan2(np.cross(fw,lf)[1],fw@lf);print('坐姿偏',round(math.degrees(yaw),1),'畫面左',lf.round(2));root=R.from_rotvec([0,yaw*float(os.environ.get('SQ','1')),0])*root;fw=R.from_rotvec([0,yaw*float(os.environ.get('SQ','1')),0]).apply(fw)
T=cur*root.inv();frac=lambda q:R.from_rotvec(T.as_rotvec()*q);r3,r6,r9=(R.from_rotvec(A[:,j]) for j in(3,6,9))
w3=frac(-2/3)*cur*r3;w6=frac(-1/3)*cur*r3*r6;w9=cur*r3*r6*r9;A[:,3]=(root.inv()*w3).as_rotvec();A[:,6]=(w3.inv()*w6).as_rotvec();A[:,9]=(w6.inv()*w9).as_rotvec();A[:,0]=root.as_rotvec();r['Rh'][:]=A[:,0]
# 夾馬坐姿（12-17 第二版）：大腿往前下約 45 度、小腿垂下略往後、貼著馬腹（馬半寬 13.5）。方向＝(外, 上, 前)
face=R.align_vectors([[0,1,0],-fw],[[0,1,0],[0,0,1]])[0]
def arc(a,b):
    a=np.array(a,float)/np.linalg.norm(a);b=np.array(b,float)/np.linalg.norm(b);c=np.cross(a,b);n=np.linalg.norm(c);return R.from_rotvec(c/max(n,1e-9)*math.atan2(n,a@b))
TH=eval(os.environ.get('TH','(.64,-.68,.55)'));CA=eval(os.environ.get('CA','(.0,-.96,-.26)'))
for jh,jk,ja,jt,sg in((1,4,7,10,1),(2,5,8,11,-1)):
    wt=face*arc((.1*sg,-1,-.02),(TH[0]*sg,TH[1],TH[2]));wc=face*arc((-.03*sg,-1,-.1),(CA[0]*sg,CA[1],CA[2]));wf=face*R.from_euler('y',15*sg,degrees=True)*R.from_euler('x',8,degrees=True)
    A[:,jh]=(root.inv()*wt).as_rotvec();A[:,jk]=(wt.inv()*wc).as_rotvec();A[:,ja]=(wc.inv()*wf).as_rotvec();A[:,jt]=0
if os.environ.get('BL'):  # 身體前傾：度,起伏度,相位（隨循環）
    a0,a1,ph=map(float,os.environ['BL'].split(','));axl=np.cross([0,1,0],fw);ag=np.radians(a0+a1*np.sin(2*np.pi*(np.arange(N)/(N-1)+ph)));rr=root.inv()*R.from_rotvec(ag[:,None]*axl)*root;A[:,3]=(rr*R.from_rotvec(A[:,3])).as_rotvec()
if os.environ.get('LB'):  # "格:度,…" 上身前傾（負＝後仰）
    q=[tuple(map(float,x.split(':'))) for x in os.environ['LB'].split(',')];ag=np.radians(np.interp(np.arange(N),[x[0] for x in q],[x[1] for x in q]));axl=-np.cross([0,1,0],fw);axl/=np.linalg.norm(axl)
    Y_=lambda f_:R.from_rotvec((ag*f_)[:,None]*axl[None]);g3=root*R.from_rotvec(A[:,3]);g6=g3*R.from_rotvec(A[:,6]);g9=g6*R.from_rotvec(A[:,9]);n3,n6,n9=Y_(1/3)*g3,Y_(2/3)*g6,Y_(1)*g9
    A[:,3]=(root.inv()*n3).as_rotvec();A[:,6]=(n3.inv()*n6).as_rotvec();A[:,9]=(n6.inv()*n9).as_rotvec()
if os.environ.get('TW'):  # 上身水平轉（相對骨盆，負＝往右）："格:度,…"，分到三節脊椎
    q=[tuple(map(float,x.split(':'))) for x in os.environ['TW'].split(',')];tw=np.radians(np.interp(np.arange(N),[x[0] for x in q],[x[1] for x in q]))
    q=[tuple(map(float,x.split(':'))) for x in os.environ.get('LR','0:0').split(',')];lr=np.radians(np.interp(np.arange(N),[x[0] for x in q],[x[1] for x in q]))  # LR＝上身往右側傾
    Y=lambda f_:R.from_rotvec((tw*f_)[:,None]*np.array([[0,1,0]]))*R.from_rotvec((lr*f_)[:,None]*(fw/np.linalg.norm(fw))[None]);g3=root*R.from_rotvec(A[:,3]);g6=g3*R.from_rotvec(A[:,6]);g9=g6*R.from_rotvec(A[:,9])
    n3,n6,n9=Y(1/3)*g3,Y(2/3)*g6,Y(1)*g9;A[:,3]=(root.inv()*n3).as_rotvec();A[:,6]=(n3.inv()*n6).as_rotvec();A[:,9]=(n6.inv()*n9).as_rotvec()
GP=[tuple(map(int,x.split('-'))) for x in os.environ['GAP'].split(',')] if os.environ.get('GAP') else []
from scipy.spatial.transform import Slerp
for g0,g1 in GP:  # 接縫：g0、g1 兩格之間逐步轉過去
    t_=np.arange(g0+1,g1);e_=(t_-g0)/(g1-g0);e_=e_*e_*(3-2*e_)
    for j in range(A.shape[1]):A[t_,j]=Slerp([0,1],R.from_rotvec(A[[g0,g1],j]))(e_).as_rotvec()
if os.environ.get('RARM'):  # 巡檢 12-17：右臂垂在右腿外側。RARM="上臂方向;前臂方向"，方向＝(左, 上, 前)，右邊外側是負的；RAW="格:權重,…"（0＝原動作）
    du_,df_=(np.array(eval(x),float) for x in os.environ['RARM'].split(';'));du_/=np.linalg.norm(du_);df_/=np.linalg.norm(df_);n_=np.cross(du_,df_);n_/=np.linalg.norm(n_)
    al=lambda d_:R.align_vectors([d_,n_],[[-1,0,0],[0,1,0]])[0];wu=face*al(du_);we=face*al(df_)
    q=[tuple(map(float,x.split(':'))) for x in os.environ.get('RAW','0:1').split(',')];wt_=np.interp(np.arange(N),[x[0] for x in q],[x[1] for x in q])
    G=R.from_rotvec(A[:,0])*R.from_rotvec(A[:,3])*R.from_rotvec(A[:,6])*R.from_rotvec(A[:,9])*R.from_rotvec(A[:,14])
    for i in range(N):
        if wt_[i]<=0:continue
        g17=G[i]*R.from_rotvec(A[i,17]);g19=g17*R.from_rotvec(A[i,19]);g21=g19*R.from_rotvec(A[i,21])
        t17,t19,t21=(Slerp([0,1],R.concatenate([x,y]))([wt_[i]])[0] for x,y in((g17,wu),(g19,we),(g21,we)))
        A[i,17]=(G[i].inv()*t17).as_rotvec();A[i,19]=(t17.inv()*t19).as_rotvec();A[i,21]=(t19.inv()*t21).as_rotvec()
r['poses']=A.astype(r['poses'].dtype)
# 朝前方向＝左右髖連線的水平法線（y 朝上）；SMPL：左髖→右髖 × 上
pw0=base['pelvis_world'][calm].mean(0);T=np.zeros((N,3))
if len(sys.argv)>4:
    f,k=sys.argv[4].rsplit(':',1);T0=np.array(json.load(open(f))[k],float)[:N];T=np.c_[T0[:,:2],np.zeros(len(T0))];assert len(T)==N,(len(T),N)
side=np.cross([0,1,0],fw/np.linalg.norm(fw))
if len(sys.argv)>4 and T0.shape[1]>2:
    q_=R.from_rotvec(-T0[:,3:4]*(fw/np.linalg.norm(fw))[None]);A=r['poses'].astype(float);A[:,0]=(q_*R.from_rotvec(A[:,0])).as_rotvec();r['poses']=A.astype(r['poses'].dtype);r['Rh'][:]=A[:,0]
pw=pw0+(T[:,:1]*HM)*fw+np.array([0,1,0])*(T[:,1:2]*HM)+((T0[:,2:3]*HM)*side if len(sys.argv)>4 and T0.shape[1]>2 else 0);old=base['pelvis_world'][F]
fl=lambda q:q*np.array([-1,1,-1]);t0=base['trans'][calm].mean(0)-fl(pw0);r['pelvis_world']=pw.astype(r['pelvis_world'].dtype);r['trans']=(fl(pw)+t0).astype(r['trans'].dtype)
# 影片裡人沒有移動，投影用的位移資料保持原片；只有骨盆軌跡改掉時才同步（差距過大會讓正反判斷出錯）
np.savez(f'target/flowhmr/motions/{s}.npz',**r)
d=json.load(open(f'target/flowhmr/sam2d/{b}.json'));d['frames']={str(i):d['frames'][str(q)] for i,q in enumerate(F) if str(q) in d['frames']};d['video_mtime']=os.path.getmtime(f'target/flowhmr/videos/{s}.mp4');json.dump(d,open(f'target/flowhmr/sam2d/{s}.json','w'))
json.dump(F,open(f'target/flowhmr/land/b-placeholder/combat15/date_mount/rider/compose_{sys.argv[1]}.json','w'));print(sys.argv[1],'格',N,'朝前',fw.round(2))

# 武器標記：角度表（原片格:仰角；0＝朝前、90＝朝上、負＝朝下；超過 180 連續寫）逐格內插；握點＝右手腕往前臂方向 12 像素
# LEAN 環境變數："格:度,…"（合成後的格；正＝離鏡頭遠）
TAB={'MtSword':'0:43,82:44,84:47,86:76,88:95,90:133,92:148,94:166,96:176,100:177,102:167,103:142,104:104,105:48,106:-5,107:-17,108:-25,110:-33,134:-33,138:-32,142:-28,146:-19,262:-33,265:-21,268:-7,271:17,274:27,277:35,280:40,283:42,286:43,300:43',
'MtGun':'0:0,200:0,205:-2,208:0,211:3,229:3,232:6,235:16,238:24,241:31,244:35,247:38,250:36,253:25,258:8,262:0,300:0',
'MtSwapS':'0:40,5:62,10:40,14:-40,18:-110,25:-135,55:-138,300:-138','MtSwapG':'0:-70,105:-70,110:-81,115:-119,120:-199,125:-246,130:-275.5,135:-309,140:-342,145:-357,150:-358,155:-355,300:-354'}
import math
k=sys.argv[2]+(os.environ.get('WP') or '');BJ=f'target/flowhmr/land/b-placeholder/combat15/date_mount/rider/blade_{sys.argv[2]}.json'
if k in TAB:tb=[tuple(map(float,q.split(':'))) for q in TAB[k].split(',')];X=[q[0] for q in tb];Y=[q[1] for q in tb]
else:  # 自動量的刀角（blade.py）；FIX="原片格:角度,…" 整段改線性內插
    Y=json.load(open(BJ))['ang'];X=list(range(len(Y)));fx=[tuple(map(float,q.split(':'))) for q in os.environ['FIX'].split(',')] if os.environ.get('FIX') else []
    if fx:
        for i in range(int(fx[0][0]),int(fx[-1][0])+1):Y[i]=float(np.interp(i,[q[0] for q in fx],[q[1] for q in fx]))
ang=np.degrees(np.unwrap(np.radians(np.interp(F,X,Y))));ang=np.convolve(np.pad(ang,1,mode='edge'),[.2,.6,.2],'valid') if os.environ.get('SM','1')=='1' else ang
if os.environ.get('ANG'):  # 刀角整段指定（合成後的格:度）
    q=[tuple(map(float,x.split(':'))) for x in os.environ['ANG'].split(',')];ag_=np.interp(range(N),[x[0] for x in q],[x[1] for x in q]);q2=[tuple(map(float,x.split(':'))) for x in os.environ.get('ANGW','0:1').split(',')];aw_=np.interp(range(N),[x[0] for x in q2],[x[1] for x in q2]);ang=ang+(ag_-ang)*aw_  # ANGW＝權重
le=os.environ.get('LEAN','');lt=[tuple(map(float,q.split(':'))) for q in le.split(',')] if le else [(0,0)];lean=np.interp(range(N),[q[0] for q in lt],[q[1] for q in lt])
if os.environ.get('LEANS'):lt=[tuple(map(float,q.split(':'))) for q in os.environ['LEANS'].split(',')];lean=np.interp(F,[q[0] for q in lt],[q[1] for q in lt])
HG=[]
for i in range(N):
    w=np.array(d['frames'][str(i)]['wr_r']);e=np.array(d['frames'][str(i)]['el_r']);HG.append((w+(w-e)/max(1,np.linalg.norm(w-e))*12)[:2])
HG=np.array(HG)
for g0,g1 in GP:
    t_=np.arange(g0+1,g1);e_=(t_-g0)/(g1-g0);e_=e_*e_*(3-2*e_)
    for q in(ang,lean):q[t_]=q[g0]+(q[g1]-q[g0])*e_
    HG[t_]=HG[g0]+(HG[g1]-HG[g0])*e_[:,None]
hp='scripts/flowhmr_prop_hints.json';raw=open(hp,encoding='utf-8').read();HJ=json.loads(raw);mk={};ln={}
for i in range(N):
    g=HG[i];t=math.radians(ang[i]);l=200*math.cos(math.radians(lean[i]))
    mk[str(i)]=[round(float(q),1) for q in(g[0],g[1],g[0]-math.cos(t)*l,g[1]-math.sin(t)*l)];ln[str(i)]=round(float(lean[i]),1)
HJ[s]={'_marks':mk,'_lean':ln};open(hp,'w',encoding='utf-8',newline='').write(json.dumps(HJ,ensure_ascii=False,indent=1)+('\n' if raw.endswith('\n') else ''))

if os.environ.get('DRAW'):  # 在合成影片上畫一支綠槍（洋紅槍口），讓顏色追蹤照指定角度走；DRAW＝槍長（像素）
    Lg=float(os.environ['DRAW']);pr=subprocess.Popen([shutil.which('ffmpeg'),'-y','-v','error','-f','rawvideo','-pix_fmt','bgr24','-s',f'{w0_}x{h0_}','-r','30','-i','-','-c:v','libx264','-crf','10','-pix_fmt','yuv420p',v],stdin=subprocess.PIPE)
    for i in range(N):
        g=V[F[i]].copy();c_=HG[i];t=math.radians(ang[i]);u=np.array([-math.cos(t),-math.sin(t)]);a=c_-u*Lg*.28;b=c_+u*Lg*.72;q=lambda z:tuple(int(round(x)) for x in z);cv2.line(g,q(a),q(b),(40,255,30),11);cv2.line(g,q(b-u*Lg*.08),q(b),(255,0,230),11);pr.stdin.write(g.tobytes())
    pr.stdin.close();assert pr.wait()==0;shutil.copyfile(v,f'target/flowhmr/videos/{s}.mp4');d['video_mtime']=os.path.getmtime(f'target/flowhmr/videos/{s}.mp4');json.dump(d,open(f'target/flowhmr/sam2d/{s}.json','w'))
