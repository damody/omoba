## 小兵、野怪、塔、召喚物現行 AI 查核（唯讀，未建置、未跑遊戲）

路徑省略前綴：`NAT` = `D:\omoba\omoba-core\src\runtime\native`。

### 0. 先講最重要的結構事實
- MOBA 對局的小兵與塔 **不是** specs System，也不是 script。全部寫在一支函式 `begin_moba_match_tick`（`NAT\moba_match.rs:2721-3056`），核心迴圈在 2874-2995。每個單位的狀態是 `LaneUnit`（`moba_match.rs:873-887`：target、target_protected、attack_remaining、lane、next_waypoint、tower_focus）。
- 沒有任何行為樹、狀態機框架或資料驅動的 AI 規則；規則是寫死的程式，資料只提供數值。
- `tick\creep_tick.rs`（specs System，`creep`）是 TD 模式的沿路徑走。MOBA 小兵的 `Creep.path` 是 `__moba_lane_N__`（`moba_match.rs:2500-2501`），在 paths 表找不到，所以這支 System 對 MOBA 小兵只做 hp<=0 的 Death 判定就返回（`creep_tick.rs:130-144`）。
- `scripts\base_content\src\towers\*.rs` 是 TD 的塔（dart、bomb、ice…），不是 MOBA 兵線塔。grep `lane_melee|lane_caster|single_lane_tower|single_lane_creep`：base_content 只有測試檔 `single_lane_match_tests.rs` 命中；`scripts\heroes` 目錄也在同一次搜尋內、無命中。所以沒有小兵或兵線塔的 UnitScript。
- `Unit.ai_type`／`aggro_range`（`NAT\comp\unit.rs:24-25, 58`）對 MOBA 單位幾乎是死資料：野怪直接設 `AiType::None`（`jungle.rs:593`），小兵 AI 不讀它。

### (1) 小兵
**移動（程式）**
- 無目標時沿路線走：`static_advance_route(routes[lane][team], next_waypoint, …, 半徑 20, regions)`（`moba_match.rs:2989-2992`；實作 `tick\hero_command_tick.rs:1076-1099`）。離開路線（追人過彎）後往前接，不回頭走已過的路點（1079-1085）。
- 有目標但不在攻擊範圍：朝目標位置 `static_step_toward`（`moba_match.rs:2974-2981`）。
- 沒有 map_id 的舊單線：直線朝敵方基地（2982-2988）。
- 出生位置：路線起點後 `180 + index*35`（2475-2476），排成一直線。

**選目標（程式，2893-2928）**：每 tick 重新從全部 `state.units` 篩選、排序，沒有黏著計時器。
- 篩選：敵隊、本隊看得見（TeamVisibilityRuntime，2897-2898）、活著、建築已解鎖（`structure_unlocked`，1260-1272）、非無敵／攻擊免疫（2908-2909）、同一路（英雄、主堡、將軍塔不限路，2910）。
- 索敵半徑：`max(攻擊距離, 700)`，中心對中心（2889、2917）。700 寫死。
- 排序鍵（2919-2927，小的優先）：
  1. 是否為「正在攻擊我方英雄的敵方英雄」（protects）
  2. 是否為現有目標（現有目標優先）
  3. 角色：小兵 0 < 英雄 1 < 塔／兵營／將軍塔 2 < 主堡 3
  4. 距離
  5. entity key
- 所以預設是「同優先度內打最近的，已有目標就不換」，小兵優先於英雄。

