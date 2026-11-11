-- A17 佐佐成政's own effects (docs/character_pipeline/packages/sassa_narimasa/v3.lua): a gunner of the Oda: a
-- shrapnel shell that leaves a burning field, rapid fire, vital shots and a great cannon. Gunpowder amber and fire
-- orange, grey powder smoke. Same units and rules as effects.lua (hero centimetres, User.Scale); a radius of R game
-- units is R * 100 / 78 hero centimetres. The vital shot's stun keeps the shared stun.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local FIRE = { 2.8, 1.2, 0.3 }
  local AMBER = { 2.6, 1.7, 0.6 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end
  -- Grey powder smoke puffs: `n` puffs from a ring of radius `r`, rising slowly.
  local function smoke(L, o)
    return L.emitter({ name = o.name, comment = o.comment, material = "gen_smoke", life = o.life or { 0.6, 1.0 }, count = o.count, rate = o.rate, loop = o.loop, dur = o.dur, camera = 10,
      spawn = { L.pos(0, 0, o.z or 40), ring(L, o.r or 30), ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(L.num(o.up or 60)), SPIN },
      update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(L.num(o.from or 60), L.num(o.to or 130), L.S),
        L.color(("float4(0.6, 0.57, 0.52, %s * %s)"):format(L.num(o.alpha or 0.5), PULSE)) } })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a17w_launch` (Q 爆烈彈 fired from his gun). A muzzle blast: a fire flash, sparks and a puff of powder smoke; 0.6 s.
  E.a17w_launch = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a17w_launch",
      comment = "A17 Q shell fired: fire flash, sparks, powder smoke puff, 0.6 s.",
      props = { "Color Tint = (1.0, 0.55, 0.2, 1.0)" },
      dur = 1.0,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Fire flash 160 cm.", material = "gen_glow", life = 0.12, z = 120, camera = 40, from = 120, to = 170, color = c(FIRE, 0.9, fade) }),
        L.glow({ name = "NE_Star", comment = "Amber star 110 cm.", material = "gen_star", life = 0.1, z = 120, camera = 45, from = 80, to = 120, spin = true, color = c(AMBER, 1.2, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "12 sparks.", count = 12, z = 120, radius = 10, speed = { 250, 550 }, up = 120, drag = 3.0, life = { 0.15, 0.3 }, size = { 5, 30 },
          color = c(AMBER, 1.5, fade), camera = 40 }),
        smoke(L, { name = "NE_Smoke", comment = "5 powder smoke puffs.", count = 5, z = 120, r = 25, up = 50, alpha = 0.55 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a17w_shrapnel_field` (the shell bursts at the point: radius 450 for 10 s, the cue holds the field). The burning
  -- shrapnel field: embers flickering across the area, low smoke, a faint fire ring at the real 450 edge; loops, lean.
  E.a17w_field = function(L)
    local r = radius(450)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a17w_field",
      comment = "A17 Q shrapnel field: embers flickering across the area, low smoke, faint fire ring at the 450 edge; loops.",
      props = { "Color Tint = (1.0, 0.55, 0.2, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 260.0)"):format(-r - 100, -r - 100, r + 100, r + 100),
      emitters = {
        L.emitter({ name = "NE_Embers", comment = "45 embers a second across the area.", material = "gen_glow", life = { 0.3, 0.6 }, rate = 45, loop = "Infinite", camera = 20,
          spawn = { L.pos(0, 0, 10), disc(L, r * 0.9) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 60.0 * %s };"):format(L.S), L.color(c(FIRE, 1.2, PULSE)) } }),
        L.sparks({ name = "NE_Pops", comment = "8 shrapnel pops a second.", rate = 8, loop = "Infinite", z = 10, shape = "ring", radius = r * 0.6, speed = { 80, 200 }, up = 250, drag = 2.5,
          life = { 0.2, 0.35 }, size = { 5, 30 }, color = c(AMBER, 1.4, L.FADE), camera = 30 }),
        L.emitter({ name = "NE_Smoke", comment = "4 low smoke puffs a second.", material = "gen_smoke", life = { 1.2, 1.6 }, rate = 4, loop = "Infinite", camera = 10,
          spawn = { L.pos(0, 0, 20), disc(L, r * 0.8), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 25.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(120.0, 220.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.55, 0.52, 0.48, 0.35 * " .. PULSE .. ")") } }),
        L.ground({ name = "NE_Edge", comment = "Faint fire ring at the edge.", material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", from = edge * 0.97, to = edge, z = 5,
          color = c(FIRE, 0.7, "0.5 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a17e_cast_sound` (W 疾射 cast). Ready to fire fast: an amber ring snapping out, quick sparks and a small puff;
  -- 0.5 s.
  E.a17e_cast = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a17e_cast",
      comment = "A17 W rapid fire cast: amber ring snapping out, quick sparks, small smoke puff, 0.5 s.",
      props = { "Color Tint = (1.0, 0.7, 0.3, 1.0)" },
      dur = 0.9,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 260.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Amber ring 60 -> 220 cm.", material = "gen_shock", life = 0.25, from = 60, to = 220, ease = "out", z = 4, color = c(AMBER, 0.9, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "14 sparks round him.", count = 14, z = 90, shape = "ring", radius = 40, speed = { 250, 450 }, up = 60, drag = 3.0, life = { 0.12, 0.25 },
          size = { 5, 30 }, color = c(AMBER, 1.5, fade), camera = 35 }),
        smoke(L, { name = "NE_Smoke", comment = "3 smoke puffs.", count = 3, z = 60, r = 40, up = 40, from = 50, to = 100, alpha = 0.4 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a17t_cannon_glow` (R 大筒 toggled on). The great cannon readied: a smouldering fuse glow at his gun, ember sparks
  -- and slow powder smoke trailing up; loops, lean.
  E.a17t_cannon = function(L)
    return L.system({
      name = "NS_gen_a17t_cannon",
      comment = "A17 R great cannon: smouldering glow at his gun, ember sparks, slow powder smoke; loops, lean.",
      props = { "Color Tint = (1.0, 0.55, 0.2, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Fuse", comment = "Smouldering glow 70 cm at gun height.", material = "gen_glow", life = 0.5, rate = 4, loop = "Infinite", z = 120, camera = 40, from = 60, to = 75,
          color = c(FIRE, 0.8, "0.7 * " .. PULSE) }),
        L.sparks({ name = "NE_Embers", comment = "5 ember sparks a second.", rate = 5, loop = "Infinite", z = 120, radius = 20, speed = { 30, 80 }, up = 100, drag = 1.5, life = { 0.3, 0.5 },
          size = { 4, 20 }, color = c(AMBER, 1.4, L.FADE), camera = 35 }),
        smoke(L, { name = "NE_Smoke", comment = "2 slow smoke puffs a second.", rate = 2, loop = "Infinite", life = { 1.0, 1.4 }, z = 130, r = 20, up = 60, from = 40, to = 110, alpha = 0.35 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a17t_explosion` (each cannon attack bursts on the target; splash 350-400, the smallest drawn). A shell burst: a
  -- fire flash, a fire ring out to the 350 edge, debris and a smoke puff; 0.6 s, lean (every attack).
  E.a17t_blast = function(L)
    local fade = L.FADE
    local r = radius(350)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a17t_blast",
      comment = "A17 R cannon burst: fire flash, fire ring to the 350 edge, debris, smoke puff, 0.6 s; lean.",
      props = { "Color Tint = (1.0, 0.55, 0.2, 1.0)" },
      dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 300.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Fire flash 200 cm.", material = "gen_glow", life = 0.15, z = 80, camera = 40, from = 150, to = 220, color = c(FIRE, 1.0, fade) }),
        L.glow({ name = "NE_Fireball", comment = "Fireball 130 cm.", material = "gen_flame", life = 0.25, z = 90, camera = 35, from = 90, to = 150, spin = true, color = c(FIRE, 1.0, fade) }),
        L.ground({ name = "NE_Ring", comment = "Fire ring 80 cm -> the edge.", material = "gen_shock", life = 0.25, from = 80, to = edge, ease = "out", z = 5, color = c(FIRE, 0.8, fade) }),
        L.sparks({ name = "NE_Debris", comment = "12 debris streaks.", count = 12, z = 30, shape = "ring", radius = 30, speed = { 250, 550 }, up = 300, drag = 2.5, life = { 0.25, 0.45 },
          size = { 6, 36 }, color = c(AMBER, 1.4, fade), camera = 25 }),
        smoke(L, { name = "NE_Smoke", comment = "4 smoke puffs.", count = 4, z = 60, r = 40, up = 70, from = 80, to = 160, alpha = 0.5 }),
      },
    })
  end
end
