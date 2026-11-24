# Design：前搖鎖定、後搖依比例縮放

## 現況（程式對照）

`TAttack.asd_count` 是唯一的普攻計時（秒，Fixed64）：

- **前搖**：`start_attack_windup` 設 `asd_count = over − windup`，其中 `over = max(0, asd_count − interval)`。之後每 tick 加 `dt`；由負跨過 0 的那一 tick，`advance_attack_phase` 回傳 `Impact`，並把 `asd_count` 換成 `windup(當下間隔) + 跨過的零頭`。
- **後搖**：每 tick 加 `dt`，直到 `asd_count ≥ interval(當下)` 時回傳 `Ready`。`hero_tick.rs` 在後搖中每 tick 用當下有效間隔重建 `AttackAnimationTiming`（保留 critical）。
- **就緒後**：`asd_count < interval` 才會繼續加，所以自然就緒時最多超過一個 `dt`；但外部設定的值（取消、開局、`set_range` 設成基礎間隔）或間隔變短，會讓超出量任意變大。

前搖的出手時間其實已經不受前搖中的攻速變化影響：計時是絕對秒數，前搖長度在開始時就寫進了 timing。真正的問題只有兩個：超出量沒有上限，以及後搖改速時的算法。

## 決策 1：就緒時把計時夾住（取消後前搖一律從頭算）

`advance_attack_phase` 的就緒分支改成：

```text
進入時 asd_count ≥ interval（已經在就緒狀態，或外部設定、間隔變短）：
    asd_count = interval            // 夾住，不帶任何超出量
    回傳 Ready
否則照舊：asd_count += dt；跨過 interval 回 Ready（只留下這一 tick 跨過的零頭，< dt）
```

`start_attack_windup` 的超出量再加一道上限：`over = min(max(0, asd_count − interval), windup − 1 raw)`。這是給前搖比一個 tick 還短的極快攻速用的。

取消、開局、`set_range`、`ready()` 繼續設成 `attack.asd.v`，不必每個呼叫點都改：

- 基礎間隔 ≥ 有效間隔（有攻速加成）：下一 tick 進入就緒時被夾成有效間隔，超出量為 0，下一下前搖從頭算。
- 基礎間隔 < 有效間隔（被減攻速）：照舊要等差額才就緒，自然跨過時只帶 < dt 的零頭。這和現行行為相同，不改變減攻速的懲罰。

## 決策 2：後搖中攻速改變，依剩餘比例縮放

`hero_tick.rs` 後搖中重建 timing 的地方：如果新的 (windup′, backswing′) 和 timing 上記的 (windup, backswing) 不同，先把計時換算成新的尺度，再建新 timing：

```text
done = asd_count − windup                      // 後搖已過秒數
asd_count = windup′ + done × backswing′ / backswing   // 已完成的比例不變（i128 整數運算，向下取整）
```

- 優點：已完成的比例不變，畫面進度 `elapsed/duration` 連續；攻速變快不會讓後搖瞬間結束，變慢也不會倒退。這符合「改變後搖速度」的字面意思，是速度改變，不是剩餘時間被直接扣掉。
- 不採用「重算」（現行的絕對秒數）：攻速大幅提升時，剩餘時間會變成 0 或負值，後搖立刻結束，畫面也會跳。
- 只在數值不同時換算，所以攻速沒變的局逐 tick 和現在相同。

## 決策 3：前搖中攻速改變

不需要改程式：前搖計時是絕對秒數，`AttackAnimationTiming.windup` 在 `start_attack_windup` 時寫入，`hero_tick` 只在 Backswing 時重建 timing。這次加測試，把它固定成規則。出手那一刻，後搖長度採用當下的有效間隔（`advance_attack_phase` Impact 分支和 `hero_tick` 出手分支本來就是這樣），也就是「攻速變化影響這一下的後搖」。

## 證明：「取消後第一下少一次傷害」會消失

少傷害的唯一機制是：`start_attack_windup` 之後 `asd_count ≥ 0`，`advance_attack_phase` 就永遠不會因為「由負跨過 0」而回傳 Impact，於是一路累積到 Ready，這一下被跳過。

新規則下，`start_attack_windup` 之後 `asd_count = over − windup`，而且：

1. 決策 1 的夾住，讓進入 Ready 那一 tick 的超出量只可能是自然跨過的零頭，< dt；外部設定和間隔變短都在進入時被夾成 0。
2. 超出量另有上限 `windup − 1 raw`。

所以 `over ≤ windup − 1 raw`，也就是 `asd_count ≤ −1 raw < 0`。之後每個未暫停的 tick 加 `dt > 0`，有限 tick 內一定由負跨過 0，回傳 Impact。只要沒被取消、暈眩，或碰到移動、施法、回城優先（這些 OM_ATTACK_TRACE 都會印出 skip，rd_i8 一筆也沒有），就會進出手分支，造成傷害。過渡修正的條件（Windup 且 `asd_count ≥ 0`）因此不會再出現。

## 暴擊（0257b81f）

- 暴擊在前搖開始時擲骰（`rules::attack::windup`），記在 `AttackRecords` 和 `AttackAnimationTiming.critical`。物品在前搖中加的暴擊（大太刀 `modify_attack`）用 `attack_seq` 找到同一次攻擊，把 timing.critical 設成真。
- 本變更不改 `attack_seq`、不新增或刪除攻擊、不改擲骰時機。後搖換算時仍然用 `keeping_critical` 重建 timing，所以 critical 會跟著保留。
- 唯一的交互：修好之後，取消後的第一下會真的出手。它的暴擊照樣在前搖開始時擲骰，和平常的攻擊一樣；原本這一下在畫面上顯示成待機，暴擊也看不到。
- 測試：沿用 `a_windup_crit_packet_shows_on_the_attacks_timing`；另外加一條「後搖中改攻速，critical 保留」。

## 前端

`AttackVisualState::from_attack` 不用改：前搖 elapsed = `windup + asd_count`，後搖 elapsed = `asd_count − windup`，duration 取 timing。決策 2 讓後搖 elapsed／duration 的比例在改速那一 tick 連續。`CalculateNativeAttackPhaseCursor` 依進度和 duration 算游標與速率，所以不用改。近戰「出手後固定秒數到接觸格」的規則不受影響。

## 風險

- 塔共用 `advance_attack_phase` 和 `start_attack_windup`。塔用基礎間隔，沒有攻速加成，夾住和上限都不會生效。用既有測試確認。
- `hero_command_tick.rs:240` 拿 `asd_count` 的複本呼叫 `advance_attack_phase`，只看回傳值是不是 Ready，用來預測要不要停下來攻擊。夾住不會改變 Ready 與否，也不寫回 `asd_count`，所以不受影響（已讀程式確認）。
- 其他呼叫者（bots、jungle、moba_match NPC）各有自己的間隔計算，不走這兩個函式，不受影響。
