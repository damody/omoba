# 絕對路徑盤點與相對化（2026-11-24）

使用者要求：「盤點這個程式的全部絕對路徑，你不能假設所有的電腦都用一樣的路徑，全部改成相對路徑。」
範圍：主 repo 與 `omfue` 子專案的所有版控檔（Lua、Python、Rust、C++、bat、ps1、sh、json、md、技能檔）。

## 1. 規則

| 類別 | 改法 |
|---|---|
| 專案內路徑 | 改成相對 repo 根目錄或腳本自身位置：Lua 用 `debug.getinfo`／`_bootstrap`（`b.root`），Python 用 `os.path.abspath(__file__)`，bat 用 `%~dp0`，ps1 用 `$PSScriptRoot`，Rust 用 `CARGO_MANIFEST_DIR` |
| 引擎、外部工具、外部 checkout | 不寫在原始碼，一律從單一設定讀：環境變數優先，其次 repo 根目錄（或任一上層目錄）的 `omoba.local.toml`。這個檔不進版控，範例是 `omoba.local.example.toml`。沒有設定就明確報錯，不會自動猜路徑 |
| 文件裡的範例路徑 | 改成 `<repo>`、`<OMOBA_UE_ROOT>`、`%USERPROFILE%` 這類占位寫法 |
| 測試假資料 | 只是字串、不碰檔案系統的保留；長得像這台機器路徑的（`D:/omoba`、`D:/UE5.8`）改成中性的 `E:/repo`、`E:/Engine` |

### 1.1 設定鍵

| 設定（`omoba.local.toml`） | 環境變數 | 用途 | 讀取者 |
|---|---|---|---|
| `ue_root` | `OMOBA_UE_ROOT` | omoba 專用 Unreal 引擎 | `tools/lua/lib/platform.lua` 的 `ue_root()`／`omoba_ue_root()`／`assert_omoba_engine()`；`scripts/ue_root.lua`（給 bat／ps1）；`omfue/restart` |
| `[foreign_ue_roots]` | — | 這台機器上屬於其他專案的引擎（路徑 = 擁有者），不論從哪裡指定都拒絕 | 同上 |
| `blender` | `OMOBA_BLENDER` | Blender 4.5 | `scripts/flowhmr_clip.lua` |
| `history_nobu_root` | `OMOBA_HISTORY_NOBU_ROOT` | 原作 history_nobu 的本機 clone | `gen_nobu_map.lua`、`import_nobu_icons.lua`、`site/source_supplement.lua`、`build_site.lua`、`docs/character_pipeline/tools/v3_cues.lua`、`v3_provenance.lua` |

引擎規則：`--ue-root` → `OMOBA_UE_ROOT` → `omoba.local.toml` 的 `ue_root`；都沒有就報錯。舊的 `UE_ROOT`、`UE_5_8_ROOT`、`UE_5_7_ROOT` 不再讀，因為它們是通用名稱，可能指到其他專案的引擎。

這台機器的 `omoba.local.toml`（不進版控）：`ue_root = "D:/UE5.8_Omoba"`、`blender = ".../Blender 4.5/blender.exe"`；`[foreign_ue_roots]` 列出 `D:/UE5.8`（ALICE_Mobile）與 `D:/UE5.8_VFX`（VFX 服務）。這台沒有 history_nobu clone（原本寫死的 `C:/nobu/history_nobu` 也不存在），所以沒填。

## 2. 程式與設定檔（逐項）

行號是修改前的位置。

