//! Explicit, settled on_tower_tick requests only. No hook replay or speculative handles.
use super::ParallelAdapterCache;
use crate::comp::{Faction, Outcome};
use crate::runtime::{native::{dummy_unit, summon_navigation}, OwnedEcsPool};
use omoba_sim::{Fixed64, Vec2};
use rayon::prelude::*;
use specs::{Entity, Join};
use std::collections::{BTreeMap, BTreeSet};

#[derive(Clone, Copy, Eq, PartialEq, Ord, PartialOrd)]
pub(crate) struct Key {
    pub tick: u64,
    pub source: Entity,
    pub local: u32,
}

pub(crate) struct Request {
    pub key: Key,
    /// Index in the canonical tagged slice, never a worker index.
    pub ordinal: usize,
    pub owner: Entity,
    pub faction: Faction,
    pub player: Option<u32>,
    pub unit: String,
    pub pos: Vec2,
    pub duration: Fixed64,
    pub cancelled: bool,
}

#[derive(Clone, Copy, Debug)]
pub(crate) enum Reject { Cancelled, Stale, Invalid, HookLimit, Blocked, Full }

struct Lane {
    occupied: Vec<(Vec2, Fixed64)>,
    rows: Vec<(usize, Fixed64, bool, Option<Vec2>)>,
}

// This guard owns only this batch's entities until the ordered result is transferred.
struct Held<'a, 'w> {
    cache: &'a ParallelAdapterCache<'w>,
    ids: Vec<Entity>,
}
impl Drop for Held<'_, '_> {
    fn drop(&mut self) {
        for id in self.ids.drain(..) { self.cache.release_reserved(id); }
    }
}

#[must_use = "dropping an unpublished batch retires its reservations"]
pub(crate) struct Reserved<'a, 'w> {
    held: Held<'a, 'w>,
    rows: Vec<(usize, Key, Result<Outcome, Reject>)>,
}

impl Reserved<'_, '_> {
    /// Route by validated tagged index. Keep ownership until the whole batch is in
    /// the private result vector. A missing destination cancels before any write.
    pub(crate) fn publish_tagged<T>(
        mut self, results: &mut [Option<T>], book: &mut Published,
        sink: impl Fn(&mut T) -> &mut Vec<Outcome>,
    ) -> Result<(), &'static str> {
        for &(at, _, ref row) in &self.rows {
            if row.is_ok() && !matches!(results.get(at), Some(Some(_))) {
                return Err("missing summon destination");
            }
        }
        for (at, key, row) in self.rows {
            if let Ok(outcome) = row {
                let Outcome::SpawnSummoned { entity, owner, .. } = &outcome else { unreachable!() };
                book.0.insert(*entity, (key, *owner, false));
                sink(results[at].as_mut().expect("validated summon destination")).push(outcome);
            }
        }
        self.held.ids.clear();
        Ok(())
    }

}

