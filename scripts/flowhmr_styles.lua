-- Per-hero motion styles for the FlowHMR remake (scripts/flowhmr_hero_set.lua, docs/character_pipeline/flowhmr-mocap.md 第 9 節).
-- Data only. Every hero's clips are generated from: who moves (gender, build, persona), what they carry (weapon class
-- and its weight), and what each slot does. Heavy weapons move with weight, light ones with agility, and men and women
-- walk differently (2026-11-10 使用者要求).
--
-- The Grok person always wears plain training clothes and holds a wooden practice prop shaped like the weapon: armour,
-- capes and real blades hide the limbs FlowHMR has to see (flowhmr-mocap.md 4.1). The style lives in the body motion.
local M={}

-- Weapon classes: the prop the Grok person holds, its weight class, and the hand(s) that lead an attack.
M.WEAPONS={
  great_spear={weight='heavy',hand='both',prop='a very long and heavy wooden practice spear, about three metres'},
  cross_spear={weight='heavy',hand='both',prop='a long heavy wooden practice spear with a cross-shaped head'},
  war_axe={weight='heavy',hand='both',prop='a big heavy two-handed wooden practice battle axe'},
  club={weight='heavy',hand='both',prop='a huge heavy wooden practice club'},
  -- close_hands: held in both hands only while the captured hands are together on the hilt (flowhmr_ue_retarget.py
  -- two_hand_mode 'close'): FlowHMR's own wrist turns the blade about 90 degrees off the video (2026-11-15).
  katana={weight='medium',hand='r',prop='a wooden practice katana',close_hands=true},
  nodachi={weight='medium',hand='both',prop='a very long wooden practice sword (nodachi)'},
  naginata={weight='medium',hand='both',prop='a wooden practice naginata (a pole with a curved blade end)'},
  matchlock={weight='medium',hand='both',prop='a long wooden prop rifle shaped like a matchlock musket',
    -- 2026-11-15: the gun attacks of M.ATTACKS (raise, aim, fire with recoil); this short line came out as a club swing.
    attack=nil,
    critical='drops to one knee, aims carefully straight ahead and fires a heavy shot with a strong recoil, then rises'},
  staff={weight='medium',hand='both',prop='a plain wooden staff'},
  bow={weight='light',hand='r',prop='a long strung wooden bow (yumi): a clearly curved wooden bow with a thin taut bowstring between its two tips, never a straight stick or staff, no arrows',
    attack='draws the bow quickly toward a target straight ahead, releases, and lowers it',
    critical='draws the bow to full draw with the whole body, holds a moment, and releases a powerful shot straight ahead'},
  short_bow={weight='light',hand='r',prop='a short strung wooden bow (hankyu): a clearly curved wooden bow with a thin taut bowstring between its two tips, never a straight stick or staff, no arrows',
    -- 2026-11-17 使用者「玉子有些影片拿棍子不是弓」: 'a short wooden practice bow' alone gave a straight stick (Fh_Tamako_Idle).
    attack=nil,   -- M.ATTACKS.bow (2026-11-15 玉子：普攻要拉弓射箭)
    critical='draws the bow deep with a step forward and releases a powerful shot straight ahead'},
  dual_pistol={weight='light',hand='both',prop='a small wooden prop pistol in each hand',
    attack='snaps one pistol up, fires straight ahead with a small recoil, and brings it back',
    critical='swings both pistols up and fires them one after the other straight ahead, with recoil'},
  tanto={weight='light',hand='r',prop='a short wooden practice dagger'},
  fan={weight='light',hand='r',prop='a closed folding fan'},
  unarmed={weight='light',hand='both',prop=nil},
  -- Empty-handed casters whose basic attack is a short throw of magic (Oichi, Omatsu: Mx_Throw_Short in game, no weapon
  -- mesh). Attacks throw with the right hand toward the front, so the strike line is the right hand (2026-11-12 巡檢).
  caster={weight='light',hand='r',prop=nil},
}
-- omfue weapon meshes (moba_tripo_hero_visuals.lua weapons) to a class, for heroes without an explicit weapon below.
M.MESH_CLASS={weapon_tonbokiri='great_spear',weapon_jumonji='cross_spear',weapon_war_axe='war_axe',weapon_katana='katana',
  weapon_yumi='bow',weapon_hankyu='short_bow',weapon_matchlock='matchlock',weapon_flintlock='dual_pistol',
  -- 服部's tanto (B 2026-11-21: without it the clip tracked it as a haft and the tip came out reversed every frame).
  weapon_tanto='tanto',weapon_tanto_thin='tanto'}

-- How the prop is gripped, matching how the game attaches the weapon (moba_tripo_hero_visuals.lua grip_transform): the
-- mesh runs straight through one fist (the hand bone's bar axis) and keeps that line, so a video where both hands hold a
-- pole diagonally gives wrist turns the game's fixed grip cannot follow (Honda 2026-11-10: the spear tip pointed at the
-- camera on the crit). Keyed by weapon class; `default` covers one-handed blades and tools.
M.GRIP={
  pole='Grip rule: the right hand is the main grip, holding the shaft a little behind its middle in a firm fist with the '
    ..'shaft running straight through the fist; the left hand only steadies it further back. The tip always points forward '
    ..'past the right fist, never tilted diagonally across the body.',
  axe='Grip rule: the right fist holds the haft near its middle with the haft running straight through the fist and the '
    ..'head forward past the thumb; the left hand only steadies it lower down.',
  blade='Grip rule: the right fist holds the hilt with the blade running straight out of the fist past the thumb, the '
    ..'left hand at most lightly on the pommel.',
  bow='Grip rule: the left fist holds the bow at its middle, the bow upright and in line with the left forearm.',
  gun='Grip rule: the right hand holds the stock at the grip with the barrel running straight forward along the fingers.',
  default='Grip rule: the right fist holds it firmly, the prop running straight through the fist.',
}
-- Weapons whose strikes run along the pole: attack slots face the pole at contact (flowhmr_to_library.py --face-weapon).
-- Degrees added to pole_turn per hero slot (flowhmr_hero_set.lua): the shown tip and the hands' line split the difference
-- where they disagree. Honda's attacks show the tip at 0 and the hands 18-24 degrees off (OmBodyFacingTests holds the hand
-- line within 16): half back, so both lie within 9-12 degrees (2026-11-11 巡檢).
-- critical_2 -180 (2026-11-19 長槍): the tip measured at -104.4 passed the backward gate (|at|>100) by 4.4 degrees, so
-- pole_turn turned the line, not the tip (+75.6) and the game's spear struck backward (HeroBodyFacesFront -175).
-- 2026-11-24 長槍組（玉子放行）：起手髖部對齊 idle，idle→技能不再大轉身。本多 Rouse 起手 +118→−73.2、真田 FirstWarrior
-- +83.6→−82.1、BraveWarriors +8.7→−82.2（idle −73.2／−82.2）。trim＝試跑的 face-turn 總值 −145／−127／−58.3 減現行 pole_turn
-- 46.49／38.74／32.57。長槍組私人試跑在 land/spear-maeda/turnprio/runs/。
M.POLE_TURN_TRIM={honda_tadakatsu={attack=-9,attack_2=-10,attack_3=-16,critical_2=-180,critical_3=49,ability_a07_rouse=-191.5},
  -- Sanada (2026-11-12, second batch): OmBodyFacingTests measured attack 22, attack_3 -30, critical_3 24 at contact.
  sanada_yukimura={attack=-22,attack_3=30,critical_3=-24,cast=-168,ability_b06_first_warrior=-165.7,ability_b06_brave_warriors=-90.9}}
-- The same for the other FlowHMR heroes (--face-turn on top of --face-strike): OmBodyFacingTests measures the strike at
-- the game's contact on the hero's own skeleton, and on these variants it disagreed with the bake (+ turns the test's
-- strike by the same degrees; 2026-11-12 巡檢, the variants were not checked before).
-- 2026-11-24 巡檢：阿市 StandAurora、阿松 FrostBolt／RapidCooling 是空手出招，原片正對鏡頭，face_strike 對著單手轉了
-- 87.5、27.8、106.1 度（HBFF 髖部 86～90、21～36、104～116）。抵掉後整支髖部在 ±8 度內（長槍組私人試跑 land/spear-maeda/fs/runs/）。
M.STRIKE_TURN_TRIM={omatsu={critical_3=-28,ability_a34_frost_bolt=-27.8,ability_a34_rapid_cooling=-106.1},oichi={stand_aurora=-87.5},date_masamune={attack_3=-32,critical_2=-17},hattori_hanzo={critical_2=-109},kashin_koji={attack_2=-26,critical_3=-21},
  -- attack: the rifle aims ~78 degrees left of the captured torso (a shooter stands side-on); the body turns so the
  -- barrel, not the chest, faces the target (flowhmr_prop_track.py; 2026-11-16 A 驗收：R 槍直立沒有擊發).
  -- 2026-11-16 Grok 重拍後重量（retarget two_hand_lines 的槍偏航，伊達 R 曳光與槍口差約 90 px）：開槍時槍朝正前方。
  saika_magoichi={attack=-46,attack_3=-46,aim_attack=21,stage_attack=-45,stage_volley=-46},murakami_yoshikiyo={critical=41,attack_2=-22},
  -- 2026-11-19 巡檢：佐佐木 critical_3 contact 1.1 s 揮擊偏 17°（原片在同一格只偏 2～3°，差在英雄骨架與握法）。
  sasaki_kojiro={critical_3=-17},
  -- 2026-11-20 協調者：伊達沒開 R 時借淺井的 Critical2（同一份 bake），HeroBodyFacesFront 伊達 19°、淺井剛好在 16° 內；
  -- 兩位英雄在出手格的揮擊方向只差 1～3°（diag 骨架量），所以修在淺井這支 bake 上。date_masamune 的 critical_2=-17 是伊達自己的片
  -- （11-15），遊戲已不用。
  asai_nagamasa={critical_2=-9},
  -- 2026-11-24 佐佐木：德川 Critical2T contact 1.1 s 偏 17～18°，--face-turn -5 降到 13.3°（武器 21/21、身體全合格）。
  tokugawa_ieyasu={critical_2=-5}}
