//! 排空「ScriptEventQueue」並將鉤子分派到符合的「UnitScript」。
//!
//! 它在具有獨佔“&mut World”（E1）的主線程上運行，因此
//! `ParallelWorldAdapter` 不需要鎖定。每個鉤子調用都是
//! 包裹在 `catch_unwind` 中（P1 — 恐慌 → 日誌 + 跳過）。

use crate::ability_meta::AbilityType;
use abi_stable::{
    sabi_trait::prelude::TD_Opaque,
    std_types::{RNone, RSome, RStr},
    RMut, RRef,
};
use omb_script_abi::{
    types::{DamageInfo, DamageKind, DamageProfile, EntityHandle, Fixed64, ProjectileHitContext, Target, Vec2},
    world::{
        GameWorld, GameWorldDyn, GameWorld_TO, ProjectileQuery_TO, TowerActiveAbilityAccessDyn,
        TowerActiveAbilityAccess_TO, TowerCooldownAccessDyn, TowerCooldownAccess_TO,
    },
};
use rayon::prelude::*;
use specs::{Entity, Join, World, WorldExt};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::collections::HashMap;

use std::time::Instant;

use super::event::{
    ScriptEvent, ScriptEventQueue, ScriptVisualEvent, ScriptVisualEventKind,
    ScriptVisualEventQueue, SkillTarget,
};
use super::parallel_world_adapter::{
    ParallelAdapterCache, ParallelProjectileQuery, ParallelTowerActiveAbilityAccess,
    ParallelTowerCooldownAccess, ParallelWorldAdapter,
};
use super::registry::ScriptRegistry;
use super::tag::ScriptUnitTag;

const SCRIPT_ON_TICK_PARALLEL: bool = true;

/// Producer-local ordering survives multiple dispatcher drains in one tick.
/// It is not renderer identity; team projection assigns the final safe ordinal.
#[derive(Default)]
pub struct ScriptCastFactOrder {
    tick: u64,
    ordinal: u32,
}

/// One checked rank feeds admission, Mana metadata, handler execution and the
/// successful presentation fact. Legacy rank-one fallback remains explicitly
/// unknown to the renderer; positive out-of-range ranks never wrap to u8.
fn resolve_cast_rank(
    raw: Option<i32>, definition: Option<&crate::ability_meta::AbilityDef>, formal: bool,
) -> Result<(u8, u32), ()> {
    let known = raw.is_some_and(|rank| rank > 0);
    if formal && raw.is_some_and(|rank| rank <= 0) { return Err(()); }
    let rank = if known { u8::try_from(raw.unwrap()).map_err(|_| ())? } else { 1 };
    if let Some(definition) = definition {
        if rank > definition.max_level || (formal && definition.get_level_data(rank).is_none()) {
            return Err(());
        }
    }
    Ok((rank, if known { u32::from(rank) } else { 0 }))
}

pub(crate) fn publish_successful_cast_facts(world: &World, visuals: &mut [ScriptVisualEvent]) {
    if !visuals.iter().any(|event| matches!(event.kind, ScriptVisualEventKind::SkillCast | ScriptVisualEventKind::SkillArea)) {
        return;
    }
    // A published cast is an executed ability (managed casts after their settlement):
    // OnAbilityExecuted ends home_aura's speed_up (E187, dummy.lua:763-767).
    for event in visuals.iter().filter(|event| event.kind == ScriptVisualEventKind::SkillCast) {
        crate::runtime::native::moba_match::break_home_speed_up(world, event.primary);
    }
    // Bare legacy hook harnesses have no observable projection infrastructure.
    // Production worlds install all three resources in StateInitializer.
    let Some(buffer) = world.try_fetch::<crate::runtime::ObservableFactBuffer>() else {return};
    let policy = omb_script_abi::types::ProjectionPolicyId::new(
        omb_script_abi::types::projection_policy_ids::HERO_ABILITY);
    let mut registry = world.write_resource::<crate::runtime::ProjectionPolicyRegistry>();
    registry.register_script_policy(&policy, "runtime/native/scripting/successful_cast")
        .expect("known native ability projection policy");
    let mut order = world.write_resource::<ScriptCastFactOrder>();
    for event in visuals.iter_mut().filter(|event| matches!(event.kind, ScriptVisualEventKind::SkillCast | ScriptVisualEventKind::SkillArea)) {
        event.projection_policy_id = Some(policy.clone());
        let mut fact = super::event::script_visual_event_to_observable_fact(
            event, &registry, "runtime/native/scripting/successful_cast")
            .expect("explicit successful cast projection policy");
        if let crate::runtime::ObservableFact::AbilityArea {team, ..} = fact.fact {
            fact.audience = crate::runtime::FactAudience::Team(team);
        }
        if order.tick != fact.key.tick {order.tick = fact.key.tick; order.ordinal = 0;}
        fact.key.local_ordinal = order.ordinal;
        order.ordinal = order.ordinal.checked_add(1).expect("bounded successful casts per tick");
        // Where the cast landed, for the cues played at the target (projected on the target's
        // visibility, not the caster's: team_projector).
        let target_fact = match &fact.fact {
            crate::runtime::ObservableFact::Ability {source, ability_id, rank, target, ..}
                if target.is_some() || event.target_point.is_some() => Some(crate::runtime::ObservableFact::AbilityTarget {
                    source: *source, ability_id: *ability_id, rank: *rank, target: *target,
                    point: if target.is_some() {None} else {event.target_point}}),
            _ => None,
        };
        let key = fact.key;
        let audience = fact.audience.clone();
        buffer.emit(fact).expect("valid successful cast fact");
        if let Some(target_fact) = target_fact {
            let mut key = key;
            key.local_ordinal = order.ordinal;
            order.ordinal = order.ordinal.checked_add(1).expect("bounded successful casts per tick");
            buffer.emit(crate::runtime::OrderedFact {key, audience, fact: target_fact}).expect("valid cast target fact");
        }
    }
}

/// Drops the script visuals nobody showed. Only a driver that renders from `snapshot` takes them;
/// the authority and the team replicas call this each step, else the list grows all match long.
pub fn forget_script_visuals(world: &World) {
    if let Some(mut queue) = world.try_fetch_mut::<ScriptVisualEventQueue>() { queue.clear(); }
}

/// 主入口點 - 在所有平行報價系統之後，每個報價調用一次
/// 已經完成並且在 `world.maintain()` 之前。
///
/// 每 tick 先 drain `ScriptEventQueue` 處理 hooks，再對有 `ScriptUnitTag`
/// 的 entity 派發 `on_tick`；managed 資源帳本跨兩段維持固定順序。
pub fn run_script_dispatch(
    world: &mut World,
    registry: &ScriptRegistry,
    rng_seed: u64,
    dt: Fixed64,
) {
    // Handlers judge targets by the life both the authority and the team replica
    // hold: before this tick's settled batch (E194).
    let lap = crate::runtime::span_probe::tally("sd.hp_enter");
    let settled = super::super::tick_start_hp::enter(world);
    drop(lap);
    dispatch_scripts(world, registry, rng_seed, dt, &settled);
    let _lap = crate::runtime::span_probe::tally("sd.hp_leave");
    super::super::tick_start_hp::leave(world, settled);
}

