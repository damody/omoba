-- B28 松永久秀's own effects (docs/character_pipeline/packages/matsunaga_hisahide/v3.lua): the schemer of fire: a
-- phoenix of flame, burning shackles, a mantle of fireballs and serpent fire that leaps from foe to foe. Phoenix
-- orange-gold, shackle red-orange, serpent fire crimson-violet. Same units and rules as effects.lua (hero centimetres,
-- User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. The serpent fire's jumps are drawn at each
-- source (a `to` cue collapses to the feet), lean since they repeat.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local PHOENIX = { 2.8, 1.4, 0.3 }
  local SHACKLE = { 2.7, 0.7, 0.2 }
  local SERPENT = { 2.4, 0.4, 1.4 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b28w_phoenix` (Q fire phoenix in flight, width 300). Two flame wings round a gold-white core and a wake of fire;
  -- loops.
  E.b28w_phoenix = function(L)
    local w = radius(300) * 2
    return L.system({
      name = "NS_gen_b28w_phoenix",
      comment = "B28 Q phoenix in flight: gold-white core, flame wings, wake of fire; loops.",
      props = { "Color Tint = (1.0, 0.5, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-400.0, -400.0, -50.0, 400.0, 400.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Core", comment = "Core 110 cm.", material = "gen_glow", life = 0.06, rate = 20, loop = "Infinite", z = 110, camera = 35, from = 110, to = 110, color = c(PHOENIX, 1.0, "1.0") }),
        L.glow({ name = "NE_Wings", comment = ("Wing crescent %d cm."):format(math.floor(w * 0.8)), material = "gen_crescent", life = 0.06, rate = 20, loop = "Infinite", z = 110, camera = 30,
          from = w * 0.8, to = w * 0.8, color = c(PHOENIX, 0.9, "0.9") }),
        L.sparks({ name = "NE_Wake", comment = "16 flames a second left behind.", rate = 16, loop = "Infinite", world = true, z = 100, radius = w * 0.3, speed = { 5, 20 }, up = 40, drag = 1.0,
          life = { 0.25, 0.4 }, size = { 15, 40 }, material = "gen_proc_spirit_flare", color = c(PHOENIX, 0.9, L.FADE), camera = 20 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b28e_chain` (W flame shackle on the target while he channels). Burning chains: a red-orange ring turning at its
  -- feet, chain links circling it and embers; loops.
  E.b28e_shackle = function(L)
    return L.system({
      name = "NS_gen_b28e_shackle",
      comment = "B28 W flame shackle: 4 burning links circling, embers; loops. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (1.0, 0.35, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.sparks({ name = "NE_Embers", comment = "5 embers a second.", rate = 5, loop = "Infinite", z = 60, radius = 40, speed = { 10, 30 }, up = 100, drag = 1.0, life = { 0.3, 0.5 },
          size = { 4, 14 }, color = c(SHACKLE, 1.2, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b28r_flame_aura` (E mantle of fire on him, 10 s). Flames licking round him; loops.
  E.b28r_mantle = function(L)
    return L.system({
      name = "NS_gen_b28r_mantle",
      comment = "B28 E fire mantle: flames round him, embers; loops.",
      props = { "Color Tint = (1.0, 0.5, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Flames", comment = "8 flame tongues a second.", material = "gen_proc_spirit_flare", life = { 0.4, 0.6 }, rate = 8, loop = "Infinite", camera = 20,
          spawn = { L.pos(0, 0, 20), ring(L, 45), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 170.0));" },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(0.75, 1.0) * lerp(80.0, 32.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(PHOENIX, 0.9, PULSE)) } }),
        L.sparks({ name = "NE_Embers", comment = "5 embers a second.", rate = 5, loop = "Infinite", z = 120, radius = 45, speed = { 20, 50 }, up = 150, drag = 1.0, life = { 0.3, 0.5 },
          size = { 5, 18 }, color = c(PHOENIX, 1.2, L.FADE), camera = 30 }),
      },
    })
  end

  -- `b28r_fireball` (each fireball the mantle throws). Lean: a fire orb and a short ember trail; loops.
  E.b28r_fireball = function(L)
    return L.system({
      name = "NS_gen_b28r_fireball",
      comment = "B28 E fireball in flight: fire orb, short ember trail; loops, lean.",
      props = { "Color Tint = (1.0, 0.5, 0.1, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -50.0, 200.0, 200.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Orb", comment = "Orb 70 cm.", material = "gen_proc_spirit_flare", life = 0.08, rate = 20, loop = "Infinite", z = 110, camera = 35, from = 70, to = 70, spin = true, color = c(PHOENIX, 1.0, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "12 embers a second left behind.", rate = 12, loop = "Infinite", world = true, z = 110, radius = 10, speed = { 5, 15 }, drag = 1.0,
          life = { 0.15, 0.25 }, size = { 5, 16 }, color = c(PHOENIX, 1.2, L.FADE), camera = 20 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b28t_bolt` (R serpent fire leaping from one foe to the next, User.To; S-026): a snake of crimson-violet fire winding
  -- over, burning out behind its head, 0.65 s. `b28t_hit_glow` (each foe struck) plays this too, with no far end: then
  -- only the flame burst and its embers, 0.4 s.
  E.b28t_serpent = function(L)
    local LINK = require("fx_gen.links")
    local FIRE, HOT = { 1.6, 0.1, 0.7 }, { 1.75, 0.45, 0.5 }
    local alone = L.FADE .. " * " .. LINK.ALONE
    local wave = ("(%s * sin(TT * 12.566 + 0.6) * 46.0 + float3(0.0, 0.0, 1.0) * sin(TT * 9.42) * 26.0) * User.Scale"):format(LINK.SIDE)
    local lit = LINK.SEEN .. " * saturate((Particles.Age - TT * 0.22) * 30.0) * pow(saturate(1.0 - (Particles.Age - TT * 0.22) * 2.6), 0.8)"
    return LINK.system(L, {
      name = "NS_gen_b28t_serpent",
      comment = "B28 R serpent fire: a snake of crimson-violet fire winding from one foe to the next, burning out behind its head, 0.65 s; with no far end a flame burst and embers. No ring.",
      tint = { 0.9, 0.2, 0.55 }, dur = 0.8, maybe = true,
      emitters = {
        L.glow({ name = "NE_Burst", comment = "Flame burst 170 cm, with no far end only.", material = "gen_proc_spirit_flare", life = 0.26, z = 100, camera = 40, from = 130, to = 180, spin = true, color = c(SERPENT, 1.4, alone) }),
        L.sparks({ name = "NE_Embers", comment = "6 embers, with no far end only.", count = 6, z = 100, radius = 10, speed = { 120, 240 }, up = 80, drag = 2.5, life = { 0.2, 0.3 }, size = { 4, 14 },
          color = c(SERPENT, 1.2, alone), camera = 40 }),
        LINK.dots(L, { name = "NE_Body", comment = "26 fire puffs on the winding path, lit as the head passes.", mat = "gen_proc_spirit_flare", n = 26, life = 0.65, dur = 1.0, t = "ID", shape = wave, w = 150,
          spin = true, grow = "(0.7 + 0.5 * Particles.NormalizedAge)", color = LINK.rgba(FIRE, lit) }),
        LINK.dots(L, { name = "NE_Spine", comment = "Bright spine under the fire.", n = 30, life = 0.65, dur = 1.0, t = "ID", shape = wave, w = 26, color = LINK.rgba(HOT, "0.55 * " .. lit), camera = 28 }),
        LINK.dots(L, { name = "NE_Head", comment = "The head, running to the next foe in 0.22 s.", mat = "gen_flare_rays", n = 1, life = 0.24, dur = 1.0, t = "saturate(Particles.Age / 0.22)", shape = wave, w = 150,
          spin = true, color = LINK.rgba(HOT, LINK.SEEN), camera = 40, sort = 2 }),
        LINK.flare(L, { name = "NE_From", size = 110, col = FIRE, life = 0.18, a = LINK.SEEN }),
      },
    })
  end
end