M.FACE_POLE={great_spear=true,cross_spear=true,naginata=true}
-- 左右手不同顏色的手套（使用者 2026-11-19「左右手帶不同顏色的手套」）：追蹤用手套顏色分辨哪隻手拿武器。紅、藍和灰衣服、
-- 灰背景、綠刀身、洋紅刀尖、木色都分得開；刀尖或武器改色時不要用紅、藍。flowhmr_hero_set.lua person／run_prompt 加在拿武器的人身上。
-- 巡檢 2026-11-20：佐佐木 Hit 重拍片 Grok 把紅手套戴到左手（面向鏡頭、畫面右側那隻手），所以寫明面向鏡頭時紅手套在畫面左側。
M.GLOVES='The person wears a plain solid bright red glove on the right hand and a plain solid bright blue glove on the left hand (one flat colour each, no pattern, no other red or blue anywhere), so the two hands are easy to tell apart. When the person faces the camera, the red glove is on the hand on the left side of the picture (his own right hand) and the blue glove is on the hand on the right side of the picture (his own left hand); never swap them.'
-- The weapon's normal painted on (使用者 2026-11-21「以後ai生成的影片 都要標明武器的normal方向」, weapon-mocap skill 3): two
-- flat bands along the working side and the other, each half the width, measured by flowhmr_prop_track.py EDGE_BANDS (the
-- clip's own cut says which band leads, so a swapped paint job still reads). Bright yellow on the working side, bright purple
-- on the other, in place of the plain green; the tip stays magenta as before (weapon-mocap skill 3). By GRIP_OF class.
M.EDGE_BANDS={
  blade='The blade is painted in two flat colours along its whole length: the half of its width on the cutting edge bright yellow, the half on the back (spine) bright purple, a sharp line between them, and the blade drawn one hand width wider than a real one so both colours read clearly. Only the very tip is magenta-pink; no other marks on the blade.',
  axe='The axe head is painted in two flat colours: the half on the cutting edge bright yellow, the half toward the haft and back bright purple, a sharp line between them, drawn large enough that both colours read clearly. No other marks on it.',
  pole='The head of the pole weapon is painted in two flat colours along its length: the half of its width on the cutting or leading edge bright yellow, the other half bright purple, a sharp line between them, drawn wide enough that both colours read clearly. Only the very tip is magenta-pink; no other marks on it.',
  gun='The barrel is painted in two flat colours along its whole length: the half on the sight side (top) bright yellow, the underside half bright purple, a sharp line between them. No other marks on it.',
  bow='Each limb of the bow is painted in two flat colours along its length: the half facing the string bright yellow, the outer (back) half bright purple, a sharp line between them. No other marks on it.',
}
M.GRIP_OF={great_spear='pole',cross_spear='pole',naginata='pole',staff='pole',club='axe',war_axe='axe',katana='blade',
  nodachi='blade',tanto='blade',bow='bow',short_bow='bow',matchlock='gun',dual_pistol='gun',caster='caster'}

-- How weight changes the movement. `action` goes into every strike, cast and skill; `idle` and `run` into the loops.
-- The move loop is a run (使用者 2026-11-10: 走路改成跑步動作來當成移動動作).
-- Every action is video-game style (使用者 2026-11-10: 攻擊要夠誇張、暴擊要暴力要快、走路太慢): big readable poses,
-- explosive speed, huge follow-through. Weight shows in how the body coils and lands, never in slowness.
M.GAME_STYLE='Video game action style: exaggerated, dynamic and explosive, big readable silhouettes, every move fast and '
  ..'committed like a fighting game character, no slow motion.'
M.WEIGHT={
  heavy={
    -- 使用者 2026-11-20「提示詞不要把動作描述得太細」: the feel only; the time points are in ENDING.
    action='The weapon is heavy: its weight shows in the power and the impact, never in slowness.',
    idle='Weight settled low on both feet, the heavy weapon held ready, chest rising with strong breathing, a menacing presence.',
    run='A heavy, powerful charging run: big strides that pound the floor, the body leaning forward, shoulders driving, the heavy weapon carried on the shoulder.',
    -- 使用者 2026-11-11: 跑步要像魔物獵人裡拿重武器的感覺. A monster-hunting action-game hunter jogging with a huge weapon:
    -- a steady, grounded jog weighed down by the weapon, not a sprint. Replaces GAIT for the heavy run.
    -- First try ("a medium-paced jog, not a sprint") came out as an upright walk on the spot: say run, flight, lean.
    gait='a hunter in a monster-hunting action game running with a huge, heavy weapon: clearly a RUN, NOT a walk, both '
      ..'feet off the floor for a moment on every stride, a steady determined running pace that covers ground; the whole '
      ..'upper body tilted about 20 degrees forward and held stiff and braced under the weight, the head forward, the hips '
      ..'low, heavy strides whose feet land solidly, the body bobbing down onto each landing as the weight comes down, the '
      ..'free arm swinging hard front and back by the side',
  },
  medium={
    action='Sharp, aggressive and fully committed.',
    idle='Alert, coiled guard, weight evenly on both feet, ready to spring.',
    run='A fast, determined combat run, leaning forward, the weapon carried.',
  },
  light={
    action='Light and blindingly fast, springy footwork.',
    idle='Light on the balls of the feet, bouncing slightly, small quick weight shifts.',
    run='A light, very fast sprint on the balls of the feet, nimble and springy.',
  },
}
-- How the body takes a blow (the hit slot), by weight.
M.HIT={
  heavy='a hard, exaggerated recoil of the chest and head and one heavy stomp back',
  medium='a big snapping recoil of the chest and a quick step back',
  light='a big whiplash recoil and a light hop back',
}
-- Standing posture by gender (idle).
M.STANCE={
  male='feet about shoulder width or wider, shoulders squared',
  female='feet closer together, upright and composed, one hip slightly settled',
}
-- Gait by gender: the run loop (the move slot) and the small weight shifts of the idle.
M.GAIT={
  male='a fast masculine run into battle: long powerful strides with both feet leaving the floor, a fairly wide track, '
    ..'shoulders squared, a strong pumping arm swing',
  female='a fast feminine run: quick light strides with both feet leaving the floor, the feet landing close to one line, '
    ..'upright posture with a clear hip sway, a graceful arm swing',
}
-- Playback speed applied when baking (flowhmr_to_library.py --speed), on top of the prompt: generated video runs slower
-- than game motion (Honda 2026-11-10 walk cycle 1.25 s, attacks 3.5-4 s).
-- 2026-11-10 使用者: keep the captured speed and speed both the video and the skeleton up together at the end, so the
-- demo compares them frame for frame (sped-up bakes looked slower than their sped-up video). All 1.0; the demo plays
-- at DEMO_PLAYBACK and the game's play rate is where clips get faster.
M.SPEED={idle=1.0,move=1.0,attack=1.0,critical=1.0,cast=1.0,hit=1.0,death=1.0,ability=1.0}
M.DEMO_PLAYBACK=2.0
-- 使用者 2026-11-10: 跑步不要加速，看起來太快. The run plays at its own speed in the demo.
M.DEMO_PLAYBACK_SLOT={move=1.0}
-- 使用者 2026-11-11: 攻擊／爆擊動作的時間要一致. Every attack variant (and every critical variant) is warped to the same
-- length with its strike at the same moment (flowhmr_to_library --retime SECONDS:IMPACT), so one impact/contact fits all.
M.RETIME={attack='1.2:0.45',critical='2.0:0.9'}
-- Per hero and slot (flowhmr_hero_set.lua bake_args, 火槍 session 2026-11-18): RETIME_SLOT overrides a slot's --retime,
-- RETIME_WINDUP its --retime-windup (source seconds of wind-up per output second, flowhmr_to_library.py default 1.5),
-- SLOT_WINDOW its capture first/last. 佐佐木 Attack2 takes more of the raise (katana session bakereg: 0.17 s idle left
-- 0%, hand height at frame 5 0.66 -> 0.96 of pelvis-to-head, 巡檢 2026-11-18「手舉不夠高」).
-- 雜賀 R 三段 (2026-11-18 巡檢選 (b)): the cast's three flares at 0.07 / 0.25 / 0.43 s on the take's three shots (Grok r3):
-- the third shot is the key at 0.43 s and the wind-up runs 4.17x so the first lands at 0.07; the clip ends at 0.85 s, before
-- the take's fourth shot at capture frame 112.5 (the follow-through plays at 1x).
-- 2026-11-21 雜賀 critical_2 即夢重拍（火槍 session）：原片第 22～82 格本來就是 2.0 秒、0.9 秒開槍，不變速（false）。
-- 2026-11-21 雜賀 critical_3 即夢重拍（Critical3J2，火槍 session）：同 critical_2，原片第 33～93 格照原速，對第 66 格；
-- 舊片的 STRIKE_TURN_TRIM critical_3=84 已拿掉（新片手動 bake 沒有 --face-turn）。
M.RETIME_SLOT={saika_magoichi={stage_volley='0.85:0.43',critical_2=false,critical_3=false},
  -- 本多 cast 改綁 Fh_HondaTadakatsu_Cast 2 秒版（長槍組 2026-11-25，玉子放行）：出手在 30fps 第 33 格。
  honda_tadakatsu={cast='2.0:0.6'}}
-- A slot's --face-frame by hand (capture frames; flowhmr_hero_set.lua), where the contact it finds is off the accepted take's.
-- 2026-11-21 雜賀 critical_2 即夢重拍：驗收那版對第 55 格（自動找的是 56）。
-- 2026-11-24 真田 Critical2Y（長槍組 c3long）：--face-frame 80，和 STRIKE_FRAME 的砸地格相同（長槍走 FACE_POLE，自動值取手速 contact）。
M.FACE_FRAME_SLOT={saika_magoichi={critical_2=55,critical_3=66},sanada_yukimura={critical_2=80},honda_tadakatsu={cast=33}}
-- 2026-11-21 雜賀 attack_2 即夢重拍：蓄力要包含舉槍，3.2。
-- 2026-11-25 佐佐木 attack_2 換 Attack2N2：舊片的 2.0 拿掉，新片照預設（私人試跑 13/13 用的就是預設）。
-- 2026-11-25 真田 attack_3（Attack3）3.0：retime 原從原片第 70 格起（槍已過頭，起手一格跳上去）；3.0 從第 50 格起，舉槍攤成 3 格，
-- 出手格不變（key 91 → 0.45 秒）。試跑 turnprio/runs/Fh_SanadaYukimura_Attack3/windup3 武器 13/13；第 6、9 格身體不符是雙手握桿
-- 拉直手臂的已知限制，玉子人工放行。
M.RETIME_WINDUP={saika_magoichi={stage_volley=4.17,attack_2=3.2},sanada_yukimura={attack_3=3.0}}
-- The slot's --start-blend (flowhmr_to_library.py, default 8 output frames; the game blends 0.1 s from the idle itself,
-- OmFistGrip.h PoseBlendSeconds). 佐佐木 Critical3 starts with the sword already raised behind the shoulder: the 3-frame
-- ease from the idle held the arms 35/28/15 degrees low at frames 0/3/6, at 0 it is 30/14/3 (katana session 2026-11-18).
-- Only where a slowed wind-up keeps the given blend; a retime cut into the wind-up sets its own (flowhmr_to_library.py).
-- false: no ease from the idle at all (flowhmr_hero_set.lua gives no --start-pose; a retime cut into the wind-up sets its own
-- length, so a number cannot shorten it), the game's own 0.1 s blend-in covers the idle. 本多 Attack3 starts with both fists on
-- the spear raised for the downward thrust: the 6-frame ease from the idle (28 degrees off) kept the left hand off the
-- measured shaft, read as let go over keys 0-9 (長槍 session 2026-11-18).
-- One-handed weapon_aim: before the wrist share, the arm round the shoulder-wrist line, the elbow's angle and the wrist kept
-- (flowhmr_ue_retarget.py wrist_swivel; katana 2026-11-19 A/B: 佐佐木 Attack's right elbow 84 against the video's 169;
-- Attack2 with it within 2 degrees of the video every key).
-- 2026-11-19 katana: off again. 佐佐木 SwallowNest's body went bad over keys 6-18 instead of 9-15 and the delivered Hit
-- failed (30, 33, 54-60): the elbow carried round the shoulder-wrist line moved the upper arm off the video's in the picture.
-- 伊達 (B 2026-12-01, 巡檢, weapon-in-mocap.md 2.7 手腕不折): with WRIST_LIMIT the arm goes round the shoulder-wrist line first.
M.WRIST_SWIVEL={date_masamune=true}
-- The wrist's limits by clip prefix (flowhmr_ue_retarget.py plan wrist_limit, omfue OmWeaponAim the same from the retarget json;
-- B 2026-12-01, 使用者「手腕看起來像折斷，要像影片：手腕是直的，用握手的角度握刀」, 巡檢): bend (flexion and deviation) and
-- twist in degrees; the forearm turns about itself for the twist past it, the arm takes the bend past it. Others 70 / 90.
M.WRIST_LIMIT={Fh_DateMasamune_={bend=25,twist=20}}
-- 新英雄設定檔（巡檢 12-18，showreel-workflow 10.1）：片名開頭符合的片，武器對準優先在掌內轉、手腕上限彎 60°、扭 80°；已收工的英雄不列。
M.NEW_HERO_PROFILE={grip_aim=true,wrist={bend=60,twist=80},prefixes={'Fh_TakedaKatsuyori_R43','Fh_ShibataKatsuie_R43','Fh_RyuzojiTakanobu_R43','Fh_SakumaMorimasa_R43','Fh_ImagawaYoshimoto_R42','Fh_MoriRanmaru_R42','Fh_ChosokabeMotochika_R41','Fh_BabaNobufusa_R41','Fh_SengokuHidehisa_R41','Fh_KobayakawaTakakage_R41','Fh_HachisukaMasakatsu_R41','Fh_TakigawaKazumasu_R41','Fh_KatoDanzo_R41','Fh_MomochiSandayu_R41','Fh_SakaiTadatsugu_R41','Fh_IiNaomasa_R41','Fh_TachibanaMuneshige_R41','Fh_Nohime_R33','Fh_MaedaToshiie_R34','Fh_ShimazuYoshihiro_R35','Fh_MurakamiYoshikiyo_R35','Fh_OkumaTomohide_R35','Fh_KojimaSadaoki_R35','Fh_TokugawaIeyasu_R36','Fh_YamagataMasakage_R37','Fh_UesugiKenshin_R37','Fh_OdaNobunaga_R37','Fh_ShimaSakon_R37','Fh_TachibanaGinchiyo_R37','Fh_AkechiMitsuhide_R38','Fh_KamiizumiNobutsuna_R38','Fh_YagyuMuneyoshi_R38','Fh_KatakuraKagetsuna_R38','Fh_TachibanaDosetsu_R38','Fh_MiyamotoMusashi_R39','Fh_MoriRanmaru_R39','Fh_NaoeKanetsugu_R39','Fh_SakakibaraYasumasa_R39','Fh_AkechiHidemitsu_R39','Fh_MaedaKeiji_R40','Fh_KakizakiKageie_R40','Fh_TakigawaKazumasu_R40'}}
-- 命中格前後槍桿往下壓的角度（度，正值往下；B 12-19 巡檢：前田普攻2、爆擊1 槍頭在命中格高出目標約 20°）。需要 --hit-s。
M.TWOHAND_HIT_PITCH={Fh_MaedaToshiie_R34SweepA=18,Fh_MaedaToshiie_R34CritA=30,Fh_MaedaToshiie_R34CritC=12}
-- One-handed weapon_aim, by clip name: the wrist's bend past its limit 'split50' (half folded at the elbow, half swung with
-- the whole arm about the shoulder; flowhmr_ue_retarget.py AIM_ELBOW_FRAC, omfue OmWeaponAim bWristSplit) instead of the
-- default, all at the elbow. 佐佐木 FlyingSwallow (B 2026-11-21): all at the elbow folded the right elbow from the video's
-- 146 to 105 degrees. Not the default (協調者 2026-11-21): it moved the delivered 佐佐木 Attack3 / Critical3 / Hit 6-16 cm
-- and 21-60 degrees from what was accepted.
-- Two-handed shoulder share (TWOHAND_SRC shoulder), by clip name or hero id: 'ns50' takes the right wrist's bend past its
-- limit without first turning the arm about the shoulder-wrist line, half folded at the elbow and half swung with the whole
-- arm about the shoulder (flowhmr_ue_retarget.py two_hand_shoulder_mode, omfue OmTwoHandGrip bShoulderSplit). B 2026-11-21:
-- the turn about that line threw 淺井 Hit's right upper arm up to 80 degrees from straight down against the video's 40
-- (ns50: 50, the elbow 97 as the video's 97); Critical 104 -> 82 against 68. Not the default (協調者 2026-11-21): on only for
-- the clips that pass with it.
-- Clips that go on without a measured weapon when the prop track fails or finds no line (flowhmr_clip.lua prop_aim stops
-- otherwise; 協調者 2026-11-21). By clip name.
M.NO_PROP_TRACK={}
M.TWOHAND_SHOULDER_MODE={}
-- 手臂優先（B 2026-12-02，巡檢，weapon-in-mocap.md 第十四段補充）：手腕需求超過上限 knee（預設 10°）以上的 key，手轉回上限、
-- 刀跟手，手臂照原片；命中前後 win（3）key 仍以刀為準，ramp（5）key 過渡。contact＝命中秒數（綁定的 contact）。檢查器把這些格
-- 的武器角度只記錄（arm_priority），佔比上限 60%。伊達專用，名單外的片不變（flowhmr_ue_retarget.py weapon_aim arm_priority）。
M.ARM_PRIORITY={Fh_DateMasamune_CriticalKY14={contact=1.1},Fh_DateMasamune_AttackKY14={contact=0.65}}
-- The blade turned in the fist, the arm as the clip has it (B 2026-12-10, 巡檢, weapon-in-mocap.md 第十五段補充二十一之二;
-- flowhmr_ue_retarget.py weapon_aim grip_aim): windows = the fast flips (keys of the clip, widened 2 either side in the
-- retarget), where the roll and the fist are not chased key by key. true for none.
M.GRIP_AIM={Fh_DateMasamune_R24GunCritS1={windows={{9,12},{30,36}}},Fh_DateMasamune_R24GunCritS2=true,Fh_DateMasamune_R24GunAtkD=true,Fh_DateMasamune_R24GunIdleF=true,Fh_DateMasamune_R24GunRunF=true,Fh_DateMasamune_R24GunAtkAF={windows={{5,18}}},Fh_DateMasamune_R24GunAtkC={windows={{12,16},{35,40}}},Fh_DateMasamune_R24GunCritCF={windows={{2,4}}},Fh_DateMasamune_R24GunDashF={windows={{4,20}}},Fh_DateMasamune_R24GunCast={windows={{11,17},{27,30}}},Fh_DateMasamune_R23Idle4=true,Fh_DateMasamune_R23Run1=true,Fh_DateMasamune_R23Cast3=true,Fh_DateMasamune_R23Cast2={windows={{0,4}}},Fh_DateMasamune_R23Idle6=true,Fh_DateMasamune_R23Idle10=true,Fh_DateMasamune_R23Dash2={windows={{0,7}}},Fh_DateMasamune_R23Hit3=true,Fh_DateMasamune_R23Death2=true,Fh_DateMasamune_R23Idle2=true,Fh_DateMasamune_R23Cast1=true,Fh_DateMasamune_Reel22Zhong=true,Fh_DateMasamune_Reel22ZhongS1=true,Fh_DateMasamune_Reel22KuaiS5={windows={{38,44}}},Fh_DateMasamune_Reel22KuaiS6={windows={{0,1},{9,12},{20,26},{39,40}}},Fh_DateMasamune_Reel22KuaiS7={windows={{1,11},{24,32}}},Fh_DateMasamune_Reel22FreeS4={windows={{22,27}}},Fh_DateMasamune_Reel22FreeS5={windows={{38,47}}},Fh_DateMasamune_Reel22FreeS6={windows={{2,13}}},Fh_DateMasamune_Reel22KuaiS1={windows={{0,7},{11,26},{33,36},{42,47}}},Fh_DateMasamune_Reel22KuaiS2={windows={{2,20},{27,64}}},Fh_DateMasamune_Reel22KuaiS3={windows={{7,11},{17,30},{35,44}}},Fh_DateMasamune_Reel22KuaiS4={windows={{0,2},{9,12},{20,26},{39,48}}},Fh_DateMasamune_Reel22FreeS1={windows={{20,25},{35,40}}},Fh_DateMasamune_Reel22FreeS2={windows={{8,21},{62,69}}},Fh_DateMasamune_Reel22FreeS3={windows={{24,29},{40,43}}},Fh_DateMasamune_Reel22Kuai=true,Fh_DateMasamune_Reel22Free=true,Fh_DateMasamune_Reel19C3S1={windows={{24,28}}},Fh_DateMasamune_Reel19C3S3={windows={{66,71}}}}
-- 刃面錨點內插（B 2026-12-02，巡檢，第十四段補充）：遊戲 key a、b 兩格（色帶清楚）保留刃面，中間沿刀軸平行移動、繞刀軸均勻轉到 b；
-- 刀軸不動。伊達 AttackKY14 第 12～16 格擬合的刃面一格跳 38～58°。名單外的片不變（flowhmr_ue_retarget.py roll_anchor）。
M.ROLL_ANCHOR={Fh_DateMasamune_R24GunCritS1={28,36},Fh_DateMasamune_R24GunAtkAF={5,11},Fh_DateMasamune_AttackKY14={11,17}}
-- 線追蹤離群門檻，依軌（B 2026-12-02，巡檢）：某格方向離前後 3 格中位數超過這個角度就換成中位數；沒列的照 50°。
-- 伊達 AttackKY14#l 原片第 21～22、36～37 格各連 2 格偏 47°（50° 濾不到），槍一格轉 45.5°。
M.SPIKE_DEG={Fh_ImagawaYoshimoto_R42Idle4=18,Fh_ImagawaYoshimoto_R42Idle6=18,Fh_ImagawaYoshimoto_R42Idle10=18,Fh_ImagawaYoshimoto_R42Run4=18,Fh_ImagawaYoshimoto_R42AtkA=18,Fh_ImagawaYoshimoto_R42AtkB=18,Fh_ImagawaYoshimoto_R42AtkC=18,Fh_ImagawaYoshimoto_R42Crit1=18,Fh_ImagawaYoshimoto_R42Crit2=18,Fh_ImagawaYoshimoto_R42Crit3=18,Fh_ImagawaYoshimoto_R42Hit=18,Fh_ImagawaYoshimoto_R42Death=18,Fh_ImagawaYoshimoto_R42CastA=18,Fh_ImagawaYoshimoto_R42GiantA=18,Fh_ImagawaYoshimoto_R42BluffA=18,Fh_MoriRanmaru_R42Idle4=18,Fh_MoriRanmaru_R42Idle6=18,Fh_MoriRanmaru_R42Idle10=18,Fh_MoriRanmaru_R42Run4=18,Fh_MoriRanmaru_R42AtkA=18,Fh_MoriRanmaru_R42AtkB=18,Fh_MoriRanmaru_R42AtkC=18,Fh_MoriRanmaru_R42Crit1=18,Fh_MoriRanmaru_R42Crit2=18,Fh_MoriRanmaru_R42Crit3=18,Fh_MoriRanmaru_R42Hit=18,Fh_MoriRanmaru_R42Death=18,Fh_MoriRanmaru_R42CastA=18,Fh_MoriRanmaru_R42EchoA=18,Fh_MoriRanmaru_R42StormA=18,Fh_MoriRanmaru_R42SamidareA=18,Fh_MoriRanmaru_R42ShunpoA=18,Fh_Inahime_R32MeldA=18,Fh_Inahime_R32CritB=18,Fh_Inahime_R32AtkA=18,Fh_Inahime_R32DeathA=18,Fh_Inahime_R32CastA=18,Fh_Tamako_R29HundA=18,Fh_Tamako_R29CritB=18,Fh_Tamako_R29AtkA=18,Fh_Tamako_R29DeathA=18,Fh_Tamako_R29CastA=18,['Fh_DateMasamune_R24GunIdleF#l']=25,['Fh_DateMasamune_AttackKY14#l']=35,Fh_SanadaYukimura_R30CritA=25,Fh_AsaiNagamasa_R31CritA=25,Fh_AsaiNagamasa_R31CritB=25,Fh_MaedaToshiie_R34CritA=25}
M.AIM_ARM={Fh_SasakiKojiro_FlyingSwallow='split50',Fh_SasakiKojiro_FlyingSwallowJ3='split50'}
-- The start blend's capture frames by clip, past the retime's own count (flowhmr_to_library.py --start-blend-frames; B
-- 2026-11-30, 巡檢, weapon-in-mocap.md 2.7 第八段: 伊達 Critical3A 14 -> 7, the sword overhead by key 4 as in the video).
-- Only with a --start-pose; a clip not listed keeps its own count.
M.START_BLEND_FRAMES={Fh_DateMasamune_Critical3KY=7,Fh_DateMasamune_Critical3A=7}
M.START_BLEND={sasaki_kojiro={attack=false,critical_3=false,swallow_nest=false},
  -- 2026-11-19 巡檢: weapon_check blend_check (7993e2e1) read key 0 still the idle on these.
  honda_tadakatsu={attack_3=false,ability_a07_red_thunder=false,ability_a07_unscathed=false},
  -- 2026-11-21 小島 HitJ5（即夢 v3 斧，斧組）：從 Idle 融入時片頭第 0、3 格人物還蹲著、斧差 27～34°，不融入 17/17。
  -- 2026-11-21 村上 HitJ5（斧組即夢 v3）：照小島 HitJ5 不融入 Idle（bake 不加 --start-pose）。
  kojima_sadaoki={ability_b27_mighty_strike=false,hit=false},murakami_yoshikiyo={attack=false,ability_b29_quake_axe=false,hit=false},
  saika_magoichi={attack=false,attack_2=false,attack_3=false,critical=false,critical_2=false,ability_b01_saika_corps=false},
  -- 2026-11-24 真田 Attack3 正式重 bake 補 --start-pose idle@130 --start-blend 8（玉子放行）：attack_3 不再列 false。
  -- 2026-11-27 真田 critical_3 換 Critical3G2（長槍組正式 bake 有 --start-pose idle@130 --start-blend 8）：舊候選的 false 拿掉。
  tamako={attack=false}}
-- Clips whose prop track fits the camera with physical bounds (flowhmr_prop_track.py --constrained-camera: 0.45-1.15 of the
-- person's height above the floor). By clip, never for one already accepted (巡檢 2026-11-18: refitted so, 11 of 23 accepted
-- clips' weapons moved past 3 degrees and 3 turned end over end). 本多 Attack3's unbounded camera stood 0.62 m under the
-- floor looking up 21 degrees, and the spear's lean came out of it. A clip turned on is accepted only when the weapon check,
-- the body pose and lhcmp pass and its tip is seen frame by frame not to turn round.
-- 2026-11-20 協調者：佐佐木 Critical3 重拍 r2 蓄力段追蹤相機俯角約 34°（擬合誤差 10.5 px），遊戲和原片視角差 17～20°，試限制相機。
-- 2026-11-21 小島 HitJ5：平視原片擬合出俯仰 −43.3°，限制後 15.9°。
-- 2026-11-21 斧 CastJ5R 兩支：平視原片，照 HitJ5 限制相機。
-- 2026-11-21 村上 HitJ5：平視原片，照小島 HitJ5 限制相機。
-- 武器長度只記錄、不判（使用者 2026-11-22「改成只判角度」）：Grok 生成的原片武器長度不守參考圖（+27%～約 3 倍），
-- 這裡列出的片 flowhmr_weapon_check.py 照量武器大小、寫進 summary.size，但不影響過關，也不寫進、不讀進英雄的 size_pool。
-- 其他判定照原標準：逐格角度、刀尖、刃面、握點、持武器手、抖動、身體比對、人工確認上限。即夢片不列。
-- 2026-11-22 協調者核准的 Grok 重拍第二批（grok-reshoots.md）也列入。
-- 2026-11-24 巡檢：慶次 AttackHB（借本多 Attack 原片）。畫面長度由 visuals 的 drawn_length 2.2 決定；這裡比的是動補長度
-- length 1.09（和本多共用），和原片比例斜看修正後短約 11%，只影響雙手在槍桿上的間距。不要為了這項去改 length。
M.SIZE_RECORD_ONLY={Fh_TakedaKatsuyori_R43Idle4=true,Fh_TakedaKatsuyori_R43AtkA=true,Fh_TakedaKatsuyori_R43Crit2=true,Fh_ShibataKatsuie_R43Idle4=true,Fh_ShibataKatsuie_R43AtkA=true,Fh_ShibataKatsuie_R43Crit1=true,Fh_RyuzojiTakanobu_R43Idle4=true,Fh_RyuzojiTakanobu_R43AtkA=true,Fh_SakumaMorimasa_R43Idle4=true,Fh_SakumaMorimasa_R43AtkA=true,Fh_ImagawaYoshimoto_R42Idle4=true,Fh_ImagawaYoshimoto_R42Idle6=true,Fh_ImagawaYoshimoto_R42Idle10=true,Fh_ImagawaYoshimoto_R42Run4=true,Fh_ImagawaYoshimoto_R42AtkA=true,Fh_ImagawaYoshimoto_R42AtkB=true,Fh_ImagawaYoshimoto_R42AtkC=true,Fh_ImagawaYoshimoto_R42Crit1=true,Fh_ImagawaYoshimoto_R42Crit2=true,Fh_ImagawaYoshimoto_R42Crit3=true,Fh_ImagawaYoshimoto_R42Hit=true,Fh_ImagawaYoshimoto_R42Death=true,Fh_ImagawaYoshimoto_R42CastA=true,Fh_ImagawaYoshimoto_R42GiantA=true,Fh_ImagawaYoshimoto_R42BluffA=true,Fh_MoriRanmaru_R42Idle4=true,Fh_MoriRanmaru_R42Idle6=true,Fh_MoriRanmaru_R42Idle10=true,Fh_MoriRanmaru_R42Run4=true,Fh_MoriRanmaru_R42AtkA=true,Fh_MoriRanmaru_R42AtkB=true,Fh_MoriRanmaru_R42AtkC=true,Fh_MoriRanmaru_R42Crit1=true,Fh_MoriRanmaru_R42Crit2=true,Fh_MoriRanmaru_R42Crit3=true,Fh_MoriRanmaru_R42Hit=true,Fh_MoriRanmaru_R42Death=true,Fh_MoriRanmaru_R42CastA=true,Fh_MoriRanmaru_R42EchoA=true,Fh_MoriRanmaru_R42StormA=true,Fh_MoriRanmaru_R42SamidareA=true,Fh_MoriRanmaru_R42ShunpoA=true,Fh_ChosokabeMotochika_R41Idle4=true,Fh_ChosokabeMotochika_R41Idle6=true,Fh_ChosokabeMotochika_R41Idle10=true,Fh_ChosokabeMotochika_R41Run4=true,Fh_ChosokabeMotochika_R41AtkA=true,Fh_ChosokabeMotochika_R41AtkB=true,Fh_ChosokabeMotochika_R41AtkC=true,Fh_ChosokabeMotochika_R41Crit1=true,Fh_ChosokabeMotochika_R41Crit2=true,Fh_ChosokabeMotochika_R41Crit3=true,Fh_ChosokabeMotochika_R41Hit=true,Fh_ChosokabeMotochika_R41Death=true,Fh_ChosokabeMotochika_R41CastA=true,Fh_ChosokabeMotochika_R41AegisA=true,Fh_ChosokabeMotochika_R41BloodA=true,Fh_ChosokabeMotochika_R41DanceA=true,Fh_ChosokabeMotochika_R41DemonA=true,Fh_BabaNobufusa_R41Idle4=true,Fh_BabaNobufusa_R41Idle6=true,Fh_BabaNobufusa_R41Idle10=true,Fh_BabaNobufusa_R41Run4=true,Fh_BabaNobufusa_R41AtkA=true,Fh_BabaNobufusa_R41AtkB=true,Fh_BabaNobufusa_R41AtkC=true,Fh_BabaNobufusa_R41Crit1=true,Fh_BabaNobufusa_R41Crit2=true,Fh_BabaNobufusa_R41Crit3=true,Fh_BabaNobufusa_R41Hit=true,Fh_BabaNobufusa_R41Death=true,Fh_BabaNobufusa_R41CastA=true,Fh_BabaNobufusa_R41WaveA=true,Fh_BabaNobufusa_R41IntentA=true,Fh_SengokuHidehisa_R41Idle4=true,Fh_SengokuHidehisa_R41Idle6=true,Fh_SengokuHidehisa_R41Idle10=true,Fh_SengokuHidehisa_R41Run4=true,Fh_SengokuHidehisa_R41SpinLoop=true,Fh_SengokuHidehisa_R41AtkA=true,Fh_SengokuHidehisa_R41AtkB=true,Fh_SengokuHidehisa_R41AtkC=true,Fh_SengokuHidehisa_R41Crit1=true,Fh_SengokuHidehisa_R41Crit2=true,Fh_SengokuHidehisa_R41Crit3=true,Fh_SengokuHidehisa_R41Hit=true,Fh_SengokuHidehisa_R41Death=true,Fh_SengokuHidehisa_R41CastA=true,Fh_SengokuHidehisa_R41WhirlA=true,Fh_SengokuHidehisa_R41HeartA=true,Fh_SengokuHidehisa_R41TormentA=true,Fh_KobayakawaTakakage_R41Idle4=true,Fh_KobayakawaTakakage_R41Idle6=true,Fh_KobayakawaTakakage_R41Idle10=true,Fh_KobayakawaTakakage_R41Run4=true,Fh_KobayakawaTakakage_R41AtkA=true,Fh_KobayakawaTakakage_R41AtkB=true,Fh_KobayakawaTakakage_R41AtkC=true,Fh_KobayakawaTakakage_R41Crit1=true,Fh_KobayakawaTakakage_R41Crit2=true,Fh_KobayakawaTakakage_R41Crit3=true,Fh_KobayakawaTakakage_R41Hit=true,Fh_KobayakawaTakakage_R41Death=true,Fh_KobayakawaTakakage_R41CastA=true,Fh_KobayakawaTakakage_R41RiderA=true,Fh_KobayakawaTakakage_R41ChariotA=true,Fh_KobayakawaTakakage_R41BladesA=true,Fh_KobayakawaTakakage_R41CannonA=true,Fh_HachisukaMasakatsu_R41Idle4=true,Fh_HachisukaMasakatsu_R41Idle6=true,Fh_HachisukaMasakatsu_R41Idle10=true,Fh_HachisukaMasakatsu_R41Run4=true,Fh_HachisukaMasakatsu_R41AtkA=true,Fh_HachisukaMasakatsu_R41AtkB=true,Fh_HachisukaMasakatsu_R41AtkC=true,Fh_HachisukaMasakatsu_R41Crit1=true,Fh_HachisukaMasakatsu_R41Crit2=true,Fh_HachisukaMasakatsu_R41Crit3=true,Fh_HachisukaMasakatsu_R41Hit=true,Fh_HachisukaMasakatsu_R41Death=true,Fh_HachisukaMasakatsu_R41CastA=true,Fh_HachisukaMasakatsu_R41TreantA=true,Fh_HachisukaMasakatsu_R41LignifyA=true,Fh_HachisukaMasakatsu_R41PulseA=true,Fh_HachisukaMasakatsu_R41TentacleA=true,Fh_TakigawaKazumasu_R41Idle4=true,Fh_TakigawaKazumasu_R41Idle6=true,Fh_TakigawaKazumasu_R41Idle10=true,Fh_TakigawaKazumasu_R41Run4=true,Fh_TakigawaKazumasu_R41AtkA=true,Fh_TakigawaKazumasu_R41AtkB=true,Fh_TakigawaKazumasu_R41AtkC=true,Fh_TakigawaKazumasu_R41Crit1=true,Fh_TakigawaKazumasu_R41Crit2=true,Fh_TakigawaKazumasu_R41Crit3=true,Fh_TakigawaKazumasu_R41Hit=true,Fh_TakigawaKazumasu_R41Death=true,Fh_TakigawaKazumasu_R41CastA=true,Fh_TakigawaKazumasu_R41FlyA=true,Fh_TakigawaKazumasu_R41SoulA=true,Fh_TakigawaKazumasu_R41PhantomA=true,Fh_TakigawaKazumasu_R41AsuraA=true,Fh_KatoDanzo_R41Idle4=true,Fh_KatoDanzo_R41Idle6=true,Fh_KatoDanzo_R41Idle10=true,Fh_KatoDanzo_R41Run4=true,Fh_KatoDanzo_R41AtkA=true,Fh_KatoDanzo_R41AtkB=true,Fh_KatoDanzo_R41AtkC=true,Fh_KatoDanzo_R41Crit1=true,Fh_KatoDanzo_R41Crit2=true,Fh_KatoDanzo_R41Crit3=true,Fh_KatoDanzo_R41Hit=true,Fh_KatoDanzo_R41Death=true,Fh_KatoDanzo_R41CastA=true,Fh_KatoDanzo_R41HuntA=true,Fh_KatoDanzo_R41ScatterA=true,Fh_KatoDanzo_R41ChainA=true,Fh_KatoDanzo_R41DevourA=true,Fh_MomochiSandayu_R41Idle4=true,Fh_MomochiSandayu_R41Idle6=true,Fh_MomochiSandayu_R41Idle10=true,Fh_MomochiSandayu_R41Run4=true,Fh_MomochiSandayu_R41AtkA=true,Fh_MomochiSandayu_R41AtkB=true,Fh_MomochiSandayu_R41AtkC=true,Fh_MomochiSandayu_R41Crit1=true,Fh_MomochiSandayu_R41Crit2=true,Fh_MomochiSandayu_R41Crit3=true,Fh_MomochiSandayu_R41Hit=true,Fh_MomochiSandayu_R41Death=true,Fh_MomochiSandayu_R41CastA=true,Fh_MomochiSandayu_R41SenseA=true,Fh_MomochiSandayu_R41HypnoA=true,Fh_MomochiSandayu_R41BurrowA=true,Fh_MomochiSandayu_R41StormA=true,Fh_SakaiTadatsugu_R41Idle4=true,Fh_SakaiTadatsugu_R41Idle6=true,Fh_SakaiTadatsugu_R41Idle10=true,Fh_SakaiTadatsugu_R41Run4=true,Fh_SakaiTadatsugu_R41AtkA=true,Fh_SakaiTadatsugu_R41AtkB=true,Fh_SakaiTadatsugu_R41AtkC=true,Fh_SakaiTadatsugu_R41Crit1=true,Fh_SakaiTadatsugu_R41Crit2=true,Fh_SakaiTadatsugu_R41Crit3=true,Fh_SakaiTadatsugu_R41Hit=true,Fh_SakaiTadatsugu_R41Death=true,Fh_SakaiTadatsugu_R41CastA=true,Fh_SakaiTadatsugu_R41ValiantA=true,Fh_SakaiTadatsugu_R41CourageA=true,Fh_SakaiTadatsugu_R41CounterA=true,Fh_SakaiTadatsugu_R41CrusadeA=true,Fh_IiNaomasa_R41Idle4=true,Fh_IiNaomasa_R41Idle6=true,Fh_IiNaomasa_R41Idle10=true,Fh_IiNaomasa_R41Run4=true,Fh_IiNaomasa_R41AtkA=true,Fh_IiNaomasa_R41AtkB=true,Fh_IiNaomasa_R41AtkC=true,Fh_IiNaomasa_R41Crit1=true,Fh_IiNaomasa_R41Crit2=true,Fh_IiNaomasa_R41Crit3=true,Fh_IiNaomasa_R41Hit=true,Fh_IiNaomasa_R41Death=true,Fh_IiNaomasa_R41CastA=true,Fh_IiNaomasa_R41PowerA=true,Fh_IiNaomasa_R41MeteorA=true,Fh_IiNaomasa_R41FlameA=true,Fh_IiNaomasa_R41FuryA=true,Fh_TachibanaMuneshige_R41Idle4=true,Fh_TachibanaMuneshige_R41Idle6=true,Fh_TachibanaMuneshige_R41Idle10=true,Fh_TachibanaMuneshige_R41Run4=true,Fh_TachibanaMuneshige_R41AtkA=true,Fh_TachibanaMuneshige_R41AtkB=true,Fh_TachibanaMuneshige_R41AtkC=true,Fh_TachibanaMuneshige_R41Crit1=true,Fh_TachibanaMuneshige_R41Crit2=true,Fh_TachibanaMuneshige_R41Crit3=true,Fh_TachibanaMuneshige_R41Hit=true,Fh_TachibanaMuneshige_R41Death=true,Fh_TachibanaMuneshige_R41CastA=true,Fh_TachibanaMuneshige_R41RaikiriA=true,Fh_TachibanaMuneshige_R41SpeedA=true,Fh_TachibanaMuneshige_R41EyeA=true,Fh_TachibanaMuneshige_R41UnrivA=true,Fh_MaedaKeiji_R40Idle4=true,Fh_MaedaKeiji_R40Idle6=true,Fh_MaedaKeiji_R40Idle10=true,Fh_MaedaKeiji_R40Run4=true,Fh_MaedaKeiji_R40AtkA=true,Fh_MaedaKeiji_R40AtkB=true,Fh_MaedaKeiji_R40AtkC=true,Fh_MaedaKeiji_R40Crit1=true,Fh_MaedaKeiji_R40Crit2=true,Fh_MaedaKeiji_R40Crit3=true,Fh_MaedaKeiji_R40Hit=true,Fh_MaedaKeiji_R40Death=true,Fh_MaedaKeiji_R40CastA=true,Fh_MaedaKeiji_R40MatsuA=true,Fh_MaedaKeiji_R40DanceA=true,Fh_MaedaKeiji_R40FlashA=true,Fh_KakizakiKageie_R40Idle4=true,Fh_KakizakiKageie_R40Idle6=true,Fh_KakizakiKageie_R40Idle10=true,Fh_KakizakiKageie_R40Run4=true,Fh_KakizakiKageie_R40AtkA=true,Fh_KakizakiKageie_R40AtkB=true,Fh_KakizakiKageie_R40AtkC=true,Fh_KakizakiKageie_R40Crit1=true,Fh_KakizakiKageie_R40Crit2=true,Fh_KakizakiKageie_R40Crit3=true,Fh_KakizakiKageie_R40Hit=true,Fh_KakizakiKageie_R40Death=true,Fh_KakizakiKageie_R40CastA=true,Fh_KakizakiKageie_R40ShieldA=true,Fh_KakizakiKageie_R40SoulA=true,Fh_KakizakiKageie_R40FlashA=true,Fh_KakizakiKageie_R40PurgA=true,Fh_TakigawaKazumasu_R40Idle4=true,Fh_TakigawaKazumasu_R40Idle6=true,Fh_TakigawaKazumasu_R40Idle10=true,Fh_TakigawaKazumasu_R40Run4=true,Fh_TakigawaKazumasu_R40AtkA=true,Fh_TakigawaKazumasu_R40AtkB=true,Fh_TakigawaKazumasu_R40AtkC=true,Fh_TakigawaKazumasu_R40Crit1=true,Fh_TakigawaKazumasu_R40Crit2=true,Fh_TakigawaKazumasu_R40Crit3=true,Fh_TakigawaKazumasu_R40Hit=true,Fh_TakigawaKazumasu_R40Death=true,Fh_TakigawaKazumasu_R40CastA=true,Fh_TakigawaKazumasu_R40FlyA=true,Fh_TakigawaKazumasu_R40SoulA=true,Fh_TakigawaKazumasu_R40PhantomA=true,Fh_TakigawaKazumasu_R40AsuraA=true,Fh_SakakibaraYasumasa_R39Idle4=true,Fh_SakakibaraYasumasa_R39Idle6=true,Fh_SakakibaraYasumasa_R39Idle10=true,Fh_SakakibaraYasumasa_R39Run4=true,Fh_SakakibaraYasumasa_R39AtkA2=true,Fh_SakakibaraYasumasa_R39AtkB2=true,Fh_SakakibaraYasumasa_R39AtkC2=true,Fh_SakakibaraYasumasa_R39Crit12=true,Fh_SakakibaraYasumasa_R39Crit22=true,Fh_SakakibaraYasumasa_R39Crit32=true,Fh_SakakibaraYasumasa_R39Hit=true,Fh_SakakibaraYasumasa_R39Death=true,Fh_SakakibaraYasumasa_R39CastA=true,Fh_SakakibaraYasumasa_R39SkullA=true,Fh_SakakibaraYasumasa_R39SteadfastA=true,Fh_SakakibaraYasumasa_R39WarcryA=true,Fh_SakakibaraYasumasa_R39IndomitableA=true,Fh_AkechiHidemitsu_R39Idle4=true,Fh_AkechiHidemitsu_R39Idle6=true,Fh_AkechiHidemitsu_R39Idle10=true,Fh_AkechiHidemitsu_R39Run4=true,Fh_AkechiHidemitsu_R39AtkA2=true,Fh_AkechiHidemitsu_R39AtkB2=true,Fh_AkechiHidemitsu_R39AtkC2=true,Fh_AkechiHidemitsu_R39Crit12=true,Fh_AkechiHidemitsu_R39Crit22=true,Fh_AkechiHidemitsu_R39Crit32=true,Fh_AkechiHidemitsu_R39Hit=true,Fh_AkechiHidemitsu_R39Death=true,Fh_AkechiHidemitsu_R39CastA=true,Fh_AkechiHidemitsu_R39CullingA=true,Fh_AkechiHidemitsu_R39KyokaA=true,Fh_AkechiHidemitsu_R39MirageA=true,Fh_AkechiHidemitsu_R39PhantomA=true,
  Fh_Nohime_R33AtkR2=true,Fh_Nohime_R33Idle=true,Fh_Nohime_R33Run=true,Fh_Nohime_R33AtkR=true,Fh_Nohime_R33AtkL=true,Fh_Nohime_R33AtkX=true,Fh_Nohime_R33Crit1=true,Fh_Nohime_R33Crit2=true,Fh_Nohime_R33Crit3=true,Fh_Nohime_R33Crit3b=true,Fh_Nohime_R33Crit3c=true,Fh_Nohime_R33Crit3d=true,Fh_Nohime_R33Hit=true,Fh_Nohime_R33Death=true,Fh_Nohime_R33Cast=true,Fh_Nohime_R33Volley=true,Fh_Nohime_R33Kick=true,Fh_Nohime_R33Bomb=true,Fh_Nohime_R33Idle4=true,Fh_Nohime_R33Idle6=true,Fh_Nohime_R33Idle10=true,Fh_Nohime_R33Run4=true,Fh_Nohime_R33DeathA=true,Fh_Nohime_R33CastA=true,Fh_Nohime_R33AtkA=true,Fh_Nohime_R33AtkB=true,Fh_Nohime_R33AtkC=true,Fh_Nohime_R33CritA=true,Fh_Nohime_R33CritB=true,Fh_Nohime_R33CritC=true,Fh_Nohime_R33VolleyA=true,Fh_Nohime_R33KickA=true,Fh_Nohime_R33BombA=true,Fh_Inahime_R32AtkA=true,Fh_Inahime_R32AtkB=true,Fh_Inahime_R32AtkC=true,Fh_Inahime_R32CritA=true,Fh_Inahime_R32CritB=true,Fh_Inahime_R32CritC=true,Fh_Inahime_R32VenomA=true,Fh_Inahime_R32PrayA=true,Fh_Inahime_R32MeldA=true,Fh_Inahime_R32CastA=true,Fh_Inahime_R32DeathA=true,Fh_Inahime_R32Atk=true,Fh_Inahime_R32Atk2=true,Fh_Inahime_R32Crit=true,Fh_Inahime_R32Multi=true,Fh_Inahime_R32Sky=true,Fh_Inahime_R32Idle=true,Fh_Inahime_R32Run=true,Fh_Inahime_R32Hit=true,Fh_Inahime_R32Death=true,Fh_Inahime_R32Idle4=true,Fh_Inahime_R32Idle6=true,Fh_Inahime_R32Idle10=true,Fh_Inahime_R32Run4=true,Fh_SasakiKojiro_R26Atk8=true,Fh_SasakiKojiro_R26Atk7=true,Fh_SasakiKojiro_R26AtkW1=true,Fh_Tamako_R29Crit2=true,Fh_Tamako_R29AtkA=true,Fh_Tamako_R29AtkB=true,Fh_Tamako_R29AtkC=true,Fh_Tamako_R29CritA=true,Fh_Tamako_R29CritB=true,Fh_Tamako_R29CritC=true,Fh_Tamako_R29ScatA=true,Fh_Tamako_R29BurstA=true,Fh_Tamako_R29HundA=true,Fh_Tamako_R29CastA=true,Fh_Tamako_R29DeathA=true,Fh_Tamako_R29Atk=true,Fh_Tamako_R29Atk2=true,Fh_Tamako_R29Crit=true,Fh_Tamako_R29Multi=true,Fh_Tamako_R29Sky=true,Fh_Tamako_R29Idle=true,Fh_Tamako_R29Run=true,Fh_Tamako_R29Hit=true,Fh_Tamako_R29Death=true,Fh_Tamako_R29Idle4=true,Fh_Tamako_R29Idle6=true,Fh_Tamako_R29Idle10=true,Fh_Tamako_R29Run4=true,Fh_SaikaMagoichi_R28Idle4=true,Fh_SaikaMagoichi_R28Idle6=true,Fh_SaikaMagoichi_R28Idle10=true,Fh_SaikaMagoichi_R28Run4=true,Fh_DateRider_GunIdle=true,Fh_DateRider_GunRun=true,Fh_SaikaMagoichi_R28AimIdle=true,Fh_SaikaMagoichi_R28StIdle=true,Fh_SaikaMagoichi_R28AtkA=true,Fh_SaikaMagoichi_R28AtkB=true,Fh_SaikaMagoichi_R28AtkC=true,Fh_SaikaMagoichi_R28CritA=true,Fh_SaikaMagoichi_R28CritB=true,Fh_SaikaMagoichi_R28CritC=true,Fh_DateRider_GunShot=true,Fh_DateRider_GunShot2=true,Fh_DateRider_GunShot3=true,Fh_DateRider_GunCritA=true,Fh_DateRider_GunCritB=true,Fh_DateRider_GunCritC=true,Fh_DateRider_GunDash=true,Fh_DateRider_GunCast=true,Fh_DateRider_GunHit=true,Fh_DateRider_GunDeath=true,Fh_SaikaMagoichi_R28AimAtk=true,Fh_SaikaMagoichi_R28AimCrit=true,Fh_SaikaMagoichi_R28StAtk=true,Fh_SaikaMagoichi_R28Volley=true,Fh_SaikaMagoichi_R28SnipA=true,Fh_SaikaMagoichi_R28CorpsA=true,Fh_SaikaMagoichi_R28CastA=true,Fh_SaikaMagoichi_R28Atk=true,Fh_SaikaMagoichi_R28Crit=true,Fh_SaikaMagoichi_R28Crit2=true,Fh_SaikaMagoichi_R28Idle=true,Fh_SaikaMagoichi_R28Run=true,Fh_SaikaMagoichi_R28Hit=true,Fh_SaikaMagoichi_R28Death=true,Fh_SaikaMagoichi_R28Corps=true,Fh_SaikaMagoichi_R28Sniper=true,Fh_SaikaMagoichi_R28Aim=true,Fh_SaikaMagoichi_R28Stage=true,Fh_HondaTadakatsu_R27Crit3=true,Fh_HondaTadakatsu_R27CastA=true,Fh_HondaTadakatsu_R27RedA=true,Fh_HondaTadakatsu_R27StrongA=true,Fh_HondaTadakatsu_R27UnscA=true,Fh_HondaTadakatsu_R27RouseA=true,Fh_HondaTadakatsu_R27Atk3=true,Fh_HondaTadakatsu_R27Crit=true,Fh_HondaTadakatsu_R27Run=true,Fh_HondaTadakatsu_R27Hit=true,Fh_HondaTadakatsu_R27Cast=true,Fh_HondaTadakatsu_R27RedThunder=true,Fh_HondaTadakatsu_R27Strongest=true,Fh_HondaTadakatsu_R27Unscathed=true,Fh_HondaTadakatsu_R27Atk2=true,Fh_HondaTadakatsu_R27Crit2=true,Fh_HondaTadakatsu_R27Idle2=true,Fh_HondaTadakatsu_R27Death2=true,Fh_HondaTadakatsu_R27Rouse2=true,Fh_HondaTadakatsu_R27Idle=true,Fh_HondaTadakatsu_R27Idle4=true,Fh_HondaTadakatsu_R27Idle6=true,Fh_HondaTadakatsu_R27Idle10=true,Fh_HondaTadakatsu_R27Run4=true,Fh_HondaTadakatsu_R27AtkAL=true,Fh_HondaTadakatsu_R27AtkA=true,Fh_HondaTadakatsu_R27AtkBL=true,Fh_HondaTadakatsu_R27AtkB=true,Fh_HondaTadakatsu_R27AtkCL=true,Fh_HondaTadakatsu_R27AtkC=true,Fh_HondaTadakatsu_R27CritAL=true,Fh_HondaTadakatsu_R27CritA=true,Fh_HondaTadakatsu_R27CritBL=true,Fh_HondaTadakatsu_R27CritB=true,Fh_HondaTadakatsu_R27CritCL=true,Fh_HondaTadakatsu_R27CritC=true,Fh_HondaTadakatsu_R27Death=true,Fh_HondaTadakatsu_R27Rouse=true,Fh_SasakiKojiro_R26CritX=true,Fh_SasakiKojiro_R26Atk4=true,Fh_SasakiKojiro_R26Atk2=true,Fh_SasakiKojiro_R26AtkU1=true,Fh_SasakiKojiro_R26AtkU2=true,Fh_SasakiKojiro_R26AtkU3=true,Fh_SasakiKojiro_R26Atk3=true,Fh_SasakiKojiro_R26Crit2=true,Fh_SasakiKojiro_R26CritH=true,Fh_SasakiKojiro_R26Nest2=true,Fh_SasakiKojiro_R26Atk=true,Fh_SasakiKojiro_R26AtkS1=true,Fh_SasakiKojiro_R26AtkS2=true,Fh_SasakiKojiro_R26AtkS3=true,Fh_SasakiKojiro_R26Crit=true,Fh_SasakiKojiro_R26CritS1=true,Fh_SasakiKojiro_R26CritS2=true,Fh_SasakiKojiro_R26CritS3=true,Fh_SasakiKojiro_R26Idle=true,Fh_SasakiKojiro_R26Idle4=true,Fh_SasakiKojiro_R26Idle6=true,Fh_SasakiKojiro_R26Idle10=true,Fh_SasakiKojiro_R26Run=true,Fh_SasakiKojiro_R26Run4=true,Fh_SasakiKojiro_R26Hit=true,Fh_SasakiKojiro_R26Death=true,Fh_SasakiKojiro_R26Cast=true,Fh_SasakiKojiro_R26Ganryu=true,Fh_SasakiKojiro_R26Nest=true,Fh_SasakiKojiro_R26Swallow=true,Fh_SasakiKojiro_R26Mist=true,Fh_DateMasamune_R24GunCritS1=true,Fh_DateMasamune_R24GunCritS2=true,Fh_DateMasamune_R24GunAtkD=true,Fh_DateMasamune_R24GunIdleF=true,Fh_DateMasamune_R24GunRunF=true,Fh_DateMasamune_R24GunAtkAF=true,Fh_DateMasamune_R24GunAtkC=true,Fh_DateMasamune_R24GunCritCF=true,Fh_DateMasamune_R24GunDashF=true,Fh_DateMasamune_R24GunCast=true,Fh_DateMasamune_R23Cast3=true,Fh_DateMasamune_R23Cast2=true,Fh_DateMasamune_R23Idle4=true,Fh_DateMasamune_R23Idle6=true,Fh_DateMasamune_R23Idle10=true,Fh_DateMasamune_R23Dash2=true,Fh_DateMasamune_R23Hit3=true,Fh_DateMasamune_R23Death2=true,Fh_DateMasamune_R23Idle2=true,Fh_DateMasamune_R23Cast1=true,Fh_DateMasamune_Reel22Zhong=true,Fh_DateMasamune_Reel22ZhongS1=true,Fh_DateMasamune_R23Run1=true,Fh_DateMasamune_Reel22KuaiS5=true,Fh_DateMasamune_Reel22KuaiS6=true,Fh_DateMasamune_Reel22KuaiS7=true,Fh_DateMasamune_Reel22FreeS4=true,Fh_DateMasamune_Reel22FreeS5=true,Fh_DateMasamune_Reel22FreeS6=true,Fh_DateMasamune_Reel22KuaiS1=true,Fh_DateMasamune_Reel22KuaiS2=true,Fh_DateMasamune_Reel22KuaiS3=true,Fh_DateMasamune_Reel22KuaiS4=true,Fh_DateMasamune_Reel22FreeS1=true,Fh_DateMasamune_Reel22FreeS2=true,Fh_DateMasamune_Reel22FreeS3=true,Fh_DateMasamune_Reel22Kuai=true,Fh_DateMasamune_Reel22Free=true,Fh_DateMasamune_Reel19C3=true,Fh_DateMasamune_Reel19C3S1=true,Fh_DateMasamune_Reel19C3S2=true,Fh_DateMasamune_Reel19C3S3=true,Fh_DateMasamune_IdleKY=true,Fh_DateMasamune_Critical3KY=true,Fh_DateMasamune_Idle6KY=true,Fh_DateMasamune_Attack3KY=true,Fh_DateMasamune_AttackKY=true,Fh_DateMasamune_CriticalKY=true,Fh_DateMasamune_AttackKY14=true,Fh_DateMasamune_CriticalKY14=true,Fh_DateMasamune_Critical3KY2=true,Fh_DateMasamune_DashKY=true,Fh_DateMasamune_DeathKY=true,Fh_DateMasamune_RunKW2=true,Fh_DateMasamune_HitKW=true,Fh_DateMasamune_DeathKW=true,Fh_DateMasamune_RunKW=true,Fh_DateMasamune_Attack2KW5=true,Fh_DateMasamune_Attack3KW5=true,Fh_DateMasamune_Attack2KW4=true,Fh_DateMasamune_CriticalKW3=true,Fh_DateMasamune_Attack3KW4=true,Fh_DateMasamune_DashKW2=true,Fh_DateMasamune_Attack2KW3=true,Fh_DateMasamune_Attack3KW3=true,Fh_DateMasamune_CriticalKW2=true,Fh_DateMasamune_DashKW=true,Fh_DateMasamune_HitA=true,Fh_DateMasamune_DeathA=true,Fh_DateMasamune_Critical3A=true,Fh_DateMasamune_AttackKW2=true,Fh_DateMasamune_Critical3KW4=true,Fh_DateMasamune_CastKW3=true,Fh_DateMasamune_Attack2KW2=true,Fh_DateMasamune_Critical2KW=true,Fh_DateMasamune_CastKW=true,Fh_DateMasamune_CastKW2=true,Fh_DateMasamune_Attack3KW2=true,Fh_DateMasamune_AttackKW=true,Fh_DateMasamune_CriticalKW=true,Fh_DateMasamune_Critical3KW3=true,Fh_MaedaKeiji_AttackHB=true,Fh_HondaTadakatsu_Idle10H2=true,Fh_DateMasamune_IdleK=true,Fh_DateMasamune_IdleK2=true,Fh_DateMasamune_Idle6K=true,Fh_DateMasamune_Idle10K=true,Fh_DateMasamune_Idle6KW=true,Fh_DateMasamune_Idle6KW2=true,Fh_HondaTadakatsu_Idle6H=true,Fh_HondaTadakatsu_Idle10H=true,Fh_MaedaKeiji_IdleM2=true,Fh_MaedaKeiji_Idle6M2=true,Fh_OkumaTomohide_IdleO2=true,Fh_MaedaKeiji_IdleM=true,Fh_MaedaKeiji_Idle6M=true,Fh_OkumaTomohide_IdleO=true,Fh_ShimazuYoshihiro_IdleS=true,Fh_ShimazuYoshihiro_IdleS2=true,Fh_Inahime_IdleB2=true,Fh_MaedaToshiie_IdleM=true,Fh_MaedaToshiie_Idle6M=true,Fh_MaedaToshiie_Idle10M=true,Fh_MaedaToshiie_CastM=true,Fh_HattoriHanzo_AttackJ8G=true,Fh_HattoriHanzo_CastJ8G=true,Fh_HattoriHanzo_HitJ8G=true,Fh_HondaTadakatsu_Attack3J3G=true,
  Fh_HattoriHanzo_HitJ9G=true,Fh_HattoriHanzo_CastJ9G=true,Fh_HattoriHanzo_MoveJ9G=true,Fh_SasakiKojiro_Critical2G=true,Fh_SasakiKojiro_SwallowNestG=true,
  Fh_HattoriHanzo_CastJ9G2=true,Fh_HattoriHanzo_HitJ9G2=true,Fh_HondaTadakatsu_Attack3J4G=true,Fh_HondaTadakatsu_Attack3J4G2=true,Fh_DateMasamune_GunIdleG2F=true,Fh_DateMasamune_GunRunKW=true,Fh_DateMasamune_GunRunKW2=true,Fh_DateMasamune_GunDashKW=true,Fh_HattoriHanzo_Attack3S2=true,Fh_HattoriHanzo_Critical3S2=true,Fh_HattoriHanzo_IdleS2=true,Fh_HattoriHanzo_Idle6S2=true,Fh_HattoriHanzo_Idle10S2=true,Fh_HattoriHanzo_WalkS2=true,Fh_HattoriHanzo_Attack3S3=true,Fh_HattoriHanzo_Idle6S3=true,Fh_HattoriHanzo_Idle10S3=true,Fh_HattoriHanzo_RunS=true,Fh_HattoriHanzo_RunS2=true,Fh_HattoriHanzo_Idle10S4=true,Fh_SasakiKojiro_AttackM=true,Fh_SasakiKojiro_Attack2N=true,Fh_SasakiKojiro_Critical2N=true,Fh_SasakiKojiro_CriticalN=true,Fh_SasakiKojiro_CriticalN2=true,Fh_SasakiKojiro_Attack2N2=true,Fh_SasakiKojiro_WalkN2=true,Fh_SasakiKojiro_WalkN3=true,Fh_SasakiKojiro_Attack2M=true,Fh_SasakiKojiro_Attack2Q=true,Fh_TokugawaIeyasu_IdleT=true,Fh_TokugawaIeyasu_IdleT2=true,Fh_TokugawaIeyasu_CastT=true,Fh_TokugawaIeyasu_AttackT=true,Fh_TokugawaIeyasu_AttackT2=true,Fh_TokugawaIeyasu_Idle6T=true,Fh_TokugawaIeyasu_Idle10T=true,Fh_TokugawaIeyasu_Attack2T=true,Fh_TokugawaIeyasu_Attack3T=true,Fh_TokugawaIeyasu_Attack2T2=true,Fh_TokugawaIeyasu_CriticalT=true,Fh_TokugawaIeyasu_Critical2T=true,Fh_TokugawaIeyasu_Critical3T=true,Fh_TokugawaIeyasu_CriticalT2=true,Fh_TokugawaIeyasu_Critical2T2=true,Fh_TokugawaIeyasu_Critical3T2=true,Fh_YamagataMasakage_IdleT=true,Fh_YamagataMasakage_CastT=true,Fh_YamagataMasakage_AttackT=true,Fh_YamagataMasakage_AttackT2=true,Fh_YamagataMasakage_Attack2T=true,Fh_YamagataMasakage_Attack3T=true,Fh_YamagataMasakage_Attack2T2=true,Fh_YamagataMasakage_Attack3T2=true,Fh_YamagataMasakage_CriticalT=true,Fh_YamagataMasakage_CriticalT2=true,Fh_YamagataMasakage_Critical2T2=true,Fh_YamagataMasakage_Critical3T2=true,Fh_YamagataMasakage_Critical2T=true,Fh_YamagataMasakage_Critical3T=true,Fh_YamagataMasakage_Idle6T=true,Fh_YamagataMasakage_Idle10T=true,Fh_SasakiKojiro_CriticalM=true,Fh_SasakiKojiro_Critical2M=true,Fh_SasakiKojiro_Idle6M=true,Fh_SasakiKojiro_Idle10M=true,Fh_DateMasamune_GunRunG4F=true,Fh_SanadaYukimura_AttackY=true,Fh_SanadaYukimura_Attack2Y=true,Fh_SanadaYukimura_Attack3Y=true,Fh_SanadaYukimura_CriticalY=true,Fh_SanadaYukimura_Critical2Y=true,Fh_SanadaYukimura_Critical3Y=true,Fh_SanadaYukimura_Idle6Y=true,Fh_SanadaYukimura_Idle10Y=true,Fh_AsaiNagamasa_AttackG=true,Fh_AsaiNagamasa_Attack2G=true,Fh_AsaiNagamasa_Attack3G=true,Fh_AsaiNagamasa_CriticalG=true,Fh_AsaiNagamasa_Critical2G=true,Fh_AsaiNagamasa_Critical3G=true,Fh_AsaiNagamasa_CastG=true,Fh_AsaiNagamasa_Cast2G=true,Fh_AsaiNagamasa_Cast3G=true,Fh_DateMasamune_Critical2KW=true,Fh_DateMasamune_Attack2KW2=true,Fh_AsaiNagamasa_IdleG=true,Fh_AsaiNagamasa_Idle6G=true,Fh_AsaiNagamasa_Idle10G=true,Fh_DateMasamune_GunFireBlastG4F=true,Fh_DateMasamune_GunDashG4F=true,Fh_DateMasamune_GunTanegashimaG4F=true,Fh_MurakamiYoshikiyo_AttackK=true,Fh_MurakamiYoshikiyo_Attack2K=true,Fh_MurakamiYoshikiyo_Attack3K=true,Fh_MurakamiYoshikiyo_CriticalK=true,Fh_MurakamiYoshikiyo_Critical2K=true,Fh_MurakamiYoshikiyo_Critical3K=true,Fh_MurakamiYoshikiyo_Idle6K=true,Fh_MurakamiYoshikiyo_Idle10K=true,Fh_SanadaYukimura_AttackY3=true,Fh_SanadaYukimura_Attack2Y3=true,Fh_SanadaYukimura_Attack3Y3=true,Fh_SanadaYukimura_CriticalY3=true,Fh_SanadaYukimura_Critical2Y3=true,Fh_SanadaYukimura_Critical3Y3=true,Fh_DateMasamune_GunAttackG3F=true,Fh_DateMasamune_GunAttack2G3F=true,Fh_DateMasamune_GunCritical3G3F=true,Fh_DateMasamune_GunRunG3F=true,
  Fh_HattoriHanzo_Attack2S=true,Fh_HattoriHanzo_Attack3S=true,Fh_HattoriHanzo_CriticalS=true,Fh_HattoriHanzo_Critical2S=true,Fh_HattoriHanzo_Critical3S=true,Fh_HattoriHanzo_IdleS=true,Fh_HattoriHanzo_Idle6S=true,Fh_HattoriHanzo_Idle10S=true,Fh_HattoriHanzo_WalkS=true,
  Fh_DateMasamune_GunAttackGF=true,Fh_DateMasamune_GunAttack2GF=true,Fh_DateMasamune_GunAttack3GF=true,Fh_DateMasamune_GunCriticalGF=true,Fh_DateMasamune_GunCritical2GF=true,Fh_DateMasamune_GunCritical3G6RF=true,Fh_DateMasamune_GunCritical3GF=true,Fh_DateMasamune_GunWalkGF=true,Fh_DateMasamune_GunAttackG2F=true,Fh_DateMasamune_GunAttack2G2F=true,Fh_DateMasamune_GunCritical3G2F=true,Fh_DateMasamune_GunFireBlastG5F=true,Fh_DateMasamune_GunFireBlastG5FT=true,Fh_DateMasamune_GunFireBlastG5bF=true,Fh_DateMasamune_GunTanegashimaG5F=true,Fh_DateMasamune_GunDashG6F=true,Fh_DateMasamune_GunTanegashimaG6F=true,Fh_DateMasamune_GunDashG7F=true,Fh_DateMasamune_GunTanegashimaG7F=true,Fh_DateMasamune_GunTanegashimaG5bF=true,Fh_KojimaSadaoki_Idle6K=true,Fh_KojimaSadaoki_IdleK=true,Fh_KojimaSadaoki_Idle10K=true,Fh_KojimaSadaoki_AttackK=true,Fh_KojimaSadaoki_Attack2K=true,Fh_KojimaSadaoki_Attack3K=true,Fh_KojimaSadaoki_CriticalK=true,Fh_KojimaSadaoki_Critical2K=true,Fh_KojimaSadaoki_Critical3K=true}
-- 2026-11-23 服部動作組 Grok 片：平視原片、cam_audit CONSTRAIN（俯角 34～38°）的 4 支。
-- The prop track's camera pitch held within 2 degrees of level (flowhmr_prop_track.py --level-camera; B 2026-11-23, 巡檢核准):
-- Grok clips are shot level at waist height, yet the boxes fitted 兒島 IdleK 17 degrees off and its axe leaned 17 degrees
-- toward the camera in the game. Listed by clip only: 服部 Idle10S4 tracked that way went over the weapon jitter limit.
-- A bow held undrawn in the picture's plane (flowhmr_prop_track.py --bow-in-plane; 稻姬 CastB 2026-11-24, B／巡檢核准):
-- the bow hand parts the limbs, the tracker kept the upper one only and read half the chord as 56 degrees of lean toward
-- the camera, so the game laid the bow flat during cast. Listed by clip only; the delivered bow clips track as before.
M.BOW_IN_PLANE_ALL={Fh_ImagawaYoshimoto_R42Idle4=true,Fh_ImagawaYoshimoto_R42Idle6=true,Fh_ImagawaYoshimoto_R42Idle10=true,Fh_ImagawaYoshimoto_R42Run4=true,Fh_ImagawaYoshimoto_R42AtkA=true,Fh_ImagawaYoshimoto_R42AtkB=true,Fh_ImagawaYoshimoto_R42AtkC=true,Fh_ImagawaYoshimoto_R42Crit1=true,Fh_ImagawaYoshimoto_R42Crit2=true,Fh_ImagawaYoshimoto_R42Crit3=true,Fh_ImagawaYoshimoto_R42Hit=true,Fh_ImagawaYoshimoto_R42Death=true,Fh_ImagawaYoshimoto_R42CastA=true,Fh_ImagawaYoshimoto_R42GiantA=true,Fh_ImagawaYoshimoto_R42BluffA=true,Fh_MoriRanmaru_R42Idle4=true,Fh_MoriRanmaru_R42Idle6=true,Fh_MoriRanmaru_R42Idle10=true,Fh_MoriRanmaru_R42Run4=true,Fh_MoriRanmaru_R42AtkA=true,Fh_MoriRanmaru_R42AtkB=true,Fh_MoriRanmaru_R42AtkC=true,Fh_MoriRanmaru_R42Crit1=true,Fh_MoriRanmaru_R42Crit2=true,Fh_MoriRanmaru_R42Crit3=true,Fh_MoriRanmaru_R42Hit=true,Fh_MoriRanmaru_R42Death=true,Fh_MoriRanmaru_R42CastA=true,Fh_MoriRanmaru_R42EchoA=true,Fh_MoriRanmaru_R42StormA=true,Fh_MoriRanmaru_R42SamidareA=true,Fh_MoriRanmaru_R42ShunpoA=true,Fh_Inahime_R32CritBt=true,Fh_Inahime_R32Idle4=true,Fh_Inahime_R32Idle6=true,Fh_Inahime_R32Idle10=true,Fh_Inahime_R32Run4=true,Fh_Inahime_R32Hit=true,Fh_Inahime_R32DeathA=true,Fh_Inahime_R32CastA=true,Fh_Inahime_R32AtkA=true,Fh_Inahime_R32AtkB=true,Fh_Inahime_R32AtkC=true,Fh_Inahime_R32CritA=true,Fh_Inahime_R32CritB=true,Fh_Inahime_R32CritC=true,Fh_Inahime_R32VenomA=true,Fh_Inahime_R32PrayA=true,Fh_Inahime_R32MeldA=true,Fh_Tamako_R29Idle4=true,Fh_Tamako_R29Idle6=true,Fh_Tamako_R29Idle10=true,Fh_Tamako_R29Run4=true,Fh_Tamako_R29Hit=true,Fh_Tamako_R29DeathA=true,Fh_Tamako_R29CastA=true,Fh_Tamako_R29AtkA=true,Fh_Tamako_R29AtkB=true,Fh_Tamako_R29AtkC=true,Fh_Tamako_R29CritA=true,Fh_Tamako_R29CritB=true,Fh_Tamako_R29CritC=true,Fh_Tamako_R29ScatA=true,Fh_Tamako_R29BurstA=true,Fh_Tamako_R29HundA=true} -- 弓整支側拍、拉弓格也平行畫面（玉子 R29，B 2026-12-16；--bow-in-plane-all）
M.BOW_IN_PLANE={Fh_Inahime_CastB=true}
-- 持槍片的槍朝鏡頭內外的傾斜跟著握槍前臂（flowhmr_prop_track.py --gun-follow-arm），依「片名#手」（B 2026-11-29，巡檢：
-- 伊達的手槍在畫面上只露出約四分之一，用變短推算的傾斜分不出朝鏡頭或朝外；GunIdleG2F／GunCritical2GF／GunDashKW
-- 前臂朝鏡頭 25～40°、槍反而朝外 22～25°，遊戲俯視槍管和手臂垂直）。
M.GUN_FOLLOW_ARM={Fh_Nohime_R33Idle4=true,['Fh_Nohime_R33Idle4#l']=true,Fh_Nohime_R33Idle6=true,['Fh_Nohime_R33Idle6#l']=true,Fh_Nohime_R33Idle10=true,['Fh_Nohime_R33Idle10#l']=true,Fh_Nohime_R33Run4=true,['Fh_Nohime_R33Run4#l']=true,Fh_Nohime_R33Hit=true,['Fh_Nohime_R33Hit#l']=true,Fh_Nohime_R33DeathA=true,['Fh_Nohime_R33DeathA#l']=true,Fh_Nohime_R33CastA=true,['Fh_Nohime_R33CastA#l']=true,Fh_Nohime_R33AtkA=true,['Fh_Nohime_R33AtkA#l']=true,Fh_Nohime_R33AtkB=true,['Fh_Nohime_R33AtkB#l']=true,Fh_Nohime_R33AtkC=true,['Fh_Nohime_R33AtkC#l']=true,Fh_Nohime_R33CritA=true,['Fh_Nohime_R33CritA#l']=true,Fh_Nohime_R33CritB=true,['Fh_Nohime_R33CritB#l']=true,Fh_Nohime_R33CritC=true,['Fh_Nohime_R33CritC#l']=true,Fh_Nohime_R33VolleyA=true,['Fh_Nohime_R33VolleyA#l']=true,Fh_Nohime_R33KickA=true,['Fh_Nohime_R33KickA#l']=true,Fh_Nohime_R33BombA=true,['Fh_Nohime_R33BombA#l']=true,['Fh_DateMasamune_R24GunCritS1#l']=true,['Fh_DateMasamune_R24GunCritS2#l']=true,['Fh_DateMasamune_R24GunAtkD#l']=true,['Fh_DateMasamune_R24GunIdleF#l']=true,['Fh_DateMasamune_R24GunRunF#l']=true,['Fh_DateMasamune_R24GunAtkAF#l']=true,['Fh_DateMasamune_R24GunAtkC#l']=true,['Fh_DateMasamune_R24GunCritCF#l']=true,['Fh_DateMasamune_R24GunDashF#l']=true,['Fh_DateMasamune_R24GunCast#l']=true,['Fh_DateMasamune_Idle6KY#l']=true,['Fh_DateMasamune_Attack3KY#l']=true,['Fh_DateMasamune_AttackKY#l']=true,['Fh_DateMasamune_CriticalKY#l']=true,['Fh_DateMasamune_AttackKY14#l']=true,['Fh_DateMasamune_CriticalKY14#l']=true,['Fh_DateMasamune_Critical3KY2#l']=true,['Fh_DateMasamune_DashKY#l']=true,['Fh_DateMasamune_DeathKY#l']=true,['Fh_DateMasamune_GunDashKW#l']=true,['Fh_DateMasamune_GunIdleG2F#l']=true,['Fh_DateMasamune_GunCritical2GF#l']=true,['Fh_DateMasamune_GunAttack2G3F#l']=true,['Fh_DateMasamune_GunAttack3GF#l']=true,['Fh_DateMasamune_GunFireBlastG5FT#l']=true,['Fh_DateMasamune_GunRunKW2#l']=true,['Fh_DateMasamune_GunAttackG3F#l']=true,['Fh_DateMasamune_GunCriticalGF#l']=true,['Fh_DateMasamune_GunCritical3G6RF#l']=true,['Fh_DateMasamune_IdleK2#l']=true,['Fh_DateMasamune_Idle10K#l']=true,['Fh_DateMasamune_Idle6KW2#l']=true,['Fh_DateMasamune_CastKW3#l']=true,['Fh_DateMasamune_Attack2KW5#l']=true,['Fh_DateMasamune_Attack3KW5#l']=true,['Fh_DateMasamune_Critical2KW#l']=true,['Fh_DateMasamune_CriticalKW3#l']=true,['Fh_DateMasamune_DashKW2#l']=true,['Fh_DateMasamune_DeathKW#l']=true,['Fh_DateMasamune_RunKW#l']=true,['Fh_DateMasamune_AttackKW2#l']=true}
-- A painted bow's chord from its whole paint (flowhmr_prop_track.py --bow-paint-chord; 稻姬 IdleB2 2026-11-24, B／巡檢核准):
-- the wide green upper limb went with the thick parts, the lower limb alone read 115 deg against the bow's 95 tip to tip,
-- and the game leaned the bow 15-20 deg. Listed by clip only, apart from BOW_IN_PLANE (CastB's track stays as verified).
M.BOW_PAINT_CHORD={Fh_Inahime_IdleB2=true}
-- A painted bow's chord from its two tips where both show (flowhmr_prop_track.py --bow-tip-paint; 稻姬 CritDownB 2026-11-24,
-- B／巡檢): aimed 30 deg down with FlowHMR's wrists 35-55 deg off the arrow, the limbs read 9/91 and the shot arrow on the
-- ground took the line; the magenta tips show in nearly every frame (91/91 with them). Listed by clip only.
-- A bow's string side from its bend on the picture, not from the string hand (flowhmr_prop_track.py --bow-face-bend; B 2026-11-27,
-- 巡檢 ok, 玉子 checked the videos): in 玉子's idles the hands stand apart, so the string took the hanging right hand's
-- side, 45-77 deg off the picture's (the bow edge-on where the video shows its bend). Listed by clip; drawing clips keep the hand.
M.BOW_FACE_BEND={Fh_ImagawaYoshimoto_R42Idle4=true,Fh_ImagawaYoshimoto_R42Idle6=true,Fh_ImagawaYoshimoto_R42Idle10=true,Fh_ImagawaYoshimoto_R42Run4=true,Fh_ImagawaYoshimoto_R42AtkA=true,Fh_ImagawaYoshimoto_R42AtkB=true,Fh_ImagawaYoshimoto_R42AtkC=true,Fh_ImagawaYoshimoto_R42Crit1=true,Fh_ImagawaYoshimoto_R42Crit2=true,Fh_ImagawaYoshimoto_R42Crit3=true,Fh_ImagawaYoshimoto_R42Hit=true,Fh_ImagawaYoshimoto_R42Death=true,Fh_ImagawaYoshimoto_R42CastA=true,Fh_ImagawaYoshimoto_R42GiantA=true,Fh_ImagawaYoshimoto_R42BluffA=true,Fh_MoriRanmaru_R42Idle4=true,Fh_MoriRanmaru_R42Idle6=true,Fh_MoriRanmaru_R42Idle10=true,Fh_MoriRanmaru_R42Run4=true,Fh_MoriRanmaru_R42AtkA=true,Fh_MoriRanmaru_R42AtkB=true,Fh_MoriRanmaru_R42AtkC=true,Fh_MoriRanmaru_R42Crit1=true,Fh_MoriRanmaru_R42Crit2=true,Fh_MoriRanmaru_R42Crit3=true,Fh_MoriRanmaru_R42Hit=true,Fh_MoriRanmaru_R42Death=true,Fh_MoriRanmaru_R42CastA=true,Fh_MoriRanmaru_R42EchoA=true,Fh_MoriRanmaru_R42StormA=true,Fh_MoriRanmaru_R42SamidareA=true,Fh_MoriRanmaru_R42ShunpoA=true,Fh_Inahime_R32CritBt=true,Fh_Inahime_R32CastA=true,Fh_Inahime_R32AtkA=true,Fh_Inahime_R32AtkB=true,Fh_Inahime_R32AtkC=true,Fh_Inahime_R32CritA=true,Fh_Inahime_R32CritB=true,Fh_Inahime_R32CritC=true,Fh_Inahime_R32VenomA=true,Fh_Inahime_R32PrayA=true,Fh_Inahime_R32MeldA=true,Fh_Inahime_R32DeathA=true,Fh_Inahime_R32Idle=true,Fh_Inahime_R32Run=true,Fh_Inahime_R32Hit=true,Fh_Inahime_R32Death=true,Fh_Inahime_R32Idle4=true,Fh_Inahime_R32Idle6=true,Fh_Inahime_R32Idle10=true,Fh_Inahime_R32Run4=true,Fh_Tamako_R29CastA=true,Fh_Tamako_R29AtkA=true,Fh_Tamako_R29AtkB=true,Fh_Tamako_R29AtkC=true,Fh_Tamako_R29CritA=true,Fh_Tamako_R29CritB=true,Fh_Tamako_R29CritC=true,Fh_Tamako_R29ScatA=true,Fh_Tamako_R29BurstA=true,Fh_Tamako_R29HundA=true,Fh_Tamako_R29DeathA=true,Fh_Tamako_R29Idle=true,Fh_Tamako_R29Run=true,Fh_Tamako_R29Hit=true,Fh_Tamako_R29Death=true,Fh_Tamako_R29Idle4=true,Fh_Tamako_R29Idle6=true,Fh_Tamako_R29Idle10=true,Fh_Tamako_R29Run4=true,Fh_Tamako_Idle4T=true,Fh_Tamako_Idle6T=true,Fh_Tamako_Idle10T3=true}
-- A loop's weapon roll closed at its seam on the hand (flowhmr_ue_retarget.py weapon_aim roll_seam_close; B 2026-11-27): the
-- roll met on its carried reference opened again on the hand (玉子 Idle4T --bow-face-bend: 4.11 deg in one frame, limit 3).
M.ROLL_SEAM_CLOSE={Fh_ImagawaYoshimoto_R42Idle4=true,Fh_ImagawaYoshimoto_R42Idle6=true,Fh_ImagawaYoshimoto_R42Idle10=true,Fh_ImagawaYoshimoto_R42Run4=true,Fh_MoriRanmaru_R42Idle4=true,Fh_MoriRanmaru_R42Idle6=true,Fh_MoriRanmaru_R42Idle10=true,Fh_MoriRanmaru_R42Run4=true,Fh_Inahime_R32Idle10=true,Fh_Inahime_R32Run4=true,Fh_Inahime_R32Idle4=true,Fh_Tamako_R29Idle10=true,Fh_Tamako_R29Run4=true,Fh_Tamako_R29Idle4=true,Fh_DateMasamune_R24GunIdleF=true,Fh_DateMasamune_R24GunRunF=true,Fh_DateMasamune_Idle6KY='pinned',Fh_Tamako_Idle4T=true,Fh_Tamako_Idle6T=true,Fh_Tamako_Idle10T3=true}
-- 迴圈片的手在接縫閉合（B 2026-12-11，巡檢：伊達 R24GunIdleF 手槍接縫一格轉 20.8°；ROLL_SEAM_CLOSE 只作用在有量到刃面的主武器）。依 <片名> 或 <片名>#<手>。
M.HAND_SEAM_CLOSE={['Fh_DateMasamune_R24GunIdleF#l']=true}
M.BOW_TIP_PAINT={Fh_ImagawaYoshimoto_R42Idle4=true,Fh_ImagawaYoshimoto_R42Idle6=true,Fh_ImagawaYoshimoto_R42Idle10=true,Fh_ImagawaYoshimoto_R42Run4=true,Fh_ImagawaYoshimoto_R42AtkA=true,Fh_ImagawaYoshimoto_R42AtkB=true,Fh_ImagawaYoshimoto_R42AtkC=true,Fh_ImagawaYoshimoto_R42Crit1=true,Fh_ImagawaYoshimoto_R42Crit2=true,Fh_ImagawaYoshimoto_R42Crit3=true,Fh_ImagawaYoshimoto_R42Hit=true,Fh_ImagawaYoshimoto_R42Death=true,Fh_ImagawaYoshimoto_R42CastA=true,Fh_ImagawaYoshimoto_R42GiantA=true,Fh_ImagawaYoshimoto_R42BluffA=true,Fh_MoriRanmaru_R42Idle4=true,Fh_MoriRanmaru_R42Idle6=true,Fh_MoriRanmaru_R42Idle10=true,Fh_MoriRanmaru_R42Run4=true,Fh_MoriRanmaru_R42AtkA=true,Fh_MoriRanmaru_R42AtkB=true,Fh_MoriRanmaru_R42AtkC=true,Fh_MoriRanmaru_R42Crit1=true,Fh_MoriRanmaru_R42Crit2=true,Fh_MoriRanmaru_R42Crit3=true,Fh_MoriRanmaru_R42Hit=true,Fh_MoriRanmaru_R42Death=true,Fh_MoriRanmaru_R42CastA=true,Fh_MoriRanmaru_R42EchoA=true,Fh_MoriRanmaru_R42StormA=true,Fh_MoriRanmaru_R42SamidareA=true,Fh_MoriRanmaru_R42ShunpoA=true,Fh_Inahime_R32CritBt=true,Fh_Inahime_R32AtkA=true,Fh_Inahime_R32AtkB=true,Fh_Inahime_R32AtkC=true,Fh_Inahime_R32CritA=true,Fh_Inahime_R32CritB=true,Fh_Inahime_R32CritC=true,Fh_Inahime_R32VenomA=true,Fh_Inahime_R32PrayA=true,Fh_Inahime_R32MeldA=true,Fh_Inahime_R32CastA=true,Fh_Inahime_R32DeathA=true,Fh_Inahime_R32Atk=true,Fh_Inahime_R32Atk2=true,Fh_Inahime_R32Crit=true,Fh_Inahime_R32Multi=true,Fh_Inahime_R32Sky=true,Fh_Inahime_R32Idle=true,Fh_Inahime_R32Run=true,Fh_Inahime_R32Hit=true,Fh_Inahime_R32Death=true,Fh_Inahime_R32Idle4=true,Fh_Inahime_R32Idle6=true,Fh_Inahime_R32Idle10=true,Fh_Inahime_R32Run4=true,Fh_Tamako_R29Crit2=true,Fh_Tamako_R29AtkA=true,Fh_Tamako_R29AtkB=true,Fh_Tamako_R29AtkC=true,Fh_Tamako_R29CritA=true,Fh_Tamako_R29CritB=true,Fh_Tamako_R29CritC=true,Fh_Tamako_R29ScatA=true,Fh_Tamako_R29BurstA=true,Fh_Tamako_R29HundA=true,Fh_Tamako_R29CastA=true,Fh_Tamako_R29DeathA=true,Fh_Tamako_R29Atk=true,Fh_Tamako_R29Atk2=true,Fh_Tamako_R29Crit=true,Fh_Tamako_R29Multi=true,Fh_Tamako_R29Sky=true,Fh_Tamako_R29Idle=true,Fh_Tamako_R29Run=true,Fh_Tamako_R29Hit=true,Fh_Tamako_R29Death=true,Fh_Tamako_R29Idle4=true,Fh_Tamako_R29Idle6=true,Fh_Tamako_R29Idle10=true,Fh_Tamako_R29Run4=true,Fh_Inahime_CritDownB=true,
  -- 玉子 8 支（B 2026-11-25；PowerT pw_r8 21/21、弓長 0.66 對 0.667；色表 63ebbe25 tip 舊值給追蹤、tip_check 給檢查）
  Fh_Tamako_CritPowerT=true,Fh_Tamako_CritLowT=true,Fh_Tamako_CritSkyT=true,Fh_Tamako_Idle6T=true,Fh_Tamako_CastT=true,
  Fh_Tamako_Idle10T=true,Fh_Tamako_Attack2T=true,Fh_Tamako_Attack3T=true,
  -- 2026-11-27 SkyT 重拍 r3q（3/4 右前方，拉弦手不再被 FlowHMR 解到腰側）。
  Fh_Tamako_CritSkyT2=true,
  -- 2026-11-27 主 Idle 4 秒版改從 Idle6T 原片取 120 格（同側身持弓站姿，肩對齊 idle_2；色表 6b8f09fd）。
  Fh_Tamako_Idle4T=true,
  -- 2026-11-27 Idle10T 重拍 r3（10 秒 idle 新給 2 次的第 1 次，全程側身、右手不碰弓）。
  Fh_Tamako_Idle10T3=true}
-- The two-handed weapon eased in from the idle's line over the bake's start blend (flowhmr_ue_retarget.py hero_aim start_aim;
-- katana-mocap 2026-11-24, 村上 CastJ5R 版本三，巡檢、玉子選定): key 2's axe sat 60 degrees off the idle's, 5.7 with it.
-- Needs a bake with --start-pose and --start-blend; the idle's line comes from the shared retargeted idle. Listed by clip only.
-- 本多 Rouse（長槍組 2026-11-24，玉子放行）：起手轉成對齊 idle 之後，長槍從 idle 的線漸入。
-- A table gives the weapon its own window apart from the body's --start-blend: {from=key, frames=n, curve='smoothstep'|
-- 'linear'|'ease_out'}; the idle's line is held before `from`. Two level lines more than 120 degrees apart sweep level round
-- the front instead of the least turn (flowhmr_ue_retarget.py start_aim_sweep; 長槍組 真田 FirstWarrior, 巡檢核准).
-- 村上 CastJ5R（巡檢 2026-11-24）：實機 0.114 秒起播，融入改從第 3 格起、6 格（0.2 秒）；佐佐木組另試四版後再定。
-- 槍頭固定（B 2026-11-25，長槍組選、玉子放行）：整支片的槍頭繞槍軸相對正下方，固定成第 0 格（起手融入 idle）的角度，不跟 FlowHMR
-- 手腕轉（flowhmr_ue_retarget.py two_hand_fix）。true 是整支，{first,last} 是格範圍。真田 FirstWarrior 水平掃第 6～11 格刃面轉了
-- 250～280°，固定後每格 ≤14.2°。沒列的片不變。
M.FLAT_HEAD={Fh_SanadaYukimura_FirstWarrior=true,Fh_SanadaYukimura_R30Idle4=true,Fh_SanadaYukimura_R30Idle6=true,Fh_SanadaYukimura_R30Idle10=true,Fh_SanadaYukimura_R30Run4=true,Fh_SanadaYukimura_R30Hit=true,Fh_SanadaYukimura_R30Death=true,Fh_SanadaYukimura_R30AtkA=true,Fh_SanadaYukimura_R30AtkB=true,Fh_SanadaYukimura_R30AtkC=true,Fh_SanadaYukimura_R30CritB=true,Fh_SanadaYukimura_R30CritC=true,Fh_SanadaYukimura_R30CastA=true,Fh_SanadaYukimura_R30FangsA=true,Fh_SanadaYukimura_R30WarriorA=true,Fh_SanadaYukimura_R30RallyA=true,Fh_SanadaYukimura_R30CritA=true,Fh_AsaiNagamasa_R31Idle4=true,Fh_AsaiNagamasa_R31Idle6=true,Fh_AsaiNagamasa_R31Idle10=true,Fh_AsaiNagamasa_R31Run4=true,Fh_AsaiNagamasa_R31Hit=true,Fh_AsaiNagamasa_R31Death=true,Fh_AsaiNagamasa_R31AtkA=true,Fh_AsaiNagamasa_R31AtkB=true,Fh_AsaiNagamasa_R31AtkC=true,Fh_AsaiNagamasa_R31CritA=true,Fh_AsaiNagamasa_R31CritB=true,Fh_AsaiNagamasa_R31CritC=true,Fh_AsaiNagamasa_R31CastA=true,Fh_AsaiNagamasa_R31FangA=true,Fh_AsaiNagamasa_R31FlashA=true,Fh_AsaiNagamasa_R31SkyA=true,Fh_AsaiNagamasa_R31EndlessA=true,Fh_MaedaToshiie_R34Idle4=true,Fh_MaedaToshiie_R34Idle6=true,Fh_MaedaToshiie_R34Idle10=true,Fh_MaedaToshiie_R34Run4=true,Fh_MaedaToshiie_R34Hit=true,Fh_MaedaToshiie_R34Death=true,Fh_MaedaToshiie_R34SmashA=true,Fh_MaedaToshiie_R34SweepA=true,Fh_MaedaToshiie_R34ThrustA=true,Fh_MaedaToshiie_R34CritB=true,Fh_MaedaToshiie_R34CritC=true,Fh_MaedaToshiie_R34CastA=true,Fh_MaedaToshiie_R34ImpactA=true,Fh_MaedaToshiie_R34FuryA=true,Fh_MaedaToshiie_R34DivineA=true,Fh_MaedaToshiie_R34CritA=true}
M.START_AIM_BLEND={Fh_TakedaKatsuyori_R43AtkA={from=0,frames=8},Fh_TakedaKatsuyori_R43Crit2={from=0,frames=6},Fh_ShibataKatsuie_R43AtkA={from=0,frames=8},Fh_ShibataKatsuie_R43Crit1={from=0,frames=6},Fh_RyuzojiTakanobu_R43AtkA={from=0,frames=8},Fh_SakumaMorimasa_R43AtkA={from=0,frames=8},Fh_ChosokabeMotochika_R41AtkA={from=0,frames=8},Fh_ChosokabeMotochika_R41AtkB={from=0,frames=8},Fh_ChosokabeMotochika_R41AtkC={from=0,frames=8},Fh_ChosokabeMotochika_R41Crit1={from=0,frames=6},Fh_ChosokabeMotochika_R41Crit2={from=0,frames=6},Fh_ChosokabeMotochika_R41Crit3={from=0,frames=6},Fh_ChosokabeMotochika_R41Death={from=0,frames=6},Fh_ChosokabeMotochika_R41CastA={from=0,frames=4},Fh_ChosokabeMotochika_R41AegisA={from=0,frames=4},Fh_ChosokabeMotochika_R41BloodA={from=0,frames=4},Fh_ChosokabeMotochika_R41DanceA={from=0,frames=4},Fh_ChosokabeMotochika_R41DemonA={from=0,frames=4},Fh_BabaNobufusa_R41AtkA={from=0,frames=8},Fh_BabaNobufusa_R41AtkB={from=0,frames=8},Fh_BabaNobufusa_R41AtkC={from=0,frames=8},Fh_BabaNobufusa_R41Crit1={from=0,frames=6},Fh_BabaNobufusa_R41Crit2={from=0,frames=6},Fh_BabaNobufusa_R41Crit3={from=0,frames=6},Fh_BabaNobufusa_R41Death={from=0,frames=6},Fh_BabaNobufusa_R41CastA={from=0,frames=4},Fh_BabaNobufusa_R41WaveA={from=0,frames=4},Fh_BabaNobufusa_R41IntentA={from=0,frames=4},Fh_SakaiTadatsugu_R41AtkA={from=0,frames=8},Fh_SakaiTadatsugu_R41AtkB={from=0,frames=8},Fh_SakaiTadatsugu_R41AtkC={from=0,frames=8},Fh_SakaiTadatsugu_R41Crit1={from=0,frames=6},Fh_SakaiTadatsugu_R41Crit2={from=0,frames=6},Fh_SakaiTadatsugu_R41Crit3={from=0,frames=6},Fh_SakaiTadatsugu_R41Death={from=0,frames=6},Fh_SakaiTadatsugu_R41CastA={from=0,frames=4},Fh_SakaiTadatsugu_R41ValiantA={from=0,frames=4},Fh_SakaiTadatsugu_R41CourageA={from=0,frames=4},Fh_SakaiTadatsugu_R41CounterA={from=0,frames=4},Fh_SakaiTadatsugu_R41CrusadeA={from=0,frames=4},Fh_IiNaomasa_R41AtkA={from=0,frames=8},Fh_IiNaomasa_R41AtkB={from=0,frames=8},Fh_IiNaomasa_R41AtkC={from=0,frames=8},Fh_IiNaomasa_R41Crit1={from=0,frames=6},Fh_IiNaomasa_R41Crit2={from=0,frames=6},Fh_IiNaomasa_R41Crit3={from=0,frames=6},Fh_IiNaomasa_R41Death={from=0,frames=6},Fh_IiNaomasa_R41CastA={from=0,frames=4},Fh_IiNaomasa_R41PowerA={from=0,frames=4},Fh_IiNaomasa_R41MeteorA={from=0,frames=4},Fh_IiNaomasa_R41FlameA={from=0,frames=4},Fh_IiNaomasa_R41FuryA={from=0,frames=4},Fh_MaedaKeiji_R40AtkA={from=0,frames=8},Fh_MaedaKeiji_R40AtkB={from=0,frames=8},Fh_MaedaKeiji_R40AtkC={from=0,frames=8},Fh_MaedaKeiji_R40Crit1={from=0,frames=6},Fh_MaedaKeiji_R40Crit2={from=0,frames=6},Fh_MaedaKeiji_R40Crit3={from=0,frames=6},Fh_KakizakiKageie_R40AtkA={from=0,frames=8},Fh_KakizakiKageie_R40AtkB={from=0,frames=8},Fh_KakizakiKageie_R40AtkC={from=0,frames=8},Fh_KakizakiKageie_R40Crit1={from=0,frames=6},Fh_KakizakiKageie_R40Crit2={from=0,frames=6},Fh_KakizakiKageie_R40Crit3={from=0,frames=6},Fh_MaedaKeiji_R40CastA={from=0,frames=4},Fh_MaedaKeiji_R40MatsuA={from=0,frames=4},Fh_MaedaKeiji_R40DanceA={from=0,frames=4},Fh_MaedaKeiji_R40FlashA={from=0,frames=4},Fh_KakizakiKageie_R40CastA={from=0,frames=4},Fh_KakizakiKageie_R40ShieldA={from=0,frames=4},Fh_KakizakiKageie_R40SoulA={from=0,frames=4},Fh_KakizakiKageie_R40FlashA={from=0,frames=4},Fh_KakizakiKageie_R40PurgA={from=0,frames=4},Fh_MaedaKeiji_R40Death={from=0,frames=6},Fh_KakizakiKageie_R40Death={from=0,frames=6},Fh_HondaTadakatsu_R27AtkBL={from=0,frames=8},Fh_HondaTadakatsu_R27AtkB={from=0,frames=8},Fh_HondaTadakatsu_R27AtkCL={from=0,frames=8},Fh_HondaTadakatsu_R27AtkC={from=0,frames=8},Fh_HondaTadakatsu_R27CritAL={from=0,frames=8},Fh_HondaTadakatsu_R27CritA={from=0,frames=8},Fh_HondaTadakatsu_R27CritBL={from=0,frames=8},Fh_HondaTadakatsu_R27CritB={from=0,frames=8},Fh_HondaTadakatsu_R27CritCL={from=0,frames=8},Fh_HondaTadakatsu_R27CritC={from=0,frames=8},Fh_HondaTadakatsu_R27CastA={from=0,frames=4},Fh_HondaTadakatsu_R27RedA={from=0,frames=4},Fh_HondaTadakatsu_R27StrongA={from=0,frames=4},Fh_HondaTadakatsu_R27UnscA={from=0,frames=4},Fh_HondaTadakatsu_R27Death2={from=0,frames=6},Fh_MurakamiYoshikiyo_CastJ5R={from=3,frames=6},Fh_HondaTadakatsu_Rouse=true,Fh_SanadaYukimura_FirstWarrior=true,Fh_SanadaYukimura_R30AtkA={from=0,frames=8},Fh_SanadaYukimura_R30AtkB={from=0,frames=8},Fh_SanadaYukimura_R30AtkC={from=0,frames=8},Fh_SanadaYukimura_R30CritA={from=0,frames=8},Fh_SanadaYukimura_R30CritB={from=0,frames=8},Fh_SanadaYukimura_R30CritC={from=0,frames=8},Fh_SanadaYukimura_R30CastA={from=0,frames=4},Fh_SanadaYukimura_R30FangsA={from=0,frames=4},Fh_SanadaYukimura_R30WarriorA={from=0,frames=4},Fh_SanadaYukimura_R30RallyA={from=0,frames=4},Fh_SanadaYukimura_R30Death={from=0,frames=6},Fh_AsaiNagamasa_R31AtkA={from=0,frames=8},Fh_AsaiNagamasa_R31AtkB={from=0,frames=8},Fh_AsaiNagamasa_R31AtkC={from=0,frames=8},Fh_AsaiNagamasa_R31CritA={from=0,frames=8},Fh_AsaiNagamasa_R31CritB={from=0,frames=8},Fh_AsaiNagamasa_R31CritC={from=0,frames=8},Fh_AsaiNagamasa_R31CastA={from=0,frames=8},Fh_AsaiNagamasa_R31FangA={from=0,frames=8},Fh_AsaiNagamasa_R31FlashA={from=0,frames=8},Fh_AsaiNagamasa_R31SkyA={from=0,frames=8},Fh_AsaiNagamasa_R31EndlessA={from=0,frames=8},Fh_AsaiNagamasa_R31Death={from=0,frames=6},Fh_MaedaToshiie_R34SmashA={from=0,frames=8},Fh_MaedaToshiie_R34SweepA={from=0,frames=8},Fh_MaedaToshiie_R34ThrustA={from=0,frames=8},Fh_MaedaToshiie_R34CritA={from=0,frames=8},Fh_MaedaToshiie_R34CritB={from=0,frames=8},Fh_MaedaToshiie_R34CritC={from=0,frames=8},Fh_MaedaToshiie_R34CastA={from=0,frames=4},Fh_MaedaToshiie_R34ImpactA={from=0,frames=4},Fh_MaedaToshiie_R34FuryA={from=0,frames=4},Fh_MaedaToshiie_R34DivineA={from=0,frames=4},Fh_MaedaToshiie_R34Death={from=0,frames=6}}
-- C's start by clip (flowhmr_clip.lua bake --face-ramp-start and its --face-ramp-*; 巡檢 2026-11-24): what each formal bake
-- was run with by hand, so a hero_set run bakes it the same way. start = the idle's hips (DEG); end 'impact' for a gun or
-- a bow (default contact); end_back (default 3); share (default 1); from (default: the game's StartSeconds, OmContentClasses).
-- turn: --face-turn degrees for a clip whose pole turn the bake's own measure would not make (B 2026-11-25).
-- Taken from the shared baked json face_ramp of 11-24 (and 長槍組's 真田 Attack3 rs82, 玉子放行). A command-line flag wins.
M.FACE_RAMP_START={Fh_DateMasamune_Critical3KY={start=-0.5},
  Fh_AsaiNagamasa_Attack2G={start=-0.5},
  Fh_AsaiNagamasa_Attack3G={start=-0.5},
  Fh_AsaiNagamasa_AttackG={start=-0.5},
  -- 舊 Cast（起手 IdleG@43）：原本整支髖停在出手朝向，0.18 秒起播格對 idle 差 27.5°；from 0 讓轉身攤在 0～0.47 秒，起播格約 +10°（from 0.18 要 142°/s）。B 11-28
  Fh_AsaiNagamasa_Cast={start=-0.5,from=0},
  Fh_AsaiNagamasa_Critical2G={start=-0.5},
  Fh_AsaiNagamasa_Critical3={start=17.3},
  Fh_DateMasamune_Critical3A={start=-0.5},Fh_AsaiNagamasa_Critical3G={start=-0.5},
  Fh_AsaiNagamasa_CriticalG={start=-0.5},
  Fh_HattoriHanzo_Attack2S={start=0.1},
  Fh_HattoriHanzo_Attack3={start=0.1},
  Fh_HondaTadakatsu_Critical3={start=-73.3},
  Fh_Inahime_CastB={start=-54.8,['end']='impact'},
  Fh_KojimaSadaoki_CastJ5R={start=-0.5},
  Fh_MaedaKeiji_AttackHB={start=-13.3},
  Fh_MaedaToshiie_AttackYB={start=7.5},
  Fh_MurakamiYoshikiyo_CastJ5R={start=53.3,end_back=0},
  Fh_SaikaMagoichi_Attack={start=2.4,['end']='impact'},
  Fh_SaikaMagoichi_Attack3={start=2.4,['end']='impact'},
  Fh_SaikaMagoichi_Cast={start=2.4,['end']='impact'},
  Fh_SaitoDosan_Attack2D={start=-3,['end']='impact'},
  Fh_SaitoDosan_Attack3D={start=-3,['end']='impact'},
  Fh_SaitoDosan_AttackD={start=-3,['end']='impact'},
  Fh_SaitoDosan_CastD={start=-3,['end']='impact'},
  Fh_SaitoDosan_CriticalD={start=-3,['end']='impact'},
  Fh_SanadaYukimura_Attack2={start=-82.4},
  Fh_SanadaYukimura_Attack3={start=-82.4},
  -- 2026-11-24 長槍組 c3long（玉子選定）：--face-ramp-end-back 0。
  -- turn: --face-turn（長槍組 2026-11-25，玉子 ok）：face_weapon 判雙手相距 98 cm 不轉，HBFF 接觸槍向 83° 不過；加 -83 後接觸髖部 +4.9→-78.1、武器 21/21。
  Fh_SanadaYukimura_Critical2Y={start=-82.2,['end']='contact',end_back=0,turn=-83},
  Fh_SasakiKojiro_DreamMist={start=-17.4},
  Fh_TokugawaIeyasu_CastT={start=46.4},
  Fh_YamagataMasakage_Critical3T3={start=-0.7},
  Fh_YamagataMasakage_CriticalT2={start=-0.7},
}
-- 擬合的相機不合理（高度不在身高 0.45～1.15 倍、或俯仰超過 ±25°）就改用限制高度重擬合，片名前綴（B 2026-11-28，巡檢：先只對伊達）。
-- CAM_AUTO_SKIP：回歸變差、不套用的片。CAM_LEVEL／CAM_CONSTRAINED 上的片不受影響。
M.CAM_AUTO_CONSTRAIN={'Fh_SakakibaraYasumasa_R39','Fh_DateMasamune_'}
-- 2026-11-29 回歸（主刀、#l、body，新舊同 bake）：變差超過 1° 或 #l 從過變不過的 4 支不套用。
M.CAM_AUTO_SKIP={Fh_DateMasamune_AttackKW2=true,Fh_DateMasamune_CastKW3=true,Fh_DateMasamune_CriticalKW=true,Fh_DateMasamune_Idle10K=true}
M.CAM_LEVEL={Fh_DateMasamune_IdleKY=true,Fh_DateMasamune_Idle6KY=true,Fh_DateMasamune_IdleK2=true,Fh_DateMasamune_Idle6KW2=true,Fh_DateMasamune_Idle6K=true,Fh_KojimaSadaoki_Idle10K2=true,Fh_KojimaSadaoki_IdleK=true,Fh_MurakamiYoshikiyo_Idle10K=true}
-- 每隻手一把武器（openspec per-hand-weapon-mocap，巡檢 2026-11-24 濃姬雙槍、伊達刀槍）：列在這裡的片，另一隻手的武器
-- （英雄武器 both_hands 的鏡像，或 offhand=true 的 set 武器）另外追蹤（顏色 key <片名>#l／#r）、重定向（weapon_aim_2）、
-- 診斷（diag_armed_2）與檢查（flowhmr_weapon_check.py --offhand）。沒列的片完全照舊。
M.OFFHAND={Fh_Nohime_R33AtkR2=true,Fh_Nohime_R33Idle=true,Fh_Nohime_R33Run=true,Fh_Nohime_R33AtkR=true,Fh_Nohime_R33AtkL=true,Fh_Nohime_R33AtkX=true,Fh_Nohime_R33Crit1=true,Fh_Nohime_R33Crit2=true,Fh_Nohime_R33Crit3=true,Fh_Nohime_R33Crit3b=true,Fh_Nohime_R33Crit3c=true,Fh_Nohime_R33Crit3d=true,Fh_Nohime_R33Hit=true,Fh_Nohime_R33Death=true,Fh_Nohime_R33Cast=true,Fh_Nohime_R33Volley=true,Fh_Nohime_R33Kick=true,Fh_Nohime_R33Bomb=true,Fh_Nohime_R33Idle4=true,Fh_Nohime_R33Idle6=true,Fh_Nohime_R33Idle10=true,Fh_Nohime_R33Run4=true,Fh_Nohime_R33DeathA=true,Fh_Nohime_R33CastA=true,Fh_Nohime_R33AtkA=true,Fh_Nohime_R33AtkB=true,Fh_Nohime_R33AtkC=true,Fh_Nohime_R33CritA=true,Fh_Nohime_R33CritB=true,Fh_Nohime_R33CritC=true,Fh_Nohime_R33VolleyA=true,Fh_Nohime_R33KickA=true,Fh_Nohime_R33BombA=true,Fh_DateMasamune_R24GunCritS1=true,Fh_DateMasamune_R24GunCritS2=true,Fh_DateMasamune_R24GunAtkD=true,Fh_DateMasamune_R24GunIdleF=true,Fh_DateMasamune_R24GunRunF=true,Fh_DateMasamune_R24GunAtkAF=true,Fh_DateMasamune_R24GunAtkC=true,Fh_DateMasamune_R24GunCritCF=true,Fh_DateMasamune_R24GunDashF=true,Fh_DateMasamune_R24GunCast=true,Fh_DateMasamune_IdleKY=true,Fh_DateMasamune_Critical3KY=true,Fh_DateMasamune_Idle6KY=true,Fh_DateMasamune_Attack3KY=true,Fh_DateMasamune_AttackKY=true,Fh_DateMasamune_CriticalKY=true,Fh_DateMasamune_AttackKY14=true,Fh_DateMasamune_CriticalKY14=true,Fh_DateMasamune_Critical3KY2=true,Fh_DateMasamune_DashKY=true,Fh_DateMasamune_DeathKY=true,Fh_DateMasamune_RunKW2=true,Fh_DateMasamune_HitKW=true,Fh_DateMasamune_DeathKW=true,Fh_DateMasamune_RunKW=true,Fh_DateMasamune_Attack2KW5=true,Fh_DateMasamune_Attack3KW5=true,Fh_DateMasamune_Attack2KW4=true,Fh_DateMasamune_CriticalKW3=true,Fh_DateMasamune_Attack3KW4=true,Fh_DateMasamune_GunIdleG2F=true,Fh_DateMasamune_GunRunKW=true,Fh_DateMasamune_GunRunKW2=true,Fh_DateMasamune_GunDashKW=true,Fh_DateMasamune_GunAttackG3F=true,Fh_DateMasamune_GunAttack2G3F=true,Fh_DateMasamune_GunAttack3GF=true,Fh_DateMasamune_GunCriticalGF=true,Fh_DateMasamune_GunCritical2GF=true,Fh_DateMasamune_GunCritical3G6RF=true,Fh_DateMasamune_GunFireBlastG5FT=true,Fh_DateMasamune_DashKW2=true,Fh_DateMasamune_Attack2KW3=true,Fh_DateMasamune_Attack3KW3=true,Fh_DateMasamune_CriticalKW2=true,Fh_DateMasamune_DashKW=true,Fh_DateMasamune_Critical3A=true,Fh_DateMasamune_HitA=true,Fh_DateMasamune_DeathA=true,Fh_DateMasamune_FlashCutA=true,Fh_DateMasamune_AttackKW2=true,Fh_DateMasamune_Critical3KW4=true,Fh_DateMasamune_CastKW3=true,Fh_DateMasamune_Attack2KW2=true,Fh_DateMasamune_Attack3KW2=true,Fh_DateMasamune_Critical2KW=true,Fh_DateMasamune_IdleK=true,Fh_DateMasamune_IdleK2=true,Fh_DateMasamune_Idle6K=true,Fh_DateMasamune_Idle10K=true,Fh_DateMasamune_Idle6KW=true,Fh_DateMasamune_Idle6KW2=true,Fh_DateMasamune_Critical3KW=true,Fh_DateMasamune_AttackKW=true,Fh_DateMasamune_CriticalKW=true,Fh_DateMasamune_CastKW=true,Fh_DateMasamune_CastKW2=true,Fh_Nohime_IdleN=true,Fh_Nohime_IdleN2=true,Fh_Nohime_AttackN=true,Fh_Nohime_CastN=true}
M.CAM_CONSTRAINED={Fh_TakedaKatsuyori_R43Idle4=true,Fh_TakedaKatsuyori_R43AtkA=true,Fh_TakedaKatsuyori_R43Crit2=true,Fh_ShibataKatsuie_R43Idle4=true,Fh_ShibataKatsuie_R43AtkA=true,Fh_ShibataKatsuie_R43Crit1=true,Fh_RyuzojiTakanobu_R43Idle4=true,Fh_RyuzojiTakanobu_R43AtkA=true,Fh_SakumaMorimasa_R43Idle4=true,Fh_SakumaMorimasa_R43AtkA=true,Fh_ImagawaYoshimoto_R42Idle4=true,Fh_ImagawaYoshimoto_R42Idle6=true,Fh_ImagawaYoshimoto_R42Idle10=true,Fh_ImagawaYoshimoto_R42Run4=true,Fh_ImagawaYoshimoto_R42AtkA=true,Fh_ImagawaYoshimoto_R42AtkB=true,Fh_ImagawaYoshimoto_R42AtkC=true,Fh_ImagawaYoshimoto_R42Crit1=true,Fh_ImagawaYoshimoto_R42Crit2=true,Fh_ImagawaYoshimoto_R42Crit3=true,Fh_ImagawaYoshimoto_R42Hit=true,Fh_ImagawaYoshimoto_R42Death=true,Fh_ImagawaYoshimoto_R42CastA=true,Fh_ImagawaYoshimoto_R42GiantA=true,Fh_ImagawaYoshimoto_R42BluffA=true,Fh_MoriRanmaru_R42Idle4=true,Fh_MoriRanmaru_R42Idle6=true,Fh_MoriRanmaru_R42Idle10=true,Fh_MoriRanmaru_R42Run4=true,Fh_MoriRanmaru_R42AtkA=true,Fh_MoriRanmaru_R42AtkB=true,Fh_MoriRanmaru_R42AtkC=true,Fh_MoriRanmaru_R42Crit1=true,Fh_MoriRanmaru_R42Crit2=true,Fh_MoriRanmaru_R42Crit3=true,Fh_MoriRanmaru_R42Hit=true,Fh_MoriRanmaru_R42Death=true,Fh_MoriRanmaru_R42CastA=true,Fh_MoriRanmaru_R42EchoA=true,Fh_MoriRanmaru_R42StormA=true,Fh_MoriRanmaru_R42SamidareA=true,Fh_MoriRanmaru_R42ShunpoA=true,Fh_ChosokabeMotochika_R41Idle4=true,Fh_ChosokabeMotochika_R41Idle6=true,Fh_ChosokabeMotochika_R41Idle10=true,Fh_ChosokabeMotochika_R41Run4=true,Fh_ChosokabeMotochika_R41AtkA=true,Fh_ChosokabeMotochika_R41AtkB=true,Fh_ChosokabeMotochika_R41AtkC=true,Fh_ChosokabeMotochika_R41Crit1=true,Fh_ChosokabeMotochika_R41Crit2=true,Fh_ChosokabeMotochika_R41Crit3=true,Fh_ChosokabeMotochika_R41Hit=true,Fh_ChosokabeMotochika_R41Death=true,Fh_ChosokabeMotochika_R41CastA=true,Fh_ChosokabeMotochika_R41AegisA=true,Fh_ChosokabeMotochika_R41BloodA=true,Fh_ChosokabeMotochika_R41DanceA=true,Fh_ChosokabeMotochika_R41DemonA=true,Fh_BabaNobufusa_R41Idle4=true,Fh_BabaNobufusa_R41Idle6=true,Fh_BabaNobufusa_R41Idle10=true,Fh_BabaNobufusa_R41Run4=true,Fh_BabaNobufusa_R41AtkA=true,Fh_BabaNobufusa_R41AtkB=true,Fh_BabaNobufusa_R41AtkC=true,Fh_BabaNobufusa_R41Crit1=true,Fh_BabaNobufusa_R41Crit2=true,Fh_BabaNobufusa_R41Crit3=true,Fh_BabaNobufusa_R41Hit=true,Fh_BabaNobufusa_R41Death=true,Fh_BabaNobufusa_R41CastA=true,Fh_BabaNobufusa_R41WaveA=true,Fh_BabaNobufusa_R41IntentA=true,Fh_SengokuHidehisa_R41Idle4=true,Fh_SengokuHidehisa_R41Idle6=true,Fh_SengokuHidehisa_R41Idle10=true,Fh_SengokuHidehisa_R41Run4=true,Fh_SengokuHidehisa_R41SpinLoop=true,Fh_SengokuHidehisa_R41AtkA=true,Fh_SengokuHidehisa_R41AtkB=true,Fh_SengokuHidehisa_R41AtkC=true,Fh_SengokuHidehisa_R41Crit1=true,Fh_SengokuHidehisa_R41Crit2=true,Fh_SengokuHidehisa_R41Crit3=true,Fh_SengokuHidehisa_R41Hit=true,Fh_SengokuHidehisa_R41Death=true,Fh_SengokuHidehisa_R41CastA=true,Fh_SengokuHidehisa_R41WhirlA=true,Fh_SengokuHidehisa_R41HeartA=true,Fh_SengokuHidehisa_R41TormentA=true,Fh_KobayakawaTakakage_R41Idle4=true,Fh_KobayakawaTakakage_R41Idle6=true,Fh_KobayakawaTakakage_R41Idle10=true,Fh_KobayakawaTakakage_R41Run4=true,Fh_KobayakawaTakakage_R41AtkA=true,Fh_KobayakawaTakakage_R41AtkB=true,Fh_KobayakawaTakakage_R41AtkC=true,Fh_KobayakawaTakakage_R41Crit1=true,Fh_KobayakawaTakakage_R41Crit2=true,Fh_KobayakawaTakakage_R41Crit3=true,Fh_KobayakawaTakakage_R41Hit=true,Fh_KobayakawaTakakage_R41Death=true,Fh_KobayakawaTakakage_R41CastA=true,Fh_KobayakawaTakakage_R41RiderA=true,Fh_KobayakawaTakakage_R41ChariotA=true,Fh_KobayakawaTakakage_R41BladesA=true,Fh_KobayakawaTakakage_R41CannonA=true,Fh_HachisukaMasakatsu_R41Idle4=true,Fh_HachisukaMasakatsu_R41Idle6=true,Fh_HachisukaMasakatsu_R41Idle10=true,Fh_HachisukaMasakatsu_R41Run4=true,Fh_HachisukaMasakatsu_R41AtkA=true,Fh_HachisukaMasakatsu_R41AtkB=true,Fh_HachisukaMasakatsu_R41AtkC=true,Fh_HachisukaMasakatsu_R41Crit1=true,Fh_HachisukaMasakatsu_R41Crit2=true,Fh_HachisukaMasakatsu_R41Crit3=true,Fh_HachisukaMasakatsu_R41Hit=true,Fh_HachisukaMasakatsu_R41Death=true,Fh_HachisukaMasakatsu_R41CastA=true,Fh_HachisukaMasakatsu_R41TreantA=true,Fh_HachisukaMasakatsu_R41LignifyA=true,Fh_HachisukaMasakatsu_R41PulseA=true,Fh_HachisukaMasakatsu_R41TentacleA=true,Fh_TakigawaKazumasu_R41Idle4=true,Fh_TakigawaKazumasu_R41Idle6=true,Fh_TakigawaKazumasu_R41Idle10=true,Fh_TakigawaKazumasu_R41Run4=true,Fh_TakigawaKazumasu_R41AtkA=true,Fh_TakigawaKazumasu_R41AtkB=true,Fh_TakigawaKazumasu_R41AtkC=true,Fh_TakigawaKazumasu_R41Crit1=true,Fh_TakigawaKazumasu_R41Crit2=true,Fh_TakigawaKazumasu_R41Crit3=true,Fh_TakigawaKazumasu_R41Hit=true,Fh_TakigawaKazumasu_R41Death=true,Fh_TakigawaKazumasu_R41CastA=true,Fh_TakigawaKazumasu_R41FlyA=true,Fh_TakigawaKazumasu_R41SoulA=true,Fh_TakigawaKazumasu_R41PhantomA=true,Fh_TakigawaKazumasu_R41AsuraA=true,Fh_KatoDanzo_R41Idle4=true,Fh_KatoDanzo_R41Idle6=true,Fh_KatoDanzo_R41Idle10=true,Fh_KatoDanzo_R41Run4=true,Fh_KatoDanzo_R41AtkA=true,Fh_KatoDanzo_R41AtkB=true,Fh_KatoDanzo_R41AtkC=true,Fh_KatoDanzo_R41Crit1=true,Fh_KatoDanzo_R41Crit2=true,Fh_KatoDanzo_R41Crit3=true,Fh_KatoDanzo_R41Hit=true,Fh_KatoDanzo_R41Death=true,Fh_KatoDanzo_R41CastA=true,Fh_KatoDanzo_R41HuntA=true,Fh_KatoDanzo_R41ScatterA=true,Fh_KatoDanzo_R41ChainA=true,Fh_KatoDanzo_R41DevourA=true,Fh_MomochiSandayu_R41Idle4=true,Fh_MomochiSandayu_R41Idle6=true,Fh_MomochiSandayu_R41Idle10=true,Fh_MomochiSandayu_R41Run4=true,Fh_MomochiSandayu_R41AtkA=true,Fh_MomochiSandayu_R41AtkB=true,Fh_MomochiSandayu_R41AtkC=true,Fh_MomochiSandayu_R41Crit1=true,Fh_MomochiSandayu_R41Crit2=true,Fh_MomochiSandayu_R41Crit3=true,Fh_MomochiSandayu_R41Hit=true,Fh_MomochiSandayu_R41Death=true,Fh_MomochiSandayu_R41CastA=true,Fh_MomochiSandayu_R41SenseA=true,Fh_MomochiSandayu_R41HypnoA=true,Fh_MomochiSandayu_R41BurrowA=true,Fh_MomochiSandayu_R41StormA=true,Fh_SakaiTadatsugu_R41Idle4=true,Fh_SakaiTadatsugu_R41Idle6=true,Fh_SakaiTadatsugu_R41Idle10=true,Fh_SakaiTadatsugu_R41Run4=true,Fh_SakaiTadatsugu_R41AtkA=true,Fh_SakaiTadatsugu_R41AtkB=true,Fh_SakaiTadatsugu_R41AtkC=true,Fh_SakaiTadatsugu_R41Crit1=true,Fh_SakaiTadatsugu_R41Crit2=true,Fh_SakaiTadatsugu_R41Crit3=true,Fh_SakaiTadatsugu_R41Hit=true,Fh_SakaiTadatsugu_R41Death=true,Fh_SakaiTadatsugu_R41CastA=true,Fh_SakaiTadatsugu_R41ValiantA=true,Fh_SakaiTadatsugu_R41CourageA=true,Fh_SakaiTadatsugu_R41CounterA=true,Fh_SakaiTadatsugu_R41CrusadeA=true,Fh_IiNaomasa_R41Idle4=true,Fh_IiNaomasa_R41Idle6=true,Fh_IiNaomasa_R41Idle10=true,Fh_IiNaomasa_R41Run4=true,Fh_IiNaomasa_R41AtkA=true,Fh_IiNaomasa_R41AtkB=true,Fh_IiNaomasa_R41AtkC=true,Fh_IiNaomasa_R41Crit1=true,Fh_IiNaomasa_R41Crit2=true,Fh_IiNaomasa_R41Crit3=true,Fh_IiNaomasa_R41Hit=true,Fh_IiNaomasa_R41Death=true,Fh_IiNaomasa_R41CastA=true,Fh_IiNaomasa_R41PowerA=true,Fh_IiNaomasa_R41MeteorA=true,Fh_IiNaomasa_R41FlameA=true,Fh_IiNaomasa_R41FuryA=true,Fh_TachibanaMuneshige_R41Idle4=true,Fh_TachibanaMuneshige_R41Idle6=true,Fh_TachibanaMuneshige_R41Idle10=true,Fh_TachibanaMuneshige_R41Run4=true,Fh_TachibanaMuneshige_R41AtkA=true,Fh_TachibanaMuneshige_R41AtkB=true,Fh_TachibanaMuneshige_R41AtkC=true,Fh_TachibanaMuneshige_R41Crit1=true,Fh_TachibanaMuneshige_R41Crit2=true,Fh_TachibanaMuneshige_R41Crit3=true,Fh_TachibanaMuneshige_R41Hit=true,Fh_TachibanaMuneshige_R41Death=true,Fh_TachibanaMuneshige_R41CastA=true,Fh_TachibanaMuneshige_R41RaikiriA=true,Fh_TachibanaMuneshige_R41SpeedA=true,Fh_TachibanaMuneshige_R41EyeA=true,Fh_TachibanaMuneshige_R41UnrivA=true,Fh_MaedaKeiji_R40Idle4=true,Fh_MaedaKeiji_R40Idle6=true,Fh_MaedaKeiji_R40Idle10=true,Fh_MaedaKeiji_R40Run4=true,Fh_MaedaKeiji_R40AtkA=true,Fh_MaedaKeiji_R40AtkB=true,Fh_MaedaKeiji_R40AtkC=true,Fh_MaedaKeiji_R40Crit1=true,Fh_MaedaKeiji_R40Crit2=true,Fh_MaedaKeiji_R40Crit3=true,Fh_MaedaKeiji_R40Hit=true,Fh_MaedaKeiji_R40Death=true,Fh_MaedaKeiji_R40CastA=true,Fh_MaedaKeiji_R40MatsuA=true,Fh_MaedaKeiji_R40DanceA=true,Fh_MaedaKeiji_R40FlashA=true,Fh_KakizakiKageie_R40Idle4=true,Fh_KakizakiKageie_R40Idle6=true,Fh_KakizakiKageie_R40Idle10=true,Fh_KakizakiKageie_R40Run4=true,Fh_KakizakiKageie_R40AtkA=true,Fh_KakizakiKageie_R40AtkB=true,Fh_KakizakiKageie_R40AtkC=true,Fh_KakizakiKageie_R40Crit1=true,Fh_KakizakiKageie_R40Crit2=true,Fh_KakizakiKageie_R40Crit3=true,Fh_KakizakiKageie_R40Hit=true,Fh_KakizakiKageie_R40Death=true,Fh_KakizakiKageie_R40CastA=true,Fh_KakizakiKageie_R40ShieldA=true,Fh_KakizakiKageie_R40SoulA=true,Fh_KakizakiKageie_R40FlashA=true,Fh_KakizakiKageie_R40PurgA=true,Fh_TakigawaKazumasu_R40Idle4=true,Fh_TakigawaKazumasu_R40Idle6=true,Fh_TakigawaKazumasu_R40Idle10=true,Fh_TakigawaKazumasu_R40Run4=true,Fh_TakigawaKazumasu_R40AtkA=true,Fh_TakigawaKazumasu_R40AtkB=true,Fh_TakigawaKazumasu_R40AtkC=true,Fh_TakigawaKazumasu_R40Crit1=true,Fh_TakigawaKazumasu_R40Crit2=true,Fh_TakigawaKazumasu_R40Crit3=true,Fh_TakigawaKazumasu_R40Hit=true,Fh_TakigawaKazumasu_R40Death=true,Fh_TakigawaKazumasu_R40CastA=true,Fh_TakigawaKazumasu_R40FlyA=true,Fh_TakigawaKazumasu_R40SoulA=true,Fh_TakigawaKazumasu_R40PhantomA=true,Fh_TakigawaKazumasu_R40AsuraA=true,Fh_AkechiHidemitsu_R39Idle4=true,Fh_AkechiHidemitsu_R39Idle6=true,Fh_AkechiHidemitsu_R39Idle10=true,Fh_AkechiHidemitsu_R39Run4=true,Fh_AkechiHidemitsu_R39AtkA2=true,Fh_AkechiHidemitsu_R39AtkB2=true,Fh_AkechiHidemitsu_R39AtkC2=true,Fh_AkechiHidemitsu_R39Crit12=true,Fh_AkechiHidemitsu_R39Crit22=true,Fh_AkechiHidemitsu_R39Crit32=true,Fh_AkechiHidemitsu_R39Hit=true,Fh_AkechiHidemitsu_R39Death=true,Fh_AkechiHidemitsu_R39CastA=true,Fh_AkechiHidemitsu_R39CullingA=true,Fh_AkechiHidemitsu_R39KyokaA=true,Fh_AkechiHidemitsu_R39MirageA=true,Fh_AkechiHidemitsu_R39PhantomA=true,
  Fh_ShimazuYoshihiro_Idle10S2=true,Fh_ShimazuYoshihiro_Idle6S2=true,Fh_KojimaSadaoki_Idle10K2=true,Fh_OkumaTomohide_IdleO=true,Fh_ShimazuYoshihiro_IdleS2=true,Fh_ShimazuYoshihiro_IdleS=true,Fh_Inahime_IdleB2=true,Fh_TokugawaIeyasu_Critical2T=true,Fh_YamagataMasakage_Attack2T2=true,Fh_YamagataMasakage_AttackT2=true,Fh_YamagataMasakage_Idle10T=true,Fh_YamagataMasakage_Idle6T=true,Fh_YamagataMasakage_CastT=true,Fh_TokugawaIeyasu_Attack2T2=true,Fh_TokugawaIeyasu_Idle10T=true,Fh_TokugawaIeyasu_Attack3T=true,Fh_TokugawaIeyasu_IdleT2=true,Fh_SasakiKojiro_Attack2Q=true,Fh_DateMasamune_GunFireBlastG5F=true,Fh_DateMasamune_GunFireBlastG5FT=true,Fh_DateMasamune_GunFireBlastG5bF=true,Fh_DateMasamune_GunTanegashimaG5F=true,Fh_DateMasamune_GunDashG6F=true,Fh_DateMasamune_GunTanegashimaG6F=true,Fh_DateMasamune_GunDashG7F=true,Fh_DateMasamune_GunTanegashimaG7F=true,Fh_DateMasamune_GunTanegashimaG5bF=true,Fh_DateMasamune_GunAttackG3F=true,Fh_DateMasamune_GunAttackGF=true,Fh_DateMasamune_GunAttack2G3F=true,Fh_DateMasamune_GunFireBlastG4F=true,Fh_DateMasamune_GunDashG4F=true,Fh_DateMasamune_GunTanegashimaG4F=true,Fh_DateMasamune_GunRunG4F=true,Fh_HattoriHanzo_Idle10S3=true,Fh_DateMasamune_GunWalkGF=true,Fh_DateMasamune_GunCriticalGF=true,Fh_DateMasamune_GunCritical2GF=true,Fh_DateMasamune_GunCritical3G6RF=true,Fh_HattoriHanzo_Attack3S=true,Fh_HattoriHanzo_Critical2S=true,Fh_HattoriHanzo_IdleS=true,Fh_HattoriHanzo_Idle10S=true,Fh_MurakamiYoshikiyo_HitJ5=true,Fh_KojimaSadaoki_CastJ5R=true,Fh_MurakamiYoshikiyo_CastJ5R=true,Fh_KojimaSadaoki_HitJ5=true,Fh_AsaiNagamasa_Critical3=true,Fh_AsaiNagamasa_SkyFang=true,Fh_SasakiKojiro_SwallowNest=true,Fh_SasakiKojiro_Critical3=true,Fh_KojimaSadaoki_Idle6K=true,Fh_KojimaSadaoki_IdleK=true,Fh_KojimaSadaoki_Idle10K=true,Fh_KojimaSadaoki_AttackK=true,Fh_KojimaSadaoki_Attack2K=true,Fh_KojimaSadaoki_Attack3K=true,Fh_KojimaSadaoki_CriticalK=true,Fh_KojimaSadaoki_Critical2K=true,Fh_KojimaSadaoki_Critical3K=true,Fh_SanadaYukimura_AttackY=true,Fh_SanadaYukimura_Attack2Y=true,Fh_SanadaYukimura_Attack3Y=true,Fh_SanadaYukimura_CriticalY=true,Fh_SanadaYukimura_Critical2Y=true,Fh_SanadaYukimura_Critical3Y=true,Fh_SanadaYukimura_AttackY3=true,Fh_SanadaYukimura_Attack2Y3=true,Fh_SanadaYukimura_Attack3Y3=true,Fh_SanadaYukimura_CriticalY3=true,Fh_SanadaYukimura_Critical2Y3=true,Fh_SanadaYukimura_Critical3Y3=true,Fh_MurakamiYoshikiyo_AttackK=true,Fh_MurakamiYoshikiyo_Attack2K=true,Fh_MurakamiYoshikiyo_Attack3K=true,Fh_MurakamiYoshikiyo_CriticalK=true,Fh_MurakamiYoshikiyo_Critical2K=true,Fh_MurakamiYoshikiyo_Critical3K=true}
-- 雜賀 critical r2 kneels by frame 34 and the trim stopped there, before the shot at 89.
-- 佐佐木 cast r1 (綠刀重拍 2026-11-18): the free hand is out by capture frame 36 and held till about 108; the trim cut it at 41,
-- before the arm was all the way out (巡檢 sent it back). 0-52 ends on the open hand held out.
-- 2026-11-21 村上 CastJ5R（斧組重拍，修法 A）：自動裁切只留 42～64，推掌在 60～80 會被切掉；取 45～95。
M.SLOT_WINDOW={saika_magoichi={critical={first=50,last=150},critical_2={first=22,last=82},critical_3={first=33,last=93}},sasaki_kojiro={cast={first=0,last=52}},honda_tadakatsu={cast={first=0,last=120}},
  -- 2026-11-24 真田 Critical2Y（長槍組 c3long）：從站姿切 46～138，自動裁切會把 46～64 的蓄力切掉（NO_TRIM 同）。
  murakami_yoshikiyo={cast={first=45,last=95}},sanada_yukimura={critical_2={first=46,last=138}}}
-- No trim in the slot's window (flowhmr_hero_set.lua bake_args): the three shots of 雜賀 R barely move.
-- 2026-11-21 雜賀 attack_2 即夢重拍：自動裁切會裁掉開槍格。
M.NO_TRIM={saika_magoichi={stage_volley=true,attack_2=true,critical_2=true,critical_3=true},sasaki_kojiro={cast=true},murakami_yoshikiyo={cast=true},
  sanada_yukimura={critical_2=true}}
-- The capture frame (30 fps) where the person lets go of the weapon, by clip (flowhmr_clip.lua retarget weapon_drop_keys):
-- from there the hero's arms follow the person's instead of the grip. 雜賀 Death (r1 重拍): the left hand lets go at 21 (LEFT_RELEASE),
-- the right one holds the gun till it falls at 27 (火槍 session 2026-11-18: the kneel kept both hands on it).
M.WEAPON_DROP={Fh_SaikaMagoichi_Death=27}
-- Capture frame spans (30 fps, inclusive) where the person's left hand is off the weapon, by clip, on top of the measured
-- release (flowhmr_ue_retarget.py two_hand_fix). Read off the videos frame by frame (火槍 session 2026-11-18): 雜賀 Cast's left
-- hand leaves the gun at 20 and stays out past 50; SaikaCorps (mirrored: the game's left) leaves the stock by 96, is
-- raised 99-132 and back on it at 135.
-- SniperMode (火槍 2026-11-19): both hands on the gun at 100, the left fist off by 104 and the gun raised overhead one-handed to the end.
M.LEFT_RELEASE={Fh_MaedaKeiji_R40MatsuA={{20,54}},Fh_TakigawaKazumasu_R40CastA={{3,28}},Fh_TakigawaKazumasu_R40SoulA={{4,60}},Fh_TakigawaKazumasu_R40PhantomA={{4,60}},Fh_SaikaMagoichi_Cast={{20,60}},Fh_SaikaMagoichi_SaikaCorps={{95,134}},Fh_SaikaMagoichi_Death={{21,166}},
  Fh_SaikaMagoichi_SniperMode={{102,140}},
  -- 本多 Cast 正手握重拍（長槍 2026-11-19）：前手第 17 格放開往前伸掌，第 160 格回到槍上；伸出的手離槍線只有 0.5～0.8 臂長，量測權重只降到 0.5～0.9。
  Fh_HondaTadakatsu_Cast={{17,160}},
  -- 2026-11-21 斧 CastJ5R（小島、村上重拍，修法 A）：原片左手全程張開施法、從沒握柄；不放開的話雙手握會在收手時把左手拉去握柄，左前臂身體不符。
  Fh_KojimaSadaoki_CastJ5R={{0,120}},Fh_MurakamiYoshikiyo_CastJ5R={{0,120}}}
-- The two-handed left fist from the captured person, by hero (flowhmr_ue_retarget.py two_hand_fix; the game's OmTwoHandGrip
-- LeftT / LeftPoles): spacing = the hands as far apart as the person's, pole = the left elbow bent the person's way. Not a
-- global default (2026-11-18): 雜賀 passes only with both (火槍 session: spacing alone flipped the forearm, Attack 0.92 off),
-- while the pole turned 本多 / 真田's left upper arm 7-21 degrees further off the video (長槍 A/B, spear-ab-src-spacing.md).
-- OM_TWOHAND_SRC_SPACING=1 / OM_TWOHAND_SRC_POLE=1 turn either on for any hero (A/B runs).
-- shoulder = the wrist's bend past its limit taken at the shoulder, the elbow kept (flowhmr_ue_retarget.py
-- wrist_share_shoulder; 巡檢 2026-11-19: 淺井 Idle / Hit's right elbow folded 40-75 degrees past the video's). reach = the
-- left fist as far from its shoulder as the person's, in arms (本多 Attack's front arm bent 60-73 against 23-36).
-- Clips the left-fist reach (TWOHAND_SRC reach) leaves out (長槍 2026-11-19: 本多 Death lies prone with the shaft near
-- the left shoulder; the reach bent the straight left arm to 91-124 degrees, body-bad 5 -> 15, the wrist variant too).
M.REACH_OFF={Fh_HondaTadakatsu_Death=true}
-- Clips that take the left-fist reach (TWOHAND_SRC reach) though their hero does not (長槍 2026-11-19: 真田 Hit's left
-- arm straight on the video at 152-165 degrees, bent to 100-137 on the hero; body-bad 44 -> 7 frames in a private run).
-- 長槍 2026-11-20: 真田 Idle's left elbow straight on the video at 153, bent to 101-108 at frames 51-57; with the reach
-- the body passes (private run land/spear-near).
M.REACH_ON={Fh_MaedaToshiie_IdleM=true,Fh_MaedaToshiie_Idle6M=true,Fh_MaedaToshiie_Idle10M=true,Fh_SanadaYukimura_Idle6Y=true,Fh_SanadaYukimura_Idle10Y=true,Fh_SanadaYukimura_Hit=true,Fh_SaikaMagoichi_ThreeStage=true,Fh_SanadaYukimura_Idle=true}
-- Clips whose weapon axis is smoothed more than once (flowhmr_ue_retarget.py smooth_dirs, each pass still at most
-- SMOOTH_CAP_DEG off the measurement): the count of passes, 1 for any clip not listed. 長槍 2026-11-20 (land/spear-near):
-- 本多 Idle swayed back and forth 9 frames (14%, limit 10%) -> 1; 真田 Move jerk 3.31 -> 1.89 and 18% -> 7%; 真田 Idle's
-- loop seam 3.68 -> 2.84 degrees (median step 0.08). Weapon per frame unchanged on all three.
M.SMOOTH_PASSES={Fh_DateMasamune_R23Idle10=3,Fh_DateMasamune_Idle10K=3,Fh_ShimazuYoshihiro_Idle10S2=3,Fh_HondaTadakatsu_Idle10H2=3,Fh_HondaTadakatsu_Idle6H=3,Fh_MaedaToshiie_IdleM=3,Fh_HondaTadakatsu_Idle=3,Fh_SanadaYukimura_Move=3,Fh_SanadaYukimura_Idle=3,Fh_HattoriHanzo_IdleJ5=2,Fh_SaikaMagoichi_Idle10S3=5,Fh_SanadaYukimura_R30CritA=3,Fh_AsaiNagamasa_R31CritA=3,Fh_AsaiNagamasa_R31CritB=3,Fh_MaedaToshiie_R34CritA=3}
-- 迴圈接縫平滑，依「片名」（主武器）或「片名#手」（副手），值是接縫兩側各幾格（true＝8）（flowhmr_ue_retarget.py weapon_aim seam_smooth；
-- B 2026-11-29，巡檢：伊達 RunKW 主刀接縫一格轉 6.37°（平常 1.11°），Idle10K 5.35°（平常 0.13°））。名單外的片 retarget 不變。
-- 伊達 RunKW#l：迴圈接縫 4.73°，平常約 1°，超過平常＋3°（巡檢 2026-11-29 總體檢）。
M.SEAM_SMOOTH={Fh_Nohime_R33Idle4=8,Fh_Nohime_R33Idle10=8,Fh_Nohime_R33Run4=8,Fh_Inahime_R32Idle4=8,Fh_Inahime_R32Idle10=8,Fh_Inahime_R32Run4=8,Fh_Tamako_R29Idle4=8,Fh_Tamako_R29Idle10=8,Fh_Tamako_R29Run4=8,Fh_SaikaMagoichi_R28Idle10=8,Fh_SaikaMagoichi_R28Run4=8,Fh_HondaTadakatsu_R27Run4=8,Fh_HondaTadakatsu_R27Idle10=8,Fh_SasakiKojiro_R26Run4=8,Fh_SasakiKojiro_R26Idle10=8,['Fh_DateMasamune_R24GunIdleF#l']=8,['Fh_DateMasamune_R24GunRunF#l']=12,Fh_DateMasamune_R24GunRunF=8,Fh_DateMasamune_R23Idle10=8,Fh_DateMasamune_R23Run1=8,Fh_DateMasamune_Idle6KY=8,Fh_DateMasamune_RunKW=8,Fh_DateMasamune_Idle10K=8,['Fh_DateMasamune_RunKW#l']=8,Fh_SanadaYukimura_R30Run4=8,Fh_SanadaYukimura_R30Idle10=8,Fh_AsaiNagamasa_R31Run4=8,Fh_AsaiNagamasa_R31Idle10=8,Fh_MaedaToshiie_R34Run4=8,Fh_MaedaToshiie_R34Idle10=8}
-- 刃面滾轉的參考沿武器軸以最小旋轉搬運（平行搬運，和檢查器 roll_jitter 同一種量法），依片名（flowhmr_ue_retarget.py
-- weapon_aim；B 2026-11-29，巡檢：伊達 GunDashKW 衝刺壓成 3.5 倍速，軸一格擺幾十度，投影搬運讓畫面上刃面一格轉 87°，
-- 滾轉二次差 103；改搬運後 9.5）。名單外的片 retarget 不變。
M.ROLL_TRANSPORT={Fh_DateMasamune_R24GunCritS1=true,Fh_DateMasamune_R24GunAtkAF=true,Fh_DateMasamune_R24GunDashF=true,Fh_DateMasamune_GunDashKW=true}
-- bake 起手融入段、片尾收腳段內，副手武器跟著前臂：維持段外第一格的槍對前臂關係，依片名（flowhmr_ue_retarget.py weapon_aim；
-- B 2026-11-29，巡檢，A jb28：伊達 GunAttack2G3F 身體從待機平舉漸入，槍已經照本片第 0 格朝下，和前臂差 59～71° 再翻成水平；
-- GunDashKW 收腳時手臂收回待機、槍還照原片，深度差 14.8°）。段的格數由 bake 報告的原片格換算成片段格。名單外的片 retarget 不變。
M.OFFHAND_START_FOLLOW={Fh_DateMasamune_GunAttack2G3F=true}
-- A number: that many last keys, with no --settle in the bake (B 2026-11-30, 巡檢, weapon-in-mocap.md 2.7 第九段).
M.OFFHAND_SETTLE_FOLLOW={Fh_DateMasamune_GunDashKW=true,Fh_DateMasamune_GunAttack2G3F=3}
-- The camera as given by clip, yaw,pitch,x,y,z (flowhmr_prop_track.py --camera; B 2026-11-30, 巡檢, weapon-in-mocap.md 2.7
-- 第四、九段): fitted offline to the gloves' centres and the ankles (w6d/p4/cam_<clip>.json gloves+feet); the box fit pulls
-- the head joint up to the top of the hair. 伊達 GunAttack2G3F only: its pistol 0.24 -> 0.43 on the picture.
M.CAM_FIXED={Fh_DateMasamune_GunAttack2G3F={-0.0102,0.0351,-0.1524,0.9505,-3.9092}}
-- Clips whose left fist is placed on the shaft so the left wrist stands the person's distance from the shoulder (the
-- palm's offset as the fist turns; flowhmr_ue_retarget.py two_hand_wrist_reach) and whose left elbow bends the person's
-- way (TWOHAND_SRC pole). 長槍 2026-11-20 (land/spear-near): 本多 Critical's chibi left arm locked straight reaching for
-- the shaft (32/61 keys out of reach, elbow 175 against the video's 138); body-bad 9 frames -> 0, weapon 21/21.
M.LEFT_WRIST_FIT={Fh_TakedaKatsuyori_R43Idle4=true,Fh_TakedaKatsuyori_R43AtkA=true,Fh_TakedaKatsuyori_R43Crit2=true,Fh_ShibataKatsuie_R43Idle4=true,Fh_ShibataKatsuie_R43AtkA=true,Fh_ShibataKatsuie_R43Crit1=true,Fh_SakumaMorimasa_R43Idle4=true,Fh_SakumaMorimasa_R43AtkA=true,Fh_ChosokabeMotochika_R41Idle4=true,Fh_ChosokabeMotochika_R41Idle6=true,Fh_ChosokabeMotochika_R41Idle10=true,Fh_ChosokabeMotochika_R41Run4=true,Fh_ChosokabeMotochika_R41AtkA=true,Fh_ChosokabeMotochika_R41AtkB=true,Fh_ChosokabeMotochika_R41AtkC=true,Fh_ChosokabeMotochika_R41Crit1=true,Fh_ChosokabeMotochika_R41Crit2=true,Fh_ChosokabeMotochika_R41Crit3=true,Fh_ChosokabeMotochika_R41Hit=true,Fh_ChosokabeMotochika_R41Death=true,Fh_ChosokabeMotochika_R41CastA=true,Fh_ChosokabeMotochika_R41AegisA=true,Fh_ChosokabeMotochika_R41BloodA=true,Fh_ChosokabeMotochika_R41DanceA=true,Fh_ChosokabeMotochika_R41DemonA=true,Fh_BabaNobufusa_R41Idle4=true,Fh_BabaNobufusa_R41Idle6=true,Fh_BabaNobufusa_R41Idle10=true,Fh_BabaNobufusa_R41Run4=true,Fh_BabaNobufusa_R41AtkA=true,Fh_BabaNobufusa_R41AtkB=true,Fh_BabaNobufusa_R41AtkC=true,Fh_BabaNobufusa_R41Crit1=true,Fh_BabaNobufusa_R41Crit2=true,Fh_BabaNobufusa_R41Crit3=true,Fh_BabaNobufusa_R41Hit=true,Fh_BabaNobufusa_R41Death=true,Fh_BabaNobufusa_R41CastA=true,Fh_BabaNobufusa_R41WaveA=true,Fh_BabaNobufusa_R41IntentA=true,Fh_SakaiTadatsugu_R41Idle4=true,Fh_SakaiTadatsugu_R41Idle6=true,Fh_SakaiTadatsugu_R41Idle10=true,Fh_SakaiTadatsugu_R41Run4=true,Fh_SakaiTadatsugu_R41AtkA=true,Fh_SakaiTadatsugu_R41AtkB=true,Fh_SakaiTadatsugu_R41AtkC=true,Fh_SakaiTadatsugu_R41Crit1=true,Fh_SakaiTadatsugu_R41Crit2=true,Fh_SakaiTadatsugu_R41Crit3=true,Fh_SakaiTadatsugu_R41Hit=true,Fh_SakaiTadatsugu_R41Death=true,Fh_SakaiTadatsugu_R41CastA=true,Fh_SakaiTadatsugu_R41ValiantA=true,Fh_SakaiTadatsugu_R41CourageA=true,Fh_SakaiTadatsugu_R41CounterA=true,Fh_SakaiTadatsugu_R41CrusadeA=true,Fh_IiNaomasa_R41Idle4=true,Fh_IiNaomasa_R41Idle6=true,Fh_IiNaomasa_R41Idle10=true,Fh_IiNaomasa_R41Run4=true,Fh_IiNaomasa_R41AtkA=true,Fh_IiNaomasa_R41AtkB=true,Fh_IiNaomasa_R41AtkC=true,Fh_IiNaomasa_R41Crit1=true,Fh_IiNaomasa_R41Crit2=true,Fh_IiNaomasa_R41Crit3=true,Fh_IiNaomasa_R41Hit=true,Fh_IiNaomasa_R41Death=true,Fh_IiNaomasa_R41CastA=true,Fh_IiNaomasa_R41PowerA=true,Fh_IiNaomasa_R41MeteorA=true,Fh_IiNaomasa_R41FlameA=true,Fh_IiNaomasa_R41FuryA=true,Fh_MaedaKeiji_R40Idle4=true,Fh_MaedaKeiji_R40Idle6=true,Fh_MaedaKeiji_R40Idle10=true,Fh_MaedaKeiji_R40Run4=true,Fh_MaedaKeiji_R40AtkA=true,Fh_MaedaKeiji_R40AtkB=true,Fh_MaedaKeiji_R40AtkC=true,Fh_MaedaKeiji_R40Crit1=true,Fh_MaedaKeiji_R40Crit2=true,Fh_MaedaKeiji_R40Crit3=true,Fh_MaedaKeiji_R40Hit=true,Fh_MaedaKeiji_R40Death=true,Fh_MaedaKeiji_R40CastA=true,Fh_MaedaKeiji_R40MatsuA=true,Fh_MaedaKeiji_R40DanceA=true,Fh_MaedaKeiji_R40FlashA=true,Fh_TakigawaKazumasu_R40Idle4=true,Fh_TakigawaKazumasu_R40Idle6=true,Fh_TakigawaKazumasu_R40Idle10=true,Fh_TakigawaKazumasu_R40Run4=true,Fh_TakigawaKazumasu_R40AtkA=true,Fh_TakigawaKazumasu_R40AtkB=true,Fh_TakigawaKazumasu_R40AtkC=true,Fh_TakigawaKazumasu_R40Crit1=true,Fh_TakigawaKazumasu_R40Crit2=true,Fh_TakigawaKazumasu_R40Crit3=true,Fh_TakigawaKazumasu_R40Hit=true,Fh_TakigawaKazumasu_R40Death=true,Fh_TakigawaKazumasu_R40FlyA=true,Fh_TakigawaKazumasu_R40AsuraA=true,Fh_SaikaMagoichi_R28Idle4=true,Fh_SaikaMagoichi_R28Idle6=true,Fh_SaikaMagoichi_R28Idle10=true,Fh_SaikaMagoichi_R28Run4=true,Fh_DateRider_GunIdle=true,Fh_DateRider_GunRun=true,Fh_SaikaMagoichi_R28AimIdle=true,Fh_SaikaMagoichi_R28StIdle=true,Fh_SaikaMagoichi_R28AtkA=true,Fh_SaikaMagoichi_R28AtkB=true,Fh_SaikaMagoichi_R28AtkC=true,Fh_SaikaMagoichi_R28CritA=true,Fh_SaikaMagoichi_R28CritB=true,Fh_SaikaMagoichi_R28CritC=true,Fh_DateRider_GunShot=true,Fh_DateRider_GunShot2=true,Fh_DateRider_GunShot3=true,Fh_DateRider_GunCritA=true,Fh_DateRider_GunCritB=true,Fh_DateRider_GunCritC=true,Fh_DateRider_GunDash=true,Fh_DateRider_GunHit=true,Fh_SaikaMagoichi_R28AimAtk=true,Fh_SaikaMagoichi_R28AimCrit=true,Fh_SaikaMagoichi_R28StAtk=true,Fh_SaikaMagoichi_R28Volley=true,Fh_SaikaMagoichi_R28SnipA=true,Fh_SaikaMagoichi_R28CorpsA=true,Fh_SaikaMagoichi_R28CastA=true,Fh_SaikaMagoichi_R28Atk=true,Fh_SaikaMagoichi_R28Crit=true,Fh_SaikaMagoichi_R28Crit2=true,Fh_SaikaMagoichi_R28Idle=true,Fh_SaikaMagoichi_R28Run=true,Fh_SaikaMagoichi_R28Hit=true,Fh_SaikaMagoichi_R28Death=true,Fh_SaikaMagoichi_R28Corps=true,Fh_SaikaMagoichi_R28Sniper=true,Fh_SaikaMagoichi_R28Aim=true,Fh_SaikaMagoichi_R28Stage=true,Fh_HondaTadakatsu_R27Run4=true,Fh_HondaTadakatsu_R27Idle6=true,Fh_HondaTadakatsu_R27Idle10=true,Fh_HondaTadakatsu_R27Idle4=true,Fh_HondaTadakatsu_R27Hit=true,Fh_HondaTadakatsu_R27Death2=true,Fh_HondaTadakatsu_R27AtkAL=true,Fh_HondaTadakatsu_R27AtkA=true,Fh_HondaTadakatsu_R27AtkBL=true,Fh_HondaTadakatsu_R27AtkB=true,Fh_HondaTadakatsu_R27AtkCL=true,Fh_HondaTadakatsu_R27AtkC=true,Fh_HondaTadakatsu_R27CritAL=true,Fh_HondaTadakatsu_R27CritA=true,Fh_HondaTadakatsu_R27CritBL=true,Fh_HondaTadakatsu_R27CritB=true,Fh_HondaTadakatsu_R27CritCL=true,Fh_HondaTadakatsu_R27CritC=true,Fh_HondaTadakatsu_R27CastA=true,Fh_HondaTadakatsu_R27RedA=true,Fh_HondaTadakatsu_R27StrongA=true,Fh_HondaTadakatsu_R27UnscA=true,Fh_ShimazuYoshihiro_Idle10S2=true,Fh_ShimazuYoshihiro_Idle6S2=true,Fh_MaedaToshiie_IdleM=true,Fh_MaedaToshiie_Idle6M=true,Fh_MaedaToshiie_Idle10M=true,Fh_ShimazuYoshihiro_IdleS2=true,Fh_SanadaYukimura_Idle6Y=true,Fh_SanadaYukimura_Idle10Y=true,Fh_HondaTadakatsu_Critical=true,Fh_HondaTadakatsu_Cast=true,Fh_SanadaYukimura_Hit=true,Fh_SanadaYukimura_R30Idle4=true,Fh_SanadaYukimura_R30Idle6=true,Fh_SanadaYukimura_R30Idle10=true,Fh_SanadaYukimura_R30Run4=true,Fh_SanadaYukimura_R30Hit=true,Fh_SanadaYukimura_R30Death=true,Fh_SanadaYukimura_R30AtkA=true,Fh_SanadaYukimura_R30AtkB=true,Fh_SanadaYukimura_R30AtkC=true,Fh_SanadaYukimura_R30CritA=true,Fh_SanadaYukimura_R30CritB=true,Fh_SanadaYukimura_R30CritC=true,Fh_SanadaYukimura_R30CastA=true,Fh_SanadaYukimura_R30FangsA=true,Fh_SanadaYukimura_R30WarriorA=true,Fh_SanadaYukimura_R30RallyA=true,Fh_AsaiNagamasa_R31Idle4=true,Fh_AsaiNagamasa_R31Idle6=true,Fh_AsaiNagamasa_R31Idle10=true,Fh_AsaiNagamasa_R31Run4=true,Fh_AsaiNagamasa_R31Hit=true,Fh_AsaiNagamasa_R31Death=true,Fh_AsaiNagamasa_R31AtkA=true,Fh_AsaiNagamasa_R31AtkB=true,Fh_AsaiNagamasa_R31AtkC=true,Fh_AsaiNagamasa_R31CritA=true,Fh_AsaiNagamasa_R31CritB=true,Fh_AsaiNagamasa_R31CritC=true,Fh_AsaiNagamasa_R31CastA=true,Fh_AsaiNagamasa_R31FangA=true,Fh_AsaiNagamasa_R31FlashA=true,Fh_AsaiNagamasa_R31SkyA=true,Fh_AsaiNagamasa_R31EndlessA=true,Fh_MaedaToshiie_R34Idle4=true,Fh_MaedaToshiie_R34Idle6=true,Fh_MaedaToshiie_R34Idle10=true,Fh_MaedaToshiie_R34Run4=true,Fh_MaedaToshiie_R34Hit=true,Fh_MaedaToshiie_R34Death=true,Fh_MaedaToshiie_R34SmashA=true,Fh_MaedaToshiie_R34SweepA=true,Fh_MaedaToshiie_R34ThrustA=true,Fh_MaedaToshiie_R34CritA=true,Fh_MaedaToshiie_R34CritB=true,Fh_MaedaToshiie_R34CritC=true,Fh_MaedaToshiie_R34CastA=true,Fh_MaedaToshiie_R34ImpactA=true,Fh_MaedaToshiie_R34FuryA=true,Fh_MaedaToshiie_R34DivineA=true}
-- Clips whose left fist stays below the right one, toward the butt, every key (flowhmr_ue_retarget.py left_below), each
-- checked by eye on the video (巡檢 2026-11-24). 島津 Idle6S2: the blue glove under the red one on a slanted haft; the
-- fist had crossed above the right one for 120 keys, the left forearm 46-53 degrees off in 19 keys -> PASS 41/41.
M.LEFT_BELOW={Fh_ShimazuYoshihiro_Idle10S2=true,Fh_ShimazuYoshihiro_Idle6S2=true}
-- 駝背通用修正（B 2026-11-25，巡檢核准；使用者 11-25「找出原因、通用修正」）：library A_TPose 的骨盆→頭前傾 +4.8°，SMPL 靜止
-- 姿勢 −1.4°，每支片都多帶 6.2° 到站直的英雄身上。列在這裡的英雄（片名前綴），bake 時把 spine_01～Head 的靜止方向繞髖部左右軸
-- 往後轉回 6.2°（flowhmr_to_library.py --spine-upright）。只限使用者 11-25 指定的 7 位；其他英雄的片不重 bake、不變。
-- 試跑：佐佐木 Idle 遊戲骨盆→頭 43.0→37.6°、本多 Idle 34.9→29.6°；伊達 IdleK2 單用這項比原本手調的 SPINE_LEAN 多前傾 1.0～1.6°，
-- 所以伊達 IdleK2／Idle6K 的 SPINE_LEAN 拿掉，不疊加。
-- 垂著的手槍「看得到」的門檻，逐片（flowhmr_prop_track.py --pistol-shown，預設 0.5×槍長比例；巡檢 2026-11-28）。伊達 Idle10K 左手燧發槍
-- 量到 0.155～0.173，剛好卡在 0.160，只有 47.5% 的格過門檻、PISTOL_HANG 沒開，每格偏 9°；0.48 時 70% 觸發，#l 中位數 8.9→3.2°。
M.PISTOL_SHOWN={Fh_DateMasamune_Idle10K=0.48}
-- The left arm (collar, shoulder, elbow, wrist, fingers) held at another capture's frame, by clip: '<clip>@<capture frame>[:<follow>]'
-- (follow 0..1: that share of the clip's own collar and shoulder swing kept; flowhmr_clip.lua bake → flowhmr_to_library.py
-- --arm-pose-l; B 2026-11-28, 巡檢: 伊達 borrowing 淺井's two-handed clips one-handed, the left hand keeping the pistol
-- hanging as in his own idle). Off for any clip not listed (docs/character_pipeline/weapon-in-mocap.md, the exception).
M.ARM_POSE_L={Fh_DateMasamune_Critical3A='Fh_DateMasamune_IdleK2@12:0.3',Fh_DateMasamune_HitA='Fh_DateMasamune_IdleK2@12:0.3',Fh_DateMasamune_DeathA='Fh_DateMasamune_IdleK2@12:0.3',Fh_DateMasamune_FlashCutA='Fh_DateMasamune_IdleK2@12:0.3'}
-- The second weapon's direction (styles.OFFHAND) taken from another capture's '#<hand>' track at one frame, every key, by
-- clip: '<clip>@<capture frame>' (flowhmr_clip.lua prop_aim; B 2026-11-28, 巡檢): the clip's own video has that hand on the
-- hilt, so its own track would follow the katana. Pair with ARM_POSE_L at the same frame.
M.OFFHAND_AIM_FROM={Fh_DateMasamune_Critical3A='Fh_DateMasamune_IdleK2@12',Fh_DateMasamune_HitA='Fh_DateMasamune_IdleK2@12',Fh_DateMasamune_DeathA='Fh_DateMasamune_IdleK2@12',Fh_DateMasamune_FlashCutA='Fh_DateMasamune_IdleK2@12'}
-- 借來的副手武器跟前臂，依片名：OFFHAND_AIM_FROM 的槍每格維持 donor 那格「槍對前臂」的關係（flowhmr_clip.lua prop_aim 帶 donor
-- 前臂，flowhmr_forearm_at.py；flowhmr_ue_retarget.py weapon_aim；B 2026-11-29，巡檢：伊達 Critical3A 的槍固定在軀幹座標，起手段
-- 對前臂 7～32°，donor IdleK2 是 19°）。名單外的片不變。
M.OFFHAND_AIM_FOLLOW_ARM={Fh_DateMasamune_Critical3A=true}
-- A katana's edge left to the hand by clip (flowhmr_clip.lua prop_aim; B 2026-11-28, 巡檢 only 伊達 for now): with no painted
-- edge bands the tracker guesses the edge (pointing down, leaning with the sweep) and the aim turned the hand 68-75 degrees
-- about the blade to it, every key's wrist at its 70-degree limit (使用者「手是歪的」). Listed clips keep FlowHMR's own turn
-- of the hand about the blade, banded frames excepted (docs/character_pipeline/weapon-in-mocap.md).
M.FACE_FROM_HAND={Fh_RyuzojiTakanobu_R43Idle4=true,Fh_RyuzojiTakanobu_R43AtkA=true,Fh_KakizakiKageie_R40Idle4=true,Fh_KakizakiKageie_R40Idle6=true,Fh_KakizakiKageie_R40Idle10=true,Fh_KakizakiKageie_R40Run4=true,Fh_KakizakiKageie_R40AtkA=true,Fh_KakizakiKageie_R40AtkB=true,Fh_KakizakiKageie_R40AtkC=true,Fh_KakizakiKageie_R40Crit1=true,Fh_KakizakiKageie_R40Crit2=true,Fh_KakizakiKageie_R40Crit3=true,Fh_KakizakiKageie_R40Hit=true,Fh_KakizakiKageie_R40Death=true,Fh_KakizakiKageie_R40CastA=true,Fh_KakizakiKageie_R40ShieldA=true,Fh_KakizakiKageie_R40SoulA=true,Fh_KakizakiKageie_R40FlashA=true,Fh_KakizakiKageie_R40PurgA=true,Fh_SasakiKojiro_R26Atk8=true,Fh_SasakiKojiro_R26Atk7=true,Fh_SasakiKojiro_R26AtkW1=true,Fh_SasakiKojiro_R26Atk4=true,Fh_SasakiKojiro_R26Atk2=true,Fh_SasakiKojiro_R26AtkU1=true,Fh_SasakiKojiro_R26Atk3=true,Fh_SasakiKojiro_R26Crit2=true,Fh_SasakiKojiro_R26Nest2=true,Fh_SasakiKojiro_R26Atk=true,Fh_SasakiKojiro_R26AtkS1=true,Fh_SasakiKojiro_R26AtkS2=true,Fh_SasakiKojiro_R26Crit=true,Fh_SasakiKojiro_R26CritS1=true,Fh_SasakiKojiro_R26CritS2=true,Fh_SasakiKojiro_R26CritS3=true,Fh_SasakiKojiro_R26Idle=true,Fh_SasakiKojiro_R26Idle4=true,Fh_SasakiKojiro_R26Idle6=true,Fh_SasakiKojiro_R26Idle10=true,Fh_SasakiKojiro_R26Run=true,Fh_SasakiKojiro_R26Run4=true,Fh_SasakiKojiro_R26Hit=true,Fh_SasakiKojiro_R26Death=true,Fh_SasakiKojiro_R26Ganryu=true,Fh_SasakiKojiro_R26Nest=true,Fh_SasakiKojiro_R26Swallow=true,Fh_SasakiKojiro_R26Mist=true,Fh_DateMasamune_R24GunCritS1=true,Fh_DateMasamune_R24GunCritS2=true,Fh_DateMasamune_R24GunAtkD=true,Fh_DateMasamune_R24GunIdleF=true,Fh_DateMasamune_R24GunRunF=true,Fh_DateMasamune_R24GunAtkAF=true,Fh_DateMasamune_R24GunAtkC=true,Fh_DateMasamune_R24GunCritCF=true,Fh_DateMasamune_R24GunDashF=true,Fh_DateMasamune_R24GunCast=true,Fh_DateMasamune_R23Cast3=true,Fh_DateMasamune_R23Cast2=true,Fh_DateMasamune_R23Idle4=true,Fh_DateMasamune_R23Idle6=true,Fh_DateMasamune_R23Idle10=true,Fh_DateMasamune_R23Dash2=true,Fh_DateMasamune_R23Hit3=true,Fh_DateMasamune_R23Death2=true,Fh_DateMasamune_R23Idle2=true,Fh_DateMasamune_R23Cast1=true,Fh_DateMasamune_Reel22Zhong=true,Fh_DateMasamune_Reel22ZhongS1=true,Fh_DateMasamune_R23Run1=true,Fh_DateMasamune_Reel22KuaiS5=true,Fh_DateMasamune_Reel22KuaiS6=true,Fh_DateMasamune_Reel22KuaiS7=true,Fh_DateMasamune_Reel22FreeS4=true,Fh_DateMasamune_Reel22FreeS5=true,Fh_DateMasamune_Reel22FreeS6=true,Fh_DateMasamune_Reel22KuaiS1=true,Fh_DateMasamune_Reel22KuaiS2=true,Fh_DateMasamune_Reel22KuaiS3=true,Fh_DateMasamune_Reel22KuaiS4=true,Fh_DateMasamune_Reel22FreeS1=true,Fh_DateMasamune_Reel22FreeS2=true,Fh_DateMasamune_Reel22FreeS3=true,Fh_DateMasamune_Reel22Kuai=true,Fh_DateMasamune_Reel22Free=true,Fh_DateMasamune_Reel19C3=true,Fh_DateMasamune_Reel19C3S1=true,Fh_DateMasamune_Reel19C3S2=true,Fh_DateMasamune_Reel19C3S3=true,Fh_DateMasamune_IdleKY=true,Fh_DateMasamune_RunKW2=true,Fh_DateMasamune_HitKW=true,Fh_DateMasamune_DeathKW=true,Fh_DateMasamune_RunKW=true,Fh_DateMasamune_Attack2KW5=true,Fh_DateMasamune_Attack3KW5=true,Fh_DateMasamune_Attack2KW4=true,Fh_DateMasamune_CriticalKW3=true,Fh_DateMasamune_Attack3KW4=true,Fh_DateMasamune_GunIdleG2F=true,Fh_DateMasamune_GunRunKW=true,Fh_DateMasamune_GunRunKW2=true,Fh_DateMasamune_GunDashKW=true,Fh_DateMasamune_GunAttackG3F=true,Fh_DateMasamune_GunAttack2G3F=true,Fh_DateMasamune_GunAttack3GF=true,Fh_DateMasamune_GunCriticalGF=true,Fh_DateMasamune_GunCritical2GF=true,Fh_DateMasamune_GunCritical3G6RF=true,Fh_DateMasamune_GunFireBlastG5FT=true,Fh_DateMasamune_DashKW2=true,Fh_DateMasamune_Attack2KW3=true,Fh_DateMasamune_Attack3KW3=true,Fh_DateMasamune_CriticalKW2=true,Fh_DateMasamune_DashKW=true,Fh_DateMasamune_Critical3A=true,Fh_DateMasamune_HitA=true,Fh_DateMasamune_DeathA=true,Fh_DateMasamune_FlashCutA=true,Fh_DateMasamune_IdleK2=true,Fh_DateMasamune_Idle6KW2=true,Fh_DateMasamune_Idle10K=true,Fh_DateMasamune_CriticalKW=true,Fh_DateMasamune_Critical2KW=true,Fh_DateMasamune_Attack2KW2=true,Fh_DateMasamune_Attack3KW2=true,Fh_DateMasamune_AttackKW2=true,Fh_DateMasamune_Critical3KW4=true,Fh_DateMasamune_CastKW3=true,Fh_DateMasamune_AttackKW3=true,Fh_DateMasamune_Critical3KW5=true}
-- A gun's aim kept off the bake's straightened spine, by clip prefix (flowhmr_clip.lua prop_aim; B 2026-11-28, 巡檢: 伊達's
-- gun set): the aim is in the torso frame and --spine-upright turned the torso 6.24 back, so the gun went 7.5 degrees off the
-- video every frame (GunAttack3GF); turned back by the bake's own turn it came to 1.1 median, the torso still upright.
-- 2026-11-29 起是明確片名清單（B，巡檢：逐片設定）：原本的前綴 'Fh_DateMasamune_Gun' 展開成當時全部的 Gun 片，
-- 拿掉槍向跟前臂（GUN_FOLLOW_ARM）後關掉反而較準的片（GunIdleG2F #l 畫面角 11～16° → 最大 8.7°）。
M.AIM_UPRIGHT={Fh_DateMasamune_GunAttack2G2F=true,Fh_DateMasamune_GunAttack2GF=true,Fh_DateMasamune_GunAttackG2F=true,Fh_DateMasamune_GunAttackGF=true,Fh_DateMasamune_GunCritical3G2F=true,Fh_DateMasamune_GunCritical3G3F=true,Fh_DateMasamune_GunCritical3GF=true,Fh_DateMasamune_GunDashG4F=true,Fh_DateMasamune_GunDashG6F=true,Fh_DateMasamune_GunDashG7F=true,Fh_DateMasamune_GunDashKW=true,Fh_DateMasamune_GunFireBlastG4F=true,Fh_DateMasamune_GunFireBlastG5F=true,Fh_DateMasamune_GunFireBlastG5bF=true,Fh_DateMasamune_GunIdleG=true,Fh_DateMasamune_GunIdleG2=true,Fh_DateMasamune_GunRunG3F=true,Fh_DateMasamune_GunRunG4F=true,Fh_DateMasamune_GunRunG5RF=true,Fh_DateMasamune_GunRunKW=true,Fh_DateMasamune_GunRunKW2=true,Fh_DateMasamune_GunTanegashimaG4F=true,Fh_DateMasamune_GunTanegashimaG5F=true,Fh_DateMasamune_GunTanegashimaG5bF=true,Fh_DateMasamune_GunTanegashimaG6F=true,Fh_DateMasamune_GunTanegashimaG7F=true,Fh_DateMasamune_GunWalkGF=true}
M.SPINE_UPRIGHT={'Fh_AkechiHidemitsu_R39','Fh_SakakibaraYasumasa_R39','Fh_KakizakiKageie_R40','Fh_TakigawaKazumasu_R41','Fh_MaedaKeiji_R40','Fh_SakaiTadatsugu_R41','Fh_IiNaomasa_R41','Fh_MomochiSandayu_R41','Fh_KatoDanzo_R41','Fh_TachibanaMuneshige_R41','Fh_TakedaKatsuyori_R43','Fh_ShibataKatsuie_R43','Fh_RyuzojiTakanobu_R43','Fh_SakumaMorimasa_R43','Fh_ImagawaYoshimoto_R42','Fh_MoriRanmaru_R42','Fh_ChosokabeMotochika_R41','Fh_BabaNobufusa_R41','Fh_SengokuHidehisa_R41','Fh_KobayakawaTakakage_R41','Fh_HachisukaMasakatsu_R41','Fh_Tamako_','Fh_DateMasamune_','Fh_AsaiNagamasa_','Fh_SasakiKojiro_','Fh_HondaTadakatsu_','Fh_SanadaYukimura_','Fh_SaikaMagoichi_'}
-- The spine leaned further back at the bake, by clip: degrees for spine_01, spine_02, spine_03 (neck and head with it),
-- each the total from the pelvis (flowhmr_to_library.py --spine-lean). The library stands about 10 degrees forward of
-- SMPL (pelvis to neck; the upper back 12-14), so a person thrown back lands nearly upright (長槍 2026-11-19, 真田 Hit:
-- pelvis-to-neck 35.5 on the capture, 25.2 baked; with 11,14,14 baked 35.8, the upper back 49.5 / 49.3).
M.SPINE_LEAN={Fh_AkechiHidemitsu_R39Hit={4.4,4.4,4.4},Fh_SakakibaraYasumasa_R39WarcryA={3.6,3.6,3.6},Fh_SakakibaraYasumasa_R39Hit={4.0,4.0,4.0},Fh_KakizakiKageie_R40PurgA={3.1,3.1,3.1},Fh_KakizakiKageie_R40FlashA={5.5,5.5,5.5},Fh_KakizakiKageie_R40SoulA={3.7,3.7,3.7},Fh_KakizakiKageie_R40ShieldA={3.2,3.2,3.2},Fh_KakizakiKageie_R40CastA={4.2,4.2,4.2},Fh_KakizakiKageie_R40Hit={4.8,4.8,4.8},Fh_MaedaKeiji_R40FlashA={6.3,6.3,6.3},Fh_KakizakiKageie_R40Crit3={3.2,3.2,3.2},Fh_KakizakiKageie_R40Crit2={4.7,4.7,4.7},Fh_KakizakiKageie_R40Crit1={5.8,5.8,5.8},Fh_MaedaKeiji_R40DanceA={6.3,6.3,6.3},Fh_MaedaKeiji_R40Death={4.1,4.1,4.1},Fh_MaedaKeiji_R40CastA={4.9,4.9,4.9},Fh_KakizakiKageie_R40AtkC={5.0,5.0,5.0},Fh_KakizakiKageie_R40AtkB={4.9,4.9,4.9},Fh_KakizakiKageie_R40Idle10={6.5,6.5,6.5},Fh_KakizakiKageie_R40Idle6={6.5,6.5,6.5},Fh_MaedaKeiji_R40Hit={5.5,5.5,5.5},Fh_MaedaKeiji_R40Crit2={6.7,6.7,6.7},Fh_KakizakiKageie_R40AtkA={6.4,6.4,6.4},Fh_MaedaKeiji_R40Crit3={6.3,6.3,6.3},Fh_MaedaKeiji_R40Crit1={5.2,5.2,5.2},Fh_MaedaKeiji_R40AtkC={4.4,4.4,4.4},Fh_KakizakiKageie_R40Idle4={6.4,6.4,6.4},Fh_MaedaKeiji_R40AtkB={5.8,5.8,5.8},Fh_MaedaKeiji_R40Idle10={5.3,5.3,5.3},Fh_MaedaKeiji_R40Idle6={5.1,5.1,5.1},Fh_MaedaKeiji_R40AtkA={5.7,5.7,5.7},Fh_MaedaKeiji_R40Idle4={5.4,5.4,5.4},Fh_SakaiTadatsugu_R41Hit={4.9,4.9,4.9},Fh_IiNaomasa_R41FlameA={5.4,5.4,5.4},Fh_IiNaomasa_R41MeteorA={3.7,3.7,3.7},Fh_SakaiTadatsugu_R41CrusadeA={4.1,4.1,4.1},Fh_IiNaomasa_R41PowerA={4.1,4.1,4.1},Fh_SakaiTadatsugu_R41CastA={4.5,4.5,4.5},Fh_IiNaomasa_R41Hit={4.0,4.0,4.0},Fh_IiNaomasa_R41Crit3={3.4,3.4,3.4},Fh_IiNaomasa_R41Crit2={3.3,3.3,3.3},Fh_SakaiTadatsugu_R41Crit1={3.9,3.9,3.9},Fh_SakaiTadatsugu_R41AtkC={3.7,3.7,3.7},Fh_IiNaomasa_R41Idle10={3.6,3.6,3.6},Fh_SakaiTadatsugu_R41AtkB={4.4,4.4,4.4},Fh_IiNaomasa_R41Idle6={3.6,3.6,3.6},Fh_IiNaomasa_R41AtkB={4.7,4.7,4.7},Fh_SakaiTadatsugu_R41AtkA={3.2,3.2,3.2},Fh_IiNaomasa_R41Idle4={3.6,3.6,3.6},Fh_TachibanaMuneshige_R41Hit={3.8,3.8,3.8},Fh_TachibanaMuneshige_R41RaikiriA={3.2,3.2,3.2},Fh_TachibanaMuneshige_R41CastA={7.0,7.0,7.0},Fh_TachibanaMuneshige_R41Crit3={4.5,4.5,4.5},Fh_TachibanaMuneshige_R41Crit2={3.5,3.5,3.5},Fh_TachibanaMuneshige_R41Crit1={3.2,3.2,3.2},Fh_TachibanaMuneshige_R41AtkC={3.9,3.9,3.9},Fh_TakedaKatsuyori_R43AtkA={4.5,4.5,4.5},Fh_TakedaKatsuyori_R43Idle4={3.6,3.6,3.6},Fh_ShibataKatsuie_R43AtkA={5.6,5.6,5.6},Fh_ShibataKatsuie_R43Idle4={4.9,4.9,4.9},Fh_ImagawaYoshimoto_R42AtkA={3.6,3.6,3.6},Fh_ChosokabeMotochika_R41Hit={3.7,3.7,3.7},Fh_ChosokabeMotochika_R41DanceA={3.1,3.1,3.1},Fh_ChosokabeMotochika_R41Crit3={3.4,3.4,3.4},Fh_ChosokabeMotochika_R41AtkC={3.6,3.6,3.6},Fh_ChosokabeMotochika_R41Crit1={3.2,3.2,3.2},Fh_ChosokabeMotochika_R41AtkA={3.6,3.6,3.6},Fh_MoriRanmaru_R42SamidareA={4.6,4.6,4.6},Fh_MoriRanmaru_R42ShunpoA={3.9,3.9,3.9},Fh_MoriRanmaru_R42StormA={4.2,4.2,4.2},Fh_MoriRanmaru_R42EchoA={4.3,4.3,4.3},Fh_MoriRanmaru_R42Death={4.4,4.4,4.4},Fh_MoriRanmaru_R42CastA={4.0,4.0,4.0},Fh_MoriRanmaru_R42Hit={3.9,3.9,3.9},Fh_MoriRanmaru_R42Crit3={3.9,3.9,3.9},Fh_MoriRanmaru_R42Crit1={4.7,4.7,4.7},Fh_MoriRanmaru_R42AtkC={4.4,4.4,4.4},Fh_MoriRanmaru_R42AtkB={5.0,5.0,5.0},Fh_MoriRanmaru_R42Idle10={4.4,4.4,4.4},Fh_MoriRanmaru_R42Idle6={4.4,4.4,4.4},Fh_SengokuHidehisa_R41Run4={-3.2,-3.2,-3.2},Fh_MoriRanmaru_R42Idle4={4.3,4.3,4.3},Fh_Omatsu_IdleQ={0,9,9,15,22},Fh_Omatsu_Idle6Q={0,8,8,17,24},Fh_Omatsu_Idle10Q={0,8,8,15,22},Fh_Omatsu_CastQ={0,6,6,11,20},Fh_Omatsu_AttackQ={0,2,2,10,16},Fh_Omatsu_Attack2Q={0,8,8,13,23},Fh_Omatsu_Attack3Q={0,8,8,15,21},Fh_Omatsu_CriticalQ={0,7,7,14,23},Fh_Omatsu_Critical2Q={0,7,7,13,21},Fh_Omatsu_Critical3Q={0,5,5,10,19},Fh_SanadaYukimura_Hit={11,14,14},Fh_Oichi_Idle6Q={0,8,8,18,28},Fh_Oichi_Idle10Q={0,8,8,18,28},Fh_Oichi_AttackQ={0,7,7,13,20},Fh_Oichi_Attack3Q={0,3,3,12,20},Fh_KashinKoji_IdleG={0,8,8,12,24},Fh_KashinKoji_Idle6G={0,8,8,13,25},Fh_KashinKoji_Idle10G={0,7,7,9,21},Fh_KashinKoji_CastG={0,4,4,5,15},Fh_KashinKoji_AttackG={0,8,8,13,25},Fh_KashinKoji_Attack2G={0,8,8,11,24},Fh_KashinKoji_Attack3G={0,1,1,11,18},Fh_KashinKoji_CriticalG={0,7,7,11,24},Fh_KashinKoji_Critical2G={0,7,7,11,22},Fh_KashinKoji_Critical3G={0,7,7,10,22},Fh_KashinKoji_Critical2GR={0,7,7,11,22},Fh_KashinKoji_Critical3GR={0,7,7,10,22},Fh_SengokuHidehisa_IdleQ={0,8,8,15,23},Fh_OtaniYoshitsugu_IdleQ={0,4,4,11,16},Fh_OtaniYoshitsugu_Idle6Q={0,4,4,11,16},Fh_OtaniYoshitsugu_Idle10Q={0,4,4,11,16},Fh_OtaniYoshitsugu_CastQ={0,7,7,11,20},Fh_SengokuHidehisa_AttackQ={0,2,2,18,22},Fh_SengokuHidehisa_Attack2Q={0,2,2,15,13},Fh_SengokuHidehisa_Attack3Q={0,4,4,14,21},Fh_Oichi_Attack3Q2={0,7,7,14,21},Fh_OtaniYoshitsugu_AttackQ2={0,2,2,12,12},Fh_SengokuHidehisa_IdleQA={0,8,8,15,23},Fh_SengokuHidehisa_AttackQA={0,2,2,18,22},Fh_SengokuHidehisa_Attack2QA={0,2,2,15,13},Fh_SengokuHidehisa_Attack3QA={0,4,4,14,21},Fh_OtaniYoshitsugu_IdleQA={0,4,4,11,16},Fh_OtaniYoshitsugu_Idle6QA={0,4,4,11,16},Fh_OtaniYoshitsugu_Idle10QA={0,4,4,11,16},Fh_OtaniYoshitsugu_AttackQ2A={0,2,2,12,12}}
-- 上臂外展補償（B 2026-11-24，巡檢指示）：{左,右} 度，整隻手臂在肩膀處繞胸口前後軸往外轉（flowhmr_to_library.py --arm-abduct）。
-- 仙石的手在遊戲裡比原片靠身體：軀幹座標量上臂外展，遊戲比原片少 9～12°（IdleQ），逐片照量到的差補；沒列的片不補。
M.ARM_ABDUCT={Fh_DateMasamune_Critical3A={14,0},Fh_DateMasamune_GunRunKW2={0,8},Fh_SengokuHidehisa_IdleQA={11,11},Fh_SengokuHidehisa_Attack2QA={9,0},Fh_SengokuHidehisa_Attack3QA={6,5},Fh_SengokuHidehisa_Idle6QA={4,2},Fh_SengokuHidehisa_Idle10QA={5,6},Fh_SengokuHidehisa_Idle6Q2A={4,3},Fh_SengokuHidehisa_Idle10Q2A={9,6},Fh_OtaniYoshitsugu_IdleQA={3,4},Fh_OtaniYoshitsugu_Idle6QA={5,5},Fh_OtaniYoshitsugu_Idle10QA={3,4},Fh_OtaniYoshitsugu_AttackQ2A={7,3}}
-- 履帶支撐腳鎖定（B 2026-11-29，巡檢）：履帶上跑的片，著地格的腳以遊戲取樣步速等速往後（flowhmr_to_library.py
-- --treadmill-lock）。值 true＝4 cm，或給數字（cm）；伊達兩支 10（英雄腳高約 library 的一半，A jb22／jb23）。名單外的片 bake 不變。
M.TREADMILL_LOCK={Fh_Nohime_R33Run4=10,Fh_Inahime_R32Run4=10,Fh_Tamako_R29Run4=10,Fh_SaikaMagoichi_R28Run4=10,Fh_HondaTadakatsu_R27Run4=10,Fh_SasakiKojiro_R26Run4=10,Fh_DateMasamune_R24GunRunF=10,Fh_DateMasamune_R23Run1=10,Fh_DateMasamune_GunRunKW2=10,Fh_DateMasamune_RunKW=10,Fh_SanadaYukimura_R30Run4=10,Fh_AsaiNagamasa_R31Run4=10,Fh_MaedaToshiie_R34Run4=10}
-- 迴圈切點偏移，依片名，原片格數（正＝往後）：照原規則選出迴圈後兩端一起移，長度不變，把接縫移離腳著地的格（flowhmr_to_library.py
-- --loop-shift；B 2026-11-29，巡檢：伊達 RunKW 接縫落在右腳著地，遊戲接縫後第一格滑 23.5%）。名單外的片 bake 不變。
-- 伊達 RunKW 11-29 改用 LOOP_RANGE（127 格整數步伐週期，接縫本來就沒有著地格），不再偏移。
M.LOOP_SHIFT={}
-- 迴圈長度範圍，依片名 {最短, 最長}（原片格），取代 --loop-min／--loop-max（命令列給了也取代）：迴圈要是整數個步伐週期，
-- 接縫才不跳腳（B 2026-11-29，巡檢：伊達 RunKW 120 格只有 6.8 步，片尾 3.87～3.92 秒和接縫跳腳，A jb52～54；118～132 選到 24～151
-- 的 127 格，7 步，原始接縫差 2.2°）。名單外的片 bake 不變。
M.LOOP_RANGE={Fh_Nohime_R33Idle4={110,130},Fh_Nohime_R33Run4={118,132},Fh_Inahime_R32Run4={112,128},Fh_Inahime_R32Idle4={110,130},Fh_Tamako_R29Run4={112,128},Fh_Tamako_R29Idle4={110,130},Fh_SaikaMagoichi_R28StIdle={26,34},Fh_SaikaMagoichi_R28AimIdle={70,90},Fh_SaikaMagoichi_R28Run4={118,132},Fh_SaikaMagoichi_R28Idle4={110,130},Fh_HondaTadakatsu_R27Idle4={110,130},Fh_HondaTadakatsu_R27Run4={118,132},Fh_SasakiKojiro_R26Idle4={110,130},Fh_SasakiKojiro_R26Run4={118,132},Fh_DateMasamune_R24GunIdleF={110,130},Fh_DateMasamune_R24GunRunF={118,132},Fh_DateMasamune_R23Idle4={110,130},Fh_DateMasamune_R23Run1={118,132},Fh_DateMasamune_RunKW={118,132},Fh_SanadaYukimura_R30Idle4={110,130},Fh_SanadaYukimura_R30Run4={118,132},Fh_AsaiNagamasa_R31Idle4={110,130},Fh_AsaiNagamasa_R31Run4={118,132},Fh_MaedaToshiie_R34Idle4={110,130},Fh_MaedaToshiie_R34Run4={118,132}}
-- 迴圈整段重新取樣成幾格，依片名（flowhmr_to_library.py --loop-frames）：步伐週期和接縫相位不變，只是播快或播慢，讓長度對上英雄規格
-- （B 2026-11-29，巡檢：使用者定 move 4 秒，伊達 RunKW 127 格 → 120 格，快 5.8%，遊戲取樣步速跟著更新）。名單外的片 bake 不變。
-- 伊達 IdleK2：114 格（3.80 秒）→ 120 格（4.0 秒，慢 5%；巡檢 2026-11-29 總體檢）。
M.LOOP_FRAMES={Fh_Nohime_R33Idle4=120,Fh_Nohime_R33Run4=120,Fh_Inahime_R32Idle4=120,Fh_Tamako_R29Idle4=120,Fh_SaikaMagoichi_R28StIdle=30,Fh_SaikaMagoichi_R28AimIdle=80,Fh_SaikaMagoichi_R28Run4=120,Fh_SaikaMagoichi_R28Idle4=120,Fh_HondaTadakatsu_R27Idle4=120,Fh_HondaTadakatsu_R27Run4=120,Fh_SasakiKojiro_R26Idle4=120,Fh_SasakiKojiro_R26Run4=120,Fh_DateMasamune_R24GunIdleF=120,Fh_DateMasamune_R24GunRunF=120,Fh_DateMasamune_R23Idle4=120,Fh_DateMasamune_R23Run1=120,Fh_DateMasamune_IdleKY=120,Fh_DateMasamune_RunKW=120,Fh_DateMasamune_IdleK2=120,Fh_SanadaYukimura_R30Idle4=120,Fh_SanadaYukimura_R30Run4=120,Fh_AsaiNagamasa_R31Idle4=120,Fh_AsaiNagamasa_R31Run4=120,Fh_MaedaToshiie_R34Idle4=120,Fh_MaedaToshiie_R34Run4=120}
-- 迴圈片匯入遊戲時補一格等於第一格的收尾格（add-to-game → omfue OmCharacterRetarget loop_close），依片名：bake 是開口迴圈，
-- UE 片長算成（格數−1）/30，每圈最後一格直接跳回第一格、少一格時間（B 2026-11-29，巡檢：伊達 RunKW jb65 接縫那格腳位移
-- 2.5 倍）。bake、retarget、檢查都不變，只有遊戲裡的片多一格。名單外的片不變；其他英雄待使用者決定。
M.LOOP_CLOSE={Fh_Nohime_R33Idle4=true,Fh_Nohime_R33Run4=true,Fh_Inahime_R32Run4=true,Fh_Inahime_R32Idle4=true,Fh_Tamako_R29Run4=true,Fh_Tamako_R29Idle4=true,Fh_SaikaMagoichi_R28StIdle=true,Fh_SaikaMagoichi_R28AimIdle=true,Fh_SaikaMagoichi_R28Run4=true,Fh_SaikaMagoichi_R28Idle4=true,Fh_HondaTadakatsu_R27Idle4=true,Fh_HondaTadakatsu_R27Run4=true,Fh_SasakiKojiro_R26Idle4=true,Fh_SasakiKojiro_R26Run4=true,Fh_DateMasamune_R24GunIdleF=true,Fh_DateMasamune_R24GunRunF=true,Fh_DateMasamune_R23Idle4=true,Fh_DateMasamune_R23Run1=true,Fh_DateMasamune_IdleKY=true,Fh_DateMasamune_RunKW=true,Fh_DateMasamune_GunRunKW2=true,Fh_DateMasamune_IdleK2=true,Fh_DateMasamune_GunIdleG2F=true,Fh_SanadaYukimura_R30Idle4=true,Fh_SanadaYukimura_R30Run4=true,Fh_AsaiNagamasa_R31Idle4=true,Fh_AsaiNagamasa_R31Run4=true,Fh_MaedaToshiie_R34Idle4=true,Fh_MaedaToshiie_R34Run4=true}
-- 副手槍朝鏡頭內外改跟遊戲前臂，依「片名#手」（flowhmr_prop_track.py --emit-view，flowhmr_ue_retarget.py weapon_aim；
-- B 2026-11-29，巡檢：伊達 AttackKW2 遊戲前臂比 FlowHMR 前臂多朝鏡頭約 20°，槍照 GUN_FOLLOW_ARM 跟 FlowHMR 前臂，深度差 -11.7）。
-- 畫面平面內的方向不動。名單外的片追蹤和 retarget 不變。
M.GUN_DEPTH_GAME_ARM={['Fh_DateMasamune_AttackKW2#l']=true}
-- 副手槍深度由手掌決定，依片名（B 2026-12-01，巡檢，weapon-in-mocap.md 第十三段第 3 項）：#l 只有畫面內方向跟線追蹤，朝鏡頭內外
-- 照遊戲手骨×握法（flowhmr_ue_retarget.py gun_depth_palm）；檢查器 #l 深度差只記錄、判畫面內角度。名單外的片不變。
M.GUN_DEPTH_PALM={Fh_DateMasamune_R24GunCritS1=true,Fh_DateMasamune_R24GunCritS2=true,Fh_DateMasamune_R24GunIdleF=true,Fh_DateMasamune_R24GunRunF=true,Fh_DateMasamune_R24GunAtkAF=true,Fh_DateMasamune_R24GunAtkD=true,Fh_DateMasamune_R24GunAtkC=true,Fh_DateMasamune_R24GunCritCF=true,Fh_DateMasamune_R24GunDashF=true,Fh_DateMasamune_R24GunCast=true,Fh_DateMasamune_IdleKY=true,Fh_DateMasamune_RunKW=true}
-- 收腳段（bake --settle）改成兩步踏步，依片名，值是抬腳高度（library cm，true＝12）（flowhmr_to_library.py --settle-step；
-- B 2026-11-29，巡檢選 (b)：伊達 GunDashKW 從弓步收回時兩腳貼地滑 19～23 cm）。名單外的片 bake 不變。
-- 伊達 GunDashKW 24 → 40（巡檢 2026-11-29：A jb60 前腳抬 12 cm 從俯角看不出來，像貼地滑）。
M.SETTLE_STEP={Fh_DateMasamune_GunDashKW=40,Fh_SanadaYukimura_R30AtkA=24,Fh_SanadaYukimura_R30AtkB=24,Fh_SanadaYukimura_R30AtkC=24,Fh_AsaiNagamasa_R31AtkA=24,Fh_AsaiNagamasa_R31AtkB=24,Fh_AsaiNagamasa_R31AtkC=24,Fh_MaedaToshiie_R34SmashA=24,Fh_MaedaToshiie_R34SweepA=24,Fh_MaedaToshiie_R34ThrustA=24}
-- 收腳踏步時連腳掌轉向一起鎖，依片名（flowhmr_to_library.py --settle-step-turn）：支撐腳轉向不變、踏步腳在空中轉到落點，膝蓋和腳尖
-- 夾角 ≤20°，扭轉由大腿在髖關節吸收（B 2026-11-29，巡檢：伊達 GunDashKW 支撐腳原地扭轉約 33°，A jb55）。名單外的片 bake 不變。
M.SETTLE_STEP_TURN={Fh_DateMasamune_GunDashKW=true}
-- The weapon kept above the floor over a span of the output clip, by clip: {from=seconds,to=seconds,hand=cm,blade=cm[,side='r']}
-- (B 2026-11-29, 巡檢: 伊達 DeathKW lying with the sword hand and the blade under the floor). hand: the weapon hand bone at
-- least that many library cm above the floor, the whole arm turned up at the shoulder (flowhmr_to_library.py --hand-floor);
-- blade: both ends of the weapon at least that many game cm above it, its direction raised (flowhmr_ue_retarget.py
-- weapon_aim weapon_floor). flowhmr_weapon_check.py does not compare the weapon with the video over the span and checks the
-- floor instead. Off for any clip not listed (docs/character_pipeline/weapon-in-mocap.md).
M.WEAPON_FLOOR={Fh_MaedaKeiji_R40Death={from=2.4,to=4.4,hand=2,blade=1,side='both',lift='elbow'},Fh_Inahime_R32DeathA={from=1.0,to=4.4,hand=9,blade=1,side='both',lift='elbow'},Fh_Tamako_R29DeathA={from=1.2,to=3.0,hand=9,blade=1,side='both',lift='elbow'},Fh_HondaTadakatsu_R27Death2={from=0.8,to=1.9,hand=14,blade=1,side='both',lift='elbow'},Fh_DateMasamune_R23Death2={from=2.1,to=3.2,hand=18,blade=1,side='both',lift='elbow'},Fh_DateMasamune_DeathKW={from=1.9,to=3.8,hand=18,blade=1,side='both',lift='elbow'},Fh_SanadaYukimura_R30Death={from=0.8,to=1.9,hand=14,blade=1,side='both',lift='elbow'},Fh_AsaiNagamasa_R31Death={from=1.4,to=3.4,hand=14,blade=1,side='both',lift='elbow'},Fh_MaedaToshiie_R34Death={from=0.8,to=1.9,hand=14,blade=1,side='both',lift='elbow'},Fh_MaedaToshiie_R34SmashA={from=0.45,to=0.85,hand=14,blade=1,side='both',lift='elbow'},Fh_MaedaToshiie_R34CritA={from=0.45,to=0.85,hand=14,blade=1,side='both',lift='elbow'},Fh_MaedaToshiie_R34CritB={from=0.45,to=0.8,hand=14,blade=1,side='both',lift='elbow'}}
-- Clips the head-relative lift of the raised right hand (flowhmr_ue_retarget.py raise_right_hand) overshoots: 雜賀 SniperMode
-- holds the gun overhead one-handed and the lift put the upper arm 22-24 degrees above the video's (143 vs 120, body 8 frames
-- off); without it 11/12 frames pass and the body is off at 1 (協調者 A/B 2026-11-19, land/sniperab).
-- 本多 Attack3 第 2 次重拍（長槍 2026-11-19，私人副本分層試驗）：關掉後全身姿勢不符 7 → 4 格，第 6、24、33 格左肘對上。
M.RAISE_OFF={Fh_TakigawaKazumasu_R40AtkA=true,Fh_SaikaMagoichi_SniperMode=true,Fh_HondaTadakatsu_Attack3=true}
-- Clips that take the person's hand spacing on the pole (TWOHAND_SRC spacing) though their hero does not (長槍 2026-11-19:
-- 本多 Attack3's overhead stab holds the fists about a shoulder apart; with RAISE_OFF the body-bad frames 4 -> 3, the
-- left elbow at 9 / 12 bent 75 against the video's 56-64).
M.SRC_SPACING_ON={Fh_MaedaKeiji_R40AtkA=true,Fh_MaedaKeiji_R40AtkB=true,Fh_TakigawaKazumasu_R40Hit=true,Fh_HondaTadakatsu_Attack3=true}
-- A katana held with the hands together (close_hands): the left fist this many arms from the right one, by clip
-- (flowhmr_ue_retarget.py close_t; the default 0.3). 巡檢 2026-11-25 (2): 淺井 idle 類 0.16（IdleG 左肘 89→110°、不符 40→12 格，
-- 原片 142°）；CastG 維持 0.3（0.16 身體過 4→2）；攻暴等 G 系列重做逐支比 0.16／0.3。兩拳不能重疊，交付前玉子看並排。
-- 2026-11-27 淺井 G 系列攻暴六支（katana2h 逐支比 0.16／0.3：兩手距六支都較近原片、左肘四支較近，武器逐格相同）：0.16。
-- 雙手長刀的左拳固定在右拳後方（柄尾側），和待機同一個位置，依片名（flowhmr_ue_retarget.py left_pin；B 2026-12-16，佐佐木普攻／爆擊：
-- 長柄規則讓左手滑出柄尾 26 cm、或越過右手握到刀身）。名單外的片 retarget 不變。
-- 原片左手全程握在長桿上：不用手腕位置猜放手，握的位置照原本的算法沿桿滑動，依片名（B 2026-12-16，本多 R27：跑步 120 格有 77 格被當成放手、
-- 左手離桿 15 cm）。名單外的片 retarget 不變。
M.TWO_HAND_TIP_FLOOR={Fh_TakedaKatsuyori_R43Crit2=3,Fh_ShibataKatsuie_R43Crit1=3,Fh_ChosokabeMotochika_R41Crit1=3,Fh_ChosokabeMotochika_R41Crit2=3,Fh_ChosokabeMotochika_R41Crit3=3,Fh_ChosokabeMotochika_R41Death=3,Fh_BabaNobufusa_R41Crit1=3,Fh_BabaNobufusa_R41Crit2=3,Fh_BabaNobufusa_R41Crit3=3,Fh_BabaNobufusa_R41Death=3,Fh_SakaiTadatsugu_R41Crit1=3,Fh_SakaiTadatsugu_R41Crit2=3,Fh_SakaiTadatsugu_R41Crit3=3,Fh_SakaiTadatsugu_R41Death=3,Fh_IiNaomasa_R41Crit1=3,Fh_IiNaomasa_R41Crit2=3,Fh_IiNaomasa_R41Crit3=3,Fh_IiNaomasa_R41Death=3,Fh_KakizakiKageie_R40AtkC=-4,Fh_MaedaKeiji_R40AtkC=3,Fh_MaedaKeiji_R40Crit1=3,Fh_MaedaKeiji_R40Crit2=3,Fh_MaedaKeiji_R40Crit3=3,Fh_MaedaKeiji_R40FlashA=3,Fh_MaedaKeiji_R40DanceA=3,Fh_MaedaKeiji_R40Death=3,Fh_KakizakiKageie_R40Crit1=3,Fh_KakizakiKageie_R40Crit2=3,Fh_KakizakiKageie_R40Crit3=3,Fh_KakizakiKageie_R40SoulA=3,Fh_KakizakiKageie_R40PurgA=3,Fh_KakizakiKageie_R40Death=3,Fh_HondaTadakatsu_R27AtkBL=15,Fh_HondaTadakatsu_R27AtkB=8,Fh_HondaTadakatsu_R27CritAL=16,Fh_HondaTadakatsu_R27CritA=9,Fh_HondaTadakatsu_R27CritBL=15,Fh_HondaTadakatsu_R27CritB=8,Fh_HondaTadakatsu_R27Death2=2}-- 雙手武器尖端離地至少幾公分（flowhmr_ue_retarget.py two_hand_tip_floor；B 12-16）
-- 雙手武器兩臂分攤：槍線固定跟右拳時，短手臂英雄的誤差全落在左臂；右手腕往左手原位讓這個比例，槍的角度不變（flowhmr_ue_retarget.py arms_share；W15 12-25）。名單外的片不變。
M.ARMS_SHARE={Fh_KakizakiKageie_R40Death=0.5,Fh_KakizakiKageie_R40Hit=0.5,Fh_KakizakiKageie_R40Crit1=0.5,Fh_KakizakiKageie_R40Crit2=0.5,Fh_KakizakiKageie_R40PurgA=0.5,Fh_KakizakiKageie_R40SoulA=0.5,Fh_KakizakiKageie_R40FlashA=0.5,Fh_KakizakiKageie_R40ShieldA=0.9,Fh_MaedaKeiji_R40Hit=0.5,Fh_MaedaKeiji_R40Run4=0.5,Fh_MaedaKeiji_R40MatsuA=0.9,Fh_MaedaKeiji_R40Crit2=0.9,Fh_MaedaKeiji_R40Crit3=0.9,Fh_TakigawaKazumasu_R40FlyA=0.5}
M.TWO_HAND_BUTT_FLOOR={Fh_MaedaKeiji_R40Crit1=1}-- 雙手武器尾端離地至少幾公分，照遊戲畫的長度算（W15 12-25）；名單外的片 retarget 不變。
M.LEFT_HOLD={Fh_TakedaKatsuyori_R43Idle4=true,Fh_TakedaKatsuyori_R43AtkA=true,Fh_TakedaKatsuyori_R43Crit2=true,Fh_ShibataKatsuie_R43Idle4=true,Fh_ShibataKatsuie_R43AtkA=true,Fh_ShibataKatsuie_R43Crit1=true,Fh_SakumaMorimasa_R43Idle4=true,Fh_SakumaMorimasa_R43AtkA=true,Fh_ChosokabeMotochika_R41Idle4=true,Fh_ChosokabeMotochika_R41Idle6=true,Fh_ChosokabeMotochika_R41Idle10=true,Fh_ChosokabeMotochika_R41Run4=true,Fh_ChosokabeMotochika_R41AtkA=true,Fh_ChosokabeMotochika_R41AtkB=true,Fh_ChosokabeMotochika_R41AtkC=true,Fh_ChosokabeMotochika_R41Crit1=true,Fh_ChosokabeMotochika_R41Crit2=true,Fh_ChosokabeMotochika_R41Crit3=true,Fh_ChosokabeMotochika_R41Hit=true,Fh_ChosokabeMotochika_R41Death=true,Fh_ChosokabeMotochika_R41CastA=true,Fh_ChosokabeMotochika_R41AegisA=true,Fh_ChosokabeMotochika_R41BloodA=true,Fh_ChosokabeMotochika_R41DanceA=true,Fh_ChosokabeMotochika_R41DemonA=true,Fh_BabaNobufusa_R41Idle4=true,Fh_BabaNobufusa_R41Idle6=true,Fh_BabaNobufusa_R41Idle10=true,Fh_BabaNobufusa_R41Run4=true,Fh_BabaNobufusa_R41AtkA=true,Fh_BabaNobufusa_R41AtkB=true,Fh_BabaNobufusa_R41AtkC=true,Fh_BabaNobufusa_R41Crit1=true,Fh_BabaNobufusa_R41Crit2=true,Fh_BabaNobufusa_R41Crit3=true,Fh_BabaNobufusa_R41Hit=true,Fh_BabaNobufusa_R41Death=true,Fh_BabaNobufusa_R41CastA=true,Fh_BabaNobufusa_R41WaveA=true,Fh_BabaNobufusa_R41IntentA=true,Fh_SakaiTadatsugu_R41Idle4=true,Fh_SakaiTadatsugu_R41Idle6=true,Fh_SakaiTadatsugu_R41Idle10=true,Fh_SakaiTadatsugu_R41Run4=true,Fh_SakaiTadatsugu_R41AtkA=true,Fh_SakaiTadatsugu_R41AtkB=true,Fh_SakaiTadatsugu_R41AtkC=true,Fh_SakaiTadatsugu_R41Crit1=true,Fh_SakaiTadatsugu_R41Crit2=true,Fh_SakaiTadatsugu_R41Crit3=true,Fh_SakaiTadatsugu_R41Hit=true,Fh_SakaiTadatsugu_R41Death=true,Fh_SakaiTadatsugu_R41CastA=true,Fh_SakaiTadatsugu_R41ValiantA=true,Fh_SakaiTadatsugu_R41CourageA=true,Fh_SakaiTadatsugu_R41CounterA=true,Fh_SakaiTadatsugu_R41CrusadeA=true,Fh_IiNaomasa_R41Idle4=true,Fh_IiNaomasa_R41Idle6=true,Fh_IiNaomasa_R41Idle10=true,Fh_IiNaomasa_R41Run4=true,Fh_IiNaomasa_R41AtkA=true,Fh_IiNaomasa_R41AtkB=true,Fh_IiNaomasa_R41AtkC=true,Fh_IiNaomasa_R41Crit1=true,Fh_IiNaomasa_R41Crit2=true,Fh_IiNaomasa_R41Crit3=true,Fh_IiNaomasa_R41Hit=true,Fh_IiNaomasa_R41Death=true,Fh_IiNaomasa_R41CastA=true,Fh_IiNaomasa_R41PowerA=true,Fh_IiNaomasa_R41MeteorA=true,Fh_IiNaomasa_R41FlameA=true,Fh_IiNaomasa_R41FuryA=true,Fh_MaedaKeiji_R40Idle4=true,Fh_MaedaKeiji_R40Idle6=true,Fh_MaedaKeiji_R40Idle10=true,Fh_MaedaKeiji_R40Run4=true,Fh_MaedaKeiji_R40AtkA=true,Fh_MaedaKeiji_R40AtkB=true,Fh_MaedaKeiji_R40AtkC=true,Fh_MaedaKeiji_R40Crit1=true,Fh_MaedaKeiji_R40Crit2=true,Fh_MaedaKeiji_R40Crit3=true,Fh_MaedaKeiji_R40Hit=true,Fh_MaedaKeiji_R40Death=true,Fh_MaedaKeiji_R40CastA=true,Fh_MaedaKeiji_R40MatsuA=true,Fh_MaedaKeiji_R40DanceA=true,Fh_MaedaKeiji_R40FlashA=true,Fh_TakigawaKazumasu_R40Idle4=true,Fh_TakigawaKazumasu_R40Idle6=true,Fh_TakigawaKazumasu_R40Idle10=true,Fh_TakigawaKazumasu_R40Run4=true,Fh_TakigawaKazumasu_R40AtkA=true,Fh_TakigawaKazumasu_R40AtkB=true,Fh_TakigawaKazumasu_R40AtkC=true,Fh_TakigawaKazumasu_R40Crit1=true,Fh_TakigawaKazumasu_R40Crit2=true,Fh_TakigawaKazumasu_R40Crit3=true,Fh_TakigawaKazumasu_R40Hit=true,Fh_TakigawaKazumasu_R40Death=true,Fh_TakigawaKazumasu_R40FlyA=true,Fh_TakigawaKazumasu_R40AsuraA=true,Fh_SaikaMagoichi_R28Idle4=true,Fh_SaikaMagoichi_R28Idle6=true,Fh_SaikaMagoichi_R28Idle10=true,Fh_SaikaMagoichi_R28Run4=true,Fh_DateRider_GunIdle=true,Fh_DateRider_GunRun=true,Fh_SaikaMagoichi_R28AimIdle=true,Fh_SaikaMagoichi_R28StIdle=true,Fh_SaikaMagoichi_R28AtkA=true,Fh_SaikaMagoichi_R28AtkB=true,Fh_SaikaMagoichi_R28AtkC=true,Fh_SaikaMagoichi_R28CritA=true,Fh_SaikaMagoichi_R28CritB=true,Fh_SaikaMagoichi_R28CritC=true,Fh_DateRider_GunShot=true,Fh_DateRider_GunShot2=true,Fh_DateRider_GunShot3=true,Fh_DateRider_GunCritA=true,Fh_DateRider_GunCritB=true,Fh_DateRider_GunCritC=true,Fh_DateRider_GunDash=true,Fh_DateRider_GunHit=true,Fh_SaikaMagoichi_R28AimAtk=true,Fh_SaikaMagoichi_R28AimCrit=true,Fh_SaikaMagoichi_R28StAtk=true,Fh_SaikaMagoichi_R28Volley=true,Fh_SaikaMagoichi_R28SnipA=true,Fh_SaikaMagoichi_R28CorpsA=true,Fh_SaikaMagoichi_R28CastA=true,Fh_SaikaMagoichi_R28Atk=true,Fh_SaikaMagoichi_R28Crit=true,Fh_SaikaMagoichi_R28Crit2=true,Fh_SaikaMagoichi_R28Idle=true,Fh_SaikaMagoichi_R28Run=true,Fh_SaikaMagoichi_R28Hit=true,Fh_SaikaMagoichi_R28Death=true,Fh_SaikaMagoichi_R28Corps=true,Fh_SaikaMagoichi_R28Sniper=true,Fh_SaikaMagoichi_R28Aim=true,Fh_SaikaMagoichi_R28Stage=true,Fh_HondaTadakatsu_R27CastA=true,Fh_HondaTadakatsu_R27RedA=true,Fh_HondaTadakatsu_R27StrongA=true,Fh_HondaTadakatsu_R27UnscA=true,Fh_HondaTadakatsu_R27RouseA=true,Fh_HondaTadakatsu_R27Crit=true,Fh_HondaTadakatsu_R27Run=true,Fh_HondaTadakatsu_R27Hit=true,Fh_HondaTadakatsu_R27Cast=true,Fh_HondaTadakatsu_R27RedThunder=true,Fh_HondaTadakatsu_R27Strongest=true,Fh_HondaTadakatsu_R27Unscathed=true,Fh_HondaTadakatsu_R27Atk3=true,Fh_HondaTadakatsu_R27Crit2=true,Fh_HondaTadakatsu_R27Idle2=true,Fh_HondaTadakatsu_R27Death2=true,Fh_HondaTadakatsu_R27Rouse2=true,Fh_HondaTadakatsu_R27Idle4=true,Fh_HondaTadakatsu_R27Idle6=true,Fh_HondaTadakatsu_R27Idle10=true,Fh_HondaTadakatsu_R27Run4=true,Fh_HondaTadakatsu_R27AtkAL=true,Fh_HondaTadakatsu_R27AtkA=true,Fh_HondaTadakatsu_R27AtkBL=true,Fh_HondaTadakatsu_R27AtkB=true,Fh_HondaTadakatsu_R27AtkCL=true,Fh_HondaTadakatsu_R27AtkC=true,Fh_HondaTadakatsu_R27CritAL=true,Fh_HondaTadakatsu_R27CritA=true,Fh_HondaTadakatsu_R27CritBL=true,Fh_HondaTadakatsu_R27CritB=true,Fh_HondaTadakatsu_R27CritCL=true,Fh_HondaTadakatsu_R27CritC=true,Fh_SanadaYukimura_R30Idle4=true,Fh_SanadaYukimura_R30Idle6=true,Fh_SanadaYukimura_R30Idle10=true,Fh_SanadaYukimura_R30Run4=true,Fh_SanadaYukimura_R30Hit=true,Fh_SanadaYukimura_R30Death=true,Fh_SanadaYukimura_R30AtkA=true,Fh_SanadaYukimura_R30AtkB=true,Fh_SanadaYukimura_R30AtkC=true,Fh_SanadaYukimura_R30CritA=true,Fh_SanadaYukimura_R30CritB=true,Fh_SanadaYukimura_R30CritC=true,Fh_SanadaYukimura_R30CastA=true,Fh_SanadaYukimura_R30FangsA=true,Fh_SanadaYukimura_R30WarriorA=true,Fh_SanadaYukimura_R30RallyA=true,Fh_SanadaYukimura_R30Atk=true,Fh_SanadaYukimura_R30Crit1=true,Fh_SanadaYukimura_R30Crit2=true,Fh_SanadaYukimura_R30Crit3=true,Fh_SanadaYukimura_R30Idle=true,Fh_SanadaYukimura_R30Run=true,Fh_SanadaYukimura_R30Hit=true,Fh_SanadaYukimura_R30Death=true,Fh_SanadaYukimura_R30Cast=true,Fh_SanadaYukimura_R30Rally=true,Fh_SanadaYukimura_R30Fangs=true,Fh_SanadaYukimura_R30Warrior=true,Fh_SanadaYukimura_R30Crit4=true,Fh_AsaiNagamasa_R31CritC=true,Fh_MaedaToshiie_R34Idle4=true,Fh_MaedaToshiie_R34Idle6=true,Fh_MaedaToshiie_R34Idle10=true,Fh_MaedaToshiie_R34Run4=true,Fh_MaedaToshiie_R34Hit=true,Fh_MaedaToshiie_R34Death=true,Fh_MaedaToshiie_R34SmashA=true,Fh_MaedaToshiie_R34SweepA=true,Fh_MaedaToshiie_R34ThrustA=true,Fh_MaedaToshiie_R34CritA=true,Fh_MaedaToshiie_R34CritB=true,Fh_MaedaToshiie_R34CritC=true,Fh_MaedaToshiie_R34CastA=true,Fh_MaedaToshiie_R34ImpactA=true,Fh_MaedaToshiie_R34FuryA=true,Fh_MaedaToshiie_R34DivineA=true,Fh_MaedaToshiie_R34AtkA=true,Fh_MaedaToshiie_R34Crit1=true,Fh_MaedaToshiie_R34Crit2=true,Fh_MaedaToshiie_R34Crit2b=true,Fh_MaedaToshiie_R34Crit3=true,Fh_MaedaToshiie_R34Idle=true,Fh_MaedaToshiie_R34Run=true,Fh_MaedaToshiie_R34Hit=true,Fh_MaedaToshiie_R34Death=true,Fh_MaedaToshiie_R34Cast=true,Fh_MaedaToshiie_R34Rally=true,Fh_MaedaToshiie_R34Fangs=true,Fh_MaedaToshiie_R34Warrior=true,Fh_MaedaToshiie_R34Crit4=true,Fh_MaedaToshiie_R34AtkB=true,Fh_MaedaToshiie_R34AtkC=true,Fh_MaedaToshiie_R34Idle=true,Fh_MaedaToshiie_R34Run=true,Fh_MaedaToshiie_R34Hit=true,Fh_MaedaToshiie_R34Death=true,Fh_MaedaToshiie_R34Cast=true,Fh_MaedaToshiie_R34Impact=true,Fh_MaedaToshiie_R34Divine=true,Fh_MaedaToshiie_R34Fury=true}
-- 左手沿武器的位置範圍（右手往前算，近、遠；plan two_hand_left_range）：火槍短，照原片手臂長度放會握到槍口上（蓋住火光）或退到扳機手後面。B 2026-12-16 雜賀。
M.LEFT_RANGE={Fh_TakigawaKazumasu_R40Idle4={22,43},Fh_TakigawaKazumasu_R40Idle6={22,43},Fh_TakigawaKazumasu_R40Idle10={22,43},Fh_TakigawaKazumasu_R40Run4={22,43},Fh_TakigawaKazumasu_R40AtkA={22,43},Fh_TakigawaKazumasu_R40AtkB={22,43},Fh_TakigawaKazumasu_R40AtkC={22,43},Fh_TakigawaKazumasu_R40Crit1={22,43},Fh_TakigawaKazumasu_R40Crit2={22,43},Fh_TakigawaKazumasu_R40Crit3={22,43},Fh_TakigawaKazumasu_R40Hit={22,43},Fh_TakigawaKazumasu_R40Death={22,43},Fh_TakigawaKazumasu_R40FlyA={22,43},Fh_TakigawaKazumasu_R40AsuraA={22,43},Fh_HondaTadakatsu_R27CritCL={-31,31},Fh_SaikaMagoichi_R28Idle4={22,43},Fh_SaikaMagoichi_R28Idle6={22,43},Fh_SaikaMagoichi_R28Idle10={22,43},Fh_SaikaMagoichi_R28Run4={22,43},Fh_SaikaMagoichi_R28Hit={22,43},Fh_SaikaMagoichi_R28Death={22,43},Fh_SaikaMagoichi_R28CastA={22,43},Fh_SaikaMagoichi_R28AtkA={22,43},Fh_SaikaMagoichi_R28AtkC={22,43},Fh_SaikaMagoichi_R28CritA={22,43},Fh_SaikaMagoichi_R28CritB={22,43},Fh_SaikaMagoichi_R28CritC={22,43},Fh_SaikaMagoichi_R28SnipA={22,43},Fh_SaikaMagoichi_R28Volley={22,43},Fh_DateRider_GunIdle={22,43},Fh_DateRider_GunRun={22,43},Fh_SaikaMagoichi_R28AimIdle={22,43},Fh_DateRider_GunShot={22,43},Fh_DateRider_GunShot2={22,43},Fh_DateRider_GunShot3={22,43},Fh_DateRider_GunCritA={22,43},Fh_DateRider_GunCritB={22,43},Fh_DateRider_GunCritC={22,43},Fh_DateRider_GunDash={22,43},Fh_DateRider_GunHit={22,43},Fh_SaikaMagoichi_R28AimAtk={22,43},Fh_SaikaMagoichi_R28AimCrit={22,43},Fh_SaikaMagoichi_R28StIdle={22,43},Fh_SaikaMagoichi_R28StAtk={22,43}}
M.LEFT_PIN={Fh_RyuzojiTakanobu_R43Idle4=true,Fh_RyuzojiTakanobu_R43AtkA=true,Fh_KakizakiKageie_R40Idle4=true,Fh_KakizakiKageie_R40Idle6=true,Fh_KakizakiKageie_R40Idle10=true,Fh_KakizakiKageie_R40Run4=true,Fh_KakizakiKageie_R40AtkA=true,Fh_KakizakiKageie_R40AtkB=true,Fh_KakizakiKageie_R40AtkC=true,Fh_KakizakiKageie_R40Crit1=true,Fh_KakizakiKageie_R40Crit2=true,Fh_KakizakiKageie_R40Crit3=true,Fh_KakizakiKageie_R40Hit=true,Fh_KakizakiKageie_R40Death=true,Fh_KakizakiKageie_R40CastA=true,Fh_KakizakiKageie_R40ShieldA=true,Fh_KakizakiKageie_R40SoulA=true,Fh_KakizakiKageie_R40FlashA=true,Fh_KakizakiKageie_R40PurgA=true,Fh_SasakiKojiro_R26AtkW1=true,Fh_HondaTadakatsu_R27RouseA=true,Fh_SasakiKojiro_R26CritX=true,Fh_SasakiKojiro_R26AtkU1=true,Fh_SasakiKojiro_R26AtkU2=true,Fh_SasakiKojiro_R26AtkU3=true,Fh_SasakiKojiro_R26CritH=true,Fh_SasakiKojiro_R26CritS3=true}
M.CLOSE_ARMS={Fh_HondaTadakatsu_R27RouseA=1.1,Fh_SasakiKojiro_R26CritH=0.16,Fh_SasakiKojiro_R26CritS3=0.16,Fh_AsaiNagamasa_IdleG=0.16,Fh_AsaiNagamasa_Idle6G=0.16,Fh_AsaiNagamasa_Idle10G=0.16,
  Fh_AsaiNagamasa_AttackG=0.16,Fh_AsaiNagamasa_Attack2G=0.16,Fh_AsaiNagamasa_Attack3G=0.16,
  Fh_AsaiNagamasa_CriticalG=0.16,Fh_AsaiNagamasa_Critical2G=0.16,Fh_AsaiNagamasa_Critical3G=0.16}
-- The two-handed katana's edge-reach turn smoothed wider, by clip ({box width, passes}; flowhmr_ue_retarget.py, default {5,1}).
-- katana2h 2026-11-27：淺井 Attack2G／Attack3G／Critical2G 刃面滾轉二次差 37／33／30（上限 20）來自 edge reach 的 5 格平均；
-- {5,2}（三角形）壓到 9.0／8.3／11.8，武器逐格不變、wrist over 0（{9,1} 19.8 且 Attack3G 多一格失敗）。
-- 另外三支 {5,2}：AttackG 20.26→15.32、CriticalG 14.59→7.01、Critical3G 18.21→8.29，武器逐格格數不變、最大差增 ≤1.6°，六支一致。
M.EDGE_REACH_SMOOTH={Fh_AsaiNagamasa_Attack2G={5,2},Fh_AsaiNagamasa_CastG={5,2},Fh_AsaiNagamasa_Attack3G={5,2},Fh_AsaiNagamasa_Critical2G={5,2},
  Fh_AsaiNagamasa_AttackG={5,2},Fh_AsaiNagamasa_CriticalG={5,2},Fh_AsaiNagamasa_Critical3G={5,2}}
-- The edge-reach turn's exact half-turn steps unwrapped the negative way, by clip (flowhmr_ue_retarget.py; default positive).
-- katana2h 2026-11-27：淺井 Attack2G 第 17→18 格 −35→+145 往正向展開，疊上刃面本身的轉向，雙手被抬到頭高（0.371，原片 0.093）；
-- 負向 0.097，武器 9/13、無失敗格、左手不離柄。
M.EDGE_REACH_UNWRAP_NEG={Fh_AsaiNagamasa_Attack2G=true}
-- A still hold cut from the middle of the capture by clip ('A:B' capture seconds; flowhmr_to_library.py --cut, flowhmr_clip.lua
-- passes it on when the command line has none). 玉子 2026-11-27：拉滿弓後的長停格；Attack2T a2_cut4 13/13 PASS（first 7、last 75、
-- --retime 1.2:0.45 --retime-key 55 --face-strike l --face-frame 55），Attack3T a3_cut3_conf 13/13（--retime-key 55）。
M.CUT={Fh_Tamako_Attack2T='0.85:1.75',Fh_Tamako_Attack3T='0.93:1.75'}
M.TWOHAND_SRC={saika_magoichi={spacing=true,pole=true},asai_nagamasa={shoulder=true},date_masamune={shoulder=true},
  honda_tadakatsu={reach=true,right_reach=true},
  -- 伊達's gun set (retarget --weapon-set gun) takes 雜賀's matchlock grip, not his own katana's shoulder share (katana2h
  -- 2026-11-19: 伊達 Fh_SaikaMagoichi_Idle's left elbow bent 106 degrees on the gun where the video's is 162-168).
  ['date_masamune:gun']={spacing=true,pole=true}}
