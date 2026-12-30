//! Ordered pre-admission only. Downstream damage, tags and visuals remain in the original stream.
use super::{cast_settlement, Entity, Hero, Outcome, Tick, World, WorldExt};
use super::super::{cast_trace, scripting::cast_mana::{CastManaReceipts, Receipt, FOREST_PULSE}};
use crate::comp::{ManaSettlementChange, ManaSettlementNotification};
use rayon::prelude::*;
use specs::{BitSet, Join};
use cast_settlement::{Balance, Occupancy};
use std::collections::{HashMap, HashSet, VecDeque};

pub(super) const MIND_BURST: &str = "b09_mind_burst";

fn check(world: &World, removed: &[Entity], tx: &Outcome, balance: Balance, snapshot: &Occupancy) -> Option<&'static str> {
    let Outcome::ScriptCastTransaction { caster, skill_id, rank, faction, player_owner,
        expected_mana, outcomes, cues, before_effects, .. } = tx else { unreachable!() };
    if removed.contains(caster) { return Some("caster_removed"); }
    // Recheck the effect-only boundary before admitting any payment.
    if before_effects.iter().any(|effect| !matches!(effect, Outcome::SpawnSummoned {..})
        && !super::super::ability_channel::pulse_outcome_allowed(effect)) {
        return Some("passive_resource");
    }
    // A previous predicted debit may already have been refused. Only the
    // audited fixed-price summon can defer this mismatch to final settlement.
    let balance = if skill_id == "a09_treant_summon"
        && cast_settlement::elder_fee(*caster, skill_id, expected_mana.as_ref(), outcomes).is_some()
    { Balance::Deferred } else { balance };
    let result = if !matches!(balance, Balance::Live) {
        cast_settlement::admission_ordered(world, *caster, skill_id, *rank, faction.as_ref(),
            *player_owner, expected_mana.as_ref(), outcomes, cues.len(), balance)
    } else {
        cast_settlement::admission(world, *caster, skill_id, *rank, faction.as_ref(),
            *player_owner, expected_mana.as_ref(), outcomes, cues.len())
    };
    result.err()
        .or_else(|| cast_settlement::plan_at(world, before_effects, outcomes, snapshot).is_none().then_some("summon_placement"))
}

fn report(world: &World, tx: &Outcome, reason: &'static str) {
    let Outcome::ScriptCastTransaction { caster, skill_id, .. } = tx else { unreachable!() };
    log::info!("[scripting] cast refused at settlement caster={} ability='{}' reason={}", caster.id(), skill_id, reason);
    if cast_trace::enabled(world) {
        cast_trace::record(world, [cast_trace::CastTraceRow {
            tick: world.try_fetch::<Tick>().map_or(0, |t| t.0),
            caster: *caster, ability: skill_id.clone(), result: cast_trace::CastTraceResult::SettlementRefused(reason)
        }]);
    }
}

pub(super) fn pre_admit(world: &World, removed: &[Entity], tx: Outcome) -> Outcome {
    ordered(world, removed, tx, &mut HashSet::new())
}

// A later cast reading a pending payer cannot jump the placement decision.
// Carry dependencies through mixed resource rows, including full generations.
fn ordered(world: &World, removed: &[Entity], mut tx: Outcome, waiting: &mut HashSet<Entity>) -> Outcome {
    let Outcome::ScriptCastTransaction { caster, skill_id, outcomes, before_effects, .. } = &tx else { return tx };
    let dependent = waiting.contains(caster) || outcomes.iter().any(|row| match row {
        Outcome::ScriptManaCommit {changes,..} => changes.iter().any(|c| waiting.contains(&c.entity)),
        Outcome::CappedCastMana {change,..} => waiting.contains(&change.entity),
        _ => false,
    });
    // Keep all payers reserved together until the exclusive settlement gate.
    let deferred = dependent || skill_id == MIND_BURST || !before_effects.is_empty() || outcomes.iter().any(|row| match row {
        Outcome::SpawnSummoned { .. } => true,
        Outcome::ScriptManaCommit { changes, .. } => changes.iter().any(|c| c.entity != *caster),
        _ => false,
    });
    let refusal = check(world, removed, &tx, if dependent { Balance::Deferred } else { Balance::Live }, &Occupancy::new());
    if let Some(reason) = refusal {
        report(world, &tx, reason);
    } else if let Outcome::ScriptCastTransaction { caster, outcomes, .. } = &mut tx {
        if deferred {
            for row in outcomes {
                match row {
                    Outcome::ScriptManaCommit { changes, .. } => waiting.extend(changes.iter().map(|c| c.entity)),
                    Outcome::CappedCastMana { change, .. } => { waiting.insert(change.entity); }
                    _ => {}
                }
            }
        } else {
            cast_settlement::apply_caster_mana(world, *caster, outcomes);
        }
    }
    Outcome::ScriptCastPreAdmitted { transaction: Box::new(tx), admitted: refusal.is_none(), deferred }
}

