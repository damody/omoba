# 換掉邏輯後，執行中的狀態怎麼辦：查到的事實

全程唯讀，沒建置、沒跑遊戲。路徑都在 D:\omoba 之下。

## 0. 先講結論

- **單一英雄 DLL 的對局中熱替換已經做出來了**（M3' ②），不是只有計畫。它靠「狀態全在 host、DLL 不留狀態」成立。
- **沒有可存回再載入的完整世界快照**。現成的「固定情境重跑」是「重開一局＋同一份輸入重播」，不是「存檔→換邏輯→讀檔」。
- 設計文件要求「換版時取消舊排程」，但 `apply_hot_swap` 裡沒有這一步。

## 1. 已有的熱替換機制

- **工具**：`scripts\hero_hot_reload.lua:1-19`，用法 `--hero <id> --run <run 目錄>`。
  - 以 `dev-hot` profile 只建那一位英雄（:96-98），`dev-hot` 定義在 `scripts\Cargo.toml:37-44`。
  - 複製成新檔名 `<package>.<generation>.dll` 到 `<run>/artifacts/scripts-hot/`，寫 `request-N.json`，等 `request-N.result.json`（:103-131）。
- **開關**：`scripts\moba_role_launch.lua:36` 與 `:589` 的 `--script-hot-reload` 設 `OMB_SCRIPT_HOT_DIR`；`scripts\run_moba_split_local.lua:28,134` 會轉送。沒設就不熱替換（`omb\src\state\script_hot_reload.rs:1-3`）。
- **伺服器**：`omb\src\state\core.rs:564-602` 每 30 tick 看一次請求目錄（`script_hot_reload.rs:17`），在該 tick 步進前換，並寫進 accepted-input log（`omb\src\state\accepted_input_log.rs:51-54`）。
- **replica 同 tick 一起換**：
  - 廣播欄位在 `proto\game.proto:1110-1113`（`TeamTickFrame.script_module_swaps`），由 `omoba-core\src\runtime\team_projector.rs:567,1318` 送出。
  - replica 在 `omoba-core\src\runtime\filtered_specs.rs:1213-1220` 步進前套用，失敗回 `GameplayStep` 錯誤。
- **替換本體**：`omoba-core\src\scripting\loader.rs:341-367` 的 `apply_hot_swap`。
  - 依序做：核 SHA-256、`load_hot_module`、`registry.replace_module`、`populate_ability_registry`、`record_module_swap`。
  - `load_hot_module`（:301-312）只要求 catalog identity（英雄與技能 id 結構）相同，數值可以不同。
- **`replace_module` 的限制**（`omoba-core\src\runtime\native\scripting\registry.rs:113-153`）：
  - 模組必須已載入，新版註冊的 unit 與 ability id 必須完全相同，否則拒絕並要求重開。
  - 舊 DLL 不卸載，引用留在 `_retired`。
  - 同檔 :1-3 的檔頭註解還寫「H1 - 無熱重載」，已過時。
- **握手**：開了熱替換時，握手強制改回檔案雜湊模式（`omb\src\transport\kcp_transport.rs:249-260`）。
- **設計文件**：`docs\plans\2026-10-28-history-nobu-full-port\m3-rust-codegen-design.md:118-134`。
- **沒查**：這套有沒有在實機局（含 omfre 用戶端）實際跑通過。只看到 Lua 單元測試 `scripts\tests\hero_hot_reload_test.lua`，它用假的回覆，不起伺服器。

## 2. 執行期狀態存在哪

**指向 script 的物件只存在一個地方：`ScriptRegistry`。**

- `registry.rs:21-40`：`scripts: HashMap<String, UnitScript_TO<'static, RBox<()>>>`、`abilities: HashMap<String, (AbilityDef, AbilityScript_TO<'static, RBox<()>>)>`、`_manifests: Vec<Manifest_Ref>`。
- 在 omoba-core、omb、omoba-client-runtime、omoba-sim 的 src 搜尋 `AbilityScript_TO|UnitScript_TO|Manifest_Ref|RBox<`：非測試的命中只在 `registry.rs`、`loader.rs`、`scripting\dispatch.rs:2331`（函式參數）、`omb\src\bin\gen_docs_lib\dll.rs`、`omb\src\scripting\mod.rs`。
- 也就是說，沒有任何 ECS 元件或資源欄位存 script 的 trait 物件或函式指標。