| 檔案:行 | 原路徑 | 類別 | 改法 | commit |
|---|---|---|---|---|
| `tools/lua/lib/platform.lua:44-65` | `D:/UE5.8_Omoba`；外部引擎表 `d:/ue5.8`、`d:/ue5.8_vfx`；退回 `UE_5_8_ROOT`／`UE_ROOT`／`UE_5_7_ROOT` | 引擎 | 改讀 `OMOBA_UE_ROOT`／`omoba.local.toml`，外部引擎表移到設定檔，沒設定就報錯 | beb5d762 |
| `scripts/run_ue.lua:12` | 依序試 `D:/UE5.8`、`D:/UE_5.8`、`C:/Program Files/Epic Games/UE_5.8`、5.7…，最後退回 `D:/UE5.8` | 引擎（會選到 ALICE 的引擎） | `platform.ue_root()` | beb5d762 |
| `scripts/run_2player_ue.lua:163-175` | 同上 | 引擎 | `platform.ue_root()` | beb5d762 |
| `scripts/moba_role_launch.lua:258-267` | 同上（`M.editor`） | 引擎 | `platform.ue_root(options.ue_root)` | beb5d762 |
| `scripts/run_moba_split_local.lua:171` | `options.ue_root or 'D:/UE5.8'` | 引擎 | `platform.ue_root(options.ue_root)` | beb5d762 |
| `run_2player_ue.bat:2` | `D:\code\omoba\tools\lua\lua.exe` | 專案內 | `%~dp0tools\lua\lua.exe` | beb5d762 |
| `scripts/consistent_build.lua:135`、`package_ue_moba.lua:138`、`recolor_characters.lua:3`、`ue_character_lods.lua:3`、`ue_scene_art_materials.lua:3`、`unreal_entry.lua:43`、`mixamo_clips.lua:5`、`land_to_live.lua:322` | 說明文字 `--ue-root D:/UE5.8`、`D:\UE5.8`、`D:/UE5.8_Omoba` | 引擎（說明） | `--ue-root <ue-root>`；註解改寫 | beb5d762 |
| `scripts/gen_nobu_map.lua:4,371` | `C:/nobu/history_nobu` | 外部 checkout | `history_nobu_root`，沒設定就報錯 | 73e6f93c |
| `scripts/import_nobu_icons.lua:185` | `C:/nobu/history_nobu` | 外部 checkout | 同上 | 73e6f93c |
| `scripts/site/source_supplement.lua:9`、`scripts/build_site.lua:20,199` | `C:/nobu/history_nobu` | 外部 checkout | 同上；沒設定時網站照舊顯示佔位圖 | 73e6f93c |
| `scripts/tests/nobu_map_test.lua:94` | `C:/nobu/history_nobu` | 外部 checkout | 讀同一設定，沒有就略過原作對照 | 73e6f93c |
| `docs/character_pipeline/tools/v3_cues.lua:6,505`、`v3_provenance.lua:26` | `C:/nobu/history_nobu` | 外部 checkout | 同上 | d92f6002 |
| `.mcp.json:4,8` | `D:/omoba/omb-mcp/target/release/omb-mcp.exe`、`OMOBA_ROOT=D:/omoba` | 專案內 | 相對路徑；移除 `OMOBA_ROOT`（omb-mcp 用 `CARGO_MANIFEST_DIR` 找 repo） | c453857f |
| `.grok/workflows/ue-ai-build.rhai:61,64,84,106,122` | `D:/code/omoba/omfue`、`C:/Users/Damody/AppData/Local/UECP` | 專案內／使用者目錄 | 「repo 內的 omfue/」、`%LOCALAPPDATA%/UECP` | c453857f |
| `AGENTS.md:95`、`.claude/skills/vfx-design/SKILL.md:31`、`.agents/skills/vfx-design/SKILL.md:23` | `D:\ALICE_Old\...` | 外部專案 | `<ALICE_Old>\...`（AGENTS.md 那行原本還混了一個 `\a` 控制字元，一併修掉） | c453857f |
| `.codex/skills/omoba-character-pipeline/SKILL.md:53,103` | `D:\code\omoba\tools\lua\lua.exe` | 專案內 | `tools\lua\lua.exe` | c453857f |
| `omoba-sim/tests/determinism.rs:10`（註解） | `D:\omoba\docs\plans\...` | 專案內 | `docs/plans/...` | c453857f |
| `scripts/ue_root.lua`（新增） | — | 引擎 | 給 bat／ps1 取得引擎路徑，規則同 `platform.ue_root` | 12f296cc |
| `omfue/restart/src/lib.rs:249-255` | 退回 `D:\UE5.8` | 引擎（會選到 ALICE 的引擎） | `resolve_unreal_root`：`OMOBA_UE_ROOT`，否則從專案往上找 `omoba.local.toml`；沒設定回報設定錯誤；拒絕 `[foreign_ue_roots]` | omfue a63e0c48 |
| `omfue/restart/src/lib.rs:913-951`（測試） | `D:\code\omoba\omfue\om.uproject`、`D:\UE5.7` 等 | 測試假資料 | 改成 `E:\checkout`、`E:\Engine` | omfue a63e0c48 |
| `omfue/run_om.bat:7-16`、`omfue/generate_project_files.bat:7-16` | 退回 `D:\UE5.8` | 引擎 | 呼叫 `..\scripts\ue_root.lua`（`generate_project_files.bat` 沒有執行，規則禁止產生 .sln） | omfue a63e0c48 |
| `omfue/tools/run_ue.ps1:2,6` | `D:\code\omoba`、退回 `D:\UE5.8` | 專案內／引擎 | `$PSScriptRoot\..\..`；`scripts\ue_root.lua` | omfue a63e0c48 |
| `omfue/run.sh:6` | `/home/damody/work/UE5.7` | 引擎 | 必須設定 `OMOBA_UE_ROOT` | omfue a63e0c48 |
| `scripts/flowhmr_clip.lua:19,34,99` | `D:/UE5.8_Omoba`、`C:/Program Files/Blender Foundation/Blender 4.5/blender.exe` | 引擎／外部工具 | `platform.ue_root(--ue-root)`；Blender 改讀 `blender`／`OMOBA_BLENDER`，再找 repo 內可攜版 | 8ffd7ff4（凍結窗內新舊 diag 比對一致） |
| `scripts/flowhmr_side_by_side.py:20,151,159-160` | `ROOT='D:/omoba'`、`--ue-root D:/UE5.8_Omoba`、`C:/Windows/Fonts/msjh.ttc` | 專案內／引擎／系統字型 | `ROOT` 由 `__file__` 推算；不再傳 `--ue-root`（flowhmr_clip 自己讀設定）；字型用 `%WINDIR%\Fonts` | 1556141b（新舊輸出 md5 相同） |
| `scripts/flowhmr_diag_video.py:35`、`scripts/flowhmr_weapon_check.py:138` | `C:/Windows/Fonts/msjh.ttc` | 系統字型 | `%WINDIR%\Fonts\msjh.ttc` | 1556141b、8ffd7ff4（新舊輸出 md5 相同） |
| `scripts/fx_gen/lib.lua:4`（註解） | `D:/ALICE_Old/.agents/skills/alice-vfx` | 外部專案 | `<ALICE_Old>/...` | 0d68bafa（A 同意；fx_gen_test 通過） |

