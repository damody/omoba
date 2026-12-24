#!/bin/bash
# 德川武士刀代表 reel39：bash shoot.sh <hero> <name> <次> <秒>。起始圖 reel39/start_<hero>.png，提示詞 reel39/<hero>_<name>.txt。B
h=$1; n=$2; k=$3; sec=$4; cd /d/omoba; D=target/flowhmr/land/b-placeholder/combat15/reel39; PY=target/flowhmr/venv/Scripts/python.exe
P="$D/${h}_$n.txt"; O=$D/${h}_${n}_try$k.mp4
[ -e "$O" ] && { echo "$O 已存在"; exit 1; }
cp -n "$P" "$D/${h}_${n}_try$k.txt"
tools/lua/lua.exe $D/gv39.lua --first-frame $D/start_${h}_green.png --prompt-file "$P" --out $O --seconds $sec --resolution 720p > $D/${h}_${n}_$k.log 2>&1; rc=$?
sj=$(grep -l "reel39.\{1,4\}${h}_${n}_try$k.mp4" target/grok-video/*/summary.json 2>/dev/null | head -1)
[ -n "$sj" ] && $PY -I -c "import json,sys;s=json.load(open(sys.argv[1],encoding='utf-8'));print('SAME' if s['prompt']==open(sys.argv[2],encoding='utf-8').read() else 'DIFF', s['seconds'])" "$sj" "$P"
echo "$h $n try$k rc=$rc $(date +%T) out $(md5sum $O 2>/dev/null | cut -c1-8)"
