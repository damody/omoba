//! What every lane minion and lane tower does this tick. The decisions read only the state the tick
//! began with, so they are made in parallel over one index of the field; the caller commits them in
//! canonical unit order. The rules are the plain scan's (`scanned`, which every test's match is held to): the
//! index only skips units the scan would have refused or ranked behind the one it picks.
use super::*;
use crate::runtime::native::spatial_grid::PointGrid;
use crate::runtime::native::summon_navigation::{slip_past, Body};
use rayon::prelude::*;

/// Units decided by one job at least.
const JOB: usize = 32;

/// The committed components the decisions read.
pub(super) struct Field<'a> {
    pub positions: &'a specs::ReadStorage<'a, Pos>,
    pub properties: &'a specs::ReadStorage<'a, CProperty>,
    pub bodies: &'a specs::ReadStorage<'a, Unit>,
    pub radii: Option<&'a specs::ReadStorage<'a, CollisionRadius>>,
    pub regions: &'a BlockedRegions,
    pub buffs: &'a crate::runtime::BuffStore,
    pub visibility: Option<&'a crate::runtime::TeamVisibilityRuntime>,
}

impl Field<'_> {
    fn radius(&self, entity: Entity) -> Fixed64 {
        self.radii.and_then(|radii| radii.get(entity)).map_or(Fixed64::ZERO, |radius| radius.0.max(Fixed64::ZERO))
    }
    fn living(&self, entity: Entity) -> bool { self.properties.get(entity).is_some_and(|p| p.hp > Fixed64::ZERO) }
}

/// The unit a decision is aimed at.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) struct Aim { pub entity: Entity, pub role: LaneRole, pub at: Vec2 }

/// One unit's tick, to be committed by the caller.
#[derive(Clone, Debug, PartialEq)]
pub(super) struct Decision {
    /// Index into the units the decisions were made for.
    pub unit: usize,
    pub from: Vec2,
    pub aim: Option<Aim>,
    pub protects: bool,
    /// What is left of the last attack's recovery.
    pub remaining: Fixed64,
    pub act: Act,
}

#[derive(Clone, Debug, PartialEq)]
pub(super) enum Act {
    /// Stunned, rooted, or nothing to do.
    Stay,
    /// The target is in reach; `strike` is the attack that starts now (its damage before a tower's
    /// ramp, and its interval).
    Engage { strike: Option<(Fixed64, Fixed64)> },
    Walk { to: Vec2, waypoint: usize },
}

#[derive(Clone, Copy)]
struct Foe { entity: Entity, role: LaneRole, lane: usize, at: Vec2, radius: Fixed64, key: u64 }

/// What one side's units may attack, and the crowd of its living minions.
struct Side {
    /// Living minions of this side in unit order, and whether the other side may attack each.
    creeps: Vec<(Foe, bool)>,
    grid: PointGrid,
    /// This side's attackable units that are not minions.
    others: Vec<Foe>,
    widest: Fixed64,
}

/// A foe's place in its side's lists, by entity index.
#[derive(Clone, Copy)]
enum Place { Creep(u8, u32), Other(u8, u32) }

struct Index<'a> {
    sides: [Side; 2],
    places: Vec<Option<Place>>,
    #[cfg(test)]
    units: &'a [LaneUnit],
    #[cfg(not(test))]
    units: std::marker::PhantomData<&'a ()>,
}

