# 「資料」現在怎麼流動（唯讀調查，未建置、未執行）

## 0. 結論先講

1. **正式啟動路徑完全不在執行期讀 Lua。** `scripts/lua_data` 在建置期被編進每一個執行檔與每一個 script DLL，啟動腳本還把執行期 Lua 開關強制關掉。
2. **資料其實有兩個來源，重建代價差很多：**
   - 英雄技能數值的作者來源是 `docs/character_pipeline/packages/<英雄>/v3.lua`，由該英雄 crate 的 `build.rs` 產生成 Rust 常數。只改這裡只重編那一位英雄，文件記載 2.4 秒。
   - `scripts/lua_data`（含由 packages 產生的 `templates/authored_heroes.lua`）經 `omoba-template-ids` 內嵌。任何一個值變動都會改變整份內容雜湊，所有執行檔與全部 DLL 都要重建，否則啟動被拒。
3. **執行期重讀資料的路徑有兩條，都不在正式啟動路徑上：**
   - 單一英雄 DLL 熱換（`--script-hot-reload`，開發用）：已實作，authority 與 replica 同 tick 換版。
   - 舊的 Lua 資料熱重載（`runtime-lua-content` feature）：程式還在，但與 `compiled-content-only` 編譯互斥，只有歷史 Fyrox／作者期路徑會開。
4. **呈現資料沒有任何執行期重讀**，全部是建置期內嵌（om-content、Unreal 的 om_codegen 產物）。而且 `lua_data` 裡的呈現欄位也算進內容雜湊。

## 1. `scripts/lua_data` 的內容種類

- **樣板目錄**：`scripts/lua_data/templates.lua` 是入口，用 `ctx.include` 組合 `templates/*.lua`（towers、heroes、abilities、buffs、creeps、summons、moba_items、moba_maps、moba_economy、game_rules、attribute_rules、status_looks、projectile_kinds 等 40 個檔）。樣板 ID 是僅附加的，依宣告順序配號（`templates.lua` 1–2 行）。
- **`templates/authored_heroes.lua` 是生成檔**，檔頭寫明由 `scripts/hero_author.lua build` 從 `docs/character_pipeline/packages` 產生、不可手改；內含技能的 `extras`（damage、cast_range 等逐級數值）與說明文字。
- **故事／地圖**：每個故事一個資料夾（MVP_1、TD_1、TD_STRESS、FOG_2TEAM_DEMO 等 13 個），各有 `ability.lua`、`entity.lua`、`map.lua`、`mission.lua`。
- **開局配方**：根目錄的 `moba_*.lua`（如 `moba_role_match.lua`、`moba_hero_spotlight*.lua`），另有 `bot_auto_policies.lua`、`bot_item_builds.lua`、`knowledge_tree.json`。這些配方檔由誰在何時讀，沒查。

## 2. 建置期產生流程（誰內嵌了什麼）

| crate | build.rs 做什麼 | 內嵌成什麼 |
|---|---|---|
| `omoba-template-ids` | 用 mlua 執行 `scripts/lua_data`，整個目錄設 `rerun-if-changed`（`build.rs` 32–36、66–68 行） | `$OUT_DIR/template_ids_gen.rs`：各類 ID、英雄／小兵／召喚物數值、`ability_const`、攻擊前後搖、道具／召喚師技能／地圖／經濟常數與 JSON、故事資料（`emit_story_data`，193–194 行），以及三個常數 `CONTENT_CATALOG_IDENTITY_HASH`、`CONTENT_CATALOG_DATA_HASH`、`CONTENT_CATALOG_MARKER`（73–83 行） |
| `scripts/base_content` | 跑 `gen_hero_registry.lua`，監看 `lua_data/templates` 整個目錄（`build.rs` 13–24 行） | `hero_ability_registry.rs`、`hero_ability_ids.rs`、`hero_unit_registry.rs` |
| 每位英雄 crate（`scripts/heroes/<名>`，192 個資料夾） | 跑 `docs/character_pipeline/tools/v3_rust.lua --hero <package> --single`；監看 tools、schema、items、該英雄 package、`vocab.rs`、`game_rules.lua` | `$OUT_DIR/generated.rs`（該英雄的技能程式與數值常數） |
| `scripts/items` | 同一支產生器加 `--items` | `$OUT_DIR/generated.rs` |
| `omfue/bridge` | 呼叫 `om_codegen::run_codegen`，監看 `lua_data` 與 `omfue/codegen/src` | `compiled-catalog.json` |
| `omfre/crates/om-content` | 同一支 `om_codegen`；另讀 `omfue/Config/DefaultGame.ini` 的 cue 設定，複製 `omfue/Content/Omoba/UI/status-cues-v1.json`、`cast-cues-v1.json` | `manifest.json`、`presentation.json`、`cue-settings.json`、兩張 cue 表 |
| `omb`、`omoba-core` | 只處理 `proto/game.proto` | 不內嵌內容 |

