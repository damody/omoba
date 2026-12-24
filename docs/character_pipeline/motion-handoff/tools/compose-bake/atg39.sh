#!/bin/bash
# B 12-19 武士刀第三批 --deliver。bash atg39.sh <hero_id> <Pascal>
cd /d/omoba; H=$1; P=$2; Y=target/flowhmr/land/b-placeholder/combat15/reel39; LOG=$Y/atg39_$H.log; T=$Y/atg39_$H.txt
HD=omfue/Content/Omoba/Characters/AddedClipsV1/$H
NEW=$(for n in Idle4 Idle6 Idle10 Run4 AtkA2 AtkB2 AtkC2 Crit12 Crit22 Crit32 Hit Death CastA $3; do printf "Fh_${P}_R39%s," $n; done | sed 's/,$//')
CUR=$(ls $HD | grep "^${H}_Fh_" | sed "s/^${H}_//; s/\.uasset$//")
OLD=$(echo "$CUR" | grep "^Fh_NONE$" | awk 'NF' | paste -sd,)
LIBC=$(ls $HD | grep "^${H}_Mx_" | sed "s/^${H}_//; s/\.uasset$//" | paste -sd,)
ALL=$( (echo "$CUR"; echo $NEW | tr "," "\n") | awk 'NF && !seen[$0]++' | paste -sd,)
n1=$(echo $ALL,$LIBC | tr ',' '\n' | wc -l); n2=$(echo $ALL,$LIBC | tr ',' '\n' | sort -u | wc -l); [ $n1 = $n2 ] || { echo "duplicate clip names" > $T; exit 1; }
echo "start $(date +%T) HEAD $(git log -1 --format=%h) omfue $(git -C omfue log -1 --format=%h) clips $(echo $ALL | tr ',' '\n' | wc -l) new $(echo $NEW | tr ',' '\n' | wc -l) lib $(echo $LIBC | tr ',' '\n' | wc -l)" > $T
export ATG_ME="B（local 0077ed72）"; source target/flowhmr/land/gun-dev/atg_lock.sh
atg_lock_acquire "武士刀第三批 $H（--deliver 10 支）" >> $T
./tools/lua/lua.exe scripts/flowhmr_clip.lua add-to-game --wait-live-lock 3600 --hero $H --clips $ALL ${LIBC:+--library-clips $LIBC} --one-hand --deliver $NEW > $LOG 2>&1; rc=$?
atg_lock_release >> $T
echo "add-to-game exit $rc $(date +%T)" >> $T
grep -c "put back (not delivered)" $LOG >> $T; grep -E "put back [0-9]+, left" $LOG >> $T; grep -A25 "commit these" $LOG >> $T
git -C omfue status --short Content/Omoba/Characters/AddedClipsV1 >> $T
echo ATGDONE >> $T
