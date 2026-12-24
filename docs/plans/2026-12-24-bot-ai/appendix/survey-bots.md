# 現有「機器人英雄」實作調查（唯讀，未改檔、未建置、未跑遊戲）

路徑皆以 `D:\omoba\` 為根。

**最重要的三點**
- 現有機器人是「只在權威端執行、產生與真人相同輸入指令」的無狀態優先序規則，不是行為樹，也沒有狀態機。
- 沒有難度、個性、反應延遲、亂數；沒有躲技能、視野、團戰集合、追殺或判斷打不打得贏（打野對營地除外）。
- 用戶端副本不跑機器人，只吃權威端送出的已接受輸入，所以改機器人邏輯本身不影響副本逐 tick 一致。

## (1) 架構

**入口與輸出**
- 唯一入口：`omoba-core\src\runtime\native\moba_match\bots.rs:692`
  `pub fn role_bot_inputs(world: &World, config: &RoleBotConfig) -> Result<Vec<(u32, PlayerInput)>, &'static str>`
- 只讀 `&World`，回傳 `(player_id, PlayerInput)`，不直接改 HP、位置或指令佇列（註解 `bots.rs:689-691`）。
- 會送出的輸入種類：`AttackTarget`、`AttackMove`、`MoveTo`、`HoldPosition`、`CastAbility`、`UpgradeAbility`、`ItemBuy`、`ItemUse`、`Recall`、`SummonerCast`。

**在哪個 tick 階段**
- 伺服器：`omb\src\state\core.rs:1043-1047`。在收完真人輸入之後、`run_deterministic_gameplay_phases` 之前，由 `ServerRoleBotControllers::merge_inputs`（`omb\src\state\role_bots.rs:29-38`）合併。
- 合併時先丟掉任何冒用機器人座位的外部輸入，再接上機器人輸入，並依 player 排序。
- 之後與真人走同一條准入：`pin_shop_undo_request` → `allows_player_input` → `seal_item_use_owner` → 霧戰過濾 `build_canonical_accepted_inputs_with_fog` → `PendingPlayerInputs`（`core.rs:1048-1082`）。冷卻、法力、射程、目標合法性都由權威端照常判定。
- 掛載點：`omb\src\main.rs:270-272` 呼叫 `State::attach_role_bots`（`core.rs:2179`），只能在 tick 0 之前裝一次。
- headless 批次直接呼叫：`omb\src\bin\moba_headless.rs:355-356`。
- 舊的單線機器人 `single_lane_bot_inputs`（Push／Guard 兩種）還在 `omoba-core\src\runtime\native\moba_match.rs:4438`，沒有 role plan 時才用。

**決策頻率**
- 條件是 `tick % think_interval_ticks == 0`（`bots.rs:697`）。
- `think_interval_ticks = fps.div_ceil(think_hz)`（`bots\plan.rs:200`）。正式配方 `think_hz=5`（`scripts\lua_data\moba_role_match.lua:70`），60 Hz 下每 12 tick（0.2 秒）一次。
- 所有機器人同一個 tick 一起想，沒有錯開。
- 以下情況該次不下任何指令：
  - 對局暫停或不在 Playing 階段（`bots.rs:696`）。
  - 可見度快照比現在舊超過 1 tick（`bots.rs:700`）。
  - 自己的施法前搖中（`bots.rs:801`）。
  - 回城、引導、暈眩中（`bots.rs:802-804, 827`）。

**權威端與副本**
- `omoba-client-runtime\src` 搜尋不到 `role_bot` 或 `bots::`；副本不跑機器人。
- 機器人輸入經 `TeamProjectionRuntime.pending_accepted_inputs`（`core.rs:1093-1096`）依各隊視野投影給副本。
- 過濾後的副本沒有 `MobaMatch`（errors.md E056，`docs\plans\2026-10-24-omfue-month-mvp\errors.md:8506`）。
- 一致性測試：`scripts\base_content\src\single_lane_match_tests.rs` 與各英雄 package 的 `parity_soak.rs` 有 `role_bot_match_keeps_team_replicas_identical`。

