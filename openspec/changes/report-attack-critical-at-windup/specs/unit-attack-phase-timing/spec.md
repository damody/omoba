## MODIFIED Requirements

### Requirement: Attack cancellation uses impact as the commit point

The backend attack scheduler SHALL treat the attack impact event as the authoritative commit point for a basic attack. Accepted move commands and accepted skill commands SHALL be able to cancel an attack during windup before the impact event. A windup-canceled attack SHALL NOT apply damage, spawn a projectile, produce a hit outcome, or consume any impact-side effect for that attack sequence; its critical result, decided at windup start, SHALL be discarded with it.

普攻的暴擊 SHALL 在前搖開始時擲一次並存在該次攻擊的紀錄上。前搖提示（attack phase cue）SHALL 帶這個結果，讓前端從前搖開始就播 critical 動作；出手與傷害 SHALL 沿用同一個結果，不再另外擲。暴擊率的來源與數值不因此改變。

If an accepted move or skill command arrives after the impact event while the unit is in attack backswing, the command MAY cancel the remaining backswing animation or backswing lockout, but the already committed attack result SHALL remain valid. The backend SHALL NOT roll back damage, projectile spawn, hit outcome, critical result, or cooldown accounting that committed at impact.

#### Scenario: windup critical reaches the frontend and the launch

- **WHEN** 英雄在 tick N 開始前搖，而這次前搖擲出暴擊
- **THEN** 該次 attack phase cue 的 `is_critical` 為真
- **AND** 出手時的暴擊倍率來自同一筆攻擊紀錄
- **AND** 沒擲出暴擊的攻擊，cue 的 `is_critical` 為假，出手也不暴擊

#### Scenario: windup cancellation discards the critical

- **WHEN** 已擲出暴擊的前搖在出手前被移動或技能指令取消
- **THEN** 不產生傷害、投射物或命中結果
- **AND** 下一次前搖重新擲暴擊
