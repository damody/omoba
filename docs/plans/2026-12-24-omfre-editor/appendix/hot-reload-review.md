# 兩份熱重載設計的審查（2026-12-24，唯讀；沒建置、沒執行）

這次我實際重讀的檔：`omoba-core\src\scripting\loader.rs` 全文、`scripts\hero_hot_reload.lua` 全文、`scripts\script-abi\src\manifest.rs` 全文、`omoba-core\src\runtime\native\scripting\registry.rs:1-300`、`omb\src\state\script_hot_reload.rs` 全文、`omb\src\state\core.rs:555-700`、`omb\src\state\accepted_input_log.rs:1-90`、`scripts\ability_kit\src\module.rs` 全文、`scripts\Cargo.toml:1-44`、`omoba-template-ids\src\runtime_content.rs:1-260`、`omoba-core\src\runtime\authority_recovery.rs:340-434`、`omoba-core\src\runtime\observer_validation.rs:335-394`、`omoba-core\src\runtime\filtered_specs.rs:1200-1229`、`omb\src\transport\kcp_transport.rs:244-261`、`scripts\moba_role_launch.lua:576-625`、`execution-status.md:1568-1581`，另加幾個搜尋。其餘行號轉引自調查，沒重核。`omoba-status` 連線工具連不上，沒用到。

## 0. 結論

- 兩份不是二選一。fast-restart 的無畫面迴圈（情境 A）最快交付、風險最低；live-swap 的「換版紀錄隨開局與重建送出」是有畫面時非補不可的洞。
- 兩份都漏了一個現有工具的錯誤（見 2.3 第 1 點，讀程式推得，沒實跑）：同一局熱換第二位不同英雄時，請求檔名會撞。這直接擋住使用者要的「單獨換掉任一個角色」，應該最先修。
- live-swap 的玩法資料覆寫（4.3）有一句和程式不符，成本被低估。
- fast-restart 的「同程序換世代」（2.4）沒有任何現成程式佐證，卻沒標成假設，是它風險最高的一段。

## 1. 兩份各自最強與最弱

### live-swap

最強：
- 缺口清單和程式對得上。`record_loaded` 整份覆寫 `LOADED`（`loader.rs:160-164`）；換版只在當 tick 的封包宣告（`filtered_specs.rs:1213-1220`）；通知帶的是本機路徑（`hero_hot_reload.lua:114-115`、`loader.rs:346`）。
- 防呆最完整：編譯標記、啟動前拒絕、效能量測拒絕、驗收腳本拒絕、握手旗標。
- 資料分三類、各走各的路，並指出同一數值有兩份（DLL 與 `authored_heroes.lua`）。
- 明講不往 `Manifest` 加欄位。這有依據：`manifest.rs:36` 是 `missing_field(panic)`。

最弱：
- 4.3 的玩法覆寫包建立在一個讀錯的介面上（見 2.1 第 1 點），而且要求全部 194 個 DLL 加各執行檔另建一組開發版。這個總時間沒人量過，卻排在階段二。
- 3.2、3.3 的狀態處理（三種模式乘九類狀態、排程指紋）工作量大，且依賴「BuffStore 的列能可靠對回來源技能」這個未驗證假設。
- 全程依賴實機局。同一台機器同時間只能有一組實機局（AGENTS.md E197），開發局長時間占著機器鎖會擋住其他 session。設計只寫「照常取得鎖」，沒處理這個衝突。
- 階段一有六個工作包，使用者要等全部做完才有感。

### fast-restart

最強：
- 用重建世界繞開狀態問題，3.1 的表每一列都不需要新程式。
- 情境 A 每次新程序、不拿機器鎖，不會碰到卸載、檔案鎖、`LOADED` 被蓋回。
- P1 就可交付，並明講做完 P1 再決定 P2。
- 對既有局中替換照實列四條警告，不假裝它乾淨。

最弱：
- 2.4「後端程序不重開，在同一個程序裡換世代」：丟掉舊世界、照開局流程重建、對副本送新世代。我沒查到後端有局中重建世界的現成路徑（沒查完整），設計也沒標假設。旁觀副本是獨立的訊息迴圈（`observer_validation.rs:338-394`），換世代前要先讓它們停下來重建，設計沒提。
- 4.3 的內容快照在情境 B 與自己矛盾（見 2.2 第 3 點）。
- 不補局中替換的洞，只加警告。但使用者要的「改完幾秒看到」在有畫面時就是局中替換。重跑 30 秒情境再接回用戶端（目標 15 秒，三項是假設）不會比已實測的 8.3 秒快。
- 防呆比 live-swap 薄，沒有執行檔層級的標記，只靠環境變數與 run 目錄標記檔。

