# AGENTS.md

This file provides guidance to Codex when working with code in this repository.

## 專案概觀

`omoba` 是 MOBA / TD 雙模式 Rust 遊戲。正式維護範圍是後端 `omb`、共用 Rust／內容生成與新前端 `omfre`（Rust＋Vulkan）；場景、英雄、塔與技能行為由 `scripts/base_content.dll` 透過 `abi_stable` FFI 載入。

依使用者 2026-12-25 指示，前端以 `omfre` 為主。Unreal 前端 `omfue` 只用來匯入模型與動作、比對畫面，不再保證可以玩，也不納入遊戲驗收；放回工具原有的 `omfue` 編譯檢查照舊保留，匯入流程才不會壞。`omfre` 的規則與分工見 `omfre/docs/COORDINATION.md`，使用者的決定見 `omfre/docs/handoff/2026-12-25/DECISIONS.md`。

`omfx`／Fyrox 保留為歷史程式，不再新增功能、修復相容問題、編譯驗證或納入驗收。共用 schema／Rust API 變更只維護正式後端、`omfre` 與 `omfue` 的匯入用途，不為 `omfx` 補接線。以上決定都不授權刪除 `omfue`、`omfx` 的檔案或 submodule。

正式建置涉及 `scripts/`、`omb/`、`omoba-client-runtime/` 與 `omfre`，不包含歷史 `omfx` workspace。所有工作流邏輯使用 Lua 5.4，固定由實際 clone 根目錄的 `tools\lua\lua.exe` 執行；常用入口保留根目錄薄 `.bat` wrapper。

## Toolchain

- 固定使用 Rust `1.100.1`，以 `rust-toolchain.toml` 為準。
- `abi_stable` 要求 host 與 script DLL 使用同一個 rustc，不要單獨升級某個 workspace 的 toolchain。

## 根目錄保留腳本

根目錄只保留這四個 `.bat`：

| 情境 | 指令 |
|---|---|
| 一般 dev run | `run.bat` |
| 高負載 / 10000 entity run | `run_10000.bat` |
| 本機雙玩家 run | `run_2player.bat` |
| Unreal frontend run | `run_ue.bat` |

不要新增根目錄 `.sh` 或其他 `.bat`。四個 `.bat` 只能定位並呼叫對應 Lua、轉送 `%*`、回傳 exit code，不得包含建置或程序邏輯。若修改 `.bat`，必須維持 CRLF 行尾與 UTF-8 無 BOM。

一般工具入口從 clone 根目錄使用 `tools\lua\lua.exe scripts\<tool>.lua`。不得新增 PowerShell、Python 或 shell fallback；Lua 標準庫缺少的平台能力由 `tools/lua-host` 提供。

## 常用手動指令

```bat
cargo test --manifest-path omb/Cargo.toml -p omobab
cargo test --manifest-path scripts/Cargo.toml -p omb-script-abi
cargo test --manifest-path scripts/Cargo.toml -p base_content
```

產生 unit / script API catalog：

```bat
cargo build --manifest-path scripts/Cargo.toml -p base_content --release
copy /y scripts\target\release\base_content.dll scripts\base_content.dll
cargo run --manifest-path omb\Cargo.toml -p omobab --bin gen-docs --features gen-docs --release
```