**script-abi 內的介面型別：**

- `scripts\script-abi\src\manifest.rs:37-61`：`Manifest` 有 6 個 `extern "C" fn` 欄位（units、abilities、dev_reload_runtime_lua_content、module_id、content_marker、content_identity）。
- `manifest.rs:21`：`UnitDef.script: UnitScript_TO<'static, RBox<()>>`。
- `scripts\script-abi\src\ability.rs:249`：`AbilityDefFFI.script: AbilityScript_TO<'static, RBox<()>>`。
- `ability.rs:27-237`：`AbilityScript` 所有方法都是 `&self`，世界由 host 以 `GameWorldDyn` 借入（`world.rs:20`）。

**各類狀態都由 host 擁有，以字串 id 指回技能：**

| 狀態 | 位置 | 怎麼指回 script |
|---|---|---|
| Buff | `ability_runtime\buff_store.rs:112-156`，`HashMap<Entity, HashMap<String, BuffEntry>>`，payload 是 `serde_json::Value` | buff id 字串 |
| 冷卻 | `comp\hero.rs:39-42`，`Hero.ability_cooldowns` 與 `ability_cooldown_totals` | ability id 字串 |
| 前搖（windup） | `cast_windup.rs:53-67`，`Windup { skill_id: String, target, remaining, rank, … }` | `skill_id` |
| 引導（channel） | `ability_channel.rs:97-113`，`Channel { skill_id: String, level, anchor, spec, fired, clock, … }` | `skill_id` |
| 延遲與排程 | `delayed_effect.rs:1-15`、`scheduled_effect.rs:1-12`，是 BuffStore 裡的列（`delayed_effect:<ability>:<index>`、`scheduled:<ability>:<instance>:<step>`） | 列名中的 ability |
| 狀態觸發、單位變數 | `status_event.rs:1-17`、`unit_var.rs:1-11`，都是 BuffStore 列 | payload 內的 ability |
| 技能投射物 | `ability_projectile.rs:95-99,532-579`，`AbilityProjectiles(BTreeMap<Entity, State>)` | `Spec.ability: String` |
| 一般投射物 | `comp\projectile.rs:82-101`，`script: Option<Arc<ProjectileScriptSource>>` | 純資料快照（unit_id 字串、buffs、ability_levels） |
| 召喚物與單位 | `scripting\tag.rs:8-10`，`ScriptUnitTag { unit_id: String }` | `unit_id` |

