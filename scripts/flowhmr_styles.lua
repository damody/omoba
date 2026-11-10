-- Per-hero motion styles for the FlowHMR remake (scripts/flowhmr_hero_set.lua, docs/character_pipeline/flowhmr-mocap.md 第 9 節).
-- Data only. Every hero's clips are generated from: who moves (gender, build, persona), what they carry (weapon class
-- and its weight), and what each slot does. Heavy weapons move with weight, light ones with agility, and men and women
-- walk differently (2026-11-10 使用者要求).
--
-- The Grok person always wears plain training clothes and holds a wooden practice prop shaped like the weapon: armour,
-- capes and real blades hide the limbs FlowHMR has to see (flowhmr-mocap.md 4.1). The style lives in the body motion.
local M={}

-- Weapon classes: the prop the Grok person holds, its weight class, and the hand(s) that lead an attack.
M.WEAPONS={
  great_spear={weight='heavy',hand='both',prop='a very long and heavy wooden practice spear, about three metres'},
  cross_spear={weight='heavy',hand='both',prop='a long heavy wooden practice spear with a cross-shaped head'},
  war_axe={weight='heavy',hand='both',prop='a big heavy two-handed wooden practice battle axe'},
  club={weight='heavy',hand='both',prop='a huge heavy wooden practice club'},
  katana={weight='medium',hand='r',prop='a wooden practice katana'},
  nodachi={weight='medium',hand='both',prop='a very long wooden practice sword (nodachi)'},
  naginata={weight='medium',hand='both',prop='a wooden practice naginata (a pole with a curved blade end)'},
  matchlock={weight='medium',hand='both',prop='a long wooden prop rifle shaped like a matchlock musket',
    attack='raises the rifle to the shoulder, aims straight ahead and fires with a clear recoil, then lowers it',
    critical='drops to one knee, aims carefully straight ahead and fires a heavy shot with a strong recoil, then rises'},
  staff={weight='medium',hand='both',prop='a plain wooden staff'},
  bow={weight='light',hand='r',prop='a long wooden practice bow, no arrows',
    attack='draws the bow quickly toward a target straight ahead, releases, and lowers it',
    critical='draws the bow to full draw with the whole body, holds a moment, and releases a powerful shot straight ahead'},
  short_bow={weight='light',hand='r',prop='a short wooden practice bow, no arrows',
    attack='snaps the bow up, draws and releases quickly at a target straight ahead',
    critical='draws the bow deep with a step forward and releases a powerful shot straight ahead'},
  dual_pistol={weight='light',hand='both',prop='a small wooden prop pistol in each hand',
    attack='snaps one pistol up, fires straight ahead with a small recoil, and brings it back',
    critical='swings both pistols up and fires them one after the other straight ahead, with recoil'},
  tanto={weight='light',hand='r',prop='a short wooden practice dagger'},
  fan={weight='light',hand='r',prop='a closed folding fan'},
  unarmed={weight='light',hand='both',prop=nil},
}
-- omfue weapon meshes (moba_tripo_hero_visuals.lua weapons) to a class, for heroes without an explicit weapon below.
M.MESH_CLASS={weapon_tonbokiri='great_spear',weapon_jumonji='cross_spear',weapon_war_axe='war_axe',weapon_katana='katana',
  weapon_yumi='bow',weapon_hankyu='short_bow',weapon_matchlock='matchlock',weapon_flintlock='dual_pistol'}

-- How the prop is gripped, matching how the game attaches the weapon (moba_tripo_hero_visuals.lua grip_transform): the
-- mesh runs straight through one fist (the hand bone's bar axis) and keeps that line, so a video where both hands hold a
-- pole diagonally gives wrist turns the game's fixed grip cannot follow (Honda 2026-11-10: the spear tip pointed at the
-- camera on the crit). Keyed by weapon class; `default` covers one-handed blades and tools.
M.GRIP={
  pole='Grip rule: the right hand is the main grip, holding the shaft a little behind its middle in a firm fist with the '
    ..'shaft running straight through the fist; the left hand only steadies it further back. The tip always points forward '
    ..'past the right fist, never tilted diagonally across the body.',
  axe='Grip rule: the right fist holds the haft near its middle with the haft running straight through the fist and the '
    ..'head forward past the thumb; the left hand only steadies it lower down.',
  blade='Grip rule: the right fist holds the hilt with the blade running straight out of the fist past the thumb, the '
    ..'left hand at most lightly on the pommel.',
  bow='Grip rule: the left fist holds the bow at its middle, the bow upright and in line with the left forearm.',
  gun='Grip rule: the right hand holds the stock at the grip with the barrel running straight forward along the fingers.',
  default='Grip rule: the right fist holds it firmly, the prop running straight through the fist.',
}
M.GRIP_OF={great_spear='pole',cross_spear='pole',naginata='pole',staff='pole',club='axe',war_axe='axe',katana='blade',
  nodachi='blade',tanto='blade',bow='bow',short_bow='bow',matchlock='gun',dual_pistol='gun'}