**決定性與亂數**
- bots 模組內沒有任何亂數（grep `rand|Rng|seed` 只命中 plan 編譯時把 seed 傳給對局設定）。
- 全部用 `Fixed64`；所有 `min_by_key` 都以 `canonical_id` 收尾打破平手；輸出依 player 排序（`bots.rs:1121`）。
- `SCRIPT_BEHAVIOR_VERSION` 目前是 2（`omoba-core\src\scripting\handshake.rs:16`）。`scripts\check_script_version.lua:20` 把 `omoba-core/src/runtime` 整個列入檢查範圍，所以改 bots 目錄會被要求加一，即使副本不跑它。

**設定如何進來**
- Lua 配方 → JSON → `RoleBotMatchPlan`（`bots\plan.rs:21`）→ `compile_with_admission`（`plan.rs:104`）→ `(SingleLaneConfig, RoleBotConfig)`。
- 伺服器讀 `MATCH_ROLE_PLAN_JSON`（`omb\src\config\server_config.rs:503-542`），上限 64 KiB，要求 three_lane 與 secure_v2_required。

## (2) 現有決策邏輯的形式

**形式**
- `role_bot_inputs` 是一個大 for 迴圈，每位機器人照固定順序檢查，第一個成立的就送出並 `continue`。
- 唯一的「記憶」是讀英雄目前的 `HeroCommandQueue.active` 來避免重送，與沿用巡邏或路線游標。
- 沒有行為樹雛形，沒有黑板、節點或計畫腳本。`scripts\autopilot_plans\jungle_trees.lua` 是 UE 用戶端 autopilot（真人座位自動操作）的計畫，與伺服器機器人無關。
- 展示席（showcase hold seat）另有一段寫死的站樁、排程施放、巡邏邏輯（`bots.rs:734-794`）。

**每次思考的優先序**（`bots.rs:795-1120`）
1. 被控時用淨化道具（`items::choose_control_cleanse`）或淨化召喚師技能（`choose_summoner_control_cleanse`，`bots.rs:229`）。
2. 暈眩就跳過。
3. 人在商店範圍且買得起，就買一件（`items::choose_purchase`，`items.rs:457`）。
4. 自身類主動道具（`choose_active`，`items.rs:216`），再來是指向類（`choose_targeted_active`，`items.rs:304`）。
5. 續戰判斷（`sustain::decide_with_mana`，`bots\sustain.rs:50`）：
   - 在泉水內且血低於 850‰ 就站著。
   - 血低於 350‰ 時，`threat_radius` 1000 內有已揭露敵人就走回家，否則原地回城。
6. 金錢 ≥ 950、有東西可買、1000 內沒威脅，就回城購物（`items::may_recall`，`items.rs:434`）。
7. 有技能點就照學習表升技能（`abilities::choose_upgrade`，`abilities.rs:166`）。
8. 放技能（`abilities::choose_cast_with_control_observation`，`abilities.rs:432`）；沉默時跳過。
9. 樹木目標技能射程內沒樹時，先走到樹旁（`abilities::tree_approach`，`abilities.rs:399`）。
10. 普攻與移動（`navigable_combat_decision`，`bots.rs:481`），結果是
    `enum Decision { Attack(u64), Advance(Vec2), Escort(Vec2), ApproachStructure(Vec2), YieldBehind(Vec2), Hold }`（`bots.rs:239`）。

**各項行為**