fn dispatch_scripts(
    world: &mut World,
    registry: &ScriptRegistry,
    rng_seed: u64,
    dt: Fixed64,
    settled: &[(Entity, Fixed64, Fixed64)],
) {
    super::parallel_world_adapter::spawn_batch::begin(world);
    let lap = crate::runtime::span_probe::tally("sd.prepare_heroes");
    crate::runtime::refresh_moba_mana_capacities(world);
    bind_hero_unit_scripts(world, registry);
    drop(lap);
    // Chase summons (summon_chase, E406): the authority flies them; a reach runs its ability's hook.
    let lap = crate::runtime::span_probe::span("sd.chase");
    let reaches = super::super::summon_chase::advance(world, dt, rng_seed);
    drop(lap);
    let lap = crate::runtime::span_probe::tally("sd.chase_hooks");
    dispatch_chase_reaches(world, registry, rng_seed, reaches);
    drop(lap);
    let prepare = crate::runtime::span_probe::tally("sd.prepare_events");
    // delayed_effect: buff_tick fills this queue once it exists.
    if world.try_fetch::<super::super::delayed_effect::DueDelayedEffects>().is_none() {
        world.insert(super::super::delayed_effect::DueDelayedEffects::default());
    }
    let any_delayed = !world.read_resource::<super::super::delayed_effect::DueDelayedEffects>().0.is_empty()
        || world.read_resource::<crate::runtime::BuffStore>().entities_with_key(super::super::scheduled_effect::KEY).next().is_some()
        || world.read_resource::<crate::runtime::BuffStore>().entities_with_key(super::super::status_event::KEY).next().is_some()
        // E591: the last such row dispelled (B30W's shield) still runs its on_removed.
        || world.read_resource::<crate::runtime::BuffStore>().any_status_ended()
        // E413: clocks and ledgers that advance only inside the dispatch (the aura clock, the
        // equip ledger) keep it running on a tick with no event and no tagged unit.
        || world.read_resource::<crate::runtime::BuffStore>().entities_with_key(super::super::aura::KEY).next().is_some()
        || super::super::item_equip::pending(world);
    // 先收集所有帶 tag 的 entity（避免 adapter 建立後又要 read_storage 借用衝突）
    let tagged: Vec<(Entity, String)> = {
        let entities = world.entities();
        let tags = world.read_storage::<ScriptUnitTag>();
        (&entities, &tags)
            .join()
            .map(|(e, t)| (e, t.unit_id.clone()))
            .collect()
    };

    let mut windups=world.remove::<super::super::cast_windup::AbilityWindups>().unwrap_or_default();
    // A team replica drops the windups the authority ended this tick: one under way before it could
    // release, one begun this tick below (order_filter.rs).
    let authority_ended=world.try_fetch::<super::super::order_filter::OrderFilterInjections>().map(|rows|(*rows).clone()).unwrap_or_default();
    windups.end(&authority_ended.ended);
    if world.try_fetch::<crate::runtime::MobaMatch>().is_some() && !world.has_value::<super::super::order_filter::ItemUses>() {world.insert(super::super::order_filter::ItemUses::default());}
    let releases=windups.advance(world,dt);
    let mut item_windups=world.remove::<super::super::cast_windup::ItemWindups>().unwrap_or_default();
    item_windups.end(&authority_ended);
    let item_releases=item_windups.advance(world,dt);
    let (events, mut direct_inputs) = {
        let mut queue = world.write_resource::<ScriptEventQueue>();
        queue.drain_direct_input()
    };

    let requested_casts:std::collections::BTreeSet<_>=events.iter().filter_map(|event|match event {
        ScriptEvent::SkillCast {caster,..}=>Some(*caster),_=>None,
    }).collect();
    // status_event: the holder-side combat events of this tick, resolved after the event hooks.
    let status_combat: Vec<ScriptEvent> = events.iter().filter(|event| matches!(event,
        ScriptEvent::AttackHit {..} | ScriptEvent::Damage {..} | ScriptEvent::SpentMana {..})).cloned().collect();
    // status_event ABILITY_EXECUTED: the units whose cast succeeded or who used an item, in order.
    // With where it was cast (None: the caster's position when the event runs).
    // Bind each managed cast to its own execution index, even for repeated skill IDs.
    let mut bound_casts = Vec::<(usize, usize, Option<Entity>)>::new();
    let mut status_executed: Vec<(Entity, String, Option<Vec2>)> = events.iter().filter_map(|event| match event {
        ScriptEvent::ItemUsed { owner, item_id } => Some((*owner, format!("{}{}", super::event::ITEM_SKILL_PREFIX, item_id), None)), _ => None }).collect();
    let events:Vec<_>=events.into_iter().map(|event|(event,false))
        .chain(releases.into_iter().map(|event|(event,true)))
        // an item's released use is admitted again by its commit (ScriptItemTransaction), not here
        .chain(item_releases.into_iter().map(|event|(event,false))).collect();
    if events.iter().any(|(ev,_)| matches!(ev, ScriptEvent::SkillCast {skill_id,..}
        if skill_id == super::cast_mana::FOREST_PULSE)) {
        super::cast_mana::CastManaReceipts::begin(world);
    }
    let mut cancelled = if world.has_value::<crate::runtime::decision_issue::Journal>() {
        crate::runtime::decision_issue::take_cancelled(world)
    } else {
        crate::runtime::tick_checkpoint::private_receive::take_cancelled(world)
    };
    let mut replies = super::tick_mana::take_due(world);
    if tagged.is_empty() && events.is_empty() && windups.0.is_empty() && windups.1.is_empty() && item_windups.0.is_empty()
        && !super::super::ability_channel::any_active(world) && !any_delayed
        // A replica runs the order filters the authority refused on its holders (order_filter.rs).
        && world.try_fetch::<super::super::order_filter::OrderFilterInjections>().is_none_or(|rows| rows.holders.is_empty())
        // ... and the damage the authority settled on its own units (heard_damage.rs).
        && world.try_fetch::<super::super::heard_damage::HeardDamage>().is_none_or(|heard| heard.0.is_empty()) {
        return;
    }

    let mut tagged = if world.read_resource::<crate::comp::GamePause>().is_paused {
        Vec::new()
    } else {
        filter_ready_on_ticks(world, tagged, dt, &replies)
    };
    // One ScriptUnitTag per entity. Filtering preserves the join order.
    tagged.sort_by_key(|(entity, _)| (entity.id(), entity.gen().id()));
    drop(prepare);
    let dispatch_span = tracing::trace_span!(
        "omoba_core::runtime::run_script_dispatch",
        perfetto = true,
        tagged_count = tagged.len(),
        event_count = events.len(),
    )
    .entered();

    // 首先調度排隊事件（Spawn / AttackHit / Damage / Death / ...）
    // 這樣新 spawn 的塔 on_spawn 能先初始化 stats，第一次 on_tick 看得到正確值
    let event_count = events.len();
    let event_t = Instant::now();
    let event_lap = crate::runtime::span_probe::span("sd.events");
    let event_span = tracing::trace_span!(
        "omoba_core::runtime::script_events",
        perfetto = true,
        event_count,
    )
    .entered();
    // Retain the serial resource ledger across queued events and tick hooks;
    // the immutable ECS cache does not yet contain deferred outcomes.
    let mut cast_heroes = HashMap::new();
    // (caster, skill, Some(code)) rejects one admitted owner input; None settles it.
    let mut cast_outcomes: Vec<(Entity, String, Option<&'static str>)> = Vec::new();
    use super::super::command_outcome as code;
    // A windup release is not the admitted input; only first-pass casts report. A refused
    // release still leaves its test trace row (cast_trace Rejected), never a silent end.
    let mut refused_releases: Vec<(Entity, String, &'static str)> = Vec::new();
    macro_rules! reject_cast {
        ($outcomes:ident, $event:ident, $releasing:ident, $code:expr) => {{
            if let ScriptEvent::SkillCast { caster, skill_id, .. } = &$event {
                // Every refusal names its reason, like AbilityCast's own (E622).
                log::info!("[scripting] cast refused caster={} ability='{}' releasing={} reason={:?}", caster.id(), skill_id, $releasing, $code);
                if !$releasing { $outcomes.push((*caster, skill_id.clone(), Some($code))); }
                else { refused_releases.push((*caster, skill_id.clone(), $code)); }
            }
            continue;
        }};
    }
    {
        // Event hooks stay serial in queue order, but use the same outcome-backed
        // adapter as parallel on_tick so script mutations have one code path.
        let enforce_learned_ranks = world.try_fetch::<crate::runtime::MobaMatch>().is_some();
        // The team-filtered replica predicts its own heroes' casts and must run
        // the identical windup/admission timeline as the authority.
        let formal_casts = enforce_learned_ranks
            || world.try_fetch::<super::super::cast_windup::FormalCastRules>().is_some();
        let cache = ParallelAdapterCache::new(&*world, rng_seed);
        // Test cast trace (cast_trace.rs): accepted casts here, judged ones from cast_outcomes below.
        let trace_casts = super::super::cast_trace::enabled(world);
        let trace_tick = cache.tick.0 as u64;
        let mut trace_rows: Vec<super::super::cast_trace::CastTraceRow> = Vec::new();
        let mut script_errors: Vec<(Entity, String, String)> = Vec::new();
        let mut streams = RandomStreams::default();
        let mut event_outcomes = Vec::new();
        let mut visual_events = Vec::new();
        let mut targeted_aggression = Vec::new();
        let mut cast_turns: Vec<(Entity, omoba_sim::Angle)> = Vec::new();
        // Order filters (order_filter.rs): the orders the authority's filters heard, to publish
        // (refused or not); a team replica's refusals from the authority, and the hooks its own
        // holders run for them, first.
        let mut filtered_orders: Vec<(Entity, Option<Entity>, String, bool)> = Vec::new();
        let filter_injections = cache.filtered.then(|| world.try_fetch_mut::<super::super::order_filter::OrderFilterInjections>()
            .map(|mut rows| { let heard = rows.clone(); rows.holders.clear(); heard })).flatten().unwrap_or_default();
        for (holder, caster, ability) in &filter_injections.holders {
            run_order_filter(&cache, registry, *caster, *holder, ability, &mut event_outcomes);
        }
        // Only serial queue order may advance managed mana/CD state. Never use
        // parallel hook scheduling or the immutable ECS cache as a balance ledger.
        for (event_offset, (mut ev,releasing)) in events.into_iter().enumerate() {
            let direct_input = direct_inputs.remove(&event_offset);
            // Registry target type is the cast contract. Client input can attach a
            // point, including the origin, or a stale entity before this queue is
            // drained. Drop that payload only for TargetType::None, and do it
            // before rank admission, mana reservation, cues, unit hooks, or ABI.
            let admit_lap = crate::runtime::span_probe::tally("ev.admit");
            normalize_authoritative_no_target(&mut ev, registry);
            let invocation_entity = event_invocation_entity(&ev);
            // A status that left a unit without a script of its own: no hook hears it.
            if matches!(&ev, ScriptEvent::ModifierRemoved { .. }) && cache.tags.get(invocation_entity).is_none() {
                // Presentation only, which a match's authority has none of.
                if !enforce_learned_ranks { visual_events.extend(visual_event_from_script_event(&ev, rng_seed)); }
                continue;
            }
            if releasing {windups.result(invocation_entity,false);}
            let is_cast = matches!(&ev, ScriptEvent::SkillCast { .. });
            // items.dll: the use commits only with a successful effect (ScriptItemTransaction)
            let item_use = match &ev {
                ScriptEvent::ItemCast { owner, owner_pid, slot, item_id, target, .. } =>
                    Some((*owner, *owner_pid, *slot, item_id.clone(), skill_target_entity(target), skill_target_point(target))),
                _ => None,
            };
            if is_cast && formal_casts {
                if world.try_fetch::<crate::comp::GamePause>().is_some_and(|pause|pause.is_paused) {reject_cast!(cast_outcomes,ev,releasing,code::GAME_NOT_ACTIVE);}
                // What the authority refused, for a reason this team may not see (order_filter.rs).
                if !releasing && matches!(&ev, ScriptEvent::SkillCast {caster,skill_id,..}
                    if filter_injections.refused.iter().any(|(who,what)|who==caster && what==skill_id)) {
                    reject_cast!(cast_outcomes,ev,releasing,code::CAST_REJECTED);
                }
                if world.try_fetch::<crate::runtime::MobaMatch>().is_some_and(|state|state.phase!=crate::runtime::MobaMatchPhase::Playing) {reject_cast!(cast_outcomes,ev,releasing,code::GAME_NOT_ACTIVE);}
                if let ScriptEvent::SkillCast {caster,..}=&ev {
                    if releasing && requested_casts.contains(caster) {continue;}
                    if windups.0.contains_key(caster) {reject_cast!(cast_outcomes,ev,releasing,code::ALREADY_CASTING);}
                }
            }
            // Capture before handler mutation, from the same serial ledger as
            // gameplay admission. Never sample a later HUD/snapshot level.
            let (cast_level, cast_rank) = match &ev {
                ScriptEvent::SkillCast {caster, skill_id, ..} => {
                    // v3 set_ability_active(false): the ability cannot be cast (ability_slots.rs).
                    if super::super::ability_slots::inactive(&cache.buffs, *caster, skill_id) {
                        reject_cast!(cast_outcomes,ev,releasing,code::CAST_REJECTED);
                    }
                    let hero = cast_heroes.get(caster).or_else(|| cache.hero.get(*caster));
                    // A non-hero casts its unit abilities at their rank (unit_abilities, E529).
                    let raw = hero.map(|hero| hero.get_ability_level(skill_id))
                        .or_else(|| super::super::unit_abilities::level(&cache.buffs, *caster, skill_id).map(i32::from));
                    if hero.is_none() && super::super::unit_abilities::on_cooldown(&cache.buffs, *caster, skill_id) {
                        reject_cast!(cast_outcomes,ev,releasing,code::ON_COOLDOWN);
                    }
                    let require_learned = enforce_learned_ranks || hero.is_some_and(|hero| hero.mana_pool.is_some());
                    let definition = registry.get_ability(skill_id).map(|(definition, _)| definition);
                    match resolve_cast_rank(raw, definition, require_learned) {
                        Ok((level, rank)) => (Some(level), rank),
                        Err(()) => reject_cast!(cast_outcomes,ev,releasing,code::NOT_LEARNED),
                    }
                },
                _ => (None, 0),
            };
            let cooldown = match prepare_cast_cooldown(&cache, registry, &ev, cast_level) {
                Ok(value) => value,
                Err(()) => reject_cast!(cast_outcomes,ev,releasing,code::CAST_REJECTED),
            };
            let reservation = match prepare_mana_cast(&cache, registry, &ev, cast_level, cooldown, &mut cast_heroes) {
                Ok(value) => value,
                Err(reason) => reject_cast!(cast_outcomes,ev,releasing,reason),
            };
            // Magic immunity (E179): an enemy unit-targeted cast needs a target that is not immune,
            // unless the ability pierces. The same buffs decide on authority and the caster's replica.
            if let ScriptEvent::SkillCast {caster,skill_id,target:SkillTarget::Entity(victim),..}=&ev {
                if !super::super::magic_immunity::admits_target(&cache.buffs,cache.faction.get(*caster),cache.faction.get(*victim),*victim,
                    super::super::magic_immunity::ability_pierces(skill_id)) {
                    reject_cast!(cast_outcomes,ev,releasing,code::INVALID_TARGET);
                }
                // unselectable (rules::vocab): no one but the unit itself can aim a unit cast at it
                if victim!=caster && super::super::rules::vocab::unselectable(&cache.buffs,*victim) {
                    reject_cast!(cast_outcomes,ev,releasing,code::INVALID_TARGET);
                }
                // A hero-only ability (E414) is never aimed at another unit, on any cast path.
                if omoba_template_ids::ability_by_name(skill_id).and_then(omoba_template_ids::ability_const)
                    .is_some_and(|definition| definition.targets_heroes_only)
                    && (cache.hero.get(*victim).is_none() || cache.is_building.get(*victim).is_some()) {
                    reject_cast!(cast_outcomes,ev,releasing,code::INVALID_TARGET);
                }
            }
            // An order filter (status_event ORDER_FILTER, 原作 ExecuteOrderFilter): the target's
            // statuses may refuse an enemy's unit order before it executes (order_filter.rs).
            if !releasing && !matches!(&ev, ScriptEvent::ItemCast { released: true, .. }) {
                let order = match &ev {
                    ScriptEvent::SkillCast { caster, skill_id, target: SkillTarget::Entity(victim), .. } => Some((*caster, skill_id.clone(), *victim)),
                    ScriptEvent::ItemCast { owner, item_id, target: SkillTarget::Entity(victim), .. } =>
                        Some((*owner, format!("{}{item_id}", super::event::ITEM_SKILL_PREFIX), *victim)),
                    _ => None,
                };
                if let Some((caster, ability, victim)) = order.filter(|(caster, _, victim)| caster != victim) {
                    let refused = if cache.filtered {
                        filter_injections.refused.iter().any(|(who, what)| *who == caster && *what == ability)
                    } else {
                        let heard = run_order_filter(&cache, registry, Some(caster), victim, &ability, &mut event_outcomes);
                        if let Some(refused) = heard { filtered_orders.push((caster, Some(victim), ability.clone(), refused)); }
                        heard == Some(true)
                    };
                    if refused { reject_cast!(cast_outcomes,ev,releasing,code::CAST_REJECTED); }
                }
            }
            // An item with a cast point (catalog `cast`, 千里大劍): its on_phase_start runs now and the
            // use waits in ItemWindups; it comes back `released` and runs and commits then.
            if let ScriptEvent::ItemCast { owner, owner_pid, slot, item_id, target, released: false } = &ev {
                if let Some(cast) = super::super::game_processor::item_cast(item_id) {
                    if item_windups.0.contains_key(owner) { continue; }
                    let Some(origin) = cache.pos.get(*owner).map(|p| p.0) else { continue };
                    let proceed = super::super::game_processor::item_script_id(item_id).is_none_or(|script|
                        run_phase_start(&cache, registry, *owner, script, target, 1, streams.next(&cache, *owner, "phase start", script), &mut event_outcomes));
                    if !proceed { super::super::order_filter::ItemUses::ended(world, *owner, item_id); continue; }
                    // it turns to its unit or point as an ability windup does
                    cast_turns.extend(cast_turn(&cache, *owner, item_id, target));
                    item_windups.0.insert(*owner, super::super::cast_windup::ItemWindup { owner_pid: *owner_pid, slot: *slot,
                        item_id: item_id.clone(), target: target.clone(), origin, remaining: cast.point, total: cast.point,
                        interruptible: cast.interruptible, last_tick: cache.tick.0, anchored: false });
                    continue;
                }
            }
            let settlement_skill = match &ev { ScriptEvent::SkillCast {skill_id,..} => Some(skill_id.clone()), _ => None };
            // Where it was cast, for on_ability_executed (event_ability_attr::POINT).
            let executed_point = match &ev {
                ScriptEvent::SkillCast { target: SkillTarget::Point { x, y }, .. } => Some(Vec2::new(*x, *y)),
                ScriptEvent::SkillCast { target: SkillTarget::Entity(target), .. } => cache.pos.get(*target).map(|p| p.0),
                _ => None,
            };
            let expected_mana = cast_heroes.get(&invocation_entity).or_else(||cache.hero.get(invocation_entity))
                .and_then(|hero|hero.mana_pool.clone());
            let managed_cast = reservation.is_some();
            if formal_casts {
                if let ScriptEvent::SkillCast {caster,skill_id,target,vector_end}=&ev {
                    let Some((def,_))=registry.get_ability(skill_id) else {reject_cast!(cast_outcomes,ev,releasing,code::CAST_REJECTED);};
                    let Some(level)=cast_level.and_then(|rank|def.get_level_data(rank)) else {reject_cast!(cast_outcomes,ev,releasing,code::CAST_REJECTED);};
                    if !level.cast_time.is_finite() || !(0.0..=60.0).contains(&level.cast_time) {reject_cast!(cast_outcomes,ev,releasing,code::CAST_REJECTED);}
                    // A slot granted with cast_point = 0 (E578) casts with no windup.
                    if level.cast_time>0.0 && !super::super::ability_slots::instant(&cache.buffs,*caster,skill_id) {
                        if cache.buffs.is_silenced(*caster) {reject_cast!(cast_outcomes,ev,releasing,code::SILENCED);}
                        if !cache.entities.is_alive(*caster)
                            || cache.cprop.get(*caster).is_none_or(|p|p.hp<=Fixed64::ZERO) {reject_cast!(cast_outcomes,ev,releasing,code::HERO_INACTIVE);}
                        let Some(origin)=cache.pos.get(*caster).map(|p|p.0) else {reject_cast!(cast_outcomes,ev,releasing,code::CAST_REJECTED);};
                        // The target and range are judged once, when the windup begins: a released cast
                        // follows that judgment (a team replica's view of a moving target may differ
                        // from the authority's by then). A dead target already ended the windup.
                        // Only the authority judges it, and tells the caster's team what it refused
                        // (order_filter.rs): mid-tick a replica may hold its own hero a little off, and
                        // at the edge of the range it would judge the other way.
                        if !releasing {
                            if cache.filtered {
                                if filter_injections.refused.iter().any(|(who,what)|who==caster && what==skill_id) {reject_cast!(cast_outcomes,ev,releasing,code::CAST_REJECTED);}
                            } else if let Err(reason)=windup_target_allowed(&cache,def,level,target,origin) {
                                filtered_orders.push((*caster,None,skill_id.clone(),true));
                                reject_cast!(cast_outcomes,ev,releasing,reason);
                            }
                        }
                        if !releasing {
                            let base=Fixed64::from_raw((f64::from(level.cast_time)*1024.0).round().max(1.0) as i64);
                            let Some(duration)=crate::runtime::ability_runtime::UnitStats::from_refs(
                                &cache.buffs,cache.is_building.get(*caster).is_some()).checked_cast_time(base,*caster)
                                else {reject_cast!(cast_outcomes,ev,releasing,code::CAST_REJECTED);};
                            if !run_phase_start(&cache,registry,*caster,skill_id,target,cast_level.unwrap(),
                                streams.next(&cache,*caster,"phase start",skill_id),&mut event_outcomes) {
                                reject_cast!(cast_outcomes,ev,releasing,code::CAST_REJECTED);
                            }
                            cast_turns.extend(cast_turn(&cache,*caster,skill_id,target));
                            windups.start(*caster,super::super::cast_windup::Windup {
                                skill_id:skill_id.clone(),target:target.clone(),vector_end:*vector_end,origin,
                                remaining:duration,
                                rank:cast_level.unwrap(),interrupt_on_damage:level.cast_interrupt_on_damage,last_tick:cache.tick.0,anchored:false,
                            });
                            // A started windup is scheduled; a later interruption is not an admission result.
                            cast_outcomes.push((*caster,skill_id.clone(),None));
                            continue;
                        }
                    }
                }
            }
            // v3 on_phase_start of a cast without a windup (a windup ran it when it started).
            if !releasing {
                if let ScriptEvent::SkillCast {caster,skill_id,target,..}=&ev {
                    if let Some(level)=cast_level {
                        if !run_phase_start(&cache,registry,*caster,skill_id,target,level,
                            streams.next(&cache,*caster,"phase start",skill_id),&mut event_outcomes) {
                            reject_cast!(cast_outcomes,ev,releasing,code::CAST_REJECTED);
                        }
                    }
                }
            }
            let (hook, what) = event_random_key(&ev);
            let ordinal = streams.next(&cache, invocation_entity, hook, &what);
            let mut adapter = ParallelWorldAdapter::new_with_random_ordinal(&cache, invocation_entity, ordinal);
            if matches!(&ev, ScriptEvent::SkillCast { .. } | ScriptEvent::ItemCast { .. }) { adapter.mark_input_driven(invocation_entity); }
            if hook != "event" { adapter.set_label(&what); }
            let visual_checkpoint = visual_events.len();
            adapter.begin_mana_transaction(&cast_heroes);
            if is_cast && enforce_learned_ranks { adapter.capture_formal_cast_areas(); }
            if let Some((caster, next)) = &reservation {
                let previous=cast_heroes[caster].mana_pool.as_ref().expect("managed ledger").current();
                let pool=next.mana_pool.clone().expect("reserved pool");
                let ScriptEvent::SkillCast {skill_id,..}=&ev else {unreachable!()};
                adapter.stage_mana_spent(*caster,previous-pool.current(),skill_id.clone());
                adapter.stage_mana_pool(*caster,pool);
                if skill_id == super::cast_mana::FOREST_PULSE {
                    adapter.capped_caster = Some((*caster, super::cast_mana::CastManaReceipts::issue(world)));
                }
            }
            // Legacy heroes without a pool do not pay. Never reinterpret an
            // arbitrary extension error as this exemption.
            if let ScriptEvent::SkillCast {caster, skill_id, ..} = &ev {
                if reservation.is_none() && skill_id == super::cast_mana::FOREST_PULSE
                    && cache.hero.get(*caster).is_some_and(|hero| hero.mana_pool.is_none()) {
                    adapter.unmetered_forest = Some(*caster);
                }
            }
            let targeted = match &ev {
                ScriptEvent::SkillCast { caster, skill_id, target: SkillTarget::Entity(target), .. }
                    if registry.get_ability(skill_id).is_some_and(|(definition, _)|
                        matches!(definition.target_type, crate::ability_meta::TargetType::Unit | crate::ability_meta::TargetType::UnitOrPoint)) => Some((*caster, *target)),
                _ => None,
            };
            let turn = match &ev {
                ScriptEvent::SkillCast { caster, skill_id, target, .. } => cast_turn(&cache, *caster, skill_id, target),
                ScriptEvent::ItemCast { owner, item_id, target, .. } => cast_turn(&cache, *owner, item_id, target),
                _ => None,
            };
            adapter.set_cast_released(releasing && is_cast);
            adapter.set_vector_end(match &ev { ScriptEvent::SkillCast { vector_end, .. } => *vector_end, _ => None });
            drop(admit_lap);
            let lap = crate::runtime::span_probe::tally(match &ev { ScriptEvent::SkillCast { .. } => "ev.cast", ScriptEvent::Damage { .. } => "ev.damage", ScriptEvent::Spawn { .. } => "ev.spawn", ScriptEvent::Death { .. } => "ev.death", ScriptEvent::SkillRelearn { .. } => "ev.relearn", _ => "ev.rest" });
            dispatch_one(&mut adapter, registry, ev, cast_level, cooldown, rng_seed, &mut visual_events);
            drop(lap);
            if releasing {
                windups.result(invocation_entity,adapter.cast_succeeded());
                if !adapter.cast_succeeded() {windups.failed(trace_tick,invocation_entity);}
            }
            // SkillCast is provisional until the actual handler succeeds.
            // This gate applies to legacy casts too, not only managed Mana.
            // Keep earlier events in the batch; never publish a rejected cast.
            if is_cast && !adapter.cast_succeeded() {
                visual_events.truncate(visual_checkpoint);
            }
            if is_cast && adapter.cast_succeeded() {
                cast_turns.extend(turn);
                for visual in &mut visual_events[visual_checkpoint..] {
                    if visual.kind == ScriptVisualEventKind::SkillCast {
                        visual.ability_rank = cast_rank;
                        visual.caster_relocation = adapter.successful_caster_relocation(visual.primary)
                            .and_then(|point| cache.faction.get(visual.primary)
                                .and_then(|faction| u32::try_from(faction.team_id).ok())
                                .filter(|team| *team != 0)
                                .map(|team| (team, point.x.raw(), point.y.raw())));
                    }
                }
                if let Some(team) = cache.faction.get(invocation_entity)
                    .and_then(|faction| u32::try_from(faction.team_id).ok()).filter(|team| *team != 0) {
                    let skill_id = visual_events[visual_checkpoint..].iter()
                        .find(|event| event.kind == ScriptVisualEventKind::SkillCast).and_then(|event| event.skill_id.clone());
                    for &(point, radius, duration) in adapter.successful_cast_areas() {
                        let mut area = ScriptVisualEvent::new(ScriptVisualEventKind::SkillArea, invocation_entity, rng_seed);
                        area.skill_id = skill_id.clone(); area.ability_rank = cast_rank;
                        area.ability_area = Some((team, point.x.raw(), point.y.raw(), radius.raw(), duration.raw()));
                        visual_events.push(area);
                    }
                }
            }
            if let Some((caster, next_hero)) = reservation {
                if adapter.cast_succeeded() {
                    cast_heroes.insert(caster, next_hero);
                } else {
                    adapter.discard_cast();
                    visual_events.truncate(visual_checkpoint);
                }
            } else if adapter.hook_panicked()
                || ((is_cast || item_use.is_some()) && !adapter.cast_succeeded()) {
                adapter.discard_cast();
                visual_events.truncate(visual_checkpoint);
            }
            let _after_lap = crate::runtime::span_probe::tally("ev.after");
            commit_script_mana(&mut adapter,&cache,&mut cast_heroes);
            let cast_ok = adapter.cast_succeeded();
            if let Some(skill) = settlement_skill.as_ref().filter(|_| is_cast && cast_ok) {
                status_executed.push((invocation_entity, skill.clone(), executed_point));
            }
            let script_error = adapter.take_script_error();
            if trace_casts && is_cast {
                if let Some(skill_id) = &settlement_skill {
                    if cast_ok {
                        trace_rows.push(super::super::cast_trace::CastTraceRow { tick: trace_tick, caster: invocation_entity,
                            ability: skill_id.clone(), result: super::super::cast_trace::CastTraceResult::Accepted });
                    } else if let Some(error) = script_error {
                        script_errors.push((invocation_entity, skill_id.clone(), error));
                    }
                }
            }
            // A cast that refunded its cooldown started none (B16 獸靈同化 with its moon gone on the
            // authority): the authority commits its cooldown, as for a refused cast, so a replica
            // that saw the moon and started one drops it (E635).
            if is_cast && cast_ok && adapter.cooldown_refunded() && world.try_fetch::<crate::runtime::MobaMatch>().is_some() {
                if let Some(skill_id) = &settlement_skill { windups.failed_ability(trace_tick, invocation_entity, skill_id.clone()); }
            }
            if is_cast && !cast_ok {
                if let Some(skill_id) = &settlement_skill {
                    let rejection = adapter.cast_rejection().unwrap_or(code::CAST_REJECTED);
                    if releasing { refused_releases.push((invocation_entity, skill_id.clone(), rejection)); }
                    else { cast_outcomes.push((invocation_entity, skill_id.clone(), Some(rejection))); }
                }
            }
            // a used unit or point item leaves its user facing where it was used
            if item_use.is_some() && cast_ok { cast_turns.extend(turn); }
            let refund = crate::comp::ItemRefund { mana: adapter.mana_refunded(), cooldown: adapter.cooldown_refunded() };
            let mut produced = adapter.finish();
            if let Some((owner, owner_pid, slot, item_id, target, target_point)) = item_use {
                if cast_ok {
                    event_outcomes.push(crate::comp::Outcome::ScriptItemTransaction { owner, owner_pid, slot, item_id,
                        target, target_point, outcomes: produced, refund });
                } else { super::super::order_filter::ItemUses::ended(world, owner, &item_id); }
                continue;
            }
            let has_summons = produced.iter().any(|outcome|matches!(outcome,crate::comp::Outcome::SpawnSummoned {..}));
            let has_channel=produced.iter().any(|outcome|matches!(outcome,crate::comp::Outcome::ScriptRecoveryChannel {..}|crate::comp::Outcome::ScriptAbilityChannel {..}));
            let direct_status = direct_input.is_some() && is_cast && cast_ok && !releasing
                && !(managed_cast || has_summons || has_channel) && !produced.is_empty()
                && produced.iter().all(|row| matches!(row,
                    crate::comp::Outcome::AddBuff {..} | crate::comp::Outcome::Cue {..}
                    | crate::comp::Outcome::ScriptStartCooldown {..}));
            if let Some((seat,input,tick))=direct_input {
                let slots: Vec<_> = if direct_status {
                    produced.iter().enumerate().filter_map(|(slot,row)|
                        matches!(row,crate::comp::Outcome::AddBuff {..}).then(||slot.to_string())).collect()
                } else { Vec::new() };
                eprintln!("W14C|shape|{trace_tick}|{seat}|{input}|{tick}|{cast_ok}|{}|{}",
                    slots.len(),slots.join(";"));
            }
            if is_cast && cast_ok && (managed_cast || has_summons || has_channel) {
                let cues = visual_events.drain(visual_checkpoint..).map(|event|crate::runtime::native::comp::outcome::CastSettlementCue {
                    target:event.secondary,skill_id:event.skill_id,rank:event.ability_rank,tick:event.first_tick,
                    relocation:event.caster_relocation,area:event.ability_area,target_point:event.target_point,
                }).collect();
                // Pin the exact W reservation, even for repeated casts by the same owner.
                let elder = if settlement_skill.as_deref() == Some("a09_treant_summon") {
                    elder_handle(invocation_entity, &produced)
                } else { None };
                bound_casts.push((status_executed.len()-1, event_outcomes.len(), elder));
                event_outcomes.push(crate::comp::Outcome::ScriptCastTransaction {
                    before_effects: Vec::new(),
                    caster:invocation_entity,skill_id:settlement_skill.expect("cast skill"),rank:cast_rank,
                    faction:cache.faction.get(invocation_entity).cloned(),
                    player_owner:cache.player_owner.get(invocation_entity).map(|owner|owner.player_id),
                    expected_mana,outcomes:produced,cues,aggression_target:targeted.map(|(_,target)|target),
                });
            } else {
                if is_cast && cast_ok {if let Some(pair)=targeted {targeted_aggression.push(pair);}}
                if direct_status {
                    if let Some((seat,input,tick))=direct_input {
                        for (slot,row) in produced.iter_mut().enumerate() {
                            if let crate::comp::Outcome::AddBuff {buff_id,payload,..}=row {
                                use super::super::dispel::{PURGE_BUFF,PURGE_KEY};
                                if buff_id==PURGE_BUFF || payload.get(PURGE_KEY).is_some() {
                                    eprintln!("W14C|purge_slot|{trace_tick}|{seat}|{input}|{tick}|{slot}");
                                }
                                payload.attach_direct_input((seat,input,tick,slot));
                            }
                        }
                    }
                }
                event_outcomes.extend(produced);
            }
        }
        drop(cache);
        let _publish_lap = crate::runtime::span_probe::tally("ev.publish");
        if trace_casts {
            use super::super::cast_trace::{CastTraceResult as R, CastTraceRow};
            let judged = cast_outcomes.iter().map(|(caster, ability, rejection)| {
                let result = match rejection {
                    None => R::WindupStarted,
                    Some(code) => match script_errors.iter().find(|(c, a, _)| c == caster && a == ability) {
                        Some((_, _, error)) => R::ScriptError { code, error: error.clone() },
                        None => R::Rejected(code),
                    },
                };
                CastTraceRow { tick: trace_tick, caster: *caster, ability: ability.clone(), result }
            }).collect::<Vec<_>>();
            let released = refused_releases.iter().map(|&(caster, ref ability, code)| {
                let result = match script_errors.iter().find(|(c, a, _)| *c == caster && a == ability) {
                    Some((_, _, error)) => R::ScriptError { code, error: error.clone() },
                    None => R::Rejected(code),
                };
                CastTraceRow { tick: trace_tick, caster, ability: ability.clone(), result }
            }).collect::<Vec<_>>();
            super::super::cast_trace::record(world, trace_rows.into_iter().chain(judged).chain(released));
        }
        // E596: what the authority refused at admission (a v3 on_phase_start's cancel_cast) or
        // release, so the role bots hold it off instead of re-sending it every think.
        if world.try_fetch::<crate::runtime::MobaMatch>().is_some() {
            let refused: Vec<(Entity, String)> = cast_outcomes.iter().filter(|(_, _, rejection)| rejection.is_some())
                .map(|(caster, ability, _)| (*caster, ability.clone()))
                .chain(refused_releases.iter().map(|(caster, ability, _)| (*caster, ability.clone()))).collect();
            // Every refused or failed cast commits its cooldown, a cast without a windup too: the
            // casting team's replica that predicted it from its own view (B16 相移 with its moon
            // in reach there) drops what it started (E635; E628 did it for releases).
            for (caster, ability) in &refused { windups.failed_ability(trace_tick, *caster, ability.clone()); }
            // An instant cast has no windup its replica could drop (AbilityWindups::ended): it hears
            // the refusal, unless the same cast went ahead too this tick.
            let went = |caster: &Entity, ability: &String| status_executed.iter().any(|(who, what, _)| who == caster && what == ability)
                || cast_outcomes.iter().any(|(who, what, rejection)| rejection.is_none() && who == caster && what == ability);
            for (caster, ability, _) in cast_outcomes.iter().filter(|(caster, ability, rejection)| rejection.is_some() && !went(caster, ability)) {
                if world.read_storage::<crate::Hero>().get(*caster).is_some()
                    && !filtered_orders.iter().any(|(who, holder, what, refused)| *refused && holder.is_none() && who == caster && what == ability) {
                    filtered_orders.push((*caster, None, ability.clone(), true));
                }
            }
            if !refused.is_empty() { super::super::game_processor::FailedCasts::record(world, trace_tick, refused); }
        }
        if !cast_outcomes.is_empty() {
            let authoritative = world.try_fetch::<crate::runtime::MobaMatch>().is_some();
            if let Some(mut journal) = world.try_fetch_mut::<code::OwnerCommandOutcomes>() {
                for (caster, skill_id, rejection) in cast_outcomes.drain(..) {
                    match rejection {
                        // The replica cannot judge host-only or hidden-state failures;
                        // an admission shape problem is input-only and always reported.
                        Some(rejection) => journal.reject_cast_if(caster, &skill_id, rejection,
                            authoritative || code::owner_state_code(rejection)),
                        None => journal.settle_cast(caster, &skill_id),
                    }
                }
            }
        }
        for (attacker, victim) in targeted_aggression {
            crate::runtime::native::moba_match::record_moba_champion_aggression(world, attacker, victim, true);
        }
        publish_successful_cast_facts(world, &mut visual_events);
        super::super::order_filter::publish(world, &filtered_orders);
        if !cast_turns.is_empty() {
            let mut facings = world.write_storage::<crate::comp::Facing>();
            for (caster, angle) in cast_turns {
                if let Some(facing) = facings.get_mut(caster) { facing.0 = angle; }
            }
        }
        if !event_outcomes.is_empty() {
            let mut global = world.write_resource::<Vec<crate::comp::Outcome>>();
            for (_, index, _) in &mut bound_casts { *index += global.len(); }
            global.extend(event_outcomes);
        }
        if !visual_events.is_empty() {
            world
                .write_resource::<ScriptVisualEventQueue>()
                .extend(visual_events);
        }
    }
    // A cast refused when it released (out of range, its target gone) ended without its effect
    // too (E567): the authority commits its cooldown, so a replica that predicted it drops it (E628).
    if !refused_releases.is_empty() {
        let tick = world.try_fetch::<crate::runtime::Tick>().map_or(0, |tick| tick.0);
        for (caster, ability, _) in &refused_releases { windups.failed_ability(tick, *caster, ability.clone()); }
    }
    windups.end(&authority_ended.ended);
    item_windups.end(&authority_ended);
    // The tick's failed casts (.2) are read after this batch: they keep the resource too.
    if !windups.0.is_empty() || !windups.1.is_empty() || !windups.2.is_empty() {world.insert(windups);}
    if !item_windups.0.is_empty() {world.insert(item_windups);}
    let event_ns = event_t.elapsed().as_nanos();
    drop(event_lap);
    drop(event_span);

    // Dispatch on_tick for every tagged entity（塔主動行為）
    // 收集 (script_id, ns) — 不能在迴圈裡觸 adapter borrow 的 world，所以先攢著
    // 之後 drop(adapter) 再一次性 push 到 TickProfile。
    let mut on_tick_timings: Vec<(String, u128)> = Vec::with_capacity(tagged.len());
    let on_tick_compute_started = Instant::now();
    let tick_hooks = crate::runtime::span_probe::tally("sd.on_tick");
    let mut deferred_outcome_count = 0usize;
    let on_tick_span = tracing::trace_span!(
        "omoba_core::runtime::script_on_tick",
        perfetto = true,
        tagged_count = tagged.len(),
    )
    .entered();
    if SCRIPT_ON_TICK_PARALLEL {
        let owned_pool = world
            .try_fetch::<crate::runtime::OwnedEcsPool>()
            .map(|pool| std::sync::Arc::clone(&pool.0));
        let mut cache = ParallelAdapterCache::new(&*world, rng_seed);
        // A reply has exactly one consumer. Move instead of cloning it into a speculative call.
        let inbox: Vec<_> = tagged.iter().map(|(e, _)| (
            replies.remove(e).unwrap_or_default(), cancelled.remove(e).unwrap_or_default())).collect();
        let parallel = || tagged.par_iter().zip(inbox.into_par_iter()).enumerate().map(|(ordinal, ((ent,uid), rows))|
            dispatch_tick(&cache,registry,*ent,uid,dt,rng_seed,rows.0,rows.1,ordinal)).collect::<Vec<_>>();
        let mut results = match owned_pool.as_ref() {
            Some(pool) => pool.install(parallel),
            None => parallel(),
        };
        let spawns: Vec<_> = results.iter_mut().flatten().flat_map(|row| row.4.spawns.drain(..)).collect();
        if !spawns.is_empty() {
            let ids: Vec<_> = tagged.iter().map(|row| row.0).collect();
            let tick = cache.tick.0;
            if let Some(pool) = owned_pool {
                let pool = crate::runtime::OwnedEcsPool(pool);
                match super::parallel_world_adapter::spawn_batch::reserve(&mut cache, &pool, tick, &ids, spawns) {
                    Ok(batch) => {
                        if let Err(reason) = batch.publish_tagged(&mut results,
                            &mut world.write_resource::<super::parallel_world_adapter::spawn_batch::Published>(), |row| &mut row.2) {
                            log::warn!("tick summon cancelled: {}", reason);
                        }
                    }
                    Err(reason) => log::warn!("tick summon rejected: {}", reason),
                }
            } else { log::warn!("tick summon requires world pool"); }
        }
        drop(cache);
        let mut global_outcomes = world.write_resource::<Vec<crate::comp::Outcome>>();
        let mut tick_visuals = Vec::new();
        let mut requests = Vec::new();
        for result in results {
            if let Some((uid, ns, mut outcomes, visual, mut hook)) = result {
                deferred_outcome_count += outcomes.len();
                global_outcomes.append(&mut outcomes);
                on_tick_timings.push((uid, ns));
                if !hook.summoning && (hook.paid || (!hook.consumed && hook.requests.is_empty())) {
                    tick_visuals.push(visual);
                }
                requests.append(&mut hook.requests);
            }
        }
        if !requests.is_empty() {
            crate::runtime::decision_issue::issued(world, &requests);
            global_outcomes.push(crate::comp::Outcome::TickManaBatch { requests });
        }
        drop(global_outcomes);
        if !tick_visuals.is_empty() {
            let mut queue = world.write_resource::<ScriptVisualEventQueue>();
            for mut visual in tick_visuals {
                visual.accumulated_dt = dt;
                queue.push_tick(visual.primary, rng_seed, dt);
            }
        }
    }
    drop(tick_hooks);
    // G-2: host-owned channel pulses after every hook of this tick, serial and bounded.
    let lap = crate::runtime::span_probe::span("sd.channel");
    dispatch_channel_pulses(world, registry, rng_seed);
    drop(lap);
    // delayed_effect: due effects after the channel pulses, serial, same pulse rule.
    let lap = crate::runtime::span_probe::span("sd.delayed");
    dispatch_delayed_effects(world, registry, rng_seed);
    drop(lap);
    // scheduled_effect: due schedules after the delayed effects, serial, same pulse rule.
    let lap = crate::runtime::span_probe::span("sd.scheduled");
    dispatch_scheduled_effects(world, registry, rng_seed);
    drop(lap);
    // status_event: holder combat events, then statuses that ended, serial, same pulse rule.
    let lap = crate::runtime::span_probe::tally("sd.vitals");
    crate::runtime::vitals_guard::VitalsGuard::effects(world, world.try_fetch::<crate::runtime::Tick>().map_or(0, |tick| tick.0),
        status_executed.iter().map(|(entity, id, _)| (*entity, id.as_str())));
    drop(lap);
    let lap = crate::runtime::span_probe::span("sd.status");
    dispatch_status_events(world, registry, rng_seed, &status_combat, &status_executed, settled, &bound_casts);
    drop(lap);
    // item_equip: each item copy gained or lost reaches its item script, same pulse rule.
    let lap = crate::runtime::span_probe::tally("sd.equips_respawns");
    dispatch_item_equips(world, registry, rng_seed);
    // A new hero life after its equips and learn hooks ran: its UnitScript on_respawn next
    // dispatch, with its statuses' RESPAWN (status_event::Respawns).
    let armed = super::super::status_event::arm_respawns(world);
    if !armed.is_empty() {
        let mut queue = world.write_resource::<ScriptEventQueue>();
        for e in armed { queue.push(ScriptEvent::Respawn { e }); }
    }
    drop(lap);
    // aura: once in every aura::PERIOD, each emitter hears its receivers, same pulse rule.
    let lap = crate::runtime::span_probe::span("sd.auras");
    dispatch_auras(world, registry, rng_seed);
    drop(lap);
    let on_tick_compute_ns = on_tick_compute_started.elapsed().as_nanos();
    drop(on_tick_span);

    {
        let _lap = crate::runtime::span_probe::tally("sd.profile");
        use crate::comp::TickProfile;
        let mut profile = world.write_resource::<TickProfile>();
        if event_count > 0 {
            // queued events 的耗時拆出來（events 內部又會分 Spawn/Damage/...，這裡只收總和）
            for _ in 0..event_count {
                profile.record_script_event(event_ns / event_count as u128);
            }
        }
        for (id, ns) in on_tick_timings {
            profile.record_script(&id, ns);
        }
        profile.record_script_compute_batch(
            tagged.len(),
            on_tick_compute_ns,
            deferred_outcome_count,
        );
    }
    drop(dispatch_span);
}

fn commit_script_mana(adapter:&mut ParallelWorldAdapter<'_>,cache:&ParallelAdapterCache<'_>,
    ledger:&mut HashMap<Entity,crate::comp::Hero>) {
    for (entity,pool) in adapter.commit_mana_transaction() {
        let hero=ledger.entry(entity).or_insert_with(||cache.hero.get(entity).expect("managed hero").clone());
        hero.mana_pool=Some(pool);
    }
}

fn dispatch_tick(cache:&ParallelAdapterCache<'_>,registry:&ScriptRegistry,entity:Entity,uid:&str,
    dt:Fixed64,tick:u64,replies:Vec<super::tick_mana::Reply>,
    cancellations:Vec<crate::runtime::decision_issue::CancelSlot>,ordinal:usize)
    -> Option<(String,u128,Vec<crate::comp::Outcome>,ScriptVisualEvent,super::tick_mana::Hook)> {
    let script=registry.get(uid)?;
    let handle=ParallelWorldAdapter::entity_to_handle(entity);
    let start=Instant::now();
    let mut adapter=ParallelWorldAdapter::new_with_random_ordinal(cache,entity,RandomStreams::of(cache,entity,"tick",uid,0));
    adapter.allocation_allowed=false;
    adapter.tick_mana = Some(super::tick_mana::Hook {
        source: entity, requests: Vec::new(), replies, cancellations, cancellation_used:0, ordinal, paid: false, grant: None, consumed: false, summoning: false, spawns: Vec::new()
    });
    let mut cooldown_adapter=ParallelTowerCooldownAccess::new(cache);
    let mut world_dyn=world_dyn_of(&mut adapter);
    let mut cooldown_dyn=cooldown_dyn_of(&mut cooldown_adapter);
    let result=catch_unwind(AssertUnwindSafe(||script.on_tower_tick(handle,dt,&mut cooldown_dyn,&mut world_dyn)));
    drop(cooldown_dyn);drop(world_dyn);
    if result.is_err() {
        log::error!("[scripting] panic in on_tower_tick of {}",uid);
        adapter.discard_cast();
        return None;
    }
    let hook = adapter.tick_mana.take().expect("tick hook");
    if adapter.allocation_requested {
        // A synchronous handle cannot be predicted or replaced by an invalid placeholder.
        // Only explicit deferred summons can run in the parallel tick lane.
        adapter.discard_cast();
        log::error!("unsupported synchronous spawn in on_tower_tick of {}", uid);
        return None;
    }
    let mut outcomes=adapter.finish();outcomes.extend(cooldown_adapter.finish());
    if hook.summoning && (!outcomes.is_empty() || !hook.requests.is_empty()) {
        log::error!("mixed effects in a dedicated tick spawn continuation");
        return None;
    }
    Some((uid.into(),start.elapsed().as_nanos(),outcomes,
        ScriptVisualEvent::new(ScriptVisualEventKind::Tick,entity,tick),hook))
}

/// Hero lives already considered by [`bind_hero_unit_scripts`].
#[derive(Default)]
pub struct HeroUnitScriptBindings(std::collections::BTreeSet<Entity>);

/// A hero whose content id has a registered `UnitScript` gets that script's
/// tag, so `on_skill_cast`, `on_damage_taken` and the other unit hooks reach
/// heroes the same way they reach towers and summons. Each life is considered
/// exactly once: an explicit detach afterwards is respected, a new life binds
/// again, and heroes without a script are untouched. Bounded by the hero count.
pub(crate) fn bind_hero_unit_scripts(world: &mut World, registry: &ScriptRegistry) {
    if registry.is_empty() {
        return;
    }
    let mut seen = world.remove::<HeroUnitScriptBindings>().unwrap_or_default();
    let pending: Vec<(Entity, Option<String>)> = {
        let entities = world.entities();
        seen.0.retain(|entity| entities.is_alive(*entity));
        let heroes = world.read_storage::<crate::comp::Hero>();
        let units = world.read_storage::<crate::comp::Unit>();
        let tags = world.read_storage::<ScriptUnitTag>();
        (&entities, &heroes, &units)
            .join()
            .filter(|(entity, _, _)| !seen.0.contains(entity))
            .map(|(entity, _, unit)| (entity, (tags.get(entity).is_none() && registry.get(&unit.id).is_some()).then(|| unit.id.clone())))
            .collect()
    };
    {
        let mut tags = world.write_storage::<ScriptUnitTag>();
        for (entity, unit_id) in pending {
            seen.0.insert(entity);
            if let Some(unit_id) = unit_id {
                let _ = tags.insert(entity, ScriptUnitTag { unit_id });
            }
        }
    }
    world.insert(seen);
}

/// One `on_equip` / `on_unequip` per item copy a unit gained or lost (omoba-core `item_equip`),
/// in the ledger's canonical order. Like a channel pulse, only effects are kept.
fn dispatch_item_equips(world: &mut World, registry: &ScriptRegistry, rng_seed: u64) {
    let changes = super::super::item_equip::changes(world);
    if changes.is_empty() {
        return;
    }
    let cache = ParallelAdapterCache::new(&*world, rng_seed);
    let mut accepted = Vec::new();
    let mut streams = RandomStreams::default();
    for change in changes {
        let Some((_, script)) = super::super::game_processor::item_script_id(&change.item_id)
            .and_then(|script| registry.get_ability(script)) else { continue };
        let handle = ParallelWorldAdapter::entity_to_handle(change.owner);
        let mut adapter = ParallelWorldAdapter::new_with_random_ordinal(&cache, change.owner, streams.next(&cache, change.owner, if change.equipped { "equip" } else { "unequip" }, &change.item_id));
        let mut world_dyn = world_dyn_of(&mut adapter);
        let result = catch_unwind(AssertUnwindSafe(|| if change.equipped { script.on_equip(handle, &mut world_dyn) }
            else { script.on_unequip(handle, &mut world_dyn) }));
        drop(world_dyn);
        if result.is_err() {
            log::error!("[scripting] panic in AbilityScript::on_(un)equip of {}", change.item_id);
            adapter.discard_cast();
            continue;
        }
        let outcomes = adapter.finish();
        if let Some(outcomes) = effect_batch(&cache, outcomes) {
            accepted.extend(outcomes);
        } else {
            log::warn!("[scripting] (un)equip of '{}' tried to charge; dropped", change.item_id);
        }
    }
    drop(cache);
    if !accepted.is_empty() {
        world.write_resource::<Vec<crate::comp::Outcome>>().extend(accepted);
    }
}

/// One `on_aura` per live emitter when the aura clock comes due (omoba-core `aura`), in canonical
/// order. Like a channel pulse, a hook that tries to charge, cast or spawn has its pulse dropped.
/// Runs a hook for each of `rows` and gives what they do, in their order. Side by side on the
/// world's own pool, as `on_tick` hooks run: each reads the same world and only says what it does.
/// One that asked for a new unit runs again, in its turn: units are numbered in the rows' order.
fn run_hooks<T: Sync>(world: &World, rows: &[T], run: impl Fn(&T, bool) -> (Option<Vec<crate::comp::Outcome>>, bool) + Sync)
    -> Vec<Option<Vec<crate::comp::Outcome>>> {
    let pool = world.try_fetch::<crate::runtime::OwnedEcsPool>().map(|pool| std::sync::Arc::clone(&pool.0)).filter(|_| rows.len() > 1);
    let Some(pool) = pool else { return rows.iter().map(|row| run(row, true).0).collect() };
    let first: Vec<_> = pool.install(|| rows.par_iter().with_max_len(1).map(|row| run(row, false)).collect());
    first.into_iter().zip(rows).map(|((outcomes, again), row)| if again { run(row, true).0 } else { outcomes }).collect()
}

/// The receivers of an aura one call tells.
const AURA_PART: usize = 128;

fn dispatch_auras(world: &mut World, registry: &ScriptRegistry, rng_seed: u64) {
    let lap = crate::runtime::span_probe::span("au.due");
    let holders = super::super::aura::holders(world);
    if holders.is_empty() { return; }
    let holders: Vec<_> = { let cache = ParallelAdapterCache::new(&*world, rng_seed); holders.into_iter().map(|holder| (holder, cache.own_shared_id(holder))).collect() };
    let due = super::super::aura::due(world, &holders);
    drop(lap);
    if due.is_empty() {
        return;
    }
    let cache = ParallelAdapterCache::new(&*world, rng_seed);
    let mut accepted = Vec::new();
    let mut streams = RandomStreams::default();
    let due: Vec<_> = due.into_iter().filter_map(|pulse| registry.get_ability(&pulse.spec.ability).map(|(_, script)| {
        let ordinal = streams.next(&cache, pulse.holder, "aura", &pulse.spec.aura);
        (pulse, script, ordinal)
    })).collect();
    let run = |(pulse, script, ordinal): &(super::super::aura::Pulse, &omb_script_abi::ability::AbilityScript_TO<'static, abi_stable::std_types::RBox<()>>, u64), receivers: &[Entity], drawn: u32, allocation_allowed: bool| {
        let _lap = crate::runtime::span_probe::tally("au.script");
        let handle = ParallelWorldAdapter::entity_to_handle(pulse.holder);
        let receivers: abi_stable::std_types::RVec<EntityHandle> =
            receivers.iter().map(|e| ParallelWorldAdapter::entity_to_handle(*e)).collect();
        let mut adapter = ParallelWorldAdapter::new_with_random_ordinal(&cache, pulse.holder, *ordinal);
        adapter.allocation_allowed = allocation_allowed;
        adapter.draw_after(drawn);
        adapter.set_label(&pulse.spec.ability);
        let mut world_dyn = world_dyn_of(&mut adapter);
        let result = catch_unwind(AssertUnwindSafe(|| script.on_aura(handle, RStr::from_str(&pulse.spec.aura), pulse.spec.level,
            receivers, &mut world_dyn)));
        drop(world_dyn);
        if result.is_err() {
            log::error!("[scripting] panic in AbilityScript::on_aura of {}", pulse.spec.ability);
            adapter.discard_cast();
            return (None, 0);
        }
        // Units are numbered in the rows' order: one that asks for a new unit is told again, whole.
        let asked = adapter.allocation_requested && !allocation_allowed;
        let drew = adapter.drawn() - drawn;
        ((!asked).then(|| adapter.finish()), drew)
    };
    // A crowd is told in parts, side by side. Parts that only give statuses are what the whole crowd at
    // once would have been, each taking its random numbers after those of the parts before it; any
    // other is told again, whole.
    let parts: Vec<(usize, &[Entity])> = due.iter().enumerate()
        .flat_map(|(at, (pulse, ..))| pulse.receivers.chunks(AURA_PART).map(move |part| (at, part))).collect();
    let mut results: Vec<Option<Option<Vec<crate::comp::Outcome>>>> = vec![Some(Some(Vec::new())); due.len()];
    let pool = world.try_fetch::<crate::runtime::OwnedEcsPool>().map(|pool| std::sync::Arc::clone(&pool.0));
    let tell = |rows: &[(usize, u32)]| {
        let tell = |(part, drawn): &(usize, u32)| { let (at, receivers) = parts[*part]; run(&due[at], receivers, *drawn, false) };
        match pool.as_ref().filter(|_| rows.len() > 1) {
            Some(pool) => pool.install(|| rows.par_iter().with_max_len(1).map(tell).collect::<Vec<_>>()),
            None => rows.iter().map(tell).collect(),
        }
    };
    let mut told = tell(&(0..parts.len()).map(|part| (part, 0)).collect::<Vec<_>>());
    let mut luck: Vec<(usize, u32)> = Vec::new();
    let mut drawn = (usize::MAX, 0);
    for (part, ((at, _), (_, drew))) in parts.iter().zip(&told).enumerate() {
        if drawn.0 != *at { drawn = (*at, 0); }
        if *drew > 0 && drawn.1 > 0 { luck.push((part, drawn.1)); }
        drawn.1 += *drew;
    }
    for ((part, _), (outcomes, drew)) in luck.iter().zip(tell(&luck)) {
        // It took another count of them this time: the next part's place was wrong.
        told[*part].0 = outcomes.filter(|_| drew == told[*part].1);
    }
    for ((at, _), (outcomes, _)) in parts.iter().zip(told) {
        let whole = due[*at].0.receivers.len() <= AURA_PART;
        match (&mut results[*at], outcomes) {
            (Some(Some(all)), Some(outcomes)) if whole || outcomes.iter().all(|outcome| matches!(outcome, crate::comp::Outcome::AddBuff {..})) => {
                if all.is_empty() { *all = outcomes; } else { all.extend(outcomes); }
            }
            (result, _) => *result = None,
        }
    }
    for (row, outcomes) in due.iter().zip(results) {
        let pulse = &row.0;
        let Some(outcomes) = outcomes.unwrap_or_else(|| run(row, &pulse.receivers, 0, true).0) else { continue };
        if let Some(outcomes) = effect_batch(&cache, outcomes) {
            if accepted.is_empty() { accepted = outcomes; } else { accepted.extend(outcomes); }
        } else {
            log::warn!("[scripting] aura '{}' of '{}' tried to charge; dropped", pulse.spec.aura, pulse.spec.ability);
        }
    }
    drop(cache);
    if !accepted.is_empty() {
        world.write_resource::<Vec<crate::comp::Outcome>>().extend(accepted);
    }
}

/// One `on_channel_pulse` per due pulse, in channel order. A pulse may only
/// apply effects: a hook that tries to charge, start a channel or spawn has
/// its whole pulse dropped, so a pulse never costs anything twice.
fn dispatch_channel_pulses(world: &mut World, registry: &ScriptRegistry, rng_seed: u64) {
    // Channels started since the last dispatch hear on_channel_start before any pulse.
    let starts = super::super::ability_channel::take_starts(world);
    let due = super::super::ability_channel::advance(world);
    // Channels that ended this tick (after their last pulse) or since the last dispatch.
    let ends = super::super::ability_channel::take_ends(world);
    if starts.is_empty() && due.is_empty() && ends.is_empty() {
        return;
    }
    let cache = ParallelAdapterCache::new(&*world, rng_seed);
    let mut accepted = Vec::new();
    let mut streams = RandomStreams::default();
    // v3 on_cast of a channel: before its pulses, same pulse rule.
    for start in starts {
        let Some((_, script)) = registry.get_ability(&start.skill_id) else { continue };
        let handle = ParallelWorldAdapter::entity_to_handle(start.caster);
        let mut adapter = ParallelWorldAdapter::new_with_random_ordinal(&cache, start.caster, streams.next(&cache, start.caster, "channel start", &start.skill_id));
        let mut world_dyn = world_dyn_of(&mut adapter);
        let result = catch_unwind(AssertUnwindSafe(|| script.on_channel_start(handle, start.target.clone(), start.end, &mut world_dyn)));
        drop(world_dyn);
        if result.is_err() {
            log::error!("[scripting] panic in AbilityScript::on_channel_start of {}", start.skill_id);
            adapter.discard_cast();
            continue;
        }
        let outcomes = adapter.finish();
        if let Some(outcomes) = effect_batch(&cache, outcomes) {
            accepted.extend(outcomes);
        } else {
            log::warn!("[scripting] channel start of '{}' tried to charge; dropped", start.skill_id);
        }
    }
    for pulse in due {
        let Some((_, script)) = registry.get_ability(&pulse.skill_id) else { continue };
        let handle = ParallelWorldAdapter::entity_to_handle(pulse.caster);
        let mut adapter = ParallelWorldAdapter::new_with_random_ordinal(&cache, pulse.caster, streams.next(&cache, pulse.caster, "channel pulse", &pulse.skill_id));
        let mut world_dyn = world_dyn_of(&mut adapter);
        let result = catch_unwind(AssertUnwindSafe(|| {
            script.on_channel_pulse(handle, pulse.target.clone(), pulse.pulse, &mut world_dyn)
        }));
        drop(world_dyn);
        if result.is_err() {
            log::error!("[scripting] panic in AbilityScript::on_channel_pulse of {}", pulse.skill_id);
            adapter.discard_cast();
            continue;
        }
        let outcomes = adapter.finish();
        if let Some(outcomes) = effect_batch(&cache, outcomes) {
            accepted.extend(outcomes);
        } else {
            log::warn!("[scripting] channel pulse {} of '{}' tried to charge; dropped", pulse.pulse.index, pulse.skill_id);
        }
    }
    // v3 on_channel_end: after every pulse, same pulse rule.
    for end in ends {
        let Some((_, script)) = registry.get_ability(&end.skill_id) else { continue };
        let handle = ParallelWorldAdapter::entity_to_handle(end.caster);
        let mut adapter = ParallelWorldAdapter::new_with_random_ordinal(&cache, end.caster, streams.next(&cache, end.caster, "channel end", &end.skill_id));
        let mut world_dyn = world_dyn_of(&mut adapter);
        let result = catch_unwind(AssertUnwindSafe(|| {
            script.on_channel_end(handle, end.target.clone(), end.end, end.interrupted, &mut world_dyn)
        }));
        drop(world_dyn);
        if result.is_err() {
            log::error!("[scripting] panic in AbilityScript::on_channel_end of {}", end.skill_id);
            adapter.discard_cast();
            continue;
        }
        // v3 remove_on channel_end (佐佐木小次郎's 燕巢: invulnerable only while he channels).
        let ended = super::super::dispel::registry().ended_by(&cache.buffs, end.caster, super::super::dispel::Act::ChannelEnd).into_iter()
            .map(|buff_id| crate::Outcome::ScriptRemoveBuff { target: end.caster, buff_id }).collect();
        adapter.insert_outcomes(adapter.outcome_count(), ended);
        let outcomes = adapter.finish();
        if let Some(outcomes) = effect_batch(&cache, outcomes) {
            accepted.extend(outcomes);
        } else {
            log::warn!("[scripting] channel end of '{}' tried to charge; dropped", end.skill_id);
        }
    }
    drop(cache);
    if !accepted.is_empty() {
        world.write_resource::<Vec<crate::comp::Outcome>>().extend(accepted);
    }
}

/// v3 `on_phase_start` of an admitted cast (see `AbilityScript::on_phase_start`): false cancels
/// it. The hook's effects go to `outcomes` under the pulse rule (no charge, cast or spawn).
fn run_phase_start(cache: &ParallelAdapterCache<'_>, registry: &ScriptRegistry, caster: Entity, skill_id: &str,
    target: &SkillTarget, level: u8, ordinal: u64, outcomes: &mut Vec<crate::comp::Outcome>) -> bool {
    let Some((_, script)) = registry.get_ability(skill_id) else { return true };
    let handle = ParallelWorldAdapter::entity_to_handle(caster);
    let target = match target {
        SkillTarget::Entity(e) => Target::Entity(ParallelWorldAdapter::entity_to_handle(*e)),
        SkillTarget::Point { x, y } => Target::Point(Vec2 { x: *x, y: *y }),
        SkillTarget::None => Target::None,
    };
    let mut adapter = ParallelWorldAdapter::new_with_random_ordinal(cache, caster, ordinal);
    adapter.mark_input_driven(caster);
    let mut world_dyn = world_dyn_of(&mut adapter);
    let result = catch_unwind(AssertUnwindSafe(|| script.on_phase_start(handle, target, level, &mut world_dyn)));
    drop(world_dyn);
    let Ok(proceed) = result else {
        log::error!("[scripting] panic in AbilityScript::on_phase_start of {}", skill_id);
        adapter.discard_cast();
        return false;
    };
    let produced = adapter.finish();
    if produced.iter().all(super::super::ability_channel::pulse_outcome_allowed) {
        outcomes.extend(produced);
    } else {
        log::warn!("[scripting] phase start of '{}' tried to charge or spawn; dropped", skill_id);
    }
    proceed
}

/// One `on_delayed_effect` per due delayed effect (omoba-core `delayed_effect`),
/// in the canonical expiry order. Like a channel pulse, a hook that tries to
/// charge, cast or spawn has its whole effect dropped. A caster that is no
/// longer alive resolves nothing.
fn dispatch_delayed_effects(world: &mut World, registry: &ScriptRegistry, rng_seed: u64) {
    let due = std::mem::take(&mut world.write_resource::<super::super::delayed_effect::DueDelayedEffects>().0);
    if due.is_empty() {
        return;
    }
    let cache = ParallelAdapterCache::new(&*world, rng_seed);
    let mut accepted = Vec::new();
    let mut streams = RandomStreams::default();
    for (caster, spec) in due {
        if !cache.entities.is_alive(caster) || cache.cprop.get(caster).is_none_or(|p| p.hp <= Fixed64::ZERO) {
            continue;
        }
        let Some((_, script)) = registry.get_ability(&spec.ability) else { continue };
        let handle = ParallelWorldAdapter::entity_to_handle(caster);
        let mut adapter = ParallelWorldAdapter::new_with_random_ordinal(&cache, caster, streams.next(&cache, caster, "delayed", &spec.ability));
        let mut world_dyn = world_dyn_of(&mut adapter);
        let result = catch_unwind(AssertUnwindSafe(|| script.on_delayed_effect(handle, spec.pulse(), &mut world_dyn)));
        drop(world_dyn);
        if result.is_err() {
            log::error!("[scripting] panic in AbilityScript::on_delayed_effect of {}", spec.ability);
            adapter.discard_cast();
            continue;
        }
        let outcomes = adapter.finish();
        if let Some(outcomes) = effect_batch(&cache, outcomes) {
            if super::super::game_processor::w16_async(world) {
                super::super::game_processor::w16_proposals(world,caster,&spec.ability,Some(&spec.buff_id()),&outcomes);
            }
            accepted.extend(outcomes);
        } else {
            log::warn!("[scripting] delayed effect {} of '{}' tried to charge; dropped", spec.index, spec.ability);
        }
    }
    drop(cache);
    if !accepted.is_empty() {
        world.write_resource::<Vec<crate::comp::Outcome>>().extend(accepted);
    }
}

/// One `on_scheduled` per due schedule (omoba-core `scheduled_effect`), in (owner, buff id)
/// order. The row is removed before its hook runs, so it resolves once even if the hook
/// reschedules the same step. Paused worlds resolve nothing; a dead owner has no rows left.
/// A schedule's random stream comes from its own row (ability, instance, step), not from its place
/// among this tick's due rows: a team replica holds only its own team's rows (owner_script_rows),
/// so a positional ordinal would draw another instance for the same reschedule. In a band of its own.
fn scheduled_random_ordinal(spec: &super::super::scheduled_effect::Spec) -> u64 {
    let fnv = |hash: u64, bytes: &[u8]| bytes.iter().fold(hash, |hash, byte| (hash ^ u64::from(*byte)).wrapping_mul(0x0000_0100_0000_01b3));
    let hash = fnv(fnv(fnv(0xcbf2_9ce4_8422_2325, spec.ability.as_bytes()), &spec.instance.to_le_bytes()), &spec.step.to_le_bytes());
    (1 << 40) + (hash & 0xffff_ffff)
}

fn dispatch_scheduled_effects(world: &mut World, registry: &ScriptRegistry, rng_seed: u64) {
    if world.read_resource::<crate::comp::GamePause>().is_paused { return; }
    let dt = world.read_resource::<crate::comp::DeltaTime>().0;
    let due = super::super::scheduled_effect::due(&world.read_resource::<crate::runtime::BuffStore>(), dt);
    if due.is_empty() {
        return;
    }
    {
        let mut buffs = world.write_resource::<crate::runtime::BuffStore>();
        for (owner, id, _) in &due { buffs.remove(*owner, id); }
    }
    let cache = ParallelAdapterCache::new(&*world, rng_seed);
    let mut accepted = Vec::new();
    let due: Vec<_> = due.into_iter().filter(|(owner, ..)| cache.entities.is_alive(*owner) && cache.cprop.get(*owner).is_some_and(|p| p.hp > Fixed64::ZERO))
        .filter_map(|(owner, _, spec)| registry.get_ability(&spec.ability).map(|(_, script)| (owner, spec, script))).collect();
    let results = run_hooks(world, &due, |(owner, spec, script), allocation_allowed| {
        let _lap = crate::runtime::span_probe::tally("sc.script");
        let owner = *owner;
        let handle = ParallelWorldAdapter::entity_to_handle(owner);
        let mut adapter = ParallelWorldAdapter::new_with_random_ordinal(&cache, owner, scheduled_random_ordinal(spec));
        adapter.allocation_allowed = allocation_allowed;
        adapter.hold_statuses_through_expiry();
        // an item cast's row runs as that item instance (scheduled_effect::Spec::item_slot)
        adapter.set_event_item_slot(spec.item_slot.map(u32::from));
        adapter.set_label(&spec.ability);
        let mut world_dyn = world_dyn_of(&mut adapter);
        let args: abi_stable::std_types::RVec<_> = spec.args.iter().copied().collect();
        let result = catch_unwind(AssertUnwindSafe(|| script.on_scheduled(handle, spec.scheduled(), args, &mut world_dyn)));
        drop(world_dyn);
        if result.is_err() {
            log::error!("[scripting] panic in AbilityScript::on_scheduled of {}", spec.ability);
            adapter.discard_cast();
            return (None, false);
        }
        let again = adapter.allocation_requested && !allocation_allowed;
        (Some(adapter.finish()), again)
    });
    for ((owner, spec, _), outcomes) in due.iter().zip(results) {
        let Some(outcomes) = outcomes else { continue };
        if let Some(outcomes) = effect_batch(&cache, outcomes) {
            if super::super::game_processor::w16_async(world) {
                super::super::game_processor::w16_proposals(world,*owner,&spec.ability,Some(&spec.buff_id()),&outcomes);
            }
            accepted.extend(outcomes);
        } else {
            log::warn!("[scripting] schedule {} of '{}' tried to charge; dropped", spec.step, spec.ability);
        }
    }
    drop(cache);
    if !accepted.is_empty() {
        world.write_resource::<Vec<crate::comp::Outcome>>().extend(accepted);
    }
}

/// The ability an ABILITY_EXECUTED status event is for: its cast point at the rank `caster`
/// holds (0 for an item or an unknown ability), its kind and tags (an item's from its generated
/// script's definition: a toggle item toggles) and where it was cast (`point`, else the caster's
/// position).
fn executed_ability(cache: &ParallelAdapterCache<'_>, registry: &ScriptRegistry, caster: &Entity, id: &str, point: Option<Vec2>)
    -> super::parallel_world_adapter::EventAbility {
    let item = id.strip_prefix(super::event::ITEM_SKILL_PREFIX);
    let def = item.is_none().then(|| registry.get_ability(id)).flatten().map(|(def, _)| def);
    let item_def = item.and_then(super::super::game_processor::item_script_id).and_then(|script| registry.get_ability(script)).map(|(def, _)| def);
    let kind = def.or(item_def).map(|def| def.ability_type.clone());
    let rank = cache.hero.get(*caster).map_or(0, |hero| hero.get_ability_level(id).clamp(0, i32::from(u8::MAX)) as u8);
    let level = def.and_then(|def| def.get_level_data(rank.max(1)));
    let fixed = |value: f32| Some(value).filter(|value| value.is_finite() && *value >= 0.0 && *value <= 1_000_000.0)
        .map_or(Fixed64::ZERO, |value| Fixed64::from_raw((f64::from(value) * 1024.0).round() as i64));
    let cast_point = level.map_or(Fixed64::ZERO, |level| fixed(level.cast_time));
    let cast_range = level.map_or(Fixed64::ZERO, |level| fixed(level.range));
    let mana_cost = level.or_else(|| item_def.and_then(|def| def.get_level_data(1))).map_or(Fixed64::ZERO, |level| fixed(level.mana_cost));
    let toggle = kind == Some(AbilityType::Toggle);
    let no_cast_trigger = item.is_none() && omoba_template_ids::ability_by_name(id).and_then(omoba_template_ids::ability_const)
        .is_some_and(|c| c.no_cast_trigger);
    let point = point.or_else(|| cache.pos.get(*caster).map(|p| p.0)).unwrap_or(Vec2::ZERO);
    super::parallel_world_adapter::EventAbility { id: id.to_owned(), cast_point, toggle, item: item.is_some(),
        ultimate: kind == Some(AbilityType::Ultimate), passive: kind == Some(AbilityType::Passive), no_cast_trigger, point, cast_range, mana_cost }
}

/// Random ordinals of order filter hooks: their own band, from the ability and the row (never the
/// order's place in the queue, which differs between the authority and a team replica).
const ORDER_FILTER_ORDINAL: u64 = 1 << 42;

/// `holder`'s order filters (status_event ORDER_FILTER) hear `caster`'s order to use `ability` on
/// it, in row order; whether one refused it (ext CANCEL_ORDER), `None` when none heard it. What
/// they did is kept either way, like any status event's effects. `caster` is `None` on a holder's team replica that does not
/// see the caster (its event names no unit, its ability reads rank 1).
fn run_order_filter(cache: &ParallelAdapterCache<'_>, registry: &ScriptRegistry, caster: Option<Entity>, holder: Entity, ability: &str,
    outcomes: &mut Vec<crate::comp::Outcome>) -> Option<bool> {
    use super::super::status_event as se;
    let mut rows: Vec<(String, se::Spec)> = cache.buffs.iter_for(holder)
        .filter_map(|(id, entry)| se::Spec::from_payload(&entry.payload).filter(|spec| spec.listens(se::ORDER_FILTER)).map(|spec| (id.to_owned(), spec)))
        .collect();
    if rows.is_empty() { return None; }
    rows.sort_by(|a, b| a.0.cmp(&b.0));
    let base = ability.bytes().fold(0xcbf2_9ce4_8422_2325_u64, |hash, byte| (hash ^ u64::from(byte)).wrapping_mul(0x0000_0100_0000_01b3)) & 0xff_ffff;
    let order = executed_ability(cache, registry, &caster.unwrap_or(holder), ability, cache.pos.get(holder).map(|p| p.0));
    let other = caster.map_or(EntityHandle::INVALID, ParallelWorldAdapter::entity_to_handle);
    let (mut heard, mut refused) = (false, false);
    for (index, (row, spec)) in rows.into_iter().enumerate() {
        let Some((_, script)) = registry.get_ability(&spec.ability) else { continue };
        heard = true;
        let event = spec.event(&row, se::ORDER_FILTER, other, Fixed64::ZERO, 1);
        let mut adapter = ParallelWorldAdapter::new_with_random_ordinal(cache, holder, ORDER_FILTER_ORDINAL + base * 64 + index as u64);
        adapter.event_ability = Some(order.clone());
        adapter.relative_mana = true;
        adapter.mark_order_filter();
        let mut world_dyn = world_dyn_of(&mut adapter);
        let result = catch_unwind(AssertUnwindSafe(|| script.on_status_event(ParallelWorldAdapter::entity_to_handle(holder),
            RStr::from_str(&spec.status), event, &mut world_dyn)));
        drop(world_dyn);
        if result.is_err() {
            log::error!("[scripting] panic in the order filter of {}", spec.ability);
            adapter.discard_cast();
            continue;
        }
        refused |= adapter.order_refused();
        if let Some(batch) = effect_batch(cache, adapter.finish()) { outcomes.extend(batch); }
        else { log::warn!("[scripting] order filter of '{}' ({}) tried to charge; dropped", spec.status, spec.ability); }
    }
    heard.then_some(refused)
}

/// An effect-only hook's outcomes (equip, aura, channel start/pulse/end, delayed effect, schedule,
/// status event): its effects may create units (原作 timers, pulses and events do; the serial
/// settlement commits each spawn before the effects after it), but never charge mana, cooldown or a
/// charge. A refused batch releases the summons it reserved.
fn effect_batch(cache: &ParallelAdapterCache<'_>, outcomes: Vec<crate::comp::Outcome>) -> Option<Vec<crate::comp::Outcome>> {
    use crate::comp::Outcome;
    if outcomes.iter().all(|o| matches!(o, Outcome::SpawnSummoned {..}) || super::super::ability_channel::pulse_outcome_allowed(o)) {
        return Some(outcomes);
    }
    for outcome in &outcomes {
        if let Outcome::SpawnSummoned { entity, .. } = outcome { cache.release_reserved(*entity); }
    }
    None
}

/// The random streams of one dispatch's hooks: each from the unit as its team's replica numbers
/// it, the hook, what runs (an ability, an item, a status) and how many of these came before in
/// this dispatch. Never a hook's place among this tick's calls: a team replica runs fewer of them
/// (not the other team's casts), so every random draw differed there (W13: 11 of 15 random picks,
/// all 15 when both teams cast at once). In a band of their own.
#[derive(Default)]
struct RandomStreams(HashMap<(Entity, &'static str, String), u64>);

impl RandomStreams {
    fn next(&mut self, cache: &ParallelAdapterCache<'_>, unit: Entity, hook: &'static str, what: &str) -> u64 {
        let nth = self.0.entry((unit, hook, what.to_owned())).or_default();
        *nth += 1;
        Self::of(cache, unit, hook, what, *nth - 1)
    }

    fn of(cache: &ParallelAdapterCache<'_>, unit: Entity, hook: &str, what: &str, nth: u64) -> u64 {
        let fnv = |hash: u64, bytes: &[u8]| bytes.iter().fold(hash, |hash, byte| (hash ^ u64::from(*byte)).wrapping_mul(0x0000_0100_0000_01b3));
        let hash = [&cache.own_shared_id(unit).to_le_bytes()[..], hook.as_bytes(), &[0], what.as_bytes(), &[0], &nth.to_le_bytes()]
            .into_iter().fold(0xcbf2_9ce4_8422_2325, fnv);
        (2 << 40) + (hash & 0xffff_ffff)
    }
}

/// The name of `value`'s variant, as its `Debug` form begins; the rest is never written.
fn variant_name(value: &impl std::fmt::Debug) -> String {
    struct Name(String);
    impl std::fmt::Write for Name {
        fn write_str(&mut self, text: &str) -> std::fmt::Result {
            let end = text.find([' ', '{', '(']);
            self.0.push_str(&text[..end.unwrap_or(text.len())]);
            if end.is_some() { Err(std::fmt::Error) } else { Ok(()) }
        }
    }
    let mut name = Name(String::new());
    let _ = std::fmt::Write::write_fmt(&mut name, format_args!("{value:?}"));
    name.0
}

#[cfg(test)]
#[test]
fn a_variant_is_named_as_its_debug_form_begins() {
    #[derive(Debug)] #[allow(dead_code)] enum Some3 { Unit, Tuple(u8), Row { a: String } }
    assert_eq!(variant_name(&Some3::Unit), "Unit");
    assert_eq!(variant_name(&Some3::Tuple(1)), "Tuple");
    assert_eq!(variant_name(&Some3::Row { a: "x (y".into() }), "Row");
}

/// What a queued event runs, for its random stream.
fn event_random_key(event: &ScriptEvent) -> (&'static str, String) {
    match event {
        ScriptEvent::SkillCast { skill_id, .. } => ("cast", skill_id.clone()),
        ScriptEvent::ItemCast { item_id, .. } => ("item cast", item_id.clone()),
        ScriptEvent::ItemUsed { item_id, .. } => ("item used", item_id.clone()),
        // An event only one side has must not move another kind's count.
        other => ("event", variant_name(other)),
    }
}

fn elder_handle(caster: Entity, effects: &[crate::comp::Outcome]) -> Option<Entity> {
    effects.iter().find_map(|row| match row {
        crate::comp::Outcome::SpawnSummoned { entity, owner, unit_id, .. }
            if *owner == caster && unit_id == "a09_treant_elder" => Some(*entity),
        _ => None,
    })
}

/// `on_status_event` of the abilities whose marked statuses (omoba-core `status_event`) saw an
/// event: first this tick's attack hits and damage of their holders (event order, then the
/// holder's rows in id order), then the rows that left their holders (in the order they left).
fn dispatch_status_events(world: &mut World, registry: &ScriptRegistry, rng_seed: u64, combat: &[ScriptEvent],
    executed: &[(Entity, String, Option<Vec2>)], settled: &[(Entity, Fixed64, Fixed64)], bound_casts: &[(usize,usize,Option<Entity>)]) {
    use super::super::status_event as se;
    let ended = world.write_resource::<crate::runtime::BuffStore>().drain_status_ended();
    let attacks = se::take_attack_events(world);
    let damage = se::take_damage_notes(world);
    // A team replica settles no damage on a disclosed unit: the authority tells it what its own
    // units' statuses heard, and it runs them at the same point.
    // Neither does it know whom another team's hero attacks: the attacks that hit are told as well,
    // and what it worked out itself is not heard.
    let attacked: Vec<(Entity, Entity)> = if super::super::heard_damage::told(world) { Vec::new() } else {
        attacks.iter().filter_map(|seen| match *seen { se::AttackSeen::Hit { attacker, target } => Some((attacker, target)), _ => None }).collect()
    };
    super::super::heard_damage::publish(world, &attacked, &damage);
    let told = super::super::heard_damage::take(world);
    let absorbs = se::take_absorb_notes(world);
    let moves = se::take_moves(world);
    let orders = super::super::order_targets::take(world);
    let heals = se::take_heal_notes(world);
    let respawned = se::take_armed_respawns(world);
    if combat.is_empty() && executed.is_empty() && ended.is_empty() && attacks.is_empty() && damage.is_empty() && told.is_empty() && absorbs.is_empty()
        && moves.is_empty() && orders.is_empty() && heals.is_empty() && respawned.is_empty() {
        return;
    }
    // The abilities an event names: the executed ones, then the ones cast orders name (E465).
    let mut executed = executed.to_vec();
    let damage_kind = |k: &DamageKind| match k { DamageKind::Physical => 0u8, DamageKind::Magical => 1, DamageKind::Pure => 2 };
    // The last field: the executed ability (an index into `executed`) of an ABILITY_EXECUTED call.
    // Then: a landed hit's total before mitigation (v3 event.damage.raw, E478), else zero. The very
    // last: the call hears a landed hit, so its holder reads the life that hit left (FC-031). Only a
    // side that settled the hit has its notice, so this read cannot part it from a team replica (E194).
    let mut calls: Vec<(Entity, String, se::Spec, u8, EntityHandle, Fixed64, u8, Option<usize>, Fixed64, bool)> = Vec::new();
    let executing = std::cell::Cell::new(None::<usize>);
    let raw_damage = std::cell::Cell::new(Fixed64::ZERO);
    let landed_hit = std::cell::Cell::new(false);
    // The other unit of an event that has none here: how an attacker this side does not hold stands
    // to the holder (heard_damage), else no unit at all.
    let unseen = std::cell::Cell::new(EntityHandle::INVALID);
    let handle_of = |other: Option<Entity>| other.map_or(unseen.get(), ParallelWorldAdapter::entity_to_handle);
    {
        let buffs = world.read_resource::<crate::runtime::BuffStore>();
        let mut on_holder = |holder: Entity, kind: u8, other: Option<Entity>, amount: Fixed64, dk: u8| {
            // v3 break: a broken holder's learned passives do not hear events.
            if !buffs.entity_has_key(holder, se::KEY) { return; }
            let bit = se::Spec::event_bit(kind);
            let mut rows: Vec<(String, se::Spec)> = buffs.stat_rows(holder)
                .filter_map(|(id, b)| se::Spec::matching(&b.payload, bit).map(|s| (id.to_owned(), s)))
                .collect();
            rows.sort_by(|a, b| a.0.cmp(&b.0));
            for (id, s) in rows { calls.push((holder, id, s, kind, handle_of(other), amount, dk, executing.get(), raw_damage.get(), landed_hit.get())); }
        };
        for event in combat {
            match event {
                ScriptEvent::AttackHit { attacker, victim } => {
                    on_holder(*attacker, se::ATTACK_HIT, Some(*victim), Fixed64::ZERO, 0);
                    on_holder(*victim, se::ATTACKED, Some(*attacker), Fixed64::ZERO, 0);
                }
                ScriptEvent::Damage { attacker, victim, amount, kind } => {
                    on_holder(*victim, se::TAKE_DAMAGE, *attacker, *amount, damage_kind(kind));
                    if let Some(attacker) = attacker { on_holder(*attacker, se::DEAL_DAMAGE, Some(*victim), *amount, damage_kind(kind)); }
                }
                ScriptEvent::SpentMana { caster, cost, .. } if *cost > Fixed64::ZERO => on_holder(*caster, se::MANA_SPENT, None, *cost, 0),
                _ => {}
            }
        }
        for (index, (caster, _, _)) in executed.iter().enumerate() {
            executing.set(Some(index));
            on_holder(*caster, se::ABILITY_EXECUTED, None, Fixed64::ZERO, 0);
            executing.set(None);
        }
        for seen in &attacks {
            match *seen {
                se::AttackSeen::Windup { attacker, target } => on_holder(attacker, se::ATTACK_START, target, Fixed64::ZERO, 0),
                se::AttackSeen::Launch { attacker, target } => on_holder(attacker, se::ATTACK_LAUNCH, Some(target), Fixed64::ZERO, 0),
                // ATTACKED follows below, where a team replica hears it too.
                se::AttackSeen::Hit { attacker, target } => on_holder(attacker, se::ATTACK_HIT, Some(target), Fixed64::ZERO, 0),
                se::AttackSeen::Miss { attacker, target, evaded } =>
                    on_holder(attacker, se::ATTACK_MISS, Some(target), Fixed64::ZERO, u8::from(evaded)),
            }
        }
        for &(attacker, target) in &attacked { on_holder(target, se::ATTACKED, Some(attacker), Fixed64::ZERO, 0); }
        for note in &damage {
            raw_damage.set(note.raw);
            landed_hit.set(true);
            on_holder(note.target, se::TAKE_DAMAGE, Some(note.source), note.amount, note.damage_kind);
            on_holder(note.source, se::DEAL_DAMAGE, Some(note.target), note.amount, note.damage_kind);
            if let Some(killer) = note.killer { on_holder(killer, se::KILL, Some(note.target), note.amount, note.damage_kind); }
            raw_damage.set(Fixed64::ZERO);
            landed_hit.set(false);
        }
        for (holder, source, hit) in &told {
            raw_damage.set(Fixed64::from_raw(hit.raw));
            landed_hit.set(hit.event == se::TAKE_DAMAGE);
            unseen.set(EntityHandle::unseen(hit.relation));
            on_holder(*holder, hit.event, *source, Fixed64::from_raw(hit.amount), hit.damage_kind);
            unseen.set(EntityHandle::INVALID);
            raw_damage.set(Fixed64::ZERO);
            landed_hit.set(false);
        }
        // v3 on_heal_received (E478): the health the holder gained.
        for (holder, amount) in &heals { on_holder(*holder, se::HEAL_RECEIVED, None, *amount, 0); }
        // v3 on_moved (E424): `event.distance` is how far the holder moved.
        for (holder, distance) in &moves { on_holder(*holder, se::MOVED, None, *distance, 0); }
        // v3 on_respawn / an item passive's on_respawn: a new hero life, once its items and learned
        // passives made their statuses (status_event::Respawns).
        for life in &respawned { on_holder(*life, se::RESPAWN, None, Fixed64::ZERO, 0); }
        // v3 on_order_targeted (E465): the target of an accepted order hears it, `event.issuer` the
        // unit ordered; a cast order carries its ability.
        for order in &orders {
            let cast = order.kind == super::super::order_targets::OrderKind::Cast;
            if let Some(ability) = order.ability.as_ref().filter(|_| cast) {
                executed.push((order.orderer, ability.clone(), None));
                executing.set(Some(executed.len() - 1));
            }
            on_holder(order.target, se::ORDER_TARGETED, Some(order.orderer), Fixed64::ZERO, u8::from(cast));
            executing.set(None);
        }
    }
    // A status's own absorbs (E393): each absorb, then its breaking, before the broken row's end.
    for note in absorbs {
        for (kind, happened) in [(se::ABSORB, true), (se::BROKEN, note.broken)] {
            if happened && note.spec.listens(kind) {
                calls.push((note.holder, note.row.clone(), note.spec.clone(), kind, handle_of(Some(note.source)), note.amount, 0, None, Fixed64::ZERO, false));
            }
        }
    }
    // an end carries the duration the status had left (`status.remaining` of an end trigger)
    for (holder, id, payload, kind, remaining) in ended {
        if let Some(s) = se::Spec::from_payload(&payload).filter(|s| s.listens(kind)) {
            calls.push((holder, id, s, kind, EntityHandle::INVALID, remaining, 0, None, Fixed64::ZERO, false));
        }
    }
    if calls.is_empty() {
        return;
    }
    let cache = ParallelAdapterCache::new(&*world, rng_seed);
    let mut accepted = Vec::new();
    // A holder's on_ability_executed for its own cast or item use runs before that use's effects
    // (v3 §12.5, 原作 OnAbilityExecuted before OnSpellStart): its batch settles ahead of the use's
    // transaction, so a status it removes does not take the one the use applies again (E649: a
    // second vanishing step while invisible left none).
    let mut bound = Vec::new();
    let mut ahead: Vec<(Option<(Entity, String)>, Vec<crate::comp::Outcome>)> = Vec::new();
    let mut streams = RandomStreams::default();
    for (holder, row, spec, kind, other, amount, dk, executed_index, raw, hit) in calls {
        let Some((_, script)) = registry.get_ability(&spec.ability) else { continue };
        let handle = ParallelWorldAdapter::entity_to_handle(holder);
        let event = spec.event(&row, kind, other, amount, dk);
        let ordinal = streams.next(&cache, holder, "status event", &format!("{}/{}/{kind}", spec.ability, spec.status));
        let mut adapter = ParallelWorldAdapter::new_with_random_ordinal(&cache, holder, ordinal);
        adapter.event_ability = executed_index.map(|index| executed_ability(&cache, registry, &executed[index].0, &executed[index].1, executed[index].2));
        adapter.event_raw_damage = raw;
        adapter.set_label(&spec.ability);
        // Tick-start life is from before this hit when it settled this tick; a set_health from it
        // would put the hit back on top of what it restores (FC-031). A later hit has its own row
        // only once the tick's life is settled, so no row means the read is already right.
        adapter.event_holder_life = settled.iter().find(|(unit, ..)| hit && *unit == holder)
            .filter(|(_, _, start)| cache.cprop.get(holder).is_some_and(|property| property.hp == *start))
            .map(|(_, life, _)| (holder, *life));
        adapter.relative_mana = true;
        let mut world_dyn = world_dyn_of(&mut adapter);
        let result = catch_unwind(AssertUnwindSafe(|| script.on_status_event(handle, RStr::from_str(&spec.status), event, &mut world_dyn)));
        drop(world_dyn);
        if result.is_err() {
            log::error!("[scripting] panic in AbilityScript::on_status_event of {}", spec.ability);
            adapter.discard_cast();
            continue;
        }
        if kind == se::ATTACK_HIT { adapter.leave_attack_heals_to_authority(0); }
        let outcomes = adapter.finish();
        if let Some(outcomes) = effect_batch(&cache, outcomes) {
            let own_use = executed_index.map(|index| &executed[index])
                .filter(|(user, _, _)| kind == se::ABILITY_EXECUTED && *user == holder).map(|(user, used, _)| (*user, used.clone()));
            if let (Some(index), Some((user,used))) = (executed_index, own_use.as_ref()) {
                if let Ok(i) = bound_casts.binary_search_by_key(&index, |pair| pair.0) {
                    bound.push((bound_casts[i].1, bound_casts[i].2, *user, used.clone(), outcomes));
                    continue;
                }
            }
            ahead.push((own_use, outcomes));
        } else {
            log::warn!("[scripting] status event of '{}' ({}) tried to charge; dropped", spec.status, spec.ability);
        }
    }
    drop(cache);
    if ahead.is_empty() && bound.is_empty() { return; }
    let mut global = world.write_resource::<Vec<crate::comp::Outcome>>();
    // Attach before legacy item splices can move transaction positions.
    for (idx, elder, user, used, effects) in bound {
        match global.get_mut(idx) {
            Some(crate::comp::Outcome::ScriptCastTransaction {caster,skill_id,before_effects,outcomes,..})
                if *caster == user && *skill_id == used
                    && (used != "a09_treant_summon" || (elder.is_some() && elder_handle(user,outcomes) == elder))
                => before_effects.extend(effects),
            _ => {
                super::super::game_processor::release_unbound_passive(world,&effects);
                log::error!("lost cast binding for {}",used);
            }
        }
    }
    for (own_use, outcomes) in ahead {
        let Some((user, used)) = own_use else { accepted.extend(outcomes); continue };
        // Managed casts were attached by execution index above. An unbound
        // invocation must never splice into a later cast with the same name.
        let Some(item) = used.strip_prefix(super::event::ITEM_SKILL_PREFIX) else {
            accepted.extend(outcomes);
            continue;
        };
        let at = global.iter().rposition(|outcome| match outcome {
            crate::comp::Outcome::ScriptItemTransaction { owner, item_id, .. } => *owner == user && item_id == item,
            _ => false,
        });
        // A use settled without a transaction (no managed cast): after it, as before.
        match at {
            Some(at) => { global.splice(at..at, outcomes); }
            None => accepted.extend(outcomes),
        }
    }
    global.extend(accepted);
}

/// CHASE_REACH (status_event): the reach ability's `on_status_event` with the summon as holder and
/// its template id as the status; effects only, like any status hook.
fn dispatch_chase_reaches(world: &mut World, registry: &ScriptRegistry, rng_seed: u64,
    reaches: Vec<super::super::summon_chase::ChaseReach>) {
    if reaches.is_empty() { return; }
    let cache = ParallelAdapterCache::new(&*world, rng_seed);
    let mut accepted = Vec::new();
    let mut streams = RandomStreams::default();
    for reach in reaches {
        let Some((_, script)) = registry.get_ability(reach.ability) else {
            log::warn!("[scripting] chase reach of '{}': no ability '{}'", reach.template, reach.ability);
            continue;
        };
        let level = cache.hero.get(reach.owner).map(|hero| hero.get_ability_level(reach.ability)).filter(|rank| *rank > 0)
            .map_or(1, |rank| rank.min(i32::from(u8::MAX)) as u8);
        let event = omb_script_abi::types::StatusEvent { kind: super::super::status_event::CHASE_REACH, level,
            source: ParallelWorldAdapter::entity_to_handle(reach.owner), other: ParallelWorldAdapter::entity_to_handle(reach.target),
            amount: Fixed64::ZERO, damage_kind: 0, instance: 0 };
        let mut adapter = ParallelWorldAdapter::new_with_random_ordinal(&cache, reach.summon, streams.next(&cache, reach.summon, "chase reach", reach.ability));
        let mut world_dyn = world_dyn_of(&mut adapter);
        let handle = ParallelWorldAdapter::entity_to_handle(reach.summon);
        let result = catch_unwind(AssertUnwindSafe(|| script.on_status_event(handle, RStr::from_str(&reach.template), event, &mut world_dyn)));
        drop(world_dyn);
        if result.is_err() {
            log::error!("[scripting] panic in AbilityScript::on_status_event (chase reach) of {}", reach.ability);
            adapter.discard_cast();
            continue;
        }
        if let Some(outcomes) = effect_batch(&cache, adapter.finish()) { accepted.extend(outcomes); }
        else { log::warn!("[scripting] chase reach of '{}' ({}) tried to charge; dropped", reach.template, reach.ability); }
    }
    drop(cache);
    if !accepted.is_empty() { world.write_resource::<Vec<crate::comp::Outcome>>().extend(accepted); }
}

fn filter_ready_on_ticks(
    world: &mut World,
    tagged: Vec<(Entity, String)>,
    dt: Fixed64,
    replies: &HashMap<Entity, Vec<super::tick_mana::Reply>>,
) -> Vec<(Entity, String)> {
    use crate::comp::{IsBuilding, TAttack, Tower};

    let towers = world.read_storage::<Tower>();
    let buildings = world.read_storage::<IsBuilding>();
    let buffs = world.read_resource::<crate::runtime::BuffStore>();
    let summons = world.read_storage::<crate::comp::SummonedUnit>();
    let moves = world.read_storage::<crate::comp::MoveTarget>();
    let mut attacks = world.write_storage::<TAttack>();
    tagged
        .into_iter()
        .filter(|(ent, uid)| {
            if summons.get(*ent).is_some_and(|summon|summon.is_expired() || moves.get(*ent).is_some()
                || buffs.is_disarmed(*ent)) {
                return false;
            }
            // A continuation may finish through cooldown, never through summon invalidation.
            if replies.contains_key(ent) || towers.get(*ent).is_none() || uid == "tower_ice" {
                return true;
            }
            let Some(atk) = attacks.get_mut(*ent) else {
                return true;
            };
            let stats = crate::runtime::UnitStats::from_refs(&*buffs, buildings.get(*ent).is_some());
            let speed = stats.final_attack_speed_mult(*ent);
            let interval = (stats.base_attack_interval(atk.asd.v, *ent) / speed).max(Fixed64::from_raw(1));
            if interval <= Fixed64::ZERO {
                return true;
            }
            // An attack-speed upgrade may shorten the interval while the old
            // base cooldown is already accumulated. Clamp it so script windup
            // receives at most one effective interval; otherwise the excess
            // can exceed windup and repeatedly re-enter Ready without Impact.
            if atk.asd_count > interval {
                atk.asd_count = interval;
            }
            if atk.asd_count < Fixed64::ZERO {
                let next = atk.asd_count + dt;
                if next < Fixed64::ZERO {
                    atk.asd_count = next;
                    return false;
                }
                return true;
            }
            if atk.asd_count < interval {
                let next = atk.asd_count + dt;
                if next < interval {
                    atk.asd_count = next;
                    return false;
                }
            }
            true
        })
        .collect()
}

fn event_invocation_entity(ev: &ScriptEvent) -> Entity {
    match ev {
        ScriptEvent::Spawn { e }
        | ScriptEvent::Respawn { e }
        | ScriptEvent::HealthGained { e, .. }
        | ScriptEvent::ManaGained { e, .. }
        | ScriptEvent::StateChanged { e, .. }
        | ScriptEvent::ModifierAdded { e, .. }
        | ScriptEvent::ModifierRemoved { e, .. }
        | ScriptEvent::Order { e, .. } => *e,
        ScriptEvent::Death { victim, .. }
        | ScriptEvent::Damage { victim, .. }
        | ScriptEvent::Attacked { victim, .. }
        | ScriptEvent::HealReceived { target: victim, .. } => *victim,
        ScriptEvent::SkillCast { caster, .. }
        | ScriptEvent::SkillLearn { caster, .. }
        | ScriptEvent::SkillRelearn { caster, .. }
        | ScriptEvent::SpentMana { caster, .. } => *caster,
        ScriptEvent::ItemUsed { owner, .. } | ScriptEvent::ItemCast { owner, .. } => *owner,
        ScriptEvent::AttackHit { attacker, .. }
        | ScriptEvent::ProjectileHit { attacker, .. }
        | ScriptEvent::AttackStart { attacker, .. }
        | ScriptEvent::AttackLanded { attacker, .. }
        | ScriptEvent::AttackFail { attacker, .. } => *attacker,
    }
}

fn visual_event_from_script_event(ev: &ScriptEvent, tick: u64) -> Option<ScriptVisualEvent> {
    let event = match ev {
        ScriptEvent::Spawn { e } => ScriptVisualEvent::new(ScriptVisualEventKind::Spawn, *e, tick),
        ScriptEvent::Death { victim, killer } => {
            let mut event = ScriptVisualEvent::new(ScriptVisualEventKind::Death, *victim, tick);
            event.secondary = *killer;
            event
        }
        ScriptEvent::Respawn { e } => {
            ScriptVisualEvent::new(ScriptVisualEventKind::Respawn, *e, tick)
        }
        ScriptEvent::AttackHit { attacker, victim } => {
            let mut event =
                ScriptVisualEvent::new(ScriptVisualEventKind::AttackHit, *attacker, tick);
            event.secondary = Some(*victim);
            event.action_instance_id = action_instance_id(*attacker, tick);
            event
        }
        ScriptEvent::ProjectileHit { .. } => return None,
        ScriptEvent::AttackStart { attacker, target } => {
            let mut event =
                ScriptVisualEvent::new(ScriptVisualEventKind::AttackStart, *attacker, tick);
            event.secondary = *target;
            event.action_instance_id = action_instance_id(*attacker, tick);
            event
        }
        ScriptEvent::AttackLanded {
            attacker,
            victim,
            damage,
        } => {
            let mut event =
                ScriptVisualEvent::new(ScriptVisualEventKind::AttackLanded, *attacker, tick);
            event.secondary = Some(*victim);
            event.damage = *damage;
            event.amount = *damage;
            event.action_instance_id = action_instance_id(*attacker, tick);
            event
        }
        ScriptEvent::AttackFail { attacker, victim } => {
            let mut event =
                ScriptVisualEvent::new(ScriptVisualEventKind::AttackFail, *attacker, tick);
            event.secondary = Some(*victim);
            event.action_instance_id = action_instance_id(*attacker, tick);
            event
        }
        ScriptEvent::Attacked { attacker, victim } => {
            let mut event = ScriptVisualEvent::new(ScriptVisualEventKind::Attacked, *victim, tick);
            event.secondary = Some(*attacker);
            event.action_instance_id = action_instance_id(*attacker, tick);
            event
        }
        ScriptEvent::HealthGained { e, amount } => {
            let mut event = ScriptVisualEvent::new(ScriptVisualEventKind::HealthGained, *e, tick);
            event.amount = *amount;
            event
        }
        ScriptEvent::ManaGained { e, amount } => {
            let mut event = ScriptVisualEvent::new(ScriptVisualEventKind::ManaGained, *e, tick);
            event.amount = *amount;
            event
        }
        ScriptEvent::SpentMana {
            caster,
            cost,
            ability_id,
        } => {
            let mut event = ScriptVisualEvent::new(ScriptVisualEventKind::SpentMana, *caster, tick);
            event.amount = *cost;
            event.skill_id = Some(ability_id.clone());
            event
        }
        ScriptEvent::HealReceived {
            target,
            amount,
            source,
        } => {
            let mut event =
                ScriptVisualEvent::new(ScriptVisualEventKind::HealReceived, *target, tick);
            event.secondary = *source;
            event.amount = *amount;
            event
        }
        ScriptEvent::StateChanged {
            e,
            state_id,
            active,
        } => {
            let mut event = ScriptVisualEvent::new(ScriptVisualEventKind::StateChanged, *e, tick);
            event.state_id = Some(state_id.clone());
            event.amount = if *active {
                Fixed64::from_i32(1)
            } else {
                Fixed64::ZERO
            };
            event
        }
        ScriptEvent::ModifierAdded { e, modifier_id } => {
            let mut event = ScriptVisualEvent::new(ScriptVisualEventKind::ModifierAdded, *e, tick);
            event.modifier_id = Some(modifier_id.clone());
            event
        }
        ScriptEvent::ModifierRemoved { e, modifier_id } => {
            let mut event =
                ScriptVisualEvent::new(ScriptVisualEventKind::ModifierRemoved, *e, tick);
            event.modifier_id = Some(modifier_id.clone());
            event
        }
        ScriptEvent::SkillCast {
            caster,
            skill_id,
            target,
            ..
        } => {
            let mut event = ScriptVisualEvent::new(ScriptVisualEventKind::SkillCast, *caster, tick);
            event.skill_id = Some(skill_id.clone());
            event.secondary = skill_target_entity(target);
            event.target_point = skill_target_point(target);
            event
        }
        ScriptEvent::Order {
            e,
            order_kind,
            target,
        } => {
            let mut event = ScriptVisualEvent::new(ScriptVisualEventKind::Order, *e, tick);
            event.order_id = Some(order_kind.clone());
            event.secondary = skill_target_entity(target);
            event
        }
        ScriptEvent::Damage { .. } | ScriptEvent::SkillLearn { .. } | ScriptEvent::SkillRelearn { .. } | ScriptEvent::ItemUsed { .. } | ScriptEvent::ItemCast { .. } => return None,
    };
    Some(event)
}

fn skill_target_entity(target: &SkillTarget) -> Option<Entity> {
    match target {
        SkillTarget::Entity(entity) => Some(*entity),
        SkillTarget::Point { .. } | SkillTarget::None => None,
    }
}

pub(crate) fn skill_target_point(target: &SkillTarget) -> Option<(i64, i64)> {
    match target {
        SkillTarget::Point { x, y } => Some((x.raw(), y.raw())),
        SkillTarget::Entity(_) | SkillTarget::None => None,
    }
}

fn action_instance_id(entity: Entity, tick: u64) -> u64 {
    (u64::from(entity.id()) << 32) | tick
}

/// Authoritative no-target abilities ignore client point and entity payloads.
/// Unknown ids are left unchanged so the existing missing-handler rejection
/// still runs. Point and Unit definitions keep the supplied target, and a
/// point at (0, 0) stays a point.
fn normalize_authoritative_no_target(event: &mut ScriptEvent, registry: &ScriptRegistry) {
    let ScriptEvent::SkillCast { skill_id, target, .. } = event else {
        return;
    };
    let Some((definition, _)) = registry.get_ability(skill_id) else {
        return;
    };
    if definition.target_type == crate::ability_meta::TargetType::None {
        *target = SkillTarget::None;
    }
}

/// Resolve once before hooks so ledger admission and emitted settlement agree.
fn prepare_cast_cooldown(
    cache: &ParallelAdapterCache<'_>, registry: &ScriptRegistry, event: &ScriptEvent,
    cast_level: Option<u8>,
) -> Result<Option<Fixed64>, ()> {
    let ScriptEvent::SkillCast { caster, skill_id, .. } = event else { return Ok(None); };
    let (definition, _) = registry.get_ability(skill_id).ok_or(())?;
    let data = definition.get_level_data(cast_level.ok_or(())?).ok_or(())?;
    if !data.cooldown.is_finite() || !(0.0..=1_000_000.0).contains(&data.cooldown) { return Err(()); }
    let raw = (f64::from(data.cooldown) * 1024.0) as i64;
    let base = Fixed64::from_raw(if data.cooldown > 0.0 { raw.max(1) } else { 0 });
    crate::runtime::ability_runtime::UnitStats::from_refs(
        &cache.buffs, cache.is_building.get(*caster).is_some()).checked_cooldown(base, *caster)
        .map(Some).ok_or(())
}

/// Reserve without mutating ECS; only successful handlers commit the candidate.
fn prepare_mana_cast(
    cache: &ParallelAdapterCache<'_>, registry: &ScriptRegistry, event: &ScriptEvent,
    cast_level: Option<u8>, cooldown: Option<Fixed64>,
    ledger: &mut HashMap<Entity, crate::comp::Hero>,
) -> Result<Option<(Entity, crate::comp::Hero)>, &'static str> {
    use super::super::command_outcome as code;
    let ScriptEvent::SkillCast { caster, skill_id, .. } = event else { return Ok(None); };
    let Some(original) = cache.hero.get(*caster) else { return Ok(None); };
    if original.mana_pool.is_none() { return Ok(None); }
    let hero = ledger.entry(*caster).or_insert_with(|| original.clone());
    if !cache.entities.is_alive(*caster)
        || !cache.cprop.get(*caster).is_some_and(|prop| prop.hp > Fixed64::ZERO)
    { return Err(code::HERO_INACTIVE); }
    if hero.is_on_cooldown(skill_id) { return Err(code::ON_COOLDOWN); }
    if !hero.has_charge(skill_id) { return Err(code::NO_CHARGE); }
    let rank = cast_level.ok_or(code::NOT_LEARNED)?;
    let (definition, _) = registry.get_ability(skill_id).ok_or(code::CAST_REJECTED)?;
    if definition.ability_type == AbilityType::Passive { return Err(code::CAST_REJECTED); }
    let data = definition.get_level_data(rank).ok_or(code::CAST_REJECTED)?;
    let multiplier = crate::runtime::ability_runtime::UnitStats::from_refs(
        &cache.buffs, cache.is_building.get(*caster).is_some()).checked_mana_cost_mult(*caster).ok_or(code::CAST_REJECTED)?;
    let adjusted = crate::runtime::ability_runtime::checked_mana_cost(data.mana_cost, multiplier)
        .map_err(|_| code::CAST_REJECTED)?;
    let mut next = hero.clone();
    next.mana_pool.as_mut().ok_or(code::CAST_REJECTED)?.spend(adjusted).map_err(|_| code::NOT_ENOUGH_MANA)?;
    next.start_cooldown(skill_id, cooldown.ok_or(code::CAST_REJECTED)?);
    // Same-tick follow-up casts on this ledger see the spent use.
    if !next.consume_charge(skill_id) { return Err(code::NO_CHARGE); }
    Ok(Some((*caster, next)))
}

/// A caster turns at once to what it casts at: when the windup starts, and again on release for
/// a target that moved. A facing formation stays out: its aim preview and its summons follow the
/// caster's facing, not the aimed point (scripts/lua_data/templates/abilities.lua).
fn cast_turn(cache:&ParallelAdapterCache<'_>,caster:Entity,skill_id:&str,target:&SkillTarget)->Option<(Entity,omoba_sim::Angle)> {
    if omoba_template_ids::ability_by_name(skill_id).and_then(omoba_template_ids::active_ability_const)
        .is_some_and(|ability|ability.facing_formation_rows>0) {return None;}
    let aim=match target {
        SkillTarget::Entity(entity)=>cache.pos.get(*entity)?.0,
        SkillTarget::Point {x,y}=>Vec2::new(*x,*y),
        SkillTarget::None=>return None,
    };
    Some((caster,crate::runtime::native::moba_match::direction_angle(cache.pos.get(caster)?.0,aim)?))
}

fn windup_target_allowed(cache:&ParallelAdapterCache<'_>,def:&crate::ability_meta::AbilityDef,
    level:&crate::ability_meta::AbilityLevelData,target:&SkillTarget,origin:Vec2)->Result<(),&'static str> {
    use crate::ability_meta::TargetType;
    use super::super::command_outcome as code;
    let position=match (&def.target_type,target) {
        (TargetType::None,SkillTarget::None)=>return Ok(()),
        // unit_or_point: a point as a point cast's, a unit as a unit cast's
        (TargetType::Point|TargetType::UnitOrPoint,SkillTarget::Point {x,y})=>Some(Vec2::new(*x,*y)),
        (TargetType::Unit|TargetType::UnitOrPoint,SkillTarget::Entity(entity)) if cache.entities.is_alive(*entity)
            && cache.cprop.get(*entity).is_some_and(|p|p.hp>Fixed64::ZERO)=>cache.pos.get(*entity).map(|p|p.0),
        _=>None,
    };
    let point=position.ok_or(code::INVALID_TARGET)?;
    if !level.range.is_finite() || level.range<0.0 {return Err(code::CAST_REJECTED);}
    if level.range==0.0 || (point-origin).length()<=Fixed64::from_raw((f64::from(level.range)*1024.0) as i64) {Ok(())}
    else {Err(code::OUT_OF_RANGE)}
}

fn dispatch_passive_attack_hit(adapter:&mut ParallelWorldAdapter<'_>,registry:&ScriptRegistry,attacker:Entity,victim:Entity) {
    let attacker_handle=ParallelWorldAdapter::entity_to_handle(attacker);
    let victim_handle=ParallelWorldAdapter::entity_to_handle(victim);
    let before=adapter.outcome_count();
    // Learned abilities' passives, an active's `passive` block too (E658: B17E's venom never landed),
    // and worn items' passives (an item script is the item's, whatever its kind).
    for (id,rank,item) in adapter.source_passive_scripts(attacker) {
        let Some((definition,script))=registry.get_ability(&id) else{continue;};
        if rank==0 || u32::from(rank)>u32::from(if item {definition.max_level.max(1)} else {definition.max_level}) {continue;}
        adapter.set_label(&id);
        let mut world_dyn=world_dyn_of(adapter);
        if catch_unwind(AssertUnwindSafe(||script.on_attack_hit(attacker_handle,attacker_handle,victim_handle,rank,&mut world_dyn))).is_err() {
            log::error!("[scripting] panic in passive on-hit {}",id);
        }
    }
    adapter.label=None;
    adapter.leave_attack_heals_to_authority(before);
}

fn dispatch_attack_launch(adapter:&mut ParallelWorldAdapter<'_>,registry:&ScriptRegistry,attacker:Entity,target:Entity) {
    let attacker_handle=ParallelWorldAdapter::entity_to_handle(attacker);
    let target_handle=ParallelWorldAdapter::entity_to_handle(target);
    for (id,rank,item) in adapter.source_passive_scripts(attacker) {
        let Some((definition,script))=registry.get_ability(&id) else{continue;};
        if rank==0 || u32::from(rank)>u32::from(if item {definition.max_level.max(1)} else {definition.max_level}) {continue;}
        let mut world_dyn=world_dyn_of(adapter);
        if catch_unwind(AssertUnwindSafe(||script.on_attack_launch(attacker_handle,target_handle,rank,&mut world_dyn))).is_err() {
            log::error!("[scripting] panic in attack launch hook {}",id);
        }
    }
}

fn dispatch_one(
    adapter: &mut ParallelWorldAdapter<'_>,
    registry: &ScriptRegistry,
    ev: ScriptEvent,
    cast_level: Option<u8>,
    cooldown: Option<Fixed64>,
    tick: u64,
    visual_events: &mut Vec<ScriptVisualEvent>,
) {
    let again = matches!(ev, ScriptEvent::SkillRelearn { .. });
    // AttackStart is the host's hero attack-launch hook; the attack's public
    // visuals are already published by the attack phase cue and projectile.
    if !matches!(
        ev,
        ScriptEvent::Damage { .. } | ScriptEvent::SkillLearn { .. } | ScriptEvent::SkillRelearn { .. } | ScriptEvent::AttackStart { .. }
    ) {
        if let Some(event) = visual_event_from_script_event(&ev, tick) {
            visual_events.push(event);
        }
    }
    match ev {
        ScriptEvent::Spawn { e } => {
            with_script(adapter, registry, e, |script, handle, world_dyn| {
                script.on_spawn(handle, world_dyn);
            });
        }

        ScriptEvent::Death { victim, killer } => {
            let killer_handle = killer.map(ParallelWorldAdapter::entity_to_handle);
            with_script(adapter, registry, victim, |script, handle, world_dyn| {
                let k = match killer_handle {
                    Some(h) => RSome(h),
                    None => RNone,
                };
                script.on_death(handle, k, world_dyn);
            });
        }

        ScriptEvent::Damage {
            attacker,
            victim,
            amount,
            kind,
        } => {
            let victim_handle = ParallelWorldAdapter::entity_to_handle(victim);
            let attacker_handle_opt = attacker.map(ParallelWorldAdapter::entity_to_handle);

            let mut info = DamageInfo {
                attacker: match attacker_handle_opt {
                    Some(h) => RSome(h),
                    None => RNone,
                },
                // 階段 1c.3：金額已固定64（ScriptEvent::Damage 已遷移 1c.2）。
                amount,
                kind,
                profile: DamageProfile::NORMAL,
            };

            // 1）victim.on_damage_taken（可能會改變info.amount）
            if let Some(uid) = script_id_of(&adapter.cache, victim) {
                if let Some(script) = registry.get(&uid) {
                    let mut world_dyn = world_dyn_of(adapter);
                    let r = catch_unwind(AssertUnwindSafe(|| {
                        script.on_damage_taken(victim_handle, &mut info, &mut world_dyn)
                    }));
                    if let Err(_) = r {
                        log::error!("[scripting] panic in on_damage_taken of {}", uid);
                    }
                }
            }

            // 2）attacker.on_damage_dealt（讀取最終金額）
            if let (Some(att), Some(att_h)) = (attacker, attacker_handle_opt) {
                if let Some(uid) = script_id_of(&adapter.cache, att) {
                    if let Some(script) = registry.get(&uid) {
                        let mut world_dyn = world_dyn_of(adapter);
                        let r = catch_unwind(AssertUnwindSafe(|| {
                            script.on_damage_dealt(
                                att_h,
                                victim_handle,
                                info.amount,
                                &mut world_dyn,
                            )
                        }));
                        if let Err(_) = r {
                            log::error!("[scripting] panic in on_damage_dealt of {}", uid);
                        }
                    }
                }
            }

            let mut taken =
                ScriptVisualEvent::new(ScriptVisualEventKind::DamageTaken, victim, tick);
            taken.secondary = attacker;
            taken.amount = info.amount;
            taken.damage = info.amount;
            visual_events.push(taken);
            if let Some(attacker) = attacker {
                let mut dealt =
                    ScriptVisualEvent::new(ScriptVisualEventKind::DamageDealt, attacker, tick);
                dealt.secondary = Some(victim);
                dealt.amount = info.amount;
                dealt.damage = info.amount;
                visual_events.push(dealt);
            }

            // 3) 主辦單位申請最終金額
            // 結果::第二階段 KCP 標籤返工中的損壞重新設計。
            adapter.deal_damage(
                victim_handle,
                info.amount,
                info.kind,
                info.profile,
                attacker_handle_opt.map_or(RNone, RSome),
            );
        }

        ScriptEvent::SkillCast {
            caster,
            skill_id,
            target,
            ..
        } => {
            // Silence 檢查：施法者若有 silence/stun buff，跳過整個 cast
            if adapter.cache.buffs.is_silenced(caster) {
                log::info!(
                    "[scripting] skill '{}' by entity {} blocked — silenced/stunned",
                    skill_id,
                    caster.id()
                );
                return;
            }

            // 冷卻/被動門：
            // - Passive 技能不該走 SkillCast 路徑（on_learn 已處理）
            // - Active / Toggle / Ultimate：若仍在 CD 中直接拒絕
            if let Some(hero) = adapter.cache.hero.get(caster) {
                if !hero.cast_ready(&skill_id) {
                    // 注意：log 使用 f32 邊界 — Fix64 沒有顯示。
                    log::info!(
                        "[scripting] skill '{}' blocked — on cooldown ({:.1}s remaining)",
                        skill_id,
                        hero.get_cooldown(&skill_id).to_f32_for_render()
                    );
                    return;
                }
            }
            if let Some((def, _)) = registry.get_ability(&skill_id) {
                if def.ability_type == AbilityType::Passive {
                    log::info!(
                        "[scripting] skill '{}' is passive — cannot be cast actively",
                        skill_id
                    );
                    return;
                }
            }

            // Spell guard (E163): an enemy unit-targeted cast trips the target's guard
            // inside this cast's transaction, so a rejected cast trips nothing.
            if let SkillTarget::Entity(victim) = &target {
                let rows = super::super::spell_guard::trip(&adapter.cache.buffs, adapter.cache.faction.get(caster),
                    adapter.cache.faction.get(*victim), *victim);
                if let Some(rows) = rows {
                    let victim_handle = ParallelWorldAdapter::entity_to_handle(*victim);
                    let mut world_dyn = world_dyn_of(adapter);
                    for (id, duration, payload) in rows {
                        world_dyn.add_stat_buff(victim_handle, id.as_str().into(), duration, payload.to_string().as_str().into());
                    }
                }
            }

            let caster_handle = ParallelWorldAdapter::entity_to_handle(caster);
            let target_abi = match target {
                SkillTarget::Entity(e) => Target::Entity(ParallelWorldAdapter::entity_to_handle(e)),
                // 階段 1c.3：SkillTarget::Point now { x：Fixed64，y：Fixed64 }（階段 1c.2）。
                SkillTarget::Point { x, y } => Target::Point(Vec2 { x, y }),
                SkillTarget::None => Target::None,
            };

            // Already checked once before any handler or Mana mutation.
            let level = cast_level.expect("SkillCast rank resolved before dispatch");

            let hook_start = adapter.outcome_count();
            // 1) 先呼叫 caster unit 本身的 on_skill_cast（pre-processing 機會）
            {
                let skill_id_for_unit = skill_id.clone();
                let target_for_unit = target_abi.clone();
                with_script(
                    adapter,
                    registry,
                    caster,
                    move |script, handle, world_dyn| {
                        script.on_skill_cast(
                            handle,
                            (&*skill_id_for_unit).into(),
                            target_for_unit,
                            world_dyn,
                        );
                    },
                );
            }

            // 2) 呼叫 ability 本身的 execute（DLL handler 實際執行效果）
            if let Some((def, ability_script)) = registry.get_ability(&skill_id) {
                let level_data = def.get_level_data(level).cloned();
                let level_data_json = level_data
                    .as_ref()
                    .and_then(|ld| serde_json::to_string(ld).ok())
                    .unwrap_or_else(|| "{}".to_string());

                let mut handler_rejection = None;
                let mut handler_error = None;
                // v3: a cast breaks the caster's invisibility unless the ability says otherwise
                // (rules::status::invisibility_broken_by_cast); this cast's own statuses land after it.
                let invisibility_mark = adapter.outcome_count();
                let broken_invisibility = crate::runtime::native::rules::status::invisibility_broken_by_cast(
                    &adapter.cache.buffs, caster, &skill_id);
                // G-2 pulse channel: the host stages the lifecycle instead of
                // running `execute`; later pulses call `on_channel_pulse`.
                let pulse_channel = level_data.as_ref().map(|rank|super::super::ability_channel::ability_spec(def,rank));
                let exec_ok = if let Some(Ok(Some(spec))) = pulse_channel {
                    adapter.stage_ability_channel(caster,&skill_id,level,&target_abi,spec)
                } else if matches!(pulse_channel,Some(Err(()))) {false} else {
                match level_data.as_ref().map(|rank|super::super::recovery_channel::ability_spec(def,rank)) {
                    Some(Ok(Some(spec)))=>adapter.stage_recovery_channel(caster,spec),
                    Some(Err(()))|None=>false,
                    Some(Ok(None))=>{
                    // Same immutable snapshot the adapter reads; outlives the mutable world borrow.
                    let disclosure_query = super::parallel_world_adapter::CastDisclosureQuery { cache: adapter.cache };
                    let disclosure = omb_script_abi::world::DisclosureQuery_TO::from_ptr(
                        abi_stable::RRef::new(&disclosure_query), TD_Opaque);
                    let mut world_dyn = world_dyn_of(adapter);
                    let r = catch_unwind(AssertUnwindSafe(|| {
                        ability_script.execute_disclosed(
                            caster_handle,
                            target_abi,
                            level,
                            (&*level_data_json).into(),
                            &mut world_dyn,
                            &disclosure,
                        )
                    }));
                    match r {
                        Ok(abi_stable::std_types::RResult::RErr(error)) => {
                            log::warn!("[scripting] ability '{}' execute returned error: {}", skill_id, error);
                            handler_rejection = Some(super::super::command_outcome::classify_handler_error(error.as_str()));
                            handler_error = Some(error.to_string());
                            false
                        }
                        Ok(_) => true,
                        Err(_) => {
                            log::error!(
                                "[scripting] panic in AbilityScript::execute of {}",
                                skill_id
                            );
                            false
                        }
                    }
                    // world_dyn 在此 block 結束時釋放 adapter 的借用
                    }
                }};

                // invisibility_mark is the boundary between the owner hook and execute.
                let exec_ok = exec_ok && (skill_id != "a09_treant_summon"
                    || adapter.complete_elder_cast(caster, hook_start, invisibility_mark));
                // 執行成功後啟動 CD；失敗不扣 CD（讓玩家重試）
                if exec_ok && !broken_invisibility.is_empty() {
                    let removals = broken_invisibility.into_iter()
                        .map(|buff_id| crate::Outcome::ScriptRemoveBuff { target: caster, buff_id }).collect();
                    adapter.insert_outcomes(invisibility_mark, removals);
                }
                if exec_ok {
                    // Live-acceptance evidence, one line per accepted handler run.
                    // Serial settlement may still refuse the transaction (resources).
                    log::info!("[scripting] cast ok ability='{}' caster={} rank={}", skill_id, caster.id(), level);
                    adapter.mark_cast_succeeded();
                }
                else {
                    // Every failed run names itself, like an admission refusal (E633: a summon's channel).
                    // A staging refusal (out of range) keeps its reason unless the handler gave one.
                    let reason=handler_rejection.or(adapter.cast_rejection()).unwrap_or(super::super::command_outcome::CAST_REJECTED);
                    log::info!("[scripting] cast failed ability='{}' caster={} rank={} reason={:?}", skill_id, caster.id(), level, reason);
                    adapter.note_cast_rejection(reason);
                    if let Some(error) = handler_error { adapter.note_script_error(error); }
                }
                if exec_ok && cooldown.is_some_and(|duration| duration > Fixed64::ZERO) {
                    adapter.start_cooldown(
                        caster,
                        skill_id.clone(),
                        cooldown.expect("SkillCast cooldown resolved before handlers"),
                    );
                }
                // G-2: a successful cast of a charge ability spends exactly one use.
                if exec_ok && adapter.cache.hero.get(caster).is_some_and(|hero| hero.ability_charges.contains_key(&skill_id)) {
                    adapter.consume_charge(caster, skill_id.clone());
                }
            } else {
                log::debug!(
                    "[scripting] SkillCast '{}' has no registered AbilityScript handler",
                    skill_id
                );
            }
        }

        ScriptEvent::SkillLearn { caster, skill_id, new_level } | ScriptEvent::SkillRelearn { caster, skill_id, new_level } => {
            if again { adapter.relearn(); }
            // 派發 on_learn；Passive 技在此套永久 buff
            log::info!("[scripting] learn ability='{}' caster={} rank={}", skill_id, caster.id(), new_level);
            if let Some((_def, ability_script)) = registry.get_ability(&skill_id) {
                let caster_handle = ParallelWorldAdapter::entity_to_handle(caster);
                let mut world_dyn = world_dyn_of(adapter);
                let r = catch_unwind(AssertUnwindSafe(|| {
                    ability_script.on_learn(caster_handle, new_level, &mut world_dyn);
                }));
                if r.is_err() {
                    log::error!(
                        "[scripting] panic in AbilityScript::on_learn of {}",
                        skill_id
                    );
                }
            }
        }

        ScriptEvent::AttackHit { attacker, victim } => {
            let victim_handle = ParallelWorldAdapter::entity_to_handle(victim);
            // 1) UnitScript hook（tower / creep 等用這個做命中附加效果）
            with_script(adapter, registry, attacker, |script, handle, world_dyn| {
                script.on_attack_hit(handle, victim_handle, world_dyn);
            });

            dispatch_passive_attack_hit(adapter,registry,attacker,victim);
        }

        ScriptEvent::ProjectileHit {
            attacker,
            victim,
            kind_id,
            generation,
            origin,
        } => {
            let victim_handle = ParallelWorldAdapter::entity_to_handle(victim);
            let context = ProjectileHitContext {
                kind_id,
                generation,
            };
            adapter.set_projectile_hit_generation(generation);
            adapter.set_projectile_origin(origin.clone());
            let cache = adapter.cache;
            let query_adapter = ParallelProjectileQuery::with_origin(cache, origin.as_ref());
            let query_dyn = ProjectileQuery_TO::from_ptr(RRef::new(&query_adapter), TD_Opaque);
            with_script(adapter, registry, attacker, |script, handle, world_dyn| {
                script.on_projectile_hit(handle, victim_handle, context, &query_dyn, world_dyn);
            });
            if origin.as_ref().is_some_and(|origin|origin.source==attacker&&origin.normal_attack) {
                // A hero's landed normal attack also reaches its own UnitScript `on_attack_hit`
                // (hero_unit_hooks); hero attacks are projectiles, so no AttackHit event exists
                // for them. Towers and creeps keep their projectile hook only (E163).
                if adapter.cache.hero.get(attacker).is_some() {
                    with_script(adapter, registry, attacker, |script, handle, world_dyn| {
                        script.on_attack_hit(handle, victim_handle, world_dyn);
                    });
                }
                dispatch_passive_attack_hit(adapter,registry,attacker,victim);
            }
        }

        ScriptEvent::Respawn { e } => {
            with_script(adapter, registry, e, |script, handle, world_dyn| {
                script.on_respawn(handle, world_dyn);
            });
        }

        ScriptEvent::AttackStart { attacker, target } => {
            let target_handle = target.map(ParallelWorldAdapter::entity_to_handle);
            let t_opt = match target_handle {
                Some(h) => RSome(h),
                None => RNone,
            };
            with_script(
                adapter,
                registry,
                attacker,
                move |script, handle, world_dyn| {
                    script.on_attack_start(handle, t_opt, world_dyn);
                },
            );
            // Hero attack launch hook: every learned ability of the attacker.
            if let Some(target) = target.filter(|_| adapter.cache.hero.get(attacker).is_some()) {
                dispatch_attack_launch(adapter, registry, attacker, target);
            }
            // v3 remove_on attack (九鬼嘉隆's 海域隱身): after the hooks, which still see the status.
            use super::super::dispel;
            let ended = dispel::registry().ended_by(&adapter.cache.buffs, attacker, dispel::Act::Attack).into_iter()
                .map(|buff_id| crate::Outcome::ScriptRemoveBuff { target: attacker, buff_id }).collect();
            adapter.insert_outcomes(adapter.outcome_count(), ended);
        }

        ScriptEvent::AttackLanded {
            attacker,
            victim,
            damage,
        } => {
            let victim_handle = ParallelWorldAdapter::entity_to_handle(victim);
            // 階段 1c.3：損壞已修復 64（ScriptEvent 遷移到 1c.2）。
            with_script(adapter, registry, attacker, |script, handle, world_dyn| {
                script.on_attack_landed(handle, victim_handle, damage, world_dyn);
            });
        }

        ScriptEvent::AttackFail { attacker, victim } => {
            let victim_handle = ParallelWorldAdapter::entity_to_handle(victim);
            with_script(adapter, registry, attacker, |script, handle, world_dyn| {
                script.on_attack_fail(handle, victim_handle, world_dyn);
            });
        }

        ScriptEvent::Attacked { attacker, victim } => {
            let attacker_handle = ParallelWorldAdapter::entity_to_handle(attacker);
            with_script(adapter, registry, victim, |script, handle, world_dyn| {
                script.on_attacked(handle, attacker_handle, world_dyn);
            });
        }

        ScriptEvent::HealthGained { e, amount } => {
            // 階段 1c.3：金額已固定64。
            with_script(adapter, registry, e, |script, handle, world_dyn| {
                script.on_health_gained(handle, amount, world_dyn);
            });
        }

        ScriptEvent::ManaGained { e, amount } => {
            // 階段 1c.3：金額已固定64。
            with_script(adapter, registry, e, |script, handle, world_dyn| {
                script.on_mana_gained(handle, amount, world_dyn);
            });
        }

        ScriptEvent::SpentMana {
            caster,
            cost,
            ability_id,
        } => {
            let id_clone = ability_id.clone();
            // 階段 1c.3：成本已固定64。
            with_script(
                adapter,
                registry,
                caster,
                move |script, handle, world_dyn| {
                    script.on_spent_mana(handle, cost, (&*id_clone).into(), world_dyn);
                },
            );
        }

        ScriptEvent::HealReceived {
            target,
            amount,
            source,
        } => {
            let source_opt = match source.map(ParallelWorldAdapter::entity_to_handle) {
                Some(h) => RSome(h),
                None => RNone,
            };
            // 階段 1c.3：金額已固定64。
            with_script(
                adapter,
                registry,
                target,
                move |script, handle, world_dyn| {
                    script.on_heal_received(handle, amount, source_opt, world_dyn);
                },
            );
        }

        ScriptEvent::StateChanged {
            e,
            state_id,
            active,
        } => {
            let id_clone = state_id.clone();
            with_script(adapter, registry, e, move |script, handle, world_dyn| {
                script.on_state_changed(handle, (&*id_clone).into(), active, world_dyn);
            });
        }

        ScriptEvent::ModifierAdded { e, modifier_id } => {
            let id_clone = modifier_id.clone();
            with_script(adapter, registry, e, move |script, handle, world_dyn| {
                script.on_modifier_added(handle, (&*id_clone).into(), world_dyn);
            });
        }

        ScriptEvent::ModifierRemoved { e, modifier_id } => {
            let id_clone = modifier_id.clone();
            with_script(adapter, registry, e, move |script, handle, world_dyn| {
                script.on_modifier_removed(handle, (&*id_clone).into(), world_dyn);
            });
        }

        ScriptEvent::Order {
            e,
            order_kind,
            target,
        } => {
            let kind_clone = order_kind.clone();
            let target_abi = match target {
                SkillTarget::Entity(t) => Target::Entity(ParallelWorldAdapter::entity_to_handle(t)),
                // 階段 1c.3：SkillTarget::Point now { x：Fixed64，y：Fixed64 }（階段 1c.2）。
                SkillTarget::Point { x, y } => Target::Point(Vec2 { x, y }),
                SkillTarget::None => Target::None,
            };
            with_script(adapter, registry, e, move |script, handle, world_dyn| {
                script.on_order(handle, (&*kind_clone).into(), target_abi, world_dyn);
            });
        }

        ScriptEvent::ItemUsed { owner, item_id } => {
            let skill_id = format!("{}{}", super::ITEM_SKILL_PREFIX, item_id);
            with_script(adapter, registry, owner, move |script, handle, world_dyn| {
                script.on_skill_cast(handle, (&*skill_id).into(), Target::None, world_dyn);
            });
        }

        ScriptEvent::ItemCast { owner, item_id, target, slot, .. } => {
            // items.dll (M7): the item's generated effect, rank 1, as the owner's cast
            let Some((def, script)) = super::super::game_processor::item_script_id(&item_id)
                .and_then(|script| registry.get_ability(script)) else { return };
            if def.kind != crate::ability_meta::AbilityKind::Item || def.ability_type == AbilityType::Passive { return; }
            let level_json = def.get_level_data(1).and_then(|data| serde_json::to_string(data).ok())
                .unwrap_or_else(|| "{}".to_string());
            let target_abi = match target {
                SkillTarget::Entity(e) => Target::Entity(ParallelWorldAdapter::entity_to_handle(e)),
                SkillTarget::Point { x, y } => Target::Point(Vec2 { x, y }),
                SkillTarget::None => Target::None,
            };
            let handle = ParallelWorldAdapter::entity_to_handle(owner);
            adapter.set_event_item_slot(Some(slot));
            let mut world_dyn = world_dyn_of(adapter);
            let r = catch_unwind(AssertUnwindSafe(|| script.execute(handle, target_abi, 1, (&*level_json).into(), &mut world_dyn)));
            drop(world_dyn);
            adapter.set_event_item_slot(None);
            match r {
                Ok(abi_stable::std_types::RResult::ROk(())) => adapter.mark_cast_succeeded(),
                Ok(abi_stable::std_types::RResult::RErr(error)) => log::warn!("[scripting] item '{}' execute returned error: {}", item_id, error),
                Err(_) => log::error!("[scripting] panic in AbilityScript::execute of item {}", item_id),
            }
        }
    }
}

/// 尋找實體的“ScriptUnitTag”，並返回其“unit_id”。
fn script_id_of(cache: &ParallelAdapterCache<'_>, e: Entity) -> Option<String> {
    cache.tags.get(e).map(|t| t.unit_id.clone())
}

/// Helper：取得實體的腳本並使用（腳本、句柄、世界）呼叫「f」。
fn with_script<F>(
    adapter: &mut ParallelWorldAdapter<'_>,
    registry: &ScriptRegistry,
    entity: Entity,
    f: F,
) where
    F: FnOnce(
        &omb_script_abi::script::UnitScript_TO<'static, abi_stable::std_types::RBox<()>>,
        EntityHandle,
        &mut GameWorldDyn<'_>,
    ),
{
    let Some(uid) = adapter.projectile_script_id(entity).or_else(||script_id_of(&adapter.cache, entity)) else {
        return;
    };
    let Some(script) = registry.get(&uid) else {
        return;
    };

    let handle = ParallelWorldAdapter::entity_to_handle(entity);
    let mut world_dyn = world_dyn_of(adapter);

    let r = catch_unwind(AssertUnwindSafe(|| {
        f(script, handle, &mut world_dyn);
    }));
    drop(world_dyn);
    if let Err(_) = r {
        adapter.mark_hook_panicked();
        log::error!("[scripting] panic in hook of unit {}", uid);
    }
}

/// 建構一個“GameWorldDyn”，借用適配器進行一次鉤子呼叫。
fn world_dyn_of<'a>(adapter: &'a mut ParallelWorldAdapter<'_>) -> GameWorldDyn<'a> {
    GameWorld_TO::from_ptr(RMut::new(adapter), TD_Opaque)
}

/// Drain accepted activation and scheduled pulse records exactly once.
///
/// This is public within the runtime primarily so focused deterministic tests can
/// exercise the boundary without also running ordinary per-unit `on_tick` hooks.
pub fn drain_pending_tower_ability_callbacks(
    world: &mut World,
    registry: &ScriptRegistry,
    rng_seed: u64,
) -> TowerAbilityDispatchSummary {
    let activations = world
        .try_fetch_mut::<crate::comp::PendingTowerAbilityActivationQueue>()
        .map(|mut queue| std::mem::take(&mut queue.requests))
        .unwrap_or_default();
    let pulses = world
        .try_fetch_mut::<crate::comp::PendingTowerAbilityPulseQueue>()
        .map(|mut queue| std::mem::take(&mut queue.requests))
        .unwrap_or_default();
    if activations.is_empty() && pulses.is_empty() {
        return TowerAbilityDispatchSummary::default();
    }

    let cache = ParallelAdapterCache::new(&*world, rng_seed);
    let mut callback_outcomes = Vec::new();
    let mut reset_outcomes = Vec::new();
    let mut acknowledgements = Vec::new();
    let mut cancellations = Vec::new();
    let mut missing_towers = Vec::new();

    let pulse_random_base = activations.len() as u64;
    for (activation_ordinal, activation) in activations.into_iter().enumerate() {
        match tower_ability_record_status(
            cache.tower.get(activation.entity),
            &activation.ability_id,
            activation.activation_serial,
        ) {
            TowerAbilityRecordStatus::Match => {}
            TowerAbilityRecordStatus::MissingTower => {
                missing_towers.push((
                    activation.entity,
                    activation.ability_id,
                    activation.activation_serial,
                ));
                continue;
            }
            TowerAbilityRecordStatus::Stale => continue,
        }
        let Some(script) = script_id_of(&cache, activation.entity)
            .and_then(|unit_id| registry.get(&unit_id).map(|script| (unit_id, script)))
        else {
            cancellations.push((
                activation.entity,
                activation.ability_id,
                activation.activation_serial,
            ));
            continue;
        };
        let (unit_id, script) = script;
        let mut adapter = ParallelWorldAdapter::new_with_random_ordinal(
            &cache,
            activation.entity,
            activation_ordinal as u64,
        );
        let access_adapter = ParallelTowerActiveAbilityAccess::new(&cache);
        let handle = ParallelWorldAdapter::entity_to_handle(activation.entity);
        let mut world_dyn = world_dyn_of(&mut adapter);
        let access_dyn = active_ability_access_dyn_of(&access_adapter);
        let result = catch_unwind(AssertUnwindSafe(|| {
            script.on_tower_ability_activate_with_access(
                handle,
                activation.ability_id.as_str().into(),
                &access_dyn,
                &mut world_dyn,
            );
        }));
        drop(access_dyn);
        drop(world_dyn);
        if result.is_err() {
            log::error!(
                "[scripting] panic in on_tower_ability_activate of {}",
                unit_id
            );
        }
        callback_outcomes.extend(adapter.finish());
        reset_outcomes.extend(access_adapter.finish());
    }

    for (pulse_ordinal, pulse) in pulses.into_iter().enumerate() {
        match tower_ability_record_status(
            cache.tower.get(pulse.entity),
            &pulse.ability_id,
            pulse.activation_serial,
        ) {
            TowerAbilityRecordStatus::Match => {}
            TowerAbilityRecordStatus::MissingTower => {
                missing_towers.push((pulse.entity, pulse.ability_id, pulse.activation_serial));
                continue;
            }
            TowerAbilityRecordStatus::Stale => continue,
        }
        let Some(script) = script_id_of(&cache, pulse.entity)
            .and_then(|unit_id| registry.get(&unit_id).map(|script| (unit_id, script)))
        else {
            cancellations.push((pulse.entity, pulse.ability_id, pulse.activation_serial));
            continue;
        };
        let (unit_id, script) = script;
        let mut adapter = ParallelWorldAdapter::new_with_random_ordinal(
            &cache,
            pulse.entity,
            pulse_random_base + pulse_ordinal as u64,
        );
        let access_adapter = ParallelTowerActiveAbilityAccess::new(&cache);
        let handle = ParallelWorldAdapter::entity_to_handle(pulse.entity);
        let mut world_dyn = world_dyn_of(&mut adapter);
        let access_dyn = active_ability_access_dyn_of(&access_adapter);
        let result = catch_unwind(AssertUnwindSafe(|| {
            script.on_tower_ability_pulse_with_access(
                handle,
                pulse.ability_id.as_str().into(),
                pulse.pulse_index,
                &access_dyn,
                &mut world_dyn,
            )
        }));
        drop(access_dyn);
        drop(world_dyn);
        let consumed = match result {
            Ok(consumed) => consumed,
            Err(_) => {
                log::error!("[scripting] panic in on_tower_ability_pulse of {}", unit_id);
                false
            }
        };
        callback_outcomes.extend(adapter.finish());
        reset_outcomes.extend(access_adapter.finish());
        acknowledgements.push((
            pulse.entity,
            pulse.ability_id,
            pulse.activation_serial,
            consumed,
        ));
    }
    drop(cache);

    missing_towers.sort_by(|a, b| {
        (a.0.id(), a.0.gen().id(), a.2, &a.1).cmp(&(b.0.id(), b.0.gen().id(), b.2, &b.1))
    });
    missing_towers.dedup_by(|a, b| a.0 == b.0 && a.1 == b.1 && a.2 == b.2);
    let missing_tower_diagnostics = missing_towers.len();
    for (entity, ability_id, activation_serial) in missing_towers {
        log::warn!(
            "[scripting] dropped tower active ability `{}` serial {} for {:?}: tower missing",
            ability_id,
            activation_serial,
            entity
        );
    }

    for (entity, ability_id, activation_serial, consumed) in acknowledgements {
        crate::runtime::native::game_processor::acknowledge_tower_ability_pulse(
            world,
            entity,
            &ability_id,
            activation_serial,
            consumed,
        );
    }

    for (entity, ability_id, activation_serial) in cancellations {
        let cancelled = crate::runtime::native::game_processor::cancel_tower_active_ability(
            world,
            entity,
            &ability_id,
            activation_serial,
        );
        if cancelled {
            log::warn!(
                "[scripting] cancelled tower active ability `{}` serial {} for {:?}: tower script missing",
                ability_id,
                activation_serial,
                entity
            );
        }
    }

    // Backswing resets must be visible before the next ordinary tower attack
    // scheduler. Other script mutations retain the normal outcome pipeline.
    for outcome in reset_outcomes {
        if let crate::comp::Outcome::ScriptSetAsdCount { entity, asd_count } = outcome {
            if let Some(attack) = world
                .write_storage::<crate::comp::TAttack>()
                .get_mut(entity)
            {
                attack.asd_count = asd_count;
            }
        }
    }
    if !callback_outcomes.is_empty() {
        if let Some(mut outcomes) = world.try_fetch_mut::<Vec<crate::comp::Outcome>>() {
            outcomes.extend(callback_outcomes);
        }
    }

    TowerAbilityDispatchSummary {
        missing_tower_diagnostics,
    }
}

/// Compatibility name retained for focused callback tests. Runtime runners use
/// `drain_pending_tower_ability_callbacks` to make the phase boundary explicit.
pub fn dispatch_tower_ability_callbacks(
    world: &mut World,
    registry: &ScriptRegistry,
    rng_seed: u64,
) -> TowerAbilityDispatchSummary {
    drain_pending_tower_ability_callbacks(world, registry, rng_seed)
}

#[derive(Copy, Clone, Debug, Default, PartialEq, Eq)]
pub struct TowerAbilityDispatchSummary {
    pub missing_tower_diagnostics: usize,
}

#[derive(Copy, Clone, Debug, PartialEq, Eq)]
enum TowerAbilityRecordStatus {
    Match,
    MissingTower,
    Stale,
}

fn tower_ability_record_status(
    tower: Option<&crate::comp::Tower>,
    ability_id: &str,
    activation_serial: u32,
) -> TowerAbilityRecordStatus {
    let Some(tower) = tower else {
        return TowerAbilityRecordStatus::MissingTower;
    };
    if tower.active_ability.as_ref().is_some_and(|state| {
        state.ability_id == ability_id && state.activation_serial == activation_serial
    }) {
        TowerAbilityRecordStatus::Match
    } else {
        TowerAbilityRecordStatus::Stale
    }
}

fn cooldown_dyn_of<'a>(
    adapter: &'a mut ParallelTowerCooldownAccess<'_>,
) -> TowerCooldownAccessDyn<'a> {
    TowerCooldownAccess_TO::from_ptr(RMut::new(adapter), TD_Opaque)
}

fn active_ability_access_dyn_of<'a>(
    adapter: &'a ParallelTowerActiveAbilityAccess<'_>,
) -> TowerActiveAbilityAccessDyn<'a> {
    TowerActiveAbilityAccess_TO::from_ptr(RRef::new(adapter), TD_Opaque)
}

