## 總結

單一英雄 DLL 的對局中熱替換（M3' ②）已經做在程式裡，後端與副本在同一個 tick 一起換，不是從零開始。資料熱重載是另一條舊路（Lua 內容），所有正式啟動腳本都把它關掉。主要缺口有三個：換過之後重新建立的副本會退回舊 DLL；靜態連結用戶端不能參與；換檔通知帶的是本機檔案路徑，只適用同一台機器。全部只讀程式，沒有建置、沒有實跑。

## 1. 已有的單英雄熱替換流程

- **工具**：`scripts/hero_hot_reload.lua:76-132`。
  - 只重編一位英雄：`cargo build -p <模組> --profile dev-hot`（96-98 行）。
  - 複製成新檔名 `<run>/artifacts/scripts-hot/<模組>.<generation>.dll`，寫 `request-<generation>.json`（105-116 行）。
  - 等後端回 `request-<generation>.result.json`，印出生效 tick（118-131 行）。
- **編譯設定**：`scripts/Cargo.toml:39-44`，`dev-hot` 是 opt-level 1、codegen-units 256、incremental。
- **開關**：後端要有 `OMB_SCRIPT_HOT_DIR` 才收請求（`omb/src/state/script_hot_reload.rs:29-33`）。
  - `scripts/moba_role_launch.lua:36,589` 的 `--script-hot-reload` 會設這個變數。
  - `scripts/run_moba_split_local.lua:28,134` 會把同一個參數轉給它。
- **後端**：`omb/src/state/core.rs:564-602`。
  - 每 30 tick 看一次請求目錄（`POLL_TICKS`，`script_hot_reload.rs:17`）。
  - 在該 tick 模擬之前呼叫 `apply_hot_swap`，寫進輸入紀錄（`omb/src/state/accepted_input_log.rs:50-53`）。
  - 把這次替換放進 `ScriptSwapsThisTick`。
- **送給副本**：`omoba-core/src/runtime/team_projector.rs:566-569,1318` 把替換放進該 tick 的隊伍封包，欄位是 `TeamTickFrame.script_module_swaps`（`proto/game.proto:1113,1116`）。
- **副本**：`omoba-core/src/runtime/selective_replica.rs:731` 取出，`omoba-core/src/runtime/filtered_specs.rs:1213-1220` 在同一 tick 模擬前套用。失敗回 `ReplicaRuntimeError::GameplayStep`。
- **替換本體**：`omoba-core/src/scripting/loader.rs:341-367`。
  - 驗 SHA-256、載入、驗模組名。
  - `ScriptRegistry::replace_module` 換掉註冊。
  - 重建技能資料表（`populate_ability_registry`）。
  - 更新已載入清單（`record_module_swap`，136-144 行），整組檔案雜湊跟著變。
- **限制一**：`omoba-core/src/runtime/native/scripting/registry.rs:118-153`。新版必須註冊完全相同的單位與技能 id，否則拒絕，訊息要求重開。舊 DLL 不卸載。
- **限制二**：`loader.rs:301-312`。熱替換只要求內容目錄的「身分雜湊」相同（英雄與技能 id 結構），數值可以不同。一般載入要求整個內容標記相同（`loader.rs:321-330`）。
- **離線驗收入口**：`omb/src/bin/moba_headless.rs:89-121,456-479` 的 `--hot-swap TICK=MODULE=PATH`，跑完會用同一 tick 替換的重播逐 tick 比對。
- **設計文件**：`docs/plans/2026-10-28-history-nobu-full-port/m3-rust-codegen-design.md:118-134`。
  - 第 134 行提到「新版刪改排程中的步驟時要取消排程」，有沒有實作沒查。
- 實機局有沒有實際跑過熱替換、有沒有紀錄：沒查。

## 2. 握手

- **兩種模式**：`omoba-core/src/scripting/handshake.rs:101-132`。
  - 檔案雜湊：只比整組 DLL 的雜湊。
  - 內容版本（預設）：依序比內容目錄資料雜湊、`SCRIPT_BEHAVIOR_VERSION`（目前是 2，第 16 行）、模組名清單含順序。
- **熱替換時強制檔案雜湊**：`omb/src/transport/kcp_transport.rs:250-261`。有 `OMB_SCRIPT_HOT_DIR` 就不管 `OMB_SCRIPT_HANDSHAKE` 設什麼。
  - 靜態連結用戶端的檔案雜湊是空字串（`loader.rs:124-128`），所以連不上開了熱替換的後端。
  - `handshake.rs:176-177` 的測試確認這種情況回 `SCRIPT_MODULES_HASH_MISMATCH`。
- **用戶端宣告的內容**：`loader.rs:93-105`。本程序已載入就宣告已載入的那組（含熱替換後的雜湊），否則宣告目錄裡將要載入的那組。
- 握手只在加入時比一次。對局中程式是否相同，靠逐檢查點比對發現（`handshake.rs:6-7`）。

