//! The opt-in role-bot behaviour (docs/plans/2026-12-24-bot-ai): a behaviour tree per hero whose
//! decisions leave through one human-like outlet. Like the original planner it only produces player
//! inputs, on the authority, from its team's committed disclosure and its own hero; it never reads
//! hidden state. What the original lacks is time: every bot thinks on its own phase, remembers what
//! it was doing, and acts a reaction time after it decided.
//!
//! State lives in the [`BotDirector`] world resource, which no replica fills and no replay digest
//! reads: a replay re-applies recorded inputs and never asks a bot. Randomness is a counter stream
//! per bot keyed by the match seed ([`dice`]), so one seed gives one input sequence.
use super::*;
use rayon::prelude::*;
use std::collections::BTreeMap;

mod burst;
mod skills;
mod dice;
mod lane;
mod mind;
mod outlet;
mod tree;
pub use skills::{real_kill_line,real_skills};
use dice::Dice;
use mind::Mind;
use outlet::Outlet;

/// The recipe's `bot_ai` table. Absent, the match keeps the original behaviour.
#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub struct BotAiPlan {
    pub version: BotAiVersion,
    /// Commands a minute a bot can keep up; short bursts may exceed it.
    #[serde(default = "BotAiPlan::default_apm")]
    pub apm: u16,
    /// Median reaction to something new, in milliseconds.
    #[serde(default = "BotAiPlan::default_reaction_ms")]
    pub reaction_ms: u16,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum BotAiVersion { V2 }

impl BotAiPlan {
    fn default_apm() -> u16 {130}
    fn default_reaction_ms() -> u16 {260}
    pub fn validate(&self) -> Result<(), &'static str> {
        if !(20..=600).contains(&self.apm) {return Err("bot_ai apm must be 20..600");}
        if !(50..=2000).contains(&self.reaction_ms) {return Err("bot_ai reaction_ms must be 50..2000");}
        Ok(())
    }
}

/// [`BotAiPlan`] compiled for the match clock.
#[derive(Clone, Debug, PartialEq)]
pub struct BotAiConfig { pub plan: BotAiPlan, pub ticks_per_second: u32 }

impl BotAiConfig {
    fn ticks(&self, ms: u64) -> u64 {(ms*u64::from(self.ticks_per_second)).div_ceil(1000)}
}

/// Everything the bots remember between ticks.
#[derive(Default)]
pub struct BotDirector { brains: BTreeMap<u32,Brain>, views: [TeamView;2] }

/// An enemy hero the way the team last saw him. All of it was on the screen then; that he has not
/// died since is on the public scoreboard.
#[derive(Clone, Copy)]
struct Memory {
    unit: SeenUnit,
    at: u64,
    /// How he was walking, per second.
    step: Vec2,
    /// His deaths on the scoreboard at that time.
    deaths: u32,
}

