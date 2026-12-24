"""沒有自訂骨鏈的英雄（本多、雜賀、阿市、阿松…）在正向運動學之後，還要把手腳拉到來源的伸展比例：全身反向運動學。

位置約束法：骨盆到手腳之間的骨頭當成剛體，四個末端當圖釘，關節當插銷，反覆修正。迭代次數、剛性、約束順序都照原本匯入用的設定，
因為這種解法的結果和順序有關。所有格一起算（每格互不相干），陣列第 0 維是格。
"""
import numpy as np

from rig import qinv, qmul, qnorm, qrot, to_global, to_local

GOALS = (('LeftLeg', 'foot_l'), ('LeftArm', 'hand_l'), ('RightLeg', 'foot_r'), ('RightArm', 'hand_r'))
ROT_STIFF = {'pelvis': 0.95, 'clavicle_l': 0.95, 'clavicle_r': 0.95, 'foot_l': 0.85, 'foot_r': 0.85}
BEND = {'calf_l': 90.0, 'calf_r': 90.0, 'lowerarm_l': 90.0, 'lowerarm_r': 90.0}  # 膝、肘是鉸鏈，只繞骨頭自己的 Z 軸；手腳被擠短時先往這個角度彎
SKIP = ('spine_03',)  # 胸口最上面那節不參與，鎖骨直接接 spine_02
ITERATIONS, SUB, RELAX, MAX_TURN, DEPTH = 20, 10, 1.3, np.radians(30.0), 2


