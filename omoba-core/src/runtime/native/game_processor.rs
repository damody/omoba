use std::borrow::Cow;

// Consume the start exactly once, after validation and before any payment.
fn start_mind_burst(world: &mut World, removed: &Removed, caster: Entity, effects: &mut Vec<Outcome>) -> bool {
    let Some(at) = effects.iter().position(|row| matches!(row, Outcome::ScriptAbilityChannel { .. })) else {
        return false;
    };
    let Outcome::ScriptAbilityChannel {
        caster: source, owner, skill_id, level, spec, anchor: anchor @ super::ability_channel::Anchor::Unit(target),
    } = effects.remove(at) else { return false };
    if source != caster || skill_id != cast_wave::MIND_BURST
        || removed.contains(&caster) || removed.contains(&target) {
        return false;
    }
    begin_ability_channel(world, caster, owner, skill_id, level, spec, anchor)
}

/// One common transition for item and authored-skill recovery channels.
fn begin_recovery_channel(world:&mut World,hero:Entity,owner:u32,spec:super::recovery_channel::Spec)->bool {
    if !super::recovery_channel::can_start(world,hero,owner,spec){return false;}
    clear_hero_command_queue(world,hero);
    super::cast_windup::cancel(world,hero);
    interrupt_attack_for_accepted_command(world,hero);
    if let Some(mut state)=world.try_fetch_mut::<super::MobaMatch>() {state.neutralize_direction(owner,hero);}
    super::recovery_channel::start(world,hero,owner,spec);true
}

/// Same command transition as the recovery channel; the host then owns every pulse.
fn begin_ability_channel(world:&mut World,hero:Entity,owner:u32,skill_id:String,level:u8,
    spec:super::ability_channel::Spec,anchor:super::ability_channel::Anchor)->bool {
    if !super::ability_channel::can_start(world,hero,owner,spec,anchor){return false;}
    clear_hero_command_queue(world,hero);
    super::cast_windup::cancel(world,hero);
    interrupt_attack_for_accepted_command(world,hero);
    if let Some(mut state)=world.try_fetch_mut::<super::MobaMatch>() {state.neutralize_direction(owner,hero);}
    super::ability_channel::start(world,hero,owner,skill_id,level,spec,anchor);true
}
use std::collections::BTreeMap;

use omoba_sim::Fixed64;
use serde_json::json;
use specs::{Builder, Entity, Join, LendJoin, World, WorldExt};
use vek::Vec2;

use crate::runtime::ability_runtime::{AbilityRegistry, BuffStore};
use crate::runtime::comp::tower_upgrade_rules;
use crate::runtime::comp::{
    AttackCancelFx, AttackCancelFxQueue, AttackCancelPhase, AttackPhaseFx, AttackPhaseFxQueue,
    AttackSequencePhase, BlockedRegions, Bounty, CProperty, CircularVision, CollisionRadius, Creep,
    CreepData, CreepStatus, ExplosionFx, ExplosionFxQueue, Facing, FacingBroadcast, Faction,
    FactionType, GamePause, Gold, Hero, HeroCommand, HeroCommandQueue, Inventory, IsBase, IsBuilding,
    KnowledgeBonusResource, MasterSeed, MoveTarget, Outcome, Path, PendingAbilityCastQueue,
    PendingAbilityUpgradeQueue, PendingHeroCommandClearQueue, PendingHeroCommandKind,
    PendingItemUseQueue, PendingMoveQueue, PendingTowerAbilityActivation,
    PendingTowerAbilityActivationQueue, PendingTowerAbilityCastQueue, PendingTowerSellQueue,
    PendingTowerSpawnQueue, PendingTowerTargetPriorityQueue, PendingTowerUpgradeQueue,
    PlayerEconomy, PlayerOwner, Pos, Projectile, ProjectileOrigins, ProjectileImpactOrigin, RemovedEntitiesQueue, ReplicationScope,
    ReplicationScopeKind, Searcher, StealthProfile, TAttack, TProperty, Tick, Tower,
    TowerAbilityCastResult, TowerAbilityCastResults, VisionOccluderSet, VisionSource,
    VisibilityOverride, VisibilityOverrideKind,
    TowerActiveAbilityState, TowerData, TowerFireFxQueue, TowerSpawnOrderCounter,
    TowerTargetPriority, TowerTemplate, TowerTemplateRegistry, TowerUpgradeRegistry, TurnSpeed,
    Unit, UnitType, BountyType, SummonedUnit, INVENTORY_SLOTS,
};
use crate::runtime::events::{RuntimeBroadcast, RuntimeEvent, RuntimeEventSink};
use crate::runtime::geometry::{circle_hits_polygon, point_segment_dist_sq};
use crate::game_proto::{player_input::Action as ProtoAction, ItemUse, PlayerInput};
use crate::runtime::item::{ActiveEffect, ItemRegistry};
use super::item::ItemHit;
use crate::runtime::scripting::{ScriptEvent, ScriptEventQueue, ScriptUnitTag, SkillTarget};
use super::command_outcome::CommandRejection;
use crate::tower_meta::UpgradeEffect;
use omb_script_abi::stat_keys::StatKey;
use omb_script_abi::types::DamageProfile as AbiDamageProfile;

fn register_projection_policy(world: &World, action_id: &str, source_module_path: &str) {
    if let Some(mut registry) = world.try_fetch_mut::<crate::runtime::ProjectionPolicyRegistry>() {
        registry.register_str(action_id, source_module_path);
    }
}

const OP_PROJECTILE_ACCURACY: u32 = 20;
const OP_PROJECTILE_STUN_ROLL: u32 = 21;

pub(crate) fn player_hero_entity(
    world: &World,
    context: &str,
    owner_pid: u32,
) -> Result<Entity, failure::Error> {
    let entities = world.entities();
    let heroes = world.read_storage::<Hero>();
    let owners = world.read_storage::<PlayerOwner>();
    let properties = world.read_storage::<CProperty>();
    (&entities, &heroes, &owners)
        .join()
        .find(|(entity, _, owner)| owner.player_id == owner_pid
            && properties.get(*entity).is_none_or(|p| p.hp > Fixed64::ZERO))
        .map(|(e, _, _)| e)
        .ok_or_else(|| {
            failure::err_msg(format!(
                "{}: no Hero entity owned by player_id={}",
                context, owner_pid
            ))
        })
}

pub fn interrupt_attack_for_accepted_command(
    world: &mut World,
    entity: Entity,
) -> Option<AttackCancelPhase> {
    let current_tick = world.read_resource::<Tick>().0 as u32;
    let cancel = {
        let mut attacks = world.write_storage::<TAttack>();
        let Some(attack) = attacks.get_mut(entity) else {
            return None;
        };

        let cancel_phase = if attack.attack_phase == AttackSequencePhase::Windup
            && attack.asd_count < omoba_sim::Fixed64::ZERO
        {
            Some((AttackCancelPhase::Windup, false))
        } else if attack.attack_phase == AttackSequencePhase::Backswing {
            Some((AttackCancelPhase::Backswing, true))
        } else {
            None
        };

        cancel_phase.map(|(phase, impact_committed)| {
            let fx = AttackCancelFx {
                entity_id: entity.id(),
                entity_gen: entity.gen().id() as u32,
                spawn_tick: current_tick,
                attack_seq: attack.attack_seq,
                phase,
                impact_committed,
            };
            attack.asd_count = attack.asd.v;
            attack.clear_attack_sequence();
            fx
        })
    };

    if let Some(fx) = cancel {
        let phase = fx.phase;
        super::rules::attack::canceled(world, entity, fx.attack_seq, phase);
        world
            .write_resource::<AttackCancelFxQueue>()
            .pending
            .push(fx);
        Some(phase)
    } else {
        None
    }
}

pub(crate) fn entity_by_id(world: &World, entity_id: u32) -> Option<Entity> {
    let entities = world.entities();
    (&entities).join().find(|e| e.id() == entity_id)
}

pub(crate) fn clear_hero_command_queue(world: &mut World, hero: Entity) {
    if let Some(mut plan) = world.try_fetch_mut::<crate::runtime::input_scheme::DirectionalStepPlan>() {
        if let Some((issued,pid,input,_,_)) = plan.w16_moves.remove(&hero) {
            eprintln!("W14M|queue_clear|{pid}|{input}|{issued}");
        }
    }
    {
        let mut queues = world.write_storage::<HeroCommandQueue>();
        if let Some(queue) = queues.get_mut(hero) {
            queue.clear_all();
        } else {
            let _ = queues.insert(hero, HeroCommandQueue::default());
        }
    }
    world.write_storage::<MoveTarget>().remove(hero);
    // A new order ends a pending approach to cast (E210).
    super::cast_approach::clear(world, hero);
}

fn clear_hero_command_queue_for_player(
    world: &mut World,
    context: &str,
    owner_pid: u32,
) -> Result<Entity, failure::Error> {
    let hero = player_hero_entity(world, context, owner_pid)?;
    clear_hero_command_queue(world, hero);
    Ok(hero)
}

fn validate_attack_target(
    world: &World,
    hero: Entity,
    target_entity_id: u32,
    owner_pid: u32,
) -> Result<Entity, failure::Error> {
    let target = entity_by_id(world, target_entity_id).ok_or_else(|| {
        failure::err_msg(format!(
            "AttackTarget: entity id={} not found (pid={})",
            target_entity_id, owner_pid
        ))
    })?;
    let factions = world.read_storage::<Faction>();
    let hero_faction = factions.get(hero).ok_or_else(|| {
        failure::err_msg(format!(
            "AttackTarget: hero {:?} has no Faction (pid={})",
            hero, owner_pid
        ))
    })?;
    let target_faction = factions.get(target).ok_or_else(|| {
        failure::err_msg(format!(
            "AttackTarget: target id={} has no Faction (pid={})",
            target_entity_id, owner_pid
        ))
    })?;
    if hero_faction.team_id == target_faction.team_id {
        return Err(failure::err_msg(format!(
            "AttackTarget: target id={} is allied with pid={}",
            target_entity_id, owner_pid
        )));
    }
    // Only a combat unit is an attack target. A bot or a stale client can name
    // an index that was recycled into a projectile; whether that entity carries
    // a Faction differs between the authority and a team replica, so the gate
    // is the combat state (CProperty, or a legacy Unit's HP) both sides hold (E175).
    // A world without a storage holds no such component (unit-test worlds).
    let holds = |registered: bool, present: &dyn Fn() -> bool| registered && present();
    if !holds(world.has_value::<specs::storage::MaskedStorage<CProperty>>(), &|| world.read_storage::<CProperty>().get(target).is_some())
        && !holds(world.has_value::<specs::storage::MaskedStorage<Unit>>(), &|| world.read_storage::<Unit>().get(target).is_some()) {
        return Err(failure::err_msg(format!(
            "AttackTarget: target id={} is not a combat unit (pid={})",
            target_entity_id, owner_pid
        )));
    }
    Ok(target)
}

/// An active hero action requires the living owned hero. A present match also
/// requires Playing, an unpaused world, and the roster slot for that hero.
/// Worlds without a match keep the owner/alive gate and still honor GamePause.
fn active_hero_context_allows(world: &World, hero: Entity, owner_pid: u32) -> bool {
    if world.try_fetch::<GamePause>().is_some_and(|pause| pause.is_paused) {
        return false;
    }
    let Some(state) = world.try_fetch::<crate::runtime::MobaMatch>() else {
        return true;
    };
    state.phase == crate::runtime::MobaMatchPhase::Playing
        && state.heroes.iter().any(|slot| slot.player_id == owner_pid && slot.entity == Some(hero))
}

/// MOBA move orders head for the closest reachable point when the clicked
/// destination is inside terrain or cut off (one deterministic rule on the
/// authority and every replica). `None` only when the hero cannot get closer.
pub(crate) fn resolve_move_destination(world: &World, hero: Entity, target: omoba_sim::Vec2) -> Option<omoba_sim::Vec2> {
    let Some(from) = world.read_storage::<Pos>().get(hero).map(|pos| pos.0) else { return Some(target) };
    // A flyer reaches any point (E397).
    if world.try_fetch::<crate::runtime::BuffStore>().is_some_and(|buffs| super::rules::world::flying_for_pathing(&buffs, hero)) {
        return Some(target);
    }
    let radius = world.read_storage::<CollisionRadius>().get(hero).map(|r| r.0)
        .unwrap_or_else(|| Fixed64::from_i32(20));
    let regions = world.read_resource::<crate::comp::BlockedRegions>();
    let terrain = crate::tick::hero_command_tick::TerrainIndex::cached(&super::unit_blockers::open_around(&regions, from, radius));
    // The movement system's memo: the hero it moves next asks the same searches.
    let mut kept = world.try_fetch_mut::<crate::tick::hero_command_tick::NavMemo>();
    let mut fresh = crate::tick::hero_command_tick::NavMemo::default();
    let memo = kept.as_deref_mut().unwrap_or(&mut fresh);
    let resolved = crate::tick::hero_command_tick::static_nearest_reachable(from, target, radius, &terrain, memo);
    if let Some(point) = resolved.filter(|point| *point != target) {
        log::info!(
            "HeroCommand destination unreachable; heading for nearest reachable point hero={:?} target=({:.1},{:.1}) nearest=({:.1},{:.1})",
            hero, target.x.to_f32_for_render(), target.y.to_f32_for_render(),
            point.x.to_f32_for_render(), point.y.to_f32_for_render()
        );
    }
    resolved
}

fn reject_unreachable_move(world: &World, owner_pid: u32, correlation: u32, hero: Entity, target: omoba_sim::Vec2) {
    log::warn!(
        "HeroCommand rejected pid={} hero={:?} reason=UNREACHABLE target=({:.1},{:.1})",
        owner_pid, hero, target.x.to_f32_for_render(), target.y.to_f32_for_render()
    );
    super::command_outcome::reject(world, owner_pid, correlation, super::command_outcome::UNREACHABLE);
}

pub fn drain_pending_moves(world: &mut World) {
    register_projection_policy(
        world,
        omb_script_abi::types::projection_policy_ids::MOVEMENT,
        "runtime/native/game_processor/drain_pending_moves",
    );
    let drained = {
        let mut q = world.write_resource::<PendingMoveQueue>();
        std::mem::take(&mut q.requests)
    };
    let drain_span = tracing::trace_span!(
        "omoba_core::runtime::drain_pending_moves",
        perfetto = true,
        request_count = drained.len(),
    )
    .entered();
    if drained.is_empty() {
        drop(drain_span);
        return;
    }

    for req in drained {
        let hero = match player_hero_entity(world, "HeroCommand", req.owner_pid) {
            Ok(e) => e,
            Err(e) => {
                log::warn!("{}", e);
                continue;
            }
        };
        // Summon orders are not the hero's own orders (command_restriction.rs), and a segment
        // change is the stage's: it is what lifts a stun.
        if !matches!(req.kind, PendingHeroCommandKind::OwnedSummonOrder {..} | PendingHeroCommandKind::ShowcaseResetHero)
            && super::command_restriction::restricted(world, hero) {
            log::info!("HeroCommand ignored pid={} hero={:?} reason=command_restricted", req.owner_pid, hero);
            continue;
        }
        let command = match req.kind {
            PendingHeroCommandKind::OwnedSummonOrder {order} => {
                if req.queued {continue;}
                match super::summon_orders::apply(world,req.owner_pid,hero,&order) {
                    Err(reason)=>log::info!("OwnedSummonOrder rejected pid={} reason={}",req.owner_pid,reason),
                    Ok(())=>log::info!("OwnedSummonOrder applied pid={} operation={} ability='{}'",req.owner_pid,order.operation,order.ability),
                }
                continue;
            }
            PendingHeroCommandKind::ShowcaseResetHero => {
                if !crate::runtime::showcase_reset_hero(world, hero) {
                    log::info!("ShowcaseResetHero refused pid={} reason=no_showcase_stage", req.owner_pid);
                }
                continue;
            }
            PendingHeroCommandKind::Stop => {
                if req.queued {
                    log::warn!(
                        "HeroCommand rejected pid={} hero={:?} kind=stop reason=not_queueable",
                        req.owner_pid, hero,
                    );
                    continue;
                }
                if !active_hero_context_allows(world, hero, req.owner_pid) {
                    log::warn!(
                        "Stop rejected pid={} hero={:?} reason=inactive_or_unowned",
                        req.owner_pid, hero,
                    );
                    continue;
                }
                clear_hero_command_queue(world, hero);
                super::cast_windup::cancel(world,hero);
                if let Some(mut state)=world.try_fetch_mut::<crate::runtime::MobaMatch>() {
                    state.neutralize_direction(req.owner_pid, hero);
                }
                interrupt_attack_for_accepted_command(world, hero);
                continue;
            }
            PendingHeroCommandKind::HoldPosition => HeroCommand::HoldPosition,
            PendingHeroCommandKind::MoveTo { pos } => match resolve_move_destination(world, hero, pos) {
                Some(pos) => HeroCommand::MoveTo { pos },
                None => {
                    reject_unreachable_move(world, req.owner_pid, req.admitted_correlation, hero, pos);
                    continue;
                }
            },
            PendingHeroCommandKind::AttackMove { pos } => match resolve_move_destination(world, hero, pos) {
                Some(pos) => HeroCommand::AttackMove { pos },
                None => {
                    reject_unreachable_move(world, req.owner_pid, req.admitted_correlation, hero, pos);
                    continue;
                }
            },
            PendingHeroCommandKind::AttackTarget { target_entity_id } => {
                match validate_attack_target(world, hero, target_entity_id, req.owner_pid) {
                    Ok(target) => {
                        // v3 on_order_targeted (order_targets.rs).
                        super::order_targets::record(world, hero, target, super::order_targets::OrderKind::Attack, None);
                        HeroCommand::AttackTarget { target, chase_origin: None }
                    }
                    Err(e) => {
                        log::warn!("{}", e);
                        continue;
                    }
                }
            }
        };
        log::info!(
            "HeroCommand pid={} -> hero={:?} kind={} queued={}",
            req.owner_pid,
            hero,
            command.command_type(),
            req.queued,
        );
        // v3 remove_on move (石川五右衛門舊版's 盜賊藏匿術): an order to move ends it.
        if matches!(command, HeroCommand::MoveTo {..} | HeroCommand::AttackMove {..}) {
            let ended = super::dispel::registry().ended_by(&world.read_resource::<BuffStore>(), hero, super::dispel::Act::Move);
            if !ended.is_empty() {
                world.write_resource::<Vec<Outcome>>().extend(ended.into_iter()
                    .map(|buff_id| Outcome::ScriptRemoveBuff { target: hero, buff_id }));
            }
        }
        let journal_move16 = |world: &World, stage: &str| {
            if w16_trace(world) && stage != "queue_limit" {
                if let Some(mut diags) = world.try_fetch_mut::<crate::runtime::input_scheme::DirectionalStepPlan>() {
                    diags.w16_moves.remove(&hero);
                    if let ("replace",HeroCommand::MoveTo { pos }) = (stage,command) {
                        if req.admitted_correlation != 0 {
                            let tick = world.read_resource::<Tick>().0;
                            diags.w16_moves.insert(hero,(tick,req.owner_pid,req.admitted_correlation,pos,None));
                        }
                    }
                }
            }
            if req.admitted_correlation == 0 || !w16_trace(world) { return; }
            let (kind,pos) = match command {
                HeroCommand::MoveTo { pos } => ("move",pos),
                HeroCommand::AttackMove { pos } => ("attack_move",pos),
                _ => return,
            };
            eprintln!("W16T|order|{}|{}|{}|{}:{}|{stage}|{kind}|{}|{}", world.read_resource::<Tick>().0,
                req.owner_pid,req.admitted_correlation,hero.id(),hero.gen().id(),pos.x.raw(),pos.y.raw());
        };
        if req.queued {
            let accepted = {
                let mut queues = world.write_storage::<HeroCommandQueue>();
                if queues.get(hero).is_none() {
                    let _ = queues.insert(hero, HeroCommandQueue::default());
                }
                let queue = queues
                    .get_mut(hero)
                    .expect("HeroCommandQueue just inserted but missing");
                queue.append(command)
            };
            journal_move16(world, if accepted { "append" } else { "queue_limit" });
            if !accepted {
                log::warn!(
                    "HeroCommand rejected pid={} hero={:?} kind={} reason=queue_limit limit={}",
                    req.owner_pid,
                    hero,
                    command.command_type(),
                    HeroCommandQueue::LIMIT,
                );
            }
            continue;
        }

        clear_hero_command_queue(world, hero);
        super::cast_windup::cancel(world,hero);
        if !matches!(command, HeroCommand::AttackTarget { .. }) {
            if let Some(mut state)=world.try_fetch_mut::<crate::runtime::MobaMatch>() {
                state.neutralize_direction(req.owner_pid, hero);
            }
        }
        if !matches!(command, HeroCommand::AttackMove { .. }) {
            interrupt_attack_for_accepted_command(world, hero);
        }
        let mut queues = world.write_storage::<HeroCommandQueue>();
        if queues.get(hero).is_none() {
            let _ = queues.insert(hero, HeroCommandQueue::default());
        }
        let queue = queues
            .get_mut(hero)
            .expect("HeroCommandQueue just inserted but missing");
        queue.replace(command);
        journal_move16(world, "replace");
    }
    drop(drain_span);
}

pub fn drain_pending_hero_command_clears(world: &mut World) {
    let drained = {
        let mut q = world.write_resource::<PendingHeroCommandClearQueue>();
        std::mem::take(&mut q.requests)
    };
    for owner_pid in drained {
        if let Err(e) = clear_hero_command_queue_for_player(world, "HeroCommandClear", owner_pid) {
            log::warn!("{}", e);
        }
    }
}

pub fn handle_ability_upgrade_from_input(
    world: &mut World,
    ability_index: u32,
    owner_pid: u32,
) -> Result<(), failure::Error> {
    admit_ability_upgrade(world, ability_index, owner_pid).map_err(|rejection| failure::err_msg(rejection.message))
}

/// Every rejection carries a stable code for the owner's command result.
fn admit_ability_upgrade(
    world: &mut World,
    ability_index: u32,
    owner_pid: u32,
) -> Result<(), CommandRejection> {
    use super::command_outcome as code;
    if ability_index as usize >= crate::runtime::HERO_ABILITY_SLOTS {
        return Err(CommandRejection::new(code::INVALID_SLOT, format!(
            "AbilityUpgrade: invalid ability_index={} (must be below {}) pid={}",
            ability_index, crate::runtime::HERO_ABILITY_SLOTS, owner_pid
        )));
    }
    let slot = ability_index as usize;

    let hero_entity = player_hero_entity(world, "AbilityUpgrade", owner_pid)
        .map_err(|error| CommandRejection::new(code::NO_HERO, error.to_string()))?;

    let lane = world.try_fetch::<crate::runtime::MobaMatch>();
    let is_lane = lane.is_some();
    if let Some(state) = lane.as_ref() {
        if state.phase != crate::runtime::MobaMatchPhase::Playing
            || world.read_resource::<crate::runtime::GamePause>().is_paused
        {
            return Err(CommandRejection::new(code::GAME_NOT_ACTIVE, "AbilityUpgrade: inactive or invalid lane hero"));
        }
        if !state.heroes.iter().any(|slot| slot.player_id == owner_pid && slot.entity == Some(hero_entity))
            || world.read_storage::<CProperty>().get(hero_entity).is_none_or(|p| p.hp <= Fixed64::ZERO)
        {
            return Err(CommandRejection::new(code::HERO_INACTIVE, "AbilityUpgrade: inactive or invalid lane hero"));
        }
    }
    drop(lane);

    let ability_id = {
        let heroes = world.read_storage::<Hero>();
        let hero = heroes.get(hero_entity).ok_or_else(|| {
            CommandRejection::new(code::NO_HERO, format!(
                "AbilityUpgrade: hero entity vanished before read (pid={})",
                owner_pid
            ))
        })?;
        hero.abilities
            .get(slot)
            .filter(|id| !id.is_empty())
            .cloned()
            .ok_or_else(|| {
                CommandRejection::new(code::ABILITY_NOT_BOUND, format!(
                    "AbilityUpgrade: hero has no ability bound at slot={} (pid={})",
                    slot, owner_pid
                ))
            })?
    };

    let max_level = {
        let registry = world.read_resource::<AbilityRegistry>();
        let definition = registry.get(&ability_id);
        if is_lane && definition.is_none() {
            return Err(CommandRejection::new(code::UPGRADE_REJECTED, "AbilityUpgrade: missing lane ability metadata"));
        }
        definition.map(|def| i32::from(def.max_level).max(1)).unwrap_or(5)
    };
    // Learned automatically at its level gates; a skill point can never buy it.
    let withheld = world.read_storage::<Hero>().get(hero_entity).is_some_and(|hero|
        hero.withheld_abilities.contains(&ability_id) && hero.ability_levels.get(&ability_id).copied().unwrap_or(0) <= 0);
    if !withheld && omoba_template_ids::ability_by_name(&ability_id).and_then(omoba_template_ids::active_ability_const)
        .is_some_and(|definition| definition.auto_learn) {
        return Err(CommandRejection::new(code::UPGRADE_REJECTED, format!(
            "AbilityUpgrade: slot={} ability='{}' is learned automatically pid={}", slot, ability_id, owner_pid)));
    }

    // A replica world holds no MobaMatch, so it must be told it plays a lane match: an upgrade the
    // authority refuses for the hero's level would otherwise run on_learn on the replica alone.
    let is_replica = world.try_fetch::<crate::runtime::filtered_specs::DisclosedAuthorityCombatTargets>().is_some();
    let new_level = {
        let mut heroes = world.write_storage::<Hero>();
        let hero = heroes.get_mut(hero_entity).ok_or_else(|| {
            CommandRejection::new(code::NO_HERO, format!(
                "AbilityUpgrade: hero entity vanished before write (pid={})",
                owner_pid
            ))
        })?;
        if hero.skill_points <= 0 {
            return Err(CommandRejection::new(code::SKILL_POINTS, format!(
                "AbilityUpgrade: no skill points slot={} ability='{}' pid={}",
                slot, ability_id, owner_pid
            )));
        }
        let current = hero.ability_levels.get(&ability_id).copied().unwrap_or(0);
        if is_lane && current < 0 {
            return Err(CommandRejection::new(code::UPGRADE_REJECTED, "AbilityUpgrade: invalid lane ability rank"));
        }
        if current >= max_level {
            return Err(CommandRejection::new(code::MAX_LEVEL, format!(
                "AbilityUpgrade: slot={} ability='{}' already maxed ({}/{}) pid={}",
                slot, ability_id, current, max_level, owner_pid
            )));
        }
        let next = current + 1;
        if is_lane || is_replica {
            let required = omoba_template_ids::ability_by_name(&ability_id)
                .and_then(omoba_template_ids::active_ability_const)
                .and_then(|definition| definition.levels.get(current as usize))
                .ok_or_else(|| CommandRejection::new(code::UPGRADE_REJECTED, "AbilityUpgrade: missing lane rank requirements"))?
                .required_hero_level;
            if hero.level < i32::from(required) {
                return Err(CommandRejection::new(code::LEVEL_REQUIRED, format!("AbilityUpgrade: requires hero level {}", required)));
            }
        }
        hero.ability_levels.insert(ability_id.clone(), next);
        hero.skill_points -= 1;
        next
    };

    clear_hero_command_queue(world, hero_entity);

    world
        .write_resource::<ScriptEventQueue>()
        .push(ScriptEvent::SkillLearn {
            caster: hero_entity,
            skill_id: ability_id.clone(),
            new_level: new_level.max(1) as u8,
        });

    log::info!(
        "AbilityUpgrade ok pid={} slot={} ability='{}' level={}",
        owner_pid,
        slot,
        ability_id,
        new_level
    );
    Ok(())
}

/// Hero lives (entities) whose held ranks already ran their learn hooks in this
/// world. A respawn is a new entity, so each life relearns exactly once. World-local
/// bookkeeping: every world sees the same life start on the same tick.
#[derive(Default)]
struct LifeRanksLearned(std::collections::BTreeSet<Entity>);

/// Every rank a hero holds when a life starts (MOBA birth loadout, respawn with
/// persistent ranks) runs that skill's learn hook once for the life, so permanent
/// learn effects (passive stat buffs, rank markers) exist from the life's first
/// upgrade phase, not only after a skill point is spent (split45: born-rank-1
/// passives never applied, and death erased learned ones). Learn hooks are
/// rank-idempotent (fixed buff ids). Runs in the AbilityUpgrades phase on the
/// authority and every replica alike.
#[cfg(test)]
fn relearn_life_ranks(world: &mut World) { settle_learning::<true, false>(world); }

/// The cooldowns a replica's hero lives held when their learn hooks were replayed this tick.
#[derive(Default)]
struct RelearnKeptCooldowns(Vec<(Entity, std::collections::HashMap<String, Fixed64>, std::collections::HashMap<String, Fixed64>)>);

/// E582: at the end of the tick, a replica puts back the cooldowns its replayed learn hooks
/// changed (see relearn_life_ranks); the authority never keeps any.
pub(crate) fn restore_relearn_cooldowns(world: &mut World) {
    let Some(kept) = world.try_fetch_mut::<RelearnKeptCooldowns>().map(|mut kept| std::mem::take(&mut kept.0)) else { return };
    let mut heroes = world.write_storage::<Hero>();
    for (entity, cooldowns, totals) in kept {
        if let Some(hero) = heroes.get_mut(entity) { hero.ability_cooldowns = cooldowns; hero.ability_cooldown_totals = totals; }
    }
}

/// Max-HP bonus already folded into each life's `CProperty.mhp`.
#[derive(Default)]
struct AppliedHealthBonus(BTreeMap<Entity, Fixed64>);

/// Local lives a team replica just made from the authority's view (`filtered_specs`), with the
/// settles left in which their max-HP bonuses are only recorded: the disclosed max HP already holds
/// them, and the rows giving them come back over the life's first ticks (attributes and items before
/// the first settle, the replayed learn hooks before the second).
#[derive(Default)]
struct DisclosedLives(BTreeMap<Entity, u8>);

/// `entity` is a new local life on a replica, its max HP the authority's.
pub(crate) fn note_disclosed_life(world: &mut World, entity: Entity) {
    if world.try_fetch::<DisclosedLives>().is_none() { world.insert(DisclosedLives::default()); }
    world.write_resource::<DisclosedLives>().0.insert(entity, 2);
}

/// A change of max HP a team replica took over from the authority, with the settles left in which a
/// bonus of its own is that same change arriving late: an item's status reaches the replica a tick
/// after the authority folded it, and 前田慶次 had the 350 of his great_dragon twice for a tick.
#[derive(Default)]
struct DisclosedMaxHp(BTreeMap<Entity, (Fixed64, u8)>);

/// The authority's max HP of `entity` replaces the replica's own, `change` higher.
pub(crate) fn note_disclosed_max_hp(world: &mut World, entity: Entity, change: Fixed64) {
    if world.try_fetch::<DisclosedMaxHp>().is_none() { world.insert(DisclosedMaxHp::default()); }
    let mut disclosed = world.write_resource::<DisclosedMaxHp>();
    let row = disclosed.0.entry(entity).or_insert((Fixed64::ZERO, 0));
    *row = (row.0 + change, 2);
}

/// Max-HP stat buffs (HealthBonus / ExtraHealthBonus) are folded into
/// `CProperty.mhp` as a delta against what the life already received, like item
/// stats and level growth: a rising bonus raises HP by the same amount, a falling
/// one clamps HP. Every reader (disclosure, HUD, heals, regen) then sees one max HP
/// and `hp <= mhp` holds on the authority and every replica (split45: regen above
/// the disclosed max made the team replica reject the baseline).
fn settle_health_bonus(world: &mut World) {
    if world.try_fetch::<crate::runtime::BuffStore>().is_none() { return; }
    if world.try_fetch::<AppliedHealthBonus>().is_none() { world.insert(AppliedHealthBonus::default()); }
    let entities = world.entities();
    let buffs = world.read_resource::<crate::runtime::BuffStore>();
    let mut applied = world.write_resource::<AppliedHealthBonus>();
    let mut properties = world.write_storage::<CProperty>();
    applied.0.retain(|entity, _| entities.is_alive(*entity));
    let mut fresh = world.try_fetch_mut::<DisclosedLives>();
    let mut disclosed = world.try_fetch_mut::<DisclosedMaxHp>();
    let mut subjects: Vec<Entity> = [omb_script_abi::stat_keys::StatKey::HealthBonus, omb_script_abi::stat_keys::StatKey::ExtraHealthBonus]
        .iter().flat_map(|key| buffs.entities_with_key(key.as_str())).chain(applied.0.keys().copied()).collect();
    subjects.sort_by_key(|entity| (entity.id(), entity.gen().id()));
    subjects.dedup();
    let stats = crate::runtime::ability_runtime::UnitStats::from_refs(&buffs, false);
    for entity in subjects {
        let Some(property) = properties.get_mut(entity) else { applied.0.remove(&entity); continue };
        let before = applied.0.get(&entity).copied().unwrap_or(Fixed64::ZERO);
        let bonus = stats.max_hp_bonus(entity);
        if fresh.as_ref().is_some_and(|lives| lives.0.contains_key(&entity)) {
            applied.0.insert(entity, bonus);
            continue;
        }
        let delta = bonus - before;
        if delta == Fixed64::ZERO { continue; }
        // What of it the disclosed max HP already holds is only recorded.
        let held = disclosed.as_mut().and_then(|rows| rows.0.get_mut(&entity)).map_or(Fixed64::ZERO, |(change, _)| {
            let held = if delta > Fixed64::ZERO { (*change).clamp(Fixed64::ZERO, delta) } else { (*change).clamp(delta, Fixed64::ZERO) };
            *change = *change - held;
            held
        });
        let (before, delta) = (before + held, delta - held);
        if delta == Fixed64::ZERO {
            if before == Fixed64::ZERO { applied.0.remove(&entity); } else { applied.0.insert(entity, before); }
            continue;
        }
        // Never below one raw HP of capacity, whatever the buffs say.
        let mhp = (property.mhp + delta).max(Fixed64::from_raw(1));
        let applied_delta = mhp - property.mhp;
        property.mhp = mhp;
        if applied_delta > Fixed64::ZERO && property.hp > Fixed64::ZERO { property.hp += applied_delta; }
        if property.hp > property.mhp { property.hp = property.mhp; }
        let total = before + applied_delta;
        if total == Fixed64::ZERO { applied.0.remove(&entity); } else { applied.0.insert(entity, total); }
    }
    if let Some(rows) = disclosed.as_mut() {
        rows.0.retain(|entity, (_, left)| { *left -= 1; *left > 0 && entities.is_alive(*entity) });
    }
    if let Some(lives) = fresh.as_mut() {
        lives.0.retain(|entity, left| { *left -= 1; *left > 0 && entities.is_alive(*entity) });
    }
}

/// A copy of `of` (illusion.rs) starts with `of`'s max life, which holds `of`'s folded bonus: its
/// own rows' bonus replaces it, recorded as already folded so `settle_health_bonus` adds nothing.
fn refold_copied_health_bonus(world:&mut World,of:Entity,copy:Entity) {
    if world.try_fetch::<AppliedHealthBonus>().is_none() { world.insert(AppliedHealthBonus::default()); }
    let bonus=crate::runtime::ability_runtime::UnitStats::from_refs(&world.read_resource::<crate::runtime::BuffStore>(),false).max_hp_bonus(copy);
    let mut applied=world.write_resource::<AppliedHealthBonus>();
    let mut properties=world.write_storage::<CProperty>();
    let Some(property)=properties.get_mut(copy) else {return};
    let base=property.mhp-applied.0.get(&of).copied().unwrap_or(Fixed64::ZERO);
    property.mhp=(base+bonus).max(Fixed64::from_raw(1));
    property.hp=property.hp.min(property.mhp);
    let total=property.mhp-base;
    if total!=Fixed64::ZERO {applied.0.insert(copy,total);}
    if let Some(unit)=world.write_storage::<Unit>().get_mut(copy) {
        unit.max_hp=(property.mhp.raw()/1024) as i32;unit.current_hp=(property.hp.raw()/1024) as i32;
    }
}

#[cfg(test)]
#[test]
fn every_hero_life_relearns_its_held_ranks_once() {
    let mut world = World::new();
    world.register::<Hero>();
    world.register::<CProperty>();
    world.insert(ScriptEventQueue::default());
    let mut hero = Hero::default();
    hero.abilities = vec!["q".into(), "w".into(), "e".into(), "r".into()];
    for (id, rank) in [("q", 1), ("w", 1), ("e", 2), ("r", 0)] { hero.ability_levels.insert(id.into(), rank); }
    let life = |hp: i32| CProperty { hp: Fixed64::from_i32(hp), mhp: Fixed64::ONE, msd: Fixed64::ZERO,
        def_physic: Fixed64::ZERO, def_magic: Fixed64::ZERO };
    let first = world.create_entity().with(hero.clone()).with(life(1)).build();
    world.create_entity().with(hero.clone()).with(life(0)).build();
    relearn_life_ranks(&mut world);
    assert_eq!(world.read_resource::<ScriptEventQueue>().len(), 3, "every held rank, never an unlearned slot or a dead hero");
    relearn_life_ranks(&mut world);
    assert_eq!(world.read_resource::<ScriptEventQueue>().len(), 3, "once per life");
    // Death and respawn: a new entity is a new life and learns again.
    world.delete_entity(first).unwrap(); world.maintain();
    world.create_entity().with(hero).with(life(1)).build();
    relearn_life_ranks(&mut world);
    assert_eq!(world.read_resource::<ScriptEventQueue>().len(), 6, "a new life relearns");
}

#[cfg(test)]
#[test]
fn health_bonus_folds_into_max_hp_and_keeps_hp_within_it() {
    let mut world = World::new();
    world.register::<CProperty>();
    world.insert(crate::runtime::BuffStore::default());
    let unit = world.create_entity().with(CProperty { hp: Fixed64::from_i32(400), mhp: Fixed64::from_i32(500), msd: Fixed64::ZERO,
        def_physic: Fixed64::ZERO, def_magic: Fixed64::ZERO }).build();
    let hp = |world: &World| { let p = world.read_storage::<CProperty>().get(unit).unwrap().clone(); (p.hp, p.mhp) };
    world.write_resource::<crate::runtime::BuffStore>().add(unit, "bonus", crate::runtime::ability_runtime::buff_store::PERMANENT_BUFF_DURATION,
        serde_json::json!({ omb_script_abi::stat_keys::StatKey::HealthBonus.as_str(): 100.0 }));
    settle_health_bonus(&mut world);
    assert_eq!(hp(&world), (Fixed64::from_i32(500), Fixed64::from_i32(600)), "max and current rise together");
    settle_health_bonus(&mut world);
    assert_eq!(hp(&world), (Fixed64::from_i32(500), Fixed64::from_i32(600)), "applied once");
    world.write_resource::<crate::runtime::BuffStore>().remove(unit, "bonus");
    settle_health_bonus(&mut world);
    assert_eq!(hp(&world), (Fixed64::from_i32(500), Fixed64::from_i32(500)), "removal restores the max and clamps nothing below it");
}

#[cfg(test)]
#[test]
fn a_copy_refolds_max_hp_from_its_own_rows_once() {
    let mut world = World::new();
    world.register::<CProperty>();
    world.register::<Unit>();
    world.insert(crate::runtime::BuffStore::default());
    let s = Fixed64::from_i32;
    let life = |hp: i32, mhp: i32| CProperty { hp: s(hp), mhp: s(mhp), msd: Fixed64::ZERO, def_physic: Fixed64::ZERO, def_magic: Fixed64::ZERO };
    let of = world.create_entity().with(life(400, 500)).build();
    let bonus = |amount: f64| serde_json::json!({ omb_script_abi::stat_keys::StatKey::HealthBonus.as_str(): amount });
    let forever = crate::runtime::ability_runtime::buff_store::PERMANENT_BUFF_DURATION;
    world.write_resource::<crate::runtime::BuffStore>().add(of, "bonus", forever, bonus(100.0));
    world.write_resource::<crate::runtime::BuffStore>().add(of, super::attributes::KEY, forever, bonus(50.0));
    settle_health_bonus(&mut world);
    // The copy holds `of`'s life (550 / 650) and only the attribute row.
    let copy = world.create_entity().with(life(550, 650)).build();
    world.write_resource::<crate::runtime::BuffStore>().add(copy, super::attributes::KEY, forever, bonus(50.0));
    refold_copied_health_bonus(&mut world, of, copy);
    let hp = |world: &World| { let p = world.read_storage::<CProperty>().get(copy).unwrap().clone(); (p.hp, p.mhp) };
    assert_eq!(hp(&world), (s(550), s(550)), "base 500 + its own 50");
    settle_health_bonus(&mut world);
    assert_eq!(hp(&world), (s(550), s(550)), "already folded");
}

/// The rank an auto-learned ability has at `hero_level`: every next rank whose
/// requirement is met, up to `max_level`. Never lowers a rank.
pub(crate) fn auto_learned_rank(current: i32, max_level: u8, required: impl IntoIterator<Item = u8>, hero_level: i32) -> i32 {
    let mut rank = current.max(0);
    if rank >= i32::from(max_level) { return rank; }
    for level in required.into_iter().skip(rank as usize) {
        if hero_level < i32::from(level) { break; }
        rank += 1;
        if rank == i32::from(max_level) { break; }
    }
    rank
}

#[cfg(test)]
#[test]
fn auto_learned_ranks_follow_each_level_gate_and_never_drop() {
    // H06 style: one rank at hero level 16.
    assert_eq!(auto_learned_rank(0, 1, [16], 15), 0);
    assert_eq!(auto_learned_rank(0, 1, [16], 16), 1);
    assert_eq!(auto_learned_rank(1, 1, [16], 25), 1, "max level caps it");
    // H04 style: born at rank 1 with no further rank.
    assert_eq!(auto_learned_rank(1, 1, [1], 1), 1);
    // Several gates reached at once (a big XP reward) learn every rank.
    assert_eq!(auto_learned_rank(0, 3, [6, 11, 16], 12), 2);
    assert_eq!(auto_learned_rank(3, 3, [6, 11, 16], 1), 3, "a rank is never removed");
    assert_eq!(auto_learned_rank(-1, 2, [1, 1], 1), 2, "a negative rank is treated as unlearned");
}

/// Local scratch only. No gameplay decision depends on a previous scan.
#[derive(Default)]
struct AutoLearnAnnounced {
    // Positive hits from the generated, immutable name table in scan order.
    names: Vec<(&'static str, omoba_template_ids::AbilityId)>,
    // (hero life, ability, rank) already announced by the learn log.
    ranks: std::collections::BTreeMap<String, std::collections::BTreeSet<(Entity, i32)>>,
    count: usize,
}

impl AutoLearnAnnounced {
    fn resolve(&mut self, index: usize, name: &str) -> Option<omoba_template_ids::AbilityId> {
        // Heroes and slots can move, disappear or be replaced. Verify the full
        // name on every hit; the active definition itself may reload at runtime.
        if let Some(&(cached, key)) = self.names.get(index) {
            if cached == name { return Some(key); }
        }
        let key = omoba_template_ids::ability_by_name(name)?;
        if let Some(label) = omoba_template_ids::try_ability_id_str(key) {
            if index >= self.names.len() { self.names.push((label, key)); }
            else { self.names[index] = (label, key); }
        }
        Some(key)
    }

    fn record(&mut self, caster: Entity, id: &str, rank: i32) -> bool {
        let key = (caster, rank);
        let inserted = if let Some(ranks) = self.ranks.get_mut(id) {
            ranks.insert(key)
        } else {
            self.ranks.insert(id.to_owned(), std::collections::BTreeSet::from([key]));
            true
        };
        if inserted { self.count += 1; }
        inserted
    }
}

/// Source NOT_LEARNABLE abilities (`auto_learn`): every rank whose
/// `required_hero_level` the hero has reached is learned now, without a skill
/// point, in any slot. It runs at the start of the AbilityUpgrades phase in the
/// authority and in every replica, from the hero level they already share, so a
/// replica learns on the same tick. A dead hero catches up when it respawns.
fn settle_learning<const REPLAY: bool, const AUTO: bool>(world: &mut World) {
    if REPLAY && world.try_fetch::<LifeRanksLearned>().is_none() { world.insert(LifeRanksLearned::default()); }
    let replica = REPLAY && world.try_fetch::<crate::runtime::filtered_specs::DisclosedAuthorityCombatTargets>().is_some();
    let mut learn = Vec::new();
    let mut kept = Vec::new();
    if world.try_fetch::<AutoLearnAnnounced>().is_none() { world.insert(AutoLearnAnnounced::default()); }
    let mut learned = Vec::new();
    {
        let entities = world.entities();
        let properties = world.read_storage::<CProperty>();
        let mut heroes = world.write_storage::<Hero>();
        let mut lives = REPLAY.then(|| world.write_resource::<LifeRanksLearned>());
        if let Some(lives) = &mut lives { lives.0.retain(|entity| entities.is_alive(*entity)); }
        let mut announced = world.write_resource::<AutoLearnAnnounced>();
        let mut resolved = 0;
        for (entity, hero, property) in (&entities, &mut heroes, &properties).join() {
            if property.hp <= Fixed64::ZERO { continue; }
            // Capture every birth rank before any slot on this life can advance.
            if lives.as_mut().is_some_and(|lives| lives.0.insert(entity)) {
                let before = learn.len();
                for id in hero.abilities.iter().filter(|id| !id.is_empty()) {
                    let rank = hero.ability_levels.get(id).copied().unwrap_or(0);
                    if rank > 0 { learn.push((entity, id.clone(), rank)); }
                }
                if replica && learn.len() > before {
                    kept.push((entity, hero.ability_cooldowns.clone(), hero.ability_cooldown_totals.clone()));
                }
            }
            if !AUTO { continue; }
            for (slot, id) in hero.abilities.iter().enumerate() {
                if id.is_empty() { continue; }
                let Some(key) = announced.resolve(resolved, id) else { continue };
                resolved += 1;
                let Some(definition) = omoba_template_ids::active_ability_const(key)
                    .filter(|definition| definition.auto_learn) else { continue };
                let start = hero.ability_levels.get(id).copied().unwrap_or(0).max(0);
                if start == 0 && hero.withheld_abilities.contains(id) { continue; }
                let rank = auto_learned_rank(start, definition.max_level,
                    definition.levels.iter().map(|level| level.required_hero_level), hero.level);
                if rank != start {
                    hero.ability_levels.insert(id.clone(), rank);
                    learned.push((entity, slot, id.clone(), rank));
                } else if start > 0 && announced.record(entity, id, start) {
                    // Birth or restored rank: announce once without rerunning on_learn.
                    log::info!("[scripting] learn ability='{}' caster={} rank={}", id, entity.id(), start);
                }
            }
        }
        for (caster, _, skill_id, rank) in &learned { announced.record(*caster, skill_id, *rank); }
        if announced.count > 4096 {
            announced.ranks.retain(|_, ranks| {
                ranks.retain(|(entity, _)| entities.is_alive(*entity));
                !ranks.is_empty()
            });
            announced.count = announced.ranks.values().map(|ranks| ranks.len()).sum();
        }
    }
    // E582: a replica's hero life starts where the disclosure first shows the hero, and its
    // cooldowns are the authority's, which already ran these hooks (a spawn cooldown started in
    // on_learn, C19): the replays keep the cooldowns as disclosed (restore_relearn_cooldowns).
    if !kept.is_empty() { world.insert(RelearnKeptCooldowns(kept)); }
    if learn.is_empty() && learned.is_empty() { return; }
    // Preserve the two global event batches even though the ECS join is shared.
    let mut queue = world.write_resource::<ScriptEventQueue>();
    for (caster, skill_id, rank) in learn {
        queue.push(ScriptEvent::SkillRelearn { caster, skill_id, new_level: rank.clamp(1, i32::from(u8::MAX)) as u8 });
    }
    for (caster, slot, skill_id, rank) in learned {
        log::info!("AbilityAutoLearn slot={} ability='{}' level={}", slot, skill_id, rank);
        queue.push(ScriptEvent::SkillLearn {
            caster, skill_id, new_level: rank.clamp(1, i32::from(u8::MAX)) as u8 });
    }
}

#[cfg(test)]
fn auto_learn_gated_ranks(world: &mut World) {
    settle_learning::<false, true>(world);
}

#[cfg(test)]
#[test]
fn auto_learned_birth_ranks_are_announced_once_per_life() {
    let mut world = World::new();
    world.register::<Hero>();
    world.register::<CProperty>();
    world.insert(ScriptEventQueue::default());
    let born = |world: &mut World| {
        let mut hero = Hero::default();
        hero.abilities = vec!["c17_devotion".into()];
        hero.ability_levels.insert("c17_devotion".into(), 1);
        hero.level = 1;
        world.create_entity().with(hero).with(CProperty { hp: Fixed64::ONE, mhp: Fixed64::ONE, msd: Fixed64::ZERO,
            def_physic: Fixed64::ZERO, def_magic: Fixed64::ZERO }).build()
    };
    let first = born(&mut world);
    let announced = |world: &World| world.read_resource::<AutoLearnAnnounced>().ranks.clone();
    auto_learn_gated_ranks(&mut world);
    assert!(announced(&world)["c17_devotion"].contains(&(first, 1)), "birth rank announced");
    let once = announced(&world);
    auto_learn_gated_ranks(&mut world);
    assert_eq!(announced(&world), once, "announced once per life");
    assert_eq!(world.read_resource::<ScriptEventQueue>().len(), 0, "log only: no learn hook rerun, no rank change");
    let second = born(&mut world);
    auto_learn_gated_ranks(&mut world);
    assert!(announced(&world)["c17_devotion"].contains(&(second, 1)), "a new life announces again");
}

/// Item passives and item auras from the inventories as they stand at the start of the tick,
/// before any system runs: the authority (`begin_moba_match_tick`) and a team replica (before its
/// phases) both hold exactly the previous tick's committed inventories there. A purchase settles in
/// the shop system of the authority only; the replica receives it after its step (E353).
pub fn settle_inventory_modifiers(world: &mut World) {
    super::item::settle_item_passives(world);
    super::item_modifiers::settle_item_auras(world);
}

pub fn drain_pending_ability_upgrades(world: &mut World) {
    super::command_outcome::ensure(world);
    // The attributes the tick-start item passives feed (STATS_* bonuses, see
    // settle_inventory_modifiers), then max-HP buffs. The authority and replicas run these same
    // settles: each is the only writer of its state.
    super::retaliation::retire(world);
    super::attributes::settle_hero_attributes(world);
    settle_health_bonus(world);
    settle_learning::<true, true>(world);
    let drained = {
        let mut q = world.write_resource::<PendingAbilityUpgradeQueue>();
        std::mem::take(&mut q.requests)
    };
    let drain_span = tracing::trace_span!(
        "omoba_core::runtime::drain_pending_ability_upgrades",
        perfetto = true,
        request_count = drained.len(),
    )
    .entered();
    for req in drained {
        if let Err(rejection) = admit_ability_upgrade(world, req.ability_index, req.owner_pid) {
            log::warn!(
                "AbilityUpgrade failed pid={} ability_index={} code={}: {}",
                req.owner_pid,
                req.ability_index,
                rejection.code,
                rejection
            );
            super::command_outcome::reject(world, req.owner_pid, req.correlation, rejection.code);
        }
    }
    drop(drain_span);
}

pub fn handle_ability_cast_from_input(
    world: &mut World,
    ability_index: u32,
    target_pos: Option<omoba_sim::Vec2>,
    target_entity: Option<u32>,
    owner_pid: u32,
) -> Result<(), failure::Error> {
    admit_ability_cast(world, ability_index, target_pos, None, target_entity, owner_pid, 0)
        .map(|_| ())
        .map_err(|rejection| failure::err_msg(rejection.message))
}

/// A vector cast needs its start point. The end comes from the client unchecked: one further than
/// any map from the start is dropped, so its squared distance stays inside `Fixed64`.
fn vector_end_in_reach(target: &SkillTarget, end: omoba_sim::Vec2) -> bool {
    let SkillTarget::Point { x, y } = target else { return false };
    let most = Fixed64::from_i32(100_000);
    [end.x - *x, end.y - *y].iter().all(|gap| (-most..=most).contains(gap))
}

/// Admission only. The queued SkillCast can still be rejected later in the
/// same tick (rank, mana, range, handler); `drain_pending_ability_casts`
/// tracks the returned caster and skill so dispatch can report that too.
fn admit_ability_cast(
    world: &mut World,
    ability_index: u32,
    target_pos: Option<omoba_sim::Vec2>,
    vector_end: Option<omoba_sim::Vec2>,
    target_entity: Option<u32>,
    owner_pid: u32,
    correlation: u32,
) -> Result<(Entity, String, Option<&'static str>), CommandRejection> {
    use super::command_outcome as code;
    register_projection_policy(
        world,
        omb_script_abi::types::projection_policy_ids::HERO_ABILITY,
        "runtime/native/game_processor/handle_ability_cast_from_input",
    );
    if ability_index as usize >= crate::runtime::HERO_ABILITY_SLOTS {
        return Err(CommandRejection::new(code::INVALID_SLOT, format!(
            "AbilityCast: invalid ability_index={} (must be below {}) pid={}",
            ability_index, crate::runtime::HERO_ABILITY_SLOTS, owner_pid
        )));
    }
    let slot = ability_index as usize;

    let caster = player_hero_entity(world, "AbilityCast", owner_pid)
        .map_err(|error| CommandRejection::new(code::NO_HERO, error.to_string()))?;
    if super::command_restriction::restricted(world, caster) {
        return Err(CommandRejection::new(code::HERO_INACTIVE, format!(
            "AbilityCast: hero is command restricted (pid={})", owner_pid)));
    }

    let ability_id = {
        let heroes = world.read_storage::<Hero>();
        let hero = heroes.get(caster).ok_or_else(|| {
            CommandRejection::new(code::NO_HERO, format!(
                "AbilityCast: hero entity vanished before read (pid={})",
                owner_pid
            ))
        })?;
        hero.abilities
            .get(slot)
            .filter(|id| !id.is_empty())
            .cloned()
            .ok_or_else(|| {
                CommandRejection::new(code::ABILITY_NOT_BOUND, format!(
                    "AbilityCast: hero has no ability bound at slot={} (pid={})",
                    slot, owner_pid
                ))
            })?
    };

    {
        let heroes = world.read_storage::<Hero>();
        let hero = heroes.get(caster).ok_or_else(|| {
            CommandRejection::new(code::NO_HERO, format!(
                "AbilityCast: hero entity vanished before gate (pid={})",
                owner_pid
            ))
        })?;
        if !hero.can_use_ability(&ability_id) {
            return Err(CommandRejection::new(code::NOT_LEARNED, format!(
                "AbilityCast: slot={} ability='{}' not learned (pid={})",
                slot, ability_id, owner_pid
            )));
        }
        if !hero.is_on_cooldown(&ability_id) && !hero.has_charge(&ability_id) {
            return Err(CommandRejection::new(code::NO_CHARGE, format!(
                "AbilityCast: slot={} ability='{}' has no stored charge pid={}", slot, ability_id, owner_pid
            )));
        }
        if hero.is_on_cooldown(&ability_id) {
            return Err(CommandRejection::new(code::ON_COOLDOWN, format!(
                "AbilityCast: slot={} ability='{}' still on cooldown ({:.2}s) pid={}",
                slot,
                ability_id,
                hero.get_cooldown(&ability_id).to_f32_for_render(),
                owner_pid
            )));
        }
    }

    // Input shape only: a unit or point ability submitted without that target.
    // The cast is still queued (settlement decides); a later failure reports this.
    let shape = world.try_fetch::<AbilityRegistry>().and_then(|registry| registry.get(&ability_id).map(|def| def.target_type.clone()))
        .and_then(|kind| match kind {
            crate::ability_meta::TargetType::Unit if target_entity.is_none() => Some(code::TARGET_REQUIRED),
            crate::ability_meta::TargetType::Point if target_pos.is_none() => Some(code::TARGET_REQUIRED),
            crate::ability_meta::TargetType::UnitOrPoint if target_entity.is_none() && target_pos.is_none() => Some(code::TARGET_REQUIRED),
            _ => None,
        });

    // A tree-targeted ability (E403) aims at a standing tree's centre, the same on every peer.
    let target_pos = match target_pos {
        Some(pos) if omoba_template_ids::ability_by_name(&ability_id).and_then(omoba_template_ids::ability_const)
            .is_some_and(|def| def.targets_tree) => {
            let regions = world.read_resource::<BlockedRegions>();
            let Some(tree) = super::tree_cut::standing_tree_near(&regions, pos, Fixed64::from_i32(super::tree_cut::TARGET_REACH)) else {
                return Err(CommandRejection::new(code::INVALID_TARGET, format!(
                    "AbilityCast: slot={} ability='{}' needs a standing tree pid={}", slot, ability_id, owner_pid)));
            };
            Some(tree)
        }
        other => other,
    };
    let target = if let Some(entity_id) = target_entity {
        let entities = world.entities();
        (&entities)
            .join()
            .find(|e| e.id() == entity_id)
            .map(SkillTarget::Entity)
            .unwrap_or(SkillTarget::None)
    } else if let Some(pos) = target_pos {
        SkillTarget::Point { x: pos.x, y: pos.y }
    } else {
        SkillTarget::None
    };

    clear_hero_command_queue(world, caster);
    super::cast_windup::cancel(world,caster);
    interrupt_attack_for_accepted_command(world, caster);
    if let SkillTarget::Entity(target) = &target {
        // v3 on_order_targeted (order_targets.rs).
        super::order_targets::record(world, caster, *target, super::order_targets::OrderKind::Cast, Some(&ability_id));
    }

    let direct_input = (correlation != 0 && w16_trace(world))
        .then(|| (owner_pid, correlation, world.read_resource::<Tick>().0));
    world
        .write_resource::<ScriptEventQueue>()
        .push_direct_input(ScriptEvent::SkillCast {
            caster,
            skill_id: ability_id.clone(),
            vector_end: vector_end.filter(|end| vector_end_in_reach(&target, *end)),
            target,
        }, direct_input);

    log::info!(
        "AbilityCast ok pid={} slot={} ability='{}'",
        owner_pid,
        slot,
        ability_id
    );
    Ok((caster, ability_id, shape))
}

pub fn drain_pending_ability_casts(world: &mut World) {
    super::command_outcome::ensure(world);
    world.write_resource::<super::command_outcome::OwnerCommandOutcomes>().begin_casts();
    let drained = {
        let mut q = world.write_resource::<PendingAbilityCastQueue>();
        std::mem::take(&mut q.requests)
    };
    let drain_span = tracing::trace_span!(
        "omoba_core::runtime::drain_pending_ability_casts",
        perfetto = true,
        request_count = drained.len(),
    )
    .entered();
    // E210: kept approaches first (the authority casts those that reached their range), then
    // this tick's requests; one beyond its range becomes an approach instead of a cast.
    let reached = super::cast_approach::advance(world, &drained);
    let fresh: Vec<_> = drained.into_iter().map(|req| (req, true)).collect();
    for (req, fresh) in reached.into_iter().map(|req| (req, false)).chain(fresh) {
        if fresh && super::cast_approach::intercept(world, &req) { continue; }
        match admit_ability_cast(
            world,
            req.ability_index,
            req.target_pos,
            req.vector_end,
            req.target_entity,
            req.owner_pid,
            req.correlation,
        ) {
            Ok((caster, skill_id, shape)) => {
                world.write_resource::<super::command_outcome::OwnerCommandOutcomes>()
                    .track_cast(caster, &skill_id, req.owner_pid, req.correlation, shape);
                if req.correlation != 0 && w16_trace(world) {
                    let tick = world.read_resource::<Tick>().0;
                    eprintln!("W16J|track|{tick}|{}|{}|{}:{}|{skill_id}",req.owner_pid,req.correlation,caster.id(),caster.gen().id());
                }
            }
            Err(rejection) => {
                log::warn!(
                    "AbilityCast failed pid={} ability_index={} code={}: {}",
                    req.owner_pid,
                    req.ability_index,
                    rejection.code,
                    rejection
                );
                super::command_outcome::reject(world, req.owner_pid, req.correlation, rejection.code);
            }
        }
    }
    drop(drain_span);
}

pub fn hero_knowledge_category_for_unit_id(unit_id: &str) -> &'static str {
    match unit_id {
        "tower_dart" => "tower_dart",
        "tower_bomb" => "tower_bomb",
        "tower_ice" => "tower_ice",
        "tower_tack" => "tower_tack",
        "tower_cake_splash" => "tower_cake_splash",
        "tower_boomerang" => "tower_boomerang",
        "tower_arty" => "tower_arty",
        _ => "",
    }
}

fn player_economy_balance(
    world: &World,
    context: &str,
    player_id: u32,
) -> Result<i32, failure::Error> {
    let economy = world
        .try_fetch::<PlayerEconomy>()
        .ok_or_else(|| failure::err_msg(format!("{context}: PlayerEconomy resource is missing")))?;
    economy.balance(player_id).ok_or_else(|| {
        failure::err_msg(format!(
            "{context}: missing player economy account for player_id={player_id}"
        ))
    })
}

fn debit_player_economy(
    world: &mut World,
    context: &str,
    player_id: u32,
    cost: i32,
) -> Result<i32, failure::Error> {
    let is_td = world
        .try_fetch::<crate::runtime::GameMode>()
        .map(|mode| mode.is_td())
        .unwrap_or(false);
    if is_td {
        let tick = world.try_fetch::<Tick>().map(|tick| tick.0).unwrap_or(0);
        let category = match context {
            "TowerPlace" => crate::runtime::TdEconomyCategory::TowerPlace,
            "TowerUpgrade" => crate::runtime::TdEconomyCategory::TowerUpgrade,
            _ => {
                return Err(failure::err_msg(format!(
                    "unknown TD debit context={context}"
                )))
            }
        };
        let mut ledger = world.write_resource::<crate::runtime::TdEconomyLedger>();
        let mut economy = world.write_resource::<PlayerEconomy>();
        return ledger
            .apply(
                &mut economy,
                tick,
                Some(player_id),
                category,
                cost.saturating_neg(),
                context,
            )
            .map(|balance| balance.unwrap_or_default())
            .map_err(|error| failure::err_msg(format!("{context}: {error}")));
    }
    let mut economy = world
        .try_fetch_mut::<PlayerEconomy>()
        .ok_or_else(|| failure::err_msg(format!("{context}: PlayerEconomy resource is missing")))?;
    economy
        .try_debit(player_id, cost)
        .map_err(|error| failure::err_msg(format!("{context}: {error}")))
}

fn credit_player_economy(
    world: &mut World,
    context: &str,
    player_id: u32,
    amount: i32,
) -> Result<i32, failure::Error> {
    let is_td = world
        .try_fetch::<crate::runtime::GameMode>()
        .map(|mode| mode.is_td())
        .unwrap_or(false);
    if is_td {
        let tick = world.try_fetch::<Tick>().map(|tick| tick.0).unwrap_or(0);
        let category = match context {
            "TowerSell" => crate::runtime::TdEconomyCategory::TowerSell,
            "TDCreepBounty" => crate::runtime::TdEconomyCategory::LayerIncome,
            _ => {
                return Err(failure::err_msg(format!(
                    "unknown TD credit context={context}"
                )))
            }
        };
        let mut ledger = world.write_resource::<crate::runtime::TdEconomyLedger>();
        let mut economy = world.write_resource::<PlayerEconomy>();
        return ledger
            .apply(
                &mut economy,
                tick,
                Some(player_id),
                category,
                amount,
                context,
            )
            .map(|balance| balance.unwrap_or_default())
            .map_err(|error| failure::err_msg(format!("{context}: {error}")));
    }
    let mut economy = world
        .try_fetch_mut::<PlayerEconomy>()
        .ok_or_else(|| failure::err_msg(format!("{context}: PlayerEconomy resource is missing")))?;
    economy
        .credit_saturating(player_id, amount)
        .map_err(|error| failure::err_msg(format!("{context}: {error}")))
}

pub fn spawn_td_tower(world: &mut World, pos: Vec2<f32>, unit_id: &str) -> Option<Entity> {
    spawn_td_tower_with_owner(world, pos, unit_id, None)
}

pub fn spawn_td_tower_with_owner(
    world: &mut World,
    pos: Vec2<f32>,
    unit_id: &str,
    owner_pid: Option<u32>,
) -> Option<Entity> {
    let tpl = {
        let reg = world.read_resource::<TowerTemplateRegistry>();
        reg.get(unit_id).cloned()
    };
    let Some(tpl) = tpl else {
        log::warn!("spawn_td_tower: unknown unit_id '{}'", unit_id);
        return None;
    };

    let f32_to_fx = |v: f32| Fixed64::from_raw((v * omoba_sim::fixed::SCALE as f32) as i64);
    let tpl_hp = f32_to_fx(tpl.hp);
    let tprop = TProperty::new(tpl_hp, 0, Fixed64::from_i32(120));
    let tatk = TAttack::new(
        f32_to_fx(tpl.atk),
        f32_to_fx(tpl.asd_interval),
        f32_to_fx(tpl.range),
        f32_to_fx(tpl.bullet_speed),
    );
    let faction = Faction::new(FactionType::Player, 0);
    let vision = CircularVision::new(tpl.range + 100.0, 40.0).with_precision(120);
    let cprop = CProperty {
        hp: tpl_hp,
        mhp: tpl_hp,
        msd: Fixed64::ZERO,
        def_physic: Fixed64::ZERO,
        def_magic: Fixed64::ZERO,
    };

    let spawn_order = world.write_resource::<TowerSpawnOrderCounter>().allocate();
    let entity = world
        .create_entity()
        .with(Pos::from_xy_f32(pos.x, pos.y))
        .with(Tower::new())
        .with(spawn_order)
        .with(IsBuilding)
        .with(tprop)
        .with(cprop)
        .with(tatk)
        .with(faction)
        .with(vision)
        .with(Facing(omoba_sim::Angle::ZERO))
        .with(FacingBroadcast(None))
        .with(TurnSpeed(Fixed64::from_raw(
            (tpl.turn_speed_deg.to_radians() * 1024.0) as i64,
        )))
        .with(CollisionRadius(Fixed64::from_raw(
            (tpl.footprint * 1024.0) as i64,
        )))
        .with(ScriptUnitTag {
            unit_id: unit_id.to_string(),
        })
        .build();

    // 套用英雄知識 buff（enabled + category 有對應才套用）
    {
        let category = hero_knowledge_category_for_unit_id(unit_id);
        let gk_buffs: Vec<(String, String)> = {
            let gk = world.read_resource::<KnowledgeBonusResource>();
            log::info!(
                "[gk_spawn] unit={} category='{}' enabled={} unlocked_nodes={} category_buffs={} global_buffs={}",
                unit_id,
                category,
                gk.enabled,
                gk.unlocked_nodes.len(),
                gk.bonuses_for(category).len(),
                gk.global_bonuses().len(),
            );
            if gk.enabled && !category.is_empty() {
                gk.bonuses_for(category)
                    .iter()
                    .chain(gk.global_bonuses().iter())
                    .cloned()
                    .collect()
            } else {
                Vec::new()
            }
        };
        if !gk_buffs.is_empty() {
            let mut buff_store = world.write_resource::<BuffStore>();
            for (buff_id, payload_str) in &gk_buffs {
                log::info!(
                    "[gk_spawn] applying buff_id='{}' payload={}",
                    buff_id,
                    payload_str
                );
                let payload: serde_json::Value = serde_json::from_str(payload_str)
                    .unwrap_or(serde_json::Value::Object(Default::default()));
                buff_store.add(entity, buff_id, Fixed64::from_raw(i64::MAX), payload);
            }
        }
    }

    if let Some(player_id) = owner_pid {
        let inserted = world
            .write_storage::<PlayerOwner>()
            .insert(entity, PlayerOwner::new(player_id));
        if let Err(e) = inserted {
            log::warn!(
                "spawn_td_tower: failed to attach PlayerOwner({}) to {:?}: {}",
                player_id,
                entity,
                e
            );
        } else {
            let source = crate::runtime::canonical_entity_id(entity);
            let tick = world.try_fetch::<Tick>().map(|tick| tick.0).unwrap_or(0);
            let _ = world
                .read_resource::<crate::runtime::ObservableFactBuffer>()
                .emit(crate::runtime::OrderedFact {
                    key: crate::runtime::FactOrderingKey {
                        tick,
                        phase: crate::runtime::FactPhase::PreStep,
                        canonical_source_order: source,
                        local_ordinal: 0,
                        fact_kind: crate::runtime::FactKind::Ownership,
                    },
                    audience: crate::runtime::FactAudience::VisibilityPolicy(
                        omb_script_abi::types::projection_policy_ids::OWNERSHIP.into(),
                    ),
                    fact: crate::runtime::ObservableFact::Ownership {
                        source,
                        team: player_id,
                    },
                });
        }
    }

    world
        .write_resource::<ScriptEventQueue>()
        .push(ScriptEvent::Spawn { e: entity });
    world.write_resource::<Searcher>().tower.mark_dirty();

    Some(entity)
}

fn validate_tower_place_from_input(
    world: &World,
    tpl: &TowerTemplate,
    pos: Vec2<f32>,
    owner_pid: u32,
) -> Result<(), failure::Error> {
    if player_economy_balance(world, "TowerPlace", owner_pid)? < tpl.cost {
        return Err(failure::err_msg(format!(
            "TowerPlace: insufficient gold pid={} unit_id='{}' cost={}",
            owner_pid, tpl.unit_id, tpl.cost
        )));
    }

    let placement_radius = tpl.placement_radius;
    {
        let regions = world.read_resource::<BlockedRegions>();
        for region in regions.0.iter() {
            if circle_hits_polygon(pos, placement_radius, &region.points) {
                return Err(failure::err_msg(format!(
                    "TowerPlace: blocked by region '{}' pid={} unit_id='{}'",
                    region.name, owner_pid, tpl.unit_id
                )));
            }
        }
    }

    const PATH_HALF_WIDTH: f32 = 64.0;
    {
        let paths = world.read_resource::<BTreeMap<String, Path>>();
        let clear = tower_path_clearance(tpl.placement_radius, PATH_HALF_WIDTH);
        let clear_sq = clear * clear;
        for (name, path) in paths.iter() {
            let cps = &path.check_points;
            for i in 0..cps.len().saturating_sub(1) {
                let a = cps[i].pos;
                let b = cps[i + 1].pos;
                let distance_sq = point_segment_dist_sq(pos, a, b);
                if distance_sq < clear_sq {
                    return Err(failure::err_msg(format!(
                        "TowerPlace: blocked by path '{}' segment={} pid={} unit_id='{}' pos=({:.1},{:.1}) distance={:.2} road_half_width={:.2} footprint={:.2} placement_radius={:.2} required_clearance={:.2}",
                        name,
                        i + 1,
                        owner_pid,
                        tpl.unit_id,
                        pos.x,
                        pos.y,
                        distance_sq.sqrt(),
                        PATH_HALF_WIDTH,
                        tpl.footprint,
                        tpl.placement_radius,
                        clear,
                    )));
                }
            }
        }
    }

    {
        let entities = world.entities();
        let towers = world.read_storage::<Tower>();
        let positions = world.read_storage::<Pos>();
        let tags = world.read_storage::<ScriptUnitTag>();
        let registry = world.read_resource::<TowerTemplateRegistry>();
        for (_entity, _tower, position, tag) in
            (&entities, &towers, &positions, tags.maybe()).join()
        {
            let Some(existing_radius) = tag
                .and_then(|tag| registry.get(&tag.unit_id))
                .map(|tpl| tpl.placement_radius)
            else {
                return Err(failure::err_msg(
                    "TowerPlace: existing tower missing script-owned placement_radius metadata",
                ));
            };
            let (px, py) = position.xy_f32();
            let dx = px - pos.x;
            let dy = py - pos.y;
            let min_d = placement_radius + existing_radius;
            if dx * dx + dy * dy < min_d * min_d {
                return Err(failure::err_msg(format!(
                    "TowerPlace: overlaps tower pid={} unit_id='{}'",
                    owner_pid, tpl.unit_id
                )));
            }
        }
    }

    Ok(())
}

#[inline]
fn tower_path_clearance(placement_radius: f32, path_half_width: f32) -> f32 {
    placement_radius + path_half_width
}

pub fn handle_tower_spawn_from_input(
    world: &mut World,
    kind_id: u32,
    pos: omoba_sim::Vec2,
    owner_pid: u32,
) -> Result<Entity, failure::Error> {
    register_projection_policy(
        world,
        omb_script_abi::types::projection_policy_ids::TOWER,
        "runtime/native/game_processor/handle_tower_spawn_from_input",
    );
    let tid = omoba_template_ids::TowerId(kind_id as u16);
    let unit_id = omoba_template_ids::tower_id_str(tid);
    if unit_id.is_empty() || unit_id == "?" {
        return Err(failure::err_msg(format!(
            "TowerPlace: unknown tower_kind_id {} (pid={})",
            kind_id, owner_pid
        )));
    }

    let pos_f32 = Vec2::new(pos.x.to_f32_for_render(), pos.y.to_f32_for_render());
    let tpl = {
        let reg = world.read_resource::<TowerTemplateRegistry>();
        reg.get(unit_id)
            .cloned()
            .ok_or_else(|| failure::err_msg(format!("TowerPlace: unknown unit_id '{}'", unit_id)))?
    };
    validate_tower_place_from_input(world, &tpl, pos_f32, owner_pid)?;
    let entity =
        spawn_td_tower_with_owner(world, pos_f32, unit_id, Some(owner_pid)).ok_or_else(|| {
            failure::err_msg(format!(
                "spawn_td_tower returned None for unit_id='{}'",
                unit_id
            ))
        })?;
    debit_player_economy(world, "TowerPlace", owner_pid, tpl.cost)?;
    log::info!(
        "TowerPlace ok pid={} kind_id={} unit_id='{}' cost={} pos=({:.1},{:.1}) entity={:?}",
        owner_pid,
        kind_id,
        unit_id,
        tpl.cost,
        pos_f32.x,
        pos_f32.y,
        entity
    );
    Ok(entity)
}

pub fn drain_pending_tower_spawns(world: &mut World) {
    let drained = {
        let mut q = world.write_resource::<PendingTowerSpawnQueue>();
        std::mem::take(&mut q.requests)
    };
    let drain_span = tracing::trace_span!(
        "omoba_core::runtime::drain_pending_tower_spawns",
        perfetto = true,
        request_count = drained.len(),
    )
    .entered();
    for req in drained {
        if let Err(e) = handle_tower_spawn_from_input(world, req.kind_id, req.pos, req.owner_pid) {
            log::warn!(
                "TowerPlace failed pid={} kind_id={}: {}",
                req.owner_pid,
                req.kind_id,
                e
            );
        }
    }
    drop(drain_span);
}

pub fn handle_tower_sell_from_input(
    world: &mut World,
    tower_entity_id: u32,
    owner_pid: u32,
) -> Result<(), failure::Error> {
    register_projection_policy(
        world,
        omb_script_abi::types::projection_policy_ids::TOWER,
        "runtime/native/game_processor/handle_tower_sell_from_input",
    );
    let target_entity = {
        let entities = world.entities();
        let towers = world.read_storage::<Tower>();
        (&entities, &towers)
            .join()
            .find(|(entity, _)| entity.id() == tower_entity_id)
            .map(|(entity, _)| entity)
    }
    .ok_or_else(|| {
        failure::err_msg(format!(
            "TowerSell: tower entity id={} not found / not a Tower (pid={})",
            tower_entity_id, owner_pid
        ))
    })?;

    {
        let factions = world.read_storage::<Faction>();
        match factions.get(target_entity) {
            Some(f) if f.faction_id == FactionType::Player => {}
            Some(f) => {
                return Err(failure::err_msg(format!(
                    "TowerSell: tower id={} not Player-owned (faction={:?}, pid={})",
                    tower_entity_id, f.faction_id, owner_pid
                )));
            }
            None => {
                return Err(failure::err_msg(format!(
                    "TowerSell: tower id={} has no Faction component (pid={})",
                    tower_entity_id, owner_pid
                )));
            }
        }
    }
    {
        let owners = world.read_storage::<PlayerOwner>();
        match owners.get(target_entity) {
            Some(owner) if owner.player_id == owner_pid => {}
            Some(owner) => {
                return Err(failure::err_msg(format!(
                    "TowerSell: tower id={} owner_pid={} rejected requester pid={}",
                    tower_entity_id, owner.player_id, owner_pid
                )));
            }
            None => {
                return Err(failure::err_msg(format!(
                    "TowerSell: tower id={} has no PlayerOwner (pid={})",
                    tower_entity_id, owner_pid
                )));
            }
        }
    }

    let refund = {
        let tags = world.read_storage::<ScriptUnitTag>();
        let reg = world.read_resource::<TowerTemplateRegistry>();
        let towers = world.read_storage::<Tower>();
        let ureg = world.read_resource::<TowerUpgradeRegistry>();
        let base_spend = tags
            .get(target_entity)
            .and_then(|tag| reg.get(&tag.unit_id))
            .map(|tpl| tpl.cost)
            .unwrap_or(0);
        let upgrade_spend = if let (Some(tower), Some(tag)) =
            (towers.get(target_entity), tags.get(target_entity))
        {
            let mut total = 0i32;
            for path in 0..3u8 {
                for level in 1..=tower.upgrade_levels[path as usize] {
                    if let Some(def) = ureg.get(&tag.unit_id, path, level) {
                        total = total.saturating_add(def.cost);
                    }
                }
            }
            total
        } else {
            0
        };
        world
            .try_fetch::<crate::runtime::TdEconomyRules>()
            .map(|rules| rules.sell_refund(base_spend.saturating_add(upgrade_spend)))
            .unwrap_or_else(|| {
                // Non-TD compatibility path; TD worlds always install TdEconomyRules.
                base_spend.saturating_mul(3) / 4 + upgrade_spend.saturating_mul(3) / 4
            })
    };

    credit_player_economy(world, "TowerSell", owner_pid, refund)?;

    world
        .write_resource::<BuffStore>()
        .remove_all_for(target_entity);
    world
        .write_resource::<Vec<Outcome>>()
        .push(Outcome::EntityRemoved {
            entity: target_entity,
        });

    log::info!(
        "TowerSell ok pid={} entity_id={} refund={}",
        owner_pid,
        tower_entity_id,
        refund
    );
    Ok(())
}

pub fn drain_pending_tower_sells(world: &mut World) {
    let drained = {
        let mut q = world.write_resource::<PendingTowerSellQueue>();
        std::mem::take(&mut q.requests)
    };
    let drain_span = tracing::trace_span!(
        "omoba_core::runtime::drain_pending_tower_sells",
        perfetto = true,
        request_count = drained.len(),
    )
    .entered();
    for req in drained {
        if let Err(e) = handle_tower_sell_from_input(world, req.tower_entity_id, req.owner_pid) {
            log::warn!(
                "TowerSell failed pid={} entity_id={}: {}",
                req.owner_pid,
                req.tower_entity_id,
                e
            );
        }
    }
    drop(drain_span);
}

pub fn handle_tower_upgrade_from_input(
    world: &mut World,
    tower_entity_id: u32,
    path: u8,
    _level_hint: u8,
    owner_pid: u32,
) -> Result<(), failure::Error> {
    register_projection_policy(
        world,
        omb_script_abi::types::projection_policy_ids::TOWER,
        "runtime/native/game_processor/handle_tower_upgrade_from_input",
    );
    if path >= 3 {
        return Err(failure::err_msg(format!(
            "TowerUpgrade: invalid path={} (must be 0..=2) pid={}",
            path, owner_pid
        )));
    }

    let target = {
        let entities = world.entities();
        let towers = world.read_storage::<Tower>();
        let tags = world.read_storage::<ScriptUnitTag>();
        (&entities, &towers, &tags)
            .join()
            .find(|(entity, _, _)| entity.id() == tower_entity_id)
            .map(|(entity, tower, tag)| (entity, tower.upgrade_levels, tag.unit_id.clone()))
    };
    let (target_entity, levels, unit_id) = target.ok_or_else(|| {
        failure::err_msg(format!(
            "TowerUpgrade: tower id={} not found / not a Tower (pid={})",
            tower_entity_id, owner_pid
        ))
    })?;

    {
        let factions = world.read_storage::<Faction>();
        match factions.get(target_entity) {
            Some(f) if f.faction_id == FactionType::Player => {}
            Some(f) => {
                return Err(failure::err_msg(format!(
                    "TowerUpgrade: tower id={} not Player-owned (faction={:?}, pid={})",
                    tower_entity_id, f.faction_id, owner_pid
                )));
            }
            None => {
                return Err(failure::err_msg(format!(
                    "TowerUpgrade: tower id={} has no Faction component (pid={})",
                    tower_entity_id, owner_pid
                )));
            }
        }
    }
    {
        let owners = world.read_storage::<PlayerOwner>();
        match owners.get(target_entity) {
            Some(owner) if owner.player_id == owner_pid => {}
            Some(owner) => {
                return Err(failure::err_msg(format!(
                    "TowerUpgrade: tower id={} owner_pid={} rejected requester pid={}",
                    tower_entity_id, owner.player_id, owner_pid
                )));
            }
            None => {
                return Err(failure::err_msg(format!(
                    "TowerUpgrade: tower id={} has no PlayerOwner (pid={})",
                    tower_entity_id, owner_pid
                )));
            }
        }
    }

    if let Err(rej) = tower_upgrade_rules::validate_upgrade(levels, path) {
        return Err(failure::err_msg(format!(
            "TowerUpgrade: rule rejection eid={} path={} levels={:?} -> {:?} (pid={})",
            tower_entity_id, path, levels, rej, owner_pid
        )));
    }
    let next_level = levels[path as usize] + 1;

    let def = {
        let reg = world.read_resource::<TowerUpgradeRegistry>();
        reg.get(&unit_id, path, next_level).cloned()
    }
    .ok_or_else(|| {
        failure::err_msg(format!(
            "TowerUpgrade: no UpgradeDef for kind={} path={} level={} (pid={})",
            unit_id, path, next_level, owner_pid
        ))
    })?;

    if player_economy_balance(world, "TowerUpgrade", owner_pid)? < def.cost {
        return Err(failure::err_msg(format!(
            "TowerUpgrade: insufficient gold (need {}) for kind={} path={} level={} (pid={})",
            def.cost, unit_id, path, next_level, owner_pid
        )));
    }

    debit_player_economy(world, "TowerUpgrade", owner_pid, def.cost)?;

    let mut flags_to_add = Vec::new();
    let mut stat_mods = Vec::new();
    for (effect_idx, effect) in def.effects.iter().enumerate() {
        match effect {
            UpgradeEffect::BehaviorFlag { flag } => flags_to_add.push(flag.clone()),
            UpgradeEffect::StatMod { key, value, op: _ } => {
                let buff_id = format!("upgrade_{}_{}_{}", path, next_level, effect_idx);
                let key = canonical_upgrade_stat_key(key).into_owned();
                stat_mods.push((buff_id, json!({ key: *value })));
            }
        }
    }
    for (buff_id, payload) in stat_mods {
        world.write_resource::<BuffStore>().add(
            target_entity,
            &buff_id,
            omoba_sim::Fixed64::from_raw(i64::MAX),
            payload,
        );
    }

    {
        let mut towers = world.write_storage::<Tower>();
        if let Some(tower) = towers.get_mut(target_entity) {
            for flag in flags_to_add {
                if !tower.upgrade_flags.iter().any(|existing| existing == &flag) {
                    tower.upgrade_flags.push(flag);
                }
            }
            tower.upgrade_levels[path as usize] = next_level;
            if let Some(active_ability) = &def.active_ability {
                tower.active_ability = Some(TowerActiveAbilityState::ready(
                    active_ability.ability_id.clone(),
                ));
            }
        }
    }

    log::info!(
        "TowerUpgrade ok pid={} eid={} kind={} path={} level={} cost={}",
        owner_pid,
        tower_entity_id,
        unit_id,
        path,
        next_level,
        def.cost
    );
    Ok(())
}

fn canonical_upgrade_stat_key(key: &str) -> Cow<'_, str> {
    if let Some(stat_key) = StatKey::from_str_key(key) {
        return Cow::Borrowed(stat_key.as_str());
    }
    if let Some(stat_key) = omb_script_abi::stat_keys::ALL
        .iter()
        .copied()
        .find(|stat_key| format!("{:?}", stat_key) == key)
    {
        return Cow::Borrowed(stat_key.as_str());
    }
    Cow::Borrowed(key)
}

pub fn handle_tower_target_priority_from_input(
    world: &mut World,
    tower_entity_id: u32,
    priority: TowerTargetPriority,
    owner_pid: u32,
) -> Result<(), failure::Error> {
    let target_entity = {
        let entities = world.entities();
        let towers = world.read_storage::<Tower>();
        (&entities, &towers)
            .join()
            .find(|(entity, _)| entity.id() == tower_entity_id)
            .map(|(entity, _)| entity)
    }
    .ok_or_else(|| {
        failure::err_msg(format!(
            "SetTowerTargetPriority: tower id={} not found / not a Tower (pid={})",
            tower_entity_id, owner_pid
        ))
    })?;

    {
        let owners = world.read_storage::<PlayerOwner>();
        match owners.get(target_entity) {
            Some(owner) if owner.player_id == owner_pid => {}
            Some(owner) => {
                return Err(failure::err_msg(format!(
                    "SetTowerTargetPriority: tower id={} owner_pid={} rejected requester pid={}",
                    tower_entity_id, owner.player_id, owner_pid
                )));
            }
            None => {
                return Err(failure::err_msg(format!(
                    "SetTowerTargetPriority: tower id={} has no PlayerOwner (pid={})",
                    tower_entity_id, owner_pid
                )));
            }
        }
    }
    {
        let mut towers = world.write_storage::<Tower>();
        let Some(tower) = towers.get_mut(target_entity) else {
            return Err(failure::err_msg(format!(
                "SetTowerTargetPriority: tower id={} vanished before write (pid={})",
                tower_entity_id, owner_pid
            )));
        };
        tower.target_priority = priority;
    }
    log::info!(
        "SetTowerTargetPriority ok pid={} eid={} priority={}",
        owner_pid,
        tower_entity_id,
        priority.as_str()
    );
    Ok(())
}

pub fn drain_pending_tower_target_priorities(world: &mut World) {
    let drained = {
        let mut q = world.write_resource::<PendingTowerTargetPriorityQueue>();
        std::mem::take(&mut q.requests)
    };
    let drain_span = tracing::trace_span!(
        "omoba_core::runtime::drain_pending_tower_target_priorities",
        perfetto = true,
        request_count = drained.len(),
    )
    .entered();
    for req in drained {
        if let Err(e) = handle_tower_target_priority_from_input(
            world,
            req.tower_entity_id,
            req.priority,
            req.owner_pid,
        ) {
            log::warn!(
                "SetTowerTargetPriority failed pid={} eid={} priority={}: {}",
                req.owner_pid,
                req.tower_entity_id,
                req.priority.as_str(),
                e
            );
        }
    }
    drop(drain_span);
}

pub fn drain_pending_tower_upgrades(world: &mut World) {
    let drained = {
        let mut q = world.write_resource::<PendingTowerUpgradeQueue>();
        std::mem::take(&mut q.requests)
    };
    let drain_span = tracing::trace_span!(
        "omoba_core::runtime::drain_pending_tower_upgrades",
        perfetto = true,
        request_count = drained.len(),
    )
    .entered();
    for req in drained {
        if let Err(e) = handle_tower_upgrade_from_input(
            world,
            req.tower_entity_id,
            req.path,
            req.level,
            req.owner_pid,
        ) {
            log::warn!(
                "TowerUpgrade failed pid={} eid={} path={}: {}",
                req.owner_pid,
                req.tower_entity_id,
                req.path,
                e
            );
        }
    }
    drop(drain_span);
}

/// After a committed use: the catalog's `shares_cooldown_with` items in the same inventory start
/// the used item's cooldown (source StartCooldown(ability:GetCooldown(-1)) / AbilitySharedCooldown),
/// then a single-use item is removed.
fn finish_item_use(world: &mut World, hero_entity: Entity, slot_i: usize, item_id: &str, cooldown: f32) {
    let shared = omoba_template_ids::MOBA_ITEM_CATALOG.iter().find(|item| item.id == item_id)
        .map_or(&[][..], |item| item.shares_cooldown_with);
    if !shared.is_empty() {
        if let Some(inventory) = world.write_storage::<Inventory>().get_mut(hero_entity) {
            for (index, slot) in inventory.slots.iter_mut().enumerate() {
                if let Some(instance) = slot.as_mut().filter(|instance| index != slot_i && shared.contains(&instance.item_id.as_str())) {
                    instance.cooldown_remaining = cooldown;
                }
            }
        }
    }
    spend_consumable_item(world, hero_entity, slot_i, item_id);
}

/// The script id of a catalog item: its v3 id (item_grant::source_id, `item_<catalog id>` for a
/// ported item). An item script still registered under its source key answers to it too
/// (ScriptRegistry::get_ability). A hero document's item (never sold, no source) is listed under
/// its v3 id `item_<key>` itself and its hero's DLL registers it there.
pub(crate) fn item_script_id(item_id: &str) -> Option<&'static str> {
    let item = omoba_template_ids::MOBA_ITEM_CATALOG.iter().find(|item| item.id == item_id)?;
    match item.source_ref {
        Some(_) => super::item_grant::source_id(item.id),
        None => item.id.starts_with("item_").then_some(item.id),
    }
}

/// v3 `cost.charges` (scope hero): a charged item's uses live in the hero's
/// `Hero::ability_charges` under `item:<id>`, shared by every copy it carries and recharging with
/// its other charges (persisting through death and selling, as the hero's own state).
pub(crate) fn item_charge_key(item_id: &str) -> String { format!("item:{item_id}") }

/// A scripted item's cast point (catalog `cast`, v3 `cast.cast_point`), when it has one: dispatch
/// holds the use in `cast_windup::ItemWindups` until it passes.
pub(crate) fn item_cast(item_id: &str) -> Option<omoba_template_ids::MobaItemCastConst> {
    #[cfg(test)]
    if let Some(cast) = TEST_ITEM_CASTS.with(|casts| casts.borrow().get(item_id).copied()) { return Some(cast); }
    omoba_template_ids::MOBA_ITEM_CATALOG.iter().find(|item| item.id == item_id).and_then(|item| item.cast)
}

#[cfg(test)]
thread_local! {
    /// Cast points a test gives catalog items (no catalog item has one yet), for every world it
    /// steps on its thread: the authority and its in-process team replicas alike.
    pub(crate) static TEST_ITEM_CASTS: std::cell::RefCell<BTreeMap<String, omoba_template_ids::MobaItemCastConst>> = Default::default();
}

fn item_charges(item_id: &str) -> Option<omoba_template_ids::MobaItemChargesConst> {
    omoba_template_ids::MOBA_ITEM_CATALOG.iter().find(|item| item.id == item_id).and_then(|item| item.charges)
}

/// Starts the charges of each charged item in `inventory` the hero has not held before.
/// The heroes' item charge rows (`item:<id>`) the authority has announced to the teams.
#[derive(Default)]
struct AnnouncedItemCharges(std::collections::BTreeSet<(Entity, String)>);

/// A charged item's row that appeared since the last batch (primed when a hero came to hold the
/// item: item_tick, or a use's admission) goes out as a committed charge, as a spent one does,
/// so every team that sees the hero holds it (E cover14: the opponents' replica had no
/// `item:earth_wall_book` after a purchase, the hero's baseline being older). Authority only.
fn announce_primed_item_charges(world: &mut World, charges: &mut BTreeMap<(u64, u32), (Entity, String)>) {
    if world.try_fetch::<crate::runtime::filtered_specs::DisclosedAuthorityCombatTargets>().is_some()
        || world.try_fetch::<specs::storage::MaskedStorage<Hero>>().is_none() { return; }
    let mut announced = world.remove::<AnnouncedItemCharges>().unwrap_or_default();
    {
        let entities = world.entities();
        let heroes = world.read_storage::<Hero>();
        announced.0.retain(|(entity, key)| heroes.get(*entity).is_some_and(|hero| hero.ability_charges.contains_key(key)));
        for (entity, hero) in (&entities, &heroes).join() {
            for key in hero.ability_charges.keys().filter(|key| key.starts_with("item:")) {
                if announced.0.contains(&(entity, key.clone())) { continue; }
                announced.0.insert((entity, key.clone()));
                let Some(item) = omoba_template_ids::MOBA_ITEM_CATALOG.iter().find(|item| item.charges.is_some() && item_charge_key(item.id) == *key) else { continue };
                charges.entry((crate::runtime::canonical_entity_id(entity), Hero::ITEM_CHARGE_SLOT | u32::from(item.catalog_id)))
                    .or_insert_with(|| (entity, key.clone()));
            }
        }
    }
    world.insert(announced);
}

pub(crate) fn prime_inventory_charges(hero: &mut Hero, inventory: &Inventory) {
    for instance in inventory.slots.iter().flatten() {
        if let Some(spec) = item_charges(&instance.item_id) { item_charge_ready_with(hero, &instance.item_id, spec); }
    }
}

/// Whether the hero holds a use of a charged item, priming its charges when it has none yet.
fn item_charge_ready_with(hero: &mut Hero, item_id: &str, spec: omoba_template_ids::MobaItemChargesConst) -> bool {
    let key = item_charge_key(item_id);
    hero.prime_charges(&key, spec.max, spec.restore, spec.initial);
    hero.has_charge(&key)
}

/// Whether the owner may use the item by its charges: always for an item without them.
fn item_charge_ready(world: &World, owner: Entity, item_id: &str) -> bool {
    let Some(spec) = item_charges(item_id) else { return true };
    world.write_storage::<Hero>().get_mut(owner).is_some_and(|hero| item_charge_ready_with(hero, item_id, spec))
}

/// An item whose active is a generated script (items.dll registers it with `kind = item`).
fn scripted_item(world: &World, item_id: &str) -> bool {
    let Some(script) = item_script_id(item_id) else { return false };
    let script = super::scripting::ScriptRegistry::v3_item_id(script);
    world.try_fetch::<super::initialization::ScriptedItems>().is_some_and(|items| items.0.contains(&script))
}

/// The target of a scripted item use by the item's catalog rule: none, an explicit point in
/// range, a living unit of the item's team in range (visible, not magic immune unless allowed), or
/// for `unit_or_point` either one (a named unit is checked as a unit target).
fn scripted_item_target(world: &World, rule: omoba_template_ids::MobaItemTargetConst, owner_pos: omoba_sim::Vec2, owner_faction: &Faction,
    target_pos: Option<omoba_sim::Vec2>, target_life: Option<Entity>, point_explicit: bool, target_named: bool,
) -> Result<SkillTarget, failure::Error> {
    use omoba_template_ids::MobaItemTargetShapeConst as Shape;
    // unit_or_point: a named unit is checked as a unit target, anything else as a point
    let shape = match rule.shape { Shape::UnitOrPoint if target_named => Shape::Unit, Shape::UnitOrPoint => Shape::Point, shape => shape };
    Ok(match shape {
        Shape::Self_ => SkillTarget::None,
        Shape::Point => {
            let Some(point) = target_pos.filter(|_| point_explicit && !target_named && target_life.is_none()) else {
                return Err(failure::err_msg("ItemUse: point item requires an explicit point and no entity"));
            };
            if rule.range > Fixed64::ZERO && !within_item_range(owner_pos, point, rule.range) {
                return Err(failure::err_msg("ItemUse: point is out of range"));
            }
            SkillTarget::Point { x: point.x, y: point.y }
        }
        Shape::Unit | Shape::UnitOrPoint => {
            let Some(target) = target_life.filter(|_| !point_explicit && target_named) else {
                return Err(failure::err_msg("ItemUse: unit item requires a disclosed entity and no explicit point"));
            };
            let hp = world.read_storage::<CProperty>().get(target).map(|p| p.hp);
            let faction = world.read_storage::<Faction>().get(target).cloned();
            let pos = world.read_storage::<Pos>().get(target).map(|p| p.0);
            let (Some(hp), Some(faction), Some(pos)) = (hp, faction, pos) else {
                return Err(failure::err_msg("ItemUse: target unavailable"));
            };
            if !same_live_item_target(world, target) || hp <= Fixed64::ZERO || !item_faction_matches(rule.team, &owner_faction, &faction) {
                return Err(failure::err_msg("ItemUse: target is not a living unit of the item's team"));
            }
            if rule.exclude_heroes && world.read_storage::<Hero>().get(target).is_some() {
                return Err(failure::err_msg("ItemUse: target is a hero"));
            }
            if rule.range > Fixed64::ZERO && !within_item_range(owner_pos, pos, rule.range) {
                return Err(failure::err_msg("ItemUse: target is out of range"));
            }
            let viewer = u32::try_from(owner_faction.team_id).unwrap_or(0);
            if rule.requires_visible && !item_target_seen(world, target, viewer) {
                return Err(failure::err_msg("ItemUse: target is not visible"));
            }
            if !super::magic_immunity::admits_target(&world.read_resource::<BuffStore>(), Some(owner_faction), Some(&faction), target, rule.include_magic_immune) {
                return Err(failure::err_msg("ItemUse: target is magic immune"));
            }
            SkillTarget::Entity(target)
        }
    })
}

/// Admits a scripted item use like `apply_resolved_item_use` admits its own effects (owner,
/// slot, cooldown, catalog target, mana) and queues `ScriptEvent::ItemCast`; spends nothing.
fn queue_scripted_item_use(
    world: &mut World, owner: Entity, owner_pid: u32, slot_i: usize, item_id: &str,
    target_pos: Option<omoba_sim::Vec2>, target_life: Option<Entity>, point_explicit: bool, target_named: bool,
) -> Result<(), failure::Error> {
    use omoba_template_ids::MobaItemTargetShapeConst as Shape;
    if !owner_item_life_intact(world, owner, owner_pid) || !active_hero_context_allows(world, owner, owner_pid) {
        return Err(failure::err_msg("ItemUse: owner life or context changed"));
    }
    if super::command_restriction::restricted(world, owner) {
        return Err(failure::err_msg("ItemUse: hero is command restricted"));
    }
    if slot_i >= INVENTORY_SLOTS || !slot_still_ready(world, owner, slot_i, item_id) {
        return Err(failure::err_msg("ItemUse: item missing or on cooldown"));
    }
    let owner_alive = world.read_storage::<CProperty>().get(owner).is_some_and(|p| p.hp > Fixed64::ZERO);
    let owner_pos = world.read_storage::<Pos>().get(owner).map(|pos| pos.0);
    let owner_faction = world.read_storage::<Faction>().get(owner).cloned();
    let (true, Some(owner_pos), Some(owner_faction)) = (owner_alive, owner_pos, owner_faction) else {
        return Err(failure::err_msg("ItemUse: owner state unavailable"));
    };
    let target = scripted_item_target(world, catalog_item_target(item_id), owner_pos, &owner_faction, target_pos, target_life,
        point_explicit, target_named)?;
    if scripted_item_mana(world, owner, item_id).is_none() {
        return Err(failure::err_msg("ItemUse: not enough mana"));
    }
    if !item_charge_ready(world, owner, item_id) {
        return Err(failure::err_msg("ItemUse: no charges"));
    }
    if world.try_fetch::<super::cast_windup::ItemWindups>().is_some_and(|items| items.0.contains_key(&owner)) {
        return Err(failure::err_msg("ItemUse: an item cast point is in progress"));
    }
    let mut events = world.try_fetch_mut::<ScriptEventQueue>().ok_or_else(|| failure::err_msg("ItemUse: script queue unavailable"))?;
    events.push(ScriptEvent::ItemCast { owner, owner_pid, slot: slot_i as u32, item_id: item_id.to_owned(), target, released: false });
    Ok(())
}

/// The owner's mana pool after paying the item's catalog mana cost, where the match runs mana:
/// `Some(None)` when nothing is paid, `None` when the pool cannot pay.
fn scripted_item_mana(world: &World, owner: Entity, item_id: &str) -> Option<Option<crate::runtime::ability_runtime::ManaPool>> {
    let cost = omoba_template_ids::MOBA_ITEM_CATALOG.iter().find(|item| item.id == item_id).map_or(Fixed64::ZERO, |item| item.mana_cost);
    let managed = world.try_fetch::<crate::runtime::MobaMatch>().is_some_and(|state| state.config.mana_enabled);
    // A replica holds no MobaMatch; a hero with a mana pool plays a match that runs mana. It refuses
    // what the authority refuses, and the authority's mana is what it then receives, so it pays nothing.
    if cost > Fixed64::ZERO && !managed && world.try_fetch::<crate::runtime::filtered_specs::DisclosedAuthorityCombatTargets>().is_some() {
        let heroes = world.read_storage::<Hero>();
        let payable = heroes.get(owner).and_then(|hero| hero.mana_pool.as_ref()).is_none_or(|pool| pool.current() >= cost);
        return payable.then_some(None);
    }
    if cost <= Fixed64::ZERO || !managed { return Some(None); }
    let mut pool = world.read_storage::<Hero>().get(owner)?.mana_pool.clone()?;
    pool.spend(cost).ok()?;
    Some(Some(pool))
}

/// Settles a scripted item use: the item must still be in its slot and ready and the mana still
/// payable; then the use commits (cooldown, shared cooldowns, consumable, mana) and the owner's
/// unit hooks see it. `false`: nothing committed, its effects are dropped. A `refund` (v3
/// `refund` in the item's cast) commits the use without its mana or without its cooldowns; the
/// mana must still be payable, as when the cast began.
fn commit_scripted_item_use(world: &mut World, owner: Entity, owner_pid: u32, slot_i: usize, item_id: &str,
    target: Option<Entity>, target_point: Option<(i64, i64)>, refund: crate::comp::ItemRefund) -> bool {
    if !owner_item_life_intact(world, owner, owner_pid) || !slot_still_ready(world, owner, slot_i, item_id) {
        return false;
    }
    let Some(pool) = scripted_item_mana(world, owner, item_id) else { return false };
    let Some(cooldown) = world.read_resource::<ItemRegistry>().get(item_id).map(|cfg| cfg.cooldown) else { return false };
    if !item_charge_ready(world, owner, item_id) { return false; }
    let cooldown = if refund.cooldown { 0.0 } else { cooldown };
    // a refunded cooldown gives the use back too. The authority's charges are what a replica receives,
    // so it spends none itself: it may release a use the authority refused at the edge of its range.
    let replica = world.try_fetch::<crate::runtime::filtered_specs::DisclosedAuthorityCombatTargets>().is_some();
    if !refund.cooldown && !replica && item_charges(item_id).is_some() {
        if let Some(hero) = world.write_storage::<Hero>().get_mut(owner) { hero.consume_charge(&item_charge_key(item_id)); }
    }
    if let Some(pool) = pool.filter(|_| !refund.mana) {
        if let Some(hero) = world.write_storage::<Hero>().get_mut(owner) { hero.mana_pool = Some(pool); }
    }
    if let Some(Some(instance)) = world.write_storage::<Inventory>().get_mut(owner).and_then(|inv| inv.slots.get_mut(slot_i)) {
        instance.cooldown_remaining = cooldown;
    }
    finish_item_use(world, owner, slot_i, item_id, cooldown);
    super::shop::note_shop_undo_item_committed(world, owner_pid);
    crate::runtime::native::moba_match::break_home_speed_up(world, owner);
    if let Some(mut events) = world.try_fetch_mut::<ScriptEventQueue>() {
        events.push(ScriptEvent::ItemUsed { owner, item_id: item_id.to_owned() });
    }
    publish_item_use(world, owner, item_id, target, target_point);
    true
}

/// The committed use as a successful cast fact `item:<id>` (presentation only: the user's
/// item cues for every team that sees the user, like a hero ability's cast), and where it
/// landed (a unit or a ground point) for the cues played at the target.
fn publish_item_use(world: &World, owner: Entity, item_id: &str, target: Option<Entity>, target_point: Option<(i64, i64)>) {
    use super::scripting::{ScriptVisualEvent, ScriptVisualEventKind};
    let tick = world.read_resource::<crate::runtime::Tick>().0;
    let mut event = ScriptVisualEvent::new(ScriptVisualEventKind::SkillCast, owner, tick);
    event.skill_id = Some(format!("{}{}", crate::runtime::presentation_cue::ITEM_CAST_PREFIX, item_id));
    event.ability_rank = 1;
    event.secondary = target;
    event.target_point = if target.is_some() { None } else { target_point };
    super::scripting::dispatch::publish_successful_cast_facts(world, &mut [event]);
}

/// A committed use of a single-use item (catalog `consumable`) removes it; passives rebuild.
fn spend_consumable_item(world: &mut World, hero_entity: Entity, slot_i: usize, item_id: &str) {
    if !omoba_template_ids::MOBA_ITEM_CATALOG.iter().any(|item| item.id == item_id && item.consumable) { return; }
    let removed = world.write_storage::<Inventory>().get_mut(hero_entity)
        .and_then(|inventory| inventory.slots.get_mut(slot_i))
        .filter(|slot| slot.as_ref().is_some_and(|instance| instance.item_id == item_id))
        .map(|slot| *slot = None).is_some();
    if removed {
        if let Some(effects) = world.write_storage::<super::comp::ItemEffects>().get_mut(hero_entity) { effects.dirty = true; }
    }
}

fn catalog_item_target(item_id: &str) -> omoba_template_ids::MobaItemTargetConst {
    omoba_template_ids::MOBA_ITEM_CATALOG
        .iter()
        .find(|item| item.id == item_id)
        .map(|item| item.target)
        .unwrap_or(omoba_template_ids::MobaItemTargetConst::SELF)
}

fn item_effect_matches_target(active: &ActiveEffect, shape: omoba_template_ids::MobaItemTargetShapeConst) -> bool {
    use omoba_template_ids::MobaItemTargetShapeConst::*;
    match (shape, active) {
        (Self_, ActiveEffect::SelfControlCleanse {} | ActiveEffect::ChannelHeal { .. } | ActiveEffect::Shield { .. } | ActiveEffect::SprintBuff { .. } | ActiveEffect::RestoreMana { .. }
            | ActiveEffect::DamageReduce { .. } | ActiveEffect::HeadshotNext { .. } | ActiveEffect::ApplyModifiers { .. }) => true,
        (Point, ActiveEffect::PointNova { .. }) => true,
        (Unit, ActiveEffect::UnitHex { .. } | ActiveEffect::UnitHeal { .. }) => true,
        _ => false,
    }
}

/// Authored floats are quantized once at the catalog boundary. Execution rejects
/// a non-positive or oversized fixed amount. It does not convert through f32
/// and it does not replace the effect with the catalog value.
fn checked_item_fixed(value: Fixed64, maximum_units: i64) -> Result<Fixed64, failure::Error> {
    let maximum = maximum_units.saturating_mul(1024);
    if value <= Fixed64::ZERO || value.raw() > maximum {
        return Err(failure::err_msg("ItemUse: invalid targeted amount"));
    }
    Ok(value)
}

fn item_life_from_parts(index: u32, generation: u32) -> Option<Entity> {
    let generation = i32::try_from(generation).ok().filter(|value| *value > 0)?;
    Some(Entity::new(index, specs::world::Generation::new(generation)))
}

fn owner_item_life_intact(world: &World, owner: Entity, owner_pid: u32) -> bool {
    let alive = world.entities().is_alive(owner);
    let owns_player = world.read_storage::<PlayerOwner>().get(owner)
        .is_some_and(|owner_component| owner_component.player_id == owner_pid);
    alive && owns_player && player_hero_entity(world, "ItemUse", owner_pid).ok() == Some(owner)
}

/// Overwrite any client owner fields with the packed authoritative identity.
/// Generation is the high 32 bits and the ECS index is the low 32 bits.
/// Generation 0 clears both fields. It is not the current hero.
pub fn overwrite_item_owner_canonical(item: &mut ItemUse, canonical_actor: u64) {
    let index = (canonical_actor & u64::from(u32::MAX)) as u32;
    let generation = (canonical_actor >> 32) as u32;
    if generation == 0 {
        item.owner_entity = None;
        item.owner_generation = None;
        return;
    }
    item.owner_entity = Some(index);
    item.owner_generation = Some(generation);
}

/// Write this world's actor index and generation. Authority generation is not copied.
pub fn write_local_item_actor(item: &mut ItemUse, actor: Entity) {
    let generation = actor.gen().id();
    if generation <= 0 {
        item.owner_entity = None;
        item.owner_generation = None;
        return;
    }
    item.owner_entity = Some(actor.id());
    item.owner_generation = Some(generation as u32);
}

/// Drop forged owner life and forged target life from a reference-free payload.
/// `target_entity` stays, because legacy non-secure commands still name an index.
pub fn clear_untrusted_item_life(input: &mut PlayerInput) {
    if let Some(ProtoAction::ItemUse(item)) = input.action.as_mut() {
        item.owner_entity = None;
        item.owner_generation = None;
        item.target_generation = None;
    }
}

/// Earliest ECS owner boundary. A missing pair stamps the submitting player's
/// current hero. A present pair is kept only when that exact entity still owns
/// the player and is still that player's current hero. Failure does not rewrite
/// the command onto whoever is current. A half pair is refused.
pub fn seal_item_use_owner(world: &World, player_id: u32, input: &mut PlayerInput) -> bool {
    let Some(ProtoAction::ItemUse(item)) = input.action.as_mut() else {
        return true;
    };
    match (item.owner_entity, item.owner_generation) {
        (None, None) => match player_hero_entity(world, "ItemUse", player_id) {
            Ok(hero) => {
                write_local_item_actor(item, hero);
                true
            }
            Err(_) => false,
        },
        (Some(index), Some(generation)) => item_life_from_parts(index, generation)
            .is_some_and(|owner| owner_item_life_intact(world, owner, player_id)),
        _ => false,
    }
}

/// Canonical id of an already sealed ItemUse owner. None drops the input.
/// This does not fall back to whichever hero the player controls now.
pub fn canonical_item_owner(world: &World, player_id: u32, item: &ItemUse) -> Option<u64> {
    let owner = item_life_from_parts(item.owner_entity?, item.owner_generation?)?;
    owner_item_life_intact(world, owner, player_id).then(|| crate::runtime::canonical_entity_id(owner))
}

/// Same pending record the input tick queues. Tests and the tick must not diverge.
pub fn pending_item_use_from_command(owner_pid: u32, item: &ItemUse) -> crate::comp::PendingItemUse {
    let target_pos = item.target_pos.as_ref().map(|point| {
        omoba_sim::Vec2::new(
            omoba_sim::Fixed64::from_raw(point.x as i64),
            omoba_sim::Fixed64::from_raw(point.y as i64),
        )
    });
    crate::comp::PendingItemUse {
        item_slot: item.item_slot,
        target_pos,
        point_explicit: item.point_explicit.unwrap_or(false),
        target_entity: item.target_entity,
        target_generation: item.target_generation,
        owner_pid,
        owner_index: item.owner_entity,
        owner_generation: item.owner_generation,
        lives_bound: false,
        owner_entity: None,
        target_life: None,
    }
}

/// Bind owner and disclosed-unit life once. A paired owner index and generation
/// was stamped at trusted acceptance; this first bind uses that pair and does
/// not search for the current hero. A missing pair is the legacy in-process
/// resolution of the current hero, once. A half pair is not a hero. A later
/// call must not replace a bound life.
pub fn bind_queued_item_lives(world: &World) {
    let mut queue = world.write_resource::<PendingItemUseQueue>();
    for action in &mut queue.requests {
        let crate::comp::PendingItemAction::Use(request) = action else { continue; };
        if request.lives_bound { continue; }
        request.owner_entity = match (request.owner_index, request.owner_generation) {
            (Some(index), Some(generation)) => item_life_from_parts(index, generation),
            (None, None) => player_hero_entity(world, "ItemUse", request.owner_pid).ok(),
            _ => None,
        };
        // Resolution may be None. The raw index and generation stay; drain reads
        // them as shape presence and must not treat this None as a missing field.
        request.target_life = match (request.target_entity, request.target_generation) {
            (Some(index), Some(generation)) => item_life_from_parts(index, generation),
            (Some(index), None) => entity_by_id(world, index),
            (None, _) => None,
        };
        request.lives_bound = true;
    }
}

fn within_item_range(origin: omoba_sim::Vec2, point: omoba_sim::Vec2, range: Fixed64) -> bool {
    let delta = point - origin;
    delta.length_squared() <= range * range
}

fn item_damage_boundary_open(world: &World, target: Entity) -> bool {
    crate::runtime::moba_damage_allowed(world, target)
        && !world.try_fetch::<crate::runtime::filtered_specs::DisclosedAuthorityCombatTargets>()
            .is_some_and(|targets| targets.0.contains(&target))
}

/// Whether a named item target passes the visibility admission: on the authority, by the team's
/// vision. A team replica runs only the uses the authority accepted (accepted inputs) and holds
/// none of its vision sources, so the target it is handed passes (C dragon-ally-6: the replica
/// refused 巨龍 on an allied hero as unseen while the authority used it).
fn item_target_seen(world: &World, target: Entity, viewer_team: u32) -> bool {
    world.try_fetch::<crate::runtime::filtered_specs::DisclosedAuthorityCombatTargets>().is_some()
        || item_entity_visible_to_team(world, target, viewer_team)
}

fn same_live_item_target(world: &World, entity: Entity) -> bool {
    world.entities().is_alive(entity) && entity_by_id(world, entity.id()) == Some(entity)
}

/// Same precedence as committed `entity_visible_to_team`, read from ECS components.
/// Occluder checks use the public segment test. A missing occluder resource is an empty set.
pub(crate) fn item_entity_visible_to_team(world: &World, target: Entity, viewer_team: u32) -> bool {
    entity_visible_to_team_in(world, world.try_fetch::<crate::runtime::MobaMatch>().as_deref(), target, viewer_team)
}

/// The same, for a caller that already holds the match (the match tick borrows it mutably).
pub(crate) fn entity_visible_to_team_in(world: &World, state: Option<&crate::runtime::MobaMatch>, target: Entity, viewer_team: u32) -> bool {
    TeamSight::new(world, viewer_team).sees(state, target)
}

/// What one team sees now, for a caller that asks about many targets while nothing changes: the
/// team's eyes and the occluders are read once, at the first target that needs them.
pub(crate) struct TeamSight<'a> {
    world: &'a World,
    team: u32,
    eyes: std::cell::OnceCell<TeamEyes>,
    occluders: std::cell::OnceCell<crate::runtime::comp::vision_occluder::IndexedVisionOccluders>,
}

/// The eyes of a team from west to east, and how far the farthest sees.
struct TeamEyes { rows: Vec<(Entity, omoba_sim::Vec2, VisionSource)>, reach: Fixed64 }

impl TeamEyes {
    fn of(mut rows: Vec<(Entity, omoba_sim::Vec2, VisionSource)>) -> Self {
        rows.sort_by_key(|(entity, pos, _)| (pos.x, entity.id()));
        let reach = rows.iter().map(|(_, _, source)| source.radius).max().unwrap_or(Fixed64::ZERO).max(Fixed64::ZERO);
        Self { rows, reach }
    }
    /// Those that may be near enough to see `at`.
    fn about(&self, at: omoba_sim::Vec2) -> &[(Entity, omoba_sim::Vec2, VisionSource)] {
        let from = self.rows.partition_point(|(_, pos, _)| pos.x < at.x - self.reach);
        let rows = &self.rows[from..];
        &rows[..rows.partition_point(|(_, pos, _)| pos.x <= at.x + self.reach)]
    }
}

impl<'a> TeamSight<'a> {
    pub(crate) fn new(world: &'a World, team: u32) -> Self { Self { world, team, eyes: Default::default(), occluders: Default::default() } }

    /// What the team sees through those of these units that are its eyes.
    pub(crate) fn through(world: &'a World, team: u32, units: impl Iterator<Item = Entity>) -> Self {
        let sight = Self::new(world, team);
        let (sources, positions) = (world.read_storage::<VisionSource>(), world.read_storage::<Pos>());
        let eyes = units.filter_map(|unit| Some((unit, positions.get(unit)?.0, sources.get(unit).filter(|source| source.team == team).copied()?))).collect();
        let _ = sight.eyes.set(TeamEyes::of(eyes));
        sight
    }

    /// [`item_entity_visible_to_team`].
    pub(crate) fn sees_now(&self, target: Entity) -> bool {
        self.sees(self.world.try_fetch::<crate::runtime::MobaMatch>().as_deref(), target)
    }

    pub(crate) fn sees(&self, state: Option<&crate::runtime::MobaMatch>, target: Entity) -> bool {
    let (world, viewer_team) = (self.world, self.team);
    let (scope_kind, owner_team, override_kind, team) = {
        let factions = world.read_storage::<Faction>();
        let scopes = world.read_storage::<ReplicationScope>();
        let overrides = world.read_storage::<VisibilityOverride>();
        let team = factions.get(target).map(|faction| faction.team_id.max(0) as u32).unwrap_or(0);
        let scope = scopes.get(target).copied().unwrap_or(ReplicationScope {
            kind: ReplicationScopeKind::Vision,
            owner_team: Some(team),
        });
        let override_kind = overrides.get(target).and_then(|rule| {
            (rule.team.is_none() || rule.team == Some(viewer_team)).then_some(rule.kind)
        });
        (scope.kind, scope.owner_team, override_kind, team)
    };
    if scope_kind == ReplicationScopeKind::ServerOnly {
        return false;
    }
    if override_kind == Some(VisibilityOverrideKind::ForceHide) {
        return false;
    }
    if scope_kind == ReplicationScopeKind::Public || override_kind == Some(VisibilityOverrideKind::ForceShow) {
        return true;
    }
    if scope_kind == ReplicationScopeKind::OwnerTeam && owner_team == Some(viewer_team) {
        return true;
    }
    let occluders = self.occluders.get_or_init(|| world.try_fetch::<VisionOccluderSet>().map(|set| set.committed()).unwrap_or_default());
    let brushes = world.try_fetch::<crate::runtime::brush_vision::BrushVisionRegions>();
    let brush_revealed=override_kind==Some(VisibilityOverrideKind::RevealBrush);
    let attack_revealed = state.is_some_and(|state|
            state.brush_reveal_teams(target).any(|team|team==viewer_team)
                && world.read_storage::<CProperty>().get(target).is_some_and(|p|p.hp>Fixed64::ZERO));
    // A team never loses its own units to high ground.
    let high_ground = world.try_fetch::<crate::runtime::comp::vision_occluder::HighGround>()
        .filter(|_| team != viewer_team).map_or_else(Default::default, |ground| *ground);
        let positions = world.read_storage::<Pos>();
        let Some(target_pos) = positions.get(target).map(|pos| pos.0) else { return false; };
        let profile = world.read_storage::<StealthProfile>().get(target).map(|profile| profile.stealth_level).unwrap_or(0);
        let buffs = world.try_fetch::<BuffStore>();
        // Invisibility hides a unit from the other teams only (E645, same rule as Wave B).
        let stealth = if team == viewer_team { 0 } else { buffs.as_ref().map_or(profile, |buffs| buffs.visible_stealth_level(target, profile)) };
        if attack_revealed && stealth == 0 { return true; }
        // A carrier that provides vision is seen by the other teams (E392; same rule as Wave B).
        let provided = stealth == 0 && team != viewer_team
            && buffs.as_ref().is_some_and(|buffs| buffs.has(target, super::ability_runtime::PROVIDES_VISION));
        let eyes = self.eyes.get_or_init(|| {
            let sources = world.read_storage::<VisionSource>();
            let entities = world.entities();
            TeamEyes::of((&entities, &positions, &sources).join().filter(|(_, _, source)| source.team == viewer_team)
                .map(|(entity, pos, source)| (entity, pos.0, *source)).collect())
        });
    // An origin and whether it sees up to high ground (flyers and reveal zones; same rule as Wave B).
    let clear = |origin: omoba_sim::Vec2, sees_high_ground: bool| {
        (brush_revealed || brushes.as_ref().is_none_or(|regions| crate::runtime::brush_vision::brush_allows_vision(regions, origin, target_pos)))
            && (sees_high_ground || !high_ground.hides(origin, target_pos))
            && occluders.line_of_sight(origin, target_pos) == crate::runtime::comp::vision_occluder::LosResult::Clear
    };
    eyes.about(target_pos).iter().any(|&(entity, pos, source)| source.detection_level >= stealth
            && (target_pos - pos).length_squared() <= source.radius * source.radius
            && clear(pos, buffs.as_ref().is_some_and(|buffs| super::rules::world::flying_sight(buffs, entity))))
        || (provided && clear(target_pos, true))
        // True-sight zones detect every stealth level (same rule as Wave B).
        || world.try_fetch::<super::reveal_zone::RevealZones>().is_some_and(|zones| zones.sources().any(|(_, zone)| zone.team == viewer_team
            && zone.detection_level >= stealth && (target_pos - zone.center).length_squared() <= zone.radius * zone.radius && clear(zone.center, true)))
    }
}

fn slot_still_ready(world: &World, hero: Entity, slot_i: usize, item_id: &str) -> bool {
    world.read_storage::<Inventory>().get(hero)
        .and_then(|inventory| inventory.slots.get(slot_i))
        .and_then(|slot| slot.as_ref())
        .is_some_and(|instance| instance.item_id == item_id && instance.cooldown_remaining <= 0.0)
}

/// Point and unit items never queue, never approach, and never clear hero commands.
/// A legal point with zero victims still commits cooldown. Any refusal returns before writes.
fn item_faction_matches(rule: omoba_template_ids::MobaItemTeamConst, source: &Faction, target: &Faction) -> bool {
    use omoba_template_ids::MobaItemTeamConst;
    match rule {
        MobaItemTeamConst::Enemy => target.team_id > 0 && target.team_id != source.team_id,
        MobaItemTeamConst::Hostile => source.is_hostile_to(target),
        MobaItemTeamConst::Ally => target.team_id > 0 && target.team_id == source.team_id,
        // a scripted item's `both`: either side of a fight
        MobaItemTeamConst::Any => source.is_hostile_to(target) || (target.team_id > 0 && target.team_id == source.team_id),
    }
}

fn commit_targeted_item_use(
    world: &mut World,
    hero_entity: Entity,
    owner_pid: u32,
    slot_i: usize,
    item_id: &str,
    cooldown: f32,
    active: &ActiveEffect,
    rule: omoba_template_ids::MobaItemTargetConst,
    target_pos: Option<omoba_sim::Vec2>,
    target_life: Option<Entity>,
    point_explicit: bool,
    target_named: bool,
    charged_mana: Option<crate::runtime::ability_runtime::ManaPool>,
) -> Result<(), failure::Error> {
    use omoba_template_ids::{MobaItemOutOfRangeConst, MobaItemTargetShapeConst, MobaItemTeamConst};
    let team_ok = match active {
        ActiveEffect::UnitHeal { .. } => rule.team == MobaItemTeamConst::Ally,
        _ => matches!(rule.team, MobaItemTeamConst::Enemy | MobaItemTeamConst::Hostile),
    };
    if rule.out_of_range != MobaItemOutOfRangeConst::Reject || rule.range <= Fixed64::ZERO
        || !team_ok || !rule.requires_visible {
        return Err(failure::err_msg("ItemUse: targeted contract is not reject-visible for its team"));
    }
    let playing = world.try_fetch::<crate::runtime::MobaMatch>()
        .is_some_and(|state| state.phase == crate::runtime::MobaMatchPhase::Playing);
    if !playing {
        return Err(failure::err_msg("ItemUse: match is not playing"));
    }
    if !owner_item_life_intact(world, hero_entity, owner_pid) {
        return Err(failure::err_msg("ItemUse: owner life changed before commit"));
    }
    if world.try_fetch::<BuffStore>().is_none() {
        return Err(failure::err_msg("ItemUse: buff store unavailable"));
    }
    let owner_hp = world.read_storage::<CProperty>().get(hero_entity).map(|property| property.hp);
    let owner_pos = world.read_storage::<Pos>().get(hero_entity).map(|pos| pos.0);
    let owner_faction = world.read_storage::<Faction>().get(hero_entity).cloned();
    let (Some(owner_hp), Some(owner_pos), Some(owner_faction)) = (owner_hp, owner_pos, owner_faction) else {
        return Err(failure::err_msg("ItemUse: owner state unavailable"));
    };
    if owner_hp <= Fixed64::ZERO {
        return Err(failure::err_msg("ItemUse: owner is dead"));
    }
    if owner_faction.team_id <= 0 {
        return Err(failure::err_msg("ItemUse: owner team is not targeted"));
    }
    let viewer_team = owner_faction.team_id as u32;
    let victims = match (rule.shape, active) {
        (MobaItemTargetShapeConst::Point, ActiveEffect::PointNova { damage, radius, skip_buildings, control, hit, .. }) => {
            if let Some(control)=control {checked_item_fixed(control.duration,60)?;}
            // Failed resolution is not an absent field. A named index or generation,
            // including a malformed or orphan pair, is the wrong shape for a point.
            if !point_explicit || target_pos.is_none() || target_named || target_life.is_some() {
                return Err(failure::err_msg("ItemUse: point item requires an explicit point and no entity"));
            }
            let point = target_pos.expect("explicit point checked");
            if !within_item_range(owner_pos, point, rule.range) {
                return Err(failure::err_msg("ItemUse: point is out of range"));
            }
            let damage = checked_item_fixed(*damage, 1_000_000)?;
            let radius = checked_item_fixed(*radius, 2_000)?;
            let mut found: Vec<Entity> = {
                let entities = world.entities();
                let properties = world.read_storage::<CProperty>();
                let factions = world.read_storage::<Faction>();
                let positions = world.read_storage::<Pos>();
                (&entities, &properties, &factions, &positions).join().filter_map(|(entity, property, faction, pos)| {
                    if property.hp <= Fixed64::ZERO || !item_faction_matches(rule.team, &owner_faction, faction) {
                        return None;
                    }
                    let delta = pos.0 - point;
                    (delta.length_squared() <= radius * radius).then_some(entity)
                }).collect()
            };
            found.retain(|entity| {
                item_entity_visible_to_team(world, *entity, viewer_team)
                    && item_damage_boundary_open(world, *entity)
                    && !(*skip_buildings && world.read_storage::<IsBuilding>().get(*entity).is_some())
                    // A search without MAGIC_IMMUNE_ENEMIES (E188, item_ignite_book.lua) skips them.
                    && !(hit.excludes_magic_immune && super::magic_immunity::is_magic_immune(&world.read_resource::<BuffStore>(), *entity))
            });
            found.sort_by_key(|entity| (entity.id(), entity.gen().id()));
            (damage, found)
        }
        (MobaItemTargetShapeConst::Unit, ActiveEffect::UnitHex { damage,healing_reduction,control,.. }) => {
            if let Some(control)=control {checked_item_fixed(control.duration,60)?;}
            if let Some(reduction)=healing_reduction {
                if reduction.multiplier<Fixed64::ZERO || reduction.multiplier>=Fixed64::ONE {return Err(failure::err_msg("ItemUse: invalid healing multiplier"));}
                checked_item_fixed(reduction.duration,60)?;
            }
            if point_explicit || !target_named || target_life.is_none() {
                return Err(failure::err_msg("ItemUse: unit item requires a disclosed entity and no explicit point"));
            }
            let target = target_life.expect("disclosed entity checked");
            if control.is_some()&&world.read_storage::<IsBuilding>().get(target).is_some(){
                return Err(failure::err_msg("ItemUse: control requires a non-building target"));
            }
            if !same_live_item_target(world, target) {
                return Err(failure::err_msg("ItemUse: target is stale"));
            }
            let hp = world.read_storage::<CProperty>().get(target).map(|property| property.hp);
            let faction = world.read_storage::<Faction>().get(target).cloned();
            let pos = world.read_storage::<Pos>().get(target).map(|position| position.0);
            let (Some(hp), Some(faction), Some(pos)) = (hp, faction, pos) else {
                return Err(failure::err_msg("ItemUse: target is not a living enemy"));
            };
            if hp <= Fixed64::ZERO || !item_faction_matches(rule.team, &owner_faction, &faction) {
                return Err(failure::err_msg("ItemUse: target is not a living enemy"));
            }
            if !within_item_range(owner_pos, pos, rule.range) {
                return Err(failure::err_msg("ItemUse: target is out of range"));
            }
            if !item_target_seen(world, target, viewer_team) {
                return Err(failure::err_msg("ItemUse: target is not visible"));
            }
            if !item_damage_boundary_open(world, target) {
                return Err(failure::err_msg("ItemUse: target is not attackable"));
            }
            // Magic immunity (E179): an enemy-target item cannot pick a magic-immune unit.
            if !super::magic_immunity::admits_target(&world.read_resource::<BuffStore>(), Some(&owner_faction), Some(&faction), target, false) {
                return Err(failure::err_msg("ItemUse: target is magic immune"));
            }
            (checked_item_fixed(*damage, 1_000_000)?, vec![target])
        }
        (MobaItemTargetShapeConst::Unit, ActiveEffect::UnitHeal { amount }) => {
            if point_explicit || !target_named || target_life.is_none() {
                return Err(failure::err_msg("ItemUse: unit item requires a disclosed entity and no explicit point"));
            }
            let target = target_life.expect("disclosed entity checked");
            if world.read_storage::<IsBuilding>().get(target).is_some() || !same_live_item_target(world, target) {
                return Err(failure::err_msg("ItemUse: heal target is a building or stale"));
            }
            let hp = world.read_storage::<CProperty>().get(target).map(|property| property.hp);
            let faction = world.read_storage::<Faction>().get(target).cloned();
            let pos = world.read_storage::<Pos>().get(target).map(|position| position.0);
            let (Some(hp), Some(faction), Some(pos)) = (hp, faction, pos) else {
                return Err(failure::err_msg("ItemUse: target is not a living ally"));
            };
            if hp <= Fixed64::ZERO || !item_faction_matches(rule.team, &owner_faction, &faction) {
                return Err(failure::err_msg("ItemUse: target is not a living ally"));
            }
            if !within_item_range(owner_pos, pos, rule.range) {
                return Err(failure::err_msg("ItemUse: target is out of range"));
            }
            (checked_item_fixed(*amount, 1_000_000)?, vec![target])
        }
        _ => return Err(failure::err_msg("ItemUse: effect does not match authored target contract")),
    };
    if !slot_still_ready(world, hero_entity, slot_i, item_id) {
        return Err(failure::err_msg("ItemUse: source item changed before commit"));
    }
    let (damage, mut victims) = victims;
    if matches!(rule.shape, MobaItemTargetShapeConst::Unit) {
        if victims.len() != 1 || !same_live_item_target(world, victims[0]) {
            return Err(failure::err_msg("ItemUse: target changed before commit"));
        }
    } else {
        victims.retain(|entity| same_live_item_target(world, *entity));
    }
    if !owner_item_life_intact(world, hero_entity, owner_pid) {
        return Err(failure::err_msg("ItemUse: owner life changed before commit"));
    }
    if let Some(pool) = charged_mana {
        world.write_storage::<Hero>().get_mut(hero_entity)
            .expect("owner life checked within item transaction").mana_pool = Some(pool);
    }
    for target in victims {
        if let ActiveEffect::UnitHeal { .. } = active {
            let pos = world.read_storage::<Pos>().get(target).map_or(omoba_sim::Vec2::ZERO, |p| p.0);
            tag_item(world, item_id);
            world.write_resource::<Vec<Outcome>>().push(Outcome::Heal { pos, target, amount: damage });
            continue;
        }
        // Physical/magical item damage (E176) meets armor and magic resistance like any packet.
        use omoba_content_model::moba_items::ItemDamageType;
        // Source TrackingProjectile (E184): the same effects ride a homing flight and land on
        // arrival (OnProjectileHitUnit); a dodge retires a dodgeable one. Immunity is decided there.
        if let ActiveEffect::UnitHex {projectile:Some(projectile),damage_type,control,healing_reduction,hit,..}=active {
            use super::ability_projectile as flight;
            let spec=flight::Spec {source_id:hero_entity.id(),source_generation:hero_entity.gen().id() as u32,
                ability:item_id.to_owned(),motion:flight::Motion::Homing {target_id:target.id(),target_generation:target.gen().id() as u32},
                speed:projectile.speed,radius:Fixed64::ZERO,distance:Fixed64::ZERO,lifetime:Fixed64::from_i32(10),max_hits:1,
                wall:flight::WallPolicy::Pass,target_lost:flight::TargetLostPolicy::Expire,caster_death:flight::CasterDeathPolicy::Continue,
                amount:damage,kind:match damage_type {ItemDamageType::Physical=>omb_script_abi::types::DamageKind::Physical,ItemDamageType::Magical=>omb_script_abi::types::DamageKind::Magical,
                    ItemDamageType::Pure=>omb_script_abi::types::DamageKind::Pure},
                profile:item_damage_profile(hit),slow:hit.slow,control:control.as_ref().map(|c|(c.kind,c.duration)),dot:None,
                buildings:world.read_storage::<IsBuilding>().get(target).is_some(),forced:None};
            let mut payload=spec.payload();
            if projectile.dodgeable {payload=flight::with_dodgeable(payload);}
            if projectile.vision>Fixed64::ZERO {payload=flight::with_vision(payload,projectile.vision);}
            if let Some(reduction)=healing_reduction {payload=flight::with_healing_reduction(payload,reduction.multiplier,reduction.duration);}
            world.write_resource::<Vec<Outcome>>().push(Outcome::AddBuff {target:hero_entity,buff_id:flight::BUFF.to_owned(),duration:spec.lifetime,payload: payload.into()});
            continue;
        }
        let hit = match active { ActiveEffect::UnitHex {hit,..} | ActiveEffect::PointNova {hit,..} => *hit, _ => Default::default() };
        // A building in an area with its own building damage (E188, IsBuilding branch) takes
        // only that amount: no control, slow or damage over time.
        let building_hit = hit.building_damage.filter(|_| world.read_storage::<IsBuilding>().get(target).is_some());
        let damage = building_hit.unwrap_or(damage);
        match active {
            ActiveEffect::UnitHex { damage_type: kind @ (ItemDamageType::Physical | ItemDamageType::Magical), .. }
            | ActiveEffect::PointNova { damage_type: kind @ (ItemDamageType::Physical | ItemDamageType::Magical), .. } => {
                let pos = world.read_storage::<Pos>().get(target).map_or(omoba_sim::Vec2::ZERO, |p| p.0);
                let (phys, magi) = if *kind == ItemDamageType::Physical { (damage, Fixed64::ZERO) } else { (Fixed64::ZERO, damage) };
                tag_item(world, item_id);
                world.write_resource::<Vec<Outcome>>().push(Outcome::Damage { pos, phys, magi, real: Fixed64::ZERO,
                    source: hero_entity, target, damage_profile: item_damage_profile(&hit), predeclared: false });
            }
            _ => {
                if super::battle_log::on(world) { super::battle_log::label(world, item_id); }
                super::damage_types::dealt_by(world, Some(item_id));
                apply_checked_direct_damage(world, Some(hero_entity), target, damage);
                super::damage_types::dealt_by(world, None);
            }
        }
        if building_hit.is_some() { continue; }
        if let ActiveEffect::UnitHex {control:Some(control),..} | ActiveEffect::PointNova {control:Some(control),..}=active {
            if world.read_storage::<CProperty>().get(target).is_some_and(|p|p.hp>Fixed64::ZERO) {
                // An area's script applies its control directly (ApplyDataDrivenModifier), so a
                // magic-immune unit it found is still controlled (E188, item_rockfall_book.lua).
                let payload = if matches!(active, ActiveEffect::PointNova {..}) { super::magic_immunity::pierce_payload() } else { serde_json::json!({}) };
                world.write_resource::<BuffStore>().add(target,control.kind.as_str(),control.duration,payload);
            }
        }
        if world.read_storage::<CProperty>().get(target).is_some_and(|p|p.hp>Fixed64::ZERO) {
            let caster = omb_script_abi::types::EntityHandle { id: hero_entity.id(), gen: hero_entity.gen().id() as u32 };
            // Source dummy.lua Slow: one named ability slow (the item id) on the target.
            if let Some((reduction, duration)) = hit.slow {
                world.write_resource::<BuffStore>().add(target, &omb_script_abi::buff_ids::generic_slow_buff_id(item_id, caster), duration,
                    serde_json::json!({"move_speed_bonus": -reduction.raw(), "__aggregation_family": "generic_ability_slow"}));
            }
            // A datadriven OnIntervalThink Damage: the existing discrete periodic damage.
            if let (Some((tick, interval, duration, spell)), Some(kind)) = (hit.dot, item_damage_kind(active)) {
                use super::ability_runtime::periodic_damage::PeriodicDamageSpec;
                let rate = Fixed64::from_raw((i128::from(tick.raw()) * 1024 / i128::from(interval.raw().max(1))) as i64);
                let mut payload = PeriodicDamageSpec::with_interval(PeriodicDamageSpec::payload(rate, caster, kind), interval);
                if spell { payload = PeriodicDamageSpec::with_spell(payload); }
                world.write_resource::<BuffStore>().add(target, &omb_script_abi::buff_ids::generic_dot_buff_id(item_id, caster), duration, payload);
            }
        }
        if let ActiveEffect::UnitHex {healing_reduction:Some(reduction),..}=active {
            if world.read_storage::<CProperty>().get(target).is_some_and(|p|p.hp>Fixed64::ZERO) {
                world.write_resource::<BuffStore>().grant_healing_reduction(target,reduction.multiplier,reduction.duration);
            }
        }
    }
    // AddFOWViewer at the point (E188, item_rockfall_book.lua): caster-team sight.
    if let (ActiveEffect::PointNova { hit: ItemHit { vision: Some((radius, duration)), .. }, .. }, Some(point)) = (active, target_pos) {
        if let Some(payload) = super::reveal_zone::sight_payload(hero_entity.id(), hero_entity.gen().id() as u32, point, *radius, false, None) {
            world.write_resource::<Vec<Outcome>>().push(Outcome::AddBuff { target: hero_entity,
                buff_id: super::reveal_zone::BUFF.to_owned(), duration: *duration, payload: payload.into() });
        }
    }
    {
        let mut inventories = world.write_storage::<Inventory>();
        if let Some(inventory) = inventories.get_mut(hero_entity) {
            if let Some(Some(instance)) = inventory.slots.get_mut(slot_i) {
                if instance.item_id == item_id {
                    instance.cooldown_remaining = cooldown;
                }
            }
        }
    }
    finish_item_use(world, hero_entity, slot_i, item_id, cooldown);
    log::info!("ItemUse targeted ok slot={} item={} cooldown={}s", slot_i, item_id, cooldown);
    super::shop::note_shop_undo_item_committed(world, owner_pid);
    Ok(())
}

pub fn handle_item_use_from_input(
    world: &mut World,
    item_slot: u32,
    target_pos: Option<omoba_sim::Vec2>,
    target_entity: Option<u32>,
    owner_pid: u32,
    point_explicit: bool,
) -> Result<(), failure::Error> {
    let hero_entity = player_hero_entity(world, "ItemUse", owner_pid)?;
    // Direct calls resolve the current hero and the current target index.
    // Queued commands carry the owner and target lives stamped at trusted
    // acceptance. This function does not read those lives. A failed lookup
    // leaves the raw index named; it does not become a no-target point.
    let target_named = target_entity.is_some();
    let target_life = target_entity.and_then(|id| entity_by_id(world, id));
    apply_resolved_item_use(
        world, item_slot, target_pos, target_life, hero_entity, owner_pid, point_explicit, target_named,
    )
}

fn apply_resolved_item_use(
    world: &mut World,
    item_slot: u32,
    target_pos: Option<omoba_sim::Vec2>,
    target_life: Option<Entity>,
    hero_entity: Entity,
    owner_pid: u32,
    point_explicit: bool,
    target_named: bool,
) -> Result<(), failure::Error> {
    register_projection_policy(
        world,
        omb_script_abi::types::projection_policy_ids::ITEM,
        "runtime/native/game_processor/handle_item_use_from_input",
    );
    if !owner_item_life_intact(world, hero_entity, owner_pid) {
        return Err(failure::err_msg("ItemUse: owner life changed before commit"));
    }
    if !active_hero_context_allows(world, hero_entity, owner_pid) {
        return Err(failure::err_msg("ItemUse: inactive, paused or mismatched owner context"));
    }
    if super::command_restriction::restricted(world, hero_entity) {
        return Err(failure::err_msg("ItemUse: hero is command restricted"));
    }
    // 原作 MUTED／HEXED：不能使用道具（rules::vocab::state::MUTE）。
    if world.read_resource::<BuffStore>().is_muted(hero_entity) {
        return Err(failure::err_msg("ItemUse: hero is muted"));
    }
    let slot_i = item_slot as usize;
    if slot_i >= INVENTORY_SLOTS {
        return Err(failure::err_msg(format!(
            "ItemUse: invalid slot={} (max {}) pid={}",
            slot_i, INVENTORY_SLOTS, owner_pid
        )));
    }

    let (item_cfg, can_use) = {
        let invs = world.read_storage::<Inventory>();
        let reg = world.read_resource::<ItemRegistry>();
        if let Some(inv) = invs.get(hero_entity) {
            if let Some(Some(inst)) = inv.slots.get(slot_i) {
                let cfg = reg.get(&inst.item_id);
                let ready = inst.cooldown_remaining <= 0.0;
                (cfg, ready)
            } else {
                (None, false)
            }
        } else {
            (None, false)
        }
    };
    let cfg = match item_cfg {
        Some(c) => c,
        None => {
            return Err(failure::err_msg(format!(
                "ItemUse: empty slot={} or unknown item (pid={})",
                slot_i, owner_pid
            )));
        }
    };
    if !can_use {
        return Err(failure::err_msg(format!(
            "ItemUse: slot={} on cooldown (pid={})",
            slot_i, owner_pid
        )));
    }
    let active = match &cfg.active {
        Some(a) => a.clone(),
        None => {
            return Err(failure::err_msg(format!(
                "ItemUse: slot={} item has no active effect (pid={})",
                slot_i, owner_pid
            )));
        }
    };

    // Validate the complete supported effect before changing cooldown or commands.
    if !cfg.cooldown.is_finite() || cfg.cooldown < 0.0 || cfg.cooldown > 3600.0 {
        return Err(failure::err_msg("ItemUse: invalid cooldown"));
    }
    let catalog_target = catalog_item_target(&cfg.id);
    if matches!(active, ActiveEffect::Scripted {}) {
        return Err(failure::err_msg(format!("ItemUse: item {} is scripted and no script of it is loaded", cfg.id)));
    }
    if !item_effect_matches_target(&active, catalog_target.shape) {
        return Err(failure::err_msg(format!(
            "ItemUse: slot={} effect does not match authored target contract (pid={})",
            slot_i, owner_pid
        )));
    }
    // The authored mana cost (source AbilityManaCost) is charged only where the match runs mana.
    let mana_cost = omoba_template_ids::MOBA_ITEM_CATALOG.iter().find(|item| item.id == cfg.id)
        .map_or(Fixed64::ZERO, |item| item.mana_cost);
    let charged_mana = if mana_cost > Fixed64::ZERO
        && world.try_fetch::<crate::runtime::MobaMatch>().is_some_and(|state| state.config.mana_enabled)
    {
        let heroes = world.read_storage::<Hero>();
        let mut pool = heroes.get(hero_entity).and_then(|hero| hero.mana_pool.clone())
            .ok_or_else(|| failure::err_msg("ItemUse: managed mana pool unavailable"))?;
        pool.spend(mana_cost).map_err(|_| failure::err_msg(format!("ItemUse: slot={slot_i} needs {} mana (pid={owner_pid})", mana_cost.to_f32_for_render())))?;
        Some(pool)
    } else { None };
    if catalog_target.shape != omoba_template_ids::MobaItemTargetShapeConst::Self_ {
        return commit_targeted_item_use(
            world, hero_entity, owner_pid, slot_i, &cfg.id, cfg.cooldown, &active, catalog_target,
            target_pos, target_life, point_explicit, target_named, charged_mana,
        );
    }
    // Self items ignore attached point, entity, generation, and explicit-origin bytes.
    let _ = (target_pos, target_life, point_explicit, target_named);
    let mut prepared_mana = None;
    match &active {
        ActiveEffect::ChannelHeal {amount,duration,interval} => {
            let spec=super::recovery_channel::Spec {amount:*amount,duration:*duration,interval:*interval};
            if !super::recovery_channel::can_start(world,hero_entity,owner_pid,spec) {
                return Err(failure::err_msg("ItemUse: recovery channel unavailable or invalid"));
            }
        }
        ActiveEffect::RestoreMana { amount } => {
            let amount = crate::runtime::ability_runtime::checked_mana_cost(*amount, Fixed64::ONE)
                .map_err(|_| failure::err_msg("ItemUse: invalid mana restore amount"))?;
            if amount <= Fixed64::ZERO {
                return Err(failure::err_msg("ItemUse: mana restore amount must be positive"));
            }
            let heroes = world.read_storage::<Hero>();
            let hero = heroes.get(hero_entity).ok_or_else(|| failure::err_msg("ItemUse: hero unavailable"))?;
            let mut pool = hero.mana_pool.clone()
                .ok_or_else(|| failure::err_msg("ItemUse: managed mana pool unavailable"))?;
            if world.try_fetch::<crate::runtime::MobaMatch>().is_some_and(|state| state.config.mana_enabled) {
                let base = hero.moba_mana_capacity()
                    .map_err(|_| failure::err_msg("ItemUse: invalid base mana capacity"))?;
                let buffs = world.try_fetch::<BuffStore>()
                    .ok_or_else(|| failure::err_msg("ItemUse: mana modifiers unavailable"))?;
                let maximum = crate::runtime::UnitStats::from_refs(&buffs, false)
                    .checked_mana_capacity(base, hero_entity)
                    .ok_or_else(|| failure::err_msg("ItemUse: invalid mana capacity modifiers"))?;
                pool.set_maximum(maximum)
                    .map_err(|_| failure::err_msg("ItemUse: invalid mana capacity"))?;
            }
            let restored = pool.restore(amount)
                .map_err(|_| failure::err_msg("ItemUse: invalid mana restore"))?;
            if restored > Fixed64::ZERO && world.try_fetch::<ScriptEventQueue>().is_none() {
                return Err(failure::err_msg("ItemUse: mana event queue unavailable"));
            }
            prepared_mana = Some((pool, restored));
        }
        ActiveEffect::SprintBuff { ms_bonus, duration } => {
            if !ms_bonus.is_finite() || *ms_bonus < 1.0 / 1024.0 || *ms_bonus > 10_000.0
                || !duration.is_finite() || *duration < 1.0 / 1024.0 || *duration > 60.0 {
                return Err(failure::err_msg("ItemUse: invalid sprint bonus or duration"));
            }
            if world.read_storage::<CProperty>().get(hero_entity).is_none()
                || world.try_fetch::<BuffStore>().is_none() {
                return Err(failure::err_msg("ItemUse: sprint stats or buff store unavailable"));
            }
        }
        ActiveEffect::DamageReduce { percent, duration } => {
            if !percent.is_finite() || !(1.0 / 1024.0..=1.0).contains(percent)
                || !duration.is_finite() || !(1.0 / 1024.0..=60.0).contains(duration) {
                return Err(failure::err_msg("ItemUse: invalid damage reduction or duration"));
            }
            if world.read_storage::<CProperty>().get(hero_entity).is_none()
                || world.try_fetch::<BuffStore>().is_none() {
                return Err(failure::err_msg("ItemUse: reduction stats or buff store unavailable"));
            }
        }
        ActiveEffect::HeadshotNext { bonus_damage } => {
            let amount = crate::runtime::ability_runtime::checked_mana_cost(*bonus_damage, Fixed64::ONE)
                .map_err(|_| failure::err_msg("ItemUse: invalid next attack bonus"))?;
            if amount <= Fixed64::ZERO || world.read_storage::<TAttack>().get(hero_entity).is_none()
                || world.try_fetch::<BuffStore>().is_none() {
                return Err(failure::err_msg("ItemUse: next attack bonus or attack resources unavailable"));
            }
        }
        ActiveEffect::Shield { amount, duration } => {
            let amount = crate::runtime::ability_runtime::checked_mana_cost(*amount, Fixed64::ONE)
                .map_err(|_| failure::err_msg("ItemUse: invalid shield amount"))?;
            if amount <= Fixed64::ZERO || !duration.is_finite()
                || !(1.0 / 1024.0..=60.0).contains(duration)
                || world.read_storage::<CProperty>().get(hero_entity).is_none()
                || world.try_fetch::<BuffStore>().is_none() {
                return Err(failure::err_msg("ItemUse: invalid shield duration or resources"));
            }
        }
        ActiveEffect::SelfControlCleanse {} => {
            if world.try_fetch::<BuffStore>().is_none() {return Err(failure::err_msg("ItemUse: control store unavailable"));}
        }
        ActiveEffect::ApplyModifiers { radius, modifiers, heal, mana, magic_immunity, .. } => {
            if modifiers.iter().any(|m| !m.valid()) || *radius < Fixed64::ZERO || *radius > Fixed64::from_i32(2_000)
                || *heal < Fixed64::ZERO || *mana < Fixed64::ZERO
                || *magic_immunity < Fixed64::ZERO || *magic_immunity > Fixed64::from_i32(60)
                || (!modifiers.is_empty() && world.try_fetch::<BuffStore>().is_none())
                || world.read_storage::<CProperty>().get(hero_entity).is_none_or(|p| p.hp <= Fixed64::ZERO) {
                return Err(failure::err_msg("ItemUse: invalid modifier active or resources"));
            }
        }
        ActiveEffect::PointNova { .. } | ActiveEffect::UnitHex { .. } | ActiveEffect::UnitHeal { .. } | ActiveEffect::Scripted {} => {
            return Err(failure::err_msg("ItemUse: targeted effect reached the self transaction"));
        }
    }
    if let Some(pool) = charged_mana {
        world.write_storage::<Hero>().get_mut(hero_entity)
            .expect("preflighted hero remains live within item transaction").mana_pool = Some(pool);
    }

    match &active {
        ActiveEffect::SelfControlCleanse {} => {world.write_resource::<BuffStore>().cleanse_controls(hero_entity);}
        ActiveEffect::ChannelHeal {amount,duration,interval} => {
            let started=begin_recovery_channel(world,hero_entity,owner_pid,super::recovery_channel::Spec {amount:*amount,duration:*duration,interval:*interval});
            debug_assert!(started,"item recovery channel was preflighted");
        }
        ActiveEffect::HeadshotNext { bonus_damage } => {
            let amount = crate::runtime::ability_runtime::checked_mana_cost(*bonus_damage, Fixed64::ONE)
                .expect("next attack bonus was preflighted");
            let armed = world.write_resource::<BuffStore>().arm_next_attack_bonus(hero_entity, amount);
            debug_assert!(armed);
        }
        ActiveEffect::DamageReduce { percent, duration } => {
            let applied = world.write_resource::<BuffStore>().grant_item_timed_modifier(
                hero_entity, &cfg.id, crate::runtime::ability_runtime::ItemTimedModifier::DamageReduction,
                Fixed64::from_raw((f64::from(*percent) * 1024.0).round() as i64),
                Fixed64::from_raw((*duration * 1024.0) as i64));
            debug_assert!(applied, "item reduction was preflighted");
        }
        ActiveEffect::RestoreMana { .. } => {
            let (pool, restored) = prepared_mana.expect("mana effect was preflighted");
            world.write_storage::<Hero>().get_mut(hero_entity)
                .expect("preflighted hero remains live within item transaction").mana_pool = Some(pool);
            if restored > Fixed64::ZERO {
                world.write_resource::<ScriptEventQueue>()
                    .push(ScriptEvent::ManaGained { e: hero_entity, amount: restored });
            }
        }
        ActiveEffect::SprintBuff { ms_bonus, duration } => {
            // A stable item source refreshes instead of permanently modifying base MSD.
            // Different sprint sources share the existing strongest-family aggregation.
            let applied = world.write_resource::<BuffStore>().grant_item_timed_modifier(
                hero_entity, &cfg.id, crate::runtime::ability_runtime::ItemTimedModifier::Sprint,
                Fixed64::from_raw((*ms_bonus * 1024.0) as i64),
                Fixed64::from_raw((*duration * 1024.0) as i64));
            debug_assert!(applied, "item sprint was preflighted");
        }
        ActiveEffect::Shield { amount, duration } => {
            let amount = crate::runtime::ability_runtime::checked_mana_cost(*amount, Fixed64::ONE)
                .expect("shield amount was preflighted");
            let granted = world.write_resource::<BuffStore>().grant_damage_shield(
                hero_entity, amount, Fixed64::from_raw((*duration * 1024.0) as i64));
            debug_assert!(granted);
        }
        ActiveEffect::ApplyModifiers { radius, include_basic, modifiers, heal, mana, magic_immunity } => {
            // Magic immunity first: its strong dispel must not remove what this use grants.
            if *magic_immunity > Fixed64::ZERO {
                let granted = super::magic_immunity::grant(world, hero_entity, *magic_immunity);
                debug_assert!(granted, "magic immunity was preflighted");
            }
            let applications: Vec<_> = super::item_modifiers::applications(world, hero_entity, *radius, *include_basic, modifiers)
                .into_iter().map(|(entity, modifier)| (entity, modifier.name.clone(), modifier.lease(), modifier.payload())).collect();
            if !applications.is_empty() {
                let mut buffs = world.write_resource::<BuffStore>();
                for (entity, name, duration, payload) in applications { buffs.add(entity, &name, duration, payload); }
            }
            if *heal > Fixed64::ZERO {
                let pos = world.read_storage::<Pos>().get(hero_entity).map_or(omoba_sim::Vec2::ZERO, |p| p.0);
                world.write_resource::<Vec<Outcome>>().push(Outcome::Heal { pos, target: hero_entity, amount: *heal });
            }
            if *mana > Fixed64::ZERO {
                let restored = world.write_storage::<Hero>().get_mut(hero_entity)
                    .and_then(|hero| hero.mana_pool.as_mut()).and_then(|pool| pool.restore(*mana).ok()).unwrap_or(Fixed64::ZERO);
                if restored > Fixed64::ZERO {
                    if let Some(mut events) = world.try_fetch_mut::<ScriptEventQueue>() {
                        events.push(ScriptEvent::ManaGained { e: hero_entity, amount: restored });
                    }
                }
            }
        }
        ActiveEffect::PointNova { .. } | ActiveEffect::UnitHex { .. } | ActiveEffect::UnitHeal { .. } | ActiveEffect::Scripted {} => {
            return Err(failure::err_msg("ItemUse: targeted effect reached the self transaction"));
        }
    }

    {
        let mut invs = world.write_storage::<Inventory>();
        if let Some(inv) = invs.get_mut(hero_entity) {
            if let Some(Some(inst)) = inv.slots.get_mut(slot_i) {
                inst.cooldown_remaining = cfg.cooldown;
            }
        }
    }
    finish_item_use(world, hero_entity, slot_i, &cfg.id, cfg.cooldown);
    // Instant defensive cleanse must not replace an existing movement/attack order.
    if !matches!(active, ActiveEffect::SelfControlCleanse {}) {clear_hero_command_queue(world, hero_entity);}

    log::info!(
        "ItemUse ok pid={} slot={} item={} cooldown={}s",
        owner_pid,
        slot_i,
        cfg.id,
        cfg.cooldown
    );
    super::shop::note_shop_undo_item_committed(world, owner_pid);
    Ok(())
}

pub fn drain_pending_item_uses(world: &mut World) {
    bind_queued_item_lives(world);
    let drained = {
        let mut q = world.write_resource::<PendingItemUseQueue>();
        std::mem::take(&mut q.requests)
    };
    let drain_span = tracing::trace_span!(
        "omoba_core::runtime::drain_pending_item_uses",
        perfetto = true,
        request_count = drained.len(),
    )
    .entered();
    // What the authority refuses, its team's replica must not use (order_filter.rs).
    let (mut refused, mut admitted) = (Vec::new(), Vec::new());
    for req in drained {
        let req = match req {
            crate::comp::PendingItemAction::Use(req) => req,
            crate::comp::PendingItemAction::Shop { owner_pid, command } => {
                let result = crate::runtime::shop::transact_moba_shop(world, owner_pid, command.clone());
                if let Err(error) = &result {
                    log::warn!("Shop input rejected pid={}: {:?}", owner_pid, error);
                }
                world.write_resource::<PendingItemUseQueue>().settlements.push(
                    crate::runtime::shop::ShopSettlement { player_id: owner_pid, command, result }
                );
                continue;
            }
            crate::comp::PendingItemAction::Undo { owner_pid, request } => {
                let result = if crate::runtime::shop_undo_wire::undo_hash_contract_active(world) {
                    crate::runtime::shop::undo_moba_shop(world, owner_pid, request)
                } else {
                    Err(crate::runtime::shop::ShopError::MatchUnavailable)
                };
                if let Err(error) = &result {
                    log::warn!("Shop undo rejected pid={}: {:?}", owner_pid, error);
                }
                let (gold, catalogs, cooldowns) = crate::runtime::shop::projected_owner_wallet(world, owner_pid);
                world.write_resource::<PendingItemUseQueue>().undo_settlements.push(
                    crate::runtime::shop::ShopUndoSettlement { player_id: owner_pid, request, result, gold, catalogs, cooldowns }
                );
                continue;
            }
        };
        let Some(owner) = req.owner_entity else {
            log::warn!("ItemUse failed pid={} slot={}: owner life is unavailable", req.owner_pid, req.item_slot);
            continue;
        };
        // Read before the use: a consumable leaves the slot when it commits.
        let used_item = world.read_storage::<Inventory>().get(owner)
            .and_then(|inventory| inventory.slots.get(req.item_slot as usize).cloned().flatten())
            .map(|instance| instance.item_id);
        let order = used_item.as_deref().map(super::order_filter::item_order);
        if order.as_deref().is_some_and(|order| super::order_filter::refused_by_authority(world, owner, order)) {
            log::warn!("ItemUse failed pid={} slot={}: refused by the authority", req.owner_pid, req.item_slot);
            continue;
        }
        // items.dll (M7): a scripted item is only admitted here; dispatch runs its effect and the
        // use commits with it (ScriptItemTransaction), so a failed effect spends nothing.
        if let Some(item_id) = used_item.as_deref().filter(|id| scripted_item(world, id)) {
            let target_named = req.target_entity.is_some() || req.target_generation.is_some();
            if let Err(e) = queue_scripted_item_use(world, owner, req.owner_pid, req.item_slot as usize, item_id,
                req.target_pos, req.target_life, req.point_explicit, target_named) {
                log::warn!("ItemUse failed pid={} slot={}: {}", req.owner_pid, req.item_slot, e);
                refused.extend(order.map(|order| (owner, order)));
            } else { admitted.extend(order.map(|order| (owner, order))); }
            continue;
        }
        let result = apply_resolved_item_use(
            world,
            req.item_slot,
            req.target_pos,
            req.target_life,
            owner,
            req.owner_pid,
            req.point_explicit,
            req.target_entity.is_some() || req.target_generation.is_some(),
        );
        match result {
            // Committed active use: the owner's unit hooks see it (ScriptEvent::ItemUsed).
            Ok(()) => {
                admitted.extend(order.map(|order| (owner, order)));
                // An item is an ability in the original: OnAbilityExecuted ends home_aura's speed_up (E187).
                crate::runtime::native::moba_match::break_home_speed_up(world, owner);
                if let Some(item_id) = used_item {
                    let point = req.target_pos.filter(|_| req.target_life.is_none() && req.point_explicit)
                        .map(|point| (point.x.raw(), point.y.raw()));
                    publish_item_use(world, owner, &item_id, req.target_life, point);
                    if let Some(mut events) = world.try_fetch_mut::<ScriptEventQueue>() {
                        events.push(ScriptEvent::ItemUsed { owner, item_id });
                    }
                }
            },
            Err(e) => {
                log::warn!("ItemUse failed pid={} slot={}: {}", req.owner_pid, req.item_slot, e);
                refused.extend(order.map(|order| (owner, order)));
            }
        }
    }
    // The replica cannot tell two uses of one item in a tick apart: one that went ahead counts.
    refused.retain(|order| !admitted.contains(order));
    super::order_filter::publish_refused_items(world, &refused);
    drop(drain_span);
}

// These setters only touch the named TAttack. They consume one ordinal,
// emit no facts or events and draw no RNG. All other outcomes are barriers.
#[derive(Clone, Copy)]
enum AttackEdit {
    Count(Fixed64),
    Power(Fixed64),
    Range(Fixed64),
    Interval(Fixed64),
}

fn attack_edit(row: &Outcome) -> Option<(Entity, AttackEdit)> {
    match *row {
        Outcome::ScriptSetAsdCount { entity, asd_count } => Some((entity, AttackEdit::Count(asd_count))),
        Outcome::ScriptSetTowerAtk { entity, value } => Some((entity, AttackEdit::Power(value))),
        Outcome::ScriptSetTowerRange { entity, value } => Some((entity, AttackEdit::Range(value))),
        Outcome::ScriptSetAsdInterval { entity, value } => Some((entity, AttackEdit::Interval(value))),
        _ => None,
    }
}

fn settle_attack_run(
    world: &World,
    first: (Entity, AttackEdit),
    pending: &mut std::collections::VecDeque<Outcome>,
    next: &mut usize,
    pool: &rayon::ThreadPool,
    mask: &mut specs::BitSet,
) {
    settle_local_run(world, pool, mask, first, pending, next, attack_edit,
        |_, attack: &mut TAttack, edit| {
            match edit {
                AttackEdit::Count(value) => attack.asd_count = value,
                AttackEdit::Power(value) => {
                    attack.atk_physic.bv = value;
                    attack.atk_physic.v = value;
                }
                AttackEdit::Range(value) => {
                    attack.range.bv = value;
                    attack.range.v = value;
                }
                AttackEdit::Interval(value) => {
                    attack.asd.bv = value;
                    attack.asd.v = value;
                }
            }
        });
}

// The first setter lives in the map. Only repeat writes to one entity
// allocate a tail. Admission advances the global ordinal; these event-free
// writes only need insertion order within each owner.
struct SetterLane<T> {
    first: T,
    tail: Vec<T>,
}

impl<T> SetterLane<T> {
    fn append(lanes: &mut BTreeMap<Entity, Self>, owner: Entity, row: T) {
        use std::collections::btree_map::Entry;
        match lanes.entry(owner) {
            Entry::Vacant(entry) => { entry.insert(Self { first: row, tail: Vec::new() }); }
            Entry::Occupied(mut entry) => entry.get_mut().tail.push(row),
        }
    }

    fn ordered(self) -> impl Iterator<Item = T> {
        std::iter::once(self.first).chain(self.tail)
    }
}

// A batch may only consume consecutive setters of the same kind. Each write
// owns one component and may consult immutable inputs, never another output.
fn settle_local_run<C, V>(
    world: &World,
    pool: &rayon::ThreadPool,
    mask: &mut specs::BitSet,
    first: (Entity, V),
    pending: &mut std::collections::VecDeque<Outcome>,
    next: &mut usize,
    decode: fn(&Outcome) -> Option<(Entity, V)>,
    apply: impl Fn(Entity, &mut C, V) + Sync,
) where
    C: specs::Component<Storage = specs::storage::VecStorage<C>> + Send + Sync,
    V: Send,
{
    use rayon::prelude::*;
    let mut lanes = BTreeMap::new();
    let mut row = first;
    loop {
        SetterLane::append(&mut lanes, row.0, row.1);
        *next += 1;
        let Some(next_row) = pending.front().and_then(decode) else { break };
        pending.pop_front();
        row = next_row;
    }
    let entities = world.entities();
    let mut storage = world.write_storage::<C>();
    mask.clear();
    for &entity in lanes.keys() {
        if storage.mask().contains(entity.id()) { mask.add(entity.id()); }
    }
    // Generation is checked again after joining by numeric index.
    let mut work = Vec::with_capacity(lanes.len());
    work.extend((&*mask, &entities, &mut storage).join().filter_map(|(_, entity, slot)| {
        lanes.remove(&entity).map(|rows| (entity, slot, rows))
    }));
    let apply = &apply;
    pool.install(|| work.into_par_iter().with_max_len(1).for_each(|(entity, slot, rows)| {
        for value in rows.ordered() { apply(entity, slot, value); }
    }));
}

fn tower_timer(row: &Outcome) -> Option<(Entity, Fixed64)> {
    match *row {
        Outcome::ScriptSetTowerInternalCooldown { entity, duration } => Some((entity, duration)),
        _ => None,
    }
}


fn script_position(row: &Outcome) -> Option<(Entity, omoba_sim::Vec2)> {
    match *row {
        Outcome::ScriptSetPos { entity, pos } => Some((entity, pos)),
        _ => None,
    }
}

// Summon movement emits position then facing per unit. Only enter the paired
// path when both complete pairs are present, without skipping a boundary.
fn paired_moves(first: Entity, pending: &std::collections::VecDeque<Outcome>) -> bool {
    matches!(
        (pending.front(), pending.get(1), pending.get(2)),
        (Some(Outcome::ScriptSetFacing { entity: a, .. }),
         Some(Outcome::ScriptSetPos { entity: b, .. }),
         Some(Outcome::ScriptSetFacing { entity: c, .. }))
        | (Some(Outcome::ScriptSetFacing { entity: a, .. }),
           Some(Outcome::ScriptSetFacing { entity: b, .. }),
           Some(Outcome::ScriptSetAsdCount { entity: c, .. }))
         if *a == first && b == c && *b != first
    )
}


fn settle_position_run(
    world: &World,
    pool: &rayon::ThreadPool,
    mask: &mut specs::BitSet,
    first: (Entity, omoba_sim::Vec2),
    pending: &mut std::collections::VecDeque<Outcome>,
    next: &mut usize,
) {
    use specs::storage::MaskedStorage;
    let team = world.try_fetch::<crate::runtime::summoner_transport::DisclosedSummonerAuthority>()
        .map(|team| team.0);
    let factions = (team.is_some() && world.has_value::<MaskedStorage<Faction>>())
        .then(|| world.read_storage::<Faction>());
    let heroes = world.has_value::<MaskedStorage<Hero>>().then(|| world.read_storage::<Hero>());
    let radii = world.has_value::<MaskedStorage<CollisionRadius>>().then(|| world.read_storage::<CollisionRadius>());
    let regions = world.try_fetch::<BlockedRegions>();
    // Same rules as handle_script_set_pos. Only public terrain participates,
    // never the dynamic positions of the other lanes or their collision grid.
    let place = |entity: Entity, slot: &mut Pos, pos: omoba_sim::Vec2| {
        if let Some(team) = team {
            let own = factions.as_ref().and_then(|storage| storage.get(entity))
                .is_some_and(|f| u32::try_from(f.team_id).ok() == Some(team));
            if !own { return; }
        }
        if heroes.as_ref().is_some_and(|storage| storage.get(entity).is_some()) {
            if let Some(regions) = regions.as_deref() {
                let radius = radii.as_ref().and_then(|storage| storage.get(entity))
                    .map_or(Fixed64::ZERO, |r| r.0.max(Fixed64::ZERO));
                if let Some(at) = super::blink_landing::clear_space(regions, pos, radius) {
                    slot.0 = at;
                }
                return;
            }
        }
        slot.0 = pos;
    };
    if !matches!(pending.front(), Some(Outcome::ScriptSetFacing { .. })) {
        settle_local_run(world, pool, mask, first, pending, next, script_position, place);
        return;
    }

    use rayon::prelude::*;
    let mut positions = world.write_storage::<Pos>();
    let mut facings = world.write_storage::<Facing>();
    mask.clear();
    let mut lanes = BTreeMap::new();
    enum Pair {
        Move(omoba_sim::Vec2, omoba_sim::Angle),
        Charge(omoba_sim::Angle, Fixed64),
    }
    let Some(Outcome::ScriptSetFacing { facing, .. }) = pending.pop_front() else {
        unreachable!("paired facing checked before consuming position")
    };
    SetterLane::append(&mut lanes, first.0, Pair::Move(first.1, facing));
    *next += 2;

    // After the opening move, a unit may be moving or charging independently
    // of its predecessor. Peek both rows before consuming either one.
    let mut attacks = None;
    while let (Some(head), Some(tail)) = (pending.front(), pending.get(1)) {
        let (owner, pair) = match (head, tail) {
            (Outcome::ScriptSetPos { entity, pos },
             Outcome::ScriptSetFacing { entity: other, facing }) if entity == other =>
                (*entity, Pair::Move(*pos, *facing)),
            (Outcome::ScriptSetFacing { entity, facing },
             Outcome::ScriptSetAsdCount { entity: other, asd_count }) if entity == other => {
                if attacks.is_none() {
                    if !world.has_value::<MaskedStorage<TAttack>>() { break; }
                    attacks = Some(world.write_storage::<TAttack>());
                }
                (*entity, Pair::Charge(*facing, *asd_count))
            }
            _ => break,
        };
        SetterLane::append(&mut lanes, owner, pair);
        *next += 2;
        pending.pop_front();
        pending.pop_front();
    }
    for &owner in lanes.keys() {
        if positions.mask().contains(owner.id()) || facings.mask().contains(owner.id())
            || attacks.as_ref().is_some_and(|a| a.mask().contains(owner.id()))
        {
            mask.add(owner.id());
        }
    }
    let entities = world.entities();
    let mut work = Vec::with_capacity(lanes.len());
    let moving = (&*mask, &entities, (&mut positions).maybe(), (&mut facings).maybe());
    if let Some(storage) = attacks.as_mut() {
        work.extend((moving, storage.maybe()).join().filter_map(|((_, entity, point, turn), attack)| {
            lanes.remove(&entity).map(|rows| (entity, point, turn, attack, rows))
        }));
    } else {
        work.extend(moving.join().filter_map(|(_, entity, point, turn)| {
            lanes.remove(&entity).map(|rows| (entity, point, turn, None, rows))
        }));
    }
    pool.install(|| work.into_par_iter().with_max_len(1).for_each(|(entity, mut point, mut turn, mut attack, rows)| {
        for pair in rows.ordered() {
            match pair {
                Pair::Move(pos, facing) => {
                    if let Some(slot) = point.as_deref_mut() { place(entity, slot, pos); }
                    if let Some(slot) = turn.as_deref_mut() { slot.0 = facing; }
                }
                Pair::Charge(facing, count) => {
                    if let Some(slot) = turn.as_deref_mut() { slot.0 = facing; }
                    if let Some(slot) = attack.as_deref_mut() { slot.asd_count = count; }
                }
            }
        }
    }));
}


// Only complete Facing -> Count pairs, beginning with two different owners.
// Neither setter publishes events or reads the other owner's components.
fn settle_turn_counts(
    world: &World,
    first: (Entity, omoba_sim::Angle),
    pending: &mut std::collections::VecDeque<Outcome>,
    next: &mut usize,
    pool: &rayon::ThreadPool,
    mask: &mut specs::BitSet,
) {
    use rayon::prelude::*;
    let mut lanes = BTreeMap::new();
    let (mut owner, mut angle) = first;
    loop {
        let Some(Outcome::ScriptSetAsdCount { asd_count, .. }) = pending.pop_front() else {
            unreachable!("count checked before consuming facing")
        };
        SetterLane::append(&mut lanes, owner, (angle, asd_count));
        *next += 2;
        let (Some(Outcome::ScriptSetFacing { entity, facing }),
             Some(Outcome::ScriptSetAsdCount { entity: other, .. })) =
            (pending.front(), pending.get(1)) else { break };
        if entity != other { break; }
        (owner, angle) = (*entity, *facing);
        pending.pop_front();
    }
    let entities = world.entities();
    let mut facings = world.write_storage::<Facing>();
    let mut attacks = world.write_storage::<TAttack>();
    mask.clear();
    for &entity in lanes.keys() {
        if facings.mask().contains(entity.id()) || attacks.mask().contains(entity.id()) {
            mask.add(entity.id());
        }
    }
    // Either component can be absent. The generation must match for both.
    let mut work = Vec::with_capacity(lanes.len());
    work.extend((&*mask, &entities, (&mut facings).maybe(), (&mut attacks).maybe())
        .join().filter_map(|(_, entity, facing, attack)| {
            lanes.remove(&entity).map(|rows| (facing, attack, rows))
        }));
    pool.install(|| work.into_par_iter().with_max_len(1).for_each(|(mut facing, mut attack, rows)| {
        for (angle, count) in rows.ordered() {
            if let Some(slot) = facing.as_deref_mut() { slot.0 = angle; }
            if let Some(slot) = attack.as_deref_mut() { slot.asd_count = count; }
        }
    }));
}


// ScriptSetFacing has no fact, callback or random draw. Consume exactly the
// adjacent setters; every other outcome is a visibility boundary.
fn settle_facing_run(
    world: &World,
    first: (Entity, omoba_sim::Angle),
    pending: &mut std::collections::VecDeque<Outcome>,
    next: &mut usize,
    pool: &rayon::ThreadPool,
    mask: &mut specs::BitSet,
) {
    settle_local_run(world, pool, mask, first, pending, next, |row| match *row {
        Outcome::ScriptSetFacing { entity, facing } => Some((entity, facing)),
        _ => None,
    }, |_, slot: &mut Facing, facing| slot.0 = facing);
}

/// The units a batch of outcomes takes away, in order.
#[derive(Default)]
struct Removed { list: Vec<Entity>, set: std::collections::HashSet<Entity> }

impl Removed {
    fn push(&mut self, entity: Entity) { self.list.push(entity); self.set.insert(entity); }
    fn contains(&self, entity: &Entity) -> bool { self.set.contains(entity) }
}

impl std::ops::Deref for Removed {
    type Target = [Entity];
    fn deref(&self) -> &[Entity] { &self.list }
}

/// A row the store takes as it is: none of the envelopes, orders and states [`handle_add_buff`]
/// settles. Those are named by a `__` key or id, or by one of the few below.
fn plain_buff(buff_id: &str, payload: &serde_json::Value) -> bool {
    /// `__` keys that only describe a row.
    const DESCRIBING: [&str; 4] = ["__passive", "__aggregation_family", super::status_event::KEY, super::magic_immunity::PIERCE_KEY];
    const IDS: [&str; 5] = [super::ability_projectile::BUFF, super::forced_motion::BUFF, super::magic_immunity::BUFF,
        super::mind_control::BUFF, super::taunt::BUFF];
    const KEYS: [&str; 4] = [super::ability_runtime::damage_zone::KEY, super::forced_move::KEY, super::mind_control::KEY, super::taunt::KEY];
    (!buff_id.starts_with("__") || buff_id.starts_with(super::dispel::CONTROL_SOURCE_PREFIX))
        && !buff_id.starts_with("attack_orb:") && !IDS.contains(&buff_id)
        && payload.as_object().into_iter().flat_map(|row| row.keys()).all(|key| if key.starts_with("__") { DESCRIBING.contains(&key.as_str()) }
            else { !KEYS.contains(&key.as_str()) })
}

fn outcome_kind(outcome: &Outcome) -> &'static str {
    match outcome {
        Outcome::DamageWithLeech {..} => "DamageWithLeech",
        Outcome::DamageWithCritical {..} => "DamageWithCritical",
        Outcome::DamageZonePulse {..} => "DamageZonePulse",
        Outcome::IndependentDamageZonePulse {..} => "IndependentDamageZonePulse",
        Outcome::AbilityProjectileStep {..} => "AbilityProjectileStep",
        Outcome::RawDamage {..} => "RawDamage",
        Outcome::ScriptCastTransaction { .. } => "ScriptCastTransaction",
        Outcome::ScriptCastPreAdmitted { .. } => "ScriptCastPreAdmitted",
        Outcome::ScriptItemTransaction { .. } => "ScriptItemTransaction",
        Outcome::ScriptCastCommitted { .. } => "ScriptCastCommitted",
        Outcome::ProjectileContext { .. } => "ProjectileContext",
        Outcome::Damage { .. } => "Damage",
        Outcome::ProjectileDamage { .. } => "ProjectileDamage",
        Outcome::ProjectileHit { .. } => "ProjectileHit",
        Outcome::AttackJudged { .. } => "AttackJudged",
        Outcome::InstantAttack { .. } => "InstantAttack",
        Outcome::ProjectileLine2 { .. } => "ProjectileLine2",
        Outcome::Death { .. } => "Death",
        Outcome::Creep { .. } => "Creep",
        Outcome::CreepStop { .. } => "CreepStop",
        Outcome::CreepWalk { .. } => "CreepWalk",
        Outcome::CreepUpdate { .. } => "CreepUpdate",
        Outcome::Tower { .. } => "Tower",
        Outcome::Heal { .. } => "Heal",
        Outcome::UpdateAttack { .. } => "UpdateAttack",
        Outcome::GainExperience { .. } => "GainExperience",
        Outcome::GainGold { .. } => "GainGold",
        Outcome::SpawnUnit { .. } => "SpawnUnit",
        Outcome::SpawnSummoned { .. } => "SpawnSummoned",
        Outcome::CreepLeaked { .. } => "CreepLeaked",
        Outcome::AddBuff { .. } => "AddBuff",
        Outcome::Explosion { .. } => "Explosion",
        Outcome::Cue { .. } => "Cue",
        Outcome::ProjectileDirectional { .. } => "ProjectileDirectional",
        Outcome::AttackPhaseCue { .. } => "AttackPhaseCue",
        Outcome::ScriptSetPos { .. } => "ScriptSetPos",
        Outcome::ScriptSetFacing { .. } => "ScriptSetFacing",
        Outcome::ScriptSetAsdCount { .. } => "ScriptSetAsdCount",
        Outcome::ScriptSetTowerAtk { .. } => "ScriptSetTowerAtk",
        Outcome::ScriptSetTowerRange { .. } => "ScriptSetTowerRange",
        Outcome::ScriptSetAsdInterval { .. } => "ScriptSetAsdInterval",
        Outcome::ScriptSetTowerInternalCooldown { .. } => "ScriptSetTowerInternalCooldown",
        Outcome::ScriptDirectDamage { .. } => "ScriptDirectDamage",
        Outcome::ScriptHeal { .. } => "ScriptHeal",
        Outcome::ScriptDamageTag { .. } => "ScriptDamageTag",
        Outcome::ScriptDamageCredit { .. } => "ScriptDamageCredit",
        Outcome::ScriptRecoveryChannel {..}=>"ScriptRecoveryChannel",
        Outcome::ScriptAbilityChannel {..}=>"ScriptAbilityChannel",
        Outcome::ScriptRemoveBuff { .. } => "ScriptRemoveBuff",
        Outcome::ScriptProjectile { .. } => "ScriptProjectile",
        Outcome::ScriptTowerFireFx { .. } => "ScriptTowerFireFx",
        Outcome::ScriptAttackPhaseCue { .. } => "ScriptAttackPhaseCue",
        Outcome::ScriptStartCooldown { .. } => "ScriptStartCooldown",
        Outcome::ScriptConsumeCharge { .. } => "ScriptConsumeCharge",
        Outcome::ScriptSetMana { .. } => "ScriptSetMana",
        Outcome::CappedCastMana { .. } => "CappedCastMana",
        Outcome::TickManaBatch { .. } => "TickManaBatch",
        Outcome::ScriptManaCommit { .. } => "ScriptManaCommit",
        Outcome::ScriptManaGained { .. } => "ScriptManaGained",
        Outcome::ScriptManaSpent { .. } => "ScriptManaSpent",
        Outcome::ScriptUnitManaDelta { .. } => "ScriptUnitManaDelta",
        Outcome::ScriptEndChannel { .. } => "ScriptEndChannel",
        Outcome::EntityRemoved { .. } => "EntityRemoved",
    }
}

fn game_lives_event(lives: i32) -> RuntimeEvent {
    RuntimeEvent::new("td/all/res", "game", "lives", json!({ "lives": lives }))
        .with_broadcast(RuntimeBroadcast::All)
}

fn game_end_event(_winner: &str, data: serde_json::Value) -> RuntimeEvent {
    RuntimeEvent::new("td/all/res", "game", "end", data).with_broadcast(RuntimeBroadcast::All)
}

#[cfg(test)]
#[path = "summon_settlement_tests.rs"]
mod summon_settlement_tests;

#[path = "cast_wave.rs"]
mod cast_wave;
#[path = "cast_settlement.rs"]
mod cast_settlement;
pub(super) fn release_unbound_passive(world:&World, effects:&[Outcome]) {
    cast_settlement::release_spawns(world,effects);
}
#[path = "raw_damage.rs"]
mod raw_damage;
#[path = "zone_pulse_settlement.rs"]
mod zone_pulse_settlement;

/// Script transactions own reservations after adapter handoff. The managed
/// tick guard handles its own published rows, not these nested transactions.
struct PendingCasts<'a> {
    world: &'a mut World,
    rows: std::collections::VecDeque<Outcome>,
}

impl Drop for PendingCasts<'_> {
    fn drop(&mut self) {
        for row in &self.rows {
            let tx = match row {
                Outcome::ScriptCastPreAdmitted { transaction, .. } => transaction.as_ref(),
                other => other,
            };
            match tx {
                Outcome::ScriptCastTransaction { before_effects, outcomes, .. } => {
                    cast_settlement::release_spawns(self.world, before_effects);
                    cast_settlement::release_spawns(self.world, outcomes);
                }
                Outcome::SpawnSummoned { entity, .. } => {
                    // The tail also owns standalone, non-managed script summons.
                    cast_settlement::release_spawns(self.world, std::slice::from_ref(tx));
                    super::scripting::parallel_world_adapter::spawn_batch::finish(self.world, *entity);
                }
                Outcome::ScriptItemTransaction { outcomes, .. } => {
                    cast_settlement::release_spawns(self.world, outcomes);
                }
                _ => {}
            }
        }
    }
}

pub fn process_outcomes(
    world: &mut World,
    events: &mut impl RuntimeEventSink,
) -> Result<(), failure::Error> {
    let guard = super::scripting::parallel_world_adapter::spawn_batch::Settlement(world);
    process_outcomes_inner(guard.0, events)
}

fn process_outcomes_inner(
    world: &mut World,
    events: &mut impl RuntimeEventSink,
) -> Result<(), failure::Error> {
    super::scripting::cast_mana::CastManaReceipts::begin(world);
    // Life before this tick's first batch: script dispatch reads it (E194).
    super::tick_start_hp::capture(world);
    prune_projectile_origins(world);
    let mut remove_uids = Removed::default();
    let mut next_outcomes = Vec::new();
    let mut committed_vitals = BTreeMap::new();
    let mut committed_cooldowns = BTreeMap::new();
    let mut committed_charges = BTreeMap::new();

    let outcomes = {
        let mut outcomes = world.write_resource::<Vec<Outcome>>();
        let mut raw = Vec::new();
        raw.append(&mut outcomes);
        merge_damage_outcomes(raw)
    };
    let outcomes_span = tracing::trace_span!(
        "omoba_core::runtime::process_outcomes",
        perfetto = true,
        outcome_count = outcomes.len(),
    )
    .entered();

    let projection_tick = world.try_fetch::<Tick>().map(|tick| tick.0).unwrap_or(0);
    let observe16 = w16_trace(world);
    let mut trace16: Vec<(Entity,String,Vec<(Entity,String,i64,i64)>)> = Vec::new();
    use cast_wave::pre_admit;
    // Admit every managed cast of this batch against the batch-start world,
    // in order, before any effect settles. A hidden same-tick effect of
    // another player (mana drain, control, lethal damage) must not flip
    // admission: the casting team's replica cannot see it and would diverge.
    // Only the admitted cast's own mana commit applies now, so the same
    // caster's next cast in this batch admits against its reserved ledger.
    let rows = cast_wave::admit_batch(world, &remove_uids, outcomes);
    let mut batch = PendingCasts { world, rows };
    let world = &mut *batch.world;
    let mut pending = &mut batch.rows;
    // A cast the settlement refused commits its cooldown like a refused handler (E635).
    if world.try_fetch::<crate::runtime::MobaMatch>().is_some() {
        let refused: Vec<(Entity, String)> = pending.iter().filter_map(|outcome| match outcome {
            Outcome::ScriptCastPreAdmitted {transaction, admitted: false, ..} => match &**transaction {
                Outcome::ScriptCastTransaction {caster, skill_id, ..} => Some((*caster, skill_id.clone())),
                _ => None,
            },
            _ => None,
        }).collect();
        if !refused.is_empty() {
            let tick = world.try_fetch::<Tick>().map_or(0, |tick| tick.0);
            if world.try_fetch::<super::cast_windup::AbilityWindups>().is_none() { world.insert(super::cast_windup::AbilityWindups::default()); }
            let mut windups = world.write_resource::<super::cast_windup::AbilityWindups>();
            for (caster, ability) in refused { windups.failed_ability(tick, caster, ability); }
        }
    }
    // Test damage trace: the tag a script sent right before its damage packet.
    let mut damage_tag: Option<super::damage_trace::DamageTag> = None;
    // The batch before may have ended on a tagged outcome: the first one here clears its name.
    let mut tagged = true;
    // Test matches only (battle_log): what each step of a hit did.
    let logged = super::battle_log::on(world);
    // v3 `damage.credit`: the credit a script sent right before its damage packet (a trace tag may
    // sit between them); handle_damage takes it from `rules::damage::DamageCredit`.
    let mut damage_credit: Option<Entity> = None;
    let mut credit_set = false;
    // An instant attack's damage: the packet right after its InstantAttack (E475).
    let mut instant_hit: Option<(Entity, Entity)> = None;
    // Only capacity survives a setter run. The join yields the live generation;
    // lanes.remove uses the full Entity, never just its numeric mask index.
    let mut setter_mask = specs::BitSet::new();
    let mut next_ordinal = 0usize;
    // The units whose statuses already heard their death this batch (scripting::owner_death).
    let mut death_heard: Vec<Entity> = Vec::new();
    let mut zone_damage: Option<zone_pulse_settlement::ZoneDamage> = None;
    let mut flight_hits = super::ability_projectile::HitWrites::default();
    let mut projectile_defenses = raw_damage::ProjectileDefenses::default();
    // Zone hits go through the same numbered settlement as other raw packets.
    // Their handlers write follow-ups to next_outcomes, leaving pending intact.
    while let Some(outcome) = zone_damage.as_mut().and_then(Iterator::next).or_else(|| {
        zone_damage = None;
        pending.pop_front()
    }) {
        flight_hits.before(world, &outcome);
        if let Some(first) = tower_timer(&outcome) {
            if damage_tag.is_none() && instant_hit.is_none() && damage_credit.is_none()
                && !credit_set && zone_damage.is_none()
                && pending.front().and_then(tower_timer).is_some_and(|(other, _)| other != first.0)
            {
                if let Some(pool) = world.try_fetch::<crate::runtime::OwnedEcsPool>() {
                    let _lap = crate::runtime::span_probe::tally("ScriptSetTowerInternalCooldown*");
                    settle_local_run(world, &pool.0, &mut setter_mask, first, &mut pending, &mut next_ordinal,
                        tower_timer, |_, tower: &mut Tower, duration| {
                            tower.ultimate_cooldown = duration.max(Fixed64::ZERO);
                        });
                    continue;
                }
            }
        }

        if let Some(first) = script_position(&outcome) {
            if damage_tag.is_none() && instant_hit.is_none() && damage_credit.is_none()
                && !credit_set && zone_damage.is_none()
                && (pending.front().and_then(script_position).is_some_and(|(other, _)| other != first.0)
                    || paired_moves(first.0, &pending))
            {
                if let Some(pool) = world.try_fetch::<crate::runtime::OwnedEcsPool>() {
                    let _lap = crate::runtime::span_probe::tally("ScriptSetPos*");
                    settle_position_run(world, &pool.0, &mut setter_mask, first, &mut pending, &mut next_ordinal);
                    continue;
                }
            }
        }

        if let Outcome::ScriptSetFacing { entity, facing } = &outcome {
            if damage_tag.is_none() && instant_hit.is_none() && damage_credit.is_none()
                && !credit_set && zone_damage.is_none()
                && matches!((pending.front(), pending.get(1), pending.get(2)),
                    (Some(Outcome::ScriptSetAsdCount { entity: a, .. }),
                     Some(Outcome::ScriptSetFacing { entity: b, .. }),
                     Some(Outcome::ScriptSetAsdCount { entity: c, .. }))
                     if a == entity && b == c && b != entity)
            {
                if let Some(pool) = world.try_fetch::<crate::runtime::OwnedEcsPool>() {
                    let _lap = crate::runtime::span_probe::tally("FacingAndCount*");
                    settle_turn_counts(world, (*entity, *facing), &mut pending, &mut next_ordinal, &pool.0, &mut setter_mask);
                    continue;
                }
            }
        }

        if let Outcome::ScriptSetFacing { entity, facing } = &outcome {
            if damage_tag.is_none() && instant_hit.is_none() && damage_credit.is_none()
                && !credit_set && zone_damage.is_none()
                && matches!(pending.front(), Some(Outcome::ScriptSetFacing { entity: other, .. }) if entity != other)
            {
                if let Some(pool) = world.try_fetch::<crate::runtime::OwnedEcsPool>() {
                    let _lap = crate::runtime::span_probe::tally("ScriptSetFacing*");
                    settle_facing_run(world, (*entity, *facing), &mut pending, &mut next_ordinal, &pool.0, &mut setter_mask);
                    continue;
                }
            }
        }

        if let Some(first) = attack_edit(&outcome) {
            if damage_tag.is_none() && instant_hit.is_none() && damage_credit.is_none()
                && !credit_set && zone_damage.is_none()
                && pending.front().and_then(attack_edit).is_some_and(|(other, _)| other != first.0)
            {
                if let Some(pool) = world.try_fetch::<crate::runtime::OwnedEcsPool>() {
                    let _lap = crate::runtime::span_probe::tally("AttackEdit*");
                    settle_attack_run(world, first, &mut pending, &mut next_ordinal, &pool.0, &mut setter_mask);
                    continue;
                }
            }
        }

        // An aura gives a crowd plain rows, one after another: they all go in at once.
        if matches!(&outcome, Outcome::AddBuff {buff_id, payload, ..} if plain_buff(buff_id, payload))
            && damage_tag.is_none() && instant_hit.is_none() && damage_credit.is_none() && !credit_set {
            let _lap = crate::runtime::span_probe::tally("AddBuff*");
            let mut guard = world.try_fetch_mut::<crate::runtime::vitals_guard::VitalsGuard>();
            let mut buffs = world.write_resource::<BuffStore>();
            let mut first = Some(outcome);
            let pool = world.try_fetch::<crate::runtime::OwnedEcsPool>();
            buffs.add_plain_in_pool(pool.as_ref().map(|p| &*p.0), std::iter::from_fn(|| {
                let next = first.take().or_else(|| pending.pop_front_if(|next| matches!(next, Outcome::AddBuff {buff_id, payload, ..} if plain_buff(buff_id, payload))))?;
                let Outcome::AddBuff {target, buff_id, duration, payload} = next else { unreachable!("only rows are taken") };
                next_ordinal += 1;
                if let Some(guard) = &mut guard { guard.touched(target, "AddBuff"); }
                Some((target, buff_id, duration, payload))
            }));
            continue;
        }
        let _lap = crate::runtime::span_probe::tally(outcome_kind(&outcome));
        // A tag only belongs to the outcome right after it.
        let tag_now = damage_tag.take();
        if tag_now.is_some() || tagged {
            super::damage_types::dealt_by(world, tag_now.as_ref().map(|tag| tag.ability.as_str()));
            tagged = tag_now.is_some();
        }
        let instant_now = instant_hit.take();
        let credit_now = damage_credit.take();
        if credit_now.is_some() || credit_set {
            world.insert(super::rules::damage::DamageCredit(credit_now));
            credit_set = credit_now.is_some();
        }
        if logged { super::battle_log::next(world, tag_now.as_ref()); }
        // A trace tag is no fact: facts number alike with stats on or off.
        let outcome_ordinal = next_ordinal;
        // Nor is a cue a numbered outcome: other facts number alike with cues or without them.
        if !matches!(outcome, Outcome::ScriptDamageTag {..} | Outcome::Cue {..}) {next_ordinal += 1;}
        let (outcome, projectile_origin) = match outcome {
            Outcome::ProjectileContext {origin, outcome} => {
                let source = match &*outcome {
                    Outcome::RawDamage {source,..} | Outcome::Damage {source,..} | Outcome::ProjectileHit {source,..} => Some(*source),
                    Outcome::ScriptProjectile {owner,..} => Some(*owner),
                    _ => None,
                };
                if source != Some(origin.source) {continue;}
                match *outcome {
                    Outcome::RawDamage {pos,phys,magi,real,source,target,damage_profile,..} =>
                        (Outcome::RawDamage {pos,phys,magi,real,source,target,damage_profile,origin:Some(origin)},None),
                    Outcome::Damage {pos,phys,magi,real,source,target,damage_profile,predeclared} =>
                        (Outcome::ProjectileDamage {origin,pos,phys,magi,real,source,target,damage_profile,predeclared},None),
                    other => (other,Some(origin)),
                }
            }
            other => (other,None),
        };
        // Raw packets cannot be inferred from predeclared or a damage profile.
        // Convert before facts/vitals tracking and never feed settled packets back here.
        let raw16 = matches!(&outcome, Outcome::RawDamage { origin: None, .. });
        let outcome=match outcome {
            Outcome::IndependentDamageZonePulse {source,key,lease}=>{
                let (damage, effects) = zone_pulse_settlement::independent_pulse(world, source, &key, lease, &remove_uids);
                zone_damage = damage;
                for effect in effects.into_iter().rev() { pending.push_front(effect); }
                continue;
            },
            Outcome::AbilityProjectileStep {projectile,from,to,arrival,terminal}=>{
                for child in super::ability_projectile::settle_recording(world,projectile,from,to,arrival,terminal,&remove_uids,&mut flight_hits).into_iter().rev(){pending.push_front(child);}
                continue;
            },
            // Launch envelope: never stored as a buff, never published as AddBuff.
            Outcome::AddBuff {target,buff_id,duration,payload}
                if payload.get(super::ability_projectile::KEY).is_some() || buff_id==super::ability_projectile::BUFF=>{
                if !remove_uids.contains(&target) {
                    if let Some(projectile)=super::ability_projectile::launch(world,target,&buff_id,duration,&payload) {
                        super::ability_projectile::emit_launch(world,projectile);
                    }
                }
                continue;
            },
            // Dodge request: retires projectiles tracking the sender, never stored.
            Outcome::AddBuff {target,buff_id,payload,..}
                if payload.get(super::ability_projectile::DODGE_KEY).is_some() || buff_id==super::ability_projectile::DODGE_BUFF=>{
                if !remove_uids.contains(&target) {
                    for child in super::ability_projectile::dodge(world,target,&buff_id,&payload).into_iter().rev(){pending.push_front(child);}
                }
                continue;
            },
            // v3 `attack` (perform_attack): the hit settles now, its damage next in this batch.
            // v3 set_time_of_day (E453): a world packet, never stored as a buff.
            Outcome::AddBuff {buff_id,payload,..}
                if buff_id==super::rules::world::TIME_OF_DAY_BUFF || payload.get(super::rules::world::TIME_OF_DAY_KEY).is_some()=>{
                super::rules::world::settle_time_of_day(world,&buff_id,&payload);
                continue;
            },
            Outcome::AddBuff {target,buff_id,payload,..} if buff_id==super::perform_attack::BUFF=>{
                if !remove_uids.contains(&target) {
                    for child in super::perform_attack::outcomes(world,target,&payload).into_iter().rev(){pending.push_front(child);}
                }
                continue;
            },
            // Mana burn that also deals the burned amount: drain now, then the
            // damage packet runs next, before any later outcome of the batch.
            Outcome::AddBuff {target,buff_id,duration,payload}
                if buff_id==super::mana_drain::BUFF && super::mana_drain::carries_damage(&payload)=>{
                if !remove_uids.contains(&target) {
                    if let Some(hit)=super::mana_drain::apply_with_damage(world,target,&buff_id,duration,&payload) {pending.push_front(hit);}
                }
                continue;
            },
            // A unit ability row (E529): a valid rank and room on the unit, else dropped.
            Outcome::AddBuff {target,buff_id,payload,..} if buff_id.starts_with(super::unit_abilities::PREFIX)
                && !super::unit_abilities::admits(&world.read_resource::<BuffStore>(),target,&buff_id,&payload)=>continue,
            // ... and the unit learns it, as a hero does: a passive starts in `on_learn` (S-053).
            Outcome::AddBuff {target,buff_id,duration,payload} if buff_id.starts_with(super::unit_abilities::PREFIX)=>{
                if !remove_uids.contains(&target) {super::unit_abilities::learn(world,target,&buff_id,&payload);}
                Outcome::AddBuff {target,buff_id,duration,payload}
            },
            Outcome::AddBuff {target,buff_id,duration,payload} if payload.get(super::ability_runtime::damage_zone::KEY).is_some()=>{
                if !zone_pulse_settlement::admit_zone(world,target,&buff_id,duration,&payload){continue;}
                Outcome::AddBuff {target,buff_id,duration,payload}
            },
            Outcome::DamageZonePulse {source,payload}=>{
                let (damage, effects) = zone_pulse_settlement::pulse(world, source, &payload, &remove_uids);
                zone_damage = damage;
                for effect in effects.into_iter().rev() { pending.push_front(effect); }
                continue;
            },
            Outcome::ScriptDamageTag {ability,path}=>{
                // Test damage trace only: the tag belongs to the next packet.
                damage_tag=Some(super::damage_trace::DamageTag {ability,path});
                damage_credit=credit_now;
                continue;
            },
            Outcome::ScriptDamageCredit {credit}=>{
                damage_credit=Some(credit);
                continue;
            },
            Outcome::RawDamage {pos,phys,magi,real,source,target,damage_profile,origin}=>{
                if origin.is_none() && w16_async(world) {
                    eprintln!("W16D|raw|{projection_tick}|{outcome_ordinal}|{}:{}|{}:{}|{}|{}|{}|{damage_profile}",
                        source.id(),source.gen().id(),target.id(),target.gen().id(),phys.raw(),magi.raw(),real.raw());
                }
                let tag=tag_now;
                let trace=super::damage_trace::enabled(world).then(||{
                    let tag=tag.unwrap_or_default();
                    super::damage_trace::DamageTraceRow {tick:super::damage_trace::tick(world),source,target,before:(phys,magi,real),
                        after:None,profile:damage_profile,ability:tag.ability,path:tag.path,
                        result:if super::damage_trace::source_dead_skip(world,source,damage_profile) {
                            super::damage_trace::DamageTraceResult::SkippedSourceDead} else {super::damage_trace::DamageTraceResult::Cancelled}}
                });
                if remove_uids.contains(&target) || origin.as_ref().is_some_and(|origin|origin.source!=source) {
                    if let Some(row)=trace {super::damage_trace::record(world,row);}
                    continue;
                }
                let attack=origin.as_ref().is_some_and(|origin|origin.normal_attack||origin.script_attack);
                let settled = if origin.is_some() {
                    projectile_defenses.resolve(world, &pending, target, [phys, magi, real], damage_profile, attack)
                } else {
                    raw_damage::settle(world,target,phys,magi,real,damage_profile,attack)
                };
                if let Some(mut row)=trace {
                    // handle_damage admits the converted packet later in this same iteration, against
                    // this same world: the trace records that decision.
                    let admitted=super::rules::damage::admit(world,&super::rules::damage::Packet::new(source,target,phys,magi,real,damage_profile));
                    if let (true,Some(damage))=(admitted,&settled) {
                        row.after=Some((damage.physical,damage.magical,damage.pure));
                        row.result=super::damage_trace::DamageTraceResult::Applied;
                    }
                    super::damage_trace::record(world,row);
                }
                let Some(damage)=settled else {continue;};
                if logged {super::battle_log::raw(world,source,target,[phys,magi,real],damage_profile,attack);}
                // Its shares before block, armor and resistance, for pre-mitigation absorbs (absorb.rs).
                world.insert(super::absorb::RawPacket(Some((source,target,[damage.physical,damage.magical,damage.pure],[phys,magi,real]))));
                match origin {
                    Some(origin)=>Outcome::ProjectileDamage {origin,pos,phys:damage.physical,magi:damage.magical,real:damage.pure,
                        source,target,damage_profile,predeclared:false},
                    None=>Outcome::Damage {pos,phys:damage.physical,magi:damage.magical,real:damage.pure,
                        source,target,damage_profile,predeclared:false},
                }
            },
            other=>other,
        };
        let (outcome,critical)=match outcome {
            Outcome::DamageWithCritical{damage}=>{if !matches!(&*damage,Outcome::Damage{..}|Outcome::DamageWithLeech{..}){continue;}(*damage,true)},other=>(other,false),
        };
        let (outcome,mut leech)=match outcome {
            Outcome::DamageWithLeech {damage,physical_leech,magical_leech}=>{
                if !matches!(&*damage,Outcome::Damage {..}) {continue;}
                let leech=raw_damage::LeechCommit::capture(world,&damage,physical_leech,magical_leech,&remove_uids);
                (*damage,leech)
            },
            other=>(other,None),
        };
        let critical=match &outcome {
            Outcome::Damage{target,phys,..} if critical=>raw_damage::CriticalCommit::capture(world,*target,*phys,&remove_uids),
            Outcome::ProjectileDamage{origin,source,target,phys,..} if origin.source==*source && !origin.attack_missed && origin.attack_critical && (origin.normal_attack||origin.script_attack)=>raw_damage::CriticalCommit::capture(world,*target,*phys,&remove_uids),_=>None,
        };
        if let Outcome::Damage { target, .. } | Outcome::ProjectileDamage { target, .. } | Outcome::Heal { target, .. }
            | Outcome::ScriptDirectDamage { target, .. } | Outcome::ScriptHeal { target, .. } | Outcome::AddBuff { target, .. } = &outcome {
            crate::runtime::vitals_guard::VitalsGuard::touch(world, *target, outcome_kind(&outcome));
        }
        if world.try_fetch::<crate::runtime::MobaMatch>().is_some() {
            match &outcome {
                Outcome::Damage { target, .. } | Outcome::ProjectileDamage { target, .. } | Outcome::Heal { target, .. }
                | Outcome::ScriptDirectDamage { target, .. } | Outcome::ScriptHeal { target, .. } => {
                    committed_vitals.insert(crate::runtime::canonical_entity_id(*target), *target);
                }
                Outcome::AddBuff { target, buff_id, duration, payload } if buff_id.as_str()==super::ally_area_restore::BUFF => {
                    if let Some(spec)=super::ally_area_restore::admitted(world,*target,buff_id,*duration,payload,None) {
                        for (ally,_) in super::ally_area_restore::heals(world,&spec) {
                            committed_vitals.insert(crate::runtime::canonical_entity_id(ally), ally);
                        }
                    }
                }
                // A generated script's cooldown change (hero_command): opponents get the settled remaining
                Outcome::AddBuff { target, buff_id, payload, .. } if buff_id.as_str()==super::hero_command::BUFF => {
                    if let Some(ability_id) = super::hero_command::cooldown_ability(buff_id, payload) {
                        if let Some(slot) = world.read_storage::<Hero>().get(*target)
                            .and_then(|hero| hero.committed_slot(&ability_id)) {
                            committed_cooldowns.insert((crate::runtime::canonical_entity_id(*target), slot), (*target, ability_id));
                        }
                    }
                }
                Outcome::ScriptStartCooldown { entity, ability_id, .. } => {
                    // The cast's own swap may have taken its slot already (E615).
                    if let Some(slot) = world.read_storage::<Hero>().get(*entity)
                        .and_then(|hero| hero.committed_slot(ability_id)) {
                        committed_cooldowns.insert((crate::runtime::canonical_entity_id(*entity), slot), (*entity, ability_id.clone()));
                    }
                    for (slot, id) in world.read_storage::<Hero>().get(*entity)
                        .map(|hero| super::cooldown_refund::refunded_slots(hero, ability_id)).unwrap_or_default() {
                        committed_cooldowns.insert((crate::runtime::canonical_entity_id(*entity), slot as u32), (*entity, id));
                    }
                }
                Outcome::ScriptConsumeCharge { entity, ability_id } => {
                    if let Some(slot) = world.read_storage::<Hero>().get(*entity)
                        .and_then(|hero| hero.abilities.iter().position(|id| id == ability_id)) {
                        committed_charges.insert((crate::runtime::canonical_entity_id(*entity), slot as u32), (*entity, ability_id.clone()));
                    }
                    for (slot, id) in world.read_storage::<Hero>().get(*entity)
                        .map(|hero| super::cooldown_refund::refunded_slots(hero, ability_id)).unwrap_or_default() {
                        committed_cooldowns.insert((crate::runtime::canonical_entity_id(*entity), slot as u32), (*entity, id));
                    }
                }
                _ => {}
            }
        }
        // Summon intent is not a committed spawn: settlement can still reject
        // owner life/ownership or legal placement. Other outcome facts retain
        // their existing ordering contract.
        // Cues past the tick's bound drop here: they are presentation, in a deterministic order.
        let fact_ordinal = if matches!(&outcome, Outcome::Cue {..}) {
            match next_cue_fact_ordinal(world, projection_tick) {
                Some(ordinal) => ordinal,
                None => continue,
            }
        } else {
            outcome_ordinal as u32
        };
        let mut committed_fact = observable_fact_from_outcome(&outcome, projection_tick, fact_ordinal);
        if let Some(fact) = (!matches!(&outcome, Outcome::SpawnSummoned {..}))
            .then(|| committed_fact.take()).flatten() {
            let _ = world
                .read_resource::<crate::runtime::ObservableFactBuffer>()
                .emit(fact);
        }
        let kind = outcome_kind(&outcome);
        match outcome {
            Outcome::DamageWithLeech {..}|Outcome::DamageWithCritical {..}=>unreachable!("combat envelope opened before serial settlement"),
            Outcome::DamageZonePulse {..}|Outcome::IndependentDamageZonePulse {..}=>unreachable!("zone expanded before serial settlement"),
            Outcome::AbilityProjectileStep {..}=>unreachable!("ability projectile step expanded before serial settlement"),
            Outcome::RawDamage {..}=>unreachable!("raw packet converted before settlement"),
            Outcome::ScriptDamageTag {..}=>unreachable!("damage tag taken before settlement"),
            Outcome::ScriptDamageCredit {..}=>unreachable!("damage credit taken before settlement"),
            // A transaction produced mid-batch (not seen by pre-admission) admits here.
            transaction @ Outcome::ScriptCastTransaction {..} => pending.push_front(pre_admit(world,&remove_uids,transaction)),
            Outcome::ScriptCastPreAdmitted {transaction, admitted, deferred} => {
                let Outcome::ScriptCastTransaction {caster,skill_id,mut outcomes,cues,aggression_target,expected_mana,mut before_effects,..} = *transaction
                    else {unreachable!("pre-admission wraps cast transactions only")};
                let ready = admitted && (!deferred || cast_settlement::balance_ready(world,caster,&skill_id,expected_mana.as_ref(),&mut outcomes,before_effects.is_empty()));
                let mixed = if ready && deferred {cast_settlement::mixed_payment(caster,&remove_uids,&outcomes)} else {Some(false)};
                let planned = (ready && mixed.is_some()).then(||cast_settlement::plan_at(world,&before_effects,&outcomes,&Default::default())).flatten()
                    .filter(|_| skill_id != cast_wave::MIND_BURST
                    || start_mind_burst(world, &remove_uids, caster, &mut outcomes));
                if let Some(planned) = planned {
                    w16_proposals(world,caster,&skill_id,None,&outcomes);
                    let mut spawned_units:Vec<String>=Vec::new();
                    for outcome in &outcomes {if let Outcome::SpawnSummoned {unit_id,..}=outcome {
                        if !spawned_units.contains(unit_id) {spawned_units.push(unit_id.clone());}}}
                    for spawn in planned {
                        spawn.commit(world, projection_tick, &mut next_ordinal).inspect_err(|_| {
                            cast_settlement::release_spawns(world, &before_effects);
                            cast_settlement::release_spawns(world, &outcomes);
                        })?;
                    }
                    // All reserved siblings now exist. Never enqueue a second standalone spawn.
                    before_effects.retain(|effect| !matches!(effect, Outcome::SpawnSummoned {..}));
                    if mixed == Some(true) {cast_settlement::confirm_mixed(world,&mut outcomes);}
                    else if deferred {cast_settlement::apply_caster_mana(world,caster,&mut outcomes);}
                    outcomes.retain(|outcome|!matches!(outcome,Outcome::SpawnSummoned {..}));
                    // Per-owner live cap (content `summon.owner_cap`): the earliest beyond it leave now.
                    let retired=super::summon_owner_cap::after_cast(world,caster,&skill_id,&spawned_units);
                    if let Some(target)=aggression_target {super::moba_match::record_moba_champion_aggression(world,caster,target,true);}
                    if observe16 {
                        let store = world.read_resource::<BuffStore>();
                        let mut direct = Vec::new();
                        for row in &outcomes {
                            if let Outcome::AddBuff {target,buff_id,duration,..} = row {
                                let was = store.get(*target,buff_id).map_or(0,|b| b.remaining.raw());
                                direct.push((*target,buff_id.clone(),duration.raw(),was));
                            }
                        }
                        trace16.push((caster,skill_id.clone(),direct));
                    }
                    pending.push_front(Outcome::ScriptCastCommitted {caster,cues});
                    for effect in outcomes.into_iter().rev() {pending.push_front(effect);}
                    for entity in retired.into_iter().rev() {pending.push_front(Outcome::EntityRemoved {entity});}
                    for effect in before_effects.into_iter().rev() {pending.push_front(effect);}
                } else {
                    // Late serial admission: the owner's input is rejected, never silently scheduled.
                    // Only an authoritative world can judge it (host lifecycles need MobaMatch).
                    let authoritative=world.try_fetch::<super::MobaMatch>().is_some();
                    if let Some(mut journal)=world.try_fetch_mut::<super::command_outcome::OwnerCommandOutcomes>() {
                        journal.reject_cast_if(caster,&skill_id,super::command_outcome::CAST_REJECTED,authoritative);
                    }
                    cast_settlement::release_spawns(world,&before_effects);
                    cast_settlement::reject(world,caster,&skill_id,&outcomes);
                }
            }
            Outcome::ScriptCastCommitted {caster,cues} => {
                if observe16 {
                    if let Some((owner,skill,direct)) = trace16.pop().filter(|row| row.0 == caster) {
                        let store = world.read_resource::<BuffStore>();
                        eprintln!("W16J|commit|{projection_tick}|{}:{}|{skill}|{}",owner.id(),owner.gen().id(),direct.len());
                        for (target,key,duration,was) in direct {
                            let now = store.get(target,&key).map_or(0,|b| b.remaining.raw());
                            if now > 0 && now != was {
                                eprintln!("W16J|changed|{projection_tick}|{}:{}|{skill}|{}:{}|{key}|{duration}|{was}|{now}",
                                    owner.id(),owner.gen().id(),target.id(),target.gen().id());
                            }
                        }
                    } else {
                        eprintln!("W16J|unpaired|{projection_tick}");
                    }
                }
                cast_settlement::publish(world,caster,cues);
            }
            Outcome::ScriptItemTransaction {owner,owner_pid,slot,item_id,target,target_point,outcomes,refund} => {
                // items.dll: the use and its effects commit together, or neither (item changed).
                // Its summons are planned like a cast's (cast_settlement plan_summons) before the use
                // commits, and committed right after it, ahead of the effects that follow them.
                let planned=(!remove_uids.contains(&owner)).then(||cast_settlement::plan_summons(world,&outcomes)).flatten();
                let Some(planned)=planned.filter(|_|!super::order_filter::item_ended_by_authority(world,owner,&item_id)
                    && commit_scripted_item_use(world,owner,owner_pid,slot as usize,&item_id,target,target_point,refund)) else {
                    super::order_filter::ItemUses::ended(world,owner,&item_id);
                    cast_settlement::release_spawns(world,&outcomes);continue;
                };
                super::order_filter::ItemUses::committed(world,owner,&item_id);
                // a spent item charge reaches every team that sees the user, as an ability's does
                if let Some(catalog) = omoba_template_ids::MOBA_ITEM_CATALOG.iter().find(|item| item.id == item_id && item.charges.is_some()) {
                    committed_charges.insert((crate::runtime::canonical_entity_id(owner), Hero::ITEM_CHARGE_SLOT | u32::from(catalog.catalog_id)),
                        (owner, item_charge_key(&item_id)));
                }
                for spawn in planned {
                    spawn.commit(world, projection_tick, &mut next_ordinal)
                        .inspect_err(|_| cast_settlement::release_spawns(world, &outcomes))?;
                }
                for effect in outcomes.into_iter().filter(|o|!matches!(o,Outcome::SpawnSummoned {..})).rev() {pending.push_front(effect);}
            }
            Outcome::ProjectileContext {..} => unreachable!("nested projectile contexts are rejected"),
            // The authority settles the death of a unit it discloses (tick::death_tick).
            Outcome::Death { ent, .. } if world.try_fetch::<crate::runtime::filtered_specs::DisclosedAuthorityCombatTargets>()
                .is_some_and(|owned| owned.0.contains(&ent)) => {}
            Outcome::Death { ent, pos } => {
                if remove_uids.contains(&ent) || !world.entities().is_alive(ent) {
                    continue;
                }
                // v3 on_owner_death / an item passive's on_death (scripting::owner_death): the
                // dying unit's listening statuses hear it first, and their effects settle before
                // the death does (once per unit and batch).
                if !death_heard.contains(&ent) {
                    death_heard.push(ent);
                    let effects = super::scripting::owner_death::hear(world, ent);
                    if !effects.is_empty() {
                        pending.push_front(Outcome::Death { ent, pos });
                        for effect in effects.into_iter().rev() { pending.push_front(effect); }
                        continue;
                    }
                }
                remove_uids.push(ent);
                handle_death(world, &mut next_outcomes, events, ent)?;
            }
            Outcome::ProjectileLine2 {
                pos,
                source,
                target,
            } => {
                // A launch-time attack stun settles right after the launch.
                if let Some(stun) = handle_projectile(world, pos, source, target)? {pending.push_front(stun);}
            }
            Outcome::ProjectileDirectional {
                pos,
                source,
                end_pos,
            } => handle_projectile_directional(world, pos, source, end_pos)?,
            Outcome::Creep { cd } => handle_creep_spawn(world, cd)?,
            Outcome::Tower { pos, td } => handle_tower_spawn(world, pos, td)?,
            Outcome::CreepStop { source, target } => handle_creep_stop(world, source, target)?,
            Outcome::CreepWalk { target } => handle_creep_walk(world, target)?,
            Outcome::CreepUpdate {
                entity,
                pos,
                status,
                pidx,
                path_remaining_distance,
                facing,
                facing_broadcast,
            } => handle_creep_update(
                world,
                entity,
                pos,
                status,
                pidx,
                path_remaining_distance,
                facing,
                facing_broadcast,
            )?,
            Outcome::Damage {
                pos,
                phys,
                magi,
                real,
                source,
                target,
                damage_profile,
                predeclared,
            } => {
                let attack = instant_now == Some((source, target));
                if attack { world.insert(super::rules::damage::AttackPacket); }
                let trace16 = (raw16 && w16_async(world)).then_some((projection_tick as u64, outcome_ordinal));
                let result = handle_damage_record16(world, &mut next_outcomes, pos, phys, magi, real, source, target, damage_profile, predeclared, trace16);
                if attack { world.remove::<super::rules::damage::AttackPacket>(); }
                result?
            }
            Outcome::ProjectileDamage { origin, pos, phys, magi, real, source, target,
                damage_profile, predeclared } => {
                if origin.source==source && (origin.normal_attack||origin.script_attack)
                    && !origin.attack_missed && origin.attack_lifesteal>Fixed64::ZERO
                    && raw_damage::ordinary_target(world,source,target) {
                    let damage=Outcome::Damage {pos,phys,magi,real,source,target,damage_profile,predeclared};
                    leech=raw_damage::LeechCommit::capture(world,&damage,
                        origin.attack_lifesteal.clamp(Fixed64::ZERO,Fixed64::ONE),Fixed64::ZERO,&remove_uids);
                }
                world.insert(ProjectileImpactOrigin(origin));
                let result = handle_damage(world, &mut next_outcomes, pos, phys, magi, real,
                    source, target, damage_profile, predeclared);
                world.remove::<ProjectileImpactOrigin>();
                result.inspect_err(|_| flight_hits.flush(world))?;
            }
            Outcome::AttackJudged { attacker, target, projectile, hit, source_missed } =>
                super::rules::attack::judged(world, attacker, target, projectile, hit, source_missed),
            Outcome::InstantAttack { attacker, target, critical, missed, evaded } => {
                super::rules::attack::instant(world, attacker, target, critical, missed, evaded);
                if !missed && !evaded { instant_hit = Some((attacker, target)); }
            }
            Outcome::ProjectileHit {
                source,
                target,
                kind_id,
                generation,
            } => world
                .write_resource::<ScriptEventQueue>()
                .push(ScriptEvent::ProjectileHit {
                    attacker: source,
                    victim: target,
                    kind_id,
                    generation,
                    // Attribution survives callbacks; the primary's shared
                    // leech entitlement does not apply to authored follow-ups.
                    origin: projectile_origin.map(|mut origin| {
                        origin.attack_lifesteal=Fixed64::ZERO;origin.attack_critical=false;origin
                    }),
                }),
            Outcome::Heal { target, amount, .. } => handle_heal(world, target, amount)?,
            Outcome::UpdateAttack {
                target,
                asd_count,
                cooldown_reset,
            } => handle_attack_update(world, target, asd_count, cooldown_reset)?,
            Outcome::GainExperience { target, amount } => {
                handle_experience_gain(world, target, amount as u32)?
            }
            Outcome::GainGold { target, amount } => handle_gold_gain(world, target, amount)?,
            Outcome::CreepLeaked { ent } => {
                remove_uids.push(ent);
                handle_creep_leaked(world, events, ent)?;
            }
            Outcome::AddBuff {
                target,
                buff_id,
                duration,
                mut payload,
            } => {
                if let Some((seat,input,admitted_tick,slot))=payload.take_direct_input() {
                    let purge=buff_id==super::dispel::PURGE_BUFF
                        || payload.get(super::dispel::PURGE_KEY).is_some();
                    let valid_purge=purge && super::dispel::PurgeSpec::from_payload(&buff_id,duration,&payload).is_some();
                    let before=world.read_resource::<BuffStore>().diagnostic_status_counters(target,&buff_id);
                    let count_before=valid_purge.then(||world.read_resource::<BuffStore>().iter_for(target).count());
                    let key=buff_id.clone();
                    handle_add_buff(world,target,buff_id,duration,payload)?;
                    let store=world.read_resource::<BuffStore>();
                    let after=store.diagnostic_status_counters(target,&key);
                    // Filtered purge only removes rows through the existing handler.
                    let removed=count_before.and_then(|n|n.checked_sub(store.iter_for(target).count()));
                    let wrote=if purge { removed.is_some_and(|n|n>0) } else { before!=after && after.is_some() };
                    drop(store);
                    let (mut qpc,mut hz)=(0_i64,0_i64);
                    #[cfg(windows)]
                    if wrote {
                        #[link(name="Kernel32")]
                        unsafe extern "system" {
                            fn QueryPerformanceCounter(value:*mut i64)->i32;
                            fn QueryPerformanceFrequency(value:*mut i64)->i32;
                        }
                        // Both Win32 calls write a LARGE_INTEGER.
                        if unsafe {QueryPerformanceCounter(&mut qpc)==0
                            || QueryPerformanceFrequency(&mut hz)==0} {qpc=0;hz=0;}
                    }
                    if purge {
                        if let Some(removed)=removed {
                            eprintln!("W14C|purge|{projection_tick}|{seat}|{input}|{admitted_tick}|{slot}|{outcome_ordinal}|{wrote}|{qpc}|{hz}|{removed}");
                        } else {
                            eprintln!("W14C|purge|{projection_tick}|{seat}|{input}|{admitted_tick}|{slot}|{outcome_ordinal}|unknown|0|0|-");
                        }
                    } else {
                        let status=if wrote {"true"} else {"unknown"};
                        eprintln!("W14C|direct|{projection_tick}|{seat}|{input}|{admitted_tick}|{slot}|{outcome_ordinal}|{status}|{qpc}|{hz}");
                    }
                } else {
                    handle_add_buff(world,target,buff_id,duration,payload)?;
                }
            }
            Outcome::Explosion {
                pos,
                radius,
                duration,
            } => handle_explosion(world, pos, radius, duration),
            // Its public fact above is all it does.
            Outcome::Cue { .. } => {}
            Outcome::AttackPhaseCue {
                entity,
                attack_seq,
                is_critical,
                target,
                target_pos,
                windup_ms,
                backswing_ms,
                dir_rad,
            } => handle_attack_phase_cue(
                world,
                entity,
                attack_seq,
                is_critical,
                target,
                target_pos,
                windup_ms,
                backswing_ms,
                dir_rad,
            ),
            Outcome::ScriptSetPos { entity, pos } => handle_script_set_pos(world, entity, pos),
            Outcome::ScriptSetFacing { entity, facing } => {
                handle_script_set_facing(world, entity, facing)
            }
            Outcome::ScriptSetAsdCount { entity, asd_count } => {
                handle_script_set_asd_count(world, entity, asd_count)
            }
            Outcome::ScriptSetTowerAtk { entity, value } => {
                handle_script_set_tower_atk(world, entity, value)
            }
            Outcome::ScriptSetTowerRange { entity, value } => {
                handle_script_set_tower_range(world, entity, value)
            }
            Outcome::ScriptSetAsdInterval { entity, value } => {
                handle_script_set_asd_interval(world, entity, value)
            }
            Outcome::ScriptSetTowerInternalCooldown { entity, duration } => {
                if let Some(tower) = world.write_storage::<Tower>().get_mut(entity) {
                    tower.ultimate_cooldown = duration.max(Fixed64::ZERO);
                }
            }
            Outcome::ScriptDirectDamage { target, amount } => {
                handle_script_direct_damage(world, target, amount)
            }
            Outcome::ScriptHeal { target, amount } => handle_script_heal(world, target, amount),
            Outcome::ScriptRecoveryChannel {caster,owner,amount,duration,interval}=>{
                begin_recovery_channel(world,caster,owner,super::recovery_channel::Spec {amount,duration,interval});
            },
            Outcome::ScriptAbilityChannel {caster,owner,skill_id,level,spec,anchor}=>{
                begin_ability_channel(world,caster,owner,skill_id,level,spec,anchor);
            },
            Outcome::ScriptRemoveBuff { target, buff_id } => {
                handle_script_remove_buff(world, target, buff_id)
            }
            Outcome::ScriptProjectile {
                basic_attack,
                source_missed,source_critical,
                pos,
                owner,
                target,
                tpos,
                radius,
                msd,
                damage_phys,
                damage_magi,
                damage_real,
                damage_profile,
                slow_factor,
                slow_duration,
                hit_radius,
                stun_duration,
                kind_id,
                generation,
            } => handle_script_projectile(
                world,
                basic_attack,
                source_missed,source_critical,
                pos,
                owner,
                target,
                tpos,
                radius,
                msd,
                damage_phys,
                damage_magi,
                damage_real,
                damage_profile,
                slow_factor,
                slow_duration,
                hit_radius,
                stun_duration,
                kind_id,
                generation,
                projectile_origin,
            ),
            Outcome::ScriptTowerFireFx { entity, dir_rad } => {
                handle_script_tower_fire_fx(world, entity, dir_rad)
            }
            Outcome::ScriptAttackPhaseCue {
                entity,
                target,
                target_pos,
                windup_ms,
                backswing_ms,
                dir_rad,
            } => handle_script_attack_phase_cue(
                world,
                entity,
                target,
                target_pos,
                windup_ms,
                backswing_ms,
                dir_rad,
            ),
            Outcome::ScriptConsumeCharge { entity, ability_id } => {
                if let Some(hero) = world.write_storage::<Hero>().get_mut(entity) {
                    // Admission checked the use; a failed spend here is a no-op, never negative.
                    hero.consume_charge(&ability_id);
                    super::cooldown_refund::apply(hero, &ability_id);
                }
            }
            Outcome::ScriptStartCooldown {
                entity,
                ability_id,
                duration,
            } => {
                handle_script_start_cooldown(world, entity, ability_id.clone(), duration);
                if let Some(hero) = world.write_storage::<Hero>().get_mut(entity) {
                    super::cooldown_refund::apply(hero, &ability_id);
                }
            }
            Outcome::ScriptSetMana { entity, pool } => {
                // A hero's pool, else a summon's (unit_mana); a unit without one keeps none.
                super::unit_mana::with_pool_mut(world, entity, |current| *current = pool);
            }
            Outcome::ScriptUnitManaDelta { entity, amount } => {
                super::unit_mana::apply_delta(world, entity, amount);
            }
            Outcome::ScriptEndChannel { entity } => super::ability_channel::cancel(world, entity),
            // Capped mana is valid only inside an admitted caster transaction.
            Outcome::CappedCastMana { .. } => log::warn!("discarding standalone capped mana"),
            Outcome::TickManaBatch { requests } => super::scripting::tick_mana::settle(world, requests, &remove_uids),
            Outcome::ScriptManaCommit {changes,notifications} => {
                if changes.iter().all(|row|!remove_uids.contains(&row.entity)) {
                    cast_settlement::commit_mana(world,changes,notifications);
                }
            }
            Outcome::ScriptManaGained { entity, amount } => {
                world.write_resource::<ScriptEventQueue>().push(ScriptEvent::ManaGained { e: entity, amount });
            }
            Outcome::ScriptManaSpent { entity, amount, ability_id } => {
                world.write_resource::<ScriptEventQueue>().push(ScriptEvent::SpentMana { caster: entity, cost: amount, ability_id });
            }
            // A team replica's disclosed unit leaves when the authority says so (its Forget), never on
            // the replica's own count: a summon's time, its owner's cap, a script's removal. In the
            // step the authority removes it, that count says where in the step: a summon whose time
            // is up runs no script any more (E194). A count that ran ahead is dropped.
            Outcome::EntityRemoved { entity } if world.try_fetch::<crate::runtime::filtered_specs::DisclosedAuthorityCombatTargets>()
                .is_some_and(|owned| owned.0.contains(&entity))
                && !world.try_fetch::<crate::runtime::filtered_specs::DisclosedRetiring>().is_some_and(|gone| gone.0.contains(&entity)) => {
                if let Some(summon) = world.write_storage::<SummonedUnit>().get_mut(entity) {
                    summon.time_remaining = None;
                    summon.expire_with_owner = false;
                }
            }
            Outcome::EntityRemoved { entity } => {
                // Its last position stays readable to later hooks (E526).
                retire_position(world, entity);
                world.write_resource::<BuffStore>().remove_all_for(entity);
                world
                    .write_resource::<RemovedEntitiesQueue>()
                    .pending
                    .push(entity.id());
                let _ = world.entities().delete(entity);
            }
            Outcome::SpawnUnit { .. } => {}
            Outcome::SpawnSummoned {entity,pos,unit_id,owner,faction,player_owner,duration} => {
                use super::scripting::parallel_world_adapter::spawn_batch;
                let Some(allowed) = spawn_batch::claim(world, entity, owner, &remove_uids) else { continue };
                // A legacy row has no Published key. Consume its placement once,
                // even if a rejected duplicate still looks alive before maintain.
                let reserved = world.try_fetch::<super::summon_navigation::PlacementReservations>()
                    .is_none_or(|book| book.0.lock().unwrap_or_else(|e| e.into_inner()).remove(&entity).is_some());
                if !reserved || !world.entities().is_alive(entity) {
                    spawn_batch::finish(world, entity);
                    continue;
                }
                if !allowed
                    || remove_uids.contains(&owner) || remove_uids.contains(&entity) {
                    if !world.read_storage::<Unit>().contains(entity)
                        && !world.read_storage::<Pos>().contains(entity)
                        && !world.read_storage::<CProperty>().contains(entity) {
                        let _ = world.entities().delete(entity);
                    }
                } else if handle_summoned_spawn(world,entity,pos,&unit_id,owner,faction,player_owner,duration)? {
                    if let Some(fact) = committed_fact.take() {
                        let _ = world.read_resource::<crate::runtime::ObservableFactBuffer>().emit(fact);
                    }
                }
                spawn_batch::finish(world, entity);
            }
        }
        if let Some(critical)=critical {critical.emit(world,projection_tick,outcome_ordinal as u32);}
        if let Some(leech)=leech {
            if let Some((source,amount))=leech.healing(world) {
                handle_heal(world,source,amount).inspect_err(|_| flight_hits.flush(world))?;
                if world.try_fetch::<crate::runtime::MobaMatch>().is_some() {
                    committed_vitals.insert(crate::runtime::canonical_entity_id(source),source);
                }
            }
        }
        log::trace!("processed outcome {}", kind);
    }
    flight_hits.flush(world);
    // A credit no packet took does not outlive the batch.
    if credit_set { world.insert(super::rules::damage::DamageCredit(None)); }

    // Timed ability swaps whose timer ran out swap back (ability_slots.rs).
    super::ability_slots::settle(world);
    // Cooldown cap buffs (A34T): clamp after this batch's cooldown starts and refunds.
    for (entity, slot, id) in super::cooldown_cap::settle(world) {
        if world.try_fetch::<crate::runtime::MobaMatch>().is_some() {
            committed_cooldowns.insert((crate::runtime::canonical_entity_id(entity), slot as u32), (entity, id));
        }
    }
    announce_primed_item_charges(world, &mut committed_charges);
    emit_committed_actor_state(world, projection_tick, committed_vitals, committed_cooldowns, committed_charges);
    super::mind_control::settle(world);
    super::owner_control::settle_batch(world);

    // The dead (Outcome::Death) and leaked go here, not through EntityRemoved: their last
    // position stays readable to their death hooks too (E535).
    retire_batch(world, &remove_uids);
    // Their statuses end with them: on_death and on_removed run (E669, FC-107).
    {
        let mut buffs = world.write_resource::<BuffStore>();
        let pool = world.try_fetch::<crate::runtime::OwnedEcsPool>();
        buffs.clear_retired(&remove_uids, pool.as_ref().map(|p| &*p.0));
    }
    let _ = world.delete_entities(&remove_uids[..]);
    // The batch took every queued outcome at its start, so what the resource holds now was pushed
    // while it settled (status damage hooks, a summon limit's removals): the next batch settles
    // it after the batch's own follow-ups (E431).
    let mut pushed = std::mem::take(&mut *world.write_resource::<Vec<Outcome>>());
    let mut queued = world.write_resource::<Vec<Outcome>>();
    queued.append(&mut next_outcomes);
    queued.append(&mut pushed);
    drop(queued);
    drop(outcomes_span);

    Ok(())
}

/// Committed vitals of HP changed outside the outcome pipeline (E187: structure regeneration),
/// in the same fact stream and order as the outcome path's.
pub(crate) fn emit_committed_vitals(world: &mut World, entities: impl IntoIterator<Item = Entity>) {
    let vitals: BTreeMap<u64, Entity> = entities.into_iter()
        .map(|entity| (crate::runtime::canonical_entity_id(entity), entity)).collect();
    let tick = world.try_fetch::<Tick>().map(|tick| tick.0).unwrap_or(0);
    emit_committed_actor_state(world, tick, vitals, BTreeMap::new(), BTreeMap::new());
}

/// The (hp, max hp) each body's last committed vitals carried (E551).
#[derive(Default)]
struct CommittedVitalsCache(super::observed::Observed<(i64, i64)>);

/// End of an authority MOBA tick (E551): committed vitals for every body whose HP or max HP
/// differs from what its last committed vitals carried, so an HP change outside the outcome
/// batch's marking (a restore under its own buff id, spell lifesteal, a recovery channel, ...)
/// still reaches the team replicas this tick. A body seen for the first time is only recorded:
/// its disclosure baseline carries its HP.
pub(crate) fn emit_changed_vitals(world: &mut World) {
    use specs::Join;
    // A team replica imports the authority's vitals; it never reports its own.
    if world.try_fetch::<crate::runtime::filtered_specs::DisclosedAuthorityCombatTargets>().is_some() { return; }
    if world.try_fetch::<CommittedVitalsCache>().is_none() { world.insert(CommittedVitalsCache::default()); }
    let mut changed = Vec::new();
    world.write_resource::<CommittedVitalsCache>().0.observe(
        (&world.entities(), &world.read_storage::<CProperty>()).join().map(|(entity, property)| (entity, (property.hp.raw(), property.mhp.raw()))),
        |entity, last, now| if last.is_some_and(|last| last != now) { changed.push(entity); });
    emit_committed_vitals(world, changed);
}

/// End of an authority MOBA tick (E567): the cooldown (and charges) of every hero cast this tick
/// that ended without its effect — unreleased, refused when it released, or refused by the serial
/// settlement — committed as it stands. A team replica that predicted the cast (its view admitted
/// what the authority refused) started a cooldown the authority never did; this drops it.
/// The authority's last tick each caster's ability ended without its effect (E596: a script's
/// cancel_cast, a refused release). Owner-side only, never disclosed; the role bots hold off
/// re-sending such a cast for a while instead of every think.
#[derive(Default)]
pub struct FailedCasts(pub BTreeMap<(Entity, String), u64>);

impl FailedCasts {
    /// Rows older than this are dropped (ten seconds at 120 Hz).
    pub const KEPT_TICKS: u64 = 1200;

    /// These casts ended without their effect on this tick (a refused admission or release, an
    /// interrupted windup).
    pub fn record(world: &mut World, tick: u64, rows: impl IntoIterator<Item = (Entity, String)>) {
        if !world.has_value::<FailedCasts>() { world.insert(FailedCasts::default()); }
        let mut failed = world.write_resource::<FailedCasts>();
        failed.0.retain(|_, at| tick.saturating_sub(*at) < Self::KEPT_TICKS);
        for row in rows { failed.0.insert(row, tick); }
    }
}

/// The hero cooldowns a script set, ended or reduced this tick (E602, v3 modify_cooldown: 原作
/// A12T copies A12R's cooldown onto its replacement). A replica may not hold the same change (its
/// slot swap lands after the script), so the authority commits each at the end of the tick.
#[derive(Default)]
pub struct ScriptedCooldowns(pub Vec<(Entity, String)>);

impl ScriptedCooldowns {
    /// Always true, so a command reports what it changed.
    pub fn record(world: &mut World, hero: Entity, ability: &str) -> bool {
        if world.try_fetch::<crate::runtime::filtered_specs::DisclosedAuthorityCombatTargets>().is_none()
            && world.try_fetch::<crate::runtime::MobaMatch>().is_some() {
            if !world.has_value::<ScriptedCooldowns>() { world.insert(ScriptedCooldowns::default()); }
            world.write_resource::<ScriptedCooldowns>().0.push((hero, ability.to_owned()));
        }
        true
    }
}

pub(crate) fn emit_failed_cast_cooldowns(world: &mut World) {
    if world.try_fetch::<crate::runtime::filtered_specs::DisclosedAuthorityCombatTargets>().is_some() { return; }
    let tick = world.try_fetch::<Tick>().map(|tick| tick.0).unwrap_or(0);
    let ended = world.try_fetch::<super::cast_windup::AbilityWindups>().map(|windups| windups.ended(tick)).unwrap_or_default();
    super::order_filter::publish_ended(world, &ended);
    super::order_filter::publish_ended_items(world);
    let rows: Vec<(Entity, String)> = match world.try_fetch_mut::<super::cast_windup::AbilityWindups>() {
        Some(mut windups) => std::mem::take(&mut windups.2).into_iter()
            .filter(|(at, ..)| *at == tick).map(|(_, caster, ability)| (caster, ability)).collect(),
        None => Vec::new(),
    };
    let scripted = world.try_fetch_mut::<ScriptedCooldowns>().map(|mut rows| std::mem::take(&mut rows.0)).unwrap_or_default();
    if rows.is_empty() && scripted.is_empty() { return; }
    if !rows.is_empty() { FailedCasts::record(world, tick, rows.iter().cloned()); }
    let rows: Vec<(Entity, String)> = rows.into_iter().chain(scripted).collect();
    let (mut cooldowns, mut charges) = (BTreeMap::new(), BTreeMap::new());
    {
        let heroes = world.read_storage::<Hero>();
        for (caster, ability) in rows {
            let Some(hero) = heroes.get(caster) else { continue };
            let Some(slot) = hero.committed_slot(&ability) else { continue };
            let key = (crate::runtime::canonical_entity_id(caster), slot);
            if slot < Hero::HIDDEN_ABILITY_SLOT && hero.ability_charges.contains_key(&ability) { charges.insert(key, (caster, ability.clone())); }
            cooldowns.insert(key, (caster, ability));
        }
    }
    emit_committed_actor_state(world, tick, BTreeMap::new(), cooldowns, charges);
}

/// Serial outcome reduction order, separate from gameplay and script ABI state.
#[derive(Default)]
struct CommittedActorStateOrder { tick: u64, ordinal: u32 }

fn emit_committed_actor_state(world: &mut World, tick: u64,
    vitals: BTreeMap<u64, Entity>, cooldowns: BTreeMap<(u64, u32), (Entity, String)>,
    charges: BTreeMap<(u64, u32), (Entity, String)>) {
    use crate::runtime::{FactAudience, FactKind, FactOrderingKey, FactPhase, ObservableFact, OrderedFact};
    if vitals.is_empty() && cooldowns.is_empty() && charges.is_empty() { return; }
    if world.try_fetch::<CommittedActorStateOrder>().is_none() {
        world.insert(CommittedActorStateOrder::default());
    }
    let mut facts = Vec::new();
    {
        let properties = world.read_storage::<CProperty>();
        let heroes = world.read_storage::<Hero>();
        for (source, entity) in vitals {
            if let Some(property) = properties.get(entity) {
                facts.push((source, FactKind::CommittedVitals, ObservableFact::CommittedVitals {
                    source, hp_raw: property.hp.raw(), max_hp_raw: property.mhp.raw(),
                }));
            }
        }
        for ((source, slot), (entity, ability_id)) in cooldowns {
            if let Some(hero) = heroes.get(entity) {
                facts.push((source, FactKind::CommittedCooldown, ObservableFact::CommittedCooldown {
                    source, slot, remaining_raw: hero.get_cooldown(&ability_id).raw().max(0),
                }));
            }
        }
        // Settled after every spend of this batch: one absolute row per slot.
        for ((source, slot), (entity, ability_id)) in charges {
            if let Some(state) = heroes.get(entity).and_then(|hero| hero.ability_charges.get(&ability_id)) {
                facts.push((source, FactKind::CommittedCharge, ObservableFact::CommittedCharge {
                    source, slot, charges: state.charges, max: state.max,
                    recharge_raw: state.recharge.raw(), remaining_raw: state.remaining.raw(),
                }));
            }
        }
    }
    // What these vitals carry is committed: the end of the tick repeats none of them (E551).
    if let Some(mut cache) = world.try_fetch_mut::<CommittedVitalsCache>() {
        for (_, _, fact) in &facts {
            if let ObservableFact::CommittedVitals { source, hp_raw, max_hp_raw } = fact {
                cache.0.set(Entity::new(*source as u32, specs::world::Generation::new((*source >> 32) as i32)), (*hp_raw, *max_hp_raw));
            }
        }
    }
    let mut order = world.write_resource::<CommittedActorStateOrder>();
    if order.tick != tick { order.tick = tick; order.ordinal = 0; }
    for (source, fact_kind, fact) in facts {
        let local_ordinal = order.ordinal;
        order.ordinal = order.ordinal.checked_add(1).expect("bounded committed outcomes");
        world.read_resource::<crate::runtime::ObservableFactBuffer>().emit(OrderedFact {
            key: FactOrderingKey { tick, phase: FactPhase::PostStep, canonical_source_order: source, local_ordinal, fact_kind },
            audience: FactAudience::VisibilityPolicy(omb_script_abi::types::projection_policy_ids::HERO_ABILITY.into()), fact,
        }).expect("valid committed actor state");
    }
}

/// Cue facts one tick may publish; a mass of them adds nothing a player can read.
const MAX_CUE_FACTS_PER_TICK: u32 = 128;
/// Cue facts number in their own range: they never shift another fact's ordinal.
pub(crate) const CUE_FACT_ORDINAL_BASE: u32 = 1 << 24;

/// This tick's cue fact count (tick, count).
#[derive(Default)]
struct CueFactCount(u64, u32, u64);

/// A replica runs the same scripts, but only the authority's cues reach any client.
pub(crate) struct ReplicaDropsCues;

pub(crate) fn publishes_cues(world: &World) -> bool { !world.has_value::<ReplicaDropsCues>() }

fn next_cue_fact_ordinal(world: &mut World, tick: u64) -> Option<u32> {
    if !publishes_cues(world) { return None; }
    if !world.has_value::<CueFactCount>() { world.insert(CueFactCount::default()); }
    let mut count = world.write_resource::<CueFactCount>();
    if count.0 != tick { count.0 = tick; count.1 = 0; }
    if count.1 >= MAX_CUE_FACTS_PER_TICK {
        count.2 += 1;
        if count.2.is_power_of_two() { log::warn!("cue facts over {MAX_CUE_FACTS_PER_TICK} a tick: {} dropped so far", count.2); }
        return None;
    }
    count.1 += 1;
    Some(CUE_FACT_ORDINAL_BASE + count.1)
}

fn observable_fact_from_outcome(
    outcome: &Outcome,
    tick: u64,
    local_ordinal: u32,
) -> Option<crate::runtime::OrderedFact> {
    use crate::runtime::{
        FactAudience, FactKind, FactOrderingKey, FactPhase, ObservableFact, OrderedFact,
    };
    use omb_script_abi::types::projection_policy_ids as policy;
    let entity_id = crate::runtime::canonical_entity_id;
    let text_id = |text: &str| {
        text.bytes().fold(0xcbf29ce484222325, |hash, byte| {
            (hash ^ u64::from(byte)).wrapping_mul(0x100000001b3)
        })
    };
    let (source_order, fact_kind, policy_id, fact) = match outcome {
        Outcome::Creep { .. } => (
            local_ordinal as u64,
            FactKind::Spawn,
            policy::SPAWN,
            ObservableFact::Spawn {
                source: None,
                template_id: text_id("creep"),
                team: 0,
            },
        ),
        Outcome::Tower { .. } => (
            local_ordinal as u64,
            FactKind::Spawn,
            policy::TOWER,
            ObservableFact::Spawn {
                source: None,
                template_id: text_id("tower"),
                team: 0,
            },
        ),
        Outcome::SpawnUnit { faction, .. } => (
            local_ordinal as u64,
            FactKind::Spawn,
            policy::SPAWN,
            ObservableFact::Spawn {
                source: None,
                template_id: text_id("unit"),
                team: faction.team_id.max(0) as u32,
            },
        ),
        Outcome::SpawnSummoned {entity,owner,unit_id,faction,..} => (
            entity_id(*entity),FactKind::Spawn,policy::SPAWN,
            ObservableFact::Spawn {source:Some(entity_id(*owner)),template_id:text_id(unit_id),
                team:faction.team_id.max(0) as u32},
        ),
        Outcome::Death { ent, .. } => (
            entity_id(*ent),
            FactKind::Death,
            policy::DEATH,
            ObservableFact::Death {
                source: entity_id(*ent),
                killer: None,
            },
        ),
        Outcome::ProjectileLine2 { source, target, .. } => {
            let source = source.map(entity_id).unwrap_or(local_ordinal as u64);
            (
                source,
                FactKind::Projectile,
                policy::PROJECTILE,
                ObservableFact::Projectile {
                    source,
                    target: target.map(entity_id),
                    effect_id: 0,
                    active: true,
                },
            )
        }
        Outcome::ProjectileDirectional { source, .. } => {
            let source = source.map(entity_id).unwrap_or(local_ordinal as u64);
            (
                source,
                FactKind::Projectile,
                policy::PROJECTILE,
                ObservableFact::Projectile {
                    source,
                    target: None,
                    effect_id: 0,
                    active: true,
                },
            )
        }
        Outcome::ScriptProjectile {
            owner,
            target,
            kind_id,
            ..
        } => {
            let source = entity_id(*owner);
            (
                source,
                FactKind::Projectile,
                policy::PROJECTILE,
                ObservableFact::Projectile {
                    source,
                    target: target.map(entity_id),
                    effect_id: u64::from(*kind_id),
                    active: true,
                },
            )
        }
        Outcome::ProjectileHit { target, .. } => (
            entity_id(*target),
            FactKind::ProjectileImpact,
            policy::PROJECTILE,
            ObservableFact::ProjectileImpact { target: entity_id(*target) },
        ),
        Outcome::Cue { cue, source, at_unit, at_point, to_unit, to_point, radius_raw, duration_raw } => (
            source.or(*at_unit).map_or(local_ordinal as u64, entity_id),
            FactKind::Cue,
            policy::HERO_ABILITY,
            ObservableFact::Cue {
                cue: *cue,
                source: source.map(entity_id),
                at_unit: at_unit.map(entity_id),
                at_point: *at_point,
                to_unit: to_unit.map(entity_id),
                to_point: *to_point,
                radius_raw: *radius_raw,
                duration_raw: *duration_raw,
            },
        ),
        Outcome::Explosion { pos, radius, .. } => (
            local_ordinal as u64,
            FactKind::AreaEffect,
            policy::AOE,
            ObservableFact::AreaEffect {
                source: local_ordinal as u64,
                x_mm: pos.x.raw(),
                y_mm: pos.y.raw(),
                radius_mm: radius.raw().max(0) as u64,
            },
        ),
        // A status is told by the whole status list of its unit (buff_visual_state): coming and going is no fact.
        _ => return None,
    };
    Some(OrderedFact {
        key: FactOrderingKey {
            tick,
            phase: FactPhase::PostStep,
            canonical_source_order: source_order,
            local_ordinal,
            fact_kind,
        },
        audience: FactAudience::VisibilityPolicy(policy_id.into()),
        fact,
    })
}

fn merge_damage_outcomes(mut raw: Vec<Outcome>) -> Vec<Outcome> {
    let mut first_dmg_idx: std::collections::HashMap<(Entity, Entity, u32), usize> =
        std::collections::HashMap::new();
    // Compact in place. Only duplicate settled Damage rows leave holes.
    // Keep the first occurrence and add each later share in encounter order.
    let mut kept = 0;
    for read in 0..raw.len() {
        if let Outcome::Damage {
            phys,
            magi,
            real,
            source,
            target,
            damage_profile,
            predeclared,
            ..
        } = &raw[read]
        {
            let key = (*target, *source, *damage_profile);
            if let Some(&idx) = first_dmg_idx.get(&key) {
                let shares = (*phys, *magi, *real, *predeclared);
                if let Outcome::Damage {
                    phys: acc_phys,
                    magi: acc_magi,
                    real: acc_real,
                    damage_profile: acc_profile,
                    predeclared: acc_predeclared,
                    ..
                } = &mut raw[idx]
                {
                    debug_assert_eq!(*acc_profile, key.2);
                    *acc_phys += shares.0;
                    *acc_magi += shares.1;
                    *acc_real += shares.2;
                    *acc_predeclared &= shares.3;
                    continue;
                }
            }
            first_dmg_idx.insert(key, kept);
        }
        if kept != read {
            raw.swap(kept, read);
        }
        kept += 1;
    }
    raw.truncate(kept);
    raw
}

/// Read disjoint bodies at the same batch boundary as the old loop.
/// RetiredPositions evicts by age and capacity, so publish in removal order.
fn retire_batch(world: &mut World, removed: &[Entity]) {
    use rayon::prelude::*;
    use super::scripting::parallel_world_adapter::RetiredPositions;
    let pool = (removed.len() >= 32).then(|| world.try_fetch::<crate::runtime::OwnedEcsPool>()
        .map(|pool| std::sync::Arc::clone(&pool.0))).flatten();
    let Some(pool) = pool.filter(|pool| pool.current_num_threads() > 1) else {
        for &entity in removed { retire_position(world, entity); }
        return;
    };
    let _lap = crate::runtime::span_probe::tally("de.retire");
    let mut slots = [None; 128];
    for block in removed.chunks(slots.len()) {
        let output = &mut slots[..block.len()];
        {
            let view: &World = world;
            pool.install(|| {
                output.par_iter_mut().zip(block.par_iter()).for_each(|(slot, &entity)| {
                    *slot = retired_body(view, entity);
                });
            });
        }
        if output.iter().all(Option::is_none) { continue; }
        let tick = world.read_resource::<Tick>().0;
        if world.try_fetch::<RetiredPositions>().is_none() { world.insert(RetiredPositions::default()); }
        let mut rows = world.write_resource::<RetiredPositions>();
        for (&entity, slot) in block.iter().zip(output.iter()) {
            if let Some((at, team)) = *slot {
                match team {
                    Some(team) => rows.record_unit(entity, at, tick, team),
                    None => rows.record(entity, at, tick),
                }
            }
        }
    }
}

fn retired_body(world: &World, entity: Entity) -> Option<(omoba_sim::Vec2, Option<i32>)> {
    let at = world.read_storage::<Pos>().get(entity)?.0;
    let units = world.read_storage::<Unit>();
    let combat = units.get(entity).is_some_and(|u| !matches!(u.unit_type, UnitType::TrainingDummy))
        && world.read_storage::<IsBuilding>().get(entity).is_none();
    let team = combat.then(|| world.read_storage::<Faction>().get(entity).map(|f| f.team_id)).flatten();
    Some((at, team))
}


/// Keep where `entity` stood before it is deleted (E526): scripts' `get_pos` of the gone unit
/// reads it, and a combat unit keeps its team for dead selectors (E532).
pub(crate) fn retire_position(world: &mut World, entity: Entity) {
    let _lap = crate::runtime::span_probe::tally("de.retire");
    use super::scripting::parallel_world_adapter::RetiredPositions;
    let Some((at, team)) = retired_body(world, entity) else { return };
    let tick = world.read_resource::<Tick>().0;
    if world.try_fetch::<RetiredPositions>().is_none() { world.insert(RetiredPositions::default()); }
    let mut rows = world.write_resource::<RetiredPositions>();
    match team { Some(team) => rows.record_unit(entity, at, tick, team), None => rows.record(entity, at, tick) }
}

fn handle_death(
    world: &mut World,
    next_outcomes: &mut Vec<Outcome>,
    events: &mut impl RuntimeEventSink,
    entity: Entity,
) -> Result<(), failure::Error> {
    let is_lane_match = world.try_fetch::<crate::runtime::MobaMatch>().is_some();
    world.write_resource::<BuffStore>().cancel_damage_zones(entity);
    // v3 remove_on owner_death, and taunts this unit imposed (dispel::remove_owned_by).
    super::dispel::remove_owned_by(world, entity);
    crate::runtime::record_moba_death(world, entity);
    super::ward_world::retire_if_placed_ward(world, entity);
    let is_enemy_base = {
        let bases = world.read_storage::<IsBase>();
        let factions = world.read_storage::<Faction>();
        bases.get(entity).is_some()
            && factions
                .get(entity)
                .map(|faction| faction.faction_id == FactionType::Enemy)
                .unwrap_or(false)
    };

    distribute_bounty(world, entity);

    // 戰績記錄：Outcome::Death 只會在小兵 hp<=0（玩家擊殺）時產生（見
    // creep_tick.rs）；小兵「漏過終點」走的是完全不同的 Outcome::CreepLeaked
    // 路徑，不會進到這裡，因此這裡判定「是小兵」即可視為玩家擊殺，不會誤計漏怪。
    let is_creep_kill = world.read_storage::<Creep>().get(entity).is_some();
    if is_creep_kill {
        world.write_resource::<crate::comp::MatchKillCounter>().0 += 1;
    }

    {
        let mut creeps = world.write_storage::<Creep>();
        let mut towers = world.write_storage::<Tower>();
        if let Some(creep) = creeps.get_mut(entity) {
            if let Some(blocking_tower) = creep.block_tower {
                if let Some(tower) = towers.get_mut(blocking_tower) {
                    tower.block_creeps.retain(|&x| x != entity);
                }
            }
        } else if let Some(tower) = towers.get_mut(entity) {
            let blocked = tower.block_creeps.clone();
            for creep_entity in blocked {
                if let Some(creep) = creeps.get_mut(creep_entity) {
                    creep.block_tower = None;
                    next_outcomes.push(Outcome::CreepWalk {
                        target: creep_entity,
                    });
                }
            }
        }
    }

    if is_enemy_base && !is_lane_match {
        log::info!("enemy base entity {:?} destroyed", entity);
        events.emit(game_end_event(
            "player",
            json!({ "winner": "player", "base_entity_id": entity.id() }),
        ));
    }
    Ok(())
}

fn distribute_bounty(world: &mut World, dead: Entity) {
    // Opt-in lane rules own all rewards, including duplicate death gating.
    // Legacy (non-lane) MOBA and TD retain their original settlement paths.
    if world.try_fetch::<crate::runtime::MobaMatch>().is_some()
        || world.read_resource::<crate::comp::GameMode>().is_td() {
        return;
    }
    let bounty = match world.read_storage::<Bounty>().get(dead).copied() {
        Some(bounty) => bounty,
        None => return,
    };
    let dead_pos = match world.read_storage::<Pos>().get(dead).map(|pos| pos.0) {
        Some(pos) => pos,
        None => return,
    };
    let dead_faction = world.read_storage::<Faction>().get(dead).cloned();

    let hero_entity = {
        let entities = world.entities();
        let heroes = world.read_storage::<Hero>();
        let factions = world.read_storage::<Faction>();
        let positions = world.read_storage::<Pos>();
        let mut best = None;
        for (entity, _hero, faction, pos) in (&entities, &heroes, &factions, &positions).join() {
            if faction.faction_id != FactionType::Player {
                continue;
            }
            if let Some(ref dead_faction) = dead_faction {
                if !faction.is_hostile_to(dead_faction) {
                    continue;
                }
            }
            let (px, py) = pos.xy_f32();
            let dx = px - dead_pos.x.to_f32_for_render();
            let dy = py - dead_pos.y.to_f32_for_render();
            let d2 = dx * dx + dy * dy;
            if d2 > 1200.0 * 1200.0 {
                continue;
            }
            if best.map(|(_, d)| d2 < d).unwrap_or(true) {
                best = Some((entity, d2));
            }
        }
        match best {
            Some((entity, _)) => entity,
            None => return,
        }
    };

    if let Some(gold) = world.write_storage::<Gold>().get_mut(hero_entity) {
        gold.0 += bounty.gold;
    }
    let leveled_up = {
        let mut heroes = world.write_storage::<Hero>();
        if let Some(hero) = heroes.get_mut(hero_entity) {
            let before = hero.level;
            let _ = hero.add_experience(bounty.exp);
            hero.level != before
        } else {
            false
        }
    };
    if leveled_up {
        log::info!("hero entity {:?} leveled up", hero_entity);
    }
}

fn credit_td_bounty_for_source(
    world: &mut World,
    source: Entity,
    target: Entity,
) -> Result<bool, failure::Error> {
    if !world.read_resource::<crate::comp::GameMode>().is_td() {
        return Ok(false);
    }
    let player_id = world
        .read_storage::<PlayerOwner>()
        .get(source)
        .map(|owner| owner.player_id);
    let bounty = world.read_storage::<Bounty>().get(target).copied();
    let (Some(player_id), Some(bounty)) = (player_id, bounty) else {
        return Ok(false);
    };
    if bounty.gold <= 0 {
        return Ok(false);
    }
    credit_player_economy(world, "TDCreepBounty", player_id, bounty.gold)?;
    Ok(true)
}

fn remember_projectile_origin(world: &mut World, projectile: Entity, source: Entity) {
    let Some(origin) = super::moba_match::capture_projectile_origin(world, source) else { return; };
    if world.try_fetch::<ProjectileOrigins>().is_none() {
        world.insert(ProjectileOrigins::default());
    }
    world.write_resource::<ProjectileOrigins>().0.insert(projectile, origin);
}

fn prune_projectile_origins(world: &World) {
    let Some(mut origins) = world.try_fetch_mut::<ProjectileOrigins>() else { return; };
    let entities = world.entities();
    let projectiles = world.read_storage::<Projectile>();
    origins.0.retain(|entity, _| entities.is_alive(*entity) && projectiles.get(*entity).is_some());
    drop(origins);
    if let Some(mut orbs) = world.try_fetch_mut::<super::attack_orb::OrbAttacks>() {
        orbs.0.retain(|entity, _| entities.is_alive(*entity) && projectiles.get(*entity).is_some());
    }
    if let Some(mut starts) = world.try_fetch_mut::<super::attack_orb::OrbStarts>() {
        starts.0.retain(|entity, _| entities.is_alive(*entity));
    }
    super::rules::attack::retain_alive(world);
}

fn handle_projectile(
    world: &mut World,
    pos: omoba_sim::Vec2,
    source: Option<Entity>,
    target: Option<Entity>,
) -> Result<Option<Outcome>, failure::Error> {
    use omoba_sim::Vec2 as SimVec2;

    let source_entity = source.ok_or_else(|| failure::err_msg("Missing source entity"))?;
    let target_entity = target.ok_or_else(|| failure::err_msg("Missing target entity"))?;
    let master_seed = world.read_resource::<MasterSeed>().0;
    let tick = world.read_resource::<Tick>().0 as u32;
    // Rolls are keyed by the disclosed identity (a hero's player), rules::chance::roll_key.
    let roll_key = super::rules::chance::roll_key_of(world, source_entity);
    let mut launch_stun = None;
    // The attack's record (rules::attack): its critical was rolled when the windup started.
    let attack_seq = world.read_storage::<TAttack>().get(source_entity).map(|attack| attack.attack_seq);
    let windup_critical = attack_seq.and_then(|seq| super::rules::attack::launch_critical(world, source_entity, seq));
    // modify_attack cannot_miss in its windup (E488): no miss now, no evasion when it arrives.
    let sure = attack_seq.is_some_and(|seq| super::rules::attack::launch_cannot_miss(world, source_entity, seq));
    let launch_physical;

    let (msd, target_pos, atk_phys, stun_duration_roll, visual_count, missed, critical) = {
        let positions = world.read_storage::<Pos>();
        let attacks = world.read_storage::<TAttack>();
        let buff_store = world.read_resource::<BuffStore>();
        let buildings = world.read_storage::<IsBuilding>();

        let _source_pos = positions
            .get(source_entity)
            .ok_or_else(|| failure::err_msg("Source position not found"))?;
        let target_pos = positions
            .get(target_entity)
            .ok_or_else(|| failure::err_msg("Target position not found"))?;
        let attack = attacks
            .get(source_entity)
            .ok_or_else(|| failure::err_msg("Source attack properties not found"))?;
        let is_building = buildings.get(source_entity).is_some();
        let stats =
            crate::runtime::ability_runtime::UnitStats::from_refs(&*buff_store, is_building);
        let mut final_atk = stats.normal_attack_physical(attack.atk_physic.v, source_entity);

        let accuracy_bonus = buff_store.sum_add(source_entity, StatKey::AccuracyBonus);
        let accuracy = (Fixed64::ONE + accuracy_bonus).clamp(Fixed64::ZERO, Fixed64::ONE);
        let mut missed=!sure&&super::attack_accuracy::source_misses(master_seed,tick,roll_key,stats.miss_chance(source_entity));
        if !sure && accuracy < Fixed64::ONE {
            let roll = Fixed64::from_raw(
                (crate::runtime::tick_random_u64(
                    master_seed,
                    u64::from(tick),
                    (roll_key << 16) | u64::from(OP_PROJECTILE_ACCURACY),
                ) % omoba_sim::fixed::SCALE as u64) as i64,
            );
            if roll >= accuracy {
                missed = true;
            }
        }
        let mut critical=false;
        launch_physical=final_atk;
        if missed {final_atk=Fixed64::ZERO;} else {
            match windup_critical {
                // Rolled when the windup started (原作 OnAttackStart).
                Some(decided) => {
                    critical=decided.is_some();
                    if let Some(multiplier)=decided {final_atk=final_atk*multiplier;}
                }
                // No windup record (the attack started elsewhere): roll at the launch as before.
                // Projectile attacks historically have no implicit base critical rate.
                // Shared buffs opt in; commit the amount once, before visual copies.
                None => {
                    let sources=super::rules::attack::critical_sources(&buff_store,source_entity,Fixed64::ZERO,Fixed64::from_i32(2));
                    if let Some(multiplier)=super::rules::attack::roll_critical(&sources,master_seed,tick,roll_key,source_entity,None) {
                        critical=true;
                        final_atk=final_atk*multiplier;
                    }
                }
            }
        }

        let attack_stun = super::attack_stun::select(&buff_store, source_entity);
        let (stun_chance, stun_duration) = (attack_stun.chance, attack_stun.duration);
        let stun_duration_roll = if attack_stun.applies(missed, buildings.get(target_entity).is_some()) {
            let roll = crate::runtime::tick_random_u64(
                master_seed,
                u64::from(tick),
                (roll_key << 16) | u64::from(OP_PROJECTILE_STUN_ROLL),
            ) % omoba_sim::fixed::SCALE as u64;
            if roll as f32 / (omoba_sim::fixed::SCALE as f32) < stun_chance {
                Fixed64::from_raw((stun_duration * omoba_sim::fixed::SCALE as f32) as i64)
            } else {
                Fixed64::ZERO
            }
        } else {
            Fixed64::ZERO
        };
        // Launch-time option: applied now to the target (hit or miss), never by the projectile.
        let stun_duration_roll = if attack_stun.on_launch && stun_duration_roll > Fixed64::ZERO {
            launch_stun = Some(Outcome::AddBuff {
                target: target_entity,
                buff_id: omb_script_abi::buff_ids::BuffId::Stun.as_str().to_string(),
                duration: stun_duration_roll,
                payload: if attack_stun.pierces_magic_immunity {super::magic_immunity::pierce_payload().into()} else {serde_json::Value::Null.into()},
            });
            Fixed64::ZERO
        } else {
            stun_duration_roll
        };

        let visual_count = buff_store
            .sum_add(source_entity, StatKey::MultiShotVisual)
            .to_f32_for_render();
        let visual_count = if visual_count >= 2.0 {
            visual_count.round().max(1.0) as u32
        } else {
            1
        };

        (
            attack.bullet_speed,
            target_pos.0,
            final_atk,
            stun_duration_roll,
            visual_count,
            missed,critical,
        )
    };

    // A forced melee attack (v3.1 melee_attack, rules::attack::is_ranged) lands on the target:
    // one shot launched at the target's position, judged on the next projectile step.
    let (pos, visual_count) = if super::rules::attack::is_ranged(&world.read_resource::<BuffStore>(), source_entity, true) {
        (pos, visual_count)
    } else { (target_pos, 1) };
    // All launch prerequisites were resolved above. Consume once, including misses,
    // before creating the one real projectile and any zero-damage visual copies.
    let attack_log = super::battle_log::on(world).then(|| super::battle_log::attack_steps(world, source_entity, critical.then(|| windup_critical.flatten()
        .unwrap_or(atk_phys / launch_physical.max(Fixed64::from_raw(1)))), atk_phys));
    world.write_resource::<BuffStore>().consume_next_attack_bonus(source_entity);
    if let Some(seq) = attack_seq {
        super::rules::attack::launch(world, source_entity, seq, target_entity, launch_physical, critical, missed);
    }
    if let Some(steps) = attack_log {
        super::battle_log::launched(world, source_entity, target_entity, atk_phys, steps);
    }
    let initial_dist = (target_pos - pos).length();
    let flight_time_s = if msd.to_f32_for_render() > 0.0 {
        (initial_dist.to_f32_for_render() / msd.to_f32_for_render()).max(0.01)
    } else {
        0.01
    };
    let safety_time_left =
        Fixed64::from_raw(((flight_time_s * 3.0 + 3.0) * omoba_sim::fixed::SCALE as f32) as i64);

    let delta = target_pos - pos;
    let dir = if delta.length_squared() > Fixed64::from_raw(1) {
        delta.normalized()
    } else {
        SimVec2::new(Fixed64::ONE, Fixed64::ZERO)
    };
    let perp = SimVec2::new(-dir.y, dir.x);
    let lateral_step = Fixed64::from_i32(24);

    for i in 0..visual_count {
        let is_real = i == 0;
        let target_this = if is_real { target } else { None };
        let lateral = if visual_count > 1 {
            let half_raw = (visual_count as i64 - 1) * 512;
            let i_scaled = i as i64 * omoba_sim::fixed::SCALE;
            Fixed64::from_raw(i_scaled - half_raw) * lateral_step
        } else {
            Fixed64::ZERO
        };
        let start_pos = pos + perp * lateral;
        let projectile = world
            .create_entity()
            .with(Pos(start_pos))
            .with(Projectile {
                damage_stage: crate::runtime::comp::DamageStage::Raw,
                time_left: safety_time_left,
                owner: source_entity,
                tpos: target_pos,
                target: target_this,
                radius: Fixed64::ZERO,
                msd,
                damage_phys: if is_real { atk_phys } else { Fixed64::ZERO },
                damage_magi: Fixed64::ZERO,
                damage_real: Fixed64::ZERO,
                damage_profile: AbiDamageProfile::NORMAL.bits(),
                slow_factor: Fixed64::ZERO,
                slow_duration: Fixed64::ZERO,
                hit_radius: Fixed64::ZERO,
                stun_duration: if is_real {
                    stun_duration_roll
                } else {
                    Fixed64::ZERO
                },
                kind_id: 0,
                generation: 0,
            })
            .build();
    remember_projectile_origin(world, projectile, source_entity);
    if is_real {
        let leech=crate::runtime::UnitStats::from_refs(&world.read_resource::<BuffStore>(),false).lifesteal(source_entity);
        if let Some(origin)=world.write_resource::<ProjectileOrigins>().0.get_mut(&projectile) {
            origin.normal_attack=atk_phys>Fixed64::ZERO;origin.attack_missed=missed;origin.attack_critical=critical&&!missed&&origin.normal_attack;
            origin.attack_lifesteal=if origin.normal_attack&&!missed {leech}else{Fixed64::ZERO};
        }
        // G-2 toggle orb: a committed ordinary attack pays at its start (or at
        // launch without a recorded start), even a missed one; only a later
        // non-evaded hit applies the orb.
        if atk_phys>Fixed64::ZERO {super::attack_orb::on_launch(world,source_entity,target_entity,projectile);}
        if sure {super::perform_attack::mark_cannot_miss(world,projectile);}
        // Hero attack launch hook (source datadriven OnAttack): the hero
        // UnitScript `on_attack_start` runs with the attack target.
        if world.has_value::<specs::storage::MaskedStorage<Hero>>() && world.read_storage::<Hero>().get(source_entity).is_some() {
            if let Some(mut queue)=world.try_fetch_mut::<ScriptEventQueue>() {
                queue.push(ScriptEvent::AttackStart {attacker:source_entity,target:Some(target_entity)});
            }
        }
    }
    }
    Ok(launch_stun)
}

fn handle_summoned_spawn(world:&mut World,entity:Entity,pos:omoba_sim::Vec2,unit_id:&str,
    owner:Entity,faction:Faction,player_owner:Option<u32>,duration:Fixed64) -> Result<bool,failure::Error> {
    // A duplicate result must neither overwrite nor retire a committed body.
    if world.read_storage::<Unit>().get(entity).is_some()
        || world.read_storage::<Pos>().get(entity).is_some()
        || world.read_storage::<CProperty>().get(entity).is_some() {return Ok(false);}
    let stats=omoba_template_ids::summon_by_name(unit_id).and_then(omoba_template_ids::active_summon_stats);
    let valid_owner=world.entities().is_alive(owner)
        && world.read_storage::<CProperty>().get(owner).is_some_and(|p|p.hp>Fixed64::ZERO)
        && world.read_storage::<Faction>().get(owner).is_some_and(|f|
            f.team_id==faction.team_id && f.faction_id==faction.faction_id)
        && world.read_storage::<PlayerOwner>().get(owner).map(|p|p.player_id)==player_owner;
    let Some(stats)=stats.filter(|stats|valid_owner && world.entities().is_alive(entity) && super::dummy_unit::body_valid(stats)
        && duration>=Fixed64::ZERO && duration<=Fixed64::from_i32(3600)) else {
        let _=world.entities().delete(entity);return Ok(false);
    };
    let occupied={
        let entities=world.entities();let positions=world.read_storage::<Pos>();
        let radii=world.read_storage::<CollisionRadius>();let factions=world.read_storage::<Faction>();
        (&entities,&positions,&radii,&factions).join().filter(|(_,_,_,f)|f.team_id==faction.team_id)
            .map(|(_,p,r,_)|(p.0,r.0)).collect::<Vec<_>>()
    };
    // A pathing blocker (原作 B22W's rocks, GridNav obstructions) stands where it is raised, beside
    // its siblings and over units (unit_blockers: none is pushed out); terrain still holds (E599).
    let occupied=if stats.blocks_pathing {Vec::new()} else {occupied};
    // ... and never walks, so its owner need not reach it (E620).
    let anchor=if stats.blocks_pathing {None} else {world.read_storage::<Pos>().get(owner).map(|p|p.0)};
    let Some(pos)=super::summon_navigation::placement(pos,anchor,stats.collision_radius,
        &world.read_resource::<BlockedRegions>(),&occupied) else {
        log::warn!("summon placement retired reservation {:?}: no legal public-terrain position",entity);
        let _=world.entities().delete(entity);return Ok(false);
    };
    commit_summoned_spawn(world,entity,pos,unit_id,owner,faction,player_owner,duration,stats)?;
    super::summon_navigation::fan_out(world,entity,owner);
    Ok(true)
}

pub(crate) fn commit_summoned_spawn(world:&mut World,entity:Entity,pos:omoba_sim::Vec2,unit_id:&str,
    owner:Entity,faction:Faction,player_owner:Option<u32>,duration:Fixed64,
    stats:&omoba_template_ids::SummonStats) -> Result<(),failure::Error> {
    let id=omoba_template_ids::summon_by_name(unit_id).expect("validated summon");
    // a courier (v3 tag courier, E courier-spec §1) is UnitType::Courier: has_tag(courier) holds
    let kind=if stats.courier {UnitType::Courier} else {UnitType::Summon};
    let mut unit=Unit::new(unit_id.into(),omoba_template_ids::active_summon_display(id).into(),kind);
    unit.max_hp=(stats.hp.raw()/1024) as i32;unit.current_hp=unit.max_hp;
    unit.base_damage=(stats.damage.raw()/1024) as i32;unit.base_armor=stats.armor;
    unit.magic_resistance=stats.magic_resistance;unit.attack_range=stats.attack_range;
    unit.move_speed=stats.move_speed;unit.attack_speed=super::dummy_unit::attack_speed(stats);
    unit.spawn_position=(pos.x.to_f32_for_render(),pos.y.to_f32_for_render());
    unit.exp_reward=0;unit.gold_reward=0;unit.bounty_type=BountyType::None;
    let facing=world.read_storage::<Facing>().get(owner).copied().unwrap_or(Facing(omoba_sim::Angle::ZERO));
    // G-3: owner-level attack scaling is sampled once, at the committed spawn.
    let owner_level=world.read_storage::<Hero>().get(owner).map_or(1,|hero|hero.level.max(1));
    let damage=stats.damage+stats.damage_per_owner_level*Fixed64::from_i32(owner_level-1);
    unit.base_damage=(damage.raw()/1024) as i32;

    // A dummy (dummy_unit.rs) without life: one raw point keeps it a living holder.
    let breakable=stats.dummy && stats.hp>Fixed64::ZERO;
    let life=if stats.dummy && !breakable {Fixed64::from_raw(1)} else {stats.hp};
    // Split by component storage. Both writers finish before observers, buffs or events.
    let mut units = world.write_storage::<Unit>();
    let mut positions = world.write_storage::<Pos>();
    let mut factions = world.write_storage::<Faction>();
    let mut properties = world.write_storage::<CProperty>();
    let body = || -> Result<(), failure::Error> {
        units.insert(entity, unit)?;
        positions.insert(entity, Pos(pos))?;
        Ok(())
    };
    let attributes = || -> Result<(), failure::Error> {
        factions.insert(entity, faction)?;
        properties.insert(entity, CProperty {hp:life,mhp:life,msd:stats.move_speed,
            def_physic:stats.armor,def_magic:stats.magic_resistance})?;
        Ok(())
    };
    if let Some(pool) = world.try_fetch::<crate::runtime::OwnedEcsPool>() {
        let (a, b) = pool.0.join(body, attributes);
        a?;
        b?;
    } else {
        body()?;
        attributes()?;
    }
    drop((units, positions, factions, properties));

    if !stats.dummy {
        world.write_storage::<TAttack>().insert(entity,TAttack::new(damage,stats.attack_interval,stats.attack_range,stats.projectile_speed))?;
    }
    world.write_storage::<Facing>().insert(entity,facing)?;
    world.write_storage::<FacingBroadcast>().insert(entity,FacingBroadcast(None))?;
    // The template's MovementTurnRate (π/2 rad/s without one, the engine default).
    world.write_storage::<TurnSpeed>().insert(entity,TurnSpeed(stats.turn_speed))?;
    world.write_storage::<CollisionRadius>().insert(entity,CollisionRadius(stats.collision_radius))?;
    if stats.vision_radius>Fixed64::ZERO {
        world.write_storage::<VisionSource>().insert(entity,VisionSource {
            team:world.read_storage::<Faction>().get(entity).expect("summon faction").team_id.max(0) as u32,
            radius:stats.vision_radius,detection_level:0})?;
    }
    // Its owner's team always knows its own summon, an invisible one too (A36's mine, a ward): the
    // geometry of the team's sight, which detects no stealth, decides only for the other team (E623).
    if world.has_value::<specs::storage::MaskedStorage<ReplicationScope>>() {
        let team=world.read_storage::<Faction>().get(entity).expect("summon faction").team_id;
        if let Ok(team)=u32::try_from(team) {
            world.write_storage::<ReplicationScope>().insert(entity,ReplicationScope {kind:ReplicationScopeKind::OwnerTeam,owner_team:Some(team)})?;
        }
    }
    world.write_storage::<ScriptUnitTag>().insert(entity,ScriptUnitTag {unit_id:unit_id.into()})?;
    // A building template (E428); replicas derive it from the same tag (filtered_specs).
    if stats.building {world.write_storage::<crate::runtime::IsBuilding>().insert(entity,crate::runtime::IsBuilding)?;}
    let mut summoned=SummonedUnit::new_fixed(owner,(duration>Fixed64::ZERO).then_some(duration));
    summoned.navigation.follow_start_distance=stats.follow_start_distance;
    summoned.navigation.follow_stop_distance=stats.follow_stop_distance;
    summoned.immobile=stats.immobile;
    summoned.no_attack=stats.no_attack;
    summoned.ward=stats.ward;
    summoned.expire_with_owner=stats.owner_death==omoba_template_ids::SummonOwnerDeath::Expire;
    summoned.spawn_tick=world.read_resource::<Tick>().0;
    summoned.bounty=(stats.bounty_gold,stats.bounty_xp);
    world.write_storage::<SummonedUnit>().insert(entity,summoned)?;
    if stats.invulnerable || (stats.dummy && !breakable) {
        if let Some(mut state)=world.try_fetch_mut::<crate::runtime::MobaMatch>() {state.add_invulnerable_summon(&world.entities(),entity);}
    }
    // magic immune for its whole life (a courier's passive, 原作 for_magic_immune)
    if stats.magic_immune {
        world.write_resource::<crate::runtime::BuffStore>().add(entity,super::magic_immunity::BUFF,
            super::ability_runtime::buff_store::PERMANENT_BUFF_DURATION,serde_json::Value::Null);
    }
    if stats.dummy {super::dummy_unit::hold_states(&mut world.write_resource::<crate::runtime::BuffStore>(),entity,duration,breakable);}
    // A chase template (E406): the host flies it (summon_chase), never the follow rules or orders.
    if stats.chase.is_some() {
        if !world.has_value::<specs::storage::MaskedStorage<super::summon_chase::ChaseState>>() {
            world.register::<super::summon_chase::ChaseState>();
        }
        let spawn=world.read_storage::<Pos>().get(entity).map(|p|p.0).unwrap_or(pos);
        world.write_storage::<super::summon_chase::ChaseState>().insert(entity,super::summon_chase::ChaseState::new(spawn))?;
        if let Some(summon)=world.write_storage::<SummonedUnit>().get_mut(entity) {summon.immobile=true;}
    }
    // A flying template flies for its whole life (E397).
    if stats.flying {
        let life=if duration>Fixed64::ZERO {duration} else {super::ability_runtime::buff_store::PERMANENT_BUFF_DURATION};
        world.write_resource::<crate::runtime::BuffStore>().add(entity,super::rules::vocab::state::FLYING,life,serde_json::Value::Null);
    }
    if let Some(mana)=super::unit_mana::UnitMana::of_template(stats.mana,stats.mana_regen) {
        world.write_storage::<super::unit_mana::UnitMana>().insert(entity,mana)?;
    }
    super::dummy_unit::hold_base_stats(&mut world.write_resource::<crate::runtime::BuffStore>(),entity,stats);
    if let Some(player_id)=player_owner {world.write_storage::<PlayerOwner>().insert(entity,PlayerOwner::new(player_id))?;}
    world.write_resource::<ScriptEventQueue>().push(ScriptEvent::Spawn {e:entity});
    if w16_async(world) {
        let at = world.read_resource::<Tick>().0;
        eprintln!("W16D|spawn|{at}|{}:{}|{}:{}|{unit_id}|{player_owner:?}|{}",
            owner.id(),owner.gen().id(),entity.id(),entity.gen().id(),duration.raw());
    }
    Ok(())
}

pub(crate) fn w16_async(world: &World) -> bool {
    static FLAG: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *FLAG.get_or_init(|| std::env::var_os("OM_W16_JOURNAL").as_deref() == Some(std::ffi::OsStr::new("1")))
        && world.has_value::<crate::runtime::MobaMatch>()
        && !world.has_value::<crate::runtime::filtered_specs::DisclosedAuthorityCombatTargets>()
}

pub(crate) fn w16_proposals(world: &World, caster: Entity, skill: &str, key: Option<&str>, rows: &[Outcome]) {
    if !w16_async(world) { return; }
    let at = world.read_resource::<Tick>().0;
    let key = key.unwrap_or("direct");
    for (i,row) in rows.iter().enumerate() {
        match row {
            Outcome::RawDamage {source,target,phys,magi,real,damage_profile,origin:None,..} =>
                eprintln!("W16D|propose_hp|{at}|{}:{}|{skill}|{key}|{i}|{}:{}|{}:{}|{}|{}|{}|{damage_profile}",
                    caster.id(),caster.gen().id(),source.id(),source.gen().id(),target.id(),target.gen().id(),phys.raw(),magi.raw(),real.raw()),
            Outcome::SpawnSummoned {owner,entity,unit_id,..} =>
                eprintln!("W16D|propose_spawn|{at}|{}:{}|{skill}|{key}|{i}|{}:{}|{}:{}|{unit_id}",
                    caster.id(),caster.gen().id(),owner.id(),owner.gen().id(),entity.id(),entity.gen().id()),
            _ => {}
        }
    }
}

fn handle_creep_spawn(world: &mut World, cd: CreepData) -> Result<(), failure::Error> {
    let creep_name = cd.creep.name.clone();
    let bounty = creep_bounty_from_template(&creep_name);
    let faction = match cd.faction_name.as_str() {
        "Player" | "player" => Faction::new(FactionType::Player, 0),
        _ => Faction::new(FactionType::Enemy, 1),
    };
    let turn_speed_rad_f = cd.turn_speed_deg.to_f32_for_render().to_radians();
    let unit_id = format!("creep_{}", creep_name);
    let entity = world
        .create_entity()
        .with(Pos(cd.pos))
        .with(cd.creep)
        .with(cd.cdata)
        .with(faction)
        .with(bounty)
        .with(Facing(omoba_sim::Angle::ZERO))
        .with(FacingBroadcast(None))
        .with(TurnSpeed(Fixed64::from_raw(
            (turn_speed_rad_f * 1024.0) as i64,
        )))
        .with(ScriptUnitTag { unit_id })
        .build();
    world
        .write_resource::<ScriptEventQueue>()
        .push(ScriptEvent::Spawn { e: entity });
    world.write_resource::<BuffStore>().add(
        entity,
        "creep_min_speed_floor",
        Fixed64::from_raw(i64::MAX),
        json!({ "movespeed_absolute_min": 10.0 }),
    );
    Ok(())
}

fn creep_bounty_from_template(creep_name: &str) -> Bounty {
    if creep_name.starts_with("ally_") || creep_name.starts_with("td_btd_") {
        return Bounty { gold: 0, exp: 0 };
    }
    if let Some(stats) = omoba_template_ids::creep_by_name(creep_name)
        .and_then(omoba_template_ids::active_creep_stats)
    {
        return Bounty {
            gold: stats.gold_reward,
            exp: stats.exp_reward,
        };
    }
    match creep_name {
        "melee_minion" => Bounty { gold: 18, exp: 55 },
        "ranged_minion" => Bounty { gold: 15, exp: 45 },
        "siege_minion" => Bounty { gold: 40, exp: 110 },
        _ => Bounty { gold: 10, exp: 25 },
    }
}

fn handle_script_set_pos(world: &mut World, entity: Entity, pos: omoba_sim::Vec2) {
    // A team's replica predicts its own heroes' scripts with what it sees: a pull or knockback of
    // another team's unit there may not be the authority's (A13 勾鎖鐮 hooks the first enemy in
    // reach, and the authority's may be one this team cannot see). The authority's movement facts
    // place every unit it moved; a unit it did not move gets none, so the replica leaves other
    // teams' units to those facts (E626).
    if let Some(team) = world.try_fetch::<crate::runtime::summoner_transport::DisclosedSummonerAuthority>().map(|team| team.0) {
        let own = world.has_value::<specs::storage::MaskedStorage<Faction>>()
            && world.read_storage::<Faction>().get(entity).is_some_and(|faction| u32::try_from(faction.team_id).ok() == Some(team));
        if !own { return; }
    }
    // A hero never stands inside terrain (E598, 原作 a teleported hero is put clear by the engine):
    // a point it cannot stand at clears to the nearest one around it, else it stays.
    // A world without heroes (tests, TD) moves its units as told.
    let hero = world.has_value::<specs::storage::MaskedStorage<Hero>>() && world.read_storage::<Hero>().get(entity).is_some();
    let pos = if hero {
        let radius = if world.has_value::<specs::storage::MaskedStorage<CollisionRadius>>() {
            world.read_storage::<CollisionRadius>().get(entity).map_or(Fixed64::ZERO, |r| r.0.max(Fixed64::ZERO))
        } else { Fixed64::ZERO };
        match world.try_fetch::<crate::comp::BlockedRegions>() {
            Some(regions) => match super::blink_landing::clear_space(&regions, pos, radius) {
                Some(pos) => pos,
                None => return,
            },
            None => pos,
        }
    } else { pos };
    if let Some(pos_comp) = world.write_storage::<Pos>().get_mut(entity) {
        pos_comp.0 = pos;
    }
}

fn handle_script_set_facing(world: &mut World, entity: Entity, facing: omoba_sim::Angle) {
    if let Some(facing_comp) = world.write_storage::<Facing>().get_mut(entity) {
        facing_comp.0 = facing;
    }
}

fn handle_script_set_asd_count(world: &mut World, entity: Entity, asd_count: Fixed64) {
    if let Some(attack) = world.write_storage::<TAttack>().get_mut(entity) {
        attack.asd_count = asd_count;
    }
}

fn handle_script_set_tower_atk(world: &mut World, entity: Entity, value: Fixed64) {
    if let Some(attack) = world.write_storage::<TAttack>().get_mut(entity) {
        attack.atk_physic.bv = value;
        attack.atk_physic.v = value;
    }
}

fn handle_script_set_tower_range(world: &mut World, entity: Entity, value: Fixed64) {
    if let Some(attack) = world.write_storage::<TAttack>().get_mut(entity) {
        attack.range.bv = value;
        attack.range.v = value;
    }
}

fn handle_script_set_asd_interval(world: &mut World, entity: Entity, value: Fixed64) {
    if let Some(attack) = world.write_storage::<TAttack>().get_mut(entity) {
        attack.asd.bv = value;
        attack.asd.v = value;
    }
}

fn handle_script_direct_damage(world: &mut World, target: Entity, amount: Fixed64) {
    apply_checked_direct_damage(world, None, target, amount);
}

/// Says which item the next packet comes from, for the name beside its number.
fn tag_item(world: &World, item_id: &str) {
    if !super::damage_types::tells(world) { return; }
    world.write_resource::<Vec<Outcome>>().push(Outcome::ScriptDamageTag { ability: item_id.to_owned(), path: String::new() });
}

/// An item hit's profile: SPELL when the source damage had an inflictor (E188).
fn item_damage_profile(hit: &ItemHit) -> u32 {
    let profile = if hit.spell { AbiDamageProfile::NORMAL.union(AbiDamageProfile::SPELL) } else { AbiDamageProfile::NORMAL };
    profile.bits()
}

fn item_damage_kind(active: &ActiveEffect) -> Option<omb_script_abi::types::DamageKind> {
    use omoba_content_model::moba_items::ItemDamageType;
    match active {
        ActiveEffect::UnitHex { damage_type, .. } | ActiveEffect::PointNova { damage_type, .. } => Some(match damage_type {
            ItemDamageType::Physical => omb_script_abi::types::DamageKind::Physical,
            ItemDamageType::Magical => omb_script_abi::types::DamageKind::Magical,
            ItemDamageType::Pure => omb_script_abi::types::DamageKind::Pure }),
        _ => None,
    }
}

fn apply_checked_direct_damage(world: &mut World, source: Option<Entity>, target: Entity, amount: Fixed64) {
    if !crate::runtime::native::moba_match::moba_damage_from_allowed(world,source,target) { return; }
    // Same authority-settlement boundary as regular Damage. A disclosed MOBA
    // actor must not locally redo Lua damage (including immune returners).
    if world.try_fetch::<crate::runtime::filtered_specs::DisclosedAuthorityCombatTargets>()
        .is_some_and(|targets| targets.0.contains(&target)) { return; }
    let before = world.read_storage::<CProperty>().get(target).map(|p| p.hp);
    let took_damage = amount > Fixed64::ZERO && before.is_some_and(|hp| hp > Fixed64::ZERO);
    if took_damage {
        crate::runtime::native::moba_match::interrupt_moba_recall(world, target);
    }
    let whole = amount;
    let amount = if took_damage {
        world.write_resource::<BuffStore>().absorb_damage_with_shield(target, amount)
    } else { amount };
    let applied = {
        let mut properties = world.write_storage::<CProperty>();
        if let Some(prop) = properties.get_mut(target) {
            prop.hp = (prop.hp - amount).max(Fixed64::ZERO);
            true
        } else { false }
    };
    if applied {
        if took_damage {
            // A shield may absorb the remainder. Armor and max-health benefits
            // still participated in a settled packet, so undo closes.
            super::shop::note_shop_undo_combat(world, source, target);
        }
        if took_damage && super::battle_log::on(world) {
            let had = before.unwrap_or(Fixed64::ZERO);
            super::battle_log::direct(world, source, target, whole, amount, amount.min(had), amount >= had);
        }
        if took_damage && amount > Fixed64::ZERO {
            // No defense met it: pure, as the numbers colour it.
            super::damage_types::record(world, source, target, [Fixed64::ZERO, Fixed64::ZERO, amount], amount.min(before.unwrap_or(Fixed64::ZERO)));
            super::damage_tally::record(world, source, target, amount.min(before.unwrap_or(Fixed64::ZERO)));
            super::moba_match::record_moba_recap(world, source, target, amount.min(before.unwrap_or(Fixed64::ZERO)), None);
            super::cast_windup::interrupt_for_damage(world,target);
            // OnTakeDamage ends home_aura's speed_up (E187, dummy.lua:763-767).
            crate::runtime::native::moba_match::break_home_speed_up(world, target);
            crate::runtime::native::moba_match::record_moba_hero_damage(world, source, target,
                before.is_some_and(|hp| amount >= hp));
            crate::runtime::native::moba_match::record_moba_jungle_damage(world, source, target,
                before.is_some_and(|hp| amount >= hp));
            crate::runtime::native::moba_match::record_moba_lane_damage(world, source, target,
                before.is_some_and(|hp| amount >= hp));
            crate::runtime::native::moba_match::record_moba_building_damage(world, source, target,
                before.is_some_and(|hp| amount >= hp));
        }
        return;
    }
    if let Some(unit) = world.write_storage::<Unit>().get_mut(target) {
        let amount_i = amount.to_f32_for_render() as i32;
        unit.current_hp = (unit.current_hp - amount_i).max(0);
    }
}

pub(crate) fn handle_script_heal(world: &mut World, target: Entity, amount: Fixed64) {
    crate::runtime::vitals_guard::VitalsGuard::touch(world, target, "script_heal");
    let whole=amount;
    let amount=received_healing(world,target,amount);
    // Same authority-settlement boundary as damage (apply_checked_direct_damage): a team replica
    // may run the script on another tick or with another amount (a bounce's life steal, what is
    // left of a shield), so a disclosed unit's health waits for the authority's vitals. Its
    // statuses still hear the heal.
    let settles = !world.try_fetch::<crate::runtime::filtered_specs::DisclosedAuthorityCombatTargets>()
        .is_some_and(|targets| targets.0.contains(&target));
    let gained = world.write_storage::<CProperty>().get_mut(target).map(|prop| {
        let healed = healed_hp(prop.hp,prop.mhp,amount);
        let gained = healed - prop.hp;
        if settles { prop.hp = healed; }
        gained
    });
    if let Some(gained) = gained {
        super::moba_match::record_moba_heal_total(world, target, gained);
        super::damage_types::record_heal(world, target, gained);
        if super::battle_log::on(world) { super::battle_log::healed(world, target, whole, amount, gained); }
        // v3 on_heal_received: a skill's heal too (E668, FC-106).
        super::status_event::note_heal(world, target, gained);
        return;
    }
    if let Some(unit) = world.write_storage::<Unit>().get_mut(target) {
        unit.current_hp = (healed_hp(Fixed64::from_i32(unit.current_hp),Fixed64::from_i32(unit.max_hp),amount).raw()/1024) as i32;
    }
}

fn handle_script_remove_buff(world: &mut World, target: Entity, buff_id: String) {
    // A status leaves with the shared states it alone held (dispel::CONTROL_SOURCE_PREFIX).
    super::dispel::remove_status(world, target, &buff_id);
    if let Some(mut state) = world.try_fetch_mut::<crate::runtime::MobaMatch>() {
        for slot in &mut state.heroes { super::status_scope::forget(&mut slot.hero_statuses, target, &buff_id); }
    }
}

#[allow(clippy::too_many_arguments)]
fn handle_script_projectile(
    world: &mut World,
    basic_attack: bool,
    source_missed: bool,
    source_critical: bool,
    pos: omoba_sim::Vec2,
    owner: Entity,
    target: Option<Entity>,
    tpos: omoba_sim::Vec2,
    radius: Fixed64,
    msd: Fixed64,
    damage_phys: Fixed64,
    damage_magi: Fixed64,
    damage_real: Fixed64,
    damage_profile: u32,
    slow_factor: Fixed64,
    slow_duration: Fixed64,
    hit_radius: Fixed64,
    stun_duration: Fixed64,
    kind_id: u16,
    generation: u8,
    origin: Option<crate::comp::ProjectileOrigin>,
) {
    let initial_dist = (tpos - pos).length();
    let speed_f = msd.to_f32_for_render();
    let flight_time_s = if speed_f > 0.0 {
        (initial_dist.to_f32_for_render() / speed_f).max(0.01)
    } else {
        0.01
    };
    let safety =
        Fixed64::from_raw(((flight_time_s * 3.0 + 1.5) * omoba_sim::fixed::SCALE as f32) as i64);

    let projectile = world
        .create_entity()
        .with(Pos(pos))
        .with(Projectile {
            damage_stage: crate::runtime::comp::DamageStage::Raw,
            time_left: safety,
            owner,
            target,
            tpos,
            radius,
            msd,
            damage_phys,
            damage_magi,
            damage_real,
            damage_profile,
            slow_factor,
            slow_duration,
            hit_radius,
            stun_duration,
            kind_id,
            generation,
        })
        .build();
    let direct_attack=origin.is_none();
    if let Some(mut origin) = origin {
        origin.normal_attack=false;
        origin.script_attack=false;
        origin.attack_missed=false;
        origin.attack_lifesteal=Fixed64::ZERO;origin.attack_critical=false;
        if world.try_fetch::<ProjectileOrigins>().is_none() {world.insert(ProjectileOrigins::default());}
        world.write_resource::<ProjectileOrigins>().0.insert(projectile,origin);
    } else {remember_projectile_origin(world, projectile, owner);}
    if direct_attack && (basic_attack||source_missed) && target.is_some()
        && radius==Fixed64::ZERO && hit_radius==Fixed64::ZERO && msd>Fixed64::ZERO && generation==0 {
        let leech=crate::runtime::UnitStats::from_refs(&world.read_resource::<BuffStore>(),false).lifesteal(owner);
        if let Some(origin)=world.write_resource::<ProjectileOrigins>().0.get_mut(&projectile) {
            origin.script_attack=basic_attack&&!source_missed;origin.attack_missed=source_missed;origin.attack_critical=origin.script_attack&&source_critical&&damage_phys>Fixed64::ZERO;
            origin.attack_lifesteal=if origin.script_attack {leech}else{Fixed64::ZERO};
        }
    }
}

fn handle_script_tower_fire_fx(world: &mut World, entity: Entity, dir_rad: f32) {
    if world.read_storage::<Tower>().get(entity).is_none() {
        return;
    }
    let spawn_tick = world.read_resource::<Tick>().0 as u32;
    let entity_id = entity.id();
    let mut queue = world.write_resource::<TowerFireFxQueue>();
    if queue
        .pending
        .iter()
        .any(|fx| fx.entity_id == entity_id && fx.spawn_tick == spawn_tick)
    {
        return;
    }
    queue.pending.push(crate::runtime::comp::TowerFireFx {
        entity_id,
        entity_gen: entity.gen().id() as u32,
        spawn_tick,
        dir_rad,
    });
}

fn handle_script_attack_phase_cue(
    world: &mut World,
    entity: Entity,
    target: Option<Entity>,
    target_pos: Option<omoba_sim::Vec2>,
    windup_ms: u32,
    backswing_ms: u32,
    dir_rad: f32,
) {
    if let Some(target)=target {
        crate::runtime::native::moba_match::record_brush_attack_reveal(world,entity,target);
    }
    let current_tick = world.read_resource::<Tick>().0 as u32;
    let mut queue = world.write_resource::<AttackPhaseFxQueue>();
    let attack_seq = queue.next_seq;
    queue.next_seq = queue.next_seq.wrapping_add(1);
    queue.pending.push(AttackPhaseFx {
        entity_id: entity.id(),
        entity_gen: entity.gen().id() as u32,
        spawn_tick: current_tick,
        attack_seq,
        is_critical: false,
        windup_ms,
        impact_at_ms: windup_ms,
        backswing_ms,
        dir_rad,
        target_entity_id: target.map(|target| target.id()),
        target_pos_x: target_pos.map(|pos| pos.x.to_f32_for_render()),
        target_pos_y: target_pos.map(|pos| pos.y.to_f32_for_render()),
    });
}

fn handle_script_start_cooldown(
    world: &mut World,
    entity: Entity,
    ability_id: String,
    duration: Fixed64,
) {
    if let Some(hero) = world.write_storage::<Hero>().get_mut(entity) {
        hero.start_cooldown(&ability_id, duration);
        return;
    }
    // A non-hero's unit ability (E529).
    super::unit_abilities::start_cooldown(&mut world.write_resource::<BuffStore>(), entity, &ability_id, duration);
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn the_windup_cue_reports_the_critical_the_launch_uses() {
        // 使用者 2026-11-24：暴擊在普攻開始時決定。The cue's flag and the launch's critical are the
        // same roll for every attack, and the share of crits is the rolled chance's.
        use specs::Builder;
        let mut w = crate::runtime::StateInitializer::setup_campaign_ecs_world(&crate::runtime::StateInitializer::create_thread_pool());
        w.insert(MasterSeed(0x5eed));
        let attacker = w.create_entity().build();
        let target = w.create_entity().build();
        w.write_resource::<BuffStore>().add(attacker, "half", Fixed64::from_i32(100000),
            serde_json::json!({"preattack_criticalstrike": 512}));
        let mut crits = 0;
        for seq in 1..=400u32 {
            w.write_resource::<Tick>().0 = u64::from(seq) * 7;
            handle_attack_phase_cue(&mut w, attacker, seq, false, Some(target), None, 300, 400, 0.0);
            let cue = w.write_resource::<AttackPhaseFxQueue>().pending.pop().expect("a cue per windup");
            assert_eq!(cue.attack_seq, seq);
            let launch = super::super::rules::attack::launch_critical(&w, attacker, seq).expect("the windup's record");
            assert_eq!(cue.is_critical, launch.is_some(), "seq {seq}: the cue and the launch disagree");
            crits += usize::from(cue.is_critical);
        }
        // Half the attacks crit (a 50% source), as when the roll was read only at launch.
        assert!((160..=240).contains(&crits), "{crits} crits of 400");
        // A forced flag stays set without a rolled critical.
        w.write_resource::<BuffStore>().remove(attacker, "half");
        handle_attack_phase_cue(&mut w, attacker, 401, true, Some(target), None, 300, 400, 0.0);
        assert!(w.write_resource::<AttackPhaseFxQueue>().pending.pop().unwrap().is_critical);
    }
    #[test]
    fn hostile_item_relation_is_opt_in_and_preserves_legacy_enemy_matrix() {
        use omoba_template_ids::MobaItemTeamConst as Scope;
        let source=Faction {faction_id:FactionType::Player,team_id:1};
        for (kind,team,enemy,hostile) in [(FactionType::Player,1,false,false),(FactionType::Enemy,2,true,true),
            (FactionType::Player,2,true,true),(FactionType::HostileNeutral,0,false,true),
            (FactionType::Neutral,0,false,false),(FactionType::Neutral,2,true,false),
            (FactionType::HostileNeutral,1,false,false)] {
            let target=Faction {faction_id:kind,team_id:team};
            assert_eq!(item_faction_matches(Scope::Enemy,&source,&target),enemy);
            assert_eq!(item_faction_matches(Scope::Hostile,&source,&target),hostile);
            assert_eq!(item_faction_matches(Scope::Any,&source,&target),hostile||team==source.team_id);
        }
    }
    #[test]
    fn attack_target_must_be_a_combat_unit_whatever_its_faction() {
        // E175: an AttackTarget named a recycled index that had become a
        // projectile. The authority's projectile had no Faction and refused it;
        // the team replica's copy had one and accepted it, cancelling a windup
        // only there. A target without combat properties is refused on both.
        let mut world=World::new();world.register::<Faction>();world.register::<CProperty>();world.register::<Unit>();
        let property=CProperty {hp:Fixed64::ONE,mhp:Fixed64::ONE,msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO};
        let hero=world.create_entity().with(Faction {faction_id:FactionType::Player,team_id:1}).with(property.clone()).build();
        for (with_faction,with_property,accepted) in [(true,false,false),(false,false,false),(true,true,true)] {
            let mut builder=world.create_entity();
            if with_faction {builder=builder.with(Faction {faction_id:FactionType::Enemy,team_id:2});}
            if with_property {builder=builder.with(property.clone());}
            let target=builder.build();
            assert_eq!(validate_attack_target(&world,hero,target.id(),7).is_ok(),accepted,"faction={with_faction} property={with_property}");
        }
    }
    /// A team replica leaves the health of a disclosed unit to the authority, as it does damage: a
    /// script heal changes nothing there, and the unit's statuses still hear what it gained.
    #[test]
    fn a_replica_leaves_a_disclosed_units_script_heal_to_the_authority() {
        use crate::runtime::{filtered_specs::DisclosedAuthorityCombatTargets, native::status_event as se};
        for (disclosed, hp) in [(None, 90), (Some(false), 90), (Some(true), 50)] {
            let mut world = world_for_owner_tests();
            let unit = world.create_entity().with(CProperty { hp: Fixed64::from_i32(50), mhp: Fixed64::from_i32(100),
                msd: Fixed64::ZERO, def_physic: Fixed64::ZERO, def_magic: Fixed64::ZERO }).build();
            let row = se::Spec { ability: "probe".into(), level: 1, status: "probe_mend".into(),
                source: omb_script_abi::types::EntityHandle { id: unit.id(), gen: unit.gen().id() as u32 }, mask: se::ON_HEAL_RECEIVED }.row();
            if !world.has_value::<BuffStore>() { world.insert(BuffStore::default()); }
            world.write_resource::<BuffStore>().add(unit, "probe_mend", Fixed64::from_i32(5), serde_json::json!({ (se::KEY): row }));
            if let Some(owned) = disclosed { world.insert(DisclosedAuthorityCombatTargets(owned.then_some(unit).into_iter().collect())); }
            handle_script_heal(&mut world, unit, Fixed64::from_i32(40));
            assert_eq!(world.read_storage::<CProperty>().get(unit).unwrap().hp, Fixed64::from_i32(hp), "{disclosed:?}");
            assert_eq!(se::take_heal_notes(&mut world), vec![(unit, Fixed64::from_i32(40))], "{disclosed:?}");
        }
    }

    #[test]
    fn native_and_script_heals_share_received_policy_clamps_and_never_resurrect() {
        let mut w=World::new();w.register::<CProperty>();w.insert(BuffStore::default());
        let e=w.create_entity().with(CProperty {hp:Fixed64::from_i32(100),mhp:Fixed64::from_i32(1000),
            msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO}).build();
        w.write_resource::<BuffStore>().grant_healing_reduction(e,Fixed64::from_raw(512),Fixed64::from_i32(4));
        handle_heal(&mut w,e,Fixed64::from_i32(40)).unwrap();handle_script_heal(&mut w,e,Fixed64::from_i32(40));
        assert_eq!(w.read_storage::<CProperty>().get(e).unwrap().hp,Fixed64::from_i32(140));
        handle_heal(&mut w,e,Fixed64::from_i32(-40)).unwrap();assert_eq!(w.read_storage::<CProperty>().get(e).unwrap().hp,Fixed64::from_i32(140));
        handle_script_heal(&mut w,e,Fixed64::from_raw(i64::MAX));assert_eq!(w.read_storage::<CProperty>().get(e).unwrap().hp,Fixed64::from_i32(1000));
        w.write_storage::<CProperty>().get_mut(e).unwrap().hp=Fixed64::ZERO;
        handle_heal(&mut w,e,Fixed64::from_i32(40)).unwrap();handle_script_heal(&mut w,e,Fixed64::from_i32(40));
        assert_eq!(w.read_storage::<CProperty>().get(e).unwrap().hp,Fixed64::ZERO);
    }

    #[test]
    fn legacy_unit_healing_and_strongest_reduction_refresh_expire_safely() {
        let mut w=World::new();w.register::<CProperty>();w.register::<Unit>();w.insert(BuffStore::default());
        let mut unit=Unit::new("heal".into(),"heal".into(),UnitType::Creep);unit.current_hp=50;unit.max_hp=100;
        let e=w.create_entity().with(unit).build();
        {let mut buffs=w.write_resource::<BuffStore>();
            assert!(buffs.grant_healing_reduction(e,Fixed64::from_raw(512),Fixed64::from_i32(4)));
            assert!(buffs.grant_healing_reduction(e,Fixed64::from_raw(768),Fixed64::from_i32(2)));
            assert_eq!(buffs.get(e,"healing_reduction").unwrap().remaining,Fixed64::from_i32(4));
            assert!(!buffs.grant_healing_reduction(e,Fixed64::ONE,Fixed64::from_i32(2)));
        }
        handle_script_heal(&mut w,e,Fixed64::from_i32(80));assert_eq!(w.read_storage::<Unit>().get(e).unwrap().current_hp,90);
        w.write_resource::<BuffStore>().tick(Fixed64::from_i32(4));handle_script_heal(&mut w,e,Fixed64::from_i32(10));
        assert_eq!(w.read_storage::<Unit>().get(e).unwrap().current_hp,100);
        w.write_storage::<Unit>().get_mut(e).unwrap().current_hp=0;handle_script_heal(&mut w,e,Fixed64::from_i32(100));
        assert_eq!(w.read_storage::<Unit>().get(e).unwrap().current_hp,0);
    }
    #[test]
    fn targeted_item_visibility_uses_same_brush_sources_as_public_disclosure() {
        use crate::runtime::brush_vision::{BrushVisionRegion,BrushVisionRegions};
        let mut world=World::new();
        world.register::<Pos>();world.register::<Faction>();world.register::<ReplicationScope>();
        world.register::<VisibilityOverride>();world.register::<StealthProfile>();world.register::<VisionSource>();
        let p=|x,y|omoba_sim::Vec2::new(Fixed64::from_i32(x),Fixed64::from_i32(y));
        let target=world.create_entity().with(Pos(p(15,0))).build();
        let source=world.create_entity().with(Pos(p(0,0))).with(VisionSource {
            team:1,radius:Fixed64::from_i32(100),detection_level:0}).build();
        world.insert(BrushVisionRegions::from(vec![BrushVisionRegion {min:p(10,-5),max:p(20,5)}]));
        assert!(!item_entity_visible_to_team(&world,target,1));
        world.write_storage::<Pos>().get_mut(source).unwrap().0=p(12,0);
        assert!(item_entity_visible_to_team(&world,target,1));
        world.write_storage::<Pos>().get_mut(source).unwrap().0=p(0,0);
        world.write_storage::<Pos>().get_mut(target).unwrap().0=p(30,0);
        assert!(item_entity_visible_to_team(&world,target,1),"brush never blocks targets behind it");
        world.insert(BrushVisionRegions::from(vec![
            BrushVisionRegion {min:p(10,-5),max:p(20,5)},
            BrushVisionRegion {min:p(18,-5),max:p(40,5)}]));
        world.write_storage::<Pos>().get_mut(source).unwrap().0=p(15,0);
        assert!(item_entity_visible_to_team(&world,target,1),"live target admission crosses connected capsules");
        world.write_storage::<Pos>().get_mut(source).unwrap().0=p(0,0);
        assert!(!item_entity_visible_to_team(&world,target,1),"outside source still cannot disclose either branch");
    }
    #[test]
    fn disclosed_authority_targets_do_not_reapply_lua_direct_damage() {
        let mut world = World::new();
        world.register::<CProperty>();
        world.insert(BuffStore::default());
        let entity = world.create_entity().with(CProperty {
            hp:Fixed64::from_i32(100),mhp:Fixed64::from_i32(100),msd:Fixed64::ZERO,
            def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO,
        }).build();
        world.insert(crate::runtime::filtered_specs::DisclosedAuthorityCombatTargets(
            std::collections::BTreeSet::from([entity])));
        handle_script_direct_damage(&mut world,entity,Fixed64::from_i32(1000));
        assert_eq!(world.read_storage::<CProperty>().get(entity).unwrap().hp,Fixed64::from_i32(100));
        world.remove::<crate::runtime::filtered_specs::DisclosedAuthorityCombatTargets>();
        handle_script_direct_damage(&mut world,entity,Fixed64::from_i32(10));
        assert_eq!(world.read_storage::<CProperty>().get(entity).unwrap().hp,Fixed64::from_i32(90));
    }
    use crate::runtime::comp::{
        GameMode, PendingTowerAbilityActivationQueue, PendingTowerAbilityCastQueue, PlayerLives,
        TowerAbilityCastResult, TowerAbilityCastResults, TowerActiveAbilityState,
    };
    use crate::runtime::UnitStats;
    use omoba_template_ids::{active_creep_stats, creep_id_str, CreepId};
    use specs::Join;

    #[test]
    fn td_layer_commit_materializes_only_ordered_survivors() {
        let mut world = World::new();
        world.register::<Creep>();
        world.register::<CProperty>();
        world.register::<Pos>();
        world.register::<Faction>();
        world.register::<Bounty>();
        world.register::<Facing>();
        world.register::<FacingBroadcast>();
        world.register::<TurnSpeed>();
        world.register::<ScriptUnitTag>();
        world.insert(ScriptEventQueue::default());
        world.insert(crate::runtime::ObservableFactBuffer::default());
        world.insert(BuffStore::default());

        let state = crate::runtime::TdLayerState {
            base_archetype: "ceramic".to_string(),
            current_layer: "ceramic".to_string(),
            properties: 0,
            regrow_ceiling: "ceramic".to_string(),
            regrow_elapsed: Fixed64::ZERO,
            remaining_leak_value: 104,
            spawn_lineage: 77,
        };
        let target = world
            .create_entity()
            .with(Creep {
                name: "td_btd_ceramic".to_string(),
                label: Some("Ceramic".to_string()),
                path: "main".to_string(),
                pidx: 2,
                path_remaining_distance: Fixed64::from_i32(500),
                block_tower: None,
                status: CreepStatus::Walk,
                td_layer: Some(state.clone()),
            })
            .with(CProperty {
                hp: Fixed64::from_i32(10),
                mhp: Fixed64::from_i32(10),
                msd: Fixed64::from_i32(210),
                def_physic: Fixed64::ZERO,
                def_magic: Fixed64::ZERO,
            })
            .with(Pos(omoba_sim::Vec2::ZERO))
            .with(Faction::new(FactionType::Enemy, 1))
            .with(Bounty::default())
            .with(Facing::default())
            .with(FacingBroadcast::default())
            .with(TurnSpeed::default())
            .build();
        let plan = crate::runtime::resolve_td_layer_damage(
            omoba_template_ids::active_td_layer_catalog(),
            &state,
            Fixed64::from_i32(10),
            Fixed64::from_i32(10),
            crate::runtime::DamageProfile::new(AbiDamageProfile::TRUE.bits()).unwrap(),
            crate::runtime::HitProvenance {
                source_entity_id: 1,
                owner_player_id: Some(1),
                hit_serial: 1,
            },
        )
        .unwrap();
        assert_eq!(plan.pop_count(), 1);
        assert_eq!(
            plan.original.as_ref().unwrap().state.current_layer,
            "rainbow"
        );
        assert_eq!(plan.children.len(), 1);

        assert!(
            !commit_td_layer_plan(&mut world, target, &state, Fixed64::from_i32(10), &plan,)
                .unwrap()
        );
        world.maintain();
        let creeps = world.read_storage::<Creep>();
        let entities = world.entities();
        let layers: Vec<_> = (&entities, &creeps)
            .join()
            .map(|(entity, creep)| {
                (
                    entity.id(),
                    creep.td_layer.as_ref().unwrap().current_layer.clone(),
                    creep.td_layer.as_ref().unwrap().spawn_lineage,
                )
            })
            .collect();
        assert_eq!(layers.len(), 2, "no transient intermediate layer entities");
        assert_eq!(layers[0].0, target.id(), "first survivor reuses original");
        assert_eq!(layers[0].1, "rainbow");
        assert_eq!(layers[1].1, "rainbow");
        assert_ne!(layers[0].2, layers[1].2, "child lineage stays unique");
    }

    #[test]
    fn td_leak_value_saturates_lives_at_zero() {
        assert_eq!(apply_td_life_loss(100, 47), 53);
        assert_eq!(apply_td_life_loss(50, 616), 0);
        assert_eq!(apply_td_life_loss(0, i32::MAX), 0);
        assert_eq!(apply_td_life_loss(10, -1), 10);
    }

    #[test]
    fn creep_bounty_uses_active_template_rewards() {
        let id = CreepId(1);
        let name = creep_id_str(id);
        assert_ne!(name, "?");
        let stats = active_creep_stats(id).expect("generated creep stats");
        let bounty = creep_bounty_from_template(name);
        assert_eq!(bounty.gold, stats.gold_reward);
        assert_eq!(bounty.exp, stats.exp_reward);
        let td_bounty = creep_bounty_from_template("td_btd_red");
        assert_eq!(td_bounty.gold, 0);
        assert_eq!(td_bounty.exp, 0);
    }

    #[test]
    fn legacy_moba_minion_bounty_and_experience_stay_unchanged() {
        for name in ["melee_minion", "ranged_minion", "siege_minion"] {
            let id = omoba_template_ids::creep_by_name(name).expect("generated MOBA creep id");
            let stats =
                omoba_template_ids::active_creep_stats(id).expect("generated MOBA creep rewards");
            let bounty = creep_bounty_from_template(name);
            assert_eq!(bounty.gold, stats.gold_reward, "{name} gold");
            assert_eq!(bounty.exp, stats.exp_reward, "{name} exp");
        }
    }

    fn world_for_td_bounty_test(mode: GameMode) -> World {
        let mut world = World::new();
        world.register::<PlayerOwner>();
        world.register::<Bounty>();
        world.insert(mode);
        world.insert(Tick(0));
        world.insert(crate::runtime::TdEconomyRules::default());
        world.insert(crate::runtime::TdEconomyLedger::default());
        let mut economy = PlayerEconomy::default();
        economy.initialize(1, 650);
        economy.initialize(2, 650);
        world.insert(economy);
        world
    }

    #[test]
    fn td_bounty_credits_owned_source_without_heroes() {
        let mut world = world_for_td_bounty_test(GameMode::TowerDefense);
        let source = world.create_entity().with(PlayerOwner::new(2)).build();
        let target = world
            .create_entity()
            .with(Bounty { gold: 25, exp: 7 })
            .build();

        assert!(credit_td_bounty_for_source(&mut world, source, target).unwrap());
        let economy = world.read_resource::<PlayerEconomy>();
        assert_eq!(economy.balance(1), Some(650));
        assert_eq!(economy.balance(2), Some(675));
    }

    #[test]
    fn td_bounty_without_owned_source_does_not_guess_player() {
        let mut world = world_for_td_bounty_test(GameMode::TowerDefense);
        let source = world.create_entity().build();
        let target = world
            .create_entity()
            .with(Bounty { gold: 25, exp: 7 })
            .build();

        assert!(!credit_td_bounty_for_source(&mut world, source, target).unwrap());
        let economy = world.read_resource::<PlayerEconomy>();
        assert_eq!(economy.balance(1), Some(650));
        assert_eq!(economy.balance(2), Some(650));
    }

    #[test]
    fn moba_bounty_does_not_use_td_player_economy() {
        let mut world = world_for_td_bounty_test(GameMode::Moba);
        let source = world.create_entity().with(PlayerOwner::new(1)).build();
        let target = world
            .create_entity()
            .with(Bounty { gold: 25, exp: 7 })
            .build();

        assert!(!credit_td_bounty_for_source(&mut world, source, target).unwrap());
        assert_eq!(world.read_resource::<PlayerEconomy>().balance(1), Some(650));
    }

    #[test]
    fn authoritative_road_clearance_uses_visual_placement_radius() {
        let clear = tower_path_clearance(90.0, 64.0);
        let clear_sq = clear * clear;
        let road_start = Vec2::new(-500.0, 0.0);
        let road_end = Vec2::new(500.0, 0.0);

        assert_eq!(clear, 154.0);
        assert!(point_segment_dist_sq(Vec2::new(0.0, 153.0), road_start, road_end) < clear_sq);
        assert!(point_segment_dist_sq(Vec2::new(0.0, 155.0), road_start, road_end) >= clear_sq);
    }

    fn cue_outcome(entity: Entity, cue: u64) -> Outcome {
        Outcome::Cue { cue, source: Some(entity), at_unit: Some(entity), at_point: (0, 0), to_unit: None, to_point: None,
            radius_raw: 2048, duration_raw: 1024 }
    }

    fn flush_cue_facts(world: &mut World, rows: Vec<Outcome>) -> Vec<crate::runtime::OrderedFact> {
        world.write_resource::<Vec<Outcome>>().extend(rows);
        process_outcomes(world, &mut crate::runtime::RuntimeEventVecSink::default()).expect("cue outcomes apply");
        world.read_resource::<crate::runtime::ObservableFactBuffer>().drain_ordered().unwrap()
    }

    #[test]
    fn cue_outcome_publishes_a_fact_and_never_shifts_another_facts_ordinal() {
        let (mut world, entity) = world_for_script_outcome_tests();
        let blast = || Outcome::Explosion { pos: omoba_sim::Vec2::ZERO, radius: Fixed64::ONE, duration: Fixed64::ONE };
        let with = flush_cue_facts(&mut world, vec![blast(), cue_outcome(entity, 99), blast()]);
        let cues: Vec<_> = with.iter().filter(|f| matches!(f.fact, crate::runtime::ObservableFact::Cue { .. })).collect();
        assert_eq!(cues.len(), 1);
        assert!(cues[0].key.local_ordinal > CUE_FACT_ORDINAL_BASE);
        assert_eq!(cues[0].key.fact_kind, crate::runtime::FactKind::Cue);
        let without = flush_cue_facts(&mut world, vec![blast(), blast()]);
        let ordinals = |facts: &[crate::runtime::OrderedFact]| facts.iter()
            .filter(|f| !matches!(f.fact, crate::runtime::ObservableFact::Cue { .. }))
            .map(|f| f.key.local_ordinal).collect::<Vec<_>>();
        assert_eq!(ordinals(&with), ordinals(&without), "other facts number alike with a cue or without it");
    }

    #[test]
    fn cue_facts_stop_at_the_tick_bound_and_a_replica_publishes_none() {
        let (mut world, entity) = world_for_script_outcome_tests();
        let rows = (0..MAX_CUE_FACTS_PER_TICK as u64 + 40).map(|n| cue_outcome(entity, n + 1)).collect();
        let facts = flush_cue_facts(&mut world, rows);
        assert_eq!(facts.len(), MAX_CUE_FACTS_PER_TICK as usize);
        let keys: std::collections::BTreeSet<_> = facts.iter().map(|f| f.key.local_ordinal).collect();
        assert_eq!(keys.len(), facts.len(), "each cue fact has its own ordinal");
        let (mut replica, entity) = world_for_script_outcome_tests();
        replica.insert(ReplicaDropsCues);
        assert!(flush_cue_facts(&mut replica, vec![cue_outcome(entity, 1)]).is_empty());
    }

    fn world_for_script_outcome_tests() -> (World, Entity) {
        let mut world = World::new();
        world.register::<Pos>();
        world.register::<Facing>();
        world.register::<TAttack>();
        world.register::<Tower>();
        world.register::<Projectile>();
        world.register::<CProperty>();
        world.insert(Vec::<Outcome>::new());
        world.insert(Tick(7));
        world.insert(TowerFireFxQueue::default());
        world.insert(AttackPhaseFxQueue::default());
        world.insert(ExplosionFxQueue::default());
        world.insert(RemovedEntitiesQueue::default());
        world.insert(BuffStore::default());
        world.insert(ScriptEventQueue::default());
        world.insert(crate::runtime::ObservableFactBuffer::default());

        let entity = world
            .create_entity()
            .with(Pos(omoba_sim::Vec2::new(
                Fixed64::from_i32(1),
                Fixed64::from_i32(2),
            )))
            .with(Facing(omoba_sim::Angle::ZERO))
            .with(Tower::new())
            .with(TAttack::new(
                Fixed64::from_i32(10),
                Fixed64::from_i32(1),
                Fixed64::from_i32(100),
                Fixed64::from_i32(900),
            ))
            .build();
        (world, entity)
    }

    #[test]
    fn next_attack_bonus_consumes_only_valid_launch_and_never_visual_copies() {
        let (mut w, source) = world_for_script_outcome_tests();
        w.register::<IsBuilding>();
        w.insert(MasterSeed(42));
        let invalid_target = w.create_entity().build();
        let target = w.create_entity().with(Pos(omoba_sim::Vec2::ZERO)).build();
        {
            let mut buffs = w.write_resource::<BuffStore>();
            assert!(buffs.arm_next_attack_bonus(source, Fixed64::from_i32(60)));
            assert!(buffs.arm_next_attack_bonus(source, Fixed64::from_i32(20)));
            assert!(!buffs.arm_next_attack_bonus(source, Fixed64::ZERO));
            assert_eq!(buffs.next_attack_bonus(source), Fixed64::from_i32(60));
            buffs.add(source, "fixture_visual_copies", Fixed64::from_i32(10),
                json!({ StatKey::MultiShotVisual.as_str(): 3 * 1024 }));
        }
        assert!(handle_projectile(&mut w, omoba_sim::Vec2::ZERO, Some(source), Some(invalid_target)).is_err());
        assert_eq!(w.read_resource::<BuffStore>().next_attack_bonus(source), Fixed64::from_i32(60));
        handle_projectile(&mut w, omoba_sim::Vec2::ZERO, Some(source), Some(target)).unwrap();
        assert_eq!(w.read_resource::<BuffStore>().next_attack_bonus(source), Fixed64::ZERO);
        let damages: Vec<_> = w.read_storage::<Projectile>().join().map(|p| (p.target, p.damage_phys)).collect();
        assert_eq!(damages.iter().filter(|(t, d)| *t == Some(target) && *d == Fixed64::from_i32(70)).count(), 1);
        assert_eq!(damages.iter().filter(|(t, d)| t.is_none() && *d == Fixed64::ZERO).count(), 2);
        handle_projectile(&mut w, omoba_sim::Vec2::ZERO, Some(source), Some(target)).unwrap();
        assert_eq!(w.read_storage::<Projectile>().join().filter(|p| p.target == Some(target) && p.damage_phys == Fixed64::from_i32(10)).count(), 1);
        {
            let mut buffs = w.write_resource::<BuffStore>();
            buffs.arm_next_attack_bonus(source, Fixed64::from_i32(60));
            buffs.add(source, "fixture_miss", Fixed64::from_i32(10),
                json!({ StatKey::AccuracyBonus.as_str(): -1024 }));
        }
        handle_projectile(&mut w, omoba_sim::Vec2::ZERO, Some(source), Some(target)).unwrap();
        assert_eq!(w.read_resource::<BuffStore>().next_attack_bonus(source), Fixed64::ZERO);
        assert_eq!(w.read_storage::<Projectile>().join().filter(|p| p.target == Some(target) && p.damage_phys == Fixed64::ZERO).count(), 1);
        w.write_resource::<BuffStore>().arm_next_attack_bonus(source, Fixed64::from_i32(60));
        w.write_resource::<BuffStore>().remove_all_for(source);
        assert_eq!(w.read_resource::<BuffStore>().next_attack_bonus(source), Fixed64::ZERO);
    }

    fn world_for_owner_tests() -> World {
        let mut world = World::new();
        world.register::<Hero>();
        world.register::<Tower>();
        world.register::<Faction>();
        world.register::<PlayerOwner>();
        world.register::<Gold>();
        world.register::<MoveTarget>();
        world.register::<HeroCommandQueue>();
        world.register::<Pos>();
        world.register::<ScriptUnitTag>();
        world.register::<TAttack>();
        world.register::<CProperty>();
        world.insert(PendingMoveQueue::default());
        world.insert(PendingTowerTargetPriorityQueue::default());
        world.insert(Tick(0));
        world.insert(BuffStore::default());
        world.insert(Vec::<Outcome>::new());
        let mut economy = PlayerEconomy::default();
        economy.initialize(1, 1_000);
        economy.initialize(2, 1_000);
        world.insert(economy);
        world
    }

    fn test_tower_template(cost: i32) -> TowerTemplate {
        use crate::runtime::comp::tower_registry::{
            AttackTimingMetadata, TowerRecoil, TowerRenderAnimation, TowerRenderMetadata,
            TowerRenderPoint,
        };
        TowerTemplate {
            unit_id: "tower_dart".to_string(),
            label: "Dart".to_string(),
            atk: 10.0,
            asd_interval: 1.0,
            range: 350.0,
            bullet_speed: 900.0,
            splash_radius: 0.0,
            hit_radius: 0.0,
            slow_factor: 0.0,
            slow_duration: 0.0,
            cost,
            footprint: 30.0,
            placement_radius: 90.0,
            hp: 100.0,
            turn_speed_deg: 360.0,
            render: TowerRenderMetadata {
                render_mode: "base_barrel".to_string(),
                base: String::new(),
                barrel: String::new(),
                visual_size: 180.0,
                barrel_frames: Vec::new(),
                body_frames: Vec::new(),
                barrel_animation: TowerRenderAnimation {
                    fps: 0.0,
                    loop_animation: false,
                    fire_fps: 0.0,
                    fire_once: false,
                },
                body_animation: TowerRenderAnimation {
                    fps: 0.0,
                    loop_animation: false,
                    fire_fps: 0.0,
                    fire_once: false,
                },
                rotation_mode: "targeted".to_string(),
                barrel_layout: "single".to_string(),
                barrel_variants: Vec::new(),
                barrel_offset: TowerRenderPoint { x: 0.0, y: 0.0 },
                barrel_pivot: TowerRenderPoint { x: 0.5, y: 0.5 },
                muzzle_offset: TowerRenderPoint { x: 0.0, y: 0.0 },
                default_angle_deg: 0.0,
                recoil: TowerRecoil {
                    mode: String::new(),
                    distance: 0.0,
                    scale: 1.0,
                    duration_ms: 0,
                    return_ms: 0,
                },
            },
            attack_timing: AttackTimingMetadata {
                windup: 0,
                backswing: 0,
            },
        }
    }

    fn hero_free_tower_spawn_world(player_1_gold: i32, include_player_2: bool) -> World {
        let thread_pool = crate::runtime::StateInitializer::create_thread_pool();
        let mut world = crate::runtime::StateInitializer::setup_campaign_ecs_world(&thread_pool);
        *world.write_resource::<GameMode>() = GameMode::TowerDefense;
        let mut economy = PlayerEconomy::default();
        economy.initialize(1, player_1_gold);
        if include_player_2 {
            economy.initialize(2, 650);
        }
        world.insert(economy);
        let mut registry = TowerTemplateRegistry::default();
        registry.insert(test_tower_template(200));
        world.insert(registry);
        world
    }

    #[test]
    fn hero_free_tower_spawn_debits_only_requesting_player() {
        let mut world = hero_free_tower_spawn_world(650, true);
        let kind_id = omoba_template_ids::tower_by_name("tower_dart")
            .expect("tower_dart id")
            .0 as u32;

        let tower = handle_tower_spawn_from_input(
            &mut world,
            kind_id,
            omoba_sim::Vec2::new(Fixed64::from_i32(500), Fixed64::from_i32(500)),
            1,
        )
        .expect("hero-free player can place tower");

        assert!(world.read_storage::<Hero>().join().next().is_none());
        assert_eq!(
            world
                .read_storage::<PlayerOwner>()
                .get(tower)
                .unwrap()
                .player_id,
            1
        );
        let economy = world.read_resource::<PlayerEconomy>();
        assert_eq!(economy.balance(1), Some(450));
        assert_eq!(economy.balance(2), Some(650));
    }

    #[test]
    fn hero_free_tower_spawn_rejections_do_not_mutate_world() {
        let kind_id = omoba_template_ids::tower_by_name("tower_dart")
            .expect("tower_dart id")
            .0 as u32;
        for (mut world, player_id) in [
            (hero_free_tower_spawn_world(199, true), 1),
            (hero_free_tower_spawn_world(650, false), 2),
        ] {
            assert!(handle_tower_spawn_from_input(
                &mut world,
                kind_id,
                omoba_sim::Vec2::new(Fixed64::from_i32(500), Fixed64::from_i32(500)),
                player_id,
            )
            .is_err());
            assert_eq!(world.read_storage::<Tower>().join().count(), 0);
            assert_eq!(
                world.read_resource::<PlayerEconomy>().balance(1),
                Some(if player_id == 1 { 199 } else { 650 })
            );
        }
    }

    #[test]
    fn cake_splash_has_hero_knowledge_category() {
        assert_eq!(
            hero_knowledge_category_for_unit_id("tower_cake_splash"),
            "tower_cake_splash"
        );
    }

    fn add_owned_hero(world: &mut World, player_id: u32, name: &str) -> Entity {
        world
            .create_entity()
            .with(Hero {
                name: format!("[P{}] {}", player_id, name),
                ..Hero::default()
            })
            .with(Faction::new(FactionType::Player, 0))
            .with(PlayerOwner::new(player_id))
            .with(Gold(1000))
            .build()
    }

    #[test]
    fn player_hero_entity_uses_owner_not_team_id() {
        let mut world = world_for_owner_tests();
        let p1 = add_owned_hero(&mut world, 1, "Hero");
        let p2 = add_owned_hero(&mut world, 2, "Hero");

        assert_eq!(player_hero_entity(&world, "test", 1).unwrap(), p1);
        assert_eq!(player_hero_entity(&world, "test", 2).unwrap(), p2);
        assert_eq!(
            world.read_storage::<Faction>().get(p1).unwrap().team_id,
            world.read_storage::<Faction>().get(p2).unwrap().team_id
        );
        assert!(world
            .read_storage::<Hero>()
            .get(p1)
            .unwrap()
            .name
            .starts_with("[P1]"));
        assert!(world
            .read_storage::<Hero>()
            .get(p2)
            .unwrap()
            .name
            .starts_with("[P2]"));
    }

    #[test]
    fn drain_pending_moves_routes_each_player_to_own_hero() {
        let mut world = world_for_owner_tests();
        let p1 = add_owned_hero(&mut world, 1, "Hero");
        let p2 = add_owned_hero(&mut world, 2, "Hero");
        {
            let mut q = world.write_resource::<PendingMoveQueue>();
            q.requests.push(crate::comp::PendingHeroCommand { admitted_correlation: 0,
                owner_pid: 2,
                queued: false,
                kind: crate::comp::PendingHeroCommandKind::MoveTo {
                    pos: omoba_sim::Vec2::new(Fixed64::from_i32(10), Fixed64::from_i32(20)),
                },
            });
        }

        drain_pending_moves(&mut world);

        assert!(world.read_storage::<HeroCommandQueue>().get(p1).is_none());
        assert!(matches!(
            world
                .read_storage::<HeroCommandQueue>()
                .get(p2)
                .and_then(|q| q.active),
            Some(HeroCommand::MoveTo { .. })
        ));
    }

    #[test]
    fn command_restricted_heroes_ignore_new_orders_and_casts() {
        let mut world = world_for_owner_tests();
        let hero = add_owned_hero(&mut world, 1, "Hero");
        if world.try_fetch::<BuffStore>().is_none() {world.insert(BuffStore::default());}
        world.write_resource::<BuffStore>().add(hero, super::super::command_restriction::BUFF, Fixed64::from_raw(102), serde_json::json!({}));
        let order = |world: &mut World| world.write_resource::<PendingMoveQueue>().requests.push(crate::comp::PendingHeroCommand {
            admitted_correlation: 0, owner_pid: 1, queued: false,
            kind: crate::comp::PendingHeroCommandKind::MoveTo { pos: omoba_sim::Vec2::new(Fixed64::from_i32(10), Fixed64::from_i32(20)) } });
        order(&mut world);
        drain_pending_moves(&mut world);
        assert!(world.read_storage::<HeroCommandQueue>().get(hero).and_then(|q| q.active).is_none(), "restricted: ignored");
        let rejection = admit_ability_cast(&mut world, 0, None, None, None, 1, 0).unwrap_err();
        assert_eq!(rejection.code, super::super::command_outcome::HERO_INACTIVE);
        world.write_resource::<BuffStore>().tick(Fixed64::from_raw(102));
        order(&mut world);
        drain_pending_moves(&mut world);
        assert!(matches!(world.read_storage::<HeroCommandQueue>().get(hero).and_then(|q| q.active), Some(HeroCommand::MoveTo { .. })));
    }

    #[test]
    fn queued_hero_commands_cap_at_sixteen_and_nonqueued_replaces_all() {
        let mut world = world_for_owner_tests();
        let hero = add_owned_hero(&mut world, 1, "Hero");
        {
            let mut q = world.write_resource::<PendingMoveQueue>();
            for i in 0..(HeroCommandQueue::LIMIT + 1) {
                q.requests.push(crate::comp::PendingHeroCommand { admitted_correlation: 0,
                    owner_pid: 1,
                    queued: true,
                    kind: crate::comp::PendingHeroCommandKind::MoveTo {
                        pos: omoba_sim::Vec2::new(
                            Fixed64::from_i32(i as i32),
                            Fixed64::from_i32(0),
                        ),
                    },
                });
            }
        }

        drain_pending_moves(&mut world);

        assert_eq!(
            world
                .read_storage::<HeroCommandQueue>()
                .get(hero)
                .unwrap()
                .total_len(),
            HeroCommandQueue::LIMIT
        );

        {
            let _ = world.write_storage::<MoveTarget>().insert(
                hero,
                MoveTarget(omoba_sim::Vec2::new(Fixed64::ONE, Fixed64::ONE)),
            );
            let mut q = world.write_resource::<PendingMoveQueue>();
            q.requests.push(crate::comp::PendingHeroCommand { admitted_correlation: 0,
                owner_pid: 1,
                queued: false,
                kind: crate::comp::PendingHeroCommandKind::AttackMove {
                    pos: omoba_sim::Vec2::new(Fixed64::from_i32(50), Fixed64::from_i32(0)),
                },
            });
        }

        drain_pending_moves(&mut world);

        let queues = world.read_storage::<HeroCommandQueue>();
        let queue = queues.get(hero).unwrap();
        assert_eq!(queue.total_len(), 1);
        assert!(matches!(queue.active, Some(HeroCommand::AttackMove { .. })));
        assert!(world.read_storage::<MoveTarget>().get(hero).is_none());
    }

    #[test]
    fn attack_target_rejects_allied_target_without_replacing_queue() {
        let mut world = world_for_owner_tests();
        let hero = add_owned_hero(&mut world, 1, "Hero");
        let allied = world
            .create_entity()
            .with(Faction::new(FactionType::Player, 0))
            .build();
        {
            let _ = world.write_storage::<HeroCommandQueue>().insert(
                hero,
                HeroCommandQueue {
                    active: Some(HeroCommand::MoveTo {
                        pos: omoba_sim::Vec2::new(Fixed64::from_i32(1), Fixed64::from_i32(0)),
                    }),
                    queued: Vec::new(),
                },
            );
            let mut q = world.write_resource::<PendingMoveQueue>();
            q.requests.push(crate::comp::PendingHeroCommand { admitted_correlation: 0,
                owner_pid: 1,
                queued: false,
                kind: crate::comp::PendingHeroCommandKind::AttackTarget {
                    target_entity_id: allied.id(),
                },
            });
        }

        drain_pending_moves(&mut world);

        assert!(matches!(
            world
                .read_storage::<HeroCommandQueue>()
                .get(hero)
                .and_then(|q| q.active),
            Some(HeroCommand::MoveTo { .. })
        ));
    }

    #[test]
    fn accepted_attack_move_does_not_cancel_backswing() {
        let mut world = world_for_owner_tests();
        let hero = add_owned_hero(&mut world, 1, "Hero");
        {
            let mut attack = TAttack::new(
                Fixed64::from_i32(10),
                Fixed64::from_i32(1),
                Fixed64::from_i32(100),
                Fixed64::from_i32(900),
            );
            attack.attack_phase = AttackSequencePhase::Backswing;
            attack.asd_count = Fixed64::from_raw(123);
            let _ = world.write_storage::<TAttack>().insert(hero, attack);

            let mut q = world.write_resource::<PendingMoveQueue>();
            q.requests.push(crate::comp::PendingHeroCommand { admitted_correlation: 0,
                owner_pid: 1,
                queued: false,
                kind: crate::comp::PendingHeroCommandKind::AttackMove {
                    pos: omoba_sim::Vec2::new(Fixed64::from_i32(50), Fixed64::from_i32(0)),
                },
            });
        }

        drain_pending_moves(&mut world);

        let attack = *world.read_storage::<TAttack>().get(hero).unwrap();
        assert_eq!(attack.attack_phase, AttackSequencePhase::Backswing);
        assert_eq!(attack.asd_count, Fixed64::from_raw(123));
    }

    fn seed_hold(world: &mut World, hero: Entity) {
        let _ = world.write_storage::<MoveTarget>().insert(
            hero,
            MoveTarget(omoba_sim::Vec2::new(Fixed64::from_i32(9), Fixed64::from_i32(4))),
        );
        let _ = world.write_storage::<HeroCommandQueue>().insert(
            hero,
            HeroCommandQueue {
                active: Some(HeroCommand::HoldPosition),
                queued: vec![HeroCommand::MoveTo {
                    pos: omoba_sim::Vec2::new(Fixed64::from_i32(3), Fixed64::ZERO),
                }],
            },
        );
    }

    fn push_kind(world: &mut World, owner: u32, queued: bool, kind: PendingHeroCommandKind) {
        world.write_resource::<PendingMoveQueue>().requests.push(crate::comp::PendingHeroCommand { admitted_correlation: 0,
            owner_pid: owner,
            queued,
            kind,
        });
    }

    fn held(world: &World, hero: Entity) -> bool {
        world.read_storage::<HeroCommandQueue>().get(hero).is_some_and(|queue| {
            queue.active == Some(HeroCommand::HoldPosition) && queue.queued.len() == 1
        }) && world.read_storage::<MoveTarget>().get(hero).is_some()
    }

    fn priority(world: &World, hero: Entity) -> bool {
        crate::runtime::command_claims_movement_priority(
            world.read_storage::<MoveTarget>().get(hero).is_some(),
            world.read_storage::<HeroCommandQueue>().get(hero).and_then(|queue| queue.active),
        )
    }

    #[test]
    fn stop_command_clears_move_target_current_and_queued() {
        let mut world = world_for_owner_tests();
        let first = add_owned_hero(&mut world, 1, "First");
        let second = add_owned_hero(&mut world, 2, "Second");
        seed_hold(&mut world, first);
        seed_hold(&mut world, second);
        push_kind(&mut world, 1, false, PendingHeroCommandKind::MoveTo {
            pos: omoba_sim::Vec2::new(Fixed64::from_i32(8), Fixed64::ZERO),
        });
        push_kind(&mut world, 1, false, PendingHeroCommandKind::Stop);
        push_kind(&mut world, 2, false, PendingHeroCommandKind::Stop);
        push_kind(&mut world, 2, false, PendingHeroCommandKind::MoveTo {
            pos: omoba_sim::Vec2::new(Fixed64::from_i32(6), Fixed64::ZERO),
        });
        drain_pending_moves(&mut world);
        assert!(world.read_storage::<MoveTarget>().get(first).is_none());
        assert!(world.read_storage::<HeroCommandQueue>().get(first).is_some_and(|queue| {
            queue.active.is_none() && queue.queued.is_empty()
        }));
        assert!(!priority(&world, first));
        assert!(matches!(
            world.read_storage::<HeroCommandQueue>().get(second).and_then(|queue| queue.active),
            Some(HeroCommand::MoveTo { .. })
        ));
        assert!(world.read_storage::<MoveTarget>().get(second).is_none());
        assert!(!priority(&world, second));
    }

    #[test]
    fn stop_command_hold_stays_distinct_until_a_later_command() {
        let mut world = world_for_owner_tests();
        let hero = add_owned_hero(&mut world, 1, "Hero");
        push_kind(&mut world, 1, false, PendingHeroCommandKind::Stop);
        push_kind(&mut world, 1, false, PendingHeroCommandKind::HoldPosition);
        drain_pending_moves(&mut world);
        assert_eq!(
            world.read_storage::<HeroCommandQueue>().get(hero).and_then(|queue| queue.active),
            Some(HeroCommand::HoldPosition)
        );
        assert!(world.read_storage::<MoveTarget>().get(hero).is_none());
        assert!(priority(&world, hero));
        assert!(crate::runtime::command_claims_movement_priority(false, Some(HeroCommand::HoldPosition)));
        assert!(!crate::runtime::command_claims_movement_priority(false, Some(HeroCommand::MoveTo {
            pos: omoba_sim::Vec2::ZERO,
        })));
        push_kind(&mut world, 1, false, PendingHeroCommandKind::MoveTo {
            pos: omoba_sim::Vec2::new(Fixed64::from_i32(4), Fixed64::ZERO),
        });
        drain_pending_moves(&mut world);
        assert!(matches!(
            world.read_storage::<HeroCommandQueue>().get(hero).and_then(|queue| queue.active),
            Some(HeroCommand::MoveTo { .. })
        ));
        assert!(!priority(&world, hero));
        push_kind(&mut world, 1, false, PendingHeroCommandKind::HoldPosition);
        drain_pending_moves(&mut world);
        assert!(priority(&world, hero));
        push_kind(&mut world, 1, false, PendingHeroCommandKind::Stop);
        drain_pending_moves(&mut world);
        assert!(world.read_storage::<HeroCommandQueue>().get(hero).is_some_and(|queue| queue.active.is_none()));
        assert!(!priority(&world, hero));
    }

    #[test]
    fn stop_command_cancels_windup_and_preserves_idle_cooldown() {
        let mut world = world_for_owner_tests();
        world.insert(AttackCancelFxQueue::default());
        let windup_hero = add_owned_hero(&mut world, 1, "Windup");
        let idle_hero = add_owned_hero(&mut world, 2, "Idle");
        let mut windup = TAttack::new(
            Fixed64::from_i32(10), Fixed64::from_i32(2), Fixed64::from_i32(100), Fixed64::from_i32(20),
        );
        let cooldown = windup.asd.v;
        let seq = windup.begin_attack_windup();
        windup.asd_count = Fixed64::from_i32(-1);
        let _ = world.write_storage::<TAttack>().insert(windup_hero, windup);
        let mut idle = TAttack::new(
            Fixed64::from_i32(10), Fixed64::from_i32(2), Fixed64::from_i32(100), Fixed64::from_i32(20),
        );
        idle.asd_count = Fixed64::from_raw(400);
        let idle_count = idle.asd_count;
        let _ = world.write_storage::<TAttack>().insert(idle_hero, idle);
        push_kind(&mut world, 1, false, PendingHeroCommandKind::Stop);
        push_kind(&mut world, 2, false, PendingHeroCommandKind::Stop);
        drain_pending_moves(&mut world);
        let windup = *world.read_storage::<TAttack>().get(windup_hero).unwrap();
        assert_eq!(windup.attack_phase, AttackSequencePhase::Idle);
        assert_eq!(windup.asd_count, cooldown);
        let idle = *world.read_storage::<TAttack>().get(idle_hero).unwrap();
        assert_eq!(idle.attack_phase, AttackSequencePhase::Idle);
        assert_eq!(idle.asd_count, idle_count);
        let fx = world.read_resource::<AttackCancelFxQueue>();
        assert_eq!(fx.pending.len(), 1);
        assert_eq!(fx.pending[0].entity_id, windup_hero.id());
        assert_eq!(fx.pending[0].phase, AttackCancelPhase::Windup);
        assert!(!fx.pending[0].impact_committed);
        assert_eq!(fx.pending[0].attack_seq, seq);
    }

    #[test]
    fn stop_command_backswing_keeps_committed_projectile() {
        let mut world = world_for_owner_tests();
        world.register::<Projectile>();
        world.insert(AttackCancelFxQueue::default());
        let hero = add_owned_hero(&mut world, 1, "Hero");
        let mut attack = TAttack::new(
            Fixed64::from_i32(10), Fixed64::from_i32(2), Fixed64::from_i32(100), Fixed64::from_i32(20),
        );
        attack.begin_attack_windup();
        attack.mark_attack_impact();
        attack.asd_count = Fixed64::from_raw(123);
        let _ = world.write_storage::<TAttack>().insert(hero, attack);
        let shot = Projectile {
            damage_stage: Default::default(),
            time_left: Fixed64::from_i32(5),
            owner: hero,
            target: None,
            tpos: omoba_sim::Vec2::new(Fixed64::from_i32(8), Fixed64::from_i32(9)),
            radius: Fixed64::ONE,
            msd: Fixed64::from_i32(12),
            damage_phys: Fixed64::from_i32(77),
            damage_magi: Fixed64::from_i32(3),
            damage_real: Fixed64::from_i32(1),
            damage_profile: 4,
            slow_factor: Fixed64::ZERO,
            slow_duration: Fixed64::ZERO,
            hit_radius: Fixed64::ZERO,
            stun_duration: Fixed64::ZERO,
            kind_id: 9,
            generation: 1,
        };
        let projectile = world.create_entity().with(shot).build();
        push_kind(&mut world, 1, false, PendingHeroCommandKind::Stop);
        drain_pending_moves(&mut world);
        let attack = *world.read_storage::<TAttack>().get(hero).unwrap();
        assert_eq!(attack.attack_phase, AttackSequencePhase::Idle);
        let projectiles = world.read_storage::<Projectile>();
        let kept = projectiles.get(projectile).unwrap();
        assert_eq!(kept.damage_phys, Fixed64::from_i32(77));
        assert_eq!(kept.damage_magi, Fixed64::from_i32(3));
        assert_eq!(kept.damage_real, Fixed64::from_i32(1));
        assert_eq!(kept.time_left, Fixed64::from_i32(5));
        assert_eq!(kept.owner, hero);
        assert_eq!(kept.kind_id, 9);
        assert_eq!(world.read_storage::<Projectile>().join().count(), 1);
        let fx = world.read_resource::<AttackCancelFxQueue>();
        assert_eq!(fx.pending.len(), 1);
        assert_eq!(fx.pending[0].phase, AttackCancelPhase::Backswing);
        assert!(fx.pending[0].impact_committed);
    }

    #[test]
    fn stop_command_rejects_dead_wrong_owner_and_queued() {
        let mut world = world_for_owner_tests();
        let hero = add_owned_hero(&mut world, 1, "Hero");
        seed_hold(&mut world, hero);
        push_kind(&mut world, 1, true, PendingHeroCommandKind::Stop);
        push_kind(&mut world, 99, false, PendingHeroCommandKind::Stop);
        drain_pending_moves(&mut world);
        assert!(held(&world, hero));
        world.insert(GamePause { is_paused: true });
        push_kind(&mut world, 1, false, PendingHeroCommandKind::Stop);
        drain_pending_moves(&mut world);
        assert!(held(&world, hero));
        {
            world.write_resource::<GamePause>().is_paused = false;
        }
        let _ = world.write_storage::<CProperty>().insert(hero, CProperty {
            hp: Fixed64::ZERO,
            mhp: Fixed64::from_i32(100),
            msd: Fixed64::ONE,
            def_physic: Fixed64::ZERO,
            def_magic: Fixed64::ZERO,
        });
        push_kind(&mut world, 1, false, PendingHeroCommandKind::Stop);
        drain_pending_moves(&mut world);
        assert!(held(&world, hero));
        {
            let mut properties = world.write_storage::<CProperty>();
            properties.get_mut(hero).unwrap().hp = Fixed64::from_i32(50);
        }
        push_kind(&mut world, 1, false, PendingHeroCommandKind::Stop);
        drain_pending_moves(&mut world);
        assert!(world.read_storage::<HeroCommandQueue>().get(hero).is_some_and(|queue| {
            queue.active.is_none() && queue.queued.is_empty()
        }));
        assert!(world.read_storage::<MoveTarget>().get(hero).is_none());
        assert!(!priority(&world, hero));
    }

    fn add_owned_tower(world: &mut World, player_id: u32) -> Entity {
        world
            .create_entity()
            .with(Tower::new())
            .with(Faction::new(FactionType::Player, 0))
            .with(PlayerOwner::new(player_id))
            .with(ScriptUnitTag {
                unit_id: "tower_dart".to_string(),
            })
            .build()
    }

    #[test]
    fn tower_target_priority_updates_only_for_owner() {
        let mut world = world_for_owner_tests();
        add_owned_hero(&mut world, 1, "Hero");
        add_owned_hero(&mut world, 2, "Hero");
        let tower = add_owned_tower(&mut world, 1);

        assert!(handle_tower_target_priority_from_input(
            &mut world,
            tower.id(),
            TowerTargetPriority::LowestHealth,
            2,
        )
        .is_err());
        assert_eq!(
            world
                .read_storage::<Tower>()
                .get(tower)
                .unwrap()
                .target_priority,
            TowerTargetPriority::First
        );

        handle_tower_target_priority_from_input(
            &mut world,
            tower.id(),
            TowerTargetPriority::HighestHealth,
            1,
        )
        .expect("owner may update priority");
        assert_eq!(
            world
                .read_storage::<Tower>()
                .get(tower)
                .unwrap()
                .target_priority,
            TowerTargetPriority::HighestHealth
        );
    }

    #[test]
    fn tower_sell_and_upgrade_reject_non_owner_before_state_change() {
        let mut world = world_for_owner_tests();
        let tower = add_owned_tower(&mut world, 2);

        assert!(handle_tower_sell_from_input(&mut world, tower.id(), 1).is_err());
        assert!(world.read_resource::<Vec<Outcome>>().is_empty());
        assert!(handle_tower_upgrade_from_input(&mut world, tower.id(), 0, 1, 1).is_err());
        assert_eq!(
            world
                .read_storage::<Tower>()
                .get(tower)
                .unwrap()
                .upgrade_levels,
            [0; 3]
        );
        let economy = world.read_resource::<PlayerEconomy>();
        assert_eq!(economy.balance(1), Some(1_000));
        assert_eq!(economy.balance(2), Some(1_000));
    }

    #[test]
    fn hero_free_upgrade_and_sell_use_owner_economy() {
        let mut world = world_for_owner_tests();
        let upgrades = TowerUpgradeRegistry::new();
        let upgrade_cost = upgrades.get("tower_dart", 0, 1).unwrap().cost;
        world.insert(upgrades);
        let mut templates = TowerTemplateRegistry::default();
        templates.insert(test_tower_template(200));
        world.insert(templates);
        let tower = add_owned_tower(&mut world, 1);

        handle_tower_upgrade_from_input(&mut world, tower.id(), 0, 1, 1)
            .expect("hero-free owner can upgrade");
        assert_eq!(
            world.read_resource::<PlayerEconomy>().balance(1),
            Some(1_000 - upgrade_cost)
        );

        handle_tower_sell_from_input(&mut world, tower.id(), 1).expect("hero-free owner can sell");
        let expected_refund =
            crate::runtime::TdEconomyRules::default().sell_refund(200 + upgrade_cost);
        assert_eq!(
            world.read_resource::<PlayerEconomy>().balance(1),
            Some(1_000 - upgrade_cost + expected_refund)
        );
        assert_eq!(
            world.read_resource::<PlayerEconomy>().balance(2),
            Some(1_000)
        );
        assert!(world.read_resource::<Vec<Outcome>>().iter().any(
            |outcome| matches!(outcome, Outcome::EntityRemoved { entity } if *entity == tower)
        ));
    }

    #[test]
    fn dart_range_upgrade_updates_effective_attack_range() {
        let mut world = world_for_owner_tests();
        world.insert(TowerUpgradeRegistry::new());
        let hero = add_owned_hero(&mut world, 1, "Hero");
        let tower = add_owned_tower(&mut world, 1);
        world
            .write_storage::<TAttack>()
            .insert(
                tower,
                TAttack::new(
                    Fixed64::from_i32(10),
                    Fixed64::from_i32(1),
                    Fixed64::from_i32(350),
                    Fixed64::from_i32(900),
                ),
            )
            .unwrap();

        handle_tower_upgrade_from_input(&mut world, tower.id(), 0, 1, 1)
            .expect("owner can buy dart path 0 level 1");

        let buff_store = world.read_resource::<BuffStore>();
        let stats = UnitStats::from_refs(&*buff_store, true);
        let attack = world.read_storage::<TAttack>();
        let range = stats
            .final_attack_range(attack.get(tower).unwrap().range.v, tower)
            .to_f32_for_render();
        assert_eq!(range, 400.0);
        assert_eq!(world.read_storage::<Gold>().get(hero).unwrap().0, 1_000);
        assert!(world.read_resource::<PlayerEconomy>().balance(1).unwrap() < 1_000);
    }

    #[test]
    fn boomerang_path_two_level_four_unlocks_active_ability() {
        let mut world = world_for_owner_tests();
        world.insert(TowerUpgradeRegistry::new());
        add_owned_hero(&mut world, 1, "Hero");
        world
            .write_resource::<PlayerEconomy>()
            .initialize(1, 10_000);
        let tower = world
            .create_entity()
            .with(Tower::new())
            .with(Faction::new(FactionType::Player, 0))
            .with(PlayerOwner::new(1))
            .with(ScriptUnitTag {
                unit_id: "tower_boomerang".to_string(),
            })
            .build();

        for _ in 0..4 {
            handle_tower_upgrade_from_input(&mut world, tower.id(), 1, 1, 1)
                .expect("owner can finish boomerang path two");
        }

        let towers = world.read_storage::<Tower>();
        let active = towers
            .get(tower)
            .and_then(|tower| tower.active_ability.as_ref())
            .expect("boomerang path two level four should unlock its active ability");
        assert_eq!(active.ability_id, "boomerang_turbo_charge");
    }

    /// E626: a replica (its team in DisclosedSummonerAuthority) moves only its own team's units by
    /// a predicted script; another team's unit waits for the authority's movement fact.
    #[test]
    fn a_replica_leaves_other_teams_units_to_the_authoritys_movement() {
        let mut world = World::new();
        world.register::<Pos>();
        world.register::<Faction>();
        let at = |x: i32| omoba_sim::Vec2::new(Fixed64::from_i32(x), Fixed64::ZERO);
        let ally = world.create_entity().with(Pos(at(0))).with(Faction::new(FactionType::Player, 1)).build();
        let enemy = world.create_entity().with(Pos(at(0))).with(Faction::new(FactionType::Enemy, 2)).build();
        handle_script_set_pos(&mut world, enemy, at(50));
        assert_eq!(world.read_storage::<Pos>().get(enemy).unwrap().0, at(50), "the authority moves every unit");
        world.insert(crate::runtime::summoner_transport::DisclosedSummonerAuthority(1));
        handle_script_set_pos(&mut world, ally, at(30));
        handle_script_set_pos(&mut world, enemy, at(90));
        assert_eq!(world.read_storage::<Pos>().get(ally).unwrap().0, at(30), "its own team's unit");
        assert_eq!(world.read_storage::<Pos>().get(enemy).unwrap().0, at(50), "another team's unit stays for the fact");
    }

    #[test]
    fn script_outcomes_apply_in_order() {
        let (mut world, entity) = world_for_script_outcome_tests();
        let pos = omoba_sim::Vec2::new(Fixed64::from_i32(5), Fixed64::from_i32(6));
        let facing = omoba_sim::Angle::from_degrees_i32(90);
        world.write_resource::<Vec<Outcome>>().extend([
            Outcome::ScriptSetAsdCount {
                entity,
                asd_count: Fixed64::from_raw(111),
            },
            Outcome::ScriptSetAsdCount {
                entity,
                asd_count: Fixed64::from_raw(222),
            },
            Outcome::ScriptSetPos { entity, pos },
            Outcome::ScriptSetFacing { entity, facing },
            Outcome::ScriptTowerFireFx {
                entity,
                dir_rad: 1.25,
            },
            Outcome::ScriptProjectile {
                basic_attack:false,source_missed:false,source_critical:false,
                pos,
                owner: entity,
                target: None,
                tpos: omoba_sim::Vec2::new(Fixed64::from_i32(10), Fixed64::from_i32(6)),
                radius: Fixed64::ZERO,
                msd: Fixed64::from_i32(900),
                damage_phys: Fixed64::from_i32(10),
                damage_magi: Fixed64::ZERO,
                damage_real: Fixed64::ZERO,
                damage_profile: AbiDamageProfile::NORMAL.bits(),
                slow_factor: Fixed64::ZERO,
                slow_duration: Fixed64::ZERO,
                hit_radius: Fixed64::ZERO,
                stun_duration: Fixed64::ZERO,
                kind_id: 0,
                generation: 0,
            },
        ]);

        let mut sink = crate::runtime::RuntimeEventVecSink::default();
        process_outcomes(&mut world, &mut sink).expect("script outcomes apply");

        assert_eq!(world.read_storage::<Pos>().get(entity).unwrap().0, pos);
        assert_eq!(
            world.read_storage::<Facing>().get(entity).unwrap().0,
            facing
        );
        assert_eq!(
            world
                .read_storage::<TAttack>()
                .get(entity)
                .unwrap()
                .asd_count,
            Fixed64::from_raw(222)
        );
        assert_eq!(
            (&world.entities(), &world.read_storage::<Projectile>())
                .join()
                .count(),
            1
        );
        assert_eq!(world.read_resource::<TowerFireFxQueue>().pending.len(), 1);
    }

    #[test]
    fn script_direct_damage_and_heal_match_adapter_semantics() {
        let (mut world, entity) = world_for_script_outcome_tests();
        let target = world
            .create_entity()
            .with(CProperty {
                hp: Fixed64::from_i32(30),
                mhp: Fixed64::from_i32(40),
                msd: Fixed64::ZERO,
                def_physic: Fixed64::ZERO,
                def_magic: Fixed64::ZERO,
            })
            .build();
        world.write_resource::<Vec<Outcome>>().extend([
            Outcome::ScriptDirectDamage {
                target,
                amount: Fixed64::from_i32(50),
            },
            Outcome::ScriptHeal {
                target,
                amount: Fixed64::from_i32(15),
            },
            Outcome::ScriptRemoveBuff {
                target: entity,
                buff_id: "missing".to_string(),
            },
        ]);

        let mut sink = crate::runtime::RuntimeEventVecSink::default();
        process_outcomes(&mut world, &mut sink).expect("damage and heal apply");

        assert_eq!(
            world.read_storage::<CProperty>().get(target).unwrap().hp,
            Fixed64::ZERO // Ordinary healing cannot reverse committed lethal damage.
        );
        let live=world.create_entity().with(CProperty {hp:Fixed64::from_i32(30),mhp:Fixed64::from_i32(40),
            msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO}).build();
        world.write_resource::<Vec<Outcome>>().extend([
            Outcome::ScriptDirectDamage {target:live,amount:Fixed64::from_i32(10)},
            Outcome::ScriptHeal {target:live,amount:Fixed64::from_i32(15)}]);
        process_outcomes(&mut world,&mut sink).expect("living target still heals normally");
        assert_eq!(world.read_storage::<CProperty>().get(live).unwrap().hp,Fixed64::from_i32(35));
    }

    fn world_for_tower_ability_cast_tests() -> (World, Entity) {
        let mut world = world_for_owner_tests();
        world.insert(TowerUpgradeRegistry::new());
        world.insert(GameMode::TowerDefense);
        world.insert(PlayerLives(100));
        world.insert(PendingTowerAbilityCastQueue::default());
        world.insert(PendingTowerAbilityActivationQueue::default());
        world.insert(TowerAbilityCastResult::default());
        world.insert(TowerAbilityCastResults::default());

        let tower = world
            .create_entity()
            .with(Tower {
                upgrade_levels: [0, 4, 0],
                active_ability: Some(TowerActiveAbilityState::ready("boomerang_turbo_charge")),
                ..Tower::new()
            })
            .with(Faction::new(FactionType::Player, 0))
            .with(PlayerOwner::new(7))
            .with(ScriptUnitTag {
                unit_id: "tower_boomerang".to_string(),
            })
            .build();
        (world, tower)
    }

    fn tower_ability_state_snapshot(world: &World, tower: Entity) -> serde_json::Value {
        serde_json::to_value(
            world
                .read_storage::<Tower>()
                .get(tower)
                .unwrap()
                .active_ability
                .as_ref()
                .unwrap(),
        )
        .unwrap()
    }

    #[test]
    fn tower_ability_cast_accepts_owned_unlocked_ready_tower() {
        let (mut world, tower) = world_for_tower_ability_cast_tests();

        assert!(handle_tower_ability_cast_from_input(
            &mut world,
            tower.id(),
            "boomerang_turbo_charge",
            7,
        )
        .is_ok());

        let towers = world.read_storage::<Tower>();
        let state = towers.get(tower).unwrap().active_ability.as_ref().unwrap();
        assert_eq!(state.cooldown_remaining, Fixed64::from_i32(10));
        assert_eq!(state.active_remaining, Fixed64::from_i32(5));
        assert_eq!(state.activation_serial, 1);
        drop(towers);
        let callbacks = world.read_resource::<PendingTowerAbilityActivationQueue>();
        assert_eq!(callbacks.requests.len(), 1);
        assert_eq!(callbacks.requests[0].entity, tower);
    }

    #[test]
    fn tower_ability_cast_rejections_preserve_state() {
        for expected in ["not_owner", "tower_missing", "ability_mismatch"] {
            let (mut world, tower) = world_for_tower_ability_cast_tests();
            let (tower_id, ability_id, requester) = match expected {
                "not_owner" => (tower.id(), "boomerang_turbo_charge", 8),
                "tower_missing" => (u32::MAX, "boomerang_turbo_charge", 7),
                "ability_mismatch" => (tower.id(), "wrong_ability", 7),
                _ => unreachable!(),
            };
            let before = tower_ability_state_snapshot(&world, tower);
            let error =
                handle_tower_ability_cast_from_input(&mut world, tower_id, ability_id, requester)
                    .unwrap_err();
            assert_eq!(error.to_string(), expected);
            assert_eq!(tower_ability_state_snapshot(&world, tower), before);
        }
    }

    #[test]
    fn tower_ability_cast_locked_cooldown_and_game_ended_preserve_state() {
        for expected in ["ability_locked", "cooldown_active", "game_ended"] {
            let (mut world, tower) = world_for_tower_ability_cast_tests();
            match expected {
                "ability_locked" => {
                    world
                        .write_storage::<Tower>()
                        .get_mut(tower)
                        .unwrap()
                        .upgrade_levels = [0; 3];
                }
                "cooldown_active" => {
                    world
                        .write_storage::<Tower>()
                        .get_mut(tower)
                        .unwrap()
                        .active_ability
                        .as_mut()
                        .unwrap()
                        .cooldown_remaining = Fixed64::ONE;
                }
                "game_ended" => *world.write_resource::<PlayerLives>() = PlayerLives(0),
                _ => unreachable!(),
            }
            let before = tower_ability_state_snapshot(&world, tower);
            let error = handle_tower_ability_cast_from_input(
                &mut world,
                tower.id(),
                "boomerang_turbo_charge",
                7,
            )
            .unwrap_err();
            assert_eq!(error.to_string(), expected);
            assert_eq!(tower_ability_state_snapshot(&world, tower), before);
        }
    }

    #[test]
    fn tower_ability_cast_drain_records_every_processed_result_serial() {
        let (mut world, tower) = world_for_tower_ability_cast_tests();
        {
            let mut queue = world.write_resource::<PendingTowerAbilityCastQueue>();
            queue.requests.push(crate::comp::PendingTowerAbilityCast {
                tower_entity_id: u32::MAX,
                ability_id: "boomerang_turbo_charge".to_string(),
                owner_pid: 7,
            });
            queue.requests.push(crate::comp::PendingTowerAbilityCast {
                tower_entity_id: tower.id(),
                ability_id: "boomerang_turbo_charge".to_string(),
                owner_pid: 7,
            });
        }

        drain_pending_tower_ability_casts(&mut world);

        let result = world.read_resource::<TowerAbilityCastResult>();
        assert_eq!(result.result_serial, 2);
        assert!(result.accepted);
        assert_eq!(result.player_id, 7);
        assert_eq!(result.tower_entity_id, tower.id());
        assert_eq!(result.reason, "");
    }

    #[test]
    fn tower_ability_cast_drain_retains_latest_result_for_each_player() {
        let (mut world, _) = world_for_tower_ability_cast_tests();
        {
            let mut queue = world.write_resource::<PendingTowerAbilityCastQueue>();
            queue.requests.push(crate::comp::PendingTowerAbilityCast {
                tower_entity_id: u32::MAX,
                ability_id: "ability_seven".to_string(),
                owner_pid: 7,
            });
            queue.requests.push(crate::comp::PendingTowerAbilityCast {
                tower_entity_id: u32::MAX - 1,
                ability_id: "ability_eight".to_string(),
                owner_pid: 8,
            });
        }

        drain_pending_tower_ability_casts(&mut world);

        let results = world.read_resource::<TowerAbilityCastResults>();
        assert_eq!(results.latest_by_player.len(), 2);
        assert_eq!(results.latest_by_player[&7].ability_id, "ability_seven");
        assert_eq!(results.latest_by_player[&7].result_serial, 1);
        assert_eq!(results.latest_by_player[&8].ability_id, "ability_eight");
        assert_eq!(results.latest_by_player[&8].result_serial, 2);
    }

    #[test]
    fn projectile_hit_outcome_queues_provenance_aware_script_event() {
        let (mut world, source) = world_for_script_outcome_tests();
        let target = world.create_entity().build();
        let hit = Outcome::ProjectileHit {source,target,kind_id:41,generation:2};
        let fact = observable_fact_from_outcome(&hit,17,3).unwrap();
        assert_eq!(fact.key.fact_kind,crate::runtime::FactKind::ProjectileImpact);
        assert_eq!(fact.fact,crate::runtime::ObservableFact::ProjectileImpact {
            target:crate::runtime::canonical_entity_id(target)});
        let removed = Outcome::Death {ent:source, pos:Default::default()};
        assert!(!matches!(observable_fact_from_outcome(&removed,17,4).unwrap().fact,
            crate::runtime::ObservableFact::ProjectileImpact {..}));
        world
            .write_resource::<Vec<Outcome>>()
            .push(Outcome::ProjectileHit {
                source,
                target,
                kind_id: 41,
                generation: 2,
            });

        let mut sink = crate::runtime::RuntimeEventVecSink::default();
        process_outcomes(&mut world, &mut sink).expect("projectile hit outcome applies");

        let facts = world.read_resource::<crate::runtime::ObservableFactBuffer>().drain_ordered().unwrap();
        assert_eq!(facts.len(),1);
        assert_eq!(facts[0].key.tick,7);
        assert_eq!(facts[0].fact,crate::runtime::ObservableFact::ProjectileImpact {
            target:crate::runtime::canonical_entity_id(target)});

        let events = world.write_resource::<ScriptEventQueue>().drain();
        assert!(matches!(
            events.as_slice(),
            [ScriptEvent::ProjectileHit {
                attacker,
                victim,
                kind_id: 41,
                generation: 2,
                origin: None,
            }] if *attacker == source && *victim == target
        ));
    }
    /// E582: a replica replaying a hero life's learn hooks keeps the cooldowns the disclosure gave
    /// it (a hook restarting a spawn cooldown, C19); the authority keeps what its hooks did.
    #[test]
    fn a_replicas_replayed_learn_hooks_leave_cooldowns_as_disclosed() {
        for replica in [true, false] {
            let mut world = World::new();
            world.register::<Hero>(); world.register::<CProperty>();
            world.insert(ScriptEventQueue::default());
            if replica { world.insert(crate::runtime::filtered_specs::DisclosedAuthorityCombatTargets::default()); }
            let mut hero = Hero::default();
            hero.abilities = vec!["c19_surprise_raid".into()];
            hero.ability_levels.insert("c19_surprise_raid".into(), 1);
            hero.start_cooldown("c19_surprise_raid", Fixed64::from_i32(16));
            let unit = world.create_entity().with(hero)
                .with(CProperty { hp: Fixed64::from_i32(100), mhp: Fixed64::from_i32(100), msd: Fixed64::ZERO,
                    def_physic: Fixed64::ZERO, def_magic: Fixed64::ZERO }).build();
            relearn_life_ranks(&mut world);
            assert_eq!(world.read_resource::<ScriptEventQueue>().len(), 1, "the hook replays on both");
            // the replayed on_learn restarts the spawn cooldown
            world.write_storage::<Hero>().get_mut(unit).unwrap().start_cooldown("c19_surprise_raid", Fixed64::from_i32(30));
            restore_relearn_cooldowns(&mut world);
            let left = world.read_storage::<Hero>().get(unit).unwrap().get_cooldown("c19_surprise_raid");
            assert_eq!(left, Fixed64::from_i32(if replica { 16 } else { 30 }));
        }
    }

    /// A hero cast that ended without its effect this tick commits the caster's cooldown of it as
    /// it stands (none: zero remaining), once; an older tick's row commits nothing (E567).
    #[test]
    fn a_failed_cast_commits_the_casters_cooldown_at_the_end_of_the_tick() {
        let mut world = World::new();
        world.register::<Hero>(); world.register::<CProperty>();
        world.insert(crate::runtime::ObservableFactBuffer::default());
        world.insert(Tick(7));
        let mut hero = Hero::default();
        hero.abilities = vec!["a09_q".into(), "a09_lignify".into()];
        let caster = world.create_entity().with(hero).build();
        let mut windups = super::super::cast_windup::AbilityWindups::default();
        windups.failed_ability(7, caster, "a09_lignify".into());
        windups.failed_ability(7, caster, "a09_lignify".into());
        world.insert(windups);
        emit_failed_cast_cooldowns(&mut world);
        let cooldowns: Vec<_> = world.read_resource::<crate::runtime::ObservableFactBuffer>().drain_ordered().unwrap().into_iter()
            .filter_map(|fact| match fact.fact {
                crate::runtime::ObservableFact::CommittedCooldown { source, slot, remaining_raw } => Some((source, slot, remaining_raw)),
                _ => None,
            }).collect();
        assert_eq!(cooldowns, vec![(crate::runtime::canonical_entity_id(caster), 1, 0)]);
        world.write_resource::<super::super::cast_windup::AbilityWindups>().failed_ability(6, caster, "a09_lignify".into());
        world.write_resource::<Tick>().0 = 8;
        emit_failed_cast_cooldowns(&mut world);
        assert!(world.read_resource::<crate::runtime::ObservableFactBuffer>().drain_ordered().unwrap().is_empty());
    }

    /// A script's cooldown change (v3 modify_cooldown set, 原作 A12T) is committed at the end of
    /// the tick as it stands, once, without counting as a failed cast (E602).
    #[test]
    fn a_scripted_cooldown_change_is_committed_at_the_end_of_the_tick() {
        let mut world = World::new();
        world.register::<Hero>(); world.register::<CProperty>();
        world.insert(crate::runtime::ObservableFactBuffer::default());
        world.insert(Tick(7));
        world.insert(super::super::cast_windup::AbilityWindups::default());
        let anyone = world.create_entity().build();
        world.insert(crate::runtime::native::moba_match::stop_command_match(anyone, crate::runtime::MobaMatchPhase::Playing));
        let mut hero = Hero::default();
        hero.abilities = vec!["a12_q".into(), "a12_awe_t".into()];
        hero.start_cooldown("a12_awe_t", Fixed64::from_i32(7));
        let caster = world.create_entity().with(hero).build();
        assert!(ScriptedCooldowns::record(&mut world, caster, "a12_awe_t"));
        emit_failed_cast_cooldowns(&mut world);
        let cooldowns: Vec<_> = world.read_resource::<crate::runtime::ObservableFactBuffer>().drain_ordered().unwrap().into_iter()
            .filter_map(|fact| match fact.fact {
                crate::runtime::ObservableFact::CommittedCooldown { source, slot, remaining_raw } => Some((source, slot, remaining_raw)),
                _ => None,
            }).collect();
        assert_eq!(cooldowns, vec![(crate::runtime::canonical_entity_id(caster), 1, Fixed64::from_i32(7).raw())]);
        assert!(world.try_fetch::<FailedCasts>().is_none_or(|failed| failed.0.is_empty()), "not a failed cast");
        world.write_resource::<Tick>().0 = 8;
        emit_failed_cast_cooldowns(&mut world);
        assert!(world.read_resource::<crate::runtime::ObservableFactBuffer>().drain_ordered().unwrap().is_empty(), "committed once");
    }

    /// An HP change no committed path reported (here a direct write, as a restore under its own
    /// buff id or spell lifesteal makes) is reported at the end of the tick; vitals the tick already
    /// committed and unchanged bodies are not repeated (E551).
    #[test]
    fn the_end_of_a_tick_reports_hp_no_committed_path_reported() {
        let mut world = World::new();
        world.register::<CProperty>(); world.register::<Hero>();
        world.insert(crate::runtime::ObservableFactBuffer::default());
        world.insert(Tick(1));
        let body = |hp: i32| CProperty { hp: Fixed64::from_i32(hp), mhp: Fixed64::from_i32(650),
            msd: Fixed64::ZERO, def_physic: Fixed64::ZERO, def_magic: Fixed64::ZERO };
        let creep = world.create_entity().with(body(434)).build();
        let other = world.create_entity().with(body(650)).build();
        let reported = |world: &mut World| -> Vec<(u64, i64)> {
            world.read_resource::<crate::runtime::ObservableFactBuffer>().drain_ordered().unwrap().into_iter()
                .filter_map(|fact| match fact.fact {
                    crate::runtime::ObservableFact::CommittedVitals { source, hp_raw, .. } => Some((source, hp_raw)),
                    _ => None,
                }).collect()
        };
        // First sight: recorded, not reported (the baseline carries it).
        emit_changed_vitals(&mut world);
        assert!(reported(&mut world).is_empty());
        // A heal outside the outcome batch's marking.
        world.write_resource::<Tick>().0 = 2;
        world.write_storage::<CProperty>().get_mut(creep).unwrap().hp = Fixed64::from_raw(452866);
        emit_changed_vitals(&mut world);
        assert_eq!(reported(&mut world), vec![(crate::runtime::canonical_entity_id(creep), 452866)]);
        // Committed in the tick already: not repeated; an unchanged body stays silent.
        world.write_resource::<Tick>().0 = 3;
        world.write_storage::<CProperty>().get_mut(other).unwrap().hp = Fixed64::from_i32(600);
        emit_committed_vitals(&mut world, [other]);
        assert_eq!(reported(&mut world).len(), 1);
        emit_changed_vitals(&mut world);
        assert!(reported(&mut world).is_empty());
    }
}

pub fn handle_tower_ability_cast_from_input(
    world: &mut World,
    tower_entity_id: u32,
    ability_id: &str,
    owner_pid: u32,
) -> Result<(), failure::Error> {
    let target = {
        let entities = world.entities();
        let towers = world.read_storage::<Tower>();
        let tags = world.read_storage::<ScriptUnitTag>();
        (&entities, &towers)
            .join()
            .find(|(entity, _)| entity.id() == tower_entity_id)
            .map(|(entity, tower)| {
                (
                    entity,
                    tower.upgrade_levels,
                    tags.get(entity).map(|tag| tag.unit_id.clone()),
                )
            })
    }
    .ok_or_else(|| failure::err_msg("tower_missing"))?;
    let (target_entity, levels, unit_id) = target;

    let owns_tower = world
        .read_storage::<PlayerOwner>()
        .get(target_entity)
        .is_some_and(|owner| owner.player_id == owner_pid);
    if !owns_tower {
        return Err(failure::err_msg("not_owner"));
    }

    let unlocked = unit_id.as_deref().and_then(|unit_id| {
        let registry = world.read_resource::<TowerUpgradeRegistry>();
        levels
            .iter()
            .enumerate()
            .filter(|(_, level)| **level >= 4)
            .find_map(|(path, _)| {
                registry
                    .get(unit_id, path as u8, 4)
                    .and_then(|def| def.active_ability.clone())
            })
    });
    let def = unlocked.ok_or_else(|| failure::err_msg("ability_locked"))?;

    let state_snapshot = world
        .read_storage::<Tower>()
        .get(target_entity)
        .and_then(|tower| tower.active_ability.as_ref())
        .map(|state| (state.ability_id.clone(), state.cooldown_remaining));
    let Some((state_ability_id, cooldown_remaining)) = state_snapshot else {
        return Err(failure::err_msg("ability_locked"));
    };
    if def.ability_id != ability_id || state_ability_id != ability_id {
        return Err(failure::err_msg("ability_mismatch"));
    }
    if cooldown_remaining > Fixed64::ZERO {
        return Err(failure::err_msg("cooldown_active"));
    }

    let game_ended = world.read_resource::<crate::comp::GameMode>().is_td()
        && world.read_resource::<crate::comp::PlayerLives>().0 <= 0;
    if game_ended {
        return Err(failure::err_msg("game_ended"));
    }

    let activation_serial = {
        let mut towers = world.write_storage::<Tower>();
        let state = towers
            .get_mut(target_entity)
            .and_then(|tower| tower.active_ability.as_mut())
            .ok_or_else(|| failure::err_msg("ability_locked"))?;
        state
            .activate(
                def.cooldown,
                def.duration,
                def.pulse_interval,
                def.pulse_count,
            )
            .map_err(|_| failure::err_msg("cooldown_active"))?;
        state.activation_serial
    };
    world
        .write_resource::<PendingTowerAbilityActivationQueue>()
        .requests
        .push(PendingTowerAbilityActivation {
            entity: target_entity,
            ability_id: ability_id.to_string(),
            activation_serial,
        });
    Ok(())
}

pub fn drain_pending_tower_ability_casts(world: &mut World) {
    let drained = {
        let mut queue = world.write_resource::<PendingTowerAbilityCastQueue>();
        std::mem::take(&mut queue.requests)
    };
    for request in drained {
        let outcome = handle_tower_ability_cast_from_input(
            world,
            request.tower_entity_id,
            &request.ability_id,
            request.owner_pid,
        );
        let reason = outcome
            .as_ref()
            .err()
            .map(ToString::to_string)
            .unwrap_or_default();
        let next_serial = world
            .read_resource::<TowerAbilityCastResult>()
            .result_serial
            .wrapping_add(1);
        let next_result = TowerAbilityCastResult {
            player_id: request.owner_pid,
            tower_entity_id: request.tower_entity_id,
            ability_id: request.ability_id,
            accepted: outcome.is_ok(),
            reason,
            result_serial: next_serial,
        };
        *world.write_resource::<TowerAbilityCastResult>() = next_result.clone();
        world
            .write_resource::<TowerAbilityCastResults>()
            .latest_by_player
            .insert(next_result.player_id, next_result);
    }
}

pub(crate) fn acknowledge_tower_ability_pulse(
    world: &mut World,
    entity: Entity,
    ability_id: &str,
    activation_serial: u32,
    consumed: bool,
) -> bool {
    let mut towers = world.write_storage::<Tower>();
    let Some(state) = towers
        .get_mut(entity)
        .and_then(|tower| tower.active_ability.as_mut())
        .filter(|state| {
            state.ability_id == ability_id && state.activation_serial == activation_serial
        })
    else {
        return false;
    };
    state.acknowledge_pulse(consumed);
    true
}

pub(crate) fn cancel_tower_active_ability(
    world: &mut World,
    entity: Entity,
    ability_id: &str,
    activation_serial: u32,
) -> bool {
    let mut towers = world.write_storage::<Tower>();
    let Some(state) = towers
        .get_mut(entity)
        .and_then(|tower| tower.active_ability.as_mut())
        .filter(|state| {
            state.ability_id == ability_id && state.activation_serial == activation_serial
        })
    else {
        return false;
    };
    let was_active = state.active_remaining > Fixed64::ZERO
        || state.pulses_remaining > 0
        || state.pending_due > 0
        || state.opportunity_outstanding;
    state.active_remaining = Fixed64::ZERO;
    state.pulse_accumulator = Fixed64::ZERO;
    state.pulses_remaining = 0;
    state.pending_due = 0;
    state.opportunity_outstanding = false;
    was_active
}

fn handle_add_buff(
    world: &mut World,
    target: Entity,
    buff_id: String,
    duration: Fixed64,
    payload: super::ability_runtime::payload::Payload,
) -> Result<(), failure::Error> {
    if plain_buff(&buff_id, &payload) {
        world.write_resource::<BuffStore>().add(target, &buff_id, duration, payload);
        return Ok(());
    }
    // Orb markers are only stored for a learned orb on its own caster.
    if (payload.get(super::attack_orb::KEY).is_some() || buff_id.starts_with("attack_orb:"))
        && !super::attack_orb::admitted(world,target,&buff_id,&payload,None) {
        return Ok(());
    }
    if payload.get(super::ally_cleanse::KEY).is_some() || buff_id==super::ally_cleanse::BUFF {
        super::ally_cleanse::apply(world,target,&buff_id,duration,&payload);
        return Ok(());
    }
    if buff_id==super::ally_cleanse::SELF_SLOW_BUFF {
        super::ally_cleanse::apply_self_slow(world,target,&payload);
        return Ok(());
    }
    // v3 create_unit.overrides (unit_overrides): a one-shot envelope on a summon spawned this tick.
    if buff_id==super::unit_overrides::BUFF {
        super::unit_overrides::apply(world,target,&payload);
        return Ok(());
    }
    // v3 create_illusion (illusion.rs): a one-shot envelope on an `illusion` summon spawned this tick.
    if buff_id==super::illusion::BUFF {
        if let Some(of)=super::illusion::apply(world,target,&payload) {refold_copied_health_bonus(world,of,target);}
        return Ok(());
    }
    // v3 `kill` (script_kill): a one-shot envelope, never stored.
    if buff_id==super::script_kill::BUFF {
        super::script_kill::apply(world,target,&payload);
        return Ok(());
    }
    // v3 aura emitters (aura.rs) are stored only in their exact shape.
    if (payload.get(super::aura::KEY).is_some() || buff_id.starts_with(super::aura::PREFIX))
        && !super::aura::admitted(world,target,&buff_id,duration,&payload) {
        return Ok(());
    }
    // v3 state `magic_immune` (a status's state buff): strong dispel, then the immunity status.
    if buff_id==super::magic_immunity::BUFF {
        super::magic_immunity::grant_state(world,target,duration,&payload);
        return Ok(());
    }
    // A per-owner summon limit (E418): settled at once, never stored; the summons it retires leave.
    if payload.get(super::summon_owner_cap::LIMIT_KEY).is_some() || buff_id==super::summon_owner_cap::LIMIT_BUFF {
        let retired=super::summon_owner_cap::apply_limit(world,target,&buff_id,&payload);
        world.write_resource::<Vec<Outcome>>().extend(retired.into_iter().map(|entity|Outcome::EntityRemoved {entity}));
        return Ok(());
    }
    // Hero component commands of generated scripts (hero_command): settled at once, never stored.
    if payload.get(super::hero_command::KEY).is_some() || buff_id==super::hero_command::BUFF {
        super::hero_command::apply(world,target,&buff_id,&payload);
        return Ok(());
    }
    if payload.get(super::mana_drain::KEY).is_some() || buff_id==super::mana_drain::BUFF {
        super::mana_drain::apply(world,target,&buff_id,duration,&payload);
        return Ok(());
    }
    // v3 burn_mana: removes mana only (the document deals its own damage); never stored as a buff.
    if payload.get(super::mana_burn::KEY).is_some() || buff_id==super::mana_burn::BUFF {
        super::mana_burn::apply(world,target,&buff_id,duration,&payload);
        return Ok(());
    }
    // v3 set_ability_active / swap_abilities: never stored as the packet itself.
    // v3 redirect_motion (E586): a one-shot turn of the unit's running motion, never a stored row.
    if buff_id==super::forced_motion::REDIRECT_BUFF || payload.get(super::forced_motion::REDIRECT_KEY).is_some() {
        super::forced_motion::redirect(world,target,&payload);
        return Ok(());
    }
    if buff_id==super::ability_slots::ACTIVE_BUFF || buff_id==super::ability_slots::SWAP_BUFF || buff_id==super::ability_slots::SLOT_BUFF
        || payload.get(super::ability_slots::ACTIVE_KEY).is_some() || payload.get(super::ability_slots::SWAP_KEY).is_some()
        || payload.get(super::ability_slots::SLOT_KEY).is_some() {
        super::ability_slots::apply(world,target,&buff_id,duration,&payload);
        return Ok(());
    }
    // v3 set_mana: never stored as a buff.
    if payload.get(super::mana_burn::SET_KEY).is_some() || buff_id==super::mana_burn::SET_BUFF {
        super::mana_burn::apply_set(world,target,&buff_id,duration,&payload);
        return Ok(());
    }
    // Taunt: stored as the status, then the hero victim is ordered to attack its taunter.
    if buff_id==super::taunt::BUFF && payload.get(super::taunt::KEY).is_some() {
        world.write_resource::<BuffStore>().add(target,&buff_id,duration,payload.clone());
        if world.read_resource::<BuffStore>().has(target,&buff_id) {super::taunt::order(world,target,&payload);}
        return Ok(());
    }
    // Mind control: stored as the status, then the holder joins its controller's team (mind_control.rs).
    if buff_id==super::mind_control::BUFF && payload.get(super::mind_control::KEY).is_some() {
        world.write_resource::<BuffStore>().add(target,&buff_id,duration,payload.clone());
        if world.read_resource::<BuffStore>().has(target,&buff_id) {super::mind_control::take(world,target,&payload);}
        return Ok(());
    }
    // v3 status.forced_move (E464): stored as the status's row, then a hero holder is ordered there.
    if payload.get(super::forced_move::KEY).is_some() {
        if !buff_id.ends_with(super::forced_move::SUFFIX) || super::forced_move::destination(&payload).is_none() {return Ok(());}
        world.write_resource::<BuffStore>().add(target,&buff_id,duration,payload.clone());
        if world.read_resource::<BuffStore>().has(target,&buff_id) {super::forced_move::order(world,target,&payload);}
        return Ok(());
    }
    // v3 modify_attack (on_attack_windup): the attack in windup crits (rules::attack); never stored.
    if payload.get(super::rules::attack::MODIFY_KEY).is_some() || buff_id==super::rules::attack::MODIFY_BUFF {
        super::rules::attack::modify_attack(world,target,&buff_id,duration,&payload);
        return Ok(());
    }
    // v3 status.absorb: the absorb row of a status (absorb.rs); never stored as the packet itself.
    if payload.get(super::absorb::KEY).is_some() || buff_id==super::absorb::BUFF {
        super::absorb::apply(world,target,&buff_id,duration,&payload);
        return Ok(());
    }
    // v3 remove_status of one independent instance (the earliest): never stored.
    if payload.get(super::dispel::REMOVE_INSTANCE_KEY).is_some() || buff_id==super::dispel::REMOVE_INSTANCE_BUFF {
        if let Some(id)=super::dispel::remove_instance_spec(&buff_id,duration,&payload) {super::dispel::remove_earliest_instance(world,target,&id);}
        return Ok(());
    }
    // v3 remove_status by filters (dispel / team_of_source / states / except / limit): never stored.
    if payload.get(super::dispel::PURGE_KEY).is_some() || buff_id==super::dispel::PURGE_BUFF {
        if let Some(spec)=super::dispel::PurgeSpec::from_payload(&buff_id,duration,&payload) {super::dispel::purge(world,target,&spec);}
        return Ok(());
    }
    // Script gold grant or charge (v3 give_gold / take_gold): never stored as a buff.
    if payload.get(super::script_gold::KEY).is_some() || buff_id==super::script_gold::BUFF {
        super::script_gold::apply(world,target,&buff_id,duration,&payload);
        return Ok(());
    }
    if payload.get(super::forced_motion::KEY).is_some() || buff_id==super::forced_motion::BUFF {
        super::forced_motion::apply(world,target,&buff_id,duration,&payload);
        return Ok(());
    }
    // v3 modify_base_stat (E523): a hero's base attribute, never stored as a buff.
    if payload.get(super::attributes::BASE_STAT_KEY).is_some() || buff_id==super::attributes::BASE_STAT_BUFF {
        super::attributes::apply_base_stat(world,target,&buff_id,&payload);
        return Ok(());
    }
    // v3 impulse (E514): a decaying velocity on the unit, never stored as a buff.
    if payload.get(super::impulse::KEY).is_some() || buff_id==super::impulse::BUFF {
        super::impulse::apply(world,target,&buff_id,&payload);
        return Ok(());
    }
    // Blink landing request: settles a legal position and facing, never stored as a buff.
    if payload.get(super::blink_landing::KEY).is_some() || buff_id==super::blink_landing::BUFF {
        super::blink_landing::apply(world,target,&buff_id,duration,&payload);
        return Ok(());
    }
    // Pickup request (E243): queued on the authority, never stored as a buff.
    if payload.get(super::pickup::KEY).is_some() || buff_id==super::pickup::BUFF {
        super::pickup::request(world,target,&payload);
        return Ok(());
    }
    // Tree cut request (E242): queued on the authority, never stored as a buff.
    if payload.get(super::tree_cut::KEY).is_some() || buff_id==super::tree_cut::BUFF {
        super::tree_cut::request(world,&payload);
        return Ok(());
    }
    // Launch envelope: opens a team vision zone, never stored as a buff.
    if payload.get(super::reveal_zone::KEY).is_some() || buff_id==super::reveal_zone::BUFF {
        super::reveal_zone::apply(world,target,&buff_id,duration,&payload);
        return Ok(());
    }
    // Aura emitter (E173): stored on its own live caster only; settle_item_auras pulses it.
    if payload.get(super::aura_emitter::KEY).is_some() || buff_id.starts_with(super::aura_emitter::PREFIX) {
        if super::aura_emitter::admitted(world,target,&buff_id,duration,&payload,None).is_some() {
            world.write_resource::<BuffStore>().add(target,&buff_id,duration,payload);
        }
        return Ok(());
    }
    // Hit envelope: one stack of the caster buff's stacking rule, never stored itself.
    if payload.get(super::hit_stack::APPLY_KEY).is_some() || buff_id==super::hit_stack::APPLY_BUFF {
        super::hit_stack::apply(world,target,&buff_id,&payload);
        return Ok(());
    }
    if payload.get(super::ally_area_buff::KEY).is_some() || buff_id==super::ally_area_buff::BUFF {
        if let Some(spec)=super::ally_area_buff::admitted(world,target,&buff_id,duration,&payload,None) {
            let stats=super::ally_area_buff::buff_payload(&spec);
            for ally in super::ally_area_buff::targets(world,&spec) {
                world.write_resource::<BuffStore>().add(ally,&spec.buff,spec.seconds,stats.clone());
            }
        }
        return Ok(());
    }
    // v3 set_base_max_hp (E563): a non-hero body's base maximum, never a stored row.
    if buff_id==super::base_max_hp::BUFF {
        super::base_max_hp::apply(world,target,&payload);
        return Ok(());
    }
    // v3 give_item / remove_item (E561): an inventory change, never a stored row.
    if payload.get(super::item_grant::KEY).is_some() || buff_id==super::item_grant::BUFF {
        super::item_grant::apply(world,target,&buff_id,&payload);
        return Ok(());
    }
    if payload.get(super::ally_area_restore::KEY).is_some() || buff_id==super::ally_area_restore::BUFF {
        if let Some(spec)=super::ally_area_restore::admitted(world,target,&buff_id,duration,&payload,None) {
            if spec.direct {super::ally_area_restore::apply_direct(world,&spec);}
            else {for (ally,amount) in super::ally_area_restore::heals(world,&spec) {handle_script_heal(world,ally,amount);}}
            super::ally_area_restore::restore_mana(world,&spec);
        }
        return Ok(());
    }
    if payload.get(super::ally_shield::KEY).is_some() {
        super::ally_shield::apply(world,target,&buff_id,duration,&payload);
        return Ok(());
    }
    if payload.get(super::ability_runtime::damage_zone::KEY).is_some() {
        let Some(zone)=super::ability_runtime::damage_zone::DamageZoneSpec::from_payload(&payload)else{return Ok(());};
        if !zone_pulse_settlement::admit_zone(world,target,&buff_id,duration,&payload){return Ok(());}
        if zone.independent {
            let Some(mut origin)=super::moba_match::capture_projectile_origin(world,target)else{return Ok(());};
            origin.script=None;
            let faction=world.read_storage::<Faction>().get(target).cloned().expect("checked zone faction");
            world.write_resource::<BuffStore>().schedule_independent_zone(target,&buff_id,duration,zone,origin,faction);
            return Ok(());
        }
    }
    world
        .write_resource::<BuffStore>()
        .add(target, &buff_id, duration, payload);
    Ok(())
}

fn w16_trace(world: &World) -> bool {
    static ENABLED: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ENABLED.get_or_init(|| std::env::var_os("OM_W16_JOURNAL").as_deref() == Some(std::ffi::OsStr::new("1")))
        && world.has_value::<crate::runtime::MobaMatch>()
        && !world.has_value::<crate::runtime::filtered_specs::DisclosedAuthorityCombatTargets>()
}

fn handle_creep_leaked(
    world: &mut World,
    events: &mut impl RuntimeEventSink,
    entity: Entity,
) -> Result<(), failure::Error> {
    let leak_value = world
        .read_storage::<Creep>()
        .get(entity)
        .and_then(|creep| creep.td_layer.as_ref())
        .map(|state| state.remaining_leak_value.min(i32::MAX as u32) as i32)
        .unwrap_or(1)
        .max(0);
    let (previous, remaining) = {
        let mut lives = world.write_resource::<crate::runtime::comp::PlayerLives>();
        let previous = lives.0;
        lives.0 = apply_td_life_loss(lives.0, leak_value);
        (previous, lives.0)
    };
    log::debug!(
        "creep leaked; leak_value={} lives={} entity={:?}",
        leak_value,
        remaining,
        entity
    );
    if previous <= 0 {
        return Ok(());
    }
    events.emit(game_lives_event(remaining));
    if remaining <= 0 {
        events.emit(game_end_event(
            "defeat",
            json!({ "result": "defeat", "reason": "lives_depleted" }),
        ));
        log::warn!("TD mode: player lives depleted");
    }
    Ok(())
}

fn apply_td_life_loss(lives: i32, leak_value: i32) -> i32 {
    lives.saturating_sub(leak_value.max(0)).max(0)
}

fn handle_projectile_directional(
    world: &mut World,
    pos: omoba_sim::Vec2,
    source: Option<Entity>,
    end_pos: omoba_sim::Vec2,
) -> Result<(), failure::Error> {
    let source_entity =
        source.ok_or_else(|| failure::err_msg("ProjectileDirectional missing source"))?;
    let (msd, atk_phys) = {
        let attacks = world.read_storage::<TAttack>();
        let attack = attacks
            .get(source_entity)
            .ok_or_else(|| failure::err_msg("Source attack properties not found"))?;
        (attack.bullet_speed, attack.atk_physic.v)
    };

    let initial_dist = (end_pos - pos).length();
    let flight_time_s = if msd.to_f32_for_render() > 0.0 {
        (initial_dist.to_f32_for_render() / msd.to_f32_for_render()).max(0.01)
    } else {
        0.01
    };
    let safety_time_left =
        Fixed64::from_raw(((flight_time_s * 1.5 + 0.5) * omoba_sim::fixed::SCALE as f32) as i64);

    let projectile = world
        .create_entity()
        .with(Pos(pos))
        .with(Projectile {
            damage_stage: crate::runtime::comp::DamageStage::Raw,
            time_left: safety_time_left,
            owner: source_entity,
            tpos: end_pos,
            target: None,
            radius: Fixed64::ZERO,
            msd,
            damage_phys: atk_phys,
            damage_magi: Fixed64::ZERO,
            damage_real: Fixed64::ZERO,
            damage_profile: AbiDamageProfile::NORMAL.bits(),
            slow_factor: Fixed64::ZERO,
            slow_duration: Fixed64::ZERO,
            hit_radius: Fixed64::ZERO,
            stun_duration: Fixed64::ZERO,
            kind_id: 0,
            generation: 0,
        })
        .build();
    remember_projectile_origin(world, projectile, source_entity);
    Ok(())
}

fn handle_tower_spawn(
    world: &mut World,
    pos: omoba_sim::Vec2,
    td: TowerData,
) -> Result<(), failure::Error> {
    let spawn_order = world.write_resource::<TowerSpawnOrderCounter>().allocate();
    world
        .create_entity()
        .with(Pos(pos))
        .with(Tower::new())
        .with(spawn_order)
        .with(td.tpty)
        .with(td.tatk)
        .build();
    world.write_resource::<Searcher>().tower.mark_dirty();
    Ok(())
}

fn handle_creep_stop(
    world: &mut World,
    source: Entity,
    target: Entity,
) -> Result<(), failure::Error> {
    let mut creeps = world.write_storage::<Creep>();
    let creep = creeps
        .get_mut(target)
        .ok_or_else(|| failure::err_msg("Creep not found"))?;
    creep.block_tower = Some(source);
    creep.status = CreepStatus::Stop;
    Ok(())
}

fn handle_creep_walk(world: &mut World, target: Entity) -> Result<(), failure::Error> {
    let mut creeps = world.write_storage::<Creep>();
    let creep = creeps
        .get_mut(target)
        .ok_or_else(|| failure::err_msg("Creep not found"))?;
    creep.status = CreepStatus::PreWalk;
    Ok(())
}

fn handle_creep_update(
    world: &mut World,
    entity: Entity,
    pos: omoba_sim::Vec2,
    status: CreepStatus,
    pidx: usize,
    path_remaining_distance: Fixed64,
    facing: omoba_sim::Angle,
    facing_broadcast: Option<f32>,
) -> Result<(), failure::Error> {
    if let Some(creep) = world.write_storage::<Creep>().get_mut(entity) {
        creep.status = status;
        creep.pidx = pidx;
        creep.path_remaining_distance = path_remaining_distance;
    }
    if let Some(pos_comp) = world.write_storage::<Pos>().get_mut(entity) {
        pos_comp.0 = pos;
    }
    if let Some(facing_comp) = world.write_storage::<Facing>().get_mut(entity) {
        facing_comp.0 = facing;
    }
    if let Some(facing_bc_comp) = world.write_storage::<FacingBroadcast>().get_mut(entity) {
        facing_bc_comp.0 = facing_broadcast;
    }
    Ok(())
}

#[allow(clippy::too_many_arguments)]
fn commit_td_layer_plan(
    world: &mut World,
    target: Entity,
    expected_state: &crate::runtime::TdLayerState,
    expected_hp: Fixed64,
    plan: &crate::runtime::TdLayerResolutionPlan,
) -> Result<bool, failure::Error> {
    let snapshot = {
        let creeps = world.read_storage::<Creep>();
        let properties = world.read_storage::<CProperty>();
        let positions = world.read_storage::<Pos>();
        let factions = world.read_storage::<Faction>();
        let bounties = world.read_storage::<Bounty>();
        let facings = world.read_storage::<Facing>();
        let facing_broadcasts = world.read_storage::<FacingBroadcast>();
        let turn_speeds = world.read_storage::<TurnSpeed>();
        let tags = world.read_storage::<ScriptUnitTag>();
        let creep = creeps
            .get(target)
            .cloned()
            .ok_or_else(|| failure::err_msg("TD layer commit target lost Creep"))?;
        let property = properties
            .get(target)
            .cloned()
            .ok_or_else(|| failure::err_msg("TD layer commit target lost CProperty"))?;
        if creep.td_layer.as_ref() != Some(expected_state) || property.hp != expected_hp {
            return Err(failure::err_msg(format!(
                "TD layer commit stale target={} expected={}:{:?} actual={:?}:{:?}",
                target.id(),
                expected_state.current_layer,
                expected_hp,
                creep
                    .td_layer
                    .as_ref()
                    .map(|state| state.current_layer.as_str()),
                property.hp
            )));
        }
        (
            creep,
            property,
            *positions
                .get(target)
                .ok_or_else(|| failure::err_msg("TD layer commit target lost Pos"))?,
            factions
                .get(target)
                .cloned()
                .ok_or_else(|| failure::err_msg("TD layer commit target lost Faction"))?,
            bounties.get(target).copied().unwrap_or_default(),
            facings.get(target).copied().unwrap_or_default(),
            facing_broadcasts.get(target).copied().unwrap_or_default(),
            turn_speeds.get(target).copied().unwrap_or_default(),
            tags.get(target).cloned(),
        )
    };

    let (
        base_creep,
        base_property,
        pos,
        faction,
        _bounty,
        facing,
        facing_broadcast,
        turn_speed,
        tag,
    ) = snapshot;
    if let Some(original) = &plan.original {
        let layer = omoba_template_ids::active_td_layer_by_name(&original.state.current_layer)
            .ok_or_else(|| failure::err_msg("TD layer commit missing original metadata"))?;
        let mut creeps = world.write_storage::<Creep>();
        let mut properties = world.write_storage::<CProperty>();
        let creep = creeps
            .get_mut(target)
            .ok_or_else(|| failure::err_msg("TD layer commit original Creep disappeared"))?;
        creep.name = format!("td_btd_{}", original.state.current_layer);
        creep.label = Some(layer.label.to_string());
        creep.td_layer = Some(original.state.clone());
        let property = properties
            .get_mut(target)
            .ok_or_else(|| failure::err_msg("TD layer commit original CProperty disappeared"))?;
        property.hp = original.hp;
        property.mhp = original.max_hp;
        property.msd = Fixed64::from_i32(layer.move_speed as i32);
    } else if let Some(property) = world.write_storage::<CProperty>().get_mut(target) {
        property.hp = Fixed64::ZERO;
    }

    for child in &plan.children {
        let layer = omoba_template_ids::active_td_layer_by_name(&child.state.current_layer)
            .ok_or_else(|| failure::err_msg("TD layer commit missing child metadata"))?;
        let mut creep = base_creep.clone();
        creep.name = format!("td_btd_{}", child.state.current_layer);
        creep.label = Some(layer.label.to_string());
        creep.block_tower = None;
        creep.td_layer = Some(child.state.clone());
        let mut property = base_property.clone();
        property.hp = child.hp;
        property.mhp = child.max_hp;
        property.msd = Fixed64::from_i32(layer.move_speed as i32);
        let mut builder = world
            .create_entity()
            .with(pos)
            .with(creep)
            .with(property)
            .with(faction.clone())
            // Layer cash is credited at pop time; generic final-death bounty must stay disabled.
            .with(Bounty::default())
            .with(facing)
            .with(facing_broadcast)
            .with(turn_speed);
        if let Some(mut child_tag) = tag.clone() {
            child_tag.unit_id = format!("creep_td_btd_{}", child.state.current_layer);
            builder = builder.with(child_tag);
        }
        let entity = builder.build();
        world
            .write_resource::<ScriptEventQueue>()
            .push(ScriptEvent::Spawn { e: entity });
        world.write_resource::<BuffStore>().add(
            entity,
            "creep_min_speed_floor",
            Fixed64::from_raw(i64::MAX),
            json!({ "movespeed_absolute_min": 10.0 }),
        );
    }

    Ok(plan.original.is_none())
}

/// The damage pipeline (rules::damage): every packet settles here, stage by stage.
#[allow(clippy::too_many_arguments)]
fn handle_damage(
    world: &mut World,
    next_outcomes: &mut Vec<Outcome>,
    pos: omoba_sim::Vec2,
    phys: Fixed64,
    magi: Fixed64,
    real: Fixed64,
    source: Entity,
    target: Entity,
    damage_profile: u32,
    _predeclared: bool,
) -> Result<(), failure::Error> {
    handle_damage_record16(world, next_outcomes, pos, phys, magi, real, source, target,
        damage_profile, _predeclared, None)
}

#[allow(clippy::too_many_arguments)]
fn handle_damage_record16(
    world: &mut World, next_outcomes: &mut Vec<Outcome>, pos: omoba_sim::Vec2,
    phys: Fixed64, magi: Fixed64, real: Fixed64, source: Entity, target: Entity,
    damage_profile: u32, _predeclared: bool, trace16: Option<(u64,usize)>,
) -> Result<(), failure::Error> {
    use super::rules::damage as pipeline;
    // ① The packet, and whether it may settle at all.
    let mut packet = pipeline::Packet::new(source, target, phys, magi, real, damage_profile);
    if let Some(credit) = world.try_fetch_mut::<pipeline::DamageCredit>().and_then(|mut credit| credit.0.take()) {
        packet.credit = credit;
    }
    // v3 `hp_removal` (life paid as a cost): no shield absorbs it. Read before the flags are stripped.
    let hp_removal = damage_profile & omb_script_abi::types::DamageProfile::HP_REMOVAL.bits() != 0;
    let original_profile = damage_profile;
    let spell = damage_profile & omb_script_abi::types::DamageProfile::SPELL.bits() != 0;
    // A basic attack's damage (v3 event.damage.is_attack, E475): instant, or a projectile attack's.
    let attack = pipeline::is_attack(world, source);
    if !pipeline::admit(world, &packet) {
        return Ok(());
    }
    let logged = super::battle_log::on(world);
    if logged { super::battle_log::packet(world, &packet, attack); }
    // ② Events before mitigation (spell amplification); the flags are stripped after them.
    pipeline::before_mitigation(world, &mut packet);
    let damage_profile = packet.profile;
    // ③ Mitigation: kind immunity and damage-to-heal conversion, then the incoming bonus
    // (armor and resistance settled when the raw packet was converted).
    let mitigated = pipeline::mitigate(world, &packet);
    let total_damage = mitigated.total;
    // Ordinary hits need no TD health snapshot. Keep a layer's HP read here,
    // before any shield or status mutation.
    let td_snapshot = world.read_storage::<Creep>().get(target)
        .and_then(|creep| creep.td_layer.as_ref())
        .and_then(|state| world.read_storage::<CProperty>().get(target)
            .map(|property| (state.clone(), property.hp)));
    if let Some((state, current_hp)) = td_snapshot {
        // Multiple same-tick outcomes (for example projectile damage followed
        // by an on-hit critical bonus) can target a layer already reduced to
        // zero earlier in this outcome batch. Its Death is committed after the
        // batch, so treat the later hit as stale overkill: no duplicate pop,
        // cash, or children.
        if current_hp <= Fixed64::ZERO {
            log::debug!(
                "ignoring stale TD damage source={} target={} layer={} hp_raw={}",
                source.id(),
                target.id(),
                state.current_layer,
                current_hp.raw(),
            );
            return Ok(());
        }
        let profile = crate::runtime::DamageProfile::new(damage_profile).map_err(|error| {
            failure::err_msg(format!(
                "invalid TD damage profile source={} target={} mask={:#x}: {:?}",
                source.id(),
                target.id(),
                damage_profile,
                error
            ))
        })?;
        let hit_serial = {
            let mut serial = world.write_resource::<crate::runtime::TdLayerCommitSerial>();
            serial.0 = serial.0.wrapping_add(1);
            serial.0
        };
        let owner_player_id = world
            .read_storage::<PlayerOwner>()
            .get(source)
            .map(|owner| owner.player_id);
        let plan = crate::runtime::resolve_td_layer_damage(
            omoba_template_ids::active_td_layer_catalog(),
            &state,
            current_hp,
            total_damage,
            profile,
            crate::runtime::HitProvenance {
                source_entity_id: source.id(),
                owner_player_id,
                hit_serial,
            },
        )
        .map_err(|error| {
            failure::err_msg(format!(
                "TD layer resolve failed source={} target={} hit={} mask={:#x}: {:?}",
                source.id(),
                target.id(),
                hit_serial,
                damage_profile,
                error
            ))
        })?;
        let died = commit_td_layer_plan(world, target, &state, current_hp, &plan)?;
        if let Some(tower) = world.write_storage::<Tower>().get_mut(source) {
            tower.pops = tower.pops.saturating_add(plan.pop_count());
        }
        if plan.pop_count() > 0 {
            let tick = world.try_fetch::<Tick>().map(|tick| tick.0).unwrap_or(0);
            let source_layers = plan
                .popped
                .iter()
                .map(|layer| layer.layer_id.as_str())
                .collect::<Vec<_>>()
                .join("+");
            let mut ledger = world.write_resource::<crate::runtime::TdEconomyLedger>();
            let mut economy = world.write_resource::<PlayerEconomy>();
            ledger
                .apply(
                    &mut economy,
                    tick,
                    owner_player_id,
                    crate::runtime::TdEconomyCategory::LayerIncome,
                    plan.cash().min(i32::MAX as u32) as i32,
                    source_layers,
                )
                .map_err(|error| {
                    failure::err_msg(format!(
                        "TD layer economy commit failed hit={} source={}: {}",
                        hit_serial,
                        source.id(),
                        error
                    ))
                })?;
        }
        log::debug!(
            "TD layer commit hit={} source={} target={} popped={} cash={} children={} immune={:?}",
            hit_serial,
            source.id(),
            target.id(),
            plan.pop_count(),
            plan.cash(),
            plan.children.len(),
            plan.immune_layer
        );
        if died {
            next_outcomes.push(Outcome::Death { pos, ent: target });
        }
        return Ok(());
    }

    // ③ Shield absorption, then ④ the hit lands: health, the converted healing, and the events
    // after mitigation (retaliation, recall and cast interruption, damage and kill records).
    let (was_hit, dealt) = if hp_removal {
        (total_damage > Fixed64::ZERO && world.read_storage::<CProperty>().get(target).is_some_and(|p| p.hp > Fixed64::ZERO), total_damage)
    } else {
        // v3 status.absorb rows first (absorb.rs), then the plain damage shield; a packet a status
        // shield took whole still hit.
        let alive = world.read_storage::<CProperty>().get(target).is_some_and(|p| p.hp > Fixed64::ZERO);
        let raw = super::absorb::raw_shares(world, source, target, [phys, magi, real]);
        let (shielded, absorbs) = super::absorb::absorb(world, source, target, total_damage, mitigated.by_type, raw);
        super::status_event::note_absorbs(world, absorbs);
        let (hit, dealt) = pipeline::absorb(world, target, shielded);
        if logged { super::battle_log::shielded(world, shielded, dealt); }
        (hit || (total_damage > Fixed64::ZERO && alive), dealt)
    };
    let applied = pipeline::apply(world, target, dealt);
    if let Some(a) = applied.as_ref() { super::damage_types::record(world, Some(source), target, mitigated.by_type, a.hp_before - a.hp_after.max(Fixed64::ZERO)); }
    if let Some(a) = applied.as_ref().filter(|_| logged) {
        super::battle_log::landed(world, source, target, mitigated.by_type, a.hp_before - a.hp_after.max(Fixed64::ZERO), a.first_lethal_hit);
    }
    if let Some((at,ord)) = trace16 {
        if let Some(a) = applied.as_ref() {
            eprintln!("W16D|hp|{at}|{ord}|{}:{}|{}:{}|{}|{}",
                source.id(),source.gen().id(),target.id(),target.gen().id(),a.hp_before.raw(),a.hp_after.raw());
        }
    }
    let told = |applied: &pipeline::Applied| log::log_enabled!(log::Level::Debug)
        || (applied.died && applied.max_hp > Fixed64::from_i32(100) && log::log_enabled!(log::Level::Info));
    if let Some(applied) = applied.filter(told) {
        let (source_name, target_name) = get_entity_names(world, source, target);
        log::debug!(
            "{} attacked {} | damage {:.1} | HP {:.1} -> {:.1}/{:.1}",
            source_name,
            target_name,
            dealt.to_f32_for_render(),
            applied.hp_before.to_f32_for_render(),
            applied.hp_after.to_f32_for_render(),
            applied.max_hp.to_f32_for_render()
        );
        if applied.died && applied.max_hp > Fixed64::from_i32(100) {
            log::info!(
                "{} died | max_hp={} hp_before={} dmg={:.1} source={}",
                target_name,
                applied.max_hp.to_f32_for_render(),
                applied.hp_before.to_f32_for_render(),
                dealt.to_f32_for_render(),
                source_name
            );
        }
    }
    let died = applied.is_some_and(|applied| applied.died);
    if mitigated.converted_heal > Fixed64::ZERO && !died {
        handle_heal(world, target, mitigated.converted_heal)?;
    }
    // v3 spell_lifesteal_pct: an ability's actual hp loss on a hostile non-building heals its source.
    if let (true, Some(applied)) = (spell, applied.as_ref()) {
        let lost = (applied.hp_before - applied.hp_after).max(Fixed64::ZERO);
        if lost > Fixed64::ZERO {
            let ratio = crate::runtime::ability_runtime::UnitStats::from_refs(
                &world.read_resource::<BuffStore>(), false).spell_lifesteal(source);
            if ratio > Fixed64::ZERO && raw_damage::ordinary_target(world, source, target)
                && world.entities().is_alive(source)
            {
                handle_heal(world, source, lost * ratio)?;
            }
        }
    }
    pipeline::after_mitigation(world, &packet, &mitigated, was_hit, applied.as_ref());
    // status_event on_take_damage / on_deal_damage: the hp the hit took, noted only when a status
    // of the target or the source listens (the hot path pays one buff scan per side).
    // on_kill: the lethal hit's credit hears it.
    if let Some(applied) = applied.as_ref().filter(|applied| applied.took_damage) {
        let killer = applied.died.then_some(packet.credit);
        let listens = {
            let buffs = world.read_resource::<BuffStore>();
            super::status_event::listening(&buffs, target, super::status_event::TAKE_DAMAGE)
                || super::status_event::listening(&buffs, source, super::status_event::DEAL_DAMAGE)
                || killer.is_some_and(|killer| super::status_event::listening(&buffs, killer, super::status_event::KILL))
        };
        if listens {
            super::status_event::note_damage(world, super::status_event::DamageNote { source, target,
                amount: (applied.hp_before - applied.hp_after).max(Fixed64::ZERO),
                damage_kind: super::status_event::damage_kind(mitigated.by_type, original_profile)
                    | if applied.died { omb_script_abi::types::StatusEvent::LETHAL } else { 0 }
                    | if attack { omb_script_abi::types::StatusEvent::ATTACK } else { 0 }, killer, raw: phys + magi + real });
        }
    }
    // ⑤ Lethal: tower kills, TD bounty and the Death that commits after the batch.
    if died {
        let mut towers = world.write_storage::<Tower>();
        if let Some(tower) = towers.get_mut(source) {
            tower.pops = tower.pops.saturating_add(1);
        }
        drop(towers);
        if let Err(error) = credit_td_bounty_for_source(world, source, target) {
            log::warn!("TDCreepBounty: failed to credit source={source:?}: {error}");
        }
        next_outcomes.push(Outcome::Death { pos, ent: target });
    }
    Ok(())
}

fn handle_heal(world: &mut World, target: Entity, amount: Fixed64) -> Result<(), failure::Error> {
    crate::runtime::vitals_guard::VitalsGuard::touch(world, target, "heal");
    let whole=amount;
    let amount=received_healing(world,target,amount);
    let gained = {
        let mut properties = world.write_storage::<CProperty>();
        properties.get_mut(target).map_or(Fixed64::ZERO, |target_props| {
            let before = target_props.hp;
            target_props.hp=healed_hp(target_props.hp,target_props.mhp,amount);
            target_props.hp - before
        })
    };
    super::moba_match::record_moba_heal_total(world, target, gained);
    super::damage_types::record_heal(world, target, gained);
    if super::battle_log::on(world) { super::battle_log::healed(world, target, whole, amount, gained); }
    // v3 on_heal_received (E478): the health it gained.
    super::status_event::note_heal(world, target, gained);
    Ok(())
}

fn received_healing(world:&World,target:Entity,amount:Fixed64)->Fixed64 {
    world.try_fetch::<BuffStore>().map_or(amount.max(Fixed64::ZERO),|buffs|
        crate::runtime::UnitStats::from_refs(&buffs,false).received_healing(amount,target))
}

fn healed_hp(current:Fixed64,maximum:Fixed64,amount:Fixed64)->Fixed64 {
    if current<=Fixed64::ZERO || maximum<=Fixed64::ZERO || amount<=Fixed64::ZERO {return current;}
    Fixed64::from_raw((i128::from(current.raw())+i128::from(amount.raw())).min(i128::from(maximum.raw())) as i64)
}

fn handle_attack_update(
    world: &mut World,
    target: Entity,
    asd_count: Option<Fixed64>,
    cooldown_reset: bool,
) -> Result<(), failure::Error> {
    let mut attacks = world.write_storage::<TAttack>();
    if let Some(attack) = attacks.get_mut(target) {
        if let Some(new_count) = asd_count {
            attack.asd_count = new_count;
        }
        if cooldown_reset {
            attack.asd_count = attack.asd.v;
        }
    }
    Ok(())
}

fn handle_experience_gain(
    world: &mut World,
    target: Entity,
    amount: u32,
) -> Result<(), failure::Error> {
    let mut heroes = world.write_storage::<Hero>();
    if let Some(hero) = heroes.get_mut(target) {
        let leveled_up = hero.add_experience(amount as i32);
        if leveled_up {
            log::info!(
                "Hero '{}' gained {} experience and leveled up",
                hero.name,
                amount
            );
        } else {
            log::info!("Hero '{}' gained {} experience", hero.name, amount);
        }
    }
    Ok(())
}

fn handle_gold_gain(world: &mut World, target: Entity, amount: i32) -> Result<(), failure::Error> {
    if amount == 0 {
        return Ok(());
    }
    let mut golds = world.write_storage::<Gold>();
    let before=golds.get(target).map_or(0,|gold|gold.0);
    match golds.get_mut(target) {
        Some(gold) => gold.0 = gold.0.saturating_add(amount),
        None => {
            let _ = golds.insert(target, Gold(amount.max(0)));
        }
    }
    let after=golds.get(target).map_or(0,|gold|gold.0);
    drop(golds);
    super::moba_match::record_moba_gold_gain(world,target,(i64::from(after)-i64::from(before)).max(0) as u64);
    Ok(())
}

fn get_entity_names(world: &World, source: Entity, target: Entity) -> (String, String) {
    let creeps = world.read_storage::<Creep>();
    let heroes = world.read_storage::<Hero>();
    let units = world.read_storage::<Unit>();
    let towers = world.read_storage::<Tower>();
    let script_tags = world.read_storage::<ScriptUnitTag>();
    let registry = world.read_resource::<TowerTemplateRegistry>();

    let name_of = |entity: Entity| -> String {
        if let Some(creep) = creeps.get(entity) {
            return creep.name.clone();
        }
        if let Some(hero) = heroes.get(entity) {
            return hero.name.clone();
        }
        if let Some(unit) = units.get(entity) {
            return unit.name.clone();
        }
        if let Some(tag) = script_tags.get(entity) {
            if let Some(tpl) = registry.get(&tag.unit_id) {
                return tpl.label.clone();
            }
        }
        if towers.get(entity).is_some() {
            return "Tower".to_string();
        }
        format!("Entity({})", entity.id())
    };

    (name_of(source), name_of(target))
}

fn handle_explosion(world: &mut World, pos: omoba_sim::Vec2, radius: Fixed64, duration: Fixed64) {
    let current_tick = world.read_resource::<Tick>().0 as u32;
    let duration_ms = (duration.to_f32_for_render() * 1000.0).clamp(0.0, u32::MAX as f32) as u32;
    world
        .write_resource::<ExplosionFxQueue>()
        .pending
        .push(ExplosionFx {
            pos_x: pos.x.to_f32_for_render(),
            pos_y: pos.y.to_f32_for_render(),
            radius: radius.to_f32_for_render(),
            duration_ms,
            spawn_tick: current_tick,
        });
}

#[allow(clippy::too_many_arguments)]
fn handle_attack_phase_cue(
    world: &mut World,
    entity: Entity,
    attack_seq: u32,
    is_critical: bool,
    target: Option<Entity>,
    target_pos: Option<omoba_sim::Vec2>,
    windup_ms: u32,
    backswing_ms: u32,
    dir_rad: f32,
) {
    if let Some(target) = target {
        crate::runtime::native::moba_match::record_brush_attack_reveal(world,entity,target);
        crate::runtime::native::moba_match::record_moba_champion_aggression(world, entity, target, true);
    }
    // Toggle orb pays when a hero attack starts (A02W OnAttackStart).
    if world.has_value::<specs::storage::MaskedStorage<Hero>>() && world.read_storage::<Hero>().get(entity).is_some() {
        super::attack_orb::on_attack_start(world, entity, target, attack_seq);
    }
    // OnAttackStart ends home_aura's speed_up (E187, dummy.lua:763-767).
    crate::runtime::native::moba_match::break_home_speed_up(world, entity);
    // The attack's record starts here; its critical is rolled now (rules::attack).
    super::rules::attack::windup(world, entity, attack_seq, target);
    // The cue carries that roll, so the critical clip plays from the windup (使用者 2026-11-24：暴擊判定
    // 改到攻擊開始). The launch reads the same record; a canceled windup drops it with the attack.
    let is_critical = is_critical
        || super::rules::attack::launch_critical(world, entity, attack_seq).flatten().is_some();
    // Live matches show attacks through AttackVisualState (from TAttack), not this cue queue.
    if let Some(attack) = world.write_storage::<TAttack>().get_mut(entity).filter(|attack| attack.attack_seq == attack_seq) {
        if let Some(timing) = attack.animation_timing.as_mut() { timing.critical = is_critical; }
    }
    let current_tick = world.read_resource::<Tick>().0 as u32;
    world
        .write_resource::<crate::runtime::comp::AttackPhaseFxQueue>()
        .pending
        .push(crate::runtime::comp::AttackPhaseFx {
            entity_id: entity.id(),
            entity_gen: entity.gen().id() as u32,
            spawn_tick: current_tick,
            attack_seq,
            is_critical,
            windup_ms,
            impact_at_ms: windup_ms,
            backswing_ms,
            dir_rad,
            target_entity_id: target.map(|target| target.id()),
            target_pos_x: target_pos.map(|pos| pos.x.to_f32_for_render()),
            target_pos_y: target_pos.map(|pos| pos.y.to_f32_for_render()),
        });
}
