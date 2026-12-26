//! The statuses of a hero that ended before their time, told to its own team's replica.
//!
//! That replica runs what the hero does itself, not what an enemy does to it: a purge it does not
//! see cast, a shield used up by damage it does not settle. It kept such a status until its time ran
//! out (秋山信友's 嘲諷 strength, 750 max HP, stood 8 s too long; a broken shield still shone).
//!
//! After every outcome batch the authority compares each hero's status icons with those after the
//! batch before. An icon gone with time left is named to the hero's own team, which had it
//! (`buff_visual_state`): no status, applier or payload it did not know. The replica takes every
//! status under that icon off after the same batch. An icon several statuses share goes out with
//! the last of them.
use std::collections::BTreeMap;

use omoba_template_ids::BuffId;
use specs::{Entity, World, WorldExt};

use super::{BuffStore, MobaMatch};

/// A status with no more than this left ends by itself on both sides (two ticks of 60 Hz).
const DUE_RAW: i64 = 36;

/// Each hero's icons after its last batch, with the longest time left (authority only).
#[derive(Default)]
struct HeldIcons(BTreeMap<Entity, BTreeMap<u16, i64>>);

/// Replica: (hero, batch, icon) of this tick.
#[derive(Default)]
pub struct EndedStatuses(Vec<(Entity, u8, u16)>);

fn icon(key: &str) -> Option<u16> {
    // Host rows and schedules are no v3 status.
    if key.starts_with("__") || key.contains(':') && key.starts_with(super::scheduled_effect::PREFIX) { return None; }
    omoba_template_ids::status_buff_by_key(key).map(BuffId::raw)
}

fn icons(buffs: &BuffStore, entity: Entity) -> BTreeMap<u16, i64> {
    let mut held = BTreeMap::new();
    for (key, entry) in buffs.iter_for(entity) {
        let Some(id) = icon(key) else { continue };
        let left = if entry.remaining.raw() < 0 { i64::MAX } else { entry.remaining.raw() };
        held.entry(id).and_modify(|old: &mut i64| *old = left.max(*old)).or_insert(left);
    }
    held
}

/// At the end of every outcome batch (owner_control's clock).
pub(crate) fn settle(world: &mut World, tick: u64, batch: u8) {
    if world.try_fetch::<MobaMatch>().is_some() { publish(world, tick, batch); } else { apply(world, batch); }
}

fn publish(world: &mut World, tick: u64, batch: u8) {
    use crate::runtime::{FactAudience, FactKind, FactOrderingKey, FactPhase, ObservableFact, OrderedFact};
    let now: Vec<(Entity, u32, BTreeMap<u16, i64>)> = {
        let Some(buffs) = world.try_fetch::<BuffStore>() else { return };
        let state = world.read_resource::<MobaMatch>();
        let entities = world.entities();
        state.heroes.iter().filter_map(|slot| {
            let entity = slot.entity.filter(|entity| entities.is_alive(*entity))?;
            Some((entity, state.config.teams[slot.side], icons(&buffs, entity)))
        }).collect()
    };
    if world.try_fetch::<HeldIcons>().is_none() { world.insert(HeldIcons::default()); }
    let mut last = world.write_resource::<HeldIcons>();
    let Some(facts) = world.try_fetch::<crate::runtime::ObservableFactBuffer>() else { return };
    last.0.retain(|entity, _| now.iter().any(|(live, _, _)| live == entity));
    for (entity, team, held) in now {
        let before = last.0.insert(entity, held.clone()).unwrap_or_default();
        let buffs: Vec<u16> = before.iter().filter(|(id, left)| **left > DUE_RAW && !held.contains_key(id)).map(|(id, _)| *id).collect();
        if buffs.is_empty() { continue; }
        let source = crate::runtime::canonical_entity_id(entity);
        facts.emit(OrderedFact {
            key: FactOrderingKey { tick, phase: FactPhase::PostStep, canonical_source_order: source,
                local_ordinal: u32::from(batch), fact_kind: FactKind::OwnerStatusEnded },
            audience: FactAudience::Team(team),
            fact: ObservableFact::OwnerStatusEnded { source, batch, buffs },
        }).expect("valid ended status fact");
    }
}

fn apply(world: &mut World, batch: u8) {
    let ended: Vec<(Entity, u16)> = world.try_fetch::<EndedStatuses>().map(|rows| rows.0.iter()
        .filter(|(_, of, _)| *of == batch).map(|(entity, _, id)| (*entity, *id)).collect()).unwrap_or_default();
    if ended.is_empty() { return; }
    let Some(mut buffs) = world.try_fetch_mut::<BuffStore>() else { return };
    for (entity, id) in ended {
        let mut keys: Vec<String> = buffs.iter_for(entity).filter(|(key, _)| icon(key) == Some(id)).map(|(key, _)| key.to_owned()).collect();
        keys.sort();
        for key in keys { buffs.remove(entity, &key); }
    }
}

pub(crate) fn encode(batch: u8, buffs: &[u16]) -> Vec<u8> {
    std::iter::once(batch).chain(buffs.iter().flat_map(|id| id.to_le_bytes())).collect()
}

fn decode(payload: &[u8]) -> Option<(u8, Vec<u16>)> {
    let (batch, ids) = payload.split_first()?;
    if *batch > super::owner_control::MAX_BATCH || ids.is_empty() || ids.len() % 2 != 0 { return None; }
    let ids: Vec<u16> = ids.chunks_exact(2).map(|id| u16::from_le_bytes([id[0], id[1]])).collect();
    ids.windows(2).all(|pair| pair[0] < pair[1]).then_some((*batch, ids))
}

/// The rows in one frame's public events, as this replica's entities.
pub(crate) fn injections(events: &[crate::game_proto::TeamPublicEvent], entity: impl Fn(u64) -> Option<Entity>) -> Option<EndedStatuses> {
    let mut rows = Vec::new();
    for event in events.iter().filter(|event| event.event_kind == crate::runtime::FactKind::OwnerStatusEnded as u32) {
        let (batch, ids) = decode(&event.sanitized_payload)?;
        let Some(hero) = entity(event.subject.as_ref()?.value) else { continue };
        rows.extend(ids.into_iter().map(|id| (hero, batch, id)));
    }
    Some(EndedStatuses(rows))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn payload_round_trips_and_rejects_malformed_rows() {
        assert_eq!(decode(&encode(1, &[3, 500])), Some((1, vec![3, 500])));
        for bad in [vec![], vec![0], vec![0, 1], encode(super::super::owner_control::MAX_BATCH + 1, &[3]), encode(0, &[5, 5]), encode(0, &[9, 3])] {
            assert_eq!(decode(&bad), None, "{bad:?}");
        }
    }
}