| 行為 | 現況 | 出處 |
|---|---|---|
| 對線 | 沿自己那路的路線點 `AttackMove`；550 內有敵方單位就 `AttackTarget`。目標順序依定位：Carry 先小兵且血少優先，Support 先英雄，其他取最近，建築最後 | `route_destination` `bots.rs:502`；`decide_excluding` `bots.rs:380-411` |
| 補刀 | 只有 Carry。用自己當下攻擊力加上已揭露的「受到傷害加成」，算出一擊可殺的小兵才打；等補刀時暫緩攻擊技能（`defer_offense`）。沒有預判彈道或友軍傷害 | `carry_last_hit_target` `bots.rs:278`；`reserve_last_hit_attack` `bots.rs:291` |
| 推塔 | 敵塔射程內有己方小兵才打；否則退到最前排小兵後方 700，或站著不動。警戒距離是塔射程 +450 | `disclosed_wave_at_tower` `bots.rs:242`；`yield_behind_wave` `bots.rs:253`；常數 `bots.rs:89` |
| 撤退／回城 | 只看自己血量與法力門檻，加上半徑內有沒有任何已揭露敵人 | `bots\sustain.rs:50-72` |
| 買裝 | 每個定位一份「最終裝備清單」，依序買第一個缺的目標的下一個零件；不賣、不跳過、不依局勢換裝。清單由商店目錄按定位權重自動推導，不是手寫 | `items.rs:457-473`；`scripts\lua_data\bot_item_builds.lua`（`ROLE_WEIGHTS` 第 34-40 行，`derive` 第 107 行） |
| 升技能 | `{ability='*',rank=0}` 展開成每位英雄自己的技能組，逐級、同級大招優先 | `kit_learning` `abilities.rs:127`；`plan.rs:207` |
| 放技能 | 見第 (5) 節 | |
| 打野 | 只巡自己這邊、自己打得過的營地（營地總 HP ÷ 自己每秒傷害 < 自己最大 HP ÷ 營地每秒傷害），不打魔王；一個都打不過時當成中路上線 | `jungle_patrol_points` `bots.rs:164`；`beats_camp` `bots.rs:187`；`bots.rs:834-847` |
| 支援 | 打野：敵方英雄出現在隊友或己方建築 1200 內、離自己 3500 內就走過去；550 內且己方人數加一 ≥ 敵方才接戰。輔助：跟著同隊 Carry（保持 200 內），打靠近 Carry 350 內的敵方英雄 | `jungle_response_destination` `bots.rs:331`；`jungle_assist_target` `bots.rs:302`；`support_guard_target` `bots.rs:414`；`bots.rs:468-475` |
| 團戰 | 沒有。沒有集合、集火同一目標、開戰或撤退的隊伍層級判斷 | |
| 視野（守衛） | 沒有 | |
| 躲技能 | 沒有 | |
| 風箏、走位、追殺、越塔判斷 | 沒有。`AttackTarget` 之後的移動交給指令系統 | |

## (3) 感知

**遵守戰爭迷霧**
- `disclosed_units`（`bots.rs:107`）只從 `TeamVisibilityRuntime` 取該隊「目前已揭露」的實體清單與公開元件，組成：
  `struct SeenUnit { canonical_id: u64, position: Vec2, team: u32, kind: u8, owner_player_id: u32, hp_raw: i64, max_hp_raw: i64, threat: Fixed64, radius: Fixed64 }`（`bots.rs:82`）
- `kind`：1 英雄、2 小兵、3 野怪、4 會攻擊的建築（或召喚物）、5 其他建築、6 不可攻擊的建築。
- 看不到的敵人完全不在清單裡；沒有「最後看到的位置」記憶。註解明寫不讀隱藏 HP、敵方指令佇列、仇恨、重生計時（`bots.rs:104`）。
- 敵方狀態只讀公開圖示（`disclosed_status` `bots.rs:208`、`disclosed_control_priority` `bots.rs:199`、`disclosed_target_states` `bots.rs:219`）。

**直接從 ECS 讀的只有自己的資料**
- 自己的血量、法力、背包、金錢、冷卻、buff、指令佇列、攻擊狀態。
- 公開地圖資料：地形 `BlockedRegions`、路線點、營地位置與模板、樹。

**權威端專用但不外洩的資料**
- `FailedCasts`：自己最近施放失敗的技能，2 秒內不再選（`bots.rs:583-599`，E596）。
- `RetiredPositions`：最近一分鐘的屍體位置（`bots.rs:1004`）。