## 3. 文件與紀錄（機械替換）

主 repo 661 個檔案（`docs/`、`openspec/`、`.ai-collab/`、`.superpowers/`、`README.md`、`handoff.md`、`README_CURSOR_AGENT.md`）在 ea45361d；omfue 54 個檔案（README、`Docs/`、`VFXSpecs/`、`openspec/`、UI 圖示 manifest／provenance json、SourceArt 參考圖 prompt.txt）在 omfue f47d3be8。替換規則：

| 原路徑 | 占位 |
|---|---|
| `D:\omoba`、`D:\code\omoba`、`/d/omoba`（含 json 的 `\\` 寫法） | `<repo>` |
| `D:\UE5.8_Omoba` | `<OMOBA_UE_ROOT>` |
| `D:\UE5.8_VFX` | `<VFX_UE_ROOT>` |
| 其他 UE 5.7／5.8 路徑（含 `C:\Program Files\Epic Games\UE_5.x`） | 2026-11-10 引擎隔離前的文件寫 `<UE_ROOT>`，之後的寫 `<ALICE_UE_ROOT>` |
| `C:\Users\<名稱>`、`/c/Users/<名稱>` | `%USERPROFILE%` |
| `C:\nobu\history_nobu` | `<history_nobu>` |
| `D:\ALICE_Old` | `<ALICE_Old>` |
| `C:\portable\OpenKoikatsu` | `<OpenKoikatsu>` |
| `C:\Program Files\Microsoft Visual Studio\2022\Community` | `<VS2022_ROOT>` |
| `D:\secure\erps` | `<secrets>/erps` |
| `D:\tmp_fix.lua` | `<temp>/tmp_fix.lua` |

