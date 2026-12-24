# 武士刀第一批：一位英雄的待機／跑／六招烘製。bash bakeS.sh <hero_id> <Pascal> <命中格>
cd /d/omoba; X=target/flowhmr/land/b-placeholder/combat15/reel39; export H=$1 PFX=Fh_$2_ PYTHONIOENCODING=utf-8; K=$3
echo "$H start $(date +%T)"
bash $X/b.sh "R39Idle4 --loop --root-motion inplace" "R39Run4 --first 30 --loop --root-motion inplace --smooth 1.5"
bash $X/b.sh 'R39Idle6 --first 40 --last 220 --root-motion inplace --start-pose $SP --start-blend 30 --settle 30' 'R39Idle10 --first 0 --last 300 --root-motion inplace --start-pose $SP --start-blend 30 --settle 30'
A=(); for c in AtkA2 AtkB2 AtkC2 Crit12 Crit22 Crit32; do n=$(target/flowhmr/venv/Scripts/python.exe -I -c "import json;print(len(json.load(open('$X/hf/compose_${PFX}R39$c.json'))))"); A+=("R39$c $((n-1)) $K 0 5 8"); done
bash $X/hf/phi7.sh "${A[@]}"
echo "$H end $(date +%T)"
