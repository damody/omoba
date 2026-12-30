//! Orders a player gives while the hero is still busy with a cast wait and run in the order given
//! (user, 2026-12-30): a second skill or item pressed during a windup, and any order pressed in the
//! short recovery after one ([`super::command_restriction::BUFF`]). Nothing pressed is lost.
//!
//! A move, attack, Hold, Stop or Recall given during a windup still ends it, and with it whatever was
//! waiting (user, 2026-12-30); every other key waits its turn.
//! What other rules take from the player (taunt, mind control, forced movement, stun) is not waited out.
//! Bots decide again every time and never wait: only an order with an input id does. The authority
//! and the owner's team replica run the same inputs on the same ticks, so both hold the same orders.
use std::collections::{BTreeMap, BTreeSet, VecDeque};

use specs::{shred, Entities, Entity, Join, Read, ReadStorage, SystemData};

use super::{cast_windup::{AbilityWindups, ItemWindups}, command_restriction::BUFF};
use crate::comp::{CProperty, Hero, PlayerOwner};
use omoba_core::runtime::{PlayerInput, PlayerInputEnum as I};

#[derive(Clone)]
pub struct Order {
    pub player_id: u32,
    pub input: PlayerInput,
    /// The input id; 0 for an order no player sent.
    pub correlation: u32,
    pub actor_generation: Option<u32>,
}

#[derive(SystemData)]
pub struct Casters<'a> {
    entities: Entities<'a>,
    owners: ReadStorage<'a, PlayerOwner>,
    heroes: ReadStorage<'a, Hero>,
    health: ReadStorage<'a, CProperty>,
    windups: Option<Read<'a, AbilityWindups>>,
    items: Option<Read<'a, ItemWindups>>,
    buffs: Option<Read<'a, crate::runtime::BuffStore>>,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Busy { No, Windup, Recovery }

impl Casters<'_> {
    fn hero(&self, player: u32) -> Option<Entity> {
        (&self.entities, &self.owners, &self.heroes, &self.health).join()
            .find(|(_, owner, _, health)| owner.player_id == player && health.hp > omoba_sim::Fixed64::ZERO)
            .map(|(entity, ..)| entity)
    }
    fn busy(&self, hero: Entity) -> Busy {
        if self.buffs.as_ref().is_some_and(|buffs| buffs.has(hero, BUFF)) { Busy::Recovery }
        else if self.windups.as_ref().is_some_and(|casts| casts.0.contains_key(&hero))
            || self.items.as_ref().is_some_and(|casts| casts.0.contains_key(&hero)) { Busy::Windup }
        else { Busy::No }
    }
}

/// Orders waiting for their hero, by player, first given first.
#[derive(Default)]
pub struct HeldOrders(BTreeMap<u32, VecDeque<Order>>);

fn is_cast(input: &PlayerInput) -> bool { matches!(input.action, Some(I::CastAbility(_) | I::ItemUse(_))) }
fn is_order(input: &PlayerInput) -> bool {
    matches!(input.action, Some(I::MoveTo(_) | I::AttackMove(_) | I::AttackTarget(_) | I::HoldPosition(_)))
}
/// The same key again.
fn same_key(a: &PlayerInput, b: &PlayerInput) -> bool {
    match (&a.action, &b.action) {
        (Some(I::CastAbility(a)), Some(I::CastAbility(b))) => a.ability_index == b.ability_index,
        (Some(I::ItemUse(a)), Some(I::ItemUse(b))) => a.item_slot == b.item_slot,
        _ => false,
    }
}

impl HeldOrders {
    pub fn is_empty(&self) -> bool { self.0.is_empty() }

    fn hold(&mut self, order: Order) {
        let waiting = self.0.entry(order.player_id).or_default();
        // The key pressed again before its turn aims it anew; plain orders replace each other.
        let replaces = waiting.back().is_some_and(|last| same_key(&last.input, &order.input)
            || (is_order(&last.input) && is_order(&order.input) && !queued(&order.input)));
        if replaces { waiting.pop_back(); }
        waiting.push_back(order);
    }

    /// What runs this tick, in order: what waited and may go now, then the new orders that need not wait.
    pub fn sort(&mut self, fresh: Vec<Order>, casters: &Casters) -> Vec<Order> {
        let mut out = Vec::with_capacity(fresh.len());
        let mut states = BTreeMap::new();
        for player in self.0.keys().copied().chain(fresh.iter()
            .filter(|order| order.correlation != 0 && (is_cast(&order.input) || is_order(&order.input))).map(|order| order.player_id)) {
            states.entry(player).or_insert_with(|| casters.hero(player).map(|hero| casters.busy(hero)));
        }
        // A skill or item used now may start a windup: what follows it waits for the next tick.
        let mut casting = BTreeSet::new();
        self.0.retain(|player, waiting| {
            match states.get(player).copied().flatten() {
                // Dead: nothing of it is wanted any more.
                None => return false,
                Some(Busy::No) => while let Some(order) = waiting.pop_front() {
                    let cast = is_cast(&order.input);
                    out.push(order);
                    if cast { casting.insert(*player); break; }
                },
                Some(_) => {}
            }
            !waiting.is_empty()
        });
        for order in fresh {
            let player = order.player_id;
            if order.correlation == 0 { out.push(order); continue; }
            let busy = states.get(&player).copied().flatten().unwrap_or(Busy::No);
            let waits = if is_cast(&order.input) {
                busy != Busy::No || casting.contains(&player) || self.0.contains_key(&player)
            } else if is_order(&order.input) {
                if busy == Busy::Windup { self.0.remove(&player); }
                busy == Busy::Recovery || self.0.contains_key(&player)
            } else {
                if matches!(order.input.action, Some(I::Stop(_) | I::Recall(_) | I::ShowcaseResetHero(_))) { self.0.remove(&player); }
                false
            };
            if waits { self.hold(order); continue; }
            if is_cast(&order.input) { casting.insert(player); }
            out.push(order);
        }
        out
    }
}

