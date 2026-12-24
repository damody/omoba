"""二進位 FBX 的讀寫，只做骨架與動作（W15：英雄動作不經 Unreal 進 omfre）。

read(path) 回傳節點樹；Scene(path) 給出骨頭階層、綁定姿勢與每格的局部變換。
座標：檔案內是右手系；`to_left` 換成左手系（位移 (x,-y,z)、四元數 (-x,y,-z,w)），見 omfre/docs/spec/export-animation.md。
"""
import math
import struct
import zlib

import numpy as np

TICKS = 46186158000  # FBX 的時間單位：每秒格數


class Node:
    __slots__ = ('name', 'props', 'kids')

    def __init__(self, name, props=(), kids=()):
        self.name, self.props, self.kids = name, list(props), list(kids)

    def get(self, name):
        for k in self.kids:
            if k.name == name:
                return k
        return None

    def all(self, name):
        return [k for k in self.kids if k.name == name]


_ARR = {b'f': '<f4', b'd': '<f8', b'l': '<i8', b'i': '<i4', b'b': 'i1'}


def read(path):
    data = open(path, 'rb').read()
    assert data[:20] == b'Kaydara FBX Binary  ', f'不是二進位 FBX：{path}'
    version = struct.unpack_from('<I', data, 23)[0]
    wide = version >= 7500
    head, size = ('<QQQB', 25) if wide else ('<IIIB', 13)

    def prop(at):
        kind = data[at:at + 1]
        at += 1
        if kind == b'Y':
            return struct.unpack_from('<h', data, at)[0], at + 2
        if kind == b'C':
            return bool(data[at]), at + 1
        if kind == b'I':
            return struct.unpack_from('<i', data, at)[0], at + 4
        if kind == b'F':
            return struct.unpack_from('<f', data, at)[0], at + 4
        if kind == b'D':
            return struct.unpack_from('<d', data, at)[0], at + 8
        if kind == b'L':
            return struct.unpack_from('<q', data, at)[0], at + 8
        if kind in (b'S', b'R'):
            n = struct.unpack_from('<I', data, at)[0]
            raw = data[at + 4:at + 4 + n]
            return (raw.decode('utf-8', 'replace') if kind == b'S' else raw), at + 4 + n
        count, enc, n = struct.unpack_from('<III', data, at)
        raw = data[at + 12:at + 12 + n]
        if enc:
            raw = zlib.decompress(raw)
        return np.frombuffer(raw, dtype=_ARR[kind], count=count), at + 12 + n

    def node(at):
        end, count, _, n = struct.unpack_from(head, data, at)
        if end == 0:
            return None, at + size
        name = data[at + size:at + size + n].decode()
        at += size + n
        props = []
        for _ in range(count):
            v, at = prop(at)
            props.append(v)
        kids = []
        while at < end:
            k, at = node(at)
            if k is None:
                break
            kids.append(k)
        return Node(name, props, kids), end

    top, at = Node('', [], []), 27
    while at < len(data):
        k, at = node(at)
        if k is None:
            break
        top.kids.append(k)
    return top


def _prop_bytes(v):
    if isinstance(v, np.ndarray):
        kind = {'<f4': b'f', '<f8': b'd', '<i8': b'l', '<i4': b'i', '|i1': b'b'}[v.dtype.str]
        raw = v.tobytes()
        return kind + struct.pack('<III', len(v), 0, len(raw)) + raw
    if isinstance(v, (bool, np.bool_)):
        return b'C' + bytes([v])
    if isinstance(v, bytes):
        return b'R' + struct.pack('<I', len(v)) + v
    if isinstance(v, str):
        raw = v.encode('utf-8')
        return b'S' + struct.pack('<I', len(raw)) + raw
    if isinstance(v, float):
        return b'D' + struct.pack('<d', v)
    return b'I' + struct.pack('<i', v) if -2 ** 31 <= v < 2 ** 31 else b'L' + struct.pack('<q', v)


# 物件編號與時間一律寫成 64 位元（讀取端照型別收）。
_WIDE = {'Model', 'NodeAttribute', 'AnimationStack', 'AnimationLayer', 'AnimationCurveNode', 'AnimationCurve', 'Document', 'RootNode', 'C',
         'LocalTime', 'ReferenceTime'}