-- The strike's capture frame where the hand speed picks the wrong moment (flowhmr_to_library --retime-key): a gun's
-- shot (the recoil), a bow's release. Read off each video (30 fps frames of the FlowHMR transcode).
-- 2026-11-16 Grok 重拍：雜賀的火光（影片 24 fps 第 79／67／53 格 ×1.25）；玉子是合成放箭的第一格（M.RELEASE）。
M.STRIKE_FRAME={
  -- 2026-11-18 綠槍重拍（火槍 session）：attack_3 一發 24fps 第 49 格、critical 第 71 格（×1.25）；R 雜賀眾改成不開槍下令（r2，鏡像），
  -- key 是揮手下令開始的 24fps 第 80 格。
  -- 2026-11-21 即夢重拍 attack_2：槍口火光在 24fps 第 42 格（×1.25）。
  saika_magoichi={attack=99,attack_2=52.5,attack_3=61,critical=89,ability_b01_saika_corps=100,aim_attack=66,stage_attack=99,
    -- The volley's strike on a level-aim frame with no shot of its own; retimed (wind-up 1.5x) the cast's 0.07 / 0.25 /
    -- 0.43 s land on capture frames 63 / 71 / 79 (M.RECOIL).
    -- 2026-11-18 綠槍重拍 r3：三發在 24fps 第 42／59／78 格（30fps 52.5／73.75／97.5），key 是第三發。
    stage_volley=97.5},
  tamako={attack=81},
  -- 2026-11-18 真田 Attack3 換手重拍（長槍 session）：槍頭劈到木人樁頂是 30fps 第 91 格；手速選到收槍的 132.5，只留了 112-155。
  -- 2026-11-24 真田 Critical2Y（長槍組 c3long）：砸地是第 80 格；手速選到收槍的 95.5。
  sanada_yukimura={attack_3=91,critical_2=80},
  -- 2026-11-25 本多 Cast 2 秒版（長槍組）：前刺出手在 30fps 第 33 格。
  honda_tadakatsu={cast=33},
  -- 2026-11-25 佐佐木 Critical2N（katana-mocap）：斜劈刀速峰在第 22～23 格；手速選到舉刀的 12.5。
  sasaki_kojiro={critical_2=22.5},
}
-- A bow capture that only draws (2026-11-16 巡檢：玉子原片拉滿弓後一直停著，使用者要的是「射弓箭」): after the full draw
-- at this capture frame scripts/flowhmr_synth_release.py appends a release (string hand snaps open and back, the bow dips)
-- and eases back to the first pose. The strike goes on at + 1.
-- 滿弓在第 80 幀（拉弦手離頭 0.19 m 停住；先前量錯手看成 48）。mirror: Grok 拍成左手拉弦（右手持弓），遊戲的弓在 hand_l，先左右鏡像再合成放箭（比對影片的原片也跟著翻）。
M.RELEASE={tamako={attack={80,mirror=true}}}
-- Shots whose capture barely recoils (2026-11-16 巡檢：雜賀 aim_attack 只動 6 度，要「明確擊發、有後座力」；量到原片上身俯仰
-- 不到 1 度): scripts/flowhmr_synth_recoil.py kicks the upper body back and the muzzle up by deg at each capture frame.
-- 三段的三發間隔只有 5～6 幀，每發小一點以免疊加過頭。
-- 角度是 npz 的上身後挫量；2026-11-16 render 量到畫面上只剩約三分之一（npz 槍管 15 度、畫面約 5 度），故放大。
-- Straight standing legs under the take's upper body (scripts/flowhmr_synth_stand.py; 阿市 r8 嚴 1).
-- 2026-11-16 live r1: Q 引導與 R 之後的深蹲其實是她在普攻（所有攻擊片都是寬步），攻擊與暴擊也站直。
-- 2026-11-16 阿松（A 轉巡檢，b174 omatsu_r2 的 300、520、1000 格）：所有片段都是兩膝外開的深蹲，連待機也是；
-- 站姿施法照方向卡（Q 單手前推、W 上舉下壓、E 雙手前推、R 胸前合手後展開），手臂沿用原片，受擊與死亡不動。
M.STAND={oichi={stand_chain=true,stand_aurora=true,attack=true,attack_2=true,attack_3=true,critical=true,critical_2=true,critical_3=true},
  omatsu={idle=true,cast=true,attack=true,attack_2=true,attack_3=true,critical=true,critical_2=true,critical_3=true,
    ability_a34_frost_bolt=true,ability_a34_iceberg_strike=true,ability_a34_frost_breath=true,ability_a34_rapid_cooling=true}}
