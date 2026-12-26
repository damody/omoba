-- A26 濃姬's own effects (docs/character_pipeline/packages/nohime/v3.lua): 「美濃的蝮之女」, a gunner with twin
-- guns, a powder kick and a scorching bomb that leaves small bombs on her next attack. Hot pink-orange for her
-- powder blasts, viper violet for the sparks and glints, grey-violet smoke; unlike the amber of 佐佐成政. Same units
-- and rules as effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres.
-- a26e_smoke carries `to`, so it is drawn at her only; the stuns keep the shared stun; a26t_voice keeps its pop.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local BLAST = { 2.8, 0.8, 0.6 }
  local VIPER = { 2.1, 0.7, 2.6 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  local function smoke(L, o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_proc_gunpowder_haze", life = o.life or { 0.6, 0.9 }, count = o.count, rate = o.rate, loop = o.loop, dur = o.dur, camera = 10,
      spawn = { L.pos(0, 0, o.z or 40), ring(L, o.r or 40), ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(o.up or 50)), SPIN },
      update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(o.from or 60), L.num(o.to or 130), L.S),
        L.color(("float4(0.5, 0.42, 0.55, %s * %s)"):format(L.num(o.alpha or 0.5), PULSE)) } })
  end
  -- A powder explosion out to `edge` (diameter): flash, fireball, ring, edge ring, violet sparks, smoke.
  local function boom(L, o)
    local fade = L.FADE
    local r = o.edge / 2
    return L.system({
      name = o.name, comment = o.comment,
      props = { "Color Tint = (1.0, 0.35, 0.3, 1.0)" },
      dur = 1.1,
      bounds = ("box(%s, %s, -20.0, %s, %s, 380.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Hot flash.", material = "gen_glow", life = 0.16, z = 80, camera = 40, from = o.flash * 0.75, to = o.flash, color = c(BLAST, 1.0, fade) }),
        L.glow({ name = "NE_Fireball", comment = "Fireball.", material = "gen_proc_ember_plume", life = 0.28, z = 90, camera = 35, from = o.flash * 0.4, to = o.flash * 0.7, spin = true, color = c(BLAST, 1.0, fade) }),
        L.ground({ name = "NE_Wave", comment = "Ring 80 cm -> the edge.", material = "gen_shock", life = 0.28, from = 80, to = o.edge, ease = "out", z = 5, color = c(BLAST, 0.9, fade) }),
        L.ground({ name = "NE_Edge", comment = "Violet edge ring held.", material = "gen_ring", life = 0.45, at = 0.18, from = o.edge * 0.96, to = o.edge, z = 6,
          color = c(VIPER, 0.8, "saturate(4.0 * " .. fade .. ") * " .. fade) }),
        L.sparks({ name = "NE_Sparks", comment = o.sparks .. " violet sparks thrown out.", count = o.sparks, z = 40, shape = "ring", radius = 30, speed = { 300, 650 }, up = 300, drag = 2.5,
          life = { 0.25, 0.45 }, size = { 6, 36 }, color = c(VIPER, 1.4, fade), camera = 25 }),
        smoke(L, { name = "NE_Smoke", comment = o.puffs .. " smoke puffs.", count = o.puffs, dur = 1.1, z = 60, r = 50, up = 70, from = 90, to = o.flash * 0.8, alpha = 0.5 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a26w_flak_sound` (Q 連銃 windup: she fires on every visible enemy within 800). A ring of muzzle flashes round
  -- her and a faint violet ring out to the real 800 edge; 0.6 s.
  E.a26w_flak = function(L)
    local fade = L.FADE
    local edge = radius(800) * 2
    return L.system({
      name = "NS_gen_a26w_flak",
      comment = "A26 Q volley: muzzle flashes round her, faint violet ring out to the 800 edge, 0.6 s.",
      props = { "Color Tint = (1.0, 0.35, 0.3, 1.0)" },
      dur = 0.9,
      bounds = ("box(%s, %s, -20.0, %s, %s, 260.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.emitter({ name = "NE_Muzzles", comment = "8 muzzle flashes round her, 20 a second.", material = "gen_star", life = 0.08, rate = 20, dur = 0.4, camera = 40,
          spawn = { L.pos(0, 0, 110), ring(L, 50), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 70.0 * %s };"):format(L.S), L.color(c(BLAST, 1.3, "1.0")) } }),
        L.ground({ name = "NE_Range", comment = "Faint violet ring 150 cm -> the 800 edge.", material = "gen_shock", life = 0.5, from = 150, to = edge, ease = "out", z = 4, color = c(VIPER, 0.5, fade) }),
        smoke(L, { name = "NE_Smoke", comment = "4 smoke puffs.", count = 4, dur = 0.9, z = 110, r = 40, up = 40, alpha = 0.4 }),
      },
    })
  end

  -- `a26w_hit_explosion` (each enemy the volley strikes). A small powder pop: hot flash, violet sparks; 0.35 s, lean.
  E.a26w_hit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a26w_hit",
      comment = "A26 Q volley hit: small hot flash, violet sparks, 0.35 s; lean.",
      props = { "Color Tint = (1.0, 0.35, 0.3, 1.0)" },
      dur = 0.5,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Hot flash 110 cm.", material = "gen_glow", life = 0.12, z = 100, camera = 40, from = 80, to = 115, color = c(BLAST, 1.0, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "6 violet sparks.", count = 6, z = 100, radius = 10, speed = { 200, 400 }, drag = 3.0, life = { 0.1, 0.2 }, size = { 4, 22 },
          color = c(VIPER, 1.4, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a26e_rocket_sound` (W 火藥踢擊: a powder blast from her kick throws back every enemy within 300).
  E.a26e_kick = function(L) return boom(L, { name = "NS_gen_a26e_kick", edge = radius(300) * 2, flash = 220, sparks = 14, puffs = 6,
    comment = "A26 W powder kick: hot flash, fireball, ring to the 300 edge, violet edge ring, sparks, smoke, 0.7 s." }) end

  -- `a26e_smoke` (one per enemy kicked; carries `to`, drawn at her). A puff of powder smoke at her feet; 0.6 s, lean.
  E.a26e_smoke = function(L)
    return L.system({
      name = "NS_gen_a26e_smoke",
      comment = "A26 W kick smoke: a puff of powder smoke at her feet, 0.6 s; lean.",
      props = { "Color Tint = (1.0, 0.35, 0.3, 1.0)" },
      dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 240.0)",
      emitters = { smoke(L, { name = "NE_Smoke", comment = "3 smoke puffs.", count = 3, dur = 1.0, z = 20, r = 50, up = 40, from = 70, to = 150, alpha = 0.45 }) },
    })
  end

  -- `a26r_crit_gesture` (E 二丁銃 crit). A viper glint at her guns: a violet star and a hot flash; 0.35 s.
  E.a26r_crit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a26r_crit",
      comment = "A26 E twin guns crit: violet star at her guns, hot flash, sparks, 0.35 s.",
      props = { "Color Tint = (0.9, 0.35, 1.0, 1.0)" },
      dur = 0.5,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 240.0)",
      emitters = {
        L.glow({ name = "NE_Star", comment = "Violet star 120 cm.", material = "gen_star", life = 0.16, z = 110, camera = 50, from = 80, to = 130, spin = true, color = c(VIPER, 1.2, fade) }),
        L.glow({ name = "NE_Flash", comment = "Hot flash 90 cm.", material = "gen_glow", life = 0.1, z = 110, camera = 45, from = 70, to = 95, color = c(BLAST, 0.7, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "6 sparks.", count = 6, z = 110, radius = 10, speed = { 200, 400 }, drag = 3.0, life = { 0.1, 0.2 }, size = { 4, 22 },
          color = c(VIPER, 1.4, fade), camera = 45 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a26t_bomb_arcana` (R 灼熱爆裂投擲: the big bomb in flight) and `a26t_small_bomb` (the small bombs). A dark round
  -- bomb glow with a hot fuse spark and fuse sparks left behind; loops while it flies. `size` sets the bomb.
  local function bomb(L, name, comment, size, rate)
    return L.system({
      name = name, comment = comment,
      props = { "Color Tint = (1.0, 0.35, 0.3, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-300.0, -300.0, -50.0, 300.0, 300.0, 400.0)",
      emitters = {
        L.glow({ name = "NE_Bomb", comment = ("Violet bomb glow %d cm."):format(size), material = "gen_glow", life = 0.06, rate = 25, loop = "Infinite", z = 100, camera = 30, from = size, to = size,
          color = c(VIPER, 0.8, "1.0") }),
        L.glow({ name = "NE_Fuse", comment = "Hot fuse spark.", material = "gen_star", life = 0.06, rate = 25, loop = "Infinite", z = 100 + size * 0.4, camera = 40, from = size * 0.6, to = size * 0.6, spin = true,
          color = c(BLAST, 1.4, "1.0") }),
        L.sparks({ name = "NE_Sparks", comment = "Fuse sparks left behind.", rate = rate, loop = "Infinite", world = true, z = 100, radius = 15, speed = { 30, 90 }, up = 60, drag = 1.5,
          life = { 0.15, 0.3 }, size = { 4, 24 }, color = c(BLAST, 1.4, L.FADE), camera = 25 }),
      },
    })
  end
  E.a26t_bomb = function(L) return bomb(L, "NS_gen_a26t_bomb", "A26 R scorching bomb in flight: violet bomb glow, hot fuse spark, fuse sparks; loops.", 110, 20) end
  E.a26t_small_bomb = function(L) return bomb(L, "NS_gen_a26t_small_bomb", "A26 R small bomb in flight: small violet glow, fuse spark, sparks; loops, lean.", 60, 10) end

  -- `a26t_big_explosion` (the big bomb bursts: radius 400, stuns) and `a26t_small_explosion` (each small bomb, same
  -- radius, less damage, lighter).
  E.a26t_big_boom = function(L) return boom(L, { name = "NS_gen_a26t_big_boom", edge = radius(400) * 2, flash = 340, sparks = 24, puffs = 8,
    comment = "A26 R scorching bomb burst: hot flash, fireball, ring to the 400 edge, violet edge ring, sparks, smoke, 0.8 s." }) end
  E.a26t_small_boom = function(L) return boom(L, { name = "NS_gen_a26t_small_boom", edge = radius(400) * 2, flash = 200, sparks = 10, puffs = 3,
    comment = "A26 R small bomb burst: smaller flash and fireball, ring to the 400 edge, violet edge ring, sparks, 0.7 s; lean." }) end

  -- `a26t_overhead_bomb` (the next attack fires a small bomb). A fizzing fuse spark over her head; loops, lean.
  E.a26t_ready = function(L)
    return L.system({
      name = "NS_gen_a26t_ready",
      comment = "A26 R big bomb ready: fizzing fuse spark and violet glow over her head; loops, lean.",
      props = { "Color Tint = (1.0, 0.35, 0.3, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Violet glow 60 cm over her head.", material = "gen_glow", life = 0.5, rate = 4, loop = "Infinite", z = 230, camera = 40, from = 55, to = 65,
          color = c(VIPER, 0.8, "0.8 * " .. PULSE) }),
        L.sparks({ name = "NE_Fizz", comment = "10 fuse sparks a second.", rate = 10, loop = "Infinite", z = 240, radius = 8, speed = { 40, 100 }, up = 80, drag = 2.0, life = { 0.15, 0.3 },
          size = { 3, 16 }, color = c(BLAST, 1.5, L.FADE), camera = 40 }),
      },
    })
  end
end
