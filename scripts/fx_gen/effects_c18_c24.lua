-- C18-C24's own effects: 小早川隆景, 松姬, 長宗我部元親, 宮本武藏, 佐佐木小次郎, 加藤清正, 柳生宗嚴
-- (docs/character_pipeline/packages/<hero>/v3.lua). Shapes from kit.lua (hero centimetres; K.radius turns game units
-- into them). Cues already dedicated elsewhere are left as they are: 小早川's ride and aura (registry batch 4),
-- 武藏's c21t_flash. Slows and poisons with a shared look keep it unless noted. A `to` cue is drawn at its source.
local K = require("fx_gen.kit")

return function(E)
  -- 7.6 (2026-11-17): the hero's own look for the kit's 7.6 layers (kit.lua K.v76_*): floor multiply, lingering motes, smoke.
  local V_C18 = { ground = { 0.62, 0.5, 0.78 }, ember = "gen_star", ember_k = 1.3, smoke = { 0.22, 0.12, 0.34 } }  -- 隆景: violet floor, moon motes
  local V_C19 = { ground = { 0.78, 0.55, 0.62 }, ember = "gen_star", ember_k = 1.3, smoke = { 0.3, 0.12, 0.2 } }  -- 松姬: rose floor, petal stars
  local V_C20 = { ground = { 0.62, 0.46, 0.34 }, smoke = { 0.16, 0.07, 0.04 } }  -- 元親: oni-fire scorched floor, dark smoke
  local V_C21 = { ground = { 0.72, 0.7, 0.68 }, ember = "gen_shape_shard", ember_k = 1.1, smoke = { 0.22, 0.24, 0.28 } }  -- 武藏: steel-grey floor, steel chips
  local V_C23 = { ground = { 0.55, 0.3, 0.3 }, ember_k = 1.3, smoke = { 0.2, 0.04, 0.05 } }  -- 加藤: blood-dark floor
  local V_C24 = { ground = { 0.55, 0.75, 0.66 }, ember = "gen_star", ember_k = 1.2, smoke = { 0.12, 0.26, 0.2 } }  -- 柳生: jade floor
  -- ---------------------------------------------------------------------------------------------------------------
  -- C18 小早川隆景: the strategist's violet.
  local SCHEME = { 1.9, 0.9, 2.8 }
  local T_SCHEME = { 0.63, 0.3, 0.93 }
  -- `c18w_hold_glow` (Q the one-horse trap: rooted, silenced, disarmed, 0.2 s). Lean: a violet sigil ring at its feet.
  E.c18w_hold = function(L) return K.status(L, { name = "NS_gen_c18w_hold", comment = "C18 Q held: sigil over it; loops, lean. No ring (vfx shape inventory 2026-11-12).", tint = T_SCHEME, col = SCHEME, over = { mat = "gen_sigil", size = 80, z = 200, spin = true } }) end
  -- `c18e_blade_glow` (W twin chariots, at him as he winds up). A violet blade glint and flash; 0.4 s.
  E.c18e_glint = function(L) return K.burst(L, { v76 = V_C18, name = "NS_gen_c18e_glint", comment = "C18 W wind-up: violet blade glint, flash, 0.4 s; lean.", tint = T_SCHEME, col = SCHEME,
    star = { mat = "gen_star", size = 120, spin = true }, flash = 120, dur = 0.5 }) end
  -- `c18t_moonfall` (R four cannons, each foe struck). A violet-white moon falling: column, flash, ring, crack; 0.6 s.
  E.c18t_moonfall = function(L) return K.burst(L, { v76 = K.v(V_C18, { ult = true, no_ground = true }), name = "NS_gen_c18t_moonfall", comment = "C18 R moonfall: violet column, flash, crack, 0.6 s. No ring (vfx shape inventory 2026-11-12).", tint = T_SCHEME,
    col = SCHEME, column = { w = 110, h = 420, life = 0.3 }, flash = 200, crack = 220 }) end

  -- ---------------------------------------------------------------------------------------------------------------
  -- C19 松姬: charm rose for the gaze, poison green for the dart, guard gold for the untouchable aura.
  local ROSE = { 2.8, 1.0, 1.8 }
  local VENOM = { 1.0, 2.6, 0.7 }
  local GUARD = { 2.8, 2.2, 1.0 }
  local T_ROSE, T_VENOM, T_GUARD = { 0.93, 0.33, 0.6 }, { 0.33, 0.87, 0.23 }, { 1.0, 0.75, 0.33 }
  -- `c19w_mana_mark` (Q charming gaze on the foe for its keep time). A rose star over its head and a few rose drops falling; plays 3 s.
  E.c19w_mark = function(L) return K.status(L, { v76 = V_C19, name = "NS_gen_c19w_mark", comment = "C19 Q charming gaze: rose star over its head, rose drops falling; loops. No ring or round sigil.", tint = T_ROSE, col = ROSE,
    over = { mat = "gen_star", size = 130, z = 230, spin = true, k = 1.7 }, drops = 3 }) end
  -- `c19r_dart` (E paralysing dart in flight). Lean: a venom-green glint and a short trail; loops.
  E.c19r_dart = function(L) return K.flight(L, { v76 = V_C19, name = "NS_gen_c19r_dart", comment = "C19 E poison dart: venom-green glint, short trail; loops, lean.", tint = T_VENOM, col = VENOM,
    head = { mat = "gen_star", size = 60, spin = true }, trail = { n = 10, size = { 4, 12 } } }) end
  -- `c19r_poison_fx` (E paralysing poison, 2 s). Lean: green drips and a ring.
  E.c19r_poison = function(L) return K.status(L, { v76 = V_C19, name = "NS_gen_c19r_poison", comment = "C19 E paralysing poison: drips; loops, lean. No ring (vfx shape inventory 2026-11-12).", tint = T_VENOM, col = VENOM, drips = { n = 11, col = { 0.30, 0.40, 0.02 } }, bubbles = { col = { 0.34, 0.46, 0.03 }, hi = { 1.25, 1.45, 0.12 } }, foot = { size = 170 } }) end
  -- `c19d_teleport_start` / `c19d_teleport_end` (D surprise attack: she vanishes and lands). Rose petals and a flash.
  E.c19d_blink = function(L) return K.burst(L, { v76 = V_C19, name = "NS_gen_c19d_blink", comment = "C19 D surprise attack: rose flash, petals, 0.5 s. No ring (vfx shape inventory 2026-11-12).", tint = T_ROSE, col = ROSE,
    flash = 240, flash_k = 1.1, sparks = { n = 20, ring = 40, speed = { 80, 200 }, up = 200, mat = "gen_star", size = { 12, 24 }, k = 1.6 } }) end
  -- `c19t_aura_fx` (R untouchable, 11-17 s, pushes within 300). A gold shell and a ring at the 300 edge; loops.
  E.c19t_guard = function(L) return K.status(L, { v76 = K.v(V_C19, { ult = true, rays = 260 }), name = "NS_gen_c19t_guard", comment = "C19 R untouchable: gold shell, edge ring at 300; loops.", tint = T_GUARD, col = GUARD,
    shell = 230, shell_k = 1.5, edge = 300, edge_k = 1.4 }) end

  -- ---------------------------------------------------------------------------------------------------------------
  -- C20 長宗我部元親: oni fire crimson-orange.
  local ONI = { 2.8, 0.7, 0.25 }
  local T_ONI = { 1.0, 0.25, 0.08 }
  -- `c20w_flame_fx` (Q flame guard on him, 20 s). Flames round him; loops.
  E.c20w_guard = function(L) return K.status(L, { v76 = V_C20, name = "NS_gen_c20w_guard", comment = "C20 Q flame guard: flames round him, loops. No ring (vfx shape inventory 2026-11-12).", tint = T_ONI, col = ONI,
    flames = 8}) end
  -- `c20w_burst` (Q the guard bursts, radius 300). Flash, ring to the 300 edge, flames; 0.6 s.
  E.c20w_burst = function(L) return K.burst(L, { v76 = V_C20, name = "NS_gen_c20w_burst", comment = "C20 Q flame burst: flash, ring to the 300 edge, 10 flames, 0.6 s.", tint = T_ONI, col = ONI,
    flash = 200, ring = K.radius(300) * 2, flames = 10, flame_r = 80 }) end
  -- `c20r_ring` (E flame dance at him, radius 550). A ring of fire to the 550 edge and flames thrown up; 0.8 s.
  E.c20r_ring = function(L) return K.burst(L, { v76 = V_C20, name = "NS_gen_c20r_ring", comment = "C20 E flame dance: flash, ring to the 550 edge, 14 flames, 0.8 s.", tint = T_ONI, col = ONI,
    flash = 220, ring = K.radius(550) * 2, flames = 14, flame_r = 160, dur = 1.0 }) end
  -- k3 (acceptance-k76-k2 輕 2): R's floor a burn with a broken edge, deep (0.42) and held, dark-orange cinders on it.
  -- `c20t_transform` (R the oni child awakes) and `c20t_metamorphosis` (R the form, 30 s).
  -- batch105 輕 (acceptance): R's burn and Q's floor were untextured dark discs; R's burn is burnt cracks now, Q draws none.
  -- batch107 (acceptance batch106 輕: the glowing cracks went near white on a bright floor): they are the burnt cracks
  -- glowing deep orange (≤ 1.8) over the same cracks multiplied dark. batch108 (patrol: still pale pink on the river):
  -- the glow is crack_core, opaque narrow lines (halo cut), so it is orange on any floor; colour 4.0 x 0.45 = 1.8.
  -- batch111 (acceptance batch108/109 輕: yellowish, not red-hot; pale peach-white as it faded): redder (4.0, 0.6, 0.06),
  -- and it cools to a dark red instead of fading (K.burn_color). batch111 b2 (self-check: fresh cracks still orange-yellow
  -- under exposure, the last frames grey on the river): darker, redder (2.9, 0.27, 0.027) x 0.45, max 1.3, and the
  -- dark lines under it outlive the glow (kit NE_VBurnShade).
  -- batch112 (acceptance batch111 輕: no glow in the middle at 955-960; 962 grey-violet): a hot core inside the cracks
  -- (kit NE_VBurnCore, gen_crack_core_hot), and the dark lines under it stay near opaque while the glow fades.
  E.c20t_transform = function(L) return K.burst(L, { v76 = K.v(V_C20, { ult = true, scorch = true, ground = { 0.42, 0.3, 0.2 }, cinder = { 2.4, 0.8, 0.2 }, ground_mat = "gen_dark_quake", burn_mat = "gen_crack_core", burn_col = { 2.9, 0.27, 0.027 }, burn_core = "gen_crack_core_hot" }), name = "NS_gen_c20t_transform", comment = "C20 R transform: fire column, flash, ring 50 -> 320 cm, flames, 0.8 s.", tint = T_ONI,
    col = ONI, column = { w = 150, h = 460, mat = "gen_proc_spirit_flare", life = 0.45 }, flash = 220, ring = 320, flames = 10, dur = 1.0 }) end
  E.c20t_oni = function(L) return K.status(L, { v76 = K.v(V_C20, { ult = true, rays = 260 }), name = "NS_gen_c20t_oni", comment = "C20 R oni form: flames round him, fire halo, embers; loops. No ring (vfx shape inventory 2026-11-12).", tint = T_ONI, col = ONI,
    flames = 10, flame_k = 1.2, motes = { n = 5, up = 160 } }) end

  -- ---------------------------------------------------------------------------------------------------------------
  -- C21 宮本武藏: steel white with a blade-storm silver.
  local STEEL = { 2.4, 2.6, 2.9 }
  local STEEL_BLUE = { 0.35, 0.8, 1.8 }  -- k4: under ~1.8 so the HDR keeps it blue (k3's 3.0 clipped to white)
  local STEEL_HUE = { 0.7, 1.1, 1.8 }  -- k5: his W and R drawn in a steel blue the HDR keeps (STEEL 2.4-2.9 read as a plain white star)  -- k3: his accent for the 7.6 rays and light (his steel white read as a plain white cross)
  local T_STEEL = { 0.8, 0.87, 0.97 }
  -- `c21w_blade_fury_fx` (Q crescent-moon storm on him, 2 s, radius 335). Crescents circling, a ring at the 335 edge.
  E.c21w_storm = function(L) return K.status(L, { v76 = K.v(V_C21, { no_ground = true }), name = "NS_gen_c21w_storm", comment = "C21 Q blade storm: 3 crescents circling, loops. No ring (vfx shape inventory 2026-11-12).", tint = T_STEEL, col = STEEL,
    orbit = { n = 3, r = 110, z = 90, size = 120, mat = "gen_crescent", speed = 9 }}) end
  -- `c21e_prison_start` (W chained steel begins on the foe) and `c21e_flash` (each blow). Steel cuts.
  E.c21e_start = function(L) return K.burst(L, { v76 = K.v(V_C21, { ray_col = STEEL_BLUE, ray_k = 1.0 }), name = "NS_gen_c21e_start", comment = "C21 W steel prison: steel crossed cut, flash, steel shards, 0.5 s. No ring (vfx shape inventory 2026-11-12).", tint = T_STEEL, col = STEEL_HUE,
    star = { mat = "gen_cut_cross", size = 150, k = 0.7 }, flash = 160, sparks = { n = 10, ring = 20, speed = { 250, 450 }, size = { 8, 30 } } }) end
  E.c21e_flash = function(L) return K.burst(L, { v76 = K.v(V_C21, { ray_col = STEEL_BLUE, ray_k = 1.0 }), name = "NS_gen_c21e_flash", comment = "C21 W each blow: steel crossed cut, 0.35 s; lean.", tint = T_STEEL, col = STEEL_HUE,
    star = { mat = "gen_cut_cross", size = 110, k = 0.7 }, dur = 0.5 }) end

  -- k4 (batch74: 13 cuts' burns stacked to a black blot): the ground of each cut held only 0.5 s, so at most 2-3 overlap.
  -- `c21t_flash` (R 飛翔烈震斬: he leaps onto a foe and cuts, up to 13 times in turn). His own ult hit (was the shared
  -- NS_gen_holy_strike, 2026-11-17 patrol): the leap coming down (a steel streak falling, the wind-up), a steel-blue
  -- crossed cut with a white-hot core and rays (the peak), the ground cracked and scorched grey with a broken edge,
  -- steel chips flung, a short steel-blue light, smoke and chips lingering (the residue). 0.9 s each.
  E.c21t_quake = function(L) return K.burst(L, { v76 = K.v(V_C21, { ult = true, ground_mat = "gen_dark_quake", scorch = true, scorch_alpha = 0.5, ground_life = 0.5, ground = { 0.68, 0.68, 0.7 }, cinder = { 0.5, 1.0, 2.0 }, ray_col = STEEL_BLUE, ray_k = 1.0, rays = 300 }),
    name = "NS_gen_c21t_quake", comment = "C21 R soaring quake slash, each cut: falling steel streak, steel-blue crossed cut, crack, chips, 7.6 peak/ground/residue; 0.9 s (redesign 2026-11-17).", tint = T_STEEL, col = STEEL_HUE,
    column = { w = 46, h = 340, mat = "gen_shape_streak", life = 0.14, k = 0.8 }, star = { mat = "gen_cut_cross", size = 170, k = 0.7, spin = true }, crack = 280, crack_col = STEEL_BLUE, crack_k = 0.5, crack_life = 0.5,
    sparks = { n = 14, ring = 20, speed = { 300, 560 }, up = 120, size = { 6, 26 } }, dur = 1.2 }) end

  -- `c21r_slam_gesture` (被動 二天一流's critical, on 武藏) and `c21r_crit_sound` (the same critical, at the foe). batch114:
  -- neither had an effect; the gesture drew the white placeholder disc over his head on every critical. A passive
  -- trigger outside his R, so lean (7.5 third review: a short cut and a small hit; method 4: strength <= 2): on him a
  -- dark under-glow and two thin steel-blue streaks crossing (his two swords) with a glint, 0.25 s; at the foe a small
  -- steel-blue crossed cut, chips and a dark under-glow, 0.3 s. Steel blue under 1.8 (c21 is in hdr_check.CAPPED).
  local function f4(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  -- batch115 (b114 acceptance 輕: the critical read as a flat pale-blue star, not two swords crossing): two thin
  -- saturated steel-blue cut lines crossed at +-35 deg on the screen, a small white core where they meet; no star.
  local function twin_cross(L, fade, z, len, w)
    local e = {}
    for i, rot in ipairs({ 35, -35 }) do
      e[i] = L.emitter({ name = "NE_Cut" .. i, comment = ("Steel-blue cut line %d x %d cm at %d deg, 0.16 s."):format(len, w, rot), material = "gen_shape_streak", life = 0.16,
        count = 1, camera = 45, spawn = { L.pos(0, 0, z), ("float Particles.SpriteRotation = %d.0;"):format(rot) },
        update = { L.size(("lerp(%s, %s, Particles.NormalizedAge)"):format(len * 0.7, len), w), L.color(f4(STEEL_BLUE, 0.95, fade)) } })
    end
    e[3] = L.glow({ name = "NE_Core", comment = "White core 22 cm where the cuts cross, 0.07 s.", material = "gen_alice_glow", life = 0.07, z = z, camera = 50, from = 22, to = 16,
      color = ("float4(1.5, 1.6, 1.75, %s)"):format(fade) })
    return e
  end
  E.c21r_twin = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c21r_twin",
      comment = "C21 passive critical, on him: dark under-glow, two steel-blue cut lines crossed, white core, chips; 0.25 s, lean.",
      props = { "Color Tint = (0.8, 0.87, 0.97, 1.0)" },
      dur = 0.4,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark under-glow 90 cm, 0.2 s.", material = "gen_alice_dark", life = 0.2, z = 100, camera = 30, sort = -1, from = 85, to = 95,
          color = ("float4(0.02, 0.04, 0.08, 0.4 * %s)"):format(fade) }),
        L.sparks({ name = "NE_Chips", comment = "5 steel chips.", count = 5, z = 105, radius = 10, speed = { 150, 300 }, up = 40, drag = 3.0, life = { 0.12, 0.22 }, size = { 3, 14 },
          color = f4(STEEL_HUE, 0.8, fade), camera = 45 }),
        table.unpack(twin_cross(L, fade, 105, 120, 10)),
      },
    })
  end
  E.c21r_crit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c21r_crit",
      comment = "C21 passive critical, at the foe: dark under-glow, two steel-blue cut lines crossed, white core, chips; 0.3 s, lean.",
      props = { "Color Tint = (0.8, 0.87, 0.97, 1.0)" },
      dur = 0.45,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark under-glow 110 cm, 0.25 s.", material = "gen_alice_dark", life = 0.25, z = 100, camera = 30, sort = -1, from = 100, to = 115,
          color = ("float4(0.02, 0.04, 0.08, 0.45 * %s)"):format(fade) }),
        L.sparks({ name = "NE_Chips", comment = "8 steel chips.", count = 8, z = 100, radius = 12, speed = { 220, 420 }, up = 60, drag = 3.0, life = { 0.15, 0.28 }, size = { 4, 18 },
          color = f4(STEEL_HUE, 0.85, fade), camera = 45 }),
        table.unpack(twin_cross(L, fade, 100, 150, 12)),
      },
    })
  end

  -- C22 佐佐木小次郎: redesigned 2026-11-16, effects_sasaki.lua.

  -- ---------------------------------------------------------------------------------------------------------------
  -- C23 加藤清正: tainted blood crimson.
  local BLOOD = { 2.6, 0.25, 0.3 }
  local T_BLOOD = { 0.87, 0.08, 0.1 }
  -- `c23w_red_aura` (Q tainted rage on him, 5 s). Crimson flames and a ring; loops.
  E.c23w_rage = function(L) return K.status(L, { v76 = V_C23, name = "NS_gen_c23w_rage", comment = "C23 Q tainted rage: crimson flames round him, ring; loops.", tint = T_BLOOD, col = BLOOD,
    flames = 14, flame_k = 1.6, ring = 150, ring_k = 1.4, motes = { n = 6, up = 120 } }) end
  -- `c23w_blood_burst` (Q each foe within 400) and `c23e_wall_hit_blood` (the wall's blows). Lean: a blood spray.
  E.c23w_burst = function(L) return K.burst(L, { v76 = V_C23, name = "NS_gen_c23w_burst", comment = "C23 blood burst: crimson cut, 6 drops, 0.35 s; lean.", tint = T_BLOOD, col = BLOOD,
    star = { mat = "gen_cut_cross", size = 110 }, sparks = { n = 6, speed = { 120, 240 } }, dur = 0.5 }) end
  -- `c23e_wall_hit_blood` (the wall's blows; 2026-11-17): cued at the wall segment that struck (at = self, to = the
  -- struck foe), since one cue at the same unit in the same tick reads as one (team_projector project_cue) and the wall's
  -- segments strike together. The blood is drawn on the foe, at User.To, never on the wall: the same crimson cut and drops
  -- as c23w_burst, placed in the world at the far end.
  E.c23e_wall_blood = function(L)
    local F = require("fx_gen.forms")
    local at = "Position Particles.Position = hlsl { Engine.Owner.Position + (User.To - Engine.Owner.Position) + float3(0.0, 0.0, 100.0) * User.Scale };"
    local col = ("float4(%s, %s, %s, %s)"):format(BLOOD[1] * 1.2, BLOOD[2] * 1.2, BLOOD[3] * 1.2, L.FADE)
    return L.system({
      name = "NS_gen_c23e_wall_blood",
      comment = "C23 E wall blow on a foe (2026-11-17): crimson cut 110 cm and 6 drops on the struck foe (User.To), 0.35 s; lean.",
      props = { "Color Tint = (0.87, 0.08, 0.1, 1.0)", F.TRACER_PROPS[1], F.TRACER_PROPS[2] },
      dur = 0.6,
      bounds = "box(-400000.0, -400000.0, -20000.0, 400000.0, 400000.0, 40000.0)",
      emitters = {
        L.emitter({ name = "NE_Star", comment = "Crimson cut 80 -> 110 cm on the foe.", material = "gen_cut_cross", life = 0.25, count = 1, dur = 0.6, world = true, camera = 40,
          spawn = { at, "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(80.0, 110.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(col) } }),
        L.emitter({ name = "NE_Sparks", comment = "6 blood drops thrown out from the foe and falling.", material = "gen_shape_streak", life = { 0.25, 0.4 }, count = 6, dur = 0.6, world = true, face = "velocity", camera = 35,
          spawn = { at, "Vector Particles.Velocity = hlsl { float3(cos(Particles.MaterialRandom * 40.0), sin(Particles.MaterialRandom * 40.0), 0.3) * lerp(120.0, 240.0, frac(Particles.MaterialRandom * 7.1)) * User.Scale };" },
          update = { "Drag(UseLinearDrag = true, Drag = 2.0, IgnoreMass = true);", "GravityForce(Gravity = (0.0, 0.0, -600.0));", F.SOLVE,
            ("Vector2 Particles.SpriteSize = hlsl { float2(5.0, 16.0) * %s };"):format(L.S), L.color(col) } }),
      },
    })
  end

  -- ---------------------------------------------------------------------------------------------------------------
  -- C24 柳生宗嚴: Shinkage jade with a chill blue.
  local JADE = { 1.0, 2.6, 1.8 }
  local CHILL = { 1.4, 2.2, 3.0 }
  local T_JADE, T_CHILL = { 0.33, 0.87, 0.6 }, { 0.47, 0.73, 1.0 }
  -- `c24w_slash` (Q divine seizure on the target), `c24e_hit` (W floating boat, each foe), `c24r_slash` (E whole sword,
  -- each foe). Jade crossed cuts.
  -- (batch 169) ALICE's NS_WG_Slash_Hitmark: crossed cut lines shooting out over a dark line each, a flare line, dots.
  E.c24w_slash = function(L) return K.aslash(L, { v76 = V_C24, name = "NS_gen_c24w_slash", comment = "C24 Q divine seizure (ALICE Slash_Hitmark): two crossed jade cuts, dark under, flare lines, dots; 0.6 s.",
    tint = T_JADE, col = { 0.3, 3.0, 1.2 }, len = 300, rots = { 35, -40 } }) end
  E.c24_hit = function(L) return K.aslash(L, { v76 = V_C24, name = "NS_gen_c24_hit", comment = "C24 blow on a foe (ALICE Slash_Hitmark): one jade cut, dark under, flare line, dots; 0.6 s.",
    tint = T_JADE, col = { 0.3, 3.0, 1.2 }, len = 220 }) end
  -- `c24e_chill_glow` (W floating boat haste, 8 s). Lean: a chill-blue ring and motes.
  E.c24e_chill = function(L) return K.abuff(L, { v76 = V_C24, name = "NS_gen_c24e_chill", comment = "C24 W floating boat haste (ALICE SmokeBuff_L): chill glow under, smoke, chevrons rising, flares; loops.",
    tint = T_CHILL, col = { 0.4, 1.4, 4.0 }, symbol = "gen_alice_chevrons" }) end
  -- `c24t_hint` (T the last life marked on the target) and `c24t_burst` (it strikes).
  E.c24t_hint = function(L) return K.burst(L, { name = "NS_gen_c24t_hint", comment = "C24 T mark: jade sigil, 0.6 s; lean.", tint = T_JADE, col = JADE,
    star = { mat = "gen_sigil", size = 160, spin = true }, dur = 0.8 }) end
  E.c24t_burst = function(L) return K.burst(L, { v76 = K.v(V_C24, { ult = true, no_ground = true }), name = "NS_gen_c24t_burst", comment = "C24 T last life: jade column, crossed cuts, flash, 0.7 s. No ring (vfx shape inventory 2026-11-12).", tint = T_JADE,
    col = JADE, column = { w = 100, h = 420, life = 0.3 }, star = { mat = "gen_cut_cross", size = 240 }, flash = 220, dur = 0.9 }) end
  -- batch115 (2026-11-20): placeholder fixes (scripts/cue_placeholder_scan.lua).
  -- `c23t_swap_gesture` (T life swap, on 清正; batch115: no effect, the white placeholder disc). The blood traded
  -- (strength 2): a dark under-glow, two crimson crescents turning against each other 100 -> 140 cm, 8 blood drops
  -- and a crimson core; 0.35 s. c23 is in hdr_check.CAPPED.
  E.c23t_swap = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c23t_swap",
      comment = "C23 T life swap, on him: dark under-glow, two crimson crescents, blood drops, core; 0.35 s, lean.",
      props = { "Color Tint = (0.87, 0.08, 0.1, 1.0)" },
      dur = 0.5,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark under-glow 120 cm, 0.25 s.", material = "gen_alice_dark", life = 0.25, z = 100, camera = 30, sort = -1, from = 100, to = 120,
          color = ("float4(0.07, 0.0, 0.01, 0.5 * %s)"):format(fade) }),
        L.glow({ name = "NE_Arc1", comment = "Crimson crescent 100 -> 140 cm, turned at random, 0.24 s.", material = "gen_crescent", life = 0.24, z = 100, camera = 45, from = 100, to = 140, spin = true,
          color = ("float4(1.75, 0.17, 0.2, 0.85 * %s)"):format(fade) }),
        L.glow({ name = "NE_Arc2", comment = "Second crimson crescent 140 -> 100 cm, turned at random, 0.24 s.", material = "gen_crescent", life = 0.24, z = 100, camera = 45, from = 140, to = 100, spin = true,
          color = ("float4(1.75, 0.17, 0.2, 0.7 * %s)"):format(fade) }),
        L.glow({ name = "NE_Core", comment = "Crimson core 50 -> 30 cm, 0.1 s.", material = "gen_alice_glow", life = 0.1, z = 100, camera = 50, from = 50, to = 30,
          color = ("float4(1.75, 0.3, 0.3, 1.0 * %s)"):format(fade) }),
        L.sparks({ name = "NE_Drops", comment = "8 blood drops.", count = 8, z = 100, radius = 15, speed = { 120, 260 }, up = 80, drag = 2.0,
          life = { 0.18, 0.3 }, size = { 4, 14 }, material = "gen_alice_spark", color = ("float4(1.6, 0.2, 0.25, 0.85 * %s)"):format(fade), camera = 40 }),
      },
    })
  end

end
