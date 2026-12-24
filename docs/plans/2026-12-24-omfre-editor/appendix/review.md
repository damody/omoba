# 兩份 omfre 編輯器提案的審查（唯讀；沒改檔、沒建置、沒執行）

結論：以 mcp-first 為骨幹，縮成約 28 個工具，並把 inspector-first 的「從檔案算出改了什麼」與「微調單」併進來。兩份都漏了三件會直接出錯的事：服務內嵌的內容資料會過期、`.dfs`／`.dss` 是和 omfue 共用的來源、「只有人能核准」在設計上擋不住 AI。

## 0. 我回頭查證的事實

| 項目 | 結果 | 依據 |
|---|---|---|
| `rmcp` 1.5 的 HTTP 伺服器 | 功能存在（`transport-streamable-http-server`），edition 2024，1.95 可用。沒實際編過 | `~/.cargo/registry/src/*/rmcp-1.5.0/Cargo.toml` |
| `dfx-lang` 有沒有位置資訊 | 有。`Value.span` 是位元組範圍，`parser.rs` 237、657 行填入。是否每種節點都填，沒逐一查 | `D:\omoba\omfre\crates\dfx-lang\src\{ast,diag,parser}.rs` |
| `sim::Player` 能否改 Instance | 不能。欄位私有，`instance()` 只回 `&Instance`；使用者參數覆寫只套 Position。要 W4 改 om-tools | `D:\omoba\omfre\crates\om-tools\src\sim.rs` 97、111、160 行 |
| om-game 能否當函式庫 | 能。`lib.rs` 公開 `game`、`stage` 等，`scene_cost.rs` 直接用 `om_game::game::Game` | `D:\omoba\omfre\crates\om-game\src\lib.rs` |
| 後處理來源 | 遊戲寫死 `PostSettings::default()`，沒有檔案來源 | `D:\omoba\omfre\crates\om-game\src\stage.rs` 305 行 |
| `land_to_live` 怎麼看 omfue 路徑 | `omfue/` 下除 codegen、bridge 外，任何路徑都會觸發 UBT | `D:\omoba\scripts\land_to_live.lua` 110–111 行 |
| `fx_gen` 規格的形狀 | 是函式組合：共用色常數、`rgb()` 先乘 0.6 再壓到 1.8 並四捨五入到小數三位、`dark_twin` 把尺寸乘 1.1。沒有任何來源對照輸出 | `D:\omoba\scripts\fx_gen\effects_date.lua` 前 60 行；`fx_gen.lua` 只有第 10 行用 `debug.getinfo` 取自己路徑 |
| 試驗的分層子視窗 | 同程序建立，帶 `WS_EX_NOACTIVATE`、`WS_EX_TRANSPARENT`（滑鼠穿透）。跨程序沒有試驗 | `D:\omoba\omfre\experiments\gpui-trial\app\src\bin\native.rs` 96–108 行 |
| `omoba-status` 為何連不上 | `.mcp.json` 指的 `omb-mcp/target/release/omb-mcp.exe` 不存在 | `D:\omoba\.mcp.json` |
| CPU／GPU 模擬 | `force_cpu` 只在 `like_baseline` 時開，表示另有一條模擬路徑。那條路徑可否重現，沒查 | `sim.rs` 106 行 |

沒查：`material::parse` 有沒有位置資訊、`registry.lua` 與 `fx_family.lua` 的結構、方法論 7.5／7.6 節、cue 在遊戲裡是否會蓋掉特效的 Tint 與 Scale。

## 1. 各自最強與最弱

**mcp-first**
- 最強：
  - 最貼近使用者要的「顯示參數、改參數」。
  - 四級分層（即時／重載／要重編／權威）加三層值。
  - `deliver_plan` 會講明內容雜湊變不變、要不要加版本號。
  - 介面不連結任何引擎 crate。
  - 第 0 階段列出的假設最完整。
- 最弱：
  - 55 個工具且重複，例如 `job_start` 的 `land_dry_run`、`check_live` 和 `deliver_land`、`check_live` 是同一件事。
  - 把 `param_set` 當主要路徑，但 919 個特效中 906 個是 Lua 生成的，AI 實際是改 Lua。
  - 它寄望的「生成值→規格行號」對照不存在，而且規格是函式組合，做不出一對一。
  - `om-tweak` 要六條工作線改約 365 個常數，卻排在中段。