#[cfg(test)]
mod tests {
    use super::{tower_ability_record_status, TowerAbilityRecordStatus};

    #[test]
    fn a_cast_with_a_target_also_publishes_where_it_landed() {
        use super::{publish_successful_cast_facts, ScriptCastFactOrder, ScriptVisualEvent, ScriptVisualEventKind};
        use crate::runtime::ObservableFact;
        use specs::{Builder, World, WorldExt};
        let mut world = World::new();
        world.insert(crate::runtime::ObservableFactBuffer::default());
        world.insert(crate::runtime::ProjectionPolicyRegistry::secure_defaults());
        world.insert(ScriptCastFactOrder::default());
        let caster = world.create_entity().build();
        let victim = world.create_entity().build();
        let cast = |target: Option<specs::Entity>, point: Option<(i64, i64)>| {
            let mut event = ScriptVisualEvent::new(ScriptVisualEventKind::SkillCast, caster, 9);
            event.skill_id = Some("c17_aurora_guard".into());
            event.ability_rank = 2;
            event.secondary = target;
            event.target_point = point;
            event
        };
        publish_successful_cast_facts(&world, &mut [cast(Some(victim), None), cast(None, Some((2048, -1024))), cast(None, None)]);
        let facts = world.read_resource::<crate::runtime::ObservableFactBuffer>().drain_ordered().unwrap();
        let targets: Vec<_> = facts.iter().filter_map(|fact| match fact.fact {
            ObservableFact::AbilityTarget { source, rank, target, point, .. } => Some((source, rank, target, point)),
            _ => None,
        }).collect();
        let (caster_id, victim_id) = (crate::runtime::canonical_entity_id(caster), crate::runtime::canonical_entity_id(victim));
        assert_eq!(targets, vec![(caster_id, 2, Some(victim_id), None), (caster_id, 2, None, Some((2048, -1024)))],
            "a unit and a ground point each land; a self cast has nowhere else");
        assert_eq!(facts.iter().filter(|fact| matches!(fact.fact, ObservableFact::Ability { .. })).count(), 3, "every cast is still published");
        let mut keys: Vec<_> = facts.iter().map(|fact| fact.key.local_ordinal).collect();
        keys.dedup();
        assert_eq!(keys.len(), facts.len(), "each fact has its own ordinal");
    }