## 2. 和程式矛盾、或沒有根據的主張

### 2.1 live-swap

1. **4.3「把它的參數從『Lua 根目錄』改解讀成『覆寫包路徑』，不改函式簽名」**：前提錯。
   - 那個參數現在是「預期雜湊」，不是根目錄：`registry.rs:268` 傳 `expected_hash`，`ability_kit\src\module.rs:26-32` 當雜湊比對。根目錄由各 DLL 自己呼叫 `content_root()` 取得（`runtime_content.rs:200`）。
   - 用 `compiled-content-only` 建的 DLL，這個進入點是直接回錯的空殼（`module.rs:42-48`）。
   - 整個 `runtime_content` 模組只在 `runtime-lua-content` 下編譯（`omoba-template-ids\src\lib.rs:858-861`）。
   - 所以「重用舊結構」等於把這個模組從該編譯選項拆出來，不是改解讀。
2. **4.3「搜這個檔沒有 mlua，假設求值與套用已分開」**：只對一半。`runtime_content.rs:1-5` 直接引用 `crate::lua_content::load_content`，求值在另一個模組。沒有 `mlua` 字樣不代表套用端不帶 Lua。`lua_content` 內部我沒讀。
3. **4.3 沒提記憶體**：`RuntimeSnapshot.content` 是 `&'static RuntimeContent`（`runtime_content.rs:44`），每次重載的舊快照不釋放。每個 DLL 各有一份，一次重載就是 194 份加 host。
4. **3.4 與風險 2「panic 跨 DLL 邊界能不能安全接住沒查；開發局要在 dispatch 外層接住」**：外層已經有。`dispatch.rs:5` 的檔頭與 785、853、890、934、1011、1046、1103、1177、1345 等行都包了 `catch_unwind`，`damage_pre.rs:118` 也是。真正沒查的是 DLL 內的 panic 會不會在 abi_stable 的邊界就被轉成中止程序；我也沒查。
5. **2.5「不卸載的理由之一是排程列、投射物可能還在同一個 tick 內用到舊程式」**：沒根據。`replace_module` 之後用 id 查到的就是新物件（`registry.rs:143-149`）。程式自己寫的理由是「abi_stable never unloads」（`registry.rs:116`）。
6. **2.1「`scripts\ability_kit` 每個 DLL 各自靜態連一份（`scripts\Cargo.toml:3-13`）」**：引用的那幾行只是 workspace 成員清單。正確依據是 `ability_kit\src\module.rs:23-24`。
7. **階段零第 1 項「2025 年 10 月的 8.3 秒」**：年份錯，紀錄在 `execution-status.md:1573` 的 2026-10-29。另外那次是在「tree-hot 影子」建的（同檔 1577 行），不是共用的 `scripts\target`。
8. **5「每次換版成功後兩邊計數歸零」**：可行，但後端現在沒有任何歸零的地方。`consecutive_failures` 只在 `authority_recovery.rs:276,373,389` 增加，初始化在 168 行。這是新增行為，不是調參數。

### 2.2 fast-restart

1. **2.2「只改 `v3.lua` 或英雄 Rust 不會動到 `lua_data`，標記不變，所以過得了」**：只在不重跑 `hero_author.lua build` 時成立。既有熱替換刻意不比內容標記：`loader.rs:298-300` 的註解與 `execution-status.md:1576` 都寫「改數值會改 data hash」。世代整組載入走的是 `check_content`（`loader.rs:321-330`），比局中替換嚴格。標記一變，`restart` 被拒而 `inplace` 能過，兩種模式能接受的 DLL 不一致。設計沒寫這個差異。
2. **2.3「`moba_headless` 目前沒有吃情境腳本的入口」**：部分不符。角色計畫本身有 `showcase` 欄位（`omoba-core\src\runtime\native\moba_match\bots\plan.rs:46`），而調查記載 headless 已有 `--role-plan`。headless 是否照著跑 showcase，我沒查。要新增的可能只有事件摘要輸出。
3. **4.3 第 3 點「只在建世代時讀，不在局中刷新，所以那串限制不適用」**：情境 A（新程序）成立，情境 B 不成立。內容存放是每個模組一個程序全域的 `OnceLock`（`runtime_content.rs:22`）。同程序換世代等於對已載入的存放再載一次，現有入口 `reload_dev` 一定先跑 `ensure_compatible_with`（`runtime_content.rs:203`）。
4. **4.3 的關卡「假設已有 `active_*` 這層間接」**：我查了，間接層確實存在，塔、英雄、小兵的數值、顯示、攻擊前後搖、英雄配招都有（`omoba-template-ids\src\lib.rs:1828-2000`）。但每一處都包在 `runtime-lua-content` 下。所以答案是「結構有，但綁在會帶 Lua 的編譯選項上」。
5. **風險「除錯符號檔被鎖……目前設定沒查」**：`dev-hot` 已設 `debug = "none"`（`scripts\Cargo.toml:44`），這項不成立。
6. **2.4 第 7 步「照斷線重連的路徑重建，但改用通知裡的清單載入」**：`planned_modules` 現在拒絕含路徑分隔符的 `file`（`loader.rs:258-260`）。設計有說要加 `path` 欄位，方向沒錯；但這是放寬一道現有的安全檢查，驗收應包含「非開發場次遇到 `path` 一律拒絕」。

