-- B22 太原雪齋's own effects (docs/character_pipeline/packages/taigen_sessai/v3.lua): the Imagawa monk-strategist
-- who speaks with the forest. Only his awakened tree has a look of its own: a watchful bird spirit circling over it.
-- Soft forest green with a gold eye. Same units and rules as effects.lua (hero centimetres, User.Scale). Many trees can
-- be awake at once, so it is lean.
return function(E)
  local PULSE = "sin(3.1416 * Particles.NormalizedAge)"
  local LEAF = { 1.0, 2.5, 1.2 }
  local EYE = { 2.7, 2.2, 0.8 }
  local function c(col, k, a) return ("float4(%s, %s, %s, %s)"):format(col[1] * k, col[2] * k, col[3] * k, a) end

  -- `b22dbirda` (D awakened tree, until it is cut down). A bird spirit circling over the tree: a gold eye glint
  -- orbiting with a leaf trail and a faint green ring at its foot; loops, lean.
  E.b22d_bird = function(L)
    return L.system({
      name = "NS_gen_b22d_bird",
      comment = "B22 D awakened tree: gold bird-spirit glint circling over it, leaf trail, faint green ring; loops, lean.",
      props = { "Color Tint = (0.4, 1.0, 0.45, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-200.0, -200.0, -20.0, 200.0, 200.0, 450.0)",
      emitters = {
        L.emitter({ name = "NE_Bird", comment = "Gold glint circling 90 cm out at 360 cm.", material = "gen_star", life = 1.0, count = 1, dur = 1.0, loop = "Infinite", camera = 30,
          update = { ("Position Particles.Position = hlsl { float3(cos(Particles.Age * 2.5) * 90.0, sin(Particles.Age * 2.5) * 90.0, 360.0) * %s };"):format(L.S),
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 45.0 * %s };"):format(L.S), L.color(c(EYE, 1.2, "1.0")) } }),
        L.sparks({ name = "NE_Leaves", comment = "4 leaves a second drifting down.", rate = 4, loop = "Infinite", z = 340, radius = 90, speed = { 5, 15 }, up = -60, drag = 0.5, life = { 0.8, 1.2 },
          size = { 6, 16 }, color = c(LEAF, 1.0, L.FADE), camera = 20 }),
        L.ground({ name = "NE_Ring", comment = "Ring 150 cm.", material = "gen_ring", life = 1.0, rate = 1.2, loop = "Infinite", from = 145, to = 155, z = 4, color = c(LEAF, 0.5, "0.5 * " .. PULSE) }),
      },
    })
  end
end
