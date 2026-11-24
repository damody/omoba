---
name: vfx-design
description: omoba 技能特效與角色動作設計的方法論。設計、重做或修改任何技能特效（Niagara、scripts/fx_gen、cue、狀態外觀）或角色動作（FlowHMR 動補、普攻／施法／暴擊動作）之前一定要先用。
---

# 技能特效與動作設計

使用者 2026-11-14 指示：所有角色的特效與動作，都要照這份方法論設計與驗收，不得跳過。

1. 先讀 `docs/character_pipeline/vfx-design-method.md` 全文，並且逐條檢查第 7.5 節的使用者驗收規則。
2. 照流程做：
   - 方向卡：評分軸與元素分數。
   - 由分數推導設計。
   - 招式設計模板：動機、強度、參考、設計、實現。
   - 材質品質規則。
3. 每個角色寫一份設計文件：`docs/character_pipeline/vfx-design/<角色>.md`。已完成的角色可以當範例，例如 honda、date、saika。
4. 驗收：
   - 三方並排：舊版、新版、ALICE 參考。
   - 1:1 放大截圖。
   - 示範影片一招一段，再加普攻；有暴擊的加一段暴擊。
   - 自評分數。
5. 動作：需要新動作或武器模型時，交給 FlowHMR 動補那條線；動作的時機同樣要配合特效的時間軸。
6. 時間軸、分層、尺寸可另外參考 ALICE 的 `<ALICE_Old>\.agents\skills\alice-vfx\SKILL.md`（「定規格」與「通則」；`<ALICE_Old>` 是 ALICE 舊專案在本機的 clone 位置）。
7. 使用者的新意見，整理成規則補進方法論第 7.5 節與修訂紀錄。
