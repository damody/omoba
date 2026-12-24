# 自動量刀：blade.py 片名 → 每格 30fps 的仰角（0＝畫面左、90＝上）與投影長度，存 json；畫核對圖
import cv2,json,sys,math,numpy as np
n='Fh_DateMasamune_'+sys.argv[1];c=cv2.VideoCapture(f'third_party/flowhmr/output/{n}/{n}_30fps.mp4');V=[]
while 1:
    k,f=c.read()
    if not k:break
    V.append(f)
S=json.load(open(f'target/flowhmr/sam2d/{n}.json'))['frames'];bg=np.median(np.array([cv2.GaussianBlur(v,(3,3),0) for v in V[::7]]),0).astype(np.float32)
AN=np.arange(0,360,2);RR=np.arange(26,190);N=len(V);C=np.zeros((N,len(AN)));E=np.zeros((N,len(AN)));H=[]
for i in range(N):
    g=cv2.cvtColor(V[i],cv2.COLOR_BGR2GRAY).astype(np.float32);b0=cv2.GaussianBlur(g,(0,0),9);K=cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(17,17));d=np.clip((cv2.morphologyEx(g,cv2.MORPH_CLOSE,K)-g)/45,0,1);thick=cv2.morphologyEx((g<150).astype(np.uint8),cv2.MORPH_OPEN,cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(13,13)));d[cv2.dilate(thick,np.ones((5,5),np.uint8))>0]*=.15;d=cv2.dilate(d,np.ones((3,3),np.uint8))
    s=S[str(i)];w=np.array(s['wr_r'][:2],float);e=np.array(s['el_r'][:2],float);u=(w-e)/max(1,np.linalg.norm(w-e));h=w+u*10;H.append(h)
    bk=math.degrees(math.atan2(-(e-w)[1]*1.0,-(e-w)[0]))
    bk=math.degrees(math.atan2(w[1]-e[1],w[0]-e[0]))
    for a,t in enumerate(AN):
        q=math.radians(t);x=h[0]-np.cos(q)*RR;y=h[1]-np.sin(q)*RR;p=cv2.remap(d,x.astype(np.float32)[None],y.astype(np.float32)[None],cv2.INTER_LINEAR,borderValue=0)[0]
        ok=p>.25;run=0;miss=0
        for z in ok:
            if z:run+=1+miss;miss=0
            else:
                miss+=1
                if miss>6:break
        E[i,a]=run+26 if run>6 else 0;C[i,a]=run-(120 if abs((t-bk+180)%360-180)<28 else 0)
    L=E[i].max()
# Viterbi：角度連續（每格最多轉 60 度，轉越多扣越多）
D=np.zeros_like(C);B=np.zeros(C.shape,int);df=np.abs((AN[:,None]-AN[None]+180)%360-180);pen=np.minimum(df*.35,60);D[0]=C[0]-np.minimum(np.abs((AN-38+180)%360-180)*1.0,90)
for i in range(1,N):
    m=D[i-1][None]-pen;B[i]=m.argmax(1);D[i]=C[i]+m.max(1)
p=[int(D[-1].argmax())]
for i in range(N-1,0,-1):p.append(int(B[i][p[-1]]))
p=p[::-1];ang=np.unwrap(np.radians(AN[p]));ang=np.degrees(ang);ln=np.array([E[i,p[i]] for i in range(N)])
json.dump(dict(ang=ang.round(1).tolist(),len=ln.round(1).tolist(),hand=np.array(H).round(1).tolist()),open(f'{"/".join(sys.argv[0].split("/")[:-1])}/blade_{sys.argv[1]}.json','w'))
st=max(1,N//90);o=[]
for i in range(0,N,st):
    g=V[i].copy();q=math.radians(ang[i]);h=H[i];cv2.line(g,tuple(int(v) for v in h),(int(h[0]-math.cos(q)*max(30,ln[i])),int(h[1]-math.sin(q)*max(30,ln[i]))),(0,0,255),2);hh,ww=g.shape[:2];x0=int(ww*.18);g=cv2.resize(g[:,x0:x0+int(ww*.64)],(230,202));cv2.putText(g,f'{i} {ang[i]:.0f} {ln[i]:.0f}',(3,14),0,.42,(255,0,0),1);o.append(g)
while len(o)%15:o.append(o[0]*0)
cv2.imwrite(f'{"/".join(sys.argv[0].split("/")[:-1])}/bl_{sys.argv[1]}.jpg',np.vstack([np.hstack(o[i:i+15]) for i in range(0,len(o),15)]));print(sys.argv[1],N,'最長',ln.max())
