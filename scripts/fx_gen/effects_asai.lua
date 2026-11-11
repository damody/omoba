-- B08 淺井長政's own effects (docs/character_pipeline/packages/asai_nagamasa/v3.lua): a one-stroke iai swordsman
-- (一刀). Cold steel blue, thin bright cut lines, crescent fang waves. Same units and rules as effects.lua (hero
-- centimetres, User.Scale); a radius of R game units is R * 100 / 78 hero centimetres.
local function radius(units) return units * 100 / 78 end

return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local SOLVE = "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);"
  local SPIN = "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };"
  local BLUE = { 0.6, 1.3, 3.0 }
  local WHITE = { 2.4, 2.8, 3.4 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end
  local function sphere(L, r)
    return ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(L.num(r))
  end

  -- A flying fang wave (b08w_fang, b08d_fang, b08t_sky_fang; loops while it flies, faces its motion so +X is ahead):
  -- a crescent lying flat across its path, a second fainter one, a bright cut line on its front edge, blue streaks
  -- and sparks left behind in the world. w is the wave's width across the path in hero-cm.
  local function fang(L, name, comment, w)
    local h = w * 0.55
    return L.system({
      name = name, comment = comment,
      props = { "Color Tint = (0.3, 0.55, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = ("box(%s, %s, -50.0, %s, %s, 300.0)"):format(-w - 300, -w - 300, w + 300, w + 300),
      emitters = {
        L.emitter({ name = "NE_Crescent", comment = "Crescent " .. L.num(w) .. " cm across the path, flat, curving forward.", material = "gen_crescent", life = 0.08, rate = 30,
          loop = "Infinite", face = "ground",
          spawn = { L.pos(0, 0, 60), "float Particles.SpriteRotation = -45.0;" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * %s };"):format(L.num(h), L.num(w), L.S), L.color(c(BLUE, 1.2, "1.0")) } }),
        L.emitter({ name = "NE_Edge", comment = "Bright cut line on the front edge.", material = "gen_iai", life = 0.06, rate = 30, loop = "Infinite", face = "ground",
          spawn = { L.pos(h * 0.3, 0, 62), "float Particles.SpriteRotation = -45.0;" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * %s };"):format(L.num(w * 0.08), L.num(w * 0.9), L.S), L.color(c(WHITE, 1.0, "1.0")) } }),
        L.glow({ name = "NE_Glow", comment = "Soft blue glow under the wave.", material = "gen_glow", life = 0.08, rate = 25, loop = "Infinite", z = 60, camera = 10,
          from = w * 0.7, to = w * 0.65, color = c(BLUE, 0.4, "0.6") }),
        L.emitter({ name = "NE_Streaks", comment = "Blue streaks left behind across the wave's width.", material = "gen_streak", life = { 0.2, 0.3 }, rate = 50, loop = "Infinite",
          world = true, face = "ground",
          spawn = { L.pos(0, 0, 55), sphere(L, w * 0.35),
            "float Particles.SpriteRotation = 90.0;" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(10.0, %s) * (1.0 - Particles.NormalizedAge) * %s };"):format(L.num(h * 0.5), L.S),
            L.color(c(BLUE, 1.4, "0.8 * " .. L.FADE)) } }),
        L.sparks({ name = "NE_Sparks", comment = "Sparks left behind.", rate = 25, loop = "Infinite", world = true, z = 60, radius = w * 0.3, speed = { 30, 120 }, up = 80, drag = 2.0,
          life = { 0.2, 0.35 }, size = { 5, 22 }, color = c(WHITE, 1.2, L.FADE) }),
      },
    })
  end
  E.b08w_fang = function(L) return fang(L, "NS_gen_b08w_fang", "B08 Q fang wave: flat crescent 450 cm across, cut line on its edge, streaks and sparks left behind; loops.", radius(175) * 2) end
  E.b08t_sky_fang = function(L) return fang(L, "NS_gen_b08t_sky_fang", "B08 R sky fang: a huge flat crescent 1280 cm across, cut line, streaks and sparks; loops.", radius(500) * 2) end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b08_blade_glow` (at the caster as Q, E or R begins: he lays his hand on the blade). The iai draw: a thin glint
  -- running across at hip height, a small flash and a cold ring at his feet; 0.4 s.
  E.b08_iai_draw = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b08_iai_draw",
      comment = "B08 iai draw: thin glint across at hip height, small flash, cold floor ring, 0.4 s.",
      props = { "Color Tint = (0.3, 0.55, 1.0, 1.0)" },
      dur = 0.6,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 260.0)",
      emitters = {
        L.emitter({ name = "NE_Glint", comment = "Thin glint 260 cm across at hip height.", material = "gen_iai", life = 0.14, dur = 0.6, camera = 50,
          spawn = { L.pos(20, 0, 90), "float Particles.SpriteRotation = 80.0;" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(30.0, lerp(80.0, 260.0, saturate(Particles.NormalizedAge * 3.0))) * %s };"):format(L.S),
            L.color(c(WHITE, 1.2, L.FADE)) } }),
        L.glow({ name = "NE_Flash", comment = "Small blue flash 120 cm.", material = "gen_glow", life = 0.12, z = 90, camera = 40, from = 90, to = 140, color = c(BLUE, 0.8, fade) }),
        L.ground({ name = "NE_Ring", comment = "Cold ring 80 -> 220 cm.", material = "gen_ring", life = 0.3, from = 80, to = 220, ease = "out", z = 4, color = c(BLUE, 0.8, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b08w_hit_sound` / `b08d_hit_sound` (a fang wave cutting through a unit): one clean stroke. A long thin cut line
  -- through him, a blue flash and steel shards; 0.3 s.
  E.b08_cut_hit = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b08_cut_hit",
      comment = "B08 fang cuts through: long thin cut line, blue flash, steel shards, 0.3 s.",
      props = { "Color Tint = (0.3, 0.55, 1.0, 1.0)" },
      dur = 0.5,
      bounds = "box(-260.0, -260.0, -20.0, 260.0, 260.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Cut", comment = "Cut line 360 cm through him.", material = "gen_iai", life = 0.14, dur = 0.5, camera = 55,
          spawn = { L.pos(0, 0, 100), "float Particles.SpriteRotation = hlsl { 40.0 + Particles.MaterialRandom * 100.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(50.0, 360.0) * %s };"):format(L.S), L.color(c(WHITE, 1.3, fade)) } }),
        L.glow({ name = "NE_Flash", comment = "Blue flash 160 cm.", material = "gen_glow", life = 0.12, z = 100, camera = 40, from = 130, to = 190, color = c(BLUE, 0.9, fade) }),
        L.sparks({ name = "NE_Shards", comment = "10 steel shards.", count = 10, z = 100, radius = 10, speed = { 350, 700 }, drag = 5.0, life = { 0.12, 0.22 }, size = { 6, 36 },
          color = c(WHITE, 1.4, fade), camera = 45 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b08e_mana_burn` (E 一刀．閃瞬, at the target he blinks to: stun, damage, mana burned). A blue X cut, a dark core,
  -- blue mana fire torn up out of him, a floor shock ring; 0.5 s.
  E.b08e_flash_cut = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b08e_flash_cut",
      comment = "B08 E flash cut: blue X cut, dark core, blue mana fire torn up, floor shock ring, 0.5 s.",
      props = { "Color Tint = (0.3, 0.5, 1.0, 1.0)" },
      dur = 0.8,
      bounds = "box(-280.0, -280.0, -20.0, 280.0, 280.0, 360.0)",
      emitters = {
        L.glow({ name = "NE_Core", comment = "Dark core 160 cm.", material = "shade", life = 0.24, z = 100, camera = 40, from = 150, to = 180, sort = -1,
          color = L.rgb(0.0, 0.01, 0.05, "0.8 * " .. fade) }),
        L.emitter({ name = "NE_Cross", comment = "Blue X cut 280 cm.", material = "gen_cut_cross", life = 0.18, dur = 0.8, camera = 55,
          spawn = { L.pos(0, 0, 100), "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 90.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(220.0, 300.0, Particles.NormalizedAge) * %s };"):format(L.S), L.color(c(WHITE, 1.1, fade)) } }),
        L.emitter({ name = "NE_Mana", comment = "10 blue mana flames torn up out of him.", material = "gen_flame", life = { 0.35, 0.5 }, count = 10, dur = 0.8, camera = 35,
          spawn = { L.pos(0, 0, 80), sphere(L, 30), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 380.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(110.0, 40.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color(c(BLUE, 0.8, "0.9 * " .. fade)) } }),
        L.ground({ name = "NE_Shock", comment = "Floor shock ring 80 -> 340 cm.", material = "gen_shock", life = 0.3, from = 80, to = 340, ease = "out", z = 4, color = c(BLUE, 0.9, fade) }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b08r_soul_shield` (活心．魂 passive: the status after each ability or item, more attack and less damage taken) and
  -- `b08r_soul_shield_burst` (when it bursts). The living soul: a faint blue spirit shell and blue wisps rising off
  -- him; the burst is a ring of blue light and wisps flung out.
  E.b08r_soul = function(L)
    return L.system({
      name = "NS_gen_b08r_soul",
      comment = "B08 living soul status: faint blue spirit shell, blue wisps rising; loops.",
      props = { "Color Tint = (0.3, 0.55, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-220.0, -220.0, -20.0, 220.0, 220.0, 340.0)",
      emitters = {
        L.glow({ name = "NE_Shell", comment = "Blue spirit shell 250 cm.", material = "gen_shield", life = 0.8, rate = 2.5, loop = "Infinite", z = 100, camera = -20, from = 245, to = 260,
          color = c(BLUE, 0.45, "0.5 * " .. PULSE) }),
        L.sparks({ name = "NE_Wisps", comment = "8 blue wisps a second rising.", rate = 8, loop = "Infinite", shape = "ring", radius = 50, z = 30, speed = { 5, 20 }, up = 260, drag = 1.0,
          life = { 0.4, 0.7 }, size = { 8, 60 }, color = c(BLUE, 1.6, L.FADE), camera = 25 }),
      },
    })
  end
  E.b08r_soul_burst = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b08r_soul_burst",
      comment = "B08 living soul burst: blue flash, ring of light, wisps flung out, 0.4 s.",
      props = { "Color Tint = (0.3, 0.55, 1.0, 1.0)" },
      dur = 0.6,
      bounds = "box(-280.0, -280.0, -20.0, 280.0, 280.0, 300.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Blue flash 220 cm.", material = "gen_glow", life = 0.14, z = 100, camera = 40, from = 180, to = 260, color = c(BLUE, 0.9, fade) }),
        L.ground({ name = "NE_Ring", comment = "Ring 100 -> 320 cm.", material = "gen_shock", life = 0.3, from = 100, to = 320, ease = "out", z = 4, color = c(BLUE, 1.0, fade) }),
        L.sparks({ name = "NE_Wisps", comment = "14 wisps flung out.", count = 14, z = 100, radius = 20, speed = { 300, 600 }, up = 100, drag = 3.5, life = { 0.2, 0.35 }, size = { 6, 40 },
          color = c(WHITE, 1.2, fade), camera = 40 }),
      },
    })
  end

  -- -----------------------------------------------------------------------------------------------------------------
  -- `b08d_afterimage` (D 一刀．連牙斷空: an afterimage at each of the 18 spots round the target a fang flies from). A
  -- flicker of him there: a pale blue flash, a short cut line and a puff of blue mist; 0.35 s.
  E.b08d_afterimage = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_b08d_afterimage",
      comment = "B08 D afterimage: pale blue flash, short cut line, puff of blue mist, 0.35 s.",
      props = { "Color Tint = (0.3, 0.55, 1.0, 1.0)" },
      dur = 0.6,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Flash", comment = "Pale blue flash 180 cm tall.", material = "gen_glow", life = 0.16, z = 100, camera = 30, from = 150, to = 180, color = c(BLUE, 0.8, fade) }),
        L.emitter({ name = "NE_Cut", comment = "Short cut line 220 cm.", material = "gen_iai", life = 0.12, dur = 0.6, camera = 45,
          spawn = { L.pos(0, 0, 100), "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 180.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { float2(36.0, 220.0) * %s };"):format(L.S), L.color(c(WHITE, 1.1, fade)) } }),
        L.emitter({ name = "NE_Mist", comment = "3 puffs of blue mist.", material = "gen_smoke", life = { 0.3, 0.45 }, count = 3, dur = 0.6,
          spawn = { L.pos(0, 0, 80), sphere(L, 30), "AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, 80.0));", SPIN },
          update = { SOLVE, ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(80.0, 170.0, Particles.NormalizedAge) * %s };"):format(L.S),
            L.color("float4(0.35, 0.5, 0.85, 0.5 * " .. PULSE .. ")") } }),
      },
    })
  end
end
