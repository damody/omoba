# 一位英雄全套：bash proc.sh <hero_id> <Pascal> <specfile>（proc2：攻擊列改用 flowhmr_tab.py，12-21）
# spec 每行：atk 名 目標 src|mocap 起 命中 迄（src＝原片格號、mocap＝動補格號，交給 scripts/flowhmr_tab.py 換算與檢查）| hit 起 迄 | death 起 | skill 名 起 迄 步
cd /d/omoba; N=target/flowhmr/land/b-placeholder/combat15/reel39; P=target/flowhmr/venv/Scripts/python.exe
export H=$1 PFX=Fh_$2_ PYTHONIOENCODING=utf-8 EVERY=3; SPEC=$3
w() { until grep -q "marked" $N/mocap/${2}_R39$1_marks.log 2>/dev/null; do sleep 30; done; }
C() { $P -I $N/hf/compose.py "$@" --force | tail -1; }
echo "$H proc start $(date +%T)"
for v in Idle4 Idle6 Idle10; do C R39Idle R39$v 0-300; done; w Run $2; C R39Run R39Run4 0-300; echo composed-idle
while read t a b c d e f g; do case $t in atk) w $a $2; [ "$c" = src ] || [ "$c" = mocap ] || { echo "spec 攻擊列第 4 欄要寫 src 或 mocap：$t $a $b $c"; exit 2; }; tb=$($P -I scripts/flowhmr_tab.py --$c-frame $d $e $f --clip ${PFX}R39$a) || { echo "$a 取樣表不過，停"; exit 2; }; C R39$a R39$b "$tb";; esac; done < $SPEC
bash $N/bakeS.sh $H $2 14
HB=(); SK=()
while read t a b c d e; do case $t in
  hit) w Hit $2; HB+=("R39Hit --first $a --last $b --speed 1.6 --root-motion inplace --start-pose \$SP");;
  death) w Death $2; HB+=("R39Death --first $a --trim --hold 24 --root-motion inplace --start-pose \$SP");;
  skill) w $a $2; C R39$a R39${a}A "$($P -I -c "print(','.join(str(i) for i in range($b,$c,$d)))")"; n=$($P -I -c "print(len(range($b,$c,$d)))"); SK+=("R39${a}A $((n-1)) $((n/2)) 0 2 4");;
esac; done < $SPEC
bash $N/b.sh "${HB[@]}"
bash $N/hf/phi7.sh "${SK[@]}"
echo "$H proc end $(date +%T)"
