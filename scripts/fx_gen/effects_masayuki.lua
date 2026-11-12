-- B09 真田昌幸's own effects (docs/character_pipeline/packages/sanada_masayuki/v3.lua): the Sanada strategist as a
-- master of the mind: a backlash rift, a channelled mind burst, a shield of will and the mind suppression. Jade-teal
-- mind energy throughout, a deeper blue for the burst pulses. Same units and rules as effects.lua (hero centimetres,
-- User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. The suppression's silence keeps the shared
-- silence; spell_hint marks its area for everyone. b09e_link carries `to`, so it is drawn at the caster only.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local JADE = { 0.7, 2.6, 1.6 }
  local DEEP = { 0.5, 1.4, 2.8 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end

  -- `b09w_rift_glow` (Q 反噬裂隙 on the target). A jade rift tearing at its chest: a cracked jade glow and motes torn
  -- off; loops.
  E.b09w_rift = function(L)
    return L.system({
      name = "NS_gen_b09w_rift",
      comment = "B09 Q backlash rift: cracked jade glow at the chest, motes torn off; loops.",
      props = { "Color Tint = (0.3, 1.0, 0.55, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 260.0)",
      emitters = {
        L.emitter({ name = "NE_Rift", comment = "Cracked rift 90 cm at the chest.", material = "gen_crack", life = 1.0, rate = 1.5, loop = "Infinite", camera = 40, spawn = { L.pos(0, 0, 110),
          "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 90.0 * %s };"):format(L.S), L.color(c(JADE, 1.0, "0.8 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Motes", comment = "6 motes a second torn off.", rate = 6, loop = "Infinite", z = 110, radius = 20, speed = { 60, 140 }, up = 40, drag = 2.0, life = { 0.3, 0.5 },
          size = { 5, 20 }, color = c(JADE, 1.3, L.FADE), camera = 35 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b09e_link` (E 意念爆發 start, sent at him toward the target). Drawn at him: a jade flash and a ring; 0.5 s.
  E.b09e_link = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b09e_link",
      comment = "B09 E mind burst start at him: jade flash, ring, motes, 0.5 s.",
      props = { "Color Tint = (0.3, 1.0, 0.55, 1.0)" },
      dur = 0.7,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Jade flash 150 cm.", material = "gen_glow", life = 0.2, z = 110, camera = 40, from = 110, to = 160, color = c(JADE, 0.8, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 50 -> 200 cm.", material = "gen_shock", life = 0.25, from = 50, to = 200, ease = "out", z = 4, color = c(JADE, 0.8, fade) }),
        L.sparks({ name = "NE_Motes", comment = "8 motes.", count = 8, z = 110, radius = 20, speed = { 100, 250 }, up = 60, drag = 2.5, life = { 0.2, 0.35 }, size = { 5, 22 },
          color = c(JADE, 1.3, fade), camera = 40 }),
      },
    })
  end

  -- `b09e_burst_glow` (the burst mark on the target). A jade mana swirl round it; loops.
  E.b09e_mark = function(L)
    return L.system({
      name = "NS_gen_b09e_mark",
      comment = "B09 E mind burst mark: jade mana swirl at its feet, rising motes; loops.",
      props = { "Color Tint = (0.3, 1.0, 0.55, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 240.0)",
      emitters = {
        L.emitter({ name = "NE_Swirl", comment = "Swirl 150 cm.", material = "gen_swirl", life = 1.0, rate = 1.5, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 200.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 150.0 * %s };"):format(L.S), L.color(c(JADE, 0.7, "0.7 * " .. PULSE)) } }),
        L.sparks({ name = "NE_Motes", comment = "5 motes a second rising.", rate = 5, loop = "Infinite", z = 20, shape = "ring", radius = 50, speed = { 5, 15 }, up = 150, drag = 1.0,
          life = { 0.5, 0.8 }, size = { 5, 20 }, color = c(JADE, 1.2, L.FADE), camera = 25 }),
      },
    })
  end

  -- `b09e_pulse` (each burst pulse on the target, radius 400). Lean: a deep-blue flash and a ring to the 400 edge;
  -- 0.5 s.
  E.b09e_pulse = function(L)
    local fade = L.FADE
    local edge = radius(400) * 2
    return L.system({
      name = "NS_gen_b09e_pulse",
      comment = "B09 E mind burst pulse: deep-blue flash, ring to the 400 edge, 0.5 s; lean.",
      props = { "Color Tint = (0.09, 0.45, 1.0, 1.0)" },
      dur = 0.7,
      bounds = ("box(%s, %s, -20.0, %s, %s, 260.0)"):format(-edge / 2 - 80, -edge / 2 - 80, edge / 2 + 80, edge / 2 + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 160 cm.", material = "gen_glow", life = 0.18, z = 100, camera = 40, from = 120, to = 170, color = c(DEEP, 0.8, fade) }),
        L.ground({ name = "NE_Wave", comment = "Ring 80 cm -> the edge.", material = "gen_shock", life = 0.35, from = 80, to = edge, ease = "out", z = 5, color = c(DEEP, 0.8, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b09r_shield` (R 實念之盾 toggle on him). A faint jade shield round him; loops.
  E.b09r_shield = function(L)
    return L.system({
      name = "NS_gen_b09r_shield",
      comment = "B09 R shield of will: faint jade shield round him, ring at his feet; loops.",
      props = { "Color Tint = (0.3, 1.0, 0.55, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Shield", comment = "Shield 190 cm.", material = "gen_shield", life = 1.0, rate = 2, loop = "Infinite", z = 100, camera = 30, from = 185, to = 195, color = c(JADE, 0.5, "0.6 * " .. PULSE) }),
        L.ground({ name = "NE_Ring", comment = "Ring 130 cm.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 125, to = 135, z = 4, color = c(JADE, 0.6, "0.5 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b09t_flash` (T 心靈壓制 at the point after the delay, radius 700). The mind blast: a jade-blue flash, a ring to
  -- the 700 edge and motes thrown out; 0.8 s.
  E.b09t_blast = function(L)
    local fade = L.FADE
    local r = radius(700)
    local edge = r * 2
    return L.system({
      name = "NS_gen_b09t_blast",
      comment = "B09 T mind suppression: jade-blue flash, ring to the 700 edge, motes thrown out, 0.8 s.",
      props = { "Color Tint = (0.3, 1.0, 0.55, 1.0)" },
      dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 360.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 320 cm.", material = "gen_glow", life = 0.22, z = 100, camera = 40, from = 240, to = 340, color = c(JADE, 0.8, fade) }),
        L.ground({ name = "NE_Wave", comment = "Ring 150 cm -> the edge.", material = "gen_shock", life = 0.4, from = 150, to = edge, ease = "out", z = 5, color = c(DEEP, 0.9, fade) }),
        L.sparks({ name = "NE_Motes", comment = "20 motes thrown out.", count = 20, z = 80, shape = "ring", radius = 80, speed = { 500, 900 }, up = 100, drag = 2.0, life = { 0.3, 0.5 },
          size = { 6, 28 }, color = c(JADE, 1.4, fade), camera = 30 }),
      },
    })
  end
end
