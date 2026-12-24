# 角色邏輯與資料熱重載設計（對局進行中直接換）

日期：2026-12-24。狀態：設計草案，沒有建置、沒有執行。依據是四份唯讀調查，加上我這次另外讀的三處：`D:\omoba\docs\plans\2026-12-24-omfre-editor\README.md` 全文、`D:\omoba\scripts\script-abi\src\manifest.rs` 全文、`D:\omoba\omoba-core\src\runtime\authority_recovery.rs:185,209`（`max_retries` 預設 3）。凡是只讀程式推得或沒查的，標「假設」。`omoba-status` 連線工具連不上，沒用到。

名詞（第一次出現先說明）：
- 熱重載（hot reload）：程式或資料改了之後，不重開遊戲就在執行中的那一局生效。
- 權威端（authority）：後端裡真正決定對局結果的那份模擬。
- 副本（replica）：用戶端與後端旁觀者各自跟著重算的那份模擬，用來預測與比對。
- 握手（handshake）：用戶端加入對局時，雙方比對版本的步驟。
- 檢查點比對：每 120 個 tick（模擬的一步，60 步一秒）雙方比一次狀態摘要，不同就算不同步。
- MCP：AI 呼叫工具的標準介面。

---

## 0. 先講結論

1. **「單獨換掉一位英雄」的核心已經存在**（M3' ②：`scripts\hero_hot_reload.lua`、`omoba-core\src\scripting\loader.rs:341-367` 的 `apply_hot_swap`、`registry.rs:118-153` 的 `replace_module`、`proto\game.proto:1110-1113` 的同 tick 廣播）。文件記載實機 8.3 秒、之後 0 不同步（`docs\plans\2026-10-24-omfue-month-mvp\execution-status.md:1573-1579`）。這份設計不重做它，只補缺口。
2. **邏輯要補的缺口有五個**：重新建立的副本退回舊版、已載入清單被蓋回、換檔通知只帶本機路徑、排程中的步驟沒處理、沒有「存檔就觸發」與「換完自動驗證」。
3. **資料是真正沒做的部分**。現況三類資料待遇不同：
   - 技能數值在 `docs\character_pipeline\packages\<英雄>\v3.lua`，編進該英雄 DLL，跟著邏輯一起換，已經可用。
   - `scripts\lua_data` 的玩法資料內嵌在每個執行檔與每個 DLL，改一個值要全部重建。
   - 呈現資料內嵌在用戶端，沒有任何執行期重讀。
   設計是新增一層**開發用內容覆寫層**：玩法資料走「同 tick 套用的覆寫包」，呈現資料走「只給用戶端的覆寫目錄」。
4. **全部只在開發局開放**，以一個啟動參數加一個編譯標記把正式對局與效能量測隔開。

---

## 1. 使用情境與量化目標

### 情境

| 編號 | 誰在做什麼 | 現況 | 目標 |
|---|---|---|---|
| S1 | 改一位英雄某招的邏輯（`v3.lua` 的行為或 `scripts\heroes\<英雄>\src`），在同一局再放一次看結果 | 手動跑 `hero_hot_reload.lua`，8.3 秒 | 存檔後自動觸發，同一局生效 |
| S2 | 改一位英雄的技能數值（傷害、回血） | 同 S1，重編 2.4 秒 | 同 S1，更快 |
| S3 | 改 `lua_data` 的玩法資料（英雄基礎數值、攻擊前後搖、道具數值） | 全部執行檔與 194 個 DLL 重建，重開 | 同一局生效，不編譯 |
| S4 | 改呈現資料（出手秒數、cue 外觀、技能說明文字） | 重建用戶端，重開 | 同一局下一次播放生效，不編譯 |
| S5 | AI 改完後自己驗證：固定情境放一次招，拿回數字 | 沒有現成的一鍵流程 | 一次工具呼叫拿到結果 |

### 量化目標（從存檔到同一局生效）

| 項目 | 目標 | 依據 |
|---|---|---|
| S1 邏輯，已有增量編譯 | 中位數 ≤ 10 秒，最差 ≤ 20 秒 | 現有實測 8.3 秒（重編 7.4 秒） |
| S2 只改 `v3.lua` 數值 | 中位數 ≤ 5 秒 | 現有實測重編 2.4 秒，加輪詢最多 0.5 秒與複製 |
| S3 玩法資料覆寫 | ≤ 3 秒 | 假設：求值 `lua_data` 約 1 秒內。沒量過 |
| S4 呈現資料覆寫 | ≤ 2 秒 | 不經模擬、不編譯 |
| 換版後確認沒有不同步 | 換版後 1 秒內拿到第一次比對結果 | 現況最多等 120 tick（2 秒），設計改成換版後立刻比一次 |
| 其他英雄 | 換版 tick 前後，未被換的模組雜湊不變；全局 0 不同步 | — |
| S5 無畫面情境 | 單一情境 ≤ 15 秒（含重編） | 假設，沒量過 |

各段時間由工具自己量並寫進結果檔（存檔時間、產生、編譯、複製、等待套用、生效 tick、第一次比對），不靠人估。

---

## 2. 邏輯怎麼換

### 2.1 建置：只編一位英雄

沿用現有做法，修兩處。

- 沿用：`cargo build -p hero_<id> --profile dev-hot --features hero_<id>/compiled-content-only`（`hero_hot_reload.lua:96-98`；profile 在 `scripts\Cargo.toml:39-44`）。英雄 crate 的 `build.rs` 會自己跑 `docs\character_pipeline\tools\v3_rust.lua`。
- **修一**：`hero_hot_reload.lua:85-91` 找的是不存在的 `scripts\v3_rust.lua`，那一步現在等於沒做。因為 `build.rs` 已經會產生，直接刪掉這一步與 `--no-generate`，避免誤導。
- **修二**：建置前先擋「這次改動不是換一位英雄能解決的」。工具比對改動路徑，下列情況直接回報「要重開」而不是編完才被拒：
  - `scripts\script-abi` 有改（介面變了，見 3.4）。
  - `omoba-core\src\runtime`、`omoba-sim`、`specs` 有改（host 行為變了）。
  - `scripts\ability_kit` 有改：每個 DLL 各自靜態連一份（`scripts\Cargo.toml:3-13`），只換一位英雄會造成新舊共用層並存。預設警告並繼續，加 `--strict` 則拒絕。
