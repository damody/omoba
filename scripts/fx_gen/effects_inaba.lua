-- A18 稻葉一鐵's own effects (docs/character_pipeline/packages/inaba_ittetsu/v3.lua): 「頑固一徹」, the stubborn
-- iron man: an obsessive pressure that drains every enemy in an area, stubborn tactics that crit and shield him from
-- magic, and a forceful roar that stuns all around. Iron steel blue-grey and ember orange for his force, crimson for
-- the drain. Same units and rules as effects.lua (hero centimetres, User.Scale); a radius of R game units is
-- R * 100 / 78 hero centimetres. The drain cue carries `to`, so it is drawn at the drained enemy only; the stuns
-- keep the shared stun.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local IRON = { 1.5, 1.9, 2.4 }
  local EMBER = { 2.8, 1.2, 0.35 }
  local BLOOD = { 2.6, 0.35, 0.4 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function ring(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(L.num(r))
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a18w_link` (Q 執念壓迫: one per enemy hit in the area, healing him; drawn at the enemy). Pressed: a crimson
  -- pressure ring snapping in, a dark-red flash and life motes rising off it; 0.5 s, lean.
  E.a18w_drain = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a18w_drain",
      comment = "A18 Q pressure drain: crimson ring snapping in, dark-red flash, life motes rising, 0.5 s; lean.",
      props = { "Color Tint = (1.0, 0.2, 0.2, 1.0)" },
      dur = 0.8,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 300.0)",
      emitters = {
        L.ground({ name = "NE_Press", comment = "Crimson ring 220 -> 80 cm.", material = "gen_ring", life = 0.3, from = 220, to = 80, ease = "out", z = 4, color = c(BLOOD, 1.0, fade) }),
        L.glow({ name = "NE_Flash", comment = "Dark-red flash 140 cm.", material = "gen_glow", life = 0.18, z = 100, camera = 40, from = 100, to = 150, color = c(BLOOD, 0.8, fade) }),
        L.sparks({ name = "NE_Life", comment = "8 life motes rising.", count = 8, z = 60, shape = "ring", radius = 40, speed = { 5, 20 }, up = 260, drag = 1.0, life = { 0.4, 0.6 },
          size = { 6, 30 }, color = c(BLOOD, 1.3, fade), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a18r_crit_gesture` (E 頑強戰法 crit, as he winds up). An iron glint: a steel star at his weapon, an ember flash
  -- and sparks; 0.35 s.
  E.a18r_crit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a18r_crit",
      comment = "A18 E crit windup: steel star at his weapon, ember flash, sparks, 0.35 s.",
      props = { "Color Tint = (0.7, 0.8, 1.0, 1.0)" },
      dur = 0.5,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Star", comment = "Steel star 130 cm.", material = "gen_star", life = 0.18, z = 130, camera = 50, from = 90, to = 140, spin = true, color = c(IRON, 1.2, fade) }),
        L.glow({ name = "NE_Flash", comment = "Ember flash 110 cm.", material = "gen_glow", life = 0.12, z = 130, camera = 45, from = 80, to = 120, color = c(EMBER, 0.7, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "8 sparks.", count = 8, z = 130, radius = 10, speed = { 200, 400 }, drag = 3.0, life = { 0.1, 0.2 }, size = { 4, 24 },
          color = c(EMBER, 1.4, fade), camera = 45 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a18r_shield_glow` (頑強戰法 magic shield on him, refilled every few seconds). Ironclad: steel hex glints turning
  -- round him and a steady iron ring; loops, lean.
  E.a18r_shield = function(L)
    return L.system({
      name = "NS_gen_a18r_shield",
      comment = "A18 E stubborn shield: steel shield glints round him, steady iron ring; loops, lean.",
      props = { "Color Tint = (0.7, 0.8, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 280.0)",
      emitters = {
        L.emitter({ name = "NE_Shields", comment = "3 steel shield glints a second round him.", material = "gen_shield", life = { 0.6, 0.8 }, rate = 3, loop = "Infinite", camera = 30,
          spawn = { L.pos(0, 0, 100), ring(L, 60) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 55.0 * %s };"):format(L.S), L.color(c(IRON, 1.1, "0.8 * " .. PULSE)) } }),
        L.ground({ name = "NE_Ring", comment = "Iron ring 150 cm.", material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", from = 145, to = 155, z = 4, color = c(IRON, 0.9, "0.55 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a18t_wave` (R 無理矢理: every enemy within 1000 of him is stunned). A forceful roar: two iron shock waves rolling
  -- out to the real 1000 edge, the edge held, an ember flash and a crack at his feet, dust thrown out; 1.2 s.
  E.a18t_wave = function(L)
    local fade = L.FADE
    local r = radius(1000)
    local edge = r * 2
    return L.system({
      name = "NS_gen_a18t_wave",
      comment = "A18 R by force: two iron shock waves to the 1000 edge, edge held, ember flash, crack, dust, 1.2 s.",
      props = { "Color Tint = (0.7, 0.8, 1.0, 1.0)" },
      dur = 1.5,
      bounds = ("box(%s, %s, -20.0, %s, %s, 360.0)"):format(-r - 100, -r - 100, r + 100, r + 100),
      emitters = {
        L.ground({ name = "NE_Wave1", comment = "Wave 1: 150 cm -> the edge.", material = "gen_shock", life = 0.5, from = 150, to = edge, ease = "out", z = 5, color = c(IRON, 0.9, fade) }),
        L.ground({ name = "NE_Wave2", comment = "Wave 2, ember: 150 cm -> the edge.", material = "gen_shock", life = 0.5, at = 0.12, from = 150, to = edge, ease = "out", z = 6, color = c(EMBER, 0.6, fade) }),
        L.ground({ name = "NE_Edge", comment = "Edge ring held.", material = "gen_ring", life = 0.6, at = 0.4, from = edge * 0.97, to = edge, z = 7,
          color = c(IRON, 1.0, "saturate(4.0 * " .. fade .. ") * " .. fade) }),
        L.glow({ name = "NE_Flash", comment = "Ember flash 280 cm on him.", material = "gen_glow", life = 0.2, z = 120, camera = 40, from = 220, to = 300, color = c(EMBER, 0.8, fade) }),
        L.emitter({ name = "NE_Crack", comment = "Crack 500 cm at his feet.", material = "gen_crack", life = 0.8, count = 1, dur = 1.5, face = "ground", spawn = { L.pos(0, 0, 4), SPIN },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 500.0 * %s };"):format(L.S), L.color(c(EMBER, 0.6, "saturate(4.0 * " .. fade .. ") * " .. fade)) } }),
        L.sparks({ name = "NE_Dust", comment = "24 dust streaks thrown out.", count = 24, z = 15, shape = "ring", radius = 100, speed = { 600, 1100 }, up = 80, drag = 2.0, life = { 0.4, 0.6 },
          size = { 10, 70 }, color = L.rgb(1.2, 1.15, 1.05, fade) }),
      },
    })
  end
end