def write(path, top, version=7700):
    out = bytearray(b'Kaydara FBX Binary  \x00\x1a\x00' + struct.pack('<I', version))
    null = b'\0' * 25

    def node(n):
        at = len(out)
        out.extend(null)
        out.extend(n.name.encode())
        start = len(out)
        for i, v in enumerate(n.props):
            whole = isinstance(v, int) and not isinstance(v, bool)
            time = n.name == 'P' and i >= 4 and n.props[1] == 'KTime'
            out.extend(b'L' + struct.pack('<q', v) if whole and (n.name in _WIDE or time) else _prop_bytes(v))
        size = len(out) - start
        if n.kids or not n.props:
            for k in n.kids:
                node(k)
            out.extend(null)
        name = n.name.encode()
        out[at:at + 25] = struct.pack('<QQQB', len(out), len(n.props), size, len(name))
    for k in top.kids:
        node(k)
    out.extend(null)
    out.extend(bytes([0xfa, 0xbc, 0xab, 0x09, 0xd0, 0xc8, 0xd4, 0x66, 0xb1, 0x76, 0xfb, 0x83, 0x1c, 0xf7, 0x26, 0x7e]))
    out.extend(b'\0' * (4 + (-(len(out) + 4) % 16)))
    out.extend(struct.pack('<I', version) + b'\0' * 120 + bytes([0xf8, 0x5a, 0x8c, 0x6a, 0xde, 0xf5, 0xd9, 0x7e, 0xec, 0xe9, 0x0c, 0xe3, 0x75, 0x8f, 0x29, 0x0b]))
    with open(path, 'wb') as f:
        f.write(out)


def mat_euler(m):
    """euler_mat(order=0) 的反向：[格, 3, 3] → 每格 XYZ 角度（度），相鄰格取最近的那一組。"""
    y = np.arcsin(np.clip(-m[:, 2, 0], -1, 1))
    x = np.arctan2(m[:, 2, 1], m[:, 2, 2])
    z = np.arctan2(m[:, 1, 0], m[:, 0, 0])
    e = np.degrees(np.stack([x, y, z], -1))
    for k in range(1, len(e)):
        two = np.stack([e[k], [e[k, 0] + 180, 180 - e[k, 1], e[k, 2] + 180]])
        two = two - 360 * np.round((two - e[k - 1]) / 360)
        e[k] = two[np.abs(two - e[k - 1]).sum(1).argmin()]
    return e


def euler_mat(deg, order=0):
    """FBX 的旋轉順序 0＝XYZ（先 X 後 Z），回傳欄向量用的 3×3。支援一整串格。"""
    r = np.radians(np.asarray(deg, dtype=float))
    c, s = np.cos(r), np.sin(r)
    o, z = np.ones(r.shape[:-1]), np.zeros(r.shape[:-1])

    def m(rows):
        return np.stack([np.stack(row, -1) for row in rows], -2)
    ax = [m([[o, z, z], [z, c[..., 0], -s[..., 0]], [z, s[..., 0], c[..., 0]]]),
          m([[c[..., 1], z, s[..., 1]], [z, o, z], [-s[..., 1], z, c[..., 1]]]),
          m([[c[..., 2], -s[..., 2], z], [s[..., 2], c[..., 2], z], [z, z, o]])]
    a, b, d = [(0, 1, 2), (0, 2, 1), (1, 2, 0), (1, 0, 2), (2, 0, 1), (2, 1, 0)][order]
    return ax[d] @ ax[b] @ ax[a]


def _props70(node):
    out = {}
    p = node.get('Properties70') if node else None
    for row in (p.kids if p else ()):
        out[row.props[0]] = row.props[4:]
    return out