    #[test]
    fn parallel_tower_tick_panic_diagnostic_names_the_dispatched_hook() {
        let source = include_str!("dispatch.rs");
        assert!(source.contains(concat!("panic in on_tower", "_tick of")));
        assert!(!source.contains(concat!("panic in on_", "tick of")));
    }

    #[test]
    fn tower_ability_dispatch_classifies_missing_tower_for_one_shot_diagnostic() {
        assert_eq!(
            tower_ability_record_status(None, "test_active", 7),
            TowerAbilityRecordStatus::MissingTower
        );
    }
}

#[cfg(test)]
mod worker_pool_ownership {
    use super::run_script_dispatch;
    use abi_stable::sabi_trait::prelude::TD_Opaque;
    use abi_stable::std_types::RStr;
    use omb_script_abi::script::{UnitScript, UnitScript_TO};
    use omb_script_abi::types::{EntityHandle, Fixed64};
    use omb_script_abi::world::GameWorldDyn;
    use crate::runtime::{OwnedEcsPool, ScriptRegistry, ScriptUnitTag, StateInitializer};
    use rayon::ThreadPoolBuilder;
    use specs::{Builder, WorldExt};
    use std::collections::HashSet;
    use std::sync::{Arc, Mutex};

    struct Hit {
        workers: Option<usize>,
        on_pool: Option<usize>,
        thread: std::thread::ThreadId,
    }