**inspector-first**
- 最強：
  - `source_sync` 從檔案結構算出差異，不靠 AI 申報，符合現行做法。
  - 微調單加讀回核對，是對生成檔唯一務實的回寫。
  - 證據由服務離屏產生並帶雜湊，有 `nondeterministic` 旗標。
  - GPU 單一佇列。
  - 有 Lua 啟動入口，符合 AGENTS.md。
- 最弱：
  - 重心放在收件匣與核准流程，超出使用者要求；使用者沒提審核。
  - 「只有人能核准」無法強制，見第 2 節。
  - 基準用 `git:HEAD`，在這個工作樹會算錯，見第 2 節。
  - 常數與 HUD 樣式第一版直接放棄，「顯示各種參數」少一大塊。

## 2. 和事實矛盾或沒有根據的主張

**mcp-first**
1. 「手寫的 `.dfs`（13 個）」：其中 CueShapes 6 個是 DreamFX 反編譯檔，檔頭寫存檔會重建 UE 資產（params 調查第 1 節）。能原地改的最多 7 個。
2. 「需要 `fx_gen.lua` 多輸出一份來源對照」：規格是函式組合，一個輸出值由多個輸入算出，查證後做不出一對一。這條應直接改成微調單。
3. 第 1 階段就放打光、後處理提供者：特效預覽走 `Studio`，不經 `World::lighting`。這些值要到場景預覽（第 4 階段）才看得到效果，第 1 階段只能列預設值。
4. 「`shot_strip` 與 `om-fx batch` 逐位元組相同」「同一請求兩次相同」：調查只證明固定種子、固定步長。README 第 39 行記的是換種子 0.8% 不過。同種子兩次是否逐位元組相同沒人量過，且有非 CPU 模擬路徑。
5. `run_status` 轉呼叫 `omb-mcp`：它是 bin，沒有函式庫，執行檔目前也不存在。
6. 「GPU 預覽階段上限 4 個」：每個 `Studio::new` 自建一個 Gpu（`studio.rs` 111 行）。沒有任何顯示記憶體數字支持。
7. 音量、設定檔列為「即時」：遊戲不監看 `profile.json`（params 調查第 5 節），只有遊戲內設定畫面會套用。編輯器寫檔不會影響執行中的遊戲。