- 替換後 335 個 json 紀錄全部確認仍可解析（33 個本來就有 UTF-8 BOM，保留）。
- UI manifest／provenance 的 `source` 欄位只是來源說明：`ui_texture_import.lua`／`item_icon_import.lua` 只檢查非空、不含 `..`，雜湊對的是 png，不受影響。這些 json 是當初手寫的紀錄，repo 裡沒有產生器可以重跑。
- 別的 session 還沒提交的 `docs/character_pipeline/grok-reshoots.md`、`docs/plans/2026-11-13-vfx-element-registry.md` 沒有動（它們本來就沒有絕對路徑）。
- 測試假資料：cb2a522b 把九支 Lua 測試的 `D:/omoba`、`D:/code/omoba`、`D:/UE5.8` 改成 `E:/repo`、`E:/checkout`、`E:/Engine`。

## 4. 刻意保留的項目（不是這台機器專屬）

| 位置 | 內容 | 理由 |
|---|---|---|
| `scripts/tests/*.lua`（約 100 行）、`scripts/test_ue_engine_bootstrap.lua`、`scripts/test_hero_registry_includes.lua`、`scripts/lua_data/templates.lua:10`、`scripts/build_world_surface_assets.lua:37`、`tools/lua/tests/local_config.lua`、`tools/lua-host/src/owned_run.rs:84`、`tools/lua-host/src/elevated_run.rs:70` | `D:/runs/...`、`D:/fixture/...`、`C:/secret.toml`、`E:/...` 等 | 測試假資料：只當字串比對，用來驗證路徑處理或拒絕外部路徑，不讀這台機器的檔案 |
| `omfue/Plugins/DreamShader/**`、`omfue/Plugins/DreamFX/**`、`omfue/Plugins/OmRuntime/**/OmControlProfileTests.cpp`、`omfue/bridge/src/lib.rs:4906`、`omfue/restart/src/lib.rs` 測試 | `C:/Project/DShader/...`、`D:/Rules/...`、`Z:/missing-...` 等 | 同上：C++／Rust 測試假資料與命令說明範例 |
| `omfue/Plugins/BpGeneratorUltimate_1.7.3/**` | `C:\Windows\System32\tar.exe`、`C:\Program Files\Git\bin\git.exe` 等 | 第三方外掛原始碼；先讀環境變數，找不到才試這些系統預設位置 |
| `omfue/Plugins/DreamFX/.../DreamFXWorkspaceService.cpp:98`、`DreamShaderWorkspaceService.cpp:970,1016` | `C:/Windows/System32/cmd.exe` | Windows 系統固定路徑，作為 fallback |
| `tools/lua-host/src/main.rs:434` | `SystemRoot` 未設定時用 `C:\Windows` | 先讀環境變數，Windows 系統固定路徑只是後備 |
| `tools/lua-host/src/junction.rs:41` | 註解 `\\?\C:\...` | 說明 NT 路徑格式，不是實際路徑 |
| `eui/src/app/event_loop.rs:470-473` | `C:\Windows\Fonts\*.ttf` | 歷史 omfx GUI 的系統字型候選清單（依 AGENTS.md，omfx 不再維護、不編譯驗證） |
| `scripts/lua_content_check.lua:42`、`omfue/.../OmTooltipRendererTests.cpp:163` 等 | `%s:\n` | 不是路徑：格式字串被搜尋式誤判 |
| `docs/acceptance/2026-10-20-buff-admission/failed-green-v1.json:1583` | `D:\a\_work\1\s\src\vctools\...` | Microsoft CRT 建置機的路徑，出現在 UE 當機堆疊紀錄裡，不是本專案的路徑 |
| `docs/plans/2026-10-07-owned-retirement-progress.md:31`、`docs/plans/unreal-moba-error-register.md:3948`、`.ai-collab/review.md:215` | `C:\Windows\System32\...`、從 `C:\Windows` 執行 | 歷史紀錄裡的 Windows 系統路徑（測試「從系統目錄呼叫」的情境） |
| `openspec/**/unit-template-references/spec.md` | `C:/secret.toml` | 規格裡「拒絕讀 repo 外檔案」的反例 |
| `omoba.local.example.toml` | 占位說明 | 範例設定檔 |

