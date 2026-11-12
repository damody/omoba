-- B32 上杉謙信's own effects (docs/character_pipeline/packages/uesugi_kenshin/v3.lua): the god of war: a frostbite
-- bolt, a frozen path, frost that bursts on those who strike him, a war god's brand and the Bishamonten avatar. Frost
-- blue-white for the ice, Bishamonten gold for the brand and the avatar. Same units and rules as effects.lua (hero
-- centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres. The kill message has no place
-- and no look. A `to` cue is drawn at its source.
return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local FROST = { 1.4, 2.2, 3.0 }
  local GOLD = { 2.8, 2.1, 0.7 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b32w_frostbite_projectile` (Q frost bolt in flight). An ice orb and a trail of frost; loops.
  E.b32w_bolt = function(L)
    return L.system({
      name = "NS_gen_b32w_bolt",
      comment = "B32 Q frostbite bolt in flight: ice orb, frost trail; loops.",
      props = { "Color Tint = (0.47, 0.73, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-250.0, -250.0, -50.0, 250.0, 250.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Orb", comment = "Ice orb 90 cm.", material = "gen_star", life = 0.08, rate = 20, loop = "Infinite", z = 110, camera = 35, from = 90, to = 90, spin = true, color = c(FROST, 1.0, "1.0") }),
        L.glow({ name = "NE_Glow", comment = "Glow 140 cm.", material = "gen_glow", life = 0.06, rate = 20, loop = "Infinite", z = 110, camera = 30, from = 140, to = 140, color = c(FROST, 0.5, "1.0") }),
        L.sparks({ name = "NE_Trail", comment = "14 frost motes a second left behind.", rate = 14, loop = "Infinite", world = true, z = 110, radius = 12, speed = { 5, 15 }, drag = 1.0,
          life = { 0.2, 0.35 }, size = { 6, 20 }, color = c(FROST, 1.2, L.FADE), camera = 20 }),
      },
    })
  end

  -- `b32w_frostbite` (Q stun) and `b32e_frozen` (W stun). An ice shell over it, a frost ring and drifting rime; loops.
  local function frozen(L, name, comment)
    return L.system({
      name = name, comment = comment,
      props = { "Color Tint = (0.47, 0.73, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-150.0, -150.0, -20.0, 150.0, 150.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Shell", comment = "Ice shell 180 cm.", material = "gen_shield", life = 1.0, rate = 2, loop = "Infinite", z = 90, camera = 30, from = 175, to = 185, color = c(FROST, 1.0, "0.9 * " .. PULSE) }),
        L.ground({ name = "NE_Ring", comment = "Frost ring 130 cm.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 125, to = 135, z = 4, color = c(FROST, 1.0, "0.8 * " .. PULSE) }),
        L.sparks({ name = "NE_Rime", comment = "5 rime flakes a second.", rate = 5, loop = "Infinite", z = 60, radius = 45, speed = { 5, 15 }, up = 60, drag = 1.0, life = { 0.5, 0.8 },
          size = { 5, 14 }, material = "gen_star", color = c(FROST, 1.2, L.FADE), camera = 25 }),
      },
    })
  end
  E.b32w_frozen = function(L) return frozen(L, "NS_gen_b32w_frozen", "B32 Q frostbite stun: ice shell, frost ring, rime; loops.") end
  E.b32e_frozen = function(L) return frozen(L, "NS_gen_b32e_frozen", "B32 W frozen stun: ice shell, frost ring, rime; loops.") end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b32e_ice_path` (W ice path from him to the point, drawn at him). Ice bursting from the ground: a frost wave, ice
  -- shards and a flash; 0.7 s.
  E.b32e_path = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b32e_path",
      comment = "B32 W ice path cast: frost flash, frost wave 80 -> 320 cm, ice shards thrust up, 0.7 s.",
      props = { "Color Tint = (0.47, 0.73, 1.0, 1.0)" },
      dur = 0.9,
      bounds = "box(-380.0, -380.0, -20.0, 380.0, 380.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Flash 180 cm.", material = "gen_glow", life = 0.2, z = 80, camera = 40, from = 140, to = 190, color = c(FROST, 0.8, fade) }),
        L.ground({ name = "NE_Wave", comment = "Frost wave 80 -> 320 cm.", material = "gen_crack", life = 0.45, from = 80, to = 320, ease = "out", z = 4, color = c(FROST, 1.0, fade) }),
        L.sparks({ name = "NE_Shards", comment = "14 ice shards thrust up.", count = 14, z = 20, shape = "ring", radius = 80, speed = { 80, 200 }, up = 380, drag = 2.0, life = { 0.35, 0.55 },
          size = { 8, 24 }, material = "gen_star", color = c(FROST, 1.2, fade), camera = 30 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b32r_frost_burst` (each foe within 650 when he is struck, many at once). Lean: a frost star and a small ring; 0.4 s.
  E.b32r_burst = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b32r_burst",
      comment = "B32 E frost burst on each foe: frost star, ring 40 -> 180 cm, 0.4 s; lean.",
      props = { "Color Tint = (0.47, 0.73, 1.0, 1.0)" },
      dur = 0.6,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Star", comment = "Frost star 140 cm.", material = "gen_star", life = 0.25, z = 100, camera = 40, from = 100, to = 150, spin = true, color = c(FROST, 1.3, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 40 -> 180 cm.", material = "gen_shock", life = 0.3, from = 40, to = 180, ease = "out", z = 4, color = c(FROST, 1.0, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b32d_brand` (the war god's brand on an enemy). A gold sigil turning over its head; loops, lean.
  E.b32d_brand = function(L)
    return L.system({
      name = "NS_gen_b32d_brand",
      comment = "B32 D war god's brand: gold sigil turning over its head; loops, lean.",
      props = { "Color Tint = (1.0, 0.75, 0.25, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Sigil", comment = "Sigil 140 cm over its head.", material = "gen_sigil", life = 1.0, rate = 1.5, loop = "Infinite", z = 240, camera = 30, from = 135, to = 145, spin = true,
          color = c(GOLD, 1.8, "1.0 * " .. PULSE) }),
        L.ground({ name = "NE_Ring", comment = "Gold ring 140 cm at its feet.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 135, to = 145, z = 4, color = c(GOLD, 1.4, "0.9 * " .. PULSE) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b32t_orb` (the Bishamonten avatar on him, 30 s). A gold halo behind him, four gold orbs circling him and a ring at
  -- his feet; loops.
  E.b32t_avatar = function(L)
    return L.system({
      name = "NS_gen_b32t_avatar",
      comment = "B32 R Bishamonten avatar: gold halo, 4 gold orbs circling, ring at his feet; loops.",
      props = { "Color Tint = (1.0, 0.75, 0.25, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-180.0, -180.0, -20.0, 180.0, 180.0, 320.0)",
      emitters = {
        L.glow({ name = "NE_Halo", comment = "Halo 200 cm.", material = "gen_ring", life = 1.0, rate = 2, loop = "Infinite", z = 170, camera = 20, from = 195, to = 205, color = c(GOLD, 0.9, "0.8 * " .. PULSE) }),
        L.emitter({ name = "NE_Orbs", comment = "4 orbs orbiting 80 cm out.", material = "gen_glow", life = 1.0, count = 4, dur = 1.0, loop = "Infinite", camera = 30,
          update = { ("Position Particles.Position = hlsl { float3(cos(float(Particles.UniqueID) * 1.5708 + Particles.Age * 3.0) * 80.0, sin(float(Particles.UniqueID) * 1.5708 + Particles.Age * 3.0) * 80.0, 120.0) * %s };"):format(L.S),
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 45.0 * %s };"):format(L.S), L.color(c(GOLD, 1.2, "1.0")) } }),
        L.ground({ name = "NE_Ring", comment = "Ring 150 cm.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 145, to = 155, z = 4, color = c(GOLD, 0.9, "0.7 * " .. PULSE) }),
      },
    })
  end
end