impl BotDirector {
    /// What a bot is doing (the name of its last action) and the odds it sees, per mille: for traces
    /// and tools, never for the match.
    pub fn doing(&self, player: u32) -> Option<(&'static str,i64)> {self.brains.get(&player).map(|brain|brain.doing)}
    /// The seat goes back to its player: nothing the bot had in mind may still leave its outlet.
    pub fn leave(&mut self, player: u32) {self.brains.remove(&player);}
}

/// A fight between heroes that is on now, as the whole team sees it.
#[derive(Clone, Copy)]
struct Skirmish {
    at: Vec2,
    /// The enemy hero everyone there should be on, and when he was chosen.
    focus: u64,
    since: u64,
}

/// One team's perception, decoded at most once per refresh and shared by its bots.
#[derive(Default)]
struct TeamView {
    at: Option<u64>,
    seen: Vec<SeenUnit>,
    /// Same disclosure order as seen, including newly revealed heroes.
    heroes: Vec<SeenUnit>,
    spare_loss: Vec<(u64, i64)>,
    bosses: Vec<u64>,
    /// Health a disclosed unit loses per second (raw), from the last two refreshes.
    /// Ascending.
    losing: Vec<(u64,i64)>,
    /// Every enemy structure that shoots, the ones that cannot be attacked yet included.
    danger: Vec<SeenUnit>,
    shelter: Vec<SeenUnit>,
    /// Every enemy hero seen since he last died, by player.
    known: BTreeMap<u32,Memory>,
    /// When each hero in sight was last seen losing health, by canonical id.
    wounded: BTreeMap<u64,u64>,
    /// Fights going on, thought over about twice a second.
    skirmishes: Vec<Skirmish>,
    planned: u64,
    /// How far along each lane its foremost own creep stands, found when the first bot asks.
    fronts: LaneFronts,
}

type LaneFronts=[std::sync::OnceLock<Option<Fixed64>>;4];

#[derive(Clone, Copy)]
struct Trade { foe: u64, since: u64, own_hp: i64, foe_hp: i64 }

/// One bot's blackboard.
struct Brain {
    dice: Dice,
    outlet: Outlet,
    entity: Option<Entity>,
    next_think: u64,
    /// Own health at recent thinks, oldest first.
    health: std::collections::VecDeque<(u64,i64)>,
    /// Latched long actions, by tree node: when each began.
    latched: BTreeMap<&'static str,u64>,
    retreat_to: Option<Vec2>,
    /// The hero it is fighting, and when it last had it in range (or began the chase).
    quarry: Option<(u64,u64)>,
    /// After a chase that led nowhere: no new one before this tick.
    chase_after: u64,
    /// The hero (player) it last ordered an attack on in a fight, and when.
    prey: Option<(u32,u64)>,
    /// When each enemy hero (player) last hit it hard: his skills are likely spent.
    spent: BTreeMap<u32,u64>,
    /// The exchange it is in: with whom, since when, its health and his at the start.
    trade: Option<Trade>,
    /// When the last exchange ended.
    traded: Option<u64>,
    /// The hero it has decided to kill.
    mark: Option<u64>,
    /// When it was last at the fountain or shop.
    home_at: u64,
    next_fidget: u64,
    /// Its health when the channel it is in began, and whether it is breaking it off.
    channel: Option<(i64,bool)>,
    /// Where it has been standing (within a step) while ordered to walk, and since when.
    still: Option<(Vec2,u64)>,
    /// The action it took at its last think and the odds it saw, for traces.
    doing: (&'static str,i64),
    /// Heroes near when it died, by player: how much stronger than their health it now takes them, per mille.
    fear: BTreeMap<u32,i64>,
    /// The heroes it last saw close.
    facing: Vec<u32>,
}

impl Brain {
    fn new(seed: u64, player: u32) -> Self {
        Self {dice:Dice::new(seed,player),outlet:Outlet::default(),entity:None,next_think:0,health:Default::default(),
            latched:BTreeMap::new(),retreat_to:None,quarry:None,chase_after:0,prey:None,spent:BTreeMap::new(),trade:None,traded:None,mark:None,home_at:0,next_fidget:0,channel:None,still:None,doing:("",0),fear:BTreeMap::new(),facing:Vec::new()}
    }
    /// It died: whoever stood there is to be respected (a grown fear fades by a third each time
    /// another hero kills it).
    fn learn_from_death(&mut self) {
        for fear in self.fear.values_mut() {*fear=*fear*2/3;}
        for player in std::mem::take(&mut self.facing) {let fear=self.fear.entry(player).or_insert(0);*fear=(*fear+300).min(900);}
    }
    /// A new life, or a new script under the same hero: nothing it was in the middle of still holds.
    /// The dice go on, so the sequence stays a function of the seed and the match.
    fn forget(&mut self) {
        let dice=self.dice.clone();
        let next_think=self.next_think;
        let fear=std::mem::take(&mut self.fear);
        *self=Self {dice,next_think,fear,entity:self.entity,home_at:self.home_at,..Self::new(0,0)};
    }
}

/// Whether the DLL `module` (`hero_a02`, `hero_b35_old`) carries the kit of a hero: ability ids start
/// with the hero's source code. A module that is no hero's may concern everyone.
fn swapped_kit(module:&str,abilities:&[String])->bool {
    match module.strip_prefix("hero_") {
        Some(code)=>{let code=code.split('_').next().unwrap_or(code);abilities.iter().any(|id|id.starts_with(code))},
        None=>true,
    }
}

pub(super) fn inputs(world:&World,config:&RoleBotConfig,state:&MobaMatch,settings:&BotAiConfig)
    ->Result<Vec<(u32,PlayerInput)>,&'static str> {
    let tick=world.read_resource::<Tick>().0;
    if state.phase!=MobaMatchPhase::Playing || world.read_resource::<GamePause>().is_paused || config.assignments.is_empty() {return Ok(Vec::new());}
    let mut director=world.try_fetch_mut::<BotDirector>().ok_or("bot_ai needs the BotDirector resource")?;
    let BotDirector {brains,views}=&mut *director;
    if let Some(swaps)=world.try_fetch::<crate::scripting::loader::ScriptSwapsThisTick>() {
        for swap in &swaps.0 {
            for assignment in &config.assignments {
                let kit=state.heroes.iter().find(|slot|slot.player_id==assignment.player_id).map(|slot|&slot.hero.abilities);
                if kit.is_none_or(|kit|swapped_kit(&swap.module,kit)) {
                    if let Some(brain)=brains.get_mut(&assignment.player_id) {brain.forget();}
                }
            }
        }
    }
    let interval=config.think_interval_ticks;
    // Most ticks nobody thinks and nobody's hand moves: leave before touching any storage.
    let busy=|brains:&BTreeMap<u32,Brain>,player:u32|brains.get(&player).is_none_or(|brain|tick>=brain.next_think || brain.outlet.due(tick));
    if !config.assignments.iter().any(|assignment|busy(brains,assignment.player_id)) {return Ok(Vec::new());}
    let Some(visibility)=world.try_fetch::<TeamVisibilityRuntime>() else {return Ok(Vec::new());};
    let Some(view)=&visibility.latest_read_view else {return Ok(Vec::new());};
    if view.tick>tick || tick-view.tick>1 {return Ok(Vec::new());}
    let commands=world.read_storage::<HeroCommandQueue>();
    let radii=world.read_storage::<CollisionRadius>();
    let regions=world.read_resource::<BlockedRegions>();
    let terrain=crate::tick::hero_command_tick::TerrainIndex::cached(&regions);
    let _terrain=crate::tick::hero_command_tick::TerrainIndex::hold_as(&regions,terrain.clone());
    let attacks=world.read_storage::<crate::runtime::TAttack>();
    let properties=world.read_storage::<CProperty>();
    let positions=world.read_storage::<Pos>();
    let heroes=world.read_storage::<Hero>();
    let inventories=world.read_storage::<Inventory>();
    let gold=world.read_storage::<Gold>();
    let registry=world.try_fetch::<ItemRegistry>();
    let abilities=world.try_fetch::<crate::runtime::ability_runtime::AbilityRegistry>();
    let Some(buffs)=world.try_fetch::<crate::runtime::ability_runtime::BuffStore>() else {return Ok(Vec::new());};
    let windups=world.try_fetch::<crate::runtime::native::cast_windup::AbilityWindups>();
    let failed=world.try_fetch::<crate::runtime::native::game_processor::FailedCasts>();
    let retired=world.try_fetch::<crate::runtime::native::scripting::parallel_world_adapter::RetiredPositions>();
    let failed_backoff=backoff_ticks(world.read_resource::<crate::runtime::DeltaTime>().0);
    let scene=CastScene {config,visibility:&visibility,regions:&regions,radii:&radii,properties:&properties,abilities:abilities.as_deref(),
        buffs:Some(&*buffs),failed:failed.as_deref(),retired:retired.as_deref(),tick,failed_backoff};
    /// One bot whose hands move this tick, its brain taken out of the director for the while.
    struct Turn<'a> {assignment:&'a BotAssignment,slot:&'a MobaHeroSlot,entity:Entity,health:&'a CProperty,brain:Brain,thinks:bool,channeling:bool,
        channel:(i64,bool),engaged:bool,has_control:bool,stunned:bool}
    let mut turns=Vec::new();
    for (index,assignment) in config.assignments.iter().enumerate() {
        let player=assignment.player_id;
        let brain=brains.entry(player).or_insert_with(|| {
            let mut brain=Brain::new(state.config.seed,player);
            // Spread over the interval by seat, then a little by chance, so no two begin together.
            brain.next_think=tick+(index as u64*interval)/config.assignments.len() as u64+brain.dice.below(interval.div_ceil(4));
            brain
        });
        let slot=state.heroes.iter().find(|slot|slot.player_id==player).expect("validated roster");
        if slot.entity!=brain.entity {
            if brain.entity.is_some() && slot.entity.is_none() {brain.learn_from_death();}
            brain.entity=slot.entity;
            brain.forget();
        }
        let thinks=tick>=brain.next_think;
        if thinks {
            // Never the same rhythm twice: a fifth either way.
            let spread=interval*2/5;
            brain.next_think=tick+interval-spread/2+brain.dice.below(spread+1);
        }
        if !thinks && !brain.outlet.due(tick) {continue;}
        let Some(entity)=slot.entity else {continue;};
        let Some(health)=properties.get(entity).filter(|p|p.hp>Fixed64::ZERO) else {continue;};
        // The owner's own cast windup, channel, recall or stun: any order would only break it. A
        // decision already on its way keeps until the hands are free.
        let bound=windups.as_ref().is_some_and(|windups|windups.0.contains_key(&entity)) || state.is_recalling(entity)
            || crate::runtime::native::recovery_channel::is_active_for_owner(world,entity,player);
        // Its own channel is worth some blows, not its life: a fifth of its health gone, it looks up.
        let channeling=crate::runtime::native::ability_channel::is_active_for_owner(world,entity,player);
        let channel=if channeling {*brain.channel.get_or_insert((health.hp.raw(),false))} else {brain.channel=None;(0,true)};
        let shaken=channel.0-health.hp.raw()>=health.mhp.raw()/5;
        let bound=bound || channeling && !shaken || !thinks && !channel.1;
        // In the middle of a round or a kill the next step is ready when the hands are: no beat is
        // lost to a windup it thought through.
        let engaged=brain.trade.is_some() || brain.mark.is_some();
        if bound {
            if engaged && !channeling {brain.next_think=brain.next_think.min(tick+settings.ticks(30));}
            brain.outlet.wait(tick,settings);continue;
        }
        let has_control=buffs.has_cleanseable_controls(entity);
        let stunned=buffs.is_stunned(entity);
        if stunned && !has_control {brain.outlet.wait(tick,settings);continue;}
        if heroes.get(entity).is_none() || positions.get(entity).is_none() || inventories.get(entity).is_none() || gold.get(entity).is_none()
            || attacks.get(entity).is_none() {continue;}
        if thinks {
            let _lap=crate::runtime::span_probe::span("bot.scan");
            views[slot.side].refresh(world,&visibility,state,slot.side,tick,(interval/2).max(1),settings);
        }
        let brain=brains.remove(&player).expect("the brain just used");
        turns.push(Turn {assignment,slot,entity,health,brain,thinks,channeling,channel,engaged,has_control,stunned});
    }
    let views=&*views;
    // Each bot reads the same committed match and its team's view, and writes its own brain only.
    let play=|turn:&mut Turn|->Option<(u32,PlayerInput)> {
        let &mut Turn {assignment,slot,entity,health,ref mut brain,thinks,channeling,channel,engaged,has_control,stunned}=turn;
        let _terrain=crate::tick::hero_command_tick::TerrainIndex::hold_as(&regions,terrain.clone());
        let player=assignment.player_id;
        let (Some(hero),Some(at),Some(inventory),Some(balance),Some(attack))=
            (heroes.get(entity),positions.get(entity),inventories.get(entity),gold.get(entity),attacks.get(entity)) else {return None;};
        if thinks {
            let view=&views[slot.side];
            let _lap=crate::runtime::span_probe::span("bot.think");
            let mut mind=match Mind::observe(mind::Senses {world,scene:&scene,config,state,settings,assignment,slot,entity,hero,health,at:at.0,
                inventory,gold:balance,attack,registry:registry.as_deref(),buffs:&buffs,commands:commands.get(entity),
                radius:radii.get(entity).map_or_else(||CollisionRadius::default().0,|r|r.0),has_control,stunned,tick,regions:&regions},view,brain) {
                Some(mind)=>mind,None=>return None,
            };
            if channeling {
                let breaks=mind.odds<800;
                mind.brain.channel=Some((channel.0,breaks));
                if !breaks {brain.outlet.wait(tick,settings);return None;}
            }
            let wish=tree::decide(&mut mind);
            brain.outlet.propose(wish,tick,settings,&mut brain.dice,commands.get(entity),at.0);
        }
        let team=state.config.teams[slot.side];
        let admissible=|id:u32|{
            let target=world.entities().entity(id);
            world.entities().is_alive(target) && (properties.get(target).is_none_or(|p|p.hp>Fixed64::ZERO))
                && visibility.teams.get(&team).is_some_and(|seen|seen.sighted.contains(&disclosed_identity(target)))
        };
        if let Some(action)=brain.outlet.release(tick,settings,&mut brain.dice,admissible) {
            if engaged && matches!(action.action,Some(PlayerInputEnum::CastAbility(_))) {brain.next_think=brain.next_think.min(tick+settings.ticks(40));}
            return Some((player,action));
        }
        None
    };
    let mut out:Vec<_>=if turns.len()<2 {turns.iter_mut().filter_map(play).collect()}
        else {turns.par_iter_mut().with_max_len(1).map(play).collect::<Vec<_>>().into_iter().flatten().collect()};
    brains.extend(turns.into_iter().map(|turn|(turn.assignment.player_id,turn.brain)));
    out.sort_by_key(|(player,_)|*player);
    Ok(out)
}

