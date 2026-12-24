"""新工具的輸出和標準答案（omfre/target/export/anim，經 Unreal）逐骨逐格比對。"""
import json

import numpy as np

import fbx_io
from rig import angle, split, to_global, to_local


def load_answer(path_fbx, path_json, names):
    """答案每格的局部四元數與位移（左手、公分）；丟掉 seconds 之後多寫的那一格。"""
    meta = json.load(open(path_json, encoding='utf-8'))
    s = fbx_io.Scene(path_fbx)
    ids = {s.info[i]['name']: i for i in s.models}
    rate = meta['frame_rate'][0] / meta['frame_rate'][1]
    local = s.sample(np.arange(meta['frames'] + 1) * (fbx_io.TICKS / rate))
    q, p = zip(*[split(local[ids[n]]) for n in names])
    return np.stack(q, 1), np.stack(p, 1), meta


def differ(rig, lq, lp, aq, ap):
    """每格每骨：局部角度差、全域角度差（度）、全域位置差（公分）。"""
    gq, gp = to_global(rig.parent, lq, lp)
    bq, bp = to_global(rig.parent, aq, ap)
    return angle(lq, aq), angle(gq, bq), np.linalg.norm(gp - bp, axis=-1)