M.RECOIL={saika_magoichi={attack={99,deg=26},attack_3={61,deg=16},aim_attack={66,deg=28},stage_attack={99,deg=26},
  -- 2026-11-18 綠槍重拍 r3：三發的後座在畫面上只有 1～5 度，各疊一次。
  stage_volley={52,74,97,deg=16}}}
-- 同樣的後座，依片名（flowhmr_clip.lua bake 直接疊在 motion 上；B 2026-11-29，巡檢：伊達 GunDashKW 開槍後座小，抄雜賀
-- attack_3 的 16°）。格號是 capture（30 fps npz）的格，retime／first 之前。
M.RECOIL_CLIP={Fh_TakigawaKazumasu_R40AtkA={12,deg=20},Fh_TakigawaKazumasu_R40AtkB={12,deg=20},Fh_TakigawaKazumasu_R40AtkC={12,deg=24},Fh_Nohime_R33AtkA={6,deg=20},Fh_Nohime_R33AtkB={6,deg=20},Fh_Nohime_R33AtkC={6,deg=18},Fh_Nohime_R33CritA={6,deg=30},Fh_Nohime_R33CritB={6,deg=34},Fh_Nohime_R33CritC={6,deg=28},Fh_SaikaMagoichi_R28Volley={2,8,13,deg=16},Fh_SaikaMagoichi_R28StAtk={10,deg=20},Fh_SaikaMagoichi_R28AimCrit={11,deg=44},Fh_SaikaMagoichi_R28AimAtk={10,deg=24},Fh_SaikaMagoichi_R28CritC={11,deg=26},Fh_SaikaMagoichi_R28CritB={11,deg=30},Fh_SaikaMagoichi_R28CritA={15,deg=22},Fh_SaikaMagoichi_R28AtkC={11,deg=24},Fh_SaikaMagoichi_R28AtkB={11,deg=22},Fh_SaikaMagoichi_R28AtkA={12,deg=14},Fh_DateMasamune_GunDashKW={67,deg=16}}