- `om_codegen`（`omfue/codegen`）除了清單，還寫出 Unreal C++：`OmContentIds`、`OmVisualRegistry`、`OmAbilityStyles`、`OmProjectileStyles`、`OmAbilityVfxCatalog`、`OmItemCatalog`、`OmTrinketCatalog`、`OmSummonerCatalog`、`OmRegistry`、`OmContentClasses`，以及 `om_codegen_manifest.json`、`om_asset_recipe.json`（`omfue/codegen/src/lib.rs` 1059–1159 行）。
- 直接依賴 `omoba-template-ids` 的 `Cargo.toml`：omb、omoba-core、omoba-client-runtime、scripts 的 ability_kit／base_content／items／script-abi、omfue 的 bridge／codegen、omfre 的 om-content／om-presentation／om-tools／om-world、map_editor。英雄 crate 經 `ability_kit` 間接依賴。
- `scripts/ability_kit/src/module.rs` 24–25 行註明：每個 script DLL 都連進自己的一份 `omoba-template-ids`。

## 3. 內容雜湊

- `canonical_template_hash`（`omoba-content-model/src/lib.rs` 1472–1483 行）：對**整份求值後的 templates 值**做 FNV-1a 64，前綴 `omoba-template-v1`。註解明寫「包含玩法與呈現欄位」。
- `identity_hash`（同檔 1426 行）：只含英雄與技能 id 結構，不含數值。
- 三個用途：
  - **啟動前檢查（E125）**：`scripts/run_artifacts.lua` 352–390 行在二進位檔裡搜尋字串 `OM_CONTENT_CATALOG_DATA_HASH=<hash>;`，與 authority 的內容雜湊不同就拒絕啟動。`scripts/moba_role_launch.lua` 732、769 行對 server、client runtime、renderer bridge 呼叫。
  - **載入 DLL**：`omoba-core/src/scripting/loader.rs` 321–330 行，`content_marker` 不等於 host 的就拒絕（錯誤訊息叫你重建 script DLL）。
  - **連線握手**：`omoba-core/src/scripting/handshake.rs` 74、114 行，比對 `script_content_hash`，不同回 `SCRIPT_CONTENT_MISMATCH`。`SCRIPT_BEHAVIOR_VERSION` 目前是 2（16 行）。
- omfre 也內嵌同一個標記（`omfre/crates/om-content/src/hash.rs` 1–6 行），並提供 `verify_content_hash(remote)`。

## 4. 後端執行期讀不讀 Lua

