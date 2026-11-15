-- C17 阿市（current 版，heromap_version["16"] = "WERDT"）— package schema v3。
-- 已移植英雄（docs/character_pipeline/packages/oichi）的 v3 範本：描述**現行 Rust handler 的實際行為**，
-- 並與原作對照（差異記在 source_differs 與 quirks）。原作槽位 W/E/R/T/D → Q/W/E/R/D。
-- 每個數值的 note 寫現行 v2 extras 鍵名（handler 以 extra("...") 讀值），M1 依此改讀 v3 名稱；
-- 沒有寫 extras 的是 v2 levels 欄位（cooldown／mana_cost／cast_time／range／required_hero_level）。
-- 英雄共通魔抗池屬規則層，C17_precache 只是資產，都不列入。
return function(ctx)
  return {
    schema_version = 3, kind = "hero", id = "C17",
    source = { repository = "history_nobu", commit = "f966720", root = "game/dota_addons/nobu/scripts/" },
    hero = {
      source_id = "C17",
      text = { zh_TW = { name = "阿市" }, en = { name = "Oichi" } },
      -- 原作 16 版 autoskill "D"（addon_game_mode.lua:436）；現行 v2 auto_learn = true
      auto_learn = { "c17_devotion" },
    },
    abilities = {
      -------------------------------------------------------------------------
      { id = "c17_light_chain", source_id = "C17W", slot = "Q", kind = "active", max_level = 4, tags = { "basic" },
        values = {
          cooldown = { 13, unit = "s", source = "kv:AbilityCooldown", note = "v2 levels.cooldown" },
          mana_cost = { 140, unit = "mana", source = "kv:AbilityManaCost", note = "v2 levels.mana_cost" },
          cast_range = { 600, unit = "dist", source = "kv:AbilityCastRange", note = "v2 levels.range" },
          cast_point = { 0.1, unit = "s", source = "kv:AbilityCastPoint", note = "v2 levels.cast_time" },
          tether_duration = { 3, unit = "s", source = "kv:duration@npc/C_Neutral/C17.txt:145",
            v2_key = "tether_duration", note = "v2 extras: tether_duration" },
          max_distance = { 1000, unit = "dist",
            source = "script:vscripts/heroes/C_Neutral/C17.lua:181-187 r = min(OBB 距離, 1000)",
            v2_key = "tether_max_distance", note = "v2 extras: tether_max_distance；同時是距離上限與傷害／定身的比例分母" },
          damage = { 350, 520, 690, 860, unit = "dmg", damage_type = "magical",
            source = "script:vscripts/heroes/C_Neutral/C17.lua:188 r × dmg_special（dmg_special 0.35/0.52/0.69/0.86 × 上限 1000）",
            v2_key = "damage_amount", note = "v2 extras: damage_amount（距離上限時的傷害；實際 = damage × r / max_distance）" },
          root = { 1.8, 3.0, 4.2, 5.4, unit = "s", kv = { 1.5, 2.5, 3.5, 4.5 },
            source = "script:vscripts/heroes/C_Neutral/C17.lua:1-5,187-191 ((1000−0)/200+1) × udg_C05W_stun",
            source_differs = "KV stun_duration 1.5/2.5/3.5/4.5 被讀進變數但沒有使用；實際定身用 udg_C05W_stun 表",
            v2_key = "control_duration", note = "v2 extras: control_duration（貼身 r = 0 時）" },
          root_far = { 0.3, 0.5, 0.7, 0.9, unit = "s",
            source = "script:vscripts/heroes/C_Neutral/C17.lua:1-5,191 udg_C05W_stun（r ≥ 1000 時）",
            v2_key = "control_far_duration", note = "v2 extras: control_far_duration" },
          root_damage = { 5, unit = "dmg", damage_type = "magical",
            source = "kv:modifier_C17W Damage Damage",
            v2_key = "tether_root_damage", note = "v2 extras: tether_root_damage" },
          guard = { -30, -40, -50, -60, unit = "pct", source = "kv:defend",
            v2_key = "stat_buff_incoming_damage_pct", note = "v2 extras: stat_buff_incoming_damage_pct（handler 以 (raw−50)/100 轉比例）" },
          guard_duration = { 3, unit = "s", source = "script:vscripts/heroes/C_Neutral/C17.lua:235-236 duration",
            v2_key = "stat_buff_duration", note = "v2 extras: stat_buff_duration" },
          vision_radius = { 100, unit = "dist", source = "script:vscripts/heroes/C_Neutral/C17.lua:149-160,239-250 AddFOWViewer 100",
            v2_key = "custom_vision_radius", note = "v2 extras: custom_vision_radius" },
          vision_duration = { 3.3, unit = "s",
            source = "design:E185 連續跟隨視野，持續 duration + 0.3",
            source_differs = "原作每 0.2 秒在兩人當下位置各開 0.3 秒視野，迴圈在 ctime ≥ 3.3 時的那一次之後停止，實際涵蓋施放後 0.2～3.7 秒；現行改成施放當下起連續跟隨 3.3 秒",
            v2_key = "custom_vision_duration", note = "v2 extras: custom_vision_duration" },
        },
        text = {
          zh_TW = { name = "光鍊罰則",
            body = "在阿市與目標英雄之間牽起光鍊，{tether_duration} 秒後斷開。對敵：斷開時依兩者邊緣距離（最多算到 {max_distance}）造成最多 {damage} 魔法傷害，距離越遠傷害越高；並定身目標，貼身時 {root} 秒、相距 {max_distance} 以上時 {root_far} 秒，定身時另受 {root_damage} 魔法傷害。阿市先死亡時不造成距離傷害，但仍會定身。對友：{guard_duration} 秒內受到的傷害降低 {guard:abs}。光鍊期間雙方都看得到阿市與目標周圍 {vision_radius} 範圍，持續 {vision_duration} 秒。" },
          en = { name = "Chain of Light",
            body = "Links Oichi and a target hero with a chain of light that breaks after {tether_duration} seconds. Enemy: when it breaks, deals up to {damage} magic damage scaled by the edge-to-edge distance between them (counted up to {max_distance}; farther hurts more) and roots the target for {root} seconds when adjacent, or {root_far} seconds at {max_distance} or more apart; the root also deals {root_damage} magic damage. If Oichi has died first, the distance damage is skipped but the root still lands. Ally: the target takes {guard:abs} less damage for {guard_duration} seconds. While linked, both teams can see within {vision_radius} of Oichi and the target for {vision_duration} seconds." },
        },
        target = { type = "unit", range = "$cast_range", team = "both", types = { "hero" } },
        flags = { "no_target_self" },
        cast = { cast_point = "$cast_point" },
        cost = { mana = "$mana_cost", cooldown = "$cooldown", cooldown_start = "on_cast" },
        statuses = {
          { id = "c17w_root", runtime_id = "root", text = { zh_TW = { name = "定身", body = "無法移動。" }, en = { name = "Rooted", body = "Cannot move." } }, duration = "$root", stacking = "refresh", dispel = "basic", visibility = "debuff",
            reveal = "public", states = { "root" }, cue = "c17w_root_glow",
            triggers = {
              -- modifier_C17W OnCreated：定身成立時另受傷害；不經 AMHC，所以阿市已死仍會傷害
              on_created = { { op = "damage", to = "self", type = "magical", amount = "$root_damage",
                require_source_alive = false } },
            },
            notes = "原作 modifier_C17W：ROOTED、IsPurgable。現行 host 是 BuffStore 的 root，cleanse_controls 會移除。" },
          { id = "c17w_guard", runtime_id = "c17_light_chain_guard:{caster}", text = { zh_TW = { name = "光鍊罰則（守護）", body = "受到的傷害降低 {guard:abs}。" }, en = { name = "Chain of Light Guard", body = "Takes {guard:abs} less damage." } }, duration = "$guard_duration", stacking = "refresh", per_source = true, dispel = "basic",
            visibility = "buff", reveal = "public", stats = { incoming_damage_pct = "$guard" }, cue = "c17w_guard_glow",
            notes = "原作 modifier_C17W2 沒寫 IsPurgable：依 §12.3 暫定 basic（推定，M2 實測）。現行 buff id 為 c17_light_chain_guard:<施法者>：同一施法者重施只刷新，不同施法者各一份（per_source）；現行 BuffStore 沒有任何來源會驅散這個增益。" },
        },
        events = {
          on_cast = {
            { op = "if", cond = "is_enemy(caster, target)",
              actions = {
                -- host tether：buff 掛在目標身上；目標死亡則結束、不結算；不因距離斷開；不可驅散
                { op = "tether", from = "caster", to = "target", duration = "$tether_duration", cue = "c17w_chain",
                  on_expire = {
                    { op = "let", name = "r", value = "min(edge_distance(caster, target), $max_distance)" },
                    -- 阿市已死：規則層 require_source_alive 讓距離傷害歸零（現行 host 直接略過這筆傷害）
                    { op = "damage", to = "target", type = "magical", amount = "$damage * r / $max_distance" },
                    { op = "apply_status", status = "c17w_root", to = "target",
                      duration = "$root_far + ($root - $root_far) * ($max_distance - r) / $max_distance" },
                    { op = "cue", id = "c17w_break", at = "target" },
                  } },
              },
              otherwise = {
                { op = "apply_status", status = "c17w_guard", to = "target" },
              } },
            -- 兩種分支都有：雙方各一個跟隨阿市與目標的一般視野（reveal_zone teams=all＋follow）
            { op = "reveal", at = "caster", follow = "caster", radius = "$vision_radius", duration = "$vision_duration", teams = "all" },
            { op = "reveal", at = "target", follow = "target", radius = "$vision_radius", duration = "$vision_duration", teams = "all" },
            { op = "cue", id = "c17w_chain_vo", at = "caster" },
          },
        },
        notes = "本檔依賴的 tether／reveal 語意（v3.md 尚未明文，照現行 host tether.rs 與 reveal_zone.rs）：" ..
          "tether — 沒寫 max_distance 時不會因距離斷開；from 死亡不結束連結，到期照常執行 on_expire；to 死亡或被移除時結束，不執行 on_expire 也不執行 on_break；連結本身不是狀態，不受驅散。" ..
          "on_expire 裡的 caster、target 是當下的單位，已死亡的 caster 仍有最後位置（host 在 caster 沒有位置時以距離上限計）。" ..
          "reveal follow — 視野屬於 teams 指定的隊伍，不隨施加者死亡結束，持續到 duration；中心每一步跟著 follow 單位，follow 單位從場上移除時提早結束；只給一般視野，true_sight 預設 false。",
        coverage = "expressible", confidence = "medium",
        quirks = {
          { policy = "port_adaptation", ref = "vscripts/heroes/C_Neutral/C17.lua:181",
            text = "原作以 CalcDistanceBetweenEntityOBB 量邊界框距離；現行以中心距離減兩者碰撞半徑（不低於 0）近似，對應 edge_distance。" },
          { policy = "as_source", ref = "vscripts/heroes/C_Neutral/C17.lua:187-191",
            text = "定身 ((1000−r)/200+1)×k 在 r∈[0,1000] 對 r 線性，等於 root_far + (root − root_far) × (1 − r/1000)；現行 tether 以此仿射式結算。" },
          { policy = "as_source", ref = "vscripts/amhc_library/amhc.lua:540-542",
            text = "阿市在光鍊期間死亡：AMHC:Damage 因攻擊者已死不造成距離傷害，但 194 行仍套定身，定身的 OnCreated 傷害照常（datadriven Damage 不經 AMHC）。" },
          { policy = "as_source", ref = "vscripts/heroes/C_Neutral/C17.lua:172-209",
            text = "光鍊是 Lua Timer，不能驅散，也不會因距離斷開；目標在三秒內死亡則 Timer 內的傷害與定身打在死亡單位上無效（現行：tether buff 隨死亡移除、不結算）。" },
          { policy = "note", ref = "vscripts/heroes/C_Neutral/C17.lua:212-222",
            text = "敵我分支以 GetTeamNumber 比較；KV 只允許英雄。原作能否以自己為目標無法判定，現行拒絕（no_target_self）。" },
          { policy = "note", ref = "npc/C_Neutral/C17.txt:137",
            text = "KV rng 750 與 cast 0.3 沒有被腳本使用。" },
          { policy = "port_adaptation", ref = "vscripts/heroes/C_Neutral/C17.lua:149-160",
            text = "原作視野是每 0.2 秒重開的定點 AddFOWViewer（0.2～3.7 秒）；現行是施放當下起跟隨單位的連續視野 3.3 秒（見 vision_duration 的 source_differs）。視野屬於隊伍，阿市死亡後仍持續到期；單位消失時結束。" },
          { policy = "note",
            text = "目標必須是施放當下可見的英雄（KV FOW_VISIBLE；現行由 host 施放驗證處理），施法距離以中心距離判定。" },
        },
        provenance = { "npc/C_Neutral/C17.txt:47-160", "vscripts/heroes/C_Neutral/C17.lua:1-5",
          "vscripts/heroes/C_Neutral/C17.lua:134-265", "vscripts/amhc_library/amhc.lua:535-584" },
      },
      -------------------------------------------------------------------------
      { id = "c17_victory_blessing", source_id = "C17E", slot = "W", kind = "active", max_level = 4, tags = { "basic" },
        -- bot：與比賽設定 moba_role_match.lua 實機驗證過的 policy 相同
        bot = { kind = "ally_heal", below_hp_per_mille = 600 },
        values = {
          cooldown = { 12, unit = "s", source = "kv:AbilityCooldown", note = "v2 levels.cooldown" },
          mana_cost = { 130, 150, 180, 210, unit = "mana", source = "kv:AbilityManaCost", note = "v2 levels.mana_cost" },
          cast_range = { 10000, unit = "dist",
            source = "design:global_range 原作沒寫 AbilityCastRange（說明寫全區域），取 content 上限涵蓋整張地圖",
            note = "v2 levels.range" },
          cast_point = { 0.1, unit = "s", source = "kv:AbilityCastPoint", note = "v2 levels.cast_time" },
          duration = { 16, unit = "s", source = "kv:duration", v2_key = "stat_buff_duration", note = "v2 extras: stat_buff_duration" },
          armor = { 5, unit = "armor", source = "kv:def", v2_key = "stat_buff_armor_bonus", note = "v2 extras: stat_buff_armor_bonus" },
          damage_pct = { 7.5, 15, 22.5, 30, unit = "pct", source = "kv:atk",
            v2_key = "stat_buff_base_damage_outgoing_pct", note = "v2 extras: stat_buff_base_damage_outgoing_pct（handler 以 (raw+50)/100 轉比例，7.5% 存成 77/1024）" },
          regen = { 5, 10, 15, 20, unit = "per_s", source = "kv:cure", v2_key = "stat_buff_health_regen", note = "v2 extras: stat_buff_health_regen" },
        },
        text = {
          zh_TW = { name = "祈勝光輝",
            body = "對自身或全區域的一名友軍（含建築）許下祈勝光輝 {duration} 秒：護甲 +{armor}、攻擊傷害 +{damage_pct}、每秒回復 {regen} 生命。" },
          en = { name = "Prayer for Victory",
            body = "Blesses Oichi or any one allied unit anywhere on the map (buildings included) for {duration} seconds: +{armor} armor, +{damage_pct} attack damage, and regenerates {regen} health per second." },
        },
        target = { type = "unit", range = "$cast_range", team = "ally", types = { "all" } },
        flags = { "self_cast_allowed", "can_target_buildings" },
        cast = { cast_point = "$cast_point" },
        cost = { mana = "$mana_cost", cooldown = "$cooldown", cooldown_start = "on_cast" },
        statuses = {
          { id = "c17e_blessing", runtime_id = "c17_victory_blessing:{caster}", text = { zh_TW = { name = "祈勝光輝", body = "護甲 +{armor}、攻擊傷害 +{damage_pct}、每秒回復 {regen} 生命。" }, en = { name = "Prayer for Victory", body = "+{armor} armor, +{damage_pct} attack damage, and regenerates {regen} health per second." } }, duration = "$duration", stacking = "refresh", per_source = true, dispel = "basic", visibility = "buff",
            reveal = "public", cue = "c17e_blessing_glow",
            stats = { armor = "$armor", attack_damage_pct = "$damage_pct", hp_regen = "$regen" },
            notes = "原作 modifier_C17E：DAMAGEOUTGOING_PERCENTAGE、PHYSICAL_ARMOR_BONUS、HEALTH_REGEN_CONSTANT，IsPurgable。現行 buff id 為 c17_victory_blessing:<施法者>：同一施法者重施只刷新（並換成新 rank 的數值），不同施法者各自一份。" },
        },
        events = {
          on_cast = {
            { op = "apply_status", status = "c17e_blessing", to = "target" },
            { op = "cue", id = "c17e_cast", at = "target" },
          },
        },
        coverage = "expressible", confidence = "high",
        quirks = {
          { policy = "as_source", ref = "npc/C_Neutral/C17.txt:205",
            text = "DAMAGEOUTGOING_PERCENTAGE 乘在總攻擊上；現行以 base_damage_outgoing_pct 表達，引擎公式 (基礎＋白字加成＋綠字加成) × (1 + pct)，等價於 attack_damage_pct。" },
          { policy = "note", ref = "npc/C_Neutral/C17.txt:166-168",
            text = "原作只允許 HERO＋BASIC＋BUILDING；現行允許任何存活友軍（含召喚物）。沒有施放目標時（Target::None）視為對自己施放。" },
          { policy = "note", text = "現行 BuffStore 只有 cleanse_controls（暈眩、定身、沉默、緩速），目前沒有任何來源會驅散這個增益；dispel 照原作 IsPurgable 寫 basic。" },
          { policy = "note", ref = "npc/C_Neutral/C17.txt:220", text = "KV spell_time 0.3 沒有被使用。" },
        },
        provenance = { "npc/C_Neutral/C17.txt:162-243", "vscripts/heroes/C_Neutral/C17.lua:111-132" },
      },
      -------------------------------------------------------------------------
      { id = "c17_divine_strike", source_id = "C17R", slot = "E", kind = "active", max_level = 4, tags = { "basic" },
        values = {
          cooldown = { 7, 6, 5, 4, unit = "s", source = "kv:AbilityCooldown", note = "v2 levels.cooldown" },
          mana_cost = { 100, 110, 120, 130, unit = "mana", source = "kv:AbilityManaCost", note = "v2 levels.mana_cost" },
          cast_range = { 600, 700, 800, 1000, unit = "dist", source = "kv:AbilityCastRange", note = "v2 levels.range" },
          cast_point = { 0.25, unit = "s", source = "kv:AbilityCastPoint", note = "v2 levels.cast_time" },
          radius = { 200, unit = "dist", source = "kv:aoe", v2_key = "shape_radius", note = "v2 extras: shape_radius" },
          damage = { 200, 300, 400, 500, unit = "dmg", damage_type = "magical", source = "kv:dmg",
            v2_key = "damage_amount", note = "v2 extras: damage_amount" },
        },
        text = {
          zh_TW = { name = "神助一擊",
            body = "以眩光打擊指定地點 {radius} 範圍內的敵方英雄與部隊，各造成 {damage} 魔法傷害。不影響建築。" },
          en = { name = "Divine Strike",
            body = "Strikes enemy heroes and units within {radius} of the target point with a blinding flash, dealing {damage} magic damage to each. Buildings are unaffected." },
        },
        target = { type = "point", range = "$cast_range", aoe_radius = "$radius" },
        cast = { cast_point = "$cast_point" },
        cost = { mana = "$mana_cost", cooldown = "$cooldown", cooldown_start = "on_cast" },
        events = {
          on_cast = {
            { op = "cue", id = "c17r_flash", at = "point" },
            -- 現行 query_enemies_in_range：只看隊伍與中心距離，不看魔免、無敵、隱形
            { op = "for_each",
              select = { from = "point", shape = "circle", radius = "$radius", team = "enemy", types = { "all" },
                flags = { "include_magic_immune", "include_invulnerable", "include_untargetable" },
                where = "not it.is_building" },
              actions = {
                { op = "damage", to = "it", type = "magical", amount = "$damage" },
              } },
          },
        },
        coverage = "expressible", confidence = "medium",
        quirks = {
          { policy = "as_source", ref = "vscripts/heroes/C_Neutral/C17.lua:33",
            text = "ActOnTargets 已限定 HERO＋BASIC，腳本再排除建築；隱形與迷霧中的敵人照樣選到（selector 預設，§5.2）。" },
          { policy = "port_adaptation", ref = "npc/C_Neutral/C17.txt:253",
            text = "原作 SPELL_IMMUNITY_ENEMIES_NO：魔免、無敵、不可選取的敵人不在 ActOnTargets 內；現行 query_enemies_in_range（parallel_world_adapter.rs:930-963）只看隊伍與中心距離，所以選取帶 include_magic_immune／include_invulnerable／include_untargetable。魔法傷害對魔免由規則層（magic_immunity）歸零，結算差異只在無敵與不可選取的單位，以及魔免者的傷害事件。" },
          { policy = "note", ref = "npc/C_Neutral/C17.txt:301-306", text = "KV cast_time 0.3、dis 825 沒有被使用。" },
          { policy = "as_source", text = "範圍內沒有敵人時照常施放並扣費。" },
        },
        provenance = { "npc/C_Neutral/C17.txt:245-319", "vscripts/heroes/C_Neutral/C17.lua:7-38" },
      },
      -------------------------------------------------------------------------
      { id = "c17_aurora_guard", source_id = "C17T", slot = "R", kind = "active", max_level = 3, tags = { "ultimate" },
        values = {
          cooldown = { 90, unit = "s", source = "kv:AbilityCooldown", note = "v2 levels.cooldown" },
          mana_cost = { 200, 250, 300, unit = "mana", source = "kv:AbilityManaCost", note = "v2 levels.mana_cost" },
          cast_range = { 1050, unit = "dist", source = "kv:AbilityCastRange", note = "v2 levels.range" },
          cast_point = { 1, unit = "s", source = "kv:AbilityCastPoint", note = "v2 levels.cast_time；說明的「延遲一秒」就是前搖" },
          required_level = { 6, 12, 18, unit = "level", source = "kv:RequiredLevel + LevelsBetweenUpgrades",
            note = "v2 levels.required_hero_level" },
          radius = { 800, unit = "dist", source = "kv:aoe", v2_key = "shape_radius", note = "v2 extras: shape_radius" },
          damage = { 650, 700, 750, unit = "dmg", damage_type = "magical", source = "kv:dmg",
            v2_key = "damage_amount", note = "v2 extras: damage_amount" },
          heal = { 40, 45, 50, unit = "pct",
            source = "kv:regen@npc/C_Neutral/C17.txt:464-468（腳本 C17.lua:298 讀 regen）",
            v2_key = "heal_amount", note = "v2 extras: heal_amount（handler 以 (raw+50)/100 轉比例）" },
        },
        text = {
          zh_TW = { name = "極光守護",
            body = "在指定地點 {radius} 範圍釋放極光：敵方英雄與部隊受 {damage} 魔法傷害；範圍內友方英雄與部隊（含自己）直接回復其最大生命的 {heal}，不受治療增減影響。建築不受影響。" },
          en = { name = "Aurora Guard",
            body = "Releases an aurora within {radius} of the target point: enemy heroes and units take {damage} magic damage, while allied heroes and units in the area (Oichi included) directly regain {heal} of their maximum health, unaffected by healing increases or reductions. Buildings are unaffected." },
        },
        target = { type = "point", range = "$cast_range", aoe_radius = "$radius" },
        cast = { cast_point = "$cast_point" },
        cost = { mana = "$mana_cost", cooldown = "$cooldown", cooldown_start = "on_cast" },
        requires = { hero_level = "$required_level" },
        events = {
          -- 特效重做 2026-11-15 r5：範圍預警改用阿市自己的細環（共用 spell_hint 是火橘色低解析貼圖，方向卡禁橘）；公開性不變。
          on_phase_start = { { op = "cue", id = "c17t_hint", at = "point", radius = "$radius", team = "all" },
            -- 特效重做 2026-11-15：1 秒前搖的蓄力，目標點的光往內聚，阿市身上祈禱的櫻光。
            { op = "cue", id = "c17t_charge", at = "point", radius = "$radius" },
            { op = "cue", id = "c17t_pray", at = "caster" } },
          on_cast = {
            { op = "cue", id = "c17t_aurora", at = "point" },
            -- 敵方：現行 query_enemies_in_range（只看隊伍與中心距離），建築除外
            { op = "for_each",
              select = { from = "point", shape = "circle", radius = "$radius", team = "enemy", types = { "all" },
                flags = { "include_magic_immune", "include_invulnerable", "include_untargetable" },
                where = "not it.is_building" },
              actions = {
                { op = "damage", to = "it", type = "magical", amount = "$damage" },
              } },
            -- 友方：host ally_area_restore（exclude_buildings、direct）：SetHealth，上限最大生命，不經治療政策
            { op = "for_each",
              select = { from = "point", shape = "circle", radius = "$radius", team = "ally", types = { "all" },
                flags = { "include_magic_immune", "include_invulnerable", "include_untargetable" },
                where = "not it.is_building" },
              actions = {
                { op = "set_health", to = "it", value = "min(it.hp + it.max_hp * $heal, it.max_hp)" },
              } },
          },
        },
        coverage = "expressible", confidence = "medium",
        quirks = {
          { policy = "as_source", ref = "vscripts/heroes/C_Neutral/C17.lua:299-316",
            text = "腳本讀不存在的 hpx 得 0，「最大生命 % 與固定傷害取高」的分支永不成立，敵人只受固定 650/700/750；原作說明寫取高（KV hp 20/25/30 沒人讀）。" },
          { policy = "as_source", ref = "vscripts/heroes/C_Neutral/C17.lua:318-319",
            text = "友軍以 SetHealth(目前生命 + 最大生命 × regen/100) 回復，不經治療事件與治療增減；Dota 的 SetHealth 會截在最大生命。" },
          { policy = "note", ref = "npc/C_Neutral/C17.txt:464-473",
            text = "AbilitySpecial 有兩個 \"05\"（regen 40/45/50 與 hp 20/25/30）；假設兩者都保留，腳本讀到 regen。" },
          { policy = "port_adaptation", ref = "npc/C_Neutral/C17.txt:398",
            text = "原作 FindUnitsInRadius 用 TEAM_BOTH＋INVULNERABLE 旗標：無敵單位選得到，魔免敵人選不到。現行敵方用 query_enemies_in_range、友方用 ally_area_restore::targets（ally_area_restore.rs:93-105），兩者都只看隊伍、存活與中心距離，所以選取帶 include_magic_immune／include_untargetable；魔免敵人的魔法傷害由規則層歸零。隱形與迷霧中的單位兩邊都選得到（selector 預設）。" },
          { policy = "note", ref = "vscripts/heroes/C_Neutral/C17.lua:267-280",
            text = "前搖期間 nobu_modifier_spell_hint 讓雙方看到範圍提示（hide_unit dummy），屬呈現；現行是否對敵隊公開地面提示未驗證（parity needs_framework）。" },
          { policy = "no_effect", ref = "vscripts/heroes/C_Neutral/C17.lua:304-305",
            text = "施放時在阿市位置給雙方 10 半徑、1.5 秒視野，幾乎沒有效果；現行未實作。" },
          { policy = "note",
            text = "現行友方回復以 1 秒的 ally_area_restore 封包送給阿市自己，結算時阿市必須存活且落點仍在施法距離內；回復量 = 最大生命 × heal（截斷），為零的列略過。" },
        },
        provenance = { "npc/C_Neutral/C17.txt:391-475", "vscripts/heroes/C_Neutral/C17.lua:267-323",
          "vscripts/amhc_library/amhc.lua:535-584" },
      },
      -------------------------------------------------------------------------
      { id = "c17_devotion", source_id = "C17D", slot = "D", kind = "passive", max_level = 1, learnable = false,
        values = {
          radius = { 800, unit = "dist", kv = { 750 },
            source = "script:vscripts/heroes/C_Neutral/C17.lua:57 radius = 800（KV AOERadius 也是 800）",
            source_differs = "原作說明寫 750；KV 與腳本都是 800",
            v2_key = "shape_radius", note = "v2 extras: shape_radius" },
          heal_pct = { 5, unit = "pct", source = "script:vscripts/heroes/C_Neutral/C17.lua:75 GetMaxHealth() * 0.05（KV hp 5 沒被讀）",
            v2_key = "heal_amount", note = "v2 extras: heal_amount（handler 以 (raw+50)/100 轉比例）" },
          mana_pct = { 4, unit = "pct", source = "script:vscripts/heroes/C_Neutral/C17.lua:74 GetMaxMana() * 0.04（KV mana 4 沒被讀）",
            v2_key = "heal_mana_pct", note = "v2 extras: heal_mana_pct（handler 以 (raw+50)/100 轉比例）" },
        },
        text = {
          zh_TW = { name = "自我奉獻",
            body = "被動：每次使用技能或物品（切換技與部分移動、傳送類物品除外），自身與周圍 {radius} 內的友方英雄與部隊回復最大生命的 {heal_pct} 與最大法力的 {mana_pct}。不影響建築。" },
          en = { name = "Self-Devotion",
            body = "Passive: whenever Oichi uses an ability or item (except toggles and certain movement or teleport items), she and allied heroes and units within {radius} restore {heal_pct} of their maximum health and {mana_pct} of their maximum mana. Buildings are unaffected." },
        },
        target = { type = "none" },
        passive = {
          reveal = "public",
          triggers = {
            -- §12.5：技能與道具使用都算，在該技能 on_cast 之前（現行 hero UnitScript on_skill_cast 也在 handler execute 之前）
            on_ability_executed = { who = "self",
              filter = "not has_tag(event.ability, toggle) and not is_item(event.ability, item_logging) and not is_item(event.ability, item_tpscroll) and not is_item(event.ability, item_flash_shoes) and not is_item(event.ability, item_flash_ring) and not is_item(event.ability, item_samurai_cloth)",
              actions = { { op = "call", routine = "c17d_restore", args = { center = "self" } },
                -- 特效重做 2026-11-15：群體回復被產生器收成原生 ally_area_restore，routine 裡逐一單位的 cue 不會送出；
                -- 在阿市身上另送一個擴散到 {radius} 的櫻光。
                { op = "cue", id = "c17d_wave", at = "caster", radius = "$radius" } } },
          },
        },
        coverage = "expressible", confidence = "medium",
        quirks = {
          { policy = "no_effect", ref = "vscripts/heroes/C_Neutral/C17.lua:87-108",
            text = "原作說明寫「受到物理傷害 −20」：new_C17D_DMG 的條件 caster.damagetype == 1 永不成立（eventfordamage.lua:21-28 的賦值已註解），沒有效果；現行也不做格擋（KV cure 20 沒有對應數值）。" },
          { policy = "as_source", ref = "vscripts/heroes/C_Neutral/C17.lua:59-60",
            text = "只選友方 HERO＋BASIC（含自己、含魔免，不含建築）。回復生命走 Heal（經治療政策）；法力用 SetMana，只有有法力池的單位有效（現行只回英雄的 mana_pool）。" },
          { policy = "as_source", ref = "vscripts/heroes/C_Neutral/C17.lua:49",
            text = "切換技（開與關）都不觸發。" },
          { policy = "note",
            text = "現行以英雄 UnitScript on_skill_cast 送 ally_area_restore 封包（exclude_buildings，不 direct），在技能 handler execute 之前呼叫（dispatch.rs SkillCast 第一步）；道具使用時 skill id 是 item:<id>，排除名單是 owner_cast::C17D_EXCLUDED_ITEMS。learned 標記 buff c17_devotion 每條命由 relearn_life_ranks 重新套上。出生學會見 hero.auto_learn。" },
          { policy = "note",
            text = "原作以名稱排除的五種道具也被 B08R 用（少兩種閃現類），名單不同，所以這裡用 is_item 逐一比對，不改用 no_cast_trigger tag。" },
        },
        provenance = { "npc/C_Neutral/C17.txt:321-389", "vscripts/heroes/C_Neutral/C17.lua:40-108",
          "vscripts/addon_game_mode.lua:333", "vscripts/addon_game_mode.lua:436", "vscripts/library/events/eventfordamage.lua:21-28" },
      },
    },
    routines = {
      c17d_restore = {
        params = { center = "unit" },
        actions = {
          { op = "for_each",
            select = { from = "center", shape = "circle", radius = "$c17_devotion.radius", team = "ally", types = { "all" },
              flags = { "include_magic_immune", "include_invulnerable", "include_untargetable" },
              where = "not it.is_building" },
            actions = {
              { op = "heal", to = "it", amount = "it.max_hp * $c17_devotion.heal_pct" },
              { op = "restore_mana", to = "it", amount = "it.max_mana * $c17_devotion.mana_pct" },
              { op = "cue", id = "c17d_heal", at = "it" },
            } },
        },
      },
    },
  }
end