impl<'a> Index<'a> {
    fn new(state: &MobaMatch, units: &'a [LaneUnit], field: &Field) -> Self {
        // Each unit as the other side's foe, and whether it may be attacked.
        let foes: Vec<Option<(Foe, bool)>> = units.par_iter().with_min_len(128).map(|unit| {
            let at = field.living(unit.entity).then(|| field.positions.get(unit.entity)).flatten()?.0;
            let watching = field.visibility.and_then(|v| v.teams.get(&state.config.teams[1 - usize::from(unit.team)]));
            let open = watching.is_none_or(|team| team.index.current.contains(&crate::runtime::canonical_entity_id(unit.entity)))
                && state.structure_unlocked(unit)
                // 無敵與攻擊免疫的單位不是普攻目標（rules::vocab）。
                && (field.buffs.is_bare(unit.entity) || !crate::runtime::native::rules::vocab::invulnerable(field.buffs, unit.entity)
                    && !crate::runtime::native::rules::vocab::attack_immune(field.buffs, unit.entity));
            Some((Foe { entity: unit.entity, role: unit.role, lane: unit.lane, at, radius: field.radius(unit.entity), key: entity_key(unit.entity) }, open))
        }).collect();
        let gather = |side: usize| {
            let (mut creeps, mut points, mut others, mut widest, mut placed) = (Vec::new(), Vec::new(), Vec::new(), Fixed64::ZERO, Vec::new());
            for (unit, foe) in units.iter().zip(&foes).filter(|(unit, _)| usize::from(unit.team) == side) {
                let Some((foe, open)) = *foe else { continue };
                let at = foe.at;
                if open { widest = widest.max(foe.radius); }
                let place = if unit.role == LaneRole::Creep {
                    creeps.push((foe, open));
                    points.push(at);
                    Place::Creep(side as u8, creeps.len() as u32 - 1)
                } else if open {
                    others.push(foe);
                    Place::Other(side as u8, others.len() as u32 - 1)
                } else { continue };
                placed.push((unit.entity.id() as usize, place));
            }
            (Side { creeps, grid: PointGrid::new(&points), others, widest }, placed)
        };
        let ((first, one), (second, other)) = rayon::join(|| gather(0), || gather(1));
        let mut places = vec![None; one.iter().chain(&other).map(|row| row.0 + 1).max().unwrap_or(0)];
        for (id, place) in one.into_iter().chain(other) { places[id] = Some(place); }
        Self { sides: [first, second], places,
            #[cfg(test)]
            units,
            #[cfg(not(test))]
            units: std::marker::PhantomData }
    }

    /// `entity` as something the other side may attack.
    fn foe(&self, entity: Entity, of: usize) -> Option<&Foe> {
        let foe = match self.places.get(entity.id() as usize).copied().flatten()? {
            Place::Creep(side, at) if usize::from(side) == of => { let (foe, open) = &self.sides[of].creeps[at as usize]; open.then_some(foe)? }
            Place::Other(side, at) if usize::from(side) == of => &self.sides[of].others[at as usize],
            _ => return None,
        };
        (foe.entity == entity).then_some(foe)
    }
}

/// What `unit` attacks or walks to: a champion it protects first, then the target it had, then the
/// kind of unit, the distance and the canonical order.
fn choose(state: &MobaMatch, index: &Index, unit: &LaneUnit, from: Vec2, range: Fixed64, aggro: Fixed64, radius: Fixed64, sieging: bool)
    -> Option<(Foe, bool)>
{
    let foes = &index.sides[1 - usize::from(unit.team)];
    let distance = |foe: &Foe| (foe.at - from).length_squared();
    // Aggro stays centre to centre; a tower's aggro is its attack range, so it also admits its edge reach (E555).
    let aggro_squared = aggro * aggro;
    let in_range = |foe: &Foe, squared: Fixed64| {
        squared <= aggro_squared || within_attack_reach(from, foe.at, range, radius, foe.radius)
    };
    let admits = |foe: &Foe| {
        (!unit.role.is_tower() || matches!(foe.role, LaneRole::Hero | LaneRole::Creep))
            && (matches!(foe.role, LaneRole::Hero | LaneRole::Base | LaneRole::NexusTower) || foe.lane == unit.lane)
            && in_range(foe, distance(foe))
    };
    // Whoever attacked a champion of ours nearby comes before everybody; there are few of them.
    let rank = |role: LaneRole| match role { LaneRole::Creep => 0, LaneRole::Hero => 1,
        LaneRole::Tower | LaneRole::Inhibitor | LaneRole::NexusTower => 2, LaneRole::Base => 3 };
    if !sieging {
        let mut last = None;
        let guarded = state.champion_aggression.iter().filter_map(|((attacker, _), aggression)| {
            if last.replace(*attacker) == Some(*attacker) { return None; }
            index.foe(aggression.attacker, 1 - usize::from(unit.team)).filter(|foe| foe.key == *attacker && admits(foe))
        }).filter(|foe| state.units.get(&foe.key).is_some_and(|other| state.protects_champion(unit, from, other, sieging)))
            .min_by_key(|foe| (unit.target != Some(foe.entity), rank(foe.role), distance(foe).raw(), foe.key));
        if let Some(foe) = guarded { return Some((*foe, true)); }
    }
    // The target it had, unless it only had it to protect a champion.
    if let Some(foe) = unit.target.filter(|_| !unit.target_protected)
        .and_then(|target| index.foe(target, 1 - usize::from(unit.team))).filter(|foe| admits(foe)) {
        return Some((*foe, false));
    }
    // The nearest minion.
    let reach = aggro.max(range + radius + foes.widest).max(Fixed64::ZERO);
    let nearest = std::cell::Cell::new(None::<(i64, u64, u32)>);
    foes.grid.each_outward(from, reach.raw(), |at| {
        let (foe, open) = &foes.creeps[at as usize];
        if !open || foe.lane != unit.lane { return; }
        // This grid contains only creeps and the lane was checked above.
        let squared = distance(foe);
        let row = (squared.raw(), foe.key, at);
        if nearest.get().is_none_or(|best| row < best) && in_range(foe, squared) { nearest.set(Some(row)); }
    }, |bound| nearest.get().is_none_or(|(best, _, _)| {
        let bound = Fixed64::from_raw(bound);
        (bound * bound).raw() <= best
    }));
    if let Some((_, _, at)) = nearest.get() { return Some((foes.creeps[at as usize].0, false)); }
    foes.others.iter().filter(|foe| admits(foe)).min_by_key(|foe| (rank(foe.role), distance(foe).raw(), foe.key)).map(|foe| (*foe, false))
}