### 2.3 兩份共同的錯

1. **都說既有工具可直接沿用，沒看到請求檔名會撞**（讀程式推得，沒實跑）。
   - 世代編號按「該英雄的 DLL 檔名」計數（`hero_hot_reload.lua:60-69`），請求檔名卻只有世代編號（同檔 111-112 行）。
   - 同一局先換英雄甲（`request-1.json`），再換英雄乙時，乙的世代也是 1。後端看到 `request-1.result.json` 已存在就跳過（`script_hot_reload.rs:43`）。
   - 工具把 `.partial` 改名到已存在的 `request-1.json`，在 Windows 上預期失敗（`hero_hot_reload.lua:116` 的 assert）。工具還會讀到舊的結果檔，誤報成功。
   - 單元測試只測同一個英雄（`script_hot_reload.rs:91-96`）。
2. **都說場次結束要清掉 `scripts-hot`**。輸入紀錄的 `script_swap` 行記的是絕對路徑（`accepted_input_log.rs:50-52`），headless 重播靠 `--hot-swap TICK=MODULE=PATH`。清掉後那一局就不能重播。
3. **都說「重連的副本退回舊版」，漏了另一種**（讀程式推得，沒實跑）。換版後重開的用戶端程序 `LOADED` 是空的，`declared_scripts` 宣告的是目錄裡將載入的那組舊雜湊（`loader.rs:93-105`）。開發局強制檔案雜湊（`kcp_transport.rs:256-257`），所以它在握手就被拒，不是加入後不同步。live-swap 的「世代不同由後端補發日誌」能涵蓋，但驗收只寫了斷線重連。

## 3. 兩份都漏掉的東西

