# 設計：融入秒數依「畫面姿勢來源」判斷

## 背景

- 換槽入口：`AOmAnimatedUnitActor` 在 `OmAnimatedUnitActor.cpp:372-394` 對 `UOmHeroMeshComponent` 呼叫 `BeginPoseBlend(Seconds)`，秒數由 `bAttackIntoAttack`／`bIdleIntoIdle` 決定，兩者都只看 `ActiveAnimationSlot`（舊槽）與 `Slot`（新槽）。
- 融入狀態在 `UOmHeroMeshComponent`：`BlendStart`、`BlendSeconds`（`OmFistGrip.h:79-80`）。alpha＝(現在 − `BlendStart` ＋ dt) / `BlendSeconds`（`OmFistGrip.cpp:260`），到 1 時把 `BlendStart` 設回 −1。
- 新一次 `BeginPoseBlend` 會把當下顯示的姿勢（含尚未完成的上一段融入結果）當作起點。所以起點本來就正確，只有秒數需要修。

## 方案

### 方案 A（建議）：沿用未完成融入的來源類別

在 actor 記錄 `PoseSourceSlot`：

- 換槽時，若身體的融入還沒完成（`Body->IsPoseBlending()`，即 `BlendStart >= 0` 且 alpha < 1），而且新槽是攻擊，判斷 `bAttackIntoAttack` 時，「舊」改用 `PoseSourceSlot`（上一段融入的來源），不用 `ActiveAnimationSlot`。
- 其餘情況照舊用 `ActiveAnimationSlot`。
- 換槽完成後：若沿用了來源，`PoseSourceSlot` 保持不變；否則 `PoseSourceSlot = ActiveAnimationSlot`（換槽前的舊槽）。

例子：`attack(AttackJ8G) → idle`（0.1 秒融入，第 1 個 frame 就被打斷）→ `attack_2`。切到 `attack_2` 時融入仍在進行，`PoseSourceSlot = attack`，所以判為攻擊→攻擊，用 0.2 秒；再由 Windup 游標的 `LimitPoseBlend` 套上限（Attack2S 片長 1.2 秒、rate 1.521 → 0.25×1.2/1.521 ≈ 0.197 秒）。

「融入還沒完成」只算**換槽**起的融入（`BeginPoseBlend`），不算奔跑中的轉身緩和（turn ease，`FinalizeBoneTransform` 也會設 `BlendStart`）。否則攻擊收尾融完後切到 move、跑了幾秒、轉向時切攻擊，會拿到幾秒前的 attack 當來源，誤給 0.2 秒（巡檢審影子時指出）。做法：`UOmHeroMeshComponent` 加 `bSwitchBlend`，`BeginPoseBlend` 設為 true、turn ease 起融入時設為 false；`IsPoseBlending()` 等於 `BlendStart >= 0 && bSwitchBlend`。

優點：不依賴具體時間門檻；只要姿勢還沒離開攻擊，就算攻擊；idle 已經融完（alpha 到 1）就回到原本的 idle→攻擊 0.1 秒。

### 方案 B：idle 播放不到 `PoseBlendSeconds` 就被攻擊打斷

換到攻擊槽時，若舊槽是 idle 變體、它開始播放到現在不到 `PoseBlendSeconds`，而且更早一個槽是攻擊，就用 `AttackBlendSeconds`。

缺點：要多記一層槽歷史和 idle 開始時間；門檻固定 0.1 秒，和 idle 融入秒數綁在一起，日後改 `PoseBlendSeconds` 會一起變。只處理 idle 夾在中間的情況（方案 A 也涵蓋攻擊→移動一兩個 frame→攻擊之類的情況）。

### 決策

採方案 A。方案 B 列為備案：若方案 A 在回歸時讓其他切換的秒數改變，再改用方案 B。

## 不變的部分

- `bIdleIntoIdle` 仍只看 `ActiveAnimationSlot` 和新槽，idle↔idle 的 0.4 秒不變。
- 新槽不是攻擊時（idle、move、cast、受擊），秒數判斷完全不變。
- `LimitPoseBlend` 的上限與 Windup 時機不變。
- `BeginPoseBlend` 擷取起點的方式不變。
- 只動前端呈現，不動伺服器或 bridge。

## 追蹤

`OM_ANIM_TRACE switch` 這一行加印 `pose_source=<槽名>`，以及判斷用的類別（`attack_into_attack=0/1`），方便驗收時對照。

## 邊界情況

- `attack → idle` 的融入還沒完成就切到 `move`：此時仍在融入中，`PoseSourceSlot` 留在 `attack`。如果 move 的換槽融入也還沒完成就再切攻擊，會判為攻擊→攻擊、用 0.2 秒。這時畫面上確實還混著攻擊姿勢，巡檢 2026-11-24 確認可以接受。
- move 一開始就觸發 turn ease：turn ease 蓋掉換槽融入（`bSwitchBlend = false`），之後切攻擊回到原本的 move→attack 0.1 秒。

## 風險

- 攻擊→idle 的融入還在進行時，如果下一個切換是 cast 或 move，秒數不受影響（只有新槽是攻擊才沿用）。
- 暴擊槽 `critical*` 本來就算攻擊，行為一致。
