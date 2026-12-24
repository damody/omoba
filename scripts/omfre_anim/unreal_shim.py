"""讓 scripts/flowhmr_ue_retarget.py 的武器對準、雙手握柄不開 Unreal 也能跑：只提供它讀寫姿勢用到的那一小部分介面。

演算法本身一行都不複製；這裡只有向量、四元數、旋轉角的型別，和「讀某一格某根骨頭／寫回整條軌」。
座標與慣例照 Unreal：左手、Z 朝上、公分，Rotator 是 pitch／yaw／roll 度。
"""
import math
import sys
import types

import numpy as np

from rig import qmul, qnorm, qlerp, qinv, qrot, to_global


class Vector:
    __slots__ = ('x', 'y', 'z')

    def __init__(self, x=0.0, y=0.0, z=0.0):
        self.x, self.y, self.z = float(x), float(y), float(z)

    def __sub__(self, o):
        return Vector(self.x - o.x, self.y - o.y, self.z - o.z)

    def __add__(self, o):
        return Vector(self.x + o.x, self.y + o.y, self.z + o.z)


class Quat:
    __slots__ = ('x', 'y', 'z', 'w')

    def __init__(self, x=0.0, y=0.0, z=0.0, w=1.0):
        self.x, self.y, self.z, self.w = float(x), float(y), float(z), float(w)

    def tup(self):
        return (self.x, self.y, self.z, self.w)

    def __mul__(self, o):
        return Quat(*qmul(self.tup(), o.tup()))

    def inversed(self):
        return Quat(-self.x, -self.y, -self.z, self.w)


class Rotator:
    def __init__(self, roll=0.0, pitch=0.0, yaw=0.0):
        self.roll, self.pitch, self.yaw = roll, pitch, yaw

    def quaternion(self):
        p, y, r = (math.radians(v) / 2 for v in (self.pitch, self.yaw, self.roll))
        sp, cp, sy, cy, sr, cr = math.sin(p), math.cos(p), math.sin(y), math.cos(y), math.sin(r), math.cos(r)
        return Quat(cr * sp * sy - sr * cp * cy, -cr * sp * cy - sr * cp * sy, cr * cp * sy - sr * sp * cy, cr * cp * cy + sr * sp * sy)


class _Transform:
    __slots__ = ('translation', 'rotation', 'scale3d')

    def __init__(self, q, p):
        self.translation, self.rotation, self.scale3d = Vector(*p), Quat(*q), Vector(1, 1, 1)


class Pose:
    def __init__(self, rig, lq, lp):
        self.rig, self.lq, self.lp = rig, lq, lp
        self.gq, self.gp = to_global(rig.parent, lq, lp)
        self.at = {n.lower(): i for i, n in enumerate(rig.names)}


class Anim:
    """一支動作；set_bone_track_keys 直接改 lq／lp。"""

    def __init__(self, rig, lq, lp, fps=30.0, name='clip'):
        self.rig, self.lq, self.lp, self.fps, self.name = rig, np.array(lq), np.array(lp), fps, name

    def get_play_length(self):
        return (len(self.lq) - 1) / self.fps

    def get_path_name(self):
        return self.name

    def get_editor_property(self, key):
        return {'skeleton': self.rig, 'controller': self}[key]

    def open_bracket(self, *_):
        pass

    close_bracket = open_bracket

    def set_bone_track_keys(self, name, pos, rot, scl, _transact):
        i = next(k for k, n in enumerate(self.rig.names) if n.lower() == name.lower())
        if not len(pos) == len(rot) == len(scl) == len(self.lq):
            return False
        self.lq[:, i] = qnorm(np.array([q.tup() for q in rot]))
        self.lp[:, i] = [(v.x, v.y, v.z) for v in pos]
        return True

    def pose(self, frame):
        frame = min(max(frame, 0.0), len(self.lq) - 1)
        k = int(math.floor(frame + 1e-3))
        t = frame - k
        if t < 1e-3 or k + 1 >= len(self.lq):
            return Pose(self.rig, self.lq[k], self.lp[k])
        return Pose(self.rig, qnorm(qlerp(self.lq[k], self.lq[k + 1], t)), self.lp[k] * (1 - t) + self.lp[k + 1] * t)


def install(weapon_mesh_vertices=None):
    """把假的 unreal 模組放進 sys.modules。"""
    m = types.ModuleType('unreal')
    m.Vector, m.Quat, m.Rotator = Vector, Quat, Rotator
    m.Text = str
    m.AnimPoseEvaluationOptions = lambda: None
    m.AnimPoseSpaces = types.SimpleNamespace(WORLD=0, LOCAL=1)

    def bone(pose, name, space):
        i = pose.at.get(str(name).lower())
        if i is None:
            raise KeyError(name)
        return _Transform(pose.gq[i], pose.gp[i]) if space == 0 else _Transform(pose.lq[i], pose.lp[i])
    m.AnimPoseExtensions = types.SimpleNamespace(
        get_reference_pose=lambda rig: Pose(rig, rig.lq, rig.lp), get_bone_names=lambda pose: list(pose.rig.names), get_bone_pose=bone,
        get_anim_pose_at_time=lambda a, t, _o: a.pose(t * a.fps), get_anim_pose_at_frame=lambda a, f, _o: a.pose(f))
    m.AnimationLibrary = types.SimpleNamespace(get_num_frames=lambda a: len(a.lq) - 1)
    m.EditorAssetLibrary = types.SimpleNamespace(save_loaded_asset=lambda *_: True)
    m.AssetToolsHelpers = types.SimpleNamespace(get_asset_tools=lambda: None)
    m.SystemLibrary = types.SimpleNamespace(get_engine_version=lambda: 'omfre-anim')
    m.log = print
    sys.modules['unreal'] = m
    return m