## 5. 共用 flowhmr 檔案的放回流程

flowhmr 四支檔案有多組動補批次同時在用。依「批次跑著時不改原始碼」的規則，先在暫存區改好並驗證，再分兩次放回：
- `flowhmr_side_by_side.py`、`flowhmr_diag_video.py`：B 同意後放回。本多 Idle6H 新舊各跑一次，兩支的輸出 mp4 md5 都相同（1556141b）。
- `flowhmr_clip.lua`、`flowhmr_weapon_check.py`：在 B 開的凍結窗（11:08～11:18，各組暫停）內放回。雜賀 Idle 的 weapon_check 新舊 49 個輸出檔 md5 全部相同（私人 size_pool、`--no-sam2d`）。本多 Idle6H 的 clip diag 新舊影片 md5 相同，543 張 UE 圖像素完全相同，兩次都用同一個引擎（8ffd7ff4）。
- 事故紀錄：10:09～10:13 `tools/lua/lib/platform.lua` 曾停在寫到一半的狀態（寫入時跳脫字元被吃掉），grok_video.lua 等工具啟動失敗。已在 beb5d762 修好，並通報巡檢與 B。之後共用檔一律先在暫存區寫好、驗證過，再一次覆蓋。

## 6. 驗證

| 項目 | 結果 |
|---|---|
| `tools/lua/tests/local_config.lua`（新）、`tools/lua/tests/run.lua`、`portability.lua` | 通過 |
| `platform.ue_root()` 在這台解析為 `D:/UE5.8_Omoba`；`--ue-root D:/UE5.8`、`D:\UE5.8_VFX` 被拒；沒設定時報錯 | 已手動確認 |
| `scripts/check_live_consistent.lua`（land_to_live dry run：codegen、cargo、server、bridge） | 通過 |
| `run_moba_split_local_test`、`owned_viewport_ipc_contract_test`、`unreal_entry_test`、`moba_editor_ready_budget_test`、`moba_role_launch_host_split_test`、`moba_role_launch_ready_test`、`moba_selection_*`、`recipe_team_heroes_test`、`dream_orphans_test`、`land_to_live_test` | 通過 |
| `moba_role_finish_observer_test` | 失敗，但改動前的原檔也一樣失敗（`unknown launch mode`），與本次無關 |
| `moba_managed_role_test`、`moba_session_coordinator_test` | 需要帶輸出參數才能跑，未驗證 |
| `nobu_icons_test`、`site_build_test`、`package_v3_test` | 通過 |
| `nobu_map_test` | 失敗，改動前就失敗（第 56 行測試），與本次無關 |
| `ui_texture_import_test`、`item_icon_import_test` | 失敗，原因是 `scripts/lua_data/templates/moba_items.lua:215` 呼叫不存在的 `include`（lua_data 既有問題，本次沒動）；manifest 的 `source` 欄位依檢查規則確認相容。未經測試驗證 |
| `omfue/restart` `cargo test` | 10 項通過 |
| `run_om.bat` 取引擎的片段（另存成暫存 bat 執行） | 這台解析為 `D:\UE5.8_Omoba`；`OMOBA_UE_ROOT=D:\UE5.8` 時 exit 2 |
| `omfue/tools/run_ue.ps1` | PowerShell 語法剖析 0 錯誤；取引擎片段可解析出 `D:\UE5.8_Omoba`。沒有實際啟動 |
| `omfue/run.sh` | `bash -n` 語法通過；Linux 未驗證 |
| `.mcp.json` 相對路徑 | 未驗證：`omb-mcp.exe` 本來就沒建置，omoba-status MCP 在改動前就連不上 |
| C++ | 本次沒有改 C++，不需要跑 UBT |

## 7. 最後一次搜尋

搜尋式（版控檔，排除二進位）：`(?<![A-Za-z0-9_])[A-Za-z]:[\\/]+[A-Za-z_.$<%~]|/(c|d|e)/(Users|omoba|UE5|ALICE)|/home/[a-z]|/mnt/[cd]/|/Users/[a-z]`。結果見第 8 節。

