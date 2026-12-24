# 角色管線：資料、動作、特效一條龍

這份是 omoba 角色從資料到動作、特效進遊戲的**唯一入口**。這裡只寫順序、檢查點和該看哪份文件，細節都在連結的原文件；兩邊不一致時以原文件和程式現行行為為準，並回頭修這份。

| 文件 | 內容 |
|---|---|
| [schema/README.md](schema/README.md) | 角色、技能、道具資料（package schema v3） |
| [flowhmr-mocap.md](flowhmr-mocap.md) | Grok 影片 → FlowHMR → UE 動畫；第 9 節全角色重製 |
| [flowhmr-prompts.md](flowhmr-prompts.md) | 拍片提示詞庫（很大，用搜尋找英雄，不要整份讀） |
| [weapon-in-mocap.md](weapon-in-mocap.md) | 武器方向納入動補：追蹤、抬 3D、寫進動畫、驗收紀錄 |
| [weapon-groups.md](weapon-groups.md) | 97 位英雄的武器分組、各組缺口與推進順序 |
| [showreel-workflow.md](showreel-workflow.md) | 作品集風動作工作流（2026-12-14 定案）：一位英雄從列槽、生成、動補到進遊戲的完整步驟與門檻 |
| [motion-handoff/README.md](motion-handoff/README.md) | 動作製作方法交給新引擎 omfre（2026-12-24）：哪些步驟綁 Unreal、要補什麼、現行硬規則、剩下的英雄 |
| [vfx-design-method.md](vfx-design-method.md) | 特效設計方法論：評分軸、推導、模板、材質、驗收（7.5、7.6） |
| [vfx-generator-pipeline.md](vfx-generator-pipeline.md) | 特效生成管線與 `fx_pipeline.lua` 一條龍 |
| [vfx-design/](vfx-design/) | 各英雄的特效設計文件（`<英雄>.md`） |
| [vfx-alice-reference-map.md](vfx-alice-reference-map.md) | ALICE_Old 特效與 omoba 的參考對照 |
| [../plans/2026-11-13-vfx-element-registry.md](../plans/2026-11-13-vfx-element-registry.md) | 元素指紋登記表（還留在 docs/plans） |

## 0. 共用機制（每一步都適用）

