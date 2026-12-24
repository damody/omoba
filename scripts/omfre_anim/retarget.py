"""共用骨架 → 英雄骨架：骨盆位移照身高比例，其餘只做正向運動學，父帶子。

和正式匯入（OmCharacterRetargetCommandlet）同一套設定：兩邊骨鏈同名對應、來源參考姿勢先轉到英雄的正面（90 度倍數）、
英雄參考姿勢逐骨對齊來源骨鏈的方向、沿骨鏈長度內插旋轉、位移不帶。沒有自訂骨鏈的英雄另外還有全身反向運動學，見 fbik.py。
"""
import numpy as np

from rig import facing, qbetween, qinv, qlerp, qmul, qnorm, qrot, to_global, to_local

_F = ('Thumb', 'Index', 'Middle', 'Ring', 'Pinky')


def library_chains(last='spine_03', neck='neck_01'):
    """共用骨架（root／pelvis／spine_01～03…）的骨鏈。"""
    c = [('Spine', 'spine_01', last), ('Neck', 'neck_01', neck), ('Head', 'head', 'head')]
    for side, s in (('Left', '_l'), ('Right', '_r')):
        c += [(side + 'Leg', 'thigh' + s, 'foot' + s), (side + 'Foot', 'ball' + s, 'ball' + s),
              (side + 'Clavicle', 'clavicle' + s, 'clavicle' + s), (side + 'Arm', 'upperarm' + s, 'hand' + s)]
        c += [(side + f, f'{f.lower()}_01{s}', f'{f.lower()}_03{s}') for f in _F]
    return [{'name': n, 'start': a, 'end': b} for n, a, b in c]


def _find(rig, name):
    if name in rig.index:
        return rig.index[name]
    return next(i for i, n in enumerate(rig.names) if n.lower() == name.lower())


def resolve(rig, chains):
    out = {}
    for c in chains:
        i, first = _find(rig, c['end']), _find(rig, c['start'])
        bones = [i]
        while i != first:
            i = rig.parent[i]
            assert i >= 0, f"骨鏈 {c['name']}：{c['end']} 不在 {c['start']} 底下"
            bones.append(i)
        out[c['name']] = bones[::-1]
    return out


def params(bones, gp):
    if len(bones) == 1:
        return np.array([1.0])
    d = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(gp[bones], axis=0), axis=-1))])
    return (d.astype(np.float32) / np.float32(max(d[-1], 1e-4))).astype(float)


def at_param(par, x, q, p):
    """骨鏈上某個比例位置的變換；q、p 的骨頭軸是倒數第二維。"""
    if len(par) == 1 or x < 1e-4:
        return q[..., 0, :], p[..., 0, :]
    if x > 1 - 1e-4:
        return q[..., -1, :], p[..., -1, :]
    k = int(np.argmax(par > x))
    if k == 0:
        return q[..., -1, :], p[..., -1, :]
    t = (x - par[k - 1]) / (par[k] - par[k - 1])
    return qnorm(qlerp(q[..., k - 1, :], q[..., k, :], t)), p[..., k - 1, :] * (1 - t) + p[..., k, :] * t


def turn_deg(src, dst):
    a, b = facing(src), facing(dst)
    if a is None or b is None:
        return 0
    t = int(round(((b - a + 180) % 360 - 180) / 90.0)) * 90
    return 180 if t == -180 else t