class Scene:
    """骨頭階層。bones：[(名稱, 父索引)]，父在前；rest／bind 是 4×4 全域矩陣（檔案座標，未換手）。"""

    def __init__(self, path):
        top = self.top = read(path)
        self.settings = {k: (v[0] if len(v) == 1 else v) for k, v in _props70(top.get('GlobalSettings')).items()}
        objects = top.get('Objects')
        self.by_id = {n.props[0]: n for n in objects.kids if n.props}
        self.links, self.children = {}, {}
        for c in top.get('Connections').kids:
            kind, src, dst = c.props[0], c.props[1], c.props[2]
            tag = c.props[3] if kind == 'OP' else None
            self.links.setdefault(src, []).append((dst, tag))
            self.children.setdefault(dst, []).append((src, tag))
        self.models = {i: n for i, n in self.by_id.items() if n.name == 'Model'}
        self.info = {}
        for i, n in self.models.items():
            p = _props70(n)
            v = lambda k, d: np.array(p.get(k, d)[:3], dtype=float)
            self.info[i] = {'name': n.props[1].split('\0')[0], 'type': n.props[2], 't': v('Lcl Translation', (0, 0, 0)),
                            'r': v('Lcl Rotation', (0, 0, 0)), 's': v('Lcl Scaling', (1, 1, 1)), 'pre': v('PreRotation', (0, 0, 0)),
                            'post': v('PostRotation', (0, 0, 0)), 'order': int(p.get('RotationOrder', [0])[0])}
        self.parent = {}
        for i in self.models:
            self.parent[i] = next((d for d, t in self.links.get(i, ()) if t is None and (d in self.models or d == 0)), 0)

    def local(self, i, t=None, r=None, s=None):
        d = self.info[i]
        t = d['t'] if t is None else t
        r = d['r'] if r is None else r
        s = d['s'] if s is None else s
        m = np.zeros(np.shape(t)[:-1] + (4, 4))
        rot = euler_mat(d['pre']) @ euler_mat(r, d['order']) @ np.linalg.inv(euler_mat(d['post']))
        m[..., :3, :3] = rot * np.asarray(s)[..., None, :]
        m[..., :3, 3] = t
        m[..., 3, 3] = 1
        return m

    def order(self):
        """節點順序＝檔內階層的深度優先（Unreal 匯入骨頭的順序）。"""
        kids = {}
        for p in [0] + list(self.models):
            kids[p] = [c for c, t in self.children.get(p, ()) if t is None and c in self.models]
        out = []

        def walk(i):
            out.append(i)
            for c in kids[i]:
                walk(c)
        for c in kids[0]:
            walk(c)
        return out

    def rest(self):
        g = {}
        for i in self.order():
            p = self.parent[i]
            g[i] = (g[p] if p in g else np.eye(4)) @ self.local(i)
        return g

    def clusters(self):
        """蒙皮的綁定矩陣：骨頭 id → TransformLink（全域）。"""
        out = {}
        for i, n in self.by_id.items():
            if n.name == 'Deformer' and n.props[2] == 'Cluster' and n.get('TransformLink'):
                bone = next((c for c, t in self.children.get(i, ()) if c in self.models), None)
                if bone is not None and bone not in out:
                    out[bone] = np.array(n.get('TransformLink').props[0], dtype=float).reshape(4, 4).T
        return out

    def stacks(self):
        return [(i, n.props[1].split('\0')[0]) for i, n in self.by_id.items() if n.name == 'AnimationStack']

    def curves(self, stack=None):
        """{骨頭 id: {'t'|'r'|'s': [(時間, 值) ×3]}}"""
        stack = self.stacks()[0][0] if stack is None else stack
        layer = next(c for c, _ in self.children[stack] if self.by_id[c].name == 'AnimationLayer')
        out = {}
        for cn, _ in self.children.get(layer, ()):
            if self.by_id[cn].name != 'AnimationCurveNode':
                continue
            for dst, tag in self.links.get(cn, ()):
                key = {'Lcl Translation': 't', 'Lcl Rotation': 'r', 'Lcl Scaling': 's'}.get(tag)
                if dst in self.models and key:
                    row = [None] * 3
                    for cv, axis in self.children.get(cn, ()):
                        k = {'d|X': 0, 'd|Y': 1, 'd|Z': 2}.get(axis)
                        if k is not None:
                            c = self.by_id[cv]
                            row[k] = (np.asarray(c.get('KeyTime').props[0], dtype=np.int64),
                                      np.asarray(c.get('KeyValueFloat').props[0], dtype=float))
                    out.setdefault(dst, {})[key] = row
        return out

    def sample(self, times, stack=None):
        """每個節點在 times（FBX 時間）的局部 4×4：{id: [格, 4, 4]}。鍵都在格上，之間線性內插。"""
        curves, out = self.curves(stack), {}
        for i in self.models:
            d, c, v = self.info[i], curves.get(i, {}), {}
            for key in 'trs':
                v[key] = np.repeat(d[key][None], len(times), 0)
                for a, kv in enumerate(c.get(key, (None,) * 3)):
                    if kv is not None:
                        v[key][:, a] = np.interp(times, kv[0], kv[1])
            out[i] = self.local(i, v['t'], v['r'], v['s'])
        return out
