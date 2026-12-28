//! Opt-in role bots. The planner has no ECS/authority access; its perception is
//! constructed only from the team's committed disclosure set and payloads.
use super::*;
use crate::runtime::combat_controls::within_attack_reach;
use crate::runtime::native::item::ItemRegistry;
use crate::runtime::{AttackMove, AttackTarget, MoveTo, PlayerInput, PlayerInputEnum, Vec2I};
use crate::runtime::visibility::{decode_demo_render_state, decode_disclosed_components, own_component, decode_disclosed_health,
    decode_disclosed_presentation_identity, TeamVisibilityRuntime, DEMO_RENDER_COMPONENT_SCHEMA_ID,
    DISCLOSED_PRESENTATION_IDENTITY_SCHEMA_ID, DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID};

#[derive(Clone, Copy, Debug, Eq, PartialEq, Ord, PartialOrd, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum BotRole { Top, Mid, Carry, Support, Jungle }

mod plan;
pub use plan::{HeroAdmission, RoleBotMatchPlan, RoleBotPlayerPlan};
mod abilities;
pub use abilities::{BotAbilityIntent, BotAbilityPolicy, BotAbilityLearningStep};
mod sustain;
pub use sustain::{BotSustainPolicy,BotManaSustainPolicy};
mod items;
pub(crate) use items::warm_item_policies;
pub use items::{BotItemBuild,BotShopReturnPolicy,BotActiveItemPolicy};
mod ai;
pub use ai::{real_kill_line,real_skills,BotAiConfig,BotAiPlan,BotAiVersion,BotDirector};

/// Lane indices are supplied by the map/roster configuration, not hero IDs.
#[derive(Clone, Copy, Debug)]
pub struct BotAssignment {
    pub player_id: u32,
    pub role: BotRole,
    pub lane: usize,
    /// Optional same-team Carry controller, including a human controller.
    pub escort_player_id: Option<u32>,
}

#[derive(Clone, Debug)]
pub struct RoleBotConfig {
    pub assignments: Vec<BotAssignment>,
    pub think_interval_ticks: u64,
    pub ability_policies: Vec<BotAbilityPolicy>,
    pub ability_learning: Vec<BotAbilityLearningStep>,
    pub sustain: Option<BotSustainPolicy>,
    pub item_builds: Vec<BotItemBuild>,
}

impl RoleBotConfig {
    pub fn validate(&self, state: &MobaMatch) -> Result<(), &'static str> {
        if self.think_interval_ticks == 0 { return Err("bot interval must be positive"); }
        abilities::validate_policies(&self.ability_policies)?;
        if abilities::requires_mana(&self.ability_policies) && !state.config.mana_enabled {
            return Err("bot recovery intent requires match mana");
        }
        abilities::validate_learning(&self.ability_learning)?;
        items::validate(&self.item_builds)?;
        if let Some(policy)=self.sustain {
            policy.validate()?;
            if policy.mana.is_some() && !state.config.mana_enabled {return Err("bot mana sustain requires match mana");}
            if !state.config.base_recovery_enabled {return Err("bot sustain requires match base recovery");}
        }
        let mut players = std::collections::BTreeSet::new();
        let mut roles = std::collections::BTreeSet::new();
        for assignment in &self.assignments {
            let slot = state.heroes.iter().find(|s| s.player_id == assignment.player_id)
                .ok_or("bot player is not in match roster")?;
            if !players.insert(assignment.player_id) { return Err("duplicate bot player"); }
            if !roles.insert((slot.side, assignment.role)) { return Err("duplicate team bot role"); }
            if assignment.lane >= state.routes.len() { return Err("unknown bot lane"); }
            if let Some(player) = assignment.escort_player_id {
                if assignment.role != BotRole::Support || player == assignment.player_id
                    || !state.heroes.iter().any(|s| s.player_id == player && s.side == slot.side) {
                    return Err("support escort must identify another same-team roster player");
                }
            }
            if assignment.role == BotRole::Jungle && state.jungle_camps.is_empty() {
                return Err("jungle bot requires compiled camps");
            }
        }
        Ok(())
    }
}

#[derive(Clone, Copy, Debug)]
struct SeenUnit { canonical_id: u64, position: Vec2, team: u32, kind: u8, owner_player_id: u32, hp_raw: i64, max_hp_raw:i64,
    /// Attack range of a disclosed attacking structure (kind 4); zero for everything else.
    threat: Fixed64,
    /// Disclosed CollisionRadius for edge-to-edge attack reach; zero when not disclosed (E555).
    radius: Fixed64 }

/// Bots stay this far beyond an unescorted structure's attack range (1100 for the 650 training tower).
const STRUCTURE_ALERT_MARGIN:i32=450;
/// Structures whose kind is unknown keep the training tower range.
const DEFAULT_STRUCTURE_THREAT:i32=650;

fn disclosed_threat(own:Vec2,team:u32,seen:&[SeenUnit],radius:u32) -> bool {
    let radius=Fixed64::from_i32(radius as i32);
    seen.iter().any(|u|u.team!=team && u.team!=0 && u.hp_raw>0
        && (u.position-own).length_squared()<=radius*radius)
}

// Visibility canonical IDs differ from the legacy MOBA-local entity_key.
fn disclosed_identity(entity: Entity) -> u64 {
    ((entity.gen().id() as u32 as u64) << 32) | u64::from(entity.id())
}

/// No remembered ghosts, hidden HP, enemy command queues, aggro or respawn timers.
/// `threat` gives a disclosed structure's attack range (public: what the structure is); a structure
/// that never attacks (soldier camp) is an objective like the base (kind 5), not a tower.
#[cfg(test)]
fn disclosed_units(runtime: &TeamVisibilityRuntime, team: u32, threat: impl Fn(u64)->Option<Fixed64> + Sync) -> Vec<SeenUnit> {
    scan_units(runtime, team, threat, &[], &mut Vec::new())
}
fn scan_units(runtime: &TeamVisibilityRuntime, team: u32, threat: impl Fn(u64)->Option<Fixed64> + Sync,
              bosses: &[&str], ids: &mut Vec<u64>) -> Vec<SeenUnit> {
    use rayon::prelude::*;
    ids.clear();
    let Some(state) = runtime.teams.get(&team) else { return Vec::new() };
    let disclosed: Vec<u64> = state.index.current.iter().copied().collect();
    let baselines = &runtime.latest_disclosed_baseline_by_canonical;
    let read = |canonical_id: u64, about: usize| -> (Option<u64>, Option<SeenUnit>, usize) {
        let Some(at) = baselines.at_about(about, canonical_id) else { return (None, None, about) };
        let baseline = baselines.nth(at);
        let (mut identity, mut render, mut health, mut structure, mut radius) = (None, None, None, None, None);
        for (schema, bytes) in crate::runtime::visibility::disclosed_slices(baseline) {
            match schema {
                DISCLOSED_PRESENTATION_IDENTITY_SCHEMA_ID => identity = Some(bytes),
                DEMO_RENDER_COMPONENT_SCHEMA_ID => render = Some(bytes),
                DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID => health = Some(bytes),
                crate::runtime::DISCLOSED_STRUCTURE_COMPONENT_SCHEMA_ID => structure = Some(bytes),
                crate::runtime::DISCLOSED_COLLISION_RADIUS_COMPONENT_SCHEMA_ID => radius = Some(bytes),
                _ => {}
            }
        }
        // Identity can be valid even when the render or health payload is missing.
        let boss = (!bosses.is_empty() && identity.and_then(decode_disclosed_presentation_identity).is_some_and(|id| bosses.contains(&id)))
            .then_some(canonical_id);
        (boss, (|| {
            let render = decode_demo_render_state(render?)?;
            let (hp_raw,max_hp_raw) = decode_disclosed_health(health?)?;
            let kind=if let Some(bytes)=structure {
                let (role,attackable)=crate::runtime::visibility::decode_disclosed_structure(bytes)?;
                if !attackable {6} else if role==1 {4} else {5}
            } else {render.kind};
            let range=if kind==4 {threat(canonical_id).unwrap_or(Fixed64::from_i32(DEFAULT_STRUCTURE_THREAT))} else {Fixed64::ZERO};
            let kind=if kind==4 && range<=Fixed64::ZERO {5} else {kind};
            Some(SeenUnit { canonical_id,
                position: Vec2::new(Fixed64::from_raw(render.x_raw), Fixed64::from_raw(render.y_raw)),
                team: render.team_id, kind, owner_player_id:render.owner_player_id, hp_raw,max_hp_raw, threat:range,
                radius: radius.map_or(Fixed64::ZERO, disclosed_radius) })
        })(), at + 1)
    };
    let parts: Vec<(Vec<u64>, Vec<SeenUnit>)> = disclosed.par_chunks(disclosed.len().div_ceil(rayon::current_num_threads() * 2).max(64)).map(|chunk| {
        let (mut bosses, mut seen, mut about) = (Vec::new(), Vec::with_capacity(chunk.len()), usize::MAX);
        for canonical in chunk {
            let (boss, unit, next) = read(*canonical, about);
            about = next;
            bosses.extend(boss);
            seen.extend(unit);
        }
        (bosses, seen)
    }).collect();
    let mut seen = Vec::with_capacity(disclosed.len());
    for (bosses, part) in parts { ids.extend(bosses); seen.extend_from_slice(&part); }
    seen
}

/// A disclosed body radius; most units have the one read just before.
fn disclosed_radius(bytes: &[u8]) -> Fixed64 {
    thread_local! { static LAST: std::cell::RefCell<(Vec<u8>, Fixed64)> = const { std::cell::RefCell::new((Vec::new(), Fixed64::ZERO)) }; }
    LAST.with(|last| {
        let mut last = last.borrow_mut();
        if last.0 != bytes || bytes.is_empty() {
            let radius = serde_json::from_slice::<CollisionRadius>(bytes).ok().map_or(Fixed64::ZERO, |radius| radius.0.max(Fixed64::ZERO));
            *last = (bytes.to_vec(), radius);
        }
        last.1
    })
}

/// Whether the owner `player` has a live disclosed summon of `need.template` (its presentation
/// identity) within `need.within` edge distance of `own` (E648). Its own team's units are always
/// disclosed to it (E645), so this reads the committed disclosure like every other bot choice.
fn owns_disclosed_summon(runtime:&TeamVisibilityRuntime,seen:&[SeenUnit],own:&SeenUnit,player:u32,
    need:&abilities::BotCasterSummon)->bool {
    seen.iter().any(|u| u.canonical_id!=own.canonical_id && u.team==own.team && u.owner_player_id==player && u.hp_raw>0
        && need.within.is_none_or(|within| {
            let reach=Fixed64::from_i32(within as i32)+own.radius+u.radius;
            (u.position-own.position).length_squared()<=reach*reach
        })
        && runtime.latest_disclosed_baseline_by_canonical.get(&u.canonical_id)
            .and_then(|bytes|own_component(bytes,DISCLOSED_PRESENTATION_IDENTITY_SCHEMA_ID))
            .and_then(decode_disclosed_presentation_identity).is_some_and(|id|id==need.template))
}

/// Disclosed bodies whose presentation identity is a boss camp's unit (E187 §5.4). The identity is
/// public (what the unit is); the boss tag is public map data.
#[cfg(test)]
fn disclosed_boss_ids(runtime:&TeamVisibilityRuntime,team:u32,bosses:&[&str])->Vec<u64> {
    let mut ids = Vec::new();
    let _ = scan_units(runtime, team, |_| None, bosses, &mut ids);
    ids
}

/// The jungle patrol (E187 §5.4). On a map whose camps declare sides, the side's own camps
/// (no boss) in a nearest-neighbour tour from the camp nearest `home`, so the jungler farms its own
/// jungle instead of crossing the map to the enemy's or to the bosses; ties keep authoring order.
/// Other maps keep the ring of every camp in authoring order. Camp homes, sides and tags are
/// public map data; no camp state is read. On a sided map only the camps `beats` admits are
/// toured (E252: a level-one jungler fed 50 deaths a match to a 3,582 HP camp).
fn jungle_patrol_points(camps:&[MobaJungleCamp],side:usize,home:Vec2,beats:impl Fn(&MobaJungleCamp)->bool)->Vec<Vec2> {
    let point=|camp:&MobaJungleCamp|Vec2::new(Fixed64::from_i32(camp.definition.position.0),Fixed64::from_i32(camp.definition.position.1));
    if !camps.iter().any(|camp|camp.definition.side.is_some()) {return camps.iter().map(point).collect();}
    let mut own:Vec<Vec2>=camps.iter().filter(|camp|usize::from(camp.definition.side.unwrap_or(u8::MAX))==side
        && !camp.definition.has_tag(omoba_template_ids::MobaUnitTag::Boss) && beats(camp)).map(point).collect();
    let mut tour=Vec::with_capacity(own.len());let mut at=home;
    while let Some((index,_))=own.iter().enumerate().min_by_key(|(index,p)|((**p-at).length_squared().raw(),*index)) {
        at=own.remove(index);tour.push(at);
    }
    tour
}

/// A camp's authored strength (E252): total HP and total damage per second of its leader and
/// members, from the public template (no growth, timer or aggro is read).
fn camp_strength(camp:&omoba_template_ids::MobaJungleConst)->(i128,i128) {
    let dps=|damage:i32,interval_ms:i32|i128::from(damage.max(0))*1000*1024/i128::from(interval_ms.max(1));
    camp.members.iter().fold((i128::from(camp.hp),dps(camp.damage,camp.attack_interval_ms)),|(hp,rate),member|
        (hp+i128::from(member.hp),rate+dps(member.damage,member.attack_interval_ms.unwrap_or(camp.attack_interval_ms))))
}

/// Whether a hero of `hp` health dealing `dps` (raw per second) kills the camp before it kills
/// the hero, both trading at full rate: camp HP / hero DPS < hero HP / camp DPS (E252). The bot
/// reads only its own hero's health and attack; spells and items are a safety margin.
fn beats_camp(camp:&omoba_template_ids::MobaJungleConst,hp:Fixed64,dps:Fixed64)->bool {
    let (camp_hp,camp_dps)=camp_strength(camp);
    camp_hp*1024*camp_dps < i128::from(hp.raw())*i128::from(dps.raw())
}

fn public_control_priority(bytes:&[u8])->Option<u8> {
    let snapshot=crate::runtime::buff_visual_state::BuffVisualSnapshot::decode(bytes)?;
    Some(snapshot.buffs.0.iter().filter_map(|(id,_)|match omoba_template_ids::try_buff_id_str(omoba_template_ids::BuffId(*id))? {
        "stun"=>Some(1),"root"=>Some(2),"silence"=>Some(3),"slow"=>Some(4),_=>None,
    }).min().unwrap_or(5))
}

fn disclosed_control_priority(runtime:&TeamVisibilityRuntime,team:u32,identity:u64)->Option<u8> {
    if !runtime.teams.get(&team)?.index.current.contains(&identity){return None;}
    public_control_priority(own_component(runtime.latest_disclosed_baseline_by_canonical.get(&identity)?,crate::runtime::buff_visual_state::SCHEMA_ID)?)
}

/// A disclosed unit's public targeting states (E460); none when it shows none or is not disclosed.
/// Whether a disclosed unit shows `status` (E605): an own-team unit's every icon, another team's
/// public ones only (buff_visual_state, as the team projector discloses them).
fn disclosed_status(runtime:&TeamVisibilityRuntime,team:u32,identity:u64,status:&str)->bool {
    let Some(id)=omoba_template_ids::buff_by_name(status) else {return false;};
    if !runtime.teams.get(&team).is_some_and(|state|state.index.current.contains(&identity)) {return false;}
    let Some(components)=runtime.latest_disclosed_baseline_by_canonical.get(&identity).and_then(|bytes|decode_disclosed_components(bytes)) else {return false;};
    let own=components.get(&DEMO_RENDER_COMPONENT_SCHEMA_ID).and_then(|bytes|decode_demo_render_state(bytes)).is_some_and(|render|render.team_id==team);
    if !own && !omoba_template_ids::buff_is_public(id) {return false;}
    components.get(&crate::runtime::buff_visual_state::SCHEMA_ID)
        .and_then(|bytes|crate::runtime::buff_visual_state::BuffVisualSnapshot::decode(bytes))
        .is_some_and(|snapshot|snapshot.buffs.0.iter().any(|(row,_)|*row==id.raw()))
}

fn disclosed_target_states(runtime:&TeamVisibilityRuntime,team:u32,identity:u64)->u8 {
    if !runtime.teams.get(&team).is_some_and(|state|state.index.current.contains(&identity)) {return 0;}
    runtime.latest_disclosed_baseline_by_canonical.get(&identity)
        .and_then(|bytes|own_component(bytes,crate::runtime::DISCLOSED_TARGET_STATE_COMPONENT_SCHEMA_ID))
        .and_then(crate::runtime::decode_disclosed_target_state).unwrap_or(0)
}

