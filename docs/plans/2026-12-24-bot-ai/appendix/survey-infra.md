## 總覽（先講最重要的三件事）

1. **遊戲內已經有一套規則式機器人**（「role bot」），不是從零開始。它是寫死在 Rust 裡的優先序判斷（不是行為樹、也不是資料驅動的樹），只在權威端跑，產出的是和玩家一樣的輸入。
2. **機器人不在副本上跑**：用戶端 runtime 與 omfre 裡搜不到任何 `role_bot`／`RoleBot`／`bots::` 引用；機器人的輸入是在後端併進輸入流再下發。所以改英雄機器人邏輯不會讓權威端與副本不同步。但小兵／塔的 AI 是模擬的一部分，改了就會影響逐 tick 一致。
3. **沒有難度概念、沒有隨機、沒有反應延遲**：機器人程式裡搜不到 rng／rand，也沒有任何 bot 用的 difficulty 欄位（只有 TD／戰役用的）。

全部只讀程式與文件，沒有建置、沒有執行。

---

## (1) 世界查詢

**機器人現在看得到什麼（只看本隊已揭露的資料）**
- `D:\omoba\omoba-core\src\runtime\native\moba_match\bots.rs:1-2`：註解明講規劃器沒有 ECS／權威端存取，感知只來自本隊已提交的揭露集合。
- `bots.rs:82-87` `SeenUnit`：每個看得到的單位只有 id、位置、隊伍、種類、擁有者、血量／最大血量、塔的攻擊距離（threat）、碰撞半徑。
- `bots.rs:107-128` `disclosed_units`：從 `TeamVisibilityRuntime.teams[team].index.current`（本隊目前可見集合）解出上面那份清單。`bots.rs:105` 註解：沒有記憶中的殘影、隱藏血量、敵方指令佇列、仇恨、重生計時。
- 每次思考每隊只解一次：`bots.rs:718-721`。
- 其他已有的揭露查詢：控制狀態優先度 `bots.rs:199`、公開狀態圖示 `bots.rs:208`、目標狀態（魔免／不可選／無敵）`bots.rs:219`、即將受到的傷害（補刀用）`bots.rs:932-936`、自己擁有的召喚物 `bots.rs:131`、Boss 身分 `bots.rs:147`、屍體數 `bots.rs:1004-1005`。
- 機器人對「自己」可以直接讀 ECS（血、魔、背包、金錢、buff、冷卻、攻擊階段）：`bots.rs:701-716`。

**每隊可見集合在哪算**
- `D:\omoba\omoba-core\src\runtime\visibility.rs:1287-1296` `TeamVisibilityRuntime`（`latest_read_view`、`teams`、`latest_disclosed_baseline_by_canonical`）。
- `visibility.rs:465-468` `TeamVisibilityIndex.current`；`visibility.rs:518` `TeamVisibilityState`；`visibility.rs:1323` `build_wave_b_read_view`；`visibility.rs:1668` `run_committed_visibility_wave_b`。
- 視野來源結構 `visibility.rs:417-428`（半徑、偵測等級、是否無視地形、是否看得到高地）；唯讀快照 `WaveBReadView` 在 `visibility.rs:436-442`（實體、視野來源、遮蔽物、草叢區）。

**點是否在視野內、視線、草叢、高低地**
- `D:\omoba\omoba-core\src\runtime\fog_grid.rs:14-28` `team_sees_point`：距離＋草叢規則＋高地＋視線一次判完。
- 草叢：`D:\omoba\omoba-core\src\runtime\brush_vision.rs:6`（區域）、`:18` `contains`、`:97` `brush_allows_vision`。
- 視線與高地：`D:\omoba\omoba-core\src\runtime\native\comp\vision_occluder.rs:307`／`:445` `line_of_sight`、`:395` `hides`（高地遮蔽）、`:402` `ground_level`（某點的地面高度）、`:488` `LineOfSight` trait。
- 戰霧格：`fog_grid.rs:344` `AuthorityFogGrid`、`:391` `sample`（上限 4096 格，`fog_grid.rs:9`）。

