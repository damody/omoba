-- C14 齋藤義龍's own effects (docs/character_pipeline/packages/saito_yoshitatsu/v3.lua): the lord of Mino who
-- became a dragon: a fire-spirit curse, the fire dragon's breath, and the fire dragon form that leaves fire on the
-- ground. Curse violet-red for the curse, dragon fire orange throughout. Shapes from kit.lua (hero centimetres).
local K = require("fx_gen.kit")

return function(E)
  -- 7.6 (2026-11-17): the hero's own look for the kit's 7.6 layers (kit.lua K.v76_*): floor multiply, lingering motes, smoke.
  local V_C14 = { ground = { 0.62, 0.46, 0.34 }, smoke = { 0.14, 0.08, 0.06 } }  -- 義龍: fire-scorched brown floor, dark smoke
  local CURSE = { 2.4, 0.5, 1.4 }
  local FIRE = { 2.8, 1.0, 0.25 }
  local T_CURSE, T_FIRE = { 0.8, 0.17, 0.47 }, { 1.0, 0.36, 0.08 }

  -- `c14w_curse` (Q fire-spirit curse on a foe, 6 s, slowed and silenced). A violet-red sigil over its head, a ring
  -- and embers; loops.
  E.c14w_curse = function(L) return K.status(L, { v76 = V_C14, name = "NS_gen_c14w_curse", comment = "C14 Q fire-spirit curse: violet-red sigil over its head, embers; loops. No ring (vfx shape inventory 2026-11-12).", tint = T_CURSE,
    col = CURSE, over = { mat = "gen_sigil", size = 150, spin = true, k = 1.7 }, motes = { n = 4, up = 90 } }) end

  -- `c14e_breath` (W dragon breath in flight, 100 widening to 300). A fire head and a wide wake of flame; loops.
  E.c14e_breath = function(L) return K.flight(L, { v76 = V_C14, name = "NS_gen_c14e_breath", comment = "C14 W dragon breath: fire head, glow, wake of flame; loops.", tint = T_FIRE, col = FIRE,
    head = { mat = "gen_flame", size = 230, spin = true, k = 1.4 }, glow = 300, trail = { n = 20, mat = "gen_flame", size = { 20, 50 }, radius = 90, k = 0.9 }, z = 90, bounds = 400 }) end

  -- `c14e_burn` (W breath burn, 7 s) and `c14t_burn` (R ground-fire burn, 1 s). Lean flames.
  E.c14e_burn = function(L) return K.status(L, { v76 = V_C14, name = "NS_gen_c14e_burn", comment = "C14 W breath burn: flames on it; loops, lean.", tint = T_FIRE, col = FIRE, flames = 9, flame_k = 1.2 }) end
  E.c14t_burn = function(L) return K.status(L, { v76 = V_C14, name = "NS_gen_c14t_burn", comment = "C14 R ground-fire burn: flames on it; loops, lean.", tint = T_FIRE, col = FIRE, flames = 6, flame_k = 1.0 }) end

  -- `c14t_dragon_model` (R fire dragon form on him, 30-44 s). Flames round him, a fire halo and embers; loops.
  E.c14t_dragon = function(L) return K.status(L, { v76 = K.v(V_C14, { ult = true, rays = 260 }), name = "NS_gen_c14t_dragon", comment = "C14 R fire dragon form: flames round him, fire halo, embers; loops. No ring (vfx shape inventory 2026-11-12).", tint = T_FIRE, col = FIRE,
    flames = 10, flame_k = 1.2, motes = { n = 5, up = 160 } }) end

  -- `c14t_ground_fire` (R fire left on the ground, 3 s, radius 500 where the splash lands). A fire ring at the 500 edge
  -- and flames over the inner half; plays for its 3 s.
  E.c14t_ground_fire = function(L)
    local r = K.radius(500)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_c14t_ground_fire",
      comment = "C14 R ground fire: 10 flames a second over the inner half, 3 s. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (1.0, 0.36, 0.08, 1.0)" },
      dur = 3.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        K.flames(L, { n = 10, col = FIRE, r = r * 0.5, disc = true, size = 100, up = 140, dur = 2.6 }),
      },
    })
  end
end