**仇恨切換（程式）**
- 有做「敵方英雄打我方英雄 → 附近小兵轉火」：`ChampionAggression`（`moba_match.rs:890-898`），由 `record_moba_champion_aggression`（3331-3349）記錄，持續 2.5 秒（`Fixed64::from_raw(2560)`，3344）。
- 觸發來源：英雄普攻起手（`game_processor.rs:8085-8087`，minion_help=true）、有 aggression_target 的技能施放（`game_processor.rs:3610`，true）、實際傷害（`moba_match.rs:3223`，false；註解明說範圍技傷害不叫小兵）。
- 生效條件 `protects_champion`（1099-1105）：小兵離「受害英雄被打當下位置」500 內；小兵正在打塔且塔在射程內（sieging，2890-2892）時不轉火。
- **只打小兵不會引仇恨**；英雄打小兵、小兵被打，都不會改變該小兵目標。
- **沒有**「被打時的反應」：沒有反擊攻擊者、沒有逃跑、沒有呼叫同伴。`NAT\retaliation.rs` 存在但本次沒讀內容（未查）。

**追擊距離**：沒有獨立的追擊上限或拉回距離。目標離開 700（或視野）就在下一 tick 被篩掉，小兵回到路線。

**攻擊**：瞬發傷害，沒有前搖也沒有投射物（註解 2937-2938；`DamageInstance::new_attack` 2955-2959）。遠程兵（lane_caster 射程 500、lane_siege 650）在模擬裡也是瞬發。攻擊間隔吃 buff（2961-2963）。暈眩不攻擊不移動（2939）、定身不移動（2972）、繳械不攻擊（2948）。

**資料**：`scripts\lua_data\templates\moba_maps.lua:87-94`（minion_wave：id、count、every、hp、damage、attack_range、move_speed、attack_interval_ms、hp_per_wave…），46 行 super_minion。生兵 `spawn_wave`／`spawn_lane_minion`（`moba_match.rs:2441-2532`），成長 `moba_match\minion_growth.rs`，光環 `minion_aura.rs`（兩檔本次沒讀內容）。

### (2) 野怪營地（`NAT\moba_match\jungle.rs`，程式；檔頭註明 Server-only camp AI）
- **仇恨只來自受傷**：`record_moba_jungle_damage`（683-706）把 `camp.target` 設成最新一個活著的攻擊者（692）。沒有靠近就主動攻擊的邏輯；目標永遠是「最後打它的人」，整營共用一個目標。
- **拉回**：目標在營地中心 `leash_radius` 外時扣 `patience_remaining`，回到圈內重置（779-782）；耐心歸零或目標死亡 → `returning=true`（783-788）。
- **重置**：returning 後 `soft_reset_seconds` 倒數，到 0 變 hard_reset（790-793）。回程每秒回 6%（soft）或 20%（hard）最大血量（802-805），回程速度 soft 0.6 倍、hard 2 倍（846-847）。hard 且全員到家 → 滿血、清狀態（857-866）。
- **無敵**：hard reset 期間無敵（64-66）；soft 回程中只有站在 leash 圈內的來源能傷害它（`damage_allowed` 670-681），再被打會重新拉仇恨（692）。
- 攻擊：瞬發、需視線無牆（822-828）。移動 `static_step_toward` 半徑 20（846）。
- 其他：各個體獨立重生（625-642）、死亡分裂子體（725-733）、Boss 定時首次出現（649-653）。
- **資料**：`moba_maps.lua:117-120, 146`（leash_radius=700）、220（patience_seconds=2、soft_reset_seconds=6）、472（nobu 圖 `CP_LEASH_RADIUS = 1000`）、511-516。
- 野怪不會打小兵：目標必須是兩隊之一的活單位（`jungle_credit.rs:10-16`），而且只在被打後才有目標。