**反應時間**
- 沒有任何延遲。用的是當前或前一 tick 的可見度快照，最慢 0.2 秒後反應（下一次思考）。
- 瞄準直接取敵人當下位置，不預判移動。

## (4) 難度與個性參數

沒有難度、個性、失誤率或攻擊性欄位。現有可調的只有整份配方共用的門檻：

| 參數 | 正式配方的值 | 出處 |
|---|---|---|
| `think_hz` | 5 | `moba_role_match.lua:70` |
| `sustain.recall_below_hp_per_mille`／`leave_base_at_hp_per_mille`／`threat_radius` | 350／850／1000 | `moba_role_match.lua:71`；型別 `BotSustainPolicy` `sustain.rs:6` |
| `return_to_shop.min_gold`／`threat_radius` | 950／1000 | `moba_role_match.lua:30`；`BotShopReturnPolicy` `items.rs:369` |
| `active_use.combat_radius`／`defend_below_hp_per_mille`／`restore_below_mana_per_mille` | 700／500／0 | `moba_role_match.lua:33`；`BotActiveItemPolicy` `items.rs:22` |
| 各技能意圖的 `threat_radius`、`min_targets`、`below_hp_per_mille` | 每招各自 | `BotAbilityIntent` |

- 定位固定五種：`pub enum BotRole { Top, Mid, Carry, Support, Jungle }`（`bots.rs:13`），同隊不可重複。
- 寫死在程式的常數：`STRUCTURE_ALERT_MARGIN=450`、`JUNGLE_RESPONSE_RADIUS=1200`、`JUNGLE_RESPONSE_REACH=3500`、`WAVE_TARGETS=3`、`HERO_RESERVE_RADIUS=1200`、`FAILED_CAST_BACKOFF_SECONDS=2`，以及多處 550、700、350、200。

## (5) 192 位英雄的技能怎麼用

**技能意圖**
- 每招一條政策：
  `pub struct BotAbilityPolicy { ability: String, intent: BotAbilityIntent, caster_status: Option<String>, caster_no_status: Option<String>, caster_summon: Option<BotCasterSummon> }`（`abilities.rs:88`）
- `BotAbilityIntent`（`abilities.rs:13-84`）共 24 種：
  `EnemyUnit`、`EnemyHero`、`EnemyPoint`、`NearestTree`、`LeapEnemyPoint`、`GlobalEnemyPoint`、`AllyEngage`、`EnemyCone`、`EnemyLine`、`ApproachEnemyPoint`、`ToggleEngage`、`SummonNearEnemy`、`SelfHeal`、`SelfArea`、`SelfAreaStatus`、`SelfAreaCorpses`、`AllyAnchorPoint`、`AllyAnchorUnit`（道具專用）、`SelfEngage`、`SelfChannelRecovery`、`AllyHeal`、`AllyHealOrCleanse`、`SelfRecovery`、`SelfManaRegeneration`。

**選招與選目標**
- 政策陣列的順序就是優先序，第一個「可施放且條件成立」的就放（`abilities.rs:452-758`）。
- 沒有連招、沒有保留大招、沒有法力保留比例；只檢查買得起。
- 單位技：射程內最近的敵人。打野與輔助優先打自己的 focus。會排除魔免與不可選取的目標。
- 範圍技：以已揭露敵人的位置當候選圓心（最多 32 個），選涵蓋最多英雄、其次最多單位的。只有小兵時要 ≥ 3 隻且 1200 內沒有敵方英雄（`area_worth` `abilities.rs:189`）。
- 直線與錐形：用與執行端相同的定點幾何計分（`choose_line_target` `abilities.rs:763`、`choose_cone_target` `abilities.rs:786`）。這兩種還沒套用「小兵不算」的規則（E398 註記）。

**政策來源**
- `scripts\lua_data\bot_auto_policies.lua`（180 行）回傳函式 `(policies, players) -> policies`：
  - 先保留配方手寫的政策（`moba_role_match.lua:38-68`，27 條，只留有入座英雄的）。
  - 再替每位入座英雄技能組裡沒被列到的技能，取該技能列的 `v3.bot` 提示。提示由 `docs\character_pipeline\tools\v3_bot.lua` 從 v3 文件推導，或由作者手寫。
  - 通過 `admissible`（第 71-134 行，複製執行端的編譯檢查）才加入。
  - 換技能換入的子技能也會補（E408）。
