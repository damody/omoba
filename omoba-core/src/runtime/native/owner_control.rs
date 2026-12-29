//! Own-team host state the team replica cannot derive (split16).
//!
//! A hero's own team replays its accepted inputs, but stun, silence and root
//! from a hidden or enemy source never reach that replica, and a channel can
//! end for authority-only reasons (control, death, a hidden anchor). Cast
//! admission and hero ticks read these, so without them the replica admits a
//! cast the authority rejects, or keeps a channel's attack pause the authority
//! dropped.
//!
//! After every outcome batch the authority publishes, to the hero's team only,
//! the exact remaining time of each control and the remaining/total of each
//! channel status (0 = absent), while any is active and once more when the
//! last one ends. The replica applies that batch right after its own matching
//! `process_outcomes`, so both worlds read equal state in every later phase.
//! A rebase seeds the same statuses from the owner-only buff visual baseline.
//! A taunt, mind control or forced move from an enemy restricts the hero's orders the same way
//! (E643): the row carries the longest such restriction, which the replica holds as [`RESTRICTED`].
//!
//! The team's own summons are told the same way, to the same team only: a replica that did not hold
//! the frog an enemy made of 羽柴秀吉's phoenix kept shooting. A summon's row goes out when it is not
//! what the last one has run down to, and again each [`REPEAT`] ticks for a replica that joined since.
use std::collections::BTreeMap;

use omb_script_abi::buff_ids::BuffId;
use omoba_sim::Fixed64;
use specs::{Entity, World, WorldExt};

use super::comp::Tick;
use super::rules::vocab::state;
use super::{BuffStore, MobaMatch};

/// Stun, silence, root, then the unit states an attack, cast or item use reads (rules::vocab::state).
pub(crate) const CONTROLS: [&str; 6] = ["stun", "silence", "root", state::DISARM, state::HEX, state::MUTE];
/// Ticks after which a controlled summon's row is told again.
const REPEAT: u64 = 30;
/// Channel statuses carry `{status:{"total_raw"}}`; the replica reads their presence.
pub(crate) const CHANNELS: [&str; 2] = [super::ability_channel::STATUS, super::recovery_channel::STATUS];
const MAX_REMAINING_RAW: i64 = 60 * 1024;
/// A control with no end (a status held until recast, `duration = "infinite"`): carried exactly.
const PERMANENT_RAW: i64 = super::ability_runtime::buff_store::PERMANENT_BUFF_DURATION.raw();

/// A control's remaining time on the wire: exact up to the bound, a permanent one as itself,
/// a longer finite one at the bound (republished every batch while active).
fn control_raw(remaining: i64) -> i64 {
    if remaining == PERMANENT_RAW { remaining } else { remaining.clamp(0, MAX_REMAINING_RAW) }
}
/// The replica's copy of a restriction it cannot derive (command_restriction.rs reads it).
pub(crate) const RESTRICTED: &str = "owner_restricted";
/// Two batches per active tick (pre- and post-script outcomes); a bound, not a phase name.
pub(crate) const MAX_BATCH: u8 = 7;

/// Remaining per control, then (remaining, total) per channel status, then the longest taunt or
/// forced move.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, PartialOrd, Ord, serde::Serialize, serde::Deserialize)]
pub struct OwnerControlRow {
    pub controls: [i64; 6],
    pub channels: [(i64, i64); 2],
    pub restricted: i64,
}

impl OwnerControlRow {
    pub(crate) const ENCODED_LEN: usize = 1 + 8 * 6 + 16 * 2 + 8;

    fn is_empty(&self) -> bool { *self == Self::default() }

    fn of(buffs: &BuffStore, entity: Entity) -> Self {
        let controls = CONTROLS.map(|id| buffs.get(entity, id).map_or(0, |entry| control_raw(entry.remaining.raw())));
        let channels = CHANNELS.map(|status| buffs.get(entity, status)
            .and_then(|entry| Some((entry.remaining.raw(), entry.payload.get(status)?.get("total_raw")?.as_i64()?)))
            .filter(|(remaining, total)| *remaining > 0 && remaining <= total && *total <= MAX_REMAINING_RAW)
            .unwrap_or((0, 0)));
        let restricted = buffs.iter_for(entity)
            .filter(|(id, entry)| *id == super::taunt::BUFF || *id == super::mind_control::BUFF
                || (id.ends_with(super::forced_move::SUFFIX) && entry.payload.get(super::forced_move::KEY).is_some()))
            .map(|(_, entry)| entry.remaining.raw().clamp(0, MAX_REMAINING_RAW)).max().unwrap_or(0);
        Self { controls, channels, restricted }
    }