### (3) 塔（MOBA 兵線塔，與小兵同一個迴圈）
- 候選只收英雄與小兵（`moba_match.rs:2896`）；索敵半徑＝攻擊距離（2889），另接受邊對邊可及（2917-2918）。
- 排序鍵同小兵（2919-2927）：先「正在攻擊我方英雄的敵方英雄」→ 現有目標 → 小兵優先於英雄 → 最近。
- 塔的護主不需要 minion_help 旗標（1103 `unit.role.is_tower() ||`），所以連技能傷害造成的 aggression 也會讓塔轉火；同樣限受害者位置在塔 500 內、2.5 秒。
- 連續打同一英雄加傷：`moba_match\tower_focus.rs:5-15`（每發 +25%、上限 +100%、3 秒沒打重置），在 `moba_match.rs:2940-2954` 套用；換成小兵目標即重置（測試 `tower_focus.rs:136-148`）。
- 塔攻擊也是瞬發傷害，沒有投射物（2955-2959）。
- 可被攻擊的順序：只有最外層未倒的塔可打（`structure_unlocked` 1260-1272）；兵營要該路塔清完、將軍塔要有兵營倒、主堡看 `base_unlock`（`moba_maps.lua:10` any_lane_towers）。
- 建築減傷與「塔下壓力」：`moba_match\structure_defense.rs:1-100`（依攻擊者種類的百分比；敵方無主單位 ≥ 門檻且有敵方英雄時英雄加傷）。
- 數值資料：`moba_maps.lua:21`（tower_damage 378、range 800、interval 1000ms）、25（將軍塔）；塔攻擊隨時間成長 `grow_tower_damage`（`moba_match.rs:2431-2439`）。
- TD 塔另有 6 種玩家可選優先序（First／Last／Nearest／Farthest／HighestHealth／LowestHealth，`NAT\comp\tower.rs:10-18`、`tick\tower_tick.rs:352-410`），與 MOBA 塔無關。

### (4) 召喚物
三層：
1. **宿主移動與存活**：`NAT\tick\summon_tick.rs`（specs System `summon`）。壽命到期（51-56）、主人死亡即消失（61-66）、指定攻擊目標時追到攻擊距離（70-83）、跟隨指定領隊（88-98）、自動跟隨主人（start／stop 距離遲滯，99-129）、實際移動走 `summon_navigation::advance`（131-156）。
2. **自主攻擊**：script `scripts\base_content\src\summons\generic.rs:48-90`。攻擊距離內有敵人就面向並每個攻擊間隔發一發追蹤投射物；否則非固定型在 acquisition 範圍內靠近最近敵人；`ai = idle` 與 `no_attack` 不動作。目標由宿主 `query_nearest_enemy` 決定：先主人指定的目標，再最近（`NAT\scripting\parallel_world_adapter.rs:1802-1807`）。另有專用 script：`chaser.rs`、`emplacement.rs`、`saika_gunner.rs`（未讀內容）。
3. **追擊型（兀鷹等）**：`NAT\summon_chase.rs:1-24, 69-140`，Seek／Chase／Return／Wander 四態，權威端專用，亂數用 SimRng。
- **玩家命令**：`NAT\summon_orders.rs:8-11, 37-108`，操作 1 移動、2 解除、3 施放召喚物技能；驗證擁有者、世代、陣營、控制狀態。script 端可用 `hero_command` 的 OrderAttack／OrderFollow／Stop（測試 `summon_tick.rs:229-279`）。
- 資料：召喚物模板（`omoba_template_ids::active_summon_stats`：acquisition_range、ai、immobile、projectile_speed、chase 表）。

