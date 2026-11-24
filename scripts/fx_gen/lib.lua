-- Building blocks for the generated Niagara systems (DreamFX text, omfue/DFX/Omoba/VFX/Gen).
--
-- Units: every size, offset and speed here is in "hero centimetres": a hero stands 180, as in the ALICE effect library the
-- layering rules come from (<ALICE_Old>/.agents/skills/alice-vfx, the local ALICE_Old clone). The system scales itself by its User.Scale (default
-- M.HERO_SCALE, 78 for the game's 14000 cm hero): positions, radii, speeds, gravity, sprite sizes and camera offsets are
-- all multiplied by it, so the component's own scale stays 1. A component scale is not relied on: a script cue attached
-- to its target (OmUnitActor CatalogCue) played at scale 1 in the game although its row said EffectScale=78.
--
-- Materials are the game's own sprite family (M_OmFxSprite: texture x particle colour, translucent, opacity from the
-- texture's brightness x alpha) plus instances under /Game/Omoba/VFX/Gen. A colour of (0,0,0,a) darkens the ground.
local M = {}

M.FOLDER = "Omoba/VFX/Gen"
M.FX = "/Game/Omoba/VFX/Fx/Instances/"
M.GEN = "/Game/Omoba/VFX/Gen/"
M.S = "User.Scale"
M.HERO_SCALE = 78
M.FADE = "(1.0 - Particles.NormalizedAge)"
-- The attached unit's skeletal mesh (Default source mode: the attach parent, then the owner actor's first skeletal
-- mesh component), declared in a system's props; M.ON_BODY, a spawn line, puts a GPU particle on a random triangle of it.
M.BODY_MESH = [[DI<SkeletalMesh> BodyMesh = "{\"SourceMode\":\"Default\",\"PreviewMesh\":\"None\",\"DefaultMesh\":\"None\",\"SoftSourceActor\":\"None\",\"ComponentTags\":[],\"OptionalComponentClass\":\"None\",\"MeshUserParameter\":{\"parameter\":{\"varData\":[],\"name\":\"None\",\"typeDefHandle\":{\"registeredTypeIndex\":0}}},\"SkinningMode\":\"SkinOnTheFly\",\"SamplingRegions\":[],\"WholeMeshLOD\":-1,\"FilteredBones\":[],\"FilteredSockets\":[],\"ExcludeBoneName\":\"root\",\"bExcludeBone\":false,\"UvSetIndex\":0,\"bRequireCurrentFrameData\":true,\"bReadDeformedGeometry\":true}"]]
M.ON_BODY = table.concat({
  "V2/SkeletalMeshLocation@1.1(MeshSamplingType = Surface, TriangleSamplingMode = Random, RandomnessMode = SimulationDefaults,",
  " PositionSampling = Apply, SampledPositionCoordinateSpace = Simulation, SampledPositionOffsetCoordinateSpace = SampledMesh,",
  " VelocitySampling = Output, SampledVelocityCoordinateSpace = Simulation, OrientationSampling = Output, SampledOrientationCoordinateSpace = Simulation,",
  " InterpolateMeshSampling = true, SkeletalMesh = User.BodyMesh, OverrideRandomSeed = false, OffsetAlongNormal = false,",
  " WriteToParticlePosition = true, UseSampledMeshAttributeasRibbonID = false, MaskSpawnGroup = false);",
})

-- Material paths by short name: fx_<image> is the family instance, gen_<name> one of ours (instances.lua).
function M.mat(name)
  if name == "shade" then return M.GEN .. "M_OmGenShade.M_OmGenShade" end
  local family = name:match("^fx_(.+)$")
  if family then return ("%sMI_fx_%s.MI_fx_%s"):format(M.FX, family, family) end
  local own = assert(name:match("^gen_(.+)$"), "material " .. name)
  return ("%sMI_gen_%s.MI_gen_%s"):format(M.GEN, own, own)
end

local function num(v)
  if type(v) == "string" then return v end
  local s = ("%.4f"):format(v):gsub("0+$", ""):gsub("%.$", ".0")
  return s
end
M.num = num

-- "float4(...)" of the tint times k (HDR), alpha a (an expression or number).
-- Emissive gain: the game's bright ground and tonemapper wash HDR colour toward white, so emissive layers are written at
-- the preview's brightness and scaled down here (2026-11-09 in-game review: colours read pale at full gain).
M.GAIN = 0.6
local function gain(v) return v * M.GAIN end
function M.tint(k, a)
  k = gain(k)
  return ("float4(User.Tint.r * %s, User.Tint.g * %s, User.Tint.b * %s, %s)"):format(num(k), num(k), num(k), a and num(a) or "1.0")
