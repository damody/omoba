-- Unreal-only presentation for heroes whose own body is a generated Tripo rig
-- (omfue/SourceArt/Characters/TripoV1/<hero>/, imported by import_character_sources --source-set tripo_v1
-- and animated by retarget_characters --target-set tripo_v1 from the shared CC0 animation library).
-- Never gameplay data. A hero is listed in `imported` only after both steps verified its assets, so a
-- hero without them keeps its previous visual (or the shared fallback).
return function(ctx)
  local root='/Game/Omoba/Characters/'
  -- Clip choices per hero from animation_library (A_TPose ... Walk_Loop). Hero bodies are modelled
  -- empty-handed; a held weapon is a separate static model (weapons below).
  local definitions={
    -- FlowHMR motion sets (scripts/flowhmr_hero_set.lua, docs/character_pipeline/flowhmr-mocap.md 9.19): every strike
    -- turned onto the front at the game's contact; three attacks and three criticals take turns, attacks 1.23 s striking
    -- at 0.45 s, criticals 2.03 s at 0.9 s. Trial heroes for the Honda standard, 2026-11-11.
    -- 2026-11-15 特效驗收 r10: W's cast time (0.3 s) plays its own clip's wind-up (the only prepared cast he has: Q and R
    -- resolve in under 0.15 s), and the clip goes on from the cast cue, so the forward sweep is on the blast.
    -- 2026-11-16 使用者「伊達的沒開大的模式，刀沒有拿好，動作也是錯的，不是拿刀的動作」：他自己的 Grok 片段拿的是直木棍、
    -- 棍術架式。沒開 R 時改用淺井已驗收的木刀片段（retarget 到他身上，同 R 借雜賀持槍片）：Q 用 FlashCut 兩步衝刺，
    -- W 用 FangSlash 揮刀放斬擊（前搖 0～0.25 秒在施法時間播，0.25 起接放招）。
    -- 2026-11-28 現況（刀模式已改單手刀＋左手燧發槍，上面是 11-16 舊紀錄）：idle／idle_2／idle_3／attack_2／attack_3／critical／critical_2
    -- 是伊達自己的 Grok 片（IdleK2、Idle6KW2、Idle10K、Critical2KW；attack_3 11-28 換 Attack3KW5、critical 換 CriticalKW3，巡檢收；attack_2 11-29 換 Attack2KW5，B 相機自動限制高度後主刀 4.1°，巡檢收；片尾 0.93 秒起靜止，播放窗結束設 0.9 秒讓收招後早點回站姿，出手 0.45／命中 0.65 不變）；attack 換 AttackKW2、cast 和 W 換 CastKW3
    -- 12-10 普攻 attack／attack_2 換 reel22「快斬」第 2、3 段（Reel22KuaiS2 原片 4.03～6.17 秒、S3 6.17～7.67 秒），暴擊 critical 換「自由」第 3 段（Reel22FreeS3 7.4～8.9 秒）：使用者「快斬跟自由動補完後放到遊戲裡」，握把轉動曲線隨片進遊戲；命中時間取各段最強一刀（bake suggest_impact／contact）；舊綁定 AttackKW2／Attack2KW5 0.45,0.65,0,0.9／CriticalKY 0.9,1.1,0.35,1.75（巡檢 12-10）。attack_3、critical_2、critical_3 不變（快斬、自由其他段沒過握把三項）。
    -- （伊達自己的 Grok 片，W 從 0.25 秒接；巡檢 11-28）；Q 換 DashKW2（伊達自己的 Grok 衝刺斬；巡檢 11-28）；critical 12-02 退回 CriticalKY（CriticalKY14 舉刀格手臂目視比原片彎、拳頭繞到頭頂後方，巡檢判不交付，重拍）；12-02 曾換 CriticalKY14（第十四段 Grok 重拍：大上段直劈、KY 握手握法、手臂優先 53004c48，formal_g16c 主刀過；前一版 CriticalKY 弓步水平突刺）；12-01 曾換 CriticalKY（第十三段 Grok 重拍：弓步水平突刺、KY 握手握法，formal_g15 三項過）；critical_3 12-01 換 Critical3KY2（第十三段 Grok 重拍：單手壓低往前上撥、左手全程握槍，formal_g14b 三項過）；11-29 曾換 Critical3A（淺井 Critical3G 轉單手刀＋左臂 IdleK2@12 垂手握槍，時間同原綁定；巡檢看實機決定）；hit 仍借淺井（使用者 11-25：不需要 hit 動作）；death 11-29 換 DeathKW（伊達自己的 Grok 片，從後退那步開始；impact 3.7＝武器留到片尾才藏；倒地段刀由 B 的 WEAPON_FLOOR（03d33fed）壓在地面上方、平放在身旁（原本 2.06～3.39 秒刀插進地面，曾暫時 2.05 秒藏刀；巡檢 11-29））；move 11-29 換 RunKW（4 秒循環；伊達移動速度約 172 cm/s，走路片要加速 1.3～1.7 倍，跑步片倍率約 1.06；巡檢決定，列待使用者決定）。
    -- 伊達一般型態全動作作品集風（使用者 12-10，weapon-in-mocap 第十五段補充二十三；B 12-11）。舊綁定：idle IdleK2、idle_2 Idle6KW2、idle_3 Idle10K、move RunKW、hit Fh_AsaiNagamasa_Hit、cast／fire_blast CastKW3、attack_3 Attack3KW5 0.45/0.65、critical_2 Critical2KW 0.9,1.1,0.35,1.75、critical_3 Critical3KY2 0.9,1.1,0.35,1.75、death DeathKW 3.7、flame_trail_dash DashKW2。
    date_masamune={idle='Fh_DateMasamune_R23Idle4',idle_2='Fh_DateMasamune_R23Idle6',idle_3='Fh_DateMasamune_R23Idle10',move='Fh_DateMasamune_R23Run1',hit='Fh_DateMasamune_R23Hit3',cast='Fh_DateMasamune_R23Cast3',
      attack='Fh_DateMasamune_Reel22KuaiS2',critical='Fh_DateMasamune_Reel22FreeS3',impact=1.18,contact=1.38,critical_impact=1.15,critical_contact=1.48,critical_start=0,critical_end=1.53,cast_start=0,cast_end=0.25,
      extra={attack_2={'Fh_DateMasamune_Reel22KuaiS3',false,0.48,0.75},attack_3={'Fh_DateMasamune_Reel22KuaiS5',false,1.08,1.45},critical_2={'Fh_DateMasamune_Reel22FreeS5',false,1.08,1.55,0,1.6},critical_3={'Fh_DateMasamune_Reel22ZhongS1',false,1.15,1.52,0,2.0},death={'Fh_DateMasamune_R23Death2',false,3.2},['ability_b04_flame_trail_dash']={'Fh_DateMasamune_R23Dash2',false},['ability_b04_fire_blast']={'Fh_DateMasamune_R23Cast3',false,nil,nil,0.25},['ability_b04_tanegashima']={'Fh_SaikaMagoichi_Idle',false,nil,nil,0,0.6},
        -- 種子島's own clip raises the weapon overhead: with the matchlock on, the first shot (often right after the cast) left an
        -- upright barrel (特效驗收 r12). Saika's gun stance holds it level from the cast on (2026-11-15).
        -- 種子島 (b04t_gun, 2026-11-13 巡檢): Saika's matchlock set and his gun (weapons gun_weapon) while it lasts.
        -- Not his second attack: on Date's arms its shot faces 69 degrees off the front (HeroBodyFacesFront).
        -- 伊達自己的一手刀一手槍片（使用者 2026-11-23，Grok 原片水平翻轉 *F）：gun_idle／gun_attack／gun_attack_2／gun_attack_3／gun_critical／gun_critical_2。
        -- gun_critical_3 是 GunCritical3G6RF（reference＋1.0 秒後座力關鍵格，CAM_LEVEL；玉子 2026-11-25 放行）；gun_attack 是 GunAttackG3F（伊達自己的片，2026-11-23 起取代雜賀借用片）；gun_ability_b04_flame_trail_dash 是 GunDashKW（伊達持槍突進射擊，Grok 鏡像參考圖左移；巡檢 2026-11-29），不再借雜賀 Critical；gun_move 是 GunRunKW2（伊達左手持槍前舉、右手刀垂的跑步，Grok 鏡像參考圖；79 格循環，接縫 2.2°，巡檢 2026-11-29）。
        -- 變身型態作品集風（巡檢 12-11，B）：gun_idle／gun_move／gun_attack×3／gun Q／W 換 reel24 新片（舊：GunIdleG2F、GunRunKW2、GunAttackG3F、GunAttack2G3F、GunAttack3GF、GunDashKW、GunFireBlastG5FT）；gun_attack×3 從接觸前 0.30 秒起播（巡檢 12-11：變身型態每 0.36～0.45 秒出一招，命中落在起播後 0.25 秒）；gun_critical／gun_critical_2 換只用刀的重爆擊（crit 第 6 次：由下往上撩 R24GunCritS1、由背後揮下 R24GunCritS2，左手槍全程垂在腰側；舊 GunCriticalGF、GunCritical2GF）；gun_critical_3 留舊（同支的上段下劈是雙手握刀、槍收在腰帶；前一版 CritCF 左手槍托砸地不合 HBFF 出手朝前）。
        gun_idle={'Fh_DateMasamune_R24GunIdleF',true},gun_move={'Fh_DateMasamune_R24GunRunF',true},gun_attack={'Fh_DateMasamune_R24GunAtkAF',false,0.55,0.6,0.3,1.6},gun_attack_2={'Fh_DateMasamune_R24GunAtkD',false,0.78,0.83,0.53,1.267},gun_attack_3={'Fh_DateMasamune_R24GunAtkC',false,1.25,1.3,1.0,1.7},gun_critical={'Fh_DateMasamune_R24GunCritS1',false,0.73,0.83},gun_critical_2={'Fh_DateMasamune_R24GunCritS2',false,1.07,1.17},gun_critical_3={'Fh_DateMasamune_GunCritical3G6RF',false,0.9,1.1,0.35,1.75},
        -- 種子島期間的 Q／W (2026-11-17 巡檢：變身大招期間技能換片): Q 暫用雜賀現有的持槍片頂替、等新片；W 已換成伊達自己的 GunFireBlastG5FT（裁片讓開槍對上 b04e_blast，玉子 2026-11-24）。
        ['gun_ability_b04_flame_trail_dash']={'Fh_DateMasamune_R24GunDashF',false},['gun_ability_b04_fire_blast']={'Fh_DateMasamune_R24GunCast',false}},state_slots={b04t_gun='gun_idle'},
      -- R 開始／結束進出持槍組（idle↔gun_idle、ability_b04_tanegashima→gun_idle）：槍從腰側到肩頭差很大，0.1 秒是一格甩上去（A ja4，巡檢 2026-11-29）；只拉長伊達的。
      slot_set_blend_seconds=0.35,
      -- move 片第一次跑時就從片子取樣步速，重生後第一步就用對的倍率；RunKW 一輪 3.97 秒，原本前 4 秒都以 1 倍播、會滑步（巡檢 2026-11-29）；只開伊達的。
      move_stride_presample=true,
      -- 強制位移（forced_motion：衝刺、擊退）期間模型直接跟著角色，不再慢慢追：GunDashKW 衝刺時模型落後到 135 遊戲單位，
      -- 停下後 0.4～0.7 秒才追回，弓步看起來往前滑（A jb50／jb51，巡檢 2026-11-29）；只開伊達的。
      forced_motion_mesh_follow=true,
      -- 停步：伺服器轉 idle 時模型還落後 actor（跑步平滑穩態約 2300 cm），先用跑步動作踏過去（倍率照模型實際速度、不設下限），
      -- 落後 <150 cm 或 0.4 秒才切 idle；有任何動作插入照常立刻切（巡檢 2026-11-29 選 (5)，A jb73）。
      move_stop_catch_up=true,
      -- 跑步倍率跟模型位移：模型最近 3 格位移÷時間÷步速，起跑、穩定跑、停步追趕同一套；下限 0、上限 2.5，倍率 >0.3 時每格最多 ±15%。
      -- 取代 actor 的 0.5 秒地面速度：起跑時模型還在加速、倍率卻已跟上 actor，第一步著地腳滑約 13%（巡檢 2026-11-29，A jb85）。
      move_rate_from_mesh=true,
      -- 整段循環的 loop 片用引擎循環播放：片尾那一格同一格就繞回，不再夾在片尾只走半格（巡檢 2026-11-29，A jb88：RunKW 接縫
      -- 3.990 → 4.000 → 0.033，著地腳 10.5%／11.94%）；只開伊達，全英雄待使用者決定。
      engine_loop=true,
      -- 路徑轉角不混站姿：伺服器在轉角停一個 tick、下一格 walk 回來並轉身時，0.05 秒內不做 turn ease（一格轉 >20° 混站姿），
      -- 跑步著地腳不再滑 13～27%；停下射擊（前面沒有停一 tick）照舊混站姿（巡檢 2026-11-29，A jb93～96）。
      corner_turn_no_ease=true,
      -- 起步鎖腳（巡檢 2026-11-30，A jb93～106）：idle 起跑時跑步片著地的那隻腳固定在原地，用大腿、小腿兩骨 IK 搆過去，
      -- 抬腳（腿長 6%）、0.3 秒或腿伸到 98% 就放開，偏移在擺動 8 格內收回；換別的片或強制位移立刻放開。起步第 2～5 格
      -- 著地腳原本每格滑 7～18%（轉身加模型平移）。只開伊達；A 驗收不過就改回關閉（docs flowhmr-mocap.md 起步鎖腳）。
      -- A jb152～157 實機不過（巡檢門檻：起步第 2～5 格 ≤5%）：往右起跑 4 次鎖住第一格就 release=reach（跑步著地腿本來就伸到
      -- 骨長 97.7%，髖部不改時身體往前就超過 98%），等於沒鎖；往左 2 次鎖住格降到 1.6～2.0%，但第 2 格（還沒鎖）6～8%、
      -- 放開格 11～12%。照巡檢規則改回關閉，C++ 留著不走（B 2026-11-30）。
      move_start_foot_lock=false,
      -- 左拳握燧發槍收緊（巡檢 2026-11-30）：握點 1.5 cm 後拇指側仍有 1～2 px 細縫（A jb117），拇指照通用彎曲會往上翹離槍托。
      -- 四指彎曲 1.2 倍、拇指往握心壓 12°（離線 wcal/grip/fist_tight_blender.py：拇指到槍托 0.36 → 0.21 cm，15° 起拇指尖穿出）。
      fist_l_finger_curl_scale=1.2,fist_l_thumb_press_deg=12,
      -- 停步融入 0.25 秒：模型追趕改用跑步踏過去之後，剩下的是跑步和 idle 兩個姿勢的腳位差（約 0.37 個腳長），融入拉長只讓每格變小
      -- （0.2 秒那次越拉越遠是因為追趕也在融入裡，已撤回；巡檢 2026-11-29）。0.15 秒時 A jb85 停步（轉 IdleK2）融入段著地腳每格峰值
      -- 12.4%，照比例拉到 0.25 秒，估計約 7.4%（巡檢 2026-11-29）。
      -- 起跑融入 0.05 秒（move_start_blend_seconds）試過一次：A jb100～102 起跑第 2、3 格著地腳 14～20%，比 0.1 秒（jb98 7.9／9.8%）
      -- 差，退回 0.1 秒（巡檢 2026-11-29）。
      move_stop_blend_seconds=0.25},
    -- 2026-11-15 特效驗收：attack_2、critical_2、critical_3 在開槍前後轉身、槍朝後方，不再輪流（伊達的持槍組同樣拿掉）；
    -- R 三段的舉槍吶喊槍朝後，改播持槍待機；狙擊模式的待機是跪姿瞄準循環（aim_idle），兩槍之間不再站起來。
    -- 雜賀孫市火槍作品集風（B 12-16 reel28，巡檢派工；普攻 站射／跨步射／蹲射，爆擊 深弓步震退／後跳劈腿／躍起空中射，狙擊 跪射，三段 站姿瞄準）。
    -- 遠程出手規則：impact＝槍口水平指向目標、下一格開始後座的那格（實錄子彈在切換後 0.30～0.34 秒出現＝前搖結束），contact＝impact＋0.2 秒
    -- 讓後座以 1 倍速播，end 留到後座演完（impact＋約 0.55 秒）。
    saika_magoichi={idle='Fh_SaikaMagoichi_R28Idle4',idle_2='Fh_SaikaMagoichi_R28Idle6',idle_3='Fh_SaikaMagoichi_R28Idle10',move='Fh_SaikaMagoichi_R28Run4',hit='Fh_SaikaMagoichi_R28Hit',cast='Fh_SaikaMagoichi_R28CastA',
      attack='Fh_SaikaMagoichi_R28AtkA',critical='Fh_SaikaMagoichi_R28CritA',impact=0.4,contact=0.6,attack_start=0,attack_end=0.95,critical_impact=0.5,critical_contact=0.7,critical_start=0,critical_end=1.05,cast_start=0,cast_end=0.5,
      extra={attack_2={'Fh_SaikaMagoichi_R28AtkB',false,0.367,0.567,0,0.933},attack_3={'Fh_SaikaMagoichi_R28AtkC',false,0.367,0.567,0,0.933},
        critical_2={'Fh_SaikaMagoichi_R28CritB',false,0.4,0.6,0,1.0},critical_3={'Fh_SaikaMagoichi_R28CritC',false,0.35,0.55,0,0.967},
        death={'Fh_SaikaMagoichi_R28Death',false,4.5},['ability_b01_sniper_mode']={'Fh_SaikaMagoichi_R28SnipA',false},['ability_b01_saika_corps']={'Fh_SaikaMagoichi_R28CorpsA',false},
        ['ability_b01_three_stage']={'Fh_SaikaMagoichi_R28Volley',false,nil,nil,0,0.9},sniper={'Pistol_Aim_Neutral',true},sniper_move={'Walk_Loop',true},
        aim_idle={'Fh_SaikaMagoichi_R28AimIdle',true},aim_attack={'Fh_SaikaMagoichi_R28AimAtk',false,0.333,0.533,0,0.9},aim_critical={'Fh_SaikaMagoichi_R28AimCrit',false,0.367,0.567,0,0.933},
        -- 三段期間槍一直平舉；施法的三發後座對特效的 0.07／0.25／0.43 秒；爆擊沿用這組的普攻。
        stage_idle={'Fh_SaikaMagoichi_R28StIdle',true},stage_attack={'Fh_SaikaMagoichi_R28StAtk',false,0.333,0.533,0,0.9}},
      state_slots={sniper_mode='sniper',sniper_walk='sniper_move',b01w_sniper='aim_idle',b01t_stage='stage_idle'}},
    kashin_koji={idle='Fh_KashinKoji_IdleG',idle_2='Fh_KashinKoji_Idle6G',idle_3='Fh_KashinKoji_Idle10G',move='Jog_Fwd_Loop',hit='Fh_KashinKoji_Hit',cast='Fh_KashinKoji_CastG',
      attack='Fh_KashinKoji_AttackG',critical='Fh_KashinKoji_CriticalG',impact=0.45,contact=0.65,critical_impact=0.9,critical_contact=1.1,critical_start=0.35,critical_end=1.75,cast_start=0,cast_end=0.58,
      extra={attack_2={'Fh_KashinKoji_Attack2G',false,0.45,0.65},attack_3={'Fh_KashinKoji_Attack3G',false,0.45,0.65},critical_2={'Fh_KashinKoji_Critical2GR',false,0.9,1.1,0.35,1.75},critical_3={'Fh_KashinKoji_Critical3GR',false,0.9,1.1,0.35,1.75},death={'Fh_KashinKoji_Death',false},['ability_c16_soul_sever']={'Fh_KashinKoji_SoulSever',false},['ability_c16_curse_shadow']={'Fh_KashinKoji_CurseShadow',false},['ability_c16_wandering_souls']={'Fh_KashinKoji_WanderingSouls',false},['ability_c16_phantom_sight']={'Fh_KashinKoji_PhantomSight',false},['ability_c16_eight_gates']={'Fh_KashinKoji_EightGates',false}}},
    -- 齋藤道三（遠程組徒手投擲，火槍組 2026-11-24）：遠程 C10（--face-ramp-start −3.0 對齊 IdleD，end impact），cast 播段 0.73～1.10
    -- （cast_time 0.25 × 倍率 1.48，6.4 通則），出手 1.10 秒。critical_2／critical_3 沒有出手轉向（無 face-frame），起手差 −1.9／+7.6。
    saito_dosan={idle='Fh_SaitoDosan_IdleD',idle_2='Fh_SaitoDosan_Idle6D',idle_3='Fh_SaitoDosan_Idle10D',move='Fh_SaitoDosan_WalkD',cast='Fh_SaitoDosan_CastD',
      attack='Fh_SaitoDosan_AttackD',critical='Fh_SaitoDosan_CriticalD',impact=0.45,contact=0.65,critical_impact=0.9,critical_contact=1.1,critical_start=0.35,critical_end=1.75,cast_start=0.73,cast_end=1.1,
      extra={attack_2={'Fh_SaitoDosan_Attack2D',false,0.45,0.65},attack_3={'Fh_SaitoDosan_Attack3D',false,0.45,0.65},critical_2={'Fh_SaitoDosan_Critical2D',false,0.9,1.1,0.35,1.75},critical_3={'Fh_SaitoDosan_Critical3D',false,0.9,1.1,0.35,1.75}}},
    hattori_hanzo={idle='Fh_HattoriHanzo_IdleJ5',idle_2='Fh_HattoriHanzo_IdleJ5',idle_3='Fh_HattoriHanzo_Idle10S4',move='Jog_Fwd_Loop',hit='Fh_HattoriHanzo_Hit',cast='Fh_HattoriHanzo_CastJ9G2',
      attack='Fh_HattoriHanzo_AttackJ8G',critical='Fh_HattoriHanzo_CriticalS',impact=0.45,contact=0.65,critical_impact=0.9,critical_contact=1.1,critical_start=0.35,critical_end=1.75,cast_start=0,cast_end=0.58,
      extra={attack_2={'Fh_HattoriHanzo_Attack2S',false,0.45,0.65},attack_3={'Fh_HattoriHanzo_Attack3',false,0.45,0.65},critical_2={'Fh_HattoriHanzo_Critical2',false,0.9,1.1,0.35,1.75},critical_3={'Fh_HattoriHanzo_Critical3',false,0.9,1.1,0.35,1.75},death={'Fh_HattoriHanzo_Death',false},['ability_a13_shadow_illusion']={'Fh_HattoriHanzo_ShadowIllusion',false},['ability_a13_chain_sickle']={'Fh_HattoriHanzo_ChainSickle',false},['ability_a13_vanishing_step']={'Fh_HattoriHanzo_VanishingStep',false},['ability_a13_shadow_slash']={'Fh_HattoriHanzo_ShadowSlash',false},['ability_a13_substitution']={'Fh_HattoriHanzo_Substitution',false}}},
    -- 2026-12-18 作品集風第二批第 2 位（B；巡檢「照第 9 節」）：雙手武士刀，端正中段構。普攻：踏步正劈、袈裟、平突；
    -- 爆擊：大上段一刀、踏步大袈裟、沉身大橫斬。前踏同本多：原地打，遊戲依目標距離補前踏。
    asai_nagamasa={idle='Fh_AsaiNagamasa_R31Idle4',idle_2='Fh_AsaiNagamasa_R31Idle6',idle_3='Fh_AsaiNagamasa_R31Idle10',move='Fh_AsaiNagamasa_R31Run4',hit='Fh_AsaiNagamasa_R31Hit',cast='Fh_AsaiNagamasa_R31CastA',
      attack='Fh_AsaiNagamasa_R31AtkA',critical='Fh_AsaiNagamasa_R31CritA',impact=0.333,contact=0.533,attack_start=0,attack_end=1.133,critical_impact=0.834,critical_contact=1.034,critical_start=0,critical_end=1.567,cast_start=0,cast_end=1.5,
      extra={
        attack_2={'Fh_AsaiNagamasa_R31AtkB',false,0.267,0.467,0,1.2},
        attack_3={'Fh_AsaiNagamasa_R31AtkC',false,0.267,0.467,0,1.067},
        critical_2={'Fh_AsaiNagamasa_R31CritB',false,0.5,0.7,0,1.6},
        critical_3={'Fh_AsaiNagamasa_R31CritC',false,0.5,0.7,0,1.633},
        death={'Fh_AsaiNagamasa_R31Death',false,3.0},['ability_b08_fang_slash']={'Fh_AsaiNagamasa_R31FangA',false},['ability_b08_flash_cut']={'Fh_AsaiNagamasa_R31FlashA',false},
        ['ability_b08_sky_fang']={'Fh_AsaiNagamasa_R31SkyA',false},['ability_b08_endless_fang']={'Fh_AsaiNagamasa_R31EndlessA',false}}},
    murakami_yoshikiyo={idle='Fh_MurakamiYoshikiyo_R35Idle4',idle_2='Fh_MurakamiYoshikiyo_R35Idle6',idle_3='Fh_MurakamiYoshikiyo_R35Idle10',move='Fh_MurakamiYoshikiyo_R35Run4',hit='Fh_MurakamiYoshikiyo_HitJ5',cast='Fh_MurakamiYoshikiyo_CastJ5R',
      attack='Fh_MurakamiYoshikiyo_R35AtkA2',critical='Fh_MurakamiYoshikiyo_R35Crit12',impact=0.233,contact=0.433,attack_start=0,attack_end=0.8,critical_impact=0.233,critical_contact=0.433,critical_start=0,critical_end=0.833,cast_start=0.07,cast_end=0.47,
      extra={attack_2={'Fh_MurakamiYoshikiyo_R35AtkB2',false,0.233,0.433,0,0.8},attack_3={'Fh_MurakamiYoshikiyo_R35AtkC2',false,0.233,0.433,0,0.8},critical_2={'Fh_MurakamiYoshikiyo_R35Crit22',false,0.233,0.433,0,0.8},critical_3={'Fh_MurakamiYoshikiyo_R35Crit32',false,0.233,0.433,0,0.8},death={'Fh_MurakamiYoshikiyo_Death',false},['ability_b29_ground_slam']={'Fh_MurakamiYoshikiyo_GroundSlam',false},['ability_b29_quake_axe']={'Fh_MurakamiYoshikiyo_QuakeAxe',false},['ability_b29_earth_tremor']={'Fh_MurakamiYoshikiyo_EarthTremor',false}}},
    -- Every motion is captured from video (scripts/flowhmr_hero_set.lua, docs/character_pipeline/flowhmr-mocap.md 9.x),
    -- the spear held in both hands (OmTwoHandGrip) except on the walk. Three attacks and three criticals take turns
    -- (attack_2/attack_3, critical_2/critical_3); each set is retimed to one length with its strike at the same moment:
    -- attacks 1.23 s striking at 0.45 s, criticals 2.03 s striking at 0.9 s. Approved by the user 2026-11-11.
    -- 本多忠勝雙手長槍作品集風（B 12-16 reel27，巡檢派工；弓步突刺／斜劈／平掃，爆擊 過頂跨步重劈／躍起過頂劈／大橫掃）。命中格照佐佐木那包
    -- 的規則：impact＝槍砍到目標那格−0.133 秒（實錄火花在出手後約 0.13 秒），contact＝impact＋0.2 秒，end＝砍到那格＋0.1 秒後接待機。
    honda_tadakatsu={idle='Fh_HondaTadakatsu_R27Idle4',idle_2='Fh_HondaTadakatsu_R27Idle6',idle_3='Fh_HondaTadakatsu_R27Idle10',
      move='Fh_HondaTadakatsu_R27Run4',hit='Fh_HondaTadakatsu_R27Hit',cast='Fh_HondaTadakatsu_R27CastA',
      attack='Fh_HondaTadakatsu_R27AtkAL',critical='Fh_HondaTadakatsu_R27CritAL',impact=0.433,contact=0.633,attack_start=0,attack_end=1.067,critical_impact=0.6,critical_contact=0.8,critical_start=0,critical_end=1.233,cast_start=0,cast_end=0.7,
      -- 踏步（巡檢 12-17）：原地打，前踏由遊戲依目標距離算，落地的腳固定在地上（UOmHeroMeshComponent::SetLunge 的 19 個鍵）。
      extra={
        attack_2={'Fh_HondaTadakatsu_R27AtkBL',false,0.4,0.6,0,1},
        attack_3={'Fh_HondaTadakatsu_R27AtkCL',false,0.433,0.633,0,1.067},
        
        critical_2={'Fh_HondaTadakatsu_R27CritBL',false,0.6,0.8,0,1.233},
        critical_3={'Fh_HondaTadakatsu_R27CritCL',false,0.5,0.7,0,1.133},
        death={'Fh_HondaTadakatsu_R27Death2',false,1.8},['ability_a07_unscathed']={'Fh_HondaTadakatsu_R27UnscA',false},
        ['ability_a07_red_thunder']={'Fh_HondaTadakatsu_R27RedA',false},['ability_a07_strongest']={'Fh_HondaTadakatsu_R27StrongA',false},
        ['ability_a07_rouse']={'Fh_HondaTadakatsu_R27RouseA',false}}},
    -- 2026-12-18 作品集風第二批第 1 位（B；使用者「OK了 就用這個工作流繼續吧」）：十文字槍輕快型，和本多的沉重大踏步分開。
    -- 普攻：連環前刺、迴身掃、挑起後下壓刺；爆擊：躍起下刺、頭頂迴旋後大掃、轉身躍步過頂掄圓重劈（12-18 巡檢退回前衝重刺：動作太小）。
    -- 踏步同本多（巡檢 12-17）：原地打，前踏由遊戲依目標距離算；射程 150 不改。
    sanada_yukimura={idle='Fh_SanadaYukimura_R30Idle4',idle_2='Fh_SanadaYukimura_R30Idle6',idle_3='Fh_SanadaYukimura_R30Idle10',move='Fh_SanadaYukimura_R30Run4',hit='Fh_SanadaYukimura_R30Hit',cast='Fh_SanadaYukimura_R30CastA',
      attack='Fh_SanadaYukimura_R30AtkA',critical='Fh_SanadaYukimura_R30CritA',impact=0.367,contact=0.567,attack_start=0,attack_end=1,critical_impact=0.433,critical_contact=0.633,critical_start=0,critical_end=1.067,cast_start=0,cast_end=0.933,
      extra={
        attack_2={'Fh_SanadaYukimura_R30AtkB',false,0.3,0.5,0,0.933},
        attack_3={'Fh_SanadaYukimura_R30AtkC',false,0.5,0.7,0,1.133},
        critical_2={'Fh_SanadaYukimura_R30CritB',false,0.567,0.767,0,1.2},
        critical_3={'Fh_SanadaYukimura_R30CritC',false,0.6,0.8,0,1.233},
        death={'Fh_SanadaYukimura_R30Death',false,2.2},['ability_b06_brave_warriors']={'Fh_SanadaYukimura_R30RallyA',false},
        ['ability_b06_flame_fangs']={'Fh_SanadaYukimura_R30FangsA',false},['ability_b06_first_warrior']={'Fh_SanadaYukimura_R30WarriorA',false}}},
    -- 2026-11-16 巡檢 batch8「稻姬普攻仍是投擲、弓橫拿」: 套用玉子的拉弓放箭片（retarget 到稻姬），箭在 0.45 秒出手；
    -- 待機改播玉子的站姿片，弓直握在身側。開毒（Q）與融影（R）都是瞬發，播拉弓到滿弓為止（舉弓）。
    -- 跑步：通用跑步片配上站姿片的持弓左臂（scripts/flowhmr_synth_bow_run.py），弓直握在身側（巡檢 2026-11-16）。
    -- 稻姬長弓作品集風（B 12-18 reel32，巡檢派工；普攻 立射／跨步射／沉身射，爆擊 轉身射／躍射／大拉滿後仰）。遠程規則同玉子：impact＝放箭前最後一格滿弓，contact＝impact＋0.2 秒。
    -- 施法片是快速拉滿弓；蠍毒箭 吹指抹弦後滿弓、風之祈 合掌後張臂、融影術 單膝沉身後低身潛行。遊風行身是被動，沒有動作。
    inahime={idle='Fh_Inahime_R32Idle4',idle_2='Fh_Inahime_R32Idle6',idle_3='Fh_Inahime_R32Idle10',move='Fh_Inahime_R32Run4',hit='Fh_Inahime_R32Hit',cast='Fh_Inahime_R32CastA',
      attack='Fh_Inahime_R32AtkA',critical='Fh_Inahime_R32CritA',impact=0.367,contact=0.567,attack_start=0,attack_end=0.833,critical_impact=0.533,critical_contact=0.733,critical_start=0,critical_end=1.033,cast_start=0.067,cast_end=0.333,
      extra={attack_2={'Fh_Inahime_R32AtkB',false,0.4,0.6,0,0.967},attack_3={'Fh_Inahime_R32AtkC',false,0.367,0.567,0,0.9},
        critical_2={'Fh_Inahime_R32CritB',false,0.533,0.733,0,1.233},critical_3={'Fh_Inahime_R32CritC',false,0.533,0.733,0,1.067},death={'Fh_Inahime_R32DeathA',false,4.5},
        ['ability_a02_venom_arrow']={'Fh_Inahime_R32VenomA',false},['ability_a02_wind_prayer']={'Fh_Inahime_R32PrayA',false},['ability_a02_shadow_meld']={'Fh_Inahime_R32MeldA',false}}},
    -- 2026-11-16 巡檢「玉子普攻要射弓箭」: FlowHMR 拉弓放箭（Grok 左手拉弦已鏡像、放箭為合成），箭在 0.45 秒出手；暴擊仍是原本的投擲。
    -- batch8 嚴 3: 暴擊也拉弓（原本投擲）；W 爆裂箭與 Q 散射的施放改播拉弓片，從舉弓開始，弓不再橫在腰後。
    -- 待機改站姿片、跑步改弓手跑步片：弓直握在身側，不再橫在腰側（7.4.5，巡檢 2026-11-16）。
    -- 2026-11-27 玉子動作組（玉子）：idle_2 Idle6T；cast CastT 窗 1.3～1.75（巡檢 11-25 選 a，cast_time 0.3、比 1.5）；attack_2／attack_3 Attack2T／Attack3T（--cut，styles.CUT）；
    -- critical PowerT（後仰射）、critical_2 SkyT2（仰角射天，3/4 右前方重拍）、critical_3 LowT（蹲低平射）；主 idle 改 Idle4T（4 秒，取自 Idle6T 原片，11-27 B 同意；與 idle_2 朝向對齊）；idle_3 Idle10T3（10 秒，重拍 r3 全程側身不撥弦，11-27 B 核可）；attack 維持舊片、move 維持 Fh_Bow_Run（walk 等即夢）。
    -- 玉子短弓作品集風（B 12-16 reel29，巡檢派工；普攻 立射／跨步射／蹲射，爆擊 大弓步滿拉／躍起空中射／深劈腿滿拉）。遠程規則同雜賀：impact＝放箭前最後一格滿弓，contact＝impact＋0.2 秒。
    -- 施法片是快速拉滿弓（cast_time 0.2～0.3 秒），技能片從滿弓放箭開始：亂射 仰角射、爆裂箭 重射張臂、百箭齊發 三連速射。
    tamako={idle='Fh_Tamako_R29Idle4',idle_2='Fh_Tamako_R29Idle6',idle_3='Fh_Tamako_R29Idle10',move='Fh_Tamako_R29Run4',hit='Fh_Tamako_R29Hit',cast='Fh_Tamako_R29CastA',
      attack='Fh_Tamako_R29AtkA',critical='Fh_Tamako_R29CritA',impact=0.367,contact=0.567,attack_start=0,attack_end=0.9,critical_impact=0.5,critical_contact=0.7,critical_start=0,critical_end=1.05,cast_start=0.067,cast_end=0.367,
      extra={attack_2={'Fh_Tamako_R29AtkB',false,0.333,0.533,0,0.7},attack_3={'Fh_Tamako_R29AtkC',false,0.333,0.533,0,0.867},
        critical_2={'Fh_Tamako_R29CritB',false,0.5,0.7,0,1.033},critical_3={'Fh_Tamako_R29CritC',false,0.467,0.667,0,0.933},death={'Fh_Tamako_R29DeathA',false,4.5},
        ['ability_c15_scatter_shot']={'Fh_Tamako_R29ScatA',false},['ability_c15_burst_arrow']={'Fh_Tamako_R29BurstA',false},['ability_c15_hundred_arrows']={'Fh_Tamako_R29HundA',false}}},
    -- A raised casting hand at rest leaves her cast/attack indistinguishable from idle (NativeHeroPoseSanity).
    omatsu={idle='Fh_Omatsu_IdleQ',idle_2='Fh_Omatsu_Idle6Q',idle_3='Fh_Omatsu_Idle10Q',move='Jog_Fwd_Loop',hit='Fh_Omatsu_Hit',cast='Fh_Omatsu_CastQ',
      attack='Fh_Omatsu_Attack',critical='Fh_Omatsu_Critical',impact=0.45,contact=0.65,critical_impact=0.9,critical_contact=1.1,critical_start=0.35,critical_end=1.75,cast_start=0.3,cast_end=1.4,
      extra={attack_2={'Fh_Omatsu_Attack2Q2',false,0.45,0.65},attack_3={'Fh_Omatsu_Attack3Q',false,0.45,0.65},critical_2={'Fh_Omatsu_Critical2',false,0.9,1.1,0.35,1.75},critical_3={'Fh_Omatsu_Critical3Q',false,0.9,1.1,0.35,1.75},death={'Fh_Omatsu_Death',false},['ability_a34_frost_bolt']={'Fh_Omatsu_FrostBolt',false},['ability_a34_iceberg_strike']={'Fh_Omatsu_IcebergStrike',false},['ability_a34_frost_breath']={'Fh_Omatsu_FrostBreath',false},['ability_a34_rapid_cooling']={'Fh_Omatsu_RapidCooling',false}}},
    -- 光鍊（引導 3 秒）用施法片：單手前伸站著引導；極光守護用神擊片：舉手召喚。原本的光鍊片在 Grok 影片裡是倒立翻滾，
    -- 守護片開頭攤開，遊戲裡看成蹲趴（2026-11-16 A 驗收 oichi r7）。
    -- 2026-11-16 acceptance-oichi-r8 嚴 1（Q 引導、R 施放是外八深蹲）: Q 光鍊 holds a standing one-hand-forward loop for its
    -- 3 s channel, R 極光守護 stands raising both hands; the legs are made standing (flowhmr_synth_stand.py), the arms are hers.
    -- The cast time (cast slot) and the channel (channel slot, else recall/cast: OmAnimatedUnitActor SelectNativeChannelSlot)
    -- played her squatting cast clip around the ability's own (live r1 2026-11-16: Q 2.8-3.8 s, R 26.6-28.2 s). Only R has a cast
    -- time (1.0 s; hers are 0-0.1 s otherwise): it raises both hands over it, and R's own clip goes on from 1.0 s, held up then down.
    -- Q's 3 s channel holds the standing hand forward.
    oichi={idle='Fh_Oichi_IdleQ4',idle_2='Fh_Oichi_Idle6Q',idle_3='Fh_Oichi_Idle10Q',move='Jog_Fwd_Loop',hit='Fh_Oichi_Hit',cast='Fh_Oichi_CastQ3',
      attack='Fh_Oichi_AttackQ',critical='Fh_Oichi_CriticalQ2R',impact=0.57,contact=0.67,critical_impact=0.9,critical_contact=1.1,critical_start=0.35,critical_end=1.75,cast_start=0.3,cast_end=1.5,
      extra={attack_2={'Fh_Oichi_Attack2Q2',false,0.45,0.65},attack_3={'Fh_Oichi_Attack3',false,0.45,0.65},critical_2={'Fh_Oichi_Critical2',false,0.9,1.1,0.35,1.75},critical_3={'Fh_Oichi_Critical3',false,0.9,1.1,0.35,1.75},death={'Fh_Oichi_Death',false},['ability_c17_light_chain']={'Fh_Oichi_StandChain',true},channel={'Fh_Oichi_StandChain',true},['ability_c17_victory_blessing']={'Fh_Oichi_VictoryBlessing',false},['ability_c17_divine_strike']={'Fh_Oichi_DivineStrike',false},['ability_c17_aurora_guard']={'Fh_Oichi_StandAurora',false,nil,nil,1.0}}},
    -- Empty-handed H3.1 rig (finger metacarpals; explicit retarget chains in its manifest).
    -- 仙石秀久: the first-version sword pair; the flame whirl's overlay loops the inward slash on a spinning mesh.
    sengoku_hidehisa={idle='Fh_SengokuHidehisa_IdleQA',cast='Mx_Throw_Short',cast_start=0.3,cast_end=0.6,attack='Fh_SengokuHidehisa_AttackQ',critical='Mx_Sword_Outward',
      impact=0.35,contact=0.42,critical_impact=0.72,critical_contact=0.87,critical_start=0.15,
      extra={attack_2={'Fh_SengokuHidehisa_Attack2QA',false,0.3,0.59},attack_3={'Fh_SengokuHidehisa_Attack3QA',false,0.3,0.59},spin_whirl={'Mx_Sword_Inward',true}},state_slots={a22w_whirl='spin_whirl'}},
    tokugawa_ieyasu={idle='Fh_TokugawaIeyasu_R36Idle4',idle_2='Fh_TokugawaIeyasu_R36Idle6',idle_3='Fh_TokugawaIeyasu_R36Idle10',move='Fh_TokugawaIeyasu_R36Run4',hit='Fh_TokugawaIeyasu_R36Hit',cast='Fh_TokugawaIeyasu_R36CastA',cast_start=0,cast_end=0.8,
      attack='Fh_TokugawaIeyasu_R36AtkA2',critical='Fh_TokugawaIeyasu_R36Crit12',impact=0.267,contact=0.467,attack_start=0,attack_end=0.8,critical_impact=0.267,critical_contact=0.467,critical_start=0,critical_end=0.8,
      extra={attack_2={'Fh_TokugawaIeyasu_R36AtkB2',false,0.267,0.467,0,0.8},attack_3={'Fh_TokugawaIeyasu_R36AtkC2',false,0.267,0.467,0,0.8},critical_2={'Fh_TokugawaIeyasu_R36Crit22',false,0.267,0.467,0,0.8},critical_3={'Fh_TokugawaIeyasu_R36Crit32',false,0.267,0.467,0,0.8},death={'Fh_TokugawaIeyasu_R36Death',false,4.5},['ability_a01_heaven_net']={'Fh_TokugawaIeyasu_R36NetA',false},['ability_a01_mikawa_valor']={'Fh_TokugawaIeyasu_R36ValorA',false},['ability_a01_thunder_blade']={'Fh_TokugawaIeyasu_R36ThunderA',false},['ability_a01_tosho_gongen']={'Fh_TokugawaIeyasu_R36GongenA',false}}},
    yamagata_masakage={idle='Fh_YamagataMasakage_R37Idle4',idle_2='Fh_YamagataMasakage_R37Idle6',idle_3='Fh_YamagataMasakage_R37Idle10',move='Fh_YamagataMasakage_R37Run4',hit='Fh_YamagataMasakage_R37Hit',cast='Fh_YamagataMasakage_R37CastA',cast_start=0,cast_end=0.8,
      attack='Fh_YamagataMasakage_R37AtkA2',critical='Fh_YamagataMasakage_R37Crit12',impact=0.267,contact=0.467,attack_start=0,attack_end=0.8,critical_impact=0.267,critical_contact=0.467,critical_start=0,critical_end=0.8,
      extra={attack_2={'Fh_YamagataMasakage_R37AtkB2',false,0.267,0.467,0,0.8},attack_3={'Fh_YamagataMasakage_R37AtkC2',false,0.267,0.467,0,0.8},critical_2={'Fh_YamagataMasakage_R37Crit22',false,0.267,0.467,0,0.8},critical_3={'Fh_YamagataMasakage_R37Crit32',false,0.267,0.467,0,0.8},death={'Fh_YamagataMasakage_R37Death',false,4.5},['ability_b20_rock_rush']={'Fh_YamagataMasakage_R37RockA',false},['ability_b20_ruin_wave']={'Fh_YamagataMasakage_R37WaveA',false},['ability_b20_red_charge']={'Fh_YamagataMasakage_R37ChargeA',false}}},
    uesugi_kenshin={idle='Fh_UesugiKenshin_R37Idle4',idle_2='Fh_UesugiKenshin_R37Idle6',idle_3='Fh_UesugiKenshin_R37Idle10',move='Fh_UesugiKenshin_R37Run4',hit='Fh_UesugiKenshin_R37Hit',cast='Fh_UesugiKenshin_R37CastA',cast_start=0,cast_end=0.8,
      attack='Fh_UesugiKenshin_R37AtkA2',critical='Fh_UesugiKenshin_R37Crit12',impact=0.267,contact=0.467,attack_start=0,attack_end=0.8,critical_impact=0.267,critical_contact=0.467,critical_start=0,critical_end=0.8,
      extra={attack_2={'Fh_UesugiKenshin_R37AtkB2',false,0.267,0.467,0,0.8},attack_3={'Fh_UesugiKenshin_R37AtkC2',false,0.267,0.467,0,0.8},critical_2={'Fh_UesugiKenshin_R37Crit22',false,0.267,0.467,0,0.8},critical_3={'Fh_UesugiKenshin_R37Crit32',false,0.267,0.467,0,0.8},death={'Fh_UesugiKenshin_R37Death',false,4.5},['ability_b32_divine_slash']={'Fh_UesugiKenshin_R37SlashA',false},['ability_b32_divine_flash']={'Fh_UesugiKenshin_R37FlashA',false},['ability_b32_war_god']={'Fh_UesugiKenshin_R37WargodA',false},['ability_b32_bishamonten']={'Fh_UesugiKenshin_R37BishamonA',false}}},
    oda_nobunaga={idle='Fh_OdaNobunaga_R37Idle4',idle_2='Fh_OdaNobunaga_R37Idle6',idle_3='Fh_OdaNobunaga_R37Idle10',move='Fh_OdaNobunaga_R37Run4',hit='Fh_OdaNobunaga_R37Hit',cast='Fh_OdaNobunaga_R37CastA',cast_start=0,cast_end=0.8,
      attack='Fh_OdaNobunaga_R37AtkA2',critical='Fh_OdaNobunaga_R37Crit12',impact=0.267,contact=0.467,attack_start=0,attack_end=0.8,critical_impact=0.267,critical_contact=0.467,critical_start=0,critical_end=0.8,
      extra={attack_2={'Fh_OdaNobunaga_R37AtkB2',false,0.267,0.467,0,0.8},attack_3={'Fh_OdaNobunaga_R37AtkC2',false,0.267,0.467,0,0.8},critical_2={'Fh_OdaNobunaga_R37Crit22',false,0.267,0.467,0,0.8},critical_3={'Fh_OdaNobunaga_R37Crit32',false,0.267,0.467,0,0.8},death={'Fh_OdaNobunaga_R37Death',false,4.5},['ability_a25_lightning_lure']={'Fh_OdaNobunaga_R37LureA',false},['ability_a25_calamity_thorns']={'Fh_OdaNobunaga_R37ThornsA',false},['ability_a25_crimson_barrier']={'Fh_OdaNobunaga_R37BarrierA',false}}},
    shima_sakon={idle='Fh_ShimaSakon_R37Idle4',idle_2='Fh_ShimaSakon_R37Idle6',idle_3='Fh_ShimaSakon_R37Idle10',move='Fh_ShimaSakon_R37Run4',hit='Fh_ShimaSakon_R37Hit',cast='Fh_ShimaSakon_R37CastA',cast_start=0,cast_end=0.8,
      attack='Fh_ShimaSakon_R37AtkA2',critical='Fh_ShimaSakon_R37Crit12',impact=0.267,contact=0.467,attack_start=0,attack_end=0.8,critical_impact=0.267,critical_contact=0.467,critical_start=0,critical_end=0.8,
      extra={attack_2={'Fh_ShimaSakon_R37AtkB2',false,0.267,0.467,0,0.8},attack_3={'Fh_ShimaSakon_R37AtkC2',false,0.267,0.467,0,0.8},critical_2={'Fh_ShimaSakon_R37Crit22',false,0.267,0.467,0,0.8},critical_3={'Fh_ShimaSakon_R37Crit32',false,0.267,0.467,0,0.8},death={'Fh_ShimaSakon_R37Death',false,4.5},['ability_a35_flame_raid']={'Fh_ShimaSakon_R37RaidA',false},['ability_a35_sealing_blaze']={'Fh_ShimaSakon_R37SealA',false},['ability_a35_scorching_fire']={'Fh_ShimaSakon_R37ScorchA',false}}},
    tachibana_ginchiyo={idle='Fh_TachibanaGinchiyo_R37Idle4',idle_2='Fh_TachibanaGinchiyo_R37Idle6',idle_3='Fh_TachibanaGinchiyo_R37Idle10',move='Fh_TachibanaGinchiyo_R37Run4',hit='Fh_TachibanaGinchiyo_R37Hit',cast='Fh_TachibanaGinchiyo_R37CastA',cast_start=0,cast_end=0.8,
      attack='Fh_TachibanaGinchiyo_R37AtkA2',critical='Fh_TachibanaGinchiyo_R37Crit12',impact=0.267,contact=0.467,attack_start=0,attack_end=0.8,critical_impact=0.267,critical_contact=0.467,critical_start=0,critical_end=0.8,
      extra={attack_2={'Fh_TachibanaGinchiyo_R37AtkB2',false,0.267,0.467,0,0.8},attack_3={'Fh_TachibanaGinchiyo_R37AtkC2',false,0.267,0.467,0,0.8},critical_2={'Fh_TachibanaGinchiyo_R37Crit22',false,0.267,0.467,0,0.8},critical_3={'Fh_TachibanaGinchiyo_R37Crit32',false,0.267,0.467,0,0.8},death={'Fh_TachibanaGinchiyo_R37Death',false,4.5},['ability_c09_white_heat']={'Fh_TachibanaGinchiyo_R37HeatA',false},['ability_c09_ice_soul_dance']={'Fh_TachibanaGinchiyo_R37DanceA',false},['ability_c09_armor_break']={'Fh_TachibanaGinchiyo_R37ArmorA',false}}},
    akechi_mitsuhide={idle='Fh_AkechiMitsuhide_R38Idle4',idle_2='Fh_AkechiMitsuhide_R38Idle6',idle_3='Fh_AkechiMitsuhide_R38Idle10',move='Fh_AkechiMitsuhide_R38Run4',hit='Fh_AkechiMitsuhide_R38Hit',cast='Fh_AkechiMitsuhide_R38CastA',cast_start=0,cast_end=0.8,
      attack='Fh_AkechiMitsuhide_R38AtkA2',critical='Fh_AkechiMitsuhide_R38Crit12',impact=0.267,contact=0.467,attack_start=0,attack_end=0.8,critical_impact=0.267,critical_contact=0.467,critical_start=0,critical_end=0.8,
      extra={attack_2={'Fh_AkechiMitsuhide_R38AtkB2',false,0.267,0.467,0,0.8},attack_3={'Fh_AkechiMitsuhide_R38AtkC2',false,0.267,0.467,0,0.8},critical_2={'Fh_AkechiMitsuhide_R38Crit22',false,0.267,0.467,0,0.8},critical_3={'Fh_AkechiMitsuhide_R38Crit32',false,0.267,0.467,0,0.8},death={'Fh_AkechiMitsuhide_R38Death',false,4.5},['ability_c01_blood_blade']={'Fh_AkechiMitsuhide_R38BloodbladeA',false},['ability_c01_ground_flame']={'Fh_AkechiMitsuhide_R38GroundflameA',false},['ability_c01_blood_flame']={'Fh_AkechiMitsuhide_R38BloodflameA',false},['ability_c01_honnoji']={'Fh_AkechiMitsuhide_R38HonnojiA',false}}},
    kamiizumi_nobutsuna={idle='Fh_KamiizumiNobutsuna_R38Idle4',idle_2='Fh_KamiizumiNobutsuna_R38Idle6',idle_3='Fh_KamiizumiNobutsuna_R38Idle10',move='Fh_KamiizumiNobutsuna_R38Run4',hit='Fh_KamiizumiNobutsuna_R38Hit',cast='Fh_KamiizumiNobutsuna_R38CastA',cast_start=0,cast_end=0.8,
      attack='Fh_KamiizumiNobutsuna_R38AtkA2',critical='Fh_KamiizumiNobutsuna_R38Crit12',impact=0.267,contact=0.467,attack_start=0,attack_end=0.8,critical_impact=0.267,critical_contact=0.467,critical_start=0,critical_end=0.8,
      extra={attack_2={'Fh_KamiizumiNobutsuna_R38AtkB2',false,0.267,0.467,0,0.8},attack_3={'Fh_KamiizumiNobutsuna_R38AtkC2',false,0.267,0.467,0,0.8},critical_2={'Fh_KamiizumiNobutsuna_R38Crit22',false,0.267,0.467,0,0.8},critical_3={'Fh_KamiizumiNobutsuna_R38Crit32',false,0.267,0.467,0,0.8},death={'Fh_KamiizumiNobutsuna_R38Death',false,4.5},['ability_b35_isshun']={'Fh_KamiizumiNobutsuna_R38IsshunA',false},['ability_b35_muto_dori']={'Fh_KamiizumiNobutsuna_R38MutodoriA',false},['ability_b35_hiten']={'Fh_KamiizumiNobutsuna_R38HitenA',false}}},
    yagyu_muneyoshi={idle='Fh_YagyuMuneyoshi_R38Idle4',idle_2='Fh_YagyuMuneyoshi_R38Idle6',idle_3='Fh_YagyuMuneyoshi_R38Idle10',move='Fh_YagyuMuneyoshi_R38Run4',hit='Fh_YagyuMuneyoshi_R38Hit',cast='Fh_YagyuMuneyoshi_R38CastA',cast_start=0,cast_end=0.8,
      attack='Fh_YagyuMuneyoshi_R38AtkA2',critical='Fh_YagyuMuneyoshi_R38Crit12',impact=0.267,contact=0.467,attack_start=0,attack_end=0.8,critical_impact=0.267,critical_contact=0.467,critical_start=0,critical_end=0.8,
      extra={attack_2={'Fh_YagyuMuneyoshi_R38AtkB2',false,0.267,0.467,0,0.8},attack_3={'Fh_YagyuMuneyoshi_R38AtkC2',false,0.267,0.467,0,0.8},critical_2={'Fh_YagyuMuneyoshi_R38Crit22',false,0.267,0.467,0,0.8},critical_3={'Fh_YagyuMuneyoshi_R38Crit32',false,0.267,0.467,0,0.8},death={'Fh_YagyuMuneyoshi_R38Death',false,4.5},['ability_c24_kamitori']={'Fh_YagyuMuneyoshi_R38KamitoriA',false},['ability_c24_ukifune']={'Fh_YagyuMuneyoshi_R38UkifuneA',false},['ability_c24_zenken']={'Fh_YagyuMuneyoshi_R38ZenkenA',false},['ability_c24_last_life']={'Fh_YagyuMuneyoshi_R38LastlifeA',false}}},
    katakura_kagetsuna={idle='Fh_KatakuraKagetsuna_R38Idle4',idle_2='Fh_KatakuraKagetsuna_R38Idle6',idle_3='Fh_KatakuraKagetsuna_R38Idle10',move='Fh_KatakuraKagetsuna_R38Run4',hit='Fh_KatakuraKagetsuna_R38Hit',cast='Fh_KatakuraKagetsuna_R38CastA',cast_start=0,cast_end=0.8,
      attack='Fh_KatakuraKagetsuna_R38AtkA2',critical='Fh_KatakuraKagetsuna_R38Crit12',impact=0.267,contact=0.467,attack_start=0,attack_end=0.8,critical_impact=0.267,critical_contact=0.467,critical_start=0,critical_end=0.8,
      extra={attack_2={'Fh_KatakuraKagetsuna_R38AtkB2',false,0.267,0.467,0,0.8},attack_3={'Fh_KatakuraKagetsuna_R38AtkC2',false,0.267,0.467,0,0.8},critical_2={'Fh_KatakuraKagetsuna_R38Crit22',false,0.267,0.467,0,0.8},critical_3={'Fh_KatakuraKagetsuna_R38Crit32',false,0.267,0.467,0,0.8},death={'Fh_KatakuraKagetsuna_R38Death',false,4.5},['ability_b14_iai_slash']={'Fh_KatakuraKagetsuna_R38IaiA',false},['ability_b14_shadow_tactics']={'Fh_KatakuraKagetsuna_R38ShadowtacticsA',false},['ability_b14_shadow_cut']={'Fh_KatakuraKagetsuna_R38ShadowcutA',false},['ability_b14_temporary_night']={'Fh_KatakuraKagetsuna_R38NightA',false}}},
    tachibana_dosetsu={idle='Fh_TachibanaDosetsu_R38Idle4',idle_2='Fh_TachibanaDosetsu_R38Idle6',idle_3='Fh_TachibanaDosetsu_R38Idle10',move='Fh_TachibanaDosetsu_R38Run4',hit='Fh_TachibanaDosetsu_R38Hit',cast='Fh_TachibanaDosetsu_R38CastA',cast_start=0,cast_end=0.8,
      attack='Fh_TachibanaDosetsu_R38AtkA2',critical='Fh_TachibanaDosetsu_R38Crit12',impact=0.267,contact=0.467,attack_start=0,attack_end=0.8,critical_impact=0.267,critical_contact=0.467,critical_start=0,critical_end=0.8,
      extra={attack_2={'Fh_TachibanaDosetsu_R38AtkB2',false,0.267,0.467,0,0.8},attack_3={'Fh_TachibanaDosetsu_R38AtkC2',false,0.267,0.467,0,0.8},critical_2={'Fh_TachibanaDosetsu_R38Crit22',false,0.267,0.467,0,0.8},critical_3={'Fh_TachibanaDosetsu_R38Crit32',false,0.267,0.467,0,0.8},death={'Fh_TachibanaDosetsu_R38Death',false,4.5},['ability_c07_heaven_thunder']={'Fh_TachibanaDosetsu_R38HeaventhunderA',false},['ability_c07_thunder_shackle']={'Fh_TachibanaDosetsu_R38ShackleA',false},['ability_c07_thunderbolt']={'Fh_TachibanaDosetsu_R38ThunderboltA',false},['ability_c07_raijin_wrath']={'Fh_TachibanaDosetsu_R38RaijinA',false},['ability_c07_magic_shield']={'Fh_TachibanaDosetsu_R38ShieldA',false},['ability_c07_storm_move']={'Fh_TachibanaDosetsu_R38StormA',false}}},
    miyamoto_musashi={idle='Fh_MiyamotoMusashi_R39Idle4',idle_2='Fh_MiyamotoMusashi_R39Idle6',idle_3='Fh_MiyamotoMusashi_R39Idle10',move='Fh_MiyamotoMusashi_R39Run4',hit='Fh_MiyamotoMusashi_R39Hit',cast='Fh_MiyamotoMusashi_R39CastA',cast_start=0,cast_end=0.8,
      attack='Fh_MiyamotoMusashi_R39AtkA2',critical='Fh_MiyamotoMusashi_R39Crit12',impact=0.267,contact=0.467,attack_start=0,attack_end=0.8,critical_impact=0.267,critical_contact=0.467,critical_start=0,critical_end=0.8,
      extra={attack_2={'Fh_MiyamotoMusashi_R39AtkB2',false,0.267,0.467,0,0.8},attack_3={'Fh_MiyamotoMusashi_R39AtkC2',false,0.267,0.467,0,0.8},critical_2={'Fh_MiyamotoMusashi_R39Crit22',false,0.267,0.467,0,0.8},critical_3={'Fh_MiyamotoMusashi_R39Crit32',false,0.267,0.467,0,0.8},death={'Fh_MiyamotoMusashi_R39Death',false,4.5},['ability_c21_crescent_slash']={'Fh_MiyamotoMusashi_R39CrescentA',false},['ability_c21_chain_breaker']={'Fh_MiyamotoMusashi_R39ChainA',false},['ability_c21_two_heavens']={'Fh_MiyamotoMusashi_R39TwoheavensA',false},['ability_c21_soaring_quake']={'Fh_MiyamotoMusashi_R39SoaringA',false}}},
    mori_ranmaru={idle='Fh_MoriRanmaru_R39Idle4',idle_2='Fh_MoriRanmaru_R39Idle6',idle_3='Fh_MoriRanmaru_R39Idle10',move='Fh_MoriRanmaru_R39Run4',hit='Fh_MoriRanmaru_R39Hit',cast='Fh_MoriRanmaru_R39CastA',cast_start=0,cast_end=0.8,
      attack='Fh_MoriRanmaru_R39AtkA2',critical='Fh_MoriRanmaru_R39Crit12',impact=0.267,contact=0.467,attack_start=0,attack_end=0.8,critical_impact=0.267,critical_contact=0.467,critical_start=0,critical_end=0.8,
      extra={attack_2={'Fh_MoriRanmaru_R39AtkB2',false,0.267,0.467,0,0.8},attack_3={'Fh_MoriRanmaru_R39AtkC2',false,0.267,0.467,0,0.8},critical_2={'Fh_MoriRanmaru_R39Crit22',false,0.267,0.467,0,0.8},critical_3={'Fh_MoriRanmaru_R39Crit32',false,0.267,0.467,0,0.8},death={'Fh_MoriRanmaru_R39Death',false,4.5},['ability_a31_echoing_rain']={'Fh_MoriRanmaru_R39EchoA',false},['ability_a31_shunpo']={'Fh_MoriRanmaru_R39ShunpoA',false},['ability_a31_storm_arrow']={'Fh_MoriRanmaru_R39StormA',false},['ability_a31_samidare']={'Fh_MoriRanmaru_R39SamidareA',false}}},
    naoe_kanetsugu={idle='Fh_NaoeKanetsugu_R39Idle4',idle_2='Fh_NaoeKanetsugu_R39Idle6',idle_3='Fh_NaoeKanetsugu_R39Idle10',move='Fh_NaoeKanetsugu_R39Run4',hit='Fh_NaoeKanetsugu_R39Hit',cast='Fh_NaoeKanetsugu_R39CastA',cast_start=0,cast_end=0.8,
      attack='Fh_NaoeKanetsugu_R39AtkA2',critical='Fh_NaoeKanetsugu_R39Crit12',impact=0.267,contact=0.467,attack_start=0,attack_end=0.8,critical_impact=0.267,critical_contact=0.467,critical_start=0,critical_end=0.8,
      extra={attack_2={'Fh_NaoeKanetsugu_R39AtkB2',false,0.267,0.467,0,0.8},attack_3={'Fh_NaoeKanetsugu_R39AtkC2',false,0.267,0.467,0,0.8},critical_2={'Fh_NaoeKanetsugu_R39Crit22',false,0.267,0.467,0,0.8},critical_3={'Fh_NaoeKanetsugu_R39Crit32',false,0.267,0.467,0,0.8},death={'Fh_NaoeKanetsugu_R39Death',false,4.5},['ability_b36_footsteps']={'Fh_NaoeKanetsugu_R39FootstepsA',false},['ability_b36_heart_fence']={'Fh_NaoeKanetsugu_R39FenceA',false},['ability_b36_seven_spears']={'Fh_NaoeKanetsugu_R39SpearsA',false},['ability_b36_aizen_myoo']={'Fh_NaoeKanetsugu_R39AizenA',false}}},
    okuma_tomohide={idle='Fh_OkumaTomohide_R35Idle4',idle_2='Fh_OkumaTomohide_R35Idle6',idle_3='Fh_OkumaTomohide_R35Idle10',move='Fh_OkumaTomohide_R35Run4',hit='Mx_Axe2_Hit',cast='Mx_Axe2_Slash',cast_start=0.1,cast_end=0.6,attack='Fh_OkumaTomohide_R35AtkA2',critical='Fh_OkumaTomohide_R35Crit12',impact=0.3,contact=0.5,attack_start=0,attack_end=0.8,critical_impact=0.3,critical_contact=0.5,critical_start=0,critical_end=0.8,
      extra={attack_2={'Fh_OkumaTomohide_R35AtkB2',false,0.3,0.5,0,0.8},attack_3={'Fh_OkumaTomohide_R35AtkC2',false,0.3,0.5,0,0.8},critical_2={'Fh_OkumaTomohide_R35Crit22',false,0.3,0.5,0,0.8},critical_3={'Fh_OkumaTomohide_R35Crit32',false,0.3,0.5,0,0.8},['ability_b26_blood_fury']={'Mx_Axe2_Battlecry',false},['ability_b26_charging_wave']={'Mx_Axe2_Channel',false},['ability_b26_release_wave']={'Mx_Axe2_Swing',false},['ability_b26_unstoppable']={'Mx_Axe2_Charge',false}}},
    -- 2026-11-16 方向卡（A 轉巡檢「連鞘握刀」，使用者同意 Grok 重拍）：FlowHMR 動作組取代 Mixamo 通用片（Q 的雙手施法片讓刀
    -- 橫穿過腰，看起來像連鞘握著）。普攻三種橫斬、暴擊三種燕返、W 揮刀放飛燕、R 拔刀一閃後收刀；右手單手持刀。
    -- 佐佐木雙手長刀作品集風（使用者 2026-12-14「佐佐木小次郎 改成雙手長刀」；B reel26，weapon-in-mocap 補充二十四）：全部槽換成雙手長刀原片，
    -- 舊單手片（Idle、AttackM、Critical 等）不再綁定；move 原本借 Jog_Fwd_Loop，改用自己的 R26Run4。
    -- 普攻中幅、爆擊重砍（B 12-16，使用者「後搖刀子卡在空中」「爆擊有個動作刀子反方向往上」「爆擊應該要用力砍動作大」）：實錄的命中火花在出手（impact）後約 0.13 秒出現：impact＝刀已砍到水平以下那格−0.133 秒，contact＝impact＋0.2 秒（讓這段以 1 倍速播），end＝砍到那格＋0.07～0.1 秒後接待機。普攻 AtkU1 斜斬／U2 橫斬／U3 反手斬（片頭由待機融入舉刀）；爆擊 CritX 站直高舉過頂再沉身重劈、CritH 提膝大劈、CritS3 燕返躍起下劈，前搖 ≤1.8 倍。
    sasaki_kojiro={idle='Fh_SasakiKojiro_R26Idle4',idle_2='Fh_SasakiKojiro_R26Idle6',idle_3='Fh_SasakiKojiro_R26Idle10',move='Fh_SasakiKojiro_R26Run4',hit='Fh_SasakiKojiro_R26Hit',cast='Fh_SasakiKojiro_R26Cast',
      attack='Fh_SasakiKojiro_R26AtkU1',critical='Fh_SasakiKojiro_R26CritX',impact=0.433,contact=0.633,attack_start=0.033,attack_end=0.667,critical_impact=0.433,critical_contact=0.633,critical_start=0,critical_end=0.667,cast_start=0,cast_end=0.3,
      extra={attack_2={'Fh_SasakiKojiro_R26AtkU2',false,0.398,0.598,0,0.6},attack_3={'Fh_SasakiKojiro_R26AtkW1',false,0.433,0.633,0.033,0.933},critical_2={'Fh_SasakiKojiro_R26CritH',false,0.6,0.8,0,0.833},critical_3={'Fh_SasakiKojiro_R26CritS3',false,0.433,0.633,0.033,0.667},death={'Fh_SasakiKojiro_R26Death',false,3.7},
        ['ability_c22_dream_mist']={'Fh_SasakiKojiro_R26Mist',false},['ability_c22_flying_swallow']={'Fh_SasakiKojiro_R26Swallow',false},['ability_c22_ganryu']={'Fh_SasakiKojiro_R26Ganryu',false},['ability_c22_swallow_nest']={'Fh_SasakiKojiro_R26Nest2',false}}},
    otani_yoshitsugu={idle='Fh_OtaniYoshitsugu_IdleQA',idle_2='Fh_OtaniYoshitsugu_Idle6QA',idle_3='Fh_OtaniYoshitsugu_Idle10QA',cast='Mx_Throw_Short',cast_start=0.3,cast_end=0.6,attack='Fh_OtaniYoshitsugu_AttackQ2A',critical='Mx_Throw_Short',impact=0.6,
      extra={death={'Mx_Death_Back',false},['ability_a12_awe']={'Mx_Cast_Two',false},['ability_a12_insight_flash']={'Mx_Cast_Two',false},['ability_a12_mystic_arrow']={'Mx_Throw',false},['ability_a12_mystic_pierce']={'Mx_Battlecry',false},['ability_a12_mystic_possession']={'Mx_Channel',false}}},
    -- 前田利家十文字槍作品集風（B 12-18 reel34，巡檢派工；方向：重、大幅、加賀之槍）。普攻 高舉砸地／大橫掃／弓步直刺，爆擊 頭頂一輪後斜砸／躍起落地下刺／轉身一圈接直刺。
    -- 遊戲在攻擊開始約 0.5 秒命中，六招的命中格（contact）都放在 0.5 秒；新英雄設定檔（槍在掌內轉、手腕 60／80）。
    maeda_toshiie={idle='Fh_MaedaToshiie_R34Idle4',idle_2='Fh_MaedaToshiie_R34Idle6',idle_3='Fh_MaedaToshiie_R34Idle10',move='Fh_MaedaToshiie_R34Run4',hit='Fh_MaedaToshiie_R34Hit',cast='Fh_MaedaToshiie_R34CastA',
      attack='Fh_MaedaToshiie_R34SmashA',critical='Fh_MaedaToshiie_R34CritA',impact=0.3,contact=0.5,attack_start=0,attack_end=0.9,critical_impact=0.3,critical_contact=0.5,critical_start=0,critical_end=1.1,cast_start=0,cast_end=0.8,
      extra={attack_2={'Fh_MaedaToshiie_R34SweepA',false,0.3,0.5,0,1.0},attack_3={'Fh_MaedaToshiie_R34ThrustA',false,0.3,0.5,0,0.867},
        critical_2={'Fh_MaedaToshiie_R34CritB',false,0.3,0.5,0,0.933},critical_3={'Fh_MaedaToshiie_R34CritC',false,0.3,0.5,0,0.933},death={'Fh_MaedaToshiie_R34Death',false,4.5},
        ['ability_a14_impact_spear']={'Fh_MaedaToshiie_R34ImpactA',false},['ability_a14_divine_strike']={'Fh_MaedaToshiie_R34DivineA',false},['ability_a14_spear_fury']={'Fh_MaedaToshiie_R34FuryA',false}}},
    kojima_sadaoki={idle='Fh_KojimaSadaoki_R35Idle4',idle_2='Fh_KojimaSadaoki_R35Idle6',idle_3='Fh_KojimaSadaoki_R35Idle10',move='Fh_KojimaSadaoki_R35Run4',hit='Fh_KojimaSadaoki_HitJ5',cast='Fh_KojimaSadaoki_CastJ5R',
      attack='Fh_KojimaSadaoki_R35AtkA2',critical='Fh_KojimaSadaoki_R35Crit12',impact=0.267,contact=0.467,attack_start=0,attack_end=0.8,critical_impact=0.267,critical_contact=0.467,critical_start=0,critical_end=0.8,cast_start=0,cast_end=0.5,
      extra={attack_2={'Fh_KojimaSadaoki_R35AtkB2',false,0.267,0.467,0,0.8},attack_3={'Fh_KojimaSadaoki_R35AtkC2',false,0.267,0.467,0,0.8},critical_2={'Fh_KojimaSadaoki_R35Crit22',false,0.267,0.467,0,0.8},critical_3={'Fh_KojimaSadaoki_R35Crit32',false,0.267,0.467,0,0.8},death={'Fh_KojimaSadaoki_Death',false},['ability_b27_horsemanship']={'Fh_KojimaSadaoki_Horsemanship',false},['ability_b27_mighty_strike']={'Fh_KojimaSadaoki_MightyStrike',false},['ability_b27_fearless_charge']={'Fh_KojimaSadaoki_FearlessCharge',false},['ability_b27_rending_blade']={'Fh_KojimaSadaoki_RendingBlade',false}}},
    shimazu_yoshihiro={idle='Fh_ShimazuYoshihiro_R35Idle4',idle_2='Fh_ShimazuYoshihiro_R35Idle6',idle_3='Fh_ShimazuYoshihiro_R35Idle10',move='Fh_ShimazuYoshihiro_R35Run4',hit='Mx_Axe2_Hit',cast='Mx_Axe2_Slash',cast_start=0.1,cast_end=0.6,attack='Fh_ShimazuYoshihiro_R35AtkA2',critical='Fh_ShimazuYoshihiro_R35Crit12',impact=0.267,contact=0.467,attack_start=0,attack_end=0.8,critical_impact=0.267,critical_contact=0.467,critical_start=0,critical_end=0.867,
      extra={attack_2={'Fh_ShimazuYoshihiro_R35AtkB2',false,0.267,0.467,0,0.8},attack_3={'Fh_ShimazuYoshihiro_R35AtkC2',false,0.267,0.467,0,0.8},critical_2={'Fh_ShimazuYoshihiro_R35Crit22',false,0.267,0.467,0,0.733},critical_3={'Fh_ShimazuYoshihiro_R35Crit32',false,0.267,0.467,0,0.8},['ability_c03_iron_hammer']={'Mx_Axe2_Slash',false},['ability_c03_iron_shirt']={'Mx_Axe2_Battlecry',false},['ability_c03_quake_axe']={'Mx_Axe2_Swing',false}}},
    maeda_keiji={idle='Idle_Loop',cast='Mx_Throw_Short',cast_start=0.3,cast_end=0.6,attack='Fh_MaedaKeiji_AttackHB',critical='Mx_Sweep',impact=0.6,contact=0.74,critical_impact=0.35,critical_contact=0.58,
      extra={death={'Mx_Death_Back',false},['ability_c05_flash_thunder']={'Mx_Channel',false},['ability_c05_matsukaze']={'Mx_Battlecry',false},['ability_c05_thunder_dance']={'Mx_Spear_Upward',false}}},
    -- 濃姬雙短銃作品集風（B 12-18 reel33，巡檢派工；普攻 右手射／左手射／右射左戒備，爆擊 轉身甩槍射／滑步雙槍齊射（左槍出彈）／躍起向下射）。開槍格一律 0.2 秒（遊戲在攻擊開始後 0.2 秒出彈），後座為合成（styles.RECOIL_CLIP）；
    -- 哪隻手開槍寫在 DefaultGame.ini [OmMuzzleHand]（左：普攻 2、爆擊 2），子彈從那把槍飛出。施法 雙槍交叉面前；亂射 張臂旋轉；火藥踢 高踢；焦熱彈 前傾拋擲。
    nohime={idle='Fh_Nohime_R33Idle4',idle_2='Fh_Nohime_R33Idle6',idle_3='Fh_Nohime_R33Idle10',move='Fh_Nohime_R33Run4',hit='Fh_Nohime_R33Hit',cast='Fh_Nohime_R33CastA',
      attack='Fh_Nohime_R33AtkA',critical='Fh_Nohime_R33CritA',impact=0.2,contact=0.4,attack_start=0,attack_end=0.767,critical_impact=0.2,critical_contact=0.4,critical_start=0,critical_end=0.733,cast_start=0,cast_end=0.3,
      extra={attack_2={'Fh_Nohime_R33AtkB',false,0.2,0.4,0,0.733},attack_3={'Fh_Nohime_R33AtkC',false,0.2,0.4,0,0.733},
        critical_2={'Fh_Nohime_R33CritB',false,0.2,0.4,0,0.9},critical_3={'Fh_Nohime_R33CritC',false,0.2,0.4,0,0.833},death={'Fh_Nohime_R33DeathA',false,4.5},
        ['ability_a26_powder_kick']={'Fh_Nohime_R33KickA',false},['ability_a26_scorching_bomb']={'Fh_Nohime_R33BombA',false},['ability_a26_volley']={'Fh_Nohime_R33VolleyA',false}}},
    -- Lane minions (templates/world_units.lua): weapons hang on their backs like the heroes'.
    minion_ashigaru={idle='Idle_Loop',attack='Sword_Attack',critical='Sword_Attack',impact=0.5},
    minion_archer={idle='Idle_Loop',attack='Mx_Throw_Short',critical='Mx_Throw_Short',impact=0.6},
    minion_siege={idle='Idle_Loop',attack='Punch_Cross',critical='Punch_Cross',impact=0.4},
    -- Neutral jungle camps (templates/world_units.lua): kappa members, tengu guardians, oni epic.
    jungle_kappa={idle='Idle_Loop',attack='Punch_Cross',critical='Punch_Cross',impact=0.4},
    jungle_tengu={idle='Idle_Loop',attack='Sword_Attack',critical='Sword_Attack',impact=0.5},
    jungle_oni={idle='Idle_Loop',attack='Sword_Attack',critical='Punch_Cross',impact=0.65},
  }
  -- Held weapons: a separate generated static model (omfue/SourceArt/Structures/TripoStaticV1/<mesh>/,
  -- import_character_sources --source-set tripo_static_v1) attached to a hand bone of the empty-handed body,
  -- so the rig and its clips never deform a weapon. Grip placement is relative to the hand bone
  -- (Om.Runtime.NativeHeroEquipment checks the weapon follows that hand through idle/move/attack/cast).
  -- Every model is a Tripo export laid along X (100 cm long, centred on X=0, the grip end at -X) with its
  -- pivot on the bottom face (center_z = half its height). length scales it to a share of the 100 cm body;
  -- grip is where the fist closes, as a fraction of the length from the centre (-0.5 = the very end).
  -- Blades, hafts and bows run through the fist; a gun lies along the fingers so its barrel points where the arm aims.
  -- The tip always leaves on the thumb side. The game carries this ideal hand frame onto each rig's own fist (knuckle
  -- line, palm; omfue OmFistGrip.h) and closes the fingers on the weapon; the flip that used to turn some tips to the
  -- other side made up for the rigs' rolled hand bones (使用者 2026-11-15「所有角色的武器都拿歪了」).
  -- material names a build-time colour variant (manifest recolors, scripts/recolor_characters.lua): the dark iron
  -- axe and black-lacquered spear are lightened ('bright') and made a little larger so they read at MOBA distance.
  -- 使用者 2026-11-18「縮小遊戲武器」: length/grip set to the source videos' proportion (whole length / head height, within
  -- 10%; flowhmr_weapon_check.py summary.size, docs/character_pipeline/weapon-groups.md). Grips from each weapon session's
  -- measurement (fist clear of a katana's guard; a gun's two hands, about 19 cm apart). Unmeasured heroes take their group's.
  local weapons={
    saika_magoichi={mesh='weapon_matchlock',hand='hand_r',length=0.44,grip=-0.09,center_z=13.3,along='fingers'},
    -- sets: a slot set's own weapon (attachment <set>_weapon), worn by the held one while the set plays.
    date_masamune={mesh='weapon_katana',hand='hand_r',length=0.46,grip=-0.27,center_z=6.0,roll=180,
      -- grip_turn (B 2026-11-30, 巡檢, weapon-in-mocap.md 2.7 第十二段): the katana turned in the fist about the palm by the
      -- mean hand-in-forearm turn of the mesh-fitted clips (99.5 degrees; the game's grip held the blade that far off how
      -- the video's hand holds it): rotation replaces grip_transform's, axes (rows) turn its translation about the palm.
      grip_turn={rotation={49.3822,-65.4865,21.5532},axes={{0.04133,-0.961942,0.270109},{0.79478,-0.132176,-0.59233},{0.605489,0.239158,0.759069}}},
      -- grip_clips (B 2026-12-01, 巡檢, weapon-in-mocap.md 第十三段補充): the clips shot with the handshake grip (KY: the blade
      -- about 31 degrees off the forearm, the grip above 56) hold the katana that way, the grip_turn fitted to CriticalKY,
      -- Critical3KY2, Attack3KY and IdleKY (wrist bend 42 -> 17 degrees). scripts/flowhmr_clip.lua retargets those clips with
      -- it; the game eases the held weapon to it over the clip switch (AOmAnimatedUnitActor NativeWeaponGrips).
      grip_clips={{grip_turn={rotation={29.1429,-89.7526,30.8733},axes={{0.511332,-0.859375,0.003771},{0.420197,0.246186,-0.8734},{0.74965,0.448181,0.486989}}},
        clips={'Fh_DateMasamune_CriticalKY','Fh_DateMasamune_Critical3KY2','Fh_DateMasamune_AttackKY','Fh_DateMasamune_Attack3KY','Fh_DateMasamune_IdleKY','Fh_DateMasamune_Idle6KY','Fh_DateMasamune_DashKY','Fh_DateMasamune_DeathKY','Fh_DateMasamune_Critical3KY','Fh_DateMasamune_AttackKY14','Fh_DateMasamune_CriticalKY14'}}},
      -- 使用者 2026-11-23「要一手拿槍一手拿刀，平時用刀砍人，開大時用槍攻擊人」: the gun (a one-handed flintlock, the
      -- grip of 濃姬's) is held in the left hand all the time (weapon_l); 種子島's gun clips fire it.
      sets={gun={mesh='weapon_flintlock',hand='hand_l',length=0.32,grip=-0.32,center_z=20,along='fingers',offhand=true},
        -- 騎馬時開大：背上的長火槍，跟雜賀同一支模型與握法，沿槍身再長一點。
        mgun={mesh='weapon_matchlock',hand='hand_r',length=0.44,grip=-0.09,center_z=13.3,along='fingers',mounted='gun'}}},
    asai_nagamasa={mesh='weapon_katana',hand='hand_r',length=0.42,grip=-0.27,center_z=6.0,roll=180},
    murakami_yoshikiyo={mesh='weapon_war_axe',hand='hand_r',length=0.68,grip=-0.2,center_z=20.4,material={slot='tripo_mat_a262ff90',variant='bright'}},
    honda_tadakatsu={mesh='weapon_tonbokiri',hand='hand_r',length=1.09,grip=-0.09,center_z=3.3,material={slot='tripo_mat_c3c8b4ec',variant='bright'}},
    -- grip -0.35 -> -0.05 (B 2026-12-17, 2nd batch): the source holds it mid-shaft (front hand about 54% from the butt); -0.35 put both hands on the butt cap.
    sanada_yukimura={mesh='weapon_jumonji',hand='hand_r',length=1.22,grip=-0.05,center_z=10.3},
    inahime={mesh='weapon_yumi',hand='hand_l',length=1.25,grip=-0.05,center_z=9.0,twist=40,roll=180},
    -- A bow's string is on its +Z side (the limbs bulge toward its bottom face): roll=180 turns the string to the palm,
    -- toward the archer, and the back of the bow out (使用者 2026-11-15「玉子的弓拿反了」).
    tamako={mesh='weapon_hankyu',hand='hand_l',length=0.57,grip=0,center_z=10.1,roll=180},
    -- The eleventh-of-November heroes share the existing weapon models.
    sasaki_kojiro={mesh='weapon_katana',hand='hand_r',length=0.41,grip=-0.27,center_z=6.0,roll=180},
    tokugawa_ieyasu={mesh='weapon_katana',hand='hand_r',length=0.51,grip=-0.27,center_z=6.0,roll=180},
    oda_nobunaga={mesh='weapon_katana',hand='hand_r',length=0.52,grip=-0.27,center_z=6.0,roll=180},
    shima_sakon={mesh='weapon_katana',hand='hand_r',length=0.53,grip=-0.27,center_z=6.0,roll=180},
    tachibana_ginchiyo={mesh='weapon_katana',hand='hand_r',length=0.51,grip=-0.27,center_z=6.0,roll=180},
    akechi_mitsuhide={mesh='weapon_katana',hand='hand_r',length=0.52,grip=-0.27,center_z=6.0,roll=180},
    kamiizumi_nobutsuna={mesh='weapon_katana',hand='hand_r',length=0.52,grip=-0.27,center_z=6.0,roll=180},
    yagyu_muneyoshi={mesh='weapon_katana',hand='hand_r',length=0.52,grip=-0.27,center_z=6.0,roll=180},
    katakura_kagetsuna={mesh='weapon_katana',hand='hand_r',length=0.52,grip=-0.27,center_z=6.0,roll=180},
    tachibana_dosetsu={mesh='weapon_katana',hand='hand_r',length=0.52,grip=-0.27,center_z=6.0,roll=180},
    miyamoto_musashi={mesh='weapon_katana',hand='hand_r',length=0.52,grip=-0.27,center_z=6.0,roll=180},
    mori_ranmaru={mesh='weapon_katana',hand='hand_r',length=0.52,grip=-0.27,center_z=6.0,roll=180},
    naoe_kanetsugu={mesh='weapon_katana',hand='hand_r',length=0.52,grip=-0.27,center_z=6.0,roll=180},
    sakakibara_yasumasa={mesh='weapon_katana',hand='hand_r',length=0.52,grip=-0.27,center_z=6.0,roll=180},
    akechi_hidemitsu={mesh='weapon_katana',hand='hand_r',length=0.52,grip=-0.27,center_z=6.0,roll=180},
    yamagata_masakage={mesh='weapon_katana',hand='hand_r',length=0.51,grip=-0.27,center_z=6.0,roll=180},
    -- 使用者 2026-11-15「上杉謙信沒拿刀」: the first-version body swings Mx_Sword_* empty-handed without it.
    uesugi_kenshin={mesh='weapon_katana',hand='hand_r',length=0.52,grip=-0.27,center_z=6.0,roll=180},
    -- Held in both hands (Mx_Axe2_*): the right fist is up the haft, the head on its thumb side, with room for the left below it.
    okuma_tomohide={mesh='weapon_war_axe',hand='hand_r',length=0.47,grip=-0.15,center_z=20.4},
    maeda_toshiie={mesh='weapon_jumonji',hand='hand_r',length=1.22,grip=-0.05,center_z=10.3}, -- B 12-18：原片由真田起始圖改出，同一支十文字槍同握點，照真田
    maeda_keiji={mesh='weapon_tonbokiri',hand='hand_r',length=1.09,grip=-0.09,center_z=3.3},
    kojima_sadaoki={mesh='weapon_war_axe',hand='hand_r',length=0.5,grip=-0.2,center_z=20.4},
    shimazu_yoshihiro={mesh='weapon_war_axe',hand='hand_r',length=0.39,grip=-0.15,center_z=20.4},
    -- A tanto (協調者 2026-11-21: the Jimeng takes drew it 61-70 cm, so set from the weapon itself): weapon_tanto_thin,
    -- the Tripo tanto with its blade thinned to a katana's wedge, the edge on -Z as weapon_katana's. The mesh is 98 units
    -- long (hilt -49..-12, guard -12..-10, blade -10..49). A real tanto is about 35 cm on a 170 cm person (0.23 of the head
    -- joint's height, 150 cm): on 服部's 88.9 cm that is 20.6 cm, length 0.21 (0.38 drew it 37 cm, 0.37 of his height,
    -- 協調者 2026-11-21). Held and rolled as the katana: the fist 11 units behind the guard (grip -0.23, the katana's -0.27
    -- is 12 behind its guard at -15), on the hilt's axis (center_z 9.1).
    hattori_hanzo={mesh='weapon_tanto_thin',hand='hand_r',length=0.21,grip=-0.23,center_z=9.1,roll=180},
    -- A pistol in each hand, fired in turn (attack_left, Mx_Pistol_Fire_R and _L).
    nohime={mesh='weapon_flintlock',hand='hand_r',length=0.32,grip=-0.32,center_z=20,along='fingers',both_hands=true},
  }
  -- What the game draws (使用者 2026-11-19「3d人物模型的武器被縮的太短小了 要修正」): the weapon's whole length as shown,
  -- back to the size before 2026-11-18. The table above stays the motion's length (the source videos' proportion), which
  -- the mocap (flowhmr_clip.lua weapon_spec, weapon aim, the two-handed fix, the weapon check) keeps using; the drawn mesh
  -- grows about the same grip point (grip_transform: the point (grip, 0, center_z) sits in the palm), so the fist, the
  -- shaft's line and the left hand on it stay where the motion put them. One number per hero here; a set is hero:set.
  -- A katana keeps its hilt: its drawn mesh is weapon_katana_<hero> (omfue SourceArt TripoStaticV1, blade only lengthened
  -- by target/flowhmr/land/weapon-size/make_long2.py so the whole is this length at the motion's scale); changing a
  -- katana's number needs that mesh rebuilt. Guns, spears and the bow grow along their length (the mesh's X) only
  -- (使用者 2026-11-23「3d模型的武器長度夠了，但太粗了」): the section (Y, Z) stays the motion's length, the size the fist was
  -- fitted to, and the grip point's offsets scale with their own axis, so the fist still closes on the same shaft.
  -- 使用者 2026-11-25（巡檢轉達）「武器大小要對齊原片」: the seven heroes in scope are drawn at their source videos' length
  -- (whole length / head height, the median of their clips' weapon checks; B-weapon-size-7.md), along the axis only:
  -- 本多 1.54, 真田 1.49, 雜賀 0.46 head heights; 玉子's 0.67 is the motion's length, so she has no entry.
  -- 伊達's left-hand flintlock (the gun set, worn all the time): 0.234 body heights butt to muzzle in its source clips
  -- (GunIdleG2F side-on frames; 巡檢 2026-11-29 §2.6 calibration, B-date-weapon-calibration.md). It was 0.16 (katana2h's #l
  -- checks, 0.185 head heights, measure the tracked barrel line only, without the butt that hangs back from it).
  -- The katanas' source length is the painted blade only (the black hilt is not in the mask): their hilt stays the
  -- motion's and the blade alone is scaled to the source's (伊達 k 0.981, 佐佐木 1.33 → 2.6 on 2026-12-14 for the two-handed long sword (使用者「佐佐木小次郎 改成雙手長刀」, the whole sword about 0.8 of the body; combat15/reel26/sword), 淺井 1.33; make_blade7.py, 巡檢 2026-11-25; 淺井 checked on its Attack).
  local drawn_length={inahime=1.13,saika_magoichi=0.40,honda_tadakatsu=1.19,maeda_keiji=2.2,sanada_yukimura=1.28,
    maeda_toshiie=1.7,asai_nagamasa=0.51,date_masamune=0.45,['date_masamune:gun']=0.211,['date_masamune:mgun']=0.55,sasaki_kojiro=0.50}
  -- An axe keeps its head (巡檢 2026-11-23): its head is in the section, and only its X lengthened would flatten it into a
  -- halberd. Its drawn mesh is weapon_axe_<hero> (target/flowhmr/land/axe-mesh/make_axe.py: the haft's plain part
  -- lengthened, the head 1.6 times the motion's, the grip wrap and the butt as they were), drawn at the motion's length
  -- as the katanas; changing an axe's number needs that mesh rebuilt.
  -- A pole drawn as its own weapon_tonbokiri_<hero>: the plain shaft ahead of the front hand lengthened, the grip, the butt, the
  -- head and the section kept (使用者 2026-12-17「本多忠勝的武器要再長一點點」：全長 x1.2).
  local pole_shaft_long={honda_tadakatsu=true}
  -- 戰斧四位改回原形斧、畫出長度＝動補長度（巡檢 12-19：遊戲裡斧約 1 個身高，原片約 0.4～0.7；之前的 weapon_axe_<hero> 柄拉長到
  -- 1.1／1.25 身高、斧頭 1.6 倍）。
  local axe_head_kept={}
  -- 德川作品集風（12-19）：刀不再用加長刀身的 weapon_katana_tokugawa_ieyasu（畫出 0.95），改原形刀、畫出長度＝動補長度；動補長度 0.41→0.51，
  -- 讓遊戲刀身對上原片量到的 0.53（檢查器 Idle4／Run4：原片 0.529、遊戲 0.425～0.433），同戰斧四位（使用者 11-25「畫出長度對齊原片」）。
  local katana_hilt_kept={asai_nagamasa=true,date_masamune=true,sasaki_kojiro=true}
  -- The drawn section (the mesh's Y and Z scale) where it is calibrated against the source, per hero (a set is hero:set);
  -- a hero not listed keeps the motion's length as its section, as before (使用者 2026-11-29「武器的長寬高要先校正才對」,
  -- weapon-in-mocap.md 2.6). Measured on side-on, upright source frames against the body's height (head top to soles; the
  -- game's body is 100 units), widths by area over length: 伊達's blade 0.0158 and hilt 0.0188 wide in the source against
  -- 0.0177 / 0.0241 drawn, so Z x0.84 and Y x0.90 (the hilt round); the flintlock's barrel 0.022 and height 0.106 against
  -- 0.051 / 0.217, so 0.14, raised to 0.17 (巡檢 2026-11-29: at most 0.17 if the left fist shows a gap on the thinner grip;
  -- A jb97 GunIdleG2F: about a grip's width between the fist and the stock at 0.14). The motion's
  -- length, the grip along the axis and the retarget stay as they were.
  -- 伊達's flintlock section down to 0.15 (巡檢 2026-12-01 relaying the user「原片的槍很小，遊戲裡的槍很大」): at 0.17 the barrel is
  -- 0.027 body heights against the source's 0.022 (+23%, IdleKY frames 5/30/60/90/120 0.0212-0.0221, GunIdleG2F 0.0203-0.0236),
  -- the height 0.114 against 0.106 (+8%); at 0.15 0.024 (+9%) and 0.102 (-4%) (katana2h, target/flowhmr/land/katana-share/
  -- date_k/gunsize). Shrink only; the left fist's tightening (fist_l_*) keeps the grip closed. The gun's length then 0.234 ->
  -- 0.211 (巡檢 2026-12-01: the gun out of the fist looked big; its side-on area out of the fist 0.00674 body heights^2 at
  -- 0.234/0.17 against the source's 0.00464 (IdleKY frames 5-120), 0.00584 at 0.234/0.15, 0.00524 (+13%) at 0.211/0.15, the
  -- length 10% under the source's as allowed; the grip slid 3 cm along the barrel put the fingers through the trigger guard).
  local drawn_section={date_masamune={y=0.414,z=0.386},['date_masamune:gun']={y=0.15,z=0.15}}
  -- The grip moved in the ideal hand frame (cm, added to the attachment's translation) where the calibrated section left the
  -- fist open (weapon-in-mocap.md 2.6: the weapon is not thickened past its cap, the grip goes to the hand). 伊達's flintlock
  -- at 0.17 spans -0.8..2.5 across the palm where the 0.32 one spanned -1.8..4.6, a centimetre short of the thumb and the
  -- fingertips (A jb97 / jb103); palmward closes it, the gun's direction unchanged (巡檢 2026-11-29). 1 cm still left the thumb
  -- side 2-3 px open in the game (A jb108-110), so 1.5 cm, the cap the inspector set.
  local drawn_grip_offset={['date_masamune:gun']={-1.5,0,0}}
  -- The weapon as drawn: the mesh asset, its scale, and the drawn copy of the row for grip_transform (length_x: the drawn
  -- length along the weapon's X; length stays the motion's, the section's).
  local function drawn(key,w)
    local shown=setmetatable({},{__index=w})
    local mesh=w.mesh
    -- drawn_section: the hero's own calibration (not a drawn_as donor's).
    if drawn_section[key]then shown.section_y=drawn_section[key].y;shown.section_z=drawn_section[key].z end
    shown.grip_offset=drawn_grip_offset[key]
    -- drawn_as: another hero's drawn mesh, shared as is (its row's length and grip, so the same mesh fits the fist).
    if w.drawn_as then key=w.drawn_as end
    if katana_hilt_kept[key]and w.mesh=='weapon_katana'then mesh='weapon_katana_'..key
    elseif axe_head_kept[key]and w.mesh=='weapon_war_axe'then mesh='weapon_axe_'..key
    elseif drawn_length[key]then shown.length_x=drawn_length[key]end
    if pole_shaft_long[key]and w.mesh=='weapon_tonbokiri'then mesh='weapon_tonbokiri_'..key end
    return '/Game/Omoba/Structures/TripoStaticV1/'..mesh..'/'..mesh..'.'..mesh,shown,mesh~=w.mesh
  end
  -- The attachment's scale: one number, or per mesh axis where the drawn length or section (drawn_section) differs.
  local function scale_of(shown,t)
    local sx,sy,sz=shown.length_x or shown.length,shown.section_y or shown.length,shown.section_z or shown.length
    if sx~=shown.length or sy~=shown.length or sz~=shown.length then t.scale_xyz={sx,sy,sz}
    else t.scale=shown.length end
    return t
  end
  -- Hand frame of the generated UE5 Mannequin rig: fingers along -Y, the fist's bar axis along +Z (hand_r)
  -- or -Z (hand_l). The weapon's X axis runs through the fist (pitch +-90) and its grip point sits in the palm.
  local palm={0,-7,0}
  local function grip_transform(w)
    -- sx along the weapon's X (the grip's offset), s across it (center_z, along the mesh's Z: the drawn Z section where
    -- drawn_section sets one, so the grip point's centre stays in the palm).
    local s,gx=w.section_z or w.length,w.grip*100
    local sx=w.length_x or w.length
    -- Along the fingers (-Y): yaw -90 maps the weapon's X onto -Y; the grip point lands in the palm.
    -- hand_l: its bar axis is the right's reversed, so the weapon turns over about its length (濃姬's weapon_l).
    if w.along=='fingers'then
      if w.hand=='hand_l'then return {palm[1],palm[2]+sx*gx,palm[3]+s*w.center_z},{0,-90,180}end
      return {palm[1],palm[2]+sx*gx,palm[3]-s*w.center_z},{0,-90,0}
    end
    -- roll=180 turns the weapon about its own X (the line through the fist) before it is laid in the hand.
    local r=w.roll==180 and -1 or 1
    -- twist (degrees, added to the pitch) turns the weapon about the fingers, through the grip point: a rig whose knuckle line
    -- sits rolled off the motion's (稻姬 37 degrees off 玉子 under the same bow clip) lays the bow flat along the arm
    -- (2026-11-16 batch8 稻姬弓橫拿). scripts/flowhmr_clip.lua weapon_spec does the same for the renders.
    if w.twist then
      local pitch=(w.hand=='hand_r' and 90 or -90)+w.twist;local c,sn=math.cos(math.rad(pitch)),math.sin(math.rad(pitch))
      local gx_,cz=sx*gx,r*s*w.center_z
      return {palm[1]-(gx_*c-cz*sn),palm[2],palm[3]-(gx_*sn+cz*c)},{pitch,0,w.roll or 0}
    end
    if w.hand=='hand_r' then return {palm[1]+r*s*w.center_z,palm[2],palm[3]-sx*gx},{90,0,w.roll or 0}end
    return {palm[1]-r*s*w.center_z,palm[2],palm[3]+sx*gx},{-90,0,w.roll or 0}
  end
  -- grip_transform with the hero's drawn_grip_offset added.
  local function grip_placed(w)
    local t,r=grip_transform(w)
    -- grip_turn: the weapon turned about the palm (伊達's katana, 2.7 第十二段); scripts/flowhmr_clip.lua placed() the same.
    local g=w.grip_turn
    if g then
      local d,m={t[1]-palm[1],t[2]-palm[2],t[3]-palm[3]},g.axes
      t={palm[1]+m[1][1]*d[1]+m[1][2]*d[2]+m[1][3]*d[3],palm[2]+m[2][1]*d[1]+m[2][2]*d[2]+m[2][3]*d[3],palm[3]+m[3][1]*d[1]+m[3][2]*d[2]+m[3][3]*d[3]}
      r={g.rotation[1],g.rotation[2],g.rotation[3]}
    end
    local o=w.grip_offset
    if o then t={t[1]+o[1],t[2]+o[2],t[3]+o[3]}end
    return t,r
  end

  -- First-version bodies: shared library clips only, melee or ranged by the hero's attack range.
  local first_version={
    tachibana_ginchiyo='melee',
    inaba_ittetsu='ranged',
    kakizaki_kageie='melee',
    torii_mototada='ranged',
    sakuma_morimasa='melee',
    akechi_mitsuhide='melee',
    ukita_hideie='ranged',
    shima_sakon='melee',
    saito_yoshitatsu='melee',
    yagyu_muneyoshi='melee',
    kuroda_yoshitaka='ranged',
    saito_dosan='ranged',
    sengoku_hidehisa='melee',
    niwa_nagahide='ranged',
    maeno_nagayasu='ranged',
    takeda_katsuyori='melee',
    fuma_kotaro='ranged',
    akechi_hidemitsu='melee',
    honda_masanobu='ranged',
    saito_tomonobu='melee',
    mori_motonari='ranged',
    kikuhime='melee',
    sanada_masayuki='ranged',
    koihime='ranged',
    takeda_shingen='melee',
    kuki_yoshitaka='melee',
    ishikawa_kazumasa='ranged',
    kamiizumi_nobutsuna='melee',
    chosokabe_motochika='melee',
    honganji_kennyo='ranged',
    naoe_kanetsugu='melee',
    otomo_sorin='ranged',
    takenaka_shigeharu='ranged',
    baba_nobufusa='melee',
    sassa_narimasa='ranged',
    miyoshi_nagayoshi='melee',
    usami_sadamitsu='ranged',
    tachibana_muneshige='melee',
    kashin_koji='ranged',
    shibata_katsuie='melee',
    hirate_masahide='ranged',
    oda_nobunaga='melee',
    ishida_mitsunari='ranged',
    uesugi_kenshin='melee',
    mori_ranmaru='ranged',
    izumo_no_okuni='ranged',
    takigawa_kazumasu='ranged',
    kirigakure_saizo='melee',
    ryuzoji_takanobu='melee',
    sakai_tadatsugu='melee',
    sakakibara_yasumasa='melee',
    miyamoto_musashi='melee',
    ii_naomasa='melee',
    nene='ranged',
    yamamoto_kansuke='melee',
    matsuhime='ranged',
    kato_kiyomasa='melee',
    katakura_kagetsuna='melee',
    ise_hime='ranged',
    kosokabe_chikayasu='melee',
    chacha='melee',
    hashiba_hideyoshi='ranged',
    mogami_yoshihime='ranged',
    zuiryuin_nisshu='ranged',
    momochi_sandayu='melee',
    hachisuka_masakatsu='melee',
    imagawa_yoshimoto='ranged',
    matsunaga_hisahide='ranged',
    tachibana_dosetsu='ranged',
    hattori_hanzo='melee',
    ashikaga_yoshiaki='ranged',
    mochizuki_chiyome='melee',
    kato_danzo='melee',
    kobayakawa_takakage='melee',
    akiyama_nobutomo='melee',
    taigen_sessai='ranged',
    ishikawa_goemon='melee',
  }
  -- Heroes whose casts are all long (0.75 s and more): the throw's last 0.5 s, not 0.3 s, or it plays in slow motion.
  local long_cast={mori_motonari=true,yagyu_muneyoshi=true,matsuhime=true,taigen_sessai=true}
  for hero,kind in pairs(first_version)do
    -- 2026-11-12 巡檢: the library's Sword_Attack / Spell_Simple_Shoot faced 40-108 degrees off the front; Mixamo clips that
    -- pass HeroBodyFacesFront on other heroes replace them (Tokugawa's sword pair, Oichi's throw; the cast up to its release).
    definitions[hero]=definitions[hero] or kind=='ranged' and {idle='Idle_Loop',attack='Mx_Throw_Short',critical='Mx_Throw_Short',impact=0.6,
        cast='Mx_Throw_Short',cast_start=long_cast[hero] and 0.1 or 0.3,cast_end=0.6}
      or {idle='Idle_Loop',cast='Mx_Throw_Short',cast_start=long_cast[hero] and 0.1 or 0.3,cast_end=0.6,attack='Mx_Sword_Inward',critical='Mx_Sword_Outward',
        impact=0.3,contact=0.59,critical_impact=0.72,critical_contact=0.87,critical_start=0.15}
  end
  -- Heroes whose Tripo rig and retargeted clips are imported and verified.
  local imported={saika_magoichi=true,date_masamune=true,omatsu=true,oichi=true,inahime=true,asai_nagamasa=true,
    murakami_yoshikiyo=true,tamako=true,honda_tadakatsu=true,sanada_yukimura=true,tokugawa_ieyasu=true,
    yamagata_masakage=true,okuma_tomohide=true,sasaki_kojiro=true,otani_yoshitsugu=true,maeda_toshiie=true,nohime=true,kojima_sadaoki=true,shimazu_yoshihiro=true,maeda_keiji=true,minion_ashigaru=true,minion_archer=true,minion_siege=true,
    jungle_kappa=true,jungle_tengu=true,jungle_oni=true}
  for hero in pairs(first_version)do imported[hero]=true end
  -- Build-time colour variants (manifest recolor block, scripts/recolor_characters.lua) whose texture and
  -- material are imported: the variant material replaces the body's single section. Oichi's pale pink
  -- read as white beside Omatsu at MOBA distance.
  local recolored={oichi='sakura'}
  -- Bodies with ally/enemy colour variants of their off-white cloth (manifest recolors), chosen at runtime
  -- by each unit's disclosed relation to the local player.
  -- Enabled together with the codegen/runtime support for animated relation materials.
  local team_colored={minion_ashigaru=true,minion_archer=true,minion_siege=true}
  -- 騎馬（使用者 2026-12-17：「伊達平時騎馬，並單手拿武士刀砍人，背後背著長火槍，開大時 武士刀插到腰間，直接從背後拿出長火槍開始開槍，
  -- 像騎馬火槍兵的感覺」；人、馬、武器分開）。刪掉這一筆就回到步行的伊達，步行的片、綁定、武器列都沒動。變體英雄（date_masamune_old）不騎馬。
  -- 騎手的片自帶馬鞍高度與起伏（bake --seat-height），馬的片跟騎手的片同長、同步播放（AOmAnimatedUnitActor NativeMount*）。
  -- 兩種型態各一整套片：平時（單手刀）與 gun_ 開頭的開大（長火槍），換武器的四支夾在中間（showreel-workflow 第 8 節）。
  local R='Fh_DateRider_'
  local mounted={date_masamune={
    -- lunge 的 24 個數字＝馬與騎手一起往前躍的距離縮放（OmFistGrip.h RideLungeKeyCount）：原地刀尖伸多遠、最多往前、最多往後、抬蹄，
    -- 馬身往前／往後的時間窗，再來是左前、右前、左後、右後蹄各自的兩段時間窗。
    definition={idle=R..'Idle',idle_2=R..'Idle2',idle_3=R..'Idle3',move=R..'Run',hit=R..'Hit',cast=R..'CastS',cast_start=0,cast_end=0.867,
      attack=R..'AtkA',critical=R..'CritA',impact=0.267,contact=0.433,attack_start=0,attack_end=0.867,critical_impact=0.367,critical_contact=0.567,critical_start=0,critical_end=1.067,
      extra={hit={R..'Hit',false,nil,nil,0,0.4},recall={R..'Idle',true},respawn={R..'Idle',false,nil,nil,0,0.5},emote={R..'Idle3',true},
        attack_2={R..'AtkB',false,0.267,0.433,0,0.867},attack_3={R..'AtkC',false,0.267,0.433,0,0.867},
        critical_2={R..'CritB',false,0.4,0.6,0,1.067},critical_3={R..'CritC',false,0.4,0.567,0,1.067},
        death={R..'Death',false,2.3},ability_b04_flame_trail_dash={R..'Dash',false},ability_b04_fire_blast={R..'CastL',false,0.367},
        -- 收刀入鞘 → 摸背拿槍甩到瞄準；到期反過來。weapon_look＝這支片手上的武器，weapon_from／weapon_to＝在手上的時段。
        ability_b04_tanegashima={R..'Stow',false,weapon_look='weapon',weapon_to=0.433,next_slot='gun_draw'},
        gun_draw={R..'Draw',false,weapon_look='gun_weapon',weapon_from=0.167},
        weapon_exit={R..'Back',false,weapon_look='gun_weapon',weapon_to=0.433,next_slot='unsheathe'},
        unsheathe={R..'Unsheathe',false,weapon_look='weapon',weapon_from=0.033},
        gun_idle={R..'GunIdle',true},gun_move={R..'GunRun',true},gun_attack={R..'GunShot',false,0.333,0.533,0,0.867},
        gun_attack_2={R..'GunShot2',false,0.333,0.533,0,0.867},gun_attack_3={R..'GunShot3',false,0.333,0.533,0,0.867},
        gun_critical={R..'GunCritA',false,0.4,0.6,0,1.067},gun_critical_2={R..'GunCritB',false,0.4,0.6,0,1.067},gun_critical_3={R..'GunCritC',false,0.4,0.6,0,1.067},
        gun_hit={R..'GunHit',false,nil,nil,0,0.4},gun_death={R..'GunDeath',false,2.3,weapon_look='gun_weapon'},
        gun_ability_b04_flame_trail_dash={R..'GunDash',false},gun_ability_b04_fire_blast={R..'GunCast',false,0.367}},
      ability=R..'CastS',gun_ability=R..'GunShot',state_slots={b04t_gun='gun_idle'},
      slot_set_blend_seconds=0.12,move_stride_presample=true,forced_motion_mesh_follow=true,move_stop_catch_up=true,move_rate_from_mesh=true,
      engine_loop=true,corner_turn_no_ease=true},
    mount={asset='date_masamune_horse',height_ratio=0.82,forward_ratio=0.02,lift_ratio=0.19,yaw_deg=-90,stride_ratio=2.13,
      clips={idle='horse_idle',idle_2='horse_idle2',idle_3='horse_idle3',move='horse_run',hit='horse_hit',cast='horse_cast',attack='horse_attack',attack_2='horse_attack',attack_3='horse_attack',
        critical='horse_rear',critical_2='horse_reach',critical_3='horse_charge',death='horse_death',ability_b04_flame_trail_dash='horse_dash',ability_b04_fire_blast='horse_cast',
        recall='horse_idle',respawn='horse_idle',emote='horse_idle3',ability_b04_tanegashima='horse_idle',gun_draw='horse_idle',weapon_exit='horse_idle',unsheathe='horse_idle',
        gun_idle='horse_idle',gun_move='horse_run',gun_attack='horse_shoot',gun_attack_2='horse_shoot',gun_attack_3='horse_shoot',gun_critical='horse_shoot2',gun_critical_2='horse_shoot2',gun_critical_3='horse_shoot2',
        gun_hit='horse_hit',gun_death='horse_death',gun_ability_b04_flame_trail_dash='horse_dash',gun_ability_b04_fire_blast='horse_cast'},ability='horse_cast',gun_ability='horse_shoot'},
    weapon_mesh='weapon_katana_date_rider', -- 巡檢 12-17：騎馬時刀全長 x1.2（只拉長刀身）；步行版的刀不變
    gear={
      {id='back_gun',bone='spine_03',mesh='weapon_matchlock',translation_cm={-15.054,1.949,4.995},rotation_deg={-25.046,90.782,-178.381},scale_xyz={0.55,0.44,0.44},stowed_of='gun_weapon'},
      {id='saya',bone='pelvis',mesh='weapon_saya_date_masamune',translation_cm={-2.746,1.072,-11.51},rotation_deg={-8.068,146.858,86.886},scale_xyz={0.46,0.46,0.46}},
      {id='sheathed_katana',bone='pelvis',mesh='weapon_katana_date_rider',translation_cm={-2.991,0.703,-11.486},rotation_deg={-8.068,146.858,86.886},scale_xyz={0.46,0.414,0.386},stowed_of='weapon',material_slots={tripo_mat_6a530d5a='/Game/Omoba/Structures/TripoStaticV1/weapon_katana/tripo_mat_6a530d5a.tripo_mat_6a530d5a'}},
    }}}
  local M={}
  function M.profile(hero_id,previous,variant)
    local definition=definitions[hero_id]
    local ride=not variant and mounted[hero_id]
    if ride and definition then
      -- 沒有騎乘片的技能先用那一招斬擊／射擊。
      local d=ride.definition
      for slot in pairs(definition.extra or{})do
        if not d.extra[slot]then
          if slot:match('^ability_')then d.extra[slot]={d.ability,false};ride.mount.clips[slot]=ride.mount.ability
          elseif slot:match('^gun_ability_')then d.extra[slot]={d.gun_ability,false};ride.mount.clips[slot]=ride.mount.gun_ability end
        end
      end
      definition=d
    end
    if not(definition and imported[hero_id])then return nil end
    local function clip(name)
      -- Further motions (scripts/mixamo_clips.lua Mx_, scripts/flowhmr_clip.lua Fh_) live beside the library's.
      if name:sub(1,3)=='Mx_' or name:sub(1,3)=='Fh_' then local added=hero_id..'_'..name;return root..'AddedClipsV1/'..hero_id..'/'..added..'.'..added end
      local object=hero_id..'_animation_library_Anim_Armature_'..name
      return root..'TripoRetargetV1/'..hero_id..'/'..object..'.'..object
    end
    local profile={mesh_asset=root..'TripoV1/'..hero_id..'/'..hero_id..'.'..hero_id,scale=1.0,material_slots={},animation_assets={},
      attachments={},state_slots={idle_2='idle_2',idle_3='idle_3'}}
    local animations={idle={definition.idle,true},idle_2={definition.idle_2 or'Idle_Loop',true},idle_3={definition.idle_3 or'Idle_Talking_Loop',true},
      move={definition.move or'Jog_Fwd_Loop',true},attack={definition.attack,false,definition.impact,definition.contact,definition.attack_start,definition.attack_end,lunge=definition.attack_lunge},
      critical={definition.critical,false,definition.critical_impact or definition.impact,definition.critical_contact,definition.critical_start,definition.critical_end,lunge=definition.critical_lunge},
      cast={definition.cast or'Spell_Simple_Shoot',false,nil,nil,definition.cast_start,definition.cast_end},hit={definition.hit or'Hit_Chest',false},death={'Death01',false},
      recall={'Spell_Simple_Idle_Loop',true},respawn={'Spell_Simple_Exit',false},emote={'Dance_Loop',true}}
    for slot,binding in pairs(definition.extra or{})do animations[slot]=binding end
    for slot,binding in pairs(animations)do profile.animation_assets[slot]={asset=clip(binding[1]),loop_animation=binding[2],impact_seconds=binding[3],contact_seconds=binding[4],start_seconds=binding[5],end_seconds=binding[6],
      weapon_look=binding.weapon_look,weapon_from_seconds=binding.weapon_from,weapon_to_seconds=binding.weapon_to,next_slot=binding.next_slot,lunge=binding.lunge}end
    for state,slot in pairs(definition.state_slots or{})do profile.state_slots[state]=slot end
    profile.slot_set_blend_seconds=definition.slot_set_blend_seconds
    profile.move_stride_presample=definition.move_stride_presample
    profile.forced_motion_mesh_follow=definition.forced_motion_mesh_follow
    profile.move_stop_blend_seconds=definition.move_stop_blend_seconds
    profile.move_start_blend_seconds=definition.move_start_blend_seconds
    profile.move_stop_catch_up=definition.move_stop_catch_up
    profile.move_rate_from_mesh=definition.move_rate_from_mesh
    profile.engine_loop=definition.engine_loop
    profile.corner_turn_no_ease=definition.corner_turn_no_ease
    profile.move_start_foot_lock=definition.move_start_foot_lock
    profile.fist_l_finger_curl_scale=definition.fist_l_finger_curl_scale
    profile.fist_l_thumb_press_deg=definition.fist_l_thumb_press_deg
    if recolored[hero_id]then
      local material=hero_id..'_mat_'..recolored[hero_id]
      profile.material_sections={['0']=root..'TripoVariantsV1/'..hero_id..'/'..material..'.'..material}
    end
    if team_colored[hero_id]then
      local function variant(team)local material=hero_id..'_mat_'..team;return {['0']=root..'TripoVariantsV1/'..hero_id..'/'..material..'.'..material}end
      profile.ally_material_sections=variant('ally');profile.enemy_material_sections=variant('enemy')
    end
    local weapon=weapons[hero_id]
    if weapon then
      local mesh,shown,own_mesh=drawn(hero_id,weapon)
      local translation,rotation=grip_placed(shown)
      profile.attachments[1]=scale_of(shown,{id='weapon',bone=weapon.hand,mesh_asset=mesh,
        translation_cm=translation,rotation_deg=rotation,normalize_reference_bone_scale=true})
      if ride and ride.weapon_mesh then local m=ride.weapon_mesh;profile.attachments[1].mesh_asset='/Game/Omoba/Structures/TripoStaticV1/'..m..'/'..m..'.'..m end
      -- A lengthened katana or axe is drawn in the original weapon's own material (its import has the slot, not the texture).
      if own_mesh then
        local slot=({weapon_katana='tripo_mat_6a530d5a',weapon_war_axe='tripo_mat_a262ff90',weapon_tonbokiri='tripo_mat_c3c8b4ec'})[weapon.mesh]
        profile.attachments[1].material_slots={[slot]='/Game/Omoba/Structures/TripoStaticV1/'..weapon.mesh..'/'..slot..'.'..slot}
      end
      if weapon.material then
        local name=weapon.mesh..'_mat_'..weapon.material.variant
        profile.attachments[1].material_slots={[weapon.material.slot]='/Game/Omoba/Structures/TripoStaticVariantsV1/'..weapon.mesh..'/'..name..'.'..name}
      end
    end
    -- A slot set's weapon (AOmAnimatedUnitActor::ShowNativeWeaponLook): on the same hand, its own grip. offhand: held in
    -- the other hand all the time (weapon_l), and the set's shots leave from it (AOmAnimatedUnitActor held weapon).
    if weapon and weapon.sets then
      local names={};for set in pairs(weapon.sets)do names[#names+1]=set end;table.sort(names)
      for _,key in ipairs(names)do local w=weapon.sets[key]
        -- mounted='gun': the row a mounted hero holds for that set, in place of the hero's own.
        local set=w.mounted or key
        if(w.mounted~=nil)==(ride and true or false)then
        if w.offhand then assert(w.hand~=weapon.hand,hero_id..' '..set..': an offhand weapon is in the other hand')
        else assert(w.hand==weapon.hand,hero_id..' '..set..': a set weapon stays in the same hand')end
        local mesh,shown=drawn(hero_id..':'..key,w)
        local translation,rotation=grip_placed(shown)
        profile.attachments[#profile.attachments+1]=scale_of(shown,{id=w.offhand and 'weapon_l' or set..'_weapon',bone=w.hand,
          mesh_asset=mesh,
          translation_cm=translation,rotation_deg=rotation,normalize_reference_bone_scale=true})
        end
      end
    end
    -- The left hand's bar axis is the right's reversed: the same gun upright turns over about its length.
    if weapon and weapon.both_hands then
      local translation=grip_transform(weapon)
      profile.attachments[2]={id='weapon_l',bone='hand_l',mesh_asset=profile.attachments[1].mesh_asset,scale=weapon.length,
        translation_cm={translation[1],translation[2],-translation[3]},rotation_deg={0,-90,180},normalize_reference_bone_scale=true}
    end
    -- A weapon's other grips by clip (grip_clips, 伊達's KY clips): not drawn on their own; the held weapon wears one while its
    -- clips play, eased over the clip switch (FOmNativeMeshAttachmentBinding Clips, AOmAnimatedUnitActor NativeWeaponGrips).
    if weapon and weapon.grip_clips and not ride then
      local mesh,shown=drawn(hero_id,weapon)
      for i,g in ipairs(weapon.grip_clips)do
        local alt=setmetatable({grip_turn=g.grip_turn},{__index=shown})
        local translation,rotation=grip_placed(alt)
        profile.attachments[#profile.attachments+1]=scale_of(alt,{id='weapon_grip_'..i,bone=weapon.hand,mesh_asset=mesh,
          translation_cm=translation,rotation_deg=rotation,normalize_reference_bone_scale=true,clips=g.clips})
      end
    end
    if ride then
      local m=ride.mount;local dir=root..'MountsV1/'..m.asset..'/'
      local clips={};for slot,name in pairs(m.clips)do if profile.animation_assets[slot]then local object=m.asset..'_Anim_'..name;clips[slot]=dir..object..'.'..object end end
      profile.weapon_by_clip=true
      profile.mount={mesh_asset=dir..m.asset..'.'..m.asset,animation_assets=clips,height_ratio=m.height_ratio,forward_ratio=m.forward_ratio,
        lift_ratio=m.lift_ratio,yaw_deg=m.yaw_deg,stride_ratio=m.stride_ratio}
      for _,g in ipairs(ride.gear)do
        profile.attachments[#profile.attachments+1]={id=g.id,bone=g.bone,mesh_asset='/Game/Omoba/Structures/TripoStaticV1/'..g.mesh..'/'..g.mesh..'.'..g.mesh,
          translation_cm=g.translation_cm,rotation_deg=g.rotation_deg,scale_xyz=g.scale_xyz,normalize_reference_bone_scale=true,stowed_of=g.stowed_of,material_slots=g.material_slots}
      end
    end
    -- The hero's authored size survives; the generated mesh is normalized to it at runtime.
    if previous and previous.height_world_units then profile.height_world_units=previous.height_world_units end
    return profile
  end
  M.definitions=definitions
  M.weapons=weapons
  M.imported=imported
  M.recolored=recolored
  M.team_colored=team_colored
  return M
end
