# 六招全程並排圖（巡檢 12-21 定為標準交付物）：每招 8 格（離線第 4～18 格，第 14 格＝出手），六列。
# python -I scripts/flowhmr_six_moves.py <hero> <PascalHero> <R38|R39> <out.jpg> [AtkA2 AtkB2 AtkC2 Crit12 Crit22 Crit32]
import cv2,sys,numpy as np
from PIL import Image,ImageDraw,ImageFont
hero,pc,pre,out=sys.argv[1:5]; clips=sys.argv[5:11] or ['AtkA2','AtkB2','AtkC2','Crit12','Crit22','Crit32']
LAB=['普攻1','普攻2','普攻3','爆擊1','爆擊2','爆擊3']
K=[4,6,8,10,12,14,16,18]; F=ImageFont.truetype('C:/Windows/Fonts/msjh.ttc',28)
R=[]
for lab,c in zip(LAB,clips):
    ims=[]
    for k in K:
        im=cv2.imread(f'target/flowhmr/diag/Fh_{pc}_{pre}{c}-{hero}/{hero}_{k:03d}_armed_lit.png')
        if im is None: raise SystemExit(f'missing {pre}{c} key {k}')
        h,w=im.shape[:2]; im=cv2.resize(im[:h*2//3, w//6:w*5//6],(300,int(300*(h*2/3)/(w*2/3))))
        ims.append(im)
    pil=Image.fromarray(cv2.cvtColor(np.hstack(ims),cv2.COLOR_BGR2RGB)); d=ImageDraw.Draw(pil)
    d.text((6,4),f'{lab} {c}',font=F,fill=(255,0,0))
    for i,k in enumerate(K): d.text((i*300+220,4),f'{k}'+('★' if k==14 else ''),font=F,fill=(255,0,0))
    R.append(np.array(pil))
Image.fromarray(np.vstack(R)).save(out,quality=88); print(out)
