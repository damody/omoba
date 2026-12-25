//! The damage a unit's own statuses hear, for its team's replica (status_event TAKE_DAMAGE).
//!
//! The authority alone settles damage on a disclosed unit (rules::damage::admit), so a team replica
//! never had the notice that makes an `on_take_damage` status act: 小島貞興's old 法術護盾 lost no
//! layer there, and the layers stayed apart until the status ended. The authority publishes each
//! hit such a status heard to the holder's team alone, and that replica runs the same hook at the
//! same point of the same tick. The team already sees its unit's hp fall by that much; the attacker
//! is named only while the team sees it. The attacker's own statuses are not told.
//!
//! What a status asks of its attacker (`exists(event.attacker) and is_enemy(event.attacker, self)`,
//! `is_building`) must hold for an unseen one too, or the hook stops there: the shield lost no
//! layer to a hit from the fog (W11, seed 1305). So the hit says how its attacker stands to the
//! holder, and nothing else of it: not who, what kind of unit or where.
//!
//! The attacks that hit such a unit (ATTACKED) go the same way. A replica cannot tell them itself:
//! whom another team's idle hero attacks follows who hit it last (retaliation.rs), damage only the
//! authority settles. 秋山信友's 石之共鳴 threw rocks at a hero that was hitting a creep.
use omb_script_abi::types::EntityHandle;
use specs::{Entity, World, WorldExt};

const MAGIC: &[u8; 4] = b"DMH3";
const RELATIONS: u8 = EntityHandle::UNSEEN_EXISTS | EntityHandle::UNSEEN_ENEMY | EntityHandle::UNSEEN_ALLY | EntityHandle::UNSEEN_BUILDING;

/// A hit as its holder hears it: the event (`status_event::TAKE_DAMAGE`, or `ATTACKED` with no
/// amounts), the hp it took, the damage before mitigation,
/// `StatusEvent`'s damage kind with its flags, and how the attacker stands to the holder
/// (`EntityHandle::UNSEEN_*`), for a side that does not hold the attacker.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, serde::Serialize, serde::Deserialize)]
pub struct Hit { pub event: u8, pub amount: i64, pub raw: i64, pub damage_kind: u8, pub relation: u8 }

/// How `attacker` stands to `holder`, answered as the script adapter answers the authority's own
/// hooks (get_pos, faction_of, is_building).
fn relation(world: &World, attacker: Entity, holder: Entity) -> u8 {
    let exists = world.read_storage::<super::comp::Pos>().get(attacker).is_some()
        || !world.entities().is_alive(attacker) && world.try_fetch::<super::scripting::parallel_world_adapter::RetiredPositions>()
            .is_some_and(|rows| rows.get(attacker).is_some());
    let factions = world.read_storage::<crate::runtime::Faction>();
    let side = match (factions.get(attacker), factions.get(holder)) {
        (Some(a), Some(b)) if a.team_id == b.team_id => EntityHandle::UNSEEN_ALLY,
        (Some(_), Some(_)) => EntityHandle::UNSEEN_ENEMY,
        _ => 0,
    };
    let building = world.read_storage::<super::comp::IsBuilding>().get(attacker).is_some();
    side | if exists { EntityHandle::UNSEEN_EXISTS } else { 0 } | if building { EntityHandle::UNSEEN_BUILDING } else { 0 }
}

/// The hits the authority told this replica this tick: holder, attacker (`None` when unseen), hit.
#[derive(Clone, Default)]
pub struct HeardDamage(pub Vec<(Entity, Option<Entity>, Hit)>);

/// Both units' replica ids for the receiving team (attacker 0: unseen), then the hit.
pub fn encode(holder: u64, source: u64, hit: Hit) -> Vec<u8> {
    let mut payload = MAGIC.to_vec();
    payload.extend(holder.to_le_bytes());
    payload.extend(source.to_le_bytes());
    payload.extend(hit.amount.to_le_bytes());
    payload.extend(hit.raw.to_le_bytes());
    payload.push(hit.damage_kind);
    payload.push(hit.relation);
    payload.push(hit.event);
    payload
}

/// (holder, attacker, hit); `None` for a malformed payload.
pub fn decode(payload: &[u8]) -> Option<(u64, u64, Hit)> {
    if payload.len() != 39 || &payload[..4] != MAGIC { return None; }
    let word = |at: usize| -> [u8; 8] { payload[at..at + 8].try_into().unwrap() };
    let hit = Hit { event: payload[38], amount: i64::from_le_bytes(word(20)), raw: i64::from_le_bytes(word(28)), damage_kind: payload[36], relation: payload[37] };
    let holder = u64::from_le_bytes(word(4));
    (holder != 0 && hit.amount >= 0 && hit.raw >= 0 && hit.relation & !RELATIONS == 0
        && matches!(hit.event, super::status_event::TAKE_DAMAGE | super::status_event::ATTACKED)).then_some((holder, u64::from_le_bytes(word(12)), hit))
}