- **正式路徑不讀。** `moba_role_launch.lua` 586、609 行給 server 的環境是 `OMB_LUA_CONTENT='0'`、`OMB_LUA_HOT_RELOAD='0'`、`OMB_LUA_CONTENT_ROOT=''`、`OMB_STORY_DATA_DIR=''`；`scripts/moba_compiled_content.lua` 也是同一組。
- 故事資料走內嵌：`omb/src/ue4/import_campaign.rs` 11 行呼叫 `omoba_template_ids::active_story_by_name`，沒開 `runtime-lua-content` 時回內嵌的 `story_by_name`（`omoba-template-ids/src/lib.rs` 2067–2075 行）。
- `omb/game.toml` 的 `STORY`（目前 `TD_1`）選內嵌故事的名稱，可被環境變數 `OMB_STORY` 覆寫（`omb/src/config/server_config.rs` 66–69、217–219 行）。
- 注意：`omb/game.toml` 27–30 行寫著 `LUA_CONTENT = true`、`LUA_HOT_RELOAD = true`，但只在環境變數未設時才生效（`server_config.rs` 335–336 行）。用 `compiled-content-only` 建的執行檔遇到 `OMB_LUA_CONTENT=1` 會直接報錯「built without runtime-lua-content」（`lib.rs` 2092–2110 行）。
- **一個例外**：`omb/src/state/core.rs` 2433–2441 行的英雄知識樹會在執行期從 `OMB_LUA_CONTENT_ROOT`（預設 `../scripts/lua_data`）讀 `knowledge_tree.json`。它在正式 MOBA 局是否啟用，沒查。

## 5. `compiled-content-only` 是什麼

- 在 `omoba-template-ids/Cargo.toml` 是空 feature；`runtime-lua-content` 才會把 mlua、serde、toml 拉進執行期依賴。
- 兩者互斥：`omoba-template-ids/src/lib.rs` 14 行 `compile_error!("compiled-content-only forbids runtime-lua-content; Lua is build-time authoring only")`。
- omb、omoba-core、omoba-client-runtime、base_content、英雄 crate、omfue/bridge（預設開）、omfre 的 om-content 都把它往下傳。
- 意思是：執行檔不帶 Lua 虛擬機，內容只用建置期內嵌的那一份。建置依賴裡的 mlua 只負責生成（`README.md` 96、135、164 行）。

## 6. 執行期重新讀資料的路徑（搜尋 reload／hot／watch 的結果）

**A. 單一英雄 DLL 熱換（已實作，開發用）**
- 開局加 `--script-hot-reload`（`moba_role_launch.lua` 36、589 行；`run_moba_split_local.lua` 28、134 行），server 取得 `OMB_SCRIPT_HOT_DIR=<run>/artifacts/scripts-hot`。
- `scripts/hero_hot_reload.lua --hero <id> --run <run 目錄>`：重產生 → `cargo build -p <模組> --profile dev-hot` → 複製成新檔名 → 寫 `request-<代>.json` → 等結果檔。
- authority 每 30 tick 看一次請求（`omb/src/state/script_hot_reload.rs` 17 行；`core.rs` 564–602 行），呼叫 `apply_hot_swap`（`loader.rs` 341–370 行）。
- 熱換時**只要求 identity 雜湊相同**，資料雜湊可以不同（`loader.rs` 298–311 行；`scripts/script-abi/src/manifest.rs` 56–59 行）。所以能換數值與程式，不能增刪英雄或技能 id。
- replica 收到同 tick 的 `script_module_swaps` 後呼叫同一個 `apply_hot_swap`（`omoba-core/src/runtime/filtered_specs.rs` 1213–1220 行），它是用**檔案路徑載入 DLL**。
- 開了 `OMB_SCRIPT_HOT_DIR` 時握手強制改用檔案雜湊模式（`omb/src/transport/kcp_transport.rs` 256–257 行）。
- 靜態連結的用戶端（`ScriptSource::Linked`，`loader.rs` 11 行註明是 Android）能不能熱換，沒查；omfre 桌面版用哪一種載入方式，也沒查。

