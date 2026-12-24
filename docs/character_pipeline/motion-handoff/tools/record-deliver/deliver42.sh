#!/bin/bash
# B 12-21 交付（由 deliver41 複製）：定格與分格用 HIT／STRIP 環境變數指定（普攻定格須為動畫時間對位版，§10.5 第 4 條），RP＝R38 或 R39，另附六招全程圖 SIX：bash deliver41.sh hero Pascal 中文名 key 普攻1名 普攻2名 普攻3名 爆擊1名 爆擊2名 爆擊3名 技能說明
cd /d/omoba; D=target/fxgen/b44_axe; P=target/flowhmr/venv/Scripts/python.exe; export PYTHONIOENCODING=utf-8 SBS_TRACK=1
h=$1; Pc=$2; zh=$3; k=$4; shift 4; n1=$1 n2=$2 n3=$3 c1=$4 c2=$5 c3=$6 sk=$7
O=$D/out38_$h; mkdir -p $O/sbs; export SBS_ACTOR=OmHero$Pc
# 技能與死亡實機
mkdir -p $D/sp_$h; OM_ANIM_TRACE=1 OM_ANIM_TRACE_ACTOR=OmHero$Pc tools/lua/lua.exe scripts/record_hero_spotlight.lua --hero $h --no-build --output $D/sp_$h --max-seconds 480 > $D/sp_$h.log 2>&1; echo "$h spotlight rc=$?"
# 六招並排
for sc in attack:AtkA2:c0:普攻1_$n1 attack_2:AtkB2:c0:普攻2_$n2 attack_3:AtkC2:c0:普攻3_$n3 critical:Crit12:c100:爆擊1_$c1 critical_2:Crit22:c100:爆擊2_$c2 critical_3:Crit32:c100:爆擊3_$c3; do
  IFS=: read s c r n <<< "$sc"; C=Fh_${Pc}_${RP:-R38}$c
  $P -I $D/sbs_live_axe.py $D/run_${h}_$r/p1 $s ${h}_$C third_party/flowhmr/output/$C/${C}_30fps.mp4 target/flowhmr/baked/$C.json "$O/sbs/$s.mp4" best </dev/null > "$O/sbs/$s.log" 2>&1 && mv -f "$O/sbs/$s.mp4" "$O/sbs/$n.mp4" && echo "ok $h $n" || echo "FAIL $h $n: $(tail -1 "$O/sbs/$s.log")"
done
for c in Idle4:待機 Idle6:待機2 Idle10:待機3 Run4:跑; do IFS=: read cc n <<< "$c"; ffmpeg -y -v error -i target/flowhmr/diag/Fh_${Pc}_${RP:-R38}$cc-$h.mp4 -filter_complex "[0:v]crop=iw/4:ih:0:0[a];[0:v]crop=iw/4:ih:iw*3/4:0[b];[a][b]hstack" -an "$O/sbs/${n}_重定向渲染.mp4"; done
# 三局
for r in c0 c100 c50; do $P -I $D/combo_live.py $D/run_${h}_$r/p1 $O/seg_$r.mp4 10 > $O/seg_$r.txt 2>&1 || echo "$h seg $r FAIL"; done
ffmpeg -y -v error -i $O/seg_c0.mp4 -i $O/seg_c100.mp4 -i $O/seg_c50.mp4 -filter_complex "[0:v]fps=30,setsar=1[a];[1:v]fps=30,setsar=1[b];[2:v]fps=30,setsar=1[c];[a][b][c]concat=n=3:v=1:a=0[v]" -map "[v]" -c:v libx264 -pix_fmt yuv420p -crf 18 -r 30 $O/all.mp4
V="target/驗收影片/$zh/1_全動作作品集風_20261221"; mkdir -p "$V/全動作並排" "$V/連續攻擊實錄"
cp -n $O/sbs/*.mp4 "$V/全動作並排/"; cp -n $O/seg_c0.mp4 "$V/連續攻擊實錄/爆擊0.mp4"; cp -n $O/seg_c100.mp4 "$V/連續攻擊實錄/爆擊100.mp4"; cp -n $O/seg_c50.mp4 "$V/連續攻擊實錄/爆擊50.mp4"; cp -n $O/all.mp4 "$V/連續攻擊實錄/三局合併_爆擊0_100_50.mp4"
cp -n ${HIT:?} "$V/命中定格_六招_閃光格.jpg"; cp -n ${SIX:?} "$V/六招全程並排_離線第4到18格.jpg"; cp -n ${STRIP:?} "$V/連續攻擊5秒分格_原地.jpg"; cp -n $D/batch2v2/blade_$k.jpg "$V/刀長比例_原片起始圖_遊戲待機.jpg"
cp -n $D/sp_$h/$h/${h}_spotlight.mp4 "$V/技能與死亡_實機.mp4" 2>/dev/null || echo "$h no spotlight mp4"
printf '%s：武士刀作品集風（2026-12-21 交付）\r\n\r\n1. 全動作並排：六招，左邊原片、右邊遊戲；待機三種與跑步為重定向渲染。\r\n2. 連續攻擊實錄：爆擊率 0%%、100%%、50%% 三局與合併檔；測試目標是步行的本多忠勝。攻擊站在自己腳下圈內，不前衝不後退。\r\n3. 命中定格_六招_閃光格.jpg：每招取命中閃光剛出現那一格，刀已劈下或刺出到位。\r\n4. 連續攻擊5秒分格_原地.jpg：爆擊率 50%% 那局第二次出招起 5 秒，每 0.25 秒一格。\r\n5. 刀長比例：原片綠色刀身約 0.4 身高（同量法德川 0.389），遊戲刀尖到柄尾約 0.55～0.56 身高，和德川一致。\r\n6. 六招全程並排：離線第 4～18 格，每招 8 格，第 14 格是出手。\r\n7. 技能與死亡_實機：%s、受擊與死亡。\r\n8. 原片武器一律螢光綠刀身＋洋紅刀尖（追蹤用），全程右手單手握刀；一招一刀、沒有往上撩的招。\r\n' "$zh" "$sk" > "$V/說明.txt"
ls "$V" "$V/全動作並排" | tr '\n' ' '; echo; echo "DELIVER38 $h done $(date +%T)"