- **live_match 鎖**：FlowHMR 的 infer、render、diag 與特效錄影都用 GPU，會先取得機器的 `live_match` 鎖（[flowhmr-mocap.md 4.7](flowhmr-mocap.md#47-一條龍)、[vfx-design-method.md 第 1 節第 5 步](vfx-design-method.md#1-流程)）。等鎖用 `--wait-live-lock <秒>`，不要繞過。
- **`target/flowhmr/BUILD_PAUSE`**：特效 session 建置資產時建立這個檔、建完刪除；檔案存在時 `flowhmr_clip.lua` 不啟動任何 Unreal（render 或 commandlet），檔案內容寫是誰在建置（`scripts/flowhmr_clip.lua` 的 `wait_build_pause`）。
- **Grok 重拍要使用者本人同意**：凡是會呼叫 Grok 生成影片或首格的步驟，都要先取得使用者本人同意，巡檢或其他 session 不能代為同意（[weapon-groups.md 推進順序](weapon-groups.md#推進順序計畫凡是用到-grok-的步驟都要先取得使用者本人同意)）。
- **commit**：通過才 commit，只提交自己的檔案，不 push。資產（`.uasset`）不進版控，live 輸入走 `land_to_live`。

## 1. 角色資料

1. 英雄、技能、道具寫成 package schema v3：`packages/<package>/v3.lua`、`items/*.lua`。結構與驗證見 [schema/README.md](schema/README.md)、[schema/v3.md](schema/v3.md)，寫法見 [schema/v3-authoring.md](schema/v3-authoring.md)。
2. 技能的 cue 名稱來自這裡；特效（第 3 段）與動作槽（第 2 段）都對著這份資料的技能與 cue 做。

## 2. 動作：依武器分組動補

**主線（使用者 2026-11-17）：「所有人的動作要依武器分別動補」。** 每位英雄的動作照武器類別分組做，同一組共用握法、追蹤規則和驗收方式。完整的 97 位英雄對照、各組缺口與推進順序在 [weapon-groups.md](weapon-groups.md)。

### 2.1 每組各自要有的設定

| 項目 | 設定在哪 |
|---|---|
| 遊戲武器 mesh、握點 `grip`、長度、`center_z`、`roll`／`twist` | `scripts/lua_data/templates/moba_tripo_hero_visuals.lua` 的 `weapons` 表 |
| 尖端方向 `tip_sign`（弓改用弦側 `mesh_string_side`） | `scripts/flowhmr_ue_retarget.py` 的 `TIP_SIGN` |
| 武器類別、Grok 道具描述、握法提示詞 | `scripts/flowhmr_styles.lua` 的 `M.WEAPONS`、`M.HEROES`、`M.GRIP`（mesh 對類別：`M.MESH_CLASS`） |
| 拍片的武器顏色（改色重拍） | 提示詞（[flowhmr-mocap.md 4.1](flowhmr-mocap.md#41-生成影片)）；檢查時 `flowhmr_weapon_check.py --prop-color` |
| 追蹤規則 `prop_track --kind` | `scripts/flowhmr_clip.lua` 依類別自動選：katana／nodachi／tanto → `blade`，matchlock → `gun`，bow／short_bow → `bow`，great_spear／cross_spear → `spear`，其餘 → `haft` |
| 逐格驗收 | `scripts/flowhmr_weapon_check.py`（`--kind auto`：玉子、稻姬用 `bow`，其餘 `line`） |

### 2.2 現有五組

英雄與武器的對應讀自 `flowhmr_styles.lua`（`M.HEROES`）與 `moba_tripo_hero_visuals.lua`（`weapons`）。

| 武器組 | 英雄 | 類別（styles） | 遊戲 mesh、握手（visuals） | prop_track kind | 尖端／正反 |
|---|---|---|---|---|---|
| 弓 | 玉子（tamako） | short_bow | weapon_hankyu，hand_l，grip 0，roll 180 | bow | 弦側 mesh_string_side（弦在 +Z） |
| 單手刀 | 佐佐木小次郎（sasaki_kojiro） | katana | weapon_katana，hand_r，length 1.15，grip −0.40 | blade | TIP_SIGN 1.0 |
| 雙手刀 | 伊達政宗（date_masamune）、淺井長政（asai_nagamasa） | katana（`close_hands`：雙手併握柄時才雙手持） | weapon_katana，hand_r，grip −0.40；伊達另有槍的 set（weapon_matchlock） | blade | TIP_SIGN 1.0 |
| 火槍 | 雜賀孫市（saika_magoichi） | matchlock | weapon_matchlock，hand_r，grip −0.30，along fingers | gun | TIP_SIGN 1.0 |
| 長槍 | 本多忠勝（honda_tadakatsu）、真田幸村（sanada_yukimura） | great_spear、cross_spear | weapon_tonbokiri（length 2.2）、weapon_jumonji（length 1.7），hand_r，grip −0.15 | spear | TIP_SIGN 1.0 |

注意：單手刀和雙手刀在資料上都是 `katana`，目前沒有欄位區分，只靠各片的動作分（[weapon-groups.md 補充說明](weapon-groups.md#補充說明)）。

### 2.3 全部武器類別（摘要）

| 類別 | 英雄數 | 遊戲有 mesh 的英雄 | 備註 |
|---|---|---|---|
| katana | 37 | 6（weapon_katana） | 31 位缺 mesh／grip |
| fan | 14 | 0 | 沒有 mesh、沒有專用 kind |
| tanto | 8 | 0 | |
| great_spear | 7 | 2（weapon_tonbokiri） | |
| staff | 7 | 0 | |
| cross_spear | 4 | 2（weapon_jumonji） | |
| war_axe | 4 | 4（weapon_war_axe） | 斧面朝向未定義 |
| unarmed | 4 | 不需要 | 只做身體動補 |
| naginata | 3 | 0 | 刃面朝向未定義 |
| nodachi | 2 | 0 | 刃面朝向未定義 |
| caster | 2 | 不需要 | 只做身體動補 |
| bow | 1 | 1（weapon_yumi） | |
| club | 1 | 0 | |
| dual_pistol | 1 | 1（weapon_flintlock） | kind 要改 gun 並支援雙手 |
| matchlock | 1 | 1（weapon_matchlock） | |
| short_bow | 1 | 1（weapon_hankyu） | |

新英雄照武器歸進對應的組；沒有 mesh 的類別要先補 Tripo 靜態武器並寫進 `weapons` 表，才能做武器動補。

### 2.4 每支動作片的步驟

1. **Grok 拍片**：拍法規則看 [flowhmr-mocap.md 4.1](flowhmr-mocap.md#41-生成影片)，提示詞在 [flowhmr-prompts.md](flowhmr-prompts.md) 與 `flowhmr_styles.lua`。2026-11-17 起加上：
   - 換角度：側面或 3/4 側面，武器整支在畫面內，不讓武器或人物處於難動補的角度（刀尖、槍口朝鏡頭不行，人不能被木頭人擋住）。
   - 攻擊要像攻擊：明確的揮擊或刺擊和收招；數字通過但不像那一招，一樣不通過。
   - 武器可以改色重拍：高對比單色，長槍的槍桿和槍頭分兩色。
   - 握點寫進提示詞，和遊戲掛武器的握點一致（`M.GRIP`）。
   - 重拍前要使用者本人同意（第 0 段）。
2. **FlowHMR 推論 → bake**：[flowhmr-mocap.md 4.2、4.3](flowhmr-mocap.md#42-推論)；整組英雄見第 9 節（`scripts/flowhmr_hero_set.lua`）。
3. **retarget 到英雄骨架**：[flowhmr-mocap.md 4.5](flowhmr-mocap.md#45-重定向到英雄骨架)。一條龍指令見 [4.7](flowhmr-mocap.md#47-一條龍)。
4. **武器動補**：用 `flowhmr_prop_track.py` 從原片量武器軸，`flowhmr_ue_retarget.py` 的 `weapon_aim` 寫進主手骨。方法、各 kind 的修正、輸出格式見 [weapon-in-mocap.md 第 2、3 節](weapon-in-mocap.md#2-選定方案線段模型人體接觸約束li-2019-的簡化版)。
5. **逐格武器檢查**：`flowhmr_clip.lua diag` 產生診斷渲染，再跑 `python -I scripts/flowhmr_weapon_check.py --name <片> --hero <英雄> --out <資料夾>`。判定以程式現行行為為準（下表為 2026-11-17 的預設值）：

   | 規則 | 值（參數） |
   |---|---|
   | 取樣間隔 | 每 0.1 秒一格（`--every 3`，30 fps） |
   | 單格容許差 | ≤ 10°（`--limit 10`） |
   | 整支通過門檻 | 通過格 ≥ 10/13（`--min-pass`）、失敗格 0 |
   | soft 格上限 | pass_view、picture disagreed、end_on_pass 合計 ≤ 1/3（`--soft-max`）；超過就要人工看並排影片或修追蹤 |
   | FlowHMR 視角差 | > 30° 直接失敗，不算未定（`--gross 30`） |
   | 刀尖反向 | 遊戲與原片的尖端方向差 > 90° 判失敗 |
   | 刻意後座 | 追蹤標出的後座格（`recoil`）列出但不算失敗 |
   | 正對鏡頭 | 遊戲與原片都在視線 20° 內時改比 3D（`--end-on 20`），算 soft 格 |

   人工判定的格要在回報和並排影片上標明（例如玉子攻擊片的紅框、橘框，見 [weapon-in-mocap.md 第 5 節](weapon-in-mocap.md#5-驗收紀錄)）。
6. **add-to-game**：`flowhmr_clip.lua add-to-game` 送進 omfue（`OmWeaponAim` 吃 `weapon_aim` 與 `side_axis`）。已有 Mixamo 片的英雄要照 [flowhmr-mocap.md 第 6 節](flowhmr-mocap.md#6-放進遊戲omfue) 的接法，否則舊片會被刪。
7. **並排影片**：左原片、右遊戲，時間對齊，輸出到 `target/驗收影片/武器動補/<英雄>_<片名>.mp4`，所有英雄放同一層，不分子資料夾。驗收規則見 [flowhmr-mocap.md 9.20.1](flowhmr-mocap.md#9201-驗收規則2026-11-16-使用者最優先)。

## 3. 特效

每位英雄走一次，一批只做一位（[vfx-design-method.md 第 1 節](vfx-design-method.md#1-流程)）。

1. **方向卡與評分**：[第 2 節](vfx-design-method.md#2-方向卡的評分軸)。含元素指紋（對照[元素登記表](../plans/2026-11-13-vfx-element-registry.md)）、動作與武器。
2. **由分數推導設計**：[第 3 節](vfx-design-method.md#3-由分數推導設計)、強度與分層 [第 4 節](vfx-design-method.md#4-強度時間與分層)。
3. **招式模板**：每個 cue 照 [第 5 節](vfx-design-method.md#5-招式設計模板) 寫進 `vfx-design/<英雄>.md`；材質照 [第 6 節](vfx-design-method.md#6-材質品質規則)。
4. **fx_gen 原始碼**：`scripts/fx_gen/effects_<英雄>.lua`，共用形狀在 `kit.lua`、`forms.lua`，cue 登記在 `registry.lua`。檔案位置見 [第 8 節](vfx-design-method.md#8-檔案位置)；ALICE 參考見 [vfx-alice-reference-map.md](vfx-alice-reference-map.md)。
5. **生成與錄影**：`tools\lua\lua.exe scripts\fx_pipeline.lua --hero <id>`（gen、build、record、report），見 [vfx-generator-pipeline.md「新內容一條龍」](vfx-generator-pipeline.md#新內容一條龍新增英雄技能道具時2026-11-10)。錄影前會取得 live_match 鎖。
6. **7.6 精緻度自查**：層次、三段節奏、細節、光、1:1 質感，送件前自己做同格並排（[7.6](vfx-design-method.md#76-精緻度驗收軸2026-11-16使用者你要讓特效盡量做好一點我感覺太簡陋了)）；使用者歷次驗收意見見 [7.5](vfx-design-method.md#75-使用者驗收意見整理出的規則2026-11-13本多雜賀伊達第一次驗收)。
7. **vfx-review 驗收**：由獨立的驗收子對話依 [第 7 節](vfx-design-method.md#7-驗收) 與 7.6 逐招打勾。
8. **commit**：通過才 commit。共用樣板（`kit.lua`、`forms.lua`、母材質）和英雄參數（`effects_<英雄>.lua`、`registry.lua` 該英雄的列）分開 commit，文件、示範影片、比對圖跟著英雄那筆。

## 4. 動作換了就重錄特效對時間

動作片重做（例如武器動補重烘）後，特效放出格要重新核對：對齊鬆弦、揮擊到底這類關鍵格，不能早到（[7.6 第 8 條](vfx-design-method.md#76-精緻度驗收軸2026-11-16使用者你要讓特效盡量做好一點我感覺太簡陋了)）。

找格號分兩步、兩邊互相核對：

1. 用 autopilot 的 `spotlight_cast` 找到是哪一段（R 被拒絕幾次都看得出來）。
2. 用該段的 cue log 時間或畫面確認實際格號。`spotlight_cast` 的 t 是下指令的時間，比實際施放早（武藏 k4 的 R：t×30＝760，實際第一斬在 780），不能直接當格號。

不能沿用舊錄影的格號。