## 3. 逐檢查點比對與不同步額度

- **間隔**：預設每 120 tick（`team_projector.rs:164,695,1271`）。
- **後端的旁觀副本**：`omb/src/transport/kcp_transport.rs:948` 啟動，和後端在同一個程序。
  - 不一致時 `omb/src/state/core.rs:1257-1305` 記 log，再呼叫 `report_observer_mismatch`。
- **後端額度**：`omoba-core/src/runtime/authority_recovery.rs:352-395`（不在 omb 底下）。
  - 每次回報排一次整隊重建（`FilteredRebase`），累計數加一。
  - 用戶端回報也加一，而且不設上限。
  - 累計達 `max_retries` 後旁觀副本再回報，就以 `observer-mismatch-after-rebase` 結束。
  - `max_retries` 的預設值沒查到程式位置；`omfre/docs/status/W10.md:115` 寫的是 3 次，且重建成功也不歸零。
- **用戶端額度**：`omoba-client-runtime/src/divergence.rs:16-20,47-53`。
  - 60 秒內重建 3 次仍不同步就結束。
  - 整局累計 8 次後再不同步也結束，原因是 `script-desync-check-versions`。
  - 斷線重連不歸零，用戶端程序重開才重新計數。

## 4. 副本怎麼拿到 script

- **預設載 DLL**：`ScriptSource::from_env()` 讀 `OMB_SCRIPTS_DIR` 目錄（`loader.rs:45-49`、`filtered_specs.rs:320-327`）。
  - 目錄有 `scripts-manifest.json` 時依清單載入並核對每檔 SHA-256（`loader.rs:186-241`）。
- **靜態連結只有兩處**：`omfre/android/app/src/runtime.rs:31` 與 `scripts/linked/examples/linked_client_runtime.rs:15`。
  - omfre 桌面的 `om-game`、`om-presentation` 相依 `omoba-client-runtime`，搜尋不到設成靜態連結的地方，推定走目錄載入。實際啟動環境沒查。
- **靜態連結遇到熱替換**：`apply_hot_swap` 一律用檔案路徑開 DLL，不看副本的 script 來源。靜態連結的副本技術上也會去開那個檔，手機上沒有這個檔就失敗。這是看程式推得，沒有實測。
- **旁觀副本**：每次啟動都用環境變數的目錄重新載入一整組 script（`omoba-core/src/runtime/observer_validation.rs:362`，呼叫 `from_start`）。

## 5. 對局中換掉後端一個英雄 DLL 會怎樣

**不走既有流程、直接換檔**
- 後端已經把 DLL 載進記憶體，換磁碟上的檔不影響執行中的後端。Windows 會不會擋覆寫沒查。
- 之後才載入的程序會出事：有 `scripts-manifest.json` 時 SHA-256 對不上，載入失敗（`loader.rs:201-207`）。
- 只讓後端換新程式而副本沒換：握手不會再比，下一個 120 tick 檢查點才發現，然後照第 3 節的額度重建到結束對局。

**走既有流程**
- 同機、都是目錄載入的後端與副本會在同一 tick 換，設計上不會不同步。

**程式裡看得到的缺口（都是讀程式推得，沒有實測）**
- **重新建立的副本退回舊版**。替換只在發生的那個 tick 的封包裡宣告；`proto/game.proto` 裡 `ScriptModuleSwap` 只出現在 1113、1116 行，開局訊息沒有帶。下面兩種情況都會從原目錄載回舊 DLL，新舊程式行為不同就會不同步：
  - 用戶端斷線重連：`omoba-client-runtime/src/runtime.rs:241` 重新 `bootstrap_with`。
  - 旁觀副本收到重新啟動訊息：`observer_validation.rs:344-389`。
- **已載入清單被蓋回**。每次整組載入都會覆寫全程序共用的清單（`record_loaded`，`loader.rs:160-164`）。旁觀副本和後端同一個程序，它重新啟動後，後端宣告的檔案雜湊會回到換之前的值。
- **路徑只在本機有效**。通知裡的 `file` 是後端機器上的絕對路徑（`hero_hot_reload.lua:108-115`），副本直接拿來開檔（`loader.rs:346`），不同機器的用戶端會失敗。
- **替換失敗沒有專門處理**。副本回 `GameplayStep` 錯誤，之後怎麼收場沒查。
- **數值快取不會更新**。host 自己編進去的內容目錄不會跟著換；英雄 DLL 以外快取的數值（例如已生成單位的基礎數值）會不會更新沒查。
- 前端（畫面端）在熱替換後要不要重讀技能說明、圖示等資料：沒查。

## 6. 副本與前端要同步換的最小條件

依現有實作：