- 新增 `--watch`：`hero_hot_reload.lua --run <run> --watch` 監看 `docs\character_pipeline\packages\` 與 `scripts\heroes\`，依路徑對回 `scripts\hero_dlls.lua` 的英雄，防抖 300 毫秒後觸發。檔案監看用 `tools/lua-host` 提供（AGENTS.md 規定平台能力由它提供，不加 PowerShell 或 Python）。**假設**：lua-host 目前沒有監看能力，要新增；沒查。沒有時退回每 500 毫秒比對修改時間。
- 建置輸出用自己的目錄時，沿用 `--target-dir` 與 AGENTS.md 的 `OM_RUST_RUN_BINARIES`。

### 2.2 後端換模組的步驟

現有流程不動（`omb\src\state\core.rs:564-602`，每 30 tick 輪詢、步進前套用、寫 `ScriptSwapsThisTick` 與輸入紀錄）。新增三件事：

1. **換版日誌（swap journal）**。權威端保存「目前生效的覆寫清單」：模組名 → 世代、檔案雜湊、生效 tick、狀態處理方式（見第 3 節）。資料覆寫包也記在同一份（見第 4 節）。日誌有一個串接雜湊，稱為**開發世代（dev epoch）**。
2. **`apply_hot_swap` 增加狀態處理**（見第 3 節），並回傳摘要：取消了幾筆排程、幾個引導、幾顆投射物。
3. **結果檔擴充**：`request-<gen>.result.json` 除了生效 tick，多帶各段耗時、狀態處理摘要、第一次比對結果、被取代的世代。

### 2.3 副本與用戶端怎麼同步換

現有機制（同 tick 封包、副本步進前套用，`filtered_specs.rs:1213-1220`）保留。補三個缺口：

- **缺口一：重新建立的副本退回舊版。** 換版只在發生的那個 tick 宣告，開局訊息沒帶（`proto\game.proto` 只有 1113、1116 行）。重連（`omoba-client-runtime\src\runtime.rs:241`）與旁觀副本重啟（`observer_validation.rs:344-389`）都會從原目錄載回舊 DLL。
  - 做法：開局與重建的訊息多帶整份換版日誌。副本建立後、步進第一個 tick 前，依序套用日誌。
  - 旁觀副本與後端同程序，重啟時直接讀權威端的日誌。
- **缺口二：已載入清單被蓋回。** `record_loaded`（`loader.rs:160-164`）每次整組載入都覆寫全程序共用的 `LOADED`（`loader.rs:68`），旁觀副本重啟後，後端宣告的雜湊回到換之前。
  - 做法：`LOADED` 改成「基底清單＋覆寫清單」兩層；整組載入只重設基底，覆寫只由 `record_module_swap` 增減。握手用兩層合成的結果。
- **缺口三：通知只帶本機路徑。** `file` 是權威端機器上的絕對路徑（`hero_hot_reload.lua:108-115`），副本直接開（`loader.rs:346`）。
  - 階段一：維持同機。通知多帶雜湊，副本找不到檔時回明確錯誤「開發熱重載只支援同機」，不是一般的模擬錯誤。
  - 階段四（選做）：通知改成只帶雜湊，副本向後端的開發通道要 DLL 內容，寫到自己的 `scripts-hot` 目錄再載入。分塊傳輸可以比照整隊重建用的分塊（`runtime.rs:569-583`）。

握手：開發局維持現行做法——強制檔案雜湊（`omb\src\transport\kcp_transport.rs:250-261`），並多比一個開發世代。世代不同不拒絕，改成後端把日誌發給用戶端補上。

### 2.4 靜態連結的用戶端

- 現況：靜態連結（`ScriptSource::Linked`）只用在 `omfre\android\app\src\runtime.rs:31` 與 `scripts\linked` 的範例。它的檔案雜湊是空字串，連不上開發局（`handshake.rs:176-177` 的測試確認）。
- **omfre 桌面用戶端**：調查推定走目錄載入（搜不到設成靜態連結的地方），**沒有實測，是假設**。階段零要確認。
- 設計：
  - 開發局只支援目錄載入的用戶端。靜態連結的用戶端連開發局時，回專門的錯誤碼與說明，不是一般的雜湊不符。
  - 桌面開發一律用目錄載入；omfre 的啟動腳本在開發局強制設 `OMB_SCRIPTS_DIR` 指向該局的 `<run>\artifacts\scripts`。
  - Android 的熱重載不在前三階段。`replace_module` 不分模組來源，技術上可以在靜態連結的程序裡再載一顆 DLL 蓋掉同名模組，但要另編 Android 目標並把檔案送上手機。**能不能做沒查**，列為未決。

### 2.5 舊 DLL 的卸載與檔案鎖

- **不卸載**，維持現況：舊的留在 `_retired`（`registry.rs:38-39`）。理由是 `abi_stable` 的設計就是不卸載，而且排程列、投射物可能還在同一個 tick 內用到舊程式。
- **檔案鎖**靠三件既有做法已經避開，不必改：
  - 每局複製整組到 `<run>\artifacts\scripts\`（`scripts\run_artifacts.lua:150-215`，E124），建置輸出不被鎖。
  - 熱重載用新檔名 `<package>.<generation>.dll`（`hero_hot_reload.lua:105-109`）。同路徑再載入只會拿到已映射的那份（`loader.rs:298-299`），所以一定要換檔名。
  - 遊戲程序從 `target\run-bin` 的副本執行（E125）。
- 新增：
  - 每次換版在結果檔回報累計載入數與估計占用。超過門檻（暫定同一模組 100 個世代或全部 500 個）就警告「建議重開」。
  - `scripts-hot` 裡被取代的檔在程序結束前刪不掉（Windows 映射中），由該局結束時的清理處理，不在執行中刪。
  - 用戶端若用自己的複本目錄，檔名同樣帶世代。

---

## 3. 執行中的狀態

### 3.1 為什麼換得動

狀態都在 host，以字串 id 指回技能；DLL 不留狀態（`scheduled_effect.rs:7`、`status_event.rs:17`、`unit_var.rs:7`；`scripts\heroes\**\*.rs` 搜不到靜態狀態）。指向 script 的物件只在 `ScriptRegistry`（`registry.rs:21-40`）。所以換版後，下一次用 id 查到的就是新程式。

要補的是「施放時抓下來的舊參數」與「舊格式的排程列」。

### 3.2 各類狀態在換的當下怎麼處理

三種處理方式，由請求指定，寫進換版通知，權威端與副本同 tick 執行同一種（否則會不同步）：

- `keep`（預設）：能沿用的沿用，格式變了的才取消。
- `cancel`：這個模組所有進行中的東西都取消。
- `reset`：`cancel` 之外，把持有這位英雄的單位清回乾淨狀態。

| 狀態 | 位置 | `keep` | `cancel` | `reset` |
|---|---|---|---|---|
| 冷卻、充能 | `comp\hero.rs:39-42` | 保留；新冷卻從下一次施放起算 | 保留 | 清零 |
| 前搖 | `cast_windup.rs:53-67` | 用舊的剩餘時間跑完，到期呼叫新程式 | 取消，不扣資源以外的東西 | 取消 |
| 引導 | `ability_channel.rs:97-113` | 沿用施放時的 `spec`，hook 是新程式 | 中斷（走正常的中斷流程，讓 `on_channel_*` 收尾） | 中斷 |
| 排程與延遲列 | BuffStore 的 `scheduled:<技能>:…`、`delayed_effect:<技能>:…` | 該技能的**排程指紋**沒變才保留，變了就取消（見 3.3） | 取消 | 取消 |
| 技能投射物 | `ability_projectile.rs:95-99` | 沿用施放時的 `Spec`，命中時呼叫新程式 | 移除 | 移除 |
| 一般 buff | `buff_store.rs:112-156` | 保留，payload 交給新程式解讀 | 移除這個模組的技能掛上的 | 移除 |
| 被動（`on_learn` 掛的永久 buff） | BuffStore | 保留舊的 | 移除後依已學等級重新呼叫 `on_learn` | 同左 |
| 召喚物 | `scripting\tag.rs:8-10` 的 `unit_id` | 保留，下一個 tick 起用新的 `UnitScript` | 保留 | 移除 |
| 狀態觸發、單位變數 | BuffStore 列 | 保留 | 移除 | 移除 |

- `reset` 重用展示舞台既有的段落間重置（`ShowcaseResetHero`，`proto\game.proto:669-671`）的清理邏輯。它現在只在展示舞台可用（`game_processor.rs:312-314`），要把清理本體抽成共用函式，開發局也能呼叫。
- 「哪些列屬於這個模組」用 `ScriptRegistry.modules`（每個模組註冊了哪些 id）對 BuffStore 的列名與 payload 內的技能 id 判斷。**假設**：一般 buff 的列能可靠對回來源技能；沒逐類查，階段零要確認。
- 熱重載只重建技能表（`populate_ability_registry`）。塔的樣板與升級表（`omb\src\state\core.rs:548-549`）不重跑；英雄模組不註冊塔，維持不重跑，但若被換的是 `base_content` 就要重跑。階段一先**禁止熱換 `base_content` 與 `items`**，只開放 `hero_*`。

### 3.3 排程指紋（補設計文件要求、程式沒做的那一步）

設計文件 `m3-rust-codegen-design.md:134` 要求新版改了排程步驟時取消舊排程，`apply_hot_swap` 裡沒有。

- 產生器 `v3_rust.lua` 為每個技能算一個指紋：步驟清單的結構（步驟數、每步種類、payload 欄位名）的雜湊。
- 指紋放進技能中繼資料的 JSON（`AbilityDefFFI.def_json`，`ability.rs:245-250`）。中繼資料本來就以 JSON 字串過介面，**加欄位不動 ABI**。
- `apply_hot_swap` 在 `replace_module` 前後各取一次，指紋不同的技能：取消它的排程列、延遲列、進行中引導與投射物，並記錄數量。
- 手寫的英雄程式沒有產生器可算指紋時，視為「每次都不同」，等同該技能自動 `cancel`。

### 3.4 ABI 或資料結構改了怎麼辦

| 改了什麼 | 行為 |
|---|---|
| `script-abi` 的型別或 trait | `lib_header_from_path` 加 `init_root_module`（`loader.rs:291-296`）的 layout 檢查會失敗。換版被拒，結果寫「介面改了，要全部重建並重開」。2.1 的修二會在編譯前先擋 |
| `Manifest` 加欄位 | 它是前綴型別（`manifest.rs:35-36,59`），舊 DLL 少了新欄位時 `missing_field(panic)` 會直接 panic。**本設計不往 `Manifest` 加欄位**，新資訊都走 `def_json` |
| 新增或刪除技能、單位，或改 id | `replace_module` 拒絕（`registry.rs:137-142`），catalog identity 也不同（`loader.rs:304-309`）。維持拒絕，結果寫「要重開」，並附第 7 節的快速重開情境當替代 |
| buff 的 payload 欄位改了 | host 不懂 payload 內容（`serde_json::Value`）。`keep` 會把舊 payload 交給新程式。約定：產生的程式讀不到欄位時用預設值、不 panic。**假設**：現有產生碼是否這樣寫沒查；若會 panic，開發局要在 dispatch 外層接住並自動降成 `cancel` |
| 換版套用失敗（副本端） | 現況回 `GameplayStep` 錯誤，之後怎麼收場沒查。設計：開發局改成專門的錯誤，用戶端顯示原因並自動重連，重連時依 2.3 的日誌補上 |

權威端套用失敗時整筆退回（`replace_module` 是先檢查後覆寫），不廣播，結果檔寫原因。

---

## 4. 資料怎麼熱重載

### 4.1 資料分三類，三條路

| 類別 | 來源 | 現在住哪 | 熱重載的路 |
|---|---|---|---|
| A 技能數值 | `packages\<英雄>\v3.lua` | 該英雄 DLL 的 `generated.rs` | 跟著 DLL 換（已可用） |
| B 玩法資料 | `scripts\lua_data`（英雄基礎數值、攻擊前後搖、道具、小兵、經濟、地圖） | `omoba-template-ids` 內嵌在每個執行檔與每個 DLL | **玩法覆寫包**，同 tick 套用（新做） |
| C 呈現資料 | `lua_data` 的呈現欄位、`omfue\Config\DefaultGame.ini` 的 cue 設定、兩張 cue 表、`om-content\data\*.json` | 用戶端 `om-content` 內嵌 | **呈現覆寫目錄**，只給用戶端（新做） |

### 4.2 A 類的殘留問題：同一個數值有兩份

熱換只更新 DLL。`authored_heroes.lua`（由 `scripts\hero_author.lua build` 從 packages 產生）經 `omoba-template-ids` 與 `om_codegen` 內嵌的那一份（`extras`、說明文字）不會變。後果是模擬已經用新數值，技能說明還顯示舊的。

- 做法：`hero_hot_reload` 編完 DLL 後，同一次請求附帶一份只含這位英雄的 C 類覆寫（說明文字、`extras`），由 4.4 的路送到用戶端。
- **沒查**：冷卻、耗魔等欄位執行時讀 DLL 常數還是 host 的 `ability_const`。若讀 host，只換 DLL 不會變，這些欄位就要走 B 類。階段零逐欄位列出來。

### 4.3 B 類：玩法覆寫包

**核心想法**：不把 Lua 虛擬機放回執行檔。由外部工具在執行期之外求值 `lua_data`，產出一份純資料的覆寫包；執行中的程序只讀資料。這和 `compiled-content-only` 的原意（執行檔不帶 Lua，`omoba-template-ids\src\lib.rs:14`）不衝突。

**產生**
- 新工具 `scripts\content_overlay.lua --run <run> --root <lua_data 目錄>`：呼叫和 `omoba-template-ids\build.rs` 同一套求值與正規化（`omoba-content-model` 的 `canonical_template_hash`，`lib.rs:1472-1483`），輸出覆寫包：整份求值後的樣板（或與該局基底的差異）、資料雜湊、身分雜湊。
- `--root` 可以指向影子副本。這點配合 AGENTS.md 的 E143：改到一半的 `lua_data` 不必先寫回 live，就能在自己的開發局試；滿意後才用 `land_to_live` 放回。
- 身分雜湊（`identity_hash`，`lib.rs:1426`）必須等於該局基底，否則拒絕。也就是能改值，不能增刪英雄與技能 id。

**套用**
- `omoba-template-ids` 新增編譯選項 `dev-content-overlay`，可以和 `compiled-content-only` 並存。開了之後，查資料的函式先看覆寫快照、沒有才回內嵌常數。
- 重用舊的執行期內容結構：`runtime_content.rs` 已有 `RuntimeContentStore`、`RuntimeContent`、世代與雜湊（第 25–49 行）、`reload_runtime_lua_content_dev`（第 123 行）。我搜這個檔沒有出現 `mlua` 字樣，**假設**求值與套用已經是分開的、套用端可以不帶 Lua；要讀程式確認。
- 每個 DLL 各有一份 `omoba-template-ids`（`ability_kit\src\module.rs:24-25`），所以覆寫要送進每個已載入模組。現成的入口是 `Manifest.dev_reload_runtime_lua_content`（`manifest.rs:48`，參數是一個字串、回傳世代與雜湊），host 已有逐模組呼叫的迴圈（`registry.rs:262-293`）。把它的參數從「Lua 根目錄」改解讀成「覆寫包路徑」，**不改函式簽名，不動 ABI**。
- 套用後重用舊路已有的刷新：重建塔與技能登記表、刷新場上英雄、小兵、塔的基礎數值（`omb\src\state\core.rs:683-693`）。這段現在包在 `runtime-lua-content` 裡，要改成兩個選項都會編進去。

**同步**
- 和邏輯換版走同一條路：權威端在某 tick 步進前套用，放進該 tick 的隊伍封包（新欄位，比照 `script_module_swaps`），副本同 tick 套用，寫進輸入紀錄與換版日誌。舊的 Lua 熱重載沒看到通知副本的程式，這次補上。
- 之後熱換進來的英雄 DLL 也要先收到目前的覆寫包再開始服務（在 `apply_hot_swap` 裡補一次呼叫）。

**範圍**
- 舊路對很多 MOBA 規則明確拒絕、要求全部重建（`runtime_content.rs:878` 起的 `ensure_compatible_with`：英雄配招、技能升級條件、道具與召喚師技能目錄、地圖目錄、經驗與金錢規則等）。**沒查**這些拒絕是技術限制還是保守做法。
- 階段二先開放「值」：英雄與小兵基礎數值、攻擊前後搖、既有道具的數值。其餘維持拒絕，結果檔寫明是哪條規則擋的，並建議快速重開。

**代價與替代**
- 內嵌常數改成「先查覆寫」會在熱路徑多一次讀取。所以用編譯選項隔開，正式建置不帶（見第 6 節）。
- 開發局因此要用另一組帶 `dev-content-overlay` 的執行檔與 DLL。建一次要全部重建（194 個 DLL），之後就不必再為資料重建。**全部重建的總時間沒有文件記載**，階段零要量。
- 替代方案（比較便宜、先做）：英雄專屬的基礎數值改由英雄 DLL 提供，就能跟著 A 類一起換。**假設**英雄基礎數值目前讀 host 內嵌目錄；沒查。若屬實，這個改動會動到模擬行為，要加 `SCRIPT_BEHAVIOR_VERSION`。

### 4.4 C 類：呈現覆寫目錄

呈現資料不影響模擬，不必同 tick，也不進不同步比對。

- `om-content` 新增開發選項：啟動參數指定一個覆寫目錄時，`manifest.json`、`presentation.json`、`cue-settings.json`、兩張 cue 表先讀目錄裡的，沒有才用內嵌的（內嵌方式見 `omfre\crates\om-content` 的 `build.rs`）。
- 新工具 `scripts\presentation_overlay.lua --run <run>`：把 `om_codegen`（`omfue\codegen`）當工具跑，輸出到 `<run>\artifacts\presentation\`；cue 設定照 `om-content\build.rs` 的方式從 `DefaultGame.ini` 轉出。寫完放一個世代檔。
- 用戶端每 250 毫秒看世代檔，變了就重讀並重建對照表；正在播放的特效與動畫不打斷，下一次觸發用新值。
- 出手秒數（`impact_seconds`）有兩份：呈現用的在 `presentation.rs` 輸出，模擬用的是 `AttackTimingConst`（`omoba-template-ids\build.rs` 約 2117 行）。改呈現那份走 C 類；兩份要一起改時，工具同時發 B 與 C，並在結果標明。
- 這和編輯器計畫的對應：計畫把 cue 外觀列為「需重編」、排在階段 5（README 第 94、260–263 行），並記載使用者決定「cue 外觀的回寫等它從 omfue 的設定檔搬出來再做」（第 272 行）。本設計的 C 類只做「讀覆寫」，不做回寫，不和那個決定衝突；它同時就是計畫階段 5 需要的執行中覆寫入口。
- Unreal 前端：`OmGenerated` 是編進去的 C++，執行期怎麼讀 `DefaultGame.ini` 沒查。**本設計的 C 類先只做 omfre**；Unreal 端列為未決，需要使用者決定要不要做。

### 4.5 內容雜湊與握手在開發局怎麼處理

現況三道檢查都比整份資料雜湊（`CONTENT_CATALOG_DATA_HASH`）：啟動前掃執行檔內的標記（`scripts\run_artifacts.lua:352-390`，E125）、載入 DLL 比 `content_marker`（`loader.rs:321-330`）、握手比 `script_content_hash`（`handshake.rs:74,114`）。

- **啟動前檢查與一般載入不放寬**。開發局也要從一組一致的基底開始，這三道檢查照舊。
- **執行期的版本改用「基底雜湊＋開發世代」表示**。覆寫包與熱換 DLL 只要求身分雜湊相同（熱換已經這樣，`loader.rs:301-312`）。
- **握手**：開發局比三樣——基底資料雜湊、基底模組的檔案雜湊、開發世代。前兩樣不同就拒絕；世代不同由後端補發日誌。
- **長期改善（獨立工作包）**：把資料雜湊拆成玩法雜湊與呈現雜湊。現在 `canonical_template_hash` 註解明寫包含呈現欄位，所以改一個只影響畫面的欄位也逼全部重建。拆開後，DLL 標記與握手只比玩法雜湊。這會改到三道檢查與 `SCRIPT_BEHAVIOR_VERSION` 的說明，影響正式路徑，**需要使用者同意**後才做。
- `SCRIPT_BEHAVIOR_VERSION`（目前是 2）：熱重載不碰它。開發局試出來的行為改動要提交時，照 AGENTS.md 用 `scripts\check_script_version.lua` 檢查並加一。

---

## 5. 不同步檢查在熱重載時的行為

原則：**不暫停比對**。換版本身是模擬輸入的一部分（已寫進 `accepted_input_log.rs:50` 的 `script_swap` 行），雙方同 tick 換，比對應該繼續成立。

- **版本標記**：檢查點摘要多折進開發世代。兩邊程式或資料不同時，第一個檢查點就判定成「版本不符」，而不是之後某個時間點的「狀態不符」。兩種錯誤分開記、分開處理。
- **換版後立刻比一次**：換版 tick 的下一個 tick 強制做一次檢查點（平常每 120 tick，`team_projector.rs:164`）。熱重載的結果檔等這次比對回來才寫完成。
- **版本不符時**：不走整隊重建（重建只同步狀態、不同步程式，`divergence.rs:3-8`）。改成補發日誌，副本套用後再重建一次狀態。
- **額度**：現況有兩套會結束對局的額度。
  - 後端：`max_retries` 預設 3（`authority_recovery.rs:209`），用完後旁觀副本再回報就結束（`authority_recovery.rs:352-395`）；`omfre\docs\status\W10.md:115` 記載重建成功也不歸零。
  - 用戶端：60 秒 3 次或整局 8 次（`omoba-client-runtime\src\divergence.rs:16-20,47-53`）。
  - 開發局的規則：每次換版成功後兩邊計數歸零；額度用完時不結束對局，改成暫停模擬並在結果檔與畫面回報「不同步，建議重開」。正式局的額度一個字都不改。
- **換版造成的真不同步**（新程式自己有非決定性）：照常偵測。結果檔帶第一個不符的 tick 與世代，讓 AI 知道是哪一版引入的。
- **重播**：輸入紀錄已記換版。資料覆寫也要記（包的雜湊與路徑），`moba_headless` 重播時在同一 tick 套用。現有 `--hot-swap TICK=MODULE=PATH`（`omb\src\bin\moba_headless.rs:89-119,456-479`）比照加 `--overlay TICK=PATH`。

---

## 6. 只在開發模式開放的界線與防呆

**一個開關**：啟動參數 `--dev-hot`（取代並涵蓋現有的 `--script-hot-reload`，`moba_role_launch.lua:36,589`、`run_moba_split_local.lua:28,134`）。它設 `OMB_SCRIPT_HOT_DIR`、資料覆寫目錄與呈現覆寫目錄。沒帶就什麼都不開——現況已是如此（沒設 `OMB_SCRIPT_HOT_DIR` 的局不輪詢，`script_hot_reload.rs:29-33`）。

| 防呆 | 做法 |
|---|---|
| 正式建置不帶資料覆寫 | `dev-content-overlay` 是編譯選項，預設關。關的時候查資料的函式就是內嵌常數，沒有多餘讀取 |
| 開發版執行檔可辨識 | 內嵌標記字串 `OM_DEV_HOT=1;`，比照現有內容雜湊標記的做法（`run_artifacts.lua:352-390`） |
| 正式啟動拒絕開發版 | 沒帶 `--dev-hot` 時，啟動前檢查掃到標記就拒絕並指出要重建哪一個 |
| 效能量測不受影響 | `verify_moba_local_baseline` 取得 `target/locks/performance` 前檢查：執行檔有標記或環境有開發變數就拒絕 |
| 開發版與正式版不混放 | 開發版用自己的 `CARGO_TARGET_DIR` 加 `OM_RUST_RUN_BINARIES`（AGENTS.md E125），不寫共用的 `target/<profile>` |
| 開發局與正式用戶端互不相連 | 握手多一個開發旗標，不一致就拒絕並說明 |
| 開發局的產出不能當驗收證據 | run 目錄寫 `dev-hot.json`（換過哪些模組與資料）；錄影、HBFF、交付影片的腳本看到這個檔就拒絕或標記 |
| 重播檔可辨識 | 輸入紀錄檔頭記開發旗標與基底雜湊 |
| 機器鎖 | 開發局照常取得 `target/locks/live_match`（E197），熱重載工具不碰鎖、不巢狀取得。無畫面情境不受限 |
| 可熱換的模組 | 只有 `hero_*`；`base_content` 與 `items` 先拒絕 |
| live 輸入 | 熱重載工具只讀來源、寫該局的 run 目錄，不寫 `scripts\lua_data` 與 omfue。放回仍走 `land_to_live` |
| 過時註解 | `registry.rs` 檔頭「H1 - 無熱重載」改掉 |

驗證「正式路徑沒被影響」的方法寫在第 8 節每個階段的驗收裡。

---

## 7. 和 AI 優先編輯器的 MCP 怎麼接

### 7.1 放在哪

編輯器計畫明訂編輯服務「不啟動後端或 client runtime」「不取得機器鎖」「不改權威數值」，需要實機的動作由 `job_start` 啟動現成 Lua 腳本、鎖由腳本自己拿（README 第 27–29、187 行）。`omb-mcp` 是只查詢的（AGENTS.md）。

所以：
- 熱重載的本體是 Lua 工具（`hero_hot_reload.lua`、`content_overlay.lua`、`presentation_overlay.lua`、`scenario_run.lua`），不依賴編輯器，命令列就能用。
- MCP 工具是這些 Lua 工具的薄包裝，以編輯服務的 `job_start` 啟動、有型別的參數、不直通命令列。編輯器還沒做出來之前，AI 直接跑 Lua 工具，輸出同一份 JSON。
- 編輯器計畫要改三處：
  - 第 34 行「遊戲執行檔沒有熱重載」補上「開發局有 script 熱換與本設計的覆寫層」。
  - 第 28 行「不改權威數值」維持：熱重載工具不替 AI 改來源檔，只把 AI 已經改好的來源送進開發局。
  - 四級分級（第 90–95 行）的「權威」級多一個狀態：「開發局可試」。

### 7.2 工具

每個回傳都帶：該局 run 目錄、基底雜湊、開發世代、是否開發局、各段耗時。

| 工具 | 輸入 | 做什麼 | 回傳 |
|---|---|---|---|
| `dev_session_status` | run（可省略，取目前持有 live_match 的局） | 查開發局現況（無副作用） | 是否開發局、各模組目前世代與雜湊、資料覆寫世代、呈現覆寫世代、連線中的副本、累計載入數、最近一次比對結果 |
| `hero_reload` | 英雄 id、狀態處理方式（keep／cancel／reset）、逾時 | 編一位英雄並熱換 | 成功與否、生效 tick、世代、各段耗時（產生、編譯、複製、等待、比對）、狀態處理摘要（取消的排程、引導、投射物數）、指紋變動的技能、第一次比對結果、編譯失敗時的錯誤訊息（含檔案與行號）、被拒原因與建議（重開或全部重建） |
| `data_reload` | 資料根目錄（預設 live 的 `lua_data`，可指影子）、種類（玩法／呈現／兩者） | 產生覆寫包並套用 | 成功與否、生效 tick、新舊資料雜湊、**改了哪些鍵**（路徑、舊值、新值）、被哪條規則擋下的鍵、場上被刷新的單位數、是否需要另外重建才能正式生效 |
| `reload_revert` | 模組或資料、目標世代（預設回基底） | 換回先前世代 | 同 `hero_reload` |
| `scenario_run` | 英雄、情境 id 或內嵌情境、模式（無畫面／實機局）、是否先重載 | 跑固定情境拿數字 | 見 7.3 |
| `scenario_list` | 英雄 | 列出該英雄可跑的情境（無副作用） | 情境 id、前置條件、動作、預期 |
| `swap_journal` | run | 列出這一局的換版歷史（無副作用） | 每筆的 tick、模組或資料、世代、誰發的、結果 |

失敗的回傳一律給「原因類別」加「下一步」：`compile_error`、`ids_changed`（要重開）、`abi_changed`（要全部重建）、`host_changed`、`not_dev_session`、`replica_missing_file`、`rule_blocked`、`timeout`。

### 7.3 `scenario_run`：改完立刻知道對不對

兩種模式，重用現成的東西：

- **無畫面**（不受機器鎖限制，預設）：
  - 重用 `scripts\base_content\src\v3_conformance_tests.rs` 的情境格式（來源 `docs\character_pipeline\tools\v3_scenarios.lua`；前置條件與動作見該檔第 31–32 行）與 `moba_headless` 的建局（`moba_headless.rs:73-76,334`）。
  - 現況情境測試把英雄以 rlib 連進測試執行檔，改一位英雄要重編整個測試。設計改成新增一個情境執行器：用 `--scripts-dir` 載 DLL，再用 `--hot-swap` 的機制載入剛編好的那一顆。這樣只編一位英雄。
  - 這同時補上設計文件 `m3-rust-codegen-design.md:128` 第 6 步「熱替換後跑該英雄的 conformance 情境」，目前 `hero_hot_reload.lua` 沒做。
  - 回傳：每個情境的通過與否、每個步驟後的量測（傷害、治療、目標狀態、冷卻、魔力）、和上一次結果的差異、決定性檢查（同種子跑兩次摘要相同）。
- **實機局**（要畫面時）：
  - 在開發局裡用既有的展示舞台設定（`ShowcaseConfig`，`moba_match.rs:463-534`）與段落間重置，透過用戶端的自動操作計畫（`scripts\autopilot_plan.lua`）放招。
  - 回傳：生效 tick、施放是否送出（查 `autopilot-p1.jsonl`）、攻擊與傷害紀錄、逐格截圖路徑（交給編輯器的 `frames_strip`）。
  - 展示舞台只能在開局佈置；要把進行中的局設到任意狀態沒有現成機制（沒有可還原的完整世界快照，`snapshot_producer.rs:59-80`）。本設計不做存檔讀檔，用「重置＋重放招」代替。

### 7.4 介面上怎麼呈現

- 參數面板的權威級參數在開發局顯示「可在開發局試」，按下去等同 AI 改來源後呼叫 `data_reload`（寫的是 session 工作資料夾裡的影子，不是 live）。
- 「工作與鎖」面板多一列目前的開發局、開發世代與最近一次熱重載的耗時。
- 事件多三種：模組已換、資料已換、換版失敗。

---

## 8. 分階段工作包與驗收

每階段都要能從命令列重現驗收。涉及 `omoba-core\src\runtime` 的改動若影響正式局的模擬結果，要照 AGENTS.md 加 `SCRIPT_BEHAVIOR_VERSION`；本設計的原則是新行為都只在開發局觸發，正式局結果不變，並以驗收證明。

### 階段零：確認假設與量基準（只做查證與量測）

工作：
1. 用現有流程在實機局熱換一位英雄，量各段時間，確認 2025 年 10 月的 8.3 秒現在是否還成立。
2. 確認 omfre 桌面用戶端的 script 來源與它跟不跟得上熱換（調查沒查到）。
3. 逐欄位列出：冷卻、耗魔、英雄基礎數值執行時讀 DLL 還是 host 內嵌目錄。
4. 讀 `runtime_content.rs`：套用端能不能不帶 Lua；`ensure_compatible_with` 的每條拒絕是技術限制還是保守。
5. 量帶 `dev-content-overlay` 全部重建一次的時間。
6. 確認 BuffStore 的列能不能可靠對回來源技能。
7. 製造三種故障各一次並記錄現況：換版後重連、換版後旁觀副本重啟、副本找不到檔。

驗收：七項各有書面結論「成立／不成立與替代做法」。

### 階段一：邏輯熱換補洞（S1、S2）

工作包：
- 1a 換版日誌；開局、重連、旁觀副本重啟時補套用。
- 1b `LOADED` 分基底與覆寫兩層。
- 1c 排程指紋與三種狀態處理方式；清理邏輯從展示重置抽出共用。
- 1d 換版後立刻比對；檢查點帶開發世代；開發局額度規則。
- 1e `hero_hot_reload.lua`：刪掉失效的產生步驟、`--watch`、建置前擋不適用的改動、結果檔擴充。
- 1f `--dev-hot` 開關、握手的開發旗標、run 目錄的 `dev-hot.json`、靜態連結用戶端的專門錯誤。

驗收：
- 存檔到生效：連續 20 次改同一位英雄，中位數 ≤ 10 秒、最差 ≤ 20 秒；只改 `v3.lua` 數值中位數 ≤ 5 秒。數字取自結果檔。
- 換版後用戶端斷線重連、旁觀副本強制重啟各 5 次，之後跑到 600 秒，0 不同步。
- 換版後 1 秒內結果檔有第一次比對結果。
- 引導中、投射物飛行中、排程待發時各換一次，三種處理方式各跑一遍：行為符合 3.2 的表，權威端與副本摘要一致。
- 改一個技能的排程步驟後熱換，舊排程被取消，結果檔列出數量。
- 新增一個技能後熱換，被拒並回 `ids_changed`；改 `script-abi` 後在編譯前就被擋。
- 被換以外的 193 個模組雜湊在換版前後相同。
- 正式路徑不變：不帶 `--dev-hot` 的無畫面批次，同種子的重播摘要與改之前逐 tick 相同；`verify_moba_local_baseline` 的數字差異在雜訊內。
- 靜態連結用戶端（`scripts\linked` 的範例）連開發局，收到專門錯誤。

### 階段二：玩法資料覆寫（S3）

工作包：
- 2a `dev-content-overlay` 編譯選項與查詢路徑；`OM_DEV_HOT=1;` 標記。
- 2b `scripts\content_overlay.lua`（可指影子目錄）。
- 2c 同 tick 廣播、寫進輸入紀錄與換版日誌；`moba_headless --overlay`。
- 2d 逐模組套用（沿用 `dev_reload_runtime_lua_content`）、場上單位刷新。
- 2e 啟動前檢查與效能量測的防呆。

驗收：
- 改一位英雄的基礎攻擊力與攻擊前搖，≤ 3 秒在同一局生效；場上既有單位的數值跟著變；之後 600 秒 0 不同步。
- 回傳的「改了哪些鍵」和實際編輯逐項相同。
- 改一筆被規則擋的資料（例如道具目錄結構），整包退回，場上狀態不變，回傳指出規則。
- 身分雜湊不同的包被拒。
- 無畫面重播：同一份輸入加同 tick 的覆寫，摘要逐 tick 相同。
- 用影子目錄的 `lua_data` 套用時，live 的 `scripts\lua_data` 沒有任何檔被改（比對修改時間與雜湊）。
- 不帶編譯選項的正式建置：執行檔沒有開發標記；效能量測數字差異在雜訊內。
- 開發版執行檔不帶 `--dev-hot` 啟動，被啟動前檢查拒絕；效能量測腳本遇到開發版拒絕。

### 階段三：呈現資料覆寫（S4）與無畫面情境（S5）

工作包：
- 3a `om-content` 的覆寫目錄與重讀；`scripts\presentation_overlay.lua`。
- 3b `hero_reload` 附帶該英雄的說明文字與 `extras`（解 4.2 的兩份問題）。
- 3c 情境執行器（載 DLL、不重編測試）與 `scripts\scenario_run.lua`。

驗收：
- 改一個 cue 的色調或尺寸、一個技能的出手秒數，≤ 2 秒後下一次播放用新值；模擬摘要不受影響。
- 熱換改了傷害數值的英雄後，用戶端技能說明顯示新值。
- 改一位英雄後跑它的全部情境，只重編兩個 crate；單一情境 ≤ 15 秒；同種子跑兩次結果相同。
- 情境執行器對 10 位英雄的結果，和現有 `v3_conformance_tests` 一致。

### 階段四：MCP 與編輯器接上

工作包：
- 4a 七個工具包成編輯服務的工作型別；事件。
- 4b 編輯器計畫文件的三處更新；參數分級加「開發局可試」。
- 4c（選做）跨機：DLL 與覆寫包由開發通道傳送。
- 4d（選做，需使用者同意）資料雜湊拆成玩法與呈現兩個。

驗收：
- AI 全程只用工具完成一次：改一招的數值 → `hero_reload` → `scenario_run` 拿到變化 → `reload_revert` 回到基底。不手動下指令。
- 每種失敗類別各製造一次，回傳的類別與下一步正確。
- 編輯服務不出現在任何機器鎖的取得紀錄（比照編輯器計畫階段 4 的驗收）。

---

## 9. 風險與未決問題

### 風險

1. **資料覆寫讓開發版與正式版行為分岔。** 查詢路徑多一層，萬一覆寫為空時結果和內嵌常數不完全相同，開發局試出來的結果就不能代表正式版。對策：階段二驗收要求「空覆寫的開發版」和正式版的無畫面摘要逐 tick 相同。
2. **`keep` 讓新程式讀到舊格式的狀態。** 排程指紋只涵蓋排程列；buff payload 的欄位變動抓不到。對策：產生碼讀欄位失敗用預設值；開發局在外層接住 panic 降成 `cancel`。**panic 跨 DLL 邊界能不能安全接住沒查。**
3. **舊 DLL 不釋放。** 一個下午換幾百次會累積。對策只有警告與重開。
4. **`ability_kit` 各 DLL 一份。** 改共用層後只換一位英雄，會出現新舊共用層並存，行為和全部重建後不同。對策：警告或 `--strict` 拒絕。
5. **開發版要全部重建一次。** 194 個 DLL 加各執行檔，時間沒有文件記載；`dev-hot` 下 `omoba-core` 單獨就要 2 分 25 秒（`execution-status.md:1579`）。
6. **兩套額度互相影響。** 後端額度先到、同隊真人越多越快結束（`W10.md:115-122`）。開發局的歸零規則要兩邊同時改，漏一邊就會被另一邊結束。
7. **同機限制。** 階段一到三都只支援同一台機器；路徑不存在時要給明確錯誤。
8. **和其他 session 搶建置。** 熱重載在 `scripts\target` 編譯，別人同時建置會互等。對策是用自己的 target 目錄；**熱重載要不要拿 build lock 沒查**。
9. **檔案監看誤觸發。** 產生器輸出、編輯器暫存檔可能觸發重編。對策：只看來源副檔名、防抖、內容雜湊沒變就不編。
10. **展示重置的清理範圍。** 抽成共用後若清得比現在多，會影響既有錄影流程。對策：抽函式時行為不變，以現有展示錄影回歸確認。

### 未決問題（需要查證或使用者決定）

| 問題 | 誰決定 |
|---|---|
| omfre 桌面用戶端實際的 script 來源；熱換後它的畫面資料會不會更新 | 階段零查 |
| 冷卻、耗魔、英雄基礎數值讀 DLL 還是 host | 階段零查 |
| `ensure_compatible_with` 擋的那些規則能不能放開 | 階段零查 |
| 英雄基礎數值要不要搬進英雄 DLL（讓它跟邏輯一起換，但會動到模擬行為與行為版本號） | 使用者 |
| 資料雜湊要不要拆成玩法與呈現兩個（影響正式路徑的三道檢查） | 使用者 |
| Unreal 前端要不要也做呈現資料覆寫；它執行期怎麼讀 `DefaultGame.ini` 沒查 | 使用者 |
| Android 靜態連結用戶端要不要支援熱重載 | 使用者 |
| 新增或刪除技能能不能不重開（現在一律拒絕；要做得動身分雜湊與 host 的 id 配號） | 使用者，建議先不做 |
| `base_content` 與 `items` 要不要開放熱換 | 使用者，建議階段三後再評估 |
| 開發局不同步時是「暫停並回報」還是「照舊結束」 | 使用者，設計預設前者 |
| 熱重載工具由誰維護、放在哪條工作線 | 使用者 |

### 這次沒查的項目

- `OUT_DIR` 產生碼是否含靜態狀態；設計文件說的 lint 是否存在。
- `dev_lua_hot_reload` 的完整流程與它是否通知副本。
- `receive_rebase_manifest` 內部是否保留副本的 script 註冊。
- `tools/lua-host` 有沒有檔案監看能力。
- 副本換版失敗（`GameplayStep`）之後的實際收場。
- `omb-mcp` 的工具清單（搜 `omb-mcp\src` 的工具名樣式沒有命中，沒進一步讀）。
- 全部重建的實測時間。

### 相關檔案

- `D:\omoba\scripts\hero_hot_reload.lua`、`D:\omoba\scripts\Cargo.toml`、`D:\omoba\scripts\run_artifacts.lua`、`D:\omoba\scripts\moba_role_launch.lua`、`D:\omoba\scripts\run_moba_split_local.lua`
- `D:\omoba\omoba-core\src\scripting\loader.rs`、`D:\omoba\omoba-core\src\scripting\handshake.rs`
- `D:\omoba\omoba-core\src\runtime\native\scripting\registry.rs`、`D:\omoba\omoba-core\src\runtime\filtered_specs.rs`、`D:\omoba\omoba-core\src\runtime\team_projector.rs`、`D:\omoba\omoba-core\src\runtime\authority_recovery.rs`、`D:\omoba\omoba-core\src\runtime\observer_validation.rs`
- `D:\omoba\omb\src\state\core.rs`、`D:\omoba\omb\src\state\script_hot_reload.rs`、`D:\omoba\omb\src\state\dev_lua_hot_reload.rs`、`D:\omoba\omb\src\state\accepted_input_log.rs`、`D:\omoba\omb\src\bin\moba_headless.rs`、`D:\omoba\omb\src\transport\kcp_transport.rs`
- `D:\omoba\omoba-client-runtime\src\runtime.rs`、`D:\omoba\omoba-client-runtime\src\divergence.rs`
- `D:\omoba\omoba-template-ids\build.rs`、`D:\omoba\omoba-template-ids\src\lib.rs`、`D:\omoba\omoba-template-ids\src\runtime_content.rs`、`D:\omoba\omoba-content-model\src\lib.rs`
- `D:\omoba\scripts\script-abi\src\manifest.rs`、`D:\omoba\scripts\script-abi\src\ability.rs`、`D:\omoba\scripts\base_content\src\v3_conformance_tests.rs`
- `D:\omoba\proto\game.proto`
- `D:\omoba\docs\plans\2026-12-24-omfre-editor\README.md`、`D:\omoba\docs\plans\2026-10-28-history-nobu-full-port\m3-rust-codegen-design.md`、`D:\omoba\docs\plans\2026-10-24-omfue-month-mvp\execution-status.md`、`D:\omoba\omfre\docs\status\W10.md`