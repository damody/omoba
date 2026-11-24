## Purpose

定義英雄普攻的攻速何時生效：前搖開始時鎖定這一下的前搖長度與出手 tick；攻速變化只影響這一下的後搖（保留已完成比例）與下一下前搖；取消、待機、就緒之後的前搖從頭算，第一下一定出手（使用者 2026-11-24，openspec lock-windup-attack-speed）。

## Requirements

### Requirement: 前搖開始時鎖定出手時間

英雄普攻開始前搖時，系統 SHALL 用當下的有效攻擊間隔算出這一下的前搖長度與出手時間並鎖定；前搖期間攻速改變（buff、debuff、物品）SHALL NOT 改變這一下的出手 tick。

#### Scenario: 前搖中加攻速
- **WHEN** 雜賀開始一下普攻，前搖進行到一半時被加上 +100 攻速
- **THEN** 出手（`OM_ATTACK_TRACE impact`）的 tick 和沒有加攻速時相同

### Requirement: 攻速變化反映在後搖與下一下前搖

出手那一刻，系統 SHALL 用當下的有效間隔決定後搖長度。後搖期間攻速改變時，SHALL 保留已完成的比例，剩下的部分改用新速度。下一下的前搖長度 SHALL 用就緒那一刻的有效間隔。

#### Scenario: 後搖中加攻速
- **WHEN** 後搖完成 40% 時，攻速加成讓有效間隔變成原本的一半
- **THEN** 那一 tick 的後搖進度仍是 40%（elapsed／duration 連續），剩下 60% 用新的後搖長度跑完；下一下的前搖長度 = 0.35 × 新間隔

### Requirement: 取消與待機之後，前搖從頭算

取消攻擊、開局、`set_range`、`ready()`、待機中攻速改變之後，下一下普攻的前搖 SHALL 從頭開始（只帶自然跨過就緒點的不到一 tick 的零頭，而且一定小於前搖長度），並且 SHALL 出手一次。

#### Scenario: 有攻速加成時取消後的第一下
- **WHEN** 阿市有攻速加成（有效間隔比基礎間隔短超過一個前搖），前搖中被移動指令取消，之後重新攻擊同一個目標
- **THEN** 下一下前搖完整跑完，出手並造成一次傷害；`OM_ATTACK_TRACE windup` 的 asd 為負

#### Scenario: 待機中被加攻速
- **WHEN** 英雄待機（計時已滿），被加上大幅攻速 buff，之後目標進入射程
- **THEN** 第一下前搖完整、出手並造成傷害

#### Scenario: 15 Hz 與 120 Hz 攻擊順序相同
- **WHEN** 在 `Coarse15Hz` 和 `Production120Hz` 下連續普攻 10 秒
- **THEN** Ready／Impact 的順序相同（既有測試 `repeated_attack_order_matches_at_fifteen_and_one_twenty_hz` 照舊通過）
