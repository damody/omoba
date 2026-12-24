#!/bin/bash
# B 12-19 戰斧四位連續攻擊實錄：bash rec.sh <hero_id> <Actor> <c0|c100|c50>...
cd /d/omoba; D=target/fxgen/b44_axe; h=$1; A=$2; shift 2
export OM_ANIM_TRACE=1 OM_ANIM_TRACE_ACTOR=$A
for k in "$@"; do
  tools/lua/lua.exe scripts/run_moba_split_local.lua --recipe $D/recipe-h$k.lua --hero 1=$h --autopilot spotlight --spotlight-script $D/script_$h.json --output $D/run_${h}_$k --resolution 1920x1080 --wait-live-lock 3600 --max-seconds 300 > $D/split_${h}_$k.log 2>&1
  echo "$h $k rc=$? $(date +%T)" >> $D/rec.txt
done