-- A status's own attacks (a slot set: the overlay plays <set>_idle, <set>_attack, <set>_critical, AOmAnimatedUnitActor
-- SelectNativeAnimationSlot). base names the slot whose prompt, timing and facing they follow; motion replaces its blow.
-- 雜賀孫市 Q 狙擊模式 (2026-11-13 巡檢): kneeling long shots instead of his standing ones.
M.EXTRA_SLOTS={
  saika_magoichi={
    {slot='aim_attack',base='attack',start_pose=false,motion='drops onto one knee into a steady kneeling sniper position, braces the long '
      ..'rifle tight against the shoulder with the cheek on the stock, takes a short dead-still aim at the wooden training '
      ..'dummy and fires one precise shot with a sharp, clearly visible recoil that jolts the shoulder and head back and kicks the '
      ..'muzzle up, staying kneeling and aimed after the shot. Never swings the rifle and never touches the dummy'},
    {slot='aim_critical',base='critical',start_pose=false,motion='drops onto one knee into a low kneeling sniper position, braces the long '
      ..'rifle hard against the shoulder, holds a deadly-still aim at the wooden training dummy, then fires a devastating '
      ..'heavy shot whose huge recoil rocks the whole upper body back, staying kneeling'},
    -- 2026-11-15 特效驗收：自動裁切只留了第一秒（還站著），開槍那一下是站姿。first/last 只從跪姿開槍那段取招
    -- （AimAttack 的槍口焰在第 126 幀）；aim_idle 是同一支影片的跪姿瞄準循環（from：沿用它的影片，不另拍）。
    {slot='aim_idle',base='idle',start_pose=false,from='aim_attack',loop={min=30,max=75,blend=8},first=40,last=120},
    -- R 三段 (b01t_stage, 2026-11-16 巡檢 r9：約一半的射擊落在槍直立朝天時): the whole status holds the rifle level.
    -- All three from the attack video's level aim (frames 40-140, the raise ends near 38), no Grok: an idle loop, an
    -- attack that starts and ends level with its recoil at the shot, and the cast's volley with a kick under each of
    -- the three flares of cast_b01_three_stage (0.07 / 0.25 / 0.43 s).
    {slot='stage_idle',base='idle',start_pose=false,from='attack',loop={min=30,max=50,blend=8},first=40,last=95},
    {slot='stage_attack',base='attack',start_pose=false,from='attack'},
    -- 2026-11-18 使用者「開了三槍，但影片裡只有一槍」：自己的綠槍三連射影片（Grok r3），不再借 attack 的影片。
    {slot='stage_volley',base='attack',start_pose=false},
  },
  -- 變身大招 R 期間的片（2026-11-17 巡檢；使用者核准最少版 Grok：每位待機一支、R 期間普攻、暴擊、施法各一支）。
  -- 三位 R 期間都改遠程，原本卻播空手近戰揮砍。待機（R 期間的 *_idle 沿用同一支待機影片）也是其他片的第一幀。
  -- 不碰木頭人：遠程，從原地打向前方遠處的木頭人。
  chosokabe_motochika={
    {slot='demon_idle',base='idle',start_pose=false,from='idle',loop={min=30,max=75,blend=8}},
    {slot='demon_attack',base='attack',motion='stays in place at a distance from the wooden training dummy, draws the right hand '
      ..'back to the shoulder and snaps the open palm straight forward at the dummy, hurling a ball of demon fire from the hand '
      ..'with a sharp whip of the whole arm and the body leaning into the throw, the arm ending fully extended toward the dummy. '
      ..'Never walks to the dummy and never touches it'},
    {slot='demon_critical',base='critical',motion='stays in place at a distance from the wooden training dummy, pulls both hands '
      ..'back together beside the right hip, then drives both palms forward together at the dummy, launching a huge blast of fire '
      ..'with a powerful recoil that pushes the whole body back half a step. Never walks to the dummy and never touches it'},
    {slot='demon_cast',base='cast',motion='plants the feet wide, pulls both fists to the chest, then throws both arms forward '
      ..'with open palms toward the front in one sharp casting gesture, the chest leaning forward'},
  },
  saito_yoshitatsu={
    {slot='dragon_idle',base='idle',start_pose=false,from='idle',loop={min=30,max=75,blend=8}},
    {slot='dragon_attack',base='attack',motion='stays in place at a distance from the wooden training dummy, sweeps both arms '
      ..'back like folded wings, thrusts the head and chest forward and breathes a long stream of fire at the dummy, the mouth wide '
      ..'open and the whole upper body pushing toward the dummy. Never walks to the dummy and never touches it'},
    {slot='dragon_critical',base='critical',motion='stays in place at a distance from the wooden training dummy, rears up tall '
      ..'with both arms spread wide like dragon wings, then lunges the whole upper body forward with a huge roaring breath of fire '
      ..'at the dummy, both arms sweeping forward. Never walks to the dummy and never touches it'},
    {slot='dragon_cast',base='cast',motion='spreads both arms wide like dragon wings and throws the head forward with a short '
      ..'powerful roar toward the front, then pulls the arms in'},
  },
  shibata_katsuie={
    {slot='oni_idle',base='idle',start_pose=false,from='idle',loop={min=30,max=75,blend=8}},
    {slot='oni_attack',base='attack',motion='stays in place at a distance from the wooden training dummy, winds the right arm '
      ..'far back over the shoulder and hurls a heavy stone overhand at the dummy with a huge powerful throw, the body twisting '
      ..'through and the right arm ending pointing at the dummy. Never walks to the dummy and never touches it'},
    {slot='oni_critical',base='critical',motion='stays in place at a distance from the wooden training dummy, lifts a huge '
      ..'heavy boulder high over the head with both hands, then heaves it forward at the dummy with a massive two-handed '
      ..'throw that bends the whole body forward. Never walks to the dummy and never touches it'},
    {slot='oni_cast',base='cast',motion='stomps one foot hard on the floor and pounds the chest with both fists, roaring toward '
      ..'the front with the chest open'},
  },
  -- 阿市 Q 光鍊（3 秒引導）與 R 極光守護 (2026-11-16 巡檢 acceptance-oichi-r8 嚴 1: 兩腳大開的外八深蹲，要站姿施法／祈禱).
  -- Every take of hers starts from the wide fighting stance, so the arms come from the takes and the legs stand
  -- (M.STAND), no Grok: Q holds the cast's one hand forward (frames 30-170) as a loop for the whole channel; R raises
  -- both hands over the head (victory blessing frames 30-135: up from 40, held to 125).
  oichi={
    {slot='stand_chain',base='idle',start_pose=false,from='cast',loop={min=30,max=60,blend=8},first=30,last=170},
    {slot='stand_aurora',base='cast',start_pose=false,from='ability_c17_victory_blessing'},
  },
}
-- 2026-11-16 Grok 重拍：新 AimAttack 第 30 幀已跪好、第一發火光在第 66 幀（舊片的 104–150 只剩開槍後）。
M.EXTRA_WINDOW={oichi={stand_aurora={first=30,last=135}},saika_magoichi={stage_attack={first=40,last=140},stage_volley={first=30,last=140},aim_attack={first=36,last=100},aim_critical={first=100,last=172}}}