### (5) 尋路與避障
- **方法**：格子上的有界廣度優先搜尋（FIFO、固定鄰居順序、決定性），不是 A*、不是 flow field、沒有 steering。`static_next_waypoint_within`（`hero_command_tick.rs:888-991`）。搜尋框是起終點外擴 `PATH_GRID_MARGIN = 16` 格（41）；跨度超過 `MAX_PATH_GRID_SPAN = 96` 格只接受直線暢通（42、909-911）。有全程序共享的 `NavGrid` 快取（714-753）與 `NavMemo`（755-827）。
- 每步流程：直線暢通就直走，否則取 BFS 第一個路點（`static_step_toward` 1066-1074）。搜不到就原地不動（1071）。
- **只碰撞公開靜態地形**：`path_hits_regions`（`tick\hero_move_tick.rs:76-106`）註解明寫「隱藏的動態單位不能參與路徑預測」；`hits_any`／`advance_with_collision` 的 searcher、radii 參數都沒用到（61-70、110-118）。
- **單位互相推擠：MOBA 沒有**。小兵沒掛 `CollisionRadius`（`spawn_lane_minion` 2493-2524 沒有；2856 註解「沒有 CollisionRadius 視為 0」），小兵、野怪、英雄、召喚物可以完全重疊。唯一有單位碰撞的是 TD 的 `creep_tick.rs:238-304`（`search_collidable`，撞到就試只走 X 或只走 Y，否則 blocked）。例外：會擋路的召喚物以公開地形形式出現（`NAT\unit_blockers.rs`，`moba_match.rs:2812-2813`）。
- 召喚物路點快取 250ms（`summon_navigation.rs:42-61`）。
- **已知卡住相關記錄**：
  - `docs\plans\2026-10-04-npc-terrain-60hz-progress.md:51`：不可達的 NPC 停留而不穿牆，尚未引入卡住 timeout。
  - `docs\plans\2026-10-06-jungle-siege-navigation-progress.md:10`：不建立跨 tick 失敗快取、不用卡住計時器、傳送或放寬碰撞。
  - `docs\plans\2026-10-21-whole-game-completeness-audit.md:15`：硬重置保留回營政策避免卡住。
  - 程式層面：搜尋框外的繞路找不到（margin 16 格），找不到時單位原地不動，沒有後備行為。
  - 其餘 docs\plans 內含「卡住」的檔案只列出檔名，沒逐一讀。

### (6) 權威端／副本、成本、節流
- **只有權威端跑**：`begin_moba_match_tick` 只被 `NAT\simulation_driver.rs:176` 呼叫。副本（`runtime\filtered_specs.rs`）的 `P::CreepWave => {}` 是空的（1513）。`moba_match.rs:3578-3580` 註解：副本從不步進兵線或營地小兵，位置靠 Movement 事實。
- 權威端每 tick 對移動的小兵發 PreStepMovement 事實（3021-3044），tick 結束補發事後被改位置的（`emit_moved_lane_units` 3594-3630）；野怪 `emit_camp_pose`（`jungle.rs:565`）；所有非英雄攻擊者的攻擊時鐘 `emit_committed_attack`（4001-4009）。
- 追擊型召喚物同樣只在權威端（`summon_chase.rs:74-78`）。一般召喚物：副本有跑 dispatcher 與 ScriptDispatch（`filtered_specs.rs:1428-1436, 1500-1512`），但每 tick 採用權威端的 committed pose（`moba_match.rs:3955-3975`）。
- **對計畫的含意**：小兵／野怪／塔的 AI 改動不需要副本逐 tick 重算，但 `moba_match.rs` 屬於 `omoba-core/src/runtime`，依 AGENTS.md 仍要加 `SCRIPT_BEHAVIOR_VERSION`。重播雜湊含 champion_aggression（4243）與 tower_focus（測試 `tower_focus.rs:128-130`），新增的 AI 私有狀態要一併納入。
- **每 tick 成本**：
  - 小兵／塔迴圈對每個單位掃全部 `state.units`（2866 先 clone 整個表，2893 起逐一過濾），O(N²)；每個候選還要做 `champion_aggression.range` 查詢。沒有用 Searcher 空間索引，沒有降頻（每 tick 都重選目標）。
  - 正式 tick 率 120Hz（`simulation_driver.rs:27-36`）。
  - 沒目標的小兵每 tick 一次 `static_advance_route`；路被擋才進 BFS（有 memo）。
  - `structure_defense::under_pressure` 每次建築受傷掃全部實體（`structure_defense.rs:64-78`）。
  - `nearby_tick` 每 tick 重建 creep 與 hero 空間索引（`tick\nearby_tick.rs:65-99`）。