**空間索引與尋路**
- `D:\omoba\omoba-core\src\runtime\native\comp\collision_index.rs:265-270` `Searcher`（塔、小兵、英雄、區域四份索引）；查詢：`:113` `search_nn`、`:159` `search_nn_bounded`、`:244` `entities_in_radius`。這是權威端全知查詢，機器人目前不用它選目標。
- 可達性：`D:\omoba\omoba-core\src\runtime\native\tick\hero_command_tick.rs:855` `static_travel_reachable`、`:522` `TerrainIndex`；`D:\omoba\omoba-core\src\runtime\native\tick\hero_move_tick.rs:76` `path_hits_regions`。機器人用法見 `bots.rs:900-901`、`bots.rs:1062-1063`。
- 最近的樹：`D:\omoba\omoba-core\src\runtime\native\tree_cut.rs:71`。
- 地圖公開資料：兵線路徑 `state.routes`（`bots.rs:1052`）、野怪營地 `moba_match.rs:1051`、基地位置 `moba_match.rs:1230` `bot_home`、塔射程 `moba_match.rs:2419` `structure_threat`。

**影響圖／威脅評估**
- 沒有。omoba-core 與 omoba-sim 裡搜 influence／danger_map／threat_map／heatmap 沒有任何結構。
- 現有的「威脅」只是半徑內有沒有已揭露敵人：`bots.rs:93-97` `disclosed_threat`；塔的警戒距離 `bots.rs:89-91`、`:270`；野怪打不打得贏的估算 `bots.rs:178-190`。

---

## (2) 指令介面

**輸入型別定義**
- `D:\omoba\proto\game.proto:634-667` `PlayerInput` 的 oneof。各訊息：MoveTo `:395`、AttackTarget `:400`、AttackMove `:441`、CastAbility `:460`（ability_index＋可選 target_pos／target_entity）、UpgradeAbility `:467`、ItemUse `:494`、ItemBuy／ItemSell／Recall `:514-516`、HoldPosition `:530`、Stop `:534`、SummonerCast `:540`、WardPlacement `:549`、ShopUndo `:559`、OwnedSummonOrder `:410`、HeroDirectionInput `:616`。
- MOBA 模式允許的輸入清單：`D:\omoba\omoba-core\src\runtime\native\moba_match.rs:1485-1513`。

**機器人用不用同一套：用**
- `bots.rs:692` `role_bot_inputs` 回傳 `Vec<(u32, PlayerInput)>`，和玩家輸入同型別。
- 後端併入：`D:\omoba\omb\src\state\role_bots.rs:29-37` `merge_inputs`（還會丟掉任何冒用機器人位置的外部輸入）；呼叫處 `D:\omoba\omb\src\state\core.rs:1043-1046`；安裝 `core.rs:2179`、`D:\omoba\omb\src\main.rs:270-271`。
- 機器人目前實際送出的：ItemUse（`bots\items.rs:209`、`:354`）、SummonerCast（`bots.rs:823`）、ItemBuy（`bots.rs:856`）、Recall（`bots.rs:897`、`:918`）、UpgradeAbility（`bots.rs:951`）、CastAbility（`bots.rs:1012`）、AttackTarget（`bots.rs:1073`）、AttackMove（`bots.rs:1093`）、MoveTo／Hold（`bots.rs:601`、`:682`）。
- 機器人目前沒用的：插眼（WardPlacement）、賣道具、商店復原、指揮召喚物（OwnedSummonOrder）——在 bots 目錄裡搜不到。

**訊號（ping）**
- 不在 `PlayerInput` 裡，走另一條通訊通道：`game.proto:1835`（kind 1 ping、2 chat、3 objective…）、`D:\omoba\omoba-core\src\runtime\communication_transport.rs`、`core.rs:2191` `attach_communication`。機器人控制器只輸出 `PlayerInput`，目前沒有發訊號的路徑。

---

## (3) 技能中繼資料