-- 2026-11-10 使用者: idle 要有戰鬥感；所有動作從這個 idle 出發，只做前後搖就結束（遊戲 0.2 秒內插回 idle）；普攻、爆擊各三種，
-- 爆擊要很大力很誇張。The idle's stance by grip type; every other clip's video starts from the idle video's first frame.
M.COMBAT_GUARD={
  pole='a deep, wide fighting stance side-on to the front, knees well bent, weight low and forward, the spear held level '
    ..'in both hands at waist height with the tip pointing straight forward at an opponent, eyes fixed ahead',
  axe='a deep, wide fighting stance, knees bent, weight low and forward, the axe held across the body in both hands, the '
    ..'head raised and ready to strike forward',
  blade='a low, wide fighting stance, knees bent, weight forward, the sword held out in front pointing at an opponent, '
    ..'ready to cut',
  bow='a ready archer stance side-on to the front, knees soft, the bow held low in front, ready to draw',
  gun='a ready shooter stance, knees soft, weight forward, the gun held low in front, ready to raise and aim',
  default='a low, wide fighting stance, knees bent, weight forward, fists up and ready',
}
-- 2026-11-10 使用者: 攻擊和爆擊像在表演，要對著木頭人打. The idle's first frame gets a wooden dummy added once
-- (grok_video.lua --edit-image), and every attack and critical starts from that frame and hits it.
M.DUMMY_EDIT='Add one wooden martial arts training dummy standing on the floor directly in front of where the weapon '
  ..'points, about one weapon length away from the person, facing them, so the weapon points straight at its chest. The '
  ..'dummy is a plain thick vertical wooden post on a flat wooden base with a few short wooden arm pegs, clearly a wooden '
  ..'object: no head shape, no face, no clothes. The dummy stands fully inside the frame including its base, and the '
  ..'person stays where they are.'