- **10000 單位壓力場景**：那是 TD 路徑（`creep_tick.rs`）：`par_join` 平行（88-96）、`CreepMoveBroadcast.should_emit` 只在目標偏移 >0.25 或速度變化 >5%／>1.0 時才記錄（`NAT\comp\creep_move_broadcast.rs:41-76`，`creep_tick.rs:367-389`）、朝向廣播門檻 0.26 rad（`creep_tick.rs:10`）。MOBA 兵線迴圈沒有對應節流，但 MOBA 一局單位數是幾百（`nearby_tick.rs:29` 註解）。`run_10000.bat`、`TD_STRESS` 的內容與實測數字沒查。

### (7) 和原作／War3 類 MOBA 慣例相比缺的
已有的（不必重做）：英雄打英雄 → 小兵與塔轉火（2.5 秒、500 範圍）；塔對同一英雄疊傷；塔由外而內解鎖；野怪 leash／耐心／軟硬重置；建築依攻擊者種類減傷。

缺的（依程式確認）：
1. **小兵沒有前搖與投射物**：全部瞬發傷害，遠程兵、攻城兵也是（2937-2959）。補刀沒有彈道時間可判讀，反補、卡兵等操作感不存在。
2. **沒有單位碰撞**：小兵互相重疊、英雄穿過小兵（2856、`hero_move_tick.rs:76-80`）。不能卡兵、不能用小兵擋路，近戰兵不會圍成弧形，一波兵疊成一點。
3. **小兵目標每 tick 重選、沒有黏著時間與重新索敵間隔**：護主期間一到就立刻回原排序；War3／Dota 是固定間隔重新索敵並有仇恨冷卻。
4. **小兵不區分打誰的價值**：排序只有「小兵 < 英雄 < 建築」加最近，沒有優先打正在攻擊友軍的敵兵、沒有低血優先；集火只是「最近」的副產品。
5. **英雄只打小兵完全不引仇恨**；也沒有 Dota 式「對敵方英雄下攻擊指令就拉兵」的獨立判定（目前靠普攻起手與指向技，範圍技傷害不拉，3329-3330）。
6. **小兵被打沒有任何反應**（不反擊攻擊者）。
7. **塔的優先序與原作不同**：現在小兵永遠優先於英雄，除非英雄正在打我方英雄。沒有攻城兵／召喚物的層級，沒有「英雄打塔下友軍小兵不轉火、打英雄才轉火」以外的細分；塔的候選根本不含召喚物（2896 只收 Hero｜Creep 的 LaneUnit，召喚物不在 `state.units`）。小兵的候選也同樣不含召喚物與野怪（2893 只掃 `state.units`）。
8. **塔沒有投射物**：英雄無法靠走位或距離換取反應時間；塔攻擊沒有彈道可觀察。
9. **野怪不會主動索敵**：靠近不打、只有受傷才有目標，且整營只記最後一個攻擊者（`jungle.rs:692`），沒有仇恨表，也沒有 Dota 式拉野／堆野的時間規則。
10. **沒有退後、集結、回防等群體行為**：小兵沒有任何隊形或狀態（只有走／追／打）。
11. **AI 規則不是資料**：索敵 700、護主 500、2.5 秒、角色優先序都寫死在 `moba_match.rs`，要改成行為樹或規則表需要先把這段迴圈拆出來。

### 沒查的
- `NAT\retaliation.rs`、`taunt.rs`、`mind_control.rs`、`minion_growth.rs`、`minion_aura.rs`、`moba_match\bots\*`（英雄機器人，另一項任務）的內容。
- `scripts\base_content\src\summons\chaser.rs`、`emplacement.rs`、`saika_gunner.rs` 內容。
- `omb\src\tick\core_creep_tick.rs`、`creep_wave.rs`（omb 內舊版 tick）是否仍被使用。
- 前端（omfue／omfre）是否替瞬發的小兵與塔攻擊補畫投射物。
- 10000 單位場景的實測成本數字、MOBA 兵線迴圈的實際耗時。
- 原作（history_nobu）小兵與塔的實際 AI 規則沒有對照原始碼，第 (7) 節的「慣例」是依一般 War3／Dota 類規則比較，不是逐條對過原作檔案。