## MODIFIED Requirements

### Requirement: Attack cancellation uses impact as the commit point

The backend attack scheduler SHALL treat the attack impact event as the authoritative commit point for a basic attack. Accepted move commands and accepted skill commands SHALL be able to cancel an attack during windup before the impact event. A windup-canceled attack SHALL NOT apply damage, spawn a projectile, produce a hit outcome, or consume any impact-side effect for that attack sequence; its critical result, decided at windup start, SHALL be discarded with it.

普攻的暴擊 SHALL 在前搖開始時擲一次並存在該次攻擊的紀錄上。前搖提示（attack phase cue）SHALL 帶這個結果，讓前端從前搖開始就播 critical 動作；出手與傷害 SHALL 沿用同一個結果，不再另外擲。暴擊率的來源與數值不因此改變。

If an accepted move or skill command arrives after the impact event while the unit is in attack backswing, the command MAY cancel the remaining backswing animation or backswing lockout, but the already committed attack result SHALL remain valid. The backend SHALL NOT roll back damage, projectile spawn, hit outcome, critical result, or cooldown accounting that committed at impact.

#### Scenario: Move command cancels windup before damage
- **WHEN** a hero starts attack windup and receives an accepted move command before the attack impact event
- **THEN** the backend cancels that attack sequence before impact
- **AND** no damage, projectile, hit outcome, or critical result is produced for that attack sequence
- **AND** omfx can transition the hero out of the attack animation before the hit frame

#### Scenario: Skill command cancels windup before damage
- **WHEN** a hero starts attack windup and receives an accepted skill command before the attack impact event
- **THEN** the backend cancels that attack sequence before impact
- **AND** the skill command may proceed according to existing skill validation rules
- **AND** the canceled attack does not apply damage or spawn a projectile

#### Scenario: Move command during backswing preserves committed attack
- **WHEN** a hero attack reaches the impact event and then receives an accepted move command during backswing
- **THEN** the backend may interrupt the remaining backswing
- **AND** the attack damage, projectile, hit outcome, or critical result that committed at impact remains valid
- **AND** the move command does not roll back the attack result

#### Scenario: Skill command during backswing preserves committed attack
- **WHEN** a hero attack reaches the impact event and then receives an accepted skill command during backswing
- **THEN** the backend may interrupt the remaining backswing
- **AND** the skill command may proceed according to existing skill validation rules
- **AND** the attack result that committed at impact remains valid

#### Scenario: windup critical reaches the frontend and the launch

- **WHEN** 英雄在 tick N 開始前搖，而這次前搖擲出暴擊
- **THEN** 該次 attack phase cue 的 `is_critical` 為真
- **AND** 該次攻擊的 `AttackVisualState.critical` 為真（實機前端讀這個欄位）；物品在前搖中經 `modify_attack` 加上的暴擊也算
- **AND** 出手時的暴擊倍率來自同一筆攻擊紀錄
- **AND** 沒擲出暴擊的攻擊，cue 的 `is_critical` 為假，出手也不暴擊

#### Scenario: windup cancellation discards the critical

- **WHEN** 已擲出暴擊的前搖在出手前被移動或技能指令取消
- **THEN** 不產生傷害、投射物或命中結果
- **AND** 下一次前搖重新擲暴擊