    struct PoolProbe {
        pool: Arc<rayon::ThreadPool>,
        hits: Arc<Mutex<Vec<Hit>>>,
    }

    impl UnitScript for PoolProbe {
        fn unit_id(&self) -> RStr<'_> {
            "pool_probe".into()
        }

        fn on_tick(&self, _: EntityHandle, _: Fixed64, _: &mut GameWorldDyn<'_>) {
            let on_pool = self.pool.current_thread_index();
            // Outside this pool, current_num_threads() would initialize the global pool.
            let workers = on_pool.map(|_| rayon::current_num_threads());
            self.hits.lock().expect("probe lock").push(Hit {
                workers,
                on_pool,
                thread: std::thread::current().id(),
            });
        }
    }

    struct HeroProbe;
    impl UnitScript for HeroProbe {
        fn unit_id(&self) -> RStr<'_> { "hero_probe".into() }
    }

    #[test]
    fn hero_unit_scripts_bind_by_content_id_once_per_life_and_skip_unscripted_heroes() {
        use crate::runtime::{MobaMatch, SingleLaneConfig};
        let pool = StateInitializer::create_thread_pool();
        let mut world = StateInitializer::setup_campaign_ecs_world(&pool);
        crate::runtime::setup_single_lane_match(&mut world, SingleLaneConfig::default()).unwrap();
        let heroes: Vec<_> = world.read_resource::<MobaMatch>().heroes.iter().filter_map(|slot| slot.entity).collect();
        let scripted = heroes[0];
        let content = world.read_storage::<crate::comp::Unit>().get(scripted).unwrap().id.clone();
        let mut registry = ScriptRegistry::new();
        super::bind_hero_unit_scripts(&mut world, &registry);
        assert!(world.read_storage::<ScriptUnitTag>().get(scripted).is_none(), "empty registry binds nothing");
        registry.insert_unit_for_test(content.clone(), UnitScript_TO::from_value(HeroProbe, TD_Opaque));
        super::bind_hero_unit_scripts(&mut world, &registry);
        assert_eq!(world.read_storage::<ScriptUnitTag>().get(scripted).map(|tag| tag.unit_id.clone()), Some(content.clone()));
        for other in &heroes[1..] {
            let id = world.read_storage::<crate::comp::Unit>().get(*other).unwrap().id.clone();
            assert_eq!(world.read_storage::<ScriptUnitTag>().get(*other).is_some(), id == content, "only heroes with a script");
        }
        // An explicit detach of a considered life is respected.
        world.write_storage::<ScriptUnitTag>().remove(scripted);
        super::bind_hero_unit_scripts(&mut world, &registry);
        assert!(world.read_storage::<ScriptUnitTag>().get(scripted).is_none(), "bound once per life");
        // A replacement life (new entity) is bound on the next dispatch; the old one is gone.
        let hero = world.read_storage::<crate::comp::Hero>().get(scripted).unwrap().clone();
        let unit = world.read_storage::<crate::comp::Unit>().get(scripted).unwrap().clone();
        world.delete_entity(scripted).unwrap();
        world.maintain();
        let next = world.create_entity().with(hero).with(unit).build();
        super::bind_hero_unit_scripts(&mut world, &registry);
        assert_eq!(world.read_storage::<ScriptUnitTag>().get(next).map(|tag| tag.unit_id.clone()), Some(content));
    }

    fn scoped_pool() -> Arc<rayon::ThreadPool> {
        Arc::new(
            ThreadPoolBuilder::new()
                .num_threads(2)
                .thread_name(|index| format!("script-budget-{index}"))
                .build()
                .expect("scoped script pool"),
        )
    }

    fn dispatch_probes(pool: &Arc<rayon::ThreadPool>, tagged: usize, mana: bool) -> Vec<Hit> {
        let mut world = StateInitializer::setup_standard_ecs_world(pool);
        {
            let stored = world.read_resource::<OwnedEcsPool>();
            assert!(Arc::ptr_eq(pool, &stored.0));
        }
        let hits = Arc::new(Mutex::new(Vec::new()));
        let mut registry = ScriptRegistry::new();
        registry.insert_unit_for_test(
            "pool_probe",
            UnitScript_TO::from_value(
                PoolProbe {
                    pool: Arc::clone(pool),
                    hits: Arc::clone(&hits),
                },
                TD_Opaque,
            ),
        );
        for _ in 0..tagged {
            world
                .create_entity()
                .with(ScriptUnitTag {
                    unit_id: "pool_probe".to_string(),
                })
                .build();
        }
        if mana {
            let mut hero = crate::comp::Hero::new("probe".into(), "Probe".into(), String::new());
            hero.mana_pool = Some(
                crate::runtime::ability_runtime::ManaPool::full(omoba_sim::Fixed64::from_i32(100))
                    .expect("mana pool"),
            );
            world.create_entity().with(hero).build();
        }
        run_script_dispatch(&mut world, &registry, 3, Fixed64::ZERO);
        let collected = {
            let mut guard = hits.lock().expect("probe lock");
            let collected: Vec<Hit> = guard.drain(..).collect();
            collected
        };
        collected
    }

    #[test]
    fn parallel_on_tick_uses_world_pool() {
        let pool = scoped_pool();
        let hits = dispatch_probes(&pool, 4, false);
        assert_eq!(hits.len(), 4);
        let pool_threads: HashSet<_> = pool
            .broadcast(|_| std::thread::current().id())
            .into_iter()
            .collect();
        assert_eq!(pool_threads.len(), pool.current_num_threads());
        for hit in &hits {
            let index = hit.on_pool.expect("on_tick ran on the world pool");
            assert!(index < pool.current_num_threads());
            assert_eq!(hit.workers, Some(pool.current_num_threads()));
            assert!(pool_threads.contains(&hit.thread));
        }
    }

    #[test]
    fn managed_on_tick_uses_world_pool() {
        let pool = scoped_pool();
        let hits = dispatch_probes(&pool, 1, true);
        assert_eq!(hits.len(), 1);
        assert!(hits[0].on_pool.is_some());
        assert_eq!(hits[0].workers, Some(pool.current_num_threads()));
    }
}