（上表路徑都在 `omoba-core\src\runtime\native\` 之下。）

- 上面幾個模組的註解都明寫 DLL 不留狀態：`scheduled_effect.rs:7`「the DLL keeps nothing」、`status_event.rs:17`、`unit_var.rs:7`。
- **script 端沒有靜態狀態**：在 `scripts\heroes\**\*.rs` 搜尋 `static mut|thread_local!|OnceLock|Mutex<|RwLock<|Atomic*|RefCell<` 是 0 筆。`base_content`、`ability_kit`、`items`、`script-abi`、`linked` 的 src 只在測試檔命中（`v3_conformance_tests.rs:162,1032`、`single_lane_match_tests.rs:13414`）。
- **沒查**：每個產生的 AbilityScript 結構本身有沒有欄位，以及設計文件 :131 說的 lint 是否存在。

## 3. 換版當下不會跟著變的東西

- **進行中的引導與投射物用舊參數跑完**：`Channel.spec`、投射物的 `State.spec`、`Windup.rank` 與 `remaining` 都是施放時抓下來的值。但到期時呼叫的 hook 是新版程式（用 `skill_id` 查 registry）。
- **排程列沒有取消**：設計文件 :134 要求新版 Step 改動時取消舊排程並記錄；`apply_hot_swap`（`loader.rs:341-367`）沒有這一步，舊的 `scheduled:…:<step>` 列會交給新版 `on_scheduled` 解讀。
- **只重建技能表**：`apply_hot_swap` 只呼叫 `populate_ability_registry`（`initialization.rs:2114-2130`）。啟動時另外做的 `populate_tower_template_registry` 與 `populate_tower_upgrade_registry`（`omb\src\state\core.rs:548-549`）熱替換時沒有重跑。
- **已掛在單位上的 buff 與被動不會重套**：`on_learn` 套上的永久 buff 留在 BuffStore，熱替換流程沒有重新呼叫 `on_learn`。
- **host 內建的內容目錄不會變**：`load_hot_module` 只比 `CONTENT_CATALOG_IDENTITY_HASH`，host 自己編譯進去的 `omoba_template_ids` 內容不動。**沒查**：英雄基礎數值（血量、攻擊等）是讀 host 目錄還是讀 DLL。

## 4. 資料熱重載的現況

- **英雄數值是編進 DLL 的**：每位英雄的 `build.rs` 在建置前用 `v3_rust.lua --single` 從 `docs/character_pipeline/packages/<hero>/` 產生 `generated.rs`（例 `scripts\heroes\yamamoto_kansuke\build.rs:1-39`、`src\lib.rs:6-9`）。改數值等於重建那顆 DLL 再熱替換。
- **另有一條 Lua 內容熱重載**：`omb\src\state\dev_lua_hot_reload.rs`。
  - 每 250 ms 掃 Lua 內容根目錄的檔案大小與修改時間，防抖 500 ms（:56-57）。
  - 需要 `runtime-lua-content` feature，且 `OMB_LUA_CONTENT` 與 `OMB_LUA_HOT_RELOAD` 都開（`omoba-template-ids\src\runtime_content.rs:147-148`）。
  - 套用時對每個已載入模組呼叫 `dev_reload_runtime_lua_content`（`registry.rs:262-293`、`core.rs:616-680`）。
- **正式 launch 把這條關掉**：`scripts\moba_role_launch.lua:536,570,586,609` 設 `LUA_CONTENT=false`、`content_mode='compiled-content-only'`；熱替換建置也帶 `compiled-content-only`（`hero_hot_reload.lua:97`）。
- **沒查**：Lua 內容熱重載有沒有同步給 replica、目前還能不能用。

## 5. 用戶端靜態連結

- `scripts\linked`（由 `scripts\gen_linked_scripts.lua` 產生）在 omfre 內只有 Android 引用：`omfre\android\app\Cargo.toml:20`、`omfre\android\app\src\runtime.rs:31`（`ScriptSource::Linked`）。在 omfre 所有 Cargo.toml 搜尋 `linked` 沒有其他命中。
- 預設來源是目錄：`ScriptSource::from_env()` 讀 `OMB_SCRIPTS_DIR`（`loader.rs:45-49`），`filtered_specs.rs:324` 與 `omoba-core\src\kcp\client.rs:447` 都用它。
- `replace_module` 不分模組來源，但 `swap.file` 是伺服器本機路徑（`hero_hot_reload.lua:114-115` 寫入 `file=copy`），replica 必須讀得到同一個檔。
- **沒查**：omfre 桌面用戶端實際走哪種來源；靜態連結的行程能不能再載入一顆 DLL 蓋掉同名模組。

## 6. 序列化能力

- **沒有完整世界快照**。
  - `omb\src\lockstep\snapshot_producer.rs:59-80` 的 `WorldSnapshot` 只有 tick、master_seed，以及每個實體的 id、位置、速度、朝向、hp/mhp、種類。沒有 buff、冷卻、技能階段、背包。
  - 同檔 :22-24 註明伺服器只寫，用戶端只記錄不套用。每 30 秒寫一次（`core.rs:1804-1827`）。
  - 在 omoba-core、omb、omoba-sim、omoba-client-runtime 搜尋 `restore_world|load_world|from_snapshot|apply_snapshot|deserialize_snapshot` 類函式，沒有還原整個 World 的入口。
- **重連用的是每隊視野的 bootstrap**：`core.rs:1511-1527` 的 `build_team_bootstraps`，是該隊看得到的部分，不是 authority 全量。**沒查**它的欄位範圍。
- **可重播的輸入紀錄**：`omb\src\state\accepted_input_log.rs:1-11`，由 `OMOBA_ACCEPTED_INPUTS=<路徑>` 開啟。每 tick 一行 JSONL，檔頭記 script 模組雜湊，熱替換記成 `script_swap` 行。
- **用戶端呈現層錄檔重播**：`omfre\crates\om-harness\src\replay.rs:1-30`（`om-client -om-replay=…`）。它重播呈現資料，不重跑模擬。
- `ability_channel::Spec`、`Anchor`、`ProjectileScriptSource`、`ShowcaseConfig` 等有 serde；但 `Channel`、`Windup`、`AbilityWindups`、`BuffStore` 本體沒有 Serialize（`ability_channel.rs:97`、`cast_windup.rs:52-67`、`buff_store.rs:143`）。

## 7. 無畫面建局與「改完立刻重跑」

- **`omb\src\bin\moba_headless.rs`**
  - 建局：`make_world` 以 `load_scripts_dir` 加 `create_single_lane_world(config, scripts)`（:73-76），再用 `SimulationDriver::from_world`（:334）逐 tick 步進。
  - 參數有 `--scripts-dir`、`--seed`、`--map`、`--role-plan`、`--profile`、`--max-game-seconds`、`--observer`（:180-244）。
  - **已內建熱替換驗收**：`--hot-swap TICK=MODULE=PATH`（:88-123）在指定 tick 前換 DLL；跑完另建一局、用同一份輸入在同一 tick 換，逐 tick 比 `single_lane_replay_digest`，不同就報錯（:456-480）。
  - Lua 包裝 `scripts\run_moba_headless.lua`、`moba_headless_batch.lua` 裡搜不到 `hot-swap`，這個參數要直接呼叫執行檔才用得到。
- **行程內情境測試**：`scripts\base_content\src\v3_conformance_tests.rs`
  - 情境來自 `docs/character_pipeline/tools/v3_scenarios.lua`（:1-26）。
  - `setup`（:432 起）每個情境開一個 60 Hz 正式對局世界，以一般玩家輸入佈置。
  - 支援的前置條件（:31）包含已學技能、目標狀態、魔力、距離、屍體、建築、幻象等；支援的動作（:32）包含 cast、wait、caster_dies、owner_respawns、toggle。
  - 結果寫到 `target/v3-conformance/<id>.json`。
  - 英雄以 rlib 連進測試（`scripts\base_content\Cargo.toml:41` 起的 dev-dependencies），不經 DLL，所以改一位英雄要重編測試執行檔。**沒查**重編要多久。
- 設計文件 :128 的第 6 步「熱替換後跑該英雄的 conformance 情境」，在 `hero_hot_reload.lua` 裡沒有實作，腳本到印出生效 tick 就結束（:118-131）。

## 8. 現成的情境與展示腳本

- **展示舞台（伺服器端設定）**：`ShowcaseConfig`，`omoba-core\src\runtime\native\moba_match.rs:463-534`。
  - 可設起始等級、初始站位、定住的座位、會出手的座位、替身血量倍率、起始道具、舞台道具（單位或屍體）、排程施法、巡邏、自動補血、保持低血、先不學的技能、夜晚。
  - 範例：`scripts\lua_data\moba_hero_spotlight.lua`，另有 lane、line、trees、props、patrol、follow、casts 幾種變體（`scripts\record_hero_spotlight.lua:35-71`）。
  - 它只在開局時佈置，不能把進行中的局設到任意狀態。
- **段落間重置**：`ShowcaseResetHero` 輸入（`proto\game.proto:669-671`），清掉上一段留在英雄與替身身上的東西，非展示舞台會拒絕（`game_processor.rs:312-314`）。omfre 端是 `omfre\crates\om-game\src\control.rs:1467`。
- **展示錄影**：
  - `scripts\record_hero_spotlight.lua`：每位英雄逐招施放，實機伺服器加前端錄影。
  - `scripts\omfre_run_spotlight.lua`：同一流程，前端換成 om-client 離屏。
  - 腳本經 `-om-spotlight-script=`、`-om-spotlight-frames=`、`-om-spotlight-rate=` 傳給前端（`moba_role_launch.lua:675-678`）。
  - omfre 解析在 `omfre\crates\om-harness\src\autopilot\spotlight.rs` 與 `driver.rs:35-80`。
- **指定步驟的 autopilot 計畫**：`scripts\autopilot_plan.lua:1-20`，步驟有 walk、clear、watch、cast，目標可指定座標、野怪營地、樹；範例 `scripts\autopilot_plans\jungle_trees.lua`，用 `--autopilot-plan` 帶入。
- 這些都走實機局，受 live_match 機器鎖限制（AGENTS.md E197）；headless 批次不受限。
- `omb-mcp` 是只查詢的 MCP server（AGENTS.md），**沒查**它的工具清單，也沒查編輯器計畫 README 第 34 行以外的內容。