/// One exclusive allocation phase, between hooks and publication. Caller drains the
/// tick's requests once. An invalid envelope rejects the batch before allocation.
/// A published ID means reserved, not yet committed or disclosed.
pub(crate) fn reserve<'a, 'w>(
    cache: &'a mut ParallelAdapterCache<'w>, pool: &OwnedEcsPool, tick: u64,
    tagged: &[Entity], mut requests: Vec<Request>,
) -> Result<Reserved<'a, 'w>, &'static str> {
    if requests.is_empty() {
        return Ok(Reserved { held: Held {cache, ids: Vec::new()}, rows: Vec::new() });
    }
    requests.sort_unstable_by_key(|r| (r.ordinal, r.key.local));
    let mut keys = BTreeSet::new();
    for r in &requests {
        if r.key.tick != tick || tagged.get(r.ordinal) != Some(&r.key.source)
            || !keys.insert(r.key) { return Err("stale or duplicate summon envelope"); }
    }
    let mut lanes = BTreeMap::new();
    let mut places = vec![Err(Reject::Invalid); requests.len()];
    for (i, r) in requests.iter().enumerate() {
        if r.cancelled { places[i] = Err(Reject::Cancelled); continue; }
        if ![r.key.source, r.owner].into_iter().all(|e| cache.entities.is_alive(e)
            && cache.cprop.get(e).is_some_and(|p| p.hp > Fixed64::ZERO))
            || !cache.faction.get(r.owner).is_some_and(|f| f.team_id == r.faction.team_id
                && f.faction_id == r.faction.faction_id)
            || cache.player_owner.get(r.owner).map(|p| p.player_id) != r.player {
            places[i] = Err(Reject::Stale);
            continue;
        }
        let Some(s) = omoba_template_ids::summon_by_name(&r.unit)
            .and_then(omoba_template_ids::active_summon_stats) else { continue; };
        if r.duration < Fixed64::ZERO || r.duration > Fixed64::from_i32(3600)
            || !dummy_unit::body_valid(s) || s.move_speed < Fixed64::ZERO
            || s.collision_radius < Fixed64::ZERO || s.vision_radius < Fixed64::ZERO
            || s.vision_radius > Fixed64::from_i32(10_000) { continue; }
        let lane = lanes.entry(r.faction.team_id).or_insert_with(|| Lane {
            occupied: Vec::new(), rows: Vec::new(),
        });
        lane.rows.push((i, s.collision_radius, s.blocks_pathing, cache.pos.get(r.owner).map(|p| p.0)));
    }
    // One snapshot of friendly occupancy, including earlier events of this tick.
    for (_, p, radius, f) in (&cache.entities, &cache.pos, &cache.collision, &cache.faction).join() {
        if let Some(lane) = lanes.get_mut(&f.team_id) { lane.occupied.push((p.0, radius.0)); }
    }
    let before = cache.summon_placements.0.lock().unwrap_or_else(|e| e.into_inner()).clone();
    for &(team, p, radius) in before.values() {
        if let Some(lane) = lanes.get_mut(&team) { lane.occupied.push((p, radius)); }
    }
    // A hook may name owners of different teams. Split only between complete hooks
    // when their 128-success budget is independent, otherwise reject this envelope.
    let mut teams = BTreeMap::new();
    for (&team, lane) in &lanes {
        for &(i, ..) in &lane.rows {
            if teams.insert(requests[i].ordinal, team).is_some_and(|t| t != team) {
                return Err("cross-team hook requires dependent settlement");
            }
        }
    }
    let blocked = &*cache.blocked;
    let groups: Vec<_> = lanes.into_values().collect();
    let resolved: Vec<_> = pool.0.install(|| groups.into_par_iter().map(|mut lane| {
        let mut current = None;
        let mut count = 0;
        lane.rows.into_iter().map(|(i, radius, wall, anchor)| {
            let r = &requests[i];
            if current != Some(r.ordinal) { current = Some(r.ordinal); count = 0; }
            if count == 128 { return (i, Err(Reject::HookLimit)); }
            let pos = summon_navigation::placement(r.pos, if wall { None } else { anchor },
                radius, blocked, if wall { &[] } else { &lane.occupied });
            (i, pos.map(|p| {
                count += 1;
                lane.occupied.push((p, radius));
                (p, radius)
            }).ok_or(Reject::Blocked))
        }).collect::<Vec<_>>()
    }).collect());
    for (i, place) in resolved.into_iter().flatten() { places[i] = place; }

    let mut held = Held { cache, ids: Vec::with_capacity(places.len().min(4096)) };
    let mut ledger = cache.summon_placements.0.lock().unwrap_or_else(|e| e.into_inner());
    if *ledger != before { return Err("placement snapshot changed"); }
    // Specs may reuse non-contiguous generations. Segment the actual handles,
    // never manufacture Entity(base + offset). No workers call create().
    let mut slots = Vec::with_capacity(requests.len());
    for (r, place) in requests.into_iter().zip(places) {
        let assigned = place.and_then(|(pos, radius)| {
            if ledger.len() >= 4096 { return Err(Reject::Full); }
            let id = cache.entities.create();
            held.ids.push(id);
            ledger.insert(id, (r.faction.team_id, pos, radius));
            Ok((id, pos))
        });
        slots.push((r, assigned));
    }
    drop(ledger);
    let out = pool.0.install(|| slots.into_par_iter().with_max_len(32).map(|(r, assigned)| {
        (r.ordinal, r.key, assigned.map(|(entity, pos)| Outcome::SpawnSummoned {
            entity, pos, unit_id: r.unit.into(), owner: r.owner, faction: r.faction,
            player_owner: r.player, duration: r.duration,
        }))
    }).collect());
    Ok(Reserved { held, rows: out })
}