- 後端以 `OMB_SCRIPT_HOT_DIR` 啟動，握手隨之變成檔案雜湊。
- 每個副本都從目錄載 DLL，而且讀得到通知裡的同一個檔案路徑，也就是同一台機器。
- 新 DLL 的模組名相同、註冊的單位與技能 id 完全相同、內容目錄身分雜湊相同。
- 用同一個 rustc 建置（AGENTS.md 的 `abi_stable` 規定）。
- 替換之後不能發生副本重新建立（重連、旁觀副本重啟），原因見第 5 節。

## 7. 有沒有重建機制可以換完後重新同步

有，但它只同步狀態，不同步程式。

- **整隊重建**：`authority_recovery.rs:367-371` 排 `FilteredRebase`。用戶端在 `omoba-client-runtime/src/runtime.rs:569-583` 收分塊與清單後套用。
- **較小的修補**：單一元件修補與單一單位替換（`authority_recovery.rs:305-348`）。
- **原地重建保留副本的 script 註冊**：從 `runtime.rs:575-578` 看，是在同一個 `replica` 上套用。`receive_rebase_manifest` 的內部沒有讀。
- 兩邊程式不同時，重建後還會再不同步，額度用完就結束（`divergence.rs:3-8` 的說明）。
- 重建之後沒有任何地方重新套用熱替換（第 5 節）。

## 8. 單機開發模式的寬鬆路徑

- **有，就是第 1 節那條**：`run_moba_split_local.lua --script-hot-reload` 加 `hero_hot_reload.lua --hero <id> --run <run 目錄>`。同機共用檔案路徑，設計文件明講只給開發用（`m3-rust-codegen-design.md:133`）。
- **無畫面模式**：`moba_headless` 有 `--hot-swap`，並有同程序的旁觀比對（`moba_headless.rs:91-93`）。
- **沒有放寬的部分**：搜尋不到關掉檢查點比對或放寬不同步額度的開發開關。只搜了 hot、handshake 相關字串，不算完整清查。
- **資料熱重載（Lua 內容）**：
  - 後端有 `omb/src/state/dev_lua_hot_reload.rs`，每 250 毫秒掃檔、500 毫秒防抖（56-57 行）。
  - 重載後 `omb/src/state/core.rs:683-694` 重建塔、技能登記表，並刷新場上英雄、小兵、塔的基礎數值。
  - 需要 `runtime-lua-content` 編譯選項（`core.rs:604,615`），以及 `OMB_LUA_CONTENT`、`OMB_LUA_HOT_RELOAD` 兩個環境變數（`omoba-template-ids/src/runtime_content.rs:147-149`）。
  - 正式啟動腳本都設成 0（`scripts/moba_role_launch.lua:385,536,586,609`、`scripts/run_ue.lua:13`），用戶端相依都用 `compiled-content-only`（`omfre/crates/om-game/Cargo.toml:40`）。
  - `runtime_content.rs:1915-2466` 有一批測試，名稱都是「改某類資料要重建、不能熱重載」（對局目錄、配裝、技能成長、地圖、收入、擊殺金、回城等）。內容沒讀。
  - 這條路有沒有把重載傳給副本：沒查到。`pending_apply_tick` 只看到後端自己用。

## 9. W10 對握手與靜態連結的說明

來源是 `omfre/docs/status/W10.md`。

- 第 6 行：`scripts/linked` 把 194 個模組連進同一個執行檔，由 `scripts/gen_linked_scripts.lua` 產生。
- 第 9 行：預設握手已換成內容版本，要用回檔案雜湊設 `OMB_SCRIPT_HANDSHAKE=file-hash`。
- 第 14 行：不同步重建次數改成整局累計，60 秒 3 次或整局 8 次。
- 第 18 行：無畫面連線測試涵蓋檔案雜湊、中途重連、內容版本、靜態連結用戶端，都通過。
- 第 23 行：沒有在實機局製造真的不同步，額度規則只有單元測試驗證。
- 第 115-122 行：後端另有一套額度而且先到，同隊真人越多越快結束，3 到 5 位真人時可能第 1 次就結束。修法 B 沒做。
- 第 175-176 行：194 個模組連成單一 `.so`，體積從 15.2 MB 變 30.3 MB。
- 第 181 行：靜態連結的順序必須和 `scripts-manifest.json` 相同，否則握手拒絕。
- 第 184-191 行：依賴檔案雜湊的地方清查表，其中 `script_hot_reload.rs` 一列寫「開啟熱替換時強制用檔案雜湊握手」。

## 10. 和編輯器計畫的關係

- `docs/plans/2026-12-24-omfre-editor/README.md:34` 寫「遊戲執行檔只從資產套件讀東西，沒有熱重載」，目前唯一能熱重載的是特效檢視器 `om-fx view`。
- 這份計畫沒有提到既有的 script 熱替換（搜 hot、熱 只有這一處相關）。
- `omoba-status` 連線工具這次連線失敗，沒有用到。