# 離線算命中格出手偏角（HBFF 同算法，±16°）：python -I facing.py <片短名>:<contact秒> ...
import sys,json,glob,os; sys.path.insert(0,'scripts'); import flowhmr_contact_facing as m
for a in sys.argv[1:]:
    c,t=a.split(':'); n=os.environ['PFX']+c
    m.contact_slot=lambda *x,t=float(t):('attack',t)
    b=json.load(open(f'target/flowhmr/baked/{n}.json'))
    print(c,m.contact_facing('D:/omoba',n,os.environ['H'],json.load(open(sorted(glob.glob(f'target/flowhmr/**/{n}*/**/render.json',recursive=True),key=os.path.getmtime)[-1],encoding='utf-8'))['diag_armed'],b))