// World-private, exists only from publication until this batch has settled.
#[derive(Default)]
pub(crate) struct Published(BTreeMap<Entity, (Key, Entity, bool)>, BTreeSet<Entity>);

fn retire(world: &specs::World, id: Entity) {
    use specs::WorldExt;
    if let Some(ledger) = world.try_fetch::<summon_navigation::PlacementReservations>() {
        ledger.release(id);
    }
    if world.entities().is_alive(id)
        && !world.read_storage::<crate::comp::Unit>().contains(id)
        && !world.read_storage::<crate::comp::Pos>().contains(id)
        && !world.read_storage::<crate::comp::CProperty>().contains(id) {
        let _ = world.entities().delete(id);
    }
}

pub(crate) fn begin(world: &mut specs::World) {
    use specs::WorldExt;
    if !world.has_value::<Published>() { world.insert(Published::default()); return; }
    // A dropped queue never reaches process_outcomes. Keep still-queued work only.
    let mut book = world.write_resource::<Published>();
    book.1.retain(|id| world.entities().is_alive(*id)
        && !world.read_storage::<crate::comp::Unit>().contains(*id));
    if book.0.is_empty() { return; }
    let queued: BTreeSet<_> = world.read_resource::<Vec<Outcome>>().iter()
        .filter_map(|row| match row { Outcome::SpawnSummoned { entity, .. } => Some(*entity), _ => None })
        .collect();
    let abandoned: Vec<_> = book.0.keys().copied().filter(|id| !queued.contains(id)).collect();
    for id in abandoned {
        retire(world, id);
        book.0.remove(&id);
        book.1.insert(id);
    }
}

/// Legacy summons have no published tick entry. A duplicate tick row cannot
/// claim the same reservation after a rejection, even before Specs maintain.
pub(crate) fn claim(world: &specs::World, id: Entity, owner: Entity, removed: &[Entity]) -> Option<bool> {
    use specs::WorldExt;
    let Some(mut book) = world.try_fetch_mut::<Published>() else { return Some(true) };
    if book.1.contains(&id) { return None; }
    let Some((key, expected, used)) = book.0.get_mut(&id) else { return Some(true) };
    if std::mem::replace(used, true) { return None; }
    let source = key.source;
    Some(*expected == owner && !removed.contains(&source)
        && world.read_resource::<crate::runtime::Tick>().0 == key.tick
        && world.entities().is_alive(source)
        && world.read_storage::<crate::comp::CProperty>().get(source).is_some_and(|p| p.hp > Fixed64::ZERO)
        && super::super::tick_mana::same_team(&world.read_storage::<Faction>(), source, owner))
}

pub(crate) fn finish(world: &specs::World, id: Entity) {
    if let Some(mut book) = world.try_fetch_mut::<Published>() {
        if book.0.remove(&id).is_some() { book.1.insert(id); }
    }
}

pub(crate) struct Settlement<'a>(pub &'a mut specs::World);
impl Drop for Settlement<'_> {
    fn drop(&mut self) {
        let Some(mut book) = self.0.try_fetch_mut::<Published>() else { return };
        for (id, _) in std::mem::take(&mut book.0) {
            // Includes unvisited rows on Err or unwind. Never delete a committed body.
            retire(self.0, id);
            book.1.insert(id);
        }
    }
}
