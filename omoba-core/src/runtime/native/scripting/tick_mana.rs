use super::{ScriptEvent, ScriptEventQueue, ScriptUnitTag};
use crate::comp::{CProperty, Faction, Hero};
use omoba_sim::Fixed64;
use rayon::prelude::*;
use specs::{Entity, ParJoin, World, WorldExt};
use std::collections::{HashMap, HashSet};

impl std::fmt::Debug for Request {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("TickManaRequest(<private>)")
    }
}

/// Only on_tower_tick issues these keys. Entity includes the generation.
#[derive(Clone)]
pub struct Request {
    pub tick: u64,
    pub source: Entity,
    pub issued_team: Option<i32>,
    pub script: String,
    pub ordinal: u32,
    pub owner: Entity,
    pub amount: Fixed64,
    pub ability: String,
    pub slot: String,
    pub context: String,
}

#[derive(Clone)]
pub struct Reply {
    pub request: Request,
    pub paid: bool,
}

/// Private simulation state. Keep in rollback snapshots; never broadcast this resource.
#[derive(Clone, Default)]
pub struct TickManaInbox {
    pub replies: Vec<Reply>,
    pub settled: Vec<(u64, Entity, u32)>,
    pub deferred_through: Option<u64>,
}

impl TickManaInbox {
    pub fn valid_cut(&self, issued: u64, next_tick: u64) -> bool {
        let last = self.deferred_through.unwrap_or(issued);
        last >= issued && last.checked_add(1) == Some(next_tick)
    }

    pub(crate) fn invalidate_life(&mut self, life: Entity) {
        self.replies.retain(|row| row.request.source != life && row.request.owner != life);
    }
}

pub(super) struct Hook {
    pub cancellations: Vec<crate::runtime::decision_issue::CancelSlot>,
    pub cancellation_used: u64,
    pub ordinal: usize,
    pub consumed: bool,
    pub summoning: bool,
    pub paid: bool,
    pub grant: Option<Request>,
    pub spawns: Vec<super::parallel_world_adapter::spawn_batch::Request>,
    pub source: Entity,
    pub requests: Vec<Request>,
    pub replies: Vec<Reply>,
}

pub(super) fn same_team(factions: &specs::ReadStorage<'_, Faction>, source: Entity, owner: Entity) -> bool {
    source == owner || factions.get(source).zip(factions.get(owner))
        .is_some_and(|(a,b)| a.team_id > 0 && a.team_id == b.team_id)
}

pub(super) fn take_due(world: &mut World) -> HashMap<Entity, Vec<Reply>> {
    let mut due = HashMap::<Entity, Vec<Reply>>::new();
    let Some(mut inbox) = world.try_fetch_mut::<TickManaInbox>() else { return due };
    let tick = world.read_resource::<crate::runtime::Tick>().0;
    if world.read_resource::<crate::comp::GamePause>().is_paused {
        // Paused dispatch may repeat the same frame. Keep original issue keys.
        if inbox.deferred_through != Some(tick) {
            let previous = inbox.deferred_through;
            let keep = |issued: u64| issued == tick || previous.unwrap_or(issued).checked_add(1) == Some(tick);
            inbox.replies.retain(|r| keep(r.request.tick));
            inbox.settled.retain(|k| keep(k.0));
            inbox.deferred_through = Some(tick);
        }
        return due;
    }
    inbox.settled.retain(|key| key.0 == tick);
    let entities = world.entities();
    let tags = world.read_storage::<ScriptUnitTag>();
    let health = world.read_storage::<CProperty>();
    let factions = world.read_storage::<Faction>();
    let respawns = world.try_fetch::<super::super::status_event::Respawns>();
    let alive = |e| entities.is_alive(e) && !respawns.as_ref().is_some_and(|s| s.fresh.contains(&e)) && health.get(e).is_some_and(|hp| hp.hp > Fixed64::ZERO);
    for reply in std::mem::take(&mut inbox.replies) {
        let r = &reply.request;
        if r.tick == tick {
            inbox.replies.push(reply);
        } else if (inbox.valid_cut(r.tick, tick) || (inbox.deferred_through == Some(tick) && r.tick < tick))
            && alive(r.source) && alive(r.owner)
            && factions.get(r.source).map(|f| f.team_id) == r.issued_team
            && same_team(&factions, r.source, r.owner)
            && tags.get(r.source).is_some_and(|tag| tag.unit_id == r.script) {
            due.entry(r.source).or_default().push(reply);
        }
    }
    inbox.deferred_through = None;
    due
}