- `SUPPORTED` 表（第 12-41 行）列了 21 種。Lua 端沒有的：`self_channel_recovery`、`ally_heal_or_cleanse`、`self_recovery`、`self_mana_regeneration`、`enemy_cone` 以外的都有；確切說，缺的是 `self_channel_recovery`、`ally_heal_or_cleanse`、`self_recovery`、`self_mana_regeneration`、`ally_anchor_unit` 這幾種不會自動推導進來。
- 一份配方最多 64 條政策（`validate_policies` `abilities.rs:212`），學習表最多 256 步。

**涵蓋率**（以 grep 計數，未實際編譯或跑批次）
- 可選英雄 192 位、目錄 202 位：數自 `omb\target\debug\build\omoba-template-ids-abbcd2b0907cae60\out\template_ids_gen.rs` 的 `HERO_PLAYABLE_IDS`／`HERO_CATALOG_IDS`（建置產物，12-24 00:43）。
- `scripts\lua_data\templates\v3_test_heroes.lua` 內 `bot = {…}` 的種類分布：

| kind | 數量 |
|---|---|
| none（被動 156、子技能 10） | 166 |
| enemy_unit | 158 |
| self_engage | 150 |
| enemy_point | 121 |
| self_area | 61 |
| summon_near_enemy | 37 |
| enemy_line | 33 |
| toggle_engage | 21 |
| enemy_hero | 17 |
| global_enemy_point | 16 |
| ally_engage | 16 |
| self_heal | 10 |
| approach_enemy_point | 7 |
| ally_heal | 6 |
| nearest_tree | 3 |
| self_area_status | 1 |
| self_area_corpses | 1 |

- `authored_heroes.lua` 另有 44 個；兩個檔都沒有 `proposed` 標記。
- 最大宗是 `self_engage`（1 個半徑內有敵方英雄就開）與 `enemy_unit`（打最近的），也就是多數技能的用法是「一有人就放」。
- 沒查：每一招實際有沒有通過 `admissible`、實戰有沒有放出來。批次報告有「從沒施放／施放被拒」統計（`main-session-log.md:292`），這次沒有讀。

**道具主動**
- 同一套意圖字彙，由 `V3_CATALOG_JSON` 的 `items[].v3.bot` 讀入（`items.rs:73-88`）。
- 內建效果類型（護盾、減傷、衝刺、回魔、引導治療等）用 `ActiveItemPriority` 排序（`items.rs:60`、`items.rs:239-276`）。

## (6) 已知問題與限制

主要登記表是 `docs\plans\2026-10-24-omfue-month-mvp\errors.md`（8,960 行）。

**已修，但顯示設計上的弱點**
- E585（:981）：打野整局對英雄傷害 0，不支援隊友。後來補了走去支援的規則。
- E596（:825）：每次思考重送被腳本取消的施法，180/180 被拒。原因是機器人看不到技能腳本內的取消條件，只能靠 2 秒退避。
- E398（:3049）：一隻小兵就放掉範圍技。直線與錐形仍未處理。
- E252（:4219）：打野一級去打 3,582 HP 的營地，每局死約 50 次。
- 同檔 :5661：前搖 0.2 秒等於思考間隔，每次思考重下指令把自己的前搖取消，招式永遠放不出來。
- E433、E460、E472、E619、E648：對被停用、魔免、缺前置狀態、缺召喚物的技能一直送出被拒的施法。每多一種前提就要多加一個欄位。
- E234（:4437）：把「被圍住」當成可達，機器人照走；尋路查詢使 nobu 每局超過 50 分鐘牆鐘。
- E255（:4179）：手寫政策沒涵蓋的英雄一招都不放，所以才改成自動推導。

