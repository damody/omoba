//! Dev hot reload (`scripting::loader::apply_hot_swap`): the casts of a swapped script module that
//! are still going on end in the tick of the swap, on the authority and every replica alike; the
//! next cast runs the new build from its start (user, 2026-12-24).
//!
//! - A cast point and a channel end as a new order of the caster ends them
//!   (`cast_windup::cancel_because`), so the views stop as they do then.
//! - An item's cast point ends too, interruptible or not: the use is not spent. Its owner's own
//!   ability cast goes on. Every shop item is in one module (`items`), so all of them end.
//! - The steps a cast still has to run (`scheduled_effect`, `delayed_effect` rows of the module's
//!   abilities) are dropped, on whichever unit holds them.
//! - Mana and cooldowns stay as they are. So do statuses, projectiles, summons and movement under
//!   way: they are host state. A row that is the clock of a status or a passive ([`is_clock`])
//!   stays with it, or the status would stop working. What stays calls the new build when it is
//!   due, by the step number of the old one.
//!
//! A match without a swap never gets here.
use std::collections::BTreeSet;

use specs::{Entity, World};

use super::game_processor::item_script_id;
use super::{ability_channel, cast_windup, delayed_effect, scheduled_effect, unit_var, BuffStore};

pub(crate) const REASON: &str = "hot_swap";

/// Ends the casts of the abilities and item scripts `ours` accepts; returns how many cast points
/// and channels, and how many steps.
pub(crate) fn end_casts(world: &World, ours: impl Fn(&str) -> bool) -> (usize, usize) {
    let mut casters: BTreeSet<Entity> = ability_channel::casters_of(world, &ours);
    if let Some(windups) = world.try_fetch::<cast_windup::AbilityWindups>() {
        casters.extend(windups.0.iter().filter(|(_, cast)| ours(&cast.skill_id)).map(|(caster, _)| *caster));
    }
    for caster in &casters { cast_windup::cancel_because(world, *caster, REASON); }
    let casts = casters.len() + cast_windup::cancel_items(world, |item| item_script_id(item).is_some_and(&ours), REASON);
    let Some(mut buffs) = world.try_fetch_mut::<BuffStore>() else { return (casts, 0) };
    let holders: BTreeSet<Entity> = buffs.entities_with_key(scheduled_effect::KEY).chain(buffs.entities_with_key(delayed_effect::KEY)).collect();
    let mut steps = 0;
    for holder in holders {
        let ended: BTreeSet<String> = buffs.iter_for(holder).filter(|(id, row)| {
            delayed_effect::Spec::from_buff(id, &row.payload).is_some_and(|spec| ours(&spec.ability))
                || scheduled_effect::Spec::from_buff(id, &row.payload).is_some_and(|spec| ours(&spec.ability) && !is_clock(&buffs, holder, &spec))
        }).map(|(id, _)| id.to_owned()).collect();
        steps += ended.len();
        for id in &ended { buffs.remove(holder, id); }
    }
    (casts, steps)
}

