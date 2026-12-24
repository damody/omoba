# 刀長比例圖：python -I bladechart.py key hero_id Pascal out.jpg —— 左：原片起始圖（綠刀端點／人高），右：遊戲待機 diag（刀 3D 長／身高）
import sys,json,math,cv2,numpy as np
from PIL import Image,ImageDraw,ImageFont
k,h,Pc,out=sys.argv[1:5];N='target/flowhmr/land/b-placeholder/combat15/reel39/';FT=ImageFont.truetype('C:/Windows/Fonts/msjhbd.ttc',24)
a=cv2.imread(N+f'start_{k}_green.png');hsv=cv2.cvtColor(a,cv2.COLOR_BGR2HSV)
g=((hsv[...,0]>=40)&(hsv[...,0]<=85)&(hsv[...,1]>=120)&(hsv[...,2]>=80))
ys,xs=np.nonzero(g);P=np.c_[xs,ys].astype(float);c=P.mean(0);u=np.linalg.svd(P-c)[2][0];t=(P-c)@u;p0=c+u*t.min();p1=c+u*t.max()
gray=cv2.cvtColor(a,cv2.COLOR_BGR2GRAY);bg=np.median(gray[:20]);fg=np.abs(gray.astype(int)-bg)>25;fg[g]=False;rows=np.nonzero(fg.sum(1)>3)[0];top,bot=rows.min(),rows.max()
ra=math.dist(p0,p1)/(bot-top)
cv2.line(a,tuple(map(int,p0)),tuple(map(int,p1)),(0,0,255),3);x=int(a.shape[1]*0.85);cv2.line(a,(x,top),(x,bot),(255,0,0),3)
import re
v=open('scripts/lua_data/templates/moba_tripo_hero_visuals.lua',encoding='utf-8').read();L=float(re.search(rf"\n    {h}=\{{mesh='weapon_katana',hand='hand_r',length=([0-9.]+)",v)[1]);rb=L*0.552/0.51  # 德川實量：設定 0.51 → 刀尖到柄尾 0.552 身高
b=cv2.imread(f'target/flowhmr/diag/Fh_{Pc}_R39Idle4-{h}/{h}_000_armed_lit.png')
a=cv2.resize(a,(int(a.shape[1]*540/a.shape[0]),540));b=cv2.resize(b,(int(b.shape[1]*540/b.shape[0]),540))
G=np.hstack([a,np.full((540,12,3),40,np.uint8),b]);im=Image.fromarray(cv2.cvtColor(np.vstack([np.zeros((84,G.shape[1],3),np.uint8),G]),cv2.COLOR_BGR2RGB))
ImageDraw.Draw(im).text((10,6),f'{h}  左：原片起始圖 綠刀身約 {ra:.2f} 身高（紅＝綠色刀身、藍＝人高，不含刀柄）\n右：遊戲待機 設定 {L} → 刀尖到柄尾約 {rb:.2f} 身高（依德川實量換算）',font=FT,fill=(255,255,0))
im.save(out,quality=92);print(h,round(ra,3),round(rb,3))