**B. Lua 資料熱重載（舊機制，程式仍在）**
- `omb/src/state/dev_lua_hot_reload.rs`：每 250 毫秒掃描 `lua_data` 的檔案大小與修改時間，防抖 500 毫秒，驗證後重載。
- 重載時逐一呼叫每個已載入 DLL 的 `dev_reload_runtime_lua_content`（`omoba-core/src/runtime/native/scripting/registry.rs` 262–290 行），再刷新塔、技能註冊表與場上英雄／小兵／塔的基礎數值（`core.rs` 683–693 行）。
- 整段包在 `#[cfg(feature = "runtime-lua-content")]`，且需要 `OMB_LUA_CONTENT=1` 加 `OMB_LUA_HOT_RELOAD=1`（`runtime_content.rs` 147–149 行）。
- 很多 MOBA 規則即使在這條路徑也被明確拒絕、要求「rebuild all peers」：英雄配招、技能升級條件、瞄準預覽、道具／飾品／召喚師技能目錄、地圖目錄、經驗／金錢／擊殺／回城／回復規則（`runtime_content.rs` 878 行起的 `ensure_compatible_with`）。
- 沒看到它把重載通知給 replica 的程式；是否有，沒查到底。
- 目前還在用 `runtime-lua-content` 的腳本：`scripts/run_2player_interactive.lua` 87–130 行（含歷史 omfx）、`scripts/run_2player.lua` 20 行。

**C. 其他**
- 沒找到檔案監看套件（搜尋 `notify::` 無結果）。
- omfre 裡只找到 `om-render/src/material/library.rs` 580 行的 `reload_file` 與 `om-tools/src/view.rs` 93 行的 `reload`，沒細讀。編輯器計畫 `docs/plans/2026-12-24-omfre-editor/README.md` 34 行寫：遊戲執行檔沒有熱重載，唯一能熱重載的是特效檢視器 `om-fx view`。

## 7. 改一個英雄數值（技能傷害、冷卻）要重建什麼、多久

**情況一：只改 `docs/character_pipeline/packages/<英雄>/v3.lua`，用熱換**
- 只重編該英雄的 impl crate 與 DLL。
- 文件記載的時間（`docs/plans/2026-10-24-omfue-month-mvp/execution-status.md` 1577–1579 行）：
  - 改稻姬風之祈回血，只重編 `hero_a02_impl`＋`hero_a02`：**2.4 秒**。
  - 實機局中熱換整個流程 **8.3 秒**（重編 7.4 秒，已有增量），authority、兩個 observer replica、兩個 client replica 同 tick 換版，之後到 600 秒 0 mismatch。
- 限制：這條路不更新 `lua_data` 的 `authored_heroes.lua`，所以經 `omoba-template-ids` 與 `om_codegen` 內嵌的那一份（說明文字、`extras`）不會跟著變。某個數值（尤其冷卻、耗魔）執行時到底讀 DLL 常數還是 `ability_const`，沒逐項查。

**情況二：數值進了 `scripts/lua_data`（含重跑 `hero_author.lua build` 更新 `authored_heroes.lua`）**
- `CONTENT_CATALOG_DATA_HASH` 改變，下列全部要重建，否則啟動檢查、DLL 載入、握手三處都會拒絕：
  - `omoba-template-ids` → `omoba-core` → omb（`omobab`）、`omoba-client-runtime`
  - 全部 script DLL（`scripts` 目錄現有 194 個 dll）
  - `omfue/bridge`（`om_bridge.dll`）
  - omfre 的 om-content 及其下游
  - Unreal 的 OmGenerated C++（依 AGENTS.md，改 `lua_data` 要經 `land_to_live`，它會跑 om_codegen、cargo check 與 UBT）
- 文件記載的時間只有局部數字：
  - 「數值經 omoba-template-ids 時改一個數字要重編 omoba-core（dev-hot 2m25s）」（`execution-status.md` 1579 行）。
  - `scripts/Cargo.toml` 註解：release 下 omoba-core 在 codegen-units 1 時單線程約 220 秒，所以該套件改成 16。
  - **全部重建的總時間沒找到文件記載。**
- 設計目標（`m3-rust-codegen-design.md` 13 行）是「重編那一位英雄的 DLL，數秒到數十秒」。