-- --front-dummy (2026-11-11 巡檢, re-shooting what turning cannot fix): the dummy between the person and the camera, so
-- the blow goes toward the camera and the body squares up to it; the bake's front is then where the blow lands.
M.DUMMY_FRONT_EDIT='Add one wooden martial arts training dummy standing on the floor directly in front of the person, between '
  ..'the person and the camera, about one weapon length away and shifted a little toward the left edge of the frame so the '
  ..'person stays fully visible. The dummy is a plain thick vertical wooden post on a flat wooden base with a few short '
  ..'wooden arm pegs, clearly a wooden object: no head shape, no face, no clothes. The dummy stands fully inside the frame '
  ..'including its base. Keep the person exactly as they are.'
M.FACE_FRONT='The chest and hips face the camera squarely and the blow goes straight toward the camera the whole time: '
  ..'never turns sideways to the camera, never turns the back to the camera, never spins around.'
-- Guns and bows shoot the dummy from where they stand (used instead of DUMMY_TARGET for those grips).
M.DUMMY_SHOT='The wooden training dummy is the target, a few steps away in front: a shot from a distance, the weapon '
  ..'aimed straight at it the whole time. Never walks up to it, never swings, clubs or hits with the weapon, never '
  ..'kicks or punches. The shot is a real, committed one: the aim is steady and the recoil or release is big and clearly '
  ..'visible, the eyes locked on the dummy.'