class Retargeter:
    def __init__(self, src, dst, chains, src_chains=None, pelvis='pelvis'):
        self.src, self.dst = src, dst
        self.turn = turn_deg(src, dst)
        h = np.radians(self.turn) / 2
        self.yaw = np.array([0, 0, np.sin(h), np.cos(h)])
        self.sc, self.tc = resolve(src, src_chains or library_chains()), resolve(dst, chains)
        self.names = [c['name'] for c in chains if c['name'] in self.sc]
        self.sp, self.tp = _find(src, pelvis), _find(dst, pelvis)
        # 來源參考姿勢：root 在原地轉到英雄的正面（只轉、不繞原點移動 root）
        lq, lp = src.lq.copy(), src.lp.copy()
        lq[0] = qmul(self.yaw, lq[0])
        self.sq, self.sg = to_global(src.parent, lq, lp)
        self.spar = {n: params(b, self.sg) for n, b in self.sc.items()}
        self.tpar = {n: params(b, dst.gp) for n, b in self.tc.items()}
        self._align()
        mapped = {b for n in self.names for b in self.tc[n]}
        self.free = [i for i in range(len(dst.names)) if i not in mapped and i != self.tp and self._under(i, mapped)]
        self.mid = {n: self._between(self.tc[n][0], mapped) for n in self.names}
        self.order = sorted(self.names, key=lambda n: self.tc[n][0])
        self.scale = self.tq_p[self.tp][2] / self.sg[self.sp][2]

    def _under(self, i, mapped):
        i = self.dst.parent[i]
        while i >= 0:
            if i in mapped:
                return True
            i = self.dst.parent[i]
        return False

    def _between(self, i, mapped):
        out, i = [], self.dst.parent[i]
        while i >= 0 and i != self.tp and i not in mapped:
            out.append(i)
            i = self.dst.parent[i]
        return out[::-1]

    def _tangent(self, bones, par, x, g, q):
        if x + 0.1 >= 1.0:
            return None
        a, b = (at_param(par, v, q[bones], g[bones])[1] for v in (x, x + 0.1))
        n = np.linalg.norm(b - a)
        return (b - a) / n if n > 1e-4 else None  # 來源只有一根骨頭的骨鏈（脖子）沒有方向：不轉

    def _align(self):
        """英雄參考姿勢從 root 到末端逐骨轉向，讓骨鏈切線和來源一致；骨盆用脊椎整條的方向。"""
        dst, lq = self.dst, self.dst.lq.copy()
        gq, gp = to_global(dst.parent, lq, dst.lp)
        owner = {}
        for n in self.names:
            for k, b in enumerate(self.tc[n]):
                owner.setdefault(b, (n, k))
        for i in range(len(dst.names)):
            if i == self.tp:
                s, t = self.sc['Spine'], self.tc['Spine']
                a, b = gp[t[-1]] - gp[t[0]], self.sg[s[-1]] - self.sg[s[0]]
            elif i in owner:
                n, k = owner[i]
                x = self.tpar[n][k]
                a = self._tangent(self.tc[n], self.tpar[n], x, gp, gq)
                b = self._tangent(self.sc[n], self.spar[n], x, self.sg, self.sq)
                if a is None or b is None:
                    continue
            else:
                continue
            new = qmul(qbetween(a, b), gq[i])
            p = dst.parent[i]
            lq[i] = qnorm(qmul(qinv(gq[p]), new) if p >= 0 else new)
            gq, gp = to_global(dst.parent, lq, dst.lp)
        self.tl, self.tq, self.tq_p = lq, gq, gp

    def source_pose(self, cq, cp):
        """動作（第 0 格 root 已對到參考姿勢）整個繞原點轉到英雄的正面。"""
        return qmul(self.yaw, cq), qrot(self.yaw, cp)

    def run(self, cq, cp):
        """cq、cp：來源每格全域姿勢。回傳英雄每格的局部四元數與位移。"""
        dst, src, T = self.dst, self.src, len(cq)
        sq, sp = self.source_pose(cq, cp)
        slq, slp = to_local(src.parent, sq, sp)
        gq, gp = np.repeat(self.tq[None], T, 0), np.repeat(self.tq_p[None], T, 0)
        rl, rp = to_local(dst.parent, self.tq, self.tq_p)
        # 骨盆
        gq[:, self.tp] = qmul(qmul(sq[:, self.sp], qinv(self.sq[self.sp])), self.tq[self.tp])
        gp[:, self.tp] = sp[:, self.sp] * self.scale
        for i in range(self.tp + 1, len(dst.names)):  # 骨盆以下跟著走
            p = dst.parent[i]
            if p >= self.tp:
                gq[:, i], gp[:, i] = qmul(gq[:, p], rl[i]), gp[:, p] + qrot(gq[:, p], rp[i])

        def follow(i):
            p = dst.parent[i]
            gq[:, i], gp[:, i] = qmul(gq[:, p], rl[i]), gp[:, p] + qrot(gq[:, p], rp[i])
        for n in self.order:
            for i in self.mid[n]:
                follow(i)
            sb, tb = self.sc[n], self.tc[n]
            sa, ta = src.parent[sb[0]], dst.parent[tb[0]]
            # 來源骨鏈的起點換到英雄目前的父骨底下（保留參考姿勢的相對關係）
            dq = qmul(gq[:, ta], qmul(qinv(self.tq[ta]), self.sq[sa]))
            dp = gp[:, ta] + qrot(gq[:, ta], qrot(qinv(self.tq[ta]), self.sg[sa] - self.tq_p[ta]))
            hq, hp = np.empty((T, len(sb), 4)), np.empty((T, len(sb), 3))
            for k, b in enumerate(sb):
                a, o = (dq, dp) if k == 0 else (hq[:, k - 1], hp[:, k - 1])
                hq[:, k], hp[:, k] = qmul(a, slq[:, b]), o + qrot(a, slp[:, b])
            for k, b in enumerate(tb):
                x = self.tpar[n][k]
                now, _ = at_param(self.spar[n], x, hq, hp)
                ref, _ = at_param(self.spar[n], x, self.sq[sb], self.sg[sb])
                p = dst.parent[b]
                gq[:, b] = qnorm(qmul(qmul(now, qinv(ref)), self.tq[b]))
                gp[:, b] = gp[:, p] + qrot(gq[:, p], rp[b])
        for i in self.free:
            follow(i)
        # root：來源 root 的轉動與位移（位移照身高比例）
        gq[:, 0] = qmul(qmul(sq[:, 0], qinv(self.sq[0])), self.tq[0])
        gp[:, 0] = self.sg[0] + (sp[:, 0] - self.sg[0]) * self.scale
        lq, lp = to_local(dst.parent, gq, gp)
        return qnorm(lq), lp
