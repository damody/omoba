# 錯過出手的前搖在畫面上回到待機（過渡）

## Why

實機錄到「待機後第一下」攻擊，英雄定在出手那一格約 0.15～0.6 秒，沒有出手，也沒有後搖（A rd_i3／rd_i7，阿市、雜賀都有）。
伺服器 `hero_tick` 的機制：前搖計時跨過 0 的那個 tick，計時一定會換成後搖計數；真正的出手（轉成 Backswing、發彈道）卻在後面的分支裡。
那個 tick 如果因為移動優先、施法、回城、沒選到目標或轉向角度太大而沒進分支，出手就被跳過：phase 停在 Windup，計時照走到 Ready。
`AttackVisualState::from_attack` 用「前搖長度＋計時」算進度，夾到滿，前端就把姿勢停在出手格。

出手規則本身（跳過時要清掉序列或下一 tick 再試）會影響傷害和出手時間，記入待使用者決定清單（巡檢 2026-11-24）。決定之前先做畫面過渡。

## What Changes

- `AttackVisualState::from_attack`：Windup 但計時已過出手點（`asd_count >= 0`）時，回報待機，不再回報滿前搖。
- 伺服器端加診斷 log（`OM_ATTACK_TRACE`）：前搖開始、出手、出手 tick 被跳過的原因，以及英雄前搖第一個 tick 的畫面狀態送出。只加 log，不改行為。
- 傷害、出手時間、取消規則、計時都不動。

## Impact

- 程式：`omoba-core/src/runtime/attack_visual_state.rs`（與測試）、`omoba-core/src/runtime/native/tick/hero_tick.rs`、`omoba-core/src/runtime/visibility.rs`（只加 log）。
- 規格：`unit-attack-phase-timing` 新增「錯過出手的前搖不在畫面上停在出手格」。
- 前端：收到待機就照既有規則離開攻擊動作，不需要改。