-- Guns and bows: DUMMY_SHOT already says the shot is real with a visible recoil; the time points are in ENDING.
M.SHOT_ACTION=''
M.DUMMY_TARGET='Every blow is a real, committed strike that actually lands on the wooden training dummy standing in front: '
  ..'the weapon visibly hits the dummy and the dummy shakes from the impact. A real fight against a target, not a '
  ..'demonstration or a kata, the eyes locked on the dummy the whole time.'
M.RUN_CARRY={
  pole='Carry rule while running: the huge spear is carried on the back like a heavy weapon strapped across it: it lies on '
    ..'the right shoulder and diagonally across the back, the right hand gripping the shaft just in front of the shoulder and '
    ..'staying still there, the shaft running back and up behind the head with the tip high behind, its weight pressing the '
    ..'shoulder down and never bouncing loose; the left hand does not touch '
    ..'the spear and the left arm swings freely.',
  axe='Carry rule while running: the axe rests on the right shoulder, the right hand holding the haft; the left arm pumps freely.',
  blade='Carry rule while running: the sword is held low in the right hand, pointing back; the left arm pumps freely.',
}
-- 使用者 2026-11-20「前後搖的時間太長了，你要跟 AI 規定前搖後搖的時間點」「攻擊動作 2 秒是比較剛好」: every action slot
-- (attack, critical, cast, ability; hit too) ends with the time points; idle and move do not use ENDING. Only what the
-- mocap needs is spelled out (fixed camera, whole body and weapon in frame, room around); the move itself is left to the
-- AI (docs/character_pipeline/weapon-groups.md 原片提示詞).
M.ENDING='The clip starts in exactly the combat stance of the first frame. The whole move takes at most 2 seconds: 0 to '
  ..'0.6 seconds the wind-up, 0.6 to 1.2 seconds the strike landing, 1.2 to 2.0 seconds the recovery, then the person '
  ..'stays completely still until the end of the clip. Do not drag out the wind-up or the recovery, and never return to '
  ..'the starting stance. The camera never moves or cuts: the same fixed view as the first frame, the whole body and the '
  ..'whole weapon always inside the frame with clear empty space on every side.'
-- Three basic attacks and three criticals by grip type (criticals: the most violent and exaggerated moves of all).
-- 使用者 2026-11-20「動作要帥、要像真人拼殺，提示詞不要描述得太細」: one short line each, the move itself left to the AI; kept
-- only what earlier shoots needed: NOT a thrust (Honda 2026-11-10 sweeps came out as thrusts), no spinning (使用者
-- 2026-11-10 爆擊 2 不要轉圈), a real shot with recoil (使用者 2026-11-15 雜賀根本沒有開槍).
M.ATTACKS={
  pole={'thrusts the spear at an opponent straight ahead',
    'swings the spear sideways in a wide arc at an opponent, NOT a thrust',
    'chops the spear down from overhead onto an opponent, NOT a thrust'},
  axe={'chops the axe down at an opponent straight ahead',
    'cleaves the axe across the front',
    'smashes the axe down from overhead in front'},
  blade={'cuts the sword down diagonally at an opponent straight ahead',
    'slashes the sword across the front',
    'stabs the sword straight forward'},
  caster={'flings a bolt of magic from the hand at a target straight ahead',
    'hurls a spark of magic at a target straight ahead with a quick throw',
    'casts a burst of magic from both hands at a target straight ahead'},
  gun={'raises the rifle to the shoulder, aims straight ahead and fires with a sharp recoil',
    'aims the rifle straight ahead and fires a fast shot with a hard recoil',
    'steps forward, shoulders the rifle, aims straight ahead and fires a snap shot with a strong recoil'},
  bow={'draws the bow, aims straight ahead and releases',
    'draws and releases fast twice in a row straight ahead',
    'steps forward, draws deep, aims straight ahead and releases'},
  default={'punches hard at an opponent straight ahead',
    'throws a powerful hook',
    'snaps a fast high kick forward'},
}
M.CRITICALS={
  pole={'charges in and drives the spear through an opponent in an all-out thrust',
    'rips the spear up through an opponent from low in a huge rising strike, no spinning',
    'leaps and smashes the spear down onto an opponent in front'},
  axe={'charges in and cleaves the axe through an opponent in an all-out swing',
    'leaps and smashes the axe down into the floor',
    'rips the axe up from the floor in a massive rising strike'},
  blade={'dashes in and cuts through an opponent in an all-out slash',
    'rips the sword up through an opponent in a violent rising cut',
    'leaps and brings the sword down in a tremendous overhead cleave'},
  caster={'hurls a huge blast of magic from the palm at a target straight ahead',
    'blasts a target straight ahead with both palms',
    'throws a heavy bolt of magic at a target straight ahead in a big overhead arc'},
  default={'drives an all-out punch through an opponent',
    'leaps into a flying knee at an opponent',
    'smashes both fists down into the floor'},
}
M.BUILD={
  burly='a tall, broad-shouldered, heavily built',
  stocky='a stocky, powerful',
  athletic='an athletic, well-proportioned',
  slim='a slim, lithe',
  elder='an older but upright, dignified',
  young='a young, energetic',
}

-- The heroes. gender is required for the remake (the hero packages carry no gender field yet); build, weapon and persona
-- refine the prompt. A hero missing weapon falls back to its omfue weapon mesh (MESH_CLASS) and then to 'katana', and
-- `plan` lists every fallback for review. skills: per-ability motion text (English, the Grok prompt); abilities without
-- one get a motion from their capabilities (flowhmr_hero_set.lua skill_motion).
M.HEROES={
  honda_tadakatsu={gender='male',build='burly',weapon='great_spear',
    persona='a fearless veteran samurai general who never took a wound in battle: calm, immovable and overwhelming',
    skills={
      a07_unscathed='plants both feet wide, brings the heavy spear upright in front of the body in an unbreakable guard, '
        ..'braces the whole body as if blows rain on it, holds firm without flinching for a moment',
      a07_red_thunder='whips the heavy spear high overhead with both hands and slams it down into the floor with '
        ..'tremendous force, dropping into a deep low stance at the impact',
      a07_strongest='stamps one foot hard, throws the chest open and roars a huge battle cry with the heavy spear thrust '
        ..'high overhead in both hands, the whole body swelling with power, then whips the spear down into a fierce wide stance',
      a07_rouse='gives a sharp shout, whirls the heavy spear in a fast figure-eight spin in front of the body with both '
        ..'hands, and ends leaning forward, eager for battle',
    },source='mesh weapon_tonbokiri; package A07; persona hand-written'},
  -- 2026-11-10 draft for the whole roster, for the user to review before the full run. source says where each field
  -- comes from: mesh = the omfue weapon model (moba_tripo_hero_visuals.lua weapons), package = the hero package text
  -- (docs/character_pipeline/packages/<hero>), history = the historical figure's usual image (an assumption). review
  -- lists what is a guess; `plan` and `roster` print it.
  akechi_hidemitsu={gender='male',build='athletic',weapon='katana',persona='a phantom swordsman who slips between his own afterimages',
    source='package',review={'weapon: katana assumed'}},
  akechi_mitsuhide={gender='male',build='athletic',weapon='katana',persona='a cool, calculating general wreathed in blood and fire',
    source='package',review={'weapon: katana assumed'}},
  akiyama_nobutomo={gender='male',build='stocky',weapon='cross_spear',persona='the raging bull of the Takeda vanguard',
    source='history',review={'weapon','build'}},
  asai_nagamasa={gender='male',build='athletic',weapon='katana',persona='a noble young lord torn between honour and loyalty',
    source='mesh weapon_katana; history'},
  ashikaga_yoshiaki={gender='male',build='slim',weapon='fan',persona='the scheming last shogun, elegant and petty',
    source='history',review={'weapon','role'}},
  baba_nobufusa={gender='male',build='stocky',weapon='great_spear',persona='a Takeda veteran who fought seventy battles without a wound',
    source='history',review={'weapon'}},
  chacha={gender='female',build='slim',weapon='fan',persona='the proud, imperious lady of Osaka castle',source='history',review={'weapon','role'}},
  -- 2026-11-17 B（變身大招 R 期間的片）：三位的模型與遊戲都沒有武器（Mixamo 空手揮砍），R 期間又改遠程，所以拍空手：
  -- 長宗我部掌心擲鬼火、齋藤火龍吐息、柴田過肩重擲。之後若替他們加武器模型，再改回持武器的 style 重拍。
  chosokabe_motochika={gender='male',build='athletic',weapon='unarmed',weight='medium',persona='the fiery lord of Shikoku who burns like a demon',
    source='mesh (no weapon); history',review={'weapon: melee that turns ranged'}},
  date_masamune={gender='male',build='athletic',weapon='katana',persona='the one-eyed dragon, bold and flamboyant',source='mesh weapon_katana; history',
    -- 2026-11-15 特效驗收：Q、W 的舊片在遊戲裡像雙拳舉起的拳擊架式、刀在身後。Q 拔刀突進（刀在身前斜下），W 刀尖點地再向前
    -- 一揮放火。skill_retime：出手對齊特效（Q 的火約在施放後 0.6 秒沿路出現，W 的爆炸約 0.7 秒、新月早 0.08 秒）。
    skills={
      b04_flame_trail_dash='draws the katana and dashes forward low and fast, the blade held in front of the body angled down with '
        ..'its tip skimming the floor ahead, the body leaning hard into the dash, and keeps the blade low in front the whole way',
      -- 第一版（刀尖點地再上揮）的刀從小指側伸出、舉過頭頂，遊戲的刀固定在拇指側，結果刀在身後、雙拳舉在臉前（2026-11-15 r2）。
      b04_fire_blast='holds the katana in the right hand only, the blade always pointing forward out of the thumb side of the fist, '
        ..'the left hand free: draws the right hand back low beside the hip, then makes one fast, low forward sweeping cut across '
        ..'the front at knee height, the blade tip passing just above the floor, finishing with the right arm extended forward '
        ..'and the blade pointing forward and slightly down',
    },
    skill_retime={b04_flame_trail_dash='1.30:0.20',b04_fire_blast='1.40:0.65'}},
  fuma_kotaro={gender='male',build='burly',weapon='tanto',persona='the towering, feral ninja chief of the Fuma',source='history',review={'weapon'}},
  hachisuka_masakatsu={gender='male',build='stocky',weapon='katana',persona='a rough river-bandit chief turned loyal retainer',source='history',review={'weapon'}},
  hashiba_hideyoshi={gender='male',build='slim',weapon='katana',persona='a quick-witted, cheerful upstart who rose from a peasant',
    source='history',review={'weapon'}},
  hattori_hanzo={gender='male',build='athletic',weapon='tanto',persona='a silent, deadly Iga ninja master',source='history'},
  hirate_masahide={gender='male',build='elder',weapon='katana',persona='a stern, devoted old mentor',source='history',review={'weapon'}},
  honda_masanobu={gender='male',build='elder',weapon='fan',persona='a cunning, soft-spoken strategist',source='history',review={'weapon','role'}},
  honganji_kennyo={gender='male',build='stocky',weapon='staff',persona='a warrior-monk abbot leading fanatic followers',source='history',review={'weapon'}},
  ii_naomasa={gender='male',build='athletic',weapon='great_spear',persona='the red devil, a ferocious young general in crimson',source='history'},
  imagawa_yoshimoto={gender='male',build='stocky',weapon='katana',persona='a refined, aristocratic warlord of the Tokaido',source='history',review={'weapon'}},
  inaba_ittetsu={gender='male',build='stocky',weapon='katana',persona='a stubborn, relentless veteran who never lets go',
    source='package',review={'weapon'}},
  inahime={gender='female',build='athletic',weapon='bow',persona='a dignified, sharp-eyed archer princess',source='mesh weapon_yumi; history'},
  ise_hime={gender='female',build='slim',weapon='fan',persona='a graceful princess',source='history',review={'weapon','role','persona'}},
  ishida_mitsunari={gender='male',build='slim',weapon='fan',persona='a rigid, proud administrator who commands by will alone',
    source='history',review={'weapon'}},
  ishikawa_goemon={gender='male',build='burly',weapon='club',persona='a brash, larger-than-life outlaw thief',source='history',review={'weapon'}},
  ishikawa_kazumasa={gender='male',build='athletic',weapon='katana',persona='a steady Tokugawa retainer',source='history',review={'weapon','persona'}},
  izumo_no_okuni={gender='female',build='slim',weapon='fan',persona='a flamboyant kabuki dancer',source='history'},
  kakizaki_kageie={gender='male',build='burly',weapon='nodachi',persona='the Echigo vanguard, a fearless charging warrior',
    source='package; history',review={'weapon'}},
  kamiizumi_nobutsuna={gender='male',build='elder',weapon='katana',persona='a serene sword saint of the Shinkage school',source='package; history'},
  kashin_koji={gender='male',build='elder',weapon='unarmed',persona='an eerie illusionist sorcerer',source='history'},
  katakura_kagetsuna={gender='male',build='athletic',weapon='katana',persona='a loyal, level-headed right hand of the one-eyed dragon',
    source='history',review={'weapon'}},
  kato_danzo={gender='male',build='slim',weapon='tanto',persona='a flying-shadow ninja trickster',source='history'},
  kato_kiyomasa={gender='male',build='burly',weapon='cross_spear',persona='a towering, tiger-hunting general',source='history'},
  kikuhime={gender='female',build='slim',weapon='naginata',persona='a composed Takeda princess',source='history',review={'weapon','role','persona'}},
  kirigakure_saizo={gender='male',build='slim',weapon='tanto',persona='a ninja who melts into mist',source='history'},
  kobayakawa_takakage={gender='male',build='athletic',weapon='katana',persona='a wise, composed admiral-general',source='history',review={'weapon'}},
  koihime={gender='female',build='slim',weapon='staff',persona='a shrine maiden of the earth',source='package',review={'weapon'}},
  kojima_sadaoki={gender='male',build='burly',weapon='war_axe',persona='demon Kojima, a savage axe-wielding rider',source='mesh weapon_war_axe; package'},
  kosokabe_chikayasu={gender='male',build='athletic',weapon='katana',persona='a capable Chosokabe brother and envoy',source='history',review={'weapon','persona'}},
  kuki_yoshitaka={gender='male',build='stocky',weapon='katana',persona='a bold pirate admiral',source='history',review={'weapon'}},
  kuroda_yoshitaka={gender='male',build='slim',weapon='fan',persona='a genius strategist who burns armies with fire plots',source='package; history'},
  maeda_keiji={gender='male',build='burly',weapon='great_spear',persona='a flamboyant kabuki-mono wielding a thunder spear',
    source='mesh weapon_tonbokiri; package'},
  maeda_toshiie={gender='male',build='athletic',weapon='cross_spear',persona='Mataza of the spear, a proud and hot-blooded general',
    source='mesh weapon_jumonji; history'},
  maeno_nagayasu={gender='male',build='stocky',weapon='katana',persona='a hardy Toyotomi retainer',source='history',review={'weapon','persona'}},
  matsuhime={gender='female',build='slim',weapon='naginata',persona='a gentle but resolute princess',source='history',review={'weapon','role'}},
  matsunaga_hisahide={gender='male',build='elder',weapon='fan',persona='a treacherous schemer who smiles while he betrays',source='history',review={'weapon'}},
  miyamoto_musashi={gender='male',build='athletic',weapon='katana',persona='a wild, peerless duelist of the two-sword style',
    source='package; history',review={'two swords: one katana prop for now'}},
  miyoshi_nagayoshi={gender='male',build='athletic',weapon='katana',persona='a dark commander of vengeful spirits',source='package',review={'weapon'}},
  mochizuki_chiyome={gender='female',build='slim',weapon='tanto',persona='the kunoichi leader of the Takeda',source='history'},
  mogami_yoshihime={gender='female',build='athletic',weapon='naginata',persona='a bold lady who rides to war herself',source='history',review={'weapon'}},
  momochi_sandayu={gender='male',build='elder',weapon='tanto',persona='a mysterious Iga jonin',source='package; history'},
  mori_motonari={gender='male',build='elder',weapon='fan',persona='the master strategist of the west',source='history',review={'weapon','role'}},
  mori_ranmaru={gender='male',build='young',weapon='katana',persona='a beautiful, devoted young page',source='history',review={'weapon'}},
  murakami_yoshikiyo={gender='male',build='burly',weapon='war_axe',persona='a stubborn northern warlord who twice beat the Takeda',
    source='mesh weapon_war_axe; history'},
  naoe_kanetsugu={gender='male',build='athletic',weapon='katana',persona='a righteous retainer who wears the character for love',
    source='history',review={'weapon'}},
  nene={gender='female',build='slim',weapon='tanto',persona='a shadow-moon kunoichi',source='package'},
  niwa_nagahide={gender='male',build='athletic',weapon='katana',persona='a dependable Oda general',source='history',review={'weapon','persona'}},
  nohime={gender='female',build='slim',weapon='dual_pistol',persona="the viper's daughter of Mino, cool and dangerous",source='mesh weapon_flintlock; package'},
  oda_nobunaga={gender='male',build='athletic',weapon='katana',persona='the demon king of the sixth heaven, imperious and terrifying',source='package; history'},
  -- 2026-11-12 巡檢依遊戲現況改為空手施法，待使用者確認 (was naginata, a history guess: in game no weapon mesh, attack Mx_Throw_Short).
  oichi={gender='female',build='slim',weapon='caster',persona='a beautiful, tragic princess who binds foes with chains of light',source='game; history',review={'weapon','role'},
    -- Two-handed casting gestures toward the front, where the effects anchor (2026-11-12 巡檢).
    skills={
      c17_light_chain='sweeps both open hands forward and pulls them apart in a sharp arc, flinging a chain of light at a target straight ahead, then yanks the hands back as if binding it',
      c17_victory_blessing='brings both palms together at the chest, then raises both hands high and opens them wide in a radiant blessing, the face lifted',
      c17_divine_strike='raises the right hand high, then drives it forward and down toward a target straight ahead, calling a strike of light from above',
      c17_aurora_guard='spreads both arms out wide, then sweeps both open hands up and around in a big protective arc in front of the body, holding the pose',
    }},
  okuma_tomohide={gender='male',build='burly',weapon='war_axe',persona='a brawny axe-wielding Echigo warrior',source='mesh weapon_war_axe'},
  -- 2026-11-12 巡檢依遊戲現況改為空手施法，待使用者確認 (was naginata, a history guess: in game no weapon mesh, attack Mx_Throw_Short).
  omatsu={gender='female',build='athletic',weapon='caster',persona='a spirited, steadfast wife of the Maeda who wields ice',source='game; history',review={'weapon','role'},
    -- Two-handed casting gestures toward the front, where the effects anchor (2026-11-12 巡檢).
    skills={
      a34_frost_bolt='draws the right hand back, then thrusts the open palm forward and fires a bolt of frost at a target straight ahead',
      a34_iceberg_strike='raises both hands high above the head, then slams both palms down and forward, bringing a block of ice down on a target straight ahead',
      a34_frost_breath='holds both palms side by side in front of the chest and pushes them forward, pouring a cone of freezing mist straight ahead for a beat',
      a34_rapid_cooling='crosses both forearms in front of the chest, then sweeps both hands down and out to the sides in a sharp arc, a burst of cold around the body',
    }},
  otani_yoshitsugu={gender='male',build='elder',weapon='staff',persona='a veiled, ailing strategist of iron will',source='package; history'},
  otomo_sorin={gender='male',build='stocky',weapon='staff',persona='a Christian lord of Bungo',source='history',review={'weapon','role'}},
  ryuzoji_takanobu={gender='male',build='burly',weapon='katana',persona='the ruthless bear of Hizen',source='history',review={'weapon'}},
  saika_magoichi={gender='male',build='athletic',weapon='matchlock',persona='the cocky leader of the Saika gunners',source='mesh weapon_matchlock; history',
    -- 2026-11-18 綠槍重拍：R 雜賀眾 r2 在 24fps 第 30、140 格各閃一次火光，取段只取中間的下令段。
    skill_window={b01_saika_corps={first=60,last=150}}},
  saito_dosan={gender='male',build='elder',weapon='katana',persona='the viper of Mino, a merchant who seized a province',source='history',review={'weapon'}},
  saito_tomonobu={gender='male',build='athletic',weapon='katana',persona='a loyal Uesugi general',source='history',review={'weapon','persona'}},
  saito_yoshitatsu={gender='male',build='burly',weapon='unarmed',weight='medium',persona='a giant lord of Mino who becomes a fire dragon',source='mesh (no weapon); package',review={'weapon'}},
  sakai_tadatsugu={gender='male',build='stocky',weapon='great_spear',persona='the first of the Tokugawa four heavenly kings, an unbreakable wall',
    source='package; history',review={'weapon'}},
  sakakibara_yasumasa={gender='male',build='athletic',weapon='katana',persona='a fierce, literate Tokugawa heavenly king',source='history',review={'weapon'}},
  sakuma_morimasa={gender='male',build='burly',weapon='nodachi',persona='demon Genba, who trades his own blood for power',source='package',review={'weapon'}},
  sanada_masayuki={gender='male',build='elder',weapon='fan',persona='a crafty tactician who twice beat the Tokugawa',source='history',review={'role'}},
  sanada_yukimura={gender='male',build='athletic',weapon='cross_spear',persona='the crimson hero of Japan',source='mesh weapon_jumonji; history'},
  -- 2026-11-16 方向卡（docs/character_pipeline/vfx-design/sasaki.md「動作與武器」，使用者同意 Grok 重拍）：普攻是橫斬；
  -- 暴擊是燕返（先斬下、立刻反手上撩，刀光成 V）；W 揮刀放飛燕；R 拔刀一閃後收刀。遊戲沒有刀鞘模型，刀一直在右手：
  -- 「拔刀／收刀」是刀垂在左腰外側、刀尖朝後，從那裡一閃，最後回到同一處；刀身一律在身體外側，不穿過腰。
  sasaki_kojiro={gender='male',build='slim',weapon='nodachi',persona='an elegant, deadly swordsman of the swallow cut',source='mesh weapon_katana; package',
    attacks={'cuts the long sword in one fast, perfectly flat horizontal slash from right to left across the front at chest height at an opponent straight ahead, with a step in, the blade level the whole way',
      'whips the long sword back in a fast, flat horizontal backhand slash from left to right across the front at waist height at an opponent straight ahead, the blade level the whole way',
      'steps in deep and sweeps the long sword in one long horizontal slash at full arm extension across the front at an opponent straight ahead, the blade level and the arm straight'},
    criticals={'the swallow return: brings the long sword down in a lightning-fast straight vertical cut onto an opponent straight ahead, then instantly turns the blade over and rips it back up along the same line in a reverse rising cut, down and up in one breath like a swallow turning in flight',
      'dashes forward and cuts down diagonally through an opponent straight ahead, then without stopping flips the blade and slashes back up the other diagonal, the two cuts meeting in a V like a swallow tail, ending with the blade high',
      'cuts through an opponent straight ahead in one devastating all-out flat horizontal slash, then instantly reverses the blade and returns along the same line in a second horizontal slash, the body leaning far into both cuts'},
    skills={
      c22_swallow_nest='sweeps the long sword once in a wide, flat circle all around the body at waist height, then holds it level at the side and stands perfectly still in a calm, coiled guard, as if about to vanish',
      c22_flying_swallow='whips the long sword in one fast, flat diagonal slash from high right to low left at a target straight ahead, flinging a flying cut through the air, the blade ending pointed forward',
      c22_ganryu='raises the long sword upright in front of the face in the right hand, the blade vertical and the left palm along its back, then snaps it down level and points it straight ahead at an opponent',
      c22_dream_mist='a quick-draw: crouches slightly with the right hand holding the long sword low at the left hip, the blade outside the body pointing back behind him, then in one blinding flash cuts it out and across the front in a wide flat horizontal slash, holds the finished cut still for a beat, then brings the blade back down to the left hip pointing back behind him, as if sheathing it',
    }},
  sassa_narimasa={gender='male',build='athletic',weapon='katana',persona='a stubborn Oda general who crossed the mountains in winter',source='history',review={'weapon'}},
  sengoku_hidehisa={gender='male',build='burly',weapon='katana',persona='an unyielding warrior with a burning heart',source='package',review={'weapon'}},
  shibata_katsuie={gender='male',build='burly',weapon='unarmed',weight='medium',persona='demon Shibata, the fiercest Oda general',source='mesh (no weapon); history',review={'weapon'}},
  shima_sakon={gender='male',build='athletic',weapon='katana',persona='demon Sakon, a blazing assassin',source='package; history',review={'weapon'}},
  shimazu_yoshihiro={gender='male',build='burly',weapon='war_axe',persona='the demon Shimazu, a savage southern warrior',source='mesh weapon_war_axe; history'},
  tachibana_dosetsu={gender='male',build='elder',weapon='katana',persona='the thunder god general who cut lightning',source='history'},
  tachibana_ginchiyo={gender='female',build='athletic',weapon='katana',persona='a thunder-wielding warrior princess',source='history',review={'weapon'}},
  tachibana_muneshige={gender='male',build='athletic',weapon='katana',persona='the peerless warrior of the west, crackling with thunder',source='package; history'},
  taigen_sessai={gender='male',build='elder',weapon='staff',persona='a monk strategist of the Imagawa',source='history',review={'weapon'}},
  takeda_katsuyori={gender='male',build='athletic',weapon='great_spear',persona='a brave, impetuous heir of the Takeda',source='history',review={'weapon'}},
  takeda_shingen={gender='male',build='burly',weapon='fan',persona='the tiger of Kai, commanding with his war fan',source='history'},
  takenaka_shigeharu={gender='male',build='slim',weapon='fan',persona='a gentle genius tactician',source='history'},
  takigawa_kazumasu={gender='male',build='athletic',weapon='matchlock',persona='a ninja general, swift in advance and retreat',source='package'},
  tamako={gender='female',build='slim',weapon='short_bow',persona="a serene, devout lady with an archer's poise",source='mesh weapon_hankyu; history'},
  tokugawa_ieyasu={gender='male',build='stocky',weapon='katana',persona='the patient lord of Mikawa who will rule the realm',source='mesh weapon_katana; package'},
  torii_mototada={gender='male',build='stocky',weapon='great_spear',persona='the blood-guard of Fushimi castle who never yields',source='package; history',review={'weapon'}},
  uesugi_kenshin={gender='male',build='athletic',weapon='katana',persona='the dragon of Echigo, a holy war god',source='package; history'},
  ukita_hideie={gender='male',build='young',weapon='fan',persona='a young sorcerer-lord of Bizen',source='package',review={'weapon'}},
  usami_sadamitsu={gender='male',build='elder',weapon='fan',persona='the strategist of Echigo',source='package; history'},
  yagyu_muneyoshi={gender='male',build='elder',weapon='katana',persona='the founder of the Yagyu Shinkage school',source='package; history'},
  yamagata_masakage={gender='male',build='stocky',weapon='katana',persona='the red-armoured Takeda vanguard',source='mesh weapon_katana; history'},
  yamamoto_kansuke={gender='male',build='elder',weapon='staff',persona='a one-eyed, limping master strategist',source='history',review={'weapon'}},
  zuiryuin_nisshu={gender='female',build='elder',weapon='staff',persona='a devout, sorrowful nun',source='history',review={'weapon','role'}},
}
-- Every other playable hero is male (the roster's historical figures); minions and jungle creeps are not remade here.
M.DEFAULT_GENDER='male'
M.NOT_HEROES={minion_archer=true,minion_ashigaru=true,minion_siege=true,jungle_kappa=true,jungle_oni=true,jungle_tengu=true}

-- The held weapon's whole pose fitted to the video with its own mesh (scripts/flowhmr_weapon6d.py, weapon-in-mocap.md 2.7;
-- 巡檢 2026-11-30 代使用者決定: 伊達 only, every other hero keeps flowhmr_prop_track.py's line). By clip-name prefix; a
-- track (<clip> or <clip>#<hand>) goes through it where flowhmr_prop_colors.json paints that key, else keeps the line.
-- Per kind (flowhmr_clip.lua prop_aim): mesh = the drawn mesh under omfue/SourceArt/Structures/TripoStaticV1; scale = the
-- size the video shows (the gun's section 0.14 measured on the video, not the game's 0.17); grip in mesh units; attach =
-- the game's attachment rotation (P,Y,R) for the edge choice; args = the trial's standard weights (2026-11-30), the tip
-- constraint and the depth-mirrored candidate on for both. Under it the per-clip line fixes (FACE_FROM_HAND, AIM_UPRIGHT,
-- GUN_FOLLOW_ARM, GUN_DEPTH_GAME_ARM) stay listed and take no effect. OM_WEAPON6D=0 runs the line for a comparison.
-- keep_line: keys (one weapon of one clip) that keep the line track although listed (B 2026-11-30 formal, 巡檢 and
-- katana2h: per clip and per weapon the better side; the mesh fit was worse or not better, or the blade's bend on the
-- picture and the arm disagree, weapon-in-mocap.md 2.7). New clips not listed take the mesh fit.
-- drive: the fit turns the game's weapon (巡檢 2026-11-30, weapon-in-mocap.md 2.7 第十二段: on with the game's grip turned,
-- moba_tripo_hero_visuals.lua grip_turn; 第五段 had it off, the gap was the grip). drive_kinds: the kinds it turns (the blade;
-- the pistols keep the line, their fit stays for the checker). release {knee, cap} (off since 2026-12-01: WRIST_LIMIT
-- keeps the wrist straight and the blade's direction; release turned the blade): flowhmr_ue_retarget.py weapon6d_release. camera: by clip, the camera fitted to the gloves and
-- the feet (target/flowhmr/land/b-placeholder/w6d/p4 cam_root.py) the fit sees the video through; the line keeps its own.
-- A clip whose fit with it failed (GunDashKW: IoU 0.02) keeps the line, as does AttackKW2 (its first key's forearm 127 degrees
-- off with the fit against 69 on the line; the line with the grip turned 62, 巡檢's rule: not worse than the delivered).
M.WEAPON6D={Fh_DateMasamune_={rest_height=0.7965,drive=true,drive_kinds={blade=true},
  keep_line={['Fh_DateMasamune_IdleK2']=true,['Fh_DateMasamune_Idle6KW2']=true,['Fh_DateMasamune_Attack3KW5']=true,
    ['Fh_DateMasamune_DashKW2']=true,['Fh_DateMasamune_DeathKW']=true,['Fh_DateMasamune_GunDashKW']=true,['Fh_DateMasamune_AttackKW2']=true,
    ['Fh_DateMasamune_AttackKW2#l']=true,['Fh_DateMasamune_Critical2KW#l']=true,['Fh_DateMasamune_CriticalKW3#l']=true,
    ['Fh_DateMasamune_GunCritical2GF#l']=true,['Fh_DateMasamune_GunDashKW#l']=true,['Fh_DateMasamune_DashKW2#l']=true,
    ['Fh_DateMasamune_GunFireBlastG5FT#l']=true},
  camera={
    Fh_DateMasamune_Attack2KW5={0.0225,0.1248,0.1357,1.2748,-3.7104},
    Fh_DateMasamune_CastKW3={0.0312,0.1156,0.1671,1.2499,-3.7486},
    Fh_DateMasamune_Critical3A={-0.3123,0.2657,-0.5787,1.6931,-3.4023},
    Fh_DateMasamune_CriticalKW3={0.005,0.1198,0.0998,1.2958,-3.7869},
    Fh_DateMasamune_GunRunKW2={-0.0243,0.0276,-0.2,1.2402,-7.1119},
    Fh_DateMasamune_Idle10K={0.0633,0.0755,0.2811,1.1116,-3.7768},
    Fh_DateMasamune_RunKW={0.1155,0.1168,0.7636,1.6849,-5.8889},
    Fh_DateMasamune_IdleKY={0.0417,0.1044,0.2064,1.2282,-3.808},
    Fh_DateMasamune_Critical3KY={-0.0148,0.1372,-0.0163,1.3712,-3.6883},
    Fh_DateMasamune_Idle6KY={0.0353,0.1134,0.1808,1.2569,-3.78},
    Fh_DateMasamune_Attack3KY={-0.0818,0.1174,-0.2349,1.2646,-3.6149},
    Fh_DateMasamune_AttackKY={-0.0029,0.1217,0.0189,1.2706,-3.589},
    Fh_DateMasamune_CriticalKY={0.0156,0.1309,0.1026,1.3207,-3.6364},
    Fh_DateMasamune_AttackKY14={0.0214,0.1022,0.1353,1.2341,-3.8036},
    Fh_DateMasamune_CriticalKY14={-0.0026,0.0772,0.0664,1.1648,-3.9867},
    Fh_DateMasamune_Critical3KY2={-0.0568,0.1323,-0.1284,1.3256,-3.5461},
    Fh_DateMasamune_DashKY={0.0727,0.0943,0.3304,1.1907,-3.6375},
    Fh_DateMasamune_DeathKY={0.0281,0.052,0.3277,1.0615,-3.8488}},
  blade={mesh='weapon_katana_date_masamune',scale='0.46,0.414,0.386',grip='-27,0,6',attach='49.3822,-65.4865,21.5532',
    args={'--fit-xmin=-20','--grip-w','0.03','--glove','170,8','--tip-w','1'}},
  gun={mesh='weapon_flintlock',scale='0.234,0.14,0.14',grip='-32,0,20',attach='0,-90,180',
    args={'--cover-far','0.3','--grip-w','2','--tip-w','1'}}}}
-- The line track kept on clip frames of a mesh-fitted weapon (flowhmr_clip.lua weapon6d_line_spans; B 2026-11-30, katana2h's eye,
-- 巡檢, weapon-in-mocap.md 2.7 第十二段): key -> {spans={{first,last},...} clip frames from 0, sigma=seam in clip frames}.
-- Critical3KY 17-28: the fit
-- stood the blade up where the video lays it flat over the head, and its own 21-22 turned 90 degrees a frame against the line.
M.WEAPON6D_LINE_SPANS={['Fh_DateMasamune_Critical3KY']={spans={{17,28}},sigma=0.8}}

return M