**執行期的 `AbilityDef`**（`D:\omoba\omoba-core\src\ability_meta.rs:175-209`）
- `ability_type`（active／toggle／ultimate／passive，`:13`）、`target_type`（none／point／unit／unit_or_point，`:25`）、`cast_type`（instant／channeled，`:36`）。
- 每級數值 `AbilityLevelData`（`:53-64`）：cooldown、mana_cost、cast_time、cast_interrupt_on_damage、range，其餘在 `extra`。
- `DamageType`（`:44`）、`effects_preview`（`:76-120`，註解明講只給說明文字用、不代表實際效果）、`conditions`（`:122-139`）、`host_execution`（`:155-173`）。

**編譯進執行檔的 `AbilityConst`**（`D:\omoba\omoba-template-ids\src\lib.rs:1662-1705`）
- 可直接給 AI 用的旗標：`cleanses_allies`、`pierces_magic_immunity`、`targets_tree`、`targets_heroes_only`、`requires_status`、`cone_half_angle_ticks`（錐形半角）、`line_widths`（直線寬）、`recovery_channel`、`pulse_channel`、`charges`、`attack_orb`、每級 `levels`（`:1574-1581`）與具名 `extras`。
- **沒有**「這招是位移／控制／增益」的分類欄位。

**v3 區塊（`scripts\lua_data\templates\authored_heroes.lua`，例：`:36-130`）**
- 有 `bot` 提示、`statuses`（id、dispel、reveal、visibility）、`values`（每個值有 unit、damage_type，例 `:113-119`）、`targeting_shape`（`:35`）。
- 狀態旗標詞彙（stun、root、silence、slow 類、fear、hex、taunt…）在 `D:\omoba\docs\character_pipeline\schema\v3-vocab.md:329-331`；但編譯後的 v3 區塊裡的 statuses 只留 id／dispel／reveal／visibility，沒看到 states 被帶出來（只看了 authored_heroes.lua 的欄位統計）。

**現成的「這招怎麼用」推導**
- `D:\omoba\docs\character_pipeline\tools\v3_bot.lua:1-9`：從 v3 文件的目標、施法、消耗、行為自動推出 `bot = { kind = … }`，也可手寫或寫 `bot = false`。
- 推導時算出的行為事實 `v3_bot.lua:154-156`：heal_self、heal_target、cleanse、mana、damage、summon、move（dash／leap／blink／teleport，`:173`）、enemy_status（對敵方上狀態，`:179`）。這些事實只用來選 kind，沒有輸出給執行期。
- kind 清單 `v3_bot.lua:13-52`；`escape`（逃生）與 `channel_enemy_area`（引導範圍技）標為 proposed，執行端還沒有（`:50-51`）。
- 執行端對應 `D:\omoba\omoba-core\src\runtime\native\moba_match\bots\abilities.rs:13-84` `BotAbilityIntent`（23 種），政策結構 `:88-103`（可加施法者狀態／召喚物前置條件）。`abilities.rs:1` 註解：這是作者明確指定的意圖，不從說明文字推測。
- 套用到整個名單：`D:\omoba\scripts\lua_data\bot_auto_policies.lua:1-6`、`:12-38`。
- 現況統計（`v3_test_heroes.lua` 內 802 個提示）：none 166、enemy_unit 157、self_engage 149、enemy_point 121、self_area 61、summon_near_enemy 37、enemy_line 32、toggle_engage 21、enemy_hero 17、global_enemy_point 16、ally_engage 16、approach_enemy_point 7。也就是約兩成技能機器人不放。

---

## (4) 資料與熱重載

**機器人設定現在是怎麼進來的**
- Lua 配方 → JSON → 後端設定：`D:\omoba\scripts\lua_data\moba_role_match.lua:72-77`（回傳 schema_version、map_id、think_hz、players、sustain、item_builds、ability_learning、ability_policies）→ `D:\omoba\scripts\export_moba_role_plan.lua:17-24` → `D:\omoba\omb\src\config\server_config.rs:502-538`（`MATCH_ROLE_PLAN_JSON`，上限 64 KiB，`:511`）。
- 結構在 `D:\omoba\omoba-core\src\runtime\native\moba_match\bots\plan.rs:9-47`，`deny_unknown_fields`，`plan.rs:1` 註解：伺服器擁有的開局前設定，永不當成遊戲輸入。
- `moba_role_match.lua:35` 註解：「no runtime Lua is involved」——配方只在開局前執行一次。