/// Bot assignment and explicit equipment are the opt-in. Read owner slots only;
/// never infer the operation from a spell name or write its cooldown locally.
fn choose_summoner_control_cleanse(player:u32,loadout:&crate::runtime::summoner_runtime::SummonerLoadout,
    catalog:Option<&crate::runtime::summoner_runtime::SummonerCatalog>,has_control:bool)->Option<u8> {
    if !has_control || player==0 || loadout.owner_player_id()!=player {return None;}
    let catalog=catalog?;
    (0..2u8).find(|&slot|loadout.cooldown_remaining(slot)==Some(Fixed64::ZERO)
        && loadout.spell_id(slot).and_then(|id|catalog.get(id)).is_some_and(|definition|
            matches!(definition.operation,crate::runtime::summoner_runtime::SummonerOperation::SelfControlCleanse)))
}

#[derive(Clone, Copy, Debug, PartialEq)]
enum Decision { Attack(u64), Advance(Vec2), Escort(Vec2), ApproachStructure(Vec2), YieldBehind(Vec2), Hold }

/// A visible living wave is an opportunity signal, not proof of tower aggro.
fn disclosed_wave_at_tower(team:u32,tower:&SeenUnit,seen:&[SeenUnit])->bool {
    // An allied creep inside the structure's own attack range draws its fire.
    // Edge to edge, as the structure's own attack test (E555).
    seen.iter().any(|u|u.kind==2 && u.team==team && u.hp_raw>0
        && within_attack_reach(tower.position,u.position,tower.threat,tower.radius,u.radius))
}

/// A hero inside the tower alert and still within creep aggro of the front
/// allied creep zones that wave outside tower range. Step one aggro radius
/// behind the front creep on the public tower-to-creep ray. Missing, dead,
/// enemy, or distant creeps stay on Hold; the structure's range gate still owns Attack.
fn yield_behind_wave(team:u32,own:Vec2,seen:&[SeenUnit])->Option<Vec2> {
    let nearby=Fixed64::from_i32(700);
    let tower=seen.iter().filter(|u|u.kind==4 && u.team!=team && u.team!=0 && u.hp_raw>0
        && (u.position-own).length_squared()<=structure_alert(u)*structure_alert(u)
        && !disclosed_wave_at_tower(team,u,seen))
        .min_by_key(|u|((u.position-own).length_squared().raw(),u.canonical_id))?;
    let own_dist=(tower.position-own).length();
    let creep=seen.iter().filter(|u|u.kind==2 && u.team==team && u.hp_raw>0
        && (u.position-own).length_squared()<=nearby*nearby)
        .filter(|u|own_dist<(tower.position-u.position).length()+nearby)
        .min_by_key(|u|((tower.position-u.position).length_squared().raw(),u.canonical_id))?;
    let away=creep.position-tower.position;
    let step=away.normalized();
    if step==Vec2::ZERO {return None;}
    Some(creep.position+step*nearby)
}

fn structure_alert(tower:&SeenUnit)->Fixed64 {tower.threat+Fixed64::from_i32(STRUCTURE_ALERT_MARGIN)}

fn yield_or_hold(team:u32,own:Vec2,seen:&[SeenUnit])->Decision {
    yield_behind_wave(team,own,seen).map(Decision::YieldBehind).unwrap_or(Decision::Hold)
}

/// Current-hit farming priority, not a promise about future projectile impact.
/// Missing observation is unknown, never an invented zero incoming modifier.
fn carry_last_hit_target(team:u32,own:Vec2,seen:&[SeenUnit],damage:Fixed64,range:Fixed64,own_radius:Fixed64,
    incoming:impl Fn(u64)->Option<Fixed64>)->Option<u64> {
    if damage<=Fixed64::ZERO || range<=Fixed64::ZERO {return None;}
    seen.iter().filter(|u|u.kind==2 && u.team!=0 && u.team!=team && u.hp_raw>0
        && within_attack_reach(own,u.position,range,own_radius,u.radius))
        .filter(|u|incoming(u.canonical_id).is_some_and(|bonus| {
            crate::runtime::ability_runtime::unit_stats::settle_damage_packet(
                damage,Fixed64::ZERO,Fixed64::ZERO,bonus).raw()>=u.hp_raw
        })).min_by_key(|u|(u.hp_raw,(u.position-own).length_squared().raw(),u.canonical_id))
        .map(|u|u.canonical_id)
}

/// Do not reserve a cooling-down attack or an already launched projectile.
fn reserve_last_hit_attack(attack:&crate::runtime::TAttack,interval:Fixed64,
    active_target:Option<u64>,candidate:Option<u64>)->bool {
    let Some(candidate)=candidate else {return false;};
    if interval<=Fixed64::ZERO {return false;}
    (attack.attack_phase==crate::runtime::AttackSequencePhase::Windup
        && attack.asd_count<Fixed64::ZERO && active_target==Some(candidate))
        || (attack.attack_phase==crate::runtime::AttackSequencePhase::Idle && attack.asd_count>=interval)
}

/// Local assistance uses only committed, living hero disclosures. Counts are
/// observations, not knowledge of hidden enemies or a guarantee of safety.
fn jungle_assist_target(player:u32,team:u32,own:Vec2,seen:&[SeenUnit]) -> Option<u64> {
    let radius=Fixed64::from_i32(550);let radius_squared=radius*radius;
    // Formal MOBA roster is at most ten heroes. Decode/scan the potentially
    // large creep perception once, then count only the local hero subset.
    let local=radius+radius;
    let heroes:Vec<_>=seen.iter().filter(|u|u.kind==1 && u.team!=0 && u.hp_raw>0
        && (u.position-own).length_squared()<=local*local).collect();
    heroes.iter().filter(|u|u.team!=team
        && (u.position-own).length_squared()<=radius_squared)
        .filter(|target|{
            // An allied structure the enemy stands at counts as an ally (E585: defending a tower).
            let structures=seen.iter().filter(|u|matches!(u.kind,4|5) && u.team==team && u.hp_raw>0
                && (u.position-target.position).length_squared()<=radius_squared).count();
            let allies=heroes.iter().filter(|u|u.team==team
                && u.owner_player_id!=player && (u.position-target.position).length_squared()<=radius_squared).count()+structures;
            let enemies=heroes.iter().filter(|u|u.team!=team
                && (u.position-target.position).length_squared()<=radius_squared).count();
            allies>0 && allies.saturating_add(1)>=enemies
        }).min_by_key(|u|(u.hp_raw,(u.position-own).length_squared().raw(),u.canonical_id))
        .map(|u|u.canonical_id)
}

/// How near an allied hero or structure an enemy hero must be for the jungler to go help (E585).
const JUNGLE_RESPONSE_RADIUS:i32=1200;
/// How far the jungler goes to help.
const JUNGLE_RESPONSE_REACH:i32=3500;

/// E585: an enemy hero near an allied hero (not the jungler) or an allied structure, within the
/// jungler's reach: the jungler heads there, nearest first; the assist then takes the fight.
fn jungle_response_destination(player:u32,team:u32,own:Vec2,seen:&[SeenUnit],
    mut reachable:impl FnMut(Vec2)->bool)->Option<Vec2> {
    let near=Fixed64::from_i32(JUNGLE_RESPONSE_RADIUS);let reach=Fixed64::from_i32(JUNGLE_RESPONSE_REACH);
    // Within the assist radius jungle_assist_target already judges the fight (numbers, allies).
    let assist=Fixed64::from_i32(550);
    let guarded:Vec<Vec2>=seen.iter().filter(|u|u.team==team && u.hp_raw>0
        && ((u.kind==1 && u.owner_player_id!=player) || matches!(u.kind,4|5))).map(|u|u.position).collect();
    let mut threats:Vec<_>=seen.iter().filter(|u|u.kind==1 && u.team!=team && u.team!=0 && u.hp_raw>0
        && (u.position-own).length_squared()<=reach*reach && (u.position-own).length_squared()>assist*assist
        && guarded.iter().any(|p|(*p-u.position).length_squared()<=near*near)).collect();
    threats.sort_by_key(|u|((u.position-own).length_squared().raw(),u.canonical_id));
    threats.into_iter().take(MAX_TRAVEL_ROUTE_QUERIES).find(|u|reachable(u.position)).map(|u|u.position)
}

fn jungle_farm_target(own:Vec2,seen:&[SeenUnit])->Option<u64> {
    jungle_farm_target_excluding(own,seen,&[])
}

fn jungle_farm_target_excluding(own:Vec2,seen:&[SeenUnit],excluded:&[u64])->Option<u64> {
    let radius=Fixed64::from_i32(550);
    seen.iter().filter(|u|!excluded.contains(&u.canonical_id) && u.kind==3 && u.team==0 && u.hp_raw>0
        && (u.position-own).length_squared()<=radius*radius)
        .min_by_key(|u|((u.position-own).length_squared().raw(),u.canonical_id))
        .map(|u|u.canonical_id)
}

/// A distant opportunity must remain in the current disclosure, not a remembered
/// building or a private unlock state. Travel is MoveTo, not lane auto-aggression.
// Authoring permits up to 32 camps (and 16 lane waypoints). Every authored
// destination must be considered before declaring the public route blocked.
const MAX_TRAVEL_ROUTE_QUERIES:usize=32;

fn jungle_siege_destination(team:u32,own:Vec2,seen:&[SeenUnit],
    mut reachable:impl FnMut(Vec2)->bool)->Option<Vec2> {
    let mut candidates:Vec<_>=seen.iter().filter(|u|u.team!=team && u.team!=0 && u.hp_raw>0
        && (u.kind==5 || (u.kind==4 && disclosed_wave_at_tower(team,u,seen))))
        .collect();
    candidates.sort_by_key(|u|((u.position-own).length_squared().raw(),u.canonical_id));
    // Same bounded public-terrain contract as the submitted command. A failed
    // query is not a global reachability claim or a permanent blacklist.
    candidates.into_iter().take(MAX_TRAVEL_ROUTE_QUERIES)
        .find(|u|reachable(u.position)).map(|u|u.position)
}

#[cfg(test)]
fn decide(role: BotRole, team: u32, own: Vec2, destination: Vec2, seen: &[SeenUnit]) -> Decision {
    decide_excluding(role,team,own,destination,seen,&[])
}

fn decide_excluding(role:BotRole,team:u32,own:Vec2,destination:Vec2,seen:&[SeenUnit],excluded:&[u64])->Decision {
    if role==BotRole::Jungle {
        if let Some(target)=jungle_farm_target_excluding(own,seen,excluded) {return Decision::Attack(target);}
    }
    let radius = Fixed64::from_i32(550);
    let target = seen.iter().filter(|unit| {
        // Jungle retains assist/farm priorities; it does not silently acquire
        // solo hero/creep aggression just because siege uses the shared picker.
        let combat_kind = (if role==BotRole::Jungle {matches!(unit.kind,4|5)}
            else {matches!(unit.kind,1|2|4|5)}) && unit.team != team && unit.team != 0;
        !excluded.contains(&unit.canonical_id) && combat_kind && unit.hp_raw > 0 && (unit.position - own).length_squared() <= radius * radius
    }).min_by_key(|unit| {
        let kind_priority = match role {
            _ if matches!(unit.kind,4|5)=>2,
            BotRole::Carry => u8::from(unit.kind != 2),
            BotRole::Support => u8::from(unit.kind != 1),
            _ => 0,
        };
        let hp_priority = if role == BotRole::Carry { unit.hp_raw } else { 0 };
        (kind_priority,hp_priority,(unit.position - own).length_squared().raw(),unit.canonical_id)
    });
    if let Some(unit)=target {
        if unit.kind==4 && !disclosed_wave_at_tower(team,unit,seen) {return yield_or_hold(team,own,seen);}
        return Decision::Attack(unit.canonical_id);
    }
    // Do not fall back to AttackMove into an observed unescorted tower while
    // waiting outside the ordinary target-selection radius.
    if seen.iter().any(|u|u.kind==4 && u.team!=team && u.team!=0
        && u.hp_raw>0 && (u.position-own).length_squared()<=structure_alert(u)*structure_alert(u)
        && !disclosed_wave_at_tower(team,u,seen)) {return yield_or_hold(team,own,seen);}
    Decision::Advance(destination)
}

/// An escort proximity observation, not a read of enemy aggro or commands.
fn support_guard_target(assignment:&BotAssignment,team:u32,own:Vec2,seen:&[SeenUnit])->Option<u64> {
    let player=assignment.escort_player_id?;
    let local=Fixed64::from_i32(550);let guard=Fixed64::from_i32(350);
    let carry=seen.iter().find(|u|u.kind==1 && u.team==team && u.owner_player_id==player
        && u.hp_raw>0 && (u.position-own).length_squared()<=local*local)?;
    seen.iter().filter(|u|u.kind==1 && u.team!=0 && u.team!=team && u.hp_raw>0
        && (u.position-own).length_squared()<=local*local
        && (u.position-carry.position).length_squared()<=guard*guard)
        .min_by_key(|u|((u.position-carry.position).length_squared().raw(),
            (u.position-own).length_squared().raw(),u.canonical_id))
        .map(|u|u.canonical_id)
}

fn role_combat_focus(assignment:&BotAssignment,team:u32,own:Vec2,seen:&[SeenUnit])->Option<u64> {
    match assignment.role {
        BotRole::Jungle=>jungle_assist_target(assignment.player_id,team,own,seen)
            .or_else(||jungle_farm_target(own,seen)),
        BotRole::Support=>support_guard_target(assignment,team,own,seen),
        _=>None,
    }
}

#[cfg(test)]
fn role_decision(assignment: &BotAssignment, team: u32, own: Vec2, destination: Vec2, seen: &[SeenUnit]) -> Decision {
    role_decision_with_focus(assignment,team,own,destination,seen,role_combat_focus(assignment,team,own,seen), |_|true)
}

#[cfg(test)]
fn role_decision_with_focus(assignment:&BotAssignment,team:u32,own:Vec2,destination:Vec2,
    seen:&[SeenUnit],focus:Option<u64>,reachable:impl FnMut(Vec2)->bool)->Decision {
    role_decision_excluding(assignment,team,own,destination,seen,focus,reachable,&[])
}

fn role_decision_excluding(assignment:&BotAssignment,team:u32,own:Vec2,destination:Vec2,
    seen:&[SeenUnit],focus:Option<u64>,mut reachable:impl FnMut(Vec2)->bool,excluded:&[u64])->Decision {
    // A jungler not already fighting a hero leaves its camp to help (E585).
    if assignment.role==BotRole::Jungle && excluded.is_empty()
        && !focus.is_some_and(|id|seen.iter().any(|u|u.canonical_id==id && u.kind==1)) {
        if let Some(point)=jungle_response_destination(assignment.player_id,team,own,seen,&mut reachable) {
            return Decision::Escort(point);
        }
    }
    if let Some(target)=focus.filter(|id|!excluded.contains(id)) {return Decision::Attack(target);}
    let decision = decide_excluding(assignment.role,team,own,destination,seen,excluded);
    if let Decision::YieldBehind(point)=decision {
        return if reachable(point) {decision} else {Decision::Hold};
    }
    if matches!(decision,Decision::Attack(_)|Decision::Hold) { return decision; }
    if !excluded.is_empty() {return Decision::Hold;}
    if assignment.role==BotRole::Jungle {
        if let Some(point)=jungle_siege_destination(team,own,seen,reachable) {
            return Decision::ApproachStructure(point);
        }
    }
    if let Some(player) = assignment.escort_player_id {
        if let Some(carry) = seen.iter().find(|u| u.kind == 1 && u.team == team && u.owner_player_id == player && u.hp_raw > 0) {
            let follow_radius = Fixed64::from_i32(200);
            return Decision::Escort(if (carry.position-own).length_squared() > follow_radius*follow_radius {
                carry.position
            } else { own });
        }
    }
    decision // missing/dead/hidden escort: use the public lane, no authority lookup
}

/// Failed chase candidates are decision-local. Preserve the full disclosure for
/// wave/threat reasoning; excluding an attack must not hide an unescorted tower.
fn navigable_combat_decision(assignment:&BotAssignment,team:u32,own:Vec2,destination:Vec2,
    seen:&[SeenUnit],focus:Option<u64>,range:Fixed64,own_radius:Fixed64,mut reachable:impl FnMut(Vec2)->bool)->Decision {
    let mut excluded=Vec::with_capacity(MAX_TRAVEL_ROUTE_QUERIES);
    for _ in 0..MAX_TRAVEL_ROUTE_QUERIES {
        let decision=role_decision_excluding(assignment,team,own,destination,seen,focus,
            &mut reachable,&excluded);
        let Decision::Attack(id)=decision else {
            return if excluded.is_empty() {decision} else {Decision::Hold};
        };
        if let Some(target)=seen.iter().find(|u|u.canonical_id==id) {
            // Ordinary attacks do not require line of sight. Only out-of-range
            // chase uses public terrain, matching the authority command planner.
            // Zero range is a missing attack, not melee contact. In range is edge to edge (E555).
            if range>Fixed64::ZERO && (within_attack_reach(own,target.position,range,own_radius,target.radius)
                || reachable(target.position)) {return decision;}
        }
        excluded.push(id);
    }
    Decision::Hold
}