DLL 一律 stage 到 repo 的 `scripts\base_content.dll`，不要複製到 `omb\scripts\`；`gen-docs` 依序找 `scripts/base_content.dll`、`../scripts/base_content.dll`、`scripts/target/<profile>/base_content.dll`。

產物位於 `omb/target/docs/index.html`。

## 目錄架構

Submodules：

- `omb/`：後端，bin/package 名稱為 `omobab`。
- `omfre/`：現在的主要前端（Rust＋Vulkan）。
- `omfue/`：Unreal 前端，只用來匯入模型與動作、比對畫面。
- `omfx/`：Fyrox 前端（歷史程式）；`executor` 是 native launcher。
- `map_editor/`：地圖編輯器。
- `specs/`：forked ECS。
- `log4rs/`：forked logging。
- `mqtt_log_viewer/`：MQTT log viewer。

Monorepo 目錄：

- `omoba-core/`：client/server 共用 schema、transport client、deterministic runtime native pieces。
- `omoba-sim/`：deterministic simulation primitives。
- `omoba-template-ids/`：Lua/template data 的 build-time generated IDs 與 story data。
- `scripts/script-abi/`：host 與 script DLL 唯一共用 ABI crate；只能放 `abi_stable` 友善型別。
- `scripts/base_content/`：塔、英雄、召喚物、技能的 script 實作。
- `scripts/lua_data/`：story/map/template Lua source。
- `eui/`：omfx 使用的 immediate-mode GUI。
- `omb-mcp/`：query-only KCP MCP server。
- `proto/game.proto`：prost/tonic 共用 schema。
- `docs/plans/`：設計與實作紀錄。

`omb/` 單獨 clone 無法 build，必須搭配完整 monorepo，因為有多個 `../` path dependencies。

## 核心注意事項

- ECS 使用 `specs` 0.20；`#[derive(Component)]` 來自 `use specs::Component;`。
- `scripts/script-abi` 是 host + cdylib 的共用邊界，不要在此引入 `specs`、`serde_json` 等 runtime-heavy dependency。
- transport feature 互斥：`mqtt` / `grpc` / `kcp`，default 是 `kcp`。
- `omb/game.toml` 的 `STORY` 切換 generated story id。
- 加入握手預設是「內容版本」（omfre 計畫方案丙，2026-12-23）：只比對 script 模組名清單、內容目錄身分與 `omoba-core/src/scripting/handshake.rs` 的 `SCRIPT_BEHAVIOR_VERSION`。修改會影響模擬結果的 script 行為（`scripts/base_content`、`scripts/heroes`、`scripts/items`、`scripts/ability_kit`、`omoba-core/src/runtime`、`omoba-sim`、`specs`）時，要把 `SCRIPT_BEHAVIOR_VERSION` 加一；忘記加會讓新舊用戶端連得上、打到一半才不同步。用 `tools\lua\lua.exe scripts\check_script_version.lua` 檢查。只改數值不用加，內容目錄身分已經涵蓋。要用回檔案雜湊比對設 `OMB_SCRIPT_HANDSHAKE=file-hash`。
- `hero.stats` 約每 0.3 秒由後端廣播一次，payload 會聚合 BuffStore 的 additive/multiplicative modifier。
- 新增 per-entity 每 frame UI/scene 操作時，要注意 stress 場景熱路徑，避免破壞既有節流。
- 每個 launch 自帶 base_content（E124）：`moba_role_launch` 從 `scripts/target/{debug,release}` 取最新建置複製到 `<run>/artifacts/scripts/`，server、client runtime、game.toml 與 UE 執行副本（`ue_run_snapshot`）都指向這份；launch preflight 不再檢查共用的 `scripts/base_content.dll`。其他 session 重建 base_content 不會擋下已開始或之後的 run。
- 遊戲程序從副本執行（E125）：`moba_role_launch` 把 omobab 與 client runtime 複製到 `target/run-bin/<key>/` 再啟動，`target/<profile>` 的 exe 永遠不被鎖，cargo 隨時可重建；不要再等別人的程序結束。用自己的 `CARGO_TARGET_DIR` 建置時設 `OM_RUST_RUN_BINARIES=<該 target 目錄>`，exe、moba-config、base_content 來源與 preflight 都跟著它。啟動前比對 server、runtime、renderer bridge 內嵌的 `OM_CONTENT_CATALOG_DATA_HASH` marker，與 authority 的 content hash 不一致就拒絕啟動，錯誤會指出要重建哪一個。二進位比 cargo dep-info（`<name>.d`）列出的任一來源舊時也會拒絕（E190），重建即可。
- omfre 前端的實機局可以同時跑多場（E197 改版，W17，使用者 2026-12-24 決定）：`omfre_run`、`omfre_run_split`、`omfre_run_series`、`omfre_reconnect`、`omfre_run_spotlight` 每場各自在 `target/locks/matches/<埠區段>` 登記（`scripts/match_slots.lua`），不互等；放掉或被殺只影響自己那一場的程序。沒給 `--port` 時自動配 42000 起、每場 100 個埠的一段，實際的埠印在畫面並寫進 `launch-plan.json`；給了就照用，被占會直接報錯。`--server-bind` 對外開放的主機仍預設 57061。後端的檔案紀錄在各局輸出資料夾的 `requests.log`：單檔 64 MB、最多三個，超過 3 天在下次啟動局時自動刪（`scripts/server_logs.lua`，使用者 2026-12-24）；除錯要保留時加 `--keep-logs` 或設 `OMOBA_KEEP_LOGS=1`，就不設上限也不清。亂數種子預設固定；要變化時加 `--seed 數字`，或在配方寫 `match_seed`。`tools\lua\lua.exe scripts\match_slots.lua` 列出現在有哪幾場。加 `--uses 路徑` 查某個發佈包現在有沒有局在用。同時最多 4 場（全機 CPU 八成的規定；`OMOBA_MATCH_LIMIT` 可調，0 為不限），滿了先到先得排隊，沒給 `--wait-live-lock` 時最多等兩小時；每場的核心數提示照當時的場數分攤。
- 全機 CPU 最多用八成（使用者 2026-12-24）：經 Lua 工具開的 cargo、UBT（`Build.bat`）、python、ffmpeg、blender 自動降低優先權，只在前 3/8 的 L3 晶粒上跑（這台是晶粒 0～2；只有一顆晶粒的機器用前 70%），子孫程序一併限制；其餘晶粒留給對局與計時，要計時的程式直接執行 exe，不要用 `cargo run`／`cargo test` 開。cargo 的工作數按同時建置數分攤（4 到 12）。實作在 `tools/lua-host/src/heavy.rs` 與 `dies.rs`，`omoba-lua-host` 只能在 `tools/lua-host` 原處編譯；單次關閉設 `OMOBA_CPU_CAP=0`。直接在殼層打的 cargo 不受這個限制，只有根目錄 `.cargo/config.toml` 的預設 12 個工作，所以盡量走 Lua 工具。
- 大型建置同時最多 3 個，先到先得（`scripts/build_slot.lua`，協調者 2026-12-24）：整個 workspace、整套 release、Android／發佈包、全量測試、十幾個程序的評測，用 `tools\lua\lua.exe scripts\build_slot.lua --run --label 名稱 cargo ...` 排號碼，結束或被殺會自動放。我們自己的建置工具（`omfre_run`、`omfre_run_split`、`omfre_release`、`omfre_apk`、`omfre_trace`、`run_moba_role_ue`、`build_ue_moba`、`land_to_live`）會自己排，不要再包一層。單一 crate 的 check／build／test 不用排，直接 `-j 8`。不帶參數執行會列出誰在建、誰在排；名額用 `OMOBA_BUILD_LIMIT` 改。寫新工具時一律先拿建置鎖、再拿號碼，順序反過來會互相等死。
- 需要獨佔 Unreal 或顯示卡的工作一次一個（E197）：Unreal 前端的局（`run_moba_role_ue`、`run_moba_split_local`）、Unreal 編輯器匯出與拍照、動補推論與匯入，啟動前取得機器鎖 `target/locks/live_match`（`scripts/machine_lock.lua`），和 omfre 局互不相擋。鎖裡記錄持有者的 run 目錄與它啟動的程序。被仍在執行的工作持有時拒絕啟動，錯誤會列出那一個；加 `--wait-live-lock SECONDS` 可以排隊等待。持有者的程序都已結束時，下一個自動接手過期鎖；split 的子程序經環境變數 token 加入父程序的鎖。headless batch 不受限制。`performance` 鎖保留給想避免兩個效能量測互擾的人（`verify_moba_local_baseline`、`--performance-lock`），不要求整台機器安靜。不要手動刪鎖或場次登記，也不要靠 tasklist 自行判斷。live_match 等待採先到先得號碼牌（`target/locks/live_match.queue/`），不要手動刪號碼牌；卡住時看 queue 裡最前面那張是誰。異常中止的工作或場次會記在 `target/locks/<name>.history.jsonl`（場次是 `matches.history.jsonl`）與該局 run 目錄的 `machine-lock-abnormal.json`。
- live 輸入一律經 `land_to_live` 放回（E143）：`scripts/lua_data`、`omfue/codegen`、`omfue/bridge`、omfue 的 C++ 原始碼與 Rust crate 都是其他 session 正在建置的 live 輸入，不要直接改到一半。在影子或副本改好後，用 `tools\lua\lua.exe scripts\land_to_live.lua --change SRC=LIVE@BASE ...` 放回。它會在 build lock 下以「live＋這批變更」跑 om_codegen、cargo check 和 UBT，全部通過才以 3-way merge 一次寫入；失敗就不寫入並說明原因。隨時可以用 `scripts\check_live_consistent.lua [--ubt]` 確認 live 目前能否 codegen 與編譯。
- 影子 UE 專案（E116，`OM_UE_RUN_BINARIES`）一律用 `tools\lua\lua.exe scripts\stage_ue_shadow.lua --project DIR [--sync] [--build]` 同步原始碼、stage bridge／header／base_content 並寫 stage record；不要手動複製 DLL。launch 只檢查專案的 om_bridge.dll 與它一起 stage 的 header 一致（`ue_bridge_stage.verify_launch`），不要求等於共用 target 裡最新的 bridge。