def _intro_sort(items, key):
    """不穩定排序，同分的先後照原引擎的作法（決定約束順序）。"""
    a = list(items)
    less = lambda x, y: key(x) < key(y)
    stack = [(0, len(a) - 1)]
    while stack:
        lo, hi = stack.pop()
        while True:
            n = hi - lo + 1
            if n <= 8:
                while hi > lo:
                    m = lo
                    for i in range(lo + 1, hi + 1):
                        if less(a[m], a[i]):
                            m = i
                    a[m], a[hi] = a[hi], a[m]
                    hi -= 1
                break
            a[lo + n // 2], a[lo] = a[lo], a[lo + n // 2]
            i, j = lo, hi + 1
            while True:
                i += 1
                while i <= hi and not less(a[lo], a[i]):
                    i += 1
                j -= 1
                while j > lo and not less(a[j], a[lo]):
                    j -= 1
                if i > j:
                    break
                a[i], a[j] = a[j], a[i]
            a[lo], a[j] = a[j], a[lo]
            if j - 1 - lo >= hi - i:
                if lo + 1 < j:
                    stack.append((lo, j - 1))
                if hi > i:
                    lo = i
                    continue
            else:
                if hi > i:
                    stack.append((i, hi))
                if lo + 1 < j:
                    hi = j - 1
                    continue
            break
    return a


def euler_zyx(q):
    """四元數 → (pitch, yaw, roll) 度，Unreal 的 Rotator。"""
    x, y, z, w = np.moveaxis(q, -1, 0)
    s = z * x - w * y
    yaw = np.degrees(np.arctan2(2 * (w * z + x * y), 1 - 2 * (y * y + z * z)))
    pitch = np.degrees(np.arcsin(np.clip(2 * s, -1, 1)))
    roll = np.degrees(np.arctan2(-2 * (w * x + y * z), 1 - 2 * (x * x + y * y)))
    lo, hi = s < -0.4999995, s > 0.4999995
    wrap = lambda v: (v + 180) % 360 - 180
    pole = np.degrees(2 * np.arctan2(x, w))
    pitch = np.where(lo, -90.0, np.where(hi, 90.0, pitch))
    roll = np.where(lo, wrap(-yaw - pole), np.where(hi, wrap(yaw - pole), roll))
    return pitch, yaw, roll


def yaw_quat(deg):
    h = np.radians(deg) / 2
    return np.stack([0 * h, 0 * h, np.sin(h), np.cos(h)], -1)


def _between(a, b):
    """一批向量的最小旋轉 a → b。"""
    w = np.sqrt(np.sum(a * a, -1) * np.sum(b * b, -1)) + np.sum(a * b, -1)
    return qnorm(np.concatenate([np.cross(a, b), w[..., None]], -1))


class _Body:
    def __init__(self, bone, name, depth):
        self.bone, self.depth, self.stiff, self.bend = bone, depth, ROT_STIFF.get(name, 0.0), BEND.get(name, 0.0)
        self.kids, self.parent, self.effector = [], None, None
        self.sub = self.locked = False

    def turn(self, delta):
        """小角度轉動（四元數增量，w=0），每次最多 30 度。"""
        if self.locked or abs(self.stiff - 1) < 1e-8:
            return
        n = np.linalg.norm(delta, axis=-1, keepdims=True)
        delta = np.where(n > MAX_TURN, delta * (MAX_TURN / np.maximum(n, 1e-12)), delta)
        d4 = np.concatenate([delta, np.zeros_like(n)], -1)
        self.q = self.q + 0.5 * qmul(d4, self.q)

    def push(self, push, offset):
        self.turn(self.inv * (1 - self.stiff) * RELAX * np.cross(offset, push))

    def move(self, d):
        if not self.locked:
            self.p = self.p + d * RELAX


def goals(rt, sq, sp, gq, gp):
    """每個末端的目標：英雄四肢起點＋來源四肢目前的方向與伸展比例×英雄四肢長度；旋轉照來源末端的轉動量。"""
    out = []
    for chain, bone in GOALS:
        s, t = rt.sc[chain], rt.tc[chain]
        assert rt.dst.names[t[-1]].lower() == bone
        size = np.linalg.norm(rt.tq_p[t[0]] - rt.tq_p[t[-1]]) / np.linalg.norm(rt.sg[s[0]] - rt.sg[s[-1]])
        pos = gp[:, t[0]] + (sp[:, s[-1]] - sp[:, s[0]]) * size
        rot = qnorm(qmul(qmul(sq[:, s[-1]], qinv(rt.sq[s[-1]])), rt.tq[t[-1]]))
        out.append((t[-1], pos, rot))
    return out


def solve(rt, cq, cp, lq, lp):
    rig = rt.dst
    names = [n.lower() for n in rig.names]
    sq, sp = rt.source_pose(cq, cp)
    gq, gp = to_global(rig.parent, lq, lp)
    root_q, root_p = gq[:, 0].copy(), gp[:, 0].copy()
    ends = goals(rt, sq, sp, gq, gp)
    skip = {names.index(n) for n in SKIP if n in names}
    up = []
    for i in range(len(names)):
        p = rig.parent[i]
        while p in skip:
            p = rig.parent[p]
        up.append(p)
    top = names.index('pelvis')

    solved = set()
    for b, _, _ in ends:
        while b != top:
            solved.add(b)
            b = up[b]
    solved.add(top)
    # 剛體：每個末端的父骨往上到骨盆
    bodies, order = {}, []
    for b, _, _ in ends:
        while b != top:
            b = up[b]
            if b not in bodies:
                d, k = 0, b
                while k != top:
                    d, k = d + 1, up[k]
                bodies[b] = _Body(b, names[b], d)
                order.append(bodies[b])
    order = _intro_sort(order, lambda o: o.depth)[::-1]  # 末端在前
    for o in order:
        o.kids = [i for i in range(len(names)) if i in solved and up[i] == o.bone]
        o.parent = bodies.get(up[o.bone]) if o.bone != top else None
        c = gp[:, o.bone] + sum(gp[:, k] for k in o.kids)
        mass = sum(np.linalg.norm(gp[:, o.bone] - gp[:, k], axis=-1) for k in o.kids)
        o.inv = (1.0 / np.maximum(0.5, mass * 100.0))[:, None]
        o.p = c / (len(o.kids) + 1.0)
        o.q = o.q0 = gq[:, o.bone].copy()
        o.home = qrot(qinv(o.q), gp[:, o.bone] - o.p)
    n_kids = {b: sum(1 for i in solved if up[i] == b) for b in solved}

    # 圖釘
    pins = []
    for b, pos, rot in ends:
        body = bodies[up[b]]
        body.effector = b
        pins.append({'body': body, 'bone': b, 'goal': pos, 'rot': rot, 'at': qrot(qinv(body.q), gp[:, b] - body.p)})
    end_bones = {b for b, _, _ in ends}
    for pin in pins:  # 每個末端往上兩節是自己的小鏈，先單獨解
        pin['chain'], child, parent, depth = None, pin['bone'], up[pin['bone']], 1
        while parent >= 0 and parent in solved:
            if depth > DEPTH or n_kids[parent] > 1 or parent == top or parent in end_bones:
                pin['chain'] = bodies.get(child)
                break
            bodies[parent].sub = True
            depth, child, parent = depth + 1, parent, up[parent]
    joints = []
    for o in order:
        if o.parent:
            a, b = o.parent, o
            pin = gp[:, b.bone]
            joints.append((a, b, qrot(qinv(a.q), pin - a.p), qrot(qinv(b.q), pin - b.p)))

    # 鉸鏈軸：照模型參考姿勢的世界方向，跟著兩邊剛體各自的轉動量走
    axis = {b.bone: qrot(rig.gq[b.bone], np.array([0.0, 0.0, 1.0])) for _, b, _, _ in joints if b.bend}

    def hinge(a, b):
        za = qrot(qmul(a.q, qinv(a.q0)), axis[b.bone])
        zb = qrot(qmul(b.q, qinv(b.q0)), axis[b.bone])
        return za, zb

    def tighten(amount):
        for a, b, la, lb in reversed(joints):
            b.p = b.p - ((b.p + qrot(b.q, lb)) - (a.p + qrot(a.q, la))) * amount

    # 手腳被擠短時先往自然方向彎一點
    for pin in pins:
        c = pin['chain']
        if c is None:
            continue
        start = c.p  # 小鏈頭那個剛體的中心
        for q in pins:
            if q['body'] is c:
                start = q['goal']
        rest = np.linalg.norm((gp[:, c.effector] if c.effector is not None else c.p) - gp[:, pin['bone']], axis=-1)
        squash = np.clip((rest - np.linalg.norm(start - pin['goal'], axis=-1)) / np.maximum(rest, 1e-9), 0, 1)
        squash = np.sqrt(np.maximum(0.0, 1 - (squash - 1) ** 2))
        o = pin['body']
        while o is not None:
            if o.bend:
                now = qmul(qinv(o.parent.q), o.q) if o.parent else o.q
                ref = qmul(qinv(o.parent.q0), o.q0) if o.parent else o.q0
                _, yaw, _ = euler_zyx(qmul(now, qinv(ref)))
                want = o.bend * squash
                add = np.where((want > 1e-8) & (want > np.abs(yaw)), want - yaw, 0.0)
                o.q = qnorm(qmul(o.q, yaw_quat(add)))
            if o is c:
                break
            o = o.parent
    tighten(1.0)

    def sweep(k, total):
        for pin in pins:
            o = pin['body']
            arm = qrot(o.q, pin['at'])
            o.push(pin['goal'] - (o.p + arm), arm)
            o.p = o.p + (pin['goal'] - (o.p + qrot(o.q, pin['at']))) * RELAX
        for a, b, la, lb in joints:
            if a.locked and b.locked:
                continue
            ra, rb = qrot(a.q, la), qrot(b.q, lb)
            fix = ((b.p + rb) - (a.p + ra)) / (a.inv + b.inv)
            fa, fb = fix * a.inv, -fix * b.inv
            a.push(fa, ra)
            b.push(fb, rb)
            if b.bend:
                za, zb = hinge(a, b)
                off = np.cross(za, zb)
                a.turn(off * (1 - a.stiff))
                b.turn(-off * (1 - b.stiff))
            a.move(fa)
            b.move(fb)
            a.q, b.q = qnorm(a.q), qnorm(b.q)
        if k == total - 1:  # 最後一次把鉸鏈完全對正，從骨盆往末端
            for a, b, _, _ in reversed(joints):
                if b.bend and not b.locked:
                    za, zb = hinge(a, b)
                    b.q = qmul(_between(zb, za), b.q)
        tighten(min(1.0, (k + 1) / (total / 2.0)))

    for o in order:
        o.locked = not o.sub
    for k in range(SUB):
        sweep(k, SUB)
    for o in order:
        o.locked = False
    for k in range(ITERATIONS):
        sweep(k, ITERATIONS)

    # 寫回骨頭：有剛體的照剛體，末端照目標的旋轉，其餘跟著父骨
    iq, ip = gq.copy(), gp.copy()
    under = [False] * len(names)
    for i in range(len(names)):
        under[i] = i == top or (rig.parent[i] >= 0 and under[rig.parent[i]])
        if not under[i]:
            continue
        if i in bodies:
            o = bodies[i]
            gq[:, i], gp[:, i] = qnorm(o.q), o.p + qrot(o.q, o.home)
            continue
        p = up[i]
        inv = qinv(iq[:, p])
        gp[:, i] = gp[:, p] + qrot(gq[:, p], qrot(inv, ip[:, i] - ip[:, p]))
        gq[:, i] = qmul(gq[:, p], qmul(inv, iq[:, i]))
        for b, _, rot in ends:
            if b == i:
                gq[:, i] = rot
    gq[:, 0], gp[:, 0] = root_q, root_p
    lq, lp = to_local(rig.parent, gq, gp)
    return qnorm(lq), lp