// Only mana is written during pre-admission. Deferred direct hits and cues do not read
// their target's pool here. Channel start checks only read state. The actual start remains in the stream.
fn independent(tx: &Outcome) -> Option<(Entity, usize)> {
    let Outcome::ScriptCastTransaction { caster, skill_id, expected_mana: Some(_), outcomes, before_effects, .. } = tx
        else { return None };
    // Passive rows may touch other owners and reservations.
    if !before_effects.is_empty() { return None; }
    let mut debit = None;
    for (index, row) in outcomes.iter().enumerate() {
        match row {
            Outcome::ScriptManaCommit { changes, .. }
                if changes.len() == 1 && changes[0].entity == *caster && debit.is_none() => debit = Some(index),
            Outcome::CappedCastMana { change, .. }
                if change.entity == *caster && skill_id == FOREST_PULSE && debit.is_none() => debit = Some(index),
            Outcome::ScriptRecoveryChannel { caster: source, .. }
                | Outcome::ScriptAbilityChannel { caster: source, .. } if source == caster => {}
            Outcome::ScriptStartCooldown { entity, .. } | Outcome::ScriptConsumeCharge { entity, .. }
                | Outcome::ScriptSetFacing { entity, .. } if entity == caster => {}
            Outcome::ScriptRemoveBuff { target, .. } if target == caster => {}
            Outcome::AddBuff { target, buff_id, .. }
                if target == caster && skill_id == FOREST_PULSE && buff_id == "a09r_momentum" => {}
            Outcome::RawDamage { .. } | Outcome::Damage { .. } | Outcome::ScriptDirectDamage { .. }
                | Outcome::ScriptDamageTag { .. } | Outcome::ScriptDamageCredit { .. }
                | Outcome::Heal { .. } | Outcome::ScriptHeal { .. }
                | Outcome::Cue { .. } | Outcome::Explosion { .. } => {}
            _ => return None,
        }
    }
    debit.map(|at| (*caster, at))
}

#[derive(Clone, Copy)]
enum Work {
    Debit(usize),
    // Reserve the whole set, publish notifications at the original effect slot.
    Mixed,
    // Bound passives and summons both keep debits inside the transaction.
    Deferred { reserves: bool },
}

fn classify(tx: &Outcome) -> Option<Work> {
    if let Some((_, debit)) = independent(tx) { return Some(Work::Debit(debit)); }
    let Outcome::ScriptCastTransaction { caster, outcomes, before_effects, .. } = tx else { return None };
    let mut deferred = !before_effects.is_empty();
    let mut debit = false;
    let mut mixed = false;
    for effect in outcomes {
        match effect {
            Outcome::SpawnSummoned { .. } => deferred = true,
            Outcome::ScriptManaCommit { changes, .. } if !debit && !changes.is_empty() => {
                debit = true;
                mixed = changes.iter().any(|row| row.entity != *caster);
            }
            Outcome::CappedCastMana { change, .. } if !debit && change.entity == *caster => debit = true,
            Outcome::ScriptManaCommit { .. } | Outcome::CappedCastMana { .. } => return None,
            _ => {}
        }
    }
    match (deferred, mixed) {
        (true, false) => Some(Work::Deferred { reserves: debit }),
        // Mixed lanes are already read-only and reserve every affected payer.
        (_, true) => Some(Work::Mixed),
        _ => None,
    }
}

fn reserve_mixed(tx: &Outcome, owners: &mut HashSet<Entity>) {
    let Outcome::ScriptCastTransaction { outcomes, .. } = tx else { unreachable!() };
    for effect in outcomes {
        if let Outcome::ScriptManaCommit { changes, .. } = effect {
            owners.extend(changes.iter().map(|c| c.entity));
        }
    }
}