pub(super) fn route_destination(route: &[Vec2], own: Vec2, active_destination: Option<Vec2>) -> Option<Vec2> {
    let last = *route.last()?;
    let arrival = Fixed64::from_i32(50);
    let index = active_destination.and_then(|point| route.iter().position(|p| *p == point))
        .or_else(|| route.windows(2).enumerate().map(|(index, segment)| {
            let delta = segment[1]-segment[0];
            let length = delta.length_squared();
            let fraction = if length>Fixed64::ZERO {
                ((own-segment[0]).dot(delta)/length).max(Fixed64::ZERO).min(Fixed64::ONE)
            } else {Fixed64::ZERO};
            let closest = segment[0]+delta*fraction;
            ((own-closest).length_squared().raw(), index+1)
        }).min().map(|(_,index)|index)).unwrap_or(0);
    route[index..].iter().copied().find(|point|(*point-own).length_squared()>arrival*arrival)
        .or(Some(last))
}

/// Patrol public waypoints by arrival, not by wall/game time. A submitted
/// destination is the cursor while traveling; combat may replace it normally.
fn patrol_destination(points: &[Vec2], own: Vec2, active_destination: Option<Vec2>) -> Option<Vec2> {
    let arrival = Fixed64::from_i32(50);
    let index = active_destination.and_then(|point| points.iter().position(|p| *p == point))
        .or_else(|| points.iter().enumerate()
            .min_by_key(|(index, point)| ((**point-own).length_squared().raw(), *index))
            .map(|(index, _)| index))?;
    if (points[index]-own).length_squared() <= arrival*arrival {
        // Coincident/already-reached public points must not stall the ring.
        (1..points.len()).map(|offset| points[(index+offset)%points.len()])
            .find(|point|(*point-own).length_squared()>arrival*arrival)
            .or(Some(points[index]))
    } else { points.get(index).copied() }
}

/// Preserve the public patrol ring, but do not resubmit a destination the same
/// bounded command planner cannot reach. This is decision-local, not a cursor
/// or a permanent camp-state blacklist.
fn reachable_patrol_destination(points:&[Vec2],own:Vec2,preferred:Vec2,
    reachable:impl FnMut(Vec2)->bool)->Option<Vec2> {
    let start=points.iter().position(|p|*p==preferred)?;
    reachable_travel_destination((0..points.len()).map(|offset|points[(start+offset)%points.len()]),own,reachable)
}

/// Lane order is forward-only, unlike the public jungle patrol ring. Do not
/// select an earlier waypoint or retain an unreachable command as progress.
fn reachable_lane_destination(route:&[Vec2],own:Vec2,preferred:Vec2,
    reachable:impl FnMut(Vec2)->bool)->Option<Vec2> {
    let start=route.iter().position(|p|*p==preferred)?;
    reachable_travel_destination(route[start..].iter().copied(),own,reachable)
}

fn reachable_travel_destination(points:impl IntoIterator<Item=Vec2>,own:Vec2,
    mut reachable:impl FnMut(Vec2)->bool)->Option<Vec2> {
    let arrival=Fixed64::from_i32(50);
    let mut queries=0;
    for point in points {
        if (point-own).length_squared()<=arrival*arrival {continue;}
        if queries==MAX_TRAVEL_ROUTE_QUERIES {break;}
        queries+=1;
        if reachable(point) {return Some(point);}
    }
    None
}

/// The policies whose ability the owner may cast now. v3 set_ability_active(false) (原作
/// SetActivated) is the owner's own state; admission refuses such an ability, so it is never
/// picked (E433). A policy's caster status precondition (v3 requires.has_status / not_status,
/// E619) holds now too, and so does its summon precondition (`owns_summon`, E648). Borrowed unless
/// one is left out.
fn castable_policies<'a>(policies:&'a [BotAbilityPolicy],buffs:Option<&crate::runtime::ability_runtime::BuffStore>,
    entity:specs::Entity,owns_summon:impl Fn(&abilities::BotCasterSummon)->bool) -> std::borrow::Cow<'a,[BotAbilityPolicy]> {
    let inactive=|policy:&BotAbilityPolicy|policy.caster_summon.as_ref().is_some_and(|summon|!owns_summon(summon))
        || buffs.is_some_and(|store|
        crate::runtime::native::ability_slots::inactive(store,entity,&policy.ability)
            || policy.caster_status.as_ref().is_some_and(|id|!store.has(entity,id))
            || policy.caster_no_status.as_ref().is_some_and(|id|store.has(entity,id)));
    if !policies.iter().any(inactive) {return policies.into();}
    policies.iter().filter(|policy|!inactive(policy)).cloned().collect::<Vec<_>>().into()
}

/// How long a bot holds off a cast that ended without its effect (E596: c25_falling_sakura with no
/// bleeding enemy in range cancels itself; re-sending it every think only floods rejections).
pub(super) const FAILED_CAST_BACKOFF_SECONDS: i32 = 2;

fn backoff_ticks(dt:Fixed64) -> u64 {
    if dt<=Fixed64::ZERO {return 0;}
    (i64::from(FAILED_CAST_BACKOFF_SECONDS) * omoba_sim::fixed::SCALE / dt.raw()).max(0) as u64
}

/// The policies whose ability did not fail for this hero within the backoff.
fn without_failed<'a>(policies:std::borrow::Cow<'a,[BotAbilityPolicy]>,
    failed:Option<&crate::runtime::native::game_processor::FailedCasts>,entity:specs::Entity,tick:u64,backoff:u64)
    -> std::borrow::Cow<'a,[BotAbilityPolicy]> {
    let Some(failed)=failed else {return policies;};
    let held=|policy:&BotAbilityPolicy|failed.0.get(&(entity,policy.ability.clone()))
        .is_some_and(|at|tick.saturating_sub(*at)<backoff);
    if !policies.iter().any(held) {return policies;}
    policies.iter().filter(|policy|!held(policy)).cloned().collect::<Vec<_>>().into()
}

fn hold_input(commands:Option<&HeroCommandQueue>) -> Option<PlayerInputEnum> {
    if commands.is_some_and(|q|q.active==Some(HeroCommand::HoldPosition) && q.queued.is_empty()) {return None;}
    Some(PlayerInputEnum::HoldPosition(crate::game_proto::HoldPosition {queued:false}))
}

/// A held showcase stand-in: back to its place when pushed more than 60 off it, else Hold Position.
fn stand_in_input(commands:Option<&HeroCommandQueue>,own:Vec2,place:Vec2) -> Option<PlayerInputEnum> {
    let off=Fixed64::from_i32(60);
    if (own-place).length_squared()>off*off {recovery_move(commands,place)} else {hold_input(commands)}
}

/// What a held seat's scheduled casts ask now: the next learning step, else a cast that is due,
/// whose row moves on to its next time (never, for a single cast).
fn stand_in_cast_input(casts:&[(usize,&super::ShowcaseCast)],hero:&Hero,elapsed:Fixed64,
    schedule:&mut super::ShowcaseCastSchedule,heroes:&[super::MobaHeroSlot],positions:&specs::ReadStorage<Pos>,
    properties:&specs::ReadStorage<CProperty>) -> Option<PlayerInputEnum> {
    let steps:Vec<_>=casts.iter().flat_map(|(_,cast)|(1..=cast.rank).map(|rank|
        abilities::BotAbilityLearningStep {ability:cast.ability.clone(),rank})).collect();
    if let Some(upgrade)=abilities::choose_upgrade(hero,&steps) {return Some(PlayerInputEnum::UpgradeAbility(upgrade));}
    casts.iter().find_map(|(index,cast)| {
        let next=*schedule.0.get(index)?;
        if elapsed<next {return None;}
        let ability_index=hero.abilities.iter().position(|id|id==&cast.ability)? as u32;
        let living=|player:u32|heroes.iter().find(|slot|slot.player_id==player)?.entity
            .filter(|target|properties.get(*target).is_some_and(|p|p.hp>Fixed64::ZERO));
        let (target_entity,target_pos)=match cast.target {
            super::ShowcaseCastTarget::None=>(None,None),
            super::ShowcaseCastTarget::Player {player}=>(Some(living(player)?.id()),None),
            super::ShowcaseCastTarget::PlayerPoint {player}=>{
                let at=positions.get(living(player)?)?.0;
                (None,Some(Vec2I {x:i32::try_from(at.x.raw()).ok()?,y:i32::try_from(at.y.raw()).ok()?}))
            }
            super::ShowcaseCastTarget::Point {at:[x,y]}=>{
                let (x,y)=(Fixed64::from_i32(x).raw(),Fixed64::from_i32(y).raw());
                (None,Some(Vec2I {x:i32::try_from(x).ok()?,y:i32::try_from(y).ok()?}))
            }
        };
        schedule.0.insert(*index,if cast.every_seconds==0 {Fixed64::from_raw(i64::MAX)} else {elapsed+Fixed64::from_i32(cast.every_seconds as i32)});
        Some(PlayerInputEnum::CastAbility(crate::game_proto::CastAbility {ability_index,target_pos,target_entity, ..Default::default()}))
    })
}

/// A patrolling stand-in: on along its leg, turning round once its move has ended at the leg's end.
/// A push or a cast only delays the leg, and the walk replaces the way back to its place.
fn patrol_input(player:u32,patrol:&super::ShowcasePatrol,commands:Option<&HeroCommandQueue>,own:Vec2,
    legs:&mut super::ShowcasePatrolLegs) -> Option<PlayerInputEnum> {
    let point=|[x,y]:[i32;2]|Vec2::new(Fixed64::from_i32(x),Fixed64::from_i32(y));
    let mut heading=point(if legs.0.contains(&player) {patrol.a} else {patrol.b});
    let moving=commands.is_some_and(|q|matches!(q.active,Some(HeroCommand::MoveTo {pos}) if pos==heading));
    let near=Fixed64::from_i32(60);
    if !moving && (own-heading).length_squared()<=near*near {
        if !legs.0.remove(&player) {legs.0.insert(player);}
        heading=point(if legs.0.contains(&player) {patrol.a} else {patrol.b});
    }
    recovery_move(commands,heading)
}

/// The living enemy hero within a striking stand-in's reach of `center` nearest to it.
/// The summoner's living summon nearest to `from` (canonical id breaks ties), for an assault seat with assault_summons.
fn assault_summon_target(world:&World,summoner:specs::Entity,from:Vec2,positions:&specs::ReadStorage<Pos>,
    properties:&specs::ReadStorage<CProperty>) -> Option<specs::Entity> {
    use specs::Join;
    let summons=world.read_storage::<SummonedUnit>();
    (&world.entities(),&summons).join().filter(|(_,summon)|summon.summoner==summoner).map(|(entity,_)|entity)
        .filter(|entity|properties.get(*entity).is_some_and(|p|p.hp>Fixed64::ZERO))
        .filter_map(|entity|positions.get(entity).map(|pos|(entity,(pos.0-from).length_squared())))
        .min_by_key(|(entity,distance)|(*distance,entity.id()))
        .map(|(entity,_)|entity)
}

fn strike_target(center:Vec2,side:Option<usize>,heroes:&[super::MobaHeroSlot],positions:&specs::ReadStorage<Pos>,
    properties:&specs::ReadStorage<CProperty>) -> Option<specs::Entity> {
    let reach=Fixed64::from_i32(super::ShowcaseConfig::STRIKE_REACH);
    heroes.iter().filter(|hero|Some(hero.side)!=side).filter_map(|hero|hero.entity)
        .filter(|entity|properties.get(*entity).is_some_and(|p|p.hp>Fixed64::ZERO))
        .filter_map(|entity|positions.get(entity).map(|pos|(entity,(pos.0-center).length_squared())))
        .filter(|(_,distance)|*distance<=reach*reach)
        .min_by_key(|(entity,distance)|(*distance,entity.id()))
        .map(|(entity,_)|entity)
}

fn recovery_move(commands:Option<&HeroCommandQueue>,destination:Vec2) -> Option<PlayerInputEnum> {
    if commands.is_some_and(|q|q.queued.is_empty()
        && matches!(q.active,Some(HeroCommand::MoveTo {pos}) if pos==destination)) {return None;}
    let (Ok(x),Ok(y))=(i32::try_from(destination.x.raw()),i32::try_from(destination.y.raw())) else {return None;};
    Some(PlayerInputEnum::MoveTo(MoveTo {target:Some(Vec2I {x,y}),queued:false}))
}

/// What choosing a cast reads: the owner's own resources and the committed team disclosure. Both bot
/// behaviours cast through it.
struct CastScene<'a> {
    config:&'a RoleBotConfig,
    visibility:&'a TeamVisibilityRuntime,
    regions:&'a BlockedRegions,
    radii:&'a specs::ReadStorage<'a,CollisionRadius>,
    properties:&'a specs::ReadStorage<'a,CProperty>,
    abilities:Option<&'a crate::runtime::ability_runtime::AbilityRegistry>,
    buffs:Option<&'a crate::runtime::ability_runtime::BuffStore>,
    failed:Option<&'a crate::runtime::native::game_processor::FailedCasts>,
    retired:Option<&'a crate::runtime::native::scripting::parallel_world_adapter::RetiredPositions>,
    tick:u64,
    failed_backoff:u64,
}

impl CastScene<'_> {
    /// Of `policies`, those the owner may cast now.
    fn policies<'p>(&self,policies:&'p [BotAbilityPolicy],entity:specs::Entity,player:u32,own:&SeenUnit,seen:&[SeenUnit])
        -> std::borrow::Cow<'p,[BotAbilityPolicy]> {
        let policies=castable_policies(policies,self.buffs,entity,|need|owns_disclosed_summon(self.visibility,seen,own,player,need));
        without_failed(policies,self.failed,entity,self.tick,self.failed_backoff)
    }

    fn silenced(&self,entity:specs::Entity)->bool {self.buffs.is_some_and(|store|store.is_silenced(entity))}

    fn cost(&self,entity:specs::Entity,id:&str,rank:u8)->Option<Fixed64> {
        let definition=self.abilities?.get(id)?;
        let multiplier=crate::runtime::ability_runtime::UnitStats::from_refs(
            self.buffs?,false).checked_mana_cost_mult(entity)?;
        crate::runtime::ability_runtime::checked_mana_cost(
            definition.get_level_data(rank)?.mana_cost,multiplier).ok()
    }

    #[allow(clippy::too_many_arguments)]
    /// Whether a disclosed unit shows that it cannot walk away: 1 stunned, 2 rooted.
    fn held(&self,team:u32,identity:u64)->bool {
        disclosed_control_priority(self.visibility,team,identity).is_some_and(|priority|priority<=2)
    }
    fn cast(&self,hero:&Hero,entity:specs::Entity,role:BotRole,team:u32,own:&SeenUnit,seen:&[SeenUnit],
        policies:&[BotAbilityPolicy],focus:Option<u64>,defer_offense:bool,immobilized:bool)->Option<crate::game_proto::CastAbility> {
        if self.silenced(entity) {return None;}
        // Where it stands does not change with the point it looks at.
        let open=std::cell::OnceCell::new();
        abilities::choose_cast_with_control_observation(hero,role,team,own.position,
            self.properties.get(entity).expect("validated owner health"),seen,policies,focus,defer_offense,
            immobilized,|id,rank| {
                // Only this authorized owner's resources; targets still come
                // exclusively from the committed team disclosure above.
                let definition=self.abilities?.get(id)?;
                if self.config.ability_policies.iter().any(|policy|policy.ability==id
                    && matches!(policy.intent,BotAbilityIntent::SelfChannelRecovery {..})) {
                    // Compiled policy admission is not permission to execute
                    // arbitrary or stale live channel metadata.
                    super::super::recovery_channel::ability_spec(definition,definition.get_level_data(rank)?)
                        .ok().flatten()?;
                }
                self.cost(entity,id,rank)
            },|id,bonus| {
                let buffs=self.buffs?;
                let key=omb_script_abi::buff_ids::generic_mana_buff_id(id,"mana_regen_constant",
                    omb_script_abi::types::EntityHandle {id:entity.id(),gen:entity.gen().id() as u32});
                // BuffStore aggregation includes entries until removal;
                // even a pending zero-duration entry is not a NEW source.
                if buffs.has(entity,&key) {return None;}
                let stats=crate::runtime::ability_runtime::UnitStats::from_refs(buffs,false);
                let base=Fixed64::from_i32(omoba_template_ids::MOBA_MANA_REGEN_PER_SECOND as i32);
                Some((stats.checked_mana_regen(base,entity)?,stats.checked_mana_regen_with_flat_bonus(base,entity,bonus)?))
            },|point| {
                // Match the script adapter's default radius for voluntary
                // relocation, distinct from ordinary command navigation.
                let radius=self.radii.get(entity).map(|r|r.0).unwrap_or(Fixed64::from_i32(30));
                !crate::runtime::native::tick::hero_move_tick::path_hits_regions(
                    own.position,point,radius,open.get_or_init(||crate::runtime::native::unit_blockers::open_around(self.regions,own.position,radius)))
            },|identity|disclosed_control_priority(self.visibility,team,identity),
            // The owner's own statuses only (a toggle's on-marker, E263; a v3 status by its
            // id, whatever row the catalog keeps it on, E472).
            &|status|self.buffs.is_some_and(|store|store.has(entity,status)
                || store.iter_for(entity).any(|(key,entry)|entry.remaining>Fixed64::ZERO
                    && crate::runtime::native::dispel::registry().statuses_of(key).contains(&status))),
            &|identity|disclosed_target_states(self.visibility,team,identity),
            // Public map state: the standing trees (tree_cut, E473).
            &|from,reach|crate::runtime::native::tree_cut::standing_tree_near(self.regions,from,reach),
            // A disclosed unit's status by its icon (another team's public ones only, E605).
            &|identity,status|disclosed_status(self.visibility,team,identity,status),
            // Corpses: the combat units of either team that died here in the last minute (E605).
            &|center,radius|self.retired.map_or(0,|rows|rows.units_in_range(center,radius,
                self.tick.saturating_sub(crate::runtime::native::scripting::parallel_world_adapter::RetiredPositions::KEEP_TICKS)).len()))
    }

    #[allow(clippy::too_many_arguments)]
    fn tree_approach(&self,hero:&Hero,entity:specs::Entity,team:u32,own:&SeenUnit,seen:&[SeenUnit],policies:&[BotAbilityPolicy],radius:Fixed64)
        ->Option<Vec2> {
        abilities::tree_approach(hero,team,own.position,seen,policies,|id,rank|self.cost(entity,id,rank),
            &|from,reach|crate::runtime::native::tree_cut::standing_tree_near(self.regions,from,reach),
            &|point|crate::runtime::native::tick::hero_command_tick::static_travel_reachable(own.position,point,radius,self.regions))
    }
}