#[cfg(test)]
mod effect_batch_tests {
    use super::*;
    use crate::comp::{Faction, FactionType, Outcome};
    use specs::WorldExt;

    #[test]
    fn an_executed_ability_carries_its_id_the_cast_point_at_the_casters_rank_and_whether_it_toggles() {
        use abi_stable::std_types::RSlice;
        use omb_script_abi::ext::{event_ability_attr as name, op, ExtArg as A, ExtValue as V};
        use omb_script_abi::world::GameWorld;
        use abi_stable::std_types::{RResult, RResult::ROk, RString};
        use specs::Builder;
        struct Silent(String);
        impl omb_script_abi::ability::AbilityScript for Silent {
            fn ability_id(&self) -> RStr<'_> { RStr::from_str(&self.0) }
            fn execute(&self, _: EntityHandle, _: omb_script_abi::types::Target, _: u8, _: RStr<'_>,
                _: &mut omb_script_abi::world::GameWorldDyn<'_>) -> RResult<(), RString> { ROk(()) }
        }
        let pool = crate::runtime::StateInitializer::create_thread_pool();
        let mut world = crate::runtime::StateInitializer::setup_campaign_ecs_world(&pool);
        let level = |cast: f32| serde_json::json!({"cooldown": 1, "mana_cost": 0, "cast_time": cast});
        let def = |id: &str, kind: &str| -> crate::ability_meta::AbilityDef { serde_json::from_value(serde_json::json!({
            "id": id, "name": id, "ability_type": kind, "target_type": "none", "max_level": 3,
            "levels": {"1": level(0.25), "2": level(0.5), "3": level(0.75)},
        })).unwrap() };
        let mut scripts = crate::runtime::ScriptRegistry::new();
        // A catalog item with a generated script, registered as a toggle (怒雷之書's kind).
        let (item_id, item_script) = omoba_template_ids::MOBA_ITEM_CATALOG.iter()
            .find_map(|item| crate::runtime::game_processor::item_script_id(item.id).map(|script| (item.id, script))).unwrap();
        for d in [def("strike", "active"), def("stance", "toggle"), def("finale", "ultimate"), def(item_script, "toggle")] {
            let script = Silent(d.id.clone());
            scripts.insert_ability_for_test(d, omb_script_abi::ability::AbilityScript_TO::from_value(
                script, abi_stable::sabi_trait::prelude::TD_Opaque));
        }
        let mut hero = crate::comp::Hero::new("h".into(), "h".into(), String::new());
        hero.ability_levels.insert("strike".into(), 2);
        let caster = world.create_entity().with(hero).with(crate::comp::Pos(Vec2::new(Fixed64::from_i32(3), Fixed64::from_i32(4)))).build();
        let cache = ParallelAdapterCache::new(&world, 1);
        let cursor = Vec2::new(Fixed64::from_i32(40), Fixed64::from_i32(-7));
        assert_eq!(executed_ability(&cache, &scripts, &caster, "strike", Some(cursor)).point, cursor, "a point cast: its point");
        let strike = executed_ability(&cache, &scripts, &caster, "strike", None);
        assert_eq!(strike.point, Vec2::new(Fixed64::from_i32(3), Fixed64::from_i32(4)), "no target: the caster's position");
        assert_eq!((strike.cast_point, strike.toggle), (Fixed64::from_raw(512), false), "rank 2: 0.5 s");
        let stance = executed_ability(&cache, &scripts, &caster, "stance", None);
        assert_eq!((stance.cast_point, stance.toggle), (Fixed64::from_raw(256), true), "unlearned reads rank 1");
        let item = executed_ability(&cache, &scripts, &caster, "item:blink", None);
        assert_eq!((item.id.as_str(), item.cast_point, item.toggle), ("item:blink", Fixed64::ZERO, false));
        let mut adapter = ParallelWorldAdapter::new(&cache, caster);
        let read = |adapter: &mut ParallelWorldAdapter<'_>, attr: &str|
            adapter.ext(op::EVENT_ABILITY_ATTR, RSlice::from_slice(&[A::Str(attr.into())])).into_result();
        assert_eq!(read(&mut adapter, name::ID), Ok(V::None), "outside an on_ability_executed call");
        adapter.event_ability = Some(strike);
        assert_eq!(read(&mut adapter, name::ID), Ok(V::Str("strike".into())));
        assert_eq!(read(&mut adapter, name::CAST_POINT), Ok(V::Num(Fixed64::from_raw(512))));
        assert_eq!(read(&mut adapter, name::IS_TOGGLE), Ok(V::Bool(false)));
        assert_eq!(read(&mut adapter, name::POINT), Ok(V::Point(Vec2::new(Fixed64::from_i32(3), Fixed64::from_i32(4)))));
        assert!(read(&mut adapter, "mana").is_err());
        // v3 tags (op EVENT_ABILITY_TAG): an item reads its generated script's kind.
        let tag = |adapter: &mut ParallelWorldAdapter<'_>, tag: &str|
            adapter.ext(op::EVENT_ABILITY_TAG, RSlice::from_slice(&[A::Str(tag.into())])).into_result();
        use omb_script_abi::ext::ability_tag as t;
        let tags = |adapter: &mut ParallelWorldAdapter<'_>| [t::ULTIMATE, t::TOGGLE, t::PASSIVE, t::ITEM, t::NO_CAST_TRIGGER]
            .map(|name| tag(adapter, name) == Ok(V::Bool(true)));
        assert_eq!(tags(&mut adapter), [false; 5], "strike carries none");
        adapter.event_ability = Some(executed_ability(&cache, &scripts, &caster, "finale", None));
        assert_eq!(tags(&mut adapter), [true, false, false, false, false]);
        adapter.event_ability = Some(executed_ability(&cache, &scripts, &caster, &format!("item:{item_id}"), None));
        assert_eq!(tags(&mut adapter), [false, true, false, true, false], "a toggle item");
        assert_eq!(read(&mut adapter, name::IS_TOGGLE), Ok(V::Bool(true)));
        adapter.event_ability = Some(item);
        assert_eq!(tags(&mut adapter), [false, false, false, true, false], "an item without a script");
        assert!(tag(&mut adapter, "basic").is_err(), "an unknown tag fails loudly");
        adapter.event_ability = None;
        assert_eq!(tag(&mut adapter, t::ITEM), Ok(V::Bool(false)), "outside an on_ability_executed call");
    }

    #[test]
    fn a_caster_turns_to_what_it_casts_at_when_the_windup_starts_and_keeps_its_facing_otherwise() {
        use abi_stable::std_types::{RResult, RResult::{RErr, ROk}, RString};
        use specs::Builder;
        struct Script(String, bool);
        impl omb_script_abi::ability::AbilityScript for Script {
            fn ability_id(&self) -> RStr<'_> { RStr::from_str(&self.0) }
            fn execute(&self, _: EntityHandle, _: omb_script_abi::types::Target, _: u8, _: RStr<'_>,
                _: &mut omb_script_abi::world::GameWorldDyn<'_>) -> RResult<(), RString> {
                if self.1 { ROk(()) } else { RErr("refused".into()) }
            }
        }
        let def = |id: &str, target: &str, cast: f32| -> crate::ability_meta::AbilityDef { serde_json::from_value(serde_json::json!({
            "id": id, "name": id, "ability_type": "active", "target_type": target, "max_level": 1,
            "levels": {"1": {"cooldown": 0, "mana_cost": 0, "cast_time": cast, "range": 5000}},
        })).unwrap() };
        let mut scripts = crate::runtime::ScriptRegistry::new();
        for (d, works) in [(def("windup", "point", 0.5), true), (def("instant", "point", 0.0), true),
            (def("refused", "point", 0.0), false), (def("self", "none", 0.0), true)] {
            let script = Script(d.id.clone(), works);
            scripts.insert_ability_for_test(d, omb_script_abi::ability::AbilityScript_TO::from_value(
                script, abi_stable::sabi_trait::prelude::TD_Opaque));
        }
        let pool = crate::runtime::StateInitializer::create_thread_pool();
        let mut world = crate::runtime::StateInitializer::setup_campaign_ecs_world(&pool);
        world.insert(super::super::super::cast_windup::FormalCastRules);
        let mut hero = crate::comp::Hero::new("h".into(), "h".into(), String::new());
        for id in ["windup", "instant", "refused", "self"] { hero.ability_levels.insert(id.into(), 1); }
        let start = omoba_sim::Angle::from_ticks(123);
        let caster = world.create_entity().with(hero).with(crate::comp::Pos(Vec2::ZERO))
            .with(crate::comp::Facing(start))
            .with(crate::comp::CProperty { hp: Fixed64::ONE, mhp: Fixed64::ONE, msd: Fixed64::ZERO, def_physic: Fixed64::ZERO, def_magic: Fixed64::ZERO })
            .build();
        let mut cast = |skill: &str, target: SkillTarget, dt: Fixed64| {
            world.write_resource::<ScriptEventQueue>().push(ScriptEvent::SkillCast { caster, skill_id: skill.into(), target, vector_end: None });
            run_script_dispatch(&mut world, &scripts, 1, dt);
            world.read_storage::<crate::comp::Facing>().get(caster).unwrap().0
        };
        let point = |x: i32, y: i32| SkillTarget::Point { x: Fixed64::from_i32(x), y: Fixed64::from_i32(y) };
        let toward = |x: i32, y: i32| omoba_sim::trig::atan2(Fixed64::from_i32(y), Fixed64::from_i32(x));
        assert_eq!(cast("refused", point(0, 100), Fixed64::ZERO), start, "a refused cast does not turn");
        assert_eq!(cast("self", SkillTarget::None, Fixed64::ZERO), start, "a cast with no target keeps the facing");
        assert_eq!(cast("instant", point(0, 0), Fixed64::ZERO), start, "a point under the caster has no direction");
        assert_eq!(cast("instant", point(100, 100), Fixed64::ZERO), toward(100, 100), "no windup: turns when it succeeds");
        assert_eq!(cast("windup", point(-100, 0), Fixed64::ZERO), toward(-100, 0), "a windup turns when it starts, before the effect");
    }

    #[test]
    fn an_effect_hook_may_spawn_and_buff_its_summon_but_a_refused_batch_releases_the_reservation() {
        let pool = crate::runtime::StateInitializer::create_thread_pool();
        let world = crate::runtime::StateInitializer::setup_campaign_ecs_world(&pool);
        let cache = ParallelAdapterCache::new(&world, 1);
        let reserve = || {
            let entity = cache.entities.create();
            let spawn = Outcome::SpawnSummoned { entity, pos: omoba_sim::Vec2::ZERO, unit_id: "dummy".into(), owner: entity,
                faction: Faction::new(FactionType::Player, 1), player_owner: None, duration: Fixed64::ONE };
            (entity, spawn)
        };
        let buff = |target| Outcome::AddBuff { target, buff_id: "fire_field".into(), duration: Fixed64::ONE, payload: serde_json::Value::Null.into() };
        let (kept, spawn) = reserve();
        assert_eq!(effect_batch(&cache, vec![spawn, buff(kept)]).map(|rows| rows.len()), Some(2), "spawn, then its status");
        let (refused, spawn) = reserve();
        let charge = Outcome::ScriptStartCooldown { entity: refused, ability_id: "x".into(), duration: Fixed64::ONE };
        assert!(effect_batch(&cache, vec![spawn, charge]).is_none(), "never charges");
        drop(cache);
        let mut world = world;
        world.maintain();
        assert!(world.entities().is_alive(kept) && !world.entities().is_alive(refused), "the refused reservation is released");
    }
}

#[cfg(test)]
mod item_windup_tests {
    use super::*;
    use crate::runtime::native::comp::{CProperty, Faction, FactionType, Pos};
    use specs::{Builder, WorldExt};
    use std::sync::{Arc, Mutex};