## 8. 最終搜尋結果

2026-11-24 11:12 的搜尋結果（不含本文件；本文件第 2、3 節刻意列出原本的路徑）。每一行都屬於第 4 節的「刻意保留」：測試假資料、Windows 系統路徑、第三方外掛、歷史紀錄裡的系統路徑。已經沒有機器專屬的絕對路徑。

### 主 repo：138 行、44 個檔案

| 檔案 | 行數 |
|---|---|
| `.ai-collab/review.md` | 1 |
| `docs/acceptance/2026-10-20-buff-admission/failed-green-v1.json` | 2 |
| `docs/plans/2026-10-07-owned-retirement-progress.md` | 1 |
| `docs/plans/unreal-moba-error-register.md` | 1 |
| `eui/src/app/event_loop.rs` | 4 |
| `openspec/changes/archive/2026-05-11-centralize-unit-definitions/specs/unit-template-references/spec.md` | 1 |
| `openspec/specs/unit-template-references/spec.md` | 1 |
| `scripts/build_world_surface_assets.lua` | 1 |
| `scripts/lua_content_check.lua` | 1 |
| `scripts/lua_data/templates.lua` | 1 |
| `scripts/test_hero_registry_includes.lua` | 1 |
| `scripts/test_ue_engine_bootstrap.lua` | 3 |
| `scripts/tests/character_source_import_test.lua` | 3 |
| `scripts/tests/dream_orphans_test.lua` | 1 |
| `scripts/tests/frontend_target_dir_test.lua` | 2 |
| `scripts/tests/land_to_live_test.lua` | 1 |
| `scripts/tests/machine_lock_test.lua` | 27 |
| `scripts/tests/moba_editor_ready_budget_test.lua` | 1 |
| `scripts/tests/moba_headless_batch_test.lua` | 2 |
| `scripts/tests/moba_selection_deadline_test.lua` | 3 |
| `scripts/tests/owned_viewport_ipc_contract_test.lua` | 1 |
| `scripts/tests/process_owned_wait_test.lua` | 1 |
| `scripts/tests/record_hero_spotlight_test.lua` | 7 |
| `scripts/tests/run_moba_split_local_test.lua` | 10 |
| `scripts/tests/ue_asset_recipe_test.lua` | 1 |
| `scripts/tests/ue_binary_preflight_test.lua` | 2 |
| `scripts/tests/ue_blueprint_assets_test.lua` | 1 |
| `scripts/tests/ue_blueprint_validation_test.lua` | 1 |
| `scripts/tests/ue_desktop_test.lua` | 2 |
| `scripts/tests/ue_local_acceptance_contract_test.lua` | 5 |
| `scripts/tests/ue_mcp_endpoint_test.lua` | 12 |
| `scripts/tests/ue_mcp_readiness_test.lua` | 3 |
| `scripts/tests/ue_pie_preflight_test.lua` | 1 |
| `scripts/tests/ue_run_snapshot_test.lua` | 8 |
| `scripts/tests/ue_saved_process_identity_test.lua` | 4 |
| `scripts/tests/ue_session_identity_test.lua` | 3 |
| `scripts/tests/ue_shader_warmup_test.lua` | 4 |
| `scripts/tests/ue_shared_pch_preflight_test.lua` | 1 |
| `scripts/tests/unreal_entry_test.lua` | 1 |
| `tools/lua-host/src/elevated_run.rs` | 1 |
| `tools/lua-host/src/junction.rs` | 1 |
| `tools/lua-host/src/main.rs` | 1 |
| `tools/lua-host/src/owned_run.rs` | 1 |
| `tools/lua/tests/local_config.lua` | 8 |

### omfue：82 行、32 個檔案