- **型別佈局檢查的範圍**。`init_root_module`（`loader.rs:291-296`）只驗 script-abi 的版本字串（`manifest.rs:67`）與型別佈局。以 JSON 字串過界的東西不在檢查內：技能中繼資料 `def_json`、buff payload。兩條路對壞 JSON 的處理還不同：一般載入記錯後略過該技能（`registry.rs:87-96`），熱替換整個拒絕（`registry.rs:128-129`）。
- **`dev-hot` 與 release 行為不同**。`dev-hot` 繼承 `dev`（`scripts\Cargo.toml:39-44`），整數溢位檢查與 debug 斷言是開的。正式用 release，溢位會繞回。權威端與副本載同一個檔，不會不同步；但開發局試出來的結果不保證等於交付版。兩份的「空覆寫等於正式版」「修改前後摘要相同」驗收都沒涵蓋。
- **script 持有的靜態資料**。每個 DLL 的 `omoba-template-ids` 有自己的全域存放（`runtime_content.rs:22`，只在 `runtime-lua-content` 下）。新載入的英雄 DLL 帶的是它編譯當下的內嵌內容，可能和 host 與其他 193 個不同；`load_hot_module` 刻意只比身分雜湊（`loader.rs:301-312`）。同一筆資料有多個版本並存，沒有工具能列出誰是哪一版。host 是否保存從 DLL 借來的 `&'static str`：沒查。
- **跨 DLL 的記憶體**。`_retired` 是每個 `ScriptRegistry` 各一份（`registry.rs:38-39`）。同一個程序裡有權威端加每隊一個旁觀副本，各自重新載入、各自留引用。fast-restart 的「上限 200 次」、live-swap 的「100／500 世代」都沒算這個倍數。
- **熱替換的檔案工作在 tick 執行緒上做**。`apply_hot_swap` 讀整個 DLL 算 SHA-256 再載入（`loader.rs:346-351`），呼叫點在步進前（`core.rs:564-602`）。那一 tick 會變長，可能被記成效能尖峰。兩份都沒提。
- **檔案鎖**。複製用一般寫檔（`hero_hot_reload.lua:109`）。兩個工具同時對同一局送請求沒有互斥。防毒或索引程式暫時鎖檔的情況：沒查。
- **輸入紀錄的檔頭可能已是換版後的清單**。紀錄檔可能在第一次換版時才建立（`core.rs:594-595` 的 `get_or_insert_with`），而檔頭寫的是當下的 `script_modules()`（`accepted_input_log.rs:29-33`），那時 `record_module_swap` 已跑過。紀錄檔平常在哪裡建立，我沒查。
- **`ability_kit` 改動只有警告**。更實用的做法是讓工具列出哪些英雄 DLL 因此過期，一次重建後在同一個 tick 一起換。後端一次輪詢本來就能處理多筆請求（`core.rs:580-590`），前提是先修 2.3 第 1 點。192 位英雄用 `dev-hot` 全建要多久，沒人量過。
- **道具 DLL**。兩份都說先禁止，但沒給理由。`replace_module` 其實處理了道具別名（`registry.rs:146-148`）。已裝備道具的 `on_equip` 效果不會重跑，這才是該寫下來的限制。
- **行為版本號**。兩份都只說交付時跑 `check_script_version.lua`。漏的是：熱替換局強制檔案雜湊，`SCRIPT_BEHAVIOR_VERSION` 整局沒被比對過，開發者在熱重載期間看不到「該加一」的提示。
- **哪個前端**。AGENTS.md 寫 `omfue` 是唯一維護的前端（2026-10-05），這次任務與編輯器計畫以 omfre 為主。兩份的呈現覆寫都只做 omfre，把 Unreal 列未決。這需要使用者確認，而且會決定「幾秒看到」是在哪個畫面上。
- **omfre 用戶端怎麼進熱重載局**。`omfre` 內搜不到 `OMB_SCRIPTS_DIR`、`ScriptSource::`（除了 Android 那一行）；`moba_role_launch.lua` 裡搜不到 om-client 字樣。omfre 的啟動腳本有沒有轉送 `--script-hot-reload`、有沒有設 scripts 目錄，我沒查，兩份也都列未查。這是第一件該實測的事。

## 4. 建議的合併方案與先後順序

原則：先修現有的、先交付不需要機器鎖的、最後才碰全部重建。

### 第 0 步（最快，預估半天到一天）：讓現有機制真的能用在任一位英雄

- 修請求檔名相撞：檔名帶模組名，或全目錄共用一個遞增編號。補一個兩位英雄的測試。
- 刪掉 `hero_hot_reload.lua:84-92` 的失效產生步驟。兩份都同意。
- 結果檔加各段耗時；加 `--watch`，先用每 500 毫秒比對修改時間的版本，不必等 lua-host 加監看能力。
- 確認 omfre 與 UE 的啟動腳本有把 `--script-hot-reload` 帶到，實機跑一次，重量 8.3 秒是否還成立。
- 換下來的 DLL 不要刪，改成以 SHA-256 命名留在 run 目錄，重播才找得到。
- 做完後，使用者在開著的局裡存檔，約 3 到 10 秒生效，任一位英雄都可以。這就是「單獨換掉一個角色」。

### 第 1 步：無畫面迴圈（採 fast-restart 的情境 A）

- 先試最省的做法：調查記載 `moba_headless` 已有 `--hot-swap TICK=MODULE=PATH`。在 tick 0 換，等於整局都用新 DLL，不必先做世代清單與 `path` 欄位。開局時已用舊程式跑過的出生或學技能掛鉤會不會造成差異，我沒查，要先驗；不行再做 fast-restart 2.2 的清單。
- 先確認 `--role-plan` 帶 `showcase` 在 headless 是否已生效，再決定要不要 `--scenario`。
- 新增的只有事件摘要輸出與 `scenario_run` 包裝。
- 做完後，AI 改完自己驗，不占機器鎖，可以和別人的實機局並行。

### 第 2 步：補局中替換的三個洞（採 live-swap 的 2.3）

- 換版紀錄隨開局、重連、旁觀副本重建一起送，建立後先套用再步進。
- `LOADED` 分基底與覆寫兩層。
- 握手對「換版後才啟動的用戶端」補發紀錄，不要拒絕。
- 狀態處理先不做指紋與三種模式。預設維持現況並附 fast-restart 3.2 的四條警告。要乾淨狀態時，讓開發局直接開在展示舞台上，用現成的 `ShowcaseResetHero` 重置後再放一次，不必把清理邏輯抽出來。
- fast-restart 2.4 的同程序換世代先不做。