/// Whether this world is told what its units' statuses hear (a team replica).
pub(crate) fn told(world: &World) -> bool { world.try_fetch::<HeardDamage>().is_some() }

/// Authority: the attacks (attacker, target) and hits whose target listens, to the target's team, in
/// the order they are heard. Called where they are heard.
pub(crate) fn publish(world: &World, attacked: &[(Entity, Entity)], notes: &[super::status_event::DamageNote]) {
    use crate::runtime::{FactAudience, FactKind, FactOrderingKey, FactPhase, ObservableFact, OrderedFact};
    if attacked.is_empty() && notes.is_empty() || world.try_fetch::<crate::runtime::MobaMatch>().is_none() { return; }
    let Some(facts) = world.try_fetch::<crate::runtime::ObservableFactBuffer>() else { return };
    let tick = world.try_fetch::<super::comp::Tick>().map_or(0, |tick| tick.0);
    let factions = world.read_storage::<crate::runtime::Faction>();
    let buffs = world.read_resource::<crate::runtime::BuffStore>();
    use super::status_event::{ATTACKED, TAKE_DAMAGE};
    let heard = attacked.iter().map(|&(source, target)| (source, target, Hit { event: ATTACKED, amount: 0, raw: 0, damage_kind: 0, relation: 0 }))
        .chain(notes.iter().map(|note| (note.source, note.target,
            Hit { event: TAKE_DAMAGE, amount: note.amount.raw(), raw: note.raw.raw(), damage_kind: note.damage_kind, relation: 0 })));
    for (ordinal, (source, target, hit)) in heard.enumerate() {
        if !super::status_event::listening(&buffs, target, hit.event) { continue; }
        let Some(team) = factions.get(target).and_then(|faction| u32::try_from(faction.team_id).ok()) else { continue };
        let holder = crate::runtime::canonical_entity_id(target);
        facts.emit(OrderedFact {
            key: FactOrderingKey { tick, phase: FactPhase::PostStep, canonical_source_order: holder,
                local_ordinal: u32::try_from(ordinal).unwrap_or(u32::MAX), fact_kind: FactKind::DamageHeard },
            audience: FactAudience::Team(team),
            fact: ObservableFact::DamageHeard { holder, source: crate::runtime::canonical_entity_id(source),
                hit: Hit { relation: relation(world, source, target), ..hit } },
        }).expect("valid heard damage fact");
    }
}

/// Replica: the hits of this tick, once. Always empty on the authority.
pub(crate) fn take(world: &World) -> Vec<(Entity, Option<Entity>, Hit)> {
    world.try_fetch_mut::<HeardDamage>().map(|mut heard| std::mem::take(&mut heard.0)).unwrap_or_default()
}

/// The hits in one frame's public events in the authority's order, as this replica's entities.
pub(crate) fn injections(events: &[crate::game_proto::TeamPublicEvent], entity: impl Fn(u64) -> Option<Entity>) -> Option<HeardDamage> {
    let mut rows = Vec::new();
    for event in events.iter().filter(|event| event.event_kind == crate::runtime::FactKind::DamageHeard as u32) {
        let (holder, source, hit) = decode(&event.sanitized_payload)?;
        let Some(holder) = entity(holder) else { continue };
        rows.push((event.stable_sub_index, (holder, (source != 0).then(|| entity(source)).flatten(), hit)));
    }
    rows.sort_by_key(|(ordinal, _)| *ordinal);
    Some(HeardDamage(rows.into_iter().map(|(_, row)| row).collect()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn payload_round_trips_and_rejects_malformed_bytes() {
        let hit = Hit { event: super::super::status_event::TAKE_DAMAGE, amount: 1024, raw: 2048, damage_kind: 1, relation: EntityHandle::UNSEEN_EXISTS | EntityHandle::UNSEEN_ENEMY };
        let bytes = encode(7, 0, hit);
        assert_eq!(decode(&bytes), Some((7, 0, hit)), "an unseen attacker is 0");
        for length in 0..bytes.len() { assert!(decode(&bytes[..length]).is_none()); }
        assert!(decode(&encode(0, 3, hit)).is_none(), "a hit has a holder");
        assert!(decode(&encode(7, 3, Hit { amount: -1, ..hit })).is_none());
        assert!(decode(&encode(7, 3, Hit { relation: 0x80, ..hit })).is_none());
        assert!(decode(&encode(7, 3, Hit { event: super::super::status_event::ATTACK_HIT, ..hit })).is_none(), "only what a holder hears of a hit");
    }
}