**會不會進內容雜湊**
- 內容雜湊算的是整份 `templates.lua` 求值結果：`D:\omoba\omoba-content-model\src\lib.rs:1472-1483`、`D:\omoba\omoba-template-ids\build.rs:40-41`。
- `scripts\lua_data\templates.lua`（55 行）裡搜不到 bot／role_match／recipe，所以**配方檔（moba_role_match.lua、bot_auto_policies.lua、bot_item_builds.lua）不進內容雜湊**。
- 但 `v3.bot` 提示寫在 `authored_heroes.lua` 裡，屬於 templates，所以**改技能的 bot 提示會改內容雜湊**（要全部重建）。
- `build.rs:33` 對整個 `scripts/lua_data` 設了 rerun-if-changed，所以新增檔案放在這個目錄會觸發 omoba-template-ids 重跑建置腳本（雜湊值是否變，取決於有沒有被 templates.lua 引入）。

**行為版本號**
- `D:\omoba\omoba-core\src\scripting\handshake.rs:16` 目前是 2。
- `D:\omoba\scripts\check_script_version.lua:17-20` 的檢查範圍含 `omoba-core/src/runtime`，機器人程式在這底下，所以**改 bots 會被這支工具列為「版本號之後有變更」**，即使它實際不影響副本模擬。

**熱重載計畫怎麼接**（`D:\omoba\docs\plans\2026-12-24-omfre-editor\hot-reload.md`）
- 現有機制只換「一位英雄的 DLL」（`:13-27`）；`scripts/lua_data` 的資料改一個值要全部重建（`:38`、`:48`）。
- 第 1 步「無畫面快速驗證」與第 5 步的 MCP 工具 `scenario_run`（`:66-72`、`:100-109`）是行為樹最直接能掛上的地方；計畫裡沒有提到機器人或 AI 資料。
- 因為機器人只在權威端跑、設定是開局前的 JSON，行為樹資料若照現行路徑走，不需要動內容雜湊與 DLL（這是從上面幾點推得的，沒有實跑）。
- 編輯器計畫 `README.md:29`：編輯服務不啟動後端、不取代查對局狀態的 `omb-mcp`。

**script DLL 有沒有每英雄 AI 掛鉤：沒有**
- `D:\omoba\scripts\script-abi\src\script.rs:21-273` `UnitScript`、`ability.rs:28-240` `AbilityScript`、`manifest.rs:37-60` `Manifest`：沒有任何 AI／bot／decide 類方法（整個 script-abi 搜 bot／ai_／autopilot 只有不相干的三處）。
- `D:\omoba\scripts\script-abi\src\world.rs:25` 註解：`GameWorld` 的方法表已滿，新查詢得另開窄 trait。
- `world.rs:29-36` `DisclosureQuery::disclosed_enemies_in_range` 是現成的「只回本隊看得到的敵人」查詢。
- `Manifest` 是 prefix 型別（`manifest.rs:33-35`），最後一個欄位是 `content_identity`；加新欄位屬 ABI 變更。

---

## (5) 測試與評估工具

**無畫面批次 `moba-headless`**（`D:\omoba\omb\src\bin\moba_headless.rs`）
- 參數 `:184-241`：`--scripts-dir`、`--hot-swap`、`--observer`、`--report`、`--role-plan`、`--plan-only`、`--seed`、`--map`、`--defender`、`--profile`、`--max-game-seconds`（預設 600，`:14`）、`--stall-game-seconds`（預設 300）。
- 可以全機器人對打：帶 role plan 時每 tick 呼叫 `role_bot_inputs`（`:355-356`）。
- 跑完會用錄下的輸入重播一次並逐 tick 比對摘要（`:417`、`:461-469`）。
- 包裝腳本：單局 `D:\omoba\scripts\run_moba_headless.lua`；多局多種子 `D:\omoba\scripts\run_moba_headless_batch.lua:7`（`--matches 1..10000`、`--seed`、`--recipe`、`--output`）；效能比較 `D:\omoba\scripts\measure_headless_perf.lua`；`D:\omoba\scripts\verify_m6_batch.lua`（機器人把每個技能、每件道具都用到的驗收）。
- AGENTS.md：headless batch 不受實機局機器鎖限制。