**inspector-first**
1. 「MCP 呼叫任何等效動作都回 Error：只有使用者能核准」：介面和 AI 走同一個 HTTP、同一個權杖檔；4.2 第 7 點又說人是名為 `human` 的 session。任何 AI 都能自稱 `human`。設計裡沒有分辨機制。
2. 基準取 `git:HEAD`：工作樹長期有別人未提交的修改（目前 `scripts/fx_gen/effects_*.lua` 幾十個檔是 M 狀態；COORDINATION.md 也寫未提交修改常態存在）。別人的改動會被算進這張變更單。omfue 是子模組，HEAD 也要分開取。
3. 「`omfue/DFX`、`DShader` 假設算 live 輸入，一律走 `land_to_live`」：現行 `omfre_fx.lua` 的 text 步驟是 `fx_gen.lua --write` 直接寫（mcp 調查第二節）。走 `land_to_live` 的話，每次改特效文字都會跑 UBT。
4. 「P1 不需要任何引擎改動」：P1 含 `measure`、`baseline_score`，對應的 `dump`、`batch` 本體在 `main.rs`（tools 調查第 2 節）。這和它自己 2.2 第 2 點矛盾。
5. 「核對生成結果確實等於微調單的值」：`rgb()` 會縮放、封頂、四捨五入，人拉的值不一定到得了。要有容差與「到不了」的回報。
6. 微調單「用系統名在 `effects_*.lua` 找行」：數值常在共用常數或輔助函式裡，改一個會連動多個系統。它標了「推測」，但沒有連動影響的檢查。
7. 權杖放 `%LOCALAPPDATA%\omoba-omfre\editor\`：和玩家設定 `…\omoba-omfre\<玩家編號>\profile.json` 同一層，容易被當成玩家資料夾。
8. HUD 樣式與常數「約 400，只顯示」：沒說值從哪來。登記表只有「手寫的小表」，400 個手寫不實際。

**兩份共通**
- 預覽「不低於 120 fps」沿用同程序的 176；跨程序沒量過。子視窗滑鼠穿透，鏡頭操作要由介面轉送，兩份都沒寫。
- 使用者參數列為「即時」（Tint 919、Scale 906）：cue 表也有 Tint、Scale 欄位。遊戲裡是否由 cue 蓋掉 `.dfs` 的預設值，兩份和我都沒查。若會蓋掉，在檢視器調的值進遊戲無效。

## 3. 兩份都漏掉的東西

1. **服務自己的資料會過期。** om-content 是編譯期內嵌的（params 調查事實 2）。服務編好之後，cue 表、呈現資料、`DefaultGame.ini` 就凍結了，AI 改來源後服務仍顯示舊值。需要每次回傳都帶內嵌內容雜湊與磁碟現況的比對，不一致就標「過期」。
2. **服務執行檔會擋別人建置。** 它在主 workspace，常駐時 cargo 無法重建。要比照 AGENTS.md 的 E125，複製到 `target/run-bin` 再執行。
3. **`.dfs`／`.dss` 是和 omfue 共用的來源。** 改了會影響 UE 端（CueShapes 檔頭；記憶檔索引也記有「改 dfs 會擋 build-only」）。AGENTS.md 仍把 omfue 列為要維護的前端。編輯器需要知道一個改動會不會動到 UE 資產。
4. **AI 怎麼看見結果。**
   - mp4 模型看不了，`clip` 與錄影結果要另出帶時間戳的逐格橫排圖。
   - 缺隨時間變化的量測（每格能量曲線），單張圖抓不到「太快消失」。
   - 缺「套上 cue 外觀再預覽」（尺寸、色調、綁定、持續時間），否則檢視器和遊戲對不上。
   - 缺實機錄影的回讀：從 `frames.jsonl` 與 `autopilot-p1.jsonl` 取 cue 時刻的畫面。
5. **非決定性。** 需要雜訊底線：同設定跑多個種子，回報「這次差異是否大於種子雜訊」。每份證據要帶環境指紋：GPU 與驅動、套件雜湊、語料版本、引擎 commit。
6. **成本。** 缺上下文預算（數萬筆參數的分頁、預設精簡欄位、工具分組載入）、每次呼叫的時間與 GPU 上限、`target/editor` 的磁碟成長與保留規則（沒有刪除工具時誰清）、實機錄影的排隊成本（等鎖上限 7,200 秒）與重複送件。
7. **權限與破壞性操作。**
   - 沒有分級能力（讀／預覽／工作區／開子程序），身分只是自報。
   - `job_start` 的參數直通 Lua，要逐種工作定義型別並限制輸出路徑。
   - `job_cancel` 殺掉持有 `live_match` 的程序，會被記成異常中止（AGENTS.md E197）。這是破壞性操作，兩份都當一般取消。
8. **權威邊界要由規則算，不靠人標。** `authority`、要重建誰、要不要加 `SCRIPT_BEHAVIOR_VERSION`，應直接用 `land_to_live.lua` 的 `M.needs` 與 `check_script_version.lua` 同一套路徑規則。
9. **版本相容。** 缺服務與介面的協定版本握手、參數路徑改名後舊紀錄怎麼對、紀錄與變更單的格式版本、`.omrec` 的協定版本與現行引擎不合時的行為、`.omp` 套件與語料文字不同步。
10. **無畫面執行的前提。** `Studio` 需要 Vulkan、DXC、語料與匯出貼圖（`tests/offscreen.rs`）。沒有 GPU 或 GPU 被效能量測占用時，要降級到只解析、HUD 版面查詢、軟體算圖模型預覽，並明說哪些工具不可用。
11. **方法論 7.5、7.6 節沒人讀。** AGENTS.md 規定特效工作逐條檢查，檢查項應由這兩節轉成結構化規則。

## 4. 建議的合併方案

**骨幹用 mcp-first**：無畫面服務（1.95）、獨立介面（1.100）、單一參數登記表、四級分層、每個 session 一層覆寫、工作佇列、`deliver_plan`。介面以「樹＋預覽＋參數表」為主。

**取 inspector-first 的這幾點**
1. `source_sync` 結構比對當主要路徑。`param_set` 只負責預覽試調，以及少數能原地改的檔（`.dsi`／`.dss`、約 7 個手寫 `.dfs`、調校檔）。
2. 生成檔一律走微調單加讀回核對，加容差與連動影響清單。放棄 mcp-first 的來源對照。
3. 讀取與出圖工具都帶 `view`（基準或候選）。
4. 證據由服務產生並綁狀態雜湊，附 `nondeterministic` 旗標。
5. GPU 單一佇列並回報等待時間，取代「4 個階段」。
6. Lua 啟動入口 `scripts\omfre_editor.lua`。
7. 出圖可選已打包材質。
8. 介面的並排、分割、閃爍、差異四種比較，與滑桿上的基準刻痕。
9. `ui_state`、`ui_focus`。

**兩份都要改的**
- 基準用「開始編輯時的檔案內容快照」，不用 `git:HEAD`。
- 變更單保留為「一組改動加證據」的資料夾，但不做收件匣與核准流程。核准只是記錄欄位。誰的同意算數由使用者決定（inspector-first 自己列在 7.2 第 2 點）。
- 拿掉所有能寫 live 的工具，只留清單與 dry-run。
- `om-tweak` 延到最後。先做一個不改引擎的替代：用 grep 列出常數的值與位置，只顯示。

**階段**
1. 補完第 0 階段剩下的驗證：跨程序子視窗、同種子可重現性、cue 是否蓋掉使用者參數、`DFX`／`DShader` 的放回規則。
2. 唯讀服務：登記表、出圖、量測、結構比對、過期偵測。
3. 即時試調與介面（需 W4 改 om-tools 的 `Player`）。
4. 場景預覽與調校檔（需使用者同意新增這份檔）。
5. 檢查、微調單、交付清單。
6. 常數覆寫與 cue 覆寫口。

## 5. MCP 工具清單

**刪掉**
- `run_status`（mcp-first）：`omb-mcp` 已有，且無函式庫可轉呼叫。
- `land`（inspector-first）與 `deliver_land` 的非 dry-run：寫 live，且核准門擋不住。
- `record_start`（inspector-first）：和工作佇列重複。
- `param_hold`、`session_follow`、`view_attach`（mcp-first）：只給介面用，走介面私有通道，不放進 AI 的工具目錄。

**合併**
| 原本 | 合併成 |
|---|---|
| `tx_begin`、`tx_commit`、`tx_abort`、`param_set_many` | `param_set`（陣列，一起成功或失敗） |
| `tx_undo`、`tx_redo`、`changeset_undo`、`changeset_redo` | `undo`（帶方向與步數） |
| `fx_tree`、`material_info`、`content_get` | `entity_get` |
| `shot`、`shot_strip`、`scene_shot`、`model_shot` | `shot`（帶目標與時刻表） |
| `stage_set`、`stage_time`、`stage_camera` | 併入 `shot` 的參數；即時預覽狀態只留給介面 |
| 8 個 `check_*`、`baseline_score`、`live_consistent`、`cue_replay` | `check_list` 加 `check_run(suites)` |
| `cost` | `measure` |
| `writeback_verify`、`deliver_manifest`、`deliver_patches`、`change_save` | `materialize`（寫工作區、讀回核對、回傳清單與微調單） |
| `deliver_plan`、`deliver_commit_paths`、`commit_plan` | `deliver_plan` |
| `job_start` 的 `land_dry_run`、`check_live` | 只留在工作佇列，各有自己的參數型別 |

合併後約 28 個。

**缺少**
1. `status`：服務版本、引擎 commit、套件雜湊、內嵌內容雜湊與磁碟是否一致、GPU 可用性、哪些工具降級。
2. `source_sync` 與 `entity_diff`：mcp-first 完全沒有。
3. `gen_impact`：改一個 Lua 規格後，`fx_gen` 輸出有哪些系統變了。
4. `noise_floor`（或 `shot` 的多種子模式）。
5. `shot` 的 cue 情境參數：套上 cue 的尺寸、色調、綁定、時間。
6. `frames_strip`：把錄影或 mp4 轉成帶時間戳的逐格橫排圖。
7. `journal_query`：查某參數的改動歷史。
8. `rules_get`：方法論 7.5、7.6 的結構化檢查表。
9. `tuning_export`：調校檔未獲同意前，把打光與後處理的試調值匯出成數值表。
10. `workspace_usage`：各 session 的磁碟用量與可清項目（只列不刪）。
11. `job_cancel` 要拆出「會中斷持鎖程序」的情況，預設拒絕並說明後果。