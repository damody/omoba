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
        require("fx_gen.kit").foot(L, 170, GHOST),
        L.sparks({ name = "NE_Trail", comment = "10 ghost wisps a second left behind.", rate = 10, loop = "Infinite", world = true, z = 90, radius = 40, speed = { 5, 15 }, up = 40, drag = 1.0,
          life = { 0.4, 0.6 }, size = { 15, 40 }, material = "gen_proc_gunpowder_haze", color = c(require("fx_gen.kit").peak(GHOST, 1.8), 1.0, L.FADE), camera = 15 }),
        -- 2026-12-26: a ghost pacing round him tells it from the other violet states by shape, standing still or running.
        L.emitter({ name = "NE_Steps", comment = "5 ghost footprints a second, left and right in turn, walking a 95 cm circle round him and fading in 1.8 s. Particle 2n is the heel of step n, 2n + 1 its sole; toes point the way it walks.", material = "gen_dark_flat", life = 1.8, rate = 10, loop = "Infinite", face = "ground",
          spawn = { "float Particles.Step = hlsl { floor(float(Particles.UniqueID) * 0.5) };", "float Particles.Sole = hlsl { frac(float(Particles.UniqueID) * 0.5) < 0.25 ? 0.0 : 1.0 };",
            ("Position Particles.Position = hlsl { (float3(cos(Particles.Step * 0.48), sin(Particles.Step * 0.48), 0.0) * (frac(Particles.Step * 0.5) < 0.25 ? 82.0 : 108.0) + float3(-sin(Particles.Step * 0.48), cos(Particles.Step * 0.48), 0.0) * lerp(-15.0, 9.0, Particles.Sole) + float3(0.0, 0.0, 5.0)) * %s };"):format(L.S),
            "float Particles.SpriteRotation = hlsl { Particles.Step * 27.502 + 90.0 };" },
          update = { ("Vector2 Particles.SpriteSize = hlsl { lerp(float2(17.0, 17.0), float2(23.0, 34.0), Particles.Sole) * %s };"):format(L.S), L.color("float4(0.20, 0.05, 0.42, 0.95 * saturate((1.0 - Particles.NormalizedAge) * 2.0))") } }),
      },
    })
  end

  -- `a33t_mark_glow` (R 傷害加深: armour cut and revealed). The mark: a cold blue cracked sigil above the head and a
  -- blue ring at the feet; loops.
  E.a33t_mark = function(L)
    return L.system({
      name = "NS_gen_a33t_mark",
      comment = "A33 R deepen wounds mark: cold blue sigil above the head, loops. No ring (vfx shape inventory 2026-11-12).",
      props = { "Color Tint = (0.3, 0.65, 1.0, 1.0)" },
      loop = "Infinite", dur = 1.0,
      bounds = "box(-120.0, -120.0, -20.0, 120.0, 120.0, 300.0)",
      emitters = {
        L.emitter({ name = "NE_Sigil", comment = "Sigil 70 cm above the head.", material = "gen_sigil", life = 1.0, rate = 1.5, loop = "Infinite", camera = 30, spawn = { L.pos(0, 0, 240) },
          update = { "float Particles.SpriteRotation = hlsl { Particles.NormalizedAge * -60.0 };",
            ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * 70.0 * %s };"):format(L.S), L.color(c(MARK, 1.0, "0.8 * " .. PULSE)) } }),
      },
    })
  end
  -- batch115 (2026-11-20): placeholder fixes (scripts/cue_placeholder_scan.lua).
  -- `a33t_attack_gesture` (R mark and strike order, on 正信; batch115: no effect, the white placeholder disc). The order
  -- given (strength 2; the mark on the foe stays NS_gen_a33t_mark): a dark under-glow, a blue mark sigil at his hand
  -- 60 -> 90 cm and 4 blue motes; 0.3 s. Every channel <= 1.8.
  E.a33t_order = function(L)
    local fade = L.FADE
    return L.system({
      name = "NS_gen_a33t_order",
      comment = "A33 R order, on him: dark under-glow, blue mark sigil at the hand, motes; 0.3 s, lean.",
      props = { "Color Tint = (0.3, 0.65, 1.0, 1.0)" },
      dur = 0.45,
      bounds = "box(-160.0, -160.0, -20.0, 160.0, 160.0, 280.0)",
      emitters = {
        L.glow({ name = "NE_Dark", comment = "Dark under-glow 95 cm, 0.25 s.", material = "gen_alice_dark", life = 0.25, z = 130, camera = 30, sort = -1, from = 80, to = 95,
          color = ("float4(0.02, 0.03, 0.08, 0.45 * %s)"):format(fade) }),
        L.glow({ name = "NE_Sigil", comment = "Blue mark sigil 60 -> 90 cm at his hand, turned at random, 0.25 s.", material = "gen_sigil", life = 0.25, z = 140, camera = 45, from = 60, to = 90, x = 30, spin = true,
          color = ("float4(0.4, 0.8, 1.75, 1.0 * %s)"):format(fade) }),
        L.sparks({ name = "NE_Motes", comment = "4 blue motes.", count = 4, z = 140, radius = 20, speed = { 40, 100 }, up = 60, drag = 2.0,
          life = { 0.2, 0.3 }, size = { 4, 12 }, material = "gen_alice_spark", color = ("float4(0.45, 0.85, 1.7, 0.8 * %s)"):format(fade), camera = 40 }),
      },
    })
  end

end
