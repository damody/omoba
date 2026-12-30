//! The damage of each type and the healing a unit took in a tick, for the numbers over it (user,
//! 2026-12-30: 「法傷、物傷、真傷要不同顏色」「回血不要顯示，只顯示補血」). Health alone cannot tell:
//! regeneration hides in the same change. Heroes are always told; of the rest only magical and pure
//! damage, as their health says enough about a plain hit. For the renderer only.
use std::collections::BTreeMap;

use omoba_sim::Fixed64;
use specs::{Entity, World, WorldExt};

use crate::runtime::presentation_cue::name_hash;
use crate::runtime::{FactAudience, FactKind, FactOrderingKey, FactPhase, ObservableFact, OrderedFact};

/// By target, by what dealt it (the ability or item, [`name_hash`]; 0 for an attack) and from whom:
/// this tick's physical, magical and pure damage and healing, and whether the target died of it.
#[derive(Default)]
pub struct DamageTypesTaken {
    rows: BTreeMap<(u64, u32, u64), ([Fixed64; 4], bool)>,
    /// What deals the packet being settled.
    by: u32,
}

/// The outcome about to settle was tagged with this ability or item (`Outcome::ScriptDamageTag`).
pub(crate) fn dealt_by(world: &mut World, name: Option<&str>) {
    if !tells(world) { return; }
    let by = name.map_or(0, name_hash);
    if world.try_fetch::<DamageTypesTaken>().is_none() { world.insert(DamageTypesTaken::default()); }
    world.write_resource::<DamageTypesTaken>().by = by;
}

fn add(world: &mut World, source: Option<Entity>, target: Entity, amounts: [Fixed64; 4]) {
    let alive = world.read_storage::<super::comp::CProperty>().get(target).is_some_and(|p| p.hp > Fixed64::ZERO);
    if world.try_fetch::<DamageTypesTaken>().is_none() { world.insert(DamageTypesTaken::default()); }
    let mut taken = world.write_resource::<DamageTypesTaken>();
    // Only a named hit says from whom: whether a team may read the name depends on it.
    let (by, source) = match source { Some(source) if taken.by != 0 => (taken.by, crate::runtime::canonical_entity_id(source)), _ => (0, 0) };
    let row = taken.rows.entry((crate::runtime::canonical_entity_id(target), by, source)).or_insert(([Fixed64::ZERO; 4], false));
    row.1 = !alive;
    for (sum, part) in row.0.iter_mut().zip(amounts) { *sum = Fixed64::from_raw(sum.raw().saturating_add(part.raw())); }
}

/// Only the authority of a match tells.
pub(crate) fn tells(world: &World) -> bool {
    world.try_fetch::<crate::runtime::MobaMatch>().is_some()
        && world.try_fetch::<crate::runtime::filtered_specs::DisclosedAuthorityCombatTargets>().is_none()
}

fn is_hero(world: &World, unit: Entity) -> bool {
    world.read_storage::<super::comp::Hero>().get(unit).is_some()
}

/// Healing by a skill, an item or a hit; regeneration does not come here for a hero.
pub(crate) fn record_heal(world: &mut World, target: Entity, gained: Fixed64) {
    if gained > Fixed64::ZERO && tells(world) && is_hero(world, target) {
        add(world, None, target, [Fixed64::ZERO, Fixed64::ZERO, Fixed64::ZERO, gained]);
    }
}

/// `lost` health went to a hit of `by_type` (physical, magical, pure, before the shields).
pub(crate) fn record(world: &mut World, source: Option<Entity>, target: Entity, by_type: [Fixed64; 3], lost: Fixed64) {
    let plain = by_type[1] <= Fixed64::ZERO && by_type[2] <= Fixed64::ZERO;
    if lost <= Fixed64::ZERO || !tells(world) || plain && !is_hero(world, target) { return; }
    let [physical, magical, pure] = shares(by_type, lost);
    add(world, source, target, [physical, magical, pure, Fixed64::ZERO]);
}

/// `lost` by type; what no type claims is physical.
pub(super) fn shares(by_type: [Fixed64; 3], lost: Fixed64) -> [Fixed64; 3] {
    let raw = by_type.map(|part| i128::from(part.raw().max(0)));
    let whole = raw.iter().sum::<i128>().max(1);
    let [magical, pure] = [raw[1], raw[2]].map(|part| (part * i128::from(lost.raw()) / whole) as i64);
    [lost.raw() - magical - pure, magical, pure].map(Fixed64::from_raw)
}

/// Whole points; a hit larger than the wire holds only loses its colour's exactness.
fn points(amount: Fixed64) -> u16 {
    let one = Fixed64::from_i32(1).raw();
    ((amount.raw() + one / 2) / one).clamp(0, i64::from(u16::MAX)) as u16
}

/// What is told of a hit; one that killed is at least a point, however little life was left.
fn told(taken: [Fixed64; 4], fatal: bool) -> [u16; 4] {
    let mut amounts = taken.map(points);
    if fatal && amounts == [0; 4] {
        if let Some(most) = (0..3).filter(|at| taken[*at] > Fixed64::ZERO).max_by_key(|at| taken[*at].raw()) { amounts[most] = 1; }
    }
    amounts
}

/// End of an authority tick.
pub(crate) fn emit(world: &mut World) {
    let Some(taken) = world.try_fetch_mut::<DamageTypesTaken>().map(|mut taken| std::mem::take(&mut taken.rows)) else { return };
    let Some(facts) = world.try_fetch::<crate::runtime::ObservableFactBuffer>() else { return };
    let tick = world.try_fetch::<crate::runtime::Tick>().map_or(0, |tick| tick.0);
    for (ordinal, ((target, by, source), (taken, fatal))) in taken.into_iter().enumerate() {
        let amounts = told(taken, fatal);
        if amounts == [0; 4] { continue; }
        let _ = facts.emit(OrderedFact {
            key: FactOrderingKey { tick, phase: FactPhase::PostStep, canonical_source_order: target, local_ordinal: ordinal as u32, fact_kind: FactKind::DamageTypes },
            audience: FactAudience::VisibilityPolicy(omb_script_abi::types::projection_policy_ids::PROJECTILE.into()),
            fact: ObservableFact::DamageTypes { target, by, source, amounts, fatal },
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_lost_health_is_split_by_type() {
        let of = Fixed64::from_i32;
        let split = |by_type: [i32; 3], lost| shares(by_type.map(of), of(lost)).map(points);
        assert_eq!(split([100, 0, 0], 100), [100, 0, 0]);
        assert_eq!(split([0, 300, 0], 120), [0, 120, 0], "a shield took the rest");
        assert_eq!(split([50, 100, 50], 200), [50, 100, 50]);
        assert_eq!(points(of(70_000)), u16::MAX);
        let sliver = [Fixed64::ZERO, Fixed64::from_raw(100), Fixed64::ZERO, Fixed64::ZERO];
        assert_eq!((told(sliver, false), told(sliver, true)), ([0; 4], [0, 1, 0, 0]));
    }
}
