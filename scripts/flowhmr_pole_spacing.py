# The person's hand spacing on the pole at the game's contact, per FlowHMR clip, for omfue OmBodyFacingTests (巡檢
# 2026-11-19): the hands' distance over two upper arms (the test's measure), the most over the contact's key and 3 either
# side, the clip's keys mapped onto the capture through its bake (target/flowhmr/baked/<clip>.json speed.source_frames).
#   python -I scripts/flowhmr_pole_spacing.py Fh_HondaTadakatsu_Attack=0.65 Fh_HondaTadakatsu_Critical=1.15
# prints the spacing only (巡檢 2026-11-24: a trial run wrote the shared json and left 本多 Attack3's rows in it).
#   --write      adds or replaces those clips in the shared scripts/flowhmr_pole_spacing.json (a delivery; commit it)
#   --out FILE   the same into a private copy instead (it starts from the shared one)
# The contact is the visuals' contact seconds. A clip on a borrowed capture: Fh_A=0.74@Fh_Source reads Fh_Source's
# motion (target/flowhmr/motions/Fh_Source.npz) with Fh_A's own bake (前田 AttackHB on 本多 Attack, 長槍 2026-11-24).
import argparse, json, os
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'scripts', 'flowhmr_pole_spacing.json')
WORK = os.path.join(ROOT, 'target', 'flowhmr')
SHOULDER_L, ELBOW_L, WRIST_L, WRIST_R = 16, 18, 20, 21   # SMPL joints in the capture's local_joints_positions

parser = argparse.ArgumentParser()
parser.add_argument('clips', nargs='+', help='Fh_Clip=contact_seconds[@Fh_SourceClip]')
where = parser.add_mutually_exclusive_group()
where.add_argument('--write', action='store_true', help='write the shared scripts/flowhmr_pole_spacing.json')
where.add_argument('--out', help='write a private copy here instead')
args = parser.parse_args()

data = json.load(open(OUT, encoding='utf-8')) if os.path.isfile(OUT) else {}
data.setdefault('schema', 'omoba.flowhmr-pole-spacing.v1')
clips, contacts = data.setdefault('clips', {}), data.setdefault('contact_s', {})
for arg in args.clips:
    name, contact = arg.split('=')
    contact, _, source = contact.partition('@')
    contact = float(contact)
    joints = np.load(os.path.join(WORK, 'motions', (source or name) + '.npz'), allow_pickle=True)['local_joints_positions']
    frames = json.load(open(os.path.join(WORK, 'baked', name + '.json'), encoding='utf-8'))['speed']['source_frames']

    def at(f):
        i = int(np.floor(f)); t = f - i
        return joints[i] * (1 - t) + joints[min(i + 1, len(joints) - 1)] * t
    key = round(contact * 30)
    ratios = []
    for k in range(max(0, key - 3), min(len(frames), key + 4)):
        p = at(frames[k])
        ratios.append(float(np.linalg.norm(p[WRIST_L] - p[WRIST_R]) / (2 * np.linalg.norm(p[ELBOW_L] - p[SHOULDER_L]))))
    clips[name], contacts[name] = round(max(ratios), 3), contact
    print(f'{name}: contact {contact} s (key {key}), person {min(ratios):.3f}-{max(ratios):.3f} arms -> clips {round(max(ratios), 3)}'
          + (f' (capture of {source})' if source else ''))
if args.write or args.out:
    out = OUT if args.write else os.path.abspath(args.out)
    json.dump(data, open(out, 'w', encoding='utf-8'), indent=1, sort_keys=True)
    print('wrote ' + out)
else:
    print('printed only; --write to put these into ' + OUT + ', --out FILE for a private copy')
