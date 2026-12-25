-- B05 毛利元就's own effects (docs/character_pipeline/packages/mori_motonari/v3.lua): the lord of the western lands
-- as a caller of thunder: chain lightning, heaven's thunderstrike, the lesson of the three arrows and 「氣霸西國」.
-- Blue-white thunder for the lightning, Mori gold for the three arrows, white glare for the blinding. Same units and
-- rules as effects.lua (hero centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres.
-- Stuns keep the shared stun; spell_hint marks the ultimate's areas for everyone. Cues carrying `to` (the chain arc,
-- the chain cast) are drawn at their source only.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local THUNDER = { 1.4, 1.8, 2.9 }
  local GOLD = { 2.7, 2.0, 0.6 }
  local GLARE = { 2.6, 2.5, 2.2 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function disc(L, r)
    return ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s, DiscCoverage = 1.0);"):format(L.num(r))
  end
  local function burst(L, name, comment, col, size, sparks, bolt)
    local fade = L.FADE
    local extra = bolt and L.glow({ name = "NE_Bolt", comment = ("Bolt %d cm."):format(bolt), material = "gen_bolt", life = 0.16, z = 120, camera = 45, from = bolt * 0.9, to = bolt,
      spin = true, color = c(col, 1.3, fade) }) or nil
    return L.system({
      name = name, comment = comment,
      props = { ("Color Tint = (%s, %s, %s, 1.0)"):format(col[1] / 3, col[2] / 3, col[3] / 3) },
      dur = 0.7,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = ("Flash %d cm."):format(size), material = "gen_glow", life = 0.18, z = 110, camera = 40, from = size * 0.7, to = size, color = c(col, 1.0, fade) }),
        L.sparks({ name = "NE_Sparks", comment = ("%d sparks."):format(sparks), count = sparks, z = 110, radius = 20, speed = { 150, 380 }, up = 80, drag = 2.5, life = { 0.15, 0.3 },
          size = { 5, 26 }, color = c(col, 1.4, fade), camera = 40 }),
        extra,
      },
    })
  end
  local function strike(L, name, comment, col, tall)
    local fade = L.FADE
    return L.system({
      name = name, comment = comment,
      props = { ("Color Tint = (%s, %s, %s, 1.0)"):format(col[1] / 3, col[2] / 3, col[3] / 3) },
      dur = 0.7,
      bounds = ("box(-200.0, -200.0, -20.0, 200.0, 200.0, %s)"):format(tall + 100),
      emitters = {
        L.emitter({ name = "NE_Bolt", comment = ("Bolt %d cm tall."):format(tall), material = "gen_bolt", life = 0.18, count = 1, dur = 0.7, camera = 30, spawn = { L.pos(0, 0, tall / 2) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * %s };"):format(L.num(tall * 0.15), L.num(tall), L.S), L.color(c(col, 1.5, fade)) } }),
        L.glow({ name = "NE_Flash", comment = "Flash 180 cm.", material = "gen_glow", life = 0.15, z = 80, camera = 40, from = 140, to = 200, color = c(col, 0.9, fade) }),
        L.sparks({ name = "NE_Sparks", comment = "8 sparks.", count = 8, z = 30, radius = 20, speed = { 200, 450 }, up = 150, drag = 2.5, life = { 0.15, 0.3 }, size = { 5, 26 },
          color = c(col, 1.4, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b05w_cast` (Q 鏈鎖閃電 cast, sent at him toward the target) and `b05w_arc` (each bounce, sent at where it leaves,
  -- toward the next, User.To). The cast is a blue-white crackling burst at him; the bounce a jagged bolt from one foe to
  -- the next (S-031, 2026-12-25).
  E.b05w_cast = function(L) return burst(L, "NS_gen_b05w_cast", "B05 Q chain lightning cast at him: bolt, bright blue-white flash, sparks, 0.5 s. No ring (vfx shape inventory 2026-11-12).", THUNDER, 230, 14, 210) end
  E.b05w_arc = function(L)
    return require("fx_gen.links").lightning(L, { name = "NS_gen_b05w_arc", comment = "B05 Q chain bounce: a jagged blue-white bolt from one foe to the next, a flash at both ends, 0.32 s. No ring.",
      tint = { 0.6, 0.75, 1.0 }, body = { 1.6, 1.75, 1.8 }, glow = { 0.45, 0.75, 1.8 }, amp = 42 })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b05e_precast` (W 天雷擊 wind-up on him) and `b05e_cast` (release). Thunder gathering over his head: a blue glow
  -- up high and crackles; then a bright release flash.
  E.b05e_precast = function(L)
    return L.system({
      name = "NS_gen_b05e_precast",
      comment = "B05 W thunderstrike wind-up: blue glow gathering over his head, crackles, 0.8 s.",
      props = { "Color Tint = (0.55, 0.6, 1.0, 1.0)" },
      dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 400.0)",
      emitters = {
        L.glow({ name = "NE_Glow", comment = "Glow 60 -> 160 cm over his head.", material = "gen_glow", life = 0.8, z = 260, camera = 30, from = 60, to = 160, color = c(THUNDER, 0.7, PULSE) }),
        L.sparks({ name = "NE_Crackle", comment = "12 crackles a second.", rate = 12, dur = 0.8, z = 260, radius = 50, speed = { 80, 200 }, drag = 3.0, life = { 0.1, 0.2 }, size = { 5, 28 },
          color = c(THUNDER, 1.4, L.FADE), camera = 30 }),
      },
    })
  end
  E.b05e_cast = function(L) return burst(L, "NS_gen_b05e_cast", "B05 W thunderstrike release at him: blue-white flash, ring, sparks, 0.5 s.", THUNDER, 200, 12) end

  -- `b05e_bolt` (each enemy struck, within 1200). A thunderbolt from the sky; 0.5 s.
  E.b05e_bolt = function(L) return strike(L, "NS_gen_b05e_bolt", "B05 W thunderstrike: bolt from the sky, flash, sparks, 0.5 s. No ring (vfx shape inventory 2026-11-12).", THUNDER, 600) end

  -- `b05e_wrath` (the thunderstrike debuff). Lean: small blue crackles round the head; loops.
  E.b05e_wrath = function(L)
    return L.system({
      name = "NS_gen_b05e_wrath",
      comment = "B05 W heaven's wrath debuff: small blue crackles round the head; loops, lean.",
      props = { "Color Tint = (0.55, 0.6, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 280.0)",
      emitters = {
        L.sparks({ name = "NE_Crackle", comment = "6 crackles a second.", rate = 6, loop = "Infinite", z = 180, radius = 40, speed = { 60, 150 }, up = 20, drag = 3.0, life = { 0.1, 0.2 },
          size = { 5, 24 }, color = c(THUNDER, 1.3, L.FADE), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b05r_armor_glow` (E 三矢之訓 on every ally, the whole map). Very lean: a faint gold glow on the body and a
  -- mote rising now and then; loops (no ring: vfx shape inventory 2026-11-12).
  E.b05r_armor = function(L)
    return L.system({
      name = "NS_gen_b05r_armor",
      comment = "B05 E three arrows armour: faint gold body glow, a mote rising now and then; loops, very lean. No ring.",
      props = { "Color Tint = (1.0, 0.8, 0.35, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Body", comment = "Faint gold glow 140 cm on the body.", material = "gen_glow", life = 1.0, rate = 1.5, loop = "Infinite", z = 100, camera = 30,
          from = 135, to = 145, color = L.tint(0.5, "0.5 * sin(3.1416 * Particles.NormalizedAge)") }),
        L.sparks({ name = "NE_Rise", comment = "2 gold motes a second rising.", rate = 2, loop = "Infinite", shape = "ring", radius = 40, z = 30, speed = { 5, 10 }, up = 200, drag = 0.8,
          life = { 0.5, 0.7 }, size = { 6, 20 }, color = L.tint(1.6, "(1.0 - Particles.NormalizedAge)"), camera = 25 }),
      },
    })
  end

  -- `b05r_bolt` (the three arrows strike the target). A gold arrow of light from the sky; 0.5 s.
  E.b05r_bolt = function(L) return strike(L, "NS_gen_b05r_bolt", "B05 E three arrows strike: gold bolt from the sky, flash, sparks, 0.5 s. No ring (vfx shape inventory 2026-11-12).", GOLD, 500) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b05t_burst` (R 氣霸西國 at the point, radius 800). The western domination: a huge flash, a ring to the 800 edge,
  -- eight bolts across the area and crackles; 0.9 s.
  E.b05t_burst = function(L)
    local fade = L.FADE
    local r = radius(800)
    local edge = r * 2
    return L.system({
      name = "NS_gen_b05t_burst",
      comment = "B05 R domination of the west: huge flash, ring to the 800 edge, eight bolts across the area, crackles, 0.9 s.",
      props = { "Color Tint = (0.55, 0.6, 1.0, 1.0)" },
      dur = 1.1,
      bounds = ("box(%s, %s, -20.0, %s, %s, 800.0)"):format(-r - 80, -r - 80, r + 80, r + 80),
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 400 cm.", material = "gen_glow", life = 0.25, z = 100, camera = 40, from = 300, to = 420, color = c(THUNDER, 0.8, fade) }),
        L.ground({ name = "NE_Wave", comment = "Ring 200 cm -> the edge.", material = "gen_shock", life = 0.4, from = 200, to = edge, ease = "out", z = 5, color = c(THUNDER, 0.9, fade) }),
        L.emitter({ name = "NE_Bolts", comment = "8 bolts across the area.", material = "gen_bolt", life = 0.2, count = 8, dur = 1.1, camera = 30, spawn = { L.pos(0, 0, 300), disc(L, r * 0.75) },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(80.0, 600.0) * %s };"):format(L.S), L.color(c(THUNDER, 1.5, fade)) } }),
        L.sparks({ name = "NE_Crackle", comment = "20 crackles across the area.", count = 20, z = 40, shape = "ring", radius = r * 0.5, speed = { 100, 300 }, up = 150, drag = 2.5,
          life = { 0.2, 0.4 }, size = { 6, 30 }, color = c(THUNDER, 1.4, fade), camera = 30 }),
      },
    })
  end

  -- `b05t_blinding_light` (the blind, 5 s). Lean: a white glare flickering at the eyes; loops.
  E.b05t_blind = function(L)
    return L.system({
      name = "NS_gen_b05t_blind",
      comment = "B05 R blind: white glare flickering at the eyes; loops, lean.",
      props = { "Color Tint = (1.0, 0.8, 0.35, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-100.0, -100.0, -20.0, 100.0, 100.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Glare", comment = "Glare 60 cm at the head.", material = "gen_star", life = 0.5, rate = 3, loop = "Infinite", z = 190, camera = 40, from = 40, to = 70, spin = true,
          color = c(GLARE, 0.9, PULSE) }),
      },
    })
  end
end