    /// What `ticks` more of `dt` leave of this row.
    fn after(&self, ticks: u64, dt: i64) -> Self {
        let run = dt.saturating_mul(ticks as i64);
        let left = |raw: i64| if raw == PERMANENT_RAW { raw } else { (raw - run).max(0) };
        Self { controls: self.controls.map(left), restricted: left(self.restricted),
            channels: self.channels.map(|(remaining, total)| match left(remaining) { 0 => (0, 0), left => (left, total) }) }
    }

    pub(crate) fn encode(&self, batch: u8) -> Vec<u8> {
        let mut payload = Vec::with_capacity(Self::ENCODED_LEN);
        payload.push(batch);
        for raw in self.controls { payload.extend(raw.to_le_bytes()); }
        for (remaining, total) in self.channels { payload.extend(remaining.to_le_bytes()); payload.extend(total.to_le_bytes()); }
        payload.extend(self.restricted.to_le_bytes());
        payload
    }

    pub(crate) fn decode(payload: &[u8]) -> Option<(u8, Self)> {
        if payload.len() != Self::ENCODED_LEN || payload[0] > MAX_BATCH { return None; }
        let raw = |index: usize| i64::from_le_bytes(payload[1 + 8 * index..9 + 8 * index].try_into().unwrap());
        let row = Self {
            controls: std::array::from_fn(raw),
            channels: [(raw(6), raw(7)), (raw(8), raw(9))],
            restricted: raw(10),
        };
        let bounded = |value: i64| (0..=MAX_REMAINING_RAW).contains(&value);
        let channel_ok = |(remaining, total): (i64, i64)| (remaining == 0 && total == 0)
            || (remaining > 0 && remaining <= total && total <= MAX_REMAINING_RAW);
        (row.controls.iter().all(|value| bounded(*value) || *value == PERMANENT_RAW) && row.channels.iter().all(|value| channel_ok(*value))
            && bounded(row.restricted))
            .then_some((payload[0], row))
    }
}

/// Outcome batch clock, shared by the authority and the replica.
#[derive(Default)]
struct OutcomeBatchClock { tick: u64, next: u8 }

/// Last published row per hero life (authority only).
#[derive(Default)]
struct PublishedControls {
    heroes: BTreeMap<Entity, OwnerControlRow>,
    /// A summon's with the tick it was told.
    summons: BTreeMap<Entity, (u64, OwnerControlRow)>,
}

/// Rows the replica received this tick: (hero, batch, row).
#[derive(Default)]
pub struct OwnerControlInjections(pub Vec<(Entity, u8, OwnerControlRow)>);

/// Called once at the end of every `process_outcomes`.
pub(crate) fn settle_batch(world: &mut World) {
    let tick = world.try_fetch::<Tick>().map_or(0, |tick| tick.0);
    if world.try_fetch::<OutcomeBatchClock>().is_none() { world.insert(OutcomeBatchClock::default()); }
    let batch = {
        let mut clock = world.write_resource::<OutcomeBatchClock>();
        if clock.tick != tick { clock.tick = tick; clock.next = 0; }
        let batch = clock.next;
        clock.next = clock.next.saturating_add(1);
        batch
    };
    if batch > MAX_BATCH { return; }
    if world.try_fetch::<MobaMatch>().is_some() { publish(world, tick, batch); } else { apply(world, batch); }
    super::owner_status_end::settle(world, tick, batch);
}