end
-- Dark (alpha-blended) colours are below 1 in every channel and keep their value; emissive ones take the gain.
function M.rgb(r, g, b, a)
  if math.max(r, g, b) > 1 then r, g, b = gain(r), gain(g), gain(b) end
  return ("float4(%s, %s, %s, %s)"):format(num(r), num(g), num(b), a and num(a) or "1.0")
end

-- Every length in the emitters' text times User.Scale (see the header).
function M.scaled(text)
  local function vec(x, y, z) return ("hlsl { float3(%s, %s, %s) * %s }"):format(x, y, z, M.S) end
  text = text:gsub("Position Particles%.Position = %(([^,]+), ([^,]+), ([^%)]+)%);", function(x, y, z) return "Position Particles.Position = " .. vec(x, y, z) .. ";" end)
  text = text:gsub("(%a+Radius) = ([%d%.%-]+)", function(k, v) return ("%s = hlsl { %s * %s }"):format(k, v, M.S) end)
  text = text:gsub("VelocitySpeed = RandomRangeFloat%(RandomnessMode = SimulationDefaults, Minimum = ([%d%.%-]+), Maximum = ([%d%.%-]+)%)",
    function(a, b) return ("VelocitySpeed = hlsl { lerp(%s, %s, frac(Particles.MaterialRandom * 7.31)) * %s }"):format(a, b, M.S) end)
  text = text:gsub("Velocity = %(([^,]+), ([^,]+), ([^%)]+)%)", function(x, y, z) return "Velocity = " .. vec(x, y, z) end)
  text = text:gsub("Gravity = %(([^,]+), ([^,]+), ([^%)]+)%)", function(x, y, z) return "Gravity = " .. vec(x, y, z) end)
  return text
end
local function scaled_bounds(box)
  return (box:gsub("[%d%.%-]+", function(v) return num(tonumber(v) * M.HERO_SCALE) end))
end