/// Called at the batch's position in the outcome stream, after earlier casts.
/// Only the owner mutates its pool. No callback observes a partially settled batch.
pub(crate) fn settle(world: &mut World, requests: Vec<Request>, removed: &[Entity]) {
    if requests.is_empty() { return; }
    if !world.has_value::<TickManaInbox>() { world.insert(TickManaInbox::default()); }
    let tick = world.read_resource::<crate::runtime::Tick>().0;
    let mut inbox = world.write_resource::<TickManaInbox>();
    let mut seen: HashSet<_> = inbox.settled.iter().copied().collect();
    let entities = world.entities();
    let health = world.read_storage::<CProperty>();
    let tags = world.read_storage::<ScriptUnitTag>();
    let factions = world.read_storage::<Faction>();
    let alive = |e| entities.is_alive(e) && !removed.contains(&e)
        && health.get(e).is_some_and(|hp| hp.hp > Fixed64::ZERO);
    let mut slots: HashSet<_> = inbox.replies.iter().filter(|r| r.request.tick == tick)
        .map(|r| (r.request.source, r.request.slot.clone())).collect();
    let mut groups = HashMap::<Entity, Vec<usize>>::new();
    let mut replies = Vec::with_capacity(requests.len());
    for request in requests {
        let r = &request;
        let key = (r.tick, r.source, r.ordinal);
        if r.ordinal >= 64 || !(1..=256).contains(&r.slot.len()) || !(1..=256).contains(&r.ability.len())
            || r.context.len() > 4096 || r.amount <= Fixed64::ZERO
            || r.tick != tick || !alive(r.source) || !alive(r.owner)
            || factions.get(r.source).map(|f| f.team_id) != r.issued_team
            || !same_team(&factions,r.source,r.owner)
            || !tags.get(r.source).is_some_and(|t| t.unit_id == r.script)
            || !seen.insert(key) || !slots.insert((r.source, r.slot.clone())) {
            crate::runtime::decision_issue::unadmitted(world,r);
            continue;
        }
        inbox.settled.push(key);
        groups.entry(r.owner).or_default().push(replies.len());
        replies.push(Reply { request, paid: false });
    }
    if groups.is_empty() { return; }
    let mut heroes = world.write_storage::<Hero>();
    let mut apply = || (&entities, &mut heroes).par_join().filter_map(|(entity, hero)| {
        let indices = groups.get(&entity)?;
        let pool = hero.mana_pool.as_mut()?;
        let mut paid = Vec::new();
        for &i in indices {
            let amount = replies[i].request.amount;
            if amount > Fixed64::ZERO && pool.spend(amount).is_ok() { paid.push(i); }
        }
        Some(paid)
    }).collect::<Vec<_>>();
    let wins = match world.try_fetch::<crate::runtime::OwnedEcsPool>() {
        Some(pool) => pool.0.install(apply),
        None => apply(),
    };
    drop(heroes);
    for index in wins.into_iter().flatten() { replies[index].paid = true; }
    let mut events = world.write_resource::<ScriptEventQueue>();
    for reply in replies {
        let r = &reply.request;
        if reply.paid {
            events.push(ScriptEvent::SpentMana { caster: r.owner, cost: r.amount, ability_id: r.ability.clone() });
        }
        crate::runtime::decision_issue::decided(world, &reply);
        inbox.replies.push(reply);
    }
}
