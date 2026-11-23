# 普攻暴擊在前搖開始時決定並告訴前端

## Why

使用者 2026-11-24 決定「改到攻擊開始」：暴擊要在普攻一開始就決定，前端才能從前搖開始就播 critical 槽的動作。

伺服器其實已經在前搖開始（`AttackPhaseCue` → `rules::attack::windup`）擲暴擊、存在 `AttackRecord`，發出時（`handle_projectile` 的 `launch_critical`）也沿用同一個結果。
但送給前端的 `AttackPhaseFx.is_critical` 一直是 `hero_tick` 寫死的 `false`，所以實機從來不播暴擊動作。

## What Changes

- `handle_attack_phase_cue` 在 `rules::attack::windup` 擲完之後，用這次攻擊紀錄裡的暴擊結果填 `AttackPhaseFx.is_critical`。
- 暴擊率公式、數值、擲骰串流都不動，發出與傷害沿用同一個紀錄，不再另外擲一次。
- 前搖被取消或換目標時，這次攻擊的紀錄連同暴擊一起作廢；下一次前搖重新擲。
- 兵線、野怪、塔的瞬發攻擊（`damage_tick` 的 `rules::attack::instant`）不變。

## Impact

- 程式：`omoba-core/src/runtime/native/game_processor.rs`（`handle_attack_phase_cue` 與測試）。
- 規格：`unit-attack-phase-timing` 的取消條款，從「出手點之前不擲、不報暴擊」改成「前搖開始就決定並告訴前端，取消時作廢」。
- 前端：`AttackPhaseFx.is_critical` 為真時播 critical 槽，不需要改。