struct Payment {
    change: ManaSettlementChange,
    notices: Vec<ManaSettlementNotification>,
    receipt: Option<Receipt>,
}

struct Job {
    owner: Entity,
    // Non-casts after this transaction wait in their original order.
    following: Vec<Outcome>,
    work: Work,
    transaction: Box<Outcome>,
}

impl Job {
    fn prepare(&mut self, world: &World, removed: &[Entity], balance: Balance, snapshot: &Occupancy) -> Result<Option<Payment>, &'static str> {
        if let Some(reason) = check(world, removed, &self.transaction, balance, snapshot) { return Err(reason); }
        let Outcome::ScriptCastTransaction { outcomes, .. } = self.transaction.as_mut() else { unreachable!() };
        // Only consume the debit of a fully admitted transaction.
        let Work::Debit(index) = self.work else { return Ok(None) };
        Ok(Some(match outcomes.remove(index) {
            Outcome::ScriptManaCommit { mut changes, notifications } => Payment {
                change: changes.pop().expect("one payer"), notices: notifications, receipt: None,
            },
            Outcome::CappedCastMana { mut change, mut notifications, limit, issued_tick, attempt } => {
                let receipt = cast_settlement::cap(&mut change, &mut notifications, limit, issued_tick, attempt);
                Payment { change, notices: notifications, receipt: Some(receipt) }
            }
            _ => unreachable!(),
        }))
    }
}

fn flush(world: &World, pool: &rayon::ThreadPool, removed: &[Entity],
    jobs: &mut Vec<Job>, pending: &mut VecDeque<Outcome>, waiting: &mut HashSet<Entity>) {
    if jobs.is_empty() { return; }
    if jobs.len() == 1 {
        let job = jobs.pop().unwrap();
        pending.push_back(ordered(world, removed, *job.transaction, waiting));
        pending.extend(job.following);
        return;
    }
    // Each lane owns disjoint slots in input order. A refusal leaves its
    // predecessor visible. No effect or notification runs inside this phase.
    let snapshot = Occupancy::new();
    let mut decisions: Vec<Result<Option<Payment>, &'static str>> =
        (0..jobs.len()).map(|_| Err("unprocessed")).collect();
    let mut lanes = HashMap::<Entity, Vec<_>>::new();
    for (job, slot) in jobs.iter_mut().zip(&mut decisions) {
        lanes.entry(job.owner).or_default().push((job, slot));
    }
    pool.install(|| lanes.into_par_iter().for_each(|(owner, lane)| {
        let mut balance = if waiting.contains(&owner) { Balance::Deferred } else { Balance::Live };
        for (job, slot) in lane {
            // Keep the rest of this payer on the ordered stream only after an
            // accepted reservation. A refused predecessor cannot defer a debit.
            if matches!(balance, Balance::Deferred) && matches!(job.work, Work::Debit(_)) {
                job.work = Work::Deferred { reserves: true };
            }
            *slot = job.prepare(world, removed, balance, &snapshot);
            match slot {
                Ok(Some(payment)) => balance = Balance::After(owner, &payment.change.pool),
                Ok(None) if matches!(job.work, Work::Deferred { reserves: true }) =>
                    balance = Balance::Deferred,
                _ => {}
            }
        }
    }));
    // Last accepted state per owner, including all earlier accepted costs.
    // Keep every decision for ordered publication below.
    let mut debits: HashMap<_, _> = decisions.iter().filter_map(|d| d.as_ref().ok().and_then(Option::as_ref))
        .map(|p| (p.change.entity, &p.change)).collect();
    if !debits.is_empty() {
        let mut heroes = world.write_storage::<Hero>();
        if debits.len() == 1 {
            let (e, change) = debits.into_iter().next().unwrap();
            heroes.get_mut(e).expect("admitted hero").mana_pool = Some(change.pool.clone());
        } else {
            // The join yields disjoint mutable heroes. Finish every write before publishing.
            let entities = world.entities();
            // The bitset restricts traversal. The full Entity key checks generation.
            let mut mask = BitSet::new();
            for owner in debits.keys() { mask.add(owner.id()); }
            let writes: Vec<_> = (&mask, &entities, &mut heroes).join().filter_map(|(_, e, hero)|
                debits.remove(&e).map(|change| (hero, change))).collect();
            assert!(debits.is_empty(), "admitted owner disappeared");
            pool.install(|| writes.into_par_iter().with_max_len(1).for_each(|(hero, change)| {
                hero.mana_pool = Some(change.pool.clone());
            }));
        }
    }
    for (job, decision) in jobs.drain(..).zip(decisions) {
        let admitted = decision.is_ok();
        match decision {
            Err(reason) => report(world, &job.transaction, reason),
            Ok(None) => {
                if matches!(job.work, Work::Deferred { reserves: true }) { waiting.insert(job.owner); }
                if matches!(job.work, Work::Mixed) { reserve_mixed(&job.transaction, waiting); }
            }
            Ok(Some(payment)) => {
                cast_settlement::publish_mana(world, payment.notices);
                if let Some(receipt) = payment.receipt { CastManaReceipts::record(world, receipt); }
            }
        }
        pending.push_back(Outcome::ScriptCastPreAdmitted { transaction: job.transaction, admitted, deferred: matches!(job.work, Work::Deferred { .. } | Work::Mixed) });
        pending.extend(job.following);
    }
}

