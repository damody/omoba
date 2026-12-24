# 角色邏輯與資料熱重載設計：重建一位英雄，帶同一個情境回到同一個時間點

日期 2026-12-24。這份設計只根據四份唯讀調查寫成；我自己只另外搜過編輯器計畫 `docs\plans\2026-12-24-omfre-editor\README.md` 的關鍵字，沒建置、沒執行。標「假設」的都還沒驗證。

## 0. 主張

- **主路徑不做局中替換。** 改完後只重編那一位英雄，用新 DLL 從頭建一個新世界，照同一份情境腳本快轉到指定時間點，再交給人看或交給 AI 量。
- **理由是狀態問題直接消失。** 進行中的技能、buff、召喚物、冷卻全部由新邏輯重新跑出來，沒有「舊狀態給新程式解讀」這件事。
- **不做快照還原。** 現在沒有完整世界快照（`omb\src\lockstep\snapshot_producer.rs:59-80` 只有位置與血量），`Channel`、`Windup`、`BuffStore` 也沒有序列化。補齊它的成本高，而且快照正好會把舊狀態帶進新邏輯。
- **既有的局中替換（M3' ②）保留當次要選項**，不再擴充，只補一個必要的洞（見 2.4）。
- 名詞：以下把「同一個程序裡用一組固定的 script 模組與內容，從頭建起的一個世界」叫做一個**世代**（epoch）。

## 1. 使用情境與量化目標

| 情境 | 誰用 | 從存檔到看到效果 | 依據 |
|---|---|---|---|
| A. 無畫面：改一位英雄的程式或 `v3.lua` 數值，跑情境拿結果 | AI 為主 | 目標 10 秒內；只改數值 5 秒內 | 文件記載重編 2.4～7.4 秒（`execution-status.md:1573-1579`）；載入 194 個 DLL 與快轉的時間是假設，P0 要量 |
| B. 有畫面：同上，開著的用戶端回到同一招的出手前 | 人與 AI | 目標 15 秒內 | 重編 8 秒內，加上重建世代、快轉、用戶端重新接上（後三項是假設） |
| C. 呈現資料（出手秒數、cue 外觀） | 人與 AI | 目標 2 秒內，不重編 | 要先把內嵌改成可覆寫（第 4.2 節） |
| D. `scripts\lua_data` 的模擬資料（道具、地圖、經濟） | 較少 | P4 目標 20 秒內；在那之前是全部重建 | 全部重建的總時間沒有文件記載，P0 要量 |

- 情境長度上限先訂 30 秒遊戲時間（1,800 tick）。
- 快轉速度目標是展示舞台規模下至少 20 倍實時（假設，P0 量）。

## 2. 邏輯怎麼換

### 2.1 建置：只編一位英雄