## 技能特效與動作設計（必讀）

只要工作涉及技能、特效（Niagara／`scripts/fx_gen`／cue）或角色動作（FlowHMR 動補、攻擊與施法動作），開始前一律先讀方法論 `docs/character_pipeline/vfx-design-method.md`，照它的流程做：方向卡評分軸 → 由分數推導設計 → 招式設計模板 → 材質品質規則 → 驗收（三方並排、1:1 放大、一招一段示範影片、自評分數）。第 7.5 節是使用者歷次驗收定下的規則，逐條檢查。這是使用者 2026-11-14 的指示：所有角色的特效與動作都要經過這份方法論，不得跳過。時間軸、分層、尺寸可另外參考 ALICE 的 `<ALICE_Old>\.agents\skills\alice-vfx\SKILL.md`（`<ALICE_Old>` 是 ALICE 舊專案在本機的 clone 位置）。

## Submodule 提交

submodule 內有實際變更時，先在該 submodule repo commit/push，再回主 repo bump gitlink。不要只在主 repo commit 指標而漏推 submodule commit。

## 清理原則

- 不提交 `target/`、DLL、EXE、PDB、log、trace、cache 等建置或執行暫存檔；唯一例外是固定 Lua runtime 的 `tools/lua/lua.exe`、`tools/lua/lua54.dll` 與 `tools/lua/lfs.dll`，它們是有 provenance 與 SHA-256 的受版控工具鏈輸入。
- `omfue/` 目前按使用者要求不納入一般 cleanup/commit，除非明確要求處理 Unreal project。
