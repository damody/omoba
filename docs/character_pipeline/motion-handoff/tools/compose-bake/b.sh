#!/bin/bash
# B 12-14 戰斧四位 reel36：bake → retarget→ diag → 武器檢查（私人 pool 複本），輸出 mocap/fin/<短名>/。
# bash b1.sh "<短名> <bake 參數…>" ...
cd /d/omoba; L=target/flowhmr/land/b-placeholder/combat15/reel39/mocap; PY=target/flowhmr/venv/Scripts/python.exe
POOL=target/flowhmr/size_pool/${H:?}.json; SP=D:/omoba/target/flowhmr/motions/${PFX:?}R39Idle4.npz@150
for a in "$@"; do set -- $a; S=$1; shift; C=${PFX:?}$S; O=$L/fin/$C; mkdir -p $O/pool $O/retargeted
  args="${@//\$SP/$SP}"
  tools/lua/lua.exe scripts/flowhmr_clip.lua bake --name $C $args > $O/bake.log 2>&1 || { echo "$S bake fail"; continue; }
  tools/lua/lua.exe scripts/flowhmr_clip.lua retarget --name $C --hero ${H:?} --one-hand > $O/retarget.log 2>&1 || { echo "$S retarget fail"; continue; }
  cp -p target/flowhmr/retargeted/$C-${H:?}.json $O/retargeted/
  tools/lua/lua.exe scripts/flowhmr_clip.lua diag --name $C --hero ${H:?} --wait-live-lock 3600 > $O/diag.log 2>&1 || { echo "$S diag fail"; continue; }
  cp -p $POOL $O/pool/
  $PY -I scripts/flowhmr_weapon_check.py --name $C --hero ${H:?} --out $O/check --every 6 --size-pool-dir $O/pool > $O/check.log 2>&1
  echo "$S check rc=$? $(tail -1 $O/check.log | grep -o '[0-9]*/[0-9]* pass.\{0,12\}\|clip [A-Z ]*PASS' | tr '\n' ' ')"
done; echo done
