# 執行狀態

依 schedule.md §5 格式；新紀錄加在最上面。工作 ID 對照 schedule.md §3。

## 看板

| ID | 狀態 | 負責 | 備註 |
|---|---|---|---|
| A1 | accepted | 主 session | baseline 見下方 2026-10-25 紀錄 |
| A2 | accepted | 主 session | presentation port 改用 player ID；新增 `--host-simulations`／`--host-renderers` |
| A3 | doing | 主 session | B＋C＋C 單機跑通到雙方進場 |
| A4 | accepted | 主 session | headless batch 十局上限改成可設定 |
| A5 | todo | 主 session | |
| A6 | todo | 主 session | 需使用者確認的人工／硬體條件 |
| D1–D2 | accepted | session `source-index` | `work-D.md`、`source-index/`；97 主檔與 36／36／25 一致 |
| D3–D4 | doing | 待使用者決定 | 候選草案在 `source-index/candidates-draft.md`，尚未逐招判定 |
| F2 | accepted（L1） | session `omfx-decouple` | `work-F2.md`；UE Editor import／PIE 驗證未執行 |

## 2026-11-01 線 B：replica 不預測敵方單位的強制位移、召喚物指令每步 log、release 被拒時的冷卻更正（E626～E628）

- E626：replica 上的 ScriptSetPos 只移動本隊單位。A13 勾鎖鐮在預測時勾錯小兵，造成 0x464f4701 不一致；B24／A13 teamfight probe 局現在整局 mismatch 0。
- E627：召喚物指令在 edge、input tick、apply 每一步都留 log（用來查 A28 天火）。
- E628：release 被拒（OUT_OF_RANGE 等）時記成失敗，windups 帶著 `.2` 一起放回 world，authority 會送冷卻更正（B17 牙毒，E 的 m6new23）。
## 2026-11-01 線 B：bot 施法者狀態前提、B22 牆後岩石、召喚交易的 Explosion、施放拒絕 log、自家隱形召喚物（E619～E623）

- E619：BotAbilityPolicy 新增 `caster_status`、`caster_no_status`（requires.has_status／not_status）。A 已經寫好產生器端，等這次 land 後輸出。
- E620：會擋路的召喚物不要求從施法者走得到（B22 牆後的岩石）。
- E621：召喚交易接受純呈現的 Explosion（B16 忍犬召喚 reason=Explosion）。
- E622：dispatch 的每一次 reject_cast 都會記錄原因（用來查 A28 天火 accepted 之後為什麼沒有執行）。
- E623：召喚物改用 OwnerTeam scope，owner 的隊伍一定看得到自家隱形的召喚物（A36 地雷）。
- 順帶修正 E598 的回歸：`handle_script_set_pos` 在沒有 Hero storage 的 world 裡不再 panic（`script_outcomes_apply_in_order`）。
- 驗證：omoba-core 全部 lib 測試 1538 個通過。
## 2026-11-01 線 B：換格技能、召喚物施法、自然屏障、吞噬與 observer 拒收（E609～E615、E617）

- E610：換入的技能繼承的等級最多是自己的 max_level。原本 replica 每一幀都拒收，B24 粉碎、A13 替身在 HUD 上按不到。
- E615：施放時被自己換出格的技能，冷卻改用 hidden slot 送出。
- E611：D／F 授予格換成別的技能後，移除被換掉那招的等級（C08 吞噬）。
- E612：召喚交易允許施法者先移除自己的舊召喚物（B16 忍犬召喚）。
- E613：client runtime 重建 op3 召喚物施法時帶上 ability（A28 天火、B16 月）。
- E614：召喚物指令和結算拒絕施放都會記錄原因。
- E609：adapter 放置會擋路的召喚物時，和結算端一樣不看佔位（B22 自然屏障）。
- E617：server observer 遇到 replica 拒收 frame 時算成 mismatch；live 驗收新增 `run:no-client-frame-rejection` 關卡。
- 驗證：probe 樹（line_b_probe10）跑 observer on 的 teamfight 局，B24、A13、C08、B22、A12 全部上場，到 tick 38280 為止沒有不一致，粉碎、替身、吞噬、自然屏障都有施放。tick 38280 另外出現一筆敵方小兵位置不一致，發生在兵營（inhibitor）被摧毀之後，是另一個問題，尚未處理。
## 2026-11-01 線 B：同一 tick 的冷卻和 charge 先套用槽位交換（E606）

- E602 補送的 a12_awe_t 冷卻會落到換入的技能上（rg06 tick 11160）。
## 2026-11-01 線 B：bot 依技能前提條件施放（E605）

- 新增 self_area_status、self_area_corpses、ally_anchor_point 三種 intent，讓 c25、b23、c19 只在前提成立時施放。產生器端由 A 輸出。
## 2026-11-01 線 B：腳本改的英雄冷卻在 tick 結尾補送 committed cooldown（E602）

- 修正 A12 玄能狀態期間 a12_awe_t 冷卻在 replica 不見的 observer mismatch（rg06 tick 11520）。
## 2026-11-01 線 B：本機英雄不再被可控制的幻象取代（E601）

- A13 影惑出現後，HUD 和本機指令會穩定指向本體。
## 2026-11-01 線 B：會擋路的召喚物照指定位置立起（E599）

- B22 的石牆 16 顆岩石都會立起，整招不再中止。
## 2026-11-01 線 B：英雄 teleport 進地形時移到最近可站的位置（E598）

- c08_scatter_escape 這類往後瞬移的技能，不會再讓英雄卡在牆裡。
## 2026-11-01 線 B：不攻擊的召喚物也揭露 buff 圖示（E597）

- B24 石碑的壽命狀態兩隊都看得到。
## 2026-11-01 線 B：role bot 對失敗的施法退避 2 秒（E596）

- 茶茶的落櫻散華在範圍內沒有流血的敵人時會取消，bot 不再每次思考都重送。
## 2026-11-01 線 B：replica 以 PostStep Movement 為準（E594）

- 同一個 tick 先走路、又被拉走或傳送的小兵，replica 會停在拉走後的位置（rg09 tick 30840）。
## 2026-11-01 線 B：驅散最後一個帶 status event 的狀態也會觸發 on_removed（E591）

- B30 的逆壓之盾被驅散時會爆炸。
## 2026-11-01 線 B：召喚交易接受本次召喚物的 set_pos（E590）

- B24 W 的石碑可以放回游標中心，施放不再被退回。
## 2026-11-01 線 B：set_ability_level 0 保留值為 0 的 row（E589）

- 修正 B26 與 C07 收回 D 槽技能後 Hero 元件的 observer mismatch。E 的 rg06、rg08，以及 C 的 okuma_tomohide、tachibana_dosetsu split 局都是這個原因。
## 2026-11-01 線 B：hero_command 路徑 memo 跨 tick 保留並改用 FxHash（E521）

- hero_command 每 tick 從約 1.42 ms 降到 0.83 ms，A／B 交錯 7 局的 digest 完全相同。
## 2026-11-01 線 B：B07 召喚物背包（E587）

- 被給道具的單位會自動拿到背包，國崩隊可以複製義昭的裝備；非英雄單位的道具效果改為公開，replica 端一致。
## 2026-11-01 線 B：B24 的 redirect_motion 與 projectile only（E586）

- 石碑可以把震開的敵人轉向；落石只命中攻擊者。
## 2026-11-01 線 B：jungle bot 放 self_engage 並支援隊友（E585）

- jungle 位的 self_engage 以正在打的營地為 threat；敵方英雄靠近隊友或塔時，jungle 會前往支援。
## 2026-11-01 線 B：野怪 tick 結尾補送位置（E584）

- E580 延伸到 jungle camp NPC；rg04 tick 8400（entity 738）的不一致可以重現。
## 2026-11-01 線 B：replica 重跑 learn hook 不改冷卻（E582）

- 修正 E555 回歸 rg04 的 c19_surprise_raid 冷卻不一致；修正前的 live 建置可以重現（tick 960，entity 63）。
## 2026-11-01 線 B：小兵 tick 結尾補送位置（E580）

- 修正 E555 回歸 rg02／rg03／rg09 的小兵位置不一致；rg03 在修正前的 live 可以重現（tick 2640，entity 199）。
## 2026-11-01 線 B：replica 不再補等級 0 的 key（E579）

- 修正 E555 回歸 rg06／rg08 的 Hero 不一致。
## 2026-11-01 線 B：英雄技能格 add_ability（E578）

- C08 偷到的技能放進 F 格，沒有前搖。
## 2026-11-01 線 B：state blind（E577）

- 被吞的目標失去視野。
## 2026-11-01 線 B：selector segment（E576）

- C08 的鉤鏈可以選出線段上的單位。
## 2026-11-01 線 B：unit attr hero（E575）

- C06 的金錢會給單位背後的英雄。
## 2026-11-01 線 B：create_unit.overrides 收 armor（E573）

- B07 國崩隊的護甲隨等級覆寫。
## 2026-11-01 線 B：道具實例變數與道具移除自己（E571）

- C06 的陷阱道具可以帶著偷換時的傷害與原道具名稱。
## 2026-11-01 線 B：kit status_source（E570）

- C18 的印記篩選可以讀出施加者。
## 2026-11-01 線 B：施法失敗時 authority 送出冷卻修正（E567）

- 失敗的施法在 tick 結尾送出 CommittedCooldown 與 CommittedCharge，replica 預測的冷卻同 tick 撤回。
## 2026-11-01 線 B：道具 API 改用文件 id（E569）

- pick_item 的 keep 拿得到格子與擁有者。
## 2026-11-01 線 B：道具冷卻讀取與 PickOrder 匯出（E566）

- A 接 E561、C18 用。
## 2026-11-01 線 B：attack.effect_multiplier（E562）與 set_base_max_hp（E563）

- A13、B16 的最後兩項 host 能力；live 全部 1515 個 lib 測試通過。
## 2026-11-01 線 B：攻擊距離改成邊到邊（E555）

- 射程加雙方碰撞半徑，經同一個 attack_reach；quick 局 239 s、observer 0 不一致。
## 2026-11-01 線 B：kit 道具 give／pick／remove（E561）

- B07、C06、C18 的道具操作可接；charges、vars、背包尚未支援。
## 2026-11-01 線 B：kit add_ability／remove_ability（非英雄，E560）

- B16 忍犬可接；C08 英雄技能欄另案。
## 2026-11-01 線 B：dodge_projectiles.of（E557）

- 可替同隊單位（幻象、隊友）閃避投射物，B16、A13 需要。
## 2026-11-01 線 B：no_attack 召喚物生成不再除以零（E556）

- E546 後 C16 鬼影生成 panic，已修，C16 conformance 通過。
## 2026-11-01 線 B：ScriptErrorRow 改記 self_unit（E554）

- 狀態、被動、召喚物 trigger 的報錯改記持有者，不再一律記 caster（D 的建議）。
## 2026-11-01 線 B：in-process observer 的 bootstrap 補上 server 的 map、阻擋區與召喚師 metadata（E553）

- tick 15240 的 c23_malice_wall 冷卻不一致，原因是 observer 的 replica 沒有地形；不是遊戲本身的 bug。
## 2026-11-01 線 B：tick 結尾補發 outcome 以外的 hp 變化（E551）

- in-process observer 抓到的第一個不一致（小兵 hp 差 8.25）已修好。quick 局改到 tick 15240 才出現下一個不一致：英雄冷卻，另案追查。
## 2026-11-01 線 B：headless 內建 observer 比對（E545）

- `inprocess_observer`：projector、team replica、與 server 相同的 checkpoint 比對；moba_headless `--observer on|off`（預設 on），不一致時以 `observer_mismatch` 結束，report 頂層有 `observer`。
## 2026-11-01 線 B：body_valid 接受 no_attack 與近戰射程 0（E546）

- C16 鬼影、A21 鐵扇不再被生成檢查拒絕。
## 2026-11-01 線 B：replica 逐步收到 target state 與召喚物技能（E541）

- FactKind TargetState／UnitAbilities：projector 每步送出，消失時送空 payload；修好 demo10 的 observer-mismatch-after-rebase。
## 2026-11-01 線 B：dead_within 預設為引擎屍體時間（E539）

- `dead_in_circle` 的 within 改成選填；沒寫時用 `RetiredPositions::KEEP_SECONDS`（B23）。
## 2026-11-01 線 B：unit_attr team（E538）

- kit `team_id(u)`、`landmark_of(unit, kind)`：讓 `landmark(team_of(self), fort)` 可以產生（瑞龍院日秀、A21）。
## 2026-11-01 線 B：死亡單位的最後位置（E535）

- 戰鬥死亡（Death／remove_uids）在刪除前也記錄位置與隊伍；C16 的 on_death 讀得到位置。順手移除 E534 帶進 live 的診斷行。
## 2026-11-01 線 B：法球槽與 landmark（E534）

- kit `orb_slot_claim`／`orb_slot_release`／`orb_slot_free`（B15 烈焰箭）；ext `LANDMARK`、kit `landmark(team, kind)`（瑞龍院日秀）。
## 2026-10-31 線 B：selector include_dead（E532）

- ext `RETIRED_IN_RANGE`、kit `dead_in_circle`：找最近死亡單位的屍體（B23 生靈縛）。
## 2026-10-31 線 B：召喚物技能公開給 client（E531）

- `UnitAbilityState`（schema 0x464f471c）：召喚物的技能、等級與剩餘冷卻，看得到該單位的一方都看得到，給 UE 召喚物技能按鈕使用。
## 2026-10-31 線 B：召喚物 tag ward（E530）

- v3_summons 接受 tag ward（B17 死亡守衛得到 summon row）；host 的 `has_tag(u, ward)` 讀 `SummonedUnit.ward`。
## 2026-10-31 線 B：召喚物自己的技能與施法命令（E529）

- `unit_abilities`：非英雄單位的技能清單與冷卻；kit `grant_unit_ability`。
- proto OwnedSummonOrder／SummonCommandInput 加入 `ability`，operation 3 = 召喚物施法（A36 引爆）。
## 2026-10-31 線 B：kit chain 命中表（E528）

- kit `chain_token`／`chain_mark`／`chain_hit`／`chain_next`：每道彈跳各自的命中表（B28 鬼謀．蛇火）。
## 2026-10-31 線 B：基礎三圍、持續施法拒絕原因、移除單位位置、reveal 給敵隊（E523、E525、E526、E527）

- kit `modify_base_stat(to, Attr, amount)`：改英雄白字屬性（B11）。
- `ability_channel::start_refusal`：channel 結算被拒時記錄 target_dead／not_hostile／out_of_range 等原因。
- `RetiredPositions`：死亡後的 hook 讀得到單位最後的位置（C16、B23、A14、A28）。
- kit `reveal_teams(..., "enemy", ...)`：只給敵隊視野（B23、瑞龍院日秀）。
## 2026-10-31 線 B：tick 階段耗時、impulse、hook 錯誤紀錄（E513、E514、E517）

- `SimulationDriver::phase_report`／`last_step_phases`：step 各階段與各 system 的耗時。
- `impulse`：可疊加、每個物理幀衰減的速度衝量（B25）。
- ext `SCRIPT_ERROR` 與 `ScriptErrorLog`：生成碼 hook 的 Err 不再被丟掉。
## 2026-10-31 線 B：stat when 的 kit 介面（E508，kit）

- `apply_status_when`／`passive_stats_when`／`passive_marker_when`，stat row 帶 `When::{Always, Night, Day, Primary(Attr), Hero}`；`primary_is(u, attr)`。
## 2026-10-31 線 B：召喚物 no_attack（E511）

- unit_template `no_attack`：不自己攻擊、拒絕攻擊命令，仍可移動與控制。
## 2026-10-31 線 B：狀態事件可以花英雄的魔力（E506）

- 狀態事件的 adapter 沒有帳本時，花魔力改成相對魔力設定封包（同 E437）；orb 的每擊花費（c09w_orb）會實際扣掉。
## 2026-10-31 線 B：stat when 的時段列（E508，host）

- `__when_v1` 列：base／night／day，夜晚開始或結束時由 `sync_when_rows` 改寫頂層數值；英雄、主屬性條件由 kit 套上時判斷。
## 2026-10-31 線 B：持續施法技能的施法可以套狀態（E509）

- cast_settlement：帶 ScriptAbilityChannel 的施法像一般施法一樣放行狀態、傷害與移動；魔力與冷卻仍只限施法者；道具回復 channel 不變。
## 2026-10-31 線 B：移除觸發中的獨立狀態實例（E504）

- kit `remove_this_instance(from, status)`；實例變數以 `__sv:<status>#<n>:<var>` 為 key（產生器）。
## 2026-10-31 線 B：chance 的 PRD 模式（E505）

- kit `chance_prd(key, p, hero)`：C × N 遞增機率，失敗次數存在施法者的 unit var。
## 2026-10-31 線 B：召喚物攻擊傷害類型（E503）

- 召喚物 template `attack_damage_type`（physical／magical／pure），普攻依此帶物理、魔法或真實傷害。
## 2026-10-31 線 B：道具冷卻與不帶 duration 的夜晚（E501）

- kit `item_cooldown_start(unit, item, seconds)`（持有該道具的每一格冷卻設為 seconds）；`set_time_of_day(true, 0)` 夜晚持續到改回白天（最長一小時）。
## 2026-10-31 線 B：create_unit 的 owner 與 over_limit reject（E500）

- kit `create_unit_for`／`create_unit_controlled_for(owner, ..)`、`limit_summons_of(owner, template, limit, reject)`：reject 讓超出上限的新召喚物立刻離開。
## 2026-10-31 線 B：召喚物 template 回血與負回血（E499）

- regen_tick 處理召喚物（template hp_regen 從現在起生效）；負的回血是持續損血，召喚物減到 0 就死亡；驗證範圍 -10000..10000。
## 2026-10-31 線 B：ability_in_slot 與技能自己的冷卻（E497）

- kit `ability_in_slot`、`ability_is_passive`／`ability_is_toggle`、`cooldown_start_own`；ext `ABILITY_IN_SLOT`、ability_attr `cooldown`／`is_passive`／`is_toggle`。
## 2026-10-31 線 B：status_trigger:on_attack_miss（E496）

- 狀態事件 ATTACK_MISS（20，mask `ON_ATTACK_MISS = 1 << 17`）：攻擊者的攻擊落空，damage_kind 0 失手、1 閃避。
## 2026-10-31 線 B：issue_order.queue（E495）

- kit `order_attack_queued(unit, target)`：英雄把攻擊排在目前與已排的命令之後；閒置的召喚物直接攻擊，有命令的召喚物忽略。
## 2026-10-31 線 B：knockback 的 stop_on_contact 與 on_end（E494）

- kit `knockback_ended(.., contact_radius: Option, on_end: Option<(ability, step, captures)>)`：撞到前方單位就停；結束時在施法者身上排程 on_end，附上落點。
## 2026-10-31 線 B：issue_order follow（E489）

- kit `order_follow(unit, target)`：召喚物持續跟隨目標（原作 MoveToNPC），直到新命令或目標死亡；英雄不接受。
## 2026-10-31 線 B：modify_attack 的 cannot_miss 與 is_orb（E488）

- kit `modify_attack(attacker, crit_multiplier: Option, cannot_miss, is_orb)`：必中的普攻發出時不擲失手、抵達時不擲閃避；is_orb 記在攻擊紀錄。
## 2026-10-31 線 B：投射物形式的 action:attack（E486）

- `cx.perform_attack(.., instant=false, ..)` 發出攻擊投射物：發出時觸發 on_attack_launch，抵達時判定閃避並觸發 on_attack_hit；`cannot_miss` 抵達時不擲閃避，`use_orb` 在發出時付費。必須帶 trigger_effects。
## 2026-10-31 線 B：on_damage_pre 也帶 is_attack（E479）

- `rules::damage::is_attack` 供 handle_damage 與 on_deal_damage_pre／on_take_damage_pre 共用；pre 的 damage_kind 帶 ATTACK（0x40）。
## 2026-10-31 線 B：event.damage.raw 與 on_heal_received（E478）

- 傷害事件可讀減免前原始傷害（kit `event_damage_raw()`）；新增狀態事件 HEAL_RECEIVED（19，mask `ON_HEAL_RECEIVED = 1 << 16`），帶實際回復量。
## 2026-10-31 線 B：event.damage.is_attack（E475）

- 傷害事件 damage_kind 新增 ATTACK（0x40）：近戰普攻（緊接 InstantAttack 的封包）與投射物普攻；script-abi `StatusEvent::is_attack()`。
## 2026-10-31 線 B：bot 以樹為目標的意圖（E473）

- `nearest_tree { enemy_radius }`：施放在施法距離內最近的立著的樹；B22 兩招可由 hint 接上。
## 2026-10-31 線 B：bot 依 requires_status 決定是否施放（E472）

- AbilityConst `requires_status`（v3 requires.has_status）：bot 自己英雄沒有該狀態就不施放；template 由 A 輸出。
## 2026-10-31 線 B：小兵不再倒退走回已經過的 waypoint（E469）

- static_advance_route 恢復路線前先跳過已越過的 waypoint；轉角的窗口假違規由 E 的 probe 改為以最近一個 tick 的位移比對。
## 2026-10-31 線 B：on_order_targeted 派送（E465）

- status_event ORDER_TARGETED（1<<15）：被攻擊或施法指令指定時觸發，帶 issuer 與指令技能；event ability 新增 cast_range。
## 2026-10-31 線 B：status.forced_move（E464）

- ability_kit `force_move(to, status, at, duration)`：英雄持有者被命令走向目的地並鎖住指令，隨狀態移除；creep／召喚物尚未支援。
## 2026-10-31 線 B：獨立實例的緩速（E463）

- ability_kit `apply_status_instance_slowed`：每個實例自己的 `#<n>:slow` 列；remove_status 一併移除狀態的緩速列。
## 2026-10-31 線 B：refund 冷卻（E455）

- ext `REFUND("cooldown")`／ability_kit `refund_cooldown()`：這次施法不啟動自己的冷卻。給 a33_deepen_wounds、b16_beast_union。
## 2026-10-31 線 B：build 鎖改為 FIFO 排隊（E462）

- 等待者依 ticket 先來先得，已結束的 ticket 會被清除；先前一個 land 輪詢 85 分鐘都輸給後來的建置。
## 2026-10-31 線 B：set_time_of_day（E453）

- ability_kit `set_time_of_day(night, duration)`：一次性世界封包，開始暫時夜晚或結束夜晚；replica 採用公開的夜晚剩餘時間。
## 2026-10-31 線 B：統計開關不影響模擬（E458）

- damage tag 不占 fact 序號，也不計入召喚交易的 512 上限；回歸測試要求統計開和關時的結算、digest 與 fact 排序鍵相同。
## 2026-10-31 線 B：bot 不對 authority 會拒絕的目標施放單位技能（E460）

- 新的公開目標狀態元件（魔免／不可選取／無敵）；bot 的單位技能排除敵方魔免（除非穿透）、不可選取，hero-only 技能只選英雄。
## 2026-10-31 線 B：event.damage.lethal（E452）

- damage 事件的 `damage_kind` 新增旗標 `StatusEvent::LETHAL = 0x20`（打死目標的那一下）。給 b26_kozuke_valor。
## 2026-10-31 線 B：status 的 on_mana_spent（E449）

- status_event `MANA_SPENT = 17`（`ON_MANA_SPENT = 1 << 14`），amount 是花掉的法力。給 a29_withering_aura。
## 2026-10-31 線 B：unit_attr is_neutral（E447）

- ext UNIT_ATTR 新增 `is_neutral`（野怪與非戰鬥中立）。給 b12_reality_slide。
## 2026-10-31 線 B：狀態的 immune_to（E445）

- catalog 狀態的 `immune_to`（`tag:<tag>`／狀態 id／v3 state）：ability_kit 套用狀態前問 host（ext STATUS_IMMUNE），被拒時整個狀態不套。給 b22_purify。
## 2026-10-31 線 B：召喚交易放行對本次召喚物的移除（E444）

- 召喚交易放行 target 是本次召喚物的 ScriptRemoveBuff（replace 狀態先移除再套用）。給 b33_spider_attack。
## 2026-10-31 線 B：approach_enemy_point 的 reach_key（E438）

- bot intent approach_enemy_point 可選填 `reach_key`（每一級的 extras），給沒有施法距離的純位移 point 技能（b13_shukuchi）。
## 2026-10-31 線 B：召喚交易放行一般狀態與追蹤標記（E439）

- 召喚交易中，對施法者以外單位的一般 catalog 狀態（含 state buff、`__ctl` 列）和 ScriptDamageTag 可以出現在任何位置。給 b24_earth_prison。
## 2026-10-31 線 B：hook 裡的英雄 restore_mana（E437）

- 沒有施法帳本時，英雄的 restore_mana 改送相對 mana set，由 host 序列結算並截在上限。給 b32_divine_formation 等 status 事件。
## 2026-10-31 線 B：bot 不施放被停用的技能（E433）

- bot 選技能前去掉擁有者以 `set_ability_active(false)` 停用的技能（a05_counter_stance 重新啟用前）。
## 2026-10-31 線 B：批次期間推進的 outcome 不再被清掉（E431）

- `process_outcomes` 結尾保留結算期間推進 `Vec<Outcome>` 的效果（傷害 hook、summon limit 的移除），由下一批結算。修 a05 sakai 不死。
## 2026-10-31 線 B：建築召喚物（E428）

- unit_template `building`（immobile）：authority 生成時加 `IsBuilding`，replica 依模板推得同樣結果。給 b22、b24。
## 2026-10-31 線 B：status 的 on_moved（E424）

- status_event `MOVED = 16`（`ON_MOVED = 1 << 13`），amount 是自上次以來移動的距離。給 a03、b23、c12。
## 2026-10-31 線 B：擋路的召喚物（E426）

- unit_template `blocks_pathing`（immobile、collision_radius 為半邊長）：存活時是公開的 `BlockedRegions` 正方形，以 pre-step HUD fact 揭露給 replica。給 b22、b24。
## 2026-10-31 線 B：status_resistance_pct（E423）

- 新增 StatKey::StatusResistance（"status_resistance"），vocab 對應 `status_resistance_pct`。heal_reduction_pct 由產生器輸出為 heal_received_multiplier。
## 2026-10-31 線 B：damage hook 的效果與 edit 一起成立（E421）

- 效果被拒時，edit 也不套用；log 寫出被拒的 outcome 種類。A05 不再無限取消致命傷。
## 2026-10-31 線 B：per-owner 召喚上限封包（E418）、不需目標的召喚的 bot 施放（E419）

- `__summon_limit {template, limit}`：kit `limit_summons`，保留最新的 limit 個召喚物（a20、a36、b07）。
- SummonNearEnemy 接受 target none 的召喚（c02_phantom_move、b18_earth_claw）。
## 2026-10-31 線 B：可以移動的 dummy（E417）

- dummy 可以帶 move_speed，由腳本命令移動（E412）。仍不能有攻擊、碰撞或 follow。
## 2026-10-31 線 B：召喚施法可以先對敵方單位套狀態（E416）

- cast_settlement 允許召喚施法在 spawn 之前或之間對其他隊的單位 AddBuff 或造成傷害（位置規劃只看同隊佔位）。b11_crow_raid 不再被 SettlementRefused。
## 2026-10-31 線 B：光環 clock 在安靜的 tick 照常前進（E413）、hero-only 目標由 host 檢查（E414）

- `dispatch_scripts` 的提早 return 改為計入光環發射器與道具帳本；B12、B05 的光環會持續 pulse。
- 新增內容旗標 `targets_heroes_only`，host 的共用施放准入會拒絕非英雄目標，pulse channel 也包括在內（c04_witch_dance）。
## 2026-10-31 線 B：issue_order 對召喚物、分身、dummy 生效（E412）

- 非英雄單位的 stop／hold／move／attack_move／attack 由 `summon_order` 處理。attack 寫入 `summon_target`，並以 `OrderedAttack` 追到射程內。
- 解除工作線 A 24 招技能的阻擋。
## 2026-10-31 線 B：range 0 直線技能的 bot 施放（E410）

- EnemyLine 遇到 range 0 的直線，改用 `distance` extra 當長度（`line_reach`）。給 a12_mystic_arrow 這類不限距離的貫穿箭。
## 2026-10-31 線 B：換技能的那個 tick，replica 的能力等級（E407）

- replica 套能力等級前，先套同一 tick 的槽位 fact，讓被換出的技能保留自己的等級。修正 split396 run2 c14 龍形期間 `c14_fire_breath` 4 對 2 的不一致。
## 2026-10-31 線 B：chase_target 召喚物 AI 與會移動的 dummy（E406）

- unit_template 新增 `ai = "chase_target"` 與 `chase` 表；有 chase 表的 dummy 可以移動。
- 新模組 `summon_chase`：權威端每 tick 依資料追逐、觸發、返回、遊蕩、瞬移回錨點；碰到目標時 reach_ability 的 status hook 收到 `CHASE_REACH`（15）。
- 給 A29T 兀鷹、B10W 亡靈、C16R 行空魂（工作線 A）。
## 2026-10-31 線 B：以樹木為目標的施放與單棵樹操作（E403）

- 內容新增 `targets_tree`。施放時目標點對齊到立著的樹的中心（`tree_cut::standing_tree_near`），找不到樹就以 INVALID_TARGET 拒絕。
- kit：`destroy_tree(at)`、`tree_alive(at)`（ext op 15）、`regrow_trees()`。
- 讓 B22 太原雪齋的樹木技能可以接上（工作線 A）。
## 2026-10-31 線 B：自己隊伍的冷卻也由權威揭露，敵方英雄的技能槽位揭露（E401）

- CommittedCooldown／CommittedCharge 送給所有看得到這個英雄的隊伍，包括自己的隊伍。修正瞬雷閃被只在權威端可見的原因打斷時，replica 冷卻不一致的問題。
- 新增 CommittedAbilitySlots（43）：揭露每個槽位的 AbilityId，replica 跟著權威端的 swap_abilities 更新。修正齋藤義龍龍化槽位不一致的問題。
- 起因：e187 split396 在 3:06 出現 observer mismatch。
## 2026-10-31 線 B：headless 統計按輸入當下的槽位技能計數（E400）

- moba_headless 的 HeroStats 以「輸入當下槽位上的技能」計數，報表列出所有曾經放在槽位上的技能（包括被 swap 換掉的）。
- 修正 c14_fire_breath_dragon 被誤報成 154 次輸入、0 次接受的問題（局末在龍化中的局）。
## 2026-10-31 線 B：bot 範圍技把冷卻留給英雄（E398）

- SelfArea、EnemyPoint、LeapEnemyPoint：範圍內有敵方英雄時照 min_targets；只有小兵時要至少 3 隻，而且 1200 內沒有敵方英雄。打野角色照舊。
- 修正德川家康 a01_thunder_blade 這類技能一看到小兵就放掉的問題（e187 M6 批次）。
- 測試：omoba-core lib 1455 個全部通過。
## 2026-10-31 線 B：飛行（state flying 與召喚物模板 flying，E397）

- vocab 新增 `flying`。飛行單位的移動與路徑規劃不受地形與樹阻擋（`rules::world::movement_regions`），視野越過地形；`flying_for_pathing` 只影響移動。
- SummonStats 新增 `flying`（summons.lua 的 `flying = true`），生成時掛上整段壽命的 `flying` 狀態。
- 測試：`a_flyer_moves_and_sees_over_terrain`，以及飛行召喚物穿牆的測試。
## 2026-10-31 線 B：吸收盾的 on_absorb／on_broken 事件（E393）

- status_event 新增 `ABSORB`（13）與 `BROKEN`（14），遮罩是 `ON_ABSORB`（2048）與 `ON_BROKEN`（4096）。
- absorb.rs 為監聽中的狀態記下每次吸收：吸收量、傷害來源、是否用完。dispatch 依序送出 ABSORB 和 BROKEN，再送該列的結束事件。
- 測試：`a_listening_status_hears_each_absorb_and_its_breaking`。omoba-core lib 1453 個全部通過。
## 2026-10-31 線 B：狀態 revealed 與 provides_vision 的 host 落點（E392）

- vocab 新增 `revealed`、`provides_vision` 狀態 buff。
- revealed：其他隊看到的隱形等級是 0（`BuffStore::visible_stealth_level`）。provides_vision：其他隊在持有者位置有半徑 1 的視野，隔著迷霧也看得到，隱形時看不到。
- Wave B committed view 與 `item_entity_visible_to_team` 規則一致，由同一個測試對照。
- 測試：`revealed_and_provided_vision_show_the_carrier_to_the_other_team`。
## 2026-10-31 線 B：召喚交易允許施法者自己的狀態、指令與位移（E395）

- cast_settlement：帶 spawn 的施放允許施法者自己的 AddBuff 與 ScriptSetPos 出現在 spawn 前、中、後；所有 spawn 都會先提交。施法者的傷害與治療、其他單位的位移仍然拒絕。
- 讓 c02_phantom_move、a27_unstoppable_advance 等幻象技（工作線 A 的 create_illusion）可以施放。
- 測試：omoba-core lib 1453 個全部通過。
## 2026-10-31 線 B：非英雄單位的狀態圖示、排程效果取最近 tick、任意距離大招的 bot 意圖（E384、E385、E387）

- E384：buff_visual_state 圖示元件改為對所有會戰鬥的單位揭露（召喚物、小兵、中立），敵隊只看到 reveal = public 的圖示。修正 a33w_skeleton_decay 兩隊都看不到圖示的問題。
- E385：scheduled_effect::due 改為取最近的 tick（剩餘不到半個 dt 就算到期）。0.99 s 間隔在 1 s 狀態內，於 60 Hz 第 59 tick 觸發，修正 a19w_burn／a29e_grip／b33e_web 一次都沒打到的問題。
- E387：bot 執行端新增 `GlobalEnemyPoint`（瞬雷閃）與 `AllyEngage`（最期一生）。bot_auto_policies 支援這兩個 kind，引導技只排除 recovery 引導。推導端由線 A 在 v3_bot.lua 負責。
- 測試：omoba-core lib 1450 個全部通過；base_content `v3_conformance::a33` 通過；新增測試 `a_delay_between_ticks_comes_due_in_the_nearest_tick`、`any_distance_ultimates_aim_at_disclosed_heroes_e387`。
## 2026-10-31 線 B：英雄死亡後，hero 範圍的狀態變數仍留在屍體上可讀（E380）

- `unit_var::retire`：英雄死亡時清掉屍體上的其他列，hero 變數保留到屍體被移除；同時照舊存進 slot，供復活時使用。
- 修正 b13_hypnosis 施法者死亡時把目標叫醒的問題：死亡後才送到的受傷事件讀到 `b13e_wake_armed` 的初始值 true。
- 測試：`a_dying_hero_keeps_its_hero_variables_readable_until_the_body_goes`。
## 2026-10-30 線 B：v3 主機能力：event.point、has_tag summon／neutral、end_channel、not_on_minimap

線 A 涵蓋率缺口的 1、2、3、5。
- **event.point（缺口 2）**：新增 `ext::event_ability_attr::POINT`，回傳 on_ability_executed 的施放點。
  - 點目標技能：施放點（游標位置）。
  - 單位目標技能：生效時目標的位置。
  - 無目標技能與道具：施法者的位置。
  - 不在 on_ability_executed 裡時回傳 None。
  - dispatch 在事件被消耗之前記下位置，`status_executed` 改為帶位置。kit 新增 `event_ability_point()`。
  - 用到的技能：a10_slaughter_array、a19_fire_echo。
- **has_tag summon／neutral（缺口 3）**：`unit_attr` 新增兩個 tag。
  - `tag:summon`：有召喚者的單位（含幻象），或召喚物模板。
  - `tag:neutral`：野怪，也就是 faction HostileNeutral。
  - count_in_radius 由線 A 用 units_in_range 加類別過濾來做。
- **end_channel（缺口 1）**：新增 ext `END_CHANNEL (Unit u)`，產生 `Outcome::ScriptEndChannel`。結算時 `ability_channel::cancel` 會把 u 正在引導的技能當成被打斷結束，所以 on_channel_end 收到 interrupted。kit 新增 `end_channel(unit)`。用到的有 b09e_pulse 等 3 招。
- **not_on_minimap（缺口 5）**：v3 狀態 `not_on_minimap` 落到同名的狀態 buff，只影響呈現，跟 no_healthbar 一樣照一般揭露送到前端。dummy 單位的 STATES 也加上它。前端畫小地圖時要略過帶這個狀態的單位（交給線 C）。
- 測試：
  - `an_executed_ability_carries_...`：補點目標施放、無目標施放、ext 讀取 point。
  - `ext_reads_unit_ability_and_game_attributes`：補 summon 與 neutral。
  - `control_silence_movement_death_phase_and_owner_end_without_a_ghost_pulse`：新增第 8 種，script end_channel 會產生一個 interrupted end。
  - vocab：not_on_minimap。
## 2026-10-30 線 B：幻象 v2：copy.abilities／mana／statuses 選項，以及「看起來是哪個英雄」的讀取

- `illusion::Copy` 取代原本的 `hp, statuses: bool, outgoing, incoming` 參數。kit 的 `create_illusion(of, at, lifetime, control, &Copy)` 同步改。原作 CreateIllusions／CreateMirror 的複製選項：
  - `abilities: Some(except_abilities)`：
    - 複製本體已學的等級（存在 STATE payload 的 `abilities`）。幻象的腳本以 `ABILITY_LEVEL` 讀到的就是這個等級（`illusion::ability_level`）。
    - 一併複製已學被動的列，並把列裡事件的來源改成幻象。
    - except_abilities 列出的技能不複製。
  - `mana: Some(x)`：幻象帶一個 UnitMana。容量取本體的，目前值為 x。回魔率是本體的自然回魔率：英雄用 MOBA 常數，召喚物用它自己的；加成會跟著複製的列過來。
  - `statuses: Some(StatusCopy { tags, except, original_duration, illusion_caster })`：
    - 只複製帶任一 tag 的狀態；tags 為空時全部複製。`status_except` 列出的不複製。
    - `status_duration = original`：用狀態的完整時長。kit 在每個狀態的 payload 記錄 `status_duration_raw`。
    - `status_caster = illusion`：施加者改成幻象，包括 per-source key 的 `{caster}`、`source_entity_id/gen` 與事件的來源。
    - 持有共用控制的狀態會連同它的 `__ctl` 列與控制一起複製。控制本身不會單獨被複製。
- 新增 `unit_attr::LOOK`（`Str`）：英雄回傳自己的 id，幻象回傳它複製的單位，其他單位回傳 None。kit 的 Heroes 選取可以據此把英雄幻象算進去（Dota HERO 類型、v3 include_illusions）。
- dispel.rs 提供這次用到的公開讀取（上一項一起 land）。attribute_replica_tests 順便移除一個未使用的 import。
- 測試：
  - `an_illusion_copies_abilities_mana_and_the_chosen_statuses_as_the_original_does`：涵蓋等級、except_abilities、被動來源、per-source key 換施加者、原始時長、控制列、status_except 與 tag 篩選、法力、不複製時的情況。
  - 原有幻象測試改用新的 payload。
  - adapter：`look` 與幻象讀技能等級。
## 2026-10-30 線 B：serial settlement 拒絕施法交易時留下原因；召喚交易允許施法者自己的排程列（E373）

- `cast_settlement::admission` 會回傳拒絕原因。pre_admit 拒絕時，寫一列 trace `CastTraceResult::SettlementRefused(reason)`。
- 召喚交易允許施法者自己的排程列接在最後一個 spawn 之後：scheduled、delayed_effect、unit_var、ability_projectile 的發射列。b13_storm（create_unit 之後接 repeat）因此可以結算。
- 測試：`summon_casts_admit_...` 補上排程列可以接在後面、不能放在 spawn 之前，以及 stat 列的拒絕原因是 `AddBuff`。
## 2026-10-30 線 B：共用控制在一份來源列離開後，縮成剩下來源列中最長的剩餘時間

- 線 A 回報：共用的 state key（例如 stun）在 BuffStore 取各次施加的最大剩餘時間。假設實例 1 剩 5 秒、實例 2 剩 2 秒，移除實例 1 之後，stun 仍然剩 5 秒。原作每個 modifier 各自帶自己的狀態，剩下的那個 modifier 結束時狀態就該結束。
- 修正：`follow_controls` 在有來源列離開、控制仍被其他列持有時，把控制的剩餘時間縮成這些列中最長的剩餘時間。新增 `BuffStore::shorten`，只在剩餘時間比上限長時才縮短。
- 測試：在獨立實例的移除測試中，實例 1 持有 disarm 5 秒、實例 2 持有 3 秒。移除實例 1 後，disarm 剩 3 秒。
## 2026-10-30 線 B：敵方英雄的衍生屬性改由權威端揭露（E374）

- 新增 `FactKind::CommittedAttributes`／`ObservableFact::CommittedAttributes`：力量、敏捷、智力總值與 attribute_hp。權威端在 post-step 對看得到該英雄的隊伍送出（HERO_ABILITY policy）。
- `Hero::attribute_totals` 記錄揭露來源的總值（本身屬性加道具）。權威端與己方 replica 在 settle 時寫入；他隊的 replica 由 fact 寫入。
- replica 的 settle_hero_attributes 跳過沒有收到 inventory 的英雄，直接採用揭露值，不自己推導。道具清單仍然只給擁有者的隊伍。
- 測試：attribute_replica_tests 讓敵方英雄在旁邊看著購買，兩隊每個 tick 的 hash 一致，敵方屬性等於權威端；拿掉 fact 時會失敗。
## 2026-10-30 線 B：獨立堆疊狀態的控制來源列各自一份（`__ctl:<status id>#n`）

- v3 `stacking = "independent"` 搭配 states 的狀態（C22 等 4 招與 1 件道具），原本所有實例共用一個 `__ctl:<id>`。後套用的實例會覆寫前一份的剩餘時間。
- 改成每個實例各一份 `__ctl:<status id>#n`，由線 A 的 kit 改名。dispel.rs 這邊把這種列讀成它的狀態：
  - `source_row` 與 `tags` 先剝掉 `#n`，所以驅散類別、正負面判斷與 status tag 都照狀態本身判斷。
  - `remove_status_with` 移除某個實例（`<runtime key>#n`）時，只帶走同號的那份列。共用的控制（stun／disarm…）要等最後一份來源列離開才移除。
- 測試：
  - 驅散：basic 驅散只移除 basic 實例的列；strong 實例還在時，共用的 stun 保留。
  - 移除：移除第 1 個實例後，第 2 個實例的列和 disarm 還在；第 2 個也移除後，disarm 才消失。
- 同一個檔案順便提供幻象複製（下一項）要用的公開讀取：`control_states`、`Registry::statuses_of`／`status_tags`／`recast_key`（per-source key 換施加者）。
## 2026-10-30 線 B：英雄技能列允許空欄（原作英雄有 F 沒有 D）

- 英雄的 `abilities` 可以用空字串 `""` 表示空欄，後面的欄位因此留在原位（Q W E R D F = 0..5）。例如 A32 瀧川一益只有 F，寫成 `{q, w, e, r, "", f}`。
  - 空欄沒有技能，出生等級必須是 0。
  - 列尾不可以是空欄。
  - 驗證位置：`omoba_content_model::validate_moba_loadout` 與 `ContentCatalog::validate`，由 `EMPTY_ABILITY_SLOT`／`is_empty_ability_slot` 判斷。
- 產生的程式碼（build.rs `hero_abilities`）與 dev 熱載入（runtime_content）都把空欄寫成 `AbilityId(0)`。技能 id 從 1 開始，所以 0 不會撞到真的技能。
- 執行期只有幾個地方需要修：
  - 出生配點 `apply_moba_birth_loadout`：跳過空欄；空欄給等級就拒絕。
  - replica 的技能等級 baseline（filtered_specs）：空欄的等級一律是 0，不寫入 ability_levels。
  - `gen_hero_registry.lua`：空欄不註冊。
  - HUD ping（`owned_ability`）：空欄回傳 None。
  - omb 舊路徑 `upgrade_skill`：空欄不扣技能點。
- 施放、升級、自動學技能、bot 出招與冷卻本來就把 "" 當成沒有技能（`ABILITY_NOT_BOUND`），這次稽核過，不需要改。
- `heroes.lua` 的 `abilities_by_slot` 遇到「有 F 沒有 D」時，會補上 "" 並給 0 等。
- 測試：
  - content-model `an_empty_ability_slot_keeps_the_next_slot_in_place`
  - omoba-core `moba_match::birth_loadout_tests::an_empty_slot_is_skipped_by_the_birth_loadout`
## 2026-10-30 線 B：傷害旗標 no_source_bonuses（原作用 dummy 造成的傷害）

- 新增 `DamageProfile::NO_SOURCE_BONUSES`（1<<13，加入 FLAG_BITS，和 SPELL 一起剝掉）。原作有些技能改由 dummy 造成傷害，所以來源身上的加成都不會套用。
- 帶這個旗標的封包在減免前跳過四項：
  - 來源的法術增幅
  - 來源的 outgoing_damage（DamageOutgoingPercentage）
  - 來源的 on_deal_damage_pre status
  - 幻象來源的 outgoing 倍率
- 目標端的效果照常：on_take_damage_pre、incoming、護甲與魔抗。擊殺仍歸來源（credit 不變）。
- 用到的技能：a11_vortex、c08_blood_hunt（線 A 的涵蓋率缺口 4）。
- 測試：`flags_are_stripped_after_the_events_and_types_survive` 加上旗標的情境：來源有 +50% outgoing 與 SPELL 時，傷害仍維持原值，credit 仍是來源。
## 2026-10-30 線 B：observer 不一致時在 log 印出 replica 端英雄的推導輸入；attribute_hp 重現測試改用三路地圖與 secure allowlist

- E353 修正後，工作線 C 的 1+9 demo 仍然出現 attribute_hp mismatch，replica 少了道具被動的力量。可是同樣情境的重現測試，在單路與三路快速地圖、預設與 secure allowlist 下都通過。
- 為了找出原因，observer 在 mismatch 時會印出 replica 端每位英雄的 level、strength、attribute_hp、裝備、registry 認得的裝備數、`__item_passives` 與所有 BuffStore key，可以跟 server 端的 `authority_inputs` 對照。
- `a_replica_settles_the_attribute_hp_of_a_bought_strength_item_like_the_authority` 改用 three_lane_quick_training 與 secure replica allowlist，條件和 observer 相同。

## 2026-10-30 線 B：召喚物的魔力（unit mana）：模板 mana／mana_regen、回魔、燒魔、吸魔、回復、設定、讀取、施放耗魔、replica 揭露

- 召喚物模板新增 `mana`（出生滿魔）與 `mana_regen`（每秒）。驗證：mana 0..=100000、mana_regen 0..=1000，有 regen 時必須有 mana。新增元件 `unit_mana::UnitMana { pool, regen }`。
- 所有讀寫單位魔力的路徑都改走 `unit_mana::pool`／`with_pool_mut`（英雄用 `Hero::mana_pool`，其他單位用 UnitMana）：燒魔與設定魔力（mana_burn）、吸魔（mana_drain）、範圍回復（ally_area_restore）、ScriptSetMana 結算。腳本讀到的 `current_mana`、`max_mana` 也包含召喚物。
- 腳本對召喚物的耗魔與回魔（spend_mana／restore_mana）：hook 內立即看得到自己的變動，以新的 `Outcome::ScriptUnitManaDelta` 依序結算，同一 tick 的多個 hook 會累加，不會互相覆蓋。沒有魔力的單位無法支付。
- 權威端回魔：`unit_mana::regenerate` 跟英雄共用 `rules::regen::mana_per_second`，自身回魔加上回魔 buff（例如 B07 的友方回魔光環），只在 mana_enabled 的對局執行。
- 揭露：UnitMana 以 JSON 元件 `0x464f471a` 揭露，並加入 secure replica allowlist。權威端每個 tick 對每隻有魔力的召喚物送出 CommittedMana，replica 收到後寫入這個元件，跟英雄的魔力用同一套機制。
- 測試：`a_summon_holds_template_mana_that_regenerates_and_takes_deltas_and_sets`、`a_summon_spends_and_restores_its_own_mana_as_settled_deltas`、template-ids 驗證；omoba-core lib 1446 項、template-ids 112 項通過。目前還沒有模板實際帶 mana，A 加上之後再補一個 replica 逐 tick 比對的對局測試。

## 2026-10-30 線 B：召喚物模板 turn_rate（照原作 MovementTurnRate），攻擊彈道速度用模板值

- 召喚物模板新增 `turn_rate`，照原作的 MovementTurnRate（每 0.03 秒轉幾弧度）。`SummonStats.turn_speed` = turn_rate / 0.03 rad/s，0 沿用引擎預設的 π/2 rad/s，驗證範圍 0..=10。召喚物出生時掛上 `TurnSpeed`，移動時依此轉向。
- 召喚物的 `TAttack` 彈道速度改用模板的 `projectile_speed`（先前固定 900）。
- 測試：template-ids 112 項（含 turn_speed 換算與驗證）、omoba-core lib 1444 項（`summon_settlement_commits_once...` 檢查 TurnSpeed 與彈道速度）。

## 2026-10-30 線 B：item passives 改在 tick 開頭結算，replica 與權威端的 attribute_hp 一致（E353）

- 工作線 C 的 1+9 demo 兩隊都出現 `attribute_hp` mismatch，權威端多一件道具的力量 HP。原因是權威端在 shop 系統購買後，同一 tick 就結算 item passives，而 replica 要到 step 之後才收到新的 Inventory。
- `game_processor::settle_inventory_modifiers`（item passives、item auras）改在 tick 開頭執行：權威端在 `begin_moba_match_tick`，replica 在 phases 之前。購買的效果從下一個 tick 開始，兩邊一致。
- 新增重現測試 `a_replica_settles_the_attribute_hp_of_a_bought_strength_item_like_the_authority`（兩隊 replica 逐 tick 比對 hash）；omoba-core lib 全部 1444 通過；base_content 的 shop／item／attribute／passive 64 項通過。

## 2026-10-30 線 B：英雄技能欄 5 → 6（F 欄，v3 slot_index 6）

- `HERO_ABILITY_SLOTS` 改為 6（content model、template-ids，build.rs 斷言同步）。`MobaLoadout.ranks` 接受 4 到 6 項，沒寫到的欄位出生時未學。
- 權威端與 replica 的施放、升級、冷卻、charge 上限沿用共用常數。`CommittedAbilityRanks` 接受 16、20、24 bytes。法力 HUD metric 新增 slot 5 的 `MMC5`／`MMR5`，ordinal 區塊 30000+（D 仍是 20000+），沒有第 6 技能的英雄不會送。
- heroes.lua 的 authored 合併支援第 6 欄，ranks 依欄位數補 0，不留空洞。package_v2 接受 4 到 6 個 ranks 與 action `extra2`（第 6 欄）。
- bridge（ABI 41 不變）：`OM_ABILITY_SLOT_COUNT` 維持 5，斷言暫時改為 `<=`，HUD 只填前 5 欄。ABI 升版、UE 技能列的第 6 格（預設 F）、header、autopilot 由工作線 C 接手，屆時把斷言改回 `==`。
- 測試：content model 全部、omoba-core lib 全部（1442）、client-runtime lib（168）、template-ids（112）、base_content 的 loadout／extra_action／birth／upgrade（15）、bridge lib（155）。bridge 的 runtime_driver_smoke 因 staged base_content.dll 與內容不一致而失敗，需重建 DLL，與這項改動無關。

## 2026-10-30 線 B：point 引導 range 0 不限射程（staging 與 start 共用）；釋放時被拒的施放寫入 CastTrace（E350）

- `ability_channel::within_range` 讓 `stage_ability_channel` 和 `can_start` 共用同一條射程規則：range 0 不限射程。修正 C05 c05_flash_thunder 釋放時被判 OUT_OF_RANGE 的問題。
- 釋放時被拒絕的施放（reject_cast! 與腳本回報失敗）現在會寫一列 CastTrace：`Rejected(code)`，腳本錯誤時是 `ScriptError`。owner 的指令結果不變。
- 測試：`a_point_channel_of_range_zero_stages_at_any_distance`、`a_refused_windup_release_leaves_a_rejected_trace_row`。

## 2026-10-30 線 B：scheduled_effect 週期修正為完整 tick 數（E349）

- `scheduled_effect::due` 的到期判定改為 `remaining <= GRACE`，不再預扣 dt。原因是 script dispatch 在 buff_tick 之後執行。修正後 0.25 s 的 periodic／repeat 在 60 Hz 下每 15 tick 觸發一次，在 on_scheduled 裡重排也一樣（之前是 14 tick）。
- 新增測試 `a_row_rescheduled_in_the_dispatch_keeps_its_period`（60／120 Hz）；`rows_come_due_once_in_canonical_order` 改成實際的 tick 順序。omoba-core lib 全部 1440 通過。

## 2026-10-30 線 B：前搖中死亡的 CastTrace 原因改記 dead，不再記成 invalid（E348）

- 一致性線回報：施法者在前搖中死亡時，CastTrace 記的是 `Interrupted("invalid")`。原因是投影前的 `synchronize_preparation` 比 `advance` 先發現死亡，而它把所有規則中斷都歸成 invalid。
- 修正：把中斷原因的判定抽成 `interrupt_reason`，`advance` 和 `synchronize_preparation` 共用同一套原因與順序（dead、silenced、moved、recall、rank、target_lost）。非 Playing 階段記 `phase`，`invalid` 只留給 replica 無法對上的 view。
- 測試：`public_preparation_settles_late_control_movement_rank_and_death_before_projection` 改為逐一斷言原因碼。

## 2026-10-30 線 B：狀態的 on_ability_executed 帶出施放的技能（id、cast_point、is_toggle）

- dispatch 的 ABILITY_EXECUTED 清單改成記下 (施放者, 技能)：施法成功時是結算技能 id，使用道具時是 `item:<道具 id>`。呼叫狀態 hook 時把對應技能放進 adapter 的 `event_ability`。
- 新增 ext op `EVENT_ABILITY_ATTR = 13`，屬性有 `id`、`cast_point` 和 `is_toggle`。`cast_point` 取施放者目前等級的 `cast_time`（沒學過的技能讀 1 級；道具為 0）。不在這類事件裡時回傳 `None`。
- ability_kit 新增 `event_ability_cast_point()`、`event_ability_is_toggle()`。
- 測試：`an_executed_ability_carries_its_id_the_cast_point_at_the_casters_rank_and_whether_it_toggles`；omoba-core lib 全部 1436 通過。

## 2026-10-30 線 B：召喚物模板 hp_regen／night_vision_radius，有生命的 dummy 可以被打掉

- 召喚物模板新增 `hp_regen`（每秒回血）與 `night_vision_radius`（夜間視野；0 表示日夜都用 `vision_radius`）。`SummonStats` 改帶 `hp_regen` 與 `night_vision_bonus`（夜視減日視），出生時寫成一列永久狀態 `__summon_base`（`dummy_unit::hold_base_stats`），透過既有 BuffStore 聚合生效。
- dummy 模板可以給 `hp`、`armor`、`magic_resistance`。有生命的 dummy 只掛 `BREAKABLE_STATES`（不聽指令、不擋路），可以被攻擊、選取與擊殺，也不登記成無敵召喚物。攻擊、碰撞與移動仍然禁止。驗證範圍是 0..=10000。
- package_v2 規則同步放寬 dummy 的 hp、armor、magic_resistance。
- 測試：`a_dummy_with_life_can_be_hit_and_template_regen_and_night_sight_ride_one_row`、template-ids 的驗證測試；omoba-core lib 全部 1435 通過。

## 2026-10-30 工作線 B：通用召喚物 AI 與 acquisition_range／ai／projectile_speed（t51）

- 召喚物模板新增三個欄位：
  - `acquisition_range`：原作 AttackAcquisitionRange，0 表示等於攻擊射程。
  - `ai = "guard" | "idle"`：預設 guard。
  - `projectile_speed`：0 表示 900。
  - 驗證：數值必須有限，且介於 0 到 20000。SummonStats 新增 `acquisition_range`（不小於攻擊射程）、`ai`、`projectile_speed`。
- base_content `summons::generic::Generic`：所有沒有專屬腳本、也不是 dummy 的召喚物模板，都由模板數值驅動。
  - 攻擊射程內：攻擊最近的敵人（host 查詢，有 assigned target 時優先）。
  - 射程外但在 acquisition 內：追擊。
  - idle：不自己找目標。
  - 固定式召喚物不移動，取代原本的 emplacement 註冊；dummy 不註冊 AI。
- v3 對應（A）：owner_controlled = guard，follow 0；chase_target 仍擋下，等 chase 規格。
- 測試：`a_generic_summon_attacks_in_range_closes_within_acquisition_and_idle_does_nothing`（base_content，在 live 上執行）；omoba-core 1434 項、template-ids 112 項全部通過。

## 2026-10-30 工作線 B：observer mismatch 列出不同的欄位（t55）

- C 的 1+9 quick demo 在 tick 960 出現 Hero 元件 mismatch。原本日誌只印 authority 與 replica 的前 320 bytes，C17 那一列在出現差異的欄位之前就被截斷，看不出是哪個欄位不同。
- omb state/core：兩邊都是 JSON 物件時，改為印出 `differs={"欄位":[authority, replica], ...}`，只列頂層不同的欄位，每個值最多 1 KiB；不是 JSON 時維持原本的輸出。
- A02 那一列可以看出是 `attribute_hp` 不同（925 vs 800），原因還在查。需要用新日誌重跑一次。

## 2026-10-30 工作線 B：道具使用可以產生召喚物（t54）

- A 回報道具文件有 12 處 create_unit，例如 healing_totem、earth_wall、ninja_unit、art_of_war 的步兵與弓兵。原本 ScriptItemTransaction 只要帶 SpawnSummoned，整次使用就被拒絕（沒有 summon 規劃）。
- 現在道具交易和技能施放一樣先執行 `cast_settlement::plan_summons`，接著提交道具使用（冷卻、魔力），再提交召喚物，最後才套用其後的效果。規劃失敗或使用被拒時，以 `cast_settlement::release_spawns` 釋放保留的召喚物；`reject` 也改用這個函式。
- 測試：`an_item_use_commits_its_summon_before_the_effects_on_it_and_a_refused_use_releases_it`；omoba-core 1434 項全部通過。

## 2026-10-30 工作線 B：effect-only hook 可以產生召喚物（t52）

- 問題（A 回報 C15 爆裂箭）：schedule、delayed effect、status event、channel start／pulse／end、aura、equip 這些 effect-only hook，只要產生 SpawnSummoned，整批 outcome 都被丟掉，因為 pulse_outcome_allowed 把 spawn 當成 charge。所以 create_unit 回傳 ok，但召喚物和之後掛在它身上的狀態全部消失。
- 修正：dispatch `effect_batch`。這些 hook 可以 spawn，但仍然不能 charge（魔力、冷卻、次數）。serial settlement 會先提交 spawn，再套用其後的效果。被拒絕的批次以 `ParallelAdapterCache::release_reserved` 釋放保留的 entity 與位置。phase start 和 damage_pre 仍不能 spawn。
- 測試：`an_effect_hook_may_spawn_and_buff_its_summon_but_a_refused_batch_releases_the_reservation`；omoba-core 1433 項全部通過。

## 2026-10-30 工作線 B：前搖中斷寫入 cast trace（t50）

- gamemode m6gen3b：b04_fire_blast 有 282 次 windup，只有 159 次 accepted，而且沒有任何 rejected 列，差額無從查起。
  - 現在只要前搖沒有釋放就結束，就寫一列 `CastTraceResult::Interrupted(原因)`；headless 報告列成 `interrupted:<原因>`。
  - 原因包括 command（新指令、引導、嘲諷、停止）、damage、dead、silenced、moved、recall、rank、target_lost、phase、invalid。
- bot 端已經在自己前搖期間不下新指令（bots.rs，E187），所以差額來自其他原因，需要重跑才看得出來。
- 測試：`an_unreleased_windup_leaves_an_interrupted_trace_row_with_its_reason`。

## 2026-10-30 工作線 B：幻象以本體外觀揭露（t49）

- illusion 狀態的 payload 新增 `look`，值是本體的 presentation identity（ScriptUnitTag，沒有時用 Unit.id）。visibility 對所有看得到幻象的隊伍，都以它作為 DISCLOSED_PRESENTATION_IDENTITY；是幻象這件事只透過 illusion 狀態揭露給擁有者隊伍（C 的方案 3）。
- 限制：DemoRenderState 的 kind 仍是召喚物，敵方前端要以英雄外觀顯示，不能依 kind 區別。
- 測試：`an_illusion_copies_the_unit_its_level_and_items_and_optionally_its_statuses` 檢查 look。

## 2026-10-30 工作線 B：引導技能射程 0 = 不限射程（t48）

- 對地點或單位引導的 range == 0 視為不限射程，和沒有射程的 instant 點技能一致（C05 c05_flash_thunder「對任意地點引導」）。
  - content model `validate_channel_delivery`：放行 0；不是 0 時仍要求介於 1/1024 與 10000 之間。
  - `ability_channel::can_start`：range 為 0 時不檢查距離。
- 測試：`a_point_anchor_starts_within_its_range_and_anywhere_with_range_zero`、`channel_delivery_is_closed_bounded_and_matches_its_anchor`。

## 2026-10-30 工作線 B：召喚物賞金（t47）

- 召喚物模板新增 `bounty_gold`／`bounty_xp`（v3 unit_templates `bounty.gold`／`bounty.xp`），整數，預設 0；SummonStats 與 `SummonedUnit.bounty` 會帶上這兩個值。
- moba_match `summon_bounty.rs`：
  - 第一次致命傷害的歸屬沿用 jungle_credit，和野怪相同；若是敵方玩家，記在 `SummonedUnit.killer_player`。
  - 召喚物死亡時以 credit_moba_player 給金錢與經驗。
  - 過期、被自己隊伍殺死、或不在比賽中，都不給。
- 測試：`an_enemy_kill_of_a_summon_pays_its_bounty_once_and_an_own_team_kill_pays_none`；omoba-core 1432 項、template-ids 112 項全部通過。

## 2026-10-30 工作線 B：unit attr avg_attack／bonus_armor（t45）

- script-abi ext `unit_attr::AVG_ATTACK`：下一次普攻離手時的物理傷害（基礎＋加成，含下一擊加成，不含暴擊），與 game_processor launch 的 `normal_attack_physical` 相同。target 不影響結果，因為護甲與建築修正在命中時才套用，所以 v3 `avg_attack_against(u, target)` 直接讀這個值。
- `unit_attr::BONUS_ARMOR`：`final_armor(base) - base`，包含屬性與道具，被減甲時為負值。
- 測試：`ext_reads_unit_ability_and_game_attributes` 新增兩項；omoba-core 1429 項全部通過。

## 2026-10-30 工作線 B：共用 dummy 單位（t44）

- 召喚物模板新增 `dummy = true`（原作 dummy／majia，所有英雄與道具共用）：只用來掛狀態與光環。目錄驗證要求生命、攻擊、防禦、碰撞與移動都是 0，且 immobile；package_v2 同樣檢查。
- spawn（omoba-core `dummy_unit.rs`、game_processor `commit_summoned_spawn`）：不建立 TAttack，碰撞半徑 0，生命保留 1 raw。整個存活時間掛 invulnerable、unselectable、attack_immune、command_restricted、no_healthbar、no_unit_collision，並登記為 MobaMatch 的無敵召喚物。cast_settlement 與 adapter 的 spawn 檢查改用 `dummy_unit::body_valid`。
- summons.lua 新增共用模板 `dummy`。英雄可以在 package 宣告自己的 dummy 模板。
- UE：前端讀 `SummonStats::dummy`，不顯示模型、只播 cue（交給 C 線）。
- 測試：`a_dummy_summon_is_a_bodiless_holder_for_its_lifetime`、`a_dummy_summon_is_bodiless_and_immobile`；omoba-core 1429 項全部通過。

## 2026-10-30 工作線 B：create_illusion（t43）

- 新增 omoba-core `illusion.rs`：kit `cx.create_illusion(of, at, lifetime, control, hp, statuses, outgoing, incoming)` 產生 `illusion` 召喚物（summons.lua 新增、append-only），同批由一次性 envelope `__illusion_v1` 複製 `of` 的生命、速度、護甲魔抗、攻擊、碰撞、視野、朝向，以及等級與道具的 stat row（`__attributes`、`__item_passives`）；`statuses` 另外複製所有狀態與剩餘時間。
- 幻象帶 `state::ILLUSION`（`is_illusion`）整個生命期，payload 是三種傷害類型的 outgoing／incoming 分數；rules::damage 減免前新增 `illusion::scale_damage`（1 + x，最低 0）。
- 最大生命：`of` 的 mhp 已含它的 HealthBonus；`refold_copied_health_bonus` 改用幻象自己的 row 重算，並記為已 fold，`settle_health_bonus` 不會重複加。
- 不支援：魔力、技能、道具主動／觸發（幻象沒有 inventory）。呈現（以英雄外觀顯示）留給 C 線。
- 測試：illusion 兩項、`a_copy_refolds_max_hp_from_its_own_rows_once`；omoba-core 全套通過後 land。

## 2026-10-30（history-nobu 工作線 B：穿戴中的道具加入被動攻擊迴圈；已放回 live）

- `ParallelWorldAdapter::source_passive_scripts`：學會的技能加上穿戴中的道具（每種道具一次，rank 1，script id 為 `item_script_id`）。on_attack_hit 與 on_attack_launch 的被動迴圈改用它。道具不檢查是否為 Passive；同一個 id 已是學會的技能時不重複呼叫。
- on_death、on_respawn、on_ability_executed 由線 A 用 passive_marker 與狀態事件處理，host 不需要改。
- 測試：`worn_items_join_the_passive_attack_scripts_once_per_kind`；omoba-core 1425 項通過。

## 2026-10-30（history-nobu 工作線 B：action:attack（腳本的立即攻擊）；已放回 live）

- **`perform_attack.rs`**：一次性 envelope `__perform_attack_v1`，放在攻擊者身上，在本批 outcome 中結算成當下的一次命中（原作 PerformAttack）。
  - 傷害：攻擊者的普攻物理傷害乘上爆擊（當下擲骰）；`fake` 不造成傷害。
  - 失手與閃避：`cannot_miss` 時略過；目標攻擊免疫時一律落空。
  - `trigger_effects`：觸發 on_attack_launch／on_attack_hit／on_attacked（`rules::attack::scripted`，序號 0，不動攻擊者正在進行的普攻紀錄）。
  - `use_orb`：開著的切換法球照常扣魔並附加命中效果（`attack_orb::scripted_hit`）。
  - 擲骰鍵混入目標，同一 tick 的多次腳本攻擊各自獨立擲骰。
- kit 的 `Cx::perform_attack(attacker, target, instant, cannot_miss, fake, trigger_effects, use_orb, effect_multiplier)`。
- 不支援：非 instant（會飛投射物，與普攻共用紀錄）與 effect_multiplier ≠ 1（全部文件只有 1 處用到），這兩種 kit 回 Err。
- 測試：`a_scripted_attack_hits_now_with_the_attackers_attack_and_feeds_the_attack_triggers`；omoba-core 1424 項通過。

## 2026-10-30（history-nobu 工作線 B：status.scope hero／permanent 跨死亡保留；headless 逐招統計涵蓋每條命（E318）；已放回 live）

- **`status_scope.rs`**：產生的程式碼在 `scope = "hero"`／`"permanent"` 的狀態列標上 `__status_scope_v1`。
  - 英雄死亡時，moba_match 把這些列連同它在比賽時鐘上的到期時間，存進英雄欄位（`hero_statuses`，比照 `hero_vars`）。
  - 復活時放回還沒到期的列。死亡期間照樣倒數（原作 RemoveOnDeath false）；永久的列原樣放回。
  - kit 的 `StatusDef.scope` 由產生器輸出（hero／permanent 輸出該值，其他輸出 ""）。
  - 測試：`hero_and_permanent_statuses_outlive_a_death_and_keep_counting_down`；omoba-core 1423 項通過。
- **E318**：`moba_headless` 的逐招統計原本只用結束時的 `slot.entity` 比對 cast trace，死過的英雄的 trace 會整列消失（gamemode 回報 B08 無盡牙沒有 trace）。改成記下每位玩家所有命的英雄 entity（omb fb4c011）。

## 2026-10-30（history-nobu 工作線 B：獨立實例狀態的事件帶實例編號；已放回 live）

- `StatusEvent` 新增 `instance: u32`。`stacking = "independent"` 的每個實例列 `<runtime id>#<n>` 各自觸發事件，事件會帶上 `n`；其他列為 0。狀態事件（dispatch）和傷害前事件（damage_pre）都會帶。
- kit 新增 `Cx.event_instance` 和 `Cx::event_instance_id(&STATUS)`（傳回該實例的列 id，可用來移除「這個實例」或讀它的 payload）。產生器要在事件分支設定 `cx.event_instance = event.instance`。
- 測試：`an_independent_instance_row_names_its_instance_in_the_event`；omoba-core 1422 項通過。

## 2026-10-30（history-nobu 工作線 B：create_unit.overrides；已放回 live）

- **`unit_overrides.rs`**：一次性 envelope `__unit_overrides_v1`，只作用在本 tick 才產生的召喚物上。
  - 支援四個鍵：`hp`（同時設為上限與目前值）、`attack_damage`／`attack_damage_max`、`move_speed`，覆寫模板值。之後的加成照常疊在上面。
  - 引擎的普攻只有一個傷害值；原作每次在範圍內隨機，這裡取範圍的平均。
  - kit 的 `Cx::unit_overrides(unit, &[("hp", v), ...])`，在 `create_unit` 之後立刻呼叫。
- 順帶把 E312 程式註解裡誤寫的 E298 改正。
- 測試：`overrides_replace_the_template_values_of_a_summon_spawned_this_tick`；omoba-core 1421 項通過。

## 2026-10-30（history-nobu 工作線 B：is_visible_to 的敵方視野揭露、selector include_hidden（E312）；已放回 live）

- **敵方視野揭露**：新增元件 `DISCLOSED_ENEMY_SIGHT_COMPONENT_SCHEMA_ID`（0x464f4719）與事實 `FactKind::EnemySight = 41`。
  - Wave B 之後，`settle_enemy_sight` 判斷每個有隊伍的單位，目前是否在對方隊伍的揭露中。有變化時寫進本 tick 的 baseline 與 committed batch，只給所屬的隊伍。
  - 對方隊伍的 view 會移除這個元件。
- **`is_visible_to(x, u)`**：ext op 12 `IS_VISIBLE_TO`，kit 的 `Cx::is_visible_to`。本隊單位一律看得到；authority 讀 viewer 隊伍的揭露；replica 對自己的單位讀上述元件。
- **include_hidden**：`Select.include_hidden` 與 `ability_kit::hidden_excluded`（host 目前沒有 hidden 狀態，有測試鎖住）。產生器會帶上這個 flag，不再擋下。
- 測試：omoba-core 1420 項通過；kit 的 `select_tests` 通過；放回時 codegen、script DLL 與 omobab 的 cargo check 都通過。
- 已知限制：viewer 是敵隊、x 是中立單位時，replica 以本隊的揭露回答（見 E312）。

## 2026-10-30 夜（工作線 C：M6 美術補齊，依 M6 批次順序檢查已換上產生 Rust 的英雄）

- **盤點**（`scripts/m6_presentation_coverage.lua`、`scripts/ue_hud_portrait_coverage.lua`）：
  - 頭像、技能圖示、cue 特效都沒有缺。
  - 有生成參考圖的 73 個 cue 已經有 `CueOverrides` 特效（`scripts/cue_vfx.lua` 的共用形狀特效，依參考圖上色）。`m6-missing-art.md` 改成分開列出「已做出特效」和「只有參考圖」兩類，後者目前 0 個。
  - 圖示盤點改為也算英雄同一個 package 的子技能（不在 loadout 裡，例如 a07_rouse_free、a13_substitution），不再漏算。
- **補圖**：唯一缺的是測試英雄 hattori_hanzo 的載入圖。用 Grok 生成一次就可用，轉成 832x1248 PNG，並寫入 hud-assets 和 provenance。
- **工具**：`tools/lua-host` 的 `png_square_icon` 新增選填的 `height`：取同比例的中央裁切後縮放，用來轉 2:3 載入圖。沒有 `height` 時仍是正方形，舊的呼叫方式不受影響。新增 1 項 Rust 測試，5 項全部通過。
- **測試**：`ue_hud_portrait_coverage_test` 70 項通過（21 位英雄，載入圖 0 張退回頭像裁切）。

## 2026-10-30 下午（工作線 C：施放「落在目標上」的 cue，英雄技能與道具共用；E295，已放回 live）

- **投影政策**（主 session 決定）：
  - 看得到目標的隊伍才收到目標端的 cue。
  - 看得到施法者的隊伍才收到施法者身分，否則欄位為 0，只播目標端效果。
  - 目標是地面點時，用 server 既有的視野判斷該點。
- **host（omoba-core）**：
  - 施放事實之後多送一個 `ObservableFact::AbilityTarget`，帶目標單位或地面點。英雄技能（`SkillTarget`，含受管施放的結算）和道具使用（script 與目錄兩條路徑）都會送。
  - `team_projector` 依目標的揭露判斷投影，地面點用 `fog_grid::team_sees_point`。這個判斷是從 fog 取樣抽出來共用的同一段。
  - `presentation_cue::AbilityTargetPresentationCue`（ATG1／ATC1）：地面點的 cue 不依附任何單位，所以 `disclosed_entity` 改為 Option。
- **bridge**：`OM_ABILITY_EVENT_FLAG_TARGET`，填入 `target_entity`／`target_point`，看不到施法者時 caster 為 0。
- **UE**：
  - `scripts/cast_cues.lua` 取代 item_cues.lua，產生 `cast-cues-v1.json`（道具 71 件、英雄技能 274 招）。
  - `AOmUnitActor::PlayCastTargetCues` 在目標位置播放。cue 掛在目標單位上；目標是地面點時掛在施法者上，看不到施法者就掛在任一顯示中的單位。
- **測試**：
  - omoba-core 新增 4 項：投影、地面點視野、cue 編解碼、host 發出目標事實。全部 1409 項通過。
  - bridge 153 項通過；UE `ItemCues`、`StatusCue`、`ForcedMotionArc`、`PropMesh` 通過。
  - client runtime 有 1 項失敗（`owner_shop_ready_keeps_epoch_slots_and_catalog_only_buy_wire`）：測試預期只有 1 個重複材料的配方，現在 M7 道具內容有 3 個，和這次修改無關。
- **實機**（`target/lineC-target/run2`，split 自動駕駛 540 秒）：
  - p1（隊伍 1）播放目標 cue 28 次：b01_saika_corps 8、c17_victory_blessing 7、b08_flash_cut 6、a34_iceberg_strike 4、c17_divine_strike 2、b04_fire_blast 1。
  - p6（隊伍 2）17 次。兩隊次數不同，符合依可見性投影。
- **E295**：E289 的影子保護把 stage 寫入的 header、只差行尾的已放回檔案誤判成修改，已修正。

## 2026-10-30（history-nobu 工作線 B：e187 replica 冷卻不一致的兩個根因（E294）；已放回 live）

- **前搖目標保持揭露**：`visibility::windup_target_grace` 把尚未 release、以單位為目標、且目標仍存在的前搖目標，加進施法者隊伍的 input grace。目標在前搖期間進入霧中時，replica 不會再把它刪掉而取消前搖。目標死亡時照常取消。修正 B08 b08_flash_cut 與 A34 a34_frost_bolt 在 replica 缺少冷卻的問題。
- **`Hero::set_cooldown`**：authority 設定冷卻絕對值時，採用與 replica `commit_cooldown` 一致的規則。對正在跑的冷卻設較短的值時保留總長；冷卻若是本 tick 才開始，就以新值重新開始。hero_command 的 `cooldown_start` 與 `cooldown_cap::clamp` 都改用這條規則。修正 A34 `a34t_cap` 讓 authority 總長變成 3584 的問題。
- 測試：omoba-core 1412 項通過。e187 實機重跑交給遊戲模式線。
- 未處理：以單位為錨點的持續施法，見 E294。

## 2026-10-30（history-nobu 工作線 B：on_attack_launch 狀態事件、outgoing_damage_pct、vision_day／vision_night；已放回 live）

- **on_attack_launch**：`status_event::ATTACK_LAUNCH=12`、遮罩 `ON_ATTACK_LAUNCH=1<<10`。來源是 rules::attack 的 `AttackEvent::Launch`（前搖結束、投射物離手或近戰命中前），由攻擊者的狀態收到，`other` 是目標。
- **outgoing_damage_pct**（`StatKey::DamageOutgoingPercentage`）：`rules::damage::outgoing_damage` 放在 BEFORE_MITIGATION，接在 spell_amplification 之後。來源造成的每份傷害（技能與普攻）乘上 1＋x，最低為 0；`hp_removal`（付血）不受影響。
- **vision_day／vision_night**（`BonusDayVision`／`BonusNightVision`）：`visibility::sight_radius` 依日夜加上 buff 的視野加成，結果不低於 0；原本視野為 0 的單位維持 0。`build_wave_b_read_view` 用 `rules::world::is_night` 判斷日夜。
- 測試：omoba-core status_event、rules（34 項）、`day_and_night_sight_bonuses_change_a_source_radius` 都通過，另跑完整 lib 測試。

## 2026-10-30 午後（工作線 C：擊退的拋物線呈現；影子 sync 不再蓋掉未放回的修改；E289，已放回 live）

- **擊退拋物線**（線 B 的 `__forced_motion_v1.height_raw`，直江兼續、柳生宗嚴）：
  - `OmStatusLook::ForcedMotionArcHeight` 從 buff payload 讀出峰高；`ForcedMotionArcLift` 依剩餘時間算出拋物線高度 4h·t(1−t)。
  - `AOmUnitActor::UpdateForcedMotionArc` 在 `forced_motion` buff 存在期間把視覺代理抬高，buff 結束或被收掉就落地。模擬仍是平面，root 位置不動。
  - 世界單位到 cm 的比例取自 `ConfigureWorldPresentationScale`。所有帶 height 的擊退共用這一套，不針對個別英雄。
  - 測試：UE `Om.Runtime.ForcedMotionArc` 通過；StatusCue、StatusLook、NativeCombat 也通過。
  - 實機：兩位英雄還沒進 content（不在 roster），進了之後就會套用；目前只有單元測試驗證。
- **E289**：`stage_ue_shadow --sync` 會記錄同步後的狀態；之後若影子裡有修改，sync 會拒絕執行並列出檔案，要捨棄才加 `--discard-edits`。land_to_live 的暫存影子一律捨棄。`ue_shadow_stage_test` 45 項、`land_to_live_test` 44 項通過。

## 2026-10-30 午後（工作線 C：狀態持續期間的 cue，英雄與道具共用；split 在鎖內一次建置；E269、E284、E286，已放回 live）

- **狀態 cue（D7 共用）**：
  - `scripts/status_cues.lua` 走過所有英雄 v3 與道具文件，產生 `omfue/Content/Omoba/UI/status-cues-v1.json`。表以狀態 id 對應 cue，共 335 個，0 個衝突。
  - UE 端：`OmStatusLook::CueForBuff` 查表；`AOmUnitActor::SyncStatusCue` 在 buff 存在期間顯示 cue。cue 有美術時掛 Niagara，沒有時用 cue 顏色與大小的地面環（`SyncBuff` 可帶顏色和半徑）。不針對個別狀態寫任何東西。
  - 測試：`status_cues_test` 6 項；UE `Om.Runtime.StatusCue`、`StatusLook`、`ItemCues` 通過。
- **E284**：第一版以 runtime_id 當鍵，實機 0 次。UE 收到的是 content buff 目錄 id，也就是狀態 id；改成用狀態 id 當鍵後重新放回 live。
- **實機**：`target/lineC-statuscue/run-c`，split 自動駕駛，時限 540 秒，持鎖 541 秒（含建置）。p1 的 UE 顯示狀態 cue 共 61 次，分布在 8 種狀態：
  - 道具：火之卷 fire_scroll_attack 26、燒酒 liquor_haste 6。
  - 英雄：a07d_rouse 8、c17e_blessing 6、b08r_buff 5、b01w_sniper 5、b06w_rally 3、a34r_frostbite 2。
  - 目前都沒有指定美術，顯示的是 placeholder 環（art=0）。
- **工具**：
  - E269：split 的 `--max-seconds` 改成從取得鎖開始計。
  - E286：split 在取得鎖後由父程序一次建好 authority、script DLL 與 client runtime，所有角色都帶 `--no-build`；不再需要鎖外預建或重試。
- **限制**：只有 content buff 目錄裡有的狀態會送到 UE（目前 78 個）；英雄進 content 後就會自動帶進。

## 2026-10-30 深夜（遊戲模式線：線 B 修正後重跑 nobu 營地與砍樹實機、商店測試通用化；E296）

- **重跑 nobu UE 實機**（`target/e187/ue-nobu10`，線 B 39533181／E294 之後的新建置，`moba_nobu_jungle_check.lua`、伊達政宗 12 級，560 秒時限到自動收尾）：**replica mismatch 0**，計畫五步全部完成。

| 時間 | 畫面 |
|---|---|
| 01:42 | 營地旁樹群圍著英雄（砍樹前） |
| 砍樹後隨即 | 營地交戰、清空 |
| 03:53 | 營地重生 |
| 06:19 | 回到原處，樹群已被砍空，營地單位都在 |
| 07:06 | 樹群重生 |

  nobu UE 驗收到此齊全：兵線、塔、建築（ue-nobu4）；營地交戰、清空、重生、砍樹、樹仍空、樹重生且 mismatch 0（ue-nobu10）；結算畫面在 quick 地圖驗過。
- 第一次重跑啟動前被拒：「authority content 與 renderer bridge 不一致」，UE 建置 bridge 後、建 authority 前有內容放回 live。重跑即通過；這是 E287 之外另一個建置期間的競態，尚未處理。
- **商店測試通用化**（E296）：`owner_shop_ready_keeps_epoch_slots_and_catalog_only_buy_wire` 改成從道具目錄推導重複材料配方並逐一檢查，不再寫死數量與 catalog id。
- 自己的 E294 和線 B 撞號，已改為 E297。
- commit：461378d8（E296、E297 改號）、本次紀錄。

## 2026-10-30 夜（遊戲模式線：nobu 營地清空與重生入鏡、產生 Rust 英雄的 M6 驗收；E290、E297，已放回並 commit）

- **營地清空與重生**（E290）：用既有 recipe 欄位 `showcase.start_level` 新增 `moba_nobu_jungle_check.lua`（nobu、開局 12 級），計畫打己方最弱營地。`target/e187/ue-nobu9`：01:30 打營地、01:39 清空、03:21 重生入鏡。途中修掉 Lua JSON 空物件來回變陣列（moba-config 拒絕 plan）。
  - 這局在樹重生前被 server 以 `observer-mismatch-after-rebase` 終止：B08 閃斬冷卻副本沒有、A34 冷卻總長權威減半，已交線 B（B 的 E292 已處理前搖 release 的射程重判）。樹重生畫面以 ue-nobu8 07:22 為準。
- **nobu UE 驗收合計**：兵線、塔、建築、樹（ue-nobu4）；砍樹、樹仍空、樹重生（ue-nobu8）；營地交戰、清空、重生（ue-nobu9）。結算畫面在 quick 地圖驗過（nobu 一局 40 分鐘以上）。
- **M6 驗收：已換上產生 Rust 的 A07、B06、B08、B29**（`target/e187/m6gen2`，quick、對調、團戰各 3 局）：9 局全部打完，沒有 script error。第一次跑時 A07 奮起、B08 無盡牙從沒施放，原因是 bot 寫死只施放四欄（E297），修正後奮起 71 次、無盡牙 1 次，沒有從沒施放的主動技。
- commit：5d564474（E290）、182a2f01（E297，原編號 E294）。

## 2026-10-30 晚（遊戲模式線：autopilot 指令化、nobu 砍樹與重生入鏡、村上義清兩招、UE 啟動過舊修正；E280、E281、E287，已放回並 commit）

- **autopilot 指令化**（E280）：`--autopilot-plan FILE` 用地圖名詞寫步驟（walk／clear／watch／cast；camp、tree、same、at），Lua 解析成座標，UE autopilot 依序執行，步驟之間照常打兵線。範例 `scripts/autopilot_plans/jungle_trees.lua`。
- **nobu UE 驗收補拍**（`target/e187/ue-nobu8`，伊達政宗，560 秒時限）：

| 時間 | 畫面 |
|---|---|
| 01:22 | 己方最近營地旁的樹群 |
| 01:33 | 火焰強襲砍掉樹群 |
| 05:32 | 回到同一位置，樹群仍空 |
| 07:22 | 樹群重生，和 01:22 一致 |

  三張都看得到營地單位；營地與英雄交戰在 ue-nobu7。營地清空後重生沒拍到：nobu 營地 2,700 HP 以上、100 DPS 以上，前期英雄單打必死，10 分鐘內做不到，由 headless 涵蓋。replica mismatch 1 次（A34 冰霜箭前搖結束時副本自行判定範圍而拒絕），線 A 已追到並交線 B。
- **村上義清兩招**（E281）：都是施放政策問題。震地斧射程 0（跳躍）→ 新增 leap_enemy_point；大地震撼是引導 point 大招 → 引導技可施放、線 A 推導成 enemy_point；拿掉手寫的錯誤政策。verify_m6_batch 9 局：震地斧 27 次、大地震撼 9 次，沒有從沒施放的主動技。
- **UE 啟動一再被判 base_content 過舊**（E287）：run_moba_role_ue 改成自己建 script DLL 組，並以建置開始時間判斷來源新舊。
- **M6 批次**：批次 1～4 目前都還沒有產生碼的英雄（verify_m6_batch 列出待上架名單），線 A 解鎖後直接跑。
- commit：eb9c9638（E265）、765bfabe（E287）、693f13a5＋omfue 66c8eac（E280，含線 C 的瞄準停留）、4a723643（bot 政策）。

## 2026-10-30 下午（遊戲模式線：切換技意圖、nobu UE 實機、M6 批次驗收腳本；E263、E265，已放回 live）

- **切換技意圖 toggle_engage**（E263）：
  - 讀英雄**自己**身上的開啟標記狀態（產生的程式判斷開關用的同一個狀態）。範圍內有敵方英雄而且沒開就開，沒有敵人而且開著就關。
  - 稻姬毒箭每局開關 2～18 次，全部被接受；陣容 A 勝 7/12。
  - 已請線 A 在 `v3_bot.lua` 直接產生 `on_status`。
- **nobu UE 實機**（`target/e187/ue-nobu4`，560 秒時限，autopilot 操作伊達政宗）：

| 項目 | 結果 |
|---|---|
| 進場 | 138 秒 |
| 兵線、塔、建築 | 截圖看得到 |
| 樹 | 畫面有；presentation 一直是 1,564 棵 |
| 砍樹與重生 | **沒拍到**：autopilot 沒在樹旁施放火焰強襲；正確性由 E242 對拍與線 C 的 bridge 測試涵蓋 |
| 野怪營地 | **沒拍到**：autopilot 一直在上路 |
| 結算畫面 | nobu 一局 40 分鐘以上，10 分鐘內不會結束；已在 quick 的 ue-quick10 驗過 |
| replica mismatch | 0 |

- **M6 批次驗收**（E265）：`tools\lua\lua.exe scripts\verify_m6_batch.lua --batch N [--matches 6] [--ue]`，或用 `--heroes a,b,...` 指定英雄。
  - 自動帶入該批可上場的英雄，跑 quick、對調、teamfight 三種陣容。施放政策自動推導；`--ue` 加一局 10 分鐘內的實機局。
  - 報告標出從沒施放的主動技、大招、切換技。headless 報告有 `hero_stats`（`OMB_HEADLESS_HERO_STATS=1`）。
  - live 試跑 5 位已上架英雄：全部打完；標出村上義清的震地斧、大地震撼從沒施放。批次 1 目前還沒有英雄可上場，腳本會列出 9 位待上架。
- **還沒做**：在 UE 拍到砍樹與營地，需要 autopilot 能指定行為；震地斧、大地震撼的 bot 政策。

## 2026-10-30（history-nobu 工作線 B：replica 射程只判一次（E292）、道具 equip／unequip、event.attack、armor_multiplier、召喚物朝向；已放回 live）

- **E292**：有前搖的技能，射程和目標只在前搖開始時判斷一次。host release 時不再重判；kit 的 `Cx::cast` 透過新的 ext op 11 `CAST_RELEASED`，在 release 時跳過射程檢查。這修掉 e187 中 replica 少了 a34_frost_bolt 冷卻的問題。新增測試：前搖中目標走出射程，release 仍成立。
- **道具 on_equip／on_unequip**（44 件道具的 passive on_created／on_removed）：新模組 `item_equip.rs`。
  - 用一份裝備帳本比對每個單位的背包，每多一份或少一份道具各回報一次（同一單位先處理移除，再處理新增；只換格子不算變動）。購買、出售、合成、丟棄、撿起全部走這一條。
  - dispatch 依 `item_script_id` 找到道具腳本，呼叫 `AbilityScript::on_equip`／`on_unequip`，規則同一跳。
- **event.attack**：unit_attr `attack_damage`（出手時的物理攻擊，乘上爆擊倍率）與 `attack_effect_multiplier`，從規則層的 AttackRecords 讀取。
- **armor_multiplier**：在 `comp::damage` 抽出 `armor_reduction`，由 `mitigate_base_defenses` 與 `armor_multiplier` 共用，公式只有一份；kit 匯出 `ability_kit::armor_multiplier`。
- **召喚物朝向**（create_unit.facing，4 招）：cast_settlement 放行「這次施法剛召喚的單位」的 ScriptSetFacing。
- **測試**：item_equip、armor 公式、ext 攻擊屬性、cast_settlement 朝向、release 射程。影子上 omoba-core 1408 個測試全過，之後追加的部分各自測過；land 的檢查也通過。合併 t32 之後的 live 也重跑過，1406 個全過。

## 2026-10-30（history-nobu 工作線 B：一般光環 aura、create_unit control；已放回 live）

- **一般光環**（v3 `aura`，26 處，其中 12 招只差這一項）：新模組 `omoba-core/src/runtime/native/aura.rs`。
  - 持有者身上掛 emitter 列 `__aura:<ability>:<aura>`，記錄半徑、team（ally／enemy／both）、include_self、依附的 status（requires）、是否為被動。
  - 每 0.25 秒的比賽時間（authority 和 replica 一致），對每個仍在場的 emitter，列出半徑內、隊伍符合的活單位（依距離、再依 id 排序），回呼 `AbilityScript::on_aura(holder, aura, level, receivers)`。
  - 產生的程式碼依 types／flags／where 過濾後套用 status，持續時間給 linger + PERIOD，所以單位離開後還會保留 linger 秒。status 的 stats、states、triggers 都走一般的 apply_status，和其他狀態同一條路徑。
  - emitter 停止的條件：持有者死亡、依附的 status 不在了、被動且持有者處於 break。
  - kit：`cx.emit_aura(...)`。cast_settlement 與 handle_add_buff 只接受形狀完全正確的 emitter 列。
- **create_unit control**（22 處）：`control = "none"` 的召喚物身上掛一個 `command_restricted`，持續整個存活期間。summon_orders 對 command_restricted 的召喚物拒絕擁有者的指令（語意和英雄一致），召喚物自己的 AI 照常運作。owner／ai 和原本相同。kit：`cx.create_unit_controlled(...)`。
- **放回過程**：game_processor.rs 和線 A 剛放回的 kill 在相鄰位置發生 3-way 衝突。處理方式是以 live 為基準，重新套用這批改動，沒有覆蓋任何人的修改。
- **測試**：aura 加了封包嚴格往返測試，以及「每週期一次、依距離排序、持有者死亡／break／依附的 status 消失就停止」的測試。影子上 omoba-core 1405 個測試全過，land 的檢查也通過；合併後的 live 另外重跑。

## 2026-10-30（history-nobu 工作線 B：狀態的傷害／命中事件真的送出、reflection、on_channel_start、magic_immune；已放回 live）

- **發現**：live 的 host 從來沒送出狀態事件 on_take_damage（v3 37 處）、on_deal_damage（5 處）、on_attack_hit、on_attacked。只有測試手動推事件，正式流程沒有人推。原本拿來接的 `ScriptEvent::Damage` 其實是「請求造成傷害」的舊事件，推進去會再扣一次血，所以不能沿用。
- **修正**（通用，所有狀態都適用）：
  - 命中：狀態事件改讀規則層的 `AttackEvent::Hit`，攻擊者收到 ATTACK_HIT，目標收到 ATTACKED；和前搖共用同一個游標，每筆只送一次。
  - 傷害：`handle_damage` 在血真的扣下去之後，記一筆 `status_event::DamageNote`，amount 是實際扣掉的生命；只有目標或來源身上有監聽這類事件的狀態時才記，熱路徑只多一次 buff 掃描。之後由 dispatch_status_events 送出。
- **reflection**：`DamageProfile::REFLECTION`（1<<12）。狀態事件的 `damage_kind` 低 4 位元是傷害類型，`0x10` 表示反射（`StatusEvent::REFLECTION`／`is_reflection()`）。kit 加了 `damage_reflect_at`／`damage_reflect_from_at`。
- **on_channel_start**：`AbilityScript::on_channel_start(caster, target, start, world)`，承接 v3 引導技的 on_cast（26 招）。引導被結算接受後、第一跳之前呼叫，規則同一跳。
- **pulses_key 留空就是 1 跳**：給沒有 on_channel_tick 的引導用。
- **knockback distance 0 加 height**：原地拋起（七本槍）。kit 換成位移 1 個 raw 單位，沿用 host 的移動規則；所有 distance 0 的擊退都走這條，之後可改成 host 直接支援零位移。
- **magic_immune 狀態**（20 招＋15 件道具）：vocab 新增 `magic_immune`，對應 host 的 `magic_immune` buff。game_processor 收到時呼叫 `magic_immunity::grant_state`：先強驅散，再掛上魔法傷害歸零的 payload；status 結束時由 `__ctl` 列收回。
- **測試**：
  - script_hooks 改用真的 RawDamage 跑過 handle_damage，確認狀態收到實際扣血量與反射標記；status_event 加了命中游標與 damage_kind 的測試。
  - ability_channel 確認開始、每一跳、結束各觸發一次，且 pulses_key 留空時為 1 跳；magic_immunity 確認授予前會先強驅散。
  - omoba-core 1403 個測試全過；base_content 在 live 上 580 個全過（之前 A34 那個失敗也已經消失）；兩次 land 的檢查都通過。
- **分工**：kill、on_kill、has_status_tag、template／is_template，以及 no_healthbar／low_attack_priority／unselectable 三個狀態，轉給線 A 實作。

## 2026-10-30（history-nobu 工作線 B：on_channel_end、on_phase_start 事件點，knockback height 與負距離；已放回 live）

- **on_channel_end**（v3 14 處）：`AbilityScript::on_channel_end(caster, target, end: ChannelPulse, interrupted, world)`，掛在 host 引導（ability_channel）上。
  - 觸發時機：最後一跳之後（`interrupted` 為 false）；被暈眩、沉默、死亡、移動、回城、新指令、錨點消失打斷，或被新的引導取代時（true）。
  - `end.index` 是已發出的跳數。規則和引導每一跳相同：不能扣費、施法、召喚。
  - v3 沒有 on_channel_tick 的引導，由 A 宣告成 1 跳的引導（間隔 = channel_time）。
- **on_phase_start**（v3 53 處，多半是 spell_hint 的 cue）：`AbilityScript::on_phase_start(caster, target, level, world) -> bool`。
  - 施法通過准入後執行：有前搖時在前搖開始前，沒有前搖時在 execute 之前。
  - 回傳 false 會取消施法（v3 `cancel_cast`，茶茶等 3 處），不扣魔、不進冷卻；這個事件本身產生的效果照樣保留。
  - ability_kit 的 `Guarded` 已轉接這兩個 hook；on_phase_start 若 panic，當作取消。
- **knockback**：
  - `height`（直江兼續、柳生宗嚴，2 招）：寫進封包的 `height_raw`，只供呈現畫弧線，模擬仍是平面。kit 用 `cx.knockback_arc(..., height)`。
  - 負距離：表示往 `from` 拉近（瀧川一益）。kit 先換成「從 from 對被推單位的鏡像點推開」，host 不用改。
  - `stop_on_contact`／`on_end` 只有 A14 用到，照主 session 指示交給 A 寫 hook。
- **測試**：ability_channel 的測試加上結束事件的檢查（完成一次、打斷一次），並新增「on_phase_start 回傳 false 會取消施法、不扣費」的整合測試。forced_motion 加了 height 往返測試。omoba-core 1400 個測試全過，land 的檢查也全過。

## 2026-10-30（history-nobu 工作線 B：knockback 從點推開、可不暈眩；已放回 live）

- **問題**（line-a-needs §4）：host forced_motion 的擊退只能從活著的來源單位推開，而且一定附帶同時長的暈眩。v3 的 knockback 多半從一個點推開（`offset(caster, caster.forward, -1)`），或寫 `stun = false`，A 因此一直沒接。
- **做法**：forced_motion 封包的 row 加兩個選填欄位，只有 knockback 能帶（`Options`）。舊封包與 `Spec` 結構不變，base_content 不用改。
  - `origin`：從這個點推開。有 origin 時，被推的可以是來源自己（茶茶 C25W、伊達政宗 B04 的自推）；推別人時仍限敵方、且在範圍內。
  - `no_stun`：不附暈眩。移動 buff 照樣讓單位不能下移動指令，但可以攻擊、施法。
- **kit**：`cx.knockback(who, from, distance, duration, stun, range)`。`from` 是點，推離單位時傳它的位置；`range` 是施法者到被推單位的准入距離。`height`、`stop_on_contact`、`on_end`（A14 前田利家）還不支援。
- **測試**：forced_motion 加了自推不暈眩的測試與 Options 封包的嚴格往返測試。omoba-core 1399 個測試全過，land 的檢查也全過。

## 2026-10-30（history-nobu 工作線 B：set_mana 改成相對快照；已放回 live）

- **問題**（線 A／conformance 回報）：`cx.set_mana` 送的是絕對值，但值是腳本從快照算出來的（A34T `min(mana(self) + $mana_on_cast, max_mana)`）。同一個 tick 施法扣掉的耗魔會被這個絕對值蓋回去，結果每次施法回復 100＋寒冰箭耗魔，而不是 100。
- **修正**：envelope `__mana_set_v1` 加入選填的 `expected_raw`，記錄腳本看到的魔力。host 結算時套用差值，`現在的魔力 + (value − expected)`，下限 0、上限是魔力池上限。之間扣掉的耗魔因此保留。沒有 `expected_raw` 的舊封包照舊設成絕對值。`Cx::set_mana` 一律帶上快照（`current_mana(to)`）。
- **測試**：mana_burn 的測試加了相對設定的案例，包括扣掉的耗魔保留、不低於 0、不超過上限。land 的 codegen、cargo、server 檢查全過。
- **順帶確認**：以 `add_stat_buff` 掛上的 stun，payload 帶 `{"ignore_status_resistance":true}`，host 一樣當控制處理。兩種掛法都產生同一種 `Outcome::AddBuff`，判斷控制看的是 buff id；`damage_immunity` 已有測試覆蓋這種 stun 不受狀態抗性縮短。

## 2026-10-30 中午（遊戲模式線：bot 施放政策從 v3 自動推導；召喚與直線技意圖；E260，已放回 live）

- **通用做法**：
  - 不再一招一招手補。陣容設定匯出時，每位上場英雄每一招沒有手寫政策的，都自動採用 v3 推導的 bot 提示（`scripts/lua_data/bot_auto_policies.lua`）。過濾條件和 Rust 端的驗證相同。
  - 執行器新增召喚意圖 `summon_near_enemy`（雜賀眾、玉子的爆裂箭）。直線技（踏火無痕、天牙、冰霜吐息）改讀 `shape_width`，產生 Rust 的技能才放得出來。
  - quick 陣容的政策從 23 條增加到 32 條。
- **量測**（quick，seed 1～12，兩種排法各 12 局）：

| 批次 | 原陣容（A 在隊伍 1） | 對調（A 在隊伍 2） | 陣容 A 勝 |
|---|---|---|---|
| E255 之前 | 2/12 | 0/12 | 2/24 |
| E255（手補 5 條） | 2/6 | 1/6 | 3/12 |
| E260 seed 1～6 | 3/6 | 5/6 | 8/12 |
| E260 seed 7～12 | 3/6 | 3/6 | 6/12 |
| **E260 合計** | | | **14/24（58%）** |

- 雜賀眾 6 局施放 146 次，只有 1 次超出距離被拒；雜賀孫市擊殺 19。局長中位 6～7 分。
- **還沒做**：切換技（稻姬毒箭 toggle_engage）。已請線 A 在 `v3_bot.lua` 把 summon_near_enemy 改成正式意圖。

## 2026-10-30 上午（遊戲模式線：M3' 前後 B01／C17 實戰比較；陣容 A 缺施放政策；E255，已放回 live）

- **方法**：722630e4（M3' 前）與目前 live 各建 headless，加同一段只在影子使用的統計。quick 原陣容，同 seed 1～6。nobu 舊版沒有 24 營與樹，無法比較。傷害量不到，`DirectCombat` 不含普攻。
- **結果**（6 局合計，舊版 → live）：

| 英雄／技能 | 施放輸入 | 成功施放 | 備註 |
|---|---|---|---|
| C17 神聖打擊 | 132 → 115 | 132 → 114 | live 的 cast_trace 沒有拒絕 |
| C17 勝利祝福 | 150 → 142 | 150 → 142 | |
| C17 極光守護 | 17 → 14 | 17 → 14 | |
| C17 光之鎖鏈 | 18 → 6 | 16 → 6 | bot 選到的時機變少，不是被拒 |
| B01 四招 | 0 → 0 | 0 → 0 | 陣容設定裡沒有 B01 的施放政策 |
| KDA（阿市） | 3/3/2 → 3/2/1 | | |
| KDA（雜賀孫市） | 1/6/3 → 1/2/1 | | |
| 召喚物（玉子） | 171 → 136 | | |

- **結論**：產生的 Rust 沒有讓 B01、C17 在實戰中變差。陣容 A 弱的主因是施放政策：陣容 B 有 10 條，陣容 A 只有 7 條，雜賀孫市與村上義清一條都沒有。
- **修正**（`scripts/lua_data/moba_role_match.lua`，已放回 live）：照 `authored_heroes.lua` 的 bot 提示補上地裂、震地斧、狙擊模式、三段擊、種子島。之後雜賀孫市 6 局 KDA 13/4/5，陣容 A 勝率從 2/24 升到 3/12。
- **還沒做**：雜賀眾召喚（summon_near_enemy）與直線衝刺（approach_enemy_point／enemy_line）的 bot 意圖還不存在，陣容 A 仍偏弱。
- 已通知線 A，副本給 conformance：沒有需要它們修的招式。

## 2026-10-30 上午（遊戲模式線：nobu 一面倒的原因與修正；E252，已放回 live）

- **原因**：
  - 不是地圖不對稱：雙方巡營順序對稱。
  - 隊伍 1 的打野一級就打 3,582 HP 的烏龜營，10 分鐘內死 25 次，全死在烏龜手上；整局沒有任何野怪被打死。隊伍 2 的打野沒去打營。
- **修正**（`moba_match/bots.rs`，放回 live）：
  - 只在有分邊營地的地圖生效：打野只巡自己英雄打得過的營地（營地 HP×每秒傷害 < 英雄最大 HP×每秒傷害，營地數值取公開模板）。
  - 一個都打不過時先上中路；quick 與訓練圖不變。
- **量測**（release headless）：

| 設定 | 結果 | 局長中位 | 雙方死亡 |
|---|---|---|---|
| nobu 原陣容 5 局 | 隊伍 2 勝 4 | 43.5 分 | 19～33 |
| nobu 對調陣容 5 局 | 隊伍 1 勝 5 | 43.5 分 | 24～44 |
| quick 原陣容 12 局 | 隊伍 2 勝 10 | 6.8 分 | — |
| quick 對調陣容 12 局 | 隊伍 1 勝 12 | 6.2 分 | — |

- **結論**：
  - 地圖邊不偏（nobu 6:4、quick 14:10）。
  - 贏的一直是同一組陣容：本多、真田、玉子、稻姬、阿松。這是陣容強弱（E165），不是地圖、兵線、塔或泉水。
  - 另一組陣容裡的 B01 雜賀孫市、C17 阿市，產生的 Rust 目前有 27 項測試失敗，可能也讓那組變弱。
  - nobu 的局長約 40～50 分，照原作數值是正常長度；10 分鐘的實機驗收用 quick。
- **量測工具**：M3' 之後要建置並複製整組 script DLL（base_content＋hero_*），`target/e187/build.sh`、`measure.sh` 已改。

## 2026-10-30 清晨（遊戲模式線：base_content 27 項失敗的分流）

- **二分**：用 `git archive` 取出 commit 快照放在影子裡（沒有切分支），只跑相關的測試。
  - 722630e4（M3' 之前）：97 過，0 失敗。
  - 5a684594（M3'：產生 Rust、每英雄一個 DLL、刪除 IR）：27 項全部失敗，和 live 現在的失敗清單相同。
  - 所以 27 項都是 M3' 那次造成的，不是之後的 land。快照在 `target/e187/g722630e4`、`g5a684594`。
- **分流**：全部用到 M3' 改成產生 Rust、拆成英雄 DLL 的兩位英雄。

| 測試（base_content） | 用到的英雄／技能 | 現象 | 負責 |
|---|---|---|---|
| summon_formal、summon_cast_formal、summon_combat_formal、summon_focus_formal、summon_formation_formal、summon_navigation_formal、summon_presentation_formal、summon_priority_formal、summon_projectile_formal、owned_summon_orders_formal ×3 | B01 雜賀眾（saika_reinforcements 召喚） | 產生的 handler 沒有建出召喚；「real ability handler must produce a native settlement envelope」 | 線 A（產生碼）；缺 ability_kit 元件時找線 B |
| cast_windup_formal、cast_damage_interruption_formal、cast_preparation_public_status_formal、cast_progress_formal、cast_time_modifier_formal、checked_mana_modifiers_windup、cooldown_windup | B01 召喚技的施法前搖（cast_preparation） | 沒有出現 cast_preparation，或召喚數為 0 | 線 A |
| self_transform_formal | B01 三段擊（three_stage_transform） | rank 1 結果不同 | 線 A |
| passive_cone_formal、passive_cone_tests::passive_cone_real_normal_launch | B01 被動錐形 | rank 1 結果不同 | 線 A |
| script_attack_accuracy_formal | B01 | 結果不同 | 線 A |
| extra_action_slot::a_passive_fifth_slot | B01 第五格被動 | 被動 D 沒有學到 | 線 A |
| piercing_hero_skills_on_magic_immune | C17 阿市 | 「大地震撼 stunned the magic-immune hero」 | 線 A |
| generated_scripted_casts、generated_scripted_a02_casts | 產生的 Rust 與 Rust handler 逐 tick 比對 | 不一致 | 線 A（已在處理） |

- 已通知線 A（整批），副本給線 B。沒有屬於遊戲模式線的項目。

## 2026-10-30 清晨（遊戲模式線：C06T 豪奪的 host 能力——讀金錢、地上金袋；E243，已放回 live）

- **放回 live**：10 個檔，codegen、cargo、server 都通過。影子是 `target/e187/t16`，基底 `b16`，就是放回當下的 live。
- **讀金錢**：`unit_attr::GOLD = "gold"`，接在線 B 的 `GameWorld::ext` UNIT_ATTR 裡；ability_kit 提供 `Cx::gold_of(u)`。採單一金錢池（FC-129～131 修好後的定義），召喚物讀主人的。
- **地上金袋**：
  - `Cx::create_pickup(at, gold, who, killable, lifetime)`，新模組 `pickup.rs`。
  - 只在 authority 生成，是中立單位 `item_money`，依視野揭露。
  - 兩隊都能下令打它，不會被自動索敵；killable 時一下就摧毀，摧毀不給錢。
  - 150 內最近、符合 who 的英雄自動撿起，金錢加進金錢池。
  - 可選壽命；原作沒有壽命，C06T 不帶。
- **測試**：
  - omoba-core 1378 項全過，含 `pickup` 6 項。
  - base_content 新增 `pickup_replica` 對拍：金袋生成、英雄撿起，兩隊 replica 每步一致。
  - base_content 有 27 個失敗，和 b16 完全相同，是 live 原本就有的。
- **協調**：
  - 線 B 一直沒回覆；這段期間它把 ext op 4 做成通用 UNIT_ATTR，所以改照它的設計加屬性，並從 live 重建影子後才放回（E243）。
  - 已通知線 A（可以寫 hook）、線 B（改了哪些地方）、線 C（`item_money` 需要金袋外觀）。

## 2026-10-30 上午（history-nobu 工作線 C：35 件 items.dll 道具在 UE 的呈現；E266，已放回 live）

- **靜態盤點**（`scripts/item_presentation_audit.lua`，報告在 `docs/plans/2026-10-28-history-nobu-full-port/m7-items-ue-audit.md`）：
  - items.dll 註冊 56 件，其中 35 件在上架目錄，問題 0。
  - 圖示 35/35 有原作圖。
  - 主動 11 件，上架目錄都有冷卻，道具格會倒數。
  - 每個 cue 都在 cue 目錄裡。
  - 玩家看得到的 buff 或 debuff 狀態，key 都有對應的 buff，所以有狀態圖示和名稱。
- **發現並修正：使用道具在 UE 沒有 cue**（E266）：
  - host：道具提交時發出 `item:<id>` 的施放事實。
  - bridge：事件帶 `OM_ABILITY_EVENT_FLAG_ITEM`。
  - UE：`PlayItemCues` 依 `item-cues-v1.json` 播放（`scripts/item_cues.lua`，71 件；測試 `item_cues_test` 5 項）。
  - 測試：UE `Om.Runtime.ItemCues` 通過。
  - 放回兩批，codegen、cargo、server、bridge、UBT 都通過。live 的 om_bridge.h 與 cbindgen 輸出一致。
- **實機**（role 自動駕駛 420 秒，`target/lineC-itemcue2/run`）：bot 使用道具主動時，p1 的 UE 一共播了 50 次：火之卷 21、燒酒 17、兵法火之卷 12，每次都是 `played=1`。這次沒有截到 cue 那一瞬間的畫面，證據是 log。
- **缺口**：
  - 道具 cue 只在使用者身上播；`at = "target"` 的 cue（例如法術書 spell_book_hit）因為施放事實不揭露目標，沒有播。
  - 狀態的 v3 `cue`（燒酒和清酒的光環、火之卷 overhead 等）只有在英雄 presentation 有 aura 對照時才播，英雄的狀態也一樣。這要另外做「狀態 cue 對照」：codegen 加 buff 到 cue 的表，UE 在 buff 存在期間播放。

## 2026-10-30 早上（history-nobu 工作線 C：金袋和變形外觀用基本形狀、4 招直線預覽實機、換模型；已放回 live）

- **基本形狀道具**（主 session 指示不花 Tripo 點數）：
  - 新增 `scripts/prop_meshes.lua`（資料單一來源，有測試 8 項），以及 `OmPropMeshCommandlet`（`-run=OmPropMesh -spec=`）。
  - commandlet 把 `/Engine/BasicShapes` 的零件合成一個 static mesh；每個材質槽是 BasicShapeMaterial 的 Color 實例。
  - 金袋 `SM_gold_bag`：world_units 新增 `item_money`（Creep，catalog 64000，高 30）。codegen 已產生對應的 class。
  - 金袋的實機驗證做不了：持有 C06T 的石川五右衛門還沒上架。目前的證據是 UE 測試 `Om.Runtime.PropMesh` 和 capture 截圖。
- **換模型（hex）**：
  - v3 狀態 `hex` 時，單位自己的 mesh 隱藏，改顯示共用青蛙 `SM_hex_critter`；狀態結束就還原。
  - `Om.Runtime.StatusLook` 驗證：加上狀態後變青蛙、本體隱藏；結束後恢復原狀。
- **4 招直線預覽**（聚光燈，`target/lineC-vector/spotlight3`、`spotlight4`）：
  - 原本 autopilot 按下技能鍵的下一個 tick 就確認，游標的地面標記還沒建立，預覽從來沒畫出來。
  - 改成聚光燈施放時先瞄準 0.6 秒，預覽開啟後再送一次游標移動。
  - 結果：
    - b08_fang_slash：frame 100，從淺井長政往敵人方向的直線膠囊，「射程內 · 直線光束示意 211/1100」。
    - b08_sky_fang：frame 727，提示 215/3000。射程太長，畫面上只看得到膠囊的一段弧。
    - a34_frost_breath：frame 465，240/800。
    - 截圖都親自看過。
  - a24_slaughter_shot 的佐久間盛政還沒上架，無法實機驗證。
  - 預覽走的是既有的 swept path（ability catalog 的 swept width）。v3 的 `vector_length` 只用在兩點式的 vector 施放。
- **放回**：world_units、commandlet 和測試、hex 外觀、autopilot，各次 land 的 codegen 和 UBT 都通過。資產直接寫進 live Content（影子的 Content 連到 live）。

## 2026-10-30 清晨（history-nobu 工作線 C：v3 target 型別預覽、金袋參考圖）

- **v3 target 型別**（回覆線 A，已放回 live，UBT 通過）：
  - `OmCastTargeting::ParseType`：direction 和 tree 當 point，unit_or_point 當 unit，其他新型別仍是 Other。
  - direction 若帶 `vector_length`，畫成從施法者出發、同長度的直線（和 vector 技能同一套預覽）。
  - 測試：`Om.Runtime.CastTargetingCatalog` 通過。
  - UE 的游標類型仍讀 content 的 target_type。
- **金袋外觀**（線 gamemode 要求，`item_money`，C06T 豪奪）：
  - Grok 參考圖已完成，放在 `omfue/SourceArt/Structures/TripoStaticV1/gold_bag/reference/`，已記入 asset-ledger。第一張有內框，退回 1 次。
  - Tripo 建模（約 25 點）和下載 FBX 要等使用者同意。拿到模型後，在 world_units.lua 加靜態模型的一列並 import。

## 2026-10-30 清晨（history-nobu 工作線 C：執行期呈現事實——地面區域、繫繩、幻象、夜晚——從 host 做到 UE；E247，已放回 live）

- **資料來源與揭露**：
  - replica 拿不到 buff 的 payload，所以改由權威端產生（E247）。
  - visibility.rs 對每個實體算出 `runtime_fact_state`：
    - 它握有的 `damage_zone`（圓或膠囊，含獨立區域）；
    - 身上的 `__tether_v1` 繫繩（來源記 canonical id）；
    - 有沒有 `illusion` 狀態。
  - team_projector 先把這個元件從 replica 基線和 checkpoint 拿掉，每個 frame 再對每個已揭露的實體送一個隊伍事件（`0x5246_0001`）：
    - 繫繩來源換成該隊的 replica id 和 epoch，**兩端都揭露才送**；
    - 幻象旗標**只送給同隊**；
    - key 依隊伍加鹽，兩隊之間無法對照。
  - 夜晚：每個 MOBA tick 送公開 Hud 指標 `NIGHT_METRIC_ID`（剩餘夜晚 raw，白天為 0）。目前 `temporary_night` 還沒有產生者，只做好接收端。
- **傳遞路徑**：
  - replica_host 保留最近一個 frame 的事實；收到含夜晚指標的 frame 才更新，rebase 時清空。
  - presentation_bridge 填入 proto 新欄位 `TeamPresentationSnapshot` 29～32（ground_zones、links、illusions、time_of_day），既有欄位不動。
  - bridge 在 `OmFrameHeader` 尾端新增 `OmGroundZone`、`OmLink`、幻象陣列和 `time_of_day`；header 816 → 864 bytes。
  - UE `FOmRuntimeFacts::FromFrame` 交給 `FOmRuntimeFactsPresenter`，由 OmWorldBridgeActor 每個 frame 呼叫：
    - 區域每 1.5 秒重播一次 cue；目錄裡沒有這個 cue 時，改用通用的 `ground_damage_zone`。
    - 繫繩每 0.5 秒拉一次光帶。
    - 幻象套金色 overlay。
    - 夜晚把地圖的方向光調到 0.35 倍。
  - 新的入口 `AOmUnitActor::PlayRuntimeFactCue` 直接查 cue 目錄，不經戰鬥 epoch 的閘門。
  - `cue_vfx.lua` 的 `M.RUNTIME_FACT_CUES` 產生兩個通用 cue：`ground_damage_zone`（Area 環，1.6 秒）和 `runtime_tether`（Link 光帶）。DefaultGame.ini 同步加入。
- **測試**：
  - omoba-core：`runtime_fact_state` 3 項，以及 team_projector 的 `runtime_facts_reach_each_team_as_events_never_as_replica_components`（兩隊、來源隱藏、幻象只給同隊）。全套 1376 項通過。
  - client-runtime：`runtime_facts_become_zones_links_illusions_and_night` 通過，共 167 項通過。另有 1 個失敗 `owner_shop_ready_keeps_epoch_slots_and_catalog_only_buy_wire`（重複配方 3≠1），未改的 live 一樣失敗，和這次無關。
  - bridge：`runtime_facts_reach_the_frame_and_drop_rows_without_entities` 通過，header 大小斷言已更新，共 153 項通過。
  - cue_vfx_test：55 項。
  - UE：`Om.Runtime.RuntimeFacts`、`RuntimeFactsFrame`、`CueCatalog`、`CueCatalogPresentation`、`GroundZoneStatus`、`StatusLook` 全部 Success。
- **放回**：land_to_live 21 個檔，codegen、cargo、server、bridge、UBT 全部通過。第一次 UBT 因 struct 沒有匯出而連結失敗，已修正（E247）。
- **實機驗證**（各局都帶時限並等機器鎖；UE 用影子 `target/ue-shadow-c`；Rust 執行檔用自己的 `target/lineC-bins`，因為共用的 release exe 被別的程序鎖住）：
  - **繫繩**：阿市聚光燈（`target/lineC-facts3/spotlight/oichi`）。光鍊罰則命中敵方後，client 印出 `runtime facts: 2 event(s)`，UE 印出 `OM_RUNTIME_FACTS links=1`，約 3 秒後消失。
    - 第一次實機事實有到，光帶卻沒畫出來：cue 帶的是 tick 0，被戰鬥視覺池丟掉（E247）。
    - 改成帶 frame tick 後，frame 120 截圖看得到阿市與敵人之間的淡紫光帶（已親自看過）。
  - **地面區域**：玉子線上自動駕駛 300 秒（`target/lineC-facts4/tamako-lane5`）。爆裂箭鋪火時，UE 每段約 15 秒印出 `zones=1`。
    - 截圖 shot-007：沿箭路出現一排環，HUD 同時顯示「持續區域（剩餘12.2秒）」（已親自看過）。
    - 中途改了兩件事：
      1. 線狀區域原本畫成中點的一個巨大圓環，看不到；改成沿線一排、各為區域半徑的環，最多 12 個。
      2. 非呈現的 control frame 不再清掉事實；原本每 0.5 秒會掉一格。
    - 通用區域的環色改成橘紅。
  - **幻象、夜晚**：上架英雄沒有會產生它們的技能，`temporary_night` 也還沒有產生者。改由 Rust 測試（team_projector 兩隊、presentation_bridge 夜晚）和 UE 測試（金色 overlay、方向光 0.35 倍）驗證。
  - 診斷 log 保留：client 的 `runtime facts: N event(s)`，UE 的 `OM_RUNTIME_FACTS zones= links= illusions= time= played=`。
- **沒做**：
  - model_override（B 沒排程）。
  - 聚光燈 autopilot 對玉子爆裂箭（方向技）的施放會被跳過，屬於 autopilot，另案。

## 2026-10-30 凌晨（遊戲模式 E187 續：host 端砍樹、nobu 完整量測、UE 結果畫面複驗；E242，已放回 live）

- **host 端砍樹（已放回 live，10 個檔，codegen、cargo、server 通過；細節 errors.md E242）**：
  - `Cx::destroy_trees` 不再是空操作。b04_fire_blast、a28_heaven_fire 等產生的技能呼叫後，下一個 tick 開頭，點在半徑內的樹倒下，碰撞與視野都更新；300 秒後重生（原作 BuildingHelper）。
  - 變動用 AllPlayers 的 Hud fact 送到每一隊 replica，在同一步套用；局中重新 bootstrap 也能還原倒下的樹。
  - 測試：omoba-core `tree_cut` 6 項；base_content `tree_cut_replica` 對拍（停用 replica 套用時會失敗）；omoba-core 1357 項全過。base_content 有 26 個失敗，基底原本就有，和這次無關。
  - 已通知 line-a-codegen 從 coverage 報告移除這兩項。
- **nobu 完整量測**（`runs/t11nobu6`，3 局並行，沒有和 UE 局同時跑）：3/3 打完，40.7／52.7／57.3 分（中位 52.7），三局都是隊伍 2 勝，隊伍 1 英雄死 71～87 次。nobu 的局長和一面倒還要調。
- **UE quick 結果畫面複驗（`target/e187/ue-quick10`，線 C 修正之後）**：tick 20574（5.7 分）自然結束；印出 `OM_MATCH_RESULT_UI ... outcome=Defeat`，結果畫面有出現並截圖（result-p1.png，已親自看過）；啟動器正常收尾、清理成功，不是被時限收掉。

## 2026-10-30 凌晨（history-nobu 工作線 C：第 2～9 批呈現盤點）

- 重新產生 `m6-batch2..9-presentation.md`：
  - 頭像：82 位都是原作圖或生成圖，沒有佔位。
  - 技能圖示：每位英雄都是「原作或生成／全部」相等。
  - 狀態說明：每位英雄都是「有說明／全部」相等。
  - cue：視覺 cue 全部有 Niagara（共用形狀系統）；只有 sound 與 gesture 沒有。
- 指示器：
  - 遊戲的施放輸入與指示器依 runtime catalog 的 target kind（`EOmGameplayInputTargetKind`）決定，v3 的 `target.type` 只用在說明框的距離預覽（`OmCastTargeting`）。
  - v3 裡 UE 預覽還不認得的型別有三種：`direction`（6 招）、`unit_or_point`（3 招）、`tree`（2 招）。它們上架時由工作線 A 的產生器對應到既有的 target kind，UE 不需另做。
  - 若產生器新增 target kind，再補 UE 預覽。
- 剩下要等 runtime 的：分身、隱身幽影的實機效果、地面區域、繫繩、日夜。UE 呈現器已放回 live，等 B 的欄位。

## 2026-10-30 凌晨（history-nobu 工作線 C：cue 特效改成 6 個共用系統，339 MB → 3.5 MB；已放回 live）

- **做法**：
  - 每種形狀一個共用 Niagara 系統，放在 `/Game/Omoba/VFX/CueShapes/NS_shape_<形狀>`，共 6 個：ring、aura、buff、burst、trail、slash。
  - commandlet 的 `-shapes` 模式用 NiagaraEditor 的 stack API，把每個 emitter 的 InitializeParticle Color 連到 user parameter `User.Tint`。
  - 每個 cue 的顏色由 commandlet 算出，寫到 `-tints-out`；參考圖取發光色，原作路徑取關鍵字色。
- **cue 設定改成「形狀＋參數」**：
  - `DefaultGame.ini` 的 570 筆 `CueOverrides` 都指向共用系統，加上 `EffectTint`（顏色）與 `EffectScale`（大小）。
  - 遊戲在 `CatalogCue` 產生特效時，設定 `Tint` 並依 `EffectScale` 縮放元件；方向沿用施放方向的旋轉。
  - `FOmCueOverride` 新增 `EffectTint`、`EffectScale`。
- **體積**：`omfue/Content/Omoba/VFX/Cues` 的 570 個資產（339 MB）已從工作目錄刪除，現在 CueShapes 只有 3.5 MB。
  - 注意：那 570 個資產已在 omfue 的 9fa7a28 commit 裡，歷史仍保留 339 MB；這次刪除需要主 session 一起 commit。
- **截圖**：`target/cue-vfx/shared1/shapes-00.png`（遊戲實際路徑，每類 2 個）。
  - 看過了，同一個 ring 系統分別帶出白色（a15e_moonfall）和粉紅（a25d_message），顏色參數有生效。
  - 色調比逐 cue 版本淡一些：只給色相，亮度取範本本身。
- **修正我造成的回歸**：`Om.Runtime.CueCatalog` 原本假設 `a01e_net` 沒有專案覆寫；我把第 1 批原作 cue 加進設定後，它就一直失敗。改成「有覆寫時必須指定特效」，Success。
- **測試**：`cue_vfx_test` 53 項、`CueCatalog`、`CueCatalogPresentation`、`M6PresentationFallbacks`、`CueShapeSheet` 都 Success。
- **放回 live**：7 檔（commandlet、`OmEditor.Build.cs` 加上 NiagaraEditor、`OmCueCatalog.h`／`.cpp`、`OmUnitActor.cpp`、`OmCueCatalogTests.cpp`、`DefaultGame.ini`），codegen＋UBT 通過。

## 2026-10-30 凌晨（history-nobu 工作線 C：砍掉的樹從畫面移除；已放回 live）

- **資料流**：
  - replica 世界的 `tree_cut::ReplicaTrees.fallen`（line-gamemode 的 E242）由 `SpecsDisclosedWorldStepper::fallen_trees()` 讀出。
  - replica host 把它做成本地呈現事件（`FALLEN_TREES_EVENT_KIND`，不上線路），和迷霧格同一種做法。
  - presentation bridge 解成 `TeamPresentationSnapshot.fallen_trees`（proto 新欄位 28）。
  - UE bridge 畫地圖樹時跳過這些索引，未知的索引忽略。
- **晚進場**：replica 從開局資料重建 fallen 集合（`cut_set_of`），所以晚進場也正確。
- **放回 live**：7 檔（`proto/game.proto`、`generated/game.rs`、`filtered_specs.rs`、`replica_host.rs`、`presentation_bridge.rs`、bridge 的 `driver.rs` 與 `lib.rs`），codegen、cargo、server、bridge 檢查都通過。
- **測試**：bridge 的 `public_map_trees_reach_the_renderer_with_or_without_fog` 加了「倒一棵樹、未知索引被忽略」，通過；client runtime 的 presentation 測試 45 項通過。
- **還沒驗證**：實機局裡實際砍樹的畫面。自動駕駛不一定會放砍樹技能，等有砍樹的英雄上架後再拍。

## 2026-10-30 凌晨（history-nobu 工作線 C：第 1～9 批所有視覺 cue 都有特效；已放回 live）

- **第 1～9 批的原作 cue**：
  - 對到原作 Dota／nobu 粒子、但素材沒有匯入的視覺 cue（effect、aura、projectile、impact、area、link、channel、summon；sound 與 gesture 不算），原本都播通用佔位。
  - `cue_vfx.lua --batches 1,…,9` 依原作粒子的路徑字詞決定形狀（和參考圖描述同一套規則）與顏色（`M.PATH_COLORS`：火、雷、冰、毒、血、聖光、暗、水、土、風），用同一條 commandlet 產生 Niagara。
  - 有審過參考圖的 cue 一律以參考圖為準。
  - **結果**：570 個 cue 有特效（73 個依參考圖、497 個依原作路徑），`DefaultGame.ini` 的 `CueOverrides` 有 570 筆。
- **截圖**（遊戲實際路徑＋地面 55° 斜視角）：
  - 第 1 批 55 個原作 cue：`target/cue-vfx/b1orig/shapes-00..04.png`；
  - 第 1～9 批抽樣 12 個：`target/cue-vfx/all9sample/shapes-00.png`。
  - 都看過了，光環、光團、光帶、地面環照形狀分得開。
  - **限制**：很多原作路徑只有英雄名（例如 hero_xxx），沒有能判斷顏色的字，所以落在預設的米白色；光環的地面環一律用 aura 這個 kind 的綠色。
- **大小問題**：每個 cue 都是一份複製的 Niagara 系統，`omfue/Content/Omoba/VFX/Cues` 共 339 MB（570 個）。
  - 較好的做法：每種形狀共用一個系統，顏色走 user parameter。
  - 這需要在 Editor 把範本的顏色模組綁到 user parameter，排進 M8 美術打磨。
- **測試**：`cue_vfx_test` 51 項通過。放回 live 的是 `DefaultGame.ini`；資產直接寫在 live 的 Content。
- **M8 美術打磨待辦**（主 session 決定）：
  - trail 用真正的 Ribbon renderer、slash 用弧形 mesh 或 velocity-aligned sprite；
  - 依形狀共用 Niagara 系統、改用 user parameter 顏色，縮小資產體積。

## 2026-10-30 凌晨（history-nobu 工作線 C：拖尾與斬擊的方向光帶；6 類一眼分得開；已放回 live）

- **光帶沒畫出的原因**：
  - 光帶本身有配置出來（自動化確認 instance、顏色、alpha 1）。
  - 對照表的暖機只用到地面環；第一次用到光帶時，M_Ribbon 的 shader 還沒編好，那張就是空的。換順序讓光帶第二次出現就看得到。
  - 修正：暖機時三種佔位形狀（環、光帶、圓盤）各畫一次。
  - 遊戲中只有第一次出現時可能晚一點；cook 版本 shader 是預先編好的。
- **光帶改貼地**：原本畫在離地 80 cm 的空中，從遊戲斜視角看不出方向。改成和地面環一樣貼地（`GetGroundOverlayZ`），從施法者拉到目標。
- **對照表**：`target/cue-vfx/shapes12/shapes-00.png`，遊戲的實際路徑，地面上 55° 斜視角，每類 2 個。看過，6 類一眼分得開：
  - 增益：光團；
  - 光環：施法者腳下的綠環加光點；
  - 地面環：目標的環加環形粒子；
  - 拖尾：細光帶，從施法者到目標；
  - 斬擊：寬帶，沿技能方向；
  - 爆發：目標的光團。
- **還沒做**：trail 和 slash 的 Niagara 本身仍只在目標點閃一下，方向由貼地光帶表現。要做成真的 Ribbon 拖尾或弧形 mesh，得在 Editor 為這兩類做專用 emitter；commandlet 目前只能調引擎範本的常數。
- 放回 live 2 檔（`OmUnitActor.cpp`、對照表測試），codegen＋UBT 通過。

## 2026-10-30 凌晨（history-nobu 工作線 C：nobu 的樹在 UE 畫出來、cue 形狀第三版；已放回 live）

- **樹**（已放回 live）：
  - bridge 原本只在沒有 fog grid 時送樹，而且只送 demo 迷霧的樹。
  - 改成：有公開地圖時，就把地圖的靜態樹（`MobaMapConst::trees()`，nobu 1,564 棵）放進 `tree_occluders`，有迷霧也送；樹和地形一樣是公開幾何。
  - UE 原本就會無條件畫 `tree_occluders`，所以 UE 不用改。
  - 新增 bridge 測試 `public_map_trees_reach_the_renderer_with_or_without_fog`，通過。
  - **實機**：`target/tooltip/nobu-trees2`（420 秒時限，nobu、自動駕駛）。截圖 shot-002、012 都看得到樹，ue-nobu3 時是 0 棵。
  - **還沒做**：
    - 砍樹後的移除：要等 line-gamemode 的 destroy_trees 提供已砍的樹（建議以樹的索引當公開事件，bridge 據此過濾），已通知。
    - 營地：野怪是一般單位，在視野內照常畫出、迷霧下隱藏，符合揭露政策。營地本身沒有靜態標記；要的話，需要在 frame 加營地陣列（改 ABI），另案。
  - **收尾問題**：這局結束時，launcher 等不到 UE 結束（15 秒逾時）。鎖已正常釋放，留下的 UE 由我手動結束。
- **cue 形狀第三版**（已放回 live）：
  - `FOmCueOverride` 新增 `PlaceholderShape`、`PlaceholderAnchor`、`PlaceholderSizeCm`、`PlaceholderSeconds`，cue 可以指定通用佔位的形狀與錨點。設定由 `cue_vfx.lua` 的 `M.PLACEHOLDERS` 產生：ring 在目標畫環、aura 在施法者畫環、trail 與 slash 從施法者拉光帶到目標。
  - commandlet 支援逐 emitter 精確設定模組參數（`set`）與 local space。
    - ring 與 aura 把粒子放在壓扁的球面上（環形）。
    - trail 與 slash 改用 DirectionalBurst 範本（錐形噴發加拖尾 ribbon），錐軸是施放方向。
  - **新的對照截圖**：`Om.Runtime.CueShapeSheet` 走遊戲的實際路徑（單位的 `OnAbilityCue`，Niagara 加上疊加的佔位），在地面上用 55° 斜視角拍攝，每類 2 個。
    - 結果：`target/cue-vfx/shapes4/shapes-00.png`。
    - **看得出來的**：地面環（a15e_moonfall、a25d_message）是環；光環（a05d、a20t）繞著施法者，還有綠色地面環；增益與爆發是光團。
    - **還不行的**：trail 與 slash 在目標只剩一個亮點。佔位光帶已配置（自動化確認 instance 在 (175,0,80)、3.5×0.3），但截圖裡沒畫出來，原因還沒查清；DirectionalBurst 的錐形速度沒有可調的強度常數，拉不出拖尾。
  - **測試**：`cue_vfx_test` 47 項、`CueCatalog`、`CueShapeSheet` Success。放回 live 5 檔（codegen＋UBT）。

## 2026-10-30 凌晨（history-nobu 工作線 C：cue 特效依形狀分 6 類；已放回 live）

- 主 session 看了上一版總表：每個 cue 都是同一種「光球團＋向上火花」，分不出種類。這一版依形狀分 6 類。
- **做法**：範本仍是 SimpleExplosion，由 `scripts/cue_vfx.lua` 的 `M.SHAPES` 逐 emitter 改造（關掉某個 emitter、重力、粒子數、大小、壽命、依軸的速度），commandlet 照 spec 套用。
- **6 類**：

  | 形狀 | 數量 | 外觀 |
  |---|---|---|
  | ring | 18 | 地面環或衝擊波：只留火花，沒有重力、數量 3 倍，平鋪成一大片 |
  | aura | 11 | 持續光環：小光團加上慢慢上飄的光點，時間較長 |
  | buff | 13 | 身上增益：光柱往上升 |
  | burst | 17 | 衝擊或爆炸：保持範本原樣 |
  | trail | 10 | 投射物或繫繩 |
  | slash | 4 | 斬擊、錐形、吐息 |

  - 分類依 cue kind 與參考圖的描述（整字比對），不分英雄。
- **截圖**：`target/cue-vfx/cap-all7/sheet-00..06.png`。鏡頭改成從施放方向的側面 45° 俯視。我看過了：ring、aura、buff、burst 四類一眼分得開。
- **還沒解決**：trail 與 slash 的 Niagara 部分仍是一團。
  - 原因：SimpleExplosion 的火花是全方向發射，「依軸縮放速度」對它沒有作用。
  - 目前方向靠下面疊的通用光帶表現（這兩類都設了 `bKeepPlaceholder`）。
  - 要真正拉長，得換一個有方向的 emitter 範本，或在 Editor 手做這兩類。
- **測試**：`cue_vfx_test` 39 項、`CueVfxCapture` Success。
- 放回 live 3 檔（commandlet、截圖測試、`DefaultGame.ini`：43 個 cue 疊加通用佔位），codegen＋UBT 通過。73 個 Niagara 資產已重建在 live 的 `omfue/Content/Omoba/VFX/Cues/`。
- **B 的回覆**：runtime 呈現的欄位照提案採用，記在共用資料夾的提案文件。links、ground_zones 排在 B 的 M5 host 元件之後；放回時 B 會通知。

## 2026-10-30 凌晨（history-nobu 工作線 C：晚進場時結算畫面不出現；已放回 live）

- **現象**（line-gamemode 查到）：
  - UE 晚進場時，第一幀就已經是 phase=2（比賽結束）。
  - `SetMatchResultState` 在面板還沒排版時，不會印 `OM_MATCH_RESULT_UI`（finish observer 等的就是這一行），也不截圖。
  - payload 之後不再變，所以不會再判斷：程序不會自己結束，只能等時限收尾。
- **修正**（通用）：新增 `bMatchResultPresented`，表示結算該顯示，而且面板已經排版。還沒達成時，`NativeTick` 每幀用目前的 match state 再跑一次 `SetMatchResultState`，不依賴 payload 變化。
- **測試**：新增 `Om.Runtime.MatchResultAfterLateJoin`，模擬「第一幀就已結束」。
  - widget 在 world 裡；沒有 world 的 widget 不會 tick，遊戲中的 HUD 一定有 world。
  - 驗證只靠 widget 自己 tick，不送新的 state，就會完成呈現。
  - 既有的 `NativeMatchResult`、`MatchTermination*` 都 Success。
- 放回 live 3 檔（codegen＋UBT）。
- **實機已驗證**（line-gamemode，ue-quick10）：5.7 分自然結束後印出 `OM_MATCH_RESULT_UI`（outcome=Defeat），結果畫面有出現也截到圖；啟動器正常收尾，不是被時限收掉。

## 2026-10-30 凌晨（history-nobu 工作線 C：runtime 事實的 UE 呈現器；已放回 live，等 B 的欄位）

- 新增 `FOmRuntimeFactsPresenter`（`OmRuntimeFacts.h`），照提案介面（共用資料夾 `line-c-runtime-presentation-proposal.md`）呈現：
  - **持續地面區域**：每 1.5 秒以施放者為擁有者重播區域的 cue。走既有的 cue 路徑，Niagara 加上地面環。
  - **繫繩**：每 0.5 秒重播一次，從來源到目標畫光帶；任一端不在場就不畫。
  - **分身**：疊上金色的共用幽影材質（`AOmUnitActor::SetIllusionLook`）；隱身的青色優先。
  - **日夜**：夜晚把地圖的方向光降到白天的 35%，回到白天就恢復。
- 沒有資料時什麼都不做。
- **還沒接上**：frame 解碼。B 還沒回覆欄位名稱；提案已補 `ground_zones.source`，B 放回 schema 之後在 WorldBridgeActor 接上，再用實機局驗證。
- 測試 `Om.Runtime.RuntimeFacts` Success；`StatusLook`、`CueCatalog` 也 Success。放回 live 5 檔（codegen＋UBT）。

## 2026-10-30 凌晨（history-nobu 工作線 C：73 個 cue 特效、隱身幽影；已放回 live）

- **73 個特效 cue 都有真正的 Niagara 特效**，取代通用佔位：`/Game/Omoba/VFX/Cues/NS_<cue>`，`DefaultGame.ini` 的 `CueOverrides` 對應。
  - **做法**：
    - 每個 cue 都從引擎範本 SimpleExplosion（柔和光核加火花）複製；
    - 依審過的參考圖取主色，把色相飽和度拉高後套用；
    - 依 cue kind 與參考圖的描述決定大小與時間。
  - **疊加通用佔位**：地面環類、投射物、連線與方向性的 cue 設 `bKeepPlaceholder`，Niagara 之外也畫原本的地面環或光帶，形狀與方向由它表現。
  - **捨棄的版本**（截圖看過）：RadialBurst 只是稀疏的細火花，DirectionalBurst 只有幾條細線，都不像參考圖。
  - **限制**：所有特效都是同一種爆發形狀，差別只在顏色、大小與時間；離參考圖的造型（火柱、龍捲、地裂）還有距離。要更像，得在 Editor 為各類造型做專屬的 emitter。
- **截圖驗證**：
  - `Om.Runtime.CueVfxCapture` 走遊戲的 `OmCue::Resolve` → Niagara，在遊戲世界以 45° 斜視角截圖。
  - 73 個都有畫面（每張 1000 個以上的亮像素），並輸出總表 `target/cue-vfx/cap-all3/sheet-00..06.png`，我逐張看過，顏色都對得上參考圖。
  - 第一次 SceneCapture 會是黑的，測試會先暖機一次。
  - **沒做**：實機局截圖。第 1～9 批英雄還沒上架，自動駕駛放不到這些技能。
- **隱身幽影**：狀態帶 `invisible` 時，模型疊上 `M_OmStealthOverlay`（半透明的青色 fresnel 邊光），狀態結束後移除。
  - 材質由 `OmCueVfx -stealth-material` 產生。
  - 測試 `StatusLook` Success。
- **放回 live**：11 個檔，codegen＋UBT 通過。
  - 程式：commandlet、截圖測試、`OmCueCatalog` 的 `bKeepPlaceholder`、`OmUnitActor`、`OmStatusLook`、`DefaultGame.ini`。
  - 資產：73 個 Niagara 系統與 1 個材質，直接寫在 live 的 `omfue/Content/Omoba/VFX/`。
- **事件**：卡住的 UnrealEditor-Cmd（PID 42756）在約 00:35 自行結束。之後 UE 啟動恢復正常（約 1 分鐘）。

## 2026-10-30 凌晨（history-nobu 工作線 C：not_on_minimap、cue 特效管線、runtime 呈現介面）

- **not_on_minimap**（已放回 live）：
  - 小地圖每幀依單位的狀態判斷（`FOmTooltipCatalog::FindStatesForBuff`，hidden 狀態也算），帶這個 state 的單位不畫 marker，不分敵我。
  - 測試：`StatusLook`；既有小地圖測試 4 項都 Success。
- **cue 特效管線**（在影子專案，還沒放回）：
  - `OmCueVfx` commandlet：複製引擎的 Niagara 範本，依審過的參考圖取主色（最亮、最飽和的 2% 像素），再依 kind 縮放。
  - `scripts/cue_vfx.lua`：產生 spec 與 `DefaultGame.ini` 的 `CueOverrides`。
  - `Om.Runtime.CueVfxCapture`：走遊戲的 `OmCue::Resolve` 產生特效，以 SceneCapture 截圖。
  - **第 1 批第一版不能用**：RadialBurst 只是稀疏的細火花，和參考圖差很多；holy_bolt 截圖全黑。
    - 新設計：主要改用 SimpleExplosion 並放大。
    - 地面環類加 `bKeepPlaceholder`：Niagara 加上原本的通用地面環。
  - 73 個都已按新設計排好（`target/cue-vfx/spec-all.json`）。新增 `cue_vfx_test`（7 項）。
- **隱身**：
  - 狀態帶 `invisible` 時，模型疊一層共用的半透明幽影材質（`M_OmStealthOverlay`，由 commandlet 的 `-stealth-material` 產生）。
  - 程式已寫在影子專案，還沒建置。
- **runtime 呈現介面**：提案已送 B（共用資料夾 `line-c-runtime-presentation-proposal.md`），等 B 回覆。
  - 提案內容：分身旗標、`ground_zones`、`links`、日夜、`model_override`。
- **協調**：
  - 依主 session 要求，暫停開 UE，讓遊戲模式拍實機局。
  - 我的一個 UnrealEditor-Cmd（PID 42756）卡住、無法終止，已回報主 session。
- 沒有 commit。

## 2026-10-29 深夜（遊戲模式 E187 續：野怪營地、樹、小兵成長、lifecycle；E234，已放回 live）

- **第 1 步　野怪營地與樹（已放回 live，22 個檔，codegen、cargo、server、UBT 通過）**：
  - 放回前 `check_live_consistent` 通過；t11 改的 21 個檔在 live 都還等於基底 b11。
  - nobu 的 24 營、68 隻原作中立單位，各自的 KV、vmap 點、死後 120 秒各自重生；牽引 1000；營地分邊，打野 bot 只巡自己這邊、不打魔王。
  - 1,564 棵樹擋路也擋視野（視野有分桶索引，答案同全掃描）。樹不會被砍。
  - 上次停下的 travel helper 有問題：把「被圍住／在地形裡」當成可達，6 個舊導航測試失敗，而且 nobu 變得很慢。改成「範圍內用放大的有界搜尋、範圍外只看目的地本身」，舊地圖答案不變（E234）。
- **第 2 步　中路加兵、兵營追加兵、建築回血**：第三批已放回（中路 4／3／3、兵營倒後 +60／+75／+120／+135 秒追加、大將塔與主堡每秒回 20、quick 照倍率），nobu 也繼承。這次補上原作的成長計數：所有兵種依足輕計數 `A_count` 成長（`wave_growth_offset`），晚期鐵炮、騎兵比之前強很多。
- **第 3 步　lifecycle**：`three_lane_60hz_full_filtered_match_lifecycle` 在影子 release 3 個 seed 都通過（約 16、14 分，上限 20 分），不需要再改 fixture。
- **量測**（release headless，quick 上限 1200 秒）：原陣容 12/12，中位 6.8 分（4.0–11.6）；對調 12/12，中位 6.1 分（3.9–8.4），雙方都推倒塔。nobu 每 tick 約 8.9 ms；60 分鐘的完整 nobu 量測還沒跑完（為了讓實機局有 CPU 而中止）。
- **UE quick 實機（還沒完成）**：
  - `target/e187/ue-quick4`、`ue-quick5`、`ue-quick6`：server 每次都在 tick 13299（3.7 分）自然結束，隊伍 2 勝，塔與主堡都倒；但 UE 引擎初始化花了 5～15 分鐘（上次 15 秒），進場時比賽已經結束，沒有截到局中畫面。
  - 原因：server 不等 renderer 就開局；同一時間另一個 session 在跑 d3d12 的 cue VFX 截圖 UE（不受實機局鎖限制），而且 ue-quick5 的 UE 被結束後卡在終止狀態。啟動中的 UE 幾乎不用 CPU，像是在等。
  - `ue-quick7`（C 已暫停，launch 帶 `--round-time-box-seconds 540`）：一樣卡在載入引擎 DLL 9 分鐘以上，時限到就自動收尾，鎖正常釋放。機器上還有一個無法終止的 UnrealEditor-Cmd（42756），被結束的 UE 也要很久才消失，看起來是 GPU 驅動層卡住，可能要重開機。UE 驗收先擱著。
  - **UE 的 tick 為什麼一直往上走、沒有結果畫面**（主 session 要求核對）：
    - server 在對局結束後仍照常送幀，世界時鐘繼續走、比賽狀態凍結，所以 UE 看到的 tick 會上升。這是既有行為：lifecycle 測試也檢查結束後 digest 不變。
    - UE 有收到結束：ue-quick4／ue-quick5 的第一個 `OM_MATCH_STATE` 就是 `phase=2 winner=2`。
    - 但沒有出現 `OM_MATCH_RESULT_UI`。對照 ue-quick3：結果面板是在比賽進行中、進入 phase 2 時顯示並截圖。`UOmCommandBarWidget::SetMatchResultState`（OmCommandBarWidget.cpp:2461）在面板還沒排版（尺寸為 0）時直接 return；只有 HUD payload 送來時才會再呼叫（OmPlayerHudOwnerComponent.cpp:986）。結束後 payload 不再變動的話，晚進場的 UE 就停在沒有結果畫面的狀態。finish observer 等不到結果，renderer 不結束，最後由時限收尾。
    - 這是推測，還沒有在 UE 裡驗證。UE 呈現屬於線 C：建議第一次排版完成後再判斷一次，例如在 NativeTick 裡等面板有尺寸再呼叫。另外，即使沒有晚進場，也最好讓 server 等 renderer 進場再開局。
- **UE quick 實機驗收（完成，`target/e187/ue-quick9`）**：
  - 卡住的 UnrealEditor-Cmd 結束後，UE 34 秒就進場。
  - launch 帶 `--autopilot lane_v0 --autopilot-shot-interval 45 --finish-timeout-seconds 540 --round-time-box-seconds 560`。前一局 ue-quick8 沒帶 autopilot，玩家席位閒置，也沒有截圖。
  - tick 14342（4.0 分）自然結束，隊伍 2 勝。13 座建築倒下，雙方都有，含兵營、大將塔、主堡。
  - 結果畫面「敗北」正常顯示並截圖（result-p1.png）。這局 UE 從開局就在場，所以沒碰到晚進場的結果畫面 bug。
  - replica mismatch 0。server 有一次 `SCRIPT_MODULES_HASH_MISMATCH` 拒絕加入，屬於握手，之後正常加入。
  - 截圖已親自看過：HUD 顯示「藍隊摧毀防禦塔」；小兵、英雄朝行進或攻擊方向。
  - 野怪有被打（狼、迅猛龍營地陣亡 10 隻）。4 分鐘的局內營地還沒到重生時間，重生由單元測試涵蓋。
- **UE nobu 灰盒（`target/e187/ue-nobu3`，480 秒時限，到時收尾）**：
  - UE 正常進場，autopilot 走上路，截到 17 張。
  - **樹沒有畫出來**（presentation `trees=0`）：bridge 只在沒有 fog grid 時才送樹（driver.rs:1021-1024），而且資料取自 runtime snapshot，不是地圖的靜態樹。nobu 的樹和 24 營要在 UE 畫出來，需要另外接線（UE 呈現）。
- **nobu 完整量測**（`runs/t11nobu5`，3 局並行，與 UE 局同時跑）：seed 1 在 40.7 分打完（隊伍 2 勝）；seed 2、3 撞到 4500 秒牆鐘上限。
- **待續**：nobu 的樹與營地在 UE 的呈現（bridge 從地圖取靜態樹，不受 fog 條件限制）；可砍樹（v3 的 destroy_trees）；晚進場的結果畫面 bug（已交線 C）。

## 2026-10-30（history-nobu 工作線 B：modify_attack、break；已放回 live）

- **modify_attack**（on_attack_windup 裡的 `crit_multiplier`，目前所有用例只有這個欄位）：envelope `__attack_modify`。前搖中、還沒發出的這次攻擊必定爆擊，倍率取已擲出的與新值較大者；攻擊發出後送來的不生效。kit 用 `cx.modify_attack_crit(attacker, multiplier)`。其他欄位未支援。
- **break**（被動失效，`passives_disabled` 同義）：ability_kit `passive_marker` 的 payload 加 `"__passive": true`。持有者帶 `break` 時：
  - BuffStore 的 stat 聚合（`stat_rows`：sum_add、checked_sum_add、product_mult、基礎攻擊間隔覆寫）不算學會的被動。
  - 狀態事件分派也不送給這些被動。
  - 道具的被動不受影響。
  - 已加進 STATE_EFFECTS。
- **set_display_stacks、passive:visibility**：都是呈現。呈現端的 buff 狀態目前刻意不帶層數，需要線 C 改格式，先不做。
- 測試：rules::attack 加 windup 中、發出後的 modify 驗證；`break_turns_learned_passive_stats_off`。omoba-core 1397 全過。
- base_content 另有兩項失敗，都不是這批造成的：
  - `omatsu_homing_slow_dot_and_cast_refund_keep_team_replicas_identical`：live 上同樣失敗，A34 換產生版後 replica 的冷卻值與 authority 不同，已交給 A。
  - `lua_generated_four_skill_hero_casts…`：只在影子失敗（技能數 116≠120），原因是影子同步後 A 又加了英雄 crate。

## 2026-10-30（history-nobu 工作線 B：wave2 host 元件：status.absorb、單位標籤、damage_ex_from_at；已放回 live）

- **status.absorb**（新模組 `absorb.rs`）：kit 先 `apply_status`，再 `cx.absorb(to, &status, amount, types, duration)`。host 記一列 `__absorb:<狀態 key>`。
  - 每個傷害封包減免後、一般 damage_shield 之前吸收；依 `types`（physical／magical／pure，空的表示全部）只吸收對應類型的份額。`Mitigated` 加了 `by_type`。
  - 盾用完就移除該狀態（連同只有它持有的共用 state）；狀態先被驅散或到期時，這列不再吸收。hp_removal 不被吸收。
  - 被狀態盾完全吸收的封包仍算命中。
  - 未支援：fraction、lethal_only、on_absorb、on_broken、phase ≠ post_mitigation。
- **單位標籤**：unit_attr `tag:<名稱>`，kit 用 `cx.has_unit_tag(u, "boss")`。boss 讀 UnitTags 或 UnitType::Boss，dummy 讀 UnitType::TrainingDummy；這個遊戲沒有 fountain、general 單位，一律回 false。
- **damage_ex_from_at**：帶 source 的傷害也能用 hp_removal、ignore_armor、credit。
- **status_resistance**（status 欄位 `status_resistance = "ignore"`）：host 早已支援 payload 的 `ignore_status_resistance: true`，只需要產生器寫進狀態 payload，已告知 A。
- 測試：`absorbs_its_types_until_broken_then_the_status_goes`；omoba-core 1395 全過。

## 2026-10-30（history-nobu 工作線 B：reveal.ignore_terrain（B08 最後一個阻擋）；已放回 live）

- reveal zone 的 payload 可帶 `"ignore_terrain": true`（`reveal_zone::with_ignore_terrain`）。`Zone` 與視野來源 `CommittedVisionSource` 加 `ignores_terrain`，視線判斷時跳過樹木與懸崖遮擋，草叢規則不變。desync hash 只在旗標為 true 時加欄位，舊的 zone hash 不變。
- kit：`cx.reveal_ex(at, radius, duration, all_teams, follow, ignore_terrain)`。A 的 `cx.reveal` 沒有改。
- 測試：visibility 的牆壁情境加一句「ignore_terrain 的同一個來源看得到牆後」。omoba-core 1394 全過。

## 2026-10-30（history-nobu 工作線 B：independent 實例 key 的 host 支援；已放回 live）

- A 的 `apply_status_instance` 會把實例寫成 `<runtime_id>#<n>`（n 從 1 遞增、不重用）。host 這邊：
  - `omoba_template_ids::instance_base`／`instance_number` 處理 `#n` 後綴。`runtime_id_matches`、狀態圖示查找（`status_buff_by_key`）、dispel 的類別查詢（`rule`、`status_ids`、`key_of_status`）都把實例當成它的 runtime id，所以實例有驅散類別、也有圖示。
  - 移除一個實例：envelope `__status_remove_instance`，移除 n 最小（最早）的那個，連同只有它持有的共用 state；kit 用 `cx.remove_status_instance(from, &status)`。
  - 讀取：ext op 10 `STATUS_INSTANCES`，kit 用 `cx.status_instances(unit, &status) -> u32`；has_status 就是 `> 0`。
- 限制：同一狀態的多個實例共用 `__ctl:<狀態 id>` 來源列。帶 states 的 independent 狀態，A 的產生器目前先擋下，需要時再改成每個實例一列。
- 測試：`independent_instances_keep_the_class_and_go_earliest_first`；omoba-core 1394、omoba-template-ids 27 全過。

## 2026-10-30（history-nobu 工作線 B：base_content 最後一項失敗；E258、E259，已放回 live）

- `piercing_hero_skills_on_magic_immune_heroes_keep_team_replicas_identical`：E226 讓 B29 的共用選取排除魔免，連帶讓穿透魔免的大地震撼選不到魔免英雄（E258）。No4 改用 `enemy_units_in_circle_with(.., true)`。base_content **590 個全過，0 失敗**（A 先前把 27 項降到 1 項）。
- E259：我新增的 `StatKey::SlowResistance` 跟既有的 `slow_resistance` 鍵同字串，在 final_move_speed 又縮一次減速，等於套用兩次。已拿掉，slow_resistance_pct 改為沿用既有的 damage_immunity::resist。
- 另外確認：C 回報 live 的 ability_kit 編不過（PurgeSpec 沒有 tags），是 land 進行到一半的短暫狀態，目前 live 可以編譯。

## 2026-10-30（history-nobu 工作線 B：status remove_on owner_death 與 taunt 結束；已放回 live）

- dispel Registry 從 catalog 讀狀態的 `remove_on`。單位死亡時（`handle_death`，該單位刪除前），`dispel::remove_owned_by` 移除它施加、且 `remove_on` 含 owner_death 的狀態（含只有這些狀態持有的共用 state），以及它施加的 taunt（嘲諷者死亡，嘲諷結束）。英雄死亡也走這條路徑。
- 其他 remove_on（death、unequip、attack、cast、channel_end）沒有動。
- 測試：`statuses_removed_on_their_owners_death`。omoba-core lib 1393 個全過（A 已修好 tether 測試）。
- 交給 A：B08 的 projectile 從一個點出發，模組 ability_projectile 歸 A（准入時以施放者位置為起點）；reveal.ignore_terrain 待確認歸屬。

## 2026-10-30（history-nobu 工作線 B：remove_status 的 tags／exclude_tags；已放回 live）

- `PurgeSpec` 加 `tags`、`exclude_tags`。dispel Registry 從 catalog 讀狀態的 `tags`；per-source key 先對回狀態 id 再查。kit 用 `cx.remove_statuses_tagged(from, StatusFilter{..}, tags, exclude_tags)`，`StatusFilter` 不變，原本的 `remove_statuses` 等同不帶 tags。
- 目前 live 的內容沒有狀態帶 tags（用到的 4 招、3 件道具都還沒上架），所以只用 catalog 片段測試：`purges_by_tags_and_exclude_tags`。

## 2026-10-30（history-nobu 工作線 B：__ctl 驅散回歸、set_ability_active、swap_abilities、on_order_targeted 事件點；已放回 live）

- **回歸修正（conformance 回報）**：04:07 那批把 `__ctl:` 列改用 runtime id。A34W、B29 地裂這類 runtime id 是共用 "stun" 的狀態，列名成了 `__ctl:stun`，dispel 取到共用 key 的 strong，basic 驅散移除不了它們的 basic 暈眩（8 個情境 pass→fail）。
  - codegen 的列名改回 v3 狀態 id。
  - dispel 查來源列的類別時，先用狀態 id，再用 runtime key。
  - `dispel::remove_status` 從 catalog 把 runtime id（含 `{caster}` pattern）對回狀態 id，再找來源列。
  - 新增測試涵蓋以上三點。
- **set_ability_active**（23 處）：`cx.set_ability_active(of, ability, active)` → envelope `__ability_active`，在英雄身上留永久列 `__ability_inactive:<ability>`，施放准入時以 CAST_REJECTED 拒絕。
- **swap_abilities**（13 處）：`cx.swap_abilities(on, from, to, duration, cooldown_policy)` → envelope `__ability_swap`。
  - `to` 取代 `from` 的欄位（Hero.abilities 就是欄位順序）；`to` 沒有等級時沿用 `from` 的。
  - cooldown_policy：continue 時各技能保有自己的冷卻；reset 清掉 `to` 的冷卻；freeze 沒有招式用到，不支援。
  - 有 duration 時用計時列 `__ability_swap_timer:<to>`，到期由 `ability_slots::settle`（每批結算後）換回。
  - 未做：欄位變動送到 client／UE 的呈現，是線 C 的範圍。
- **on_order_targeted 事件點**（線 A 的 status_event ORDER_TARGETED）：英雄接受攻擊指令、或施放以單位為目標的技能時，記一列 `order_targets::OrderTargets {tick, target, orderer, kind}`。dispatch 用 `order_targets::take` 取走；新 tick 記錄時丟掉舊列，不會累積。
  - 沒用 `ScriptEvent::Order`：它會產生呈現用的 visual event。
- **issue_order**：主 session 依 D7 決定只在 v3 有 2 招以上時開共用命令。統計結果：attack 30、stop 15、move 7、cast 2、attack_move 1、follow 1。stop、move 達門檻，建議由 A 加在 hero_command envelope（與 order_attack 同一處），已寫進共用筆記。
- **帶 status 的 limit**（independent 實例只移除一個）：產生器目前整個擋下 independent 疊加，實例 key 格式未定，先提案 `<runtime_id>#<序號>`、移除序號最小的，與 A 對齊後再做。
- 測試：`inactive_abilities_and_timed_swaps_round_trip`、`rows_of_the_current_tick_are_taken_once_and_older_ones_dropped`、dispel 兩項。omoba-core 只剩既有的 tether 失敗。

## 2026-10-30 清晨（history-nobu 工作線 B：本機 60Hz 雙人基線量測；set_mana、UNITS_IN_RANGE、CastTrace；已放回 live）

- **主 session 指派的 `verify_moba_local_baseline`**（run `m3p-b3-20261030`，量測前請 C、gamemode 暫停）：
  - 第一次被 C 的實機局佔住 live_match 鎖，這個腳本不能排隊；等鎖空出來才開始。
  - 結果未通過門檻：
    - server tick_compute 平均 13.63 ms（上限 5 ms），最大 134 ms。
    - UE game_frame_interval 最大 400 ms、presentation_work 平均 3.0 ms（上限 2 ms）。
    - client replica_step、IPC 都通過。
    - 另外有 5491 筆「unknown or wrong-scope OM_PERF record」錯誤：server 的 `tick_phase`、`observer_step`、`system_time` 紀錄，moba_performance_report 不認得，是收集器與報表的版本落差。
  - 每 tick 時間分布（tick_phase）：dispatcher 3.8 ms、visibility_wave_b 3.1 ms、script_dispatch 2.4 ms、frame_send 1.9 ms、repair_channels 1.2 ms。
  - **不能歸因到 M3'**：
    - 基準檔是 2026-10-06 凍結的，之後沒有同一工作量的 M3' 前實測可比。
    - 改比 e187 的 ue-quick 系列（同一種 UE 工作量，跨 M3' 前後）的 server tick_compute 平均：M3' 前 quick1 5.98、quick3 6.12 ms；M3' 後 quick4～10 是 16.59、11.50、9.75、17.59、5.20、7.73、6.10 ms。M3' 後最低的 5.20 ms 比 M3' 前還低，差異主要來自機器負載。
    - 這次量完時機器上仍有 7 個 rustc／UnrealEditor／headless 程序。
    - 再加上 headless 的交錯量測（同上一筆，IR 3.17 ms、產生版 3.13 ms），M3' 沒有退步。
  - 要得到可比的絕對數字，需要主 session 讓所有線同時停下再量一次；OM_PERF 報表的落差另外處理。
- **set_mana**（A34 急速冷卻）：閉合 envelope `__mana_set`（mana_burn.rs 的 `SetSpec`、`apply_set`），夾在 0 到法力上限之間，任何腳本情境都能用；kit 用 `cx.set_mana(to, value)`。`cx.burn_mana_from(source, to, amount)`：原作 ReduceMana 不記來源，效果與 burn_mana 相同。
- **UNITS_IN_RANGE**（ext op 9；op 8 給 A 的 ORDER_ATTACK）：`ExtValue::Units` 清單型別。依隊伍 ally（含自己）／enemy／both 篩選，近的在前，同距離依 entity id；其他條件由 selector 篩選。kit 用 `cx.units_in_range(center, radius, of, team)`。
- **CastTrace**（conformance 要的，`omoba-core runtime::native::cast_trace`）：只有世界插入 `CastTrace` 時才記錄。每列有 tick、caster、ability 與結果：Accepted、WindupStarted、Rejected(碼)、ScriptError{碼, Err 文字}。
- dodge_projectiles 的 from_team=any：host 原本就躲所有隊伍的追蹤投射物，不用改。
- 測試：`set_mana_clamps_to_the_pool_and_leaves_a_unit_without_mana`、`ext_reads_unit_ability_and_game_attributes`（加 UNITS_IN_RANGE）。omoba-core 只剩既有的 tether 失敗。
- 刪掉 `tools/ir_probe`（只剩空資料夾）。

## 2026-10-30（history-nobu 工作線 B：M3' ④ 受控效能量測；新 stat 三項，已放回 live）

- **M3' ④ 效能（受控）**：持 `performance`＋`live_match` 機器鎖（`target/m3p/perf5.lua`），release `moba-headless`，10 位英雄 role plan，600 秒／36000 tick，IR 版（④ 前，`perf-base`）與產生版（`perf-tree`）交錯 5 輪，看 `step_wall_ms_mean`：
  - IR 版：3.78／6.43／3.13／3.17／3.14，中位數 3.17 ms。
  - 產生版：4.71／3.10／3.17／3.07／3.13，中位數 3.13 ms。
  - 前兩輪有我自己的測試建置同時在跑。第 3～5 輪兩版都在 3.07～3.17 ms，**產生的 Rust 沒有比 IR 慢**。
  - 機器鎖擋得住其他量測與實機局，但擋不住其他 session 的建置，所以單輪偏高的數字不代表退步。
  - run_10000 走 omfx（已停止維護），仍以這個量測代替。M3' ④ 的驗收至此完成：5 局重播每 tick 相同，效能沒有退步。
- **新 stat**（StatKey 141～143，只往後加；`rules::vocab::STATS` 給產生器）：
  - `slow_resistance_pct` → `SlowResistance`：只縮小移速的負百分比（減速），正的加速不變。
  - `spell_lifesteal_pct` → `SpellLifesteal`：帶 SPELL 的傷害打在敵方非建築上，實際扣的血依比例回給來源。普攻不算。
  - `cast_point_reduction_pct` → `CastPointReduction`：施法時間倍率減去本值（下限 0.1）。
- 測試：`slow_resistance_and_cast_point_reduction`、`spell_lifesteal_heals_the_source_by_the_hp_lost`；script-abi 的 ALL 長度改為 144。
- 修正上一批（damage flags）漏改的 script-abi 測試 `damage_profile_rejects_zero_and_unknown_bits`：它把 1<<10 當成未知位元，改成驗 IGNORE_ARMOR／HP_REMOVAL 有效、1<<12 無效。

## 2026-10-30（history-nobu 工作線 B：damage flags 與 damage.credit；已放回 live）

- `DamageProfile` 新增旗標位元（只往後加）：`IGNORE_ARMOR`(1<<10)、`HP_REMOVAL`(1<<11)，與 SPELL 一樣在減免前事件後剝掉。
  - `ignore_armor`：`rules::damage::defenses` 的物理部分不看護甲。
  - `hp_removal`（付血）：`handle_damage` 不經護盾吸收；kit 不加 SPELL，不吃法術增幅。
- `damage.credit`：ext op `DAMAGE_CREDIT`(7) → `Outcome::ScriptDamageCredit`。只套用在下一個傷害封包（中間可隔一個 trace 標記）；`handle_damage` 從 `rules::damage::DamageCredit` 取出放進 `Packet::credit`，擊殺與助攻記錄跟著它。沒被取走的 credit 不會留到下一批。
- kit：`cx.damage_ex_at(ability, path, to, amount, kind, Dmg, DmgExtra { hp_removal, ignore_armor, credit })`。`Dmg` 不加欄位，因為產生器用字面值建構。
- 測試：`ignore_armor_hp_removal_and_a_credit_for_the_next_packet`。omoba-core 其他測試全過，只有 `tether_settles_edge_distance_far_root_and_root_damage_even_after_the_caster_dies` 失敗；它在 live 也失敗，是本批以外的既有問題。
- status 語意的分工判斷：`unique_group` 可由產生器在 payload 放 `__aggregation_family`（BuffStore 已有同族取最強）；`immune_to` 可由產生器在 apply_status 前靜態檢查 `has_buff`。這兩項不需要 host。`reapply_if_removed`（A22T、覺悟酒）需要 host 在驅散時判斷，而且要配合 `immune_to` 擋下重套，留待下一批。

## 2026-10-30（history-nobu 工作線 B：規則層狀態第 1 批；已放回 live）

- 新狀態（`rules::vocab::state`，BuffStore 的狀態 key 就是 v3 名稱）：
  - `disarm`：不能普攻（英雄 hero_tick、兵、召喚物 summon_target_allowed、腳本塔／召喚物 dispatch）；可以移動與施法。`BuffStore::is_disarmed` 也算 stun 與 hex。lane 塔照舊不吃控制。
  - `mute`：不能用道具（`apply_resolved_item_use`）。`is_muted` 也算 hex；暈眩不算（既有「被控仍可用道具」規則不動）。
  - `hex`：同時算 silence、disarm、mute；模型交呈現（線 C）。
  - `evade_disabled`：閃避歸零。`cannot_miss`：自己的失手率歸零，也無視目標閃避（damage_tick 的 `Rolls.true_strike`、projectile_tick 的 `UnitStats::evasion_against`）。
  - `attack_immune`：不是普攻目標（combat_acquisition、lane 選目標），已飛行的普攻落空；技能照常命中。lane 選目標順便排除無敵單位。
  - `attack_slow_immune`：負的攻速加成不算，攻速倍率不低於 1。
- 產生器可用的狀態（`STATE_EFFECTS`）一併補上 host 早已支援的 `physical_immune`、`melee_attack`、`ranged_attack`、`block_disabled`、`flying_for_pathing`、`invulnerable`、`command_restricted`、`untargetable_by_spells`（落在 `tag_untargetable_by_spells`）。
- 共用狀態跟著狀態走：codegen 的 `apply_status` 為每個持有共用 state 的狀態留 `__ctl:<runtime id>` 列（以前只有 stun／root／silence，且用 v3 id）；host `dispel::remove_status` 在腳本移除狀態時一起移除它的來源列，以及只有它持有的共用 state（別的狀態仍持有就留著）。修掉「remove_status 後 stun／physical_immune 等留到原本時間才消失」。dispel 查來源列的規則時 runtime id 與 v3 id 都認。
- 沒做：`blind`（原作 MODIFIER_STATE_BLIND 是失去視野，要接視野系統）、`break`／`passives_disabled`、hex 的移速。
- 測試：`rule_layer_states_change_accuracy_attack_speed_and_controls`、`removing_a_status_takes_the_shared_states_only_it_held`；omoba-core lib 全過。base_content 有一批既有失敗（live 同樣失敗，例如 `cast_windup_formal_60hz_defers_effects_and_cancels_without_resource_debit` 召喚數 0≠2），本批不增不減。

## 2026-10-30（history-nobu 工作線 B：ext 讀取 API；已放回 live）

- `GameWorld::ext` 新增三個 op（script-abi `ext.rs`，只往後加）：`UNIT_ATTR`(4)、`UNIT_ABILITY_ATTR`(5)、`GAME_ATTR`(6)，以屬性名稱分派，名稱常數在 `ext::{unit_attr, ability_attr, game_attr}`。不知道的名稱回傳錯誤；死掉或不存在的單位讀成 0／false／沒有單位。
- 單位屬性：level、str／agi／int（等級成長＋加成，與 attributes.rs 同一算法）、max_mana、is_illusion（狀態 `illusion`，新增 `rules::vocab::state::ILLUSION`，create_illusion 之後要掛它）、is_channeling（`ability_channel` 狀態）、is_invulnerable、is_invisible、is_creep、is_ranged、owner（召喚者）、attack_target、attack_speed_mult、projectile_speed、base_magic_resist、base_attack_range、cast_range_bonus。技能屬性：cooldown_remaining、is_ready（已學、冷卻好、有充能）。對局：is_night、time。
- kit：`cx.unit_num／unit_flag／unit_ref(unit, unit_attr::X)`、`cx.ability_cooldown`、`cx.ability_ready`、`cx.is_night`、`cx.game_time`；`ability_kit::unit_attr` 重新匯出。damage、attack_interval、attack_range、mana、armor、name 等已有 GameWorld 方法，不重複。
- 沒做：gold（經濟歸 line-gamemode）、dt（產生器用 tick 常數）、全圖／友軍範圍選取（下一批，需要回傳單位清單）。測試：`ext_reads_unit_ability_and_game_attributes`。

## 2026-10-30（history-nobu 工作線 B：remove_status 篩選、damage_from_at；已放回 live）

- `cx.remove_statuses(from, StatusFilter{..})`＋host `dispel::purge`（一次性 envelope `__status_purge`）：`dispel` basic／strong／all／all_debuffs／all_buffs、`only`、`team_of_source`、`except`、`states`、`limit`。all 不看類別；enemy 只移除施放者是敵方的（控制視為敵方 debuff）；共用控制照各狀態列決定。tags／exclude_tags／source_is／min_duration 尚未支援。測試：dispel 6 項。
- `cx.damage_from_at`（damage.source 也帶 trace 路徑）；`headless_hero_cast_tests` 的技能數斷言改成含英雄 crate。

## 2026-10-30（history-nobu 工作線 B：共用控制狀態依各狀態驅散、taunt；已放回 live）

- **共用控制的驅散**（conformance：30 個情境卡在共用 `stun` key）：BuffStore 一個 key 一筆，dispel 對共用 key 取最嚴格類別，所以 `dispel = "basic"` 的暈眩（A34W、C15T…）移除不了。現在產生碼套用帶 stun／root／silence 的狀態時另記 `__ctl:<狀態 id>`（`dispel::CONTROL_SOURCE_PREFIX`），dispel 依該狀態自己的類別判斷；共用 key 在所有持有它的狀態列都被驅散時才移除，還有一列存活就保留。沒有來源列的手寫 handler 暈眩照舊。產生碼對 handler 的重播比對忽略這個前綴（三組腳本情境仍每 tick 相同）。
- **taunt**（C06T 豪奪的強制攻擊，取代 issue_order）：`omoba-core/src/runtime/native/taunt.rs`＋`cx.taunt(to, by, duration)`。英雄立即被命令攻擊嘲諷者，持有期間拒絕擁有者的新指令（併入 command_restriction）。
- 測試：dispel 5 項（含新情境）、taunt、command_restriction、scripts workspace、omobab check；land 9 檔。

## 2026-10-30（history-nobu 工作線 B：GameWorld `ext` 延伸點與傷害 trace；已放回 live）

- **`GameWorld::ext(op, args)`**：GameWorld 是 sabi_trait、最多 64 個方法（E235），已滿。把零呼叫點的 `trigger_state_changed` 換成通用延伸點，型別與 op 在 `scripts/script-abi/src/ext.rs`（只能往後加；不認得的 op 回 RErr）。ABI 變更，host 與所有 DLL 一起重建。第一批 op：DAMAGE_TRACE_ENABLED、DAMAGE_TAG、ABILITY_LEVEL（kit `cx.ability_level`）。
- **傷害 trace**（conformance 要求，檢查 `damage_skipped_if_source_dead`）：`omoba-core/src/runtime/native/damage_trace.rs`。測試 world 插入 `DamageTrace` 後，每筆走 RawDamage 的傷害記一列（tick、來源、目標、送出量、過完防禦的量、profile、ability、v3 effect path、Applied／SkippedSourceDead／Cancelled）；kit 的 `cx.damage_at(ability, path, …)` 在 trace 開啟時先送 `Outcome::ScriptDamageTag`（只屬於緊接的下一個 outcome）。沒有 resource 時不記錄、不送 tag。結果與 `handle_damage` 同一輪、同一個世界的 `rules::damage::admit` 判定一致（測試：來源 hp 0 時，require_source_alive 那筆記 SkippedSourceDead，沒這旗標的照常 Applied）。產生器改用 `damage_at` 後才有 path（線 A）。

## 2026-10-30（history-nobu 工作線 B：M5 host 元件第 1 批；FC-129～131；已放回 live）

- 分工（與線 A 協調）：A 做產生器與 status.triggers／projectile／schedule／unit_var／on_damage_pre 等；B 接其餘需要改 host 的元件，kit 方法放 `scripts/ability_kit/src/host_ext.rs`，簽名寫在共用筆記 ability-kit-api.md §6。
- **FC-129～131**（C06 偷天換日、殺人越貨、豪奪的給錢／扣錢）：本作每位玩家只有一個 `Gold` 池，沒有可靠／不可靠之分，原作把總額寫回不可靠金錢的重複計入不會發生。新增 `omoba-core/src/runtime/native/script_gold.rs`（一次性 envelope，cast 結算准入、序列結算套用）與 `cx.give_gold`／`cx.take_gold`：只加減金額、取整數、扣不成負。測試：400 給 50 是 450、扣 50 是 350、30 扣 50 是 0、壞封包與沒有金錢池的單位拒絕。
- **burn_mana**：`mana_burn.rs`＋`cx.burn_mana`，只扣法力（最多扣到 0），傷害由文件自己的 damage 處理（6 位英雄用到）。
- **invulnerable**：`rules::vocab::state::INVULNERABLE`；傷害准入拒絕（含純粹）、英雄自動普攻（`CombatAcquisitionView.buffs`）不選；kit 的選取原本就排除。`command_restricted` 早已存在（command_restriction.rs）。
- **既有 host 的 kit 包裝**：`cx.dash_to`（forced_motion Dash）、`cx.teleport_clear`（blink_landing，find_clear_space）、`cx.dodge_projectiles`。
- 測試：omoba-core 相關 54 項、ability_kit、scripts workspace、omobab check 通過；land 12 檔（codegen、cargo、server）。
- 下一批：remove_status 的 dispel／team_of_source／states、stacking independent、set_ability_active、swap_abilities、create_unit facing／control、GameWorld `ext` 讀取（ability_level 等）、on_attack_windup／on_order_targeted 觸發、被動光環跨死亡刷新；之後回覆線 C 的 ground_zones／links。

## 2026-10-30 凌晨（history-nobu 工作線 B：M3' ④ 換掉 IR；E236；已放回 live）

- **改由產生的 Rust 執行**（線 A 的 `v3_rust.lua`，英雄 crate 的 build.rs 每次建置前產生到 `$OUT_DIR/generated.rs`）：
  - 稻姬 A02 → `hero_a02.dll`（原本的手寫 handler 留在 `legacy-handlers` feature，只給比對）。
  - 雜賀孫市 B01 → `hero_b01.dll`；阿市 C17 → `hero_c17.dll`（含產生的 HeroUnit）。`hero_dlls.lua` 加這兩位，base_content 不再註冊。
  - 伊達政宗 B04：火焰強襲、炎之迅捷由 base_content 連結 `heroes/date_masamune`（rlib `hero_b04_impl`）的產生碼；流火突進、種子島產生器還不支援（dash、dodge_projectiles、aura、ranged_attack），仍是手寫，所以 B04 這次沒有自己的 DLL（M5）。
- **刪掉 IR**：`omoba-core/src/runtime/native/ir.rs`、`omoba-content-model/src/ir.rs`、`scripts/base_content/src/ir_switch.rs`（比對用的 handler 清單改到 `legacy_handlers.rs`，只在測試編譯）、`scripts/heroes/inahime/src/ir_switch.rs`、`tools/ir_probe`、`v3_compile.lua` 的 `EMIT_IR`、`gen_v3_content.lua` 的 IR 附加、`authored_heroes.lua` 的 15 個 `ir` 區塊。破隱規則原本從 IR 的 `target.ability_flags` 讀 `does_not_break_invisibility`，改成 V3Block 的 `ability_flags`（v3_compile 從 castable.flags 輸出；目前沒有技能宣告）。`v3_ir.lua` 保留：產生器走訪它的樹。`v3_item_order.lua` 讀不到 IR 後不再有作用，由 `v3_codegen_coverage.lua` 取代。
- **比對**（release）：`generated_scripted_casts_match_rust_handlers_every_tick`（B01＋C17）、`…_a02_…`、`…_b04_…` 各 5400 tick 每 tick 相同（用放回時 live 最新的產生器重跑一次也相同）；`legacy_handlers` 每個被取代的 handler 都由產生的技能註冊。
- **實機紀錄重播**（`generated_replay_matches_rust_handlers_every_tick`，同一份 accepted-inputs 跑產生的 Rust 與 handler，比 authority 狀態 digest）：第一輪 live2、live3、shop8-1 分歧，二分到雨鐵炮，是產生器的 `require_source_alive` 預設錯誤（E236，線 A 修正）。修正後 **5 局全部每 tick 相同**：live2 42004 tick、live3 36127 tick、shop8-1 79259 tick、teamfight-1 10598 tick、teamfight-2 15031 tick。新增 `SOAK_LEGACY_ONLY`（只換部分 handler）方便二分。
- **land**：第一次被擋：land 的候選樹沒有 `docs/character_pipeline`，英雄 crate 的 build.rs 找不到產生器。先單獨放回 `land_to_live.lua`（TREE 加 `docs/character_pipeline`），再放回 ④ 的 39 檔（codegen、cargo、server、UBT 通過）。
- **效能**：`run_10000.bat` 走 omfx 前端（AGENTS.md 已停止維護），沒有跑。改用 release `moba-headless`（10 位英雄 role plan、600 秒、36000 tick）交錯量測 5 輪 `step_wall_ms_mean`：IR 版（④ 前）9.28／2.80／2.65／3.39／3.31，中位數 3.31 ms；產生版 3.58／4.87／3.28／6.37／3.43，中位數 3.58 ms（`target/m3p/perf-{base,tree}`）。同機其他 session 同時在建置與跑 headless，輪與輪的差距比兩版的差距大，**不能判定有沒有退步**；之後在 `performance` 機器鎖下、搬完更多英雄時再做受控量測。
- 另外：`verify_moba_local_baseline.lua`、`run_2player_ue.lua` 改建整組 DLL（① 漏改）。

## 2026-10-29 夜（history-nobu 工作線 B：M3' ② 英雄 DLL 熱加載；已放回 live，與 ① 同一批）

- **流程**：`tools\lua\lua.exe scripts\hero_hot_reload.lua --hero <id> --run <authority run 目錄>`：（有 v3_rust.lua 時先產生）→ `cargo build -p hero_<id> --profile dev-hot` → 複製成 `<run>/artifacts/scripts-hot/hero_<id>.<gen>.dll` → 寫 `request-<gen>.json` → 等 authority 的 `request-<gen>.result.json`。開局要加 `--script-hot-reload`（`run_moba_split_local`／`moba_role_launch`，設 `OMB_SCRIPT_HOT_DIR`；正式對局不設）。
- **切換點**：authority 每 30 tick 在步進前看一次請求（`omb/src/state/script_hot_reload.rs`），`apply_hot_swap` 驗 SHA-256、只要求 catalog identity 相同（改數值會改 data hash）、`replace_module` 要求新版註冊的 unit／ability 完全相同，再重建 AbilityRegistry；同一 tick 的 `TeamTickFrame.script_module_swaps`（proto 16）通知 replica，replica 在步進該 frame 前換同一個檔。accepted-inputs.jsonl 記 `{"kind":"script_swap","tick":…}`。舊 DLL 不卸載。
- **實機**（`target/m3p/live3`）：開局約 2 分鐘時熱加載 hero_a02（tree-hot 影子建的 dev-hot 版），整個流程 8.3 秒（重編 7.4 秒，已有增量），tick 7260 生效；authority、兩個 observer replica、兩個 client replica 都在同一 tick 換成同一個 hash（set `27bd0764…`），之後到 600 秒結束 0 mismatch。
- **改數值、結果跟著變**（headless，`moba-headless --hot-swap 3600=hero_a02=<dll>`，跑與重播都在同一 tick 換版並每 tick 驗證）：第一次實驗兩組 digest 完全相同——當時稻姬還是 IR 執行，IR 讀 v3 catalog，而實驗改的是 `authored_heroes.lua` 的 extras。④ 之後稻姬由產生的 Rust 執行，改 `packages/inahime/v3.lua` 的風之祈回血（100/200/300/400 → 150/250/350/450）：**只重編 hero_a02_impl＋hero_a02，2.4 秒**。對照組（同數值的 dev-hot 版，`target/m3p/hotC`）與實驗組（`hotD`）都在 tick 3600 換版，36000 tick 中前 9966 tick 每 tick 相同、第 9967 tick 起分歧（換版後第一次風之祈）。兩組各自的重播都每 tick 相同。
- **編譯時間**：數值經 omoba-template-ids 時改一個數字要重編 omoba-core（dev-hot 2m25s）；改成 build.rs 從 v3.lua 產生到 OUT_DIR 的常數後，只重編英雄 crate（2.4 秒）。

## 2026-10-29 夜（history-nobu 工作線 B：M3' ① 每位英雄一個 DLL；稻姬拆成 hero_a02.dll；E232、E233，已放回 live）

- **spike**（`target/m3p/spike`）：abi_stable `RootModule::load_from_file` 依型別快取，第二個 DLL 會拿回第一個的 manifest（E232）。採用 `lib_header_from_path(p)?.init_root_module::<Manifest_Ref>()`：仍做版本與 layout 檢查、不經快取，所以每個 DLL 繼續匯出同一種 `Manifest_Ref`，不必每英雄一個 root 型別，也不必自建 libloading 入口。理由：最少的新程式碼、保留 abi_stable 的檢查、熱加載只要換檔名。
- **英雄 DLL**：`scripts/hero_dlls.lua` 列出自己一個 DLL 的英雄；`gen_hero_registry.lua` 依它把稻姬從 base_content 排除。每位英雄兩個 package（E233）：`scripts/heroes/inahime/`＝rlib `hero_a02_impl`（技能本體，原 base_content 的手寫 handler 與 IR 切換搬過去），`heroes/inahime/dll/`＝cdylib `hero_a02`（只匯出）。共用層 `scripts/ability_kit`（先放 `ability_builder` 與 `module`）。
- **Manifest** 新增 `module_id`、`content_marker`、`content_identity`。host 拒絕內容標記與自己不同的 DLL。
- **launch**：`script_dlls.lua` 提供整組 cargo 參數；`run_artifacts.stage_base_content` 複製整組到 `<run>/artifacts/scripts/`，寫 `scripts-manifest.json`（module、sha256、content_hash、set_hash）與 `script-modules.txt`；沒有內容標記的 DLL 拒絕。loader 有 manifest 時只依它載入並核對 SHA-256（竄改後 exit 101 驗證過）。UE 的 env 也指向整組。
- **握手與重播**：`JoinRequest.script_modules_hash`（proto 23），player 與 authority 不同就拒絕（`SCRIPT_MODULES_HASH_MISMATCH`）；accepted-inputs.jsonl header 記 `script_modules` 與 `script_modules_hash`。Lua 與 Rust 算出的 set hash 一致（`47aa53dc…`）。
- **測試**：hero_a02_impl 9 項、base_content registry／IR／熱加載換模組、`ir_scripted_a02_casts_match_rust_handlers_every_tick`（拆出後 IR 與 handler 仍每 tick 相同）、omb 單元（握手、header、熱加載請求）、omoba-core selective／team_projector／kcp::client 44 項、`test_moba_server_build.lua`、`tests/hero_hot_reload_test.lua` 都通過；moba-headless 實際載入兩個 DLL。
- **land**：`land_to_live` 72 檔（codegen、cargo、server、bridge 通過）。
- **實機局**（`run_moba_split_local --autopilot lane_v0 --max-seconds 600 --hero 1=inahime`，`target/m3p/live2`）：server、兩個 client runtime 都載入兩個模組、同一組 set（`3dab48c4…`），對局跑滿 600 秒時間框後正常收掉（exit 0、機器鎖釋放）。**沒有在 10 分鐘內自然結束**：600 秒只倒 1 座塔；同一份 live 先前的 `tooltip/shop8-1` 也要 tick 78372（約 22 分鐘）才結束，對局長度屬遊戲模式線（E187）。client 端 0 mismatch；server 的 observer replica 在 tick 22440 有 1 次 mismatch（阿松 A34 寒冰箭冷卻，已由 repair 修正；A34 仍在 base_content，與拆 DLL 無直接關係），交給 conformance 追。
  - 第一次（`live1`）被 E190 擋下：split 只建置 authority，client 的 release runtime 比 omoba-core 原始碼舊。先跑 `build_ue_moba.lua --build-only` 與 release client runtime 再開局即可。
- **hash 不一致拒絕**：開局中另起一個 client runtime，`OMB_SCRIPTS_DIR` 指向 authority 的 base_content＋另一個建置的 hero_a02（set `85ebacd7…`），authority 每次都以 `SCRIPT_MODULES_HASH_MISMATCH` 拒絕（`target/m3p/intruder`）。client 端會一直重試而不是立刻報錯，之後可改善。

## 2026-10-29 夜（history-nobu 工作線 A：M3' ③ 產生器 v3_rust.lua 與 v3_codegen_coverage.lua；影子編譯通過，尚未放回 live）

- `docs/character_pipeline/tools/v3_rust.lua`：v3 文件 → 每位英雄一個 crate（`heroes/<package>/`，crate `hero_<id>`，cdylib＋rlib）。`src/generated/` 有 values（十進位字串以整數運算轉 Fixed64 raw；pct 另出 `_FRAC`，照 IR 的 pct_raw 截斷或四捨五入）、ids（StatusDef 常數、Cue 列舉）、每招一個 `AbilityScript`、routines、manifest（`export_root_module`）。只重寫內容有變的檔案。寫法不支援時該招產生成 stub（施放回 RErr 列出缺項），`--strict` 改成建置期失敗。
- `ability_kit`（影子 `target/lineA/ws/ability_kit`，等 B 決定由誰放回 `scripts/ability_kit`）：照搬 ir.rs 的 host 對應（cast 檢查、敵方圓形選取排除魔免／無敵並依 id 排序、四段管線傷害旗標、狀態 payload、reveal_zone、attack_orb、召喚）；metadata 從 base_content ability_builder 移植，def_json 與 handler 同一份 catalog。
- 驗收（部分）：10 位已上架英雄（B01、B04、B06、B08、B29、A02、A07、A34、C15、C17）產生的 crate 在 `#![deny(warnings)]` 下 `cargo check` 全過（影子 `target/lineA/ws`，`CARGO_TARGET_DIR=target/lineA/cargo`）。44 招中 14 招產生成真的程式（B01 全部、A02 全部、C17 勝利祈願／神聖一擊、B04 炎之迅捷／火焰強襲、B29 地裂、C15 精準之光），其餘是 stub。
- `docs/character_pipeline/tools/v3_codegen_coverage.lua` 取代 `v3_ir_blockers.lua`：全量 447 招、168 件道具過一次產生器，依 M5 → M6 第 1～9 批排序缺項，標「主要負責」（產生器／ability_kit）→ [codegen-coverage.md](../2026-10-28-history-nobu-full-port/codegen-coverage.md)。目前 447 招中 41 招可產生；M5 要補 33 項才能 10 位全部產生。
- 追加（同晚）：產生器辨識 IR 的 host 元件形狀——`tether`（距離比例傷害＋內插定身）、友方 `for_each` 只回復最大生命／法力比例（ally_area_restore，中心是不是施法者在執行期判斷）；`destroy_trees`（host 還沒有樹，同 IR 為 no-op）、`on_upgrade`、`exists`／`floor`／`ceil`／`abs`／`clamp`／`has_state`、`hp_pct`／`forward`、`event.ability.is_toggle／is_item`、選取 `limit`（配 `where`）與 `visible_only`、目標旗標 `include_magic_immune`／`visible_only`、stat 的 `{ op = "add" }`。被擋的子運算式不再連帶報型別錯誤。
- 結果：**IR 目前執行的 15 招（B01×4、C17×5、A02×4、B04 火焰強襲／炎之迅捷）全部能由產生的 Rust 取代**，加上 B29 地裂、C15 精準之光，10 位已上架英雄 44 招中 17 招；全量 447 招中 50 招。97 位英雄的 crate 全部產生到影子，`cargo check --workspace` 在 `deny(warnings)` 下全過；`cargo build -p hero_a02` 產出 `hero_a02.dll`，只改英雄 crate 的 dev 增量重編 12 秒（多半是連結 omoba-core）。
- 地裂 handler 照原作排除魔免、無敵（`target/m1v3/sw` 只有 IR 切換，沒有 handler 修正，照交接不放回）：land_to_live 放回 live；第一次放回的測試缺 `use specs::WorldExt;` 在 test 設定編不過（E230），已修正放回，`cargo test -p base_content ground_slam` 5 passed。
- fix-candidates（第 1 批先做）：v3 加 quirk policy `fixed`（D13 修正後的資料）；FC-054 B20 強韌補被動魔抗 8/16/24/32、FC-055 B27 騎術改成原意的移速百分比＋攻速 150、FC-048 A12 為智畏服一般版補上緩速 15/20/25/30%。兩份文件 `package_v3` 驗證與 `check_v3_content` 通過，B27 騎術因此可以產生。未上架英雄的 v3 文件不進 live lua_data，不需要 land。
- 與 B 對齊（B 回覆後）：crate 改成 B 的配置 `scripts/heroes/<id>_<package>/`（例 `a02_inahime`）；產生器每次只寫 `src/generated/`（含 `registry.rs` 的 `abilities()`／`units()`），`Cargo.toml` 與 `src/lib.rs`（`export_root_module` 薄殼）只在不存在時寫一次，之後歸 B。B 提議的 `include!(generated/mod.rs)` 會讓子模組路徑以 `src/` 為基準而找不到檔，骨架改用 `pub mod generated;`。97 位重新產生到 `target/lineA/ws2/`，`cargo check` 全過、`hero_a02.dll` 能建。kit 由 B 負責放回 `scripts/ability_kit`，A 建議以影子版為起點；介面與下一批需求在共用筆記 `line-a-needs.md`。conformance 已拿到影子路徑，先用 rlib 方式比對 17 招。
- 再對齊（B 實測 cdylib＋rlib 同 crate 會撞 `export_root_module` 符號，LNK2005）：每位英雄兩個 package——`heroes/<package>/` 是 `hero_<id>_impl`（rlib，`get_manifest`／`abilities`／`units`，不 export），`heroes/<package>/dll/` 是 `hero_<id>`（cdylib，只 export）。workspace members `heroes/*`、`heroes/*/dll`。影子 `target/lineA/ws3` 97 組全過、`hero_a02.dll` 由 dll package 產出。B land ①（Manifest 加 module_id、content_marker、content_identity）後，A 改骨架並把 Cx 等 3-way 合併進 `scripts/ability_kit`。
- 主 session 指示後（B land ① 期間）：刪掉舊影子 `target/lineA/ws`、`ws2`（kit 移到 `ws3/ability_kit`）。`delay` 改由 host delayed_effect 產生（每個延遲點一個 step、`on_delayed_effect` 依 index 分派；捕捉值限沒有或一個點），97 組在 ws3 `deny(warnings)` 下編過，全量可產生 51 招；多數 delay 捕捉單位，要 B 擴充 payload。擊退：host forced_motion 只能從來源單位推開且必帶暈眩，v3 多數寫法不符，不硬接；投射物 on_hit、引導結束、換技能、全場狀態都要 host 回呼／API，清單在共用筆記 `line-a-needs.md` §4。fix-candidates 再做 FC-047（A12 智芒乍現強化版暈眩並消耗強化）；新增 `scripts/tests/v3_fixed_quirks_test.lua`（每個 `fixed` quirk 有 FC 編號且表上已標完成；FC-047／048／054／055 的資料與產生的 Rust stat 列），5 passed；`package_v3_test`、`v3_content_test`、`hero_author_v3_test`、`gen_item_v3_test`、`check_v3_content` 通過。
- B 放回 M3' ① 之後：**ability_kit 的產生碼介面已放回 live**（land_to_live 4 檔：以 B 的 lib.rs／Cargo.toml 為 base 3-way，加 `pub mod metadata; mod codegen; pub use codegen::*;`、新檔 `codegen.rs`、`metadata.rs`，Cargo.toml 加 `compiled-content-only` feature）。放回後 `cargo check -p ability_kit -p hero_a02_impl -p base_content --tests` 通過，kit 零警告。`.gitignore` 加 `scripts/heroes/*/src/generated/`。產生器骨架改成 B 的 inahime 寫法（6 欄 Manifest、`MODULE_ID`、path 依賴、feature 轉發），不用 `[workspace.dependencies]`；影子 97 組用 live kit 原始碼在 `deny(warnings)` 下全過，`hero_a02.dll` 能建。稻姬 ④ 的接法（build.rs 先跑 v3_rust.lua、lib.rs 先掛 generated 供重播比對、比對過後再換 abilities）已提給 B。
- 依 B 要求改成建置時產生：`v3_rust.lua --hero <package> --single <file>` 把每個模組 inline 成 `pub mod <name> {...}` 寫進單一檔（內容沒變不重寫）；英雄 crate 的 `build.rs`（骨架）呼叫它輸出 `$OUT_DIR/generated.rs`，`lib.rs` 以 `pub mod generated { include!(...) }` 引入，並對 tools、schema、items、該英雄 package、vocab.rs、game_rules.lua 印 rerun-if-changed。乾淨 checkout、land_to_live、熱加載（只跑 cargo）都會自動重產生；實測改 inahime v3.lua 後 cargo 重跑 build script。`--out` 模式只寫骨架（不存在才寫）。稻姬的 build.rs／lib.rs 由 B 手動合併（保留 `legacy-handlers` 的手寫 handler 給 ④ 比對）。
- 主 session 再次派工（21:26 的四項）：(1) ws／ws2 已刪；`.gitignore` 那條改成建置時產生後用不到的規則已刪。(2) codegen-coverage.md 新增 §3「已產生的招式在執行期回 RErr 的情況」（施放檢查、召喚放不下、延遲上限、除以零、單位已不在世界中等，依產生的程式碼統計）。(3) 第 1 批寫法：引導的 tick 能接 `on_channel_pulse`，但每個引導招都有 `on_channel_end`，需要 host 結束回呼；擊退、投射物 on_hit、換技能、全場共用狀態同樣需要 B 的 host 元件，已在 `line-a-needs.md` §4 列給 B，本輪沒有新的產生器寫法可以單獨解鎖。(4) fix-candidates 第 1～2 批再修 FC-031（B26 上野武勇只排除致死傷害）、FC-070（A23 墜火最多 10 波）、FC-118（A16 血殤靈光反射比例跟著目前等級，拿掉鎖等級的狀態變數）、FC-123（A35 焰襲落點找空地）；`v3_fixed_quirks_test.lua` 9 passed，`package_v3_test`、`v3_content_test`、`check_v3_content` 通過。未上架英雄的 v3 文件不是 land_to_live 管的 live 輸入（不進 lua_data），直接改。第 1～2 批還沒修：FC-001／027／083（A24 共用護盾）、FC-009（B30T）、FC-014（A26T）、FC-026／120（A18R 護盾）、FC-049（A12E_HIDE）、FC-090（C09W）；FC-038／039 建議欄寫「不修」，與 D13「全部修」衝突，待主 session 決定。
- 原本建議不修的 7 項（使用者 2026-10-29 決定全修，修法由主 session 定）：FC-038 A14 疊擊槍術、FC-039 A14 狂怒（改成要施放才生效、狂怒結束歸零）、FC-041 B21 不死鬼美濃（每 12% 一層、最多 8 層）、FC-044 池田鬼神丸（每位非英雄友軍一層、上限 4）——四項都改成層數真的影響數值，每層 = 原固定值 ÷ 滿層數，滿層等於原作的固定加成；FC-071 B02 十八方手裏劍改成 18 枚；FC-113／114 兩把暴擊刀的暴擊狀態與保底計數改成 `scope = item_instance`，兩件各自判定。fix-candidates.md 這 7 列的建議欄改成實際修法並註明「使用者 2026-10-29 決定全修」。`v3_fixed_quirks_test.lua` 16 passed（每層 × 滿層 = 原固定值逐級驗證）；其餘 v3 測試、`check_v3_content` 通過。`gen_item_v3 --check` 顯示 live 的 item_texts／item_shop 不變（三件道具不在貨架上），不需要放回。
- fix-candidates 續做（依批次）：6 項「維持現狀」只把 quirk 改成 `fixed`（FC-006、007、008、022、063、121）；第 1～2 批 FC-090（C09 霜刺對建築不多打）、FC-009（B30 點燃各自計時、拿掉共用 tsum）、FC-026／120（A18 護盾改 absorb）、FC-001／027／083（A24 私有血盾＋absorb、付血用 hp_removal、突進暈眩不小於 0）。共用護盾組：schema 補上 `absorb` 的結算語意（v3.md：結算前吸收、套上時求值、refresh 重設剩餘量、`hp_removal` 不吸收、`on_absorb` 綁 `absorbed`；package_v3 驗證器同步），B36 劃心為籬（FC-002／032）、C06 闊氣攻擊（FC-003／033）、C12 脈衝護盾（FC-004／034）、A04 霜之庇護（FC-023／115，剩餘量記在狀態變數、到期轉治療照舊）、吹雪護肩（FC-013／018／036）都改成各自的 absorb；B08（FC-005，已上架）留到上架英雄那批一起放回。工具：`target/lineA/fc.lua`（依表格出處找到 quirk、改 `fixed` 並加 FC 編號）、`fcmark2.lua`（表格加註完成）。`v3_fixed_quirks_test.lua` 20 passed 以上；道具改動 `gen_item_v3 --check` 都顯示 live 不變（不在貨架上）。
- fix-candidates 道具組：FC-019～021（雷系保底只重設攻擊者）、FC-064～068（孫子兵法全本與各卷雙向共用冷卻）、FC-095／096（赤備挂甲、真知短甲改每次攻擊 50% 格擋）、FC-097～101（真視光環：資料本來就各自一份，改 `fixed`）、FC-077（虎徹遠程每 5 下）、FC-092（減狀態抗性 50%）、FC-112（當世具足每件一份）、FC-043／127（千鳥奪智累加、只在竊取成功時排扣層）、FC-128（月輪鏡冷卻掛對人）。`v3_fixed_quirks_test.lua` 29 passed；fix-candidates 已標完成 60 項。
- fix-candidates 第 1～4 批英雄：FC-014（A26 大小炸彈各自結算）、FC-049（A12 玄能力場照意圖做出來）、FC-116（A11 目的地改雙方之間）、FC-012（C14 本來就各自一份）、FC-011（B34 各實例疊加）、FC-029（A36 生命下限在結算前夾住）、FC-091（C24 自己施放不加倍）、FC-072（B02T 起手暈眩）、FC-073（B09 固定傷害照 KV）、FC-053（B18 魔爪偵測隱形）、FC-028（A33 結算前忽略傷害）、FC-052（B11 分身拿剩餘時間）。`v3_fixed_quirks_test.lua` 30 passed。
- fix-candidates 第 5 批：FC-105／106（B21 加成只看狀態本身、升級時重算、驅散後重新套上）、FC-059／060（C11T 雷電照雷切 700 彈跳、每次命中暈眩非魔免目標 1 秒）、FC-111（C12 計數隨標記清除）、FC-075（C12 光學遮罩攻擊或施法解除）、FC-079（A04 式神移速與攻擊間隔照原意）、FC-102（A03 蜘蛛型態死亡時關閉並還原）、FC-119（A17 只對遠程攻擊觸發）。
- fix-candidates 第 6～7 批：FC-010／122（A29 緩速疊加、額外損失以目標法力為上限）、FC-040（A31 每層緩速 2/3/4/5%）、FC-056（B32 冰道至少兩個判定點）、FC-086（B17 只有真英雄重置）、FC-085／133（A32 換回時保留冷卻、斬魂刀死亡關閉）、FC-117（A15E 最多 4 次）、FC-050／051（A15 侍大將半傷照常彈跳、分裂飛標造成傷害）、FC-024（A05D 致死時取消並假死）、FC-080（A05T 標記消失免傷結束）、FC-061（C21T 連斬照設計意圖）、FC-103（A06 層數消失停用怒焰）、FC-074（B12 不拉友軍 NPC）、FC-076（C19T 無法被技能指定）、FC-035（C23R 結算前吸收）。`fc.lua` 出處比對支援含空白的路徑。剩：第 8、9 批、道具 FC-037／042／045／062／093／094／134、已上架英雄 FC-005／025／046／078（要經 land_to_live）、規則層 FC-129～131（工作線 B）。
- fix-candidates 第 8～9 批與剩下的道具：FC-058（C08T 偷技能先數可偷格數再均勻抽，三格都不能偷就不偷、吞噬照常；不再有無上限重抽）、FC-017（C08T 層數顯示改成「等級 − 已用次數」，計數本來就是每位段藏一份）、FC-016（C07T 每朵雲以自己判斷距離、可見與傷害來源，舊雲到期只在仍是最新一朵時才把移動雷雲歸零）、FC-030（B16T 減免前把 80% 移給忍犬，致死傷害擋得住）、FC-089（B28T 蛇火最多 wave_num 4/8/12 道、每道最多跳 4 次）；道具 FC-037（禦神刀主動真的免疫傷害）、FC-042（般若鬼丸面向敵方英雄每秒一層、每層 7.5%、最多 4 層、沒有面向就歸零）、FC-045（鞍切三成分支層數真的乘進減甲）、FC-062（制魔腹卷主動：1000 內友方 800＋等級×20 魔法護盾 25 秒）、FC-093／134（下忍超額時舊的先把編號歸零再消失）、FC-094（中忍一人一名，舊的消失）。
  測試：`scripts/tests/v3_fixed_quirks_test.lua` 33 項全過（新增第 5～8 批表格式檢查、第 9 批、道具各一項；「fixed quirk 必須對應已打勾的列」擴到道具文件）；`package_v3_test.lua` 的 `ir_unit_state` 範例改用 B27（B30 的共用 tsum 已由 FC-009 拿掉）87 項全過；`hero_author_v3_test`、`gen_item_v3_test`、`v3_content_test`、`check_v3_content`、`gen_item_v3 --check`（live 道具表不變）都過。
  剩下：列名英雄 FC-005（B08）、FC-025／046（A07）、FC-078（A02）要 land_to_live 並重產 content，先與 conformance、B 協調；FC-129～131 屬規則層（工作線 B）；FC-069 照 D13 延後。codegen-coverage 重跑：B27 騎術變成可產生、A12 玄能力場因 FC-049 多了 `set_state`／`repeat` 暫時不能產生（產生器形式，屬後續 wave 工作），全量 50 招。
- 產生器形式（第 2～9 批，只做不需 B 的部分）：選取 `order = "nearest"`（kit `Cx::nearest_first`，距離相同依 id）、`exclude`、運算式 `vec(x, y)`、`lerp_point(a, b, t)`（kit `ability_kit::lerp_point`）。用到它們的招式都還有 host 缺項（time／status.triggers／set_state 等，見 line-a-needs.md §3），所以全量仍是 50 招；影子 ws3 97 位英雄 `cargo check --workspace`（deny warnings）通過。kit 這兩個新函式以 land_to_live 放回 `scripts/ability_kit/src/codegen.rs`。剩下的產生器缺項（`token:state`、`fn:ability_level`、屬性 str／agi／int／is_illusion／max_mana、`selector.team:ally`、`shape:global`）都要 host 讀寫 API，等 B。
- 列名英雄 FC-005（B08 不清其他護盾、拿掉共用 aphotic_shield_remaining）、FC-025（A07W 結算前取消敵方非物理傷害再回復 30%）、FC-046（A07R 連續 4 次沒暴擊必中，unit_state a07r_noncrit）、FC-078（A02W 對建築與魔免不作用）：修正腳本 `target/lineA/listed_fc.lua ROOT` 在副本驗證通過，尚未套到 live 文件（會改 v3 content hash 與 hero_a02 產生碼），等主 session 決定時機。A07 的兩項現行 Rust handler 已照意圖做，文件只是對齊。
- 主 session 決定後：FC-005（B08）、FC-025／046（A07）以 land_to_live 放回 live（codegen 通過，content hash 改變，已通知 line-conformance、line-b-runtime 重建）；fix-candidates 打勾，`v3_fixed_quirks_test.lua` 34 項全過。FC-078（A02）等 B 放回 M3' ①／④ 後再放（已告知 B）。FC-129～131 的修法與測試需求（可靠 300／不可靠 100 給 50 → 不可靠 150；扣 50 只扣不可靠；三招各一情境）已交給 B。
- C17W 光之鎖鏈產生版接受對自己施放（conformance 回報）：產生器只讀 `target.flags`，沒讀招式層 `flags`；`target_spec` 改成也吃招式層的 no_target_self／self_cast_allowed／can_target_buildings／pierce_magic_immune，產生的 TargetSpec 帶 `no_self: true`。已請 conformance 重跑。
- **host API 四項（主 session 指示由 A 自己做，已放回 live，land_to_live 17 檔，codegen／cargo／server 檢查通過；E235）**：做法沿用 delayed_effect 的「BuffStore 列＋payload」，狀態全在 host（進 replica 與 hash），DLL 不保存任何東西，順序都是 (entity, buff id) 排序，沒有 HashMap 迭代依賴。
  - 單位狀態變數 `omoba-core/src/runtime/native/unit_var.rs`：`unit_var:<key>` 永久列；scope `hero` 的列在英雄死亡時存到 `MobaHeroSlot.hero_vars`、重生時放回。讀取用新的 `GameWorld::get_buff_payload`；GameWorld 已滿 64 個方法，把沒人用的 log_warn／log_error 合成 `log_at`。kit：`Cx::state_num/bool/unit`、`set_state_*`、`clear_state`，同一次執行內讀得到自己的寫入。
  - 帶值排程 `scheduled_effect.rs`：列的壽命是延遲＋1 秒緩衝，派發時到期就移除並呼叫新的 `AbilityScript::on_scheduled(owner, Scheduled{level,step,instance}, args)`，最多 8 個 Num／Unit／Point 參數，不改 omb 的 buff_tick。kit：`Cx::schedule`、`cancel_schedule`、`arg_*`。
  - 狀態事件 `status_event.rs`：狀態 payload 帶 owner 技能、rank、v3 id、來源、事件遮罩；BuffStore 記錄標記列怎麼離開（到期、移除或驅散、清空），派發時連同本 tick 持有者的普攻命中、被命中、受傷、造成傷害，呼叫新的 `AbilityScript::on_status_event`。on_created 由產生碼在套上時直接執行，periodic 用排程。
  - 投射物命中 `ability_projectile` 的選擇性欄位 `on_hit`：每次命中在擁有者身上排一筆延遲 0 的排程，參數附上命中單位與命中點。沒有傷害量的投射物不再送 0 傷害列。kit：`Cx::projectile(ID, Proj, on_hit)`。
  - 測試：unit_var 3、scheduled_effect 3、status_event 2、投射物 on_hit 1，加上端對端 3 項（SimulationDriver：施放排程帶值回呼一次；狀態變數下一次施放讀得到；標記狀態收到持有者傷害與到期）；omoba-core 全套 1358 passed、0 failed（影子，1212 秒）。
- **產生器接上（已放回 live）**：delay 自動捕捉 body 讀到的外層綁定（v3 §12：排程當下的值）並改走 scheduled_effect；repeat（沒有 interval 時同一步內跑完、上限 10,000；有 interval 時一次一步）；`set_state`／`state.x`／`clear_state`（key 是 `<文件 id>:<變數>`，共用登錄表的名稱照原樣）；status.triggers（on_created、periodic、on_expired、on_removed、on_death、on_attack_hit、on_attacked_hit、on_take_damage、on_deal_damage）；`event.damage.final`／`is_*`；projectile（tracking／linear，敵方）。順手修了兩個產生器錯誤：招式層 flags（C17W 對自己施放）、`require_source_alive` 預設要是 true（B 的重播抓到；也讓沒寫這欄的傷害不再錯吃法術增幅）。
  - 結果：英雄 447 招中 69 招產生（原本 50）；影子裡 97 位英雄 crate 在 deny(warnings) 下 `cargo check` 全過。道具 70 → 62：之前狀態觸發根本沒有產生，那 8 件被誤判成「已產生」、觸發的效果其實是缺的；現在觸發會產生，露出真正的缺項（damage.source、kill、set_health 等）。
  - 還沒做：on_take_damage_pre（傷害落地前取消或修改）要掛在規則層的傷害管線，已問 B 掛點；英雄 crate 放回 live（需要 hero_dlls 列；已上架英雄有手寫 handler，等產生碼完整並經 conformance 比對後才換）。
- **第二批 host＋產生器（已放回 live，land_to_live 22 檔，codegen／cargo／server 通過；omoba-core 全套 1362 passed）**：
  - on_take_damage_pre／on_deal_damage_pre：rules::damage 的 BEFORE_MITIGATION 加 `scripting::damage_pre::status_damage_pre`。依序找攻擊方與受傷方帶標記的狀態（依 buff id 排序），同步呼叫新的 `AbilityScript::on_damage_pre` 回傳 `DamageEdit`（乘、設上限、取消），hook 的副作用下一批結算。registry 只在 process_outcomes 期間暫放進 World（simulation_driver、filtered_specs、omb core.rs 三處），production guard 字串不變。端對端測試：標記狀態把 100 純粹傷害減半。
  - hero_command envelope（game_processor handle_add_buff 攔截、不存成 buff）：modify_cooldown（start／set／reduce／end）、set_ability_level（同時送 SkillLearn）、set_health。端對端測試覆蓋全部指令。
  - kit 與產生器：slow_pct（另一列 `<id>:slow`，走 generic_ability_slow）、層數（add_stacks、set_stacks、apply_status.stacks、stacking 表、stacks()、per_stack）、damage／apply_status 的 source、teleport（不找空位）、create_unit 的 owner／team（限 caster）、is_channeling、polar、random_point、sin／cos，select／offset 不再連帶擋住。
  - 主 session 審查：limit_per_owner 只接受 host summon_owner_cap 那種（同一招的 v2_key、remove_oldest、寫在 on_cast），其他 block；修了一個 Lua 多重回傳的錯誤（`ref and find(...)` 只留第一個值），B01 才沒有誤擋。destroy_trees 產生，但列在 coverage 新增的一節「已產生但 host 沒有做到的地方」（砍樹交給 line-gamemode）。
  - D7（使用者 2026-10-30）：招式或道具 `hook = "<名稱>"`（hooks 宣告 kind = "ability"，可帶 behavior／cases）產生 `trait Hook`，實作檔 `scripts/heroes/<package>/src/hooks/<招式>.rs` 以 `#[path]` 掛進；缺檔或少方法編不過（C15 實測，`scripts/tests/v3_rust_hook_test.lua` 3 項）。不再產生 stub：還不能產生的招式不輸出、不註冊。coverage 每項寫法標「共用／hook 候選」並列 §5 清單；交付主 session 的分類清單在共用筆記 `lineA-hook-candidates.md`（建議 hook 45 招／62 項；另 57 項是產生器自己的缺口）。
  - 結果：英雄 447 招中 100 招產生（原本 50）；97 組 crate 在 deny(warnings) 下 cargo check 全過。已上架英雄完整的：A02、B01、C17（已換上 live，conformance 2289 情境 0 差異，B01E 召喚上限情境也通過）。
- M7 items.dll 產生器（已放回 live，land_to_live 8 檔）：`v3_rust.lua --items --single FILE` 把每份道具文件各自產生、包成 `pub mod <文件>`，registry 串接；新 crate `scripts/items`（rlib items_impl）＋`scripts/items/dll`（cdylib items），build.rs 與英雄 crate 同一套，workspace members 加入。可產生 66/168 件（不產生的不在 abilities()，商店標尚未開放）。host 的道具使用／裝備改走 script registry 已請 B 接（目前仍走內容目錄的 ActiveEffect）。
- A 類產生器缺口第一批（同批放回）：各 action 的 `notes` 不再擋、`attr:armor`、`attr:missing_hp`、`fn:status_remaining`、`fn:random`。hook 候選清單交付主 session：`docs/plans/2026-10-28-history-nobu-full-port/hook-candidates.md`。
- hook 候選複核（主 session 2026-10-30「類似就共用」）：hook-candidates.md 加「複核」一節，45 招逐一分類；只剩 a13_chain_sickle、c06_grand_heist 是 hook，其餘歸規則層或併成共用（規則層與元件清單已交 B）。
- 共用寫法第三批（已放回 live，產生器＋kit＋新測試 `scripts/tests/v3_rust_forms_test.lua` 7 項）：chance、stacking keep、requires.has_status／not_status、被動的 periodic／on_take_damage／on_deal_damage／on_attacked_hit／*_pre（learn marker 帶 status_event 標記；periodic 以單位狀態變數防止升級重複排程）、多個 periodic（periodic_N）、modify_cooldown 沒寫 amount 用自己的冷卻；C08 的 c08t_steal_stack 改宣告計數型 stacking。可產生 106 招，97 組 deny(warnings) 全過。
- M6 第 1 批解鎖清單：`docs/plans/2026-10-28-history-nobu-full-port/m6-wave1-unlock.md`（`target/lineA/wave1.lua` 產生）。44 招都有行為描述、沒有 hook；已產生 16、共用待補 28（31 種寫法，標負責）。
- 修 conformance 回報的投射物 bug：kit 建投射物的 profile 只有 SPELL 旗標、沒有傷害類型位元，`DamageProfile::from_bits` 回 None，spec 一律無效，有 projectile 的 4 招（A34W、A34R、C15Q、B08W）施放全失敗。改成 ENERGY|SPELL，抽出 `projectile_spec` 加單元測試。
- 接上 B 第 1 批 host_ext：give_gold／take_gold、burn_mana、dash（到點，speed 換算時間）、teleport 的 find_clear_space（blink_landing）、dodge_projectiles；狀態 invulnerable、command_restricted 對到同名 buff。C06 的 FC-129～131 改 fixed（本作單一金錢池）。
- A13E 鎖鏈鐮改成整招 hook（v3 補 hook、why、test、behavior、3 個 cases）：`scripts/heroes/hattori_hanzo/src/hooks/a13_chain_sickle.rs` 以排程逐步推進飛行與拉回，只用產生的常數與 kit（測試檢查沒有數值字面量）；hook 檔必須跟著英雄 crate，所以 hattori_hanzo crate 一起放回（不在 hero_dlls）。C06T 豪奪的 hook 需要 host 的地上金錢物件與金錢讀取，已回報主 session。可產生 113 招；第 1 批 17／44。
- 接 B 的 ext（已放回 live）：產生器先走過整份定義，替每個動作清單登記 v3 effect path，每個 damage 改用 `cx.damage_at(招式, path, ...)`（conformance 的傷害 trace）；`fn:ability_level` 改用 `cx.ability_level`。forms 測試 9 項。可產生 115 招。items.dll host 接線的設計 `m7-items-host-wiring.md` 等 B 審；C06T 等 line-gamemode 的 pickup／金錢讀取與 B 的 taunt。
- 2026-10-30 工作線 A（回應 conformance）：
  - a07w_guard 在敵方 purge 下沒被移除：原因是 ability_kit apply_status 的 payload 少了 source_entity_id／gen，omoba-core dispel 的 applier() 讀不到施放者。已補上並放回。
  - A13 hook cases 改成情境詞彙陣列（每項 `{ kind = ... }`），package_v3 會驗證這個格式，v3.md 也已更新。
  - hattori_hanzo 以 test_only 進 content：
    - 新工具 `scripts/v3_test_heroes.lua [--check]`，從 v3.lua 產生 `templates/v3_test_heroes.lua`。
    - 單位數值經 `source_stats` 取 hero_sources（hero_source_stats.lua），技能列取 v3 編譯結果。
    - heroes.lua／abilities.lua 在 authored 之後 include 這份檔案。
    - gen_hero_registry 跳過帶 `v3_crate` 的英雄。
    - base_content 測試 get_manifest 加入 hero_a13_impl。
    - 目前 hattori crate 只產生 a13_chain_sickle，其餘 5 招被擋。
  - 既有問題（不是這次造成的）：base_content `headless_hero_cast_tests` 的 ability_count 斷言在 live 已失敗（75 對 62），已告知 B。
- 2026-10-30 工作線 A：產生器接上 B 的新 host 元件，都已放回 live。
  - `remove_status` 沒寫 status 時改依篩選移除：dispel、only、team_of_source、except、states、limit 產生 `cx.remove_statuses(from, StatusFilter {..})`。
    - except 的狀態 id 取 runtime id 的前綴。
    - states 只接受 stun、root、silence。
    - tags、exclude_tags、exclude_source_tags、source_is、min_duration 等仍擋下。
  - `damage { source }` 改走有傷害追蹤的 `damage_from_at`。
  - destroy_trees 不再列為 host 缺口（E242）。
  - 英雄技能 115→116 招產生；remove_status 的 dispel、team_of_source、states 和沒有宣告狀態的阻擋都消失了。
- 2026-10-30 工作線 A：taunt 與 ext 屬性讀取已放回 live。
  - taunt 狀態：status 的 states 有 `taunt` 時，每次套用都接著 `cx.taunt(to, 施加者, duration)`，移除時接 `cx.end_taunt`（新加在 host_ext.rs）。
  - B24 在 taunt 之後緊跟的 attack 命令由 taunt 代下。
  - remove_on 不會結束 taunt，已列為 gap。
  - 單位屬性透過 ext 讀取：level、str/agi/int、max_mana、owner、attack_target 等，以及 ability.level、ability.is_ready、game.is_night、game.time。
  - 英雄技能 116→127 招產生，wave1 17→20 招（m6-wave1-unlock.md 已重產）。forms 測試加了 taunt 一項（10 項）。
  - 友軍範圍選取需要 host 查詢，已請 B 提供 ext op。
  - C06T 的 issue_order 改用 taunt 時，鎖住多久要主 session 決定。
- 2026-10-30 工作線 A：M5 第一批放回 live，conformance g11 比對 0 差異的 7 招改跑產生的 Rust：
  - 招式：a07_unscathed、a34_frost_bolt／iceberg_strike／frost_breath、b29_ground_slam、c15_precise_light／scatter_shot。
  - live 新增英雄 crate：honda_tadakatsu、omatsu、murakami_yoshikiyo、tamako。
  - base_content 的 abilities() 依 B04 的做法替換這些招式的 script；B08 等全部能產生再換。
- 同日另外放回：
  - status_event ABILITY_EXECUTED，產生器接上狀態觸發 on_ability_executed。
  - tether 兩筆傷害帶 trace path；施法者已死時斷鏈傷害仍送出並帶 REQUIRE_SOURCE_ALIVE，trace 記為 skipped。
  - v3_test_heroes 的技能列帶 v3 block，A13 狀態才有驅散類別。
  - items.dll 接線在影子做完（m7-items-host-wiring.md「實作」），等 B 審；修正 E246（道具 active 沒被讀到）。
- 2026-10-30 工作線 A：M5 驗收證據（主 session 決定先驗 (A) 再刪比對 (C)）。
  - 實驗只在影子做，不放回 live；腳本 target/lineA/exp.lua。
    - 去掉產生版狀態 payload 的 `source_entity_id/gen`（差異 a）。
    - 把 B 的「狀態移除時帶走它持有的共用 state」退回只移除狀態列，並不寫 `__ctl:<runtime id>` 列（差異 b）。手寫 handler 早於這個修正。
  - 結果：`generated_scripted_a02`（inahime＋oichi）、`generated_scripted_casts`（saika＋oichi）、`generated_scripted_b04`（date＋oichi）三項都 5400 tick 每 tick 相同。
  - 結論：產生版與手寫 handler 的差異只有 a 與 b 兩項。
    - a 是刻意的：dispel 與 purge 的 team_of_source 要讀施放者。
    - b 是 host 修正：A02T 融影術被施法破隱時，手寫版會殘留 no_unit_collision，產生版正確（E250）。
  - 這些差異不只出現在 buff 列，也透過投射物擷取的 `ProjectileScriptSource.buffs` 進到 replay digest。
- 2026-10-30 工作線 A：base_content 27 項失敗。
  - 都是 M3' 造成的：B01 改成自己的 DLL 後，retained 的舊 loadout handler 沒人註冊。
  - 已在測試 get_manifest 補註冊 sniper_mode、saika_reinforcements、rain_iron_cannon、three_stage_technique，放回 live。
- 2026-10-30 工作線 A（B 量測結束後）：以下都已放回 live。
  - M5 (C)：刪除 A02、B01、C17 的手寫 handler 與逐 tick 比對。刪掉的有 base_content 的 C17 模組、B01 的 b01_* handler 與 b01_test_support、hero_a02_impl 的 legacy-handlers；B01 的 4 個 retained 舊技能保留。h01 的被動測試改用產生版 `B01RainIronCannon`。
  - items.dll host 接線（B 審過）：先 execute 再一起提交；效果會召喚就拒絕；cue 不撤回列為 gap。
  - order_attack：hero_command OrderAttack，不鎖定；kit 是 `cx.order_attack`，v3 是 `op = "order_attack"`。
  - 產生器接上 gold_of 與 create_pickup，C06T 豪奪能產生。
  - tether 測試照新行為更新：施法者已死時，斷鏈傷害帶 REQUIRE_SOURCE_ALIVE 送出，再被丟棄。
  - live 的完整 base_content 正在重跑確認。
- 2026-10-30 工作線 A：live 的 base_content 失敗從 27 項降為 1 項（589 通過、20 ignored，加上 hero_a02_impl 與 items_impl）。
  - 剩下 `piercing_hero_skills_on_magic_immune`（B29 大地震撼對魔免英雄的手寫 handler 暈眩），已交給 B（host 魔免與 control 規則）。
  - magic_immunity::ability_pierces 補讀 v3 的 `pierce_magic_immune` ability flag。
- 2026-10-30 工作線 A：同批另外放回的有：
  - issue_order（stop、hold、move、attack_move、attack）走 hero_command，不鎖定。
  - direction 技能的 `target.vector_length = "$distance"`（B08 兩招、A34E、A24），讓 UE 畫成從施法者出發的直線；產生器允許 vector_length、min_range。
- 2026-10-30 工作線 A：stacking = "independent" 已放回 live。
  - kit 的 `apply_status_instance` 寫成 `<runtime_id>#<n>`，n 用 unit_var 遞增、不重用。
  - 帶 triggers、states、source、slow 的實例，以及移除與 has_status，等 B 的 host 實例 key 支援，暫時擋下。
  - 英雄技能 138→144 招；wave1 21／44。
- 2026-10-30 工作線 A：同批另外放回的有：
  - effect path 統一成情境產生器的寫法（觸發不帶 .actions，狀態用 id）。
  - projectile 可從指定點出發（host `start` 列、kit `Proj.start`）。
  - remove_status 的 tags 走 remove_statuses_tagged。
- 2026-10-30 工作線 A：第 1 批解鎖，以下已放回 live。
  - 產生器接上 B 的 ability_slots：set_ability_active、swap_abilities（continue／reset）。
  - status_event 加 ATTACK_START（mask 1<<8）：來源是 rules::attack AttackEvents 的 Windup 列，以 WindupCursor 確保每個前搖只送一次；被動與狀態觸發 on_attack_windup 都已接上。
  - 英雄技能 146 招產生；wave1 21／44。
  - wave1 其餘多半等 B：knockback、magic_immune、友軍範圍查詢 UNITS_IN_RANGE、set_display_stacks、projectile.on_end、set_mana 等。
- 2026-10-30 工作線 A：wave1 第二輪，以下已放回 live。
  - 友軍／雙方 for_each：kit `units_in_circle`（B 的 UNITS_IN_RANGE；魔免只排除敵人）。
  - set_mana（B 的 envelope）。
  - projectile.on_end：host ability_projectile 的 on_end 排程，`at`／`here` 為終點。
  - ability_of(u, id) 的 cooldown_remaining、is_ready、level、cooldown（kit `ability_cooldown_total`）。
  - attack_interval；offset 接受以點儲存的方向。
  - 英雄技能 153 招產生；wave1 24／44；A34 4 招全部能產生，已請 conformance 比對 A34T。
- 2026-10-30 工作線 A：wave2 的產生器部分，以下已放回 live。
  - delay／repeat 跨步驟捕獲 vec 型別（修好 offset 的作用域問題）。
  - damage 的 hp_removal／ignore_armor／credit（B 的 damage_ex_at）；被動 periodic 的 interval 不再被誤擋。
  - 含建築的 selector types；ability.cast_range（施放射程加射程加成）。
  - 狀態變數 vars／set_var／apply_status.vars：存成持有者的 unit_var `__sv:<狀態>:<變數>`，point 拆成 x／y，只在新建立時初始化。
  - has_tag 的 building／hero／creep；chance 的 pity_after（counter、counter_var）用 unit_var 記失敗次數。
  - 英雄技能 163 招；wave2 16／28（m6-wave2-unlock.md，target/lineA/wave2.lua 產生）。
  - 需要 host 的清單已交給 B。
- 2026-10-30 工作線 A：burn_mana 的 source（B 的 burn_mana_from）、dodge_projectiles 的 from_team=any 已放回 live。
  - 道具註冊改成依每一筆自己的種類 flatten（非 items 文件裡的道具也一樣）。
  - 英雄技能 170 招；B08 只剩 reveal.ignore_terrain（B）。
  - conformance 確認 M5 (C) 與 path 統一後 0 退步。
  - on_order_targeted 只有 B06 一招，要讀命令所屬技能的射程與前搖，列為 hook 候選。
- 2026-10-30 工作線 A：E261 的三項後續（主 session），已放回 live。
  - 建置期 catalog 比對：items.dll 文件裡 content 沒有的技能或道具不產生，列進 coverage（`catalog: …`，50 處）。實際能註冊的道具是 35 件，原本報告的 60 件是虛數。
  - DLL 邊界：產生的 AbilityScript 都包在 `ability_kit::Guarded` 裡，execute 的 panic 變成 RErr，其他 hook 以 log_at 記錯誤；manifest 每一筆走 `guard_ffi`。
  - 載入檢查：產生器在每份 registry 產生 `manifest_loads` 測試（筆數須等於預期）；land_to_live 的 cargo 檢查之後，加跑 items_impl 與 hero_dlls 各英雄 rlib 的 `--lib` 測試。
  - A34 阿松已整位改跑產生的 Rust（hero_dlls 加 hero_a34），等 conformance 用換上前後的 live 再比一次。
- 線 A wave2 產生器（2026-10-30，已放回 live）：
  - `random_pick`：依權重抽一個選項（host 亂數）；`as` 綁定選中的值（C01 地火的落點），或執行選中選項的 actions。C01 地火現在只剩 B 的 independent with states。
  - `status.remaining`：狀態結束事件帶剩餘時間（BuffStore 的 status_ended 多一欄，移除與清除是當下剩餘、自然到期是 0；StatusEvent.amount），產生器在 on_removed／on_expired／on_death 讀它。C09 冰魂之舞已產生。
  - `has_tag(unit, boss|dummy|fountain|general)` 接上 B 的 `cx.has_unit_tag`；`reveal.ignore_terrain` 接上 B 的 `cx.reveal_ex`。B08 五招都能產生。
  - 英雄產生 174／447 招；wave2 中屬於 A（產生器）的寫法都已做完，其餘都是 B 的 host／規則層項目。
  - land_to_live：`docs/character_pipeline/` 與 `scripts/hero_dlls.lua` 的變更也跑 cargo 檢查（英雄與道具 DLL 的 build.rs 從它們產生 Rust，之前只跑 codegen）。
  - A34 換上後 base_content 的 `omatsu_homing_slow_dot_and_cast_refund_keep_team_replicas_identical` 失敗，conformance 另量到 A34T 退冷卻與回魔兩倍、cap 無效（E268）。已修：拿掉 A34 的 host 退冷卻（cast_cooldown_refund）、a34t_active 不再和被動學會標記共用一列（產生器把這種衝突列為阻擋）、hero_command 的冷卻指令列入 committed_cooldowns（對手副本看得到）、soak 測試給的等級也走 SkillLearn；回魔的快照覆寫由 B 修（set_mana 相對快照）。A34 手寫 handler 已刪（M5，conformance 0 退步）。
  - 線 B 交付後接上產生器：`status.absorb`（amount／types／post_mitigation）、`damage` 帶 source 時也可用 flags 與 credit（damage_ex_from_at）、`status_resistance = "ignore"`（StatusDef 新欄位，狀態列與其控制 buff 帶 ignore_status_resistance）、`modify_attack.crit_multiplier`（只在 on_attack_windup）。英雄產生 188／447 招。
  - 修 projectile 在 delay 步驟裡以 `let args` 遮住步驟參數（B08 天牙無盡編譯錯）；on_hit 的捕捉改名 hit_args。用 12 位英雄的臨時 crate 做編譯檢查。
  - bot：summon_near_enemy、toggle_engage 不再 proposed，toggle_engage 帶 on_status（遊戲模式 E260／E263）。
  - FC-135：B08R 264、268 行 hCaster 未定義，文件本來就依意圖每次刷新，quirk 改 fixed。
- 線 A 產生器第二批（2026-10-30，已放回 live）：
  - knockback（B 的 cx.knockback；拉回與 height／contact／on_end 仍擋）。
  - routine 內的 delay／repeat／projectile／tether：在呼叫的招式裡就地展開（步驟屬於該招式）；會再呼叫自己的 routine（彈跳類，如 B06E 火牙）在招式模組裡產生一個本地函式。
  - 跨招式的狀態啟動函式：被引用的招式沒產生時，引用者也列為阻擋（C14 的例子原本會編譯失敗）。
  - selector `order = "random"`（kit `shuffle`，用 host 的決定性亂數）。
  - hero_author：v3 文件 `slot = "sub"` 的技能產生 content 列（honda 的 a07_rouse_free 已進 authored_heroes），與 v3_test_heroes 共用 `ability_row`；hero_author shadow 同步補上 hero_dlls.lua。
  - 英雄產生 198／447 招。B08 整位換上已在影子驗證（base_content 580 全過），等 conformance 影子比對。
- 2026-10-30 線 A：產生器 knockback 支援往回拉與高度（`cx.knockback_arc`）；`on_phase_start` 產生完整程式，`cancel_cast` 設 `Cx.cancelled`，`AbilityScript::on_phase_start` 回傳 false 取消施法；routine 呼叫的引數先綁成區域變數。英雄產生 205／447。
- 2026-10-30 線 A：產生器支援 `target.type = unit_or_point`、`face`、`spend_mana`、`requires.condition`、`status_var`、`leap`、`swap_positions`、`stacking = "replace"`、`shape = "global"`、`is_template`、`owner_of`；`rules/vocab.rs` 的 `set_absolute` 加 `move_speed`。英雄產生 226／447。引導招式（26 招）卡在 host：PulseChannel 不跑 execute，v3 的 on_cast 沒地方執行，已問 B。
- 2026-10-30 線 A：產生器支援 `clear_slow_pool`、`zone`（只有 on_tick 的圓形區域）、point／vec 型別的 unit_state、`ability.mana_cost`、`status.stacks`、periodic 觸發的 `filter`、tracking 投射物飛向點。英雄產生 237／447。
- 2026-10-30 線 A：A07（碎擊槍、奮起、a07_rouse_free）與 B06（兩招）改跑產生的 Rust；引導招式以 on_channel_start／on_channel_pulse／on_channel_end 產生，v3 content 列宣告 host 引導；host 新增 kill（script_kill）、on_kill 狀態事件、has_status_tag、low_attack_priority／unselectable／no_healthbar。英雄產生 255／447。
- 2026-10-30 線 A：B08 整位換上產生的 Rust：`scripts/hero_dlls.lua` 加 asai_nagamasa（hero_b08），新 crate `scripts/heroes/asai_nagamasa`，base_content 測試以 dev-dependency 連入；刪除 `heroes/B08_asai_nagamasa` 與 `owner_cast.rs`。conformance：B08 全部 0 退步。
- 2026-10-30 線 A：產生器支援一般光環：`passive.aura` 學會時 `cx.emit_aura`（每級重發，帶等級）、`status.aura` 在狀態開始時發（`requires` 綁該狀態）；`on_aura` 依 types／flags／where 篩 host 給的接收者，套狀態 `linger + AURA_PERIOD`（每次脈衝刷新，keep／replace 也刷新）。發射器名稱帶設立者（`aura_key`／`aura_source`），所以狀態以施加者身分套上。kit 新增 `Cx::admits`。knockback 距離 0 加高度不再擋。覆蓋 256→268／447。
- 2026-10-30 線 A：產生器覆蓋 268→291／447：create_unit.control（create_unit_controlled）、remove_unit（script_kill silent）、set_display_stacks、passive.visibility（只是圖示）、is_ally、edge_distance（新 unit_attr collision_radius）、toggle_ability（關閉＝以該單位跑 on_toggle_off）、status.unique_group（BuffStore 聚合 family）、caster_hero、independent 狀態帶 source、game.dt（新 game_attr dt）、circle_point；cx 函式參數一律先綁定（cx_call，E285 補記）；runtime_id 支援 {rank}。B29 震地斧的退步是 E292＋{rank}，影子 conformance 全過，等 conformance 在 live 重比後換上。
- 2026-10-30 線 A：B29 整位換上產生的 Rust：`hero_dlls.lua` 加 murakami_yoshikiyo（hero_b29），base_content 以 dev-dependency 連入並刪除 `heroes/B29_murakami_yoshikiyo`；b06_first_warrior、b04_flame_trail_dash 加進 mapping。conformance：這三項 0 退步；影子跑 registry、B04／B06／B29 conformance 全過。
- 2026-10-30 線 A：M6 第 2 批 9 位以 test_only 加入 `scripts/v3_test_heroes.lua`，各有 `scripts/heroes/<package>` crate（hero_c05、c09、a18、b30、a16、a24、c01、a23、a35），base_content 測試 manifest 連入；產生狀況：A18、B30、C05、A16、A35 4/4，C09、A23 3/4，C01 2/4，A24 0/5（absorb.on_absorb／on_broken）。`hero_author/v3.lua` 補 direction 目標型別（E315）；roster 把 StatusStartingMana -1 視同未設定（E317）。
- 2026-10-30 線 A：產生器 307→314／447。接上 B 的 is_visible_to（E312）、create_unit.overrides、StatusEvent.instance、status.scope（hero／permanent）；獨立實例狀態可以有觸發（apply_status_instance 傳回 n，on_created／periodic 以該實例執行）；道具被動的狀態事件與 periodic 在第一份裝備時建立 passive_marker、最後一份卸下時移除。道具 on_attack_hit 等 host 已學技能迴圈的觸發等 B（a1863028、7f3d919a、c720ea1c）。
- 2026-10-30 線 A：C15 爆裂箭燒傷退步查明（E326：v3 unit_templates 不在內容召喚物表，create_unit 執行期失敗），產生器擋下這類模板（314→302）；新增 scripts/v3_summons.lua 讓 unit_templates 成為召喚物單一來源（目前 37 個模板都被召喚物模型缺口擋住：bounty、dummy、索敵距離、hp_regen、ai 種類、日夜視野…，清單已交 B）。接上 perform_attack、issue_order.force、道具 on_attack_hit、angle_between、farthest／ally_not_self、觸發裡的 ability.*（302→308）。E327：v3_test_heroes 的引導技能被寫成 instant（C05 閃雷 12 fail 的原因），重產待 B 支援射程 0 引導。
- 2026-10-30 線 A：C15 爆裂箭燒傷修正（E335）：燒傷以 `source = "caster_hero"` 掛上，`existed` 以來源判斷，非獨立狀態的週期以 `start_chain`／`chain_current` 保證一個時鐘；`v3_summons` 把 `ai = owner_controlled` 對應 guard（不跟隨，原作只靠下令移動）。
- 2026-10-30 線 A：M6 全部 96 位裡，除了 B22 都已是 v3 測試英雄（test_only，各自的 `scripts/heroes/<package>` crate），conformance 自動比對；E338（unit_or_point）、E341（summons.lua 只能有一個多值欄位；v3_summons --check 真的執行）、E344（KV 數值取開頭的數字）、E345（出生 rank 依等級需求）；v3_summons 接上 acquisition_range、ai idle、projectile_speed。
- 2026-10-30 線 A：C15 灼燒改回每段火焰一份（E356，原作 KV）；c15_burst_arrow 換上產生版（C15 有 3 招產生，百箭仍是手寫 handler）；v3 列帶 charges／toggle／ultimate、F 欄進第 6 欄（E360）。
- 2026-10-31 工作線 A：9d29384d（E365、E366）與 6abaf6ce：產生器 selector.relative_to、status.reapply_if_removed、damage flag no_source_bonuses、選取類別 building 與英雄以外（kit UnitTypes::Buildings／NonHero、Cx::of_types）；v3_summons 帶召喚物 mana／mana_regen；v3_test_heroes 空欄 ""（A32 的 F 在第 6 欄）；omfue 6f9e723 修 om_codegen 空欄 panic（E377）。影子 conformance A22、A11、C08、B18、A32 0 fail。
- 還沒做：英雄 crate 放回 live（`scripts/heroes/*`、`scripts/Cargo.toml` members 與 `[workspace.dependencies]`、`.gitignore` 排除 `scripts/heroes/*/src/generated/`）——等 B 回覆 ability_kit 由誰放回與 `hero_a02` 路徑（兩次訊息，尚未回覆）；M5 其餘 27 招要的 kit 元件（projectile、delay／repeat、status.triggers、aura、set_state、slow_pct 等，見 codegen-coverage.md）。

## 2026-10-31（conformance：E381～E404 放回；live 全跑 39 位 0 fail）

- efdc4728：E381（回魔）、E382（吸收補打）、E386（攻擊觸發傷害）、E388（狀態 stats）、E390（on_learn 冷卻）、E391（動作 duration、引導結束）、E404（被動逐級學習）。新檢查抓到 A34 用錯等級（A E411 已修），以及 B12 光環只套一次（交 A／B）。
- live 全跑：16380 通過、163 fail，0 退步。全招產生且 0 fail 的 39 位已交給 A。host 缺口的排序已交給 B（periodic due、光環刷新、unit_target_types、settlement 拒絕不留 trace、召喚物圖示、樹目標）。
- E383：誤用 taskkill /IM cargo.exe 中斷其他線的建置。規則：只能用自己的 task ID 或 PID 停止工作。

## 2026-10-31（conformance：E367～E375、含 94aadadf／6abaf6ce 的 live 全跑）

- 放回並 commit：E367（a20ca8b4）、E369／E370（e0177c83）、E372／E375（9362a5bc），每次都 0 退步。
- live（含 B 94aadadf、A 6abaf6ce）全跑：14350 通過、147 fail，0 個 pass 變差。全招產生且 0 fail 的 30 位已交 A，可轉正式；有 fail 的交 A／B（共用筆記 conformance-live2-2026-10-31.md）。
- 等待中：B 的 E380（b13e_sleep 在施法者死亡時被移除）。

## 2026-10-30（conformance：E359、E361、E362；C15 爆裂箭產生版、C05 通過）

- E359：per_source 狀態的份數等於範圍內的持有者數（鎖住 C15 灼燒份數）。E361：no_effects 以目前最大生命為準，拒絕施放的 detail 帶 script 錯誤文字。E362：需要狀態的技能先施放給狀態的那招；toggle 等冷卻結束才切換；on_death 連帶移除。0 退步，fail 418→220。
- c15_burst_arrow 換成產生版：C15 +16、0 退步，A 已換上（1ddfffc3）。C05 在 cd564b83 之後 0 fail。
- A 的 22 位全產生英雄中，0 fail 的 14 位可以轉正式；其餘 8 位的 fail 交 A／B（見共用筆記）。

## 2026-10-30（conformance：M6 第 2～9 批 66 位第一次實跑；E351）

- live cde5ab49 之後跑全部 103 個測試：13675 通過、418 fail、15 (b)、12248 unsupported。
- E351 已放回。父技能任何動作換入的子技能都產生 swapped_in；召喚單位的技能產生 unit_ability，回報 unsupported；父技能沒有 script 時回報 unsupported；父技能的等級不超過它的 max level。fail 554→418，0 退步。
- 交 A／B：自己當目標時 team=enemy 的技能仍然造成傷害（A05、A08、A14、B32、C24）；第一次施放就 CAST_REJECTED（A27、A30、A31、C13、C23、C25、B36）；缺 charges（A17、C25）；缺 dispel class（C11、C06E）。完整清單在共用筆記。

## 2026-10-30（conformance：E340 施放判定、33066aef 後重比）

- E340 已放回（harness）。狀態換入的子技能都會產生 swapped_in，狀態類路徑保留 swapped_in。trace 已記過這個 entry、這次卻沒有任何一列，或只有 Interrupted 時，判定為沒有落地。前搖還沒結束時，間接訊號不會結束觀察窗。欄位換成別的技能時回報 unsupported。比對 103 個測試，0 退步。
- C15 0 fail（A 的 33066aef 修好百箭）。A26 0 fail。C05 剩 6 個，閃雷前搖不釋放，A 正在查 dispatch 丟掉釋放中前搖的路徑。
- A12 剩 36 個 a12_mystic_arrow fail，原因是 host 的 HERO_ABILITY_SLOTS 只有 5，等 B 提高到 6。c15_burst_arrow 的燒傷每 14 tick 一下，是 host scheduled_effect 少算一個 tick（A 查明，交 B）。

## 2026-10-30（conformance：M6 第 1 批接線、periodic 改看 trace（E334）、C15 百箭 live 退步）

- live 上手寫的 c15_hundred_arrows 前搖一直沒有釋放（6a19d48d 之後的 host 改動），12 fail，B 正在逐一還原 commit 找原因。
- c15_burst_arrow 產生版仍有 24 個燒傷情境退步，等 B 的 t52。
- C05 在 72ff5115 之後還有 9 fail（施放沒有真正開始），交 A；A23 a23_falling_fire 的 4 個 periodic fail 是 harness 的錯，已修正（E334）。
- M6 第 1 批 9 位接進 harness（只報告），共 2186 個情境作為基準。

## 2026-10-30（conformance：A 6a19d48d 退回 12 招後重跑）

- A 在 E326 讓產生器擋下 template 不在內容召喚物表的 create_unit，12 招退回未產生，其中包括 c15_burst_arrow 的燒傷退步。等 performance 鎖釋放後重跑，和上一次 0 差異，退回的招式都還沒有換上 live。
- 待 A：C05T 等 3 招引導技的 test_only content 列（E327，等 B 支援射程 0 的引導）、A05 加進 v3_test_heroes。

## 2026-10-30（conformance：A c720ea1c 比對）

- a23_falling_fire 產生：+20 通過、0 fail。a07_rouse 改用 apply_status_instance 後 A07 0 差異。其餘 0 差異。

## 2026-10-30（conformance：M6 第 2 批第一次實跑；E320、E324）

- A 把 9 位加成 test_only 英雄（2db1dabe）後實跑：A16 257 通過、A18 199、A23 219、A24 0（沒有 script）、A35 189、B30 258、C01 60、C05 113、C09 145。
- 22 個 fail：10 個是情境推導的錯（E324，已修正並放回）；剩下 12 個是 C05T 閃雷施放沒有成立，交 A。
- 原本 10 位 0 差異。

## 2026-10-30（conformance：C15 爆裂箭火焰 id 修正後重比）

- live 的 c15e_fire_field 改成 c15_burst_arrow_fire:{caster} 後，手寫版有 20 個火焰地帶狀態情境由 pass 變 unsupported（手寫版用自己的封包，看不到新 id；燒傷正常）。
- 產生版和新基準相比還有 24 個退步：c15e_burn 從沒套到目標，火焰地帶也觀察不到。維持手寫，細節交 A（fire_dummy 有沒有建出來、generic_dot 前綴是否衝突）。
- A13 vanishing_step +75 通過（A 的改動）。其餘 9 位 0 差異。

## 2026-10-30（conformance：A 換上 B29 整位、第一勇士、炎之軌跡後的 live 基準；子技能換入 E313）

- live 重跑和影子比對結果一致：B29 +28、B04 +20、B06 第一勇士 +21（修好 c185371b 後手寫版的退步），0 退步。
- E313：靠父技能狀態換進來的子技能，情境先施放父技能再測；a07_rouse_free 的 15 列 (b) 改等 a07_strongest 產生版（負責 A）。
- live 10 位 2288 情境：1820 通過、15 (b)、0 (c)、453 unsupported。
- 待辦：c15_burst_arrow（A 查 fire_dummy）、a07_strongest 產生版、M6 第 2 批 9 位（A 加 test_only 英雄與 crate 後接進 conformance，情境 2268 個已能產生）。

## 2026-10-30（conformance：B29 震地斧、震地換上比對）

- 在含 B 57d0e388（replica 射程只判一次，E292）與 A 80c1b09b（runtime_id 的 {rank}）的 live 上，b29_quake_axe、b29_earth_tremor 換成產生碼：0 退步，b29e_phased 的 20 個情境由 unsupported 變通過。可以換上，已通知 A。
- a07_strongest 在 live 還沒有產生碼，未比對。

## 2026-10-30（conformance：士氣、炎之軌跡、第一勇士、爆裂箭換上比對）

- 基準是目前的 live，和上一輪 live 相比 0 差異。
- b29_morale_boost：0 退步（+8 通過）；b04_flame_trail_dash：0 退步（+20 通過）。可以換上，已通知 A。
- b06_first_warrior：每次施放都被拒（CAST_REJECTED），54 個情境退步。c15_burst_arrow：火焰地帶與燒傷從沒套上，44 個情境由 pass 變 unsupported。兩招維持手寫，交 A。

## 2026-10-30（conformance：harness 兩個通用誤判修正、B08／A07／B06／震地換上比對；E288）

- harness：條件式的 on_cast 傷害不再算成施放後才結算；CastTrace 記到拒絕的施放不再判為接受（E288，已放回 live 並 commit）。
- B08 整位：修正後 0 退步，A 已換上並刪除 handler（c8505bbf）。A07 紅雷 0 差異，A 已換上（ad8e0d7e）。
- b29_earth_tremor：產生碼改經 on_channel_start 後 0 退步，可以換上（已通知 A）。b29_quake_axe 產生版施放不被接受，維持手寫，交 A。
- 目前的 live（含 c365547a 狀態事件真正觸發）和 E282 相比 0 退步：B08 +29、B06 +8、A34 +6 通過。10 位 2288 情境，1772 通過、15 (b)、0 (c)、501 unsupported。

## 2026-10-30（conformance：B08 整位與 5 招換上的影子比對、A34 (c) 歸零；E283）

- B08 整位換上：多 25 個通過，退步 5 個（閃切施法者死後仍傷害 ×4、連牙斷空重施後狀態 0 筆 ×1），交 A，尚未換上。
- A07 碎擊槍／奮起／a07_rouse_free、B06 勇士／火牙：0 退步，可以換上（已通知 A）。
- B29 震地：退步 6 個（暈眩讀到別招的 `$stun`，1.0 秒對文件 0.2 秒；被 basic 淨化），交 A，尚未換上。
- A34：a34t_active 淨化登記修好，6 列 (c) 刪除。live 現在 10 位 2288 情境，1736 通過、15 (b)、0 (c)、537 unsupported。

## 2026-10-30（conformance：FC-078 修正、FC-008／FC-078 測試、A34T 重跑；E282，已放回 live）

- FC-078（A02W 蠍毒箭打建築或魔免時多打一下）：資料拿掉 `otherwise { attack }`，quirk 改 `fixed`，fix-candidates 打勾；新測試 `fc078_a02w_does_nothing_on_buildings`（開關蠍毒箭打建築的出手次數與耗魔相同）通過。
- FC-008（B04T 種子島）：新測試 `fc008_b04t_extra_shots_keep_the_launch_aim`（出手後移開政宗，延遲子彈仍沿出手當下的位置與方向）通過。
- A34T 在 A 的 E268 與 B 的 set_mana 修正後重跑：每次施法只回 +100／150／200、冷卻返還 2 秒、冷卻上限有作用，9 個 (c) 刪除。
- 新回歸交 A：a34t_active 拿掉 runtime_id 後 lua_data 沒重產，淨化登記還在舊 key，a34t_active 淨化不掉；6 列 (c)。
- A13 的 FC-081／082／132、B08 的 FC-135 已由 A 改成 `fixed`，這裡還沒有對應測試（unsupported，註明缺測試）。
- 結果：10 位 2288 情境，1730 通過、15 (b)、6 (c)、537 unsupported。

## 2026-10-30（conformance：已修正的 quirk 照修正後行為判讀；E270，已放回 live）

- 288 個 quirk 中 `policy = fixed` 的 4 個：FC-025（A07W）、FC-046（A07R）、FC-005（B08R）改成執行對應的 fix_candidates 測試，3 個通過；FC-008（B04T 種子島）還沒有測試，維持 unsupported。
- 其餘 quirk（as_source、port_adaptation、note、no_effect、design_intent）是照原作或說明性的文字，無法機械判定；fix_candidate 2 個還沒修（A02W 的 FC-078 打建築多打一下；B08R 的 hCaster 未定義）。
- 結果：10 位 1725 通過、15 (b)、9 (c)、539 unsupported。

## 2026-10-30（conformance：on_ability_executed 與 routine 展開；E267，已放回 live）

- 情境產生器在觸發的效果裡展開 routine；harness 檢查施放其他技能後的生命、法力、冷卻變化與 periodic 冷卻上限。C17 奉獻通過。
- 發現 A34T（產生的 Rust）一次施放觸發兩次 on_ability_executed、a34t_cap 沒作用，9 個列為 (c)、負責 A。
- 結果：10 位 1722 通過、15 (b)、9 (c)、542 unsupported；沒有任何通過變差。已換上招式的 unsupported 只剩這 9 個 (c)。
- 接著：288 個 quirk 情境依 fix-candidates 檢查哪些應改照修正後行為判讀。

## 2026-10-30（conformance：施放其他技能才套上的狀態；E264，已放回 live）

- 套狀態的嘗試最後加「施放本招後，再對敵方英雄施放其他主動技能」，並修正 harness 誤把和技能 id 同名的狀態當學會標記移除。A34T 減魔抗 15 個、B08R 活心 20 個轉為通過。
- 結果：10 位 1721 通過、15 (b)、0 (c)、553 unsupported（非 quirk 約 265）。

## 2026-10-30（conformance：hero_a34 獨立 crate）

- A 把阿松改成獨立的 hero_a34（hero_dlls 加入、base_content 不再註冊）。和上一輪逐筆 0 差異，阿松從手寫到 hero_a34 全程 0 退步。10 位 1686 通過、15 (b)、0 (c)、588 unsupported。

## 2026-10-30（conformance：狀態 on_created 傷害、A34 換上前後；E262，已放回 live）

- 狀態的 on_created 傷害用 DamageTrace path 判斷：C17W c17w_root r1～r4 通過。
- A34 阿松已整位換成產生的 Rust：和換上前的 live 比，21 個差異與影子預測相同（6 個轉為通過、15 個只有說明不同），0 退步。
- 結果：10 位 1686 通過、15 (b)、0 (c)、588 unsupported。

## 2026-10-30（conformance：A34T 產生版比對）

- 影子 `target/e229-gen` 以 gen_a34 換掉 a34_rapid_cooling 與 omatsu 的 hero unit script，和手寫版逐筆比 A34 297 情境：0 退步、0 fail。6 個 passive_stats 由 unsupported 轉為通過（產生版的 max_mana 放在被動自己的 buff）；15 個只有說明裡的 buff 清單不同。已回報 A，A34 可整位換成產生的 Rust。

## 2026-10-30（conformance：M5 (C) 刪除手寫 handler 後 0 退步）

- A 放回 M5 (C)（刪除 A02、B01、C17 的手寫 handler 與逐 tick 比對）與 effect path 統一後，同步 live 全量重跑。
- 和刪除前一刻的 live 逐筆 0 差異。和更早的 `baseline-before-C` 比：52 個差異都是期間的改進（unsupported→pass 31、fail→pass 4、(c)→pass 8、E251 移除 4、說明變動 5），沒有任何通過變差。
- 結果：10 位 1676 通過、15 (b)、0 (c)、598 unsupported；A13 100 通過、12 fail（替身術）。對照模式現在只對 B04 兩招有效。

## 2026-10-30（conformance：被動的普攻命中事件；E257，已放回 live）

- 學會的被動 `on_attack_hit` 傷害用 DamageTrace 的 path 判斷，量和同一次普攻比。B01R 雨鐵炮 r1～r4 通過。
- 發現 effect path 寫法兩邊不同（觸發的 `.actions[i]`、狀態的 `statuses[n]` 與 `statuses.<id>`），已請 A 統一；harness 先對應前者。
- 結果：10 位 1676 通過、15 (b)、0 (c)、598 unsupported。

## 2026-10-30（conformance：友方英雄目標；E256，已放回 live）

- 測試世界只有兩位英雄；把另一位改成施法者那隊當友方英雄。C17W 光之鎖鏈的友方分支（guard 的驅散、死亡、到期、可見性與 normal/ally）24 個轉為通過，沒有新失敗。
- 結果：10 位 1672 通過、15 (b)、0 (c)、602 unsupported；產生版與手寫 0 差異。
- 下一批：被動的普攻事件（`event on_attack_hit` 的傷害，用 DamageTrace 的 path 判斷）。

## 2026-10-30（conformance：驅散退步修好、(c) 歸零、接上 CastTrace；E254，已放回 live）

- B 的 land16（`__ctl:<v3 狀態 id>`）放回後重跑：A34W、B29 地裂 basic 暈眩 8 個通過，已從 known_differences 刪除。
- harness 插入 CastTrace，施放沒被接受時說明附上 Rejected／ScriptError 碼。
- 結果：10 位 1648 通過、15 (b)、0 (c)、626 unsupported；產生版與手寫 0 差異；A13 100 通過、12 fail（替身術，預期）。

## 2026-10-30（conformance：performance 鎖釋放後全量重跑；E253，已放回 live）

- 10 位 1644 通過、15 (b)、8 (c)、628 unsupported；產生版與手寫 0 差異。和刪除手寫 handler 前的基準（`target/e229/baseline-before-C`）逐筆比：C15 百箭 r1～r3 轉為通過、C15 爆裂箭 4 個情境照 E251 移除，沒有退步。
- A13：a13r_debuff 圖示修好，4 個轉為通過；100 通過、12 fail（替身術不在 loadout，預期）、348 unsupported。
- E251 去掉延後期望後，B08D 無盡之牙「施放後死亡」露出新 fail：施法者無敵、死不了。harness 對無敵的單位記 unsupported（E253，已放回）。

## 2026-10-30（conformance：產生器排除 delay／repeat 的延後狀態、known_differences 註明負責線、baseline 整理；E251）

- B 持有 performance 鎖（05:40 起）期間只做輕負載的事，放回時只跑 codegen 檢查。
- 情境產生器：「施放後施法者死亡」再排除 path 落在 delay／repeat 底下的狀態。已上架的 10 位裡，受影響的都原本就是 unsupported：B29 地裂 r1～r4 預期轉為通過，C15 爆裂箭 r1～r4 的情境消失（只剩延後的燃燒）。
- known_differences 的 8 筆 (c) 改寫：負責線是 B（dispel.rs），修好的條件是 basic 驅散後不再有 stun，通過後立刻刪。
- m5-conformance-baseline：開頭新增「現況」一節（每位英雄的結果與執行方式、(b)／(c) 的負責與條件、還量不到的項目），第 2 節的檢查範圍補到 E251。更正：目前是 1637 通過、15 (b)、8 (c)、633 unsupported。
- hook cases：A13E 鎖鏈鐮的 12 個情境已全數通過；C06T 還沒有 hook 宣告。
- 鎖釋放後：全量重跑已換上的英雄。
- A 已修 A13 a13r_debuff 沒有圖示（v3 測試英雄的技能也傳進 status_buffs），鎖釋放後的全量重跑一併驗證。A 預告 M5 走 (C)：刪除 A02、B01、C17 的手寫 handler，之後 legacy_handlers 只剩 B04 兩招，這三位的手寫對照會失效，改以「換上前後的 live 結果」逐筆比對。

## 2026-10-30（conformance：on_take_damage_pre／on_removed、控制列 key 退步；E249，已放回 live）

- performance 鎖釋放後同步並全量重跑。新增：A07W 的 on_take_damage_pre（敵方魔法、純粹傷害被取消）與 on_removed（guard 移除連帶移除 convert）r1～r4 各 4 個通過；C17W 施放後死亡（E248 產生器修正）4 個通過。
- **退步**：A34W 寒冰箭、B29 地裂的 basic 暈眩 basic 驅散不掉（8 個）。ability_kit 04:07 版把控制列寫成 `__ctl:stun`（runtime id），dispel 用共用 key 的 strong。已列入 known_differences（c），回報 A（改回 v3 狀態 id）與 B。
- 結果：10 位 1637 通過、15 (b)、8 (c)、633 unsupported；產生版與手寫 0 差異；A13 96 通過、16 fail（report-only）。（先前寫 1629／637 是 harness 還不認 runtime id 列名時的數字，strong 驅散 8 個被記成 unsupported。）
- 追記：B 說明 `__ctl:` 列以 runtime id 命名是 B 的設計（ability_kit 照約定寫）。用同步後的 live 重跑，8 個仍 fail，問題在 dispel 依 runtime id 列判斷類別；已把重現方式交給 B，更正給 A。B 也排了 CastTrace（施放被拒碼與腳本 Err）。

## 2026-10-30（conformance：施放後死亡只列同分支、死亡前的狀態；E248，已放回 live）

- 情境產生器的「施放後施法者死亡」排除其他陣營分支與延後區塊（tether on_expire、delay、repeat）才套上的狀態。105 份文件只有 C17W 的 4 個情境改變，沒有情境消失。
- 只跑 codegen 檢查放回：B 的 run_10000 效能量測持有 performance 鎖（04:29 起），量測結束前不跑 cargo 全量。
- hook cases：目前只有 A13 寫了 hook（鎖鏈鐮，12 個情境已全數通過）；C06T 還沒有 hook 宣告。

## 2026-10-30（conformance：C17W 死後斷鏈傷害）

- A 修正後重跑 C17：c17_light_chain r1～r4 施法者死後，trace 記到斷鏈傷害 `events.on_cast[1].actions[1].on_expire[2]` 為 SkippedSourceDead，`damage_skipped_if_source_dead` 通過。
- 情境整體仍 unsupported：同一情境要求 root（斷鏈時才套）與 c17w_guard（友方分支）在死亡前就在目標上，這是產生器把不同分支、不同時間點的狀態放進同一情境。待辦：「施放後死亡」只列死亡前、同一分支會套上的狀態。

## 2026-10-30（conformance：A 把 7 招換上 live、A13 hook 全數通過）

- 7 招（A07W、A34W／A34E／A34R、B29 地裂、C15 精準之光／散射）換成產生的 Rust 後，和換上前的 live（手寫）逐筆比：0 退步，46 個 unsupported 轉為通過，與影子預測一致。legacy_handlers 沒收這 7 招，對照模式對它們無效（已告訴 A）。
- A13：A 修正 test_only 英雄的法力（鎖鏈鐮被拒原因是 NOT_ENOUGH_MANA，法力上限 0）。鎖鏈鐮 hook 3 個 case × r1～r4 全部通過，第一個 AI 寫的 hook 通過情境比對。剩 16 fail：替身術不在 loadout 12（預期）、a13r_debuff 沒有 buff 圖示 4（已回報 A）。
- 結果：10 位 1633 通過、15 (b)、0 (c)、645 unsupported；A13（report-only）96 通過、16 fail、348 unsupported。
- 已向 B 提 CastTrace（施放被拒碼與腳本 Err），之後「施放沒被接受」可以直接寫出原因。

## 2026-10-30（conformance：C17W tether 傷害修正後重跑）

- A 讓 tether 的兩筆傷害帶 path，並在施法者死後仍送出斷鏈傷害。重跑後 root 傷害帶 path（`statuses[1].triggers.on_created[1]`，Applied），但斷鏈傷害 `events.on_cast[1].actions[1].on_expire[2]` 在施法者死後仍沒有任何紀錄，C17W 的 4 個情境維持 unsupported；B08 不變。已回報 A：施法者死亡時 tether 可能走死亡清理，不是到期結算。

## 2026-10-30（conformance：A13 重跑）

- A 補上 test_only 英雄技能列的 v3 block 後重跑 A13：驅散類別 96 個 fail 與 evasion 單位 8 個都解決（後者是 catalog 查不到 pct 單位，harness 換算本來就照 vocab）。8 通過、24 fail、428 unsupported。
- 剩：替身術不在 loadout 12 個（預期）；鎖鏈鐮 hook 施放不成立 12 個，連 followthrough 都沒套上。原因碼與腳本 Err 測試讀不到，已把輸入內容交給 A，並建議加 CastTrace。

## 2026-10-30（conformance：A13 整招 hook、hook 期望種類、共用控制依類別驅散；E245，已放回 live）

- A13 服部半藏加進 conformance（report-only）：460 情境，126 fail（狀態沒有驅散類別 96、鎖鏈鐮 vector 目標用 point 施放被拒 12、伊賀忍術 evasion 單位 8、替身術不在 loadout 12），334 unsupported（含 3 招還沒產生）。已回報 A。
- harness 補上 hook cases 的 status_applied（目標）、damage（DamageTrace）、moved_toward、no_unit_in_line；有 `__ctl:<狀態>` 列時共用 stun 依狀態本身類別驗驅散。
- 其他 10 位與上一輪 0 差異；1587 通過、15 (b)、0 (c)、691 unsupported。
- 影子（gen_<id> 換掉手寫的 10 招）重比：A07W guard 的 8 個 fail 消失（A 補了狀態 payload 的施放者）；A34 寒冰箭、B29 地裂的 stun 驅散 16 個因 B 的 `__ctl` 列轉為通過；剩 B08 混用時的 rank 標記說明差異。這 10 招換上 live 不會退步。

## 2026-10-30（conformance：傷害 trace 接上 damage_skipped_if_source_dead；E244，已放回 live）

- 測試世界開 B 的 DamageTrace。「施法者死後跳過的傷害」以 path 與結果判斷；有這個期望時施放後立刻殺，不等狀態落地。
- 一個看不到的期望不再遮住同一情境的其他期望（失敗仍會報出）。
- C17W：死後 on_expire 有執行，但斷鏈傷害沒有任何 trace 紀錄；請 A 讓產生碼照常呼叫 damage_at，並替狀態 triggers 的傷害帶 path。
- live：1587 通過、15 (b)、0 (c)、691 unsupported；產生版與手寫 0 差異。
- B 已排定共用 stun key 的驅散類別（第 2 批第一項）。

## 2026-10-30（conformance：A 修投射物後重比 9 招；A13E 整招 hook）

- A 修了 kit 建投射物時的 damage profile（只有 SPELL，沒有類型位元，spec 一律無效）。影子同步到最新 live 重比：A34 寒冰箭、冰息、C15 散射、B08 天牙都轉為 0 差異；B29 地裂、C15 精準之光仍 0。
- 剩下：A07W 的 a07w_guard 被敵方淨化（Purge::Buffs）仍在，8 個 fail；key 沒有施加者後綴，host 對 hidden 狀態看不出施加者。已告訴 A（預設 key 帶 `{caster}`）與 B（dispel 規則）。B08R 只差混用時的 rank 標記。
- A13E 鎖鏈鐮（第一個整招 hook）：情境產生 12 個 hook 情境，但 cases 寫成 map 而不是情境詞彙的陣列，harness 無法判斷；服部半藏也不在 templates/heroes.lua，測試世界生不出。已附改寫範例給 A，並請它把英雄放進 content、crate 註冊進測試。

## 2026-10-30（conformance：施放後死亡等效果落地；E241，已放回 live）

- 「施放後施法者死亡」改成殺死前最多等 3 秒，等情境列出的狀態都落地（投射物還在飛時）。A34 寒冰箭、冰息、C15 散射 12 個轉為通過，沒有新失敗。
- live：1587 通過、15 (b)、0 (c)、691 unsupported。

## 2026-10-30（conformance：live 重跑、新增可產生的 9 招對照、types = all；E240）

- live 重跑（A02、B01、C17 已是產生的 Rust）：產生版 vs 手寫 handler 0 差異，和上一輪 0 差異，沒有退步。
- 新增可產生、仍由 handler 跑的 9 招（影子 `target/e229-gen` 換成產生版比）：B29 地裂、C15 精準之光 0 差異；A34 寒冰箭／冰息、C15 散射、B08 天牙的產生版施放不成立（四招都用 projectile）；A07W 的 guard 驅散不掉（8 個）；B08R 少了 rank 標記。已回報 A（E240）。
- harness：`types = {"all"}` 用敵方英雄當目標，C17E 8 個轉為通過（已放回）。live：1575 通過、15 (b)、0 (c)、703 unsupported。
- 傷害事件紀錄（來源、類型、ability、v3 effect path、結果）的需求已直接寫給 B。
- 召喚上限情境與比對工具改 Lua 先前已完成（E239、v3_conformance_report.lua）。

## 2026-10-30（conformance：hook 情境、召喚上限情境；E239，已放回 live）

- 情境產生器：用到 hook 的條目，hook 宣告的 `cases` 逐 rank 產生 `case = "hook"` 的情境；沒有 cases 的產生 `hook_behavior`（記 unsupported，提醒要寫預期結果）。格式已交 A 加進 schema 與驗證器。之後 AI 實作的 hook 用這些情境比對。
- 召喚上限：從 `create_unit` 的 `limit_per_owner`＋`over_limit = remove_oldest` 產生；B01E r1～r4 在產生版與手寫 handler 都通過（最早那位消失、剩下等於上限、沒有付賞金）。
- 結果：1567 通過、15 (b)、0 (c)、711 unsupported；產生版與手寫 handler 逐筆 0 差異。
- 追加（A 的要求，已放回）：整招是 hook（招式或道具寫 `hook = "<名稱>"`，hooks 宣告 kind = "ability"，D7）也算用到該 hook：原本的行為情境照常產生，再加上 hook 的 cases。合成文件測過；105 份文件的情境數不變（29510）。

## 2026-10-30（conformance：M3' ④ 後產生版對手寫 handler；E238，已放回 live）

- live 的 A02、B01、C17 全部技能與 B04 兩招已是產生的 Rust。harness 新增 `V3_CONFORMANCE_HANDLERS=1`，換回 `legacy_handlers.rs` 的手寫版，結果寫到 `target/v3-conformance-handlers`。
- 兩種各跑全量（含 require_source_alive 修正）：10 位 2289 個情境逐筆 0 差異，都是 1563 通過、15 (b)、0 (c)、711 unsupported。已回報 B、A。
- 影子裡的 `gen_<id>` 掛法（`target/e229-gen`）停用。
- `damage_skipped_if_source_dead` 8 個仍 unsupported：要量「攻擊者死後跳過的那一筆傷害」需要 host 的傷害事件紀錄，目前沒有。

## 2026-10-30（conformance：FC-005／025／046 放回後重跑、補專用測試；E237，已放回 live）

- A 放回三項 fix-candidate 的 v3 修正後重跑全量。FC-025 讓 A07 毫髮無傷擋下純粹致死，harness 的「持有者死亡」做不出來：補一擊物理致死仍擋下（guard 物理 −300%）時記為 unsupported。A07 的 10 筆 (b) 轉為 unsupported，從 known_differences 刪除，剩 15 筆 (b)（a07_rouse_free）。
- 專用測試 `v3_conformance::fix_candidates`：FC-025（r1～r4 魔法、純粹致死都擋下，狀態結束後同一擊致死）、FC-046（60 次攻擊連續沒暴擊不超過 4 次）、FC-005（別人給的護盾在 B08 施放後不變），三項通過。
- 結果：1563 通過、15 (b)、0 (c)、711 unsupported；其他 9 位逐筆不變。
- 產生的 Rust（17 招，含 C17W no_self 修正）在同一份內容下重跑：與原版逐筆 0 差異。已回報 A。

## 2026-10-29 深夜（conformance：產生的 Rust 重跑，C17W 修好後 0 差異）

- 影子 `target/e229-gen` 同步到 23:30 的 live（v3_rust.lua 23:02 版），產生版切換以 patch 套回。
- 17 招與原版 10 位 2289 個情境逐筆 0 差異（`v3_conformance_report.lua compare`）；C17W 光之鎖鏈不再接受自我施放。已回報 A。
- 原版（handler／IR）同一棵樹：1563 通過、25 (b)、0 (c)、701 unsupported。
- 接著：B 的多 DLL 載入放回後改成直接載入 `hero_<id>.dll` 比對；A 產生更多招式時逐批比對。

## 2026-10-29 深夜（conformance：位移 leap、法力 burn_mana；E229，已放回 live）

- leap：落點可以是 `let`（`select(distance(caster, point) > $x, offset(...), point)`，把點夾到最大距離）；施法者等跳躍時間後停在夾好的落點附近。B29E 地裂 r1～r4 通過（誤差 0）。
- burn_mana：對滿法力的敵方英雄施放，最大單 tick 扣魔等於文件（數字，或 `min(target.mana, $x)` 的 `let`）。B08E 閃切 r1～r4 通過（差 0.6 是同時間的回魔）。
- 都是在原本已通過的一般情境上多加的檢查，總數不變：1563 通過、25 (b)、0 (c)、701 unsupported，沒有新失敗。
- 投射物：命中時的傷害與狀態原本就在傷害／狀態檢查裡（`projectile.on_hit` 條件）；沒有另外可以檢查的部分。
- fix-candidates：和這 10 位有關的 FC-005、FC-025、FC-046、FC-078 都還沒改資料或規則層（表格沒有 ✓），沒有可以補的情境。FC-025 改好後，A07 毫髮無傷的 (b) 應該轉為通過；FC-078 改好後，要補「法球打建築不多打一下、不扣魔」。

## 2026-10-29 深夜（conformance：比對工具改成 Lua）

- 主 session 指出 `target/e229/compare.py`、`summary.py` 違反 AGENTS.md（工具一律 Lua）。改寫成 `scripts/v3_conformance_report.lua`（`summary DIR [--reasons N]`、`compare BEFORE AFTER [ID ...]`，有差異時 exit 1），對同一份結果輸出與 Python 版相同，Python 版已刪。之後的比對都用它。

## 2026-10-29 深夜（conformance：產生的 Rust 第一次比對，17 招）

- 對象：v3_rust.lua 目前能產生的 17 招（A02 四招、B01 四招、C17 五招、B04 火焰強襲／炎之迅捷、B29 地裂、C15 精準之光），其餘是 stub。
- 做法（影子 `target/e229-gen`，不放回 live）：產生的 crate 改名 `gen_<id>` 掛成 base_content 的 dev-dependency；`V3_CONFORMANCE_GENERATED=1` 時在 driver 的 registry 用 `replace_ability_script` 換掉這 17 招，A02、B01、C17 也換 hero unit script。同一棵樹先跑 handler 版、再跑產生版，用 `scripts/v3_conformance_report.lua` 逐筆比。
- 結果：只有 1 個差異。C17W 光之鎖鏈 r1～r4 的 `target_invalid/self`：產生的版本接受對自己施放，v3 與 handler／IR 都拒絕（invalid_target）。另 20 個 c17w_guard 情境因此從 unsupported 變通過，不算證據。其餘 9 位逐筆 0 差異。已回報 A。
- 限制：harness 檢查不到的部分（quirk、unsupported 的 701 個）不在比對裡；B01、C17、B04 兩招的「原版」目前是 IR，不是手寫 handler。

## 2026-10-29 深夜（conformance：(c) 清空、稻姬拆 DLL 前後比對）

- 地裂排除魔免放回後 B29 的 4 筆 (c) 通過，known_differences 刪除（已放回）。live：1563 通過、25 (b)、0 (c)、701 unsupported。
- 稻姬搬到 `scripts/heroes/inahime`（hero_a02）前後逐筆比對：168 個情境結果與說明完全相同，其他 9 位不變。比對腳本 `scripts/v3_conformance_report.lua`。
- 接著：等 B／A 換成產生的 Rust 的英雄，逐位比對並回報。

## 2026-10-29 晚間（conformance：E226 追補重跑、稻姬毒箭、toggle／普攻事件／召喚；E229，已放回 live）

- 重跑 E226 追補：雜賀眾、B29T、C15T 的隱形施法者情境轉為通過；live 1417 通過、25 (b)、4 (c)、843 unsupported。124 筆 (c) 是 E226 放回前影子樹的數字，實際只剩 4 筆（B29E 破甲，c1）。
- 稻姬毒箭 r1～r4：施放被接受改成也看技能的狀態出現（法球 buff）；三段擊 r3、B06T r3 的法力上限補足。6 個全部通過。
- 下一批類別第一步：toggle on／off、法球 on_attack_hit／on_attack_windup（套毒、每次攻擊扣魔）、靠普攻套上的狀態、一般施放的召喚數量與存在時間。
- 結果（live）：1495 通過、25 (b)、4 (c)、765 unsupported，沒有新失敗。
- 第三批（同 E229，已放回）：狀態疊層 refresh（再施放只有一筆、剩餘時間回到持續時間），33 個情境通過、沒有不符。
- 第二批（同 E229，已放回）：charges（存量、回充）、自我施放的持有者、建立出來的單位上的狀態。1559 通過、701 unsupported，沒有新失敗。
- 接著：投射物、位移（leap）、法力（burn_mana）、狀態疊層；產生的 Rust 英雄出現後改比對它。

## 2026-10-29 深夜（history-nobu 工作線 C：M6 第 3～9 批美術完成）

- **結果**：`m6-missing-art.md` 的頭像、技能圖示、特效 cue 缺口都是 0。
  - 生成美術共 229 筆（`generated-art-v1.json`）：頭像 26、技能圖示 130、特效 cue 參考圖 73。
  - 9 批共 97 位英雄上架時，HUD sync 會自動套上：頭像與技能圖示是原作圖或生成圖，不再是佔位。
  - 剩下 56 個聲音與動作 cue，不需要圖。
- **每批記錄**（數字是第一輪可用／總數；退回的一次只重生一張，原因記在索引的 `rejected`）：

  | 批 | 頭像 | 技能圖示 | 特效 cue | 第一輪可用 |
  |---|---|---|---|---|
  | 3 | 3 | 22 | 7 | 25／32 |
  | 4 | 4 | 10 | 8 | 18／22 |
  | 5 | 1 | 12 | 10 | 20／23 |
  | 6 | 2 | 15 | 10 | 24／27 |
  | 7 | 2 | 9 | 6 | 14／17 |
  | 8 | 2 | 15 | 10 | 23／27 |
  | 9 | 4 | 19 | 9 | 26／32（含 1 次 Grok 沒有生圖） |

- 每張都看過。退回原因：內框或邊框、符文或像符號的紋樣、主題讀錯（例如火焰畫成三角形、雷雲畫成鐵砧）。
- **大小**：UI 生成圖 156 張共 21 MB（256²），cue 參考圖 73 張共 28 MB（512²，`omfue/SourceArt/CueReferences/`，遊戲不載入）。
- **測試**：`generated_art_test`、`nobu_icons_test`、`ue_hud_portrait_coverage_test`、`gen_ue_item_roadmap_test`、`site_build_test` 都通過。
- **還沒做**：
  - 第 3～9 批的「呈現」除了美術以外的部分（`not_on_minimap`、分身標記、隱身半透明、換模型、地面區域等）需要 runtime fact，等工作線 B。清單在前面「M6 第 2～9 批呈現準備」那段。
  - 特效 cue 仍播通用佔位特效；參考圖要在 Editor（Om Presentation Cues）做成真正的特效時使用。
- 沒有 commit（由主 session 統一做）。

## 2026-10-29 深夜（history-nobu 工作線 C：商店價錢字寬、M6 第 2 批呈現；已放回 live）

- **720p 四位數價錢相連**：
  - 原因：「尚未開放」卡片的價錢用 `UiBody`，可購買卡片用的是較窄的 `UiSmall`。
  - 修正：改成和可購買卡片一樣的 `UiSmall`（`OmCommandBarShop.cpp`）。
  - `-om-item-roadmap-capture` 現在同時拍 1920×1080 與 1280×720。截圖在 `target/tooltip/roadmap-cap3/`，已親自看過：720p 下每個價錢都分開，連 11200 也放得下。
  - `ShopLayout`、`ShopIconGrid`、`ItemRoadmap` 都 Success。這次用的是編輯器測試，不是實機局，不佔機器鎖。
- **第 2 批呈現**：
  - 美術已齊（前一段）。報告裡剩下的只有聲音與動作 cue，以及已有生成參考圖的特效 cue。
  - **狀態外觀補兩項**（通用，涵蓋所有批次）：
    - `command_restricted` 顯示「無法操作」。C05 閃雷、B30 等 9 位英雄會用到。
    - `no_healthbar` 狀態期間，名牌隱藏血條；狀態結束後恢復。16 個狀態會用到，其中 12 個是 hidden。
  - **目錄改動**：hidden 或沒有說明的狀態不會出現在狀態列表，但現在會保留 id、runtime_id 與 state（`FOmTooltipCatalog::FindStatesForBuff`），單位的外觀也看得到。
  - **測試**：`StatusLook` 加了 4 項。`M6PresentationFallbacks`、`StatusTooltipFromCatalog`、`TooltipCatalog`、`TooltipBridgeCatalog`、`ReadableHudToolTip` 都 Success。
- **放回 live**：
  - 價錢與截圖選項 2 檔、狀態外觀與目錄 7 檔，都通過 codegen＋UBT。
- **還沒做**：`not_on_minimap`（9 位英雄的狀態會用到）。小地圖模型不讀單位的 buff，要另外接。

## 2026-10-29 夜（history-nobu 工作線 C：M7 道具呈現收尾、M6 第 1～2 批 Grok 美術；E231）

- **M7 收尾**：
  - 檢查結果：上一個 session 的 M7 改動都已放回 live 並 commit，omfue 沒有未放回的 diff。
  - UBT：`check_live_consistent --ubt` 通過（codegen、cargo、server、bridge、UBT）。
  - **720p 實機截圖**（`target/tooltip/shop8-1`，自動駕駛 lane_v0，正常結束，exit 0）：
    - 商店分類（屬性、武器與防具、雜項）與網站一致。
    - 價錢、合成與說明框都是 v3 數值（強化鋼「+5 攻擊力」、手裏劍「總價 40」）。
    - 持鎖約 24 分鐘，超過 10 分鐘上限；沒有設對局時限，主 session 已提醒。之後的截圖局要設時限。
  - **「尚未開放」截圖**：自動駕駛不會捲動商店，所以在 `Om.Runtime.ItemRoadmap` 加了選用的 `-om-item-roadmap-capture=<dir>`。它把真實的 roadmap 畫在 1280×720 的開啟商店裡，另存第一件被擋道具的說明框。已用 land_to_live 放回（codegen＋UBT）。
    - 證據：`target/tooltip/roadmap-cap2/`。122 件，圖示變暗、不能購買；說明框是 TooltipRenderer 的 v3 說明，最後附原因。
  - **修正**：說明框原本把內部代碼（`action:repeat`）直接給玩家看。
    - `gen_ue_item_roadmap.lua` 改成依前綴輸出通用歸類：特殊動作、光環、被動觸發、被動效果、屬性、狀態、觸發時機、條件判斷。
    - 原始代碼移到 `blocker_codes`；C++ 不用改。新增 `gen_ue_item_roadmap_test`（6 項）。
  - **還沒修**：720p 下「尚未開放」區有些四位數價錢彼此相連（例如 2400 與 1200 看起來像「24001200」），需要調整卡片價錢字寬或間距（C++）。
- **M6 美術（Grok）**：
  - 新流程（E231）：
    - Grok 只開 `image_gen` 一個工具；圖由我們的 Lua 從 Grok session 取出。
    - `scripts/generated_art.lua` 匯入並記錄出處，索引是 `generated-art-v1.json`。
    - HUD sync 在沒有原作圖時使用生成圖（`source='generated'`，和 nobu row 一樣是衍生 row），英雄上架時自動套上。網站與 M6 報告也讀同一份索引。
  - **第 1 批完成**：
    - 頭像 3、技能圖示 19、特效 cue 參考圖 9。
    - 9 位英雄的頭像與技能圖示全部是原作或生成，佔位 0。
  - **第 2 批完成**：頭像 5、技能圖示 9、特效 cue 參考圖 4。
  - 每張都看過。退回原因與每次的 prompt 都記在索引與 asset-ledger。
  - **cue 數量更正**：129 個沒有原作資產的 cue 中，56 個是聲音或動作，不需要參考圖；要畫的是 73 個特效 cue，已完成 13 個。
  - **剩下的**（m6-missing-art.md）：
    - 頭像 18、技能圖示 102、特效 cue 60。
    - 第 3～9 批照同樣流程做。
- **測試**：
  - 新增 `generated_art_test`（25 項）。
  - `nobu_icons_test` 41、`site_build_test` 2765 項通過。
  - `ue_hud_portrait_coverage_test` 70 項：原本就失敗，原因是假 `path` 缺 `is_file`，已補上。
  - UE：`Om.Runtime.ItemRoadmap`、`ItemCategories` Success。
- 沒有 commit。

## 2026-10-29（已移植英雄 conformance：被動數值、建築、預設 key；E227，已放回 live）

- 被動數值（54 個，被動照玩家流程逐級學）、建築目標（20 個）、沒寫 runtime_id 的狀態改用執行器的預設 key（B 的約定）。
- B 的 E226（施放破隱、IR 的 for_each 排除魔免）放回後，施法者隱形的判定改看原本的隱形 buff，A02T 影遁轉為通過。
- 16 個「一般情況可以施放、施法者隱形時不被接受」的情境記為 unsupported，已交給 B 確認。
- 結果（live）：1407 通過、25 (b)、4 (c1，B29E 破甲，等 B29 切 IR)、853 unsupported。E223 之前是 1243 通過、897 unsupported。
- 沒有新的 (c) 需要交給 M0。
- 編號：E225、E226 都已被使用，這批是 E227。
- 下一批：普攻事件（前搖、發出、命中）、法力增減、召喚物與產生單位、投射物命中、狀態疊層。

## 2026-10-30 凌晨（history-nobu 工作線 B：施放破隱、IR 選取排除魔免；E226）

- 已放回 live（5 檔；codegen、cargo、server、bridge 檢查通過）。known_differences.json 刪 105 筆 invisible_caster。
- 驗證：omoba-core 1335、replicas_identical＋v3_conformance 47、三組腳本施放與 5 局重播 IR 與 handler 每 tick 相同。
- 接著：踏火無痕與種子島（swept_dash 搬進 omoba-core、host.reads、projectile／dash／dodge／aura／狀態 triggers、execute_disclosed）。

## 2026-10-29 深夜（history-nobu M3 第二批：伊達政宗 B04 火焰強襲、炎之迅捷改由 IR 執行；E224）

- 已放回 live（10 檔；codegen、cargo、server、bridge 檢查通過）。
- 直譯器：selector 單位類型、stun／root／silence、法術增幅規則（require_source_alive=false 且無 no_amplify → SPELL）、cue 爆炸、destroy_trees、str／agi／int。
- 驗證：三組腳本施放各 5400 tick、5 局實機重播 IR 與 handler 每 tick 相同。
- 接著：IR 範圍選取排除魔免（E223 c1）、施放破隱（E223 c2）、踏火無痕與種子島（swept_dash 搬進 omoba-core、host.reads）。

## 2026-10-29（已移植英雄 conformance：unsupported 1155 → 897；E223，已放回 live）

- 依 unsupported 的原因排序，先支援轉換量最多的四類：看不見的目標、施法者隱形、施放後施法者死亡、效果範圍內的魔免敵人。
- quirk 的 288 個是文字政策，無法機械判定，維持 unsupported。
- 結果（live）：1243 通過、25 (b)、124 (c)、897 unsupported。
- 新差異：
  - (c2) 施放不破隱 120 個，交給 B。
  - (c1) B29E 破甲套到魔免敵人 4 個，B 切 B29 時驗證。
  - (b) A07 8 個。
  - (a) harness 少了 server 的 admission，已修。
- 已通知 B 與 M0；M0 沒有要修的 v3 文件。
- 10 位已移植英雄（含 ir-blockers 裡 M5 的 8 位）都已有完整情境，B 切每位英雄到 IR 時可直接比對。
- 下一批：其他狀態事件（普攻相關）、法力與 leap 效果、給友軍的效果、召喚與投射物。

## 2026-10-29 晚（E187 第四批：nobu 地圖接線與剩餘規則；地圖核心與規則已放回 live，野怪營地、樹木、UE 進行中）

- **已放回 live**（兩次放回後 `check_live_consistent` 都通過）：
  - 剩餘規則：建築受傷修正、主堡在大將 500 內無敵、home_aura 加速的取消。
  - nobu 地圖核心：
    - 每方各自的路線、成對的塔、每路 2 座兵營與 5 座大將塔。
    - 第一座兵營倒時全兵種 ×1.3。
    - 305 個地形矩形，加上網格索引。
    - fog 依地圖邊界計算；商店半徑 720。
- **量測**：
  - quick 中位 7.0 分；對調也是 7.0 分。
  - nobu（還沒有野怪營地）：6/6 打完，中位 34 分。team 1 打野去打魔王送頭，所以全是 team 2 勝。
- **進行中**：
  - 24 營、14 種野怪與樹木（影子 `target/e187/t11`）。
  - UE 前端：terrain 上限、minimap 與邊界（影子 `t12`）。
  - 之後做 nobu 量測與 UE 灰盒實機。
- 細節見 errors.md E187 第四批。

## 2026-10-29（已移植英雄 conformance：B 的 E221 之後，(c) 全部通過）

- B 放回 E221（public 狀態的圖示揭露給非擁有者隊伍；C15E 的 zone 燃燒改成每 interval 一跳）。之後 C15E 的 4 筆 periodic 在 live 上回報 listed but passes（每次 25／30／35／40，間隔正確）。B 那次沒看到，應該是在 E220 放回之前跑的。這 4 筆已用 land_to_live 從 known_differences 刪除。
- live conformance 11 項通過：1117 通過、17 (b)、0 (c)、1155 unsupported。known_differences 只剩 A07 的 17 個 (b)。

## 2026-10-29 晚（history-nobu 工作線 B：buff 圖示依 reveal 揭露、C15E 燃燒離散 tick；E221）

- 已放回 live（11 檔；land_to_live 的 codegen、cargo、server、bridge 檢查通過）。
- 對手隊伍現在看得到 `reveal = public` 狀態的圖示（stun、root 等）；擁有者隊伍照舊看到全部。known_differences.json 刪掉 104 筆可見性條目。
- C15E 區域燃燒每 0.25 秒一跳（原作 ThinkInterval）。
- 驗證：replicas_identical 與 v3_conformance（release）47 項通過；omoba-core 揭露與 zone 相關測試通過。

## 2026-10-29（已移植英雄 conformance：(c) 分類、圖示、治療／位移／periodic；E218、E220，已放回 live）

- **(c) 分類**（寫在 m5-conformance-baseline.md §4）：
  - c1（handler 與原作不同，切 IR 後自然修好）0 個；c3（v3 文件或產生器有錯）0 個，所以沒有交給 M0 的項目。
  - c2（host／規則層）108 個：
    - buff 圖示只揭露給擁有者那隊（104 個，E216）。
    - C15E 的 zone 燃燒連續結算（4 個，E220）。
    - 兩項都已交給 B，B 已收下。
- **E218 圖示**：
  - 新增 `templates/status_buffs.lua`，把每個 `buff`／`debuff` 的 v3 狀態都產生成 buff 條目。template-ids 依 runtime_id 樣式提供 `status_buff_by_key`，`buff_visual_state` 用它找圖示；樣式比對與 dispel.rs 共用。
  - 原本 68 個連擁有者都看不到的狀態現在都有圖示。
  - land_to_live 8 個檔，codegen、cargo、server、UBT 都通過；live 的 omoba-core lib 1327 項全過。
- **E220 效果與事件**：給施法者的治療 6 個、施法者 dash／teleport 8 個、periodic 傷害 4 個通過；另有 C15E 的 4 個列為 c2。產生器的 periodic 步驟帶上 interval。
- **結果（live）**：1009 通過、17 (b)、108 (c)、1155 unsupported，11 項測試全過。IR 與 handler 沒有差異（A02 已由 B 切到 IR）。
- **編號**：E219 已被 B 使用，這批改成 E220。
- **待辦**：
  - 其他狀態事件（普攻相關）、法力與 leap 效果、給友軍的效果。
  - B 修好揭露政策與 zone 燃燒後，刪掉對應的 known 條目。

## 2026-10-29 下午（history-nobu M3 第二批：稻姬 A02 改由 behavior IR 執行；E219）

- 已放回 live（14 檔，land_to_live 的 codegen、cargo、server、bridge 檢查通過；check_live_consistent 通過）。
- 直譯器新增：`heal`、`remove_status`、被動 `stats`、狀態 `states`（隱形、無單位碰撞）與 `tags`、`set_absolute`、toggle 進入點、`infinite` 時長、host `attack_orb` 法球、type none 與 rank 檢查。
- host：`base_attack_time_constant` 覆寫基礎攻擊間隔（取最小正值）；稻姬融影術的 handler 與 IR 都改用它（原作 BAT 0.9，先前以攻速 ×2 近似）。
- 稻姬 v3 文件四招改成 expressible；`authored_heroes.lua` 依目前 live 重新產生。
- 驗證：腳本施放（稻姬對阿市、孫市對阿市）各 5400 tick、4 局實機重播（共 200,749 tick）IR 與 handler 每 tick 相同；omoba-core lib 1317 通過。
- 接著：E216（buff 圖示依 reveal 揭露）、projectile／selector.types／狀態疊層／call 參數，B04 起逐一切換其餘 7 位。

## 2026-10-29（已移植英雄 conformance：傷害、驅散、可見性、套上狀態；E213、E214、E216、E217，已放回 live）

- **E213 傷害**：一般施放另外對一個沒有防禦的敵方 body 施放，比對第一次受到的傷害。harness 每 tick 照 authority 做 projection，並讓施法隊伍看得到目標。38 個情境通過，沒有不符。
- **E214 host 驅散**：
  - 狀態的 `dispel` 類別經 `v3_compile.lua` 與 content-model 進 `V3_CATALOG_JSON`；重新產生 authored_heroes.lua 與 item_texts_v3.lua，差異只有新增的欄位。
  - 新增 `omoba-core/src/runtime/native/dispel.rs`：基本／強驅散，debuff 由持有者那一方驅散，buff 由敵方淨化，hidden 看施加者。共用 key 取最嚴格的類別；沒寫 runtime_id 的狀態照 B 的約定，用預設 id 登錄。`magic_immunity::strong_dispel` 改走這裡。
  - 事前通知 B，B 確認沒有衝突。land_to_live 8 個檔，codegen、cargo、server、UBT 都通過；omoba-core lib 1320 項全過。
- **E216 可見性（雙 replica）**：讀每隊 projector 的 buff 圖示。新發現兩類 (c)，記錄未修，列入 known_differences：
  - 對方隊伍看不到 buff 圖示（35 個）：host 的 owner-only 揭露，和 v3 的 `reveal = public` 不同。
  - 許多 v3 可見狀態沒有圖示 id（69 個）。
- **E217 套上狀態**：施放後確認文件列出的狀態出現在該出現的單位上，只算施放前不在的狀態。64 個情境通過。
- **結果（live）**：
  - 1005 通過、17 已知 (b)、104 已知 (c)、1163 unsupported。
  - 先前是 805／14／1470（E211），E207 基準是 560／38／1691。
  - B 切到 IR 的英雄沒有出現 IR 與 handler 不同的情境，所以不需要通知 B。
  - 細節見 `docs/plans/2026-10-28-history-nobu-full-port/m5-conformance-baseline.md`。
- **編號**：可見性原本寫 E215，但已被工作線 A 使用，改成 E216。
- **待辦**：
  - 狀態事件（periodic、on_hit…）、治療／法力／位移效果。
  - 共用 key（stun）的類別分辨。
  - 兩類可見性 (c)：要先決定揭露政策，並由產生器補上圖示 id。

## 2026-10-29（工作線 A：分擔 ir.rs 阻擋項；已放回 live）

- 依 B 的分工，以 m3d（E224）後的 live 為底，經 land_to_live 放回 ir.rs 與 rules/vocab.rs（codegen、cargo 檢查通過）：
  - 運算式：`direction(a,b)`、`offset(p,dir,d)`、`position(x)`、名稱 `direction`（direction 型施放的方向）；新增值型別 `Vec`。
  - 施放目標：type `direction`；types hero+creep、BASIC，以及帶 building 的組合。不含建築的集合在 execute_inner 排除建築，與 handler 相同。
  - `events.on_learn`：只在第一次學會時執行。`passive.triggers.on_respawn`：由 IrHeroUnit 轉發，要已學會，rank 是 1。
  - STATS 新增四列：attack_damage、move_speed_pct、incoming_physical_pct、lifesteal_pct。
- **測試**：ir.rs 新增 4 個用 ParallelWorldAdapter 的測試，比對 handler 的 StatKey 與捨入；runtime::native 共 946 個通過。
- **重跑**：
  - 可載入的條目：m3d 後 55 個，這批後 71 個；與 probe 不一致 0 個；v3_ir_blockers 鏡像清單已同步。
  - M5 阻擋項 66→49 項；m7-items 的道具可載入 13→30 件。
  - b29_ground_slam、c15_precise_light 已能完整載入，是否切換由 B 決定。
- **沒做**：slow_pct 要走 generic_slow 的 ApplyStatus 路徑，屬 B 的範圍；vision_day／night、outgoing_damage_pct 規則層沒有讀取者。
- 影子測試樹缺檔的問題記為 E225。

## 2026-10-29（工作線 A：M7 前置，商店由 v3 values 產生；已放回 live）

- **單一來源**：上架 45 件道具的價錢、配方、屬性與主動數值改由 v3 道具文件產生。
  - gen_item_v3 寫出 `templates/item_shop_v3.lua`；moba_items.lua 用它覆蓋原作匯出的數字與配方。
  - 原作匯出（source_items.lua）只決定 row 的形狀，並作為比對的出處。v3 與原作的差異要寫 `source_differs`，否則建置失敗。
- **比對原作**：45 件的數字與配方差異 0 件。覆蓋前後的貨架 JSON 完全相同（64 列）。
- **網站**：重建 512 頁；45 件上架道具的網站價錢與遊戲一致，都以遊戲數值顯示。
- **解鎖順序**：[m7-items.md](../2026-10-28-history-nobu-full-port/m7-items.md)，由 `v3_item_order.lua` 產生。
  - 167 件中今天能由 IR 完整載入 13 件；只有屬性加成的有 26 件。
  - 前四步是 stat 的 attack_damage（我的 ir.rs 項目）以及 int／str／agi（B 的 m3d），可再解鎖 15 件。之後是 on_created／on_removed 觸發、status.triggers、repeat。
- **測試**：新增 gen_item_v3_test（51 項）；修好一直失敗的 item_sources_check_test（70 項，E222）。放回時 codegen 與 cargo 檢查通過。

## 2026-10-29（工作線 A：條目欄位 host；已放回 live）

- 應 B 的 B04 切換要求，新增 `host = { component, reads }`，也可以寫成這種表的陣列。它宣告行為是資料時，host 元件以固定名稱從 catalog 讀的值；驗證器把 reads 算成有人用。
  - component 的清單在 v3_vocab 的 `HOST_COMPONENTS`；rust_handler 與 deferred 的條目不能寫 host；catalog 與 IR 都不帶這個欄位。
  - 規則寫在 v3.md §12.12 與 proposal §4。package_v3 新增 `host_reads` 測試，共 87 個測試通過。
- inahime：`attack_orb_attack_speed_slow_constant` 從 v2_only 改成 a02_venom_arrow 的 host attack_orb reads。`move_slow_percent` 確認沒有任何程式讀，維持 v2_only；`invisibility_level` 也維持 v2_only。
- 放回時先放驗證器，再放 inahime（prep 用的是 live 的驗證器）。重新產生的 authored_heroes 沒有差異，check_v3_content 與 lint 都通過。
- 分擔 IR 阻擋項的工作（主 session 派工）還在等 B 回覆分工範圍，還沒有改 omoba-core。

## 2026-10-29（工作線 A：法術增幅普查；已放回 live）

- **規則**寫進 v3.md §5.1，B 的規則層以這條為準：
  - `require_source_alive = false` 等於原作的 KV Damage 或 ApplyDamage，帶 ability 才吃法術增幅；
  - 原作 ApplyDamage 沒帶 ability，或攻擊者是 dummy、召喚物，要加 `flags = { "no_amplify" }`；
  - 預設等於 AMHC:Damage：檢查存活、不吃增幅。
- **普查**：11 個子 agent 逐處對原作，結果在 [spell-amp-census.md](../2026-10-28-history-nobu-full-port/spell-amp-census.md)。
  - 第 1 輪是原本寫 false 的 174 處：A 63、B 37、C 23、E 10，另有 30 列不是 damage action。沒有一處是把 AMHC 誤寫成 false。C 與 E 加上 no_amplify，B08E 燒魔在其中。
  - 第 2 輪是原本寫預設的 307 處：A 53、B 34、C 31、D 179、E 3。
    - A、B 是漏掉的增幅，改成 false，存活檢查也跟原作一致。例如 B30 的 E、R、T，B28 的 W、E、R，A19，B23，B20。
    - C 改成 false 加上 no_amplify。
  - 另外補了兩處：C08W 段藏死後的傷害加上 no_amplify；B26W 的 quirk 文字原本說「死亡時那一點傷害由規則層歸零」，改成照原作不檢查存活。
- **放回**：60 份文件經 land_to_live 放回（codegen 檢查通過）。重新產生的 authored_heroes 與 item_texts 沒有差異。
- **驗證**：
  - package_v3 共 86 個測試通過；
  - check_v3_content：604 個 IR 條目全部帶 ir 欄位載入；
  - ir-blockers 重跑仍是 33／604 能載入，不一致 0 個。
- ir.rs 的 damage 目前不接受 `flags`，所以 `action:damage.flags` 成了新的阻擋項：19 招、6 件道具、14 位英雄，M5 的 B08 也受影響。B 接上 no_amplify 時要一起放行。

## 2026-10-29（工作線 A：ir-blockers 跟上 M3 第二批 A02；已放回 live）

- **v3_ir_blockers 的鏡像清單**照 B 的 E219 同步，經 land_to_live 放回（codegen 檢查通過）。新增可載入的寫法：
  - action：heal（只能由施法者治療）、remove_status；
  - 進入點：on_toggle_on 與 on_toggle_off（必須成對，on_toggle_on 要對施法者套狀態）；
  - passive.stats；
  - 狀態欄位 states、tags、triggers，以及 `duration = "infinite"`；
  - `set_absolute` 的 stat 列；
  - 法球狀態的 triggers：runtime_id 是 `attack_orb:` 開頭，觸發只有 on_attack_hit 與 on_attack_windup。
- 可用的 state 旗標與 set_absolute stat 直接從 rules/vocab.rs 的 `STATE_EFFECTS`、`ABSOLUTE_STATS` 讀，所以會跟著程式碼變動。
- **重跑結果**：604 個 IR 條目中有 33 個能載入（上一版是 13 個），掃描與實際載入的不一致 0 個。稻姬四招全部能載入。
  - M5 下一位是 B04，要做 projectile、selector.types、dash、destroy_trees、dodge_projectiles、agi、狀態旗標 stun／ranged_attack、status.aura、一般狀態的 triggers。
  - 細節見 [ir-blockers.md](../2026-10-28-history-nobu-full-port/ir-blockers.md)。
- **inahime 的 attack_speed_mult**：B 改成直接覆寫 BAT 以後，這個值只給說明用，source 與 source_differs 的文字照這個事實改寫。放回後，重新產生的 authored_heroes.lua 沒有差異。

## 2026-10-29（工作線 A：英文說明審查的三項決定；已放回 live）

依主 session 的決定處理，經 land_to_live 放回 19 個檔案（codegen 檢查通過）。

- **B33 改名**：Voodoo Power 改成 Miasma Illusion（霧毒幻化），技能與狀態都改，並寫進用語表 §4。
- **開發用語移出說明**：有 4 處，zh_TW 與 en 都改成只描述實際效果；原因原本就寫在 quirks 或 notes。
  - a12_mystic_field：原本寫「原作腳本錯誤」。
  - 新藤五國光、久棄邪物：原本寫「原作中不存在，定義被註解」。
  - 制魔腹卷的主動效果。
  - 鞍切的「原作以層數顯示」。
- **長音符號**：羅馬字一律不加長音符號，14 份文件共 40 處，例如 Nohime、Saito、Fuma Kotaro、Meito。
- **lint 新規則**：
  - 說明的 zh_TW 或 en 出現開發用語就報錯。中文是原作、腳本、死碼、執行期、錯誤、bug；英文是 original script、original game、script、bug、errors out、at runtime、commented out。
  - 英文出現長音符號就報錯。
  - 規則寫進用語表 §2、§3。`en_glossary_lint` 測試加了對應案例。
- **驗證**：
  - live 的 lint 是 0 error，package_v3 共 86 個測試通過；
  - 重新產生的 authored_heroes.lua 與 item_texts_v3.lua 沒有差異（改到的都不是上架英雄或貨架道具）；
  - 網站重建後中英文頁都沒有長音符號與開發用語。

## 2026-10-29（工作線 A：英文說明審查；已放回 live）

- **用語表**：新增 [en-glossary.md](../../character_pipeline/presentation/en-glossary.md)，內容包括：
  - 用語對照；
  - 寫法規則（英雄技能用第三人稱、道具用 you、美式拼字、前綴、不寫內部用語）；
  - 共用名稱的決定：風林火山、忍法、銘刀、〇之卷、兵法章、雪走、般若湯。
- **檢查工具**：新增 `docs/character_pipeline/tools/v3_en_lint.lua`，機械檢查用語表的規則。package_v3 新增 `en_glossary_lint` 測試，全部文件必須沒有 error。
- **審查**：6 個子 agent 分批逐條對照 zh_TW（英雄 4 批、道具 2 批），之後主 session 統一跨文件的名稱。
  - 100 份文件有改動，只改 `text.en`；`only_en.lua` 對 base 快照比對過，其他欄位完全沒變。
  - 主要修正：誤譯與漏譯，例如「僵直」被譯成 stunned、保底機制的「連續沒有觸發」被寫成 misses in a row。
  - 統一用詞：spell immunity、`Active:`、regeneration、maximum health、增益加 `+`。
  - 去掉內部用語：nobu slow pool、resistance pool、modifier、tick。
- **放回**：經 land_to_live 放回 104 個檔案（codegen、cargo、UBT 都通過），包括重新產生的 authored_heroes.lua 與 item_texts_v3.lua，差異只在文字。
- **驗證**：
  - live 的 lint 是 0 error，剩下 5 個 warning，都是刻意的同名異譯（技能與它的狀態或單位）。
  - package_v3 共 86 個測試，以及 hero_author_v3、v3_content、site_build、site_text_render 都通過。
- **留給使用者決定**：
  - mogami_yoshihime 的 Voodoo Power（霧毒幻化）名稱意思差很遠；
  - a12_mystic_field 的中文寫了「原作腳本錯誤」，是對開發者說的話；
  - 羅馬字長音符號沒有統一（Saitō 與 Saito 並存）。
- 子 agent 共用 scratchpad 的問題記在 E215。
- **網站**：介面文字 `scripts/site/i18n.lua` 照用語表改，經 land_to_live 放回：
  - Pierces spell immunity；傷害類型 Magic；
  - Movement speed、Health／Mana regeneration、Maximum health／mana。
- **網站重建**：512 頁。英文頁沒有 Kogatana、magic immunity、未展開的佔位符或內部用語。抽查過 B27（小島貞興）、銘刀與雪走的道具頁。

## 2026-10-29（工作線 A：unit_state 打開）

- B 已放回 `IrUnitState`（omoba-content-model/src/ir.rs），所以 `M.EMIT_UNIT_STATE` 改成 true，經 land_to_live 放回（codegen 檢查通過）。測試同步改成「預設打開、`opts.unit_state = false` 關閉」。
- 驗證：
  - package_v3：85 個測試通過。
  - gen_v3_content：103 個區塊帶 unit_state，content hash 是 f554333f9bd23fa7。
  - check_v3_content：604 個 IR 條目全部帶 ir 欄位載入。
  - 重跑 ir_probe 與 ir-blockers：仍是 13／604，不一致 0 個（這一批沒有新增允許的寫法）。

## 2026-10-29（工作線 A：IR 的 unit_state 宣告；已放回 live，預設關閉）

- 應工作線 B 的要求（m3-ir-design.md §7.2），`v3_ir.lua` 可以在 IrBlock 頂層輸出 `unit_state = [{ name, type, scope, reveal, init }]`；格式記在 v3-content-model-proposal.md §4。
- **目前關閉**：`M.EMIT_UNIT_STATE = false`。B 的 ir.rs 接受這個欄位後再打開，打開後重跑 gen_v3_content。
- **全量試算**：604 個區塊中有 103 個帶 unit_state，共 140 列。
  - 宣告問題 0 個，同名但宣告不同的 0 個。
  - 沒寫 init 的 26 列，用零值。
  - `tsum`（B27、B30）是 fixed／match。
- package_v3 新增 `ir_unit_state` 測試，85 個測試全過。
- 放回時順手修了 `ir[k]` 為 nil 時取長度的錯誤（旗標關閉時才會出現）。

## 2026-10-29（工作線 A：直譯器缺口與實作優先序；已放回 live）

- **新增並放回 live**（land_to_live，codegen 檢查通過）：
  - `tools/ir_probe/`：獨立的 Cargo 專案（自帶 workspace）。讀 `target/v3-content/v3-content.json`，對每個帶 IR 的條目呼叫 `IrAbility::from_block`，逐行輸出 JSON（id、成功與否、錯誤）。
  - `docs/character_pipeline/tools/v3_ir_blockers.lua`：鏡像 ir.rs 的允許清單，stat 從 `rules/vocab.rs` 的 `STATS` 讀取；依 Program::load 的可達範圍掃描，再與 probe 結果交叉比對。
  - 產出 [ir-blockers.md](../2026-10-28-history-nobu-full-port/ir-blockers.md)。
- **結果**：604 個 IR 條目中，目前只有 13 個能載入；掃描與實際載入的不一致是 0 個。
  - M5（8 位）總共要 67 項，前幾項是 heal、toggle 事件、passive stats、`status.states`／`tags`。
  - 之後是 M6 第 1～9 批的順序，總共 210 列。
- **重跑方法**：B 每放回一批就照 ir-blockers.md §4 重跑一次（gen_v3_content → ir_probe → v3_ir_blockers）。

## 2026-10-29（E187 第三批：原作遊戲模式補齊；已放回 live）

- **已放回 live**：經 land_to_live 分五次放回，每次之後 `check_live_consistent` 都通過。細節見 errors.md E187 第三批。
  - **投降**（伺服器端）：
    - 開打 900 秒後可投，再投一次收回；門檻是 1～5 人依序 1／2／2／3／3 票。
    - 票數到就走一般的結束流程；有 API 可呼叫。
    - **還沒有輸入入口**，UI 按鈕與 `PlayerInput.SurrenderVote` 的提案寫在 E187。
  - **經驗與金錢**（只在原作規則下生效）：
    - 兵線經驗：1400 內每位英雄各自乘人數倍率；小兵金錢依兵種給最後一擊。
    - 英雄擊殺：經驗依等級差；金錢 100＋300＋連殺項，加上連殺鏈與屯錢加成；助攻 300。
    - 建築賞金：150／300／50／1300，依擊殺者是否為英雄決定全拿或分享。
    - 野怪低等補償。
    - 訓練用的鍍層、首塔、首殺、落後補償金在原作規則下關閉。
  - **兵線與建築**：
    - 中路多出兵：足輕 4、弓兵 3、鐵炮 3。
    - 兵營倒下時，該路攻方小兵：足輕、弓兵 ×1.3，鐵炮、騎兵 ×2；並在 +60、+75、+120、+135 秒追加兵力。原作沒有「三路全破」規則，第二批的解讀已更正。
    - 大將塔 intensify：+300 攻擊、+30 護甲，直到自己的第一座兵營倒下。
    - 塔的護甲 15；大將塔與主堡每秒回 20 HP。
  - **魔王**：
    - 強盜之王 180 秒出現、300 秒重生；武士亡靈 1200 秒出現、600 秒重生；每次重生 HP 與攻擊成長。
    - 數值用原作 KV，兩隻都有 `tags={"boss"}` 與 `is_boss()`。
    - 獎勵：強盜之王全隊 300 金＋200 經驗＋輪替 buff；武士亡靈全隊 1000 金＋士氣 buff。
  - **home_aura**：600 秒起，自己主堡 1300 內的英雄回血、+30 護甲、+30 魔抗；1200 內移速 600。
  - **放回後發現的 replica 分歧（已修正）**：
    - intensify 原本會改到揭露的護甲，改成只作用在 Unit。
    - 建築回血改為發送 `CommittedVitals`。
    - lifecycle soak 與兩個 replica parity soak 在 release 都通過。
- **量測**（release headless，12 seed）：
  - quick 原陣容：12/12，中位 6.3 分（4.1–10.0）。
  - quick 對調：12/12，中位 5.4 分（4.0–9.8）。
  - 標準地圖：6/6，中位 16.7 分（13.0–21.6）。
  - 第三批之前，quick 中位 8.6 分。
- **測試**（放回後的 live 快照 `target/e187/live5`）：
  - template-ids 25、content-model 84、omoba-core 1313、moba-headless 7、base_content 地圖測試 343，全部通過。
  - release soak：5 個通過。lifecycle 的 replica 分歧修正後也通過。
- **UE quick 實機**（`target/e187/ue-quick3`）：
  - 開局前確認沒有別人的局，並持 live_match 鎖。
  - 第一次開局時，另一個 session 剛好放回了 19 個檔案，啟動器的新鮮度檢查正確拒絕了舊的二進位；重新開局。
  - 04:43（tick 17039）自然結束，隊伍 2 勝；04:28 時 HUD 顯示「藍隊摧毀防禦塔」，所以雙方都推倒了塔。
  - mismatch 0；截圖中小兵面向行進方向。
- **影子**：`target/e187/t3`、`t5`、`t6`、`t7`、`t8`，基底 `b3`／`b7`／`b8`。原作規則的調查在 side-session 筆記 `e187-original-game-mode-rules.md`。
- **還沒做**：
  - 投降的輸入入口與 UI。
  - 兵營被破的中間階段（一座兵營代表兩座）。
  - 建築受傷修正與主堡在大將附近無敵。
  - 可移動大將（需要 vmap 座標）。
  - 魔王技能。
  - speed_up 的「攻擊、施法、受傷即移除」。
  - 陣容強弱一面倒（E165）。

## 2026-10-29 早上（history-nobu M3 第一批：behavior IR 直譯器，孫市與阿市改由資料執行；E212）

- **已放回 live**（land_to_live 19 檔，`--checks codegen,cargo,server,bridge`；之後 `check_live_consistent` 通過）：
  - content-model `ir.rs`（V3Block 的 `ir`）、omoba-core `runtime::native::ir`（`IrAbility`、`IrHeroUnit`）、base_content `ir_switch.rs`（B01 四招、C17 五招、阿市 UnitScript 由 IR 執行）。
  - `v3_compile.lua` 的 `M.EMIT_IR = true`；saika_magoichi、oichi 重新產生 content（authored_heroes 有 9 個 `ir` 區塊）。content hash 改變，各 run 要照常重建。
  - 原作規則修正：B01R、C17R、C17T 的 handler 帶 `REQUIRE_SOURCE_ALIVE`（AMHC：施法者已死不造成傷害）。
- **M3 驗收**：
  - 實機局 accepted inputs 重播，IR 版與 handler 版 authority 狀態每 tick 相同：live-7 66653、live-8 45895、e190-tamako/live-1 49907、m1v3/live-3 38294、items-active-1 37402 tick。
  - 腳本化施放（孫市、阿市每招輪流施放）10800 tick 每 tick 相同。
  - omoba-core lib 1298、content-model 84、base_content：B01／C17／ir_switch／腳本化比對 22 個、`replicas_identical`＋`heroes::` 176 個全過。
  - 效能（headless，seed 7，18000 tick，六次交錯）：對局走向兩邊完全相同；最佳值新版 72.2 秒、舊版 73.0 秒，沒有退步。
- **影子**：`target/m3n/work`（基底 `target/m3n/base`，manifest `target/m3n/manifest.json`）。
- **接著**：排程器（`delay`、`repeat`、狀態 `periodic`）與一般 selector，讓 host 元件的形狀辨識改成直接執行；把其餘已移植英雄逐一切到 IR。

## 2026-10-29 上午（E210 走近再施法、E211 conformance 狀態情境與強驅散修正）

- **E210 host 的走近再施法**（已放回）：
  - 超出射程的單體技能先走到射程內再施放。authority 與 team replica 讀同一份 tick 開頭的位置快照；只有 authority 結束走近，並以合成的已接受輸入（施放或 Stop）通知 replica。
  - 點技能維持原作行為（位移、直線夾到最大射程）。
  - 新增雙 replica 逐 tick soak，0 mismatch。base_content release 全集 627 個通過。e199 實機局的 accepted inputs 以新程式重播，0 mismatch。
  - conformance 的 28 個 (c) 情境轉為通過。
- **E211 harness 擴充到狀態情境**（已放回）：
  - 支援強驅散、持有者死亡、到期。產生器在 status_on_unit 加上 runtime_id 與 visibility。
  - 順手修了 `strong_dispel` 漏掉以 id 標示施加者的敵方 debuff（B29E 破甲）。
- **conformance 數字**：
  - 2289 個情境：805 通過（E207 時 560）、14 已知 (b)、1470 unsupported（E207 時 1691）。
  - 詳見 `docs/plans/2026-10-28-history-nobu-full-port/m5-conformance-baseline.md`。
- **驗證**：check_live_consistent 通過（含 bridge）；conformance＋走近 soak 12 個測試在 live 上通過；omoba-core 1314 個全過。
- **下一步**：
  - harness：effects（傷害量、治療、位移）、可見性（雙 replica）、狀態事件。
  - host：基本驅散、對 buff 的敵方淨化。
  - v3 的 direction／point 進到 content 後，再決定點技能是否走近。
- **可清理**：`target/e208-approach`（cargo 1.6G）、`target/e211-status`（cargo 1.5G）、`target/e199-oichi/fix*`。

## 2026-10-29 深夜（M7 道具呈現：單一資料來源、尚未開放的道具、商店分類與網站一致）

- **單一來源確認**：
  - 上架道具的價錢、配方與屬性，全部由 `item_shop_v3.lua`（v3 values）經 `moba_items.lua` 產生。
  - UE 的商店、合成樹、背包與說明框都讀衍生資料：bridge 商店目錄、codegen 道具資料、FOmTooltipCatalog。
  - UE 手寫 C++ 沒有寫死的道具 id、價錢或屬性。
  - 45 件上架道具都有 v3 說明與資訊列；34 件有屬性行（由 passive.stats 產生的「+20 攻擊力」等），其餘是沒有屬性的消耗品。
- **尚未開放的道具**：
  - 新增 `scripts/gen_ue_item_roadmap.lua`，產生 `omfue/Content/Omoba/UI/item-roadmap-v1.json`。原因與解鎖步驟和 `m7-items.md` 用同一套掃描。為此在 `v3_item_order.lua` 加了 `M.load_rules`，輸出不變。
  - 122 件：2 件效果已能執行、等待上架；110 件被擋（列出缺的效果與解鎖步驟）；10 件暫不移植。
  - UE 商店的「全部道具」最後加一區「尚未開放（N）」：圖示變暗，不能購買。說明框走 TooltipRenderer（屬性行與 v3 說明），最後附上原因。搜尋也找得到這些道具。
  - 測試 `Om.Runtime.ItemRoadmap`。
- **商店分類與網站一致**：
  - 新增 `scripts/gen_ue_item_categories.lua`，產生 `item-categories-v1.json`。分類的 id、順序與名稱和網站相同：v3 的 shop.category，否則原作商店檔。
  - UE 商店依這套分類分組；沒有分類的道具（例如測試用的合成目錄）退回原本依價錢與配方推算的分層。
  - 測試 `Om.Runtime.ItemCategories`：每件販售中的道具都有分類。既有的商店版面與模型測試照常通過。
- **放回 live**：3 批（道具解鎖 5 檔、分類分組 4 檔），都通過 codegen＋UBT，`check_live_consistent --ubt` 通過。
- 沒有 commit。

## 2026-10-29 晚上（M6 第 2～9 批呈現準備、缺圖清單、狀態外觀）

- **各批報告**：`m6_presentation_coverage.lua --batch 2..9` 產生 `docs/plans/2026-10-28-history-nobu-full-port/m6-batch<N>-presentation.md`。
- **缺圖清單**：`--missing-art` 產生 `m6-missing-art.md`。
  - 頭像 26、技能圖示 130、沒有原作資產的 cue 129。
  - 逐項寫明目前的替代方案：頭像與技能圖示用共用佔位圖，cue 用依 kind 的通用佔位特效。
  - 留給使用者決定；沒有下載任何外部素材。
- **第 1 批沒有出現過的呈現類型**：
  - 新增通用機制「狀態外觀」：`OmStatusLook` 加上名牌的新一行。
    - 依狀態帶的 v3 states（catalog 從 IR 的 `ir.statuses[].states` 讀出）顯示無敵、變形、嘲諷、隱身、被揭露、魔免、物免、攻擊免疫、技能無法指定、無法選取、繳械、禁言、破壞、致盲、飛行。
    - 控場（暈眩、定身、沉默、緩速）維持原本的名牌行；內部 state（碰撞、攻擊優先、視野等）不顯示。
    - 敵我單位一律依身上的狀態顯示，不為任何英雄寫特例。測試 `Om.Runtime.StatusLook`。
  - 已有、或改由前面的工作涵蓋：
    - 連鎖：預覽幾何；
    - 多段充能：技能欄充能；
    - 增減技能：技能欄依每幀的 catalog id 換圖，加上隱藏旗標；
    - 繫繩：link cue 的連線佔位；
    - 全圖範圍：預覽沿用發布的射程。
  - 需要 runtime fact，等工作線 B：
    - 真正換模型（妖術變形、變身）；
    - 隱身的半透明呈現；
    - 地形與牆（新實體類型）；
    - 持續區域；
    - 分身標記；
    - 日夜（`set_time_of_day`）；
    - 持續繫繩。
- **放回 live**：狀態外觀 9 檔（codegen＋UBT），之後 `check_live_consistent --ubt` 通過。
- **團戰壓力重測**（`target/tooltip/teamfight-4`）：
  - 視覺池峰值 50／512，被拒 0 次，Tick 平均 0.21 ms；
  - 平均 16.95 ms 一幀，沒有因視覺掉幀。
  - 細節在 E211。
- 沒有 commit。

## 2026-10-29 傍晚（狀態視覺上限量測、M6 第 1 批呈現準備；E211）

- **視覺池量測**：團戰壓力局峰值 23／512，被拒 0 次，Tick 平均 0.21 ms；畫面尖峰都不是戰鬥視覺造成。不需要修正。細節在 E211。
  - 新增 `OM_VISUAL_POOL` 計數與 `scripts/lua_data/moba_teamfight_stress.lua`。
- **M6 第 1 批**（A01、B20、B26、C22、A12、A14、A26、B27、C03）：
  - 新增 `scripts/m6_presentation_coverage.lua --batch N`，產生 `docs/plans/2026-10-28-history-nobu-full-port/m6-batch1-presentation.md`。逐位英雄列出頭像、技能圖示、cue（含投射物）、狀態說明，以及仍缺的素材。
  - 補上兩個通用機制（不為單一英雄寫特例）：
    - 狀態沒有 `runtime_id` 時，依狀態 id 對應。這和資料執行器的預設一致（runtime id = 改名表，否則 runtime_id，否則 id），新英雄的狀態上架就有名稱與說明。
    - 投射物沒有編譯樣式、但 id 是 v3 cue 時，用該 cue 的顏色（Editor 覆寫，否則 kind 的佔位色）。
  - 已有的通用機制：
    - 頭像與技能圖示：nobu 原作圖，否則共用佔位，由 HUD sync 自動處理；
    - cue：依 kind 播佔位特效；
    - 換技能：技能欄狀態欄位，等 bridge；
    - 引導：公開 channel 狀態的進度；
    - 強制位移：位置插值。
  - 第 1 批 9 位的狀態全部有說明（47 個）。仍缺的素材主要是 Dota 內建圖示造成的技能圖示佔位，以及 A01、B27、C03 的頭像；完整清單在報告裡，目前都用通用替代。
- **測試**：新增 `Om.Runtime.M6PresentationFallbacks`；加上既有的狀態、cue、戰鬥視覺測試，共 9 項通過。
- 沒有 commit。

## 2026-10-29 下午（選角完成後對局沒有開始：修正啟動器的 roster 檢查與 PID 重用；E210）

- **roster 檢查**：新增 `moba_role_launch.assert_final_roster`，單人 `selection_result` 與多人 `moba_shared_selection.result` 共用。
  - 改成驗證規則，不再比對哪幾席變動：
    - 主機規則、召喚師技能與各席的身分、隊伍、控制者、路線、角色都和基準相同，只有英雄可以變；
    - 每席都有英雄，同隊不重複，選角名單沒有提供的英雄一律拒絕；
    - 人類席的英雄等於自己鎖定的席位；
    - bot 只有在「原本的英雄被同隊人類選走」時才能被改派（E164）。
  - 錯誤訊息統一以「selection changed host-owned rules or roster:」開頭。
  - 新增測試：人類選到 bot 的預設英雄（含重複、名單外英雄、未鎖定、無故改 bot、改路線等拒絕情況），以及兩位人類各選走一位 bot 的英雄。單人 15/15、多人 28/28 通過。
- **PID 重用**：選角程序結束後，同一個 PID 被受保護的程序重用，lua-host 讀映像名稱被拒，交接失敗。
  - `inspect_owned`、`stop_owned` 改成先比對建立時間，不同就是 PID 被重用。
  - `process.lua` 帶入記錄的 token。相關的 3 組程序測試全過。
- **放回 live**：啟動器與測試 4 檔、lua-host 與 process.lua 2 檔，都經 land_to_live。
- **實機**（走 live_match 鎖）：`target/tooltip/sel-live5`。
  - 自動選角選雜賀孫市（bot 3 的預設英雄）；選角服務把 bot 3 改派成阿松，啟動器接受。
  - 對局正常開始：server、runtime、UE 都啟動，跑到 tick 7142，有戰鬥傷害事件。
  - 結束碼 1 是 `--finish-timeout-seconds 120` 到時沒有分出勝負，這是設計上的有界觀察（no forced winner）。
  - 中途另被擋一次：其他 session 更新了內容，影子的 bridge 過期；重新 stage 後通過。
- 沒有 commit。

## 2026-10-29 中午（history-nobu M6 前置，工作線 C：向量施法輸入與預覽、路徑與彈跳預覽、選角依 catalog 自動列出）

- **目標規格從 catalog 來**：
  - `FOmTooltipCatalog` 讀 IR 的 `target`：type，以及 range、min_range、aoe_radius、vector_length 對應的數值。只接受「單一 slot」的運算式，其餘當作未知。
  - `OmCastTargeting::Resolve` 依等級給出數值。
  - 不為個別英雄寫特判。目前上架的技能還沒有 vector；服部半藏上架後會自動生效。
- **向量施法（兩點）**：
  - `FOmCombatAimModel`：context 有向量長度的地點技能一律武裝（快速施法也一樣）。第一下定起點並繼續瞄準，第二下送出：起點，加上沿點擊方向延伸一個 `vector_length` 的終點。點在起點上不算確認；Esc、右鍵或狀態改變會連同起點一起取消。
  - 輸入元件畫出起點與整條向量帶，提示文字分兩段。
  - 送出時在本地 fail closed：協定還沒有第二點，絕不改成普通地點施法送出。
- **路徑與連鎖彈跳**：預覽幾何 `FOmPathPreview::Build`（每段寬帶）、`ChainRings`（每跳的搜尋範圍）完成；runtime 呈現等工作線 B 的 `path` 與 `ProjectileBounce`。
- **協定提案**：寫在 `m6-ue-presentation-contract.md` §2.1。
  - `CastAbility.target_pos_end`；
  - bridge `OmInputCommand.world_point_end` 與新旗標；
  - 錯誤碼 `vector_direction_missing`。
  - 待 B 同意後再升 CABI。
- **選角**：
  - 名單本來就由 compiled catalog 的 `HERO_PLAYABLE_IDS` 決定（Rust 選角服務），UE 端沒有白名單；手寫 C++ 裡也沒有任何寫死的英雄 id，只有一段註解提到。
  - 這次加上頭像：每列從 HUD registry 取頭像（人工美術、nobu 原作或共用佔位，HUD sync 會自動補），說明從 catalog 取。
  - M6 每開放一批英雄，只要內容編譯與 HUD sync 跑過，選角就會出現，UE 不必改程式。
- **測試**：`Om.Runtime.CastTargetingCatalog`、`VectorCastPreview`、`VectorCastAim`、`HeroSelectionRoster`，加上既有的瞄準模型、預覽與選角測試，共 36 項通過。
- **實機補驗（720p，走 live_match 鎖）**：截圖在 `target/tooltip/evidence/m6-check/`。
  - 選角（`run_moba_role_ue --interactive-selection --selection-smoke-hero`）：10 位英雄都有正確頭像，右側說明欄完整、沒有裁切。截圖背景的棋盤格是截圖的透明 alpha，畫面背後沒有場景，不是畫面問題。
    - 為了取證，自動選角在點選前會把 `hero-selection.png` 存在選角 log 同目錄。這段程式已放回 live。
  - 技能欄：雜賀眾（W）顯示充能「2」；技能提示框沒有裁切。
  - 商店：各分類道具都是原作圖，沒有文字退路。
  - 實機看不到、改由自動化測試涵蓋：
    - 開關、重施放等徽章：runtime 還沒有 fact。
    - 向量施法的 fail-closed 提示：沒有上架英雄使用向量施法。提示文字與不送出的行為由 `VectorCastAim` 與元件程式驗證。
  - 發現一個與本次改動無關的問題（後續項目）：選角確定後，`moba_role_launch.selection_result` 斷言「selection changed host-owned match rules or roster」，對局沒有開始。
    - 原因：人類選了 bot 原本的英雄（雜賀孫市），選角服務依 Rust 規則把 bot 改派成阿松；啟動器的預期只允許人類那一席變動。
    - 第一次嘗試另外遇到一次「cannot query exact process identity: 存取被拒」，重跑就沒有再出現。
- **流程失誤**：在影子有未放回的修改時執行 `stage_ue_shadow --sync`，live 原始碼覆蓋了影子的修改，第一次選角截圖因此沒有拍到。之後有未放回的修改時只用 `--build`。
- 沒有 commit。

## 2026-10-29 上午（history-nobu M6 前置，工作線 C：原作 nobu 圖示、商店道具圖示、bridge 商店測試；E209）

- **bridge 商店測試**：45 對 64 是測試過期，不是上架清單不一致。bridge 依 E155 只把 `in_shop()` 的道具送進商店，測試卻拿完整 catalog 比對；另一個假設「恰好一件配方有重複材料」也過期（現在有兩件）。兩個測試改成與產品程式同一個篩選；bridge 測試 149＋2 全過。
- **原作圖示匯入**：`scripts/import_nobu_icons.lua`（lua-host 新指令 `png_square_icon`：置中裁正方形、縮成 128px）。
  - id 依 v3 文件：英雄是 package id，技能是 v3 id，道具是遊戲 id。
  - 來源：
    - 技能與道具：KV 的 AbilityTextureName 指向 addon `custom/` 資料夾的檔案；
    - 頭像：nobugg 官網經審查確認為 nobu 自製的英雄圖（52 張），其次是 addon 的 panorama 覆寫圖。
  - 一律用佔位並列清單的情況：
    - 官網的 46 張 Dota 2 肖像（逐張審查，結果記在 `docs/character_pipeline/presentation/nobu-icon-overrides.lua`）；
    - Dota 內建圖示、`spellicons/dota2/` 的複製品；
    - （已解決）17 個 JPEG 檔：lua-host 加入 `jpeg-decoder` =0.3.2（crates.io，image-rs 維護，純 Rust，不帶預設功能、沒有其他相依；Cargo.lock checksum 00810f1d8b74be64b13dbf3db89ac67740615d6c891f0e7b6179326533011a07）。依檔頭判斷 JPEG，不看副檔名。
  - 結果：英雄 68／97、技能 303／446、道具 156／176 有原作圖。清單在 `docs/character_pipeline/presentation/nobu-icons.md`。
- **UE**：
  - HUD sync 缺圖時優先用 nobu 圖，其次才是共用佔位。人工指定的列一律優先，不會被取代。
  - registry 接受原始 PNG 的道具列，上限從 512 列提高到 2048 列。
  - 商店販售的 45 件原本全部沒有圖示（manifest 的 19 張都是測試道具），現在 45 件全部有原作圖。
  - 未上架英雄上架時，sync 會自動帶入他們的頭像與技能圖。
  - 測試 `Om.Runtime.NobuIconRows`（45 列都解碼成 128×128）、`HudAssetRegistry` 新增原始 PNG 道具列的斷言；Lua 測試 `scripts/tests/nobu_icons_test.lua`（41 項）。
- **網站**：`site/ue_icons.lua` 讓網站顯示與 HUD 相同的圖（人工美術 → nobu 原作 → 佔位），建置時縮成 128px，舊圖不殘留。525 張圖。
- **判定前提**：addon `custom/` 資料夾的檔案視為 nobu 自製；無法逐張追出處的，可在覆寫檔逐筆改成佔位。
- **實機**：
  - `target/tooltip/icons-1280x720`、`icons-1920x1080`（雜賀孫市對阿市，autopilot，走 live_match 鎖）：商店各分類的道具都顯示原作圖，只有 JPEG 那兩件仍是文字退路。截圖在 `target/tooltip/evidence/icons/`。
  - 1080p 第一次被啟動檢查擋下兩次：其他 session 先後更新了 core 與 buffs.lua，client runtime 與影子的 bridge 因此過期。重建、重新 stage 之後才通過。
- **放回 live**：
  - UE 兩批：registry、道具圖解析、測試 3 檔；registry 列舉介面與 `NobuIconRows` 2 檔。最後 `check_live_consistent --ubt` 通過。
  - bridge 測試 1 檔。
  - 直接寫入：lua-host `png_square_icon`（先在副本跑完 32 項測試）、工具與 sync 的 Lua，以及 live UI 目錄的 510 張 nobu 圖與 index。HUD manifest 由 sync 更新為 190 列。
- 沒有 commit。

## 2026-10-29 早上（history-nobu M6 前置，工作線 C：動態技能欄、cue 佔位特效；E208）

- **對齊文件**：`docs/plans/2026-10-28-history-nobu-full-port/m6-ue-presentation-contract.md`，列出 UE 需要的 runtime fact、建議欄位、誰做，已通知工作線 B（m2-rules-layer）。
- **充能（第 1 項）**：bridge C ABI 39 → 40，`OmAbilityHud` 加充能 4 個欄位（含所有寫死版本的 assert 與 checked-in `om_bridge.h`）。UE 技能格左下角顯示剩餘次數，tooltip 顯示「次數：1/2，下一次 X 秒」。測試 `Om.Runtime.AbilityChargeHud`。
- **其餘技能欄狀態（第 1 項，UE 端）**：`FOmAbilityHudStatePayload` 新增開關、自動施放、重施放窗口、限時換技能、`SlotFlags`（隱藏子技能）。技能格左上角徽章（再 X／換／自動／開），tooltip 各一行；不一致的值一律丟掉；隱藏旗標對五格都有效。測試 `Om.Runtime.AbilitySlotStateHud`。runtime fact 等工作線 B，之後接 bridge ABI 41。
- **cue 佔位特效（第 3 項）**：
  - `scripts/gen_ue_cue_table.lua` 把 cue 目錄編成 `OmCueCatalogData.inl`（1080 cue、852 原作資產）；`scripts/tests/ue_cue_table_test.lua` 檢查是否過期。
  - `OmCue::Resolve`／`CueForOriginalAsset`；Editor 在 Project Settings > Om Presentation Cues 覆寫（cue → 特效、音效、kind、顏色；原作路徑 → cue）。
  - 單位收到帶目錄 cue id 的 ability event 時播指定特效，沒有就播 kind 的通用佔位（環、圓盤、連線；sound 不畫）。測試 `Om.Runtime.CueCatalog`、`Om.Runtime.CueCatalogPresentation`。
- **向量施法、路徑投射物、彈跳（第 2 項）**：需要協定與執行器欄位，等工作線 B。
- **實機**：`target/tooltip/m6-1280x720`、`m6-1920x1080`（雜賀孫市對阿市，autopilot，每局 240 秒，走 live_match 鎖）。兩種解析度下，雜賀眾（W）的技能格左下角都顯示剩餘次數「2」。截圖在 `target/tooltip/evidence/m6/`。autopilot 懸停的是 Q，所以 tooltip 截圖沒有拍到「次數」那一行，這一行由 `AbilityChargeHud` 驗證。開關、重施放、cue 佔位在 runtime 送出 fact 之前沒有實機畫面。
- **放回 live**：3 批（充能 6 檔、cue 5 檔、技能欄狀態 5 檔），各自通過 codegen＋UBT；最後 `check_live_consistent --ubt` 通過。影子 77 項 HUD／呈現相關測試全過；bridge cargo 測試 147 過，剩 2 個既有的商店數量失敗（45／64，與本次無關）。
- 沒有 commit。

## 2026-10-29（E207：已移植 10 位英雄的 M5 conformance 基準）

- **已放回 live**：
  - `scripts/base_content/src/v3_conformance_tests.rs`：資料驅動，每位英雄一個 release-only 測試，10 位約 15 秒。
  - `scripts/test_fixtures/v3_conformance/known_differences.json`。
  - 產生器修正：有 charges 的技能不產生 cooldown 情境。
  - `hero_author/shadow.lua` 與它的涵蓋測試（影子樹加入 packages 與 `_bootstrap.lua`）。
- **結果**：2289 個情境中 560 通過、38 已知差異、1691 unsupported。
  - 已知差異：(b) 10 個，A07 沒有 `a07_rouse_free`；(c) 28 個，引擎沒有「超出射程先走近再施放」。
  - 報告在 `docs/plans/2026-10-28-history-nobu-full-port/m5-conformance-baseline.md`。
- **驗證**：live 上 conformance 11 個測試、hero_author 14 個測試通過；v3_scenarios 105 份文件無錯誤；check_live_consistent 通過。
- **下一步（M5）**：
  - 補 effects、status、dispel 的檢查（census 的 effect 類差異會在那時出現）。
  - 做 host 的走近施法指令。
  - 讓 known 清單清空。
- **可清理**：`target/e203-conformance/cargo`、`cargo-live`（各約 0.8G）、`shadow`、`land`。`target/v3-conformance` 的報告可以保留。

## 2026-10-29 清晨（history-nobu M1 工作線 C 收尾、M8 全量網站；E201 回歸測試、E204）

- **M1 工作線 C 收尾**：
  - **接線狀態**：
    - 技能欄、商店（購買卡、背包、詳細欄、道具欄）：有 v3 時改用 catalog 文字，不再讀舊的 description。
    - 選角：新增可捲動的說明欄，顯示英雄各招的 v3 說明。選角時由 bridge subsystem 的 `EnsureBridgeLoaded()` 載入 catalog。
    - 狀態圖示：已接（工作線 A 補上 `runtime_id` 與說明之後）。狀態列表依 BuffStore id 顯示 v3 名稱與說明；放回 4 個檔，`StatusTooltipFromCatalog` 等 80 項測試通過。
    - 召喚師技能、守衛：catalog 沒有它們的 v3 資料，暫不接。
  - **1080p**：提示框上限改為隨字級放大（`SOmHudToolTip::ScaledLimit`，1080p 為 611×764），長說明不再落到可視範圍外。
  - **實機截圖**（autopilot 截圖，阿市對雜賀孫市，都走 live_match 鎖）：
    - 720p：`target/tooltip/res-1280x720`；
    - 1080p：`target/tooltip/res-1920x1080b`；
    - 整理在 `target/tooltip/evidence/`（720p／1080p 各有技能兩張、商店一張，另有選角說明欄）。
    - 說明都是繁中、目前等級加粗、傷害類型有顏色、沒有截掉。
  - **E201 回歸測試**：
    - `scripts/tests/ue_bridge_ownership_test.lua`：遊戲模組裡只有 bridge subsystem 可以載入、釋放 DLL；
    - `Om.Runtime.TooltipBridgeCatalog`：讀完 catalog 後，runtime 的 bridge handle 不變，bridge 仍能回應。
  - **放回 live**：選角與 catalog 6 個檔、提示框上限 3 個檔、測試 1 個檔（每批都通過 codegen＋UBT）。
- **技能 tooltip 整併成一個區塊**（主 session 核對 720p 截圖後提出）：
  - 上方是 v3 說明與資訊列（catalog values；即時冷卻、耗魔和設計值不同時附「（目前 x）」）。
  - 下方只留 runtime 狀態與操作：目標、冷卻中的剩餘時間（只在冷卻時顯示）、施法取消規則、不含數字的形狀說明、升級提示、操作提示。
  - 拿掉的內容：重複的技能名稱、除錯用的「L1 CD 0s」、和資訊列矛盾的「目前魔力消耗未提供」、重複的「冷卻：剩餘／總長」與「基礎施法前搖」數值行。
  - `PointBlastMetadata` 測試改成接受 v3 資訊列的「範圍」。受影響的 75 項 UE 測試全部通過，放回 2 個檔。
  - 新截圖：`target/tooltip/evidence/v2/`（720p、1080p 各有阿市、雜賀孫市、商店）。
- **M8 全量網站**：
  - **預設建置**：`tools\lua\lua.exe scripts\build_site.lua` 會在同一個行程裡產生全量來源目錄（`gen_source_catalog`），並匯出遊戲的 V3_CATALOG_JSON（`--game-catalog FILE` 可以直接指定檔案，`--no-game-catalog` 只用來源目錄）。
  - **結果**：512 頁，97 位英雄、156 件道具，473 張圖示，zh-TW 與 en。
    - 已上架的 10 位英雄改用遊戲現行數值，頁面註明；
    - 未上架的英雄標「未上架」，首頁分成「已上架」「未上架」兩組；
    - 20 件暫不移植的道具在商店頁另外列出原因；
    - 頁尾顯示遊戲的 content hash 和來源目錄的 hash；
    - 改版說明在沒給 `--previous` 時，自動比對上一次建置留下的 catalog.json。
  - **缺值**：來源目錄原本有 4 個被說明引用、卻沒有匯出的值，頁面顯示「?」並列入建置警告。工作線 A 已在來源目錄新增 `owners`（文件層級的值改名為 `<文件>.shared`，另有單位模板與狀態），網站改讀它，現在 0 個缺值。
  - **配方與分類**：來源目錄已加入道具配方，網站有 89 件道具顯示合成樹；不在目錄裡的零件（例如 item_samurais_badge）以 id 顯示。分類仍從原作 nobu_shops.txt 補，v3 文件有寫 category 時優先採用。
  - **一度失敗的測試**：`site_build_test` 的 catalog.json 來回比對曾經失敗。原因是我新增的「改版說明自動比對上一次建置」讓輸出資料夾裡的舊 catalog.json 跑進了比對；測試已改成關掉這個功能。改版說明遇到沒有名稱的擁有者時，id 改放在 `<code>` 裡顯示。
  - **測試**：site_build_test 2,315 項（新增 fixture `scripts/tests/fixtures/source-catalog-sample.json`）、site_text_render_test 105 項，全部通過。網站檔案不是 live 輸入，直接寫入。
- 沒有 commit。

## 2026-10-29（E187 第二批：原作剩下的規則、bot 推進、quick 達標；已放回 live）

- **已放回 live**：分四次 land_to_live，最後一次之後 `check_live_consistent` 通過。
  - 原作規則（數值都在 `moba_maps.lua`）：
    - 外塔每 45 秒 +4 攻擊；
    - 騎兵：第 6 波起每 5 波，1800 秒後每 2 波；
    - 小兵每 300 秒 +1 護甲；
    - 兵營被破後該路小兵 ×1.3，全破後鐵炮與騎兵 ×2；超級兵換兵規則關閉。
  - 建築護甲：M2 之後傷害讀的是 `Unit.base_armor`，建築的護甲實際上是 0，已補上。
  - bot：
    - 自己的前搖中不再下新命令。原本 0.2 秒的前搖每次 think 都被重下打斷，honda、omatsu 整局卡在原地。
    - 判斷建築危險改用該建築的實際射程；兵營當作不會攻擊的目標。
  - headless 診斷取樣加入兵營與大將塔。
  - land_to_live 的寫入改為全有或全無。這次一批 15 檔寫到一半失敗，live 約 40 分鐘不能編譯，重跑後補齊。
  - 測試配合調整；lifecycle soak 改用 quick 地圖，因為標準地圖現在是原作的半小時局。
- **量測**（release headless，12 seed）：

  | 設定 | 20 分鐘內結束 | 局長中位數 | 雙方推塔 |
  |---|---|---|---|
  | quick 正式 recipe | 24/24（最長 13.8 分） | 7.5、8.1 分 | 23/24 局輸方也推倒了塔 |
  | 兩隊陣容相同（勝負 6：5、4：8） | 23/24 | 14.0、11.0 分 | 雙方都推得掉塔 |
  | 標準地圖（原作數值，6 seed） | 6/6 | 28.4 分（23.2–34.4） | — |

  - 勝方跟著陣容強弱走，屬於 E165。
- **測試**（放回後的 live 快照 `target/e187/live3`）：
  - template-ids 20、omoba-core 1290、moba-headless 7、base_content map 測試 342 通過；release soak 6 個通過。
  - omb lib 只剩既有的 E164 fixture 失敗。
- **UE quick 實機**（`target/e187/ue-quick1`）：
  - 開局前用 tasklist 確認沒有別人的局，並持 live_match 鎖。
  - 單人座位由 autopilot 操作，其餘 9 個 bot。
  - 07:32（tick 27123）自然結束，隊伍 2 勝；mismatch 0；截圖中小兵面向行進方向。
- **影子**：`target/e187/t2`（基底 `target/e187/b2`），量測結果在 `target/e187/runs/`。
- **還沒解決**：
  - 陣容相同、實力接近時局長中位 11–14 分。
  - 原作的中路加兵、兵營被破後追加四波、建築回血還沒做。

## 2026-10-29 清晨（阿市光鍊 mismatch 結案；lifecycle 測試現況；E202）

- **阿市對玉子重跑**：`target/e199-oichi/live-3`，quick 地圖，持 live_match 鎖、沒有其他實機局。自然結束，約 37400 tick。
  - observer mismatch 0，validation 中斷 0。光鍊有 16 次 handler 拒絕，但沒有分歧。
  - 結論寫進 E190 的未解決段，已結案：先前的分歧只在兩組實機局同時跑時出現，推測是 observer 在負載下的時序差。
  - verdict 是 FAIL，但原因只有玉子的大招 `c15_hundred_arrows` 整場沒被自動駕駛施放（覆蓋率問題），與 parity 無關。
- **重跑途中的兩件事（E202）**：
  - split 的 client 在開局途中被 E190 的檢查判過期：修正為子啟動器以開局時刻（`OMOBA_SOURCES_AS_OF`）為準，已放回。
  - live-1 的兩個 Unreal 同時消失，原因是 E201 的 bridge 卸載 bug：影子 UE 建於有問題的時段。live-3 用 01:41 以後重建的影子，不受影響。
- **`three_lane_60hz_full_filtered_match_lifecycle`（release，目前 live）**：
  - lumen_bolt 冷卻分歧已由 E196 修好，雙方雜湊一致到 tick 72001。
  - 測試仍會失敗，原因是 20 分鐘遊戲時間內打不完：塔剩 16／18，推塔 bot 死了 32 次。這是 E187 原作塔數值下 fixture 推不動，不是 replica 問題，需由 E187 調整 fixture 或測試上限。
- **清理清單**：見下方「2026-10-29（E196…）」段的表格，已補上 e194-reuse、e197-lock、e199-oichi 的項目，可刪合計約 184G。`e190-tamako/rel` 與 `ue-shadow` 現在已不再使用，可以刪。

## 2026-10-29（history-nobu 工作線 A：M3 放回後的全量 IR 載入確認）

- B 已放回 M3 第一批（E212）：ir.rs、直譯器，EMIT_IR=true。工作線 A 依約跑 `scripts/check_v3_content.lua`：615 個區塊全部通過，604 個 IR 都連同 `ir` 欄位被 content-model 載入（先前為 0）。
- package_v3（84 項）、hero_author_v3、v3_content、nobu_map、網站測試都通過；item_texts_v3、nobu_map 的 `--check` 都是最新。

## 2026-10-29 凌晨（history-nobu 工作線 A：nobu 地圖 template 與 9 項引擎能力規格）

- **template**：`tools\lua\lua.exe scripts\gen_nobu_map_content.lua`（`--check` 確認檔案是最新的）從 `docs/character_pipeline/maps/nobu.lua` 產生 `scripts/lua_data/templates/nobu_map.lua`。
  - 內容依兩隊整理：路線、塔、兵營、大將塔、主堡、泉水、出生點；另有 24 營、魔王、商店、1,564 棵樹，以及 gridnav 合併成的 305 個地形矩形。
  - 還沒被 templates.lua include，也沒有加進 moba_maps，遊戲內容不變。
- **驗證**（產生時執行，任何一項失敗就停）：
  - 每方三路的路徑點都在可通行格，並在 gridnav 上連通；
  - 每條路從己方主堡出發、到敵方主堡；
  - 每座塔、兵營都在自己隊伍的同名路線上；
  - 位置都在可玩範圍內；
  - 數量與 nobu.lua 一致；
  - 地形矩形面積剛好等於不可通行格。
- **發現**：原作的 world_bounds 沒有涵蓋聯軍方的泉水、出生點與 3 個營地。可玩範圍改用地形網格（約 17,920 見方，現行的 3.7 倍）；world_bounds 很可能是鏡頭範圍，原樣保留為資料。比較報告已更正。
- **交辦規格**：寫在 `nobu-map-comparison.md` §5，共 9 項，每項列出現況、要改的模組（lua_content.rs／MobaMapConst、moba_match.rs、combat_acquisition.rs、base_structures.rs、jungle.rs、moba_map_layout.rs、vision_occluder.rs、visibility.rs／fog_grid.rs、UE minimap）、資料欄位與驗收方式。
- **測試**：nobu_map_test 4 項通過，新增 template 驗證，以及「塔不在路線上」「缺一條路」兩個故意改壞的案例。放回時 codegen 與 cargo 檢查都通過。

## 2026-10-29 凌晨（history-nobu 工作線 A：cue kind、owner 規則）

- 依工作線 C 的請求，`v3_cues.lua` 為每個 cue 推導 `kind`，用途不只一種時加列 `kinds`，供 UE 依類型選通用佔位特效。每個 use 記錄掛在哪個動作、欄位、事件或狀態，where 改成可讀的描述。
  - 推導規則依序：狀態 → aura；動作的 cue 欄位 → projectile、area、link、summon；單位模板 → summon；名稱含 gesture → gesture；on_channel_* → channel；on_hit → impact；其餘依資產分成 sound 或 effect。
  - 分布：effect 377、aura 284、sound 271、projectile 78、impact 32、gesture 27、channel 5、area 3、summon 2、link 1。原作資產的對應仍是 910 個。
- 網站與 UE 回報：狀態說明 pieces 的 owner 用 v3 id，catalog 的道具用遊戲 id。決定維持「owner 一律是 v3 id」，規則寫進 v3-content-model-proposal.md §2.2；道具遊戲 id 等於 v3 id 去掉 `item_`，45 件全部成立。
- 另一個 session 依 E207 改了 v3_scenarios：有充能的技能不產生冷卻情境。package_v3_test 的情境測試跟著改條件，84 項通過。

## 2026-10-29 凌晨（history-nobu 工作線 A：原作地圖 nobu.vmap 解析）

- **解析器**：
  - `scripts/nobu_map/dmx.lua`：唯讀的 binary DMX 9 解析器，Lua 5.4 `string.unpack`，不需要 lua-host。nobu.vmap 的 4,449 個元素在 1.9 秒內讀完，剛好用完每個位元組。
  - `scripts/nobu_map/world.lua`：逐層累積節點變換，展開 156 個 prefab 擺放（38 份 prefab vmap，含巢狀）。2 個泉水 prefab 是 Dota 內建資產，只記錄位置。
- **資料**：`tools\lua\lua.exe scripts\gen_nobu_map.lua` → `docs/character_pipeline/maps/nobu.lua`（每筆附 `<vmap>#<nodeID>` 出處）與 `nobu.md`。換算係數集中在 `world_units_per_source_unit = 1`。
  - 地圖邊界、6 條有方向的出兵路徑（6～9 點）。
  - 塔 32 座：每方 16 座，邊路 3 層 × 2、中路 2 層 × 2。原作的塔名稱重複，層級由離己方主堡的距離推得。
  - 兵營 12 座（每路 2 座）、主堡 2、大將塔 10、泉水 2、商店 6、出生點 16。
  - 野怪 24 營（68 隻、14 種）、魔王 2、基地單位 24。
  - 地形網格：70×70 tile × 256；頂點 cliff 等級、水面 240 個頂點、樹木 1,564 棵、植物 1,168 個點、gridnav 不可通行 4,629 格。
- **無法確定的部分**（已寫明，沒有猜）：
  - cliff 一級的高度不在地圖裡，慣例 128 為推定。
  - 網格索引方向由資料推定（0／242 對 5／242）。
  - 原作沒有草叢：vmap 與腳本都沒有。
  - 每方 12 個 com_soldiercamp 基地單位的用途不明。
  - 3 處商店在 world_bounds 外。
- **UE 底稿**：`--heightmap target\maps` 產生 253×253 的 16-bit `.r16` 與說明檔，可以直接匯入 Landscape；這是產生檔，不提交。
- **比較與方案**：`docs/plans/2026-10-28-history-nobu-full-port/nobu-map-comparison.md`。
  - 原作範圍約 15,360 × 14,848，邊長是現行的 3.2 倍；邊路長約 21,000，是現行的 2.3 倍。
  - 原作每方塔 16 座（現行 9）、兵營 6 座（現行 3）、24 營（現行 16）。
  - 方案：新增 `nobu` 地圖，資料經產生器進 lua_data，由遊戲模式 session 接上 `moba_maps.lua`。引擎要補的能力有 9 項，例如每方各自的路線、明確的塔座標、樹木實體、gridnav 碰撞、地圖尺寸。沒有改 live 的地圖檔。
- **測試**：`scripts/tests/nobu_map_test.lua` 3 項通過：合成 DMX、尾端多餘位元組、原作數量。放回時 codegen 檢查通過，輸出可重現。

## 2026-10-29 凌晨（history-nobu 工作線 A：M6 批次規劃、bot 施放資料，E206）

- **M6 批次規劃**：
  - 新工具 `docs/character_pipeline/tools/v3_waves.lua` → `docs/plans/2026-10-28-history-nobu-full-port/m6-waves.md`。
  - 基準是上架 10 位英雄需要的 147 個元件（M3＋M5）。其餘 87 位依「每多一個元件解鎖最多英雄」分成 9 批：
    - 第 1 批：9 位，只需 4 個新元件。
    - 第 5 批：13 位，因為同一組元件會一次解鎖這些英雄。
    - 第 9 批：11 位，33 個新元件。
  - 每批列出新元件、英雄機制特色（召喚、分身、位移、光環、偷技能……），以及首次出現機制的驗收重點。
  - 已發給 B，機器可讀版放在共用筆記。
- **bot 施放資料**：
  - v3 新增技能與道具 active 的 `bot`，形狀同 omoba-core BotAbilityIntent。沒寫時由 target、cast、cost、行為推導（`v3_bot.lua`）。
  - catalog 的 V3Block 新增 `bot`（Rust 欄位已加）。
  - 553 個條目中，已支援種類 467、提案種類 79、不施放 87（被動與子技能）。
  - moba_role_match.lua 的 18 條手寫 policy 全部一致（6 條照實機門檻手寫在文件裡）。
  - Rust 部分只寫提案與介面：`m6-bot-intents.md` §3 交給 B（bot 預設讀 catalog、M6 英雄改讀 V3Block、cone／line 幾何、4 個新 intent、法力保留），§4 給 UE autopilot。
- **放回**：分兩段，先放回工具與 Rust 欄位，再放回 3 份文件並重建全部上架英雄。
  - codegen、cargo、server、bridge 檢查都通過。
  - package_v3 84 項、網站 2,764 項、v3_content 測試、content-model 載入與 gen_item_v3 --check 都通過。
  - 放回準備第一次只重建了改過的 package，這個問題記為 E206。

## 2026-10-29 凌晨（history-nobu 工作線 A：狀態說明與 runtime buff id，E204／E205）

- **schema v3.3**（v3.md §12.12）：
  - 狀態新增 `runtime_id`：現行 BuffStore 的 id，用 `{caster}` 代表 `id:gen`、`{rank}` 代表 rank；道具用去掉 `item_` 的遊戲 id。
  - catalog 的 `statuses[].runtime_id` 與 IR 都會帶上；Rust 的 V3Status 已加欄位。
  - 驗證器規定 buff／debuff 狀態必須有中英文 name 與 body。
- **資料**：6 個子 agent 分批補寫。
  - 上架 10 位英雄：52 個狀態，runtime_id 已寫（含 2 個帶 `{rank}` 的）。
  - 上架道具：27 個狀態中 20 個寫了 runtime_id。沒寫的是唯一移速這類不進 BuffStore 的狀態，以及多個狀態合併成同一個 buff 的情況。
  - 87 位未上架英雄共 395 個狀態、全部道具其餘的 137 個狀態都補了說明。105 份文件的 592 個可見狀態現在都有說明，文件中共 63 個 runtime_id。
  - 遊戲內容：77 個狀態中 63 個帶 runtime_id，59 個可見狀態都有說明。
  - 依實際效果改正 4 個 visibility（E205）。
- **放回**：分三段，避免 live 出現驗證失敗的空窗。
  1. 版號 3.3 與 `{rank}` 支援。
  2. 105 份文件，加上重新產生的 authored_heroes、item_texts_v3（107 個檔）。重新產生的內容中，說明、數值與 extras 都沒有變。
  3. 驗證規則與測試。
  - codegen、cargo、server、bridge 檢查都通過。package_v3 83 項、網站 2,762 項、v3_content 測試，以及 content-model 載入（615 個區塊）都通過。
- **其他確認**：網站讀 owners 之後缺值為 0，89 件道具有合成樹。site_build_test 第 138 行的失敗是網站 session 自己造成的，已由它修好。
- **待 B 確認**：87 位未上架英雄沒有 runtime_id，因為 runtime 目前沒有對應的 buff。M5／M6 改用資料執行時，BuffStore id 是否直接用 v3 狀態 id，已詢問 B。

## 2026-10-29 凌晨（history-nobu 工作線 A：6 筆 pending 依 D13 解開、全量內容管線）

- **pending 全部解開**：依原作腳本、KV 與 Dota 公開語意推定，confidence 都是 medium，理由寫在 quirk。
  - A13 換位之術：KV 沒寫施法距離，Dota GetCastRange 取 0，所以 cast_range 0（assumed）。另列 fix_candidate FC-132。
  - A15T：DAMAGE_TYPE_NONE 的 ApplyDamage 不扣血，飛標不造成傷害。
  - A19T：Dota 重套 modifier 只刷新、不重跑 OnCreated，刪掉 on_refreshed 的傷害，結果與說明的每秒 4 × dmg 相符。
  - A21R：光環子狀態依光環預設殘留 0.5 秒移除，Duration 5 不生效。
  - A32F：切換技死亡不關閉、modifier 死亡移除，資料照原作。另列 FC-133。
  - item_ninja1：用 unit_state 的兩個編號槽位、較舊槽位、下忍自己的編號，加上時限狀態與 on_death，照原作逐行表達。同編號清空的副作用另列 FC-134。
  - fix-candidates.md 增為 134 項。
  - coverage 現況：expressible 526、rust_handler 79、deferred 10，pending 與 needs_hook 都是 0。usage-stats 顯示 97 位英雄、156 件道具全部可解鎖。
- **全量內容管線（M6 前置）**：
  - `scripts/gen_v3_content.lua` 把全部 v3 文件編成 `target/v3-content/v3-content.json`：97 位英雄（10 listed、87 unlisted，不進選角與 roster）、448 招技能、167 件道具，604 個條目帶 IR。rust_handler 條目也附資料行為的 IR。
  - `scripts/check_v3_content.lua` 會跑新的 `omoba-content-model/tests/v3_full_content.rs`：615 個區塊都能以 V3Block 載入並通過 validate_block。
  - 目前 V3Block 沒有 `ir` 欄位，測試會先拆下 IR、只計數；ir.rs 放回後會自動連同 IR 一起載入，已告知 B。
  - Lua 單元測試 `scripts/tests/v3_content_test.lua` 3 項通過。
  - 遊戲內容不變，gen_item_v3 --check 通過。

## 2026-10-29 凌晨（history-nobu 工作線 A：來源目錄匯出共用值與模板值）

- 網站回報有 4 個說明引用的值不在來源目錄裡：文件層級的 `shared` 值（跨英雄同名）與單位模板的值。
- 修正：
  - `v3_compile` 多輸出 `owner_values`，涵蓋文件的 values、單位模板與文件層級狀態；遊戲內容不讀這個欄位，也沒有改變。
  - `gen_source_catalog` 新增頂層 `owners`，共 47 個。文件層級的 owner id 改成 `<文件 id>.shared`，區塊內的引用一起改名，owner id 全目錄唯一。
- 檢查結果：所有指定了 owner 的 piece 都找得到值（修正前 4 個找不到，修正後 0 個）。目錄 hash 939d22252f4f0856。
- live 的 site_build_test 第 138 行（catalog.json 重新渲染出相同頁面）目前失敗。換回改前的 v3_compile 重跑也一樣失敗，這個案例也不讀來源目錄；網站 session 在 02:12～02:15 正在改網站程式，已請它確認。

## 2026-10-29 凌晨（history-nobu 工作線 A：來源目錄補上道具配方）

- 依網站 session 的請求，`gen_source_catalog.lua` 的道具新增 `recipe = { components, recipe_cost }`（取自 v3 的 shop.recipe，`recipe_cost` 是 value 名稱），以及文件有寫時的 `category`。
- 166 件中 90 件有配方；7 個零件指向目錄外的道具（item_insight_gem、item_samurais_badge）。
- category 只有 13 件（secret_shop）。原作分頁有一件多頁的情況，要寫進 v3 得先定主分類，這次未補，網站繼續從 nobu_shops.txt 補。
- 目錄 hash 41eb581fd29513fc，網站測試 2289 項通過。

## 2026-10-29 凌晨（history-nobu 工作線 A：IR 加上施放驗證用的 target）

- 依工作線 B 的請求（B01 已由直譯器執行，live-8 重播 45,895 tick 與 handler 每 tick 相同），IR 頂層新增 `target = { type, team, types, flags, ability_flags, range, min_range, aoe_radius, vector_length }`。
  - `ability_flags` 取自技能或道具 active 的 flags，例如 no_target_self。
  - 距離欄位是運算式索引。
- 105 份文件中，500 個有 IR 的條目帶 target，編譯 0 問題。規格寫在 proposal §4.1，package_v3_test 共 81 項通過。
- EMIT_IR 仍是 false，live 內容不變。

## 2026-10-29 凌晨（history-nobu 工作線 A：呈現 cue 目錄）

- 新工具 `docs/character_pipeline/tools/v3_cues.lua`，輸出 `docs/character_pipeline/presentation/cue-catalog.lua`（機器可讀）與 `cue-catalog.md`（摘要），供 UE 線使用。
- 資料來源：
  - 原作 KV：EffectName（modifier、AttachEffect、FireEffect、投射物、FireSound）、OverheadEffect、StatusEffectName、precache。
  - 原作腳本：`.vpcf` 字串，以及 EmitSound*、StartSoundEvent*、EmitGlobalSound 的第一個字串參數。
  - 只記錄路徑，沒有複製任何資產。
- 對應方式：在各條目 provenance 的行範圍內找候選。
  - 狀態 cue：對到 notes 寫的原作 modifier 的 EffectName（high）。
  - 其他 cue：依技能編號前綴、名稱字詞與已佔用程度打分數（medium／low）。名稱是 vo、sound、voice、title、load 的 cue 只配音效，其他只配粒子。
- 結果：v3 用到 1,080 個 cue，910 個對到原作資產（high 221、medium 344、low 345）；170 個使用通用佔位特效（`generic`，音效為 `generic_sound`）。
- 出處範圍內有 852 個原作資產（粒子 560、音效 292），642 個已對到 cue；其餘依條目列在 `unmapped`。
- low 信心的對應要在導入美術時人工確認。
- package_v3_test 新增 KV 與腳本解析的測試，共 80 項通過。

## 2026-10-29 凌晨（history-nobu 工作線 A：使用頻率統計、M5 前待決事項依 D13 決定）

- **使用頻率統計**（M4 最後一項）：
  - 新工具 `docs/character_pipeline/tools/v3_usage.lua`，產生 `docs/plans/2026-10-28-history-nobu-full-port/usage-stats.md`：307 種元件，各列出使用次數與英雄、道具數，並附依解鎖英雄數排序的實作順序。
  - 里程碑：M3 第一批（B01、C17）55 個元件；104 個元件解鎖 10 位英雄，196 個 50 位，277 個 92 位（全部可解鎖的英雄）。
  - 清單已發給工作線 B（m2-rules-layer）。package_v3_test 加了一項測試。
- **M5 前待決事項（D13，照原作實際行為，資料只留一種寫法並記 quirk）**：
  - **鞋類被動屬性重複**（暗部長靴、仕手能靴與兩者的破魔版、褶裙）：
    - 移速（仕手能靴另含回魔、法術增幅）只由唯一狀態提供。原作 MOVESPEED_BONUS_UNIQUE 只取最高，Passive_item_mana_boots 非 MULTIPLE。
    - `passive.stats` 拿掉這些鍵，也拿掉會讓攻擊、攻速也變成不疊加的 `passive.unique_group`。
    - 說明文字補上 `{move_speed}`、`{mana_regen}`、`{spell_amp}`，資訊列少了這幾行。
  - **火之章主動**：照普查。同一施法者、同一道具、同名又非 MULTIPLE 的 modifier 只會刷新光環實例，沒有額外效果（原作 KV 1318-1331、1379-1385）。E173 的「直到死亡」改記為 port_adaptation；說明、chapter_bonus、chapter_duration 仍綁著現行 handler 與 v2 數值，M5 切換時刪除。
  - **般若湯**：依原作 OnToggleOn → Shock 補上行為（移除敵方來源狀態、魔免 `$immunity`、boots_family 共用冷卻）。
  - **B08R_SE**：原作腳本證實會把 AphoticShieldRemaining 設為零（讀不存在的 damage_absorb 得 0）。刪掉 kit 那條錯誤的「只有粒子」，資料照原作；是否修正仍是使用者的 FC-005。
  - **A07 奮起等級**：照原作結構（五級、等級＝碎擊槍等級＋1）。目前受 v2 max_level 1 限制，M5 切換時改 max_level 5、attack_speed 逐 rank，刪 attack_speed_spear_0～4，寫在 quirk。
  - **B04 火焰速度**：改成推導值 `$dash_speed * $fire_speed_ratio`（原作 speed × 0.5），數字不變。
  - **只需 M5 實測、不改資料的項目**：
    - B29 quake_axe、A34 frost_breath 的目標類型，kit 是 direction、普查是 point：要確認 host 給的點能否讓 300 截距成立。
    - A34 目標類型不含 neutral／summon，普查的範圍有含。
  - **schema v3.x 待辦（工作線 A）**：運算式不能在百分數與一般數字之間換算，所以 A07 `magic_resist_pool`、A02／A07／B06 的 `base_attack_time` 是同一數字的第二份。之後加單位轉換函式時一併消除。
  - 沒有需要使用者決定的新項目，fix-candidates.md 只補了出處的新位置。
- **放回**：8 個檔（6 份文件，加上重新產生的 item_texts_v3.lua、authored_heroes.lua），codegen、cargo、server、bridge 檢查都通過。重新產生的內容中，43 招只有 B04 fire_speed 多了推導標記；道具只有這 5 件的說明與資訊列不同。另外修了 v3_scenarios：`refs` 不再收 quirk 原文。package_v3（79 項）、網站測試與 gen_item_v3 --check 都通過。

## 2026-10-29 凌晨（history-nobu 工作線 A：v3 文件移到正式位置、測試情境產生器；E200）

- **正式位置**：
  - 英雄改放 `docs/character_pipeline/packages/<package>/v3.lua`，97 位各一份。87 位未上架英雄新建資料夾，以英文名 snake_case 命名，只放 v3.lua。
  - 道具改放 `docs/character_pipeline/items/batch_I0..I5.lua`、`pilot_a.lua`、`pilot_b.lua`，共 166 件。shelf_a、shelf_b 的 45 件上架道具已併入，每件只出現一次。
  - `census-v3/` 只剩 README，內容是對照表加上普查紀錄。
  - 找檔一律經 `docs/character_pipeline/tools/v3_sources.lua`。hero_author、gen_item_v3、gen_source_catalog、網站（census_adapter／build_site）與測試都已改讀這裡。
- **kit 與 v3 的關係**：合併成一份，kit.lua 刪除。
  - 數值、說明、`v2_key`、`rust_handler` 照 M1 kit；行為照普查，並改用 kit 的值名稱。
  - kit 沒有、只有行為用到的量，新增為 hidden 值：英雄 17 個、道具 9 個，數字衝突只有 B06 aura_radius 1 筆（kit 贏，加 quirk）。
  - 驗收：逐招比對編譯輸出（description、levels、extras、text、info），重新產生的 authored_heroes.lua（43 招）與 item_texts_v3.lua（45 件）和 live 零差異，只多出新值。
  - hero_author 遇到 kit.lua 會直接報錯。
- **測試情境產生器**：`tools\lua\lua.exe docs\character_pipeline\tools\v3_scenarios.lua [ID ...]`，輸出到 `target/v3-scenarios/<id>.json`。
  - 每個技能與道具主動的每個 rank 都有情境：正常、資源不足、冷卻、目標失效、魔免、驅散、死亡、可見性，狀態觸發也各有一條，每條 quirk 一條。
  - 期望只寫值名稱與文件裡的運算式，`refs` 列出要解析的值。
  - 105 份文件共 29,412 條；C17 247 條、B01 116 條，範例放在共用筆記。
- **放回**：land_to_live 共 310 個檔（其中刪除 123 個），codegen、cargo（base_content、omobab、bridge）與 server 檢查都通過。live 的 package_v3（78 項）、hero_author、網站測試，以及 gen_item_v3 --check 都通過。
- **出處**：已上架英雄第一次跑嚴格比對，修正 6 筆 kit 出處字串，數值與說明不動。現在 105 份全部 0 mismatch、0 not found。
- **M5 前要決定的事**：見共用筆記 `v3-formal-sources-and-scenarios.md` §3。例如道具被動屬性同時寫在 passive.stats 和 unique 狀態裡，切換前要擇一；火之章主動兩種解讀衝突；B08R_SE 清零。

## 2026-10-29（history-nobu M3 工作線 A：IR 編譯器、全量來源目錄；E199）

- **IR 格式**：v3-content-model-proposal.md §4.1 草案 v1，以工作線 B 的 m3-ir-design.md 為底，已送 B 對齊。
- **IR 編譯器** `docs/character_pipeline/tools/v3_ir.lua`：
  - census 105 份全部能編譯：603 個條目、5165 條指令、10565 個運算式，0 錯誤；阿市、雜賀孫市的 kit 也能編譯，範例 JSON 在共用筆記資料夾 `v3-ir-sample-c17-b01.json`。
  - v3_compile 已接上，但預設關閉（`M.EMIT_IR = false`），等 B 的 `ir.rs` 放回時同一批再打開。
  - 測試 `scripts/tests/package_v3_test.lua` 新增 3 項（共 75 項）：參考求值器驗證 and／or／select 的跳躍語意、105 份的 IR 都沒有混合 table 或空 table、C01 的降階結果。
- **全量來源目錄** `scripts/gen_source_catalog.lua`（已 land_to_live 放回）：
  - 輸出 `target/site/source-catalog.json`：97 位英雄（10 位 playable）、446 招技能、175 件道具（20 件 deferred）。
  - 不進遊戲 content；格式寫在 proposal §2.5，已通知網站 session。
- **check_live_consistent 目前失敗**，但不是這批造成的：`omoba-core` 的 `moba_match/base_structures.rs:206` 讀了不存在的欄位 `super_minion_replaces_siege`，看起來是別的工作線只放回了一半。已通知主 session。

## 2026-10-29（E197：機器層級實機局鎖；光鍊 mismatch 離線無法重現）

- **已放回 live**：
  - `scripts/machine_lock.lua`（新），以及 `moba_role_launch.lua`、`run_moba_role_ue.lua`、`run_moba_split_local.lua`、`verify_moba_local_baseline.lua`。
  - 測試 `scripts/tests/machine_lock_test.lua`，20 項通過。AGENTS.md 已補說明。
- **行為**：
  - 開實機局前取得 `target/locks/live_match`。被占用時拒絕，並列出持有者的 run 目錄與程序；`--wait-live-lock SECONDS` 可以排隊。
  - 持有者的程序都已結束時，自動接手過期鎖。split 的子程序以 token 加入父程序的鎖。
  - 效能量測另外取得 `target/locks/performance`；headless batch 不受限。
- **光鍊 mismatch（m0 回報的 `target/m1v3/live-4`）**：
  - 那一局在 00:05 出錯，E196 的修正 00:06 才放回，所以它跑的是沒有修正的 build。
  - 以目前 live 重播：7572 筆輸入全部重播，0 mismatch。
  - 但在影子停用 E196 再重播到 19500 tick，也是 0 mismatch，tick 18720 的分歧沒有重現。所以不能歸因於 E196，目前未解決。
  - 這和 e190 的 `live-10`（阿市＋阿松，team 1 小兵 HP）同一型：實機有分歧、離線重播沒有，兩局都在 CPU 爭用下。懷疑是實機 observer 路徑在負載下的時序差（例如輸入被投影到的 frame 和執行的 tick 不同），而不是 gameplay 判定。
  - 下一步：在有實機局鎖、沒有爭用的條件下重跑阿市的局，看是否還會出現；如果出現，比對 observer 收到的 frame 與 accepted-inputs 記錄的 tick。
- **影子**：`target/e197-lock/new`（內容與 live 相同）、`target/e194-reuse/shadow-m1`（重播用，含 `E196_OFF` 對照開關，不放回，可刪）。

## 2026-10-29 凌晨（history-nobu M2 完成：規則層第二批放回 live；E198）

- **M2 結束條件**：規則層單元測試（omoba-core 1286 全過）；10 位英雄的 parity soak 與 single_lane 的 replica parity 全部 0 mismatch（唯一失敗的三線生命週期測試在 live 基底同樣失敗，已由 E196 另外修好）；live-8 重播 45895 tick 0 mismatch；headless 效能沒有退步。
- **第二批內容**：瞬發攻擊走攻擊管線、多來源爆擊取最高、擲骰以揭露身分為鍵（英雄用玩家 id）、物理格擋、v3.1 規則詞彙（physical_immune、magic_resist_pool、base_move_speed、miss_chance_pct、hp／mana_regen_pct 與 amp、melee／ranged_attack、block_disabled、flying_for_pathing、temporary_night）。
- **影子**：`target/m2b/work`（基底 `target/m2b/base`，manifest `target/m2b/manifest.json`）。
- **接著**：M3 執行器核心，設計在 `docs/plans/2026-10-28-history-nobu-full-port/m3-ir-design.md`；content-model 的 `ir` 欄位已在 proposal §4 註記並通知 M0 session。

## 2026-10-29（E196：lifecycle 測試的 lumen_bolt 冷卻分歧已修、已放回；target 可清理清單）

- **E196**：
  - 根因不是 entity id 重用。施法 handler 讀到 authority 在同一 tick 稍早結算的生命（普攻擊殺），而 replica 依 M2 揭露政策不在本地結算傷害，看到的生命不同。
  - 修正：新增 `omoba-core/src/runtime/native/tick_start_hp.rs`；script dispatch 在兩邊都讀 tick 開頭的生命。同時改了 `native.rs`、`game_processor.rs`、`scripting/dispatch.rs`，以 3-way 經 land_to_live 放回；check_live_consistent 通過。
  - 驗證：omoba-core 1280 個測試全過；base_content 選定 199 個測試通過；e190 live-13 重播 0 mismatch。
  - 影子：`target/e194-reuse/shadow`（內容與 live 相同，沒有待放回的改動）。
- **還沒解決，交給 E187**：
  - `three_lane_60hz_full_filtered_match_lifecycle` 現在 replica 一致，但 seed 1 在 20 分鐘遊戲時間內打不完：tick 72001，18 座塔只倒 2 座，推塔 bot 死了 33 次。
  - 原因是 fixture 的推塔 bot 打不動原作數值的塔，需要調 fixture 或測試的上限。
- **target 可清理清單**（還沒刪；工作都已放回 live，證據目錄另列保留）：

| 路徑 | 大小 | 內容 | 建議 |
|---|---|---|---|
| `target/hero-port-8/ue-shadow` | 49G | hero-port-8 的影子 UE 專案（舊 build） | 可刪 |
| `target/hero-port-8/merge` | 17G | 3-way 合併工作樹（已放回） | 可刪 |
| `target/hero-port-8/rel` | 12G | 過期的 release build（E190 的成因） | 可刪 |
| `target/hero-port-8/w1`～`w4` | 11G／6.9G／9.5G／9.4G | worker 影子與 cargo 輸出（已合併放回） | 可刪 |
| `target/hero-port-8/cargo` | 3.3G | cargo 輸出 | 可刪 |
| `target/hero-port-8/shadow`、`base`、`fix*` | 約 90M | 快照與小型修正樹 | 可刪 |
| `target/hero-port-8/live-*`、`accept-*.txt`、`cards`、`packages*` | 約 1G | 實機證據、對照卡、package 快照 | 保留 |
| `target/e190-tamako/ue-shadow` | 49G | E190 的影子 UE 專案 | 可刪 |
| `target/e190-tamako/rel` | 12G | E190 的 release build | 可刪 |
| `target/e190-tamako/cargo2`、`cargo3` | 1.5G／0.8G | 重播用的測試建置 | 可刪 |
| `target/e190-tamako/shadow*`、`base2`、`diag-backup` | 約 70M | 影子與 base | 可刪 |
| `target/e190-tamako/live-*`、`accept-*.txt`、`replay*.log`、`fix-*.log` | 約 1G | E190 的實機與重播證據 | 保留 |
| `target/e194-reuse/cargo` | 1.9G | E196 的測試建置 | 可刪 |
| `target/e194-reuse/shadow`、`shadow-m1`、`base` | 約 47M | E196 影子（已放回）與重播用影子（含 `E196_OFF` 開關，不放回） | 可刪 |
| `target/e194-reuse/*.log` | <1M | E196 的診斷與重播紀錄 | 保留 |
| `target/e197-lock` | 0.2M | E197 影子與 base（已放回） | 可刪 |
| `target/e199-oichi/shadow` | 23M | lifecycle 測試用影子 | 可刪 |
| `target/e199-oichi/live-*`、`accept-*.txt`、`*.log` | 約 0.2G | 阿市重跑的實機證據 | 保留 |

  - 可刪合計約 184G：hero-port-8 約 118G、e190-tamako 約 64G（rel 現在 13G）、e194-reuse 約 2G、e197-lock 與 e199-oichi/shadow 不到 0.1G。
  - `e190-tamako/rel` 與 `ue-shadow` 在阿市重跑（e199）結束後已不再使用，可以刪。刪除前先用 tasklist 確認沒有程序正在使用這些目錄的檔案；launch 跑的是 `target/run-bin` 的副本。

## 2026-10-29 凌晨（history-nobu M1 工作線 A：數值單一來源放回 live；schema v3.2；E195）

- **放回 live**：116 個檔，land_to_live 的 codegen、cargo、server、bridge、UBT 全部通過。
  - content-model：`omoba-content-model/src/v3.rs`，`V3Block` 掛在 `AbilityDefinition.v3` 與 `MobaItemEntry.v3`，載入時驗證；raw 由十進位字串以整數運算換算，不經過 f32。
  - template-ids：`V3_CATALOG_JSON`（含 content hash），匯出：`cargo run -p omoba-template-ids --example export_content_catalog -- <out.json>`。
  - hero_author：`scripts/hero_author/v3.lua`。有 `kit.lua` 的 package，description、extras、levels 都由 kit 產生；v2 數字不一致、v2 數字沒有對應的 kit 值、handler 讀到被取代的鍵，三種情況都會讓建置失敗。
  - 10 位已移植英雄的 `packages/<hero>/kit.lua`（coverage `rust_handler`）。handler 共改了約 300 處鍵名，原本抄在註解裡的數字已刪掉。
  - 道具：`docs/character_pipeline/items/shelf_a.lua`、`shelf_b.lua`，涵蓋 45 件上架道具。`scripts/gen_item_v3.lua` 產生 `templates/item_texts_v3.lua`，並檢查道具列的每個數字都對得上 v3 值；`moba_items.lua` 在來源檢查之後掛上 v3 區塊、換成新的說明。
  - 出處比對：`docs/character_pipeline/tools/v3_provenance.lua`。
- **驗證**：
  - 候選樹 content-model 82、template-ids 全部、base_content heroes:: 146 項通過，含 10 位英雄的 parity soak；
  - `scripts/tests/package_v3_test.lua` 72 項、`hero_author_v3_test.lua` 6 項、`hero_author_test.lua` 14 項、`character_package_test.lua` 10 項。
- **schema v3.1、v3.2**（v3.md §12.10、§12.11）：處理了 M4 普查回報的全部缺口；新增跨文件登錄表 `schema/v3-shared-registry.lua`，驗證器加上跨文件檢查。
  - census 105 份全部通過（含登錄表），出處比對 4057 筆一致、0 mismatch。
  - coverage 614 筆：expressible 598、needs_hook 0、pending 6、deferred 10。
- **實機**（放回後重建 client runtime、bridge、UE 再開局；快速地圖、自動駕駛 lane_v0、10 分鐘）：
  - `target/m1v3/live-3`（阿市對村上義清）：
    - 0 mismatch、0 termination；
    - 村上 4 招全部 PASS，阿市 5 招中 4 招 PASS；
    - 光鍊 cast_ok=0：12 次都是自動駕駛把目標選在非英雄（handler「target is not a live hero」）。M1 之前的 e190 live-10 也有同樣的大量錯誤，與這次改動無關。
  - `target/m1v3/live-4`（阿市對玉子）：
    - 9 招全部 PASS，光鍊 cast_ok=3；
    - 1 次 observer mismatch：team 1、tick 18720，replica 有光鍊冷卻，authority 因為目標無效而拒絕施放。和 E175／E190 是同一類 replica 冷卻分歧，已轉給 hero-port-8-mismatch session；
    - 這一局和另一組實機局同時在跑。
  - **說明顯示**：
    - UE 產生碼（OmGenerated 的 OmContentClasses.cpp）已經是 v3 模板渲染後的說明；
    - 自動駕駛的 tooltip 截圖沒有拍到說明框（懸停沒生效），畫面上的確認由工作線 C 的截圖驗收負責。
- **尚未完成**：UE bridge 的 `om_v3_content_catalog_json` 由工作線 C 放回。

## 2026-10-29 凌晨（history-nobu M1 工作線 C：TooltipRenderer 接上正式 catalog，實機驗證完成；E201）

- **bridge**：M1 的 `V3_CATALOG_JSON` 放回後，bridge 新增 `om_v3_content_catalog_json`，C ABI 從 38 升到 39（含 assert 與 smoke 標頭，共 11 處），已用 land_to_live 放回。
- **UE 讀 catalog 的方式**：只從 runtime 已載入的 bridge 讀（`UOmRuntimeBridgeSubsystem::LoadedBridgeHandle()`），不重新載入、也不釋放 bridge。原本的寫法會讓渲染端死掉，見 E201。
- **語言**：預設 zh_TW，只有明確以英文執行（`-culture=en` 或遊戲設定檔）才用 en。
- **其他調整**：
  - 道具的資訊列不放價格；
  - v3 模式的技能 tooltip 保留目標與形狀說明，只拿掉和資訊列重複的耗魔、施法距離兩行。
- **autopilot 實機證據**：指標停住後，把元件自己的提示交給 HUD tooltip host（off-screen 的引擎不會自己開）；trace 記 `hint_shown`。
- **測試**：影子 79 項通過，包括 `Om.Runtime.TooltipBridgeCatalog`：catalog 88 個條目，兩種語言、每個等級，共 572 次渲染成功。所有斷言舊說明文字的既有測試，在 catalog 啟用後也都通過。
- **實機**：`target/tooltip/live8`（阿市對雜賀孫市，autopilot，約 8 分鐘後我自己停掉），截圖在 `target/tooltip/evidence/`：
  - 技能欄：繁中標題、資訊列，等級數列中目前等級加粗，魔法傷害為藍色；
  - 商店：「+5 攻擊力」。
- **放回 live**：bridge 4 個檔（codegen＋cargo＋bridge 檢查），UE 7＋4＋2 個檔（codegen＋UBT）。最後一次放回之後 `check_live_consistent --ubt` 通過。
- **還沒做**：召喚師技能、守衛、狀態的說明，要等 catalog 有它們的 v3 資料。網站與全量普查的擴充由工作線 E 接著做。
- 沒有 commit。

## 2026-10-28 深夜（history-nobu M1 工作線 C：UE 通用 TooltipRenderer；E194）

- **顯示位置清單**：`docs/plans/2026-10-28-history-nobu-full-port/m1-tooltip-sites.md`，共 15 處；接線狀態逐處列出。
- **渲染器**（OmRuntime）：
  - `FOmTooltipRenderer`：模板解析與代入，產生 runs `{ 文字, 加粗, 傷害類型 }` 與 rich markup。規則和網站相同。
  - `FOmTooltipCatalog`：讀 compiled catalog 的 v3 區塊。`Describe()` 產生標題、資訊列、屬性行與說明：
    - 等級數列以目前等級加粗；
    - 冷卻與耗魔可以附即時值，和設計值不同時顯示「（目前 x）」；
    - 語言跟隨 UE culture（en 或 zh_TW），缺少的語言退回 zh_TW。
  - `FOmTooltipRichStyle`：粗體、標題、標籤，以及物理、魔法、純粹三種傷害顏色。
  - `SOmHudToolTip` 新增 `RichText` 屬性：有 rich 內容就用 SRichTextBlock，沒有就照舊顯示純文字。
- **接線**：
  - 技能 tooltip（技能卡、技能圖示）：有 v3 時改用 rich 文件；升級預覽只留升級條件。
  - `BuildItemDescription`：有 v3 時改用 catalog 文字。商店購買卡、出售格、詳細欄、道具欄、搜尋都經過這裡。
  - catalog 裡沒有 v3 的條目照舊顯示 description。
  - catalog 由 bridge 匯出的 `om_v3_content_catalog_json` 提供，執行期才查找。
- **測試**（影子 `target/tooltip/ue`）：
  - 新增 3 項，全部通過：
    - `Om.Runtime.TooltipRendererVectors`：共用向量 32/32，和網站一致；
    - `Om.Runtime.TooltipCatalog`；
    - `Om.Runtime.RichHudToolTip`：720p 與 1080p 都在 480×600 的上限內，長內容改為捲動。
  - 回歸 14 項通過：AbilityUpgradePreview、ShopModel、AbilityTargetTooltip、CastDamageInterruptionTooltip、CastWindupTooltip、ReadableHudToolTip、HudHintFollowsRoutedPointer、ShopTooltipScope、ShopRecipePresentation、ShopPanelSearchAndRetirement、HudTextViewportFactor、ExtraAbilitySlotHud、HotkeyHudGuard、ShopIconGrid。
- **共用向量 version 2**：依正式 catalog 的定義，pct 存百分數，「%」只在最後加一次。網站同步修改；site_text_render_test 105 項、site_build_test 2,285 項通過。
- **放回 live**：land_to_live 11 個檔（codegen＋UBT），之後 `check_live_consistent --ubt` 通過。
- **實機證據步驟**：autopilot 新增 HoverTag 步驟。開截圖的對局在第一次開商店時：
  - 先停在技能卡上，截 `tooltip-ability`；
  - 再停在商店道具卡上，截 `tooltip-shop`；
  - trace 記 `tooltip_hover`。
  - 6 項 AutoPilot 測試通過；land_to_live 2 個檔（codegen＋UBT）。
- **網站改讀正式 catalog**：`build_site --catalog` 可以直接讀 V3_CATALOG_JSON 的匯出（`scripts/site/catalog_reader.lua`）；頁尾顯示 catalog 自己的 content hash。測試 fixture 是 `scripts/tests/fixtures/v3-content-catalog-sample.json`。
- **還沒做**：
  - bridge 匯出 `om_v3_content_catalog_json`：要等 M1 的 `V3_CATALOG_JSON` 放回 live。改好的版本在 `target/tooltip/bridge/lib.rs`，基底 `lib.base.rs`。
  - 匯出之後要做：
    - 重跑 tooltip 相關測試；
    - 實機截圖技能欄與商店的說明；
    - 召喚師技能、守衛、狀態的說明，等 catalog 有它們的 v3 資料再接。
- 沒有 commit。

## 2026-10-28 深夜（E190：hero-port-8 實機驗收 8 位英雄 PASS；過期 build 防呆、input_grace 與 replica 本地死亡）

- **live-7／8 的玉子 Q mismatch**：
  - 不是新的分歧路徑。驗收用 `--no-build`，跑的是 `target/hero-port-8/rel` 06:17 的 build，比 E175 第三路徑修正（07:03）早。
  - 以目前 live 重播 live-8、live-7，全場 0 mismatch。拿掉該修正再重播，tick 1679 重現同一分歧。
- **已放回／已改**：
  - `scripts/run_artifacts.lua`（Lua 工具）：啟動前讀 cargo dep-info（`<name>.d`）。server、runtime、renderer fixture 或 base_content 只要有任一來源比二進位新，就拒絕啟動。測試在 `scripts/tests/run_artifacts_test.lua`。
  - `omoba-core/src/runtime/filtered_specs.rs`（land_to_live）：input_grace 多揭露一個 frame 的輸入目標，如果 replica 自己的 step 已經結算了同一次死亡，就保留刪除狀態，等下個 frame 退休；其他本地已刪除的情況仍然報錯。回歸測試為 `graced_input_target_deleted_by_the_replica_step_stays_deleted_until_retired`。
  - check_live_consistent 通過。
- **實機（quick 地圖，--max-seconds 600，build 在 `target/e190-tamako/rel`，UE 影子在 `target/e190-tamako/ue-shadow`）**：

| run | 英雄 | verdict | mismatch |
|---|---|---|---|
| `target/e190-tamako/live-6` | 稻姬＋村上 | PASS | 0 |
| `target/e190-tamako/live-11` | 淺井＋伊達 | PASS（b08_endless_fang 16 級 NOT_REACHABLE_IN_10MIN） | 0 |
| `target/e190-tamako/live-12` | 雜賀＋玉子 | PASS | 0 |
| `target/e190-tamako/live-13` | 阿市＋阿松 | PASS | 0 |

- **未解決**：
  - `live-10`（阿市＋阿松）有 1 次 team 1 小兵 HP mismatch，經 rebase 恢復，沒有中止。離線重播無法重現（見 E190）。
  - 阿市 `c17_light_chain` 實機每局有 12–22 次 handler 拒絕（目標不是活著的英雄），verdict 不受影響，但 UE autopilot 的選目標要修。
  - bot 阿松同一 tick 對兩個目標重複下 `a34_frost_bolt`。
- **狀態**：
  - 所有修正都已放回 live。影子 `target/e190-tamako/shadow2` 與 live 的 filtered_specs.rs 相同，沒有待放回的改動。
  - 我啟動的程序都已結束。
  - 其他影子與證據：`shadow3`（live 快照，用來重播 live-10）、`rel`（release build）、`ue-shadow`（UE 影子），都在 `target/e190-tamako/` 下。
- **下一步**：
  1. 查 live-10 的分歧：比對實機 observer（encoded frame）與重播 harness，以及同 tick 多筆輸入的投影順序。
  2. 修 bot 同 tick 重複施放。
  3. 修 UE autopilot 光鍊的選目標。

## 2026-10-29（E187：塔／兵營／主堡／小兵／野怪改原作數值，quick 單一倍率；已放回 live）

- **已放回 live**：
  - 分三次用 land_to_live 放回，都通過 codegen、cargo、server、UBT；之後 `check_live_consistent` 也通過。
  - 地圖：`moba_maps.lua`，數值照原作（見 errors.md E187）。兵營和大將塔不重生。第 30 秒出第一波，之後每 35 秒；足輕、弓兵、鐵炮每波成長。野怪重生 120 秒。
  - 引擎：`omoba-template-ids`、`omoba-core` 的 moba_match、`server_config` 支援上面的地圖設定。新增 `SingleLaneConfig.first_wave_delay`。
  - headless 工具：失敗時印出原因；停滯監測納入兵營和大將塔。
  - 相關測試已修正。
- **quick 地圖**：只有一個倍率 `QUICK_TIME_SCALE = 3.5`。建築 HP 與塔攻擊 ÷3.5，英雄經驗 ×3.5，其他照標準地圖。
- **量測**（release headless，12 seed，原陣容＋兩隊陣容對調）：
  - quick k=3.5：
    - 17/22 局在 20 分鐘內自然結束；
    - 局長中位數 13.4 分（原陣容）、10.4 分（對調）；
    - 雙方都推得掉塔。
  - k=4 沒有比較快：14/22。
  - 塔攻擊不縮放：0/10。
  - 標準地圖（原作數值，上限 3600 秒）：6/6 自然結束，36.7–56.9 分，中位 41.4 分。
  - 勝方跟著 honda／sanada／tamako／inahime／omatsu 這組陣容走，屬於 E165。
- **測試**（放回後的 live 快照）：
  - omoba-core 1259、template-ids 20、moba-headless 7、base_content map 測試 342 通過。
  - release soak 5 個通過。
  - **`three_lane_60hz_full_filtered_match_lifecycle`（release-only）失敗**：新局勢觸發既有的 replica 施放冷卻分歧。原因是同一 tick 內被重新使用的 entity id，authority 拒絕施放、replica 卻記了冷卻。詳見 E187，已交 main 分派。
  - omb 有 1 個既有失敗（E164 fixture），與本項無關。
- **影子與量測資料**：`target/e187/`
  - `tree` 是放回的內容；`runs/*` 是各局報告；`summary.lua` 印結果。
  - `measure.sh` 的用法：`TREE=… ./measure.sh NAME RECIPE MAXSEC FROM TO PAR`。
- **還沒解決**：
  - quick 約 1/4 的局停在兵營前：外塔清空後 bot 不帶線推進，大將塔射程又涵蓋兵營。
  - 上面的 replica bug。
  - 原作的塔成長、騎兵、兵營破壞強化還沒做。
- **實機確認**：未開 UE 局。之後要確認時，用 quick 地圖跑 `run_ue.bat`，看 10 分鐘內雙方推塔、小兵面向。

## 2026-10-28 晚（history-nobu M2 第一批：規則層與傷害、攻擊管線；已放回 live）

- **負責**：工作線 B（M2 session）。詳細見 errors.md E193、`docs/plans/2026-10-28-history-nobu-full-port/m2-rules-inventory.md`、`m2-disclosure-policy.md`。
- **已放回 live**（land_to_live 27 檔，`--checks codegen,cargo,server,bridge`；之後 `check_live_consistent` 通過）：
  - 新模組 `omoba-core/src/runtime/native/rules/`：damage（四段管線）、attack（單次攻擊紀錄與事件、爆擊在前搖開始擲）、chance（偽隨機保底）、magic_resist（英雄魔抗池）、status（狀態抗性 ignore）、healing（減療取最強）、targeting（排除 tag）。
  - script-abi：`DamageProfile::REQUIRE_SOURCE_ALIVE`、`StatKey::MagicResistancePool`。
  - 英雄：A07T 改用魔抗池；B29T、C15T 的暈眩不受狀態抗性影響（base_content 與 package `rust/` 副本同步）。
- **驗證**：omoba-core 1277、script-abi 15、base_content `heroes::` 146 全過；`replicas_identical` 35 個中 34 過，唯一失敗的 gunner 視野邊緣 soak 在 live 基底同樣失敗（既有問題）；live-8 accepted inputs 重播 45895 tick 0 mismatch；headless 18000 tick 效能最佳值 98.45→98.41 秒。
- **影子**：`target/m2/work`（基底 `target/m2/base`，manifest `target/m2/manifest.json`，cargo target `target/m2/ct`）。
- **下一批**：兵線與野怪的瞬發攻擊走三段管線、多來源爆擊取最高、擲骰改以揭露身分為鍵、魔抗池類道具與 A34T。

## 2026-10-28 深夜（history-nobu M1 工作線 E：網站產生器 MVP）

- **入口**：`tools\lua\lua.exe scripts\build_site.lua [--catalog FILE] [--docs PATH ...] [--out target/site] [--previous FILE] [--source-root DIR] [--no-icons]`。
  - 預設讀 census-v3。由轉接層 `scripts/site/census_adapter.lua` 驗證每份 v3 文件（`package_v3.validate_doc`，不合格的文件不收），再編成 `v3-content-model-proposal.md` 的結構：
    - values：精確值與 Fixed64 raw；pct 存成比例；衍生值逐 rank 求值；
    - text：預先解析的模板；
    - header：資訊列。
  - 產物寫在 `target/site/`：`zh-TW/`、`en/`、`assets/`、`img/` 與 `catalog.json`。正式 compiled catalog 出來後，改用 `--catalog` 讀；轉接層到時刪除。
- **頁面**（繁中、英文各一份）：
  - 首頁英雄列表；
  - 英雄頁：三圍與成長，取自 `hero_sources.lua`；每招的資訊列（目標、冷卻、耗魔、耗血、次數、射程、半徑、前搖、引導、需要等級、傷害類型、穿透魔免、驅散）、說明、狀態列表；用等級分頁切換目前等級，目前等級的數值加粗，純 CSS；
  - 商店分類頁；
  - 道具頁：價格、商店分類、屬性加成、說明、主動資訊列、合成樹與可合成清單；
  - 改版說明：比對 `--previous` 的 catalog 與本版的 values；
  - 每頁頁尾顯示 content hash（canonical JSON 的 SHA-256）與原作 commit。
- **素材**：只用原作 nobu 自製圖示，依 KV 的 `AbilityTextureName` 與 `override_hero` 對應；Dota 內建圖示與缺圖一律用佔位圖。商店分類取自原作 `nobu_shops.txt`。
- **共用測試向量**：`docs/character_pipeline/schema/v3-text-render-vectors.lua`，29 筆，涵蓋格式 all／current／max／abs／int／signed、pct、四捨五入、等級加粗與夾限、hero_level、rules、`{@id}`、傷害類型、錯誤情況。UE TooltipRenderer 要用同一份驗證。
- **測試**：
  - `scripts\tests\site_text_render_test.lua`：29 筆向量、95 項檢查。
  - `scripts\tests\site_build_test.lua`：固定讀 M0 的 12 份範例（10 位英雄、pilot_a、pilot_b），78 頁、2,285 項檢查，涵蓋：
    - 每頁每個數字與 values 一致；
    - 說明裡沒有不是佔位符產生的數字；
    - 檢查器確實抓得到亂入的數字、改過的數字、全形數字；
    - 中英文同數字；
    - content hash 穩定，數值或文字一改就變；
    - 改版說明；
    - `catalog.json` 來回讀寫後頁面完全相同。
- **結果**：
  - 一度以整個 census-v3 建置成功：33 位英雄、51 個道具，共 174 頁、169 張圖示，10 位試點英雄與 25 個試點道具都在內。
  - 之後普查 session 寫到一半的文件（B14、batch_I0）沒通過驗證，預設建置就照規則拒絕、不寫入；要先建置可以用 `--docs` 指定已完成的文件。
  - 錯誤紀錄見 errors.md E192。
- **待做**：
  - 道具 package 缺 `shop.category`：目前從原作檔案補。
  - 未收錄的零件只顯示 id。
  - 「網站＝遊戲內說明＝結算」三處比對要等 M1 的 TooltipRenderer 與 catalog。
  - M8：單位模板頁、狀態圖示、作者手冊。
- 沒有 commit；只新增 `scripts/build_site.lua`、`scripts/site/`、兩個測試、共用向量，沒有改 live 輸入。

## 2026-10-28 深夜（history-nobu 完整還原 M1 工作線 A：v3 content catalog 格式定案，進行中）

- **catalog 格式定案**：`docs/character_pipeline/schema/v3-content-model-proposal.md` §2。UE TooltipRenderer 與網站產生器照這份實作。
  - Rust 型別是 `omoba_content_model::v3::V3Block`，掛在 `AbilityDefinition.v3` 與 `MobaItemEntry.v3`。
  - JSON 是 `omoba_template_ids::V3_CATALOG_JSON`，含 content hash；匯出：`cargo run -p omoba-template-ids --example export_content_catalog -- <out.json>`。
  - 範例 JSON 與摘要放在共用筆記資料夾的 `v3-catalog-sample.json`、`v3-catalog-format.md`。
- **尚未放回 live**：在影子 `target/m1v3/` 進行中；放回時在這裡補記。
- 舊欄位的處理（description、extras、levels 都改由 v3 產生，暫時保留）：
  - `description` 是 zh_TW 模板代入所有 rank 的結果；
  - Rust handler 改讀 v3 數值名稱；host 契約鍵（`shape_radius`、`charges_max` 等）保留舊名當別名；
  - `hero_author` 會檢查 v2 數字與 v3 一致，handler 讀的每個鍵都必須存在。

## 2026-10-28 深夜（history-nobu 完整還原 M0：package schema v3.0 凍結，工作線 A）

- **schema v3.0 凍結**。規格 `docs/character_pipeline/schema/v3.md`（§12 語意細則、§13 變更紀錄）；作者指南 `v3-authoring.md`；詞彙表 `v3-vocab.md`（由 `tools/v3_vocab.lua` 產生）；content-model 提案 `v3-content-model-proposal.md`（M1／M3 用，M0 未改 Rust）。
- **驗證器**：`docs/character_pipeline/tools/package_v3.lua`（`v3_vocab.lua` 詞彙、`v3_expr.lua` 運算式文法與名稱解析），已接進 `validate_package.lua`：給 `.lua` 檔或含 `kit.lua` 的 package 目錄就走 v3；v2 package 帶 `kit.lua` 時兩者都檢查。
- **測試**：`tools\lua\lua.exe scripts\tests\package_v3_test.lua` 66 項通過（含全部 census-v3 文件）；既有 `character_package_test.lua` 10 項照樣通過。
- **v3 範例 12 份全部通過**（`docs/plans/2026-10-28-history-nobu-full-port/census-v3/`）：
  - 8 位試點 A11、A13、A21、B11、B22、C01、C06、C07；道具 `items/pilot_a.lua`（13 件）、`pilot_b.lua`（12 件）；
  - 已移植範本 C17 阿市、B01 雜賀孫市（描述現行 Rust handler 行為，數值 `note` 對照 v2 extras 鍵，給 M1／M3）。
  - 合計 77 筆：expressible 73、needs_hook 0、pending 4；hook 0（試點 v0 的 4 個 hook 全部改用資料表達）；752 個數值、575 筆 quirk（fix_candidate 19 筆待使用者決定）。
  - 仍 pending：A13W2 施法距離（要實測）、A21R 光環殘留時間（要實測）、C06R 跨英雄共用護盾變數（fix_candidate）、下忍編號槽位副作用（fix_candidate）。
- 改寫由 7 個子 agent 平行進行兩輪；第一輪回報的缺口全部補進 schema（v3.md §13），第二輪用新詞彙把 pending 從 31 筆降到 4 筆。錯誤紀錄見 errors.md E191。
- **沒有 commit**；沒有改 live 輸入（`scripts/lua_data`、Rust crate、omfue）。

## 2026-10-27（E124：每個 run 自帶 base_content；影子專案統一 stage 流程）

通用流程（取代手動 stage／複製 DLL）：

```text
一般 launch（run_moba_role_ue / run_moba_split_local / record_hero_spotlight）：
  prepare → run_artifacts.stage_base_content：最新 scripts/target/{debug,release}/base_content.dll
           複製到 <run>/artifacts/scripts/，server、runtime、game.toml 都指向它
  split client → --base-content <authority 的 run 副本>（同一局的內容相同）
  UE renderer → ue_run_snapshot.prepare(root, nil, {base_content=run 副本})：快照內 plugin 的 base_content 換成 run 副本
  preflight → bridge 對照 om_bridge.stage.json（同一組 stage 的 dll＋header）；不檢查共用 scripts/base_content.dll
  exe（E125）→ omobab／client runtime 複製到 target/run-bin/<key>/ 後從副本啟動；target/<profile> 不再被鎖
  content（E125）→ server、runtime、renderer bridge 內嵌的 OM_CONTENT_CATALOG_DATA_HASH 必須等於 authority 的 content_hash，否則啟動前就拒絕
影子專案（E116）：
  tools\lua\lua.exe scripts\stage_ue_shadow.lua --project DIR [--sync] [--build]
  然後 OM_UE_RUN_BINARIES=DIR 啟動；不要手動 cp om_bridge.dll / base_content.dll
```

- 新檔：`scripts/run_artifacts.lua`、`scripts/ue_bridge_stage.lua`、`scripts/stage_ue_shadow.lua`，以及測試 `scripts/tests/run_artifacts_test.lua`、`scripts/tests/ue_shadow_stage_test.lua`。
- 修改：`moba_role_launch`、`ue_run_snapshot`、`moba_server_build`、`moba_stage_contract`、`build_ue_moba`、`build_ue_bridge`、`run_moba_split_local`，以及對應的測試。細節見 errors.md E124。
- live omfue 還沒有 stage record，所以仍沿用舊規則（要等於最新 bridge build）。目前 live plugin 的 bridge 比共用 build 舊，下次 `build_ue_moba` 之後就會改用 record 規則。

## 2026-10-26（J1 通過、H03～H06 著陸、盲測 I1／I2、Shipping 打包）

```text
P1 15c／15d ✓（session-ward，2026-10-27）：
  - 15c：fire_dash（dash_duration）與 quake_axe 跳躍（共用速度）改為 forced_motion Mode::Dash 連續位移；瞬移 commit 已移除。
  - 15d：omoba-core 的 examples 已修正，--all-targets 可以全部編譯。
  - 驗證：omoba-core --all-targets 通過；base_content 全量測試另行回報。
  - 實機：p15c-murakami-date PASS 8/8，mismatch 0。
  - package rust/ 副本已同步（murakami No2_quake_axe、b29_test_support）；registry 重新產生（dash_to_point、leap 兩列）。
  - 15b（重新產生 content，讓 dash_speed 3000 生效）需要 live build_ue_moba，等使用者關掉 editor 再做。
P1 #12～#15 ✓（session-ward，2026-10-27）：
  - #12 tether、#13 隱形＋無碰撞：程式中已實作。#13 補了一個 Rust 測試：攻擊後仍隱形，偵測等級足夠才看得到。
  - #14 新增 omoba-core blink_landing.rs（point_walkable，落點由 host 決定合法位置），asai b08_flash_cut 已改用。
  - #15 新增 forced_motion Mode::Dash（連續衝刺），date b04_flame_trail_dash 已改用；package speed 3000 要等下一次 hero_author build 才生效。
  - capability-registry：由 candidate-requirements.lua 重新產生，更新 dash_to_point、blink_to_target、ally_area_query 三列。
  - package rust/ 副本已同步：asai No2_flash_cut 與 b08_test_support、date No5_flame_trail_dash 與 h02_test_support。
  - 全量 Rust：omoba-core lib／tests 1185＋3、base_content 541、omb-script-abi 15、hero_author 13，全數通過。
    另外發現 omoba-core examples 編不過（WaveBReadView 缺 brush_regions），與本次修改無關，見 next-month。
  - 建置：手動建置 release omobab、client runtime、base_content、bridge（live UBT 未建置），stage-dll 後複製到影子專案。
  - 實機（quick map，lane_v0，影子專案加 OM_UE_RUN_BINARIES，離屏，≤10 分鐘）：
    - p1b-asai-date-2：PASS，flash_cut 6 次、flame_trail_dash 24 次，mismatch 0。
    - p1b-oichi-inahime-2：PASS 9/9，light_chain 8 次、shadow_meld 6 次，mismatch 0。
P1 #8～#10 ✓（session-ward，2026-10-27）：
  - 三項能力在程式中都已實作，只是 next-month 沒有更新，所以這次是驗證之後標成完成：
    - #10 ally_area_restore：生命＋法力。
    - #9 cast_cooldown_refund／cooldown_refund.rs。
    - #8 build.rs 產生的 hero_unit_registry。
  - Rust 測試：omoba-core ally_area 2、cooldown_refund 2、hero_unit 1；base_content A34 8、C17 10、B08 11，全數通過。
  - 實機（quick map，lane_v0，影子建置加 OM_UE_RUN_BINARIES，離屏，≤10 分鐘）：
    - p1-asai-murakami-2：PASS；b08_endless_fang 是 16 級大招，10 分鐘內到不了，判 NOT_REACHABLE。
    - p1-oichi-omatsu-2：oichi 五招與 omatsu rapid_cooling 都 PASS，mismatch 0。唯一失敗是 omatsu 的 a34_frost_bolt：autopilot 整局只嘗試施放一次，與能力本身無關。重跑 p1-oichi-omatsu-3：比賽自然結束，PASS 9/9（含 frost_bolt），mismatch 0。
  - capability-registry 的 ally_area_query 備註已更新（法力回復已支援）。
技能特效 doing（session-ward，使用者原話：「參考 <repo>\ref\vfx_mcp 來製作角色的技能特效」）：
  資產端 BLOCKED（E101）：
    - omfue 的 UECP 外掛沒有啟用授權，每次開 editor 只能寫入 6 次，需要使用者啟用。
    - ref/vfx_mcp/Tools/uecp.py 已補上 2.x 相容層：port 9877、扁平工具、create_asset／ParticleMaterial、唯讀 handshake。
    - 21:42 外掛被換成 1.7.3（不是本 session 換的），build_ue_moba 的 ensure_bpgu_animation_import 讀不到舊路徑，已詢問主 session。
  執行期已著陸，尚未編譯：
    - package presentation.lua 每招新增選填的 `vfx = { cast, area, impact, aura, aura_buff, area_reference_radius, none }`。
    - 流程：package_v2 驗證 → hero_author 寫入 ue.vfx → codegen 產出 OmAbilityVfxCatalog（每個 package 技能各一列）
      → OmGeneratedModule 安裝到 OmAbilityVfx registry。
    - AOmUnitActor 播放規則：
      - cast 掛在施放者身上；area 放在 cue 目標點，依 AoeRadius 縮放；impact 由非施放 cue 觸發；aura 隨 buff 生滅。
      - 每個 cue 只播一次，隱藏時不播。Blueprint 的 ability slot 優先；有圖層時取代 native 佔位效果。
    - 測試：Om.Runtime.AbilityVfxLayers、Om.Content.AbilityVfxCoverage（未綁定的技能會以 content gap 警告列出）。
    - om_codegen 89/89（含新測試），hero_author 13/13，8 個 package 驗證全過。
  規格與素材（不需要 UECP 的部分）：
    - omfue/VFXSpecs/<hero>/NS_AI_<ability>_<Layer>.json 共 63 份，涵蓋 34 招；b04_flame_swiftness、a02_wind_drift 兩招宣告為無視覺效果。
    - 招式與圖層的綁定表在 VFXSpecs/bindings.draft.json；資產建好之後才寫入各英雄的 presentation.lua。
    - Grok 原圖 9 張在 VFXSpecs/_shared/source（flash／ring／glint／smoke／slash／rune／flame／shard／wisp），由 113 份 per-spec 貼圖共用，都已檢查過。
    - 商店的兩項收尾已經交給商店改版的子 agent。
J5 perf ✓ split43-perf-after（build-37，quick map，training＋saika，--autopilot lane_v0，比賽自然結束）：tick 平均 13.21→6.18 ms、p99 35.37→12.41、tick rate 55.1→61.3 Hz、
  hitch 6/488→0/527、hero_command 16.8→4.50 ms，PASS。split42 漏了 autopilot，作廢（E078）。剩下的熱點：dispatcher 48%、team_projection 26%。
rejoin（J1 延伸）✓ split44-rejoin（build-38，含 E077，wan-80-20-loss1 seed 7，team 2 在 +120s 斷線 45s，--autopilot lane_v0）：check_netem_outage 8/8 PASS。link lost 1 次 → rejoin 1 次後串流持續，mismatch 0、terminated 0；proxy 的 nat_flows 中，舊 endpoint 在 194.1s／204.1s 被回收。split41 ✗（E077）為修正前紀錄。

## 2026-10-26 23:30 停電前暫停（使用者指示，所有活動已停止）
接續時的狀態：
- 商店改版（LoL 參考圖：建議／全部道具／道具組合分頁、分類圖示、初始／基礎／史詩／傳說分組、合成樹、佇列、出售與復原）：子 agent 在 23:30 中途被停止，OmCommandBarWidget.cpp 等檔案可能停在改到一半的狀態。接續前先跑 build_ue_moba --build-only；不能編譯就檢查 git diff 並收尾。log 在 target/mvp-a3/shop-v3-*。
- 載入畫面（10 張英雄卡、直式立繪、玩家名、召喚師技能、進度、版本）：子 agent 也在中途被停止，log 在 target/mvp-a3/loading-*。直式立繪的生成進度未知。
- 技能特效：VFX runtime 已編譯（nullrhi 全量 Om. 302/302）；8 位英雄的 VFXSpecs 草稿（63 份）與 9 張 Grok 原圖已完成。特效資產等使用者啟用 UECP 授權（BpGeneratorUltimate_1.7.3 的 BuildId 與 <UE_ROOT> 不同，需要重新編譯或換回 2.0.6）。RHI 有 10 項失敗，因為使用者的編輯器蓋住了測試視窗，需要重跑。
- spotlight 錄影：OmSpotlight 已編譯，測試通過；saika 樣板還沒錄（等編輯器關閉後先 build 再 --no-build 錄）。ffmpeg 在 target/tools/ffmpeg。
- 建置規則：一律用 build_ue_moba（有 E106 的 repo 建置鎖）；外掛依 .uplugin 尋找（E104）。
- 停電前 crontab 的 5／10 分鐘例行檢查已取消；接續時再重建。

補師存活 ✓（source-index，E098）：oichi 在 regress-50 死 11 次，修正後最終版三局依序 7／5／3 次，support-survival-6 為 3／1 次，8.2 分鐘自然結束，PASS 11/11，0 mismatch。主要修正：受重擊後 3 秒內持續撤退，撤退中只允許 ally／self 卡；需要撤退時放棄 channel／tether；lane 判定改用 route polyline 投影；後退沿 route 退 450；點不到攻擊目標就放棄，不再 attack-move 走進敵方兵線。風險：quick map 比賽長度變成 5～10 分鐘，偶爾會撞到 600 秒 time box（會判 INCONCLUSIVE，不會誤判 PASS），已列入 next-month。
小地圖方位 ✓（使用者回報「點右下會移動到左上」，子 agent，E097）：小地圖原本把 +X 畫成右、+Y 畫成上，但主攝影機（yaw 0）的螢幕上方是 +X、右方是 +Y，兩者差一個轉置，所以左上和右下互換，繪圖與點擊都錯。修正後每 tick 從主攝影機的實際投影推導「螢幕右／上」在世界中的方向，繪圖、點擊、ping、地面施法與 autopilot minimap_move 共用同一個轉換。新增 Om.Runtime.MinimapCameraOrientation（yaw 0／90／37），全量 Om. 292/292。實機 minimap-orient-1 截圖確認：英雄在地圖右緣時，小地圖視野框也在右緣。
回歸 ✓ build-50（E090～E096 之後）：三組英雄都 PASS、0 mismatch，加上 quick-xp-1 的 inahime 對 asai，8 位 authored 英雄全部通過。saika 對 date（死亡 4／0，12／13 級）、oichi 對 omatsu（11／4，12／16 級）、murakami 對 tamako（4／1，11／14 級）。oichi 的死亡次數明顯偏高，交給 source-index 查補師型英雄的生存規則。
quick map 英雄經驗值倍率 ✓（source-index，E096）：地圖新增可選的 hero_xp_scale（整數 permille，三個 config 入口都已接通，replica 等級沿用 CommittedProgression），quick map 設為 2.5。quick-xp-1（build-50，inahime 對 asai）在 7.5 分鐘自然結束，兩人分別到 11／14 級，R 都有施放，check_hero_live_acceptance PASS（9 PASS＋1 NOT_REACHABLE），0 mismatch。
E095 ✓（omfx-decouple）：有 cast_time 的技能在 replica 被誤判為「windup 期間移動」而取消，因為 origin 取的是 tick 中途的預測位置。修正後改用「開始那個 tick 結束時的已提交位置」，只錨定一次。split59（build-49，inahime 對 asai）0 mismatch，死亡 2／1；但比賽在英雄 6 級前結束，兩個 R 為 INCONCLUSIVE，已交給 source-index 為 quick map 加上 hero_xp_scale。
autopilot 打法強化 ✓（source-index，E094，next-month #21）：同 quick map、同英雄，人類席死亡 19 → 5（-74%），比賽都自然結束、0 mismatch。修正內容：安全回城與重試、修掉地圖邊緣的 recentre 迴圈、跟著兵線走、依威脅調整撤退門檻、不進塔／不打吃虧的換血、撤退中不施法。consistent build-48 已納入。after-9 出現的 b08_fang_slash 冷卻 replica mismatch 交給 omfx-decouple 處理。
打包 ✓ package-dev-5（build-47）＋split-dev-5-smoke（打包版，oichi 對 murakami）：自然結束，0 mismatch；打包版截圖可見頭像、技能圖示與共用人形英雄（8:47、8 級）。
共用人形 fallback ✓（ward，E093）：沒有正式模型的英雄不再顯示灰色方塊，改由 templates/moba_shared_hero_fallback.lua 依 id 穩定分配 4 套訓練 rig 之一（含 idle／move／attack／cast／hit／death 動畫，auto forward 對齊）；在 Editor 指定 NativeMeshAsset 會完全覆蓋。roster 測試仍以 content gap 列出這 6 位，表示還沒有正式美術。全量 Om. 289/289（RHI／-nullrhi），實機 fallback-humanoid-1（oichi 對 tamako）截圖確認是人形，facing_probe 的 yaw 和移動方向一致。
英雄頭像 ✓（子 agent 用 Grok Build CLI 生成，E092）：原本 9 位英雄（3 位訓練英雄、6 位 authored、2 位盲測中的 8 位加 frost_mage／channeler／grappler）使用共用的 placeholder 頭像，現在都是原創 1254 PNG；真實 catalog 的 placeholder 頭像為 0（coverage 測試強制檢查）。實機 split58-portraits（p1 oichi）截圖確認頭像與 Q／W／E／R／X 圖示都有顯示；英雄模型仍是 fallback 方塊（next-month #20，要在 Editor 指定）。開局第 53 秒的截圖還在 Preparing Textures／Shaders，這是新匯入資產在 editor 第一次執行時的編譯，第 57 秒已完成。
技能圖示 ✓（子 agent 用 Grok Build CLI 生成，E091）：原本有 44 個英雄技能沒有 HUD 圖示（b01／b04 改名後沒對應到、新英雄沒有圖、部分 lumen 技能沒有圖），現在每個技能都有一張原創 1254 PNG，匯入為 /Game/Omoba/UI/Abilities；HUD 同步遇到缺圖的英雄技能會補上備用圖並印出 WARNING。實機 split57-icons（p6 date_masamune）截圖確認 Q／W／E／R 圖示都有顯示。
盲測實機 ✓ split56（build-46，含 E090：range 0 的跳躍技能公布 clamp_range 作為可達距離，autopilot 觸及距離為跳躍距離＋範圍半徑）：murakami 4/4、tamako 4/4，0 mismatch；quake_axe server cast ok 共 20 行（split54 為 12 行）。next-month #15a 完成。
G2 重開一局 ✓ rematch-1（ward，quick map，11:42:58–11:51:54）：check_managed_rematch.lua 26/26 PASS。round-1 自然結束 → 兩位 autopilot 各點一次結算面板的「準備下一局」（ready_next_match 被接受）→ round-2 重新選角，server／runtime／UE 都是新程序，move 接受 49／40、cast 接受 6／8 → 180 秒 time box 依預定結束。入口指令與 E089 見 errors.md。→ G2 完成。
G2 1 人類席＋9 bot ✓ split55-single（build-45，新 recipe scripts/lua_data/moba_single_player_quick.lua，p1 oichi，autopilot）：拓撲為 1 個 client＋dedicated authority，約 4.5 分鐘自然結束（隊伍 1 勝），有結算截圖，0 mismatch、0 terminated。oichi 4/5（R 在 6 級才學、比賽隨即結束，沒有施放；split49 已驗證 5/5）。「重開一局」交給 ward 處理（autopilot 的 ready_next_match 加上 managed session 兩輪判定）。
J3／J6 打包 ✓ package-dev-4（build-44，Development，50 個檔案）＋冒煙局 split-dev-4-smoke-2（打包版 OmGame.exe、quick map、autopilot）：約 4.5 分鐘自然結束、0 mismatch。E081 補充：match_finished 的 hero_level 改成記錄整局最高等級（陣亡時 HUD 顯示 0），build-45 已編入，AutoPilot UE 測試 3/3。
盲測實機 split54（build-44，含 E088：package 宣告的 targeting shape 公布到 HUD 卡片）：0 mismatch，比賽 7:01 自然結束；quake_axe 施放 6 次（split53 只有 2 次，E088 生效）。tamako 的 R 在 tick 21371 被接受，但她在前搖中（tick 21389）被超級兵擊殺，所以沒有 cast ok → 判定 FAIL；這是正常的戰鬥結果，不是缺陷。I1／I2 仍以 split53 的 8/8 為準。
盲測實機 ✓ split53（build-43，含 E087：filtered replica 套用 tick 結束的 CommittedEquipmentStats 必須在 tick 內 HP 之後）：murakami_yoshikiyo 4/4、tamako 4/4，0 mismatch、0 terminated，比賽在 7:03 自然結束（英雄 7 級）→ I1／I2 實機通過，G5 完成。E087 是用 E086 的重播紀錄離線重現 split52 後找到的。quake_axe 這局有施放（4 次），但它沒有公布 area radius，觸及距離仍是 100；公布 targeting shape 的通用修正交給 ward。
盲測實機 ✗ split52（build-42，含 E085 tamako R、E086 可重播輸入紀錄）：team 1 在 tick 12600／12720 出現 hero PROPERTY mismatch，rebase 後仍不一致，在 tick 12839 以 observer-mismatch-after-rebase 終止比賽（終止流程正常）。tamako R 已實際施放（E085 生效）。server/accepted-inputs.jsonl 已產生，交給 source-index 離線重播定位。
英雄實機 split51-heroes（build-41，含 E083 召喚物 CommittedAttack fact）：0 mismatch、0 terminated，E083 實機驗證通過。比賽 6:04 結束：saika 3/3 + R INCONCLUSIVE_RUN_SHORT（只到 5 級）；date 3/4，R 在比賽最後才學會，來不及施放 → 判 FAIL。H01／H02 合併證據：split50 兩位的 R 都已施放（各 4 次），split51 證明修正後 parity 為 0 → H01／H02 實機通過。
英雄實機 split50-heroes（build-40）：saika_magoichi 4/4、date_masamune 4/4（H02 在 E037 修正後首次實機），比賽自然結束；但 tick 9000 出現 1 次 summon ATTACK observer mismatch（雜賀眾的 asd_count 973 vs 188，team 1，rebase 修回）→ 判定 FAIL，交給 omfx-decouple 查 disclosure 時 asd_count 的 parity。
英雄實機 ✓ split49-heroes（build-40）：oichi 5/5（aurora_guard 在 split38 未施放，這局已施放）、omatsu 4/4，跑滿 600 秒，0 mismatch → H03／H04 實機通過。
盲測實機 split48-blind（build-40，含 E081 判定工具、E082 range-0 範圍技能觸及距離）：murakami_yoshikiyo 4/4、tamako 4/4，但 tick 36000／36120 出現 4 次 hero PROPERTY observer mismatch（rebase 修回，沒有 terminated）→ 判定 FAIL，交給 source-index 查兩位盲測英雄的 handler 在 replica 端的 parity。split47 太早結束（3:11），已改判為 INCONCLUSIVE（E081）。
英雄實機 ✓ split46-heroes（build-39，含 E080 autopilot 升級／unit 目標修正與 relearn 修正）：inahime 4/4、asai_nagamasa 4/4 + 1 NOT_REACHABLE（b08_endless_fang 要 16 級自動學會），mismatch 0、terminated 0，比賽自然結束 → H05／H06 實機通過。
英雄實機 ✗ split45-heroes（build-38，quick map，p1 inahime 對 p6 asai，autopilot，比賽自然結束，mismatch 0）：inahime 3/4（被動 E 沒學）；
  asai 1/4 + 1 NOT_REACHABLE（W flash_cut 學了沒施放、R 約 8 分鐘才學且沒施放、被動 E 沒學）。原因看起來是 autopilot 的升級與 unit 目標施放規則（交給 source-index 查），修完後重跑 H05/H06，再跑 I1/I2、H03 局。

J1 ✓ split35-outage（build-34）：check_netem_outage 11/11 PASS，mismatch 0、terminated 0；10s 斷線 stalled→recovered，40s 斷線 p6 link lost。
H03～H06（阿松、阿市、稻姬、淺井長政）：source-index 著陸了通用能力（cooldown refund、英雄隱形、no unit collision、tether、
  ally_area_restore、英雄 UnitScript 註冊）；第 5 技能欄（ward，CABI 38，X 鍵）與 auto_learn；6 個 kit 都已 hero_author build。
  base_content 英雄測試 47 passed，release parity soak 4/4。autopilot 補上 ally／toggle 的施放規則（source-index）。
  逐招判定工具 scripts/check_hero_live_acceptance.lua；split36（p1 oichi、p6 omatsu）進行中。
UE 測試全量 `Om.`：286/286 Success，`-d3d12 -NoSound`（ue-tests-39-rhi.log）與 `-nullrhi`（ue-tests-38.log）兩種模式都通過（E079）；需要 RHI 的段落在 headless 下以 warning 跳過，缺少 harness 的 7 個測試以 warning 跳過，content gap 以 warning 回報。
盲測（G5，由無上下文的 agent 只依 hero-authoring-guide 與 source-data 製作，不改共用引擎）：
  I1 C15 tamako：Q、E 有 Rust handler 並通過；W（ground_area_line）、R（retarget_on_death 等）標為 needs_framework。
  I2 B29 murakami_yoshikiyo：Q、W、R 有 Rust handler，17 tests 與 7200 tick soak 通過；E（ally_area_buff_query）標為 needs_framework。
  兩位都有自訂 Rust handler，缺口都如實回報 → G5 條件成立；guide 回饋共 18 條 → 交給 source-index 修正。
  2026-10-26：I1/I2 引擎批次著陸後，正式 `hero_author build --execute` 兩者都 OK（registry、ids、build_ue、verify_staged、compiled_contract）。途中修了 E075（孤兒佔位頭像）和 E076（stuck recover 的 UE 編譯錯誤）。
Shipping：package-shipping-4 ✓（28 個檔案、713MB、沒有 pdb；E065 測試開關在 Shipping 下關閉）；2 分鐘冒煙排在 split36 之後。
F3／F4 美術槽位與 unreal-art-guide.md（ward）；月末文件草稿：release-notes、next-month、player-guide、hero-authoring-guide。
使用者新需求：滑鼠預設鎖在視窗內、單按 Ctrl 切換（ward）；道具圖示用 grok 生成（子 agent 進行中）。
```

## 2026-10-25（J1 斷線實機 split33；第 5 技能欄；著陸覆蓋事故）

```text
split33（build-32，quick map，wan-80-20-loss1 seed 7，斷線 1:90:10、1:240:10、2:420:40）check_netem_outage：10／11 PASS。
  兩段 10s 斷線都 stalled→recovered（實際恢復花了 14.5s／11.25s，KCP 退避）；40s 斷線判定 p6 link lost 一次、server KCP link lost ✓、
  沒有 terminated。FAIL：1 次 mismatch（tick 6000，team 2，召喚物 gunner 的 ATTACK 揭露，發生在 team 1 恢復的那一刻，
  伴隨 retargeted late input）→ 交給 omfx-decouple。
UE STALLED 顯示「連線中斷，等待恢復」並暫停輸入：被 ward 的 23:07 著陸覆蓋（E062），已補回，等下次建置驗證 MatchTerminationRefusesInput。
第 5 技能欄 extra_action_slot（ward，CABI 38，按鍵 X）與 auto_learn 已著陸；UE 新測試等下次建置。
規則：禁止依程序映像名稱 taskkill（兩次事故）；著陸必須以 3-way merge 進行（E062）。
```

## 2026-10-25（使用者指示：測試局 ≤10 分鐘、塔要推得掉、小兵面向）

```text
測試局：run_moba_split_local 新增 --max-seconds；實機測試一律帶 --max-seconds 600。
quick 測試地圖 three_lane_quick_training（配方 moba_two_player_quick.lua）：小兵與 super 傷害 ×3；
  地圖可設定 tower_hp／base_hp（E055：三個 config 建立點都要接）。目前數值：塔 400、兵營 300、主堡塔 250、主堡 400，
  兵營與主堡塔的重生時間為 600 秒。
split26／27／28（10 分鐘）：塔分別倒 8／11／11 座，但都沒推到主堡。瓶頸是三層塔使得對等的雙方互相抵消，不是塔的血量
  → quick 地圖改為每路只保留最外層一座塔（tower_layers={2200}）。
split29（build-31）✓：7:00 時 phase=finished、finished_tick=25225、winner_side=0（team 1）；整場 mismatch 0、terminated 0；
  p1／p6 都記錄 match_finished，結算面板顯示「敗北 · 勝方：隊伍 1」與離開對局按鈕（p6 雜賀孫市 6 級）。
  實機測試的基準：quick 地圖＋--max-seconds 600，可以在 10 分鐘內驗到推塔、基地、結束與結算這一整段流程。
split30（p1 training_channeler）：約 10 分鐘內 team 2 的兵營、主堡塔、主堡依序倒下而自然結束；run_moba_split_local 在每個 renderer
  都記錄 match_finished 後 15 秒自動收局 ✓；引導 completed 5、recall 1、cancelled 0；mismatch 0。
J1（部分）✓ split31：--netem wan-80-20-loss1 --netem-seed 7（雙隊各自經 proxy），約 3.6 分鐘時 team 2 獲勝自然結束；
  mismatch 0、terminated 0、late input 0。待補：斷線恢復情境（schedule J1 的斷線部分）、proxy 收掉前輸出掉包統計。
連續 4 局（split27／28／30／31）0 desync。
J4（部分）：launcher 新增 --resolution WxH（預設 1280x720，範圍 640x480～7680x4320）。split32 要求 1920x1080，對局在約 5 分鐘
  時 team 2 獲勝自然結束，mismatch 0；HUD（command bar 置中、小地圖右下、隊友卡左上）沒有裁切或重疊。
  autopilot 截圖實際只有 1423x889：可能是 OS DPI 縮放，或視窗被限制在螢幕工作區內，不影響排版。
  OS 100%／150% DPI 屬於系統設定（不得自行修改）→ 留給使用者手動切換後驗收。連續 5 局 0 desync。
```

```text
H03～H06 能力缺口分派：冷卻調整 API、英雄隱形 → source-index；第 5 技能欄 extra_action_slot（G-3）→ ward-canonical。
split27：E056 修正後整場 mismatch 0、terminated 0、late input 0（第一場跑滿 10 分鐘都沒有 desync 的對局）。
小兵面向（E057，ward）：權威端 NPC 沒有 Facing → 改用 face_toward（位移或攻擊方向），出生時也帶 Facing。
  Om.Generated.EveryUnitClassFacesActorForward ✓；split28 的 creep_facing_probe 中，move、actor、visible 三個 yaw 完全一致 ✓。
```

## 2026-10-25（J6：打包版從獨立目錄實機對戰 ✓）

```text
launcher 新增 --packaged-game <archive|OmGame.exe>（moba_role_launch／run_moba_split_local），會拿掉 uproject 與 -game，並不做 shader 預熱。
package-dev-2：能連線並開打，但地面、英雄模型、道具圖示都沒被 cook（E054）→ DirectoriesToAlwaysCook 加入 /Game/Omoba、/Game/OmGenerated，
  並新增 scripts/tests/ue_cook_coverage_test.lua。
package-dev-3（ucas 155→261MB）：split23 用兩個打包版 OmGame.exe 對 dedicated server，草地與英雄模型都正常，autopilot 指令被接受；
  剩下的載入失敗只有 profiler DLL 和引擎的 UnlitText（名牌照常顯示）。
```

## 2026-10-25（split20／21：引導 parity ✓、終止面板 ✓、野怪觸發的 attack 揭露 desync 是目前主要阻擋）

```text
split20（build-24）：引導 start／pulse 在權威端與 replica 都有執行（E053 ✓）；tick 27120／27240 同一個 entity 連續兩次 DISCLOSED_ATTACK 不一致 → terminated（第 7 分鐘）。
split21（build-25）：9 個 Editor 測試全部 Success；終止面板實機正常顯示（「比賽已終止：伺服器偵測到狀態不同步」＋離開對局，單位仍在畫面上）。
  tick 30000 兩隊同時出現 DISCLOSED_ATTACK 不一致 → terminated（第 8.3 分鐘）。
  規律：attack／hero 揭露的 mismatch 前 1～2 秒都有野怪被擊殺（blue_wolves、blue_raptors、north_guardian、jungle_wolf_small），5／5 吻合 → 交給 omfx-decouple，為最高優先。
autopilot：引導中不送新指令（低血量只放行 bRetreat 撤退或回城）、施法間隔 0.8 秒、殘血遇到 3 隻以上敵方小兵會撤退（下一次建置生效）。
```

## 2026-10-25（split19：M1 對局自然結束 ✓）

```text
split19（build-23；p1 預設英雄、p6 saika_magoichi；B+C+C、2 個 UE、8 個 bot）：36:15 時 phase=finished，finished_tick=130508，
  winner_side=1（team 2）。
  過程：side 0 的 9 座塔全倒 → 兵營 ×2（一座被雜賀眾打倒）→ 主堡塔（19:10，雜賀孫市與 lane_caster）→ 主堡。
  p1 看到結算面板：「敗北 · 對戰結束 · 勝方：隊伍 2」、K/D/A 3/44/0，有「離開對局」按鈕
  （截圖 target/mvp-a3/split19/p1/autopilot-p1-shot-037-result.png）；autopilot 記錄 match_finished。
  E052 實機驗證：late InputSubmit 0 筆（split18 是 159），10054 次數為 0，查詢正常。
  mismatch：tick 10800 一次（DISCLOSED_FACING）、tick 128280 兩隊各一次（0x464f4702，剛好在主堡塔倒下後），都已 rebase 恢復，沒有終止。
  後續：autopilot p1 死了 44 次，撤退判斷太弱；match_status 新增 base_structures／base_unlocked_by_side（已編譯，下次建置後生效）。
```

## 2026-10-25（split14–16：W/E/R 送錯欄位、引導 desync、比賽終止 UI）

```text
split14/15（training_channeler）：W/E/R 一律送錯欄位（R→2、W→0），根因是舊 TD 藍圖的輪詢輸入圖（E051）
  → 新增 OmOwnedInput::FOwnerDispatchScope 防護；split16 實機已看到 OM_CAST slot=3，藍圖的施法被拒。
autopilot：技能先各學一級再加深；沒有英雄目標且法力至少 70% 時對小兵施法（E049）。
Editor 測試（build-21）：AutoPilot×2、NativeHeroPresentation、RejectReasonText、ActionFeedbackCorrelation、
  MatchTerminationRefusesInput、NativeMatchResult 都是 Success；MatchTerminationText 因大小寫規則不一致而失敗，已交給 ward。
split16（p1 training_channeler、p6 saika_magoichi）：lumen_tremor 的 pulse 造成 DISCLOSED_HERO（0x464f4705）mismatch，
  tick 3720 rebase、6480 terminated。AbilityChannel 只在一個 world 執行 → 交給 ward 修正 replica 端的 channel parity。
  終止流程實機生效（session_terminated），但截圖只拍到「連線失敗」沒拍到面板 → 已交給 ward。
  雜賀孫市：b01_sniper_mode 已學習並施放。
split17（p6 saika，沒有引導技）：前 9.3 分鐘沒有 mismatch，tick 33600 出現一次 DISCLOSED_ATTACK（0x464f4706），由 rebase 恢復 → 交給 omfx-decouple。
  雜賀孫市的 Q／W（召喚雜賀眾）／R 實機都有施放，E 是被動技能，依規則略過。
split18（build-22）面向結論 ✓：female_peasant 的 head_rise 11614cm、head_spread 1736cm、pitch／roll 都是 0 → 模型直立。
  俯視鏡頭（pitch -90）下，畫面上最長的是張開的雙臂，雙臂和面向垂直；修正前面向偏 90°，雙臂沿著畫面上下，看起來才像站著。
  visible_front 等於 move（90.3 對 94.8、44.9 對 43.9）。
  saika 的骨架沒有 toe／ball → 新增臉部骨頭（Jaw 等）作為第二順位的正面依據（Jaw 在 +Y、Cape 在 -Y），推算結果和現有的 yaw -90 一致。
```

## 2026-10-25（split12：塔開始受傷；角色面向通用修正；lane 對應修正）

```text
split12：預設英雄，帶 split11 之後的所有修正。11 波時塔數 9:9，lane 2 第 0 層塔兩邊都受傷（848／1094），對局有在推進；
  為了套用下列修正而主動停止。
  lane 事件：assigned=top、match=first → route id 是 route_<i>（照 authored lanes 順序），不是 lane 名稱。
  修正：launcher 用 M.authored_lane_index 從 templates/moba_maps.lua 算出索引，再傳 -om-autopilot-lane-index。
角色面向（E040）：female_peasant 腳尖朝 -Y → 新增 AOmAnimatedUnitActor::ComputeSkeletalForwardYaw（reference pose、toe／ball），
  bAutoAlignMeshForward 預設 true；只有 Unreal 端明確寫了 yaw 才關閉。codegen 測試 86/86 通過，Editor 測試已改成驗證對齊結果。
  驗證方式：split13 的 facing_probe 中，visible_front_world_yaw_deg 應等於 move_yaw_deg，並搭配 1200cm 特寫截圖。
launcher：shader warmup 改由 plan.shader_warmup 控制（E039），test_moba_role_launch 10/10 通過。
split13（build-18 stable；desync 修正、G-2 channel、ability_channel 進度條都已納入）：
  lane：match=authored-index，route 0（top）✓。
  面向 ✓（數值）：skeleton_forward=-90 → mesh_relative=+90；visible_front 90.1 對 move 94.0、-172.9 對 178.7。
  特寫截圖拍不到英雄：FocusOwnedHero 只定位一次，英雄在 1.2 秒內走出 1200cm 畫面。已改成每個 tick 追蹤 actor，
  並新增 facing_frame（camera_to_hero_cm）；下一次建置時生效。
  對局：77 波／38 分鐘時塔數 4:3（有推進，但主堡始終滿血）；42.5 分鐘（tick 152999）出現 observer-mismatch-after-rebase → 已停止。
  前 42 分鐘沒有 desync，可見 E037 修正有效，這次是另一條罕見路徑。已交給 omfx-decouple：補 mismatch 元件診斷、
  用 parity 框架重現（道具主動技、lumen_mend、死亡後傷害）、終止時明確通知 client（client 原本卡在 153003 且沒有任何提示）。
  autopilot（p1，42.5 分鐘）：submit 1193、no_effect 12、not_submitted 10、死亡 23；projection_failed 165，原因待查。
```

## 2026-10-25（split10／split11：autopilot 打法改善；對局在基地前停滯）

```text
split10（預設英雄）：沒有 desync；死亡判斷生效；facing_probe：actor／mesh yaw 和移動方向一致（90.1 對 94.0、-175.5 對 178.7），
  mesh 相對 yaw 為 0；模型 female_peasant 沒有 toe 骨頭，骨架判斷尚未得出結論（已改成列出骨頭名稱並以 1200cm 特寫）。
split11（撤退、被動略過、推塔需小兵陪同）：7.4 分鐘時死亡次數由 8/6 降到 4/1；42 分鐘塔數 4：2，主堡始終滿血 1600 → 停滯，停止。
  根因假設：配方把 player 1、6 都指派到上路，但 autopilot 一律走中路 → 上路無人推進、中路兩人。
  修正：launcher 傳 -om-autopilot-lane=<plan lane>，autopilot 依指派分路選 route（trace 的 lane 事件）。
其他 autopilot 修正（待 split12 驗證）：商店依當下狀態選擇要買的物品和要賣的格子；點擊時略過停用或被裁切的按鈕，並捲動清單；
  購買和賣出之間等收據；ping 改為本機溝通操作。
H02 desync 根因（source-index 找到）：dispatch.rs 只在有 MobaMatch 時執行施法前搖；filtered replica 沒有 MobaMatch → cast_time > 0 的技能
  在 replica 端立即施放（saika_reinforcements 也會中）。omfx-decouple 修正中；source-index 會補上所有前搖技能的通用回歸測試。
```

## 2026-10-25（H02 安裝；split8／split9 的發現）

```text
H02 伊達政宗：hero_author build --execute → exit 0（registry、ids、build_ue、verify_staged、compiled_contract）。
  實機（split9）：伊達政宗可以進場，Q b04_flame_trail_dash 被權威端接受並結算（AbilityCast ok）。
  **但施放後的下一個 tick，server 回報 observer-mismatch-after-rebase，secure match 被終止**（split9 server log 第 4185～4204 行）。
  → 已交給 omfx-decouple 當最高優先：deterministic 重現測試 + 通用修正（腳本產生的投射物和位移，在權威端與 replica 必須一致）。
  → 產品問題：match 被終止後，client 沒有明確的錯誤或結束畫面，畫面只是靜止（待補）。
split8：renderer 在 120 秒時自己退出 → E034（-om-...-seconds= 撞到引擎的 SECONDS=），已修並加上保護。
  截圖顯示整個世界是線框 → E035（F1～F5 撞到 UE 開發版的 debug 檢視鍵，真人玩家也會遇到），已在 DefaultInput.ini 清除。
  B3：商店購買成功（截圖可見「購買：成功」）；賣出按鈕在清單下方 → autopilot 改成會捲動清單。
match_status（MCP）實機可用：主堡血量、每位英雄的 KDA、血量、位置與重生。
角色面向：截圖距離太遠看不出來 → autopilot 新增 facing_probe（記下移動方向、權威 facing、actor／mesh yaw，並拍特寫），在 split10 驗證。
```

## 2026-10-25（A5 accepted：第一次 Windows 打包）

```text
命令：tools\lua\lua.exe scripts\package_ue_moba.lua --ue-root <UE_ROOT> --output target/ue-package/a5-first → exit 0
結果：BuildCookRun Development／Win64，cook 時 0 error、4 warning；archive 3.3 GB、50 個檔案。
  必要角色都在：Windows/OmGame.exe、om/Plugins/OmRuntime/Binaries/Win64/om_bridge.dll、base_content.dll、
  om/Content/Paks/om-Windows.pak。target/ue-package/a5-first/package-report.json 記錄了每個檔案的 SHA-256。
第一次打包要編譯整個 Game target（1446 個 action），和對局同時跑時明顯變慢。
尚未驗證：從乾淨目錄啟動並進入對局（J6）；Shipping 設定（autopilot 不能被編進去）。
```

## 2026-10-25（split7：58 分鐘沒有自然結束；MCP 狀態工具；5 分鐘例行檢查）

```text
split7（2 個 autopilot＋8 Bot）在 58 分鐘時由主 session 停止，沒有自然結束：
  team 1 已推進敵方基地，team 2 只剩基地前兩座塔、兵營與主堡；team 1 自己掉了 3 座外塔。
  對照：全 Bot 的 headless 100 局都會自然結束（finish_tick 27202～84070，約 7.5～23 分鐘）。
  判斷：G2 的風險在 autopilot 打得比 Bot 弱，不是規則有死局。已知成因：
    (a) 死亡判斷只看 hp，抓不到死亡 → 撤退、購物、重生後的流程都沒有觸發（已改看 respawn_remaining，待建置）；
    (b) 選目標時塔被排在小兵之後，不會主動推塔；
    (c) E 技能反覆 no_effect；還有 2 點技能點沒花掉。
  下一步：新 server 的 match_status 會直接列出主堡血量、擊殺與重生，用來確認。
新工具：
  - omb-mcp（.mcp.json 的 omoba-status）：match_status（需 server 加 --debug-query；split 拓撲預設開啟）、
    run_status（只讀 run 目錄）、list_players、inspect_player_view；CLI 為 `omb-mcp.exe --once ...`。
  - server 的所有 state query 改為預設關閉（OMB_DEBUG_QUERY=1 才回應）：修掉玩家連線可以讀取未過濾狀態的漏洞。
  - 每 5 分鐘的例行檢查（session cron）。
角色面向（使用者回報）：後端 facing 正確（移動與攻擊時都會轉向），UE yaw = atan2(y, x) 也一致；
  問題在模型前方軸向：codegen 沿用 Fyrox 的 render.yaw_offset_deg（例如 saika -90），訓練英雄的 explicit 設定則都是 0。
  下一輪會用 autopilot 截圖（俯視）比對模型朝向和移動方向，再在 codegen 修正換算規則。
```

## 2026-10-25（B1／B2 實機通過：真輸入 → ACK → 權威套用）

```text
目前工作 ID／狀態：B1 accepted、B2 accepted（L3a-loopback）；B3 doing；A3 accepted
證據：target/mvp-a3/split7/（run_moba_split_local.lua --no-build --autopilot lane_v0）
  - 兩個 client（p1 team 1、p6 team 2）都經合成 Slate 輸入送出，ACK accepted，server log 也確認套用：
    move_route、attack_unit、stop、hold、attack_move、attack_move_queued、move_only（經改鍵 API 綁到 Ctrl+右鍵）、
    cast_q_target、cast_e_target、cast_r_instant、upgrade_r。
  - server（split7/server/server.stdout.log）pid=1：UpgradeAbility 6 → AbilityUpgrade ok 6；CastAbility 18 → AbilityCast ok 18。
  - 兩個 client 都沒有 not_submitted；no_effect 只有 1 次 cast（待查）。
  - ward：split3～split7 的 runtime log 都沒有 NONCANONICAL（修正前一小時 6834 次）。
原 11 主項：3.1、3.3、3.4、4.3 都有 L3a-loopback 的 request → ACK → 套用證據（UI 觀察欄位仍偏少）；3.5 auto attack、hidden target 待補。
本批修正（errors.md）：E021 鍵盤非同步、E022 角落英雄、E023 ACK ≠ 套用、E024 modifier 合成；
  另外加了 HUD 區域判斷（正式的 pointer 分類器）、合成視窗焦點、改鍵 API 綁定 optional action。
工具：scripts/run_moba_split_local.lua（單一指令跑 B＋C＋C）。
```

## 2026-10-25（B1 autopilot v0、正式啟動路徑的修正）

```text
目前工作 ID／狀態：B1 doing（程式完成、UE 編譯通過，等實機 trace）；A3 doing
無人值守：使用者 2026-10-25 授權 72 小時，不再找使用者確認；錯誤一律記到 errors.md。
玩家或作者新增能做到的事：
  - run_moba_role_ue.lua --autopilot PROFILE：每個本機 renderer 由 FOmAutoPilot 合成真實 Slate 輸入，
    沿公開 lane route 前進、攻擊揭露的敵人；trace 寫到 autopilot-p<id>.jsonl，統計寫到 .coverage.json。
  - 啟動多個 renderer 前會自動暖 shader（ue_shader_warmup.lua），實測 191 秒，之後由 stamp 跳過。
  - 實機前用 scripts/consistent_build.lua 一次建好 server、runtime 與 UE，原始碼在建置中變動就整組重建。
  - 缺美術的英雄自動拿到共用的佔位頭像，不再擋住建置。
修正的正式路徑錯誤（詳見 errors.md）：
  E012 bridge 沒有 logger；E013 被拒後零延遲重連；E019 runtime 沒送 content hash（正式啟動路徑原本一律失敗）；
  E018 共用 checkout 的建置競爭；E020 新英雄缺頭像擋住建置；E003 冷 shader cache。
平行 session：
  - source-index：D3／D4／E1／E2 進行中（work-D.md、work-E.md）。
  - omfx-decouple：G-1 技能投射物進行中；已把協定升到 16，並新增 training_frost_mage 當 demo。
  - ward-canonical：E017 已修（server 用 store tick 封裝 owner ward），待實機驗證（work-ward.md）。
修改檔（本批，主 session）：
  omfue/Plugins/OmRuntime/Source/OmRuntime/{Public,Private}/OmAutoPilot.*、OmPlayerController.*、OmRuntimeBridgeSubsystem.h、
  OmGenerated/Private/OmWorldBridgeActor.cpp、OmEditor/Private/OmAutoPilotTests.cpp、
  omfue/bridge/src/{bridge_log.rs,driver.rs,lib.rs}、omoba-client-runtime/src/config.rs、
  scripts/{moba_role_launch.lua,run_moba_role_ue.lua,ue_shader_warmup.lua,consistent_build.lua,
  ue_hud_portrait_coverage.lua,sync_ue_hud_manifest_labels.lua}、omfue/Content/Omoba/UI/hero-placeholder-v1.png、
  以及對應的 scripts/tests/*。
測試：host split、shader warmup、consistent build、portrait coverage（33）、server build（5）、
  client runtime config（3）、bridge_log（2）全部通過；UE 編譯 Result: Succeeded。
```

## 2026-10-25（A3 進行中、平行 session 結果）

```text
目前工作 ID／狀態：A3 doing；D1、D2 accepted；F2 accepted（只到 L1）
玩家或作者新增能做到的事：
  - 單機 B＋C＋C 三次獨立呼叫可以一路走到「雙方 admit、兩個 UE 啟動」：
    server-only：--server-only --no-build --recipe scripts/lua_data/moba_two_player.lua --host-simulations 3 --host-renderers 2
    client：--connect 127.0.0.1 --no-build --recipe <server>/match-plan.json --local-player 1|6 --host-simulations 3 --host-renderers 2
  - presentation 分別綁 127.0.0.1:57062（p1）與 57067（p6）。
本次修改：
  - scripts/moba_server_build.lua：dedicated server 的 DLL 驗證改為接受「任一 profile 的最新建置」。
    原因：build_ue_moba 放上 debug 版 scripts/base_content.dll，而 --server-only release 要求 release 版，
    同機 B＋C＋C 兩邊不可能同時通過。stale copy 仍會拒絕。測試加在 scripts/test_moba_server_build.lua（5 groups passed）。
命令：
  - cargo build omobab／moba-config／client-runtime（release、compiled-content-only）→ 0
  - tools\lua\lua.exe scripts\build_ue_moba.lua --ue-root <UE_ROOT> --build-only → 0
    （base_content d4ce83d1…、om_bridge 2329e489…）
  - scripts/tests/role_config_command_integration_test.lua → 0（3 groups）
  - cargo test omoba-core --lib production_guards → 0（13 passed；驗證 remove-omfx-include-str session 的改動）
資源量測（24 邏輯核心；UE 仍在第 0 幀）：omobab 約 265→421 MB、每個 client runtime 約 33→109 MB、每個 UE 約 1.55 GB。
A3 發現：
  1. 冷 shader cache：兩個 UE 各自在第 0 幀編譯 shader 超過 45 分鐘。-corelimit=6 讓全機只有 6 個 ShaderCompileWorker，
     兩個實例重複編譯同一批 shader。效能量測與每日迭代前要先暖好 DDC（只開一個 UE、不加 corelimit）。
  2. 第一次 server 啟動失敗、重試也失敗的原因就是上面的 DLL profile 衝突（不是平行 session 造成）。
  3. 這段時間 server 照常推進（Bot 在打），client 端還沒有任何畫面證據。
L3：未取得（UE 尚未出第一幀）。
```

## 2026-10-25（A1／A2／A4）

```text
日期：2026-10-25
目前工作 ID／狀態：A1 accepted、A2 accepted、A4 accepted、A3 doing
玩家或作者新增能做到的事：
  - 同一台機器可以分三次獨立呼叫跑 B＋C＋C，兩個 --connect client 不再搶同一個 presentation port；
    三次呼叫傳相同的 --host-simulations 3 --host-renderers 2，就共用同一份 CPU 預算。
  - headless 批次可以跑超過 10 局（預設仍 10 局，上限 10000）。
  - 新增雙真人配方 scripts/lua_data/moba_two_player.lua（player 1 = team 1、player 6 = team 2，其餘 8 席 Bot）。
repo HEAD／本次修改：
  - 主 repo b1f00b9（工作開始時 tracked 檔案乾淨；docs/acceptance/ 有約 2010 個 untracked 證據檔，未動）
  - omb 7f26187（乾淨）、omfue d311ad4（乾淨）
  - 修改：scripts/moba_role_launch.lua、scripts/run_moba_role_ue.lua（help）、
    scripts/moba_headless_batch.lua、scripts/run_moba_headless_batch.lua（help）、
    scripts/tests/moba_headless_batch_test.lua
  - 新增：scripts/tests/moba_role_launch_host_split_test.lua、scripts/lua_data/moba_two_player.lua
來源英雄與 variant：—
已執行命令、exit code、build identity：
  - tools\lua\lua.exe scripts\tests\moba_role_launch_host_split_test.lua → 0
  - tools\lua\lua.exe scripts\tests\moba_host_budget_test.lua → 0（968 allocations）
  - tools\lua\lua.exe scripts\tests\moba_headless_batch_test.lua → 0（11 tests）
  - 工具：rustc 1.95.0、cargo 1.95.0、UE 在 <UE_ROOT>
L1／L2／L3／L4 證據（fresh／沿用／未執行）：
  - L1 fresh：上列 Lua 測試。
  - L1 沿用：Rust／UE 建置基準沿用 2026-10-25-minion-cadence（2,163 passed／0 failed／9 ignored）。
    之後的 commit（召喚指令、技能整合，到 b1f00b9）沒有重跑全套。
  - L3／L4：未執行（A3 進行中）。
gate 與原 11 主項的變化：G0 進行中（A5、A6 未完成）；原 11 主項無變化。
失敗、原因、尚未修的風險：
  - scripts/tests/moba_role_finish_observer_test.lua 在第 80 行失敗（moba_role_launch.lua 的 "unknown launch mode"）。
    用 HEAD 版 moba_role_launch.lua 預載重跑，結果相同 → 既有問題，不是 A2 造成；測試 fixture 的 plan 缺 mode。尚未修。
  - scripts/tests/role_config_command_integration_test.lua 需要 release 版 moba-config.exe（環境前置）；
    scripts/tests/moba_managed_role_test.lua 需要輸出目錄參數。A3 建置後再跑。
  - omfue/.../OmActionOwnerTests.cpp 註解中的 "quota 10/10" 是輸入 ID 配額，不是對局數，不改。
下一個工作 ID：A3（B＋C＋C 進場）→ A5 → B1
人工／硬體需求與是否已取得：A6 未做。
owned process／資源清理結果：本批未啟動對局。
```

### A4 改動位置

- `scripts/moba_headless_batch.lua`：`MAX_MATCHES` 由 10 改為 10000（只是合理性上限），新增 `DEFAULT_MATCHES = 10`；錯誤訊息改用常數。
- `scripts/run_moba_headless_batch.lua`：help 改為 `--matches 1..10000 (default 10)`。
- 其他 launcher（`run_moba_role_ue.lua`、`run_moba_session_ue.lua`）沒有找到對局數上限。