    struct Sword(String, Arc<Mutex<Vec<(u64, &'static str)>>>, Arc<Mutex<u64>>);
    impl omb_script_abi::ability::AbilityScript for Sword {
        fn ability_id(&self) -> RStr<'_> { RStr::from_str(&self.0) }
        fn execute(&self, _: EntityHandle, _: omb_script_abi::types::Target, _: u8, _: RStr<'_>,
            _: &mut omb_script_abi::world::GameWorldDyn<'_>) -> abi_stable::std_types::RResult<(), abi_stable::std_types::RString> {
            let tick = *self.2.lock().unwrap();
            self.1.lock().unwrap().push((tick, "execute"));
            abi_stable::std_types::RResult::ROk(())
        }
        fn on_phase_start(&self, _: EntityHandle, _: omb_script_abi::types::Target, _: u8, _: &mut omb_script_abi::world::GameWorldDyn<'_>) -> bool {
            let tick = *self.2.lock().unwrap();
            self.1.lock().unwrap().push((tick, "phase_start"));
            true
        }
    }

    /// One use of a catalog item given a 0.05 s cast point (3 ticks at 60 Hz) over ticks 1..=8:
    /// `disturb` runs before each tick's dispatch. What the script saw, with the tick.
    fn run(interruptible: bool, disturb: impl Fn(&mut World, Entity, u64)) -> Vec<(u64, &'static str)> {
        let (item_id, script) = omoba_template_ids::MOBA_ITEM_CATALOG.iter()
            .find_map(|item| crate::runtime::game_processor::item_script_id(item.id).map(|script| (item.id, script))).unwrap();
        let mut world = crate::runtime::StateInitializer::setup_campaign_ecs_world(&crate::runtime::StateInitializer::create_thread_pool());
        let dt = Fixed64::from_raw(17);
        world.insert(crate::runtime::native::comp::DeltaTime(dt));
        crate::runtime::game_processor::TEST_ITEM_CASTS.with(|casts| casts.borrow_mut().insert(item_id.to_owned(),
            omoba_template_ids::MobaItemCastConst { point: Fixed64::from_raw(51), interruptible }));
        let owner = world.create_entity().with(Pos(Vec2::ZERO))
            .with(CProperty { hp: Fixed64::ONE, mhp: Fixed64::ONE, msd: Fixed64::ZERO, def_physic: Fixed64::ZERO, def_magic: Fixed64::ZERO })
            .with(Faction::new(FactionType::Player, 1)).build();
        let (seen, clock) = (Arc::new(Mutex::new(Vec::new())), Arc::new(Mutex::new(0)));
        let mut registry = crate::runtime::ScriptRegistry::new();
        let level = serde_json::json!({"cooldown": 1, "mana_cost": 0, "cast_time": 0});
        registry.insert_ability_for_test(serde_json::from_value(serde_json::json!({ "id": script, "name": script, "kind": "item",
            "ability_type": "active", "target_type": "none", "max_level": 1, "levels": {"1": level} })).unwrap(),
            omb_script_abi::ability::AbilityScript_TO::from_value(Sword(script.to_owned(), seen.clone(), clock.clone()), abi_stable::sabi_trait::prelude::TD_Opaque));
        let cast = || ScriptEvent::ItemCast { owner, owner_pid: 1, slot: 0, item_id: item_id.to_owned(), target: SkillTarget::None, released: false };
        world.write_resource::<ScriptEventQueue>().push(cast());
        for tick in 1..=8u64 {
            world.write_resource::<crate::runtime::Tick>().0 = tick;
            *clock.lock().unwrap() = tick;
            disturb(&mut world, owner, tick);
            // a second use while the first waits is not started
            if tick == 2 { world.write_resource::<ScriptEventQueue>().push(cast()); }
            crate::runtime::run_script_dispatch(&mut world, &registry, 1, dt);
            crate::runtime::cast_windup::anchor_started_windups(&world);
        }
        let seen = seen.lock().unwrap().clone();
        seen
    }

    /// item.active.cast.interruptible（千里大劍）: an item cast point runs the item's on_phase_start
    /// when ordered and its effect once the point has passed (51/17 = 3 ticks later), once; an
    /// interruptible one ends unreleased on a stun, a mute, moving or a new order, a plain one
    /// goes on through all of them; death ends either.
    #[test]
    fn an_item_cast_point_releases_late_and_only_an_interruptible_one_gives_way() {
        let released = vec![(1, "phase_start"), (4, "execute")];
        let started = vec![(1, "phase_start")];
        let nothing = |_: &mut World, _: Entity, _: u64| {};
        assert_eq!(run(true, nothing), released);
        assert_eq!(run(false, nothing), released);
        let stun = |world: &mut World, owner: Entity, tick: u64| if tick == 3 {
            world.write_resource::<crate::runtime::BuffStore>().add(owner, "stun", Fixed64::from_i32(5), serde_json::json!({}));
        };
        let mute = |world: &mut World, owner: Entity, tick: u64| if tick == 3 {
            world.write_resource::<crate::runtime::BuffStore>().add(owner, "mute", Fixed64::from_i32(5), serde_json::json!({}));
        };
        let step = |world: &mut World, owner: Entity, tick: u64| if tick == 3 {
            world.write_storage::<Pos>().get_mut(owner).unwrap().0 = Vec2::new(Fixed64::ONE, Fixed64::ZERO);
        };
        let order = |world: &mut World, owner: Entity, tick: u64| if tick == 3 {
            crate::runtime::cast_windup::cancel(world, owner);
        };
        let death = |world: &mut World, owner: Entity, tick: u64| if tick == 3 {
            world.write_storage::<CProperty>().get_mut(owner).unwrap().hp = Fixed64::ZERO;
        };
        for (name, disturb) in [("stun", &stun as &dyn Fn(&mut World, Entity, u64)), ("mute", &mute), ("move", &step), ("order", &order)] {
            assert_eq!(run(true, disturb), started, "interruptible, {name}");
            assert_eq!(run(false, disturb), released, "plain, {name}");
        }
        assert_eq!(run(true, death), started);
        assert_eq!(run(false, death), started);
    }
}

#[cfg(test)]
mod item_turn_tests {
    use super::*;
    use crate::runtime::native::comp::{CProperty, Facing, Faction, FactionType, Pos};
    use specs::{Builder, WorldExt};

    struct Quiet(String);
    impl omb_script_abi::ability::AbilityScript for Quiet {
        fn ability_id(&self) -> RStr<'_> { RStr::from_str(&self.0) }
        fn execute(&self, _: EntityHandle, _: omb_script_abi::types::Target, _: u8, _: RStr<'_>,
            _: &mut omb_script_abi::world::GameWorldDyn<'_>) -> abi_stable::std_types::RResult<(), abi_stable::std_types::RString> {
            abi_stable::std_types::RResult::ROk(())
        }
    }

    /// A point item turns its user to the point when its cast point starts, as an ability windup
    /// does (巨龍's breath leaves along the user's facing when it releases); an instant one when
    /// its use succeeds.
    #[test]
    fn a_point_item_turns_its_user_to_the_point() {
        let (item_id, script) = omoba_template_ids::MOBA_ITEM_CATALOG.iter()
            .find_map(|item| crate::runtime::game_processor::item_script_id(item.id).map(|script| (item.id, script))).unwrap();
        for windup in [true, false] {
            let mut world = crate::runtime::StateInitializer::setup_campaign_ecs_world(&crate::runtime::StateInitializer::create_thread_pool());
            let dt = Fixed64::from_raw(17);
            world.insert(crate::runtime::native::comp::DeltaTime(dt));
            crate::runtime::game_processor::TEST_ITEM_CASTS.with(|casts| {
                let mut casts = casts.borrow_mut();
                if windup { casts.insert(item_id.to_owned(), omoba_template_ids::MobaItemCastConst { point: Fixed64::from_raw(512), interruptible: false }); }
                else { casts.remove(item_id); }
            });
            let owner = world.create_entity().with(Pos(Vec2::ZERO)).with(Facing(omoba_sim::Angle::ZERO))
                .with(CProperty { hp: Fixed64::ONE, mhp: Fixed64::ONE, msd: Fixed64::ZERO, def_physic: Fixed64::ZERO, def_magic: Fixed64::ZERO })
                .with(Faction::new(FactionType::Player, 1)).build();
            let mut registry = crate::runtime::ScriptRegistry::new();
            let level = serde_json::json!({"cooldown": 1, "mana_cost": 0, "cast_time": 0});
            registry.insert_ability_for_test(serde_json::from_value(serde_json::json!({ "id": script, "name": script, "kind": "item",
                "ability_type": "active", "target_type": "point", "max_level": 1, "levels": {"1": level} })).unwrap(),
                omb_script_abi::ability::AbilityScript_TO::from_value(Quiet(script.to_owned()), abi_stable::sabi_trait::prelude::TD_Opaque));
            let point = Vec2::new(Fixed64::ZERO, Fixed64::from_i32(500));
            world.write_resource::<ScriptEventQueue>().push(ScriptEvent::ItemCast { owner, owner_pid: 1, slot: 0, item_id: item_id.to_owned(),
                target: SkillTarget::Point { x: point.x, y: point.y }, released: false });
            world.write_resource::<crate::runtime::Tick>().0 = 1;
            crate::runtime::run_script_dispatch(&mut world, &registry, 1, dt);
            let facing = world.read_storage::<Facing>().get(owner).unwrap().0;
            assert_eq!(Some(facing), crate::runtime::native::moba_match::direction_angle(Vec2::ZERO, point), "windup {windup}");
        }
        crate::runtime::game_processor::TEST_ITEM_CASTS.with(|casts| casts.borrow_mut().remove(item_id));
    }
}

#[cfg(test)]
mod unit_or_point_cast_tests {
    use super::*;
    use crate::runtime::native::comp::{CProperty, Pos};
    use specs::{Builder, WorldExt};

    /// A hero ability with `target_type = "unit_or_point"` (A06D, C10W, A32T...): its windup takes a
    /// ground point as a point cast does and a living unit as a unit cast does, each in range; no
    /// target is refused.
    #[test]
    fn a_unit_or_point_ability_windup_takes_a_unit_or_a_point() {
        use super::super::super::command_outcome as code;
        let def: crate::ability_meta::AbilityDef = serde_json::from_value(serde_json::json!({
            "id": "either", "name": "either", "ability_type": "active", "target_type": "unit_or_point", "max_level": 1,
            "levels": {"1": {"cooldown": 0, "mana_cost": 0, "cast_time": 0.3, "range": 600}} })).unwrap();
        assert_eq!(def.target_type, crate::ability_meta::TargetType::UnitOrPoint);
        let level = def.get_level_data(1).unwrap().clone();
        let mut world = crate::runtime::StateInitializer::setup_campaign_ecs_world(&crate::runtime::StateInitializer::create_thread_pool());
        let body = |x: i32| (Pos(Vec2::new(Fixed64::from_i32(x), Fixed64::ZERO)),
            CProperty { hp: Fixed64::ONE, mhp: Fixed64::ONE, msd: Fixed64::ZERO, def_physic: Fixed64::ZERO, def_magic: Fixed64::ZERO });
        let (pos, prop) = body(400);
        let near = world.create_entity().with(pos).with(prop).build();
        let (pos, prop) = body(900);
        let far = world.create_entity().with(pos).with(prop).build();
        let cache = ParallelAdapterCache::new(&world, 1);
        let point = |x: i32| SkillTarget::Point { x: Fixed64::from_i32(x), y: Fixed64::ZERO };
        let judge = |target: SkillTarget| windup_target_allowed(&cache, &def, &level, &target, Vec2::ZERO);
        assert_eq!(judge(point(500)), Ok(()), "a point in range");
        assert_eq!(judge(point(700)), Err(code::OUT_OF_RANGE));
        assert_eq!(judge(SkillTarget::Entity(near)), Ok(()), "a unit in range");
        assert_eq!(judge(SkillTarget::Entity(far)), Err(code::OUT_OF_RANGE));
        assert_eq!(judge(SkillTarget::None), Err(code::INVALID_TARGET), "it needs one or the other");
        assert!(omoba_template_ids::TargetTypeC::UnitOrPoint.takes_unit() && omoba_template_ids::TargetTypeC::UnitOrPoint.takes_point());
    }
}