**輸出哪些統計**
- 每英雄統計要設 `OMB_HEADLESS_HERO_STATS=1`（`moba_headless.rs:344`），結構在 `:1526-1563`：各技能的施放輸入數、被接受數、施放結果、召喚物、擊殺／死亡／助攻、取得的道具、總傷害、對英雄傷害、各技能傷害、無效目標樣本、小兵朝向。
- 報告鍵另有 winner_side／winner_team、finish_tick、game_seconds、塔與基地存活、每 60 秒取樣、performance、step_wall_ms_mean、replay_verified_ticks。
- **沒有**：金錢曲線、補刀數、等級曲線、每分鐘行動數——在 moba_headless.rs 裡搜 last_hit／gold／xp 沒有對應輸出。`MobaHeroSlot`（`moba_match.rs:907-`）有 kills、deaths、assists、kill_streak，沒看到補刀欄位。

**跑一局多快**
- 沒有實跑。文件記錄：release、10 位英雄、600 秒（36000 tick），每 tick 平均約 2.65 到 3.39 毫秒（`D:\omoba\docs\plans\2026-10-24-omfue-month-mvp\execution-status.md:1570`）；換算一局 10 分鐘約 100 到 120 秒牆上時間，重播再加一倍（換算是我算的）。開 observer 時每 tick 約多 4 毫秒（同目錄 `errors.md:1513`）。

**情境腳本**
- 展示舞台 `ShowcaseConfig`：`moba_match.rs:467` 起（起始等級、是否出兵、定點站位、定時施放 `:562-576`、道具、木樁 `:602-613`、夜晚 `:478`）。被舞台定住的機器人座位不做角色判斷，只照配方走／打／放（`bots.rs:731-794`）。
- 配方：`D:\omoba\scripts\lua_data\moba_hero_spotlight*.lua`（9 個）、`moba_teamfight_stress.lua`、`moba_nobu_jungle_check.lua`；錄影 `D:\omoba\scripts\record_hero_spotlight.lua`。

**autopilot 與遊戲內機器人的關係**
- autopilot 是**用戶端**工具：只看自己隊伍的畫面資料，用合成的鍵鼠事件操作（`D:\omoba\omfre\crates\om-harness\src\autopilot\mod.rs:1-4`，移植自 omfue 的 OmAutoPilot；整個目錄約 5,970 行）。一般對局邏輯在 `autopilot\lane.rs:1`（保命、推線、施法、買東西，0.5 秒決策一次 `:15`）。
- 指令式劇本：`D:\omoba\scripts\autopilot_plans\jungle_trees.lua`（目前只有這一個）、`D:\omoba\scripts\autopilot_plan.lua`。
- 兩者是分開的兩套程式：機器人在後端權威端、讀揭露資料、送 `PlayerInput`；autopilot 在用戶端、走完整的輸入與網路路徑，用來代替真人座位做驗收。`v3_bot.lua:1-2` 註解說同一份 bot 提示兩邊都用。

---

## (6) 對局設定

**怎麼指定誰是機器人、用哪位英雄**
- `D:\omoba\scripts\lua_data\moba_role_match.lua:4-23`：五個角色（top／mid／carry／support／jungle）對應兵線，兩隊各五位英雄，預設全部 `bot=true`；`:74` `think_hz=5`；`:75` 保命門檻；`:28-36` 道具；`:40-71` 技能政策。
- 每個座位的欄位：`plan.rs:9-17`（player_id、team_id、hero、role、lane、bot）。
- 角色列舉 `bots.rs:13`；每隊每個角色只能一個機器人（`bots.rs:66`）；輔助可指定護送對象，含真人（`bots.rs:31-32`）。
- 機器人選到隊友已選的英雄會自動換：`plan.rs:58-80`。
- 指定真人英雄：`--hero PLAYER_ID=HERO`（`D:\omoba\scripts\moba_role_launch.lua:44-49`）。