/// The fights the team sees: enemy heroes with ours within reach of them, somebody bleeding. Around
/// each the one to bring down is the weakest our side stands closest to; the choice sticks for a while.
fn skirmishes(seen:&[SeenUnit],wounded:&BTreeMap<u64,u64>,before:&[Skirmish],team:u32,tick:u64,settings:&BotAiConfig)->Vec<Skirmish> {
    let near=Fixed64::from_i32(1000);
    let heroes=|own:bool|seen.iter().filter(move|u|u.kind==1 && u.hp_raw>0 && u.team!=0 && (u.team==team)==own);
    let mut left:Vec<&SeenUnit>=heroes(false).filter(|foe|heroes(true).any(|ally|(ally.position-foe.position).length()<=near
        && (wounded.contains_key(&ally.canonical_id) || wounded.contains_key(&foe.canonical_id)))).collect();
    left.sort_by_key(|foe|foe.canonical_id);
    let mut out=Vec::new();
    let mut here=Vec::new();
    let mut ours: Vec<&SeenUnit> = Vec::new();
    while let Some(first)=left.first().copied() {
        // Stable partition: both the next seed and score ties keep disclosure order.
        here.clear();
        left.retain(|&foe| {
            if (foe.position-first.position).length() <= near {
                here.push(foe);
                false
            } else { true }
        });
        ours.clear();
        ours.extend(heroes(true).filter(|ally|here.iter().any(|foe|(ally.position-foe.position).length()<=near)));
        let score=|foe:&SeenUnit| {
            let walk:i64=ours.iter().map(|ally|(ally.position-foe.position).length().raw()).sum::<i64>()/ours.len().max(1) as i64;
            let kept=if before.iter().any(|old|old.focus==foe.canonical_id && tick<old.since+settings.ticks(3000)) {Fixed64::from_i32(350).raw()} else {0};
            (foe.hp_raw/2+walk-kept,foe.canonical_id)
        };
        let focus=here.iter().min_by_key(|foe|score(foe)).expect("at least the first");
        let since=before.iter().find(|old|old.focus==focus.canonical_id).map_or(tick,|old|old.since);
        out.push(Skirmish {at:focus.position,focus:focus.canonical_id,since});
    }
    out
}