-- How weight changes the movement. `action` goes into every strike, cast and skill; `idle` and `walk` into the loops.
M.WEIGHT={
  heavy={
    action='The weapon is very heavy: a slow, deliberate wind-up, the weight visibly pulls the body, a wide low planted '
      ..'stance, hips and shoulders drive the swing, the follow-through carries the whole body and the recovery is slow and heavy.',
    idle='Weight settled low on both feet, the heavy weapon held steady with visible effort, slow deep breathing.',
    walk='Heavy grounded steps that land with weight, the upper body steady under the heavy weapon carried at the side.',
  },
  medium={
    action='Balanced and precise: a short clean wind-up, a crisp committed strike with the hips, and a controlled return to guard.',
    idle='Balanced, alert guard, weight evenly on both feet, calm breathing.',
    walk='An even, confident pace, the weapon carried steadily.',
  },
  light={
    action='Light and agile: quick snappy movement on the balls of the feet, almost no wind-up, fast flicks, springy footwork '
      ..'and an immediate recovery.',
    idle='Light on the balls of the feet, relaxed and springy, small quick weight shifts.',
    walk='Light quick steps, springy and nimble.',
  },
}
-- How the body takes a blow (the hit slot), by weight.
M.HIT={
  heavy='barely knocked back: a short, heavy recoil of the chest and one grounded half step, then straight back to guard',
  medium='a clear recoil of the chest and a half step back, then a controlled return to guard',
  light='a quick springy recoil, one light hop back, then an immediate return to guard',
}
-- Standing posture by gender (idle).
M.STANCE={
  male='feet about shoulder width or wider, shoulders squared',
  female='feet closer together, upright and composed, one hip slightly settled',
}
-- Gait by gender: the walk loop and the small weight shifts of the idle.
M.GAIT={
  male='a masculine walk: a fairly wide track, firm heel strikes, shoulders squared and swaying slightly, a relaxed broad arm swing',
  female='a feminine walk: light steps placed close to one line, a narrow track, upright posture with a gentle hip sway, a '
    ..'smaller graceful arm swing',
}
M.BUILD={
  burly='a tall, broad-shouldered, heavily built',
  stocky='a stocky, powerful',
  athletic='an athletic, well-proportioned',
  slim='a slim, lithe',
  elder='an older but upright, dignified',
  young='a young, energetic',
}

-- The heroes. gender is required for the remake (the hero packages carry no gender field yet); build, weapon and persona
-- refine the prompt. A hero missing weapon falls back to its omfue weapon mesh (MESH_CLASS) and then to 'katana', and
-- `plan` lists every fallback for review. skills: per-ability motion text (English, the Grok prompt); abilities without
-- one get a motion from their capabilities (flowhmr_hero_set.lua skill_motion).
M.HEROES={
  honda_tadakatsu={gender='male',build='burly',weapon='great_spear',
    persona='a fearless veteran samurai general who never took a wound in battle: calm, immovable and overwhelming',
    skills={
      a07_unscathed='plants both feet wide, brings the heavy spear upright in front of the body in an unbreakable guard, '
        ..'braces the whole body as if blows rain on it, holds firm without flinching for a moment, then relaxes back to guard',
      a07_red_thunder='raises the heavy spear high overhead with both hands and slams its butt down into the floor with '
        ..'tremendous force, dropping into a deep low stance at the impact, then rises slowly back to guard',
      a07_strongest='stamps one foot, throws the chest open and roars a battle cry with the heavy spear raised high in one '
        ..'hand, the whole body swelling with power, then swings the spear down into a fierce ready stance',
      a07_rouse='gives a short sharp shout, rolls the heavy spear in a quick figure-eight spin in front of the body, and '
        ..'settles into an eager forward-leaning guard',
    }},
  -- Gender only, for now (weapon from the omfue mesh or the role; build and persona to be written before the full run).
  chacha={gender='female'},inahime={gender='female'},ise_hime={gender='female'},izumo_no_okuni={gender='female'},
  kikuhime={gender='female'},koihime={gender='female'},matsuhime={gender='female'},mochizuki_chiyome={gender='female'},
  mogami_yoshihime={gender='female'},nene={gender='female'},nohime={gender='female'},oichi={gender='female'},
  omatsu={gender='female'},tachibana_ginchiyo={gender='female'},tamako={gender='female'},zuiryuin_nisshu={gender='female'},
}
-- Every other playable hero is male (the roster's historical figures); minions and jungle creeps are not remade here.
M.DEFAULT_GENDER='male'
M.NOT_HEROES={minion_archer=true,minion_ashigaru=true,minion_siege=true,jungle_kappa=true,jungle_oni=true,jungle_tengu=true}

return M