/// [`choose`] by looking at every unit of the match, as it was before there was an index.
#[cfg(test)]
fn scanned(state: &MobaMatch, units: &[LaneUnit], field: &Field, unit: &LaneUnit, from: Vec2, range: Fixed64, aggro: Fixed64, sieging: bool)
    -> Option<(Entity, bool)>
{
    use crate::runtime::native::rules::vocab;
    units.iter().filter(|other| other.team != unit.team)
        .filter(|other| !unit.role.is_tower() || matches!(other.role, LaneRole::Hero | LaneRole::Creep))
        .filter(|other| field.visibility.and_then(|v| v.teams.get(&state.config.teams[usize::from(unit.team)]))
            .is_none_or(|team| team.index.current.contains(&crate::runtime::canonical_entity_id(other.entity))))
        .filter(|other| field.living(other.entity) && state.structure_unlocked(other))
        .filter(|other| !vocab::invulnerable(field.buffs, other.entity) && !vocab::attack_immune(field.buffs, other.entity))
        .filter(|other| matches!(other.role, LaneRole::Hero | LaneRole::Base | LaneRole::NexusTower) || other.lane == unit.lane)
        .filter_map(|other| field.positions.get(other.entity).map(|at| (other, at.0, (at.0 - from).length_squared())))
        .filter(|(other, at, distance)| *distance <= aggro * aggro
            || within_attack_reach(from, *at, range, field.radius(unit.entity), field.radius(other.entity)))
        .map(|(other, _, distance)| (other, distance, state.protects_champion(unit, from, other, sieging)))
        .min_by_key(|(other, distance, protects)| (!protects,
            unit.target != Some(other.entity) || (unit.target_protected && !protects),
            match other.role { LaneRole::Creep => 0, LaneRole::Hero => 1,
                LaneRole::Tower | LaneRole::Inhibitor | LaneRole::NexusTower => 2, LaneRole::Base => 3 },
            distance.raw(), entity_key(other.entity)))
        .map(|(other, _, protects)| (other.entity, protects))
}