- 沿用 `scripts\hero_hot_reload.lua:96-98` 的指令：`cargo build -p hero_<id> --profile dev-hot --features hero_<id>/compiled-content-only`。`dev-hot` 設定在 `scripts\Cargo.toml:39-44`。
- 把「建置＋複製成新檔名＋算 SHA-256」抽成 Lua 模組 `scripts\hero_dev_build.lua`，讓 A、B 兩條路共用。只用 Lua，符合 AGENTS.md。
- 刪掉 `hero_hot_reload.lua:85-91` 找 `scripts\v3_rust.lua` 的那一步。那個路徑不存在，產生碼實際由各英雄的 `build.rs` 執行。
- 輸出在 `scripts\target\dev-hot\`，不是 launch 取用的 `debug`／`release`（E124），所以不影響別的 session 的 launch。
- 編譯錯誤要整理成「檔案、行號、訊息」回傳。產生碼的錯誤盡量對回 `docs\character_pipeline\packages\<英雄>\v3.lua`（能對到多準是假設）。

### 2.2 世代的模組清單

- 每個世代一個資料夾 `<run>\artifacts\scripts-epoch-<n>\`，裡面一份 `scripts-manifest.json`。
- 清單項目加一個選用的 `path` 欄位，指到實際檔案：沒換的 193 個指回 `<run>\artifacts\scripts\`，換掉的指到 `scripts-hot\<package>.<generation>.dll`。這樣不必每次複製整組。
- 載入器照舊逐檔核對 SHA-256、模組名、順序（`omoba-core\src\scripting\loader.rs:186-264`）。`path` 欄位只在開發場次接受，其他情況遇到就拒絕。
- 換掉的 DLL 仍要過 `content_marker` 檢查（`loader.rs:321-330`）。只改 `v3.lua` 或英雄 Rust 不會動到 `lua_data`，標記不變，所以過得了。

### 2.3 情境 A：無畫面

1. 建置（2.1）。
2. 寫出新世代的清單（2.2）。
3. 開一個新的 `moba_headless` 程序，`--scripts-dir` 指向世代資料夾，帶情境檔與種子。
4. 跑到情境的觀察點為止，輸出結果 JSON 後結束。

- 每次都是新程序，所以沒有卸載、檔案鎖、全域清單被蓋回的問題。
- headless 批次不需要 `live_match` 機器鎖（E197），可以和別人的實機局並行。
- 要補的東西：`moba_headless` 目前沒有吃情境腳本的入口。新增 `--scenario <檔>`，內容用現成的 `ShowcaseConfig`（`omoba-core\src\runtime\native\moba_match.rs:463-534`）加排程施法；結果另外輸出一份事件摘要（施放是否成立、傷害、掛上的 buff、召喚物、冷卻）。

### 2.4 情境 B：有畫面的開發場次

後端程序不重開，在同一個程序裡換世代：

1. 工具寫請求到 `<run>\artifacts\scripts-hot\`，沿用現有的請求檔與結果檔格式（`hero_hot_reload.lua:105-131`），多一個欄位 `mode: "restart"`。
2. 後端在 tick 邊界收到請求（現有輪詢，`omb\src\state\script_hot_reload.rs:17`、`core.rs:564-602`），停止步進。
3. 用新世代的清單整組載入。沒換的檔案路徑相同，只會拿到已映射的那份（`loader.rs:298-299`）；只有換掉的那個真的載入。
4. 丟掉舊世界，照開局同一條路建新世界，套同一份情境與種子。
5. 不限速、不送封包，快轉到觀察點前 1 秒。
6. 對每個副本送「新世代」通知，內含世代編號、模組清單（模組名、SHA-256、檔案路徑）、內容覆寫雜湊，再送該隊的 bootstrap（開局用的整隊初始資料，`core.rs:1511-1527`）。
7. 用戶端副本收到後照斷線重連的路徑重建（`omoba-client-runtime\src\runtime.rs:241` 的 `bootstrap_with`），但改用通知裡的清單載入，不讀原目錄。
8. 後端內的旁觀副本同樣用新清單重啟（`observer_validation.rs:344-389`）。
9. 恢復 60 Hz 步進。

- 這個做法順便補上調查找到的兩個洞，因為模組清單變成世代的一部分，不再只存在於某一個 tick 的封包：
  - 重新建立的副本退回舊 DLL。
  - 已載入清單被旁觀副本蓋回（`loader.rs:160-164`）。
- 既有的局中替換（`mode: "inplace"`）成功後，也要把新檔記進當前世代的清單，之後重連或旁觀副本重啟才會載到對的檔。這是對 M3' ② 唯一的修改。
- 假設：bootstrap 帶的資料足夠讓副本從局中任意 tick 接續並通過檢查點比對。依據是 `omfre\docs\status\W10.md:18` 記載中途重連測試通過；bootstrap 的欄位範圍調查沒查。

### 2.5 靜態連結的用戶端

- 開發場次只支援從目錄載入 DLL 的用戶端。
- 靜態連結目前只有 Android（`omfre\android\app\src\runtime.rs:31`）。它連開發場次時，現況是被 `SCRIPT_MODULES_HASH_MISMATCH` 擋下；改成專用的錯誤碼，訊息直接說「開發場次不支援靜態連結用戶端」。
- omfre 桌面用戶端推定走目錄載入（搜不到設成靜態連結的地方），但實際啟動環境調查沒查，列為 P0 確認項。
- 手機上要看新邏輯，仍然是重編 `.so` 重裝，不在這份設計範圍。

### 2.6 舊 DLL 的卸載與檔案鎖

- **不卸載。** abi_stable 不支援安全卸載，維持現況（`registry.rs:38-39`）。
- 情境 A 每次新程序，沒有累積。
- 情境 B 的後端與用戶端每換一次多映射一個英雄 DLL。訂上限 200 次，超過就回傳「請重開場次」。單個 DLL 的大小沒查，上限數字是假設。
- 檔案鎖：執行中的程序只映射 `scripts-hot\` 裡帶世代編號的複本，`scripts\target\dev-hot\` 的建置輸出不會被鎖。
- 場次結束時清掉 `scripts-hot\` 與世代資料夾。

## 3. 執行中的狀態

### 3.1 主路徑：全部重建

| 狀態 | 換的當下怎麼處理 |
|---|---|
| 進行中的技能（前搖、引導、投射物） | 不保留。新世界從頭快轉，由新邏輯重新產生 |
| buff、被動、`on_learn` 掛的永久效果 | 不保留。新世界重新學技能、重新掛 |
| 召喚物 | 不保留 |
| 冷卻、充能、魔力 | 不保留，由情境腳本重新決定 |
| 塔的樣板與升級登記表 | 建世界時照開局流程重建，沒有「熱替換漏跑」的問題 |

- 「同一個時間點」的定義是情境的觀察點，可以是 tick，也可以是事件（例如「第 2 次施放成立後 0.5 秒」）。
- 新邏輯可能讓前面的過程不同（例如替身提早死掉），觀察點前的狀態不保證和上一版一樣。這是預期行為；結果裡附「和上一次相比哪些事件不同」。
- 情境用宣告式腳本（站位、等級、排程施法），不用錄下來的原始輸入重播，邏輯改了也還能跑。原始輸入紀錄（`accepted_input_log.rs`）只當作「把手動操作轉存成情境」的來源。

### 3.2 局中替換（次要選項）的已知行為，照實告知不修

- 進行中的引導與投射物用舊參數跑完，但到期呼叫的是新程式。
- 排程列不會取消（設計文件 `m3-rust-codegen-design.md:134` 要求取消，`apply_hot_swap` 沒做）。
- 已掛的 buff 不重套；塔的登記表不重建。
- `hero_reload` 用 `inplace` 時，回傳值固定帶這四條警告。要乾淨結果就用 `restart`。

### 3.3 ABI 或資料結構改了

工具先分類，再決定能不能走快路：

| 改動 | 偵測方式 | 處理 |
|---|---|---|
| 只改既有技能的程式或 `v3.lua` 數值 | 身分雜湊與註冊清單都相同 | 快路 |
| 新增、刪除技能或單位，改 id | 身分雜湊不同（`loader.rs:301-312`）或 `replace_module` 拒絕（`registry.rs:137-142`） | 回 `needs_full_rebuild`，列出要重建的東西 |
| 動到 `scripts\script-abi` | abi_stable 的版本與 layout 檢查失敗（`loader.rs:291-296`） | 同上，host 與全部 DLL 都要重建 |
| 動到 `ability_kit` | 建置時 cargo 會連帶重編該英雄；其他英雄仍是舊的 `ability_kit` | 回警告：只有這位英雄用新版，交付前要全部重建 |
| buff payload 的 JSON 形狀改了 | 不必偵測 | 主路徑下世界是新的，沒有舊 payload |

## 4. 資料怎麼熱重載

### 4.1 英雄技能數值：跟著英雄 DLL 走（已可行）

- 作者來源是 `docs\character_pipeline\packages\<英雄>\v3.lua`，由該英雄的 `build.rs` 產生成常數。改它等於走第 2 節的快路。
- 開發期間**不重跑** `hero_author.lua build`。一跑就會改 `scripts\lua_data\templates\authored_heroes.lua`，整份內容雜湊跟著變，全部都要重建。
- 代價是 host 內嵌的那份（說明文字、`extras`）在開發期間是舊的。工具比對 `v3.lua` 與 `authored_heroes.lua`，不一致就回「說明文字與介面數值未更新」的警告。
- 未決：冷卻、耗魔這類欄位執行時讀 DLL 常數還是 `omoba-template-ids` 的 `ability_const`，調查沒查。讀後者的欄位，改 `v3.lua` 不會生效。P0 要逐項查清楚，並列成表給工具用。

### 4.2 呈現資料：改成檔案可覆寫（P3）

- 現況全部是建置期內嵌，而且 `lua_data` 的呈現欄位也算進內容雜湊（`omoba-content-model\src\lib.rs:1472-1483`）。
- 做法分兩步：
  1. **不在 `lua_data` 的呈現資料**（`omfue\Config\DefaultGame.ini` 的 cue 設定、兩張 cue 表、`omfre\crates\om-content\data\*.json`）：omfre 的 `om-content` 在開發場次多讀一層覆寫檔，啟動時與收到重載通知時套用。這些不進內容雜湊，後端與 DLL 不必動。
  2. **在 `lua_data` 裡的呈現欄位**（例如 `templates\heroes.lua` 的 `impact_tick`）：一樣走 omfre 端的覆寫檔，不改 `lua_data` 本身，所以雜湊不變。
- 覆寫檔的格式與存放位置和編輯器計畫的調校覆寫層（README 第 40 行起）用同一套，不另外發明。
- 要永久生效時，由 AI 把覆寫併回 `lua_data` 或 ini，再走 `land_to_live` 與全部重建。
- 注意：出手秒數若同時影響模擬（攻擊前後搖由 `omoba-template-ids` 的 `AttackTimingConst` 提供），那是模擬資料，歸 4.3。
- 範圍：只做 omfre。Unreal 端執行期怎麼讀 ini 調查沒查，這裡不處理。

### 4.3 `lua_data` 的模擬資料：內容快照（P4，先過關卡再做）

- 現況是改一個值，`omoba-template-ids`、`omoba-core`、`omobab`、client runtime、194 個 DLL、bridge、om-content 全部要重建。
- 不走舊的 Lua 資料熱重載（`omb\src\state\dev_lua_hot_reload.rs`）。原因：它和 `compiled-content-only` 互斥，要把 Lua 虛擬機帶進每個執行檔與每個 DLL；很多規則它明確拒絕；沒看到通知副本的程式。
- 提案：
  1. 寫一支建置期工具，執行 `lua_data` 一次，把求值後的內容寫成一個**內容快照**檔（檔名帶雜湊）。產生邏輯和 `omoba-template-ids\build.rs` 用同一份。
  2. host 與每個 DLL 在建世代時讀這個快照，蓋掉內嵌值。入口比照現有的 `Manifest.dev_reload_runtime_lua_content`（`scripts\script-abi\src\manifest.rs:33-61`），改成收快照路徑與雜湊。
  3. 只在建世代時讀，不在局中刷新。所以舊機制那一大串「這類資料不能熱重載」的限制（`runtime_content.rs:878` 起）不適用。
  4. id 結構（身分雜湊）仍然必須相同；新增英雄、技能、道具 id 一律全部重建。
- **關卡**：內嵌值現在是 Rust 常數。能不能改成「可被快照覆蓋的讀取函式」而不拖慢正式路徑，要先看 `omoba-template-ids\src\runtime_content.rs` 的結構才知道（假設它已有 `active_*` 這層間接，依據是 `lib.rs:2067-2075` 的 `active_story_by_name`）。P4 開工前先做這個調查，不可行就維持全部重建。
- 在 P4 之前，工具對這類改動照實回報「需要全部重建」與預估時間。

### 4.4 內容雜湊與握手在開發模式下怎麼處理

- 新增第三種握手模式「開發場次」，只在後端以開發場次啟動時使用。比對四樣：
  1. 內容目錄的身分雜湊（id 結構）。
  2. 當前世代的模組清單雜湊（每個檔的 SHA-256）。
  3. 內容快照雜湊（P4 之前固定等於內嵌的資料雜湊）。
  4. 世代編號。
- 這取代現在「有 `OMB_SCRIPT_HOT_DIR` 就強制檔案雜湊」的做法（`omb\src\transport\kcp_transport.rs:250-261`）。
- 啟動前檢查（E125，`run_artifacts.lua:352-390` 比對執行檔內嵌的標記）不改，基底執行檔仍必須和 authority 的內容雜湊一致。
- 預設握手（內容版本）與 `SCRIPT_BEHAVIOR_VERSION` 不動。把開發期間的改動交付時，照 AGENTS.md 跑 `scripts\check_script_version.lua`，該加一就加一。

## 5. 不同步檢查在熱重載時的行為

- **不暫停比對。** 換世代時世界是新的，檢查點比對（每 120 tick，`team_projector.rs:164`）從新世代的第一個檢查點重新開始。
- **額度按世代歸零，只限開發場次：**
  - 用戶端的 60 秒 3 次與整局 8 次（`omoba-client-runtime\src\divergence.rs:16-20,47-53`）。
  - 後端的 `max_retries`（`authority_recovery.rs:352-395`）。
- **額度用完不結束程序，只限開發場次。** 改成凍結當前世代，把第一個不一致的 tick 與元件寫進結果檔，等下一次重載。世代內出現不同步代表新邏輯本身不確定（例如用了未排序的雜湊表走訪），這正是要回報給作者的東西。
- **版本標記：**
  - 輸入紀錄檔每個世代開頭寫一行 `epoch_start`，含世代編號、每個模組的 SHA-256、內容快照雜湊、情境 id、種子。
  - 封包與不同步回報都帶世代編號；編號不符的封包直接丟掉，不計入額度。
- **情境 A 的確定性檢查：** 同一情境跑兩次，比對 `single_lane_replay_digest`（`moba_headless.rs:456-480` 已有同類比對）。預設開，可關掉省時間。

## 6. 只在開發模式開放的界線與防呆

- **單一開關。** 啟動參數 `--dev-session`（取代並涵蓋 `--script-hot-reload`），設環境變數 `OMB_DEV_SESSION=1` 與 `OMB_SCRIPT_HOT_DIR`。沒設時，這份設計新增的所有路徑都不啟用。
- **沒開時的成本**維持現況：每 30 tick 一次「有沒有設目錄」的判斷。
- **run 目錄標記。** 開發場次在 run 目錄寫 `dev-session.json`。下列工具看到它就拒絕，或在輸出上標「開發場次，不可用於驗收」：
  - 效能量測 `verify_moba_local_baseline`（它另外拿 `target\locks\performance`）。
  - HBFF（`scripts\run_hbff.lua`）、展示錄影（`record_hero_spotlight.lua`、`omfre_run_spotlight.lua`）。
- **反向檢查。** 效能量測與正式啟動路徑啟動前，檢查環境沒有 `OMB_DEV_SESSION`、`OMB_SCRIPT_HOT_DIR`，有就拒絕。
- **機器鎖。** 情境 B 是實機局，照常拿 `live_match`（E197），不巢狀拿、不手動刪鎖。情境 A 是 headless，不拿。
- **清單的 `path` 欄位、開發握手模式、額度歸零、額度用完不結束**，四樣都只在 `OMB_DEV_SESSION=1` 生效，各有一個單元測試確認沒開時行為不變。
- **live 輸入的規矩不變。** `scripts\lua_data` 的永久修改仍然經 `land_to_live`（E143）。開發期間的試調走覆寫檔或快照，不直接改 live 的 `lua_data`。
- **發佈包。** 假設：發佈用的 omfre 執行檔可以用編譯選項整個拿掉開發場次的程式。是否值得多一種建置組合，列為未決。

## 7. 和 AI 優先編輯器的 MCP 怎麼接

- 編輯器計畫 README 第 34 行寫「遊戲執行檔沒有熱重載」，全文沒提既有的 script 熱替換。這份設計落地後要回去改那一段，並把下列工具加進它第 6 節的 MCP 介面。
- 工具放在編輯服務（暫名 `omed`）。`omb-mcp` 維持只查詢（它的工具清單調查沒查）。
- 耗時的工具照編輯器計畫的工作排程，先回工作 id，再查結果。

| 工具 | 輸入 | 回傳 |
|---|---|---|
| `hero_build` | 英雄 id | 是否成功、建置秒數、DLL 的 SHA-256、世代檔名、改動分類（3.3 的表）、編譯錯誤清單（檔案、行號、訊息） |
| `hero_reload` | 英雄 id、場次、`mode`（`restart` 預設／`inplace`）、情境、觀察點 | 新世代編號、生效 tick、各階段秒數、每個副本的結果（名稱、角色、是否套用、錯誤）、警告；不能走快路時回 `needs_full_rebuild` 與原因 |
| `data_reload` | 範圍（`presentation`／`hero_values`／`content`）、改了哪些檔或鍵 | 實際變動的鍵、歸到哪一類、採取的動作（覆寫、重編一位英雄、需要全部重建與預估時間）、未更新的地方（例如說明文字） |
| `scenario_run` | 情境、英雄、種子、觀察點、是否驗確定性、對照基準 | run 目錄、摘要雜湊、事件摘要（施放、傷害、buff、召喚物、冷卻）、和基準的差異、不同步資訊（無，或 tick 與元件）、總秒數 |
| `scenario_list`／`scenario_save` | 無／場次與時間範圍 | 情境清單；把場次裡的手動操作轉存成情境檔 |
| `dev_session_start`／`status`／`stop` | 地圖、英雄、情境 | run 目錄、世代編號、連線中的副本、已換幾次、離上限多遠 |
| `hero_materialize_check` | 英雄 id | 交付前清單：要不要重跑 `hero_author.lua build`、`SCRIPT_BEHAVIOR_VERSION` 要不要加一、要重建哪些東西。只回清單，不代做 commit 與 land |

- 設計文件原訂「熱替換後跑該英雄的 conformance 情境」沒有實作。接法：`scenario_run` 能直接吃 `docs\character_pipeline\tools\v3_scenarios.lua` 的情境。
- 現在這些情境只能在 `scripts\base_content\src\v3_conformance_tests.rs` 裡跑，英雄以 rlib 連進測試，改一位英雄要重編測試執行檔（時間沒查）。要把情境的佈置與動作邏輯搬到 headless 也能用的地方；搬得動多少是假設。

## 8. 分階段工作包與驗收

**P0 量測與確認（不改行為）**
- 量：194 個 DLL 的載入秒數、headless 每秒能跑幾 tick、全部重建總時間、conformance 測試重編時間。
- 查：omfre 桌面的 script 來源；冷卻與耗魔等欄位讀哪一份；bootstrap 的欄位範圍；產生碼有沒有靜態狀態。
- 順手修：`hero_hot_reload.lua` 的失效步驟、`registry.rs` 過時的檔頭註解。
- 驗收：一份數字表；第 1 節的目標依實測修訂。

**P1 無畫面迴圈（情境 A）**
- `hero_dev_build.lua`、世代清單與 `path` 欄位、`moba_headless --scenario` 與事件摘要、`hero_build` 與 `scenario_run` 兩個 MCP 工具。
- 驗收：
  - 改稻姬（hero_a02）一個回血數值，從存檔到拿到結果，連續 10 次都在 10 秒內，結果裡的數值跟著變。
  - 同一情境跑兩次摘要雜湊相同。
  - 故意新增一個技能 id，工具回 `needs_full_rebuild`，不當掉。
  - 同時有別人的實機局在跑，不受影響、也不影響對方。

**P2 有畫面的開發場次（情境 B）**
- `--dev-session`、後端換世代、「新世代」通知、用戶端與旁觀副本用清單重建、開發握手模式、額度歸零與凍結、`hero_reload` 與場次工具。
- 驗收：
  - authority、2 個旁觀副本、2 個用戶端，連續重載 20 次，0 不一致。
  - 重載後讓一個用戶端斷線重連，仍然 0 不一致（現況這裡會退回舊 DLL）。
  - `inplace` 替換後重連，同樣 0 不一致。
  - 靜態連結用戶端得到專用錯誤碼。
  - 從存檔到畫面回到出手前，15 秒內。
  - 沒開 `--dev-session` 的標準 headless 對局，修改前後摘要雜湊相同；效能基準在雜訊範圍內。

**P3 呈現資料覆寫**
- omfre `om-content` 的覆寫層與重載通知、`data_reload` 的 `presentation` 範圍。
- 驗收：改一位英雄的出手秒數與一個 cue 外觀，2 秒內在畫面生效；後端與 DLL 沒有重建；內容雜湊不變。

**P4 模擬資料內容快照（先過 4.3 的關卡）**
- 驗收：改一個道具數值，20 秒內在新世代生效，authority 與副本 0 不一致；正式路徑的效能基準不變。

**P5 收尾**
- conformance 情境接進 `scenario_run`、`hero_materialize_check`、更新編輯器計畫 README 與 AGENTS.md。

P1 做完就能滿足「快速編輯快速測試」的大部分需求，建議先做到 P1 再決定 P2 的優先度。

## 9. 風險與未決問題

**風險**
- **載入 194 個 DLL 的時間未知。** 太慢的話情境 A 的 10 秒目標達不到。備案是 headless 改成常駐程序、在程序內換世代（和情境 B 同一套）。
- **bootstrap 不足以從局中接續。** 這會讓情境 B 的第 6 步失敗。備案是從 tick 0 開始送，用戶端自己快轉。
- **除錯符號檔被鎖。** 除錯器附著時可能鎖住建置輸出旁的符號檔，下一次連結失敗。備案是 `dev-hot` 不產生除錯資訊（目前設定沒查）。
- **多個 session 共用工作區。** `docs\character_pipeline\packages` 與 `scripts\target` 是共用的；兩個 session 同時改同一位英雄或同時 cargo 建置會互相等或互相蓋。`hero_hot_reload.lua` 有 `--target-dir`，但新目錄第一次建置要編共用層（時間沒量）。
- **開發期間說明文字與介面數值是舊的**（4.1）。只能靠警告，不能自動修。
- **只重編一位英雄時，其他英雄用的是舊的 `ability_kit`**（3.3）。交付前沒全部重建會出現只在整合時才看得到的差異。
- **新邏輯讓情境走樣**，觀察點前的狀態和預期不同。靠事件差異回報，不保證能自動判斷。
- **記憶體只增不減**（2.6），上限數字待 P0 量過 DLL 大小再訂。

**未決問題（需要使用者或後續調查決定）**
1. 情境 B 要不要做？如果 AI 是主要使用者，P1 加上離屏出圖可能就夠。
2. Unreal 前端要不要支援開發場次？這份設計只涵蓋 omfre。
3. 模擬資料（4.3）值不值得做內容快照，還是接受全部重建。要等 P0 量出全部重建時間再判斷。
4. 發佈包要不要用編譯選項拿掉開發場次的程式。
5. `v3.lua` 的試調要不要也走私人副本，避免改到共用工作區。產生器能不能指定別的 package 路徑沒查。
6. 既有的局中替換要不要補上「取消舊排程」。這份設計選擇不補，只加警告。

## 附：這份設計引用但沒有親自讀過的部分

- 除了編輯器計畫 README 的關鍵字搜尋，所有檔案路徑與行號都轉引自四份調查，沒有重新核對。
- `omoba-status` 連線工具這次連線失敗，沒有用到。