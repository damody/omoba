# 副手前臂軸與槍桿夾角（巡檢 12-19 新量法）：python -I offhand.py <hero> <命中格> <片>...
# 槍桿方向取兩手腕連線（右→左）；前臂軸 lowerarm_l→hand_l。全程 35～145°、命中±3 格 45～135°；相鄰格前臂自轉變化 ≤35°。
import json,math,sys
def qmul(a,b):
    ax,ay,az,aw=a;bx,by,bz,bw=b
    return (aw*bx+ax*bw+ay*bz-az*by,aw*by-ax*bz+ay*bw+az*bx,aw*bz+ax*by-ay*bx+az*bw,aw*bw-ax*bx-ay*by-az*bz)
def qinv(q):return(-q[0],-q[1],-q[2],q[3])
def qrot(q,v):return qmul(qmul(q,(v[0],v[1],v[2],0.0)),qinv(q))[:3]
sub=lambda a,b:[a[i]-b[i] for i in range(3)];dot=lambda a,b:sum(a[i]*b[i] for i in range(3))
def nrm(v):n=math.sqrt(dot(v,v)) or 1;return [c/n for c in v]
hero,hit=sys.argv[1],int(sys.argv[2])
for c in sys.argv[3:]:
    A=json.load(open(f'target/flowhmr/diag/{c}-{hero}/render.json',encoding='utf-8'))['diag_armed'];ks=sorted(A,key=int)
    ang=[];rolls=[];prev=None
    for k in ks:
        b=A[k]['bones'];fa=nrm(sub(b['hand_l']['p'],b['lowerarm_l']['p']));sh=nrm(sub(b['hand_l']['p'],b['hand_r']['p']))
        ang.append(math.degrees(math.acos(max(-1,min(1,dot(fa,sh))))))
        q=b['lowerarm_l']['q']
        if prev is not None:
            d=qmul(qinv(prev),q);ax=qrot(qinv(prev),fa)  # forearm axis in prev frame
            proj=dot(d[:3],ax);tw=abs(math.degrees(2*math.atan2(abs(proj),abs(d[3]))))
            rolls.append(tw if tw<=180 else 360-tw)
        prev=q
    w=[a for i,a in enumerate(ang) if abs(i-hit)<=3]
    bad_all=[i for i,a in enumerate(ang) if a<35 or a>145];bad_hit=[i for i,a in enumerate(ang) if abs(i-hit)<=3 and (a<45 or a>135)];bad_roll=[i+1 for i,r in enumerate(rolls) if r>35]
    ok=not(bad_all or bad_hit or bad_roll)
    print(f"{c}: 全程 {min(ang):.0f}～{max(ang):.0f}°  命中±3 {min(w):.0f}～{max(w):.0f}°  相鄰自轉最大 {max(rolls):.0f}°  {'過' if ok else '不過'}"+(f" 全程超 {bad_all}" if bad_all else '')+(f" 命中窗超 {bad_hit}" if bad_hit else '')+(f" 翻手 {bad_roll}" if bad_roll else ''))
