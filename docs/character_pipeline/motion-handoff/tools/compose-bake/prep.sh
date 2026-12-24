#!/bin/bash
# B 12-21 即夢試拍（照 reel39 prep.sh）：infer + sam2d + 刀標記提議。bash prep.sh <片名> ...（影片已在 target/flowhmr/videos/）
cd /d/omoba; M=target/flowhmr/land/b-placeholder/combat15/reel41/mocap; PY=target/flowhmr/venv/Scripts/python.exe; R22=target/flowhmr/land/b-placeholder/combat15/reel22/mocap
mkdir -p $M
for C in "$@"; do N=${C#Fh_}
  tools/lua/lua.exe scripts/flowhmr_clip.lua infer --name $C --static-camera --wait-live-lock 3600 > $M/${N}_infer.log 2>&1; echo "$N infer rc=$?"
  nf=$($PY -I -c "import cv2,sys;c=cv2.VideoCapture(sys.argv[1]);print(int(round(c.get(7)/c.get(5)*30))+1)" target/flowhmr/videos/$C.mp4)
  F=$($PY -I -c "import sys;print(','.join(str(i) for i in range(int(sys.argv[1]))))" $nf)
  $PY -I scripts/flowhmr_sam2d.py --name $C --frames $F > $M/${N}_sam2d.log 2>&1; echo "$N sam2d rc=$? frames $nf"
  mkdir -p $M/marks_$N; $PY -I $R22/propose_marks3.py $C $M/marks_$N 6 > $M/${N}_marks.log 2>&1; echo "$N marks rc=$?"
done; echo prep done