fn publish(world: &mut World, tick: u64, batch: u8) {
    use crate::runtime::{FactAudience, FactKind, FactOrderingKey, FactPhase, ObservableFact, OrderedFact};
    let summons: Vec<(Entity, u32, OwnerControlRow)> = if world.try_fetch::<specs::storage::MaskedStorage<super::comp::SummonedUnit>>().is_none() { Vec::new() } else {
        use specs::Join;
        let Some(buffs) = world.try_fetch::<BuffStore>() else { return };
        let (summoned, factions) = (world.read_storage::<super::comp::SummonedUnit>(), world.read_storage::<super::comp::Faction>());
        let entities = world.entities();
        let mut rows: Vec<_> = (&entities, &summoned, &factions).join().filter(|(_, _, faction)| faction.team_id > 0)
            .map(|(entity, _, faction)| (entity, faction.team_id as u32, OwnerControlRow::of(&buffs, entity))).collect();
        rows.sort_by_key(|(entity, _, _)| (entity.id(), entity.gen().id()));
        rows
    };
    let dt = world.try_fetch::<super::comp::DeltaTime>().map_or(0, |dt| dt.0.raw());
    let rows_now: Vec<_> = {
        let Some(buffs) = world.try_fetch::<BuffStore>() else { return };
        let state = world.read_resource::<MobaMatch>();
        let entities = world.entities();
        state.heroes.iter().filter_map(|slot| {
            let entity = slot.entity.filter(|entity| entities.is_alive(*entity))?;
            Some((entity, state.config.teams[slot.side], OwnerControlRow::of(&buffs, entity)))
        }).collect()
    };
    if world.try_fetch::<PublishedControls>().is_none() { world.insert(PublishedControls::default()); }
    let mut published = world.write_resource::<PublishedControls>();
    let Some(facts) = world.try_fetch::<crate::runtime::ObservableFactBuffer>() else { return };
    published.heroes.retain(|entity, _| rows_now.iter().any(|(live, _, _)| live == entity));
    published.summons.retain(|entity, _| summons.iter().any(|(live, _, _)| live == entity));
    let mut told = Vec::new();
    for (entity, team, row) in rows_now {
        let was_active = published.heroes.get(&entity).is_some_and(|last| !last.is_empty());
        if row.is_empty() && !was_active { continue; }
        published.heroes.insert(entity, row);
        told.push((entity, team, row));
    }
    for (entity, team, row) in summons {
        match published.summons.get(&entity) {
            None if row.is_empty() => continue,
            Some((at, last)) if last.after(tick - at, dt) == row && (row.is_empty() || tick - at < REPEAT) => continue,
            _ => {}
        }
        if row.is_empty() { published.summons.remove(&entity); } else { published.summons.insert(entity, (tick, row)); }
        told.push((entity, team, row));
    }
    for (entity, team, row) in told {
        let source = crate::runtime::canonical_entity_id(entity);
        facts.emit(OrderedFact {
            key: FactOrderingKey { tick, phase: FactPhase::PostStep, canonical_source_order: source,
                local_ordinal: u32::from(batch), fact_kind: FactKind::OwnerControl },
            audience: FactAudience::Team(team),
            fact: ObservableFact::OwnerControl { source, batch, row },
        }).expect("valid owner-team control state");
    }
}

/// Exact remaining with the replica's own payload when it has one. Written as the authority holds
/// it: the authority's row already passed its immunity and resistance (a stun that pierced magic
/// immunity carries no pierce mark here), so adding it again would drop or shorten it (b10g6:
/// 上杉's stun on a 鬼柴田 hero never reached the replica, which released the cast the stun ended).
fn set_remaining(buffs: &mut BuffStore, entity: Entity, key: &str, raw: i64, payload: impl FnOnce() -> serde_json::Value) {
    let current = buffs.get(entity, key).map(|entry| (entry.remaining.raw(), entry.payload.clone()));
    match current {
        None if raw == 0 => {}
        Some((remaining, _)) if remaining == raw => {}
        Some(_) if raw == 0 => buffs.remove(entity, key),
        current => {
            let payload = current.map_or_else(|| payload().into(), |(_, payload)| payload);
            buffs.remove(entity, key);
            buffs.seed(entity, key, Fixed64::from_raw(raw), payload);
        }
    }
}

/// Makes `entity`'s controls and channel statuses equal `row`.
pub(crate) fn install(world: &World, entity: Entity, row: &OwnerControlRow) {
    {
        let Some(mut buffs) = world.try_fetch_mut::<BuffStore>() else { return };
        for (id, raw) in CONTROLS.iter().zip(row.controls) {
            set_remaining(&mut buffs, entity, id, raw, || serde_json::json!({}));
        }
        for (status, (remaining, total)) in CHANNELS.iter().zip(row.channels) {
            // The total is part of the public bar contract, so it is replaced too.
            if buffs.get(entity, status).is_some_and(|entry| entry.payload.get(*status)
                .and_then(|value| value.get("total_raw")).and_then(|value| value.as_i64()) != Some(total)) {
                buffs.remove(entity, status);
            }
            set_remaining(&mut buffs, entity, status, remaining, || serde_json::json!({(*status): {"total_raw": total}}));
        }
        set_remaining(&mut buffs, entity, RESTRICTED, row.restricted, || serde_json::json!({}));
    }
    // The authority decides when a channel is over; a local predictor row ends with it.
    if row.channels[0].0 == 0 { super::ability_channel::forget(world, entity); }
}

