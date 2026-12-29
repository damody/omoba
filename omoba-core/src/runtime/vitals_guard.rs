//! The vitals guard of a team replica. The authority commits every change of a body's health the
//! tick it happens (`emit_changed_vitals`), so a health a replica settled differently in a tick
//! without such a commit is wrong: the replica keeps the authority's, and says so here. A
//! correction is no divergence (the view stays right), but it is a rule the two sides ran
//! differently, whose cause is still to be found: `vitals corrected` lines and
//! [`VitalsGuard::total`] count them apart from `observer mismatch`.
use std::collections::{BTreeMap, VecDeque};

use specs::{Entity, World};

/// Every correction is logged up to here, then one in [`LOG_EVERY`].
const LOG_FIRST: u64 = 200;
const LOG_EVERY: u64 = 100;
/// Rows kept of heroes, and as many of other units.
const KEPT: usize = 32;
const RECENT: usize = 8;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct VitalsCorrection {
    pub tick: u64,
    pub replica_id: u64,
    /// A hero's vitals come with every tick's snapshot, so a difference never stayed; any other
    /// unit's stood until something else changed its health.
    pub hero: bool,
    /// (hp, maximum hp), raw: what the replica settled, and the authority's, which stands.
    pub replica: (i64, i64),
    pub authority: (i64, i64),
    /// The outcomes that touched the unit's health on the replica this tick.
    pub outcomes: Vec<&'static str>,
    /// The last abilities and items that took effect on the replica: "tick:entity:id", newest last.
    pub recent: Vec<String>,
}

#[derive(Default)]
pub struct VitalsGuard {
    pub team: u32,
    pub total: u64,
    /// Those of heroes among [`Self::total`].
    pub heroes: u64,
    /// The first corrections, [`KEPT`] of heroes and [`KEPT`] of other units.
    pub rows: Vec<VitalsCorrection>,
    touched: BTreeMap<Entity, Vec<&'static str>>,
    recent: VecDeque<String>,
    pending: Vec<(u64, Entity, bool, (i64, i64), (i64, i64))>,
}

impl VitalsGuard {
    pub(crate) fn new(team: u32) -> Self { Self { team, ..Self::default() } }

    /// An outcome that changes `target`'s health settles (nothing on the authority, which has no guard).
    pub(crate) fn touch(world: &World, target: Entity, outcome: &'static str) {
        if let Some(mut guard) = world.try_fetch_mut::<VitalsGuard>() { guard.touched(target, outcome); }
    }

    pub(crate) fn touched(&mut self, target: Entity, outcome: &'static str) {
        let kinds = self.touched.entry(target).or_default();
        if kinds.len() < RECENT && !kinds.contains(&outcome) { kinds.push(outcome); }
    }

    /// Abilities and items that took effect this tick.
    pub(crate) fn effects<'a>(world: &World, tick: u64, rows: impl IntoIterator<Item = (Entity, &'a str)>) {
        if let Some(mut guard) = world.try_fetch_mut::<VitalsGuard>() {
            for (entity, id) in rows {
                if guard.recent.len() == RECENT { guard.recent.pop_front(); }
                guard.recent.push_back(format!("{tick}:{}:{id}", entity.id()));
            }
        }
    }

    /// The replica settled other vitals than the authority's last ones.
    pub(crate) fn differs(&mut self, replica_id: u64, entity: Entity, hero: bool, replica: (i64, i64), authority: (i64, i64)) {
        self.pending.push((replica_id, entity, hero, replica, authority));
    }

    /// End of the step: a unit the authority committed vitals for this tick was no prediction gone
    /// wrong, only one that arrives now; the others are corrections.
    pub(crate) fn settle(&mut self, tick: u64, committed: impl Fn(u64) -> bool) {
        for (replica_id, entity, hero, replica, authority) in std::mem::take(&mut self.pending) {
            if committed(replica_id) { continue; }
            self.total += 1;
            self.heroes += u64::from(hero);
            let row = VitalsCorrection { tick, replica_id, hero, replica, authority,
                outcomes: self.touched.get(&entity).cloned().unwrap_or_default(), recent: self.recent.iter().cloned().collect() };
            if self.total <= LOG_FIRST || self.total % LOG_EVERY == 0 {
                let hp = |raw: i64| raw as f64 / omoba_sim::fixed::SCALE as f64;
                log::warn!("vitals corrected team={} replica_tick={tick} entity={replica_id} hero={hero} replica_hp={:.1}/{:.1} authority_hp={:.1}/{:.1} total={} outcomes={:?} recent={:?}",
                    self.team, hp(replica.0), hp(replica.1), hp(authority.0), hp(authority.1), self.total, row.outcomes, row.recent);
            }
            if self.rows.iter().filter(|row| row.hero == hero).count() < KEPT { self.rows.push(row); }
        }
        self.touched.clear();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use specs::{Builder, WorldExt};

    #[test]
    fn only_a_change_the_authority_did_not_commit_is_a_correction() {
        let mut world = World::new();
        let (healed, hit) = (world.create_entity().build(), world.create_entity().build());
        world.insert(VitalsGuard::new(2));
        VitalsGuard::touch(&world, healed, "Heal");
        VitalsGuard::effects(&world, 9, [(hit, "item:logs_big_tachi")]);
        let mut guard = world.write_resource::<VitalsGuard>();
        guard.differs(5, healed, false, (1088, 1088), (968, 1088));
        guard.differs(6, hit, true, (100, 1088), (900, 1088));
        guard.settle(9, |id| id == 6);
        assert_eq!((guard.total, guard.heroes), (1, 0));
        assert_eq!(guard.rows, vec![VitalsCorrection { tick: 9, replica_id: 5, hero: false, replica: (1088, 1088), authority: (968, 1088),
            outcomes: vec!["Heal"], recent: vec![format!("9:{}:item:logs_big_tachi", hit.id())] }]);
        guard.settle(10, |_| false);
        assert_eq!(guard.total, 1, "nothing pending");
    }
}