/// Returns normal gameplay inputs; caller must route them through the same
/// authority input dispatcher as players. Never writes HP, position or orders.
/// Missing/stale visibility fails closed. Existing Push/Guard fixtures unchanged.
pub fn role_bot_inputs(world: &World, config: &RoleBotConfig) -> Result<Vec<(u32, PlayerInput)>, &'static str> {
    config.validate(&*world.try_fetch::<MobaMatch>().ok_or("missing match")?)?;
    validated_role_bot_inputs(world, config)
}

/// The same for a caller that validated `config` against this match when it took it: neither the
/// roster nor the lanes nor the configuration change after that.
pub fn validated_role_bot_inputs(world: &World, config: &RoleBotConfig) -> Result<Vec<(u32, PlayerInput)>, &'static str> {
    // On the match's own workers: a team's view of a crowded field is read in parallel.
    match world.try_fetch::<crate::runtime::OwnedEcsPool>() {
        Some(pool) => pool.0.install(|| think(world, config)),
        None => think(world, config),
    }
}

fn think(world: &World, config: &RoleBotConfig) -> Result<Vec<(u32, PlayerInput)>, &'static str> {
    let state = world.try_fetch::<MobaMatch>().ok_or("missing match")?;
    // The recipe's opt-in behaviour (docs/plans/2026-12-24-bot-ai); everything below is the original.
    if let Some(settings) = &state.config.bot_ai { return ai::inputs(world, config, &state, settings); }
    let tick = world.read_resource::<Tick>().0;
    if state.phase != MobaMatchPhase::Playing || world.read_resource::<GamePause>().is_paused
        || config.assignments.is_empty() || tick % config.think_interval_ticks != 0 { return Ok(Vec::new()); }
    let Some(visibility) = world.try_fetch::<TeamVisibilityRuntime>() else { return Ok(Vec::new()); };
    let Some(view) = &visibility.latest_read_view else { return Ok(Vec::new()); };
    if view.tick > tick || tick - view.tick > 1 { return Ok(Vec::new()); }
    let commands = world.read_storage::<HeroCommandQueue>();
    let radii = world.read_storage::<CollisionRadius>();
    let regions = world.read_resource::<BlockedRegions>();
    let _terrain = crate::tick::hero_command_tick::TerrainIndex::hold(&regions);
    let attacks = world.read_storage::<crate::runtime::TAttack>();
    let properties = world.read_storage::<CProperty>();
    let heroes = world.read_storage::<Hero>();
    let inventories = world.read_storage::<Inventory>();
    let gold = world.read_storage::<Gold>();
    let registry = world.try_fetch::<ItemRegistry>();
    let abilities = world.try_fetch::<crate::runtime::ability_runtime::AbilityRegistry>();
    let buffs = world.try_fetch::<crate::runtime::ability_runtime::BuffStore>();
    let windups = world.try_fetch::<super::super::cast_windup::AbilityWindups>();
    let failed = world.try_fetch::<crate::runtime::native::game_processor::FailedCasts>();
    let retired = world.try_fetch::<crate::runtime::native::scripting::parallel_world_adapter::RetiredPositions>();
    let failed_backoff = backoff_ticks(world.read_resource::<crate::runtime::DeltaTime>().0);
    let scene = CastScene {config,visibility:&visibility,regions:&regions,radii:&radii,properties:&properties,abilities:abilities.as_deref(),
        buffs:buffs.as_deref(),failed:failed.as_deref(),retired:retired.as_deref(),tick,failed_backoff};
    // E187 §5.4: on a map with sided camps the jungler leaves the bosses alone (the bots have no
    // notion of being strong enough for them): they leave its farm, focus and cast targets.
    let sided_camps=state.jungle_camps.iter().any(|camp|camp.definition.side.is_some());
    let boss_units:Vec<&str>=if sided_camps {state.jungle_camps.iter()
        .filter(|camp|camp.definition.has_tag(omoba_template_ids::MobaUnitTag::Boss)).map(|camp|camp.definition.unit).collect()} else {Vec::new()};
    // Decode a team perception once per think, not once per hero.
    let lap = crate::runtime::span_probe::span("bot.scan");
    let perceptions = state.config.teams.map(|team| {
        let mut ids = Vec::new();
        let seen = scan_units(&visibility, team, |id| {
            let entity = world.entities().entity(id as u32);
            (disclosed_identity(entity)==id).then(||state.structure_threat(entity)).flatten()
        }, &boss_units, &mut ids);
        (seen, ids)
    });
    drop(lap);
    let _lap = crate::runtime::span_probe::span("bot.think");
    let mut inputs = Vec::new();
    let positions = world.read_storage::<Pos>();
    for assignment in &config.assignments {
        // A held showcase seat stands still: no attack, cast, shop or learning input. Pushed off its
        // place (a knockback) it walks back and holds there again (E390), so a demonstration's next
        // cast still finds it on screen; it moves nowhere else unless the recipe gives it a patrol.
        if super::ShowcaseConfig::holds(&state.config, assignment.player_id) {
            let place = state.config.showcase.as_ref().and_then(|showcase| showcase.placements.get(&assignment.player_id));
            let slot = state.heroes.iter().find(|s| s.player_id == assignment.player_id);
            if let (Some([x, y]), Some(entity)) = (place, slot.and_then(|slot| slot.entity)) {
                let alive = properties.get(entity).is_some_and(|p| p.hp > Fixed64::ZERO);
                if let (true, Some(own)) = (alive, positions.get(entity)) {
                    let casts: Vec<_> = state.config.showcase.iter().flat_map(|showcase| showcase.casts.iter().enumerate())
                        .filter(|(_, cast)| cast.player == assignment.player_id).collect();
                    if !casts.is_empty() {
                        // Its own cast is running: any new order, Hold Position too, would cancel it (E187).
                        if windups.as_ref().is_some_and(|windups| windups.0.contains_key(&entity))
                            || super::super::ability_channel::is_active_for_owner(world, entity, assignment.player_id) { continue; }
                        let mut schedule = world.write_resource::<super::ShowcaseCastSchedule>();
                        let action = heroes.get(entity).and_then(|hero| stand_in_cast_input(&casts, hero, state.elapsed, &mut schedule, &state.heroes, &positions, &properties));
                        if let Some(action) = action {
                            inputs.push((assignment.player_id, PlayerInput { action: Some(action) }));
                            continue;
                        }
                    }
                    // A recording condition: this held seat attacks one player's hero wherever it is (a damage-taken
                    // trigger), not only within its strike reach.
                    let assault_hero = state.config.showcase.as_ref().and_then(|showcase| showcase.assault_players.get(&assignment.player_id))
                        .and_then(|player| state.heroes.iter().find(|hero| hero.player_id == *player)).and_then(|hero| hero.entity);
                    // With assault_summons it strikes that hero's living summons first (a summon's death trigger).
                    let assault_summon = assault_hero.filter(|_| state.config.showcase.as_ref().is_some_and(|showcase| showcase.assault_summons.contains(&assignment.player_id)))
                        .and_then(|hero| assault_summon_target(world, hero, own.0, &positions, &properties));
                    if let Some(target) = assault_summon.or(assault_hero.filter(|target| properties.get(*target).is_some_and(|p| p.hp > Fixed64::ZERO))) {
                        if !commands.get(entity).is_some_and(|q| matches!(q.active, Some(HeroCommand::AttackTarget { target: old, .. }) if old == target)) {
                            inputs.push((assignment.player_id, PlayerInput { action: Some(
                                PlayerInputEnum::AttackTarget(AttackTarget { target_id: target.id(), queued: false })) }));
                        }
                        continue;
                    }
                    if let Some(showcase) = state.config.showcase.as_ref().filter(|showcase| showcase.strike_players.contains(&assignment.player_id)) {
                        if let Some(target) = strike_target(showcase.strike_center(assignment.player_id, own.0), slot.map(|slot| slot.side), &state.heroes, &positions, &properties) {
                            if !commands.get(entity).is_some_and(|q| matches!(q.active, Some(HeroCommand::AttackTarget { target: old, .. }) if old == target)) {
                                inputs.push((assignment.player_id, PlayerInput { action: Some(
                                    PlayerInputEnum::AttackTarget(AttackTarget { target_id: target.id(), queued: false })) }));
                            }
                            continue;
                        }
                    }
                    // A patrol bound to a player's summons walks only while that hero has one alive (while_summons_of).
                    let summons_alive = |owner: u32| state.heroes.iter().find(|hero| hero.player_id == owner).and_then(|hero| hero.entity)
                        .is_some_and(|hero| assault_summon_target(world, hero, own.0, &positions, &properties).is_some());
                    if let Some(patrol) = state.config.showcase.iter().flat_map(|showcase| showcase.patrols.iter())
                        .find(|patrol| patrol.player == assignment.player_id && patrol.while_summons_of.is_none_or(|owner| summons_alive(owner))) {
                        let mut legs = world.write_resource::<super::ShowcasePatrolLegs>();
                        if let Some(action) = patrol_input(assignment.player_id, patrol, commands.get(entity), own.0, &mut legs) {
                            inputs.push((assignment.player_id, PlayerInput { action: Some(action) }));
                        }
                        continue;
                    }
                    let place = Vec2::new(Fixed64::from_i32(*x), Fixed64::from_i32(*y));
                    if let Some(action) = stand_in_input(commands.get(entity), own.0, place) {
                        inputs.push((assignment.player_id, PlayerInput { action: Some(action) }));
                    }
                }
            }
            continue;
        }
        let slot = state.heroes.iter().find(|s| s.player_id == assignment.player_id).expect("validated roster");
        let Some(entity) = slot.entity else { continue; };
        // Own health is owner-visible; never inspect opponents' ECS health.
        if !properties.get(entity).is_some_and(|p| p.hp > Fixed64::ZERO) { continue; }
        // The owner's own cast windup (E187): any new order would cancel it before release, so a
        // 0.2 s windup re-ordered every 0.2 s think never released and never started its cooldown.
        if windups.as_ref().is_some_and(|windups|windups.0.contains_key(&entity)) { continue; }
        if state.is_recalling(entity)
            || super::super::recovery_channel::is_active_for_owner(world,entity,slot.player_id)
            || super::super::ability_channel::is_active_for_owner(world,entity,slot.player_id) { continue; }
        let team = state.config.teams[slot.side];
        let (seen, bosses) = &perceptions[slot.side];
        let without_bosses:Vec<SeenUnit>;
        let seen:&[SeenUnit]=if assignment.role==BotRole::Jungle && !bosses.is_empty() {
            without_bosses=seen.iter().filter(|u|!bosses.contains(&u.canonical_id)).copied().collect();
            &without_bosses
        } else {seen};
        let Some(own) = seen.iter().find(|u| u.canonical_id == disclosed_identity(entity)) else { continue; };
        // Only typed owner cleanses may precede the stunned-owner wait.
        // Authority retains its existing no-order-replacement cleanse contract.
        let has_control=buffs.as_ref().is_some_and(|store|store.has_cleanseable_controls(entity));
        if let (Some(inventory),Some(registry),Some(_))=(inventories.get(entity),registry.as_ref(),buffs.as_ref()) {
            if let Some(item_slot)=items::choose_control_cleanse(assignment.role,&config.item_builds,registry,inventory,
                properties.get(entity).expect("validated owner health"),has_control) {
                inputs.push((slot.player_id,items::active_input(item_slot)));continue;
            }
        }
        if let Some(summoner_slot)=choose_summoner_control_cleanse(slot.player_id,&slot.summoners,state.summoner_catalog.as_ref(),has_control) {
            inputs.push((slot.player_id,PlayerInput{action:Some(PlayerInputEnum::SummonerCast(crate::game_proto::SummonerCast{
                slot:u32::from(summoner_slot),x_raw:None,y_raw:None,
            }))}));continue;
        }
        if buffs.as_ref().is_some_and(|store|store.is_stunned(entity)) { continue; }
        let immobilized=buffs.as_ref().is_some_and(|store|store.is_rooted(entity));
        let recall_blocked=buffs.as_ref().is_some_and(|store|super::recall_control_blocked(store,entity));
        let home=state.bot_home(assignment.lane,slot.side);
        // E252: a jungler on a sided map tours only the own camps its hero beats (own maximum
        // health and attack against the camp's public template); while it beats none it plays
        // its lane like a mid laner and farms no camp. Items and casts keep the jungle role.
        let jungle_points=(assignment.role==BotRole::Jungle).then(|| {
            let hp=properties.get(entity).map_or(Fixed64::ZERO,|p|p.mhp);
            let dps=match (attacks.get(entity),buffs.as_ref()) {
                (Some(attack),Some(store))=>{
                    let stats=crate::runtime::ability_runtime::UnitStats::from_refs(store,false);
                    let interval=stats.final_attack_interval(attack.asd.v,entity).max(Fixed64::from_raw(1));
                    stats.final_atk(attack.atk_physic.v,entity)/interval
                }
                _=>Fixed64::ZERO,
            };
            jungle_patrol_points(&state.jungle_camps,slot.side,home,|camp|beats_camp(&camp.definition,hp,dps))
        });
        let laning=BotAssignment {role:BotRole::Mid,..*assignment};
        let combat_assignment=if sided_camps && jungle_points.as_ref().is_some_and(Vec::is_empty) {&laning} else {assignment};
        let radius=radii.get(entity).map(|r|r.0).unwrap_or_else(||CollisionRadius::default().0);
        let shop_radius=super::super::shop::shop_radius(&state);
        let purchase=match (inventories.get(entity),gold.get(entity),registry.as_ref()) {
            (Some(inventory),Some(balance),Some(registry))=>items::choose_purchase(assignment.role,&config.item_builds,registry,inventory,balance),
            _=>None,
        };
        if (own.position-home).length_squared()<=shop_radius*shop_radius {
            if let Some(item_id)=&purchase {
                inputs.push((slot.player_id,PlayerInput {action:Some(PlayerInputEnum::ItemBuy(crate::game_proto::ItemBuy {item_id:item_id.clone()}))}));
                continue;
            }
        }
        let mut recovery_wait=false;
        let mut blocked_recovery_hold=None;
        if let (Some(_),Some(inventory),Some(registry),Some(store))=(
            config.item_builds.iter().find(|build|build.role==assignment.role).and_then(|build|build.active_use),
            inventories.get(entity),registry.as_ref(),buffs.as_ref()) {
            let stats=crate::runtime::ability_runtime::UnitStats::from_refs(store,false);
            let observation=items::ActiveItemObservation {
                health:properties.get(entity).expect("validated owner health"),
                mana:heroes.get(entity).and_then(|hero|hero.mana_pool.as_ref()),
                shield_raw:store.shield_remaining(entity).raw(),
                next_attack_bonus_raw:store.next_attack_bonus(entity).raw(),
                reduction_active:store.has_item_timed_modifier(entity,crate::runtime::ability_runtime::ItemTimedModifier::DamageReduction),
                sprint_active:store.has_item_timed_modifier(entity,crate::runtime::ability_runtime::ItemTimedModifier::Sprint),
                immobilized,
                silenced:store.is_silenced(entity),
                attack_windup:attacks.get(entity).is_some_and(|attack|attack.attack_phase==crate::runtime::AttackSequencePhase::Windup),
                attack_range:attacks.get(entity).map(|attack|stats.final_attack_range(attack.range.v,entity)).unwrap_or(Fixed64::ZERO),
                own_radius:own.radius,
                hero:heroes.get(entity),
            };
            if let Some(item_slot)=items::choose_active(assignment.role,&config.item_builds,registry,inventory,
                own.position,team,seen,&observation) {
                inputs.push((slot.player_id,items::active_input(item_slot)));
                continue;
            }
            // Unit and point actives on disclosed targets (E336).
            if let Some(input)=items::choose_targeted_active(assignment.role,&config.item_builds,registry,inventory,
                own.position,team,seen,&observation).and_then(|(item_slot,target)|items::targeted_input(item_slot,target)) {
                inputs.push((slot.player_id,input));
                continue;
            }
        }
        if let Some(policy)=&config.sustain {
            if let Some(recovery)=sustain::decide_with_mana(policy,properties.get(entity).expect("owner health"),
                heroes.get(entity).and_then(|hero|hero.mana_pool.as_ref()),
                own.position,home,team,seen) {
                let action=match recovery {
                    sustain::Recovery::Recall=>if recall_blocked {recovery_wait=true;None} else {Some(PlayerInputEnum::Recall(crate::game_proto::Recall {}))},
                    sustain::Recovery::Hold=>hold_input(commands.get(entity)),
                    sustain::Recovery::Retreat(home)=>if immobilized {recovery_wait=true;None} else if
                        !crate::runtime::native::tick::hero_command_tick::static_travel_reachable(
                            own.position,home,radius,&regions) {
                        // Public terrain may make even a valid home unreachable.
                        // Allow defensive casts first, then cancel stale aggression
                        // with a deduplicated hold. Re-evaluate next think; no blacklist.
                        recovery_wait=true;
                        blocked_recovery_hold=hold_input(commands.get(entity));
                        None
                    } else {recovery_move(commands.get(entity),home)},
                };
                if let Some(action)=action {inputs.push((slot.player_id,PlayerInput {action:Some(action)}));}
                // A blocked escape must not starve legal recovery abilities.
                // Existing travel/base-hold still keeps its normal priority.
                if !recovery_wait {continue;}
            }
        }
        if !recall_blocked && purchase.is_some() && gold.get(entity).is_some_and(|balance|
            items::may_recall(assignment.role,&config.item_builds,balance,own.position,home,team,seen)) {
            inputs.push((slot.player_id,PlayerInput {action:Some(PlayerInputEnum::Recall(crate::game_proto::Recall {}))}));
            continue;
        }
        // Compute once for normal attack and all offensive ability intentions.
        let focus=role_combat_focus(combat_assignment,team,own.position,seen);
        let active_target=commands.get(entity).and_then(|q|match q.active {
            Some(HeroCommand::AttackTarget {target,..})=>Some(disclosed_identity(target)),_=>None,
        });
        let (carry_focus,defer_offense)=if assignment.role==BotRole::Carry {
            match (attacks.get(entity),buffs.as_ref()) {
                (Some(attack),Some(buffs)) if buffs.sum_add(entity,omb_script_abi::stat_keys::StatKey::AccuracyBonus)>=Fixed64::ZERO => {
                    let stats=crate::runtime::ability_runtime::UnitStats::from_refs(buffs,false);
                    let damage=stats.normal_attack_physical(attack.atk_physic.v,entity);
                    let range=stats.final_attack_range(attack.range.v,entity).min(Fixed64::from_i32(550));
                    let incoming=|id| {
                        let components=decode_disclosed_components(visibility.latest_disclosed_baseline_by_canonical.get(&id)?)?;
                        crate::runtime::visibility::decode_disclosed_incoming_damage(
                            components.get(&crate::runtime::DISCLOSED_INCOMING_DAMAGE_COMPONENT_SCHEMA_ID)?)
                    };
                    // Keep an eligible in-flight windup before selecting another
                    // currently killable creep. No target ECS reads here.
                    let winding=if attack.attack_phase==crate::runtime::AttackSequencePhase::Windup {
                        seen.iter().find(|u|Some(u.canonical_id)==active_target).and_then(|u|
                            carry_last_hit_target(team,own.position,std::slice::from_ref(u),damage,range,own.radius,incoming))
                    } else {None};
                    let candidate=winding.or_else(||carry_last_hit_target(team,own.position,seen,damage,range,own.radius,incoming));
                    let interval=stats.base_attack_interval(attack.asd.v,entity)/stats.final_attack_speed_mult(entity).max(Fixed64::from_raw(10));
                    (candidate,reserve_last_hit_attack(attack,interval,active_target,candidate))
                },_ => (None,false),
            }
        } else {(None,false)};
        if let Some(hero) = heroes.get(entity) {
            if let Some(upgrade) = abilities::choose_upgrade(hero,&config.ability_learning) {
                inputs.push((slot.player_id,PlayerInput {action:Some(PlayerInputEnum::UpgradeAbility(upgrade))}));
                continue;
            }
            // Silence blocks spells, not ordinary attacks or skill learning.
            let policies=scene.policies(&config.ability_policies,entity,slot.player_id,own,seen);
            let cast=scene.cast(hero,entity,assignment.role,team,own,seen,&policies,focus,defer_offense || recovery_wait,immobilized);
            if let Some(cast) = cast {
                if let Some(id)=cast.target_entity {
                    let target=world.entities().entity(id);
                    if !world.entities().is_alive(target) || !seen.iter().any(|u|u.canonical_id==disclosed_identity(target)) {continue;}
                }
                inputs.push((slot.player_id,PlayerInput {action:Some(PlayerInputEnum::CastAbility(cast))}));
                continue;
            }
            // A ready tree-target ability with no tree in range walks to the nearest tree first.
            if !immobilized && !defer_offense && !recovery_wait && !buffs.as_ref().is_some_and(|store|store.is_silenced(entity)) {
                let face=scene.tree_approach(hero,entity,team,own,seen,&policies,radius);
                if let Some(face)=face {
                    if let Some(action)=recovery_move(commands.get(entity),face) {
                        inputs.push((slot.player_id,PlayerInput {action:Some(action)}));
                    }
                    continue;
                }
            }
        }
        if recovery_wait {
            if let Some(action)=blocked_recovery_hold {
                inputs.push((slot.player_id,PlayerInput {action:Some(action)}));
            }
            continue;
        }
        // Static camp locations are public map data. Keep the formal movement
        // destination until arrival; never consult hidden camp timers/state.
        let destination = if combat_assignment.role == BotRole::Jungle {
            let points = jungle_points.clone().unwrap_or_default();
            let active = commands.get(entity).and_then(|q| match q.active {
                Some(HeroCommand::AttackMove {pos}) => Some(pos), _ => None,
            });
            let Some(destination) = patrol_destination(&points, own.position, active) else {continue;};
            destination
        } else {
            let active = commands.get(entity).and_then(|q|match q.active {
                Some(HeroCommand::AttackMove {pos})=>Some(pos),_=>None,
            });
            let Some(destination) = route_destination(&state.routes[assignment.lane][slot.side], own.position, active) else { continue; };
            destination
        };
        let attack_focus = carry_focus.or(focus);
        let attack_range=match (attacks.get(entity),buffs.as_ref()) {
            (Some(attack),Some(store))=>crate::runtime::ability_runtime::UnitStats::from_refs(store,false)
                .final_attack_range(attack.range.v,entity),
            _=>Fixed64::ZERO,
        };
        let action = match navigable_combat_decision(combat_assignment, team, own.position, destination, seen, attack_focus,attack_range,own.radius,
            |point| !immobilized && crate::runtime::native::tick::hero_command_tick::static_travel_reachable(
                own.position,point,radius,&regions)) {
            Decision::Hold => {
                let Some(action)=hold_input(commands.get(entity)) else {continue;};
                action
            }
            Decision::Attack(canonical_id) => {
                let target = world.entities().entity(canonical_id as u32);
                // Admission identity validation only: no hidden target component reads.
                if !world.entities().is_alive(target) || disclosed_identity(target) != canonical_id { continue; }
                if commands.get(entity).is_some_and(|q| matches!(q.active, Some(HeroCommand::AttackTarget { target: old, .. }) if old == target)) { continue; }
                PlayerInputEnum::AttackTarget(AttackTarget { target_id: target.id(), queued: false })
            }
            Decision::Advance(destination) => {
                if immobilized {continue;}
                let reachable=|point|crate::runtime::native::tick::hero_command_tick::static_travel_reachable(
                    own.position,point,radius,&regions);
                let destination=if combat_assignment.role==BotRole::Jungle {
                    let points=jungle_points.clone().unwrap_or_default();
                    reachable_patrol_destination(&points,own.position,destination,reachable)
                } else {
                    reachable_lane_destination(&state.routes[assignment.lane][slot.side],own.position,destination,reachable)
                };
                let Some(destination)=destination else {
                    let Some(action)=hold_input(commands.get(entity)) else {continue;};
                    inputs.push((slot.player_id,PlayerInput {action:Some(action)}));
                    continue;
                };
                if (destination - own.position).length_squared() <= Fixed64::ONE
                    || commands.get(entity).is_some_and(|q| matches!(q.active, Some(HeroCommand::AttackMove { pos }) if pos == destination)) { continue; }
                let (Ok(x), Ok(y)) = (i32::try_from(destination.x.raw()), i32::try_from(destination.y.raw())) else { continue; };
                PlayerInputEnum::AttackMove(AttackMove { target: Some(Vec2I { x, y }), queued: false })
            }
            Decision::Escort(destination) => {
                if immobilized && destination!=own.position {continue;}
                let action=if destination==own.position ||
                    !crate::runtime::native::tick::hero_command_tick::static_travel_reachable(
                        own.position,destination,radius,&regions) {hold_input(commands.get(entity))}
                    else {recovery_move(commands.get(entity),destination)};
                let Some(action)=action else {continue;};
                action
            }
            Decision::ApproachStructure(destination) => {
                // Already passed the bounded candidate navigation query above.
                if immobilized && destination!=own.position {continue;}
                let action=if destination==own.position {hold_input(commands.get(entity))}
                    else {recovery_move(commands.get(entity),destination)};
                let Some(action)=action else {continue;};
                action
            }
            Decision::YieldBehind(destination) => {
                // Reachability was already queried. MoveTo must not auto-acquire.
                if immobilized && destination!=own.position {continue;}
                let Some(action)=recovery_move(commands.get(entity),destination) else {continue;};
                action
            }
        };
        inputs.push((slot.player_id, PlayerInput { action: Some(action) }));
    }
    inputs.sort_by_key(|(player,_)| *player);
    Ok(inputs)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn bot_summoner_cleanse_owner_typed_loadout_ready_slot_and_read_only_boundaries() {
        use crate::runtime::summoner_runtime::{SummonerLoadout,SummonerCatalog,SummonerDefinition,SummonerOperation};
        let mut catalog=SummonerCatalog::new();
        for (id,operation) in [("arbitrary_cleanse",SummonerOperation::SelfControlCleanse),("other_cleanse",SummonerOperation::SelfControlCleanse),
            ("ordinary_heal",SummonerOperation::SelfHeal{amount:Fixed64::from_i32(200)})] {catalog.insert(id,SummonerDefinition{cooldown:Fixed64::from_i32(9),operation}).unwrap();}
        let mut loadout=SummonerLoadout::unavailable();assert!(choose_summoner_control_cleanse(1,&loadout,Some(&catalog),true).is_none());loadout.rebind_owner(1).unwrap();
        loadout.set_slot(0,Some("ordinary_heal".into())).unwrap();loadout.set_slot(1,Some("arbitrary_cleanse".into())).unwrap();
        let before=loadout.clone();assert_eq!(choose_summoner_control_cleanse(1,&loadout,Some(&catalog),true),Some(1));assert_eq!(loadout,before);
        for player in [0,2] {assert!(choose_summoner_control_cleanse(player,&loadout,Some(&catalog),true).is_none());}
        assert!(choose_summoner_control_cleanse(1,&loadout,None,true).is_none());assert!(choose_summoner_control_cleanse(1,&loadout,Some(&catalog),false).is_none());
        for raw in [-1,1,1024] {let mut value=serde_json::to_value(&loadout).unwrap();value["cooldown_remaining"]=serde_json::to_value([Fixed64::ZERO,Fixed64::from_raw(raw)]).unwrap();let cooling:SummonerLoadout=serde_json::from_value(value).unwrap();assert!(choose_summoner_control_cleanse(1,&cooling,Some(&catalog),true).is_none());}
        loadout.set_slot(0,Some("other_cleanse".into())).unwrap();assert_eq!(choose_summoner_control_cleanse(1,&loadout,Some(&catalog),true),Some(0));
        loadout.set_slot(0,None).unwrap();loadout.set_slot(1,Some("unknown".into())).unwrap();assert!(choose_summoner_control_cleanse(1,&loadout,Some(&catalog),true).is_none());
    }
    /// E187 §5.4: on nobu the jungler tours its own side's camps (nearest first from home, then
    /// the nearest remaining one), never a boss or a shared corner camp; maps without sided camps
    /// keep the ring of every camp in authoring order.
    #[test]
    fn nobu_jungle_patrol_tours_its_own_side_camps_and_skips_the_bosses() {
        let point=|(x,y):(i32,i32)|Vec2::new(Fixed64::from_i32(x),Fixed64::from_i32(y));
        let map=omoba_template_ids::moba_map_by_name("nobu").unwrap();
        let camps:Vec<_>=map.jungle_camps.iter().copied().map(MobaJungleCamp::new).collect();
        for side in 0..2 {
            let home=point(omoba_template_ids::moba_team_point(map.fountains,side).unwrap());
            let tour=jungle_patrol_points(&camps,side,home,|_|true);
            let mut own:Vec<_>=map.jungle_camps.iter().filter(|c|c.side==Some(side as u8)).map(|c|point(c.position)).collect();
            assert_eq!(tour.len(),11);
            assert!(map.jungle_camps.iter().filter(|c|c.has_tag(omoba_template_ids::MobaUnitTag::Boss) || c.side!=Some(side as u8))
                .all(|c|!tour.contains(&point(c.position))),"no boss, shared or enemy camp");
            let mut at=home;
            for stop in &tour {
                let nearest=*own.iter().min_by_key(|p|(**p-at).length_squared().raw()).unwrap();
                assert_eq!(*stop,nearest);own.retain(|p|*p!=nearest);at=*stop;
            }
        }
        let training=omoba_template_ids::moba_map_by_name("three_lane_training").unwrap();
        let camps:Vec<_>=training.jungle_camps.iter().copied().map(MobaJungleCamp::new).collect();
        assert_eq!(jungle_patrol_points(&camps,1,p(0),|_|false),training.jungle_camps.iter().map(|c|point(c.position)).collect::<Vec<_>>(),
            "maps without sided camps tour every camp");
    }
    /// E252: a jungler tours only the camps its own health and attack beat at full trade; a
    /// level-one hero beats none of nobu's, so it lanes; a strong one tours the easy camps first.
    #[test]
    fn nobu_junglers_tour_only_the_camps_their_hero_beats() {
        let map=omoba_template_ids::moba_map_by_name("nobu").unwrap();
        let camps:Vec<_>=map.jungle_camps.iter().copied().map(MobaJungleCamp::new).collect();
        let f=Fixed64::from_i32;
        let home=Vec2::new(f(7445),f(-7518));
        // A level-one hero: 1,400 HP, about 30 damage per second.
        assert!(jungle_patrol_points(&camps,0,home,|c|beats_camp(&c.definition,f(1400),f(30))).is_empty());
        // The easiest camp (3 x 926 HP, about 92 per second): 2,778 HP x 92 against 2,500 HP x 150.
        let easy=camps.iter().find(|c|c.definition.side==Some(0) && c.definition.members.len()==2
            && camp_strength(&c.definition).0==2778).expect("the assassins' camp");
        assert!(beats_camp(&easy.definition,f(2500),f(150)));
        assert!(!beats_camp(&easy.definition,f(1400),f(30)));
        let strong=jungle_patrol_points(&camps,0,home,|c|beats_camp(&c.definition,f(2500),f(150)));
        let all=jungle_patrol_points(&camps,0,home,|_|true);
        assert!(!strong.is_empty() && strong.len()<all.len(),"some camps, not every camp: {} of {}",strong.len(),all.len());
        assert!(strong.iter().all(|p|all.contains(p)));
        // Strength is symmetric: both sides admit the same number of camps.
        let away=Vec2::new(f(-7391),f(7203));
        assert_eq!(jungle_patrol_points(&camps,1,away,|c|beats_camp(&c.definition,f(2500),f(150))).len(),strong.len());
    }
    /// E187 §5.4: a boss is recognized by its disclosed presentation identity only while the team
    /// currently sees it; other identities and stale payloads are not bosses.
    #[test]
    fn disclosed_bosses_are_the_current_bodies_with_a_boss_identity() {
        let identity=|id:&str|encode_disclosed_baseline(&[(DISCLOSED_PRESENTATION_IDENTITY_SCHEMA_ID,
            crate::runtime::visibility::encode_disclosed_presentation_identity(id).unwrap())]);
        let mut runtime=TeamVisibilityRuntime::default();runtime.ensure_team(1);runtime.ensure_team(2);
        for id in [7,8,9] {runtime.teams.get_mut(&1).unwrap().index.current.insert(id);}
        runtime.latest_disclosed_baseline_by_canonical.insert(7,identity("north_epic_guardian"));
        runtime.latest_disclosed_baseline_by_canonical.insert(8,identity("neutral_130_wild_bear"));
        runtime.latest_disclosed_baseline_by_canonical.insert(9,vec![0;4]);
        runtime.latest_disclosed_baseline_by_canonical.insert(10,identity("south_epic_guardian"));
        let bosses=["north_epic_guardian","south_epic_guardian"];
        assert_eq!(disclosed_boss_ids(&runtime,1,&bosses),vec![7]);
        assert!(disclosed_boss_ids(&runtime,2,&bosses).is_empty());
        assert!(disclosed_boss_ids(&runtime,1,&[]).is_empty());
    }
    #[test]
    fn bot_cleanse_observation_uses_only_current_public_canonical_buff_status() {
        use crate::runtime::buff_visual_state::{BuffVisualSnapshot,BuffVisualState};
        let payload=|names:&[&str]|{let mut rows:Vec<_>=names.iter().map(|name|(omoba_template_ids::buff_by_name(name).unwrap().raw(),1024)).collect();rows.sort_unstable();BuffVisualSnapshot{buffs:BuffVisualState(rows),channel_totals:vec![]}.encode().unwrap()};
        for (names,expected) in [(vec![],5),(vec!["slow"],4),(vec!["silence","slow"],3),(vec!["root","silence"],2),(vec!["slow","stun"],1),(vec!["damage_shield"],5)]{assert_eq!(public_control_priority(&payload(&names)),Some(expected));}
        assert!(public_control_priority(&[255,0]).is_none());
        let mut runtime=TeamVisibilityRuntime::default();runtime.ensure_team(1);runtime.ensure_team(2);runtime.teams.get_mut(&1).unwrap().index.current.insert(7);
        let bytes=encode_disclosed_baseline(&[(crate::runtime::buff_visual_state::SCHEMA_ID,payload(&["stun"]))]);
        runtime.latest_disclosed_baseline_by_canonical.insert(7,bytes.clone());runtime.latest_disclosed_baseline_by_canonical.insert(8,bytes);
        assert_eq!(disclosed_control_priority(&runtime,1,7),Some(1));assert!(disclosed_control_priority(&runtime,1,8).is_none());assert!(disclosed_control_priority(&runtime,2,7).is_none());
        runtime.teams.get_mut(&1).unwrap().index.current.clear();assert!(disclosed_control_priority(&runtime,1,7).is_none());
        runtime.teams.get_mut(&1).unwrap().index.current.insert(7);runtime.latest_disclosed_baseline_by_canonical.insert(7,encode_disclosed_baseline(&[]));assert!(disclosed_control_priority(&runtime,1,7).is_none());
        runtime.latest_disclosed_baseline_by_canonical.insert(7,vec![0;4]);assert!(disclosed_control_priority(&runtime,1,7).is_none());
    }
    #[test]
    fn combat_navigation_skips_failed_chase_preserves_range_and_reconsiders() {
        let assignment=BotAssignment {player_id:1,role:BotRole::Mid,lane:0,escort_player_id:None};
        let seen=[unit(1,300,2,1,100),unit(2,400,2,1,100)];
        let choose=|range,admit:&mut dyn FnMut(Vec2)->bool|navigable_combat_decision(
            &assignment,1,p(0),p(900),&seen,Some(1),range,Fixed64::ZERO,admit);
        let mut queried=Vec::new();
        assert_eq!(choose(Fixed64::from_i32(100),&mut |point| {queried.push(point);point==p(400)}),Decision::Attack(2));
        assert_eq!(queried,vec![p(300),p(400)]);
        assert_eq!(choose(Fixed64::from_i32(100),&mut |_|true),Decision::Attack(1));
        assert_eq!(choose(Fixed64::from_i32(300),&mut |_|panic!("in range needs no path or LOS")),Decision::Attack(1));
        assert_eq!(choose(Fixed64::from_i32(100),&mut |_|false),Decision::Hold);
        assert_eq!(choose(Fixed64::ZERO,&mut |_|panic!("missing attack range")),Decision::Hold);
    }

    #[test]
    fn combat_navigation_bounds_candidates_and_preserves_observed_tower_guard() {
        let assignment=BotAssignment {player_id:1,role:BotRole::Carry,lane:0,escort_player_id:None};
        let seen:Vec<_>=(1..=MAX_TRAVEL_ROUTE_QUERIES as u64+4).map(|id|unit(id,200+id as i32*10,2,2,100)).collect();
        let mut queries=0;
        assert_eq!(navigable_combat_decision(&assignment,1,p(0),p(900),&seen,None,
            Fixed64::from_i32(100),Fixed64::ZERO, |_| {queries+=1;false}),Decision::Hold);
        assert_eq!(queries,MAX_TRAVEL_ROUTE_QUERIES);
        let creep=unit(1,200,2,2,100);let tower=unit(2,300,2,4,100);
        assert_eq!(navigable_combat_decision(&assignment,1,p(0),p(900),&[creep,tower],None,
            Fixed64::from_i32(100),Fixed64::ZERO, |_|false),Decision::Hold,"failed creep cannot hide unescorted tower");
        let jungle=BotAssignment {role:BotRole::Jungle,..assignment};
        let camps=[unit(1,200,0,3,100),unit(2,300,0,3,100)];
        assert_eq!(navigable_combat_decision(&jungle,1,p(0),p(900),&camps,Some(1),
            Fixed64::from_i32(100),Fixed64::ZERO,|point|point==p(300)),Decision::Attack(2));
    }

    #[test]
    fn lane_navigation_preserves_forward_order_and_reconsiders_failed_points() {
        let route=[p(100),p(200),p(300),p(400)];let mut queried=Vec::new();
        assert_eq!(reachable_lane_destination(&route,p(0),p(200),|point| {
            queried.push(point);point==p(400)
        }),Some(p(400)));
        assert_eq!(queried,vec![p(200),p(300),p(400)]);
        assert_eq!(reachable_lane_destination(&route,p(0),p(200), |_|true),Some(p(200)));
        assert_eq!(reachable_lane_destination(&route,p(0),p(400),|point|point==p(100)),None,"no ring wrap");
    }

    #[test]
    fn lane_navigation_bounds_queries_skips_arrival_and_handles_invalid_routes() {
        let route:Vec<_>=(0..=MAX_TRAVEL_ROUTE_QUERIES+4).map(|n|p(n as i32*100)).collect();let mut queried=Vec::new();
        assert_eq!(reachable_lane_destination(&route,p(0),p(0),|point| {queried.push(point);false}),None);
        assert_eq!(queried.len(),MAX_TRAVEL_ROUTE_QUERIES);
        assert_eq!(queried[0],p(100));
        assert_eq!(reachable_lane_destination(&[p(0),p(0),p(100)],p(0),p(0), |_|true),Some(p(100)));
        assert_eq!(reachable_lane_destination(&[p(0)],p(0),p(0), |_|panic!("arrived")),None);
        assert_eq!(reachable_lane_destination(&[],p(0),p(100), |_|panic!("empty")),None);
        assert_eq!(reachable_lane_destination(&[p(100)],p(0),p(200), |_|panic!("unknown")),None);
    }

    #[test]
    fn patrol_navigation_skips_failed_points_in_ring_order_without_blacklist() {
        let points=[p(1000),p(2000),p(3000)];let mut queried=Vec::new();
        assert_eq!(reachable_patrol_destination(&points,p(0),p(3000),|point| {
            queried.push(point);point==p(2000)
        }),Some(p(2000)));
        assert_eq!(queried,vec![p(3000),p(1000),p(2000)]);
        assert_eq!(reachable_patrol_destination(&points,p(0),p(3000), |_|true),Some(p(3000)));
        assert_eq!(reachable_patrol_destination(&[p(0),p(0),p(1000)],p(0),p(0), |_|true),Some(p(1000)));
        assert_eq!(reachable_patrol_destination(&[p(0)],p(0),p(0), |_|panic!("already arrived")),None);
        assert_eq!(reachable_patrol_destination(&[],p(0),p(0), |_|true),None);
        let many:Vec<_>=(1..=MAX_TRAVEL_ROUTE_QUERIES+4).map(|n|p(n as i32*100)).collect();let mut count=0;
        assert_eq!(reachable_patrol_destination(&many,p(0),p(100), |_| {count+=1;false}),None);
        assert_eq!(count,MAX_TRAVEL_ROUTE_QUERIES);
    }

    #[test]
    fn role_bot_jungle_farm_focus_keeps_area_skill_on_current_disclosed_camp() {
        let assignment=BotAssignment {player_id:1,role:BotRole::Jungle,lane:0,escort_player_id:None};
        let near=SeenUnit {canonical_id:7,position:p(100),team:0,kind:3,owner_player_id:0,hp_raw:100,max_hp_raw:100,threat:Fixed64::ZERO,radius:Fixed64::ZERO};
        let far=SeenUnit {canonical_id:8,position:p(600),..near};
        let cluster=SeenUnit {canonical_id:9,position:p(610),..near};
        let seen=[near,far,cluster];
        let focus=role_combat_focus(&assignment,1,p(0),&seen);
        assert_eq!(focus,Some(7));
        assert_eq!(role_decision_with_focus(&assignment,1,p(0),p(2000),&seen,focus, |_|true),Decision::Attack(7));
        let mut hero=Hero::new("fixture".into(),"fixture".into(),"fixture".into());
        hero.abilities=vec!["ranger_volley".into()];hero.ability_levels.insert("ranger_volley".into(),1);
        let hp=CProperty {hp:Fixed64::from_i32(100),mhp:Fixed64::from_i32(100),
            msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO};
        let policy=BotAbilityPolicy {caster_status:None,caster_no_status:None,caster_summon:None,ability:"ranger_volley".into(),intent:BotAbilityIntent::EnemyPoint {
            radius_key:"radius".into(),min_targets:1}};
        let cast=abilities::choose_cast_with_resources(&hero,BotRole::Jungle,1,p(0),&hp,
            &seen,&[policy.clone()],focus,|_,_|None,|_,_|None).unwrap();
        assert_eq!(cast.target_pos.unwrap().x,near.position.x.raw() as i32);
        let mut two=policy;two.intent=BotAbilityIntent::EnemyPoint {radius_key:"radius".into(),min_targets:2};
        let cast=abilities::choose_cast_with_resources(&hero,BotRole::Jungle,1,p(0),&hp,
            &seen,&[two],focus,|_,_|None,|_,_|None).unwrap();
        assert_eq!(cast.target_pos.unwrap().x,far.position.x.raw() as i32,"focus cannot bypass minimum coverage");
        assert_eq!(role_combat_focus(&assignment,1,p(0),&[far,cluster]),None,"hidden camp is not reconstructed");
        for invalid in [SeenUnit {hp_raw:0,..near},SeenUnit {team:1,..near},SeenUnit {kind:2,..near}] {
            assert_eq!(role_combat_focus(&assignment,1,p(0),&[invalid]),None);
        }
    }
    /// E596: a cast that ended without its effect waits out the backoff, for that hero only.
    #[test]
    fn a_bot_holds_off_a_cast_that_failed() {
        use crate::runtime::native::game_processor::FailedCasts;
        let mut world=World::new();
        let (hero,other)=(world.create_entity().build(),world.create_entity().build());
        let policy=|ability:&str|BotAbilityPolicy {caster_status:None,caster_no_status:None,caster_summon:None,ability:ability.into(),intent:BotAbilityIntent::EnemyHero};
        let policies=vec![policy("c25_falling_sakura"),policy("strike")];
        let mut failed=FailedCasts::default();
        failed.0.insert((hero,"c25_falling_sakura".into()),100);
        let backoff=backoff_ticks(Fixed64::ONE/Fixed64::from_i32(60));
        assert_eq!(backoff,120);
        let names=|entity,tick|without_failed(policies.as_slice().into(),Some(&failed),entity,tick,backoff)
            .iter().map(|policy|policy.ability.clone()).collect::<Vec<_>>();
        assert_eq!(names(hero,150),vec!["strike"]);
        assert_eq!(names(hero,220),vec!["c25_falling_sakura","strike"],"after the backoff");
        assert_eq!(names(other,150),vec!["c25_falling_sakura","strike"],"another hero's failure");
    }

    /// E433: an ability its owner set inactive (a05_counter_stance until it re-arms) is never picked.
    #[test]
    fn a_bot_skips_an_ability_its_hero_set_inactive() {
        use crate::runtime::native::ability_slots::{apply, ActiveSpec, ACTIVE_BUFF};
        let mut world=crate::runtime::StateInitializer::setup_campaign_ecs_world(&crate::runtime::StateInitializer::create_thread_pool());
        let mut row=Hero::default();row.abilities=vec!["stance".into(),"strike".into()];
        let hero=world.create_entity().with(row).build();
        let policy=|ability:&str|BotAbilityPolicy {caster_status:None,caster_no_status:None,caster_summon:None,ability:ability.into(),intent:BotAbilityIntent::EnemyHero};
        let policies=vec![policy("stance"),policy("strike")];
        let names=|world:&World|castable_policies(&policies,Some(&world.read_resource::<crate::runtime::ability_runtime::BuffStore>()),hero,|_|true)
            .iter().map(|policy|policy.ability.clone()).collect::<Vec<_>>();
        assert!(matches!(castable_policies(&policies,None,hero,|_|true),std::borrow::Cow::Borrowed(_)));
        assert_eq!(names(&world),vec!["stance","strike"]);
        apply(&mut world,hero,ACTIVE_BUFF,Fixed64::ONE,&ActiveSpec {ability:"stance".into(),active:false}.payload());
        assert_eq!(names(&world),vec!["strike"]);
        apply(&mut world,hero,ACTIVE_BUFF,Fixed64::ONE,&ActiveSpec {ability:"stance".into(),active:true}.payload());
        assert_eq!(names(&world),vec!["stance","strike"]);
    }
    /// E619: a policy's caster status precondition (v3 requires.has_status / not_status) holds
    /// before the bot picks it (原作 A12 秘矢 only in a12t_form).
    #[test]
    fn a_bot_casts_only_while_its_caster_status_precondition_holds() {
        let mut world=crate::runtime::StateInitializer::setup_campaign_ecs_world(&crate::runtime::StateInitializer::create_thread_pool());
        let mut row=Hero::default();row.abilities=vec!["arrow".into(),"strike".into()];
        let hero=world.create_entity().with(row).build();
        let arrow=BotAbilityPolicy {caster_status:Some("a12t_form".into()),caster_no_status:None,caster_summon:None,ability:"arrow".into(),intent:BotAbilityIntent::EnemyHero};
        let strike=BotAbilityPolicy {caster_status:None,caster_no_status:Some("a12t_form".into()),caster_summon:None,ability:"strike".into(),intent:BotAbilityIntent::EnemyHero};
        let policies=vec![arrow,strike];
        let names=|world:&World|castable_policies(&policies,Some(&world.read_resource::<crate::runtime::ability_runtime::BuffStore>()),hero,|_|true)
            .iter().map(|policy|policy.ability.clone()).collect::<Vec<_>>();
        assert_eq!(names(&world),vec!["strike"],"no form: only the one that needs its absence");
        world.write_resource::<crate::runtime::ability_runtime::BuffStore>().add(hero,"a12t_form",Fixed64::from_i32(5),serde_json::json!({}));
        assert_eq!(names(&world),vec!["arrow"],"in form");
        let json=serde_json::to_value(&policies[0]).unwrap();
        assert_eq!(json["caster_status"],"a12t_form");
        let plain:BotAbilityPolicy=serde_json::from_value(serde_json::json!({"ability":"strike","intent":{"kind":"enemy_hero"}})).unwrap();
        assert!(plain.caster_status.is_none() && plain.caster_no_status.is_none(),"absent fields default");
        assert!(serde_json::to_value(&plain).unwrap().get("caster_status").is_none(),"and are not written");
    }
    /// E648: a policy that needs the caster's own live summon (原作 B16 相移: its moon within 1000)
    /// is picked only while the caster's team disclosure holds one of that template that close.
    #[test]
    fn a_bot_casts_only_while_its_own_summon_precondition_holds() {
        use crate::runtime::visibility::{encode_demo_render_state, encode_disclosed_baseline, encode_disclosed_presentation_identity, DemoRenderState};
        let unit=|id:u64,x:i32,team:u32,player:u32|SeenUnit {canonical_id:id,position:Vec2::new(Fixed64::from_i32(x),Fixed64::ZERO),
            team,kind:4,owner_player_id:player,hp_raw:1024,max_hp_raw:1024,threat:Fixed64::ZERO,radius:Fixed64::from_i32(20)};
        let mut runtime=TeamVisibilityRuntime::default();
        for (id,template) in [(2,"b16d_moon"),(3,"b16d_moon"),(4,"other_pet")] {
            let render=DemoRenderState {x_raw:0,y_raw:0,team_id:1,kind:4,owner_player_id:1};
            runtime.latest_disclosed_baseline_by_canonical.insert(id,encode_disclosed_baseline(&[
                (DEMO_RENDER_COMPONENT_SCHEMA_ID,encode_demo_render_state(render)),
                (DISCLOSED_PRESENTATION_IDENTITY_SCHEMA_ID,encode_disclosed_presentation_identity(template).unwrap())]));
        }
        let own=unit(1,0,1,1);
        let need=|within|abilities::BotCasterSummon {template:"b16d_moon".into(),within};
        let owns=|seen:&[SeenUnit],within|owns_disclosed_summon(&runtime,seen,&own,1,&need(within));
        assert!(owns(&[own,unit(2,900,1,1)],Some(1000)),"its moon within 1000");
        assert!(owns(&[own,unit(2,1030,1,1)],Some(1000)),"edge to edge: 1030 minus both radii");
        assert!(!owns(&[own,unit(2,1050,1,1)],Some(1000)),"too far");
        assert!(owns(&[own,unit(2,5000,1,1)],None),"any distance without within");
        assert!(!owns(&[own,unit(3,100,1,2)],None),"an ally's moon is not the caster's");
        assert!(!owns(&[own,unit(4,100,1,1)],None),"another template");
        assert!(!owns(&[own,SeenUnit {hp_raw:0,..unit(2,100,1,1)}],None),"a dead moon");
        assert!(!owns(&[own],None),"no moon");
        let phase=BotAbilityPolicy {caster_status:None,caster_no_status:None,caster_summon:Some(need(Some(1000))),
            ability:"phase".into(),intent:BotAbilityIntent::EnemyHero};
        let hero=specs::World::new().create_entity().build();
        assert!(castable_policies(std::slice::from_ref(&phase),None,hero,|_|false).is_empty());
        assert_eq!(castable_policies(std::slice::from_ref(&phase),None,hero,|_|true).len(),1);
        let json=serde_json::to_value(&phase).unwrap();
        assert_eq!(json["caster_summon"],serde_json::json!({"template":"b16d_moon","within":1000}));
        assert_eq!(serde_json::from_value::<BotAbilityPolicy>(json).unwrap().caster_summon,phase.caster_summon);
        assert_eq!(abilities::validate_policies(&[BotAbilityPolicy {caster_summon:Some(need(Some(0))),..phase.clone()}]),Err("invalid bot caster summon"));
    }
    #[test]
    fn role_bot_lane_route_keeps_corners_and_rejoins_segments_without_clock_state() {
        let point=|x,y|Vec2::new(Fixed64::from_i32(x),Fixed64::from_i32(y));
        let route=[point(0,0),point(1000,0),point(1000,1000)];
        assert_eq!(route_destination(&route,point(600,0),None),Some(point(1000,0)));
        assert_eq!(route_destination(&route,point(949,0),Some(point(1000,0))),Some(point(1000,0)));
        assert_eq!(route_destination(&route,point(950,0),Some(point(1000,0))),Some(point(1000,1000)));
        assert_eq!(route_destination(&route,point(1000,600),None),Some(point(1000,1000)));
        assert_eq!(route_destination(&route,point(200,0),Some(point(1000,1000))),Some(point(1000,1000)));
        assert_eq!(route_destination(&route,point(1000,1000),None),Some(point(1000,1000)));
        let reverse:Vec<_>=route.iter().copied().rev().collect();
        assert_eq!(route_destination(&reverse,point(1000,600),None),Some(point(1000,0)));
        assert_eq!(route_destination(&[point(0,0),point(0,0),point(1000,0)],point(0,0),None),Some(point(1000,0)));
        assert_eq!(route_destination(&[point(0,0)],point(0,0),None),Some(point(0,0)));
        assert_eq!(route_destination(&[],point(0,0),None),None);
    }
    #[test]
    fn role_bot_patrol_advances_only_on_arrival_and_keeps_submitted_destination() {
        let point=|x|Vec2::new(Fixed64::from_i32(x),Fixed64::ZERO);
        let points=[point(0),point(1000),point(2000)];
        assert_eq!(patrol_destination(&points,point(100),None),Some(point(0)));
        // Crossing another waypoint's nearest region must not reverse travel.
        assert_eq!(patrol_destination(&points,point(100),Some(point(1000))),Some(point(1000)));
        assert_eq!(patrol_destination(&points,point(949),Some(point(1000))),Some(point(1000)));
        assert_eq!(patrol_destination(&points,point(950),Some(point(1000))),Some(point(2000)));
        assert_eq!(patrol_destination(&points,point(2000),Some(point(2000))),Some(point(0)));
        assert_eq!(patrol_destination(&points,point(1000),None),Some(point(2000)));
        assert_eq!(patrol_destination(&points,point(500),Some(point(999))),Some(point(0)));
        assert_eq!(patrol_destination(&[point(0)],point(0),Some(point(0))),Some(point(0)));
        assert_eq!(patrol_destination(&[point(0),point(0),point(1000)],point(0),None),Some(point(1000)));
        assert_eq!(patrol_destination(&[],point(0),None),None);
    }
    #[test]
    fn role_bot_persistent_hold_adapter_deduplicates_and_discards_stale_queue() {
        let is_hold=|action|matches!(action,Some(PlayerInputEnum::HoldPosition(h)) if !h.queued);
        assert!(is_hold(hold_input(None)));
        assert!(is_hold(hold_input(Some(&HeroCommandQueue::default()))));
        let mut commands=HeroCommandQueue {active:Some(HeroCommand::HoldPosition),queued:Vec::new()};
        assert_eq!(hold_input(Some(&commands)),None);
        commands.queued.push(HeroCommand::MoveTo {pos:p(500)});
        assert!(is_hold(hold_input(Some(&commands))));
        commands.active=Some(HeroCommand::AttackMove {pos:p(900)});
        assert!(is_hold(hold_input(Some(&commands))));
        let desired=p(300);
        assert!(matches!(recovery_move(Some(&commands),desired),Some(PlayerInputEnum::MoveTo(_))));
        commands.replace(HeroCommand::MoveTo {pos:desired});
        assert_eq!(recovery_move(Some(&commands),desired),None);
    }

    #[test]
    fn disclosed_siege_targets_follow_combat_priority_and_never_farm_structures() {
        let tower=unit(4,200,2,4,1);let base=unit(5,300,2,5,1);
        let locked=unit(6,10,2,6,1);let creep=unit(2,250,2,2,80);
        let wave=unit(8,300,1,2,100);
        for role in [BotRole::Top,BotRole::Mid,BotRole::Carry,BotRole::Support] {
            assert_eq!(decide(role,1,p(0),p(900),&[base,locked,tower,wave]),Decision::Attack(4));
            assert_eq!(decide(role,1,p(0),p(900),&[tower,creep]),Decision::Attack(2));
            for invalid in [SeenUnit {team:1,..tower},SeenUnit {team:0,..tower},
                SeenUnit {hp_raw:0,..tower},SeenUnit {position:p(1101),..tower},locked] {
                assert_eq!(decide(role,1,p(0),p(900),&[invalid]),Decision::Advance(p(900)));
            }
        }
        assert_eq!(decide(BotRole::Jungle,1,p(0),p(900),&[tower,base]),Decision::Hold);
        assert_eq!(decide(BotRole::Jungle,1,p(0),p(900),&[tower,base,wave]),Decision::Attack(4));
        assert!(carry_last_hit_target(1,p(0),&[tower,base],Fixed64::from_i32(100),
            Fixed64::from_i32(550),Fixed64::ZERO,|_|Some(Fixed64::ZERO)).is_none());
    }

    #[test]
    fn jungle_siege_route_candidates_are_bounded_ordered_and_reconsidered() {
        let near=unit(1,1500,2,5,100);let far=unit(2,2000,2,5,100);
        let mut queried=Vec::new();
        assert_eq!(jungle_siege_destination(1,p(0),&[far,near],|point| {
            queried.push(point);point==far.position
        }),Some(far.position));
        assert_eq!(queried,vec![near.position,far.position]);
        assert_eq!(jungle_siege_destination(1,p(0),&[far,near], |_|true),Some(near.position),
            "terrain changes must not inherit a blacklist");
        let candidates:Vec<_>=(0..MAX_TRAVEL_ROUTE_QUERIES as u64+4).map(|i|unit(i+1,1500+i as i32*100,2,5,100)).collect();
        let mut count=0;
        assert_eq!(jungle_siege_destination(1,p(0),&candidates, |_| {count+=1;false}),None);
        assert_eq!(count,MAX_TRAVEL_ROUTE_QUERIES);
        let assignment=BotAssignment {player_id:1,role:BotRole::Jungle,lane:0,escort_player_id:None};
        assert_eq!(role_decision_with_focus(&assignment,1,p(0),p(900),&[near],None, |_|false),
            Decision::Advance(p(900)));
        assert_eq!(role_decision_with_focus(&assignment,1,p(0),p(900),&[near],Some(9),
            |_|panic!("focus must avoid navigation work")),Decision::Attack(9));
    }

    #[test]
    fn jungle_siege_travel_uses_current_opportunities_and_preserves_local_priorities() {
        let assignment=BotAssignment {player_id:1,role:BotRole::Jungle,lane:0,escort_player_id:None};
        let tower=unit(4,1500,2,4,100);let wave=unit(8,1450,1,2,100);
        let base=unit(5,2000,2,5,100);let camp=unit(9,200,0,3,100);
        let decide=|seen:&[SeenUnit]|role_decision(&assignment,1,p(0),p(900),seen);
        assert_eq!(decide(&[tower,wave,base]),Decision::ApproachStructure(p(1500)));
        assert_eq!(decide(&[base,wave,tower]),Decision::ApproachStructure(p(1500)));
        assert_eq!(decide(&[tower,base]),Decision::ApproachStructure(p(2000)));
        for invalid in [SeenUnit {hp_raw:0,..wave},SeenUnit {team:2,..wave},SeenUnit {kind:1,..wave}] {
            assert_eq!(decide(&[tower,invalid]),Decision::Advance(p(900)));
        }
        for invalid in [SeenUnit {kind:6,..base},SeenUnit {hp_raw:0,..base},SeenUnit {team:1,..base}] {
            assert_eq!(decide(&[invalid]),Decision::Advance(p(900)));
        }
        assert_eq!(decide(&[tower,wave,camp]),Decision::Attack(9));
        let ally=SeenUnit {owner_player_id:3,..unit(3,150,1,1,100)};
        let enemy=unit(2,100,2,1,100);
        assert_eq!(decide(&[tower,wave,camp,ally,enemy]),Decision::Attack(2));
        assert_eq!(decide(&[SeenUnit {position:p(1000),..tower},base]),Decision::Hold,
            "local unescorted tower safety precedes distant travel");
        assert_eq!(decide(&[]),Decision::Advance(p(900)),"no remembered objective");
        let same_distance=SeenUnit {canonical_id:3,position:p(-1500),..base};
        assert_eq!(decide(&[tower,wave,same_distance]),Decision::ApproachStructure(p(-1500)));
        let mid=BotAssignment {role:BotRole::Mid,..assignment};
        assert_eq!(role_decision(&mid,1,p(0),p(900),&[tower,wave]),Decision::Advance(p(900)));
    }

    #[test]
    fn jungle_siege_reuses_wave_and_disclosure_gates_without_overriding_farm_or_assist() {
        let tower=unit(4,400,2,4,100);let base=unit(5,300,2,5,100);
        let wave=unit(8,450,1,2,100);let camp=unit(9,200,0,3,100);
        let locked=SeenUnit {kind:6,..base};
        let assignment=BotAssignment {player_id:1,role:BotRole::Jungle,lane:0,escort_player_id:None};
        assert_eq!(role_decision(&assignment,1,p(0),p(900),&[tower,wave,camp]),Decision::Attack(9));
        let ally=SeenUnit {owner_player_id:3,..unit(3,150,1,1,100)};
        let enemy=unit(2,100,2,1,100);
        assert_eq!(role_decision(&assignment,1,p(0),p(900),&[tower,wave,camp,ally,enemy]),Decision::Attack(2));
        assert_eq!(decide(BotRole::Jungle,1,p(0),p(900),&[enemy]),Decision::Advance(p(900)),
            "no new solo aggression without the existing assist observation");
        assert_eq!(decide(BotRole::Jungle,1,p(0),p(900),&[base]),Decision::Attack(5));
        for invalid in [locked,SeenUnit {hp_raw:0,..base},SeenUnit {team:1,..base},
            SeenUnit {position:p(551),..base}] {
            assert_eq!(decide(BotRole::Jungle,1,p(0),p(900),&[invalid]),Decision::Advance(p(900)));
        }
        assert_eq!(decide(BotRole::Jungle,1,p(-500),p(900),&[tower]),Decision::Hold);
        for invalid in [SeenUnit {hp_raw:0,..wave},SeenUnit {team:2,..wave},SeenUnit {kind:1,..wave}] {
            assert_eq!(decide(BotRole::Jungle,1,p(0),p(900),&[tower,invalid]),Decision::Hold);
        }
    }

    #[test]
    fn siege_wave_hold_uses_only_living_disclosed_allied_creeps() {
        let tower=unit(4,400,2,4,100);let wave=unit(8,450,1,2,100);
        assert_eq!(decide(BotRole::Mid,1,p(0),p(900),&[tower]),Decision::Hold);
        assert_eq!(decide(BotRole::Mid,1,p(0),p(900),&[tower,wave]),Decision::Attack(4));
        assert_eq!(decide(BotRole::Mid,1,p(-500),p(900),&[tower]),Decision::Hold);
        assert_eq!(decide(BotRole::Mid,1,p(0),p(900),&[unit(2,100,2,2,100),tower]),Decision::Attack(2));
        for invalid in [SeenUnit {hp_raw:0,..wave},SeenUnit {team:2,..wave},
            SeenUnit {kind:1,..wave},SeenUnit {kind:4,..wave},SeenUnit {position:p(1051),..wave}] {
            assert!(!disclosed_wave_at_tower(1,&tower,&[invalid]));
        }
    }
    #[test]
    fn unescorted_tower_yields_behind_nearby_allied_wave_and_holds_otherwise() {
        let tower=unit(4,900,2,4,100);
        let wave=unit(8,-200,1,2,100);
        let behind=Decision::YieldBehind(p(-900));
        for role in [BotRole::Top,BotRole::Mid,BotRole::Carry,BotRole::Support,BotRole::Jungle] {
            assert_eq!(decide(role,1,p(0),p(2000),&[tower,wave]),behind,"{role:?}");
            assert_eq!(decide(role,1,p(0),p(2000),&[tower]),Decision::Hold,"{role:?}: no creep");
        }
        let rear=unit(9,-400,1,2,100);
        assert_eq!(decide(BotRole::Carry,1,p(0),p(2000),&[rear,wave,tower]),behind,
            "stage behind the creep closest to the tower");
        assert_eq!(decide(BotRole::Mid,1,p(0),p(2000),&[tower,unit(8,-800,1,2,100)]),Decision::Hold,
            "a creep outside 700 is not a nearby wave");
        assert_eq!(decide(BotRole::Mid,1,p(0),p(2000),&[tower,unit(8,200,1,2,100)]),
            Decision::YieldBehind(p(-500)),"still inside aggro of the front creep steps back");
        assert_eq!(decide(BotRole::Mid,1,p(-500),p(2000),&[tower,unit(8,200,1,2,100)]),
            Decision::Advance(p(2000)),"outside the alert after backing off does not keep yielding");
        for invalid in [SeenUnit {hp_raw:0,..wave},SeenUnit {team:2,..unit(8,-600,1,2,100)},
            SeenUnit {kind:1,..wave},SeenUnit {kind:3,..wave}] {
            assert_eq!(decide(BotRole::Support,1,p(0),p(2000),&[tower,invalid]),Decision::Hold);
        }
        assert_eq!(decide(BotRole::Top,1,p(0),p(2000),&[SeenUnit {position:p(1101),..tower},wave]),
            Decision::Advance(p(2000)),"outside the 1100 alert");
        assert_eq!(decide(BotRole::Mid,1,p(0),p(2000),&[unit(4,400,2,4,100),unit(8,450,1,2,100)]),
            Decision::Attack(4),"650 gate still attacks");
        assert_eq!(decide(BotRole::Carry,1,p(0),p(2000),&[tower,wave,unit(2,100,2,2,80)]),
            Decision::Attack(2),"a disclosed enemy creep still outranks the yield");
        let diagonal_tower=SeenUnit {position:Vec2::new(Fixed64::from_i32(600),Fixed64::from_i32(800)),..tower};
        let diagonal_wave=SeenUnit {position:Vec2::new(Fixed64::from_i32(-120),Fixed64::from_i32(-160)),..wave};
        let Decision::YieldBehind(point)=decide(BotRole::Jungle,1,Vec2::ZERO,p(2000),&[diagonal_tower,diagonal_wave])
            else {panic!("diagonal yield")};
        let tower_gap=(diagonal_tower.position-point).length();
        assert!(tower_gap>(diagonal_tower.position-diagonal_wave.position).length());
        assert!(tower_gap>Fixed64::from_i32(650));
        let dropped=(point-diagonal_wave.position).length();
        assert!(dropped>Fixed64::from_i32(680) && dropped<=Fixed64::from_i32(700));
        let assignment=BotAssignment {player_id:1,role:BotRole::Carry,lane:0,escort_player_id:None};
        let seen=[tower,wave];
        assert_eq!(role_decision_with_focus(&assignment,1,p(0),p(2000),&seen,None,|_|false),Decision::Hold,
            "unreachable staging stays on the tower alert");
        assert_eq!(role_decision_with_focus(&assignment,1,p(0),p(2000),&seen,None,|_|true),behind);
        let jungle=BotAssignment {role:BotRole::Jungle,..assignment};
        let base=unit(5,2000,2,5,100);
        assert_eq!(role_decision(&jungle,1,p(0),p(900),&[tower,wave,base]),behind,
            "local body-block precedes distant siege");
        assert_eq!(role_decision(&jungle,1,p(0),p(900),&[tower,base]),Decision::Hold);
        let support=BotAssignment {player_id:4,role:BotRole::Support,lane:2,escort_player_id:Some(3)};
        let carry=SeenUnit {owner_player_id:3,..unit(3,400,1,1,100)};
        assert_eq!(role_decision(&support,1,p(0),p(2000),&[tower,wave,carry]),behind,
            "escort does not walk through the unescorted tower");
        assert_eq!(role_decision(&support,1,p(0),p(2000),&[carry]),Decision::Escort(p(400)));
    }
    #[test]
    fn carry_attack_priority_reserves_ready_and_matching_windup_not_backswing() {
        let mut attack=crate::runtime::TAttack::new(Fixed64::from_i32(45),Fixed64::ONE,
            Fixed64::from_i32(550),Fixed64::from_i32(1200));
        attack.asd_count=Fixed64::ONE;
        assert!(reserve_last_hit_attack(&attack,Fixed64::ONE,None,Some(7)));
        assert!(!reserve_last_hit_attack(&attack,Fixed64::ONE,None,None));
        attack.asd_count=Fixed64::ZERO;
        assert!(!reserve_last_hit_attack(&attack,Fixed64::ONE,None,Some(7)));
        attack.attack_phase=crate::runtime::AttackSequencePhase::Windup;
        attack.asd_count=Fixed64::from_raw(-100);
        assert!(reserve_last_hit_attack(&attack,Fixed64::ONE,Some(7),Some(7)));
        assert!(!reserve_last_hit_attack(&attack,Fixed64::ONE,Some(8),Some(7)));
        attack.attack_phase=crate::runtime::AttackSequencePhase::Backswing;
        attack.asd_count=Fixed64::from_raw(400);
        assert!(!reserve_last_hit_attack(&attack,Fixed64::ONE,Some(7),Some(7)));
    }
    #[test]
    fn incoming_damage_observation_carry_prioritizes_killable_not_lowest_hp() {
        let immune=unit(1,50,2,2,1);
        let killable=unit(2,100,2,2,40);
        let incoming=|id|Some(if id==1 {-Fixed64::ONE} else {Fixed64::ZERO});
        assert_eq!(carry_last_hit_target(1,p(0),&[immune,killable],Fixed64::from_i32(45),
            Fixed64::from_i32(550),Fixed64::ZERO,incoming),Some(2));
        assert_eq!(carry_last_hit_target(1,p(0),&[killable,immune],Fixed64::from_i32(45),
            Fixed64::from_i32(550),Fixed64::ZERO,incoming),Some(2));
        assert_eq!(carry_last_hit_target(1,p(0),&[killable],Fixed64::from_i32(45),
            Fixed64::from_i32(550),Fixed64::ZERO,|_|None),None);
        for invalid in [SeenUnit {team:1,..killable},SeenUnit {team:0,..killable},
            SeenUnit {kind:1,..killable},SeenUnit {hp_raw:0,..killable},
            SeenUnit {position:p(551),..killable}] {
            assert_eq!(carry_last_hit_target(1,p(0),&[invalid],Fixed64::from_i32(45),
                Fixed64::from_i32(550),Fixed64::ZERO,incoming),None);
        }
    }
    use crate::runtime::visibility::{encode_demo_render_state, encode_disclosed_baseline, DemoRenderState, TeamVisibilityState};
    fn p(x: i32) -> Vec2 { Vec2::new(Fixed64::from_i32(x), Fixed64::ZERO) }
    #[test]
    fn structure_safety_follows_each_structures_own_attack_range() {
        // E187: original towers reach 800 and general towers 1100; soldier camps never attack.
        let near=|threat:i32,x:i32|SeenUnit {threat:Fixed64::from_i32(threat),..unit(4,x,2,4,100)};
        // Training range 650: 1101 away is outside the 1100 alert, 1100 inside it (unchanged behaviour).
        assert_eq!(decide(BotRole::Mid,1,p(0),p(5000),&[near(650,1101)]),Decision::Advance(p(5000)));
        assert_eq!(decide(BotRole::Mid,1,p(0),p(5000),&[near(650,1100)]),Decision::Hold);
        // A general tower's 1100 range holds the hero back at 1500, outside the old fixed alert.
        assert_eq!(decide(BotRole::Mid,1,p(0),p(5000),&[near(1100,1500)]),Decision::Hold);
        // An allied creep inside that range (not within the old 650) draws its fire: attack.
        let wave=unit(8,600,1,2,100);
        assert_eq!(decide(BotRole::Mid,1,p(0),p(5000),&[near(1100,500),wave]),Decision::Attack(4));
        assert_eq!(decide(BotRole::Mid,1,p(0),p(5000),&[near(650,500),SeenUnit {position:p(1251),..wave}]),Decision::Hold);
        // A disclosed structure that never attacks is an objective (kind 5), not a tower.
        let mut runtime=TeamVisibilityRuntime::default();let _=&mut runtime;
        let camp=SeenUnit {kind:5,threat:Fixed64::ZERO,..unit(5,400,2,5,100)};
        assert_eq!(decide(BotRole::Mid,1,p(0),p(5000),&[camp]),Decision::Attack(5));
    }
    fn baseline(render:Vec<u8>,hp:i64) -> Vec<u8> {
        encode_disclosed_baseline(&[(DEMO_RENDER_COMPONENT_SCHEMA_ID,render),
            (DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID,[hp,Fixed64::from_i32(100).raw(),0,0,0]
                .into_iter().flat_map(i64::to_be_bytes).collect())])
    }
    fn unit(id:u64,x:i32,team:u32,kind:u8,hp:i32) -> SeenUnit {
        SeenUnit {canonical_id:id,position:p(x),team,kind,owner_player_id:0,hp_raw:Fixed64::from_i32(hp).raw(),max_hp_raw:100*1024,
            threat:if kind==4 {Fixed64::from_i32(DEFAULT_STRUCTURE_THREAT)} else {Fixed64::ZERO},radius:Fixed64::ZERO}
    }
    #[test]
    fn role_bots_identity_uses_visibility_generation_layout() {
        let mut world = World::new();
        let first = world.create_entity().build();
        let canonical = disclosed_identity(first);
        assert_eq!(canonical as u32, first.id());
        assert_eq!((canonical >> 32) as u32, first.gen().id() as u32);
        assert_ne!(canonical, entity_key(first));
        world.delete_entity(first).unwrap();
        world.maintain();
        let replacement = world.create_entity().build();
        assert_ne!(disclosed_identity(replacement), canonical);
    }
    #[test]
    fn role_bots_only_read_current_team_disclosures() {
        let mut runtime = TeamVisibilityRuntime::default();
        let mut team = TeamVisibilityState::new(1, 8);
        team.index.current.insert(7);
        runtime.teams.insert(1, team);
        let render = |x| encode_demo_render_state(DemoRenderState { x_raw: p(x).x.raw(), y_raw: 0, team_id: 2, kind: 1, owner_player_id: 9 });
        runtime.latest_disclosed_baseline_by_canonical.insert(7, baseline(render(100),10));
        runtime.latest_disclosed_baseline_by_canonical.insert(8, baseline(render(1),1)); // hidden nearest enemy
        let first = decide(BotRole::Mid,1,p(0),p(900),&disclosed_units(&runtime,1,|_|None));
        assert_eq!(first, Decision::Attack(7));
        runtime.latest_disclosed_baseline_by_canonical.insert(8,baseline(render(500),50));
        assert_eq!(first, decide(BotRole::Mid,1,p(0),p(900),&disclosed_units(&runtime,1,|_|None)));
        runtime.teams.get_mut(&1).unwrap().index.current.clear();
        assert_eq!(decide(BotRole::Mid,1,p(0),p(900),&disclosed_units(&runtime,1,|_|None)), Decision::Advance(p(900)));
        assert!(disclosed_units(&runtime,2,|_|None).is_empty());
    }
    #[test]
    fn role_bots_targets_are_role_specific_and_order_independent() {
        let units = vec![unit(9,10,2,1,100),unit(8,10,2,2,100),unit(2,1,1,1,100),
            unit(3,20,0,3,100),unit(1,1,2,0,100)];
        for role in [BotRole::Top,BotRole::Mid,BotRole::Carry,BotRole::Support] {
            let expected=Decision::Attack(if role==BotRole::Support {9} else {8});
            assert_eq!(decide(role,1,p(0),p(900),&units),expected);
            assert_eq!(decide(role,1,p(0),p(900),&units.iter().copied().rev().collect::<Vec<_>>()),expected);
        }
        assert_eq!(decide(BotRole::Jungle,1,p(0),p(900),&units),Decision::Attack(3));
        assert_eq!(route_destination(&[p(0),p(100),p(900)],p(90),None),Some(p(900)));
        assert_eq!(route_destination(&[],p(0),None),None);
    }
    #[test]
    fn jungle_assist_requires_visible_ally_and_observed_numbers_and_is_order_independent() {
        let assignment=BotAssignment {player_id:1,role:BotRole::Jungle,lane:1,escort_player_id:None};
        let own=SeenUnit {owner_player_id:1,..unit(1,0,1,1,100)};
        let ally=SeenUnit {owner_player_id:3,..unit(3,200,1,1,100)};
        let enemy=unit(8,250,2,1,40);let neutral=unit(9,1,0,3,100);
        let decide=|seen:&[SeenUnit]|role_decision(&assignment,1,p(0),p(900),seen);
        assert_eq!(decide(&[own,enemy,neutral]),Decision::Attack(9),"self cannot supply the ally gate");
        assert_eq!(decide(&[own,ally,enemy,neutral]),Decision::Attack(8));
        assert_eq!(decide(&[neutral,enemy,ally,own]),Decision::Attack(8));
        for invalid in [SeenUnit {hp_raw:0,..ally},SeenUnit {position:p(900),..ally},
            SeenUnit {team:2,..ally},SeenUnit {kind:2,..ally}] {
            assert_eq!(decide(&[own,invalid,enemy,neutral]),Decision::Attack(9));
        }
        assert_eq!(decide(&[own,ally,SeenUnit {hp_raw:0,..enemy},neutral]),Decision::Attack(9));
        assert_eq!(decide(&[own,ally,enemy,unit(10,260,2,1,30),unit(11,270,2,1,20),neutral]),
            Decision::Attack(9),"visible outnumbering keeps jungle combat");
        assert_eq!(decide(&[own,ally,enemy,unit(7,260,2,1,40),neutral]),Decision::Attack(8));
        assert_eq!(decide(&[]),Decision::Advance(p(900)));
    }

    #[test]
    fn role_bots_carry_prioritizes_living_low_health_creeps() {
        let seen=[unit(1,1,2,2,0),unit(2,20,2,2,80),unit(3,200,2,2,10),unit(4,1,2,1,1)];
        assert_eq!(decide(BotRole::Carry,1,p(0),p(900),&seen),Decision::Attack(3));
        assert_eq!(decide(BotRole::Mid,1,p(0),p(900),&seen),Decision::Attack(4));
        assert_eq!(decide(BotRole::Carry,1,p(0),p(900),&[unit(1,1,2,2,0)]),Decision::Advance(p(900)));
    }

    #[test]
    fn support_guard_focus_uses_only_living_local_escort_and_stable_enemy_proximity() {
        let assignment=BotAssignment {player_id:1,role:BotRole::Support,lane:0,escort_player_id:Some(3)};
        let carry=SeenUnit {owner_player_id:3,..unit(3,250,1,1,100)};
        let close=unit(2,50,2,1,100);let guard=unit(4,400,2,1,100);
        let focus=|seen:&[SeenUnit]|role_combat_focus(&assignment,1,p(0),seen);
        assert_eq!(focus(&[carry,close,guard]),Some(4));
        assert_eq!(focus(&[guard,close,carry]),Some(4));
        assert_eq!(role_decision(&assignment,1,p(0),p(900),&[carry,close,guard]),Decision::Attack(4));
        assert_eq!(focus(&[carry,guard,unit(5,400,2,1,1)]),Some(4),"tie uses canonical ID, not HP or iteration order");
        for invalid in [SeenUnit {team:2,..carry},SeenUnit {hp_raw:0,..carry},
            SeenUnit {kind:2,..carry},SeenUnit {owner_player_id:9,..carry},
            SeenUnit {position:p(551),..carry}] {
            assert_eq!(focus(&[invalid,guard]),None);
        }
        for invalid in [SeenUnit {team:1,..guard},SeenUnit {team:0,..guard},
            SeenUnit {kind:2,..guard},SeenUnit {hp_raw:0,..guard},SeenUnit {position:p(551),..guard}] {
            assert_eq!(focus(&[carry,invalid]),None);
        }
        let far_carry=SeenUnit {position:p(-350),..carry};
        assert_eq!(focus(&[far_carry,guard]),None,"enemy must also be within escort guard radius");
        assert_eq!(focus(&[carry,unit(8,-100,2,1,100)]),Some(8),"inclusive guard boundary");
        assert_eq!(focus(&[carry,unit(8,-101,2,1,100)]),None);
        assert_eq!(focus(&[guard]),None,"missing disclosed carry cannot be inferred");
    }
    #[test]
    fn role_bots_support_follows_only_living_disclosed_same_team_carry() {
        let assignment=BotAssignment {player_id:5,role:BotRole::Support,lane:2,escort_player_id:Some(9)};
        let mut carry=unit(1,400,1,1,100); carry.owner_player_id=9;
        assert_eq!(role_decision(&assignment,1,p(0),p(900),&[carry]),Decision::Escort(p(400)));
        assert_eq!(role_decision(&assignment,1,p(350),p(900),&[carry]),Decision::Escort(p(350)));
        carry.hp_raw=0;
        assert_eq!(role_decision(&assignment,1,p(0),p(900),&[carry]),Decision::Advance(p(900)));
        carry.hp_raw=1; carry.team=2; carry.position=p(800);
        assert_eq!(role_decision(&assignment,1,p(0),p(900),&[carry]),Decision::Advance(p(900)));
        assert_eq!(role_decision(&assignment,1,p(0),p(900),&[]),Decision::Advance(p(900)));
    }
    #[test]
    fn role_bots_baseline_decoder_rejects_missing_invalid_and_ambiguous_health() {
        let mut runtime=TeamVisibilityRuntime::default();
        runtime.ensure_team(1); runtime.teams.get_mut(&1).unwrap().index.current.insert(7);
        let render=encode_demo_render_state(DemoRenderState {x_raw:0,y_raw:0,team_id:2,kind:2,owner_player_id:0});
        runtime.latest_disclosed_baseline_by_canonical.insert(7,baseline(render.clone(),1));
        assert_eq!(disclosed_units(&runtime,1,|_|None).len(),1);
        for bytes in [baseline(render.clone(),-1),baseline(render.clone(),Fixed64::from_i32(101).raw()),
            encode_disclosed_baseline(&[(DEMO_RENDER_COMPONENT_SCHEMA_ID,render.clone())]),
            encode_disclosed_baseline(&[(DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID,vec![0;40]),
                (DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID,vec![0;40])]),vec![255;4]] {
            runtime.latest_disclosed_baseline_by_canonical.insert(7,bytes);
            assert!(disclosed_units(&runtime,1,|_|None).is_empty());
        }
        let mut trailing=baseline(render,1); trailing.push(0);
        assert!(decode_disclosed_components(&trailing).is_none());
    }
}