/// Whether a scheduled row is the periodic clock of something its holder still has, as
/// v3_rust.lua writes them:
/// - a status: arguments (applier, token), the token the holder keeps under `__chain:<status>`;
/// - one instance of an independent status: (applier, n), the holder has a row `<status>#<n>`;
/// - a learned passive: no arguments, the holder's flag `<document>:<ability>:periodic` is set.
fn is_clock(buffs: &BuffStore, holder: Entity, spec: &scheduled_effect::Spec) -> bool {
    use scheduled_effect::{ARG_NUM, ARG_UNIT};
    use omoba_sim::Fixed64;
    let var = |matches: &dyn Fn(&str, Fixed64) -> bool| buffs.iter_for(holder)
        .filter_map(|(id, row)| unit_var::Spec::from_buff(id, &row.payload))
        .any(|var| matches!(var.value, unit_var::VarValue::Num(value) if matches(&var.key, value)));
    match spec.args.as_slice() {
        [] => {
            let flag = format!(":{}:periodic", spec.ability);
            var(&|key, value| key.ends_with(&flag) && value != Fixed64::ZERO)
        }
        [applier, number] if applier.kind == ARG_UNIT && number.kind == ARG_NUM => {
            let instance = format!("#{}", number.num.raw() >> 10);
            var(&|key, value| key.starts_with("__chain:") && value == number.num)
                || (number.num.raw() & 0x3ff == 0 && buffs.iter_for(holder).any(|(id, _)| id.ends_with(&instance)))
        }
        _ => false,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::runtime::native::comp::{CProperty, Hero, Pos};
    use crate::runtime::native::scripting::SkillTarget;
    use omb_script_abi::types::{EntityHandle, ScheduleArg};
    use omoba_sim::{Fixed64, Vec2};
    use serde_json::json;
    use specs::{Builder, WorldExt};

    const OURS: &str = "b29_quake_axe";
    const OTHER: &str = "a07_red_thunder";

    fn world() -> World {
        let pool = crate::runtime::StateInitializer::create_thread_pool();
        let mut world = crate::runtime::StateInitializer::setup_campaign_ecs_world(&pool);
        world.insert(cast_windup::AbilityWindups::default());
        world
    }
    fn hero(world: &mut World) -> Entity {
        world.create_entity().with(Hero::new("fixture".into(), "fixture".into(), "fixture".into())).with(Pos(Vec2::ZERO))
            .with(CProperty { hp: Fixed64::ONE, mhp: Fixed64::ONE, msd: Fixed64::ZERO, def_physic: Fixed64::ZERO, def_magic: Fixed64::ZERO }).build()
    }
    fn windup(world: &World, caster: Entity, ability: &str) {
        world.write_resource::<cast_windup::AbilityWindups>().start(caster, cast_windup::Windup { skill_id: ability.into(), target: SkillTarget::None, vector_end: None,
            origin: Vec2::ZERO, remaining: Fixed64::ONE, rank: 1, interrupt_on_damage: false, last_tick: 0, anchored: false });
    }
    fn unit() -> ScheduleArg { ScheduleArg { kind: scheduled_effect::ARG_UNIT, num: Fixed64::ZERO, unit: EntityHandle { id: 3, gen: 1 }, point: Vec2::ZERO } }
    fn num(n: i32) -> ScheduleArg { ScheduleArg { kind: scheduled_effect::ARG_NUM, num: Fixed64::from_i32(n), unit: EntityHandle::INVALID, point: Vec2::ZERO } }
    fn step(world: &World, holder: Entity, ability: &str, instance: u32, args: Vec<ScheduleArg>) -> String {
        let spec = scheduled_effect::Spec { ability: ability.into(), level: 1, step: 1, instance, args, item_slot: None };
        world.write_resource::<BuffStore>().add(holder, &spec.buff_id(), scheduled_effect::Spec::lifetime(Fixed64::ONE), spec.payload());
        spec.buff_id()
    }
    fn var(world: &World, holder: Entity, key: &str, value: i32) {
        let spec = unit_var::Spec { key: key.into(), value: unit_var::VarValue::Num(Fixed64::from_i32(value)), hero: false };
        world.write_resource::<BuffStore>().add(holder, &spec.buff_id(), Fixed64::from_i32(1000), spec.payload());
    }

    #[test]
    fn a_cast_point_of_the_module_ends_and_others_go_on() {
        let mut world = world();
        let (ours, other) = (hero(&mut world), hero(&mut world));
        windup(&world, ours, OURS);
        windup(&world, other, OTHER);
        assert_eq!(end_casts(&world, |id| id == OURS), (1, 0));
        let windups = world.read_resource::<cast_windup::AbilityWindups>();
        assert!(!windups.0.contains_key(&ours) && windups.0.contains_key(&other));
        // The state the views read: 2 = ended without its effect, 1 = still going.
        assert_eq!((windups.1[&ours].state, windups.1[&other].state), (2, 1));
    }

    #[test]
    fn an_item_cast_point_ends_with_its_module_and_leaves_its_owners_ability() {
        // An item with a cast point the catalog runs by script.
        let item = omoba_template_ids::MOBA_ITEM_CATALOG.iter()
            .find(|item| item.cast.is_some() && item_script_id(item.id).is_some()).expect("a scripted item with a cast point");
        let script = item_script_id(item.id).unwrap();
        let mut world = world();
        let owner = hero(&mut world);
        world.insert(cast_windup::ItemWindups::default());
        let wait = |interruptible| cast_windup::ItemWindup { owner_pid: 1, slot: 0, item_id: item.id.into(), target: SkillTarget::None,
            origin: Vec2::ZERO, remaining: Fixed64::ONE, total: Fixed64::ONE, interruptible, last_tick: 0, anchored: false };
        windup(&world, owner, OTHER);
        for interruptible in [true, false] {
            world.write_resource::<cast_windup::ItemWindups>().0.insert(owner, wait(interruptible));
            assert_eq!(end_casts(&world, |id| id == OURS), (0, 0), "a hero's module leaves items alone");
            assert_eq!(end_casts(&world, |id| id == script), (1, 0));
            assert!(world.read_resource::<cast_windup::ItemWindups>().0.is_empty());
        }
        assert!(world.read_resource::<cast_windup::AbilityWindups>().0.contains_key(&owner));
    }

    #[test]
    fn the_steps_left_of_a_cast_go_and_the_clocks_of_statuses_stay() {
        let mut world = world();
        let (caster, target) = (hero(&mut world), hero(&mut world));
        var(&world, target, "__chain:b29_breaker_aura_r1:3", 77);
        var(&world, caster, "b29:b29_quake_axe:periodic", 1);
        world.write_resource::<BuffStore>().add(target, "burn#4", Fixed64::ONE, json!({}));
        let ends = [
            (caster, step(&world, caster, OURS, 1, vec![num(2), unit()])),
            (target, step(&world, target, OURS, 2, vec![unit()])),
            // A clock whose status was applied again (another token) or is gone.
            (target, step(&world, target, OURS, 3, vec![unit(), num(78)])),
            (target, step(&world, target, OURS, 4, vec![])),
        ];
        let delayed = delayed_effect::Spec { ability: OURS.into(), level: 1, index: 1, point: Vec2::ZERO };
        world.write_resource::<BuffStore>().add(caster, &delayed.buff_id(), Fixed64::ONE, delayed.payload());
        let stays = [
            (target, step(&world, target, OURS, 5, vec![unit(), num(77)])),
            (target, step(&world, target, OURS, 6, vec![unit(), num(4)])),
            (caster, step(&world, caster, OURS, 7, vec![])),
            (caster, step(&world, caster, OTHER, 8, vec![num(2), unit()])),
        ];
        assert_eq!(end_casts(&world, |id| id == OURS), (0, 5));
        let buffs = world.read_resource::<BuffStore>();
        for (holder, id) in &ends { assert!(!buffs.has(*holder, id), "{id} ends"); }
        assert!(!buffs.has(caster, &delayed.buff_id()));
        for (holder, id) in &stays { assert!(buffs.has(*holder, id), "{id} stays"); }
        assert!(buffs.has(target, "burn#4"), "a status stays");
    }
}