fn apply(world: &mut World, batch: u8) {
    let Some(injections) = world.try_fetch::<OwnerControlInjections>().map(|rows| rows.0.clone()) else { return };
    for (entity, row_batch, row) in injections {
        if row_batch == batch { install(world, entity, &row); }
    }
}

/// Bootstrap/rebase seed from the owner-only buff visual baseline, which
/// carries the same exact remaining times and channel totals.
pub(crate) fn seed_from_visual(world: &World, entity: Entity, visual: &crate::runtime::buff_visual_state::BuffVisualSnapshot) {
    let raw = |name: &str| omoba_template_ids::buff_by_name(name)
        .and_then(|id| visual.buffs.0.iter().find(|row| row.0 == id.raw()).map(|row| (id.raw(), row.1)));
    let controls = CONTROLS.map(|id| raw(id).map_or(0, |(_, remaining)| control_raw(remaining)));
    let channels = CHANNELS.map(|status| raw(status)
        .and_then(|(id, remaining)| visual.channel_totals.iter().find(|row| row.0 == id).map(|row| (remaining, row.1)))
        .unwrap_or((0, 0)));
    // A forced move row has no visual of its own; the next published batch carries it.
    let restricted = raw(super::taunt::BUFF).map_or(0, |(_, remaining)| remaining.clamp(0, MAX_REMAINING_RAW));
    install(world, entity, &OwnerControlRow { controls, channels, restricted });
}

#[cfg(test)]
mod tests {
    use super::*;
    use specs::Builder;

    fn row() -> OwnerControlRow { OwnerControlRow { controls: [512, 0, 1024, 0, 0, 0], channels: [(300, 3072), (0, 0)], restricted: 0 } }

    #[test]
    fn payload_round_trips_and_rejects_malformed_rows() {
        let bytes = row().encode(1);
        assert_eq!(bytes.len(), OwnerControlRow::ENCODED_LEN);
        assert_eq!(OwnerControlRow::decode(&bytes), Some((1, row())));
        assert_eq!(OwnerControlRow::decode(&bytes[1..]), None);
        assert_eq!(OwnerControlRow::decode(&row().encode(MAX_BATCH + 1)), None);
        for bad in [OwnerControlRow { controls: [-1, 0, 0, 0, 0, 0], ..row() }, OwnerControlRow { controls: [MAX_REMAINING_RAW + 1, 0, 0, 0, 0, 0], ..row() },
            OwnerControlRow { channels: [(301, 300), (0, 0)], ..row() }, OwnerControlRow { channels: [(0, 300), (0, 0)], ..row() },
            OwnerControlRow { channels: [(1, MAX_REMAINING_RAW + 1), (0, 0)], ..row() },
            OwnerControlRow { restricted: -1, ..row() }, OwnerControlRow { restricted: MAX_REMAINING_RAW + 1, ..row() }] {
            assert_eq!(OwnerControlRow::decode(&bad.encode(0)), None, "{bad:?}");
        }
    }

    #[test]
    fn replica_applies_only_its_batch_with_exact_remaining_and_channel_totals() {
        let mut world = World::new();
        let hero = world.create_entity().build();
        let mut buffs = BuffStore::default();
        buffs.add(hero, BuffId::Root.as_str(), Fixed64::from_raw(300), serde_json::json!({"k": 1}));
        world.insert(buffs);
        world.insert(Tick(5));
        let later = OwnerControlRow { controls: [700, 0, 200, 0, 0, 0], channels: [(0, 0), (512, 2048)], restricted: 0 };
        world.insert(OwnerControlInjections(vec![(hero, 1, later), (hero, 0, row())]));
        settle_batch(&mut world);
        {
            let buffs = world.read_resource::<BuffStore>();
            assert_eq!(buffs.get(hero, "stun").unwrap().remaining.raw(), 512);
            assert!(!buffs.has(hero, "silence"));
            assert_eq!(buffs.get(hero, "root").unwrap().remaining.raw(), 1024);
            assert_eq!(buffs.get(hero, "root").unwrap().payload, serde_json::json!({"k": 1}), "a replica payload is kept");
            let channel = buffs.get(hero, CHANNELS[0]).unwrap();
            assert_eq!((channel.remaining.raw(), channel.payload[CHANNELS[0]]["total_raw"].as_i64()), (300, Some(3072)));
        }
        settle_batch(&mut world);
        let buffs = world.read_resource::<BuffStore>();
        assert_eq!(buffs.get(hero, "stun").unwrap().remaining.raw(), 700);
        assert_eq!(buffs.get(hero, "root").unwrap().remaining.raw(), 200);
        assert!(!buffs.has(hero, CHANNELS[0]), "the authority ended the channel");
        assert_eq!(buffs.get(hero, CHANNELS[1]).unwrap().payload, serde_json::json!({(CHANNELS[1]): {"total_raw": 2048}}));
        assert_eq!(OwnerControlRow::of(&buffs, hero), later);
    }

