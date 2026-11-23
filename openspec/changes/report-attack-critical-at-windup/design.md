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

## 第二版（2026-11-24，實機錄影沒播出暴擊後）

第一版只把結果填進 `AttackPhaseFx`。A 錄阿市大太刀普攻，伺服器有打出約 1.85 倍的暴擊傷害，但前端一次都沒切 critical 槽。

原因：實機局前端收到的是過濾後的 snapshot（`FilteredRenderSnapshot`），裡面只有權威端送的 `AttackVisualState` 元件，沒有 `attack_phase_fx`。bridge 的 `projection.rs` 只要有這個元件，就一律投影成 `ActionAttack`。這個元件原本刻意不帶暴擊（檔頭註解「no inferred critical」）。

修法：
- `AttackAnimationTiming` 加 `critical`。`handle_attack_phase_cue` 擲完之後，寫進該次攻擊（`attack_seq` 相同）的計時。
- `hero_tick` 在同一次攻擊中重建計時的三處（出手、後搖改攻速、已承諾出手），用 `keeping_critical` 保留旗標，避免出手後跳回一般攻擊。
- `AttackVisualState` 加 `critical`，網路格式 `AVS2` 升成 `AVS3`（多 1 個位元組，舊格式拒收）。
- bridge 投影：`critical` 為真時設 `ActionCriticalAttack`。

揭露：敵方從前搖開始就會看到暴擊動作。這是使用者「改到攻擊開始」的直接效果；倍率和來源仍然不送。

## 第三版（2026-11-24，第二版重錄仍沒播出）

阿市大太刀的暴擊來自物品：命中時擲骰，中了就掛 `big_tachi_crit_ready`，下一次 `on_attack_windup` 用 `modify_attack` 加 `crit_multiplier`。這發生在 `handle_attack_phase_cue` 寫完計時之後，`modify_attack` 只改了 `AttackRecords`，所以傷害有暴擊，`AttackVisualState` 卻是一般攻擊。

修法：`modify_attack` 帶 `crit_multiplier` 時，也把同一次攻擊（`attack_seq` 相同）的 `TAttack.animation_timing.critical` 設成真；只帶 `cannot_miss`、`is_orb` 的封包不動這個旗標。測試 `a_windup_crit_packet_shows_on_the_attacks_timing`。