function M.system(o)
  local props = { ("float Scale = %s"):format(num(M.HERO_SCALE)) }
  for _, p in ipairs(o.props or {}) do props[#props + 1] = p end
  for i, p in ipairs(props) do props[i] = "        " .. p .. ";\n" end
  return table.concat({
    "// GENERATED by scripts/fx_gen.lua from scripts/fx_gen/effects.lua; edit the spec, not this file.\n",
    "// ", o.comment, "\n",
    ('System(Name="%s/%s", Root="Game")\n{\n'):format(M.FOLDER, o.name),
    "    Settings = {\n        WarmupTime = 0;\n        FixedTickDelta = false;\n        FixedTickDeltaTime = 0.01667;\n",
    "        Determinism = false;\n        RandomSeed = 0;\n        InitialOwnerVelocityFromActor = false;\n",
    "        UseFixedBounds = true;\n        FixedBounds = ", scaled_bounds(o.bounds or "box(-400.0, -400.0, -100.0, 400.0, 400.0, 500.0)"), ";\n    }\n\n",
    "    Properties = {\n", table.concat(props), "    }\n\n",
    "    SystemUpdate = {\n        SystemState(\n            InactiveResponse = Complete,\n            LoopBehavior = ", o.loop or "Once", ",\n",
    o.dur and ("            LoopDuration = " .. num(o.dur) .. ",\n") or "", "            UseLoopDelay = false\n        );\n    }\n",
    M.scaled(table.concat(o.emitters)), "\n}\n",
  })
end

-- One emitter. o: name, comment, material, life (number or {min,max}), count, at (burst SpawnTime), rate (SpawnRate
-- instead of a burst), dur (LoopDuration), loop, spawn/update (lists of lines), face ("camera" | "ground" | "velocity" |
-- "axis"), sort (SortOrderHint), world (simulate in world space: a trail left behind by what the system is attached to;
-- its spawn position is then the owner's position plus the offset), gpu (simulate on the GPU: needed to sample the
-- skinned body surface with M.ON_BODY), interp (interpolated spawning: a world-space emitter's particles spread along
-- where the owner moved since the last frame, so a fast flight leaves an unbroken trail, not one bead a frame).
function M.emitter(o)
  local life = type(o.life) == "table"
    and ("RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s)"):format(num(o.life[1]), num(o.life[2]))
    or num(o.life or 0.5)
  local spawn
  if o.rate then
    spawn = ("SpawnRate(SpawnRate = %s);"):format(num(o.rate))
  else
    spawn = ("SpawnBurst_Instantaneous(SpawnCount = %d, SpawnTime = %s, UseSpawnProbability = false, UseLoopCountLimit = false);"):format(o.count or 1, num(o.at or 0))
  end
  local face = o.face or "camera"
  -- o.light: a Niagara light renderer instead of a sprite (method 7.6: a short dynamic light on a big hit or an ult;
  -- the particle colour is the light colour, Particles.LightRadius its radius).
  local renderer_text = o.light and "        LightRenderer\n        {\n            bUseInverseSquaredFalloff = false;\n            bAffectsTranslucency = true;\n            RadiusScale = 1;\n        }\n" or nil
  local renderer = { "        SpriteRenderer\n        {\n" }
  if face == "ground" or face == "axis" then
    renderer[#renderer + 1] = "            Alignment = CustomAlignment;\n            FacingMode = CustomFacingVector;\n"
  elseif face == "velocity" then
    renderer[#renderer + 1] = "            Alignment = VelocityAligned;\n            FacingMode = FaceCamera;\n"
  else
    renderer[#renderer + 1] = "            Alignment = Unaligned;\n            FacingMode = FaceCamera;\n"
  end
  renderer[#renderer + 1] = ('            bSubImageBlend = false;\n            SortOrderHint = %d;\n            Material = "%s";\n\n            Bind CustomSorting -> Particles.NormalizedAge;\n        }\n')
    :format(o.sort or 0, M.mat(o.material))
  local spawn_lines = {}
  if face == "ground" then
    spawn_lines[#spawn_lines + 1] = "Vector Particles.SpriteFacing = (0.0, 0.0, 1.0);"
    spawn_lines[#spawn_lines + 1] = "Vector Particles.SpriteAlignment = (1.0, 0.0, 0.0);"
  end
  for _, l in ipairs(o.spawn or {}) do
    if o.world then
      l = l:gsub("^Position Particles%.Position = %(([^,]+), ([^,]+), ([^%)]+)%);$", function(x, y, z)
        return ("Position Particles.Position = hlsl { Engine.Owner.Position + float3(%s, %s, %s) * %s };"):format(x, y, z, M.S)
      end)
    end
    spawn_lines[#spawn_lines + 1] = l
  end
  local update = {}
  for _, l in ipairs(o.update or {}) do if l ~= "" then update[#update + 1] = l end end
  -- Pushed toward the camera by `camera` hero-cm, so a body effect is drawn in front of the body it sits in.
  if o.camera then update[#update + 1] = ("CameraOffset(CameraOffsetAmount = hlsl { %s * %s });"):format(num(o.camera), M.S) end
  local function lines(t) local out = {} for _, l in ipairs(t) do out[#out + 1] = "            " .. l .. "\n" end return table.concat(out) end
  return table.concat({
    "\n    Emitter ", o.name, "\n    {\n        // ", o.comment or "", "\n",
    "        Settings = {\n            SimTarget = ", o.gpu and "GPU" or "CPU", ";\n            LocalSpace = ", o.world and "false" or "true", ";\n", o.interp and "            InterpolatedSpawning = Interpolation;\n" or "", "            QualityLevelMask = 31;\n        }\n\n",
    "        EmitterUpdate = {\n            EmitterState(\n                LifeCycleMode = Self,\n                InactiveResponse = Complete,\n",
    "                LoopBehavior = ", o.loop or "Once", ",\n                LoopDurationMode = Fixed,\n                ScalabilityMode = System,\n",
    "                LoopDuration = ", num(o.dur or 1.0), ",\n                UseLoopDelay = false\n            );\n            ", spawn, "\n        }\n\n",
    "        ParticleSpawn = {\n            V2/InitializeParticle(\n                LifetimeMode = DirectSet,\n                ColorMode = DirectSet,\n",
    "                PositionMode = SimulationPosition,\n                MassMode = NewEnumerator0,\n                SpriteSizeMode = Unset,\n",
    "                SpriteRotationMode = Unset,\n                SpriteUVMode = Unset,\n                MeshScaleMode = Unset,\n",
    "                MeshRendererArrayVisibilityMode = Unset,\n                RibbonWidthMode = Unset,\n                RibbonFacingMode = Unset,\n",
    "                RibbonTwistMode = Unset,\n                Lifetime = ", life, ",\n                Color = (1.0, 1.0, 1.0, 1.0),\n",
    "                UsePositionOffset = false,\n                WriteMaterialRandom = true\n            );\n",
    lines(spawn_lines), "        }\n\n",
    "        ParticleUpdate = {\n            ParticleState(KillParticlesWhenLifetimeHasElapsed = true);\n", lines(update), "        }\n\n",
    renderer_text or table.concat(renderer), "    }\n",
  })
end

-- Size line: w, h are hero-cm expressions (strings or numbers), scaled by the owner.
function M.size(w, h, k)
  return ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * %s * %s };"):format(num(w), num(h or w), k or "1.0", M.S)
end
function M.color(expr) return ("Color Particles.Color = hlsl { %s };"):format(expr) end
function M.pos(x, y, z) return ("Position Particles.Position = (%s, %s, %s);"):format(num(x), num(y), num(z)) end

-- A flat ring or disc on the ground that grows from `from` to `to` (diameter) over its life.
function M.ground(o)
  local curve = o.ease == "out" and "(1.0 - (1.0 - Particles.NormalizedAge) * (1.0 - Particles.NormalizedAge))" or "Particles.NormalizedAge"
  return M.emitter({ name = o.name, comment = o.comment, material = o.material, life = o.life, count = o.count, at = o.at, dur = o.dur,
    face = "ground", sort = o.sort, rate = o.rate, loop = o.loop,
    spawn = { M.pos(o.x or 0, o.y or 0, o.z or 4), o.rot and ("float Particles.SpriteRotation = %s;"):format(o.rot) or nil },
    update = {
      ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, %s) * %s };"):format(num(o.from), num(o.to), curve, M.S),
      M.color(o.color),
    } })
end

-- A camera-facing glow at height z, from `from` to `to` (diameter).
function M.glow(o)
  return M.emitter({ name = o.name, comment = o.comment, material = o.material or "fx_soft_glow", life = o.life, count = o.count, at = o.at,
    dur = o.dur, sort = o.sort, rate = o.rate, loop = o.loop, camera = o.camera, world = o.world, interp = o.interp,
    spawn = { M.pos(o.x or 0, o.y or 0, o.z or 0), o.spin and "float Particles.SpriteRotation = hlsl { Particles.MaterialRandom * 360.0 };" or nil },
    update = {
      ("Vector2 Particles.SpriteSize = hlsl { float2(1.0, 1.0) * lerp(%s, %s, Particles.NormalizedAge) * %s };"):format(num(o.from), num(o.to or o.from), M.S),
      M.color(o.color),
    } })
end

-- Velocity-aligned streaks flung from a sphere or ring. o: count, z, radius, shape ("sphere" | "ring"), speed {min,max},
-- up (extra upward speed), drag, size {w,h}, color, material (default gen_streak).
function M.sparks(o)
  local spawn = { M.pos(0, 0, o.z or 0) }
  if o.shape == "ring" then
    spawn[#spawn + 1] = ("ShapeLocation(ShapePrimitive = Ring/Disc, `Ring/DiscMode` = Circle, ApplyToParticlePosition = Apply, `Ring/DiscDistributionMode` = Random, RingRadius = %s);"):format(num(o.radius or 50))
  else
    spawn[#spawn + 1] = ("ShapeLocation(ShapePrimitive = Sphere, ApplyToParticlePosition = Apply, SphereDistribution = Random, SphereRadius = %s);"):format(num(o.radius or 10))
  end
  spawn[#spawn + 1] = ("AddVelocity(VelocityMode = FromPoint, RandomnessMode = SimulationDefaults, VelocitySpeed = RandomRangeFloat(RandomnessMode = SimulationDefaults, Minimum = %s, Maximum = %s));")
    :format(num(o.speed[1]), num(o.speed[2]))
  if o.up then spawn[#spawn + 1] = ("AddVelocity(VelocityMode = Linear, Velocity = (0.0, 0.0, %s));"):format(num(o.up)) end
  return M.emitter({ name = o.name, comment = o.comment, material = o.material or "gen_streak", life = o.life, count = o.count, at = o.at,
    dur = o.dur, face = "velocity", rate = o.rate, loop = o.loop, spawn = spawn, camera = o.camera, world = o.world,
    update = {
      ("Drag(UseLinearDrag = true, Drag = %s, IgnoreMass = true);"):format(num(o.drag or 3.0)),
      "SolveForcesAndVelocity(WritetoPresolveProperties = true, ClampVelocity = false, LimitAcceleration = false, WritetoIntrinsicProperties = true);",
      ("Vector2 Particles.SpriteSize = hlsl { float2(%s, %s) * (1.0 - Particles.NormalizedAge) * %s };"):format(num(o.size[1]), num(o.size[2]), M.S),
      M.color(o.color),
    } })
end

return M
