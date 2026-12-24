# 騎手右前臂＋刀 vs 馬：每格把線段取點，算在馬身裡的點數與到馬的最近距離（單位：身高＝100）。hit.py 片名 馬npz
import json,sys,math,numpy as np
from scipy.spatial import cKDTree
d=json.load(open(f'target/flowhmr/diag/Fh_DateRider_{sys.argv[1]}-date_masamune/render.json',encoding='utf-8'))['diag_armed'];z=np.load(sys.argv[2]);T=z['t'];U=109.2;bad=0
def inside(q,v):   # 往右（-x）射線數交點
    a,b,c=v[T[:,0]][:,1:],v[T[:,1]][:,1:],v[T[:,2]][:,1:];s=lambda p,r:(p[:,0]-q[1])*(r[:,1]-q[2])-(r[:,0]-q[1])*(p[:,1]-q[2]);w0,w1,w2=s(b,c),s(c,a),s(a,b)
    m=((w0>0)&(w1>0)&(w2>0))|((w0<0)&(w1<0)&(w2<0));w=w0+w1+w2;x=(w0*v[T[:,0],0]+w1*v[T[:,1],0]+w2*v[T[:,2],0])[m]/w[m];return (x<q[0]).sum()%2==1
for k in range(len(z['v'])):
    if str(k) not in d:break
    v=z['v'][k]*U;D=d[str(k)];P=lambda n:np.array([float(x) for x in (D['bones'][n]['p'] if n in D['bones'] else D[n])]);p=P('pelvis')
    r=lambda q:np.array([q[1]-p[1],(q[0]-p[0]),q[2]-p[2]+7.3]) # 前＝-y
    e,h=r(P('lowerarm_r')),r(P('hand_r'));w=sorted((r(P('min_x')),r(P('max_x'))),key=lambda q:np.linalg.norm(q-h));S=np.vstack([e+(h-e)*t for t in np.linspace(0,1,6)]+[h+(w[1]-h)*t for t in np.linspace(.1,1,12)])
    I=[inside(q,v) for q in S];m=cKDTree(v).query(S)[0].min();s=(r(P('upperarm_l'))+r(P('upperarm_r')))/2;bad+=any(I)
    print(k,'手臂在馬裡',sum(I[:6]),'刀在馬裡',sum(I[6:]),'最近 %.1f'%m,'手',h.round().astype(int),'刀尖',w[1].round().astype(int),'出刀角 %.0f'%math.degrees(math.atan2(h[0]-s[0],-(h[1]-s[1]))))
print('穿馬格數',bad)
