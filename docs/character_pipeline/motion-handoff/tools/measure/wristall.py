# 每格雙手手腕彎折／扭轉（同 flowhmr_weapon_check.py wrist()，但每格、左右手都算）：python -I wristall.py 片名前綴 片...
import json,math,sys
def qmul(a,b):
    ax,ay,az,aw=a;bx,by,bz,bw=b
    return (aw*bx+ax*bw+ay*bz-az*by,aw*by-ax*bz+ay*bw+az*bx,aw*bz+ax*by-ay*bx+az*bw,aw*bw-ax*bx-ay*by-az*bz)
def qinv(q):return(-q[0],-q[1],-q[2],q[3])
def qrot(q,v):
    p=qmul(qmul(q,(v[0],v[1],v[2],0.0)),qinv(q));return p[:3]
def wrist(bones,rest,hand):
    lower='lowerarm'+hand[-2:]
    cur=qmul(qinv(bones[lower]['q']),bones[hand]['q']);ref=qmul(qinv(rest[lower]['q']),rest[hand]['q'])
    d=qmul(qinv(ref),cur)
    if d[3]<0:d=tuple(-c for c in d)
    fore=[rest[hand]['p'][i]-rest[lower]['p'][i] for i in range(3)];axis=qrot(qinv(rest[hand]['q']),fore)
    n=math.sqrt(sum(c*c for c in axis)) or 1;axis=[c/n for c in axis];proj=sum(d[i]*axis[i] for i in range(3))
    tw=(axis[0]*proj,axis[1]*proj,axis[2]*proj,d[3]);tn=math.sqrt(sum(c*c for c in tw)) or 1;tw=tuple(c/tn for c in tw)
    twist=math.degrees(2*math.atan2(abs(proj),tw[3]*tn));sw=qmul(d,qinv(tw));bend=math.degrees(2*math.acos(min(1.0,abs(sw[3]))))
    return bend,(twist if twist<=180 else 360-twist)
pre=sys.argv[1]
for c in sys.argv[2:]:
    R=json.load(open(f'target/flowhmr/diag/{pre}{c}-{R_hero}/render.json' if False else f'target/flowhmr/diag/{pre}{c}/render.json',encoding='utf-8'))
    rest=R['diag_rest'];A=R['diag_armed'];o=[]
    for h,nm in (('hand_r','右'),('hand_l','左')):
        if h not in rest: o.append(nm+' 未量'); continue
        v=[(k,)+wrist(A[k]['bones'],rest,h) for k in sorted(A,key=int) if h in A[k]['bones']]
        b=max(v,key=lambda x:x[1]);t=max(v,key=lambda x:x[2]);ob=[k for k,x,y in v if x>60];ot=[k for k,x,y in v if y>80]
        o.append(f"{nm} 彎{b[1]:.0f}@{b[0]} 扭{t[2]:.0f}@{t[0]} 超彎{len(ob)}格 超扭{len(ot)}格")
    print(c,len(A),'格 |',' | '.join(o))
