## Purpose

定義前端英雄換槽（換動畫片）時姿勢融入秒數的判斷方式：融入一律從畫面上當下的姿勢開始，秒數依「畫面姿勢主要來自哪一類動作」決定，讓攻擊之間夾極短 idle 的連段不會一格起身或轉身。純前端呈現，不影響伺服器時序、普攻游標、命中格或 cue。

## Requirements

### Requirement: 下一招的融入秒數依畫面姿勢的來源判斷

前端英雄換到攻擊槽（`attack*`／`critical*`）時，若前一段姿勢融入尚未完成，系統 SHALL 以那段融入的來源槽判斷是否為「攻擊→攻擊」，而不是只看前一個槽名稱。判定為攻擊→攻擊時，SHALL 使用 `AttackBlendSeconds`，並照舊受 Windup 時 `LimitPoseBlend` 的上限約束。「融入尚未完成」只算換槽起的融入（`BeginPoseBlend`），不算奔跑中的轉身緩和（turn ease）。

#### Scenario: 攻擊之間夾極短 idle
- **WHEN** 英雄攻擊收尾切到 `idle`，不到 0.1 秒（融入未完成）又切到攻擊槽
- **THEN** 新攻擊槽的 `blend_from seconds` 為 `AttackBlendSeconds`（0.2，Windup 時再受 `LimitPoseBlend` 上限約束），`OM_ANIM_TRACE pose_source` 為 `pose_source=attack easing=1 attack_into_attack=1`，逐格連續，沒有一格內起身或轉身

#### Scenario: idle 已融完後的普攻
- **WHEN** 英雄攻擊後切到 `idle`，idle 融入已完成，之後才切到攻擊槽
- **THEN** 秒數照舊為 `PoseBlendSeconds`（0.1）

#### Scenario: 跑了一段時間、轉向中切攻擊
- **WHEN** 英雄在 `move` 中轉向觸發 turn ease，在 turn ease 進行中切到攻擊槽
- **THEN** `OM_ANIM_TRACE pose_source` 為 `pose_source=move easing=0`，秒數為 `PoseBlendSeconds`（0.1）

### Requirement: 其他切換的融入秒數不變

idle 變體互切、新槽不是攻擊的切換（idle、move、cast、受擊）、攻擊直接接攻擊，系統 SHALL 使用與本規則加入前相同的融入秒數。

#### Scenario: idle 變體互切
- **WHEN** `idle` 切到 `idle_2` 或 `idle_3`，或反過來
- **THEN** 秒數仍為 `IdleVariantBlendSeconds`（0.4）

#### Scenario: 攻擊融入中切到移動或施法
- **WHEN** 攻擊→idle 的融入尚未完成時切到 `move` 或 `cast`
- **THEN** 秒數仍為 `PoseBlendSeconds`（0.1）