/// A player's deaths as the public scoreboard shows them.
fn scored_deaths(state:&MobaMatch,player:u32)->u32 {state.heroes.iter().find(|slot|slot.player_id==player).map_or(0,|slot|slot.deaths)}

impl TeamView {
    #[allow(clippy::too_many_arguments)]
    fn refresh(&mut self,world:&World,visibility:&TeamVisibilityRuntime,state:&MobaMatch,side:usize,tick:u64,every:u64,settings:&BotAiConfig) {
        if self.at.is_some_and(|at|tick<at+every) {return;}
        let team=state.config.teams[side];
        let threat=|id:u64|{
            let entity=world.entities().entity(id as u32);
            (disclosed_identity(entity)==id).then(||state.structure_threat(entity)).flatten()
        };
        let sided=state.jungle_camps.iter().any(|camp|camp.definition.side.is_some());
        let bosses:Vec<&str>=if sided {state.jungle_camps.iter()
            .filter(|camp|camp.definition.has_tag(omoba_template_ids::MobaUnitTag::Boss)).map(|camp|camp.definition.unit).collect()} else {Vec::new()};
        let seen = scan_units(visibility, team, threat, &bosses, &mut self.bosses);
        let elapsed=self.at.map_or(0,|at|tick-at) as i64;
        // disclosed_units filters a BTreeSet without reordering it. Merge the two
        // views by full identity so a recycled entity never inherits health.
        debug_assert!(seen.windows(2).all(|w| w[0].canonical_id < w[1].canonical_id));
        let mut previous = self.seen.iter().peekable();
        let mut losing = std::mem::take(&mut self.spare_loss);
        losing.clear();
        self.heroes.clear();
        let mut lost_before = self.losing.iter().peekable();
        self.danger.clear();
        self.shelter.clear();
        for unit in &seen {
            let id = unit.canonical_id;
            if unit.kind == 1 { self.heroes.push(*unit); }
            if matches!(unit.kind, 1 | 2) {
                while previous.next_if(|old| old.canonical_id < id).is_some() {}
                let Some(old) = previous.next_if(|old| old.canonical_id == id && old.kind == unit.kind) else { continue; };
                if unit.kind == 1 {
                    if old.hp_raw - unit.hp_raw >= unit.max_hp_raw / 100 {
                        self.wounded.insert(id, tick);
                    }
                } else if elapsed > 0 {
                    let lost = (old.hp_raw - unit.hp_raw).max(0) * i64::from(settings.ticks_per_second) / elapsed;
                    // Smooth the beats of creep attacks over two samples.
                    while lost_before.next_if(|row| row.0 < id).is_some() {}
                    losing.push((id, (lost_before.next_if(|row| row.0 == id).map_or(lost, |row| row.1) + lost) / 2));
                }
            } else if matches!(unit.kind, 4..=6) && unit.owner_player_id == 0 && unit.team != 0 && unit.hp_raw > 0 {
                if let Some(range) = threat(id).filter(|range| *range > Fixed64::ZERO) {
                    let list = if unit.team == team { &mut self.shelter } else { &mut self.danger };
                    list.push(SeenUnit { threat: range, ..*unit });
                }
            }
        }
        if elapsed > 0 { std::mem::swap(&mut self.losing, &mut losing); }
        self.spare_loss = losing;
        for unit in self.heroes.iter().filter(|u|u.team!=team && u.team!=0 && u.owner_player_id!=0 && u.hp_raw>0) {
            let step=self.known.get(&unit.owner_player_id).filter(|last|elapsed>0 && Some(last.at)==self.at && last.unit.canonical_id==unit.canonical_id)
                .map(|last|(unit.position-last.unit.position)*(Fixed64::from_i32(settings.ticks_per_second as i32)/Fixed64::from_i32(elapsed as i32)))
                // Faster than anyone walks: he jumped, and does not go on like that.
                .filter(|step|step.length()<=Fixed64::from_i32(700)).unwrap_or(Vec2::ZERO);
            let deaths=scored_deaths(state,unit.owner_player_id);
            self.known.insert(unit.owner_player_id,Memory {unit:*unit,at:tick,step,deaths});
        }
        self.known.retain(|player,last|scored_deaths(state,*player)==last.deaths);
        self.wounded.retain(|_,at|tick<*at+settings.ticks(2000));
        if tick>=self.planned {
            self.planned=tick+settings.ticks(550);
            self.skirmishes=skirmishes(&self.heroes,&self.wounded,&self.skirmishes,team,tick,settings);
        }
        self.seen=seen;
        self.fronts=Default::default();
        self.at=Some(tick);
    }
}

#[cfg(test)]
mod tests;
