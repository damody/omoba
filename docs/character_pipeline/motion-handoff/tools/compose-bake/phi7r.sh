#!/bin/bash
# 依命中格出手偏角修 φ：bash phi.sh "短名 last 命中格 φ0 end_back 融入" ...（命中格同時當 face-frame；偏角用 HBFF 算法）
cd /d/omoba; R=target/flowhmr/land/b-placeholder/combat15/reel39; P=target/flowhmr/venv/Scripts/python.exe; export PYTHONIOENCODING=utf-8
for x in "$@"; do set -- $x; ph=$4
  for it in 1 2; do
    bash $R/hf/bake7r.sh "$1 0 $2 $3 $ph $5 $6 ${*:7}" > $R/hf/phi_${PFX}$1_$it.log 2>&1
    y=$($P -I $R/hf/facing.py $1:$($P -I -c "print(round($3/30,3))") 2>&1 | grep -o "'yaw_deg': [-0-9.]*" | grep -o "[-0-9.]*$")
    echo "$1 第$it次 φ=$ph 偏角=$y"; [ -z "$y" ] && break
    ph=$($P -I -c "y=float('$y');print(round($ph-y,1)) if abs(y)>8 else print('ok')"); [ "$ph" = ok ] && break
  done
done; echo PHIDONE
