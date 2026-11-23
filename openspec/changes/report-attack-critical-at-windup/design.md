# 設計

## 現況

1. `hero_tick` 在前搖開始時推 `Outcome::AttackPhaseCue { is_critical: false, .. }`。
2. `handle_attack_phase_cue` 呼叫 `rules::attack::windup`：用 `critical_sources` 和 `roll_critical` 擲暴擊，結果存進 `AttackRecords`（依攻擊者、`attack_seq`）。
3. 出手時 `handle_projectile` 讀 `launch_critical`，有紀錄就用紀錄的倍率乘到攻擊力，並把 `attack_critical` 帶到投射物上；命中時的傷害沿用這個結果。
4. `damage_tick` 裡的那次擲骰，只給沒有前搖紀錄的瞬發攻擊用（兵線、野怪、兵線塔）。

所以英雄普攻的「決定時間點」本來就是前搖開始，缺的只是告訴前端。

## 決策

- 在 `windup` 之後讀 `launch_critical(world, entity, attack_seq)`，把結果和原本的 `is_critical` 取 OR，再寫進 `AttackPhaseFx`。
- 不動 `hero_tick` 的 outcome 欄位：擲骰需要 `BuffStore`、`MasterSeed` 和保底計數器，這些都在 `windup` 裡，放在同一個地方最不容易分岔。
- `AttackPhaseFx` 是只給前端畫面用的佇列，不進遊戲狀態雜湊，所以這次改動不影響 lockstep 決定性。

## 風險

- 前搖期間才套上的強制暴擊（`modify_attack` 的 `crit_multiplier`）：傷害會暴擊，但前搖提示已經送出 `false`，前端這次會播一般攻擊。這和改之前一樣，不會更差；目前沒有技能在前搖中途才改暴擊，之後若有需要，再補送一次提示。
- 取消的攻擊：前端已經開始播 critical 動作，取消提示（`AttackCancelFx`）會讓前端照舊中止動作，伺服器不會產生傷害。