    /// E643: an enemy's taunt or forced move is not in the hero team's replica (秋山 b24_taunt on
    /// 本多 A07): the row carries the longest one, and the replica refuses the owner's orders until
    /// the authority's row ends it.
    /// A root held by a status until recast (百地三太夫舊版 大地隱身, `duration = "infinite"`) is
    /// carried as permanent, and a finite control longer than the bound at the bound; both decode.
    #[test]
    fn a_permanent_control_is_carried_exactly() {
        let mut authority = BuffStore::default();
        let mut world = World::new();
        let hero = world.create_entity().build();
        authority.add(hero, BuffId::Root.as_str(), super::super::ability_runtime::buff_store::PERMANENT_BUFF_DURATION, serde_json::json!({}));
        authority.add(hero, BuffId::Stun.as_str(), Fixed64::from_i32(100), serde_json::json!({}));
        let row = OwnerControlRow::of(&authority, hero);
        assert_eq!(row.controls[2], PERMANENT_RAW);
        assert_eq!(row.controls[0], MAX_REMAINING_RAW);
        assert_eq!(OwnerControlRow::decode(&row.encode(0)), Some((0, row)));
        world.insert(BuffStore::default());
        install(&world, hero, &row);
        assert_eq!(world.read_resource::<BuffStore>().get(hero, BuffId::Root.as_str()).map(|e| e.remaining.raw()), Some(PERMANENT_RAW));
    }

    #[test]
    fn a_control_reaches_a_magic_immune_replica_hero_exactly() {
        let mut world = World::new();
        let hero = world.create_entity().build();
        let mut buffs = BuffStore::default();
        buffs.add(hero, super::super::magic_immunity::BUFF, Fixed64::from_i32(5), serde_json::json!({}));
        world.insert(buffs);
        install(&world, hero, &OwnerControlRow { controls: [1024, 512, 0, 0, 0, 0], channels: [(0, 0); 2], restricted: 0 });
        let buffs = world.read_resource::<BuffStore>();
        assert_eq!(buffs.get(hero, BuffId::Stun.as_str()).map(|e| e.remaining.raw()), Some(1024), "a pierced stun stays");
        assert_eq!(buffs.get(hero, BuffId::Silence.as_str()).map(|e| e.remaining.raw()), Some(512));
    }

    #[test]
    fn an_enemy_taunt_or_forced_move_restricts_the_replica_hero_too() {
        let mut authority = BuffStore::default();
        let mut world = World::new();
        let hero = world.create_entity().build();
        authority.add(hero, super::super::taunt::BUFF, Fixed64::from_raw(400), super::super::taunt::payload(9, 1));
        authority.add(hero, &super::super::forced_move::row("a11e_gaze"), Fixed64::from_raw(700),
            super::super::forced_move::payload(omoba_sim::Vec2::new(Fixed64::ZERO, Fixed64::ZERO)));
        let row = OwnerControlRow::of(&authority, hero);
        assert_eq!(row.restricted, 700, "the longest restriction");
        assert_eq!(OwnerControlRow::decode(&row.encode(0)), Some((0, row)));
        world.insert(BuffStore::default());
        assert!(!crate::runtime::native::command_restriction::restricted(&world, hero));
        install(&world, hero, &row);
        assert!(crate::runtime::native::command_restriction::restricted(&world, hero), "replica refuses orders");
        install(&world, hero, &OwnerControlRow::default());
        assert!(!crate::runtime::native::command_restriction::restricted(&world, hero), "ended with the authority row");
    }
}