pub(super) fn admit_batch(world: &World, removed: &[Entity], rows: Vec<Outcome>) -> VecDeque<Outcome> {
    let mut casts = rows.iter().filter(|r| matches!(r, Outcome::ScriptCastTransaction { .. }));
    if casts.next().is_none() { return rows.into(); }
    let mut waiting = HashSet::new();
    let Some(pool) = casts.next().and_then(|_| world.try_fetch::<crate::runtime::OwnedEcsPool>())
        .map(|p| p.0.clone()) else {
        return rows.into_iter().map(|row| ordered(world, removed, row, &mut waiting)).collect();
    };
    let mut pending = VecDeque::with_capacity(rows.len());
    let mut jobs: Vec<Job> = Vec::new();
    let mut writers = HashSet::new();
    let mut reservations = HashSet::new();
    let mut mixed_payers = HashSet::new();
    for row in rows {
        if !matches!(row, Outcome::ScriptCastTransaction { .. }) {
            if let Some(last) = jobs.last_mut() { last.following.push(row); }
            else { pending.push_back(row); }
            continue;
        }
        let Outcome::ScriptCastTransaction { caster, skill_id, outcomes, .. } = &row else { unreachable!() };
        let owner = *caster;
        // Retain parallel validation without paying before the unit anchor is rechecked.
        let work = match classify(&row) {
            Some(Work::Debit(_)) if skill_id == MIND_BURST => Some(Work::Deferred { reserves: true }),
            other => other,
        };
        // A lane shadows its own prior writes, never a different lane's.
        // Mixed reads of another pending writer require its published pool.
        // Summon reservations are conditional until the prior decision is known.
        let mixed_reads = |conflict: &dyn Fn(Entity) -> bool| {
            matches!(work, Some(Work::Mixed)) && outcomes.iter().any(|effect| match effect {
                Outcome::ScriptManaCommit { changes, .. } =>
                    changes.iter().any(|c| c.entity != owner && conflict(c.entity)),
                _ => false,
            })
        };
        let blocked = |e: Entity| waiting.contains(&e) || reservations.contains(&e) || mixed_payers.contains(&e);
        if work.is_none() || mixed_payers.contains(&owner) || (matches!(work, Some(Work::Mixed)) && blocked(owner))
            || mixed_reads(&|e| blocked(e) || writers.contains(&e)) {
            flush(world, &pool, removed, &mut jobs, &mut pending, &mut waiting);
            writers.clear();
            reservations.clear();
            mixed_payers.clear();
            pending.push_back(ordered(world, removed, row, &mut waiting));
            continue;
        }
        let work = work.unwrap();
        match work {
            Work::Debit(_) => { writers.insert(owner); }
            Work::Mixed => reserve_mixed(&row, &mut mixed_payers),
            Work::Deferred { reserves: true } => { reservations.insert(owner); }
            _ => {}
        }
        jobs.push(Job { owner, following: Vec::new(), work, transaction: Box::new(row) });
    }
    flush(world, &pool, removed, &mut jobs, &mut pending, &mut waiting);
    pending
}
