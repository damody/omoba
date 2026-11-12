-- A33 本多正信's own effects (docs/character_pipeline/packages/honda_masanobu/v3.lua): Ieyasu's schemer as a dark
-- caller of the dead: a ghost's stride and a mark that deepens wounds (his summoning and aura carry no visible cue).
-- Ghost violet for the stride, a cold blue for the mark. Same units and rules as effects.lua (hero centimetres,
-- User.Scale).
return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local GHOST = { 1.5, 0.6, 2.7 }
  local MARK = { 0.6, 1.2, 2.8 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end

  -- `a33e_ghost_glow` (E 鬼軀之步: faster, and shrugs off heavy hits). The ghost's stride: a dim violet shroud, ghost
  -- wisps trailing behind him and a faint swirl at his feet; loops.
  E.a33e_ghost = function(L)
    return L.system({
      name = "NS_gen_a33e_ghost",
      comment = "A33 E ghost stride: dim violet shroud, ghost wisps trailing behind, faint swirl at the feet; loops.",
      props = { "Color Tint = (0.6, 0.25, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 260.0)",
      emitters = {
        L.glow({ name = "NE_Shroud", comment = "Shroud 160 cm.", material = "gen_glow", life = 1.0, rate = 2, loop = "Infinite", z = 100, camera = 30, from = 150, to = 170, color = c(GHOST, 0.4, "0.7 * " .. PULSE) }),
        L.sparks({ name = "NE_Trail", comment = "10 ghost wisps a second left behind.", rate = 10, loop = "Infinite", world = true, z = 90, radius = 40, speed = { 5, 15 }, up = 40, drag = 1.0,
          life = { 0.4, 0.6 }, size = { 15, 40 }, material = "gen_smoke", color = c(GHOST, 0.7, L.FADE), camera = 15 }),
        L.emitter({ name = "NE_Swirl", comment = "Swirl 130 cm.", material = "gen_swirl", life = 1.0, rate = 1.5, loop = "Infinite", face = "ground", spawn = { L.pos(0, 0, 4) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * 160.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 130.0 * %s };"):format(L.S), L.color(c(GHOST, 0.6, "0.6 * " .. PULSE)) } }),
      },
    })
  end

  -- `a33t_mark_glow` (R 傷害加深: armour cut and revealed). The mark: a cold blue cracked sigil above the head and a
  -- blue ring at the feet; loops.
  E.a33t_mark = function(L)
    return L.system({
      name = "NS_gen_a33t_mark",
      comment = "A33 R deepen wounds mark: cold blue sigil above the head, blue ring at the feet; loops.",
      props = { "Color Tint = (0.3, 0.65, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Sigil", comment = "Sigil 70 cm above the head.", material = "gen_sigil", life = 1.0, rate = 1.5, loop = "Infinite", camera = 30, spawn = { L.pos(0, 0, 240) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * -60.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 70.0 * %s };"):format(L.S), L.color(c(MARK, 1.0, "0.8 * " .. PULSE)) } }),
        L.ground({ name = "NE_Ring", comment = "Ring 110 cm.", material = "gen_ring", life = 1.0, rate = 1.5, loop = "Infinite", from = 105, to = 115, z = 4, color = c(MARK, 0.8, "0.6 * " .. PULSE) }),
      },
    })
  end
end
