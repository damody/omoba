# 角色邏輯的組織、載入與現行熱加載（唯讀清查，2026-12-24）

結論先講：**「單獨換掉一位英雄的 DLL」已經做出來了**（M3' ②，2026-10-29 放回 live），但只在特定條件下生效，離「快速編輯快速測試」還有幾個缺口。以下都是讀程式與文件得到的，沒有建置、沒有執行。

## 1. 角色邏輯怎麼組織

- **每位英雄兩個 crate**（`D:\omoba\scripts\Cargo.toml:3-13`）：
  - `scripts\heroes\<hero>\` 是 rlib `hero_<id>_impl`，放技能本體。例：`scripts\heroes\akechi_hidemitsu\Cargo.toml`，`src\lib.rs` 只有 41 行。
  - `scripts\heroes\<hero>\dll\` 是 cdylib `hero_<id>`，只有一個 `#[export_root_module]` 轉呼叫 rlib 的 `get_manifest()`。
  - 拆兩層的理由寫在 dll 的 `lib.rs` 檔頭：base_content 的測試連結 rlib，cdylib 沒人依賴，測試建置不會覆寫 DLL。
- **技能程式是產生的**：每位英雄的 `build.rs` 在每次建置前跑 `docs\character_pipeline\tools\v3_rust.lua --hero <pkg> --single $OUT_DIR/generated.rs`，來源是 `docs\character_pipeline\packages\<hero>\v3.lua`（`scripts\heroes\akechi_hidemitsu\build.rs`）。數值也在這份產生碼裡，所以改數值等於重編該英雄。
- **數量**：`scripts\heroes\` 有 192 個目錄（85 個是 `_old` 技能組變體），`scripts\hero_dlls.lua` 有 192 列；加上 `base_content` 與 `items` 共 194 個模組。`scripts\*.dll` 現有 194 個。
- **整組清單**：`scripts\script_dlls.lua:17-25`，順序是 base_content、items、再依 `hero_dlls.lua`；host 照這個順序載入。
- **共用層**：`scripts\ability_kit\`（rlib，每個 DLL 各自靜態連一份）。

## 2. script-abi 介面與狀態歸屬

- **根模組**：`scripts\script-abi\src\manifest.rs:33-61` 的 `Manifest`，六個 `extern "C"` 進入點：`units`、`abilities`、`dev_reload_runtime_lua_content`、`module_id`、`content_marker`、`content_identity`。`RootModule` 實作在 63-68 行。
- **兩個 sabi_trait**：
  - `UnitScript`（`script.rs:20-273`）：`on_spawn`、`on_tick`、`on_death`、`on_damage_taken`、`on_attack_hit` 等，全部 `&self`。
  - `AbilityScript`（`ability.rs:27-237`）：`execute`、`execute_disclosed`、`on_scheduled`、`on_status_event`、`on_damage_pre`、`on_channel_*`、`on_aura`、`on_phase_start` 等，全部 `&self`。
  - 技能中繼資料以 JSON 字串過 FFI（`AbilityDefFFI.def_json`，`ability.rs:245-250`）。
- **狀態都在 host**：script 只透過 `&mut GameWorldDyn` 改世界（`world.rs`）。設計文件明訂 BuffStore、排程器的下一步、冷卻、充能都在 host，DLL 不存狀態（`docs\plans\2026-10-28-history-nobu-full-port\m3-rust-codegen-design.md:131`）。
- **script 自己的全域狀態**：在 `scripts\{ability_kit,base_content,items,script-abi,heroes}` 搜 `thread_local!`、`static mut`、`OnceLock`、`LazyLock` 等，只在兩個測試檔命中（`base_content\src\single_lane_match_tests.rs`、`v3_conformance_tests.rs`）。
  - 例外一：每個 DLL 各連一份 `omoba-template-ids`，裡面有執行期 Lua 內容快照（`ability_kit\src\module.rs:23-41`）。
  - 例外二：`OUT_DIR` 裡的產生碼沒查。
  - 設計文件說「lint 會檢查 static mut／thread local」，但在 `scripts\*.lua` 與 `docs\character_pipeline\tools\*.lua` 沒搜到這個檢查。

## 3. 載入器與驗證（`omoba-core\src\scripting\loader.rs`）

- **來源兩種**（37-57 行）：`Directory`（讀 `OMB_SCRIPTS_DIR`，預設 `./scripts`）與 `Linked`（靜態連結）。
- **目錄載入**（186-241 行）：
  - 有 `scripts-manifest.json` 時只依它的順序載入，逐檔核對 SHA-256 與模組名（245-264 行）。
  - 沒有時掃描目錄、依檔名排序。
  - 同一模組載入兩次會拒絕。
- **內容檢查**（321-330 行）：`content_marker` 必須等於 host 的 `CONTENT_CATALOG_MARKER`，否則拒絕；`load_scripts_dir` 驗證失敗直接 panic（155-158 行）。
- **abi_stable 快取的繞法**：`RootModule::load_from_file` 依型別只快取第一個，第二個 DLL 會拿回第一個的 manifest（E232）。現行改用 `lib_header_from_path(path)` 加 `init_root_module::<Manifest_Ref>()`（291-296 行），保留版本與 layout 檢查、不經快取。所以所有 DLL 匯出同一種 `Manifest_Ref`，熱加載只要換檔名。
- **已載入清單**：程序全域 `static LOADED: RwLock<Vec<ScriptModule>>`（68 行），握手與重播檔用 `script_modules_hash()`。

## 4. ScriptRegistry 能不能中途換一個模組

可以，`omoba-core\src\runtime\native\scripting\registry.rs`：

- **結構**（21-40 行）：`scripts`（unit id → `UnitScript_TO`）、`abilities`（ability id → `(AbilityDef, AbilityScript_TO)`）、`_manifests`、`modules`（每個模組註冊了哪些 id）、`_retired`（換下的舊 manifest）。
- **`replace_module`**（118-153 行）：依 module id 找到位置，要求新版註冊的 unit 與 ability id **完全相同**，否則回錯誤「restart instead」；通過就覆寫 trait 物件，註冊順序不變。
- **有沒有被別處快取**：
  - `omb`、`omoba-core`、`omoba-client-runtime` 內 `UnitScript_TO`／`AbilityScript_TO` 的非測試使用只在 registry 與 dispatch 的借用參數（`dispatch.rs:2331`），沒看到另存函式指標。
  - registry 是單一擁有者，在 state 欄位與 ECS resource 之間用 `mem::take` 搬移（`omb\src\state\core.rs:1168-1170`、`omoba-core\src\runtime\filtered_specs.rs:1474-1476`、`simulation_driver.rs:222`），沒有 `Arc` 共用。
  - 中繼資料有一份複本在 ECS 的 `AbilityRegistry`；`apply_hot_swap` 會用 `populate_ability_registry` 重建（`loader.rs:357`、`initialization.rs:2114-2130`）。
  - 其他由 `AbilityDef` 衍生的快取（例如已送給前端的技能資料）會不會跟著更新，沒查。
- registry.rs 檔頭註解還寫「H1 - 無熱重載」，已過時。

## 5. Windows 檔案鎖定與卸載

- **不卸載**：舊 DLL 的 manifest 留在 `_retired`，映射不釋放（`registry.rs:38-39`、設計文件 132 行「載入次數太多時重開」）。
- **每個 launch 複製整組**（E124）：`scripts\run_artifacts.lua:150-215` 的 `stage_base_content` 把整組複製到 `<run>\artifacts\scripts\`，寫 `scripts-manifest.json` 與 `script-modules.txt`；複製期間來源變動就重試。所以 `scripts\target\<profile>` 的建置輸出不被鎖。
- **熱加載用新檔名**：`<run>\artifacts\scripts-hot\<package>.<generation>.dll`（`hero_hot_reload.lua:105-109`）。同一路徑再載入只會拿到已映射的那份（`loader.rs:298-299`）。

## 6. 現行開發用熱加載做到哪裡

**觸發**：
- 開局加 `--script-hot-reload`（`run_moba_split_local.lua:28,134`、`moba_role_launch.lua:36,589`），它設 `OMB_SCRIPT_HOT_DIR=<run>\artifacts\scripts-hot`。
- 之後跑 `tools\lua\lua.exe scripts\hero_hot_reload.lua --hero <id> --run <run 目錄>`，可加 `--no-generate`、`--no-build`、`--timeout`、`--target-dir`。

**腳本步驟**（`scripts\hero_hot_reload.lua:76-132`）：
1. 找 `scripts\v3_rust.lua` 產生程式；這個路徑不存在就略過（85-91 行）。產生器實際在 `docs\character_pipeline\tools\`，由 build.rs 執行，所以這步現在等於不做。
2. `cargo build -p hero_<id> --profile dev-hot --features hero_<id>/compiled-content-only`。dev-hot 設定在 `scripts\Cargo.toml:39-44`（opt-level 1、256 codegen units、incremental）。
3. 複製成新檔名、算 SHA-256、寫 `request-<gen>.json`（先寫 `.partial` 再改名）。
4. 每 200 ms 輪詢 `request-<gen>.result.json`，預設最多等 60 秒。

**在哪些程序生效**：
- **後端 authority**：每 30 tick（0.5 秒）在步進前看一次請求目錄（`omb\src\state\script_hot_reload.rs:17`、`core.rs:564-602`、呼叫點 `core.rs:1009`）。套用後寫進 `ScriptSwapsThisTick` 與 accepted-inputs（`accepted_input_log.rs:50`），再回寫結果檔。
- **replica**（client runtime 與伺服器內的 observer）：authority 把換版放進同一 tick 的 `TeamTickFrame.script_module_swaps`（`proto\game.proto:1110-1113`、`team_projector.rs:567,1318`）；replica 在步進該 frame 前呼叫同一個 `apply_hot_swap`（`filtered_specs.rs:1213-1220`），失敗就回 `GameplayStep` 錯誤。
- **headless**：`moba-headless --hot-swap TICK=MODULE=PATH`，跑與重播都在同一 tick 換版並逐 tick 比對（`omb\src\bin\moba_headless.rs:89-119,350,456-479`）。

**`apply_hot_swap` 的檢查**（`loader.rs:341-367`）：檔案 SHA-256、catalog identity 相同（只比英雄與技能 id 結構，數值可變，301-312 行）、模組名相符、`replace_module` 的註冊清單相同。

**握手**：設了 `OMB_SCRIPT_HOT_DIR` 就強制用檔案雜湊握手（`omb\src\transport\kcp_transport.rs:250-261`）。

**文件記載的實測**（`docs\plans\2026-10-24-omfue-month-mvp\execution-status.md:1573-1579`）：
- 實機局熱加載 hero_a02 全流程 8.3 秒（重編 7.4 秒），authority、兩個 observer、兩個 client replica 同一 tick 換版，之後 0 mismatch。
- 改 `v3.lua` 一個回血數值只重編兩個 crate，2.4 秒；換版後第一次施放起結果跟著變。

**測試**：
- `scripts\tests\hero_hot_reload_test.lua`：假建置輸出與假回覆，3 組。
- `script_hot_reload.rs:82-111`：請求依世代取一次。
- `scripts\base_content\src\lib.rs:628-670`：`replace_module` 就地替換與拒絕。

## 7. 已知限制與缺口

- **只能改既有技能的程式與數值**。新增或刪除技能、單位、改 id 會被拒絕，要重開（`registry.rs:137-142`、`loader.rs:304-309`）。
- **靜態連結的用戶端加不進熱加載局**：強制檔案雜湊後，`Linked` 來源的雜湊是空字串，會被 `SCRIPT_MODULES_HASH_MISMATCH` 拒絕（`handshake.rs:176-177` 的測試）。
  - 目前搜到用 `ScriptSource::Linked` 的只有 `omfre\android\app\src\runtime.rs:31` 與 `scripts\linked\examples`、`tests`。
  - omfre 桌面用戶端實際用哪種來源，沒查到明確程式。
- **限同一台機器**：請求與 frame 裡的 `file` 是 authority 寫下的路徑，replica 直接開同一個路徑（`loader.rs:346`）。這是依程式推論，沒實測跨機。
- **排程中的步驟相容性沒看到實作**：設計文件 134 行要求新版改了 `Step` 時取消舊排程，`apply_hot_swap` 裡沒有這段。
- **舊 DLL 不釋放**，換多次記憶體只增不減。
- **正式路徑關閉**：`moba_role_launch.lua:586` 固定 `OMB_LUA_CONTENT='0'`、`OMB_LUA_HOT_RELOAD='0'`；沒設 `OMB_SCRIPT_HOT_DIR` 的局不輪詢。
- **資料熱重載是另一條線**：`omb\src\state\dev_lua_hot_reload.rs` 加 `Manifest.dev_reload_runtime_lua_content`（`registry.rs:262-293`），需要 `runtime-lua-content` feature 與兩個環境變數。但 `hero_hot_reload.lua` 是用 `compiled-content-only` 建置，兩者目前不相容。這條線的完整流程沒細查。
- **編輯器計畫沒接上**：`docs\plans\2026-12-24-omfre-editor\README.md:34` 寫「遊戲執行檔只從資產套件讀東西，沒有熱重載」，全文沒提到 `hero_hot_reload` 或 script DLL 熱替換。
- **omfre 端沒有對應入口**：`omfre\` 內搜 `hot_reload`／`OMB_SCRIPT_HOT`，只有 `omfre\docs\status\W10.md:189` 一處清查紀錄。

## 沒查的項目

- `OUT_DIR` 產生碼是否含靜態狀態。
- omfre 桌面用戶端的 script 來源與啟動腳本。
- `dev_lua_hot_reload` 的完整流程與 replica 端行為。
- 熱替換後前端（UE／omfre）技能說明與圖示是否更新。
- `omoba-status` MCP 伺服器連線失敗，沒用到它。