#!/bin/bash
# B 12-18 bake7（bake6＋第 8 參數附加 bake 選項，例如 --settle 9）：六支兩輪。先不轉烘一次讀 facing_deg，再算 --face-turn（目標＝畫面左方＋φ）正式烘。參數：短名 first last contact源格 φ end_back 融入格
cd /d/omoba; R=target/flowhmr/land/b-placeholder/combat15/reel39; P=target/flowhmr/venv/Scripts/python.exe
for x in "$@"; do set -- $x; C=${PFX:?}$1; SP=${SPO:-D:/omoba/target/flowhmr/motions/${PFX:?}R39Idle4.npz@150}
  A="--first $2 --last $3 --face-frame $4 --root-motion inplace --start-pose $SP --start-blend-frames $7 --face-ramp-start ${FRS:-0} --face-ramp-from 0 --face-ramp-end-back $6 ${*:8}"
  tools/lua/lua.exe scripts/flowhmr_clip.lua bake --name $C $A > $R/hf/b0_${PFX}$1.log 2>&1 || { echo "$1 bake0 fail"; tail -3 $R/hf/b0_${PFX}$1.log; continue; }
  T=$($P -I -c "import json;f=json.load(open('target/flowhmr/baked/$C.json'))['facing_deg'];t=88+($5)-f;print(round((t+180)%360-180,1))")
  echo "$1 turn $T"; bash $R/b.sh "$1 $A --face-turn $T" | grep -v done
  tail -1 $R/mocap/fin/${PFX}$1/check.log | iconv -f cp950 -t utf-8 -c | grep -o "jerk max.*" | cut -c1-160
done