**未解或只有紀錄**
- 英雄卡在走不出去的位置：`omfre\docs\status\W7.md:198`。`solo4` tick 16668 起玩家英雄停在 (3780.8, 4738.8)，四個方向移動都被後端拒絕（狀態 4），約 6 秒後陣亡；原因沒查。相關的 E070（errors.md :8329）是不可達的 `MoveTo` 被靜默丟棄。機器人自己遇到不可達時是 `Hold` 或換下一個候選點（`bots.rs:546-563`），沒有脫困邏輯。
- 選角連鎖換英雄導致啟動被拒：`W7.md:199`。
- 陣容強弱造成一面倒：同一組五人在 quick 圖 10/12、對調後 12/12 勝（E252 量測段）。使用者 D21 決定先不管平衡（`docs\plans\2026-10-28-history-nobu-full-port\README.md:71`）。
- `docs\plans\2026-10-28-history-nobu-full-port\m6-bot-intents.md` 的 §3.3、§3.4 提過但程式裡沒有的：`escape` 意圖（低血時用位移技往家逃）、`channel_enemy_area`、`reserve_mana_per_mille`（法力保留）。
- UE 用戶端另有一套 autopilot（`OmAutoPilot.cpp` 的 `ChooseCast`，m6-bot-intents.md §1、§4），是替真人座位自動操作的測試工具，規則與伺服器機器人不同。E094（:7896）記過它「回城站著被打死、比自己兵線先走進敵方兵線」。

**結構性限制**（讀程式得出）
- 每隊每個定位只能一個機器人，路線寫死在配方。沒有換線、遊走（打野支援除外）、分推、守家、打魔王、搶野。
- 全體同 tick 思考、零亂數：相同局面永遠做同樣的事，十個機器人動作節奏完全同步。
- 政策在開局前編譯成固定陣列，對局中不會變。

## (7) 效能

- 唯一找到的實測：`docs\plans\2026-10-24-omfue-month-mvp\perf-report.md:59`。
  - 條件：split37-perf-baseline，quick 圖，2 UE＋8 bot，10 分鐘。
  - 伺服器 tick 平均 13.21 ms，其中 `bots` 階段 0.66 ms（5%）。這是攤到每個 tick 的平均；實際只有每 12 tick 想一次，單次思考約為其 12 倍（推算，文件沒寫）。
  - 這是 E073 尋路優化之前的數字。同報告說尋路查詢由 1.236 ms 降到 0.080 ms，優化後的 `bots` 階段數字文件沒列。
- 計時點：`core.rs:1046` 的 `phases.lap("bots")`。
- E234 提到 nobu 圖約 8.9 ms/tick（2 局並行，整個 tick，不是只算機器人）。
- 成本主要來源（讀程式）：
  - 每隊每次思考解碼一次整隊揭露集合（`bots.rs:718`，已做成每隊一次而非每人一次）。
  - 每位機器人最多 32 次 `static_travel_reachable` 尋路查詢（`MAX_TRAVEL_ROUTE_QUERIES` `bots.rs:361`）。
  - 範圍技候選 32 個圓心 × 最多 512 個單位。
- nobu 圖、10 個機器人、優化後的單獨數字：沒找到文件。

## 沒查的部分
- 小兵（線上單位）、塔、野怪的 AI：只知道在 `moba_match.rs` 與 `tower_focus.rs`、`jungle.rs` 等檔，沒有讀。
- `selection.rs`（選角時機器人怎麼入座）、`verify_m6_batch.lua`（E357 依資料推導定位）、`moba_single_player.lua`：沒有讀內容。
- `v3_bot.lua` 的推導規則：只讀了 m6-bot-intents.md 的摘要表，沒讀原始碼。
- `bots.rs:1125-1838`、`abilities.rs:817-1596`、`items.rs:475-849`、`plan.rs:226-1174` 的測試段：只看了前面一部分。
- omfre（新前端）裡有沒有 autopilot 或機器人相關程式：沒查。
- `omoba-status` MCP 伺服器連線失敗，沒有用到。