## 8. 改呈現資料要重建什麼

- **動畫出手秒數**：寫在 `lua_data` 樣板的 render 區塊（例如 `templates/heroes.lua` 的 `impact_tick`），`omoba-content-model` 換算成 `impact_seconds`，`om_codegen` 的 `presentation.rs` 輸出。它屬於整份 templates 值，所以**也會改變內容雜湊**，等同上面的情況二：全部執行檔與 DLL 重建，外加 Unreal 重新 codegen 與編譯。
- **攻擊前後搖**另外由 `omoba-template-ids` 產生 `AttackTimingConst { windup, backswing }`（`build.rs` 約 2117 行），是模擬用的。
- **cue**：
  - 外觀設定在 `omfue/Config/DefaultGame.ini` 的 `/Script/OmRuntime.OmCueSettings`（CueOverrides、FxAbilities、OriginalAssetCues），加上 `omfue/Content/Omoba/UI` 的兩張 cue 表。
  - omfre 端由 om-content 的 `build.rs` 內嵌，改了要重建 om-content 與 omfre 執行檔。這些檔不在 `lua_data` 裡，不進內容雜湊，所以不必重建後端與 DLL。
  - `omfre/crates/om-content/data/*.json`（cues、信長地圖地形／景物／小物）是另外用 `gen_ue_cue_table.lua`、`gen_nobu_*.lua` 產生的生成檔。
  - Unreal 端執行期怎麼讀這個 ini（改了要不要重啟或重編），沒查。
- 編輯器計畫把 cue 外觀（約 1,100 筆）歸在「需重編」，把 `scripts/lua_data` 歸在「權威、唯讀」（`docs/plans/2026-12-24-omfre-editor/README.md` 90–95 行）。

## 9. 資料被誰讀

| 讀的人 | 怎麼拿到 |
|---|---|
| 後端權威模擬 `omb`（`omobab`） | 內嵌的 `omoba-template-ids`（數值、故事、地圖、經濟）；技能行為與英雄數值來自各 script DLL，每個 DLL 再各自內嵌一份 `omoba-template-ids` 與自己的 `generated.rs` |
| 副本 `omoba-client-runtime` | 同樣內嵌 `omoba-template-ids`，載入同一組 script 模組；握手比對模組清單、內容雜湊、行為版本 |
| omfre 的 `om-content` | 內嵌 `omoba-template-ids`（compiled-content-only）、`om_codegen` 的清單與呈現對照表、cue 設定與 cue 表；README 寫「執行期不讀檔」 |
| Unreal `omfue` | `om_codegen` 產生的 C++（OmGenerated）編進遊戲模組；`omfue/bridge` 內嵌 `compiled-catalog.json` 並帶內容標記 |

## 10. 對使用者需求的直接對照

- 「單獨換掉一個角色」：機制已存在（上面 6A），但只在加了 `--script-hot-reload` 的開發局生效，且只限 id 結構不變。
- 「資料熱重載」：正式路徑沒有。唯一接近的是把數值放在 `v3.lua`、跟著英雄 DLL 一起熱換。凡是留在 `scripts/lua_data` 的資料（含所有呈現欄位、道具、地圖、經濟），現況是改一個值就要全部重建。
- 根本原因是內容雜湊涵蓋整份 templates，而且被內嵌在每個執行檔與每個 DLL 裡。

## 沒查的項目

- `scripts/lua_data` 根目錄 `moba_*.lua` 配方檔由誰、何時讀。
- 冷卻、耗魔等欄位執行時讀 DLL 常數還是 `omoba-template-ids` 的 `ability_const`。
- omfre 桌面用戶端的 script 載入方式（DLL 或靜態連結）與它能否跟著熱換。
- 英雄知識樹在正式 MOBA 局是否啟用。
- Unreal 端執行期怎麼讀 `DefaultGame.ini` 的 cue 設定。
- 全部重建的實測總時間。
- omoba-status 這個 MCP 伺服器連線失敗，沒用到。