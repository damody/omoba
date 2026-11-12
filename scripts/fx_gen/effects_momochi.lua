-- B13 百地三太夫's own effects (docs/character_pipeline/packages/momochi_sandayu/v3.lua): the Iga jonin: a sense
-- breaker, a hypnotic bell, hiding in the earth and a secret tempest. Smoke violet for the sense breaker, moon blue for
-- the sleep, bell gold for the toll, earth brown for the burrow and pale storm green for the tempest. Same units and
-- rules as effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. The
-- wake stun and the tempest slow keep the shared looks.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SMOKE = { 1.2, 0.7, 1.9 }
  local MOON = { 0.9, 1.4, 2.8 }
  local BELL = { 2.7, 2.0, 0.7 }
  local EARTH = { 1.6, 1.1, 0.6 }
  local STORM = { 1.2, 2.4, 1.6 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b13w_ignite_overhead` (W 感官破壞 on the target, 6-9 s). Its senses clouded: three smoke wisps circling its head
  -- and a dim violet glow; loops, lean.
  E.b13w_senses = function(L)
    return L.system({
      name = "NS_gen_b13w_senses",
      comment = "B13 W sense breaker: three smoke wisps circling the head, dim violet glow; loops, lean.",
      props = { "Color Tint = (0.6, 0.35, 0.95, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Dim glow 90 cm at the head.", material = "gen_glow", life = 1.0, rate = 1.5, loop = "Infinite", z = 200, camera = 30, from = 85, to = 95,
          color = c(SMOKE, 0.5, PULSE) }),
        L.emitter({ name = "NE_Wisps", comment = "3 smoke wisps orbiting 45 cm out at the head.", material = "gen_smoke", life = 1.0, count = 3, dur = 1.0, loop = "Infinite", camera = 20,
          update = { ("Position Particles.Position = hlsl { float3(cos(float(Particles.UniqueID) * 2.0944 + Particles.Age * 4.0) * 45.0, sin(float(Particles.UniqueID) * 2.0944 + Particles.Age * 4.0) * 45.0, 200.0) * %s };"):format(L.S),
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 40.0 * %s };"):format(L.S), L.color(c(SMOKE, 0.9, "0.8")) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b13e_bell_toll` (E 催眠 lands on the target). The bell tolls: a gold flash and two rings rippling out; 0.6 s.
  E.b13e_bell = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b13e_bell",
      comment = "B13 E hypnosis bell toll: gold flash, two rings rippling out, 0.6 s.",
      props = { "Color Tint = (1.0, 0.75, 0.3, 1.0)" },
      dur = 0.8,
      bounds = "box(-250.0, -250.0, -20.0, 250.0, 250.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Gold flash 150 cm.", material = "gen_glow", life = 0.2, z = 130, camera = 40, from = 110, to = 160, color = c(BELL, 0.8, fade) }),
        L.glow({ name = "NE_Toll1", comment = "Upright ring 60 -> 220 cm.", material = "gen_ring", life = 0.35, z = 130, camera = 30, from = 60, to = 220, color = c(BELL, 0.9, fade) }),
        L.glow({ name = "NE_Toll2", comment = "Second ring 0.15 s later.", material = "gen_ring", life = 0.35, at = 0.15, z = 130, camera = 30, from = 60, to = 200, color = c(BELL, 0.7, fade) }),
      },
    })
  end

  -- `b13e_sleep_overhead` (the sleep, 4.5 s). Drowsy: a moon crescent turning slowly over the head and soft blue
  -- motes drifting down; loops.
  E.b13e_sleep = function(L)
    return L.system({
      name = "NS_gen_b13e_sleep",
      comment = "B13 E sleep: moon crescent turning over the head, soft blue motes drifting down; loops.",
      props = { "Color Tint = (0.35, 0.55, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Moon", comment = "Crescent 60 cm at 250 cm.", material = "gen_crescent", life = 1.0, rate = 1.5, loop = "Infinite", z = 250, camera = 30, from = 56, to = 64, spin = true,
          color = c(MOON, 1.0, PULSE) }),
        L.sparks({ name = "NE_Motes", comment = "4 motes a second drifting down.", rate = 4, loop = "Infinite", z = 240, radius = 40, speed = { 5, 15 }, up = -60, drag = 0.5, life = { 0.8, 1.1 },
          size = { 5, 16 }, color = c(MOON, 1.1, L.FADE), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b13d_burrow_animation` (D 遁地術 while underground). Churned earth: dirt kicked up round him and a dust ring;
  -- loops, lean.
  E.b13d_burrow = function(L)
    return L.system({
      name = "NS_gen_b13d_burrow",
      comment = "B13 D earth hiding: dirt kicked up round him, dust ring; loops, lean.",
      props = { "Color Tint = (0.8, 0.55, 0.3, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 200.0)",
      emitters = {
        L.ground({ name = "NE_Dust", comment = "Dust ring 120 cm.", material = "gen_smoke", life = 1.0, rate = 1.5, loop = "Infinite", from = 110, to = 130, z = 4, color = c(EARTH, 0.6, "0.6 * " .. PULSE) }),
        L.sparks({ name = "NE_Dirt", comment = "6 clods a second kicked up.", rate = 6, loop = "Infinite", z = 10, shape = "ring", radius = 40, speed = { 40, 90 }, up = 160, drag = 1.5,
          life = { 0.3, 0.5 }, size = { 6, 18 }, color = c(EARTH, 1.0, L.FADE), camera = 20 }),
      },
    })
  end

  -- `b13d_crater_model` (the hole he hides in). A cracked crater on the floor; loops.
  E.b13d_crater = function(L)
    return L.system({
      name = "NS_gen_b13d_crater",
      comment = "B13 D crater: cracked earth on the floor; loops.",
      props = { "Color Tint = (0.8, 0.55, 0.3, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 60.0)",
      emitters = {
        L.emitter({ name = "NE_Crack", comment = "Crack 160 cm.", material = "gen_crack", life = 1.0, rate = 1.2, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 3),
          "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 160.0 * %s };"):format(L.S), L.color(c(EARTH, 0.7, "0.8 * " .. PULSE)) } }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b13t_tornado` (T 暴風 on its storm eye, radius 500, 5.5 s). Its floor layers sit 50 cm up: at 5 cm they were
  -- never seen on the storm eye (a dummy unit), while the streaks above were. The tempest: a wind swirl over the area, wind
  -- streaks circling inside the 500 edge, a faint edge ring and dust; loops.
  E.b13t_storm = function(L)
    local r = radius(500)
    return L.system({
      name = "NS_gen_b13t_storm",
      comment = "B13 T tempest: wind swirl over the area, streaks circling inside the 500 edge, faint edge ring, dust; loops.",
      props = { "Color Tint = (0.55, 1.0, 0.75, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 400.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.emitter({ name = "NE_Swirl", comment = ("Wind swirl %d cm."):format(math.floor(r * 1.6)), material = "gen_swirl", life = 1.0, rate = 1.5, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 50) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 240.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(r * 1.6), L.S), L.color(c(STORM, 0.9, "0.9 * " .. PULSE)) } }),
        L.ground({ name = "NE_Edge", comment = "Faint edge ring.", material = "gen_ring", life = 1.0, rate = 1.2, loop = "Infinite", from = r * 1.94, to = r * 2, z = 52, color = c(STORM, 0.9, "0.8 * " .. PULSE) }),
        L.emitter({ name = "NE_Streaks", comment = "16 wind streaks a second circling at 0.3-0.9 of the radius.", material = "gen_streak", life = 0.6, rate = 16, loop = "Infinite", camera = 20,
          update = { ("Position Particles.Position = hlsl { float3(cos(float(Particles.UniqueID) * 2.3999 + Particles.Age * 4.0), sin(float(Particles.UniqueID) * 2.3999 + Particles.Age * 4.0), 0.0) * (0.3 + 0.6 * frac(float(Particles.UniqueID) * 0.618)) * %s * %s + float3(0.0, 0.0, 60.0 + 120.0 * Particles.NormalizedAge) * %s };"):format(L.num(r), L.S, L.S),
            "float Particles.SpriteRotation = hlsl { float(Particles.UniqueID) * 137.5 + Particles.Age * 229.0 + 90.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(40.0, 200.0) * %s };"):format(L.S), L.color(c(STORM, 1.3, PULSE)) } }),
        L.sparks({ name = "NE_Dust", comment = "6 dust motes a second whirled up.", rate = 6, loop = "Infinite", z = 20, shape = "ring", radius = r * 0.6, speed = { 40, 100 }, up = 180, drag = 1.0,
          life = { 0.5, 0.8 }, size = { 8, 26 }, material = "gen_smoke", color = c(STORM, 0.6, L.FADE), camera = 20 }),
      },
    })
  end
end