### 第 3 步：呈現資料覆寫（兩份一致，可和第 1、2 步並行）

- 只動 omfre 的 `om-content`，不進內容雜湊，不必動後端與 DLL。
- 順便把熱換後技能說明仍是舊值的問題接上。
- 要不要做 Unreal，請使用者決定。

### 第 4 步：玩法資料，先量再決定

- 先做兩份都列的清查：冷卻、耗魔、英雄基礎數值各讀哪一份。`AbilityDef` 本身有 `cooldown` 與 `mana_cost` 欄位（`omoba-core\src\ability_meta.rs:54-55`），熱替換會用 DLL 的中繼資料重建技能表（`loader.rs:357`）；但 DLL 產生這份中繼資料時取自哪裡，我沒查。
- 量全部重建的時間。
- 能跟著英雄 DLL 走的數值優先搬過去。這會動模擬行為，要加 `SCRIPT_BEHAVIOR_VERSION`，需使用者同意。
- 剩下的才評估覆寫包或內容快照。間接層已存在但綁在 `runtime-lua-content`（見 2.2 第 4 點），真正的工作是把它從帶 Lua 的選項拆出來，並解決每次重載不釋放的記憶體。

### 第 5 步：MCP 包裝、防呆補齊、編輯器計畫文件更新

- 防呆採 live-swap 第 6 節的表。
- 資料雜湊拆成玩法與呈現兩個，影響正式路徑，需使用者同意。

### 建議延後或不做

- 排程指紋、開發世代折進檢查點、跨機傳 DLL、額度改寫。額度是不同步真的發生才需要，而同機、同檔的熱替換有 0 不同步的實測紀錄。
- Android 熱重載。

## 5. 現在就有、不要重做的部分

- **只編一位英雄並換進執行中的局**：`scripts\hero_hot_reload.lua`、`dev-hot` 設定（`scripts\Cargo.toml:39-44`，已關除錯資訊）、`--target-dir`。
- **開局開關**：`--script-hot-reload`（`moba_role_launch.lua:36,589`、`run_moba_split_local.lua:28,134`）設 `OMB_SCRIPT_HOT_DIR`。
- **權威端在 tick 邊界套用**：`core.rs:564-602`、`script_hot_reload.rs`。一次輪詢可處理多筆請求，並回寫結果檔。
- **副本同 tick 換**：`filtered_specs.rs:1213-1220`。
- **替換本體與檢查**：`apply_hot_swap`（`loader.rs:341-367`）、`replace_module`（`registry.rs:118-153`）。包含 SHA-256、身分雜湊、註冊清單相同、道具別名、重建技能表、更新已載入清單。
- **每次載入的佈局檢查，不經 abi_stable 的型別快取**：`loader.rs:291-296`。
- **新檔名避開已映射的檔，舊版不卸載**：`hero_hot_reload.lua:105-109`、`registry.rs:38-39`。
- **輸入紀錄記下換版**：`accepted_input_log.rs:48-53`。
- **熱替換局強制檔案雜湊握手**：`kcp_transport.rs:250-261`。
- **headless 的同 tick 換版與重播逐 tick 比對**：`moba_headless --hot-swap`（依調查，這次沒重讀該檔）。
- **script 掛鉤外層的 panic 攔截**：`dispatch.rs` 多處 `catch_unwind`。
- **展示舞台與段落間重置**：`ShowcaseConfig`（`moba_match.rs:467` 起）、角色計畫的 `showcase` 欄位（`bots\plan.rs:46`）、`ShowcaseResetHero`（依調查）。
- **內容查詢的間接層與場上單位刷新**：`omoba-template-ids\src\lib.rs:1828-2000`、`core.rs:683-693`。已存在，但目前只在 `runtime-lua-content` 下編譯。
- **每局自帶整組 DLL 與清單**（E124）、**執行檔從副本跑**（E125）：建置輸出不被鎖，不必另做。

## 這次沒查的項目

- `moba_headless.rs` 的 `--hot-swap` 與 `--role-plan` 細節。
- 後端有沒有局中重建世界的路徑。
- `lua_content` 模組內部。
- abi_stable 邊界對 panic 的實際行為。
- omfre 與 UE 啟動腳本是否帶到熱重載開關。
- 輸入紀錄檔平常的建立時機。
- `hero_hot_reload_test.lua` 的內容。
- DLL 產生技能中繼資料時的數值來源。
- 192 位英雄與全部執行檔的重建時間。