#[cfg(test)]
mod jungle_response_tests {
    use super::*;
    fn p(x:i32)->Vec2 {Vec2::new(Fixed64::from_i32(x),Fixed64::ZERO)}
    fn unit(id:u64,x:i32,team:u32,kind:u8,owner:u32)->SeenUnit {
        SeenUnit {canonical_id:id,position:p(x),team,kind,owner_player_id:owner,hp_raw:100,max_hp_raw:100,threat:Fixed64::ZERO,radius:Fixed64::ZERO}
    }

    /// E585: an enemy hero near an allied hero or tower within reach draws the jungler; one near
    /// only the jungler itself, out of reach, or unreachable does not.
    #[test]
    fn a_jungler_goes_to_an_enemy_hero_at_an_ally_or_tower() {
        let me=unit(1,0,1,1,5);
        let ally=unit(2,2000,1,1,6);
        let enemy=unit(3,2500,2,1,7);
        assert_eq!(jungle_response_destination(5,1,p(0),&[me,ally,enemy],|_|true),Some(p(2500)));
        let tower=unit(4,3000,1,4,0);
        assert_eq!(jungle_response_destination(5,1,p(0),&[me,tower,enemy],|_|true),Some(p(2500)),"defending a tower");
        assert_eq!(jungle_response_destination(5,1,p(0),&[me,enemy],|_|true),None,"no one to help");
        let far=unit(3,5000,2,1,7);let far_ally=unit(2,4800,1,1,6);
        assert_eq!(jungle_response_destination(5,1,p(0),&[me,far_ally,far],|_|true),None,"out of reach");
        assert_eq!(jungle_response_destination(5,1,p(0),&[me,ally,enemy],|_|false),None,"unreachable");
        // An enemy at an allied tower is an assist target, the tower its ally.
        let close=unit(3,300,2,1,7);let home=unit(4,500,1,4,0);
        assert_eq!(jungle_assist_target(5,1,p(0),&[me,close,home]),Some(3));
    }
}