fn decide(state: &MobaMatch, index: &Index, field: &Field, at: usize, unit: &LaneUnit, dt: Fixed64,
    near: &mut Vec<Body>) -> Option<Decision> {
    if !matches!(unit.role, LaneRole::Creep | LaneRole::Tower | LaneRole::NexusTower) || !field.living(unit.entity) { return None; }
    let creep = unit.role == LaneRole::Creep;
    let stats = crate::runtime::UnitStats::from_refs(field.buffs, false);
    let from = field.positions.get(unit.entity).expect("lane unit position").0;
    let body = field.bodies.get(unit.entity);
    let base_range = body.map(|body| body.attack_range).unwrap_or_else(|| Fixed64::from_i32(if creep { 140 } else { 650 }));
    let range = if creep { stats.final_attack_range(base_range, unit.entity) } else { base_range };
    let aggro = if creep { range.max(Fixed64::from_i32(700)) } else { range };
    let radius = field.radius(unit.entity);
    let sieging = creep && unit.target.and_then(|target| state.units.get(&entity_key(target)))
        .is_some_and(|target| target.role.is_tower() && field.living(target.entity) && field.positions.get(target.entity)
            .is_some_and(|pos| within_attack_reach(from, pos.0, range, radius, field.radius(target.entity))));
    let chosen = choose(state, index, unit, from, range, aggro, radius, sieging);
    #[cfg(test)]
    assert_eq!(chosen.map(|(foe, protects)| (foe.entity, protects)), scanned(state, index.units, field, unit, from, range, aggro, sieging),
        "the index picks what the scan of every unit picks");
    let remaining = (unit.attack_remaining - dt).max(Fixed64::ZERO);
    let decision = |act| Some(Decision { unit: at, from, aim: chosen.map(|(foe, _)| Aim { entity: foe.entity, role: foe.role, at: foe.at }),
        protects: chosen.is_some_and(|(_, protects)| protects), remaining, act });
    // These attacks are instantaneous: committed recovery still ages, but
    // a stunned creep cannot start another attack or advance its route.
    if creep && field.buffs.is_stunned(unit.entity) { return decision(Act::Stay); }
    if let Some((foe, _)) = chosen {
        // Edge-to-edge attack reach (E555); short of it the creep keeps walking in.
        if within_attack_reach(from, foe.at, range, radius, foe.radius) {
            let strikes = remaining <= Fixed64::ZERO && !(creep && field.buffs.is_disarmed(unit.entity));
            return decision(Act::Engage { strike: strikes.then(|| {
                let base = Fixed64::from_i32(body.map_or(if creep { 24 } else { 90 }, |body| body.base_damage));
                if creep {
                    (stats.normal_attack_physical(base, unit.entity),
                        stats.final_attack_interval(unit.base_attack_interval, unit.entity).max(Fixed64::from_raw(1)))
                } else { (base, unit.base_attack_interval) }
            }) });
        }
    }
    if !creep || field.buffs.is_rooted(unit.entity) { return decision(Act::Stay); }
    let step = stats.final_move_speed(field.properties.get(unit.entity).expect("lane property").msd, unit.entity) * dt;
    let straight = |destination: Vec2| {
        let diff = destination - from;
        let distance = diff.length();
        if distance > Fixed64::ZERO { from + diff * (step.min(distance) / distance) } else { from }
    };
    let mut waypoint = unit.next_waypoint;
    let mapped = state.config.map_id.is_some();
    let to = match chosen {
        Some((foe, _)) if mapped => crate::tick::hero_command_tick::static_step_toward(from, foe.at, step, Fixed64::from_i32(20), field.regions),
        Some((foe, _)) => straight(foe.at),
        // Preserve the previously verified straight-lane integration.
        None if !mapped => straight(position(&state.config, 1 - usize::from(unit.team), Fixed64::ZERO)),
        None => crate::tick::hero_command_tick::static_advance_route(&state.routes[unit.lane][usize::from(unit.team)],
            &mut waypoint, from, step, Fixed64::from_i32(20), field.regions),
    };
    // A walking creep slips past its own side's of the same lane. Overlaps add up in any order.
    let to = if mapped {
        let own = Fixed64::from_i32(CREEP_BODY_RADIUS);
        let friends = &index.sides[usize::from(unit.team)];
        near.clear();
        friends.grid.each_near(from, (own + own).raw(), |at| {
            let friend = &friends.creeps[at as usize].0;
            if friend.lane == unit.lane { near.push(Body { at: friend.at, radius: own, order: friend.key }); }
        });
        slip_past(Body { at: from, radius: own, order: entity_key(unit.entity) }, to, near.drain(..), field.regions)
    } else { to };
    decision(Act::Walk { to, waypoint })
}

/// Every unit's decision in the units' order; units that decide nothing have no row.
pub(super) fn decisions(state: &MobaMatch, units: &[LaneUnit], field: &Field, dt: Fixed64, pool: Option<&rayon::ThreadPool>) -> Vec<Decision> {
    let lap = crate::runtime::span_probe::span("mb.index");
    let make = || Index::new(state, units, field);
    let index = match pool { Some(pool) => pool.install(make), None => make() };
    drop(lap);
    let terrain = crate::tick::hero_command_tick::TerrainIndex::cached(field.regions);
    let job = |(first, units): (usize, &[LaneUnit])| {
        let _terrain = crate::tick::hero_command_tick::TerrainIndex::hold_as(field.regions, terrain.clone());
        let mut near = Vec::new();
        let mut decisions = Vec::with_capacity(units.len());
        for (at, unit) in units.iter().enumerate() {
            if let Some(row) = decide(state, &index, field, first + at, unit, dt, &mut near) {
                decisions.push(row);
            }
        }
        decisions
    };
    if units.len() <= JOB { return job((0, units)); }
    let run = || {
        // A few jobs a worker: a crowded lane's minions take longer than a walking file's.
        let size = units.len().div_ceil(rayon::current_num_threads() * 4).max(JOB);
        units.par_chunks(size).enumerate().map(|(chunk, units)| job((chunk * size, units))).collect::<Vec<_>>()
    };
    let rows = match pool { Some(pool) => pool.install(run), None => run() };
    let mut decisions = Vec::with_capacity(rows.iter().map(Vec::len).sum());
    for chunk in rows { decisions.extend(chunk); }
    decisions
}
