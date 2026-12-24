"""逐骨逐格比對：不經 Unreal 的重定向輸出（--rt 資料夾的 npz）對標準答案（omfre/target/export/anim，經 Unreal 匯入）。

    python -I scripts/omfre_anim/verify.py --rt <資料夾> --out <報告.tsv> <英雄>…

容許誤差（全部骨頭、全部格，任一超過就不過）：
  角度 0.5 度：和 showreel-workflow.md 第 4 節「遊戲讀回對離線版 ≤0.5°」同一個門檻，局部、全域、握把轉角都要過。
  位置 0.1 公分：角色約 85～100 公分高，等於身高的千分之一，1080p 遊戲鏡頭下不到半個像素。
"""
import argparse
import glob
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from compare import differ, load_answer  # noqa: E402
from rig import angle, load_rig  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
DEG, CM = 0.5, 0.1


def main():
    a = argparse.ArgumentParser()
    a.add_argument('--rt', required=True)
    a.add_argument('--out', required=True)
    a.add_argument('heroes', nargs='+')
    a = a.parse_args()
    rows, failed = ['英雄\t片\t格數\t局部角最大\t全域角最大\t位置最大cm\t握把角最大\t最差的骨頭\t結果'], 0
    for hero in a.heroes:
        rig = load_rig(f'{ROOT}/omfue/SourceArt/Characters/TripoV1/{hero}/{hero}.fbx')
        done = []
        for f in sorted(glob.glob(f'{ROOT}/omfre/target/export/anim/{hero}/Fh_*.fbx')):
            clip = os.path.basename(f)[:-4]
            mine = f'{a.rt}/{clip}-{hero}.npz'
            if not os.path.isfile(mine):
                rows.append(f'{hero}\t{clip}\t\t\t\t\t\t\t沒有輸出')
                failed += 1
                continue
            z = np.load(mine)
            aq, ap, meta = load_answer(f, f[:-4] + '.json', rig.names)
            note = ''
            if len(aq) != len(z['lq']):
                note = f"格數不同（答案 {len(aq)}）"
            n = min(len(aq), len(z['lq']))
            loc, glo, pos = differ(rig, z['lq'][:n], z['lp'][:n], aq[:n], ap[:n])
            grip = 0.0
            has = 'OmGripQX' in meta['curves']
            if has != ('grip' in z.files):
                note += '握把曲線有無不同'
            elif has:
                want = np.array([[k[1] for k in meta['curves']['OmGripQ' + x]] for x in 'XYZW']).T
                grip = float(angle(z['grip'][:n], want[:n]).max())
            ok = not note and max(loc.max(), glo.max(), grip) <= DEG and pos.max() <= CM
            failed += not ok
            done.append((loc.max(), glo.max(), pos.max(), grip))
            worst = rig.names[int(glo.max(0).argmax())]
            rows.append(f'{hero}\t{clip}\t{len(aq)}\t{loc.max():.3f}\t{glo.max():.3f}\t{pos.max():.4f}\t{grip:.3f}\t{worst}\t' + ('過' if ok else '不過 ' + note))
        m = np.max(done, 0) if done else [float('nan')] * 4
        print(f'{hero}: {len(done)} 支，局部角最大 {m[0]:.3f} 度，全域角 {m[1]:.3f} 度，位置 {m[2]:.4f} 公分，握把 {m[3]:.3f} 度')
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    open(a.out, 'w', encoding='utf-8', newline='\n').write('\n'.join(rows) + '\n')
    print(f'門檻：角度 {DEG} 度、位置 {CM} 公分；不過 {failed} 支；明細 {a.out}')
    return 1 if failed else 0


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8')
    sys.exit(main())