| 檔案 | 行數 |
|---|---|
| `Plugins/BpGeneratorUltimate_1.7.3/Source/Extensions/UECPAudioExt/Private/Tools/AudioTools.cpp` | 1 |
| `Plugins/BpGeneratorUltimate_1.7.3/Source/Extensions/UECPCppExt/Private/Tools/CppReflectionTools.cpp` | 1 |
| `Plugins/BpGeneratorUltimate_1.7.3/Source/UECPACP/Private/ACP/FUECPACPSession.cpp` | 1 |
| `Plugins/BpGeneratorUltimate_1.7.3/Source/UECPACP/Private/Registry/FUECPACPInstaller.cpp` | 7 |
| `Plugins/BpGeneratorUltimate_1.7.3/Source/UECPShell/Private/Widget/SUECPMainWidget_Settings.cpp` | 1 |
| `Plugins/BpGeneratorUltimate_1.7.3/Source/UECPTools/Private/Tools/GitTools.cpp` | 4 |
| `Plugins/DreamFX/Source/DreamFX/Public/DreamFXDiagnostics.h` | 1 |
| `Plugins/DreamFX/Source/DreamFXEditor/Private/Tests/DreamFXCorpusTest.cpp` | 1 |
| `Plugins/DreamFX/Source/DreamFXEditor/Private/Tests/DreamFXProvenanceMoveTest.cpp` | 1 |
| `Plugins/DreamFX/Source/DreamFXEditor/Private/Tests/DreamFXReviewFollowupRegressionTest.cpp` | 1 |
| `Plugins/DreamFX/Source/DreamFXEditor/Private/UI/DreamFXAssetCommands.cpp` | 1 |
| `Plugins/DreamFX/Source/DreamFXEditor/Private/Workspace/DreamFXWorkspaceService.cpp` | 1 |
| `Plugins/DreamShader/Source/DreamShaderCompiler/Private/Sources/DreamShaderDependencyGraphService.cpp` | 1 |
| `Plugins/DreamShader/Source/DreamShaderEditor/Private/Commandlet/DreamShaderCommandletRunner.cpp` | 10 |
| `Plugins/DreamShader/Source/DreamShaderEditor/Private/Tests/DreamShaderAutomationTests.cpp` | 1 |
| `Plugins/DreamShader/Source/DreamShaderEditor/Private/Tests/DreamShaderDecompile2Tests.cpp` | 1 |
| `Plugins/DreamShader/Source/DreamShaderEditor/Private/Tests/DreamShaderDivergenceNotificationTests.cpp` | 2 |
| `Plugins/DreamShader/Source/DreamShaderEditor/Private/Tests/DreamShaderLangLexerTests.cpp` | 1 |
| `Plugins/DreamShader/Source/DreamShaderEditor/Private/Tests/DreamShaderLangPipelineTests.cpp` | 9 |
| `Plugins/DreamShader/Source/DreamShaderEditor/Private/Tests/DreamShaderLegacyRulesTests.cpp` | 3 |
| `Plugins/DreamShader/Source/DreamShaderEditor/Private/Tests/DreamShaderNoGenerationTests.cpp` | 1 |
| `Plugins/DreamShader/Source/DreamShaderEditor/Private/Tests/DreamShaderPackageAssetsTests.cpp` | 3 |
| `Plugins/DreamShader/Source/DreamShaderEditor/Private/Tests/DreamShaderPreprocessorTests.cpp` | 1 |
| `Plugins/DreamShader/Source/DreamShaderEditor/Private/Tests/DreamShaderPureFunctionTests.cpp` | 8 |
| `Plugins/DreamShader/Source/DreamShaderEditor/Private/Tools/DreamShaderCompilerTools.cpp` | 1 |
| `Plugins/DreamShader/Source/DreamShaderEditor/Private/Workspace/DreamShaderWorkspaceService.cpp` | 2 |
| `Plugins/DreamShader/Source/DreamShaderLang/Private/IR/IRCompare.cpp` | 1 |
| `Plugins/DreamShader/Source/DreamShaderLang/Private/Migrate/LangMigrate.cpp` | 1 |
| `Plugins/OmRuntime/Source/OmEditor/Private/OmControlProfileTests.cpp` | 1 |
| `Plugins/OmRuntime/Source/OmEditor/Private/OmTooltipRendererTests.cpp` | 1 |
| `bridge/src/lib.rs` | 1 |
| `restart/src/lib.rs` | 12 |