fn queued(input: &PlayerInput) -> bool {
    match &input.action {
        Some(I::MoveTo(v)) => v.queued,
        Some(I::AttackMove(v)) => v.queued,
        Some(I::AttackTarget(v)) => v.queued,
        Some(I::HoldPosition(v)) => v.queued,
        _ => false,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::game_proto::{CastAbility, ItemUse, MoveTo, Stop};
    use omoba_sim::Fixed64;
    use specs::{Builder, World, WorldExt};

    fn order(correlation: u32, action: I) -> Order {
        Order { player_id: 1, input: PlayerInput { action: Some(action) }, correlation, actor_generation: None }
    }
    fn cast(id: u32, slot: u32) -> Order { order(id, I::CastAbility(CastAbility { ability_index: slot, ..Default::default() })) }
    fn item(id: u32, slot: u32) -> Order { order(id, I::ItemUse(ItemUse { item_slot: slot, ..Default::default() })) }
    fn walk(id: u32) -> Order { order(id, I::MoveTo(MoveTo::default())) }

    fn stage() -> (World, Entity) {
        let mut world = World::new();
        <Casters as SystemData>::setup(&mut world);
        world.insert(crate::runtime::BuffStore::default());
        world.insert(AbilityWindups::default());
        world.insert(ItemWindups::default());
        let health = CProperty { hp: Fixed64::ONE, mhp: Fixed64::ONE, msd: Fixed64::ONE, def_physic: Fixed64::ZERO, def_magic: Fixed64::ZERO };
        let hero = world.create_entity().with(PlayerOwner::new(1)).with(Hero::default()).with(health).build();
        (world, hero)
    }
    fn wind(world: &World, hero: Entity) {
        world.write_resource::<AbilityWindups>().0.insert(hero, super::super::cast_windup::Windup { skill_id: "a".into(),
            target: super::super::scripting::SkillTarget::None, vector_end: None, origin: omoba_sim::Vec2::ZERO,
            remaining: Fixed64::ONE, rank: 1, interrupt_on_damage: false, last_tick: 0, anchored: true });
    }
    fn go(held: &mut HeldOrders, world: &World, fresh: Vec<Order>) -> Vec<u32> {
        held.sort(fresh, &world.system_data()).into_iter().map(|order| order.correlation).collect()
    }

    #[test]
    fn keys_pressed_during_a_windup_and_the_recovery_run_in_order_afterwards() {
        let (world, hero) = stage();
        let mut held = HeldOrders::default();
        assert_eq!(go(&mut held, &world, vec![cast(1, 0), item(2, 0)]), [1], "the item waits for the cast before it");
        wind(&world, hero);
        assert_eq!(go(&mut held, &world, vec![item(3, 1), cast(4, 3)]), [0; 0]);
        world.write_resource::<AbilityWindups>().0.clear();
        world.write_resource::<crate::runtime::BuffStore>().add(hero, BUFF, Fixed64::ONE, serde_json::json!({}));
        assert_eq!(go(&mut held, &world, vec![item(5, 2), walk(6), walk(7)]), [0; 0]);
        world.write_resource::<crate::runtime::BuffStore>().remove(hero, BUFF);
        assert_eq!(go(&mut held, &world, vec![item(8, 3)]), [2], "one a tick: an item may have a windup too");
        world.write_resource::<ItemWindups>().0.insert(hero, super::super::cast_windup::ItemWindup { owner_pid: 1, slot: 0, item_id: "a".into(),
            target: super::super::scripting::SkillTarget::None, origin: omoba_sim::Vec2::ZERO, remaining: Fixed64::ONE, total: Fixed64::ONE, interruptible: true, last_tick: 0, anchored: true });
        assert_eq!(go(&mut held, &world, vec![]), [0; 0]);
        world.write_resource::<ItemWindups>().0.clear();
        let after: Vec<_> = (0..4).map(|_| go(&mut held, &world, vec![])).collect();
        assert_eq!(after, [vec![3], vec![4], vec![5], vec![7, 8]]);
        assert!(held.is_empty());
    }

    #[test]
    fn a_move_or_stop_drops_what_waits_a_key_again_aims_anew_and_the_dead_give_no_orders() {
        let (world, hero) = stage();
        let mut held = HeldOrders::default();
        wind(&world, hero);
        assert_eq!(go(&mut held, &world, vec![cast(1, 1), cast(2, 1)]), [0; 0]);
        assert_eq!(held.0[&1].iter().map(|order| order.correlation).collect::<Vec<_>>(), [2]);
        assert_eq!(go(&mut held, &world, vec![walk(3)]), [3], "a move still ends the windup");
        assert!(held.is_empty());
        assert_eq!(go(&mut held, &world, vec![cast(4, 1), order(5, I::Stop(Stop::default()))]), [5]);
        assert!(held.is_empty());
        assert_eq!(go(&mut held, &world, vec![cast(7, 1), order(8, I::Recall(Default::default()))]), [8]);
        assert!(held.is_empty(), "so does a recall");
        assert_eq!(go(&mut held, &world, vec![cast(0, 2)]), [0], "a bot's order never waits");
        go(&mut held, &world, vec![cast(6, 1)]);
        world.write_storage::<CProperty>().get_mut(hero).unwrap().hp = Fixed64::ZERO;
        assert_eq!(go(&mut held, &world, vec![]), [0; 0]);
        assert!(held.is_empty());
    }
}
