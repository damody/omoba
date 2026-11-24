# 攻擊之間夾極短 idle 時，下一招仍用攻擊→攻擊的融入秒數

## Why

玉子驗收服部連攻時發現（2026-11-24，ia12）：`AttackJ8G → idle → Attack2S` 這一段，畫面在第 196→197 格一格內從低身弓步直接站起並轉身（`target/fxgen/ia12_sheets/hattori_a_idle_a2s_196.jpg`）。同樣的姿勢差，`AttackJ8G → Attack2S` 直接相接時花 3 格才慢慢起身（`hattori_a_to_a2s_27.jpg`）。

`OM_ANIM_TRACE`（`target/fxgen/ia12_hattori_atk/run/p1/ue-p1.log`）顯示：

| 錄影格 | 切換 | `blend_from seconds` | 備註 |
|---|---|---|---|
| 27.1 | `attack -> attack_2` | 0.200（`LimitPoseBlend` 後 0.197） | alpha 每個遊戲 frame +0.08 |
| 195.5 | `attack -> idle` | 0.100 | 只過 1 個遊戲 frame（alpha 0.17）就被打斷 |
| 196.1 | `idle -> attack_2` | 0.100 | `vs_ref_mean=26.1`（攻擊收尾為 26.4），alpha 每 frame +0.17，0.1 秒融完 |

融入起點沒有問題：`UOmHeroMeshComponent::BeginPoseBlend`（`OmFistGrip.cpp:164-178`）擷取的是當下顯示的姿勢（`GetComponentSpaceTransforms`），`vs_ref_mean` 26.1 和攻擊收尾的 26.4 幾乎一樣。問題在秒數：`AOmAnimatedUnitActor` 換槽時（`OmAnimatedUnitActor.cpp:380-390`），只用「上一個槽名稱」和「新槽名稱」判斷：

- 攻擊→攻擊（槽名含 `attack`／`critical`）：`AttackBlendSeconds` 0.2
- idle 變體互切（`idle`／`idle_2`／`idle_3`）：`IdleVariantBlendSeconds` 0.4
- 其他：`PoseBlendSeconds` 0.1

中間夾了一個只播 1 個遊戲 frame 的 idle，上一個槽就變成 `idle`，於是下一招被當成一般切換，只用 0.1 秒融入。可是這時畫面上仍有約 83% 是攻擊姿勢。

影響範圍：伺服器在兩次攻擊之間空出一兩個 tick 時，前端就會先切到 idle 再切到下一招。所有近戰（以及任何收尾姿勢和下一招起手差很多的）普攻連段都可能出現這種一格起身或轉身。

## What Changes

- 換槽決定融入秒數時，「上一個」改看**畫面上的姿勢主要來自哪一類**，不再只看上一個槽名稱：前一段融入還沒完成時，沿用前一段的來源類別。
- 只影響「新槽是攻擊、而且畫面姿勢實際來自攻擊」的情況，這時改用 `AttackBlendSeconds`。idle 變體互切、攻擊→idle、移動、施法、受擊等其他切換的秒數不變。
- 攻擊融入原本的上限照舊：Windup 游標知道片長與 rate 後，`LimitPoseBlend` 把融入限制在不超過 `max(PoseBlendSeconds, AttackBlendShareMax × 片長 / rate)`（`OmAnimatedUnitActor.cpp:1084-1089`）。
- 純前端呈現：伺服器時序、普攻游標、命中格、cue 都不變。

## Impact

- omfue：`Plugins/OmRuntime/Source/OmRuntime/Private/OmAnimatedUnitActor.cpp`（換槽判斷）、`Public/OmFistGrip.h` 與 `Private/OmFistGrip.cpp`（`UOmHeroMeshComponent` 新增「換槽融入是否還在進行」的查詢，不算奔跑中的轉身緩和）。屬 omfue C++ live 輸入，照規則以影子檔交玉子 `land_to_live`，之後 build-only＋HBFF。
- 不動 bridge、codegen、`scripts/lua_data`、伺服器。
- 驗收：重錄服部連攻（含 `AttackJ8G → idle(<0.1 s) → Attack2S`），並回歸 idle↔idle、攻擊→攻擊、idle→攻擊、移動→攻擊各一段。