**單人打電腦的入口**
- `D:\omoba\scripts\lua_data\moba_single_player.lua`：把 player 1 改成 `bot=false`，其餘 9 個是機器人。這是啟動工具的預設配方（`moba_role_launch.lua:266`）。
- 「2 位玩家＋8 個機器人」：`D:\omoba\scripts\lua_data\moba_two_player.lua`（player 1 與 6 是真人），是 `run_moba_split_local.lua:16` 的預設。
- 其他變體：`moba_single_player_quick.lua`、`moba_two_player_quick.lua`、`moba_archetype_*.lua`、`moba_mana_single_player.lua`。
- 後端要求真人名單與配方完全一致：`server_config.rs:525-529`、`role_bots.rs:18-23`。

**難度**
- 沒有。搜 difficulty／難度只有戰役（`omoba-core\src\comp\campaign.rs:35`）與 TD（`omoba-core\src\runtime\native\initialization.rs:52`、`:81`）。機器人配方與 `RoleBotMatchPlan` 都沒有難度欄位。

**omfre 用戶端與選角流程**
- 選角邏輯在後端：`D:\omoba\omoba-core\src\runtime\native\moba_match\selection.rs`（真人不能控制機器人座位 `:194-195`；真人選走機器人的英雄時機器人自動換 `:212-213`）。
- omfre 選角畫面會把座位標成「電腦」或「玩家」：`D:\omoba\omfre\crates\om-ui\src\selection.rs:385`；載入畫面同樣（`D:\omoba\omfre\crates\om-client\src\match_loading.rs:132`、`:463`）。
- omfre 裡搜不到大廳或主選單（lobby／main_menu／大廳／主選單），也沒有「和電腦對戰」的選項；現在要和電腦打，是靠啟動腳本選配方（`D:\omoba\scripts\omfre_run_client.lua:1-2` 沿用 `moba_role_launch`）。

---

## 補充：小兵、塔、召喚物的 AI 在哪

- 兵線小兵與塔的選目標、推進、攻擊寫在 `moba_match.rs:2721` `begin_moba_match_tick` 裡（約 `:2850-2990`）：依（實體 id、世代）順序處理；目標優先序是小兵→英雄→塔→基地；有「英雄打英雄時附近小兵／塔轉火」規則（`moba_match.rs:1099-1105` `protects_champion`、`:3331`）。**這段是模擬本體，權威端與副本都跑，改它要加行為版本號。**
- 塔集火加傷：`moba_match\tower_focus.rs`；野怪：`moba_match\jungle.rs`（869 行，沒細讀）。
- 召喚物 AI 型別只有 Guard／Idle／ChaseTarget：`D:\omoba\omoba-template-ids\src\lua_content.rs:1721-1727`；執行在 `native\tick\summon_tick.rs`、`native\summon_chase.rs`（沒細讀）。
- TD 模式的小兵走路在 `native\tick\creep_tick.rs`，和 MOBA 兵線是不同程式。

## 沒查的

- 沒有建置、沒有跑任何對局，速度數字全來自文件。
- `bots\abilities.rs:432-759` 的施法選擇本體、`bots\items.rs` 的購買與主動道具細節只看了型別與入口，沒逐行讀。
- `jungle.rs`、召喚物 AI、`omb-mcp`、熱重載 appendix 各份調查、`verify_m6_batch.lua` 的完整輸出格式沒細讀。
- Unreal（omfue）端的 autopilot 沒看；可玩英雄總數沒核對。
- v3 狀態的 states（stun／slow 等）是否能在執行期從別處查到（例如 dispel registry、BuffStore）沒有追。
- `omoba-status` MCP 伺服器這次連線失敗，沒用到。