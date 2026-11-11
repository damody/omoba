-- A12 大谷吉繼's own effects (docs/character_pipeline/packages/otani_yoshitsugu/v3.lua): the strategist of mystic
-- power: a flash of insight pushing enemies away, a piercing ward, an awe that slows, a stratagem that empowers the
-- next art, and a possession that unlocks the mystic arrow. Jade teal for his mystic power, pale silver for its
-- light, green for heal and blue for mana glints. Same units and rules as effects.lua (hero centimetres,
-- User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. Cues that carry `to` (a12f_hit,
-- a12f_streak) are drawn at their own position only.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local JADE = { 0.5, 2.4, 2.0 }
  local SILVER = { 2.2, 2.5, 2.6 }
  local HEAL = { 0.8, 2.6, 0.9 }
  local MANA = { 0.6, 1.2, 2.8 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end

  -- A burst of mystic light at the cue, `r` the real radius in hero cm: a flash, a jade sigil, a shock ring out to
  -- the edge and the edge held a moment, motes; `inward` closes the ring instead (the far flash pulls enemies in).
  local function burst(L, o)
    local fade = L.FADE
    local edge = o.r * 2
    return L.system({
      name = o.name, comment = o.comment,
      props = { "Color Tint = (0.4, 1.0, 0.85, 1.0)" },
      dur = 1.0,
      bounds = ("box(%s, %s, -20.0, %s, %s, 320.0)"):format(-o.r - 100, -o.r - 100, o.r + 100, o.r + 100),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Silver flash 200 cm.", material = "gen_glow", life = 0.15, z = 110, camera = 40, from = 150, to = 230, color = c(SILVER, 0.8, fade) }),
        L.emitter({ name = "NE_Sigil", comment = "Jade arcane sigil 0.5 of the edge, turning.", material = "gen_arcane", life = 0.6, count = 1, dur = 1.0, face = "ground", spawn = { L.pos(0, 0, 5) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 120.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * %s * %s };"):format(L.num(edge * 0.5), L.S), L.color(c(JADE, 0.9, PULSE)) } }),
        L.ground({ name = "NE_Wave", comment = o.inward and "Ring closing from the edge." or "Ring out to the edge.", material = "gen_shock", life = 0.35,
          from = o.inward and edge or 100, to = o.inward and 120 or edge, ease = "out", z = 6, color = c(JADE, 0.8, fade) }),
        L.ground({ name = "NE_Edge", comment = "Edge ring held.", material = "gen_ring", life = 0.5, at = o.inward and 0 or 0.25, from = edge * 0.96, to = edge, z = 7,
          color = c(JADE, 0.9, "saturate(4.0 * " .. fade .. ") * " .. fade) }),
        L.sparks({ name = "NE_Motes", comment = "16 jade motes.", count = 16, z = 60, shape = "ring", radius = o.inward and o.r * 0.8 or 60,
          speed = o.inward and { -500, -300 } or { 300, 600 }, up = 80, drag = 2.0, life = { 0.3, 0.5 }, size = { 8, 40 }, color = c(JADE, 1.3, fade), camera = 25 }),
      },
    })
  end

  -- `a12w_glow` (Q 智芒乍現 at him: pushes enemies within 500 away).
  E.a12w_flash = function(L) return burst(L, { name = "NS_gen_a12w_flash", r = radius(500),
    comment = "A12 Q flash of insight: silver flash, jade sigil, ring out to the 500 edge, motes, 0.8 s." }) end
  -- `a12w_hide_ring` (Q far version at the point: pulls enemies within 500 in).
  E.a12w_pull = function(L) return burst(L, { name = "NS_gen_a12w_pull", r = radius(500), inward = true,
    comment = "A12 Q far flash: silver flash, jade sigil, ring closing from the 500 edge, motes drawn in, 0.8 s." }) end
  -- `a12r_burst` (E 為智畏服 at the point, radius 400; 500 when empowered, the cue keeps 400).
  E.a12r_awe = function(L) return burst(L, { name = "NS_gen_a12r_awe", r = radius(400),
    comment = "A12 E awe of wisdom: silver flash, jade sigil, ring out to the 400 edge, motes, 0.8 s." }) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- Small glints on him or a unit: a flash, a few motes, a ring; lean (often).
  local function glint(L, o)
    local fade = L.FADE
    return L.system({
      name = o.name, comment = o.comment,
      props = { o.tint },
      dur = 0.6,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = o.size .. " cm flash.", material = o.material or "gen_glow", life = 0.18, z = o.z or 100, camera = 40, from = o.size * 0.7, to = o.size,
          spin = o.material == "gen_star", color = c(o.col, 1.0, fade) }),
        L.sparks({ name = "NE_Motes", comment = o.count .. " motes.", count = o.count, z = o.z or 100, radius = 30, speed = o.speed or { 40, 120 }, up = o.up or 120, drag = 1.5,
          life = { 0.25, 0.45 }, size = { 5, 24 }, color = c(o.col, 1.4, fade), camera = 30 }),
      },
    })
  end
  -- `a12w_burst` (each enemy the flash pushes).
  E.a12w_hit = function(L) return glint(L, { name = "NS_gen_a12w_hit", comment = "A12 Q push hit: jade flash, sparks, 0.4 s; lean.",
    tint = "Color Tint = (0.4, 1.0, 0.85, 1.0)", col = JADE, size = 130, count = 8, speed = { 200, 400 }, up = 40 }) end
  -- `a12d_stack` (a stratagem stack).
  E.a12d_stack = function(L) return glint(L, { name = "NS_gen_a12d_stack", comment = "A12 D stratagem stack: small jade glint over his head, 0.4 s; lean.",
    tint = "Color Tint = (0.4, 1.0, 0.85, 1.0)", col = JADE, size = 60, count = 4, z = 190, material = "gen_star", up = 60 }) end
  -- `a12e_heal_number` / `a12e_mana_number` (Q 玄能通貫's chance on attack: health or mana back).
  E.a12e_heal_glint = function(L) return glint(L, { name = "NS_gen_a12e_heal_glint", comment = "A12 W attack heal: green glint, motes rising, 0.4 s; lean.",
    tint = "Color Tint = (0.4, 1.0, 0.45, 1.0)", col = HEAL, size = 90, count = 6 }) end
  E.a12e_mana_glint = function(L) return glint(L, { name = "NS_gen_a12e_mana_glint", comment = "A12 W attack mana: blue glint, motes rising, 0.4 s; lean.",
    tint = "Color Tint = (0.3, 0.55, 1.0, 1.0)", col = MANA, size = 90, count = 6 }) end
  -- `a12f_hit` (the mystic arrow pierces a unit; has `to`, drawn at the unit).
  E.a12f_hit = function(L) return glint(L, { name = "NS_gen_a12f_hit", comment = "A12 F arrow hit: jade cut flash, sparks, 0.4 s; lean.",
    tint = "Color Tint = (0.4, 1.0, 0.85, 1.0)", col = JADE, size = 140, count = 8, material = "gen_cut_cross", speed = { 250, 500 }, up = 40 }) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a12d_ready` (the stratagem is full: the next art is empowered). A jade crown of light: a ring over his head, a
  -- star and motes rising; 0.8 s.
  E.a12d_ready = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a12d_ready",
      comment = "A12 D stratagem ready: jade ring over his head, star, motes rising, ring at the feet, 0.8 s.",
      props = { "Color Tint = (0.4, 1.0, 0.85, 1.0)" },
      dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 320.0)",
      emitters = {
        L.ground({ name = "NE_Crown", comment = "Jade ring 110 cm over his head.", material = "gen_ring", life = 0.6, from = 70, to = 115, ease = "out", z = 210, color = c(JADE, 1.2, PULSE) }),
        L.glow({ name = "NE_Star", comment = "Silver star 120 cm.", material = "gen_star", life = 0.25, z = 210, camera = 50, from = 80, to = 130, spin = true, color = c(SILVER, 1.0, fade) }),
        L.ground({ name = "NE_Feet", comment = "Jade ring 60 -> 200 cm at the feet.", material = "gen_shock", life = 0.35, from = 60, to = 200, ease = "out", z = 4, color = c(JADE, 0.7, fade) }),
        L.sparks({ name = "NE_Motes", comment = "12 motes rising.", count = 12, z = 40, shape = "ring", radius = 50, speed = { 5, 20 }, up = 260, drag = 1.0, life = { 0.4, 0.7 },
          size = { 6, 30 }, color = c(JADE, 1.4, fade), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a12e_vo` (W 玄能通貫 cast, and the mystic field under the ultimate). Jade power drawn up: a ring at his feet,
  -- jade streaks rising round him and a flash; 0.7 s.
  E.a12e_cast = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a12e_cast",
      comment = "A12 W mystic pierce cast: jade ring at his feet, streaks rising round him, flash, 0.7 s.",
      props = { "Color Tint = (0.4, 1.0, 0.85, 1.0)" },
      dur = 0.9,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 340.0)",
      emitters = {
        L.ground({ name = "NE_Ring", comment = "Jade ring 220 -> 120 cm.", material = "gen_ring", life = 0.4, from = 220, to = 120, ease = "out", z = 4, color = c(JADE, 1.0, fade) }),
        L.sparks({ name = "NE_Rise", comment = "16 jade streaks rising round him.", count = 16, z = 10, shape = "ring", radius = 60, speed = { 5, 20 }, up = 420, drag = 1.5, life = { 0.3, 0.5 },
          size = { 8, 60 }, color = c(JADE, 1.3, fade), camera = 20 }),
        L.glow({ name = "NE_Flash", comment = "Silver flash 160 cm.", material = "gen_glow", life = 0.15, z = 110, camera = 40, from = 120, to = 170, color = c(SILVER, 0.7, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a12r_vortex` (為智畏服 slow on enemies). Awed: a small jade swirl at the feet and a dim glint over the head;
  -- loops, lean.
  E.a12r_daze = function(L)
    return L.system({
      name = "NS_gen_a12r_daze",
      comment = "A12 E awe slow: small jade swirl at the feet, dim glints over the head; loops, lean.",
      props = { "Color Tint = (0.4, 1.0, 0.85, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 240.0)",
      emitters = {
        L.emitter({ name = "NE_Swirl", comment = "Jade swirl 120 cm.", material = "gen_swirl", life = 1.0, rate = 1, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 180.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 120.0 * %s };"):format(L.S), L.color(c(JADE, 0.6, PULSE)) } }),
        L.sparks({ name = "NE_Glints", comment = "3 glints a second over the head.", rate = 3, loop = "Infinite", z = 190, radius = 25, speed = { 5, 15 }, up = 20, drag = 1.0,
          life = { 0.4, 0.6 }, size = { 6, 20 }, material = "gen_star", color = c(JADE, 1.2, L.FADE), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a12f_arrow` (F 玄滅箭: the piercing arrow flying). A jade bolt of light with a silver core and a trail left
  -- behind; loops while it flies.
  E.a12f_arrow = function(L)
    return L.system({
      name = "NS_gen_a12f_arrow",
      comment = "A12 F mystic arrow: jade bolt with a silver core, trail left behind; loops.",
      props = { "Color Tint = (0.4, 1.0, 0.85, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-400.0, -400.0, -50.0, 400.0, 400.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Bolt", comment = "Jade bolt 120 cm.", material = "gen_glow", life = 0.06, rate = 25, loop = "Infinite", z = 80, camera = 30, from = 120, to = 120,
          color = c(JADE, 1.2, "1.0") }),
        L.glow({ name = "NE_Core", comment = "Silver core 50 cm.", material = "gen_star", life = 0.06, rate = 25, loop = "Infinite", z = 80, camera = 35, from = 50, to = 50,
          color = c(SILVER, 1.4, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "20 jade streaks a second left behind.", rate = 20, loop = "Infinite", world = true, z = 80, radius = 25, speed = { 5, 20 }, drag = 1.0,
          life = { 0.2, 0.35 }, size = { 8, 50 }, color = c(JADE, 1.2, L.FADE), camera = 20 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a12f_streak` (the arrow leaves him; has `to`, drawn at him only). A release flash: a jade flash, a silver ring
  -- and sparks; 0.4 s.
  E.a12f_release = function(L) return glint(L, { name = "NS_gen_a12f_release", comment = "A12 F arrow release: jade flash at him, sparks, 0.4 s.",
    tint = "Color Tint = (0.4, 1.0, 0.85, 1.0)", col = JADE, size = 150, count = 10, speed = { 150, 350 }, up = 60 }) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a12t_cast` (R 玄能附體 cast). Possessed: a jade pillar of light, a sigil at his feet and motes; 1.0 s.
  E.a12t_cast = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a12t_cast",
      comment = "A12 R mystic possession cast: jade pillar of light, sigil at his feet, ring, motes, 1.0 s.",
      props = { "Color Tint = (0.4, 1.0, 0.85, 1.0)" },
      dur = 1.3,
      bounds = "box(-320.0, -320.0, -20.0, 320.0, 320.0, 500.0)",
      emitters = {
        L.emitter({ name = "NE_Pillar", comment = "Jade pillar 140 x 420 cm.", material = "gen_streak", life = 0.6, count = 1, dur = 1.3, camera = 20, face = "axis", spawn = { L.pos(0, 0, 210) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(140.0 * (1.0 - 0.6 * Particles.NormalizedAge), 420.0) * %s };"):format(L.S), L.color(c(JADE, 1.0, PULSE)) } }),
        L.emitter({ name = "NE_Sigil", comment = "Jade arcane sigil 300 cm.", material = "gen_arcane", life = 0.9, count = 1, dur = 1.3, face = "ground", spawn = { L.pos(0, 0, 5) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 90.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(200.0, 300.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(JADE, 1.0, PULSE)) } }),
        L.ground({ name = "NE_Ring", comment = "Ring 80 -> 380 cm.", material = "gen_shock", life = 0.4, from = 80, to = 380, ease = "out", z = 6, color = c(JADE, 0.8, L.FADE) }),
        L.sparks({ name = "NE_Motes", comment = "20 motes rising.", count = 20, z = 40, shape = "ring", radius = 80, speed = { 10, 40 }, up = 380, drag = 1.0, life = { 0.5, 0.8 },
          size = { 8, 36 }, color = c(JADE, 1.4, fade), camera = 25 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `a12t_aura` (玄能附體 status on him for 20 s). Possessed: jade motes drifting up round him, a faint jade ring at
  -- his feet and silver glints; loops, lean.
  E.a12t_aura = function(L)
    return L.system({
      name = "NS_gen_a12t_aura",
      comment = "A12 R possession: jade motes drifting up round him, faint jade ring, silver glints; loops.",
      props = { "Color Tint = (0.4, 1.0, 0.85, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 320.0)",
      emitters = {
        L.sparks({ name = "NE_Motes", comment = "10 jade motes a second.", rate = 10, loop = "Infinite", z = 30, shape = "ring", radius = 55, speed = { 5, 15 }, up = 160, drag = 1.0,
          life = { 0.6, 0.9 }, size = { 8, 32 }, color = c(JADE, 1.2, L.FADE), camera = 25 }),
        L.ground({ name = "NE_Ring", comment = "Jade ring 150 cm.", material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", from = 145, to = 155, z = 4, color = c(JADE, 0.8, "0.55 * " .. PULSE) }),
        L.sparks({ name = "NE_Glints", comment = "3 silver glints a second.", rate = 3, loop = "Infinite", z = 120, radius = 50, speed = { 5, 15 }, up = 40, drag = 1.0, life = { 0.3, 0.5 },
          size = { 8, 26 }, material = "gen_star", color = c(SILVER, 1.2, L.FADE), camera = 30 }),
      },
    })
  end
end
