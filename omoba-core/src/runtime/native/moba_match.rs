//! Opt-in single-lane MOBA rules over the production ECS and outcome pipeline.
//! No renderer, wall clock, network, or script-DLL dependency is needed here.

use std::collections::{BTreeMap, BTreeSet, HashSet};

use failure::{err_msg, Error};
use omoba_sim::{Fixed64, Vec2};
use crate::runtime::combat_controls::within_attack_reach;
use specs::{Builder, Entity, World, WorldExt};

use crate::comp::*;
mod jungle;
mod lane_combat;
mod jungle_credit;
mod summon_bounty;
pub(crate) mod courier;
mod original_rewards;
#[cfg(test)]
mod projectile_credit_tests;
#[cfg(test)]
mod birth_loadout_tests;
mod base_structures;
mod structure_regen;
mod tower_focus;
mod building_rewards;
mod tower_plating;
pub use tower_plating::TowerPlatingRules;
mod first_tower;
mod first_kill;
mod kill_log;
mod combat_stats;
mod roster_info;
mod fight_info;
pub use fight_info::{RecapRow,RecapSource,CAMP_PLACE_METRIC_ID,CAMP_RESPAWN_METRIC_ID,RECAP_METRIC_ID};
pub(crate) use fight_info::record_moba_recap;
pub use roster_info::{RosterSight,ROSTER_HERO_METRIC_ID,ROSTER_ITEMS_METRIC_ID,ROSTER_LEVEL_METRIC_ID};
mod surrender;
pub use surrender::{set_surrender_voter_absent, surrender_available_in, surrender_tally, toggle_surrender_vote,
    SurrenderRejection, SurrenderTally, SurrenderVote};
mod objective_notice;
pub use objective_notice::{OBJECTIVE_TEAM_METRIC_ID,OBJECTIVE_KIND_METRIC_ID,OBJECTIVE_SEQUENCE_METRIC_ID,OBJECTIVE_REMAINING_METRIC_ID};
pub use kill_log::{PublicKill,KILL_LOG_METRIC_ID,PUBLIC_RESPAWN_METRIC_ID};
pub use combat_stats::{COMBAT_DAMAGE_TO_HEROES_METRIC_ID,COMBAT_DAMAGE_TAKEN_METRIC_ID,COMBAT_HEALED_METRIC_ID};
pub(crate) use combat_stats::{record_moba_damage_total,record_moba_heal_total};
pub use first_kill::{FIRST_KILL_KILLER_METRIC_ID,FIRST_KILL_VICTIM_METRIC_ID,FIRST_KILL_GOLD_METRIC_ID};
mod kill_bounty;
mod objective_comeback;
pub use omoba_content_model::objective_comeback::ObjectiveComebackRules;
mod death_streak;
pub use death_streak::DeathStreakRules;
pub use kill_bounty::KillBountyRules;
mod minion_growth;
mod objective_buffs;
mod minion_aura;
mod personal_buffs;
// The original game's home defense aura (game_rules.lua home_aura, E187).
mod home_aura;
pub(crate) use home_aura::break_home_speed_up;
// The original game's structure defense (game_rules.lua structure_defense, E187).
mod structure_defense;
pub(crate) use structure_defense::structure_damage_factor;
pub use minion_growth::MinionGrowthRules;
pub use building_rewards::{BuildingBounty, BuildingRewardRules};
pub(crate) use building_rewards::record_moba_building_damage;
pub use tower_focus::TowerFocusRules;
#[cfg(test)]
mod brush_attack_tests;
#[cfg(test)]
mod boss_tests;
#[cfg(test)]
mod npc_facing_tests;
#[cfg(test)]
mod nobu_map_tests;
#[cfg(feature = "kcp")]
pub mod bots;
#[cfg(feature = "kcp")]
pub mod selection;
pub use jungle::MobaJungleCamp;
pub(crate) use jungle::record_moba_jungle_damage;

/// Recall is a stationary channel: immobilization and silence both interrupt it.
/// Owner-side AI and authority settlement must use the same control policy.
pub(super) fn recall_control_blocked(buffs:&crate::runtime::ability_runtime::BuffStore,entity:Entity)->bool {
    buffs.is_rooted(entity) || buffs.is_silenced(entity)
}

/// Global public HUD metric, not an entity reference or private match resource.
pub const SINGLE_LANE_DELTA_METRIC_ID: u64 = 0x4d4f424144543031;
pub const SINGLE_LANE_ELAPSED_METRIC_ID: u64 = 0x4d4f4241544d3031;
pub const SINGLE_LANE_PHASE_METRIC_ID: u64 = 0x4d4f424150483031;
pub const SINGLE_LANE_WINNER_METRIC_ID: u64 = 0x4d4f4241574e3031;
pub const SINGLE_LANE_RESPAWN_METRIC_ID: u64 = 0x4d52535000000000;
pub const SINGLE_LANE_LENGTH_METRIC_ID: u64 = 0x4d4f42414c4e3031;
pub const SINGLE_LANE_RECALL_ACTIVE_METRIC_ID: u64 = 0x4d52414300000000;
pub const SINGLE_LANE_RECALL_REMAINING_METRIC_ID: u64 = 0x4d524d4e00000000;
pub const SINGLE_LANE_SUMMONER_SLOT0_SPELL: u64 = 0x4d53533000000000;
pub const SINGLE_LANE_SUMMONER_SLOT1_SPELL: u64 = 0x4d53533100000000;
pub const SINGLE_LANE_SUMMONER_SLOT0_COOLDOWN: u64 = 0x4d53534300000000;
pub const SINGLE_LANE_SUMMONER_SLOT1_COOLDOWN: u64 = 0x4d53534400000000;
pub const SINGLE_LANE_KILLS_METRIC_ID: u64 = 0x4d4b494c00000000;
pub const SINGLE_LANE_DEATHS_METRIC_ID: u64 = 0x4d44454100000000;
pub const SINGLE_LANE_ASSISTS_METRIC_ID: u64 = 0x4d41535300000000;
pub const MANA_COST_TICK: u64 = 0x4d4d435400000000;
/// Per ability slot; indices 4 and 5 (the extra action slots) are published only for a hero that has them.
pub const MANA_COST_RAW: [u64;HERO_ABILITY_SLOTS] = [0x4d4d433000000000,0x4d4d433100000000,0x4d4d433200000000,0x4d4d433300000000,0x4d4d433400000000,0x4d4d433500000000];
pub const MANA_COST_BINDING: [u64;HERO_ABILITY_SLOTS] = [0x4d4d523000000000,0x4d4d523100000000,0x4d4d523200000000,0x4d4d523300000000,0x4d4d523400000000,0x4d4d523500000000];

/// Ordinal of a slot's cost metric. Q-R keep their original 9-per-hero block, so a
/// four-ability match is unchanged; each extra slot uses its own block (D 20000, F 30000).
fn mana_cost_ordinal(hero_index: usize, ability_slot: usize, raw: bool) -> u32 {
    let offset = u32::from(raw);
    if ability_slot < LEGACY_HERO_ABILITY_SLOTS { 10000 + hero_index as u32 * 9 + 1 + ability_slot as u32 * 2 + offset }
    else { 10000 * (ability_slot as u32 - 2) + hero_index as u32 * 2 + offset }
}

fn emit_owner_mana_costs(world:&World,state:&MobaMatch,phase:crate::runtime::FactPhase) {
    let heroes=world.read_storage::<Hero>();let owners=world.read_storage::<PlayerOwner>();
    let properties=world.read_storage::<CProperty>();
    let registry=world.try_fetch::<crate::runtime::ability_runtime::AbilityRegistry>();
    let buffs=world.try_fetch::<crate::runtime::ability_runtime::BuffStore>();
    let tick=world.read_resource::<Tick>().0;
    for (index,slot) in state.heroes.iter().enumerate() {
        let team=state.config.teams[slot.side];
        let emit=|ordinal,namespace,value| {
            world.read_resource::<crate::runtime::ObservableFactBuffer>().emit(crate::runtime::OrderedFact {
                key:crate::runtime::FactOrderingKey {tick,phase,canonical_source_order:0,local_ordinal:ordinal,fact_kind:crate::runtime::FactKind::Hud},
                audience:crate::runtime::FactAudience::Team(team),
                fact:crate::runtime::ObservableFact::Hud {team,metric_id:single_lane_player_metric(namespace,slot.player_id),value},
            }).expect("valid team-scoped current ability cost");
        };
        emit(10000+index as u32*9,MANA_COST_TICK,i64::try_from(tick).unwrap_or(-1));
        let source=slot.entity.filter(|e|state.phase==MobaMatchPhase::Playing && world.entities().is_alive(*e)
            && owners.get(*e).is_some_and(|o|o.player_id==slot.player_id)
            && properties.get(*e).is_some_and(|p|p.hp>Fixed64::ZERO))
            .and_then(|e|heroes.get(e).filter(|h|h.mana_pool.is_some()).map(|h|(e,h)));
        // The live hero's loadout while alive, else the persistent one: a Q-R hero never emits slot 4.
        let slots=source.map_or(slot.hero.abilities.len(),|(_,h)|h.abilities.len()).clamp(LEGACY_HERO_ABILITY_SLOTS,HERO_ABILITY_SLOTS);
        for ability_slot in 0..slots {
            let binding=source.and_then(|(_,h)|h.abilities.get(ability_slot).map(|id|(h,id)))
                .and_then(|(h,id)|Some((omoba_template_ids::ability_by_name(id)?,h.get_ability_level(id))))
                .filter(|(_,rank)|(1..=255).contains(rank)).map_or(0,|(id,rank)|(i64::from(id.raw())<<8)|i64::from(rank));
            let cost=source.and_then(|(e,h)| {
                let id=h.abilities.get(ability_slot)?;let rank=u8::try_from(h.get_ability_level(id)).ok()?;
                let definition=registry.as_ref()?.get(id)?.get_level_data(rank)?;
                let stats=crate::runtime::ability_runtime::UnitStats::from_refs(buffs.as_ref()?,false);
                Some(stats.checked_mana_cost_mult(e).and_then(|m|
                    crate::runtime::ability_runtime::checked_mana_cost(definition.mana_cost,m).ok()).map_or(-2,|v|v.raw()))
            }).unwrap_or(-1);
            emit(mana_cost_ordinal(index,ability_slot,false),MANA_COST_BINDING[ability_slot],binding);
            emit(mana_cost_ordinal(index,ability_slot,true),MANA_COST_RAW[ability_slot],cost);
        }
    }
}
// Explicit public-score namespaces; never reuse private owner HUD metrics.
pub const SINGLE_LANE_SCORE_BOUNTY_METRIC_ID: u64 = 0x4d53425900000000;
pub const SINGLE_LANE_SCORE_COUNT_METRIC_ID: u64 = 0x4d53434f434e5431;
pub const SINGLE_LANE_SCORE_TEAM_METRIC_ID: u64 = 0x4d53544d00000000;
pub const SINGLE_LANE_SCORE_KILLS_METRIC_ID: u64 = 0x4d534b4c00000000;
pub const SINGLE_LANE_SCORE_DEATHS_METRIC_ID: u64 = 0x4d53445400000000;
pub const SINGLE_LANE_SCORE_ASSISTS_METRIC_ID: u64 = 0x4d53415300000000;

fn emit_owner_score(world: &World, state: &MobaMatch, phase: crate::runtime::FactPhase) {
    let emit_public = |ordinal, metric_id, value| {
        world.read_resource::<crate::runtime::ObservableFactBuffer>().emit(crate::runtime::OrderedFact {
            key: crate::runtime::FactOrderingKey { tick: world.read_resource::<Tick>().0, phase,
                canonical_source_order: 0, local_ordinal: ordinal, fact_kind: crate::runtime::FactKind::Hud },
            audience: crate::runtime::FactAudience::AllPlayers,
            fact: crate::runtime::ObservableFact::Hud { team: 0, metric_id, value },
        }).expect("valid public score");
    };
    emit_public(100, SINGLE_LANE_SCORE_COUNT_METRIC_ID, state.heroes.len() as i64);
    for (index, slot) in state.heroes.iter().enumerate() {
        let team = state.config.teams[slot.side];
        for (ordinal, (namespace, value)) in [
            (SINGLE_LANE_SCORE_TEAM_METRIC_ID, team),
            (SINGLE_LANE_SCORE_KILLS_METRIC_ID, slot.kills),
            (SINGLE_LANE_SCORE_DEATHS_METRIC_ID, slot.deaths),
            (SINGLE_LANE_SCORE_ASSISTS_METRIC_ID, slot.assists),
            (SINGLE_LANE_SCORE_BOUNTY_METRIC_ID, state.shutdown_bounty(slot.player_id)),
        ].into_iter().enumerate() {
            emit_public(101 + index as u32 * 5 + ordinal as u32,
                single_lane_player_metric(namespace, slot.player_id), i64::from(value));
        }
        for (ordinal, (namespace, value)) in [
            (SINGLE_LANE_KILLS_METRIC_ID, slot.kills),
            (SINGLE_LANE_DEATHS_METRIC_ID, slot.deaths),
            (SINGLE_LANE_ASSISTS_METRIC_ID, slot.assists),
        ].into_iter().enumerate() {
            world.read_resource::<crate::runtime::ObservableFactBuffer>().emit(crate::runtime::OrderedFact {
                key: crate::runtime::FactOrderingKey {
                    tick: world.read_resource::<Tick>().0, phase, canonical_source_order: 0,
                    local_ordinal: 40 + index as u32 * 3 + ordinal as u32,
                    fact_kind: crate::runtime::FactKind::Hud,
                },
                audience: crate::runtime::FactAudience::Team(team),
                fact: crate::runtime::ObservableFact::Hud {
                    team, metric_id: single_lane_player_metric(namespace, slot.player_id), value: i64::from(value),
                },
            }).expect("valid persistent owner score");
        }
    }
    first_kill::emit(world,state,phase);
    kill_log::emit(world,state,phase);
    combat_stats::emit(world,state,phase);
    roster_info::emit(world,state,phase);
    fight_info::emit(world,state,phase);
    objective_notice::emit(world,state,phase);
    emit_owner_mana_costs(world,state,phase);
}

/// Direction from `from` to `to`, or `None` for a zero step.
pub(crate) fn direction_angle(from: Vec2, to: Vec2) -> Option<omoba_sim::Angle> {
    let diff = to - from;
    (diff.x != Fixed64::ZERO || diff.y != Fixed64::ZERO).then(|| omoba_sim::trig::atan2(diff.y, diff.x))
}

/// One facing rule for every lane and camp NPC: its visible front is the direction
/// it just moved, or toward the target it is attacking. A zero step keeps the
/// current facing. Returns the new facing ticks only when they changed, so the
/// movement fact carries them to every replica.
pub(crate) fn face_toward(world: &World, entity: Entity, from: Vec2, to: Vec2) -> Option<i32> {
    turn_toward(&mut world.write_storage::<Facing>(), entity, from, to)
}

fn turn_toward(facings: &mut specs::WriteStorage<Facing>, entity: Entity, from: Vec2, to: Vec2) -> Option<i32> {
    let angle = direction_angle(from, to)?;
    if facings.get(entity).is_some_and(|facing| facing.0.ticks() == angle.ticks()) { return None; }
    facings.insert(entity, Facing(angle)).ok()?;
    Some(angle.ticks())
}

/// The low 32 bits identify a player, never a team or a transient ECS entity.
pub const fn single_lane_player_metric(namespace: u64, player_id: u32) -> u64 {
    (namespace & 0xffff_ffff_0000_0000) | player_id as u64
}

pub fn single_lane_metric_player(metric_id: u64, namespace: u64) -> Option<u32> {
    let player = metric_id as u32;
    (player != 0 && metric_id & 0xffff_ffff_0000_0000 == namespace).then_some(player)
}

fn recall_remaining_raw(state: &MobaMatch, slot: &MobaHeroSlot) -> i64 {
    if state.phase == MobaMatchPhase::Playing {
        slot.recall.map_or(0, |(_, deadline)| (deadline - state.elapsed).max(Fixed64::ZERO).raw())
    } else { 0 }
}

/// The value of the owner-team recall-active fact for this slot.
fn recall_active_disclosed(state: &MobaMatch, slot: &MobaHeroSlot) -> bool {
    recall_remaining_raw(state, slot) > 0
}

fn emit_recall_state(world: &World, state: &MobaMatch, phase: crate::runtime::FactPhase) {
    for (side, slot) in state.heroes.iter().enumerate() {
        let team = state.config.teams[slot.side];
        let remaining = recall_remaining_raw(state, slot);
        let metric_id = if phase == crate::runtime::FactPhase::PreStep {
            SINGLE_LANE_RECALL_ACTIVE_METRIC_ID
        } else { SINGLE_LANE_RECALL_REMAINING_METRIC_ID };
        world.read_resource::<crate::runtime::ObservableFactBuffer>().emit(crate::runtime::OrderedFact {
            key: crate::runtime::FactOrderingKey {
                tick: world.read_resource::<Tick>().0, phase, canonical_source_order: 0,
                local_ordinal: 20 + side as u32, fact_kind: crate::runtime::FactKind::Hud,
            },
            audience: crate::runtime::FactAudience::Team(team),
            fact: crate::runtime::ObservableFact::Hud {
                team, metric_id: single_lane_player_metric(metric_id, slot.player_id),
                value: if phase == crate::runtime::FactPhase::PreStep { i64::from(remaining > 0) } else { remaining },
            },
        }).expect("valid owner-team recall state");
    }
}

fn emit_replica_delta(world: &mut World, state: &MobaMatch, active: bool) {
    // Exactly one score sample per tick. Active ticks publish after damage and
    // death settlement; exposing both phases would make first-match HUD readers
    // select the old score from before the kill.
    if !active { emit_owner_score(world, state, crate::runtime::FactPhase::PreStep); }
    let tick = world.read_resource::<Tick>().0;
    emit_recall_state(world, state, crate::runtime::FactPhase::PreStep);
    // The authority reads the recall-active fact it just disclosed, not its live
    // recall, for the rest of the tick: an in-tick interruption is invisible to
    // the owner's replica, which must cancel the same windups (E175).
    world.insert(super::cast_windup::DisclosedRecallingOwners(state.heroes.iter()
        .filter(|slot| recall_active_disclosed(state, slot)).map(|slot| slot.player_id).collect()));
    if state.phase != MobaMatchPhase::Playing {
        emit_recall_state(world, state, crate::runtime::FactPhase::PostStep);
    }
    emit_owner_economy(world, state, crate::runtime::FactPhase::PreStep);
    let value = if active {
        world.read_resource::<DeltaTime>().0.raw()
    } else {
        0
    };
    world.write_resource::<Time>().0 = state.elapsed.raw() as f64 / omoba_sim::fixed::SCALE as f64;
    let phase = match state.phase {
        MobaMatchPhase::Warmup => 0,
        MobaMatchPhase::Playing => 1,
        MobaMatchPhase::Finished { .. } => 2,
    };
    for (ordinal, (metric_id, value)) in [
        (SINGLE_LANE_DELTA_METRIC_ID, value),
        (SINGLE_LANE_ELAPSED_METRIC_ID, state.elapsed.raw()),
        (SINGLE_LANE_PHASE_METRIC_ID, phase),
        (
            SINGLE_LANE_WINNER_METRIC_ID,
            match state.phase {
                MobaMatchPhase::Finished {
                    winner: Some(side), ..
                } => i64::from(state.config.teams[side as usize]),
                _ => 0,
            },
        ),
        (SINGLE_LANE_LENGTH_METRIC_ID, state.config.lane_length.raw()),
        // Public night (temporary_night); the presentation dims the map while it lasts.
        (super::rules::world::NIGHT_METRIC_ID, super::rules::world::night_remaining(world, state.elapsed).raw()),
    ]
    .into_iter()
    .enumerate()
    {
        world
            .read_resource::<crate::runtime::ObservableFactBuffer>()
            .emit(crate::runtime::OrderedFact {
                key: crate::runtime::FactOrderingKey {
                    tick,
                    phase: crate::runtime::FactPhase::PreStep,
                    canonical_source_order: 0,
                    local_ordinal: ordinal as u32,
                    fact_kind: crate::runtime::FactKind::Hud,
                },
                audience: crate::runtime::FactAudience::AllPlayers,
                fact: crate::runtime::ObservableFact::Hud {
                    team: 0,
                    metric_id,
                    value,
                },
            })
            .expect("valid public lane delta");
    }
    for (side, hero) in state.heroes.iter().enumerate() {
        let team = state.config.teams[hero.side];
        let remaining = if hero.entity.is_none() {
            hero.respawn_at
                .map_or(0, |at| (at - state.elapsed).max(Fixed64::ZERO).raw())
        } else {
            0
        };
        world
            .read_resource::<crate::runtime::ObservableFactBuffer>()
            .emit(crate::runtime::OrderedFact {
                key: crate::runtime::FactOrderingKey {
                    tick,
                    phase: crate::runtime::FactPhase::PreStep,
                    canonical_source_order: 0,
                    local_ordinal: 5 + side as u32,
                    fact_kind: crate::runtime::FactKind::Hud,
                },
                audience: crate::runtime::FactAudience::Team(team),
                fact: crate::runtime::ObservableFact::Hud {
                    team,
                    metric_id: single_lane_player_metric(SINGLE_LANE_RESPAWN_METRIC_ID, hero.player_id),
                    value: remaining,
                },
            })
            .expect("valid owner-team respawn HUD");
    }
}

fn emit_owner_economy(world: &World, state: &MobaMatch, phase: crate::runtime::FactPhase) {
    use crate::runtime::native::economy_projection::{CommittedEconomyState, OwnerEconomyState};
    let availability: Vec<_> = state
        .heroes
        .iter()
        .map(|slot| super::shop::owner_shop_availability(world, state, slot.player_id))
        .collect();
    let inventories = world.read_storage::<Inventory>();
    let balances = world.read_storage::<Gold>();
    let effects = world.read_storage::<ItemEffects>();
    let properties = world.read_storage::<CProperty>();
    for (side, slot) in state.heroes.iter().enumerate() {
        let team = state.config.teams[slot.side];
        let economy = if let Some(entity) = slot.entity {
            CommittedEconomyState::capture(
                *balances.get(entity).expect("live hero gold"),
                inventories.get(entity).expect("live hero inventory"),
                *effects.get(entity).expect("live hero effects"),
            )
        } else {
            CommittedEconomyState::capture(slot.gold, &slot.inventory, ItemEffects::default())
        }
        .expect("valid persistent owner economy");
        let (shop_available, shop_reason) = availability[side];
        world
            .read_resource::<crate::runtime::ObservableFactBuffer>()
            .emit(crate::runtime::OrderedFact {
                key: crate::runtime::FactOrderingKey {
                    tick: world.read_resource::<Tick>().0,
                    phase,
                    canonical_source_order: 0,
                    local_ordinal: side as u32 * 2
                        + u32::from(phase == crate::runtime::FactPhase::PostStep),
                    fact_kind: crate::runtime::FactKind::OwnerEconomy,
                },
                audience: crate::runtime::FactAudience::Team(team),
                fact: crate::runtime::ObservableFact::OwnerEconomy {
                    team,
                    state: OwnerEconomyState {
                        player_id: slot.player_id,
                        economy,
                        shop_available,
                        shop_reason,
                        shield_remaining_raw: slot.entity
                            .filter(|entity| properties.get(*entity).is_some_and(|p| p.hp > Fixed64::ZERO))
                            .and_then(|entity| world.try_fetch::<crate::runtime::native::ability_runtime::buff_store::BuffStore>()
                                .map(|store| crate::runtime::native::absorb::shield_total(&store, entity).raw()))
                            .unwrap_or(0),
                    },
                },
            })
            .expect("valid persistent owner economy HUD");
        let projection = crate::runtime::shop_undo_wire::owner_shop_undo_projection(
            world,
            state,
            slot.player_id,
            crate::runtime::shop_undo_wire::phase_byte(phase),
        );
        world
            .read_resource::<crate::runtime::ObservableFactBuffer>()
            .emit(crate::runtime::OrderedFact {
                key: crate::runtime::FactOrderingKey {
                    tick: world.read_resource::<Tick>().0,
                    phase,
                    canonical_source_order: 0,
                    local_ordinal: side as u32 * 2
                        + u32::from(phase == crate::runtime::FactPhase::PostStep),
                    fact_kind: crate::runtime::FactKind::OwnerShopUndo,
                },
                audience: crate::runtime::FactAudience::Team(team),
                fact: crate::runtime::ObservableFact::OwnerShopUndo { team, state: projection },
            })
            .expect("valid owner undo availability");
    }
}

/// Server lockstep domain for moba worlds. Absent `MobaMatch` is not this
/// function's input; the caller keeps the legacy hash in that case. Gold,
/// catalog ids, cooldown bits, source identity, and closed records are included.
/// There is no save schema here. A render snapshot cannot rebuild this ledger.
pub fn lockstep_economy_v2_material(world: &World) -> Vec<u8> {
    let Some(state) = world.try_fetch::<MobaMatch>() else { return Vec::new() };
    let mut heroes: Vec<_> = state.heroes.iter().collect();
    heroes.sort_by_key(|slot| slot.player_id);
    let mut bytes = Vec::new();
    bytes.extend((heroes.len() as u32).to_le_bytes());
    for slot in heroes {
        let (gold, catalogs, cooldowns) = super::shop::projected_owner_wallet_in(world, &state, slot.player_id);
        bytes.extend(slot.player_id.to_le_bytes());
        bytes.extend(gold.to_le_bytes());
        for value in catalogs { bytes.extend(value.to_le_bytes()); }
        for value in cooldowns { bytes.extend(value.to_le_bytes()); }
        let projection = crate::runtime::shop_undo_wire::owner_shop_undo_projection(
            world, &state, slot.player_id, 0,
        );
        let encoded = projection.encode();
        bytes.extend((encoded.len() as u32).to_le_bytes());
        bytes.extend(encoded);
        let ledger = super::shop::owner_ledger_preimage(world, slot.player_id);
        bytes.extend((ledger.len() as u32).to_le_bytes());
        bytes.extend(ledger);
    }
    bytes
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MobaMatchPhase {
    Warmup,
    Playing,
    Finished { winner: Option<u8>, tick: u64 },
}

/// A recorded hero demonstration stage (spotlight videos). Recipe data only:
/// no hero-specific code, and the match still runs the full authority rules.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ShowcaseConfig {
    /// Every hero starts at this level (1..=25) with that level's skill points;
    /// players still learn through the normal upgrade input.
    pub start_level: i32,
    /// Lane minion waves; off keeps the stage clear.
    #[serde(default)]
    pub minion_waves: bool,
    /// The whole match is night (`game.is_night`): a verification stage for the abilities only a
    /// night allows (C06D_old 盜賊藏匿術 needs one, and the game has no day and night cycle). The
    /// authority discloses it every tick like any night (rules::world::NIGHT_METRIC_ID).
    #[serde(default)]
    pub night: bool,
    /// First-life positions in world units, by player id. A respawn uses the fountain.
    #[serde(default)]
    pub placements: BTreeMap<u32, [i32; 2]>,
    /// Bot seats that stand still: no role-bot decisions and a Hold Position
    /// command on every life, so they never chase. Unless also in `strike_players` they never
    /// attack either, hit or not, so a basic attack demonstration shows only the hero's own attack.
    #[serde(default)]
    pub hold_players: BTreeSet<u32>,
    /// Held seats that also attack an enemy hero who comes within STRIKE_REACH of their placement
    /// (of where they stand, on a patrol): how a spotlight shows the demonstrated hero's death, by
    /// the ordinary attack and death rules. A hero who leaves it is let go and the seat walks back.
    #[serde(default)]
    pub strike_players: BTreeSet<u32>,
    /// Hit points of a held hero, per mille of its normal value, so a whole
    /// demonstration fits one life.
    #[serde(default = "ShowcaseConfig::default_hold_hp_permille")]
    pub hold_hp_permille: u32,
    /// Items a player starts with, by player id (an item spotlight demonstrates them). Placed as a
    /// purchase would place them (catalog and inventory group rules), without spending gold.
    #[serde(default)]
    pub start_items: BTreeMap<u32, Vec<String>>,
    /// Stage props (E630): what an ability's own cast condition needs on the stage (c19 奇襲 an
    /// allied non-hero unit at its point, b23 亡靈之契 a body near the caster).
    #[serde(default)]
    pub props: Vec<ShowcaseProp>,
    /// Held seats' scheduled casts: what a demonstration needs thrown at its hero (a passive's
    /// magic resistance shows on a real spell), by the ordinary learn and cast rules.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub casts: Vec<ShowcaseCast>,
    /// Held seats that walk between two points instead of standing: how a demonstration shows a
    /// movement slow on a moving target, by ordinary move orders at the seat's own speed.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub patrols: Vec<ShowcasePatrol>,
    /// Seats back at full life whenever they are out of every living enemy strike seat's reach, so a
    /// long demonstration cannot end its hero early; in one's reach it loses life and dies as usual.
    /// Playing and unpaused only, and a life only: the dead and the dying wait for their respawn.
    #[serde(default, skip_serializing_if = "BTreeSet::is_empty")]
    pub refill_players: BTreeSet<u32>,
    /// Abilities the demonstrated hero (`DEMONSTRATOR`) starts without, to learn when their segment
    /// comes: a passive a birth loadout ranks would otherwise show in every other segment. Rank 0 and
    /// a skill point each; ids outside its kit are ignored, so one list serves every hero of a stage.
    #[serde(default)]
    pub withheld_abilities: BTreeSet<String>,
    /// Seats kept at or below this much of their life, per mille (1..=999), whenever they are alive:
    /// a low-life target a recording needs (an execute's threshold). Applied after the refills.
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub low_hp_players: BTreeMap<u32, u32>,
    /// Held seats that attack one player's hero wherever it is, by seat (a recording condition: what a
    /// damage-taken trigger needs). Ordinary attack orders; the seat's own rules decide the rest.
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub assault_players: BTreeMap<u32, u32>,
    /// Assault seats that attack the target player's summons first, nearest to the seat, and its hero only
    /// while it has none alive (a recording condition: what a summon's death trigger needs).
    #[serde(default, skip_serializing_if = "BTreeSet::is_empty")]
    pub assault_summons: BTreeSet<u32>,
    /// A crowd of ordinary lane minions kept on the stage: the load of a performance measurement.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub crowd: Option<ShowcaseCrowd>,
}

/// Lane minions of the map's own kinds, topped up every tick to `units` living ones (half a side).
/// They see, walk, fight and die by the ordinary rules; only where and when they step in is the stage's.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ShowcaseCrowd {
    /// Living minions of both sides together, even (2..=[`Self::MAX_UNITS`]).
    pub units: u32,
    /// Lanes by the map's index; empty is every lane.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub lanes: Vec<usize>,
    /// Where the opening ranks stand, per mille of their own lane from their own base.
    pub opening: [u32; 2],
    /// Where the replacements of the fallen step in; the opening ranks' place without one.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub refill: Option<[u32; 2]>,
    /// How many of each of the map's minion kinds stand in one file, in the map's order; empty takes each once.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub mix: Vec<u32>,
    /// Bodies of each side that stand guard at home.
    #[serde(default, skip_serializing_if = "is_zero")]
    pub guards: u32,
    /// Bodies each living hero has with it: they follow and fight by the ordinary summon rules.
    #[serde(default, skip_serializing_if = "is_zero")]
    pub summons: u32,
}

fn is_zero(n: &u32) -> bool { *n == 0 }

impl ShowcaseCrowd {
    pub const MAX_UNITS: u32 = 5000;
    /// Newcomers of one side in one tick.
    const STEP: usize = 32;
    fn is_valid(&self) -> bool {
        let span = |[from, to]: [u32; 2]| from <= to && to <= 1000;
        (2..=Self::MAX_UNITS).contains(&self.units) && self.units % 2 == 0
            && span(self.opening) && self.refill.is_none_or(span)
            && self.mix.iter().all(|n| *n <= 64) && (self.mix.is_empty() || self.mix.iter().any(|n| *n > 0))
            && self.guards <= 100 && self.summons <= 50
    }
}

/// How many minions the crowd has sent in so far, by side. Kept beside the match, not in it: a
/// match without a crowd carries nothing of it.
#[derive(Clone, Copy, Debug, Default)]
pub struct ShowcaseCrowdSpawned(pub [u64; 2]);

/// One held seat's walk: from its placement to `b`, then between `a` and `b` for the whole match.
/// Casts and a strike target come first; the walk then picks up the leg it was on. Both points must
/// be reachable: the authority refuses a move to a walled point and the seat waits short of it.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ShowcasePatrol {
    pub player: u32,
    pub a: [i32; 2],
    pub b: [i32; 2],
    /// Walk only while this player's hero has a living summon, else hold the placement (a recording condition:
    /// 玉子's 百箭齊發 arrows seen keeping on a moving target, VFX acceptance 2026-11-16). None: the whole match.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub while_summons_of: Option<u32>,
}

/// The seats on their way back to `a`. No row: heading for `b`. The seat's decision turns it round
/// on arrival (a leg outlives whatever interrupts it, so a cast mid-way does not turn it back).
#[derive(Clone, Debug, Default)]
pub struct ShowcasePatrolLegs(pub BTreeSet<u32>);

/// One held seat's scheduled cast. The seat learns the ability up to `rank` through the normal
/// upgrade input. The schedule replaces the ability's cooldown (the stage clears it every tick);
/// range and every other cast rule stay the authority's.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ShowcaseCast {
    pub player: u32,
    pub ability: String,
    pub rank: u8,
    pub target: ShowcaseCastTarget,
    /// Match seconds of the first cast, warmup included; a cast due in warmup is made when play
    /// starts. Unused with `when_near`.
    #[serde(default)]
    pub first_seconds: u32,
    /// [x, y, radius]: the schedule runs from when the target player's hero walks into this circle
    /// and stops when it leaves, so a recording times the cast by walking there.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub when_near: Option<[i32; 3]>,
    /// Seconds between casts; 0 casts once (once per entry with `when_near`).
    #[serde(default)]
    pub every_seconds: u32,
}

/// When each cast is next due, by cast index. `begin_moba_match_tick` opens a `when_near` cast's row
/// on entering its circle and closes it on leaving; the seat's decision moves it on when it casts
/// (a tick's delta time varies, so seconds cannot be read back from the clock alone). No row: not due.
#[derive(Clone, Debug, Default)]
pub struct ShowcaseCastSchedule(pub BTreeMap<usize, Fixed64>);

#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case", deny_unknown_fields)]
pub enum ShowcaseCastTarget {
    /// No target (a self or instant ability).
    None,
    /// That player's hero, where it stands; no cast while it is dead.
    Player { player: u32 },
    /// The point where that player's hero stands (an ability cast on a point); no cast while it is dead.
    PlayerPoint { player: u32 },
    /// A world position.
    Point { at: [i32; 2] },
}

/// One stage prop (E630), placed once when the match is set up.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ShowcaseProp {
    pub kind: ShowcasePropKind,
    /// The prop belongs to this player's team.
    pub team_of: u32,
    /// World position.
    pub at: [i32; 2],
    /// A unit prop's life (1..=20000, default 20000): a low one is what an execute or a kill
    /// demonstration needs (a recording condition, not a rule).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub hp: Option<i32>,
    /// A unit prop that counts as a building (IsBuilding): what a building-only effect needs to hit.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub building: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ShowcasePropKind {
    /// A creep that stands still and never fights (E630): never tracked as a lane unit (no lane
    /// route, target or attack), no movement path, zero move speed, damage and attack range. It is
    /// a living allied creep for selectors and `count_in_radius(..., creep)`.
    Unit,
    /// A body (E630): a combat unit's removal record (RetiredPositions, what `include_dead` finds),
    /// written at setup and rewritten every [`ShowcaseCorpses::REFRESH_TICKS`], so it never ages
    /// out of a dead selector's look-back (RetiredPositions::KEEP_SECONDS): it lasts the whole match.
    Corpse,
}

/// The stage's bodies (E630): (removed entity, position, team id), kept fresh by
/// `begin_moba_match_tick`. Fixed at setup; empty without a showcase.
#[derive(Clone, Debug, Default)]
pub struct ShowcaseCorpses(pub Vec<(Entity, Vec2, i32)>);

impl ShowcaseCorpses {
    /// Ticks between two rewrites of the bodies' removal records (E630): far inside any dead
    /// selector's look-back.
    pub const REFRESH_TICKS: u64 = 30;
}

impl ShowcaseConfig {
    /// A stage that changes no rule: what a test match's cheats (cheats.rs) start from.
    pub(crate) fn plain() -> Self {
        serde_json::from_value(serde_json::json!({ "start_level": 1, "minion_waves": true })).expect("the defaults")
    }

    fn default_hold_hp_permille() -> u32 { 1000 }
    pub(crate) const STRIKE_REACH: i32 = 300;
    const MAX_START_PURCHASES: usize = 64;
    /// A night stage's night: as long as the longest match (and a set_time_of_day night's cap).
    pub const NIGHT_SECONDS: i32 = 3600;
    const MAX_PROPS: usize = 16;
    /// Six a seat: a measurement goes through ten whole kits in one match.
    const MAX_CASTS: usize = 60;
    const MAX_CAST_SECONDS: u32 = 3600;
    const MAX_PATROLS: usize = 16;
    const MAX_WITHHELD: usize = 64;
    /// The seat a recording demonstrates.
    pub const DEMONSTRATOR: u32 = 1;
    const MAX_PLACEMENT: i64 = omoba_sim::terrain::MAX_GEOMETRY_RAW / omoba_sim::fixed::SCALE;
    pub fn is_valid(&self, players: &BTreeSet<u32>) -> bool {
        let in_world = |[x, y]: &[i32; 2]| [x, y].iter().all(|v| v.unsigned_abs() as i64 <= Self::MAX_PLACEMENT);
        (1..=25).contains(&self.start_level)
            && (1000..=100_000).contains(&self.hold_hp_permille)
            && self.strike_players.is_subset(&self.hold_players)
            && self.placements.keys().chain(self.hold_players.iter()).chain(self.start_items.keys())
                .chain(self.strike_players.iter()).chain(self.refill_players.iter())
                .chain(self.props.iter().map(|prop| &prop.team_of)).all(|id| players.contains(id))
            // Purchases, not slots (E490): a combined item is bought after its components, which the
            // shop consumes; a full inventory refuses the stage when the items are granted.
            && self.start_items.values().all(|items| items.len() <= Self::MAX_START_PURCHASES)
            // World coordinates, signed (E574): the nobu map spans negative x and y.
            && self.placements.values().all(in_world)
            // E630: a few props, inside the world.
            && self.props.len() <= Self::MAX_PROPS
            && self.props.iter().all(|prop| in_world(&prop.at)
                && prop.hp.is_none_or(|hp| (1..=20_000).contains(&hp))
                && (prop.kind == ShowcasePropKind::Unit || (prop.hp.is_none() && !prop.building)))
            && self.low_hp_players.iter().all(|(player, permille)| players.contains(player) && (1..=999).contains(permille))
            && self.assault_players.iter().all(|(seat, target)| self.hold_players.contains(seat) && players.contains(target) && seat != target)
            && self.assault_summons.iter().all(|seat| self.assault_players.contains_key(seat))
            && self.crowd.as_ref().is_none_or(ShowcaseCrowd::is_valid)
            && self.casts.len() <= Self::MAX_CASTS
            && self.casts.iter().all(|cast| self.hold_players.contains(&cast.player)
                && self.placements.contains_key(&cast.player)
                && cast.first_seconds <= Self::MAX_CAST_SECONDS && cast.every_seconds <= Self::MAX_CAST_SECONDS
                && match &cast.target {
                    ShowcaseCastTarget::None => cast.when_near.is_none(),
                    ShowcaseCastTarget::Player { player } | ShowcaseCastTarget::PlayerPoint { player } => players.contains(player),
                    ShowcaseCastTarget::Point { at } => in_world(at) && cast.when_near.is_none(),
                }
                && cast.when_near.is_none_or(|[x, y, radius]| in_world(&[x, y]) && radius > 0 && i64::from(radius) <= Self::MAX_PLACEMENT))
            && self.withheld_abilities.len() <= Self::MAX_WITHHELD
            && self.withheld_abilities.iter().all(|id| omoba_template_ids::ability_by_name(id)
                .and_then(omoba_template_ids::active_ability_const).is_some())
            && self.patrols.len() <= Self::MAX_PATROLS
            && self.patrols.iter().map(|patrol| patrol.player).collect::<BTreeSet<_>>().len() == self.patrols.len()
            && self.patrols.iter().all(|patrol| self.hold_players.contains(&patrol.player)
                && self.placements.contains_key(&patrol.player)
                && in_world(&patrol.a) && in_world(&patrol.b) && patrol.a != patrol.b)
    }
    /// Each cast's ability is in its seat's kit, and the stage's level learns it up to its rank.
    fn casts_fit(&self, hero_of: impl Fn(u32) -> Option<String>) -> bool {
        self.casts.iter().all(|cast| {
            let Some(hero) = hero_of(cast.player).and_then(|hero| omoba_template_ids::hero_by_name(&hero)) else { return false };
            let Some(ability) = omoba_template_ids::hero_abilities(hero)
                .iter().find(|id| id.as_str() == cast.ability) else { return false };
            let Some(def) = omoba_template_ids::active_ability_const(*ability) else { return false };
            cast.rank >= 1 && cast.rank <= def.max_level && def.levels.get(usize::from(cast.rank) - 1)
                .is_some_and(|level| self.start_level >= i32::from(level.required_hero_level))
        })
    }
    /// Where a strike seat measures STRIKE_REACH from: its place, so an attack it walks up for does
    /// not carry its reach along after the hero. A patrol has no place: where it stands now.
    pub(crate) fn strike_center(&self, player: u32, own: Vec2) -> Vec2 {
        self.placements.get(&player).filter(|_| !self.patrols.iter().any(|patrol| patrol.player == player))
            .map_or(own, |[x, y]| Vec2::new(Fixed64::from_i32(*x), Fixed64::from_i32(*y)))
    }
    /// A held seat that is not a striker: no idle attack (its preference, set up with the stage)
    /// and no answer to a hit.
    fn holds_fire(&self, player_id: u32) -> bool {
        self.hold_players.contains(&player_id) && !self.strike_players.contains(&player_id)
    }
    fn holds(config: &SingleLaneConfig, player_id: u32) -> bool {
        config.showcase.as_ref().is_some_and(|showcase| showcase.hold_players.contains(&player_id))
    }
    /// A held seat struck down is back on its place after HELD_RESPAWN_SECONDS: b13_old 背刺 killed
    /// seat 6 during its own segment, and the level table's 56 s plus a walk from the fountain
    /// outlasted the recording's time box before the attack segment found a stand-in.
    pub const HELD_RESPAWN_SECONDS: i32 = 2;
    /// Where and after how long a held seat respawns; None for any other seat.
    fn held_respawn(config: &SingleLaneConfig, player_id: u32) -> Option<(Fixed64, [i32; 2])> {
        let showcase = config.showcase.as_ref()?;
        if !showcase.hold_players.contains(&player_id) { return None; }
        let place = *showcase.placements.get(&player_id)?;
        Some((Fixed64::from_i32(Self::HELD_RESPAWN_SECONDS), place))
    }
}

#[derive(Clone, Debug)]
pub struct SingleLanePlayerConfig {
    pub player_id: u32,
    pub team_id: u32,
    pub hero: String,
}

#[derive(Clone, Debug)]
pub struct SingleLaneConfig {
    pub objective_comeback_rules: ObjectiveComebackRules,
    pub tower_plating_rules: Option<TowerPlatingRules>,
    pub kill_bounty_rules: KillBountyRules,
    pub death_streak_rules: DeathStreakRules,
    pub minion_growth_rules: MinionGrowthRules,
    pub building_reward_rules: BuildingRewardRules,
    /// Shared lane/nexus tower pressure; zero max bonus disables the ramp.
    pub tower_focus_rules: TowerFocusRules,
    /// Authority input-mode lock and bounded held-direction lease; never renderer clocks.
    pub input_scheme_rules: crate::runtime::input_scheme::InputSchemeRules,
    /// None preserves the verified straight lane. Some selects a compiled Lua map.
    pub map_id: Option<String>,
    pub seed: u64,
    pub players: [u32; 2],
    /// Authenticated wire team IDs; array indices remain lane sides (0/1).
    pub teams: [u32; 2],
    pub heroes: [String; 2],
    /// Initial players stay first for compatibility; extra players have explicit teams.
    pub additional_players: Vec<SingleLanePlayerConfig>,
    pub warmup: Fixed64,
    pub respawn_delay: Fixed64,
    pub wave_interval: Fixed64,
    /// Match time from the start of play to the first wave (map first_wave_seconds, E187); 0 = at once.
    pub first_wave_delay: Fixed64,
    pub creeps_per_wave: u32,
    /// Formal map plans use the shared authored composition. Isolated legacy
    /// fixtures may still request a simple fixed-size wave explicitly.
    pub authored_minion_waves: bool,
    pub lane_length: Fixed64,
    pub tower_hp: Fixed64,
    pub base_hp: Fixed64,
    pub passive_gold_per_second: u32,
    pub hero_kill_gold: u32,
    pub first_kill_bonus_gold: u32,
    pub hero_assist_gold: u32,
    pub hero_kill_xp: u32,
    pub hero_assist_xp: u32,
    pub lane_creep_xp: u32,
    /// Last hit only; nearby XP recipients do not share this reward.
    pub lane_creep_gold: u32,
    pub lane_xp_radius: u32,
    /// Map-authored multiplier on every hero XP award, integer per-mille (1000 = 1.0, 100..=10000).
    pub hero_xp_scale_permille: u32,
    pub assist_window_seconds: u32,
    /// Explicit opt-in; legacy TD/straight-lane fixtures remain unchanged.
    pub base_recovery_enabled: bool,
    /// Explicit opt-in; never inferred from legacy GameMode::Moba stories.
    pub mana_enabled: bool,
    /// Original shop rules (courier-spec-2026-11-09 §0): a purchase outside shop reach goes to the
    /// player's stash ([`super::comp::STASH_SLOTS`]) and each player has a courier. Off, the default, keeps the
    /// purchase radius check that fixtures and older recipes assert.
    pub shop_range_rule: bool,
    /// Explicit authority loadouts; absent players have no summoner spells.
    /// Selection is validated before any entities are spawned.
    pub summoner_loadouts: BTreeMap<u32, [Option<String>; 2]>,
    /// Slot 0 catalog ids. Empty leaves every hero unequipped. `None` is an
    /// explicit clear. The authored training file is applied by the server,
    /// not by this default.
    pub trinket_loadouts: BTreeMap<u32, Option<u16>>,
    /// Spotlight recording stage; `None` for every real match.
    pub showcase: Option<ShowcaseConfig>,
    /// The role bots' behaviour-tree brain (docs/plans/2026-12-24-bot-ai); `None` keeps the original planner.
    #[cfg(feature = "kcp")]
    pub bot_ai: Option<bots::BotAiConfig>,
    /// The original game's rules (templates/game_rules.lua): starting gold and income schedule
    /// (instead of `passive_gold_per_second`), sale refund, experience table, respawn by level
    /// (instead of `respawn_delay`), hero magic resistance and move speed cap, idle acquisition
    /// and retaliation. Formal matches set it (role plans, the server's single-lane config);
    /// `None`, the default, keeps the legacy rules that fixtures assert.
    pub game_rules: Option<omoba_template_ids::GameRulesConst>,
}

impl Default for SingleLaneConfig {
    fn default() -> Self {
        Self {
            tower_focus_rules: TowerFocusRules::default(),
            objective_comeback_rules: ObjectiveComebackRules::default(),
            tower_plating_rules: None,
            building_reward_rules: BuildingRewardRules::default(),
            kill_bounty_rules: KillBountyRules::default(),
            death_streak_rules: DeathStreakRules::default(),
            minion_growth_rules: MinionGrowthRules::default(),
            input_scheme_rules: crate::runtime::input_scheme::InputSchemeRules::default(),
            map_id: None,
            seed: 1,
            players: [1, 2],
            teams: [1, 2],
            heroes: ["training_luminary".into(), "training_luminary".into()],
            additional_players: Vec::new(),
            warmup: Fixed64::from_i32(2),
            respawn_delay: Fixed64::from_i32(5),
            wave_interval: Fixed64::from_i32(8),
            first_wave_delay: Fixed64::ZERO,
            creeps_per_wave: 3,
            authored_minion_waves: false,
            lane_length: Fixed64::from_i32(2400),
            tower_hp: Fixed64::from_i32(1200),
            base_hp: Fixed64::from_i32(1600),
            passive_gold_per_second: omoba_template_ids::MOBA_PASSIVE_GOLD_PER_SECOND,
            hero_kill_gold: omoba_template_ids::MOBA_HERO_KILL_GOLD,
            first_kill_bonus_gold: 0,
            hero_assist_gold: omoba_template_ids::MOBA_HERO_ASSIST_GOLD,
            hero_kill_xp: omoba_template_ids::MOBA_HERO_KILL_XP,
            hero_assist_xp: omoba_template_ids::MOBA_HERO_ASSIST_XP,
            lane_creep_xp: omoba_template_ids::MOBA_LANE_CREEP_XP,
            lane_creep_gold: omoba_template_ids::MOBA_LANE_CREEP_GOLD,
            lane_xp_radius: omoba_template_ids::MOBA_LANE_XP_RADIUS,
            hero_xp_scale_permille: 1000,
            assist_window_seconds: omoba_template_ids::MOBA_ASSIST_WINDOW_SECONDS,
            base_recovery_enabled: false,
            mana_enabled: false,
            shop_range_rule: false,
            summoner_loadouts: BTreeMap::new(),
            trinket_loadouts: BTreeMap::new(),
            showcase: None,
            #[cfg(feature = "kcp")]
            bot_ai: None,
            game_rules: None,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LaneRole {
    Hero,
    Creep,
    Tower,
    Inhibitor,
    NexusTower,
    Base,
}

impl LaneRole {
    fn is_tower(self) -> bool { matches!(self, Self::Tower | Self::NexusTower) }
}

#[derive(Clone, Debug)]
struct LaneUnit {
    entity: Entity,
    team: u8,
    role: LaneRole,
    attack_remaining: Fixed64,
    attack_duration: Fixed64,
    base_attack_interval: Fixed64,
    lane: usize,
    next_waypoint: usize,
    last_hit_retired: bool,
    target: Option<Entity>,
    target_protected: bool,
    attack_sequence: u32,
    tower_focus: tower_focus::TowerFocusState,
}

#[derive(Clone, Debug)]
struct ChampionAggression {
    attacker: Entity,
    victim: Entity,
    expires: Fixed64,
    minion_help: bool,
    minion_expires: Fixed64,
    defender_team: u8,
    victim_position: Vec2,
}

#[derive(Clone, Debug)]
struct BrushAttackReveal {
    attacker: Entity,
    expires: Fixed64,
}

#[derive(Clone, Debug)]
pub struct MobaHeroSlot {
    pub player_id: u32,
    /// Persistent authority policy. Hero replacement never resets this roster value.
    combat_preferences: crate::runtime::combat_controls::OwnerCombatPreferences,
    input_scheme: crate::runtime::input_scheme::OwnerInputScheme,
    /// Lane side (0/1), independent of this slot's index in the player roster.
    pub side: usize,
    pub entity: Option<Entity>,
    pub deaths: u32,
    pub kills: u32,
    /// Consecutive credited hero kills since this player last died.
    pub kill_streak: u32,
    /// Credited enemy deaths since the last credited kill; persists across lives.
    pub unanswered_deaths: u32,
    pub assists: u32,
    /// Original rules (E187): credited hero kills in the current chain, each within the multi-kill
    /// window of the previous one, and the match time of the last.
    multi_kill: (u32, Fixed64),
    lethal_pending: bool,
    recall: Option<(Vec2, Fixed64)>,
    pub respawns: u32,
    pub respawn_at: Option<Fixed64>,
    hero: Hero,
    inventory: Inventory,
    gold: Gold,
    pub(crate) summoners: crate::runtime::summoner_runtime::SummonerLoadout,
    /// Slot 0 trinket. Independent of inventory, abilities, and summoners.
    /// Omission stays unequipped until an authoritative loadout is installed.
    pub(crate) trinket: super::ward_world::WardRosterState,
    /// v3 `unit_state` rows of scope `hero` (unit_var), kept from the last life for the next.
    hero_vars: Vec<(String, serde_json::Value)>,
    /// v3 statuses of scope `hero` / `permanent` (status_scope), kept from the last life for the next.
    pub(crate) hero_statuses: Vec<super::status_scope::KeptStatus>,
    /// The body of the last death and the abilities inactive on it (ability_slots, E670).
    retired_body: Option<specs::Entity>,
    retired_inactive: Vec<String>,
    /// Under `shop_range_rule` (courier-spec §1): the player's courier and where it (re)spawns,
    /// the hero's first spawn point; None until the hero first spawns.
    pub(crate) courier: Option<Entity>,
    courier_spawn: Option<Vec2>,
}

impl MobaHeroSlot {
    pub fn input_scheme(&self) -> crate::runtime::input_scheme::OwnerInputScheme { self.input_scheme }
    /// Stable roster content identity, including while no hero life is present.
    pub fn hero_content_id(&self) -> &str { &self.hero.id }
    pub fn combat_preferences(&self) -> crate::runtime::combat_controls::OwnerCombatPreferences {
        self.combat_preferences
    }
    /// Roster wallet after [`record_moba_death`] and before the replacement spawn.
    /// A cleared entity without an admitted respawn is not this wallet.
    pub(crate) fn admitted_dead_wallet(&mut self) -> Option<(&mut Inventory, &mut Gold)> {
        if self.entity.is_none() && self.respawn_at.is_some() && self.deaths > 0 {
            Some((&mut self.inventory, &mut self.gold))
        } else {
            None
        }
    }

    pub(crate) fn admitted_dead_wallet_ref(&self) -> Option<(&Inventory, Gold)> {
        if self.entity.is_none() && self.respawn_at.is_some() && self.deaths > 0 {
            Some((&self.inventory, self.gold))
        } else {
            None
        }
    }

    /// Lethal damage has been recorded and the replacement spawn has not happened.
    pub(crate) fn death_is_pending(&self) -> bool {
        self.lethal_pending
    }

    /// Test-only poison. Communication HUD facts must ignore this cache.
    #[cfg(test)]
    pub(crate) fn poison_cached_progression_for_test(&mut self) {
        self.hero.abilities.clear();
        self.hero.abilities.push("stale_cached_ability".to_string());
        self.hero.start_cooldown("stale_cached_ability", Fixed64::from_i32(99));
        self.inventory.slots[0] = Some(ItemInstance {
            item_id: omoba_template_ids::MOBA_ITEM_CATALOG[0].id.to_string(),
            cooldown_remaining: 50.0,
        });
    }

    /// Installs the same wallet predicate `record_moba_death` leaves behind.
    #[cfg(test)]
    pub(crate) fn install_admitted_dead_wallet_for_test(&mut self, inventory: Inventory) {
        self.entity = None;
        self.deaths = self.deaths.max(1);
        self.respawn_at = Some(Fixed64::from_i32(1));
        self.inventory = inventory;
    }
}

/// Combat policy copied from the catalog row at placement. A missing key is an
/// ordinary body, not a ward.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct WardCombatPolicy {
    pub direct_attack: omoba_template_ids::TrinketDirectAttackConst,
    pub automatic_acquisition: omoba_template_ids::TrinketAutomaticAcquisitionConst,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CombatPreferenceAdmissionError { WrongOwner, InvalidPhase, InvalidAcquisition }

#[cfg(test)]
#[path = "moba_match/combat_preference_tests.rs"]
mod combat_preference_tests;
#[cfg(test)]
#[path = "moba_match/input_scheme_tests.rs"]
mod input_scheme_tests;

#[derive(Clone, Debug)]
pub struct MobaMatch {
    base_structures: Vec<base_structures::RespawningStructure>,
    /// Inhibitor fall consequences: scheduled extra minions and lost general tower intensify (E187).
    barracks_fall: base_structures::BarracksFall,
    /// Index of the last home_aura speed_up refresh (E187: every `speed_up_refresh_ms` of play from
    /// its start time); None before the first.
    home_speed_refresh: Option<i64>,
    pub config: SingleLaneConfig,
    pub phase: MobaMatchPhase,
    pub elapsed: Fixed64,
    pub(crate) input_step: Option<crate::runtime::input_scheme::InputSchemeStepSnapshot>,
    input_reset_sources: BTreeSet<Entity>,
    input_attack_reset_sources: BTreeSet<Entity>,
    earned_gold: [u64;2],
    comeback: objective_comeback::ComebackState,
    income_remainder_raw: i64,
    pending_income_delta_raw: i64,
    pub waves: u32,
    pub heroes: Vec<MobaHeroSlot>,
    pub towers: [Option<Entity>; 2],
    /// One tower per side per lane. `towers` remains the first surviving tower
    /// for legacy HUD/bot callers, never the base-unlock authority.
    pub lane_towers: Vec<[Option<Entity>; 2]>,
    /// Per-lane outer-to-inner authoritative retirement state.
    pub lane_tower_layers: Vec<Vec<[Option<Entity>; 2]>>,
    /// The second tower of each layer on maps with paired towers (E187 §5.2, nobu_map.lua: two
    /// towers per tier), same shape as `lane_tower_layers`; empty on every other map. A layer is
    /// standing while either of its towers stands.
    pub lane_tower_partners: Vec<Vec<[Option<Entity>; 2]>>,
    routes: Vec<[Vec<Vec2>; 2]>,
    pub bases: [Option<Entity>; 2],
    pub jungle_camps: Vec<MobaJungleCamp>,
    assist_ledger: super::moba_assist::AssistLedger,
    first_tower:first_tower::FirstTowerState,
    first_kill:first_kill::FirstKillState,
    kill_log:kill_log::KillLog,
    /// Team surrender votes (E187, vscripts/computer_system/surrender.lua).
    surrender: surrender::SurrenderState,
    objective_notices:objective_notice::ObjectiveNotices,
    personal_buffs: BTreeMap<(u32,&'static str),personal_buffs::PersonalBuffLease>,
    objective_buffs: BTreeMap<(usize,&'static str),objective_buffs::TeamObjectiveLease>,
    tower_plates:BTreeMap<u64,tower_plating::PlateLedger>,
    minion_aura_targets: BTreeMap<(Entity,&'static str),(i32,i32)>,
    champion_aggression: BTreeMap<(u64, u64), ChampionAggression>,
    brush_attack_reveals: BTreeMap<(u64, u32), BrushAttackReveal>,
    next_wave_at: Fixed64,
    units: BTreeMap<u64, LaneUnit>,
    pub(crate) summoner_catalog: Option<crate::runtime::summoner_runtime::SummonerCatalog>,
    /// Canonical placed-ward id to the policy copied at spawn.
    pub(crate) ward_policies: BTreeMap<u64, WardCombatPolicy>,
    /// Live summons of `invulnerable` templates, (id, generation): never
    /// attackable or damageable. Every acquisition and damage gate (and the
    /// disclosed replica gate built from it) reads `current_match_target_attackable`.
    pub(crate) invulnerable_summons: std::collections::BTreeSet<(u32, i32)>,
    /// Fallen map trees and their regrow times (E242).
    pub(crate) trees: super::tree_cut::TreeCuts,
    /// Live ground pickups (E243).
    pub(crate) pickups: super::pickup::Pickups,
}

impl MobaMatch {
    /// A lane unit's current attack target and its attack range, as the lane step decides them
    /// (moba_headless creep facing probe, E491).
    pub fn lane_attack(&self, world: &World, entity: Entity) -> Option<(Entity, Fixed64)> {
        let unit = self.units.get(&entity_key(entity))?;
        let target = unit.target?;
        let base = world.read_storage::<Unit>().get(entity).map(|body| body.attack_range)
            .unwrap_or_else(|| Fixed64::from_i32(if unit.role.is_tower() {650} else {140}));
        let buffs = world.read_resource::<crate::runtime::BuffStore>();
        let range = if unit.role == LaneRole::Creep {
            crate::runtime::UnitStats::from_refs(&buffs, false).final_attack_range(base, entity)
        } else {base};
        Some((target, range))
    }

    /// A lane unit's role (creep, tower, base…), for diagnostics.
    pub fn lane_role(&self, entity: Entity) -> Option<LaneRole> {
        self.units.get(&entity_key(entity)).map(|unit| unit.role)
    }

    fn protects_champion(&self, unit: &LaneUnit, source_pos: Vec2, other: &LaneUnit, sieging: bool) -> bool {
        if sieging {return false;}
        let attacker=entity_key(other.entity);
        self.champion_aggression.range((attacker,0)..=(attacker,u64::MAX)).any(|(_,a)|
            (unit.role.is_tower() || (a.minion_help && a.minion_expires>self.elapsed)) && a.defender_team == unit.team
                && (a.victim_position-source_pos).length_squared() <= Fixed64::from_i32(500)*Fixed64::from_i32(500))
    }
    fn input_scheme_owner_index(&self, authenticated_owner: u32, requested_owner: u32)
        -> Result<usize, crate::runtime::input_scheme::InputSchemeError> {
        use crate::runtime::input_scheme::InputSchemeError;
        if self.elapsed<Fixed64::ZERO { return Err(InputSchemeError::InvalidClock); }
        if authenticated_owner==0 || authenticated_owner!=requested_owner { return Err(InputSchemeError::WrongOwner); }
        if matches!(self.phase,MobaMatchPhase::Finished{..}) { return Err(InputSchemeError::InvalidPhase); }
        let mut matches=self.heroes.iter().enumerate().filter(|(_,slot)| slot.player_id==authenticated_owner);
        let index=matches.next().map(|(index,_)|index).ok_or(InputSchemeError::WrongOwner)?;
        if matches.next().is_some() { return Err(InputSchemeError::WrongOwner); }
        Ok(index)
    }
    pub fn input_scheme_elapsed(&self) -> Fixed64 { if self.elapsed<self.config.warmup {Fixed64::ZERO} else {self.elapsed-self.config.warmup} }
    pub fn admit_input_scheme(&mut self, authenticated_owner: u32, requested_owner: u32, raw: u32)
        -> Result<(), crate::runtime::input_scheme::InputSchemeError> {
        let index=self.input_scheme_owner_index(authenticated_owner,requested_owner)?;
        let elapsed=self.input_scheme_elapsed();
        self.heroes[index].input_scheme.select(raw,elapsed,self.config.input_scheme_rules)
    }
    pub fn admit_direction(&mut self, authenticated_owner: u32, source: Entity,
        gesture: crate::runtime::input_scheme::DirectionGesture, x: i32, y: i32)
        -> Result<crate::runtime::input_scheme::DirectionAdmission, crate::runtime::input_scheme::InputSchemeError> {
        use crate::runtime::input_scheme::InputSchemeError;
        let index=self.input_scheme_owner_index(authenticated_owner,authenticated_owner)?;
        if self.phase!=MobaMatchPhase::Playing { return Err(InputSchemeError::InvalidPhase); }
        let slot=&self.heroes[index];
        if slot.entity!=Some(source) || slot.lethal_pending || source.gen().id()<=0 { return Err(InputSchemeError::InvalidSource); }
        let key=crate::runtime::selective::CanonicalEntityKey{id:source.id(),generation:source.gen().id() as u32};
        let elapsed=self.input_scheme_elapsed();
        self.heroes[index].input_scheme.admit_direction(key,gesture,x,y,elapsed,self.config.input_scheme_rules)
    }
    pub fn neutralize_direction(&mut self, owner: u32, source: Entity) {
        if let Ok(index)=self.input_scheme_owner_index(owner,owner) {
            if self.heroes[index].entity==Some(source) {self.heroes[index].input_scheme.neutralize();}
        }
    }
    pub fn direction_for_source(&self, owner: u32, source: Entity) -> Vec2 {
        let Ok(index)=self.input_scheme_owner_index(owner,owner) else { return Vec2::ZERO; };
        let slot=&self.heroes[index];
        if self.phase!=MobaMatchPhase::Playing || slot.entity!=Some(source) || slot.lethal_pending || source.gen().id()<=0 { return Vec2::ZERO; }
        slot.input_scheme.direction(crate::runtime::selective::CanonicalEntityKey{id:source.id(),generation:source.gen().id() as u32},self.input_scheme_elapsed())
    }
    /// Trusted owner admission seam; wire authentication must supply `authenticated_owner`.
    /// This does not cancel commands, attacks, recalls or cooldowns.
    pub fn admit_combat_preferences(&mut self, authenticated_owner: u32, requested_owner: u32,
        acquisition_raw: u8, idle_auto_attack: bool) -> Result<(), CombatPreferenceAdmissionError> {
        use crate::runtime::combat_controls::{CombatPreferenceUpdate, OwnerCombatPreferences};
        if authenticated_owner == 0 || authenticated_owner != requested_owner {
            return Err(CombatPreferenceAdmissionError::WrongOwner);
        }
        if self.phase != MobaMatchPhase::Playing { return Err(CombatPreferenceAdmissionError::InvalidPhase); }
        let mut matches = self.heroes.iter().enumerate().filter(|(_, slot)| slot.player_id == authenticated_owner);
        let index = matches.next().map(|(index, _)| index).ok_or(CombatPreferenceAdmissionError::WrongOwner)?;
        if matches.next().is_some() || self.heroes[index].combat_preferences.owner_id() != authenticated_owner {
            return Err(CombatPreferenceAdmissionError::WrongOwner);
        }
        let next = OwnerCombatPreferences::try_from_raw(CombatPreferenceUpdate {
            owner_id: authenticated_owner, acquisition_raw, idle_auto_attack, champion_only_direct: false,
        }).map_err(|_| CombatPreferenceAdmissionError::InvalidAcquisition)?;
        self.heroes[index].combat_preferences = next;
        Ok(())
    }

    /// A showcase seat that does not fight back (ShowcaseConfig::holds_fire).
    pub(crate) fn showcase_holds_fire(&self, unit: Entity) -> bool {
        self.config.showcase.as_ref().is_some_and(|showcase| self.heroes.iter()
            .any(|slot| slot.entity == Some(unit) && showcase.holds_fire(slot.player_id)))
    }
    pub(crate) fn combat_preferences_for_source(&self, owner: u32, source: Entity)
        -> Option<crate::runtime::combat_controls::OwnerCombatPreferences> {
        let mut slots = self.heroes.iter().filter(|slot| slot.player_id == owner);
        let slot = slots.next()?;
        if owner == 0 || slots.next().is_some() || slot.entity != Some(source)
            || slot.combat_preferences.owner_id() != owner { return None; }
        Some(slot.combat_preferences)
    }
    /// Aggregate admission only, not prerequisite identities or hidden HP.
    pub(crate) fn disclosed_structure_states(&self)->BTreeMap<u64,[u8;2]> {
        self.units.values().filter_map(|unit| {
            let role=match unit.role {LaneRole::Tower|LaneRole::NexusTower|LaneRole::Inhibitor=>1,LaneRole::Base=>2,_=>return None};
            Some((crate::runtime::canonical_entity_id(unit.entity),
                [role,u8::from(self.phase==MobaMatchPhase::Playing && self.structure_unlocked(unit))]))
        }).collect()
    }
    /// Read-only base progression rows (inhibitors, nexus towers) for diagnostics:
    /// (team, lane, role, entity, respawn_at, currently attackable).
    pub fn base_structure_rows(&self) -> Vec<(usize, usize, LaneRole, Option<Entity>, Option<Fixed64>, bool)> {
        self.base_structures.iter().map(|node| {
            let unlocked = match node.role {
                LaneRole::Inhibitor => self.lane_cleared(node.lane, node.team),
                LaneRole::NexusTower => self.inhibitor_down(node.team, None),
                _ => true,
            };
            (node.team, node.lane, node.role, node.entity, node.respawn_at(), unlocked)
        }).collect()
    }

    /// Standing towers of `team` in `layer` of `lane`: the layer slot and, on maps with paired
    /// towers, its partner (E187 §5.2).
    fn layer_towers(&self, lane: usize, layer: usize, team: usize) -> impl Iterator<Item = Entity> + '_ {
        let slot = |layers: &Vec<Vec<[Option<Entity>; 2]>>| layers.get(lane).and_then(|l| l.get(layer)).and_then(|l| l[team]);
        slot(&self.lane_tower_layers).into_iter().chain(slot(&self.lane_tower_partners))
    }

    /// Outer-to-inner layer index of a standing tower of `team` in `lane`.
    pub(crate) fn tower_layer_of(&self, lane: usize, team: usize, entity: Entity) -> Option<usize> {
        let layers = self.lane_tower_layers.get(lane)?.len();
        (0..layers).find(|&layer| self.layer_towers(lane, layer, team).any(|tower| tower == entity))
    }

    /// The outermost layer of `lane` where `team` still has a tower: only its towers can be attacked.
    fn frontier_layer(&self, lane: usize, team: usize) -> Option<usize> {
        let layers = self.lane_tower_layers.get(lane).map_or(0, Vec::len);
        (0..layers).find(|&layer| self.layer_towers(lane, layer, team).next().is_some())
    }

    /// The side's authored fountain (E187, nobu_map.lua teams.*.fountain): its home for recall, base
    /// recovery and the home shop. None on maps without one (the base is home).
    pub(crate) fn authored_fountain(&self, side: usize) -> Option<Vec2> {
        let map = self.config.map_id.as_deref().and_then(omoba_template_ids::moba_map_by_name)?;
        omoba_template_ids::moba_team_point(map.fountains, side).map(map_point)
    }

    /// Public home a bot of `side` in `lane` returns to and shops at: the authored fountain, else
    /// the start of its lane.
    pub(crate) fn bot_home(&self, lane: usize, side: usize) -> Vec2 {
        self.authored_fountain(side).unwrap_or(self.routes[lane][side][0])
    }

    /// Every tower of `team` in `lane` has fallen.
    fn lane_cleared(&self, lane: usize, team: usize) -> bool { self.frontier_layer(lane, team).is_none() }

    /// After a tower of `team` in `lane` fell: the lane's legacy first tower and the side's.
    fn refresh_lane_towers(&mut self, lane: usize, team: usize) {
        let first = self.frontier_layer(lane, team).and_then(|layer| self.layer_towers(lane, layer, team).next());
        self.lane_towers[lane][team] = first;
        self.towers[team] = self.lane_towers.iter().find_map(|lane| lane[team]);
    }

    pub fn base_unlocked(&self, side: usize) -> bool {
        if side>=2 {return false;}
        if !self.base_structures.is_empty() {
            return self.inhibitor_down(side, None) && self.base_structures.iter()
                .filter(|node|node.team==side && node.role==LaneRole::NexusTower && self.guards_base(node))
                .all(|node|node.entity.is_none());
        }
        let cleared=|lane:usize| self.lane_tower_layers.get(lane).is_some_and(|layers|!layers.is_empty()) && self.lane_cleared(lane,side);
        let lanes=0..self.lane_tower_layers.len();
        match self.config.map_id.as_deref().and_then(omoba_template_ids::moba_map_by_name)
            .map(|map|map.base_unlock).unwrap_or(omoba_template_ids::MobaBaseUnlockConst::AllLaneTowers) {
            omoba_template_ids::MobaBaseUnlockConst::AllLaneTowers=>lanes.clone().all(cleared),
            omoba_template_ids::MobaBaseUnlockConst::AnyLaneTowers=>lanes.clone().any(cleared),
        }
    }

    fn structure_unlocked(&self, unit: &LaneUnit) -> bool {
        match unit.role {
            LaneRole::Base => self.base_unlocked(unit.team as usize),
            LaneRole::Inhibitor => self.lane_cleared(unit.lane, unit.team as usize),
            LaneRole::NexusTower => self.inhibitor_down(unit.team as usize, None),
            // The outermost standing layer: both towers of a pair (E187 §5.2), else the lane's tower.
            LaneRole::Tower if !self.lane_tower_partners.is_empty() => self.frontier_layer(unit.lane, unit.team as usize)
                .is_some_and(|layer| self.layer_towers(unit.lane, layer, unit.team as usize).any(|tower| tower == unit.entity)),
            LaneRole::Tower => self.lane_towers.get(unit.lane)
                .is_some_and(|lane| lane[unit.team as usize] == Some(unit.entity)),
            _ => true,
        }
    }

    /// Current-match target policy shared by publication, acquisition, and damage.
    /// Alive, hostility, range, disclosure, and owner preference stay with the caller.
    /// A non-playing phase closes every body, including ordinary units.
    #[cfg(test)]
    pub(crate) fn note_ward_policy(
        &mut self,
        entity: Entity,
        direct_attack: omoba_template_ids::TrinketDirectAttackConst,
        automatic_acquisition: omoba_template_ids::TrinketAutomaticAcquisitionConst,
    ) {
        self.ward_policies.insert(
            crate::runtime::canonical_entity_id(entity),
            WardCombatPolicy {
                direct_attack,
                automatic_acquisition,
            },
        );
    }

    /// Missing policy means an ordinary body. Direct attack and automatic
    /// acquisition are separate authored tokens.
    pub(crate) fn ward_direct_attack_allowed(&self, entity: Entity) -> bool {
        match self.ward_policies.get(&crate::runtime::canonical_entity_id(entity)) {
            None => true,
            Some(policy) => match policy.direct_attack {
                omoba_template_ids::TrinketDirectAttackConst::DisclosedEnemy => true,
                omoba_template_ids::TrinketDirectAttackConst::NotDirectlyAttackable => false,
            },
        }
    }

    pub(crate) fn ward_automatic_acquisition_allowed(&self, entity: Entity) -> bool {
        match self.ward_policies.get(&crate::runtime::canonical_entity_id(entity)) {
            None => true,
            Some(policy) => match policy.automatic_acquisition {
                omoba_template_ids::TrinketAutomaticAcquisitionConst::Enabled => true,
                omoba_template_ids::TrinketAutomaticAcquisitionConst::Disabled => false,
            },
        }
    }

    pub fn current_match_target_attackable(&self, target: Entity) -> bool {
        self.target_attackable_with(target, || {
            self.jungle_camps.iter().any(|camp| camp.invulnerable() && camp.contains(target))
        })
    }

    fn target_attackable_with(&self, target: Entity, protected_camp: impl FnOnce() -> bool) -> bool {
        self.phase == MobaMatchPhase::Playing
            && !self.invulnerable_summons.contains(&(target.id(), target.gen().id()))
            && !protected_camp()
            && self.units.get(&entity_key(target)).is_none_or(|unit| self.structure_unlocked(unit))
    }
    /// Registers an invulnerable summon; dead or replaced lives are pruned here.
    pub(crate) fn add_invulnerable_summon(&mut self, entities: &specs::world::EntitiesRes, summon: Entity) {
        self.invulnerable_summons.retain(|&(id, generation)| {
            let live = entities.entity(id);
            live.gen().id() == generation && entities.is_alive(live)
        });
        self.invulnerable_summons.insert((summon.id(), summon.gen().id()));
    }
    pub fn is_recalling(&self, entity: Entity) -> bool {
        self.heroes.iter().any(|s| s.entity == Some(entity) && s.recall.is_some())
    }
    pub fn disclosed_npc_attack_ranges(&self,world:&World)->BTreeMap<u64,Fixed64> {
        let entities=world.entities();let props=world.has_value::<specs::storage::MaskedStorage<CProperty>>().then(||world.read_storage::<CProperty>());let bodies=world.has_value::<specs::storage::MaskedStorage<Unit>>().then(||world.read_storage::<Unit>());let buffs=world.try_fetch::<crate::runtime::BuffStore>();let mut out=BTreeMap::new();
        let live=|e|entities.is_alive(e)&&props.as_ref().and_then(|s|s.get(e)).is_some_and(|p|p.hp>Fixed64::ZERO);
        for unit in self.units.values().filter(|u|matches!(u.role,LaneRole::Creep|LaneRole::Tower|LaneRole::NexusTower)) {
            let base=bodies.as_ref().and_then(|s|s.get(unit.entity)).map_or_else(||Fixed64::from_i32(if unit.role.is_tower(){650}else{140}),|u|u.attack_range);
            let range=if !live(unit.entity){Fixed64::ZERO}else if unit.role==LaneRole::Creep {buffs.as_ref().map_or(base,|b|crate::runtime::UnitStats::from_refs(b,false).final_attack_range(base,unit.entity))}else{base};
            out.insert(crate::runtime::canonical_entity_id(unit.entity),crate::runtime::attack_visual_state::checked_range(range).unwrap_or(Fixed64::ZERO));
        }
        for body in self.jungle_camps.iter().flat_map(|c|std::iter::once(c).chain(c.members.iter())){if let Some(e)=body.entity {
            let base=Fixed64::from_i32(body.definition.attack_range);let range=if !live(e){Fixed64::ZERO}else{buffs.as_ref().map_or(base,|b|crate::runtime::UnitStats::from_refs(b,false).final_attack_range(base,e))};
            out.insert(crate::runtime::canonical_entity_id(e),crate::runtime::attack_visual_state::checked_range(range).unwrap_or(Fixed64::ZERO));
        }}out
    }
    /// The lane and jungle bodies' public attack state, asked one unit at a time.
    pub(crate) fn disclosed_npcs(&self) -> DisclosedNpcs<'_> {
        // Protection belongs to the whole camp, including its secondary bodies.
        let protected = self.jungle_camps.iter().filter(|camp| camp.invulnerable())
            .flat_map(|camp| camp.entities()).collect();
        DisclosedNpcs { state: self, protected, camps: self.jungle_camps.iter().flat_map(|camp| std::iter::once(camp).chain(camp.members.iter()))
            .filter_map(|body| Some((body.entity?, body))).collect() }
    }
    /// Build once per public snapshot, rather than scanning camps per entity.
    pub fn disclosed_unit_attack_states(&self, paused: bool) -> BTreeMap<u64, crate::runtime::attack_visual_state::AttackVisualState> {
        let mut states:BTreeMap<_,_> = self.jungle_camps.iter().flat_map(|camp|std::iter::once(camp).chain(camp.members.iter())).filter_map(|body| body.entity.map(|entity| {
            let state = if self.phase == MobaMatchPhase::Playing { body.attack_visual_state(paused) }
                else { crate::runtime::attack_visual_state::AttackVisualState::default() };
            (crate::runtime::canonical_entity_id(entity), state)
        })).collect();
        for unit in self.units.values().filter(|u|matches!(u.role,LaneRole::Creep | LaneRole::Tower | LaneRole::NexusTower)) {
            let state=if self.phase==MobaMatchPhase::Playing && unit.attack_sequence>0 && unit.attack_remaining>Fixed64::ZERO {
                crate::runtime::attack_visual_state::AttackVisualState {critical:false,sequence:unit.attack_sequence,phase:2,paused,
                    elapsed_raw:(unit.attack_duration-unit.attack_remaining).max(Fixed64::ZERO).raw(),duration_raw:unit.attack_duration.raw()}
            } else {Default::default()};
            states.insert(crate::runtime::canonical_entity_id(unit.entity),state);
        }
        states
    }
    /// Build once per visibility snapshot; no per-entity roster scan or private
    /// recall origin/deadline leaves the authority through this projection.
    pub fn disclosed_channel_states(&self) -> BTreeMap<u64, crate::runtime::channel_visual_state::ChannelVisualState> {
        use crate::runtime::channel_visual_state::ChannelVisualState;
        self.heroes.iter().filter_map(|slot| slot.entity.map(|entity| {
            let state = if self.phase == MobaMatchPhase::Playing && slot.recall.is_some() {
                ChannelVisualState::Recall
            } else { ChannelVisualState::None };
            (crate::runtime::canonical_entity_id(entity), state)
        })).collect()
    }
    #[cfg(feature = "kcp")]
    pub fn allows_player_input(&self, player_id: u32, input: &crate::runtime::PlayerInput) -> bool {
        // Transport independently enforces negotiated, authenticated capability.
        self.heroes.iter().any(|slot| slot.player_id == player_id) && single_lane_input_action_allowed(input)
    }

    /// 密技 `revive`：陣亡中的英雄下一格就復活。沒有這位玩家是 None，還活著是 false。
    pub(crate) fn revive_now(&mut self, player: u32) -> Option<bool> {
        let now = self.elapsed;
        let slot = self.heroes.iter_mut().find(|slot| slot.player_id == player)?;
        let down = slot.entity.is_none() && slot.respawn_at.is_some();
        if down { slot.respawn_at = Some(now); }
        Some(down)
    }

    /// 密技 `cd off`：召喚師技能也不用等。
    pub(crate) fn clear_summoner_cooldowns(&mut self, player: u32) {
        if let Some(slot) = self.heroes.iter_mut().find(|slot| slot.player_id == player) { slot.summoners.clear_cooldowns(); }
    }

    /// 密技 `gold`：加到英雄身上；陣亡時錢包留在名單上。
    pub(crate) fn add_gold(&mut self, world: &World, player: u32, amount: i32) -> Option<i32> {
        let slot = self.heroes.iter_mut().find(|slot| slot.player_id == player)?;
        let mut golds = world.write_storage::<Gold>();
        let gold = match slot.entity { Some(entity) => golds.get_mut(entity)?, None => &mut slot.gold };
        gold.0 = gold.0.saturating_add(amount);
        Some(gold.0)
    }

    /// 密技 `hold`：站在原地、不攻擊也不還手（同展示的木樁），倒下也很快回到這裡。
    pub(crate) fn hold_still(&mut self, player: u32, at: Option<Vec2>) {
        use crate::runtime::combat_controls::{AttackAcquisition, CombatPreferenceUpdate, OwnerCombatPreferences};
        let stage = self.config.showcase.get_or_insert_with(ShowcaseConfig::plain);
        match at {
            Some(at) => {
                stage.hold_players.insert(player);
                stage.placements.insert(player, [(at.x.raw() / 1024) as i32, (at.y.raw() / 1024) as i32]);
            }
            None => { stage.hold_players.remove(&player); stage.placements.remove(&player); }
        }
        if let Some(slot) = self.heroes.iter_mut().find(|slot| slot.player_id == player) {
            slot.combat_preferences = if at.is_some() {
                OwnerCombatPreferences::try_from_raw(CombatPreferenceUpdate { owner_id: player, acquisition_raw: AttackAcquisition::Hero.raw(),
                    idle_auto_attack: false, champion_only_direct: false })
            } else { OwnerCombatPreferences::legacy(player) }.expect("validated MOBA roster owner");
        }
    }

    pub fn owns_npc_combat(&self, entity: Entity) -> bool {
        self.jungle_camps.iter().any(|camp| camp.contains(entity)) || self.units
            .get(&entity_key(entity))
            .is_some_and(|unit| matches!(unit.role, LaneRole::Creep | LaneRole::Tower | LaneRole::NexusTower))
    }

    /// Current roster in slot order. `entity == None` keeps membership.
    /// Duplicate or zero player ids, and a side with no `config.teams` entry, fail closed.
    pub fn communication_roster(&self) -> Result<Vec<CommunicationMember>, CommunicationRosterError> {
        let mut seen = HashSet::new();
        let mut members = Vec::with_capacity(self.heroes.len());
        for slot in &self.heroes {
            if slot.player_id == 0 || !seen.insert(slot.player_id) {
                return Err(CommunicationRosterError::DuplicateOrZero);
            }
            let Some(team_id) = self.config.teams.get(slot.side).copied() else {
                return Err(CommunicationRosterError::UnresolvedTeam);
            };
            members.push(CommunicationMember {
                player_id: slot.player_id,
                side: slot.side,
                team_id,
            });
        }
        Ok(members)
    }

    fn communication_slot(&self, player_id: u32) -> Option<&MobaHeroSlot> {
        let mut found = None;
        for slot in &self.heroes {
            if slot.player_id == player_id {
                if found.is_some() {
                    return None;
                }
                found = Some(slot);
            }
        }
        found
    }

    /// Inclusive AABB of the compiled map's lanes, camps, and terrain, in `Vec2` raw units.
    /// The point set matches fog geometry sources. A legacy match with no `map_id` is the
    /// straight lane segment `x in [0, lane_length]`, `y == 0`.
    pub fn communication_point_allowed(&self, point: Vec2) -> bool {
        let Some((min_x, min_y, max_x, max_y)) = communication_bounds_raw(self) else {
            return false;
        };
        let x = point.x.raw();
        let y = point.y.raw();
        x >= min_x && x <= max_x && y >= min_y && y <= max_y
    }

    /// Authored camp home. Live entity position, respawn, and returning state are not read.
    /// Two camps with the same id fail closed.
    pub fn communication_objective_home(&self, objective_id: &str) -> Option<Vec2> {
        let mut home = None;
        for camp in &self.jungle_camps {
            if camp.definition.id == objective_id {
                if home.is_some() {
                    return None;
                }
                home = Some(Vec2::new(
                    Fixed64::from_i32(camp.definition.position.0),
                    Fixed64::from_i32(camp.definition.position.1),
                ));
            }
        }
        home
    }

    /// Public kills, deaths, and assists for a current roster player. No display name.
    pub fn communication_public_score(&self, player_id: u32) -> Option<(u32, u32, u32)> {
        let slot = self.communication_slot(player_id)?;
        Some((slot.kills, slot.deaths, slot.assists))
    }
}

/// One current roster member. Team id is `config.teams[side]`, not a cached copy.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct CommunicationMember {
    pub player_id: u32,
    pub side: usize,
    pub team_id: u32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CommunicationRosterError {
    DuplicateOrZero,
    UnresolvedTeam,
}

fn communication_bounds_raw(state: &MobaMatch) -> Option<(i64, i64, i64, i64)> {
    if let Some(id) = state.config.map_id.as_deref() {
        let map = omoba_template_ids::moba_map_by_name(id)?;
        // The authored playable bounds (E187 §5.8), else lanes, camps and terrain.
        let extent = map.extent()?;
        let raw = |v: i32| Fixed64::from_i32(v).raw();
        return Some((raw(extent.min.0), raw(extent.min.1), raw(extent.max.0), raw(extent.max.1)));
    }
    let max_x = state.config.lane_length.raw();
    if max_x < 0 {
        return None;
    }
    Some((0, 0, max_x, 0))
}

#[cfg(feature = "kcp")]
pub fn single_lane_input_action_allowed(input: &crate::runtime::PlayerInput) -> bool {
    use crate::runtime::PlayerInputEnum as I;
    if let Some(I::OwnedSummonOrder(order)) = input.action.as_ref() {
        return super::summon_orders::decode(order).is_ok();
    }
    matches!(
        input.action,
        Some(
            I::NoOp(_)
                | I::MoveTo(_)
                | I::AttackMove(_)
                | I::AttackTarget(_)
                | I::HoldPosition(_)
                | I::Stop(_)
                | I::ShowcaseResetHero(_)
                | I::Cheat(_)
                | I::CastAbility(_)
                | I::UpgradeAbility(_)
                | I::ItemUse(_)
                | I::ItemBuy(_)
                | I::ItemSell(_)
                | I::ShopUndo(_)
                | I::Recall(_)
                | I::SummonerCast(_)
                | I::WardPlacement(_)
                | I::CombatPreferences(_)
                | I::InputScheme(_)
                | I::Direction(_)
        )
    )
}

fn entity_key(entity: Entity) -> u64 {
    (u64::from(entity.id()) << 32) | u64::from(entity.gen().id() as u32)
}

/// The gold a unit's death pays its killer (unit attribute `gold_bounty`, Dota GetGoldBounty):
/// a lane creep its minion type's (the last-hit gold), a jungle body its definition's, a summon its
/// bounty; 0 for heroes and anything else (a hero kill's gold depends on streaks and assists).
pub(crate) fn unit_gold_bounty(state:&MobaMatch,creeps:&specs::ReadStorage<'_,Creep>,
    summoned:Option<&specs::ReadStorage<'_,SummonedUnit>>,entity:Entity)->u32 {
    if state.units.get(&entity_key(entity)).is_some_and(|unit|unit.role==LaneRole::Creep) {
        return match state.config.game_rules {
            Some(rules)=>creeps.get(entity).and_then(|creep|rules.lane_minion(&creep.name)).map_or(0,|row|row.gold),
            None=>state.config.lane_creep_gold,
        };
    }
    if let Some(body)=state.jungle_camps.iter().find_map(|camp|camp.body(entity)) {return body.definition.gold;}
    summoned.and_then(|rows|rows.get(entity)).map_or(0,|summon|summon.bounty.0)
}

fn faction(side: u8, team: u32) -> Faction {
    Faction::new(
        if side == 0 {
            FactionType::Player
        } else {
            FactionType::Enemy
        },
        team as i32,
    )
}

fn position(config: &SingleLaneConfig, team: usize, offset: Fixed64) -> Vec2 {
    if let Some(map) = config.map_id.as_deref().and_then(omoba_template_ids::moba_map_by_name) {
        // Out from the team's own start of mid (its own route on a per-team map, E187 §5.1).
        let route = map.lane_route(map.lane_index("mid").unwrap_or(0), team).expect("validated lane");
        let point = |(x,y)| Vec2::new(Fixed64::from_i32(x),Fixed64::from_i32(y));
        let origin = point(route[0]);
        let direction = point(route[1])-origin;
        return origin + direction*(offset.min(direction.length())/direction.length());
    }
    Vec2::new(
        if team == 0 {
            offset
        } else {
            config.lane_length - offset
        },
        Fixed64::ZERO,
    )
}

/// An authored map point in world units.
fn map_point((x, y): (i32, i32)) -> Vec2 { Vec2::new(Fixed64::from_i32(x), Fixed64::from_i32(y)) }

fn finalize_new_life_item_stats(world: &mut World, entity: Entity) {
    use crate::runtime::native::item::{apply_item_stats, ItemStatAggregate, ItemStatApplication};
    let inventory = world.read_storage::<Inventory>().get(entity).cloned().unwrap_or_default();
    let totals = ItemStatAggregate::from_inventory(&inventory, &world.read_resource::<crate::runtime::ItemRegistry>());
    let applied = world.read_storage::<ItemEffects>().get(entity).copied().unwrap_or_default();
    let mut properties = world.write_storage::<CProperty>();
    let mut attacks = world.write_storage::<TAttack>();
    let next = apply_item_stats(
        totals,
        &applied,
        properties.get_mut(entity),
        attacks.get_mut(entity),
        ItemStatApplication::NewLife,
    );
    drop(properties);
    drop(attacks);
    // The passive BuffStore entry follows on the next settle_item_passives (E162).
    if let Some(effects) = world.write_storage::<ItemEffects>().get_mut(entity) {
        *effects = next;
    }
}

/// A lane structure's body: its health and the Dota 2 reference armor for its kind (E154).
fn structure_property(role: LaneRole, hp: Fixed64, stats: omoba_template_ids::MobaStructureStatsConst) -> CProperty {
    let armor = match role {
        LaneRole::Tower => stats.tower_armor,
        LaneRole::NexusTower => stats.nexus_tower_armor,
        LaneRole::Inhibitor => stats.inhibitor_armor,
        LaneRole::Base => stats.base_armor,
        _ => 0,
    };
    CProperty { def_physic: Fixed64::from_i32(armor), ..property(hp, Fixed64::ZERO) }
}

fn property(hp: Fixed64, speed: Fixed64) -> CProperty {
    CProperty {
        hp,
        mhp: hp,
        msd: speed,
        def_physic: Fixed64::ZERO,
        def_magic: Fixed64::ZERO,
    }
}

/// Transport-free authoritative bootstrap, shared by the CLI and tests. Script
/// handlers come from the caller's generated manifest (real DLL in the CLI).
pub fn create_single_lane_world(
    config: SingleLaneConfig,
    scripts: crate::runtime::ScriptRegistry,
) -> Result<World, Error> {
    validate_single_lane_scripts(&config, &scripts)?;
    let pool = crate::runtime::StateInitializer::create_thread_pool();
    let mut world = crate::runtime::StateInitializer::setup_campaign_ecs_world(&pool);
    crate::runtime::populate_tower_template_registry(&mut world, &scripts);
    crate::runtime::populate_tower_upgrade_registry(&mut world);
    crate::runtime::populate_ability_registry(&mut world, &scripts);
    world.insert(scripts);
    setup_single_lane_match(&mut world, config)?;
    Ok(world)
}

/// Shared fail-closed manifest validation for server and transport-free callers.
pub fn validate_single_lane_scripts(
    config: &SingleLaneConfig,
    scripts: &crate::runtime::ScriptRegistry,
) -> Result<(), Error> {
    for id in config.heroes.iter().chain(config.additional_players.iter().map(|p| &p.hero)) {
        let hero_id = omoba_template_ids::hero_by_name(id)
            .ok_or_else(|| err_msg(format!("unknown single-lane hero: {id}")))?;
        // An empty slot ("", F without D) holds no ability and has no script.
        for ability in omoba_template_ids::active_hero_abilities(hero_id)
            .iter()
            .filter(|ability| !omoba_content_model::is_empty_ability_slot(ability.as_str()))
        {
            if scripts.get_ability(ability.as_str()).is_none() {
                return Err(err_msg(format!(
                    "script registry missing ability {}",
                    ability.as_str()
                )));
            }
        }
    }
    Ok(())
}

/// Installs a match into an initialized, empty campaign world. Validation is
/// atomic: bad configuration must not leave partially spawned entities behind.
pub fn setup_single_lane_match(world: &mut World, config: SingleLaneConfig) -> Result<(), Error> {
    if config.tower_plating_rules.is_some_and(|r|!r.is_valid()) {return Err(err_msg("invalid tower plating rules"));}
    if let Some(showcase) = &config.showcase {
        let roster: BTreeSet<u32> = config.players.iter().copied()
            .chain(config.additional_players.iter().map(|player| player.player_id)).collect();
        if !showcase.is_valid(&roster) {return Err(err_msg("invalid showcase stage"));}
        let hero_of = |player: u32| config.players.iter().position(|id| *id == player).map(|side| config.heroes[side].clone())
            .or_else(|| config.additional_players.iter().find(|seat| seat.player_id == player).map(|seat| seat.hero.clone()));
        if !showcase.casts_fit(hero_of) {return Err(err_msg("a showcase cast is not in its seat's kit at the stage's level"));}
    }
    if !config.tower_focus_rules.is_valid() {return Err(err_msg("invalid tower focus rules"));}
    if !config.death_streak_rules.is_valid() {return Err(err_msg("invalid death streak rules"));}
    if !config.kill_bounty_rules.is_valid() {return Err(err_msg("invalid kill bounty rules"));}
    if !config.building_reward_rules.is_valid() {return Err(err_msg("invalid building reward rules"));}
    if !config.minion_growth_rules.is_valid() {return Err(err_msg("invalid minion growth rules"));}
    if config.authored_minion_waves && config.map_id.as_deref()
        .and_then(omoba_template_ids::moba_map_by_name).is_none_or(|map|map.minion_wave.is_empty()) {
        return Err(err_msg("authored minion waves require a compiled map composition"));
    }
    use specs::Join;
    if world.try_fetch::<MobaMatch>().is_some()
        || (&world.entities(), &world.read_storage::<Unit>())
            .join()
            .next()
            .is_some()
    {
        return Err(err_msg("single-lane match requires an empty world"));
    }
    if config.players[0] == config.players[1]
        || config.players.contains(&0)
        || config.teams[0] == config.teams[1]
        || config
            .teams
            .iter()
            .any(|team| !crate::runtime::SUPPORTED_REPLICA_TEAMS.contains(team))
        || config.warmup < Fixed64::ZERO
        || config.respawn_delay <= Fixed64::ZERO
        || config.wave_interval <= Fixed64::ZERO
        || config.first_wave_delay < Fixed64::ZERO
        || !(1..=16).contains(&config.creeps_per_wave)
        || config.lane_length < Fixed64::from_i32(2000)
        || config.lane_length > Fixed64::from_i32(1_000_000)
        || config.tower_hp <= Fixed64::ZERO
        || config.base_hp <= Fixed64::ZERO
        || config.passive_gold_per_second > 10_000
        || !config.objective_comeback_rules.is_valid()
        || config.first_kill_bonus_gold > 1_000_000
        || config.hero_kill_gold > 1_000_000
        || config.hero_assist_gold > 1_000_000
        || config.hero_kill_xp > 1_000_000
        || config.hero_assist_xp > 1_000_000
        || config.lane_creep_xp > 1_000_000
        || config.lane_creep_gold > 1_000_000
        || !(1..=10_000).contains(&config.lane_xp_radius)
        || !(100..=10_000).contains(&config.hero_xp_scale_permille)
        || !(1..=60).contains(&config.assist_window_seconds)
    {
        return Err(err_msg("invalid single-lane match configuration"));
    }
    let routes = match config.map_id.as_deref() {
        None => vec![[
            vec![position(&config,0,Fixed64::ZERO),position(&config,1,Fixed64::ZERO)],
            vec![position(&config,1,Fixed64::ZERO),position(&config,0,Fixed64::ZERO)],
        ]],
        Some(id) => {
            let map = omoba_template_ids::moba_map_by_name(id)
                .ok_or_else(|| err_msg(format!("unknown compiled MOBA map: {id}")))?;
            if config.lane_length != Fixed64::from_i32(map.lane_length) {
                return Err(err_msg("MOBA map base distance differs from match lane_length"));
            }
            // Each side walks its own route: the shared lane reversed for side 1, or the side's own
            // directed lane on a per-team map (E187 §5.1).
            (0..map.lane_count()).map(|lane| [0,1].map(|side| map.lane_route(lane,side).expect("validated lane")
                .into_iter().map(|(x,y)| Vec2::new(Fixed64::from_i32(x),Fixed64::from_i32(y))).collect())).collect()
        }
    };
    let mut roster: Vec<_> = (0..2).map(|side| (config.players[side], side, config.heroes[side].clone())).collect();
    let mut counts = [1_usize; 2];
    for player in &config.additional_players {
        let side = config.teams.iter().position(|team| *team == player.team_id)
            .ok_or_else(|| err_msg("additional single-lane player has unknown team"))?;
        if player.player_id == 0 || roster.iter().any(|(id, _, _)| *id == player.player_id) || counts[side] >= 5 {
            return Err(err_msg("invalid additional single-lane player roster"));
        }
        counts[side] += 1;
        roster.push((player.player_id, side, player.hero.clone()));
    }
    let (summoner_catalog, summoner_loadouts) = super::summoner_world::validated_loadouts(
        roster.iter().map(|(id, _, _)| *id), &config.summoner_loadouts,
    ).map_err(|error| err_msg(format!("invalid summoner loadout: {error:?}")))?;
    let mut definitions = Vec::new();
    #[cfg(feature = "runtime-lua-content")]
    omoba_template_ids::runtime_content::validate_compiled_moba_catalog().map_err(err_msg)?;
    for (_, _, id) in &roster {
        let hero_id = omoba_template_ids::hero_by_name(id)
            .ok_or_else(|| err_msg(format!("unknown single-lane hero: {id}")))?;
        if omoba_template_ids::active_hero_stats(hero_id).is_none() {
            return Err(err_msg(format!("missing single-lane hero stats: {id}")));
        }
        let mut hero = Hero::from_campaign_data(&crate::runtime::scene::import_campaign::HeroJD {
            id: id.clone(),
            abilities: Vec::new(),
        });
        let loadout = omoba_template_ids::active_hero_stats(hero_id).unwrap().moba_loadout;
        apply_moba_birth_loadout(&mut hero, loadout)?;
        hero.experience_to_next = Hero::moba_experience_to_next(hero.level, config.game_rules.as_ref());
        if config.mana_enabled {
            let mut future = hero.clone();
            for level in 1..=25 {
                future.level = level;
                future.moba_mana_capacity().map_err(|error|
                    err_msg(format!("invalid MOBA mana capacity: {id} level {level}: {error:?}")))?;
            }
        }
        definitions.push(hero);
    }
    let needs_directional_plan = world.try_fetch::<crate::runtime::input_scheme::DirectionalStepPlan>().is_none();
    if needs_directional_plan {
        world.insert(crate::runtime::input_scheme::DirectionalStepPlan::default());
    }
    let heroes = roster.iter().enumerate().map(|(index, (player_id, side, _))| MobaHeroSlot {
        player_id: *player_id,
        combat_preferences: crate::runtime::combat_controls::OwnerCombatPreferences::legacy(*player_id).expect("validated MOBA roster owner"),
        input_scheme: crate::runtime::input_scheme::OwnerInputScheme::default(),
        side: *side,
        entity: None,
        deaths: 0,
        kills: 0,
        kill_streak: 0,
        unanswered_deaths: 0,
        assists: 0,
        multi_kill: (0, Fixed64::ZERO),
        lethal_pending: false,
        recall: None,
        respawns: 0,
        respawn_at: None,
        hero: definitions[index].clone(),
        inventory: Inventory::default(),
        gold: Gold(config.game_rules.map_or(0, |rules| rules.gold_starting.min(i32::MAX as u32) as i32)),
        summoners: summoner_loadouts.get(player_id).cloned().unwrap_or_default(),
        trinket: super::ward_world::WardRosterState::unavailable(),
        hero_vars: Vec::new(),
        hero_statuses: Vec::new(),
        retired_body: None,
        retired_inactive: Vec::new(),
        courier: None,
        courier_spawn: None,
    }).collect();
    let mut state = MobaMatch {
        base_structures: Vec::new(),
        barracks_fall: Default::default(),
        home_speed_refresh: None,
        config,
        phase: MobaMatchPhase::Warmup,
        elapsed: Fixed64::ZERO,
        input_step: None,
        input_reset_sources: BTreeSet::new(),
        input_attack_reset_sources: BTreeSet::new(),
        earned_gold: [0;2],
        comeback: objective_comeback::ComebackState::default(),
        income_remainder_raw: 0,
        pending_income_delta_raw: 0,
        waves: 0,
        heroes,
        towers: [None; 2],
        lane_towers: vec![[None;2]; routes.len()],
        lane_tower_layers: vec![Vec::new(); routes.len()],
        lane_tower_partners: Vec::new(),
        routes,
        bases: [None; 2],
        jungle_camps: Vec::new(),
        assist_ledger: super::moba_assist::AssistLedger::default(),
        first_tower:first_tower::FirstTowerState::default(),
        first_kill:first_kill::FirstKillState::default(),
        kill_log:kill_log::KillLog::default(),
        surrender:surrender::SurrenderState::default(),
        objective_notices:objective_notice::ObjectiveNotices::default(),
        objective_buffs:BTreeMap::new(),
        tower_plates:BTreeMap::new(),
        minion_aura_targets:BTreeMap::new(),
        personal_buffs:BTreeMap::new(),
        champion_aggression: BTreeMap::new(),
        brush_attack_reveals: BTreeMap::new(),
        next_wave_at: Fixed64::ZERO,
        units: BTreeMap::new(),
        summoner_catalog,
        ward_policies: BTreeMap::new(),
        invulnerable_summons: std::collections::BTreeSet::new(),
        trees: Default::default(),
        pickups: Default::default(),
    };
    world.insert(state.config.map_id.as_deref().and_then(omoba_template_ids::moba_map_by_name)
        .map(crate::runtime::brush_vision::BrushVisionRegions::from_map).unwrap_or_default());
    world.insert(state.config.map_id.as_deref().and_then(omoba_template_ids::moba_map_by_name)
        .map(crate::runtime::comp::vision_occluder::HighGround::from_map).unwrap_or_default());
    // Pickup requests queue on the authority only (E243).
    world.insert(super::pickup::PendingPickups::default());
    if let Some(map) = state.config.map_id.as_deref().and_then(omoba_template_ids::moba_map_by_name) {
        *world.write_resource::<BlockedRegions>() =
            crate::runtime::moba_map_layout::compiled_blocked_regions(map);
        // A compiled map owns its geometry. Do not merge unrelated campaign
        // occluders; legacy campaign worlds keep their descriptor resource.
        *world.write_resource::<VisionOccluderSet>() =
            crate::runtime::moba_map_layout::compiled_vision_occluders(map);
        // Tree cut requests queue only where trees exist (E242).
        if !map.trees().trees.is_empty() { world.insert(super::tree_cut::PendingTreeCuts::default()); }
    }
    world.write_resource::<crate::runtime::TeamVisibilityRuntime>().fog_geometry =
        state.config.map_id.as_deref().and_then(omoba_template_ids::moba_map_by_name)
            .map(crate::runtime::fog_grid::FogGridGeometry::from_map)
            .transpose().map_err(err_msg)?;
    let tower_offsets = state.config.map_id.as_deref().and_then(omoba_template_ids::moba_map_by_name)
        .map_or_else(|| vec![700], |map| map.tower_layers.to_vec());
    for lane in &mut state.lane_tower_layers { *lane = vec![[None; 2]; tower_offsets.len()]; }
    let mut registry = crate::runtime::ItemRegistry::generated_moba();
    if let Some(rules) = state.config.game_rules { registry.sell_refund_percent = rules.gold_sell_refund_percent; }
    world.insert(registry);
    if let Some(level) = state.config.showcase.as_ref().map(|showcase| showcase.start_level) {
        for slot in &mut state.heroes {
            // The normal MOBA progression: exact XP to each next level, a skill point per level.
            while slot.hero.level < level {
                let missing = (slot.hero.experience_to_next - slot.hero.experience).max(1) as u32;
                slot.hero.add_moba_experience(missing, state.config.game_rules.as_ref());
            }
        }
    }
    if state.config.showcase.as_ref().is_some_and(|showcase| showcase.night) {
        super::rules::world::start_temporary_night(world, Fixed64::from_i32(ShowcaseConfig::NIGHT_SECONDS));
    }
    if let Some(withheld) = state.config.showcase.as_ref().map(|showcase| showcase.withheld_abilities.clone()) {
        for slot in state.heroes.iter_mut().filter(|slot| slot.player_id == ShowcaseConfig::DEMONSTRATOR) {
            for id in slot.hero.abilities.clone().into_iter().filter(|id| withheld.contains(id)) {
                slot.hero.ability_levels.insert(id.clone(), 0);
                slot.hero.skill_points += 1;
                slot.hero.withheld_abilities.push(id);
            }
        }
    }
    let map = state.config.map_id.as_deref().and_then(omoba_template_ids::moba_map_by_name);
    // Explicit towers (E187 §5.2): tier t is layer t-1 of its lane; the first tower of a team's
    // tier takes the layer slot and the second its partner slot.
    let explicit_towers = map.map_or(&[][..], |map| map.towers);
    if !explicit_towers.is_empty() {
        let map = map.expect("explicit towers come from a map");
        for (lane, layers) in state.lane_tower_layers.iter_mut().enumerate() {
            let id = map.lane_id(lane).expect("validated lane");
            let tiers = explicit_towers.iter().filter(|tower| tower.lane == id).map(|tower| usize::from(tower.tier)).max().unwrap_or(0);
            *layers = vec![[None; 2]; tiers];
        }
        state.lane_tower_partners = state.lane_tower_layers.clone();
    }
    for team in 0..2 {
        state.spawn_hero(world, team);
        if explicit_towers.is_empty() {
            for lane in 0..state.routes.len() {
                for (layer, offset) in tower_offsets.iter().enumerate() {
                    let tower = state.spawn_structure(world, team, LaneRole::Tower, lane, Fixed64::from_i32(*offset));
                    state.lane_tower_layers[lane][layer][team] = Some(tower);
                }
            }
        } else {
            let map = map.expect("explicit towers come from a map");
            for tower in explicit_towers.iter().filter(|tower| usize::from(tower.team) == team) {
                let lane = map.lane_index(tower.lane).expect("validated tower lane");
                let layer = usize::from(tower.tier) - 1;
                let entity = state.spawn_structure_at(world, team, LaneRole::Tower, lane, map_point(tower.position));
                let slot = if state.lane_tower_layers[lane][layer][team].is_none() { &mut state.lane_tower_layers }
                    else { &mut state.lane_tower_partners };
                slot[lane][layer][team] = Some(entity);
            }
        }
        for lane in 0..state.routes.len() { state.refresh_lane_towers(lane, team); }
        // The main base: its authored point (E187, dota_*_fort), else the start of the first lane.
        let base = match map.and_then(|map| omoba_template_ids::moba_team_point(map.bases, team)) {
            Some(point) => state.spawn_structure_at(world, team, LaneRole::Base, 0, map_point(point)),
            None => state.spawn_structure(world, team, LaneRole::Base, 0, Fixed64::ZERO),
        };
        state.bases[team] = Some(base);
    }
    for index in 2..state.heroes.len() { state.spawn_hero(world, index); }
    if let Some(showcase) = state.config.showcase.clone() {
        let mut positions = world.write_storage::<Pos>();
        for slot in &state.heroes {
            if let (Some(entity), Some([x, y])) = (slot.entity, showcase.placements.get(&slot.player_id)) {
                if let Some(pos) = positions.get_mut(entity) {
                    pos.0 = Vec2::new(Fixed64::from_i32(*x), Fixed64::from_i32(*y));
                }
            }
        }
    }
    if let Some(showcase) = state.config.showcase.clone() {
        grant_showcase_items(world, &state, &showcase)?;
    }
    state.setup_base_structures(world);
    jungle::setup(world, &mut state);
    super::ward_world::apply_configured_trinket_loadouts(&mut state)
        .map_err(|error| err_msg(format!("invalid trinket loadout: {error:?}")))?;
    // Last, so every other setup entity keeps its id (E630).
    let corpses = spawn_showcase_props(world, &state);
    world.insert(ShowcaseCorpses(corpses));
    world.insert(ShowcaseCastSchedule(state.config.showcase.iter().flat_map(|showcase| showcase.casts.iter().enumerate())
        .filter(|(_, cast)| cast.when_near.is_none())
        .map(|(index, cast)| (index, Fixed64::from_i32(cast.first_seconds as i32))).collect()));
    world.insert(ShowcasePatrolLegs::default());
    #[cfg(feature = "kcp")]
    world.insert(bots::BotDirector::default());
    if let Some(showcase) = state.config.showcase.clone() {
        use crate::runtime::combat_controls::{AttackAcquisition, CombatPreferenceUpdate, OwnerCombatPreferences};
        for slot in state.heroes.iter_mut().filter(|slot| showcase.holds_fire(slot.player_id)) {
            slot.combat_preferences = OwnerCombatPreferences::try_from_raw(CombatPreferenceUpdate { owner_id: slot.player_id,
                acquisition_raw: AttackAcquisition::Hero.raw(), idle_auto_attack: false, champion_only_direct: false })
                .expect("validated MOBA roster owner");
        }
    }
    refresh_showcase_corpses(world, true);
    *world.write_resource::<GameMode>() = GameMode::Moba;
    world.write_resource::<MasterSeed>().0 = state.config.seed;
    world.write_resource::<CurrentCreepWave>().is_running = false;
    world.insert(state);
    world.insert(combat_stats::CombatStats::default());
    world.insert(roster_info::RosterInfo::default());
    world.insert(fight_info::FightInfo::default());
    world.insert(crate::runtime::shop_undo_wire::LockstepHashContract {
        version: crate::transport::SELECTIVE_LOCKSTEP_PROTOCOL_VERSION,
    });
    Ok(())
}

/// The showcase's starting items, placed through the shop's own purchase rules with a scratch
/// balance (the hero's gold is untouched); an unknown item or a full inventory refuses the stage.
fn grant_showcase_items(world: &mut World, state: &MobaMatch, showcase: &ShowcaseConfig) -> Result<(), Error> {
    use super::comp::ItemEffects;
    let registry = world.read_resource::<crate::runtime::ItemRegistry>();
    let mut inventories = world.write_storage::<Inventory>();
    let mut effects = world.write_storage::<ItemEffects>();
    for (player_id, items) in &showcase.start_items {
        let entity = state.heroes.iter().find(|slot| slot.player_id == *player_id).and_then(|slot| slot.entity)
            .ok_or_else(|| err_msg(format!("showcase items for player {player_id} without a hero")))?;
        let inventory = inventories.get_mut(entity).ok_or_else(|| err_msg("showcase hero without an inventory"))?;
        for item in items {
            let mut scratch = Gold(i32::MAX);
            super::shop::buy_item(&registry, inventory, &mut scratch, item)
                .map_err(|error| err_msg(format!("showcase item {item} for player {player_id}: {error:?}")))?;
        }
        if let Some(effect) = effects.get_mut(entity) { effect.dirty = true; }
    }
    Ok(())
}

/// The showcase's props (E630), placed once; returns the bodies for [`ShowcaseCorpses`]. A unit
/// prop is a creep body outside the lane rules (never tracked: no route, target or attack) that
/// does not move or deal damage; a body prop is a removed entity whose removal record
/// [`refresh_showcase_corpses`] keeps fresh.
fn spawn_showcase_props(world: &mut World, state: &MobaMatch) -> Vec<(Entity, Vec2, i32)> {
    let Some(showcase) = state.config.showcase.as_ref() else { return Vec::new() };
    // A content creep the renderer already draws: the map's first minion, else the single lane's.
    let creep_id = state.config.map_id.as_deref().and_then(omoba_template_ids::moba_map_by_name)
        .and_then(|map| map.minion_wave.first()).map_or("single_lane_creep", |minion| minion.id);
    let mut corpses = Vec::new();
    for prop in &showcase.props {
        // Validated: the team is a seat's (ShowcaseConfig::is_valid).
        let Some(side) = state.heroes.iter().find(|slot| slot.player_id == prop.team_of).map(|slot| slot.side) else { continue };
        let team = state.config.teams[side];
        let at = Vec2::new(Fixed64::from_i32(prop.at[0]), Fixed64::from_i32(prop.at[1]));
        match prop.kind {
            ShowcasePropKind::Unit => {
                let hp = prop.hp.unwrap_or(20_000);
                let mut unit = Unit::new(creep_id.into(), "Stage prop".into(), UnitType::Creep);
                unit.max_hp = hp;
                unit.current_hp = hp;
                unit.base_damage = 0;
                unit.attack_range = Fixed64::ZERO;
                unit.move_speed = Fixed64::ZERO;
                let builder = world.create_entity()
                    .with(unit)
                    .with(Creep {
                        name: creep_id.into(),
                        label: None,
                        // No legacy TD path and no lane: nothing walks it.
                        path: "__showcase_prop__".into(),
                        pidx: 0,
                        path_remaining_distance: Fixed64::ZERO,
                        block_tower: None,
                        status: CreepStatus::Stop,
                        td_layer: None,
                    })
                    .with(faction(side as u8, team))
                    // Public: an enemy prop (c06_old 殺人越貨's creep) is on the demonstrator's view too.
                    .with(ReplicationScope { kind: ReplicationScopeKind::Public, owner_team: None })
                    .with(Pos(at))
                    .with(Facing(omoba_sim::Angle::ZERO))
                    .with(property(Fixed64::from_i32(hp), Fixed64::ZERO));
                if prop.building { builder.with(IsBuilding).build(); } else { builder.build(); }
            }
            ShowcasePropKind::Corpse => {
                let body = world.create_entity().build();
                world.delete_entity(body).expect("a fresh entity is alive");
                corpses.push((body, at, team as i32));
            }
        }
    }
    corpses
}

/// Rewrites the stage bodies' removal records (E630) at setup (`now`) and every
/// [`ShowcaseCorpses::REFRESH_TICKS`]: a dead selector (`include_dead`) only finds a body removed
/// within its look-back, so the stage's bodies stay for the whole match.
/// The match is out of the world here: `begin_moba_match_tick` holds it.
fn run_showcase_casts(world: &mut World, state: &MobaMatch) {
    let Some(casts) = state.config.showcase.as_ref().map(|showcase| &showcase.casts).filter(|casts| !casts.is_empty()) else { return };
    let hero_of = |player: u32| state.heroes.iter().find(|slot| slot.player_id == player).and_then(|slot| slot.entity);
    let positions = world.read_storage::<Pos>();
    let properties = world.read_storage::<CProperty>();
    let mut heroes = world.write_storage::<Hero>();
    let mut schedule = world.write_resource::<ShowcaseCastSchedule>();
    let mut ended = Vec::new();
    for (index, cast) in casts.iter().enumerate() {
        if let Some(entity) = hero_of(cast.player) {
            if let Some(hero) = heroes.get_mut(entity) {
                hero.ability_cooldown_totals.remove(&cast.ability);
                if hero.ability_cooldowns.remove(&cast.ability).is_some() { ended.push((entity, cast.ability.clone())); }
            }
        }
        let Some([x, y, radius]) = cast.when_near else { continue };
        let (ShowcaseCastTarget::Player { player } | ShowcaseCastTarget::PlayerPoint { player }) = cast.target else { continue };
        let center = Vec2::new(Fixed64::from_i32(x), Fixed64::from_i32(y));
        let radius = Fixed64::from_i32(radius);
        let inside = hero_of(player).is_some_and(|entity| properties.get(entity).is_some_and(|p| p.hp > Fixed64::ZERO)
            && positions.get(entity).is_some_and(|pos| (pos.0 - center).length_squared() <= radius * radius));
        if !inside { schedule.0.remove(&index); }
        else { schedule.0.entry(index).or_insert(state.elapsed); }
    }
    drop((positions, properties, heroes, schedule));
    // A replica holds the cooldown the cast committed and never runs this: commit its end too.
    if !ended.is_empty() {
        if !world.has_value::<super::game_processor::ScriptedCooldowns>() { world.insert(super::game_processor::ScriptedCooldowns::default()); }
        world.write_resource::<super::game_processor::ScriptedCooldowns>().0.extend(ended);
    }
}

/// A recorded demonstration's segment change: `hero` and the stage's held seats lose every timed
/// status (whoever applied it, delayed and scheduled effects among them) and their running casts,
/// channels and ground zones. What a passive or an item gives stays: a learned passive's marker
/// (`__passive`) and every permanent row. Ranks and cooldowns stay too. False off a showcase stage,
/// on a team replica among them (settled once here; icons follow the authority's snapshot).
pub fn showcase_reset_hero(world: &mut World, hero: Entity) -> bool {
    let units: Vec<Entity> = {
        let Some(state) = world.try_fetch::<MobaMatch>() else { return false };
        let Some(showcase) = state.config.showcase.as_ref() else { return false };
        state.heroes.iter().filter(|slot| slot.entity == Some(hero) || showcase.hold_players.contains(&slot.player_id))
            .filter_map(|slot| slot.entity).collect()
    };
    for unit in units {
        super::cast_windup::cancel(world, unit);
        super::cast_approach::clear(world, unit);
        let mut buffs = world.write_resource::<crate::runtime::BuffStore>();
        buffs.cancel_damage_zones(unit);
        buffs.cancel_independent_zones(unit);
        // A passive's periodic check is a timed scheduled row whose "started" marker is permanent, and
        // learning again never restarts it: keep those rows, or the check stops for good (片倉's night
        // shadow stayed on in daylight and the death's strikers never saw him).
        let periodic: Vec<String> = buffs.iter_for(unit)
            .filter_map(|(id, _)| id.strip_prefix(super::unit_var::PREFIX)?.strip_suffix(":periodic")
                .and_then(|key| key.rsplit(':').next()).map(|ability| format!("{}{ability}:", super::scheduled_effect::PREFIX)))
            .collect();
        let mut timed: Vec<String> = buffs.iter_for(unit)
            .filter(|(_, entry)| entry.remaining != crate::runtime::ability_runtime::buff_store::PERMANENT_BUFF_DURATION
                && entry.payload.get("__passive") != Some(&serde_json::Value::Bool(true)))
            .filter(|(id, _)| !periodic.iter().any(|prefix| id.starts_with(prefix.as_str())))
            .map(|(id, _)| id.to_owned()).collect();
        timed.sort();
        for id in timed { buffs.remove(unit, &id); }
    }
    true
}

fn run_showcase_refills(world: &mut World, state: &MobaMatch) {
    let Some(showcase) = state.config.showcase.as_ref().filter(|showcase| !showcase.refill_players.is_empty()) else { return };
    if state.phase != MobaMatchPhase::Playing || world.read_resource::<GamePause>().is_paused { return; }
    let positions = world.read_storage::<Pos>();
    let mut properties = world.write_storage::<CProperty>();
    let reach = Fixed64::from_i32(ShowcaseConfig::STRIKE_REACH);
    for slot in state.heroes.iter().filter(|slot| showcase.refill_players.contains(&slot.player_id) && !slot.lethal_pending) {
        let Some(entity) = slot.entity else { continue };
        let Some(own) = positions.get(entity) else { continue };
        if !properties.get(entity).is_some_and(|p| p.hp > Fixed64::ZERO && p.hp < p.mhp) { continue; }
        // An assault seat (a recording's damage-taken condition) keeps hitting the hero but is not the death show:
        // the hero is refilled through it.
        let struck = state.heroes.iter().filter(|striker| striker.side != slot.side && showcase.strike_players.contains(&striker.player_id)
                && !showcase.assault_players.contains_key(&striker.player_id))
            .filter_map(|striker| striker.entity.map(|entity| (striker.player_id, entity)))
            .filter(|(_, striker)| properties.get(*striker).is_some_and(|p| p.hp > Fixed64::ZERO))
            .any(|(player, striker)| positions.get(striker).is_some_and(|pos|
                (showcase.strike_center(player, pos.0) - own.0).length_squared() <= reach * reach));
        if struck { continue; }
        if let Some(property) = properties.get_mut(entity) { property.hp = property.mhp; }
    }
}

/// Keeps each `low_hp_players` seat at or below its share of life while alive (a recording's low-life target).
fn run_showcase_low_hp(world: &mut World, state: &MobaMatch) {
    let Some(showcase) = state.config.showcase.as_ref().filter(|showcase| !showcase.low_hp_players.is_empty()) else { return };
    if state.phase != MobaMatchPhase::Playing { return; }
    let mut properties = world.write_storage::<CProperty>();
    for slot in state.heroes.iter().filter(|slot| !slot.lethal_pending) {
        let (Some(entity), Some(permille)) = (slot.entity, showcase.low_hp_players.get(&slot.player_id)) else { continue };
        let Some(property) = properties.get_mut(entity) else { continue };
        let cap = property.mhp * Fixed64::from_i32(*permille as i32) / Fixed64::from_i32(1000);
        if property.hp > cap { property.hp = cap.max(Fixed64::ONE); }
    }
}

fn refresh_showcase_corpses(world: &mut World, now: bool) {
    use super::scripting::parallel_world_adapter::RetiredPositions;
    let Some(corpses) = world.try_fetch::<ShowcaseCorpses>().filter(|corpses| !corpses.0.is_empty()).map(|corpses| corpses.0.clone()) else { return };
    let tick = world.read_resource::<Tick>().0;
    if !now && tick % ShowcaseCorpses::REFRESH_TICKS != 0 { return; }
    if world.try_fetch::<RetiredPositions>().is_none() { world.insert(RetiredPositions::default()); }
    let mut rows = world.write_resource::<RetiredPositions>();
    for (entity, at, team) in corpses { rows.record_unit(entity, at, tick, team); }
}

/// Validate the entire Lua birth loadout before mutating a hero. Only match
/// setup calls this; respawn restores persistent ranks and never relearns.
pub fn apply_moba_birth_loadout(hero: &mut Hero, loadout: omoba_template_ids::MobaLoadoutConst) -> Result<(), Error> {
    if hero.abilities.len() > HERO_ABILITY_SLOTS { return Err(err_msg(format!("MOBA loadout exceeds {HERO_ABILITY_SLOTS} slots"))); }
    for (slot, ability) in hero.abilities.iter().enumerate() {
        let rank = loadout.ranks[slot];
        // An empty slot ("", F without D) holds no ability and is never learned.
        if ability.is_empty() {
            if rank != 0 { return Err(err_msg(format!("MOBA loadout assigns rank to the empty slot {slot}"))); }
            continue;
        }
        let definition = omoba_template_ids::ability_by_name(ability)
            .and_then(omoba_template_ids::active_ability_const)
            .ok_or_else(|| err_msg(format!("missing initial ability progression: {ability}")))?;
        if rank > definition.max_level {
            return Err(err_msg(format!("initial MOBA rank exceeds max_level: {ability}")));
        }
        if rank > 0 {
            let required = definition.levels.get(usize::from(rank - 1))
                .ok_or_else(|| err_msg("missing initial MOBA rank requirement"))?.required_hero_level;
            if hero.level < i32::from(required) {
                return Err(err_msg(format!("prelearned single-lane ability '{ability}' requires hero level {required}")));
            }
        }
    }
    // Default rank one is a compatibility sentinel for absent legacy slots.
    if loadout.ranks[hero.abilities.len()..].iter().any(|rank| *rank > 1) {
        return Err(err_msg("MOBA loadout assigns rank to an empty slot"));
    }
    for (slot, ability) in hero.abilities.iter().enumerate().filter(|(_, ability)| !ability.is_empty()) {
        hero.ability_levels.insert(ability.clone(), i32::from(loadout.ranks[slot]));
    }
    hero.skill_points = i32::from(loadout.skill_points);
    Ok(())
}

impl MobaMatch {
    fn track(&mut self, entity: Entity, team: usize, role: LaneRole) {
        self.units.insert(
            entity_key(entity),
            LaneUnit {
                entity,
                team: team as u8,
                role,
                attack_remaining: Fixed64::ZERO,
                attack_duration: Fixed64::ONE,
                base_attack_interval: Fixed64::ONE,
                lane: 0,
                next_waypoint: 1,
                last_hit_retired: false,
                target: None,
                target_protected: false,
                tower_focus: Default::default(),
                attack_sequence: 0,
            },
        );
    }

    fn spawn_hero(&mut self, world: &mut World, index: usize) {
        let slot = &self.heroes[index];
        let mut hero = slot.hero.clone();
        // A new body: the attributes add their max HP to it again (attributes.rs).
        hero.attribute_hp = Fixed64::ZERO;
        if self.config.mana_enabled {
            // A new life starts full; do not reuse the saved death balance.
            hero.mana_pool = Some(crate::runtime::ability_runtime::ManaPool::full(
                hero.moba_mana_capacity().expect("validated MOBA mana capacity"))
                .expect("validated MOBA mana pool"));
        }
        let team = slot.side;
        let rank = self.heroes[..index].iter().filter(|s| s.side == team).count();
        let mut spawn = position(&self.config, team, Fixed64::from_i32(120 +
            if self.config.map_id.is_some() { rank as i32 * 60 } else { 0 }));
        if self.config.map_id.is_none() { spawn.y += Fixed64::from_i32(rank as i32 * 60); }
        // Authored hero spawns (E187: the original info_player_start points), in turn by rank.
        if let Some(map) = self.config.map_id.as_deref().and_then(omoba_template_ids::moba_map_by_name) {
            let own: Vec<_> = map.hero_spawns.iter().filter(|point| usize::from(point.team) == team).collect();
            if !own.is_empty() { spawn = map_point(own[rank % own.len()].position); }
        }
        let id = omoba_template_ids::hero_by_name(&slot.hero.id).expect("validated hero");
        let stats = omoba_template_ids::active_hero_stats(id).expect("validated stats");
        let level_bonus = slot.hero.level.saturating_sub(1);
        let mut hp =
            Fixed64::from_i32(stats.base_hp) + slot.hero.level_growth.hp_per_level * level_bonus;
        if ShowcaseConfig::holds(&self.config, slot.player_id) {
            let permille = self.config.showcase.as_ref().map_or(1000, |showcase| showcase.hold_hp_permille);
            hp = Fixed64::from_raw(hp.raw() * i64::from(permille) / 1000);
        }
        let attack = Fixed64::from_i32(stats.base_damage)
            + slot.hero.level_growth.damage_per_level * level_bonus;
        let mut unit = Unit::new(slot.hero.id.clone(), slot.hero.name.clone(), UnitType::Hero);
        unit.max_hp = (hp.raw() / 1024) as i32;
        unit.current_hp = unit.max_hp;
        unit.base_damage = (attack.raw() / 1024) as i32;
        unit.base_armor = stats.base_armor;
        unit.attack_range = stats.attack_range;
        unit.move_speed = stats.move_speed;
        unit.abilities = slot.hero.abilities.clone();
        let mut props = property(hp, stats.move_speed);
        props.def_physic = stats.base_armor;
        props.def_magic = super::attributes::hero_base_magic_resistance(self.config.game_rules.as_ref());
        let entity = world
            .create_entity()
            .with(hero)
            .with(unit)
            .with(PlayerOwner::new(slot.player_id))
            .with(faction(team as u8, self.config.teams[team]))
            .with(ReplicationScope {
                kind: ReplicationScopeKind::OwnerTeam,
                owner_team: Some(self.config.teams[team]),
            })
            .with(VisionSource {
                team: self.config.teams[team],
                radius: Fixed64::from_i32(1000),
                detection_level: 0,
            })
            .with(Pos(spawn))
            .with(props)
            .with(TAttack::new(
                attack,
                // Source heroes attack every AttackRate seconds before attack speed.
                stats.base_attack_time.unwrap_or(Fixed64::ONE),
                stats.attack_range,
                Fixed64::from_i32(1200),
            ))
            .with(Facing::from_rad_f32(if team == 0 {
                0.0
            } else {
                std::f32::consts::PI
            }))
            .with(FacingBroadcast::default())
            .with(TurnSpeed(stats.turn_speed))
            .with(CollisionRadius(Fixed64::from_i32(20)))
            .with(CircularVision::new(1000.0, 800.0))
            .with(slot.inventory.clone())
            .with(slot.gold)
            .with(ItemEffects {
                dirty: true,
                ..ItemEffects::default()
            })
            .build();
        finalize_new_life_item_stats(world, entity);
        let player_id = self.heroes[index].player_id;
        // A showcase stage starts every hero on Hold Position, the demonstrator too: while its
        // renderer is still starting it must not auto-attack a stand-in to death before the
        // demonstration (an orders-free crit hero killed the 30x enemy stand-in). Its first
        // command replaces the hold; held bot seats issue none.
        if self.config.showcase.is_some() {
            let _ = world.write_storage::<HeroCommandQueue>().insert(entity,
                HeroCommandQueue { active: Some(HeroCommand::HoldPosition), queued: Vec::new() });
        }
        super::shop::bind_roster_shop_undo(world, player_id, entity);
        let kept = std::mem::take(&mut self.heroes[index].hero_vars);
        super::unit_var::restore(&mut world.write_resource::<crate::runtime::BuffStore>(), entity, &kept);
        let statuses = std::mem::take(&mut self.heroes[index].hero_statuses);
        super::status_scope::restore(&mut world.write_resource::<crate::runtime::BuffStore>(), entity, &statuses, self.elapsed);
        let inactive = std::mem::take(&mut self.heroes[index].retired_inactive);
        // A body after a death: the new life hears its respawn (status_event::Respawns).
        if self.heroes[index].retired_body.take().is_some() { super::status_event::note_respawn(world, entity); }
        super::ability_slots::restore_inactive(&mut world.write_resource::<crate::runtime::BuffStore>(), entity, &inactive);
        self.heroes[index].entity = Some(entity);
        self.heroes[index].lethal_pending = false;
        self.heroes[index].recall = None;
        self.heroes[index].respawn_at = None;
        self.track(entity, team, LaneRole::Hero);
        courier::on_hero_spawn(self, world, index, spawn);
    }

    /// A structure `offset` along `team`'s route of `lane`.
    fn spawn_structure(&mut self, world: &mut World, team: usize, role: LaneRole, lane: usize, offset: Fixed64) -> Entity {
        let route = &self.routes[lane][team];
        let mut cursor = 1;
        let spawn = omoba_sim::navigation::advance_route(route,&mut cursor,route[0],offset);
        self.spawn_structure_at(world, team, role, lane, spawn)
    }

    /// A structure of `lane` at an exact point (an authored position, E187 §5.2-5.3).
    fn spawn_structure_at(&mut self, world: &mut World, team: usize, role: LaneRole, lane: usize, spawn: Vec2) -> Entity {
        let (id, hp) = match role {
            LaneRole::Tower => (
                "single_lane_tower",
                self.config.tower_hp,
            ),
            LaneRole::Base => ("single_lane_base", self.config.base_hp),
            LaneRole::Inhibitor => ("moba_inhibitor", Fixed64::from_i32(self.base_structure_rules().expect("authored structure").inhibitor_hp)),
            LaneRole::NexusTower => ("moba_nexus_tower", Fixed64::from_i32(self.base_structure_rules().expect("authored structure").nexus_tower_hp)),
            _ => unreachable!(),
        };
        let mut unit = Unit::new(id.into(), id.into(), UnitType::Neutral);
        unit.max_hp = (hp.raw() / 1024) as i32;
        unit.current_hp = unit.max_hp;
        // Attack, range, attack interval and armor are map-authored (moba_maps.lua structure_stats).
        let stats = self.structure_stats();
        let (damage, range, interval_ms) = match role {
            LaneRole::Tower => (stats.tower_damage_at(self.elapsed.raw()/1024), stats.tower_attack_range, stats.tower_attack_interval_ms),
            LaneRole::NexusTower => (stats.nexus_tower_damage, stats.nexus_tower_attack_range, stats.nexus_tower_attack_interval_ms),
            _ => (0, 0, 1000),
        };
        unit.base_damage = damage;
        unit.attack_range = Fixed64::from_i32(range);
        unit.move_speed = Fixed64::ZERO;
        // rules::damage reads a non-hero target's armor from its Unit (E193); the body carries the
        // same base armor for disclosure.
        let body = structure_property(role, hp, stats);
        unit.base_armor = body.def_physic;
        // General towers carry the intensify until their side's first inhibitor falls (E187). It is a
        // modifier on the Unit only: the disclosed body keeps the base armor, because a later change
        // of a structure's disclosed armor has no committed fact to reach the team replicas.
        if role == LaneRole::NexusTower && self.nexus_tower_intensified(team) {
            unit.base_damage = unit.base_damage.saturating_add(stats.nexus_tower_intensify_damage);
            unit.base_armor += Fixed64::from_i32(stats.nexus_tower_intensify_armor);
        }
        let mut builder = world
            .create_entity()
            .with(unit)
            .with(faction(team as u8, self.config.teams[team]))
            .with(ReplicationScope {
                kind: ReplicationScopeKind::OwnerTeam,
                owner_team: Some(self.config.teams[team]),
            })
            .with(VisionSource {
                team: self.config.teams[team],
                radius: Fixed64::from_i32(1000),
                detection_level: 0,
            })
            .with(Pos(spawn))
            .with(body)
            .with(IsBuilding)
            .with(CircularVision::new(1000.0, 800.0));
        if role == LaneRole::Base {
            builder = builder.with(IsBase);
        }
        let entity = builder.build();
        self.track(entity, team, role);
        let tracked = self.units.get_mut(&entity_key(entity)).expect("tracked structure");
        tracked.lane = lane;
        tracked.base_attack_interval = Fixed64::from_raw(i64::from(interval_ms) * 1024 / 1000).max(Fixed64::from_raw(1));
        entity
    }

    /// Structure stats of the compiled map; matches without one keep the training values.
    fn structure_stats(&self) -> omoba_template_ids::MobaStructureStatsConst {
        omoba_template_ids::moba_map_structure_stats(self.config.map_id.as_deref().unwrap_or(""))
    }

    /// Attack range of a lane structure, from its kind and the map's structure_stats (both public:
    /// every client sees what a structure is); soldier camps and the base never attack (0).
    /// None for anything that is not one of this match's structures.
    pub(crate) fn structure_threat(&self, entity: Entity) -> Option<Fixed64> {
        let unit = self.units.get(&entity_key(entity)).filter(|unit| unit.entity == entity)?;
        let stats = self.structure_stats();
        Some(Fixed64::from_i32(match unit.role {
            LaneRole::Tower => stats.tower_attack_range,
            LaneRole::NexusTower => stats.nexus_tower_attack_range,
            LaneRole::Inhibitor | LaneRole::Base => 0,
            _ => return None,
        }))
    }

    /// Lane towers gain the map's attack growth on the match clock (E187: the original +4 every 45 s).
    fn grow_tower_damage(&self, world: &mut World) {
        let stats = self.structure_stats();
        if stats.tower_damage_growth == 0 { return; }
        let damage = stats.tower_damage_at(self.elapsed.raw() / 1024);
        let mut units = world.write_storage::<Unit>();
        for tracked in self.units.values().filter(|unit| unit.role == LaneRole::Tower) {
            if let Some(unit) = units.get_mut(tracked.entity) { unit.base_damage = damage; }
        }
    }

    /// Tops the showcase's crowd up to its size: replacements for this tick's fallen, a bounded number a side.
    fn fill_crowd(&mut self, world: &mut World) {
        let Some(crowd) = self.config.showcase.as_ref().and_then(|showcase| showcase.crowd.clone()) else { return; };
        let Some(map) = self.config.map_id.as_deref().and_then(omoba_template_ids::moba_map_by_name) else { return; };
        let lanes: Vec<usize> = if crowd.lanes.is_empty() { (0..self.routes.len()).collect() }
            else { crowd.lanes.iter().copied().filter(|lane| *lane < self.routes.len()).collect() };
        if lanes.is_empty() || map.minion_wave.is_empty() { return; }
        self.fill_company(world, &crowd);
        let file: Vec<_> = if crowd.mix.is_empty() { map.minion_wave.iter().collect() } else {
            map.minion_wave.iter().zip(&crowd.mix).flat_map(|(kind, n)| std::iter::repeat_n(kind, *n as usize)).collect()
        };
        if file.is_empty() { return; }
        let side_target = crowd.units as usize / 2;
        let mut counts = [0usize; 2];
        {
            let health = world.read_storage::<CProperty>();
            for unit in self.units.values().filter(|unit| unit.role == LaneRole::Creep) {
                if health.get(unit.entity).is_some_and(|p| p.hp > Fixed64::ZERO) { counts[usize::from(unit.team)] += 1; }
            }
        }
        let mut spawned = world.try_fetch::<ShowcaseCrowdSpawned>().map_or_else(Default::default, |spawned| *spawned);
        let radius = Fixed64::from_i32(CREEP_BODY_RADIUS);
        let mut friends = Vec::new();
        for (side, count) in counts.into_iter().enumerate() {
            if count >= side_target { continue; }
            friends.clear();
            {
                let positions = world.read_storage::<Pos>();
                friends.extend(self.units.values().filter(|unit| usize::from(unit.team) == side)
                    .filter_map(|unit| positions.get(unit.entity).map(|at| (at.0, radius))));
            }
            for _ in 0..(side_target - count).min(ShowcaseCrowd::STEP) {
                let ordinal = spawned.0[side] as usize;
                let lane = lanes[ordinal % lanes.len()];
                let row = ordinal / lanes.len();
                let definition = file[row % file.len()];
                let ranks = side_target.div_ceil(lanes.len());
                let [from, to] = if ordinal < side_target { crowd.opening } else { crowd.refill.unwrap_or(crowd.opening) };
                // A fixed stride through the ranks, so every moment of the build-up already spans the place.
                let per_mille = i64::from(from) * 1000 + i64::from(to - from) * 1000 * ((row * 373) % ranks) as i64 / ranks as i64;
                let route = &self.routes[lane][side];
                let length = route.windows(2).fold(Fixed64::ZERO, |sum, leg| sum + (leg[1] - leg[0]).length());
                let mut cursor = 1;
                let requested = omoba_sim::navigation::advance_route(route, &mut cursor, route[0],
                    Fixed64::from_raw(length.raw() * per_mille / 1_000_000));
                let place = {
                    let regions = world.read_resource::<BlockedRegions>();
                    let _hold = crate::tick::hero_command_tick::TerrainIndex::hold(&regions);
                    super::summon_navigation::placement(requested, None, radius, &regions, &friends)
                };
                spawned.0[side] += 1;
                // A full place: the next one tries further along.
                let Some(place) = place else { continue; };
                friends.push((place, radius));
                self.spawn_lane_minion_at(world, side, lane, (place, cursor), definition, definition.grown(self.waves.max(1)));
            }
        }
        world.insert(spawned);
    }

    /// The guards at home and the heroes' own bodies of the showcase's crowd, a few a tick.
    fn fill_company(&self, world: &mut World, crowd: &ShowcaseCrowd) {
        const GUARD: &str = "b07e_cannon";
        const FOLLOWER: &str = "saika_gunner";
        if crowd.guards == 0 && crowd.summons == 0 { return; }
        let mut wanted = Vec::new();
        {
            let (health, positions) = (world.read_storage::<CProperty>(), world.read_storage::<Pos>());
            let (units, summoned) = (world.read_storage::<Unit>(), world.read_storage::<SummonedUnit>());
            use specs::Join;
            let alive: Vec<_> = (&units, &summoned, &health).join().filter(|(.., p)| p.hp > Fixed64::ZERO)
                .map(|(unit, summon, _)| (unit.id == GUARD, unit.id == FOLLOWER, summon.summoner)).collect();
            for side in 0..2 {
                let heroes: Vec<_> = self.units.values()
                    .filter(|unit| usize::from(unit.team) == side && unit.role == LaneRole::Hero)
                    .map(|unit| unit.entity).collect();
                let Some(&first) = heroes.iter().find(|hero| health.get(**hero).is_some_and(|p| p.hp > Fixed64::ZERO)) else { continue; };
                let standing = alive.iter().filter(|(guard, _, owner)| *guard && heroes.contains(owner)).count();
                for n in standing..(crowd.guards as usize).min(standing + 4) {
                    let route = &self.routes[n % self.routes.len()][side];
                    let at = omoba_sim::navigation::advance_route(route, &mut 1, route[0], Fixed64::from_i32(150 + 60 * (n / self.routes.len()) as i32));
                    wanted.push((GUARD, first, at));
                }
                for hero in heroes {
                    let Some(at) = positions.get(hero).filter(|_| health.get(hero).is_some_and(|p| p.hp > Fixed64::ZERO)) else { continue; };
                    let held = alive.iter().filter(|(_, follower, owner)| *follower && *owner == hero).count();
                    if held < crowd.summons as usize { wanted.push((FOLLOWER, hero, at.0)); }
                }
            }
        }
        for (unit_id, owner, pos) in wanted {
            let Some(faction) = world.read_storage::<Faction>().get(owner).cloned() else { continue; };
            let player_owner = world.read_storage::<PlayerOwner>().get(owner).map(|owner| owner.player_id);
            let entity = world.create_entity().build();
            world.write_resource::<Vec<Outcome>>().push(Outcome::SpawnSummoned {
                entity, pos, unit_id: unit_id.into(), owner, faction, player_owner, duration: Fixed64::from_i32(3600) });
        }
    }

    fn spawn_wave(&mut self, world: &mut World) {
        self.waves += 1;
        let map=self.config.map_id.as_deref().and_then(omoba_template_ids::moba_map_by_name);
        let composition:Vec<_>=if self.config.authored_minion_waves {
            map.expect("validated map").minion_wave.iter().filter(|entry|entry.spawn_index(self.waves).is_some()).copied().collect()
        } else {
            vec![omoba_template_ids::MobaMinionConst {id:"single_lane_creep",count:self.config.creeps_per_wave,every:1,
                hp:180,damage:24,attack_range:140,move_speed:240,attack_interval_ms:1000,first_wave:1,hp_per_wave:0,damage_per_wave:0,
                armor:0,late_from_wave:0,late_every:0,lane_down_percent:100,first_barracks_percent:100,lane_counts:&[],
                wave_growth_offset:None}]
        };
        for team in 0..2 {
          for lane in 0..self.routes.len() {
            // Per-lane counts by the map's lane id (E187: the original mid lane sends more).
            let lane_id=map.and_then(|map|map.lane_id(lane)).unwrap_or("");
            let normal:Vec<_>=composition.iter().flat_map(|entry|std::iter::repeat_n(*entry,entry.count_in_lane(lane_id) as usize)).collect();
            let lane_composition=self.reinforced_wave(team,lane,&normal);
            for (index,definition) in lane_composition.iter().enumerate() {
                let grown=definition.grown(self.waves);
                self.spawn_lane_minion(world,team,lane,index,definition,grown);
            }
          }
        }
    }

    /// One lane minion of `team` in `lane`, `index` places behind the lane start, with the group's
    /// `grown` HP and attack before the match-time growth and the barracks reinforcement (E187:
    /// the defenders' inhibitor of this lane down).
    fn spawn_lane_minion(&mut self, world: &mut World, team: usize, lane: usize, index: usize,
        definition: &omoba_template_ids::MobaMinionConst, grown: (i32,i32)) {
        let route = &self.routes[lane][team];
        let mut cursor = 1;
        let spawn = omoba_sim::navigation::advance_route(route,&mut cursor,route[0],
            Fixed64::from_i32(180 + index as i32 * 35));
        self.spawn_lane_minion_at(world, team, lane, (spawn, cursor), definition, grown);
    }

    /// The same minion at a place on its lane, heading for waypoint `cursor`.
    fn spawn_lane_minion_at(&mut self, world: &mut World, team: usize, lane: usize, (spawn, cursor): (Vec2, usize),
        definition: &omoba_template_ids::MobaMinionConst, (hp,damage): (i32,i32)) {
        // The defenders' soldier camps of this lane: none, some or all down (E187, chubing.lua team_broken).
        let (fallen,total)=if self.base_structure_rules().is_some() {self.barracks_fallen(1-team,lane)} else {(0,0)};
        let route = &self.routes[lane][team];
        let mut unit = Unit::new(
            definition.id.into(),
            "Lane creep".into(),
            UnitType::Creep,
        );
        let (hp,damage)=self.config.minion_growth_rules.stats(hp,damage,self.elapsed);
        let armor=self.config.minion_growth_rules.armor(definition.armor,self.elapsed);
        let percent=i64::from(definition.barracks_percent(fallen,total));
        let scale=|value:i32|(i64::from(value)*percent/100).clamp(0,i64::from(i32::MAX)) as i32;
        let (hp,damage,armor)=(scale(hp).max(1),scale(damage).max(1),scale(armor));
        unit.base_armor = Fixed64::from_i32(armor);
        unit.max_hp = hp;
        unit.current_hp = hp;
        unit.base_damage = damage;
        unit.attack_range = Fixed64::from_i32(definition.attack_range);
        unit.move_speed = Fixed64::from_i32(definition.move_speed);
        let entity = world
            .create_entity()
            .with(unit)
            .with(Creep {
                name: definition.id.into(),
                label: None,
                // No legacy TD path: lane rules own this unit's movement.
                path: if self.config.map_id.is_none() { "__single_lane__".into() }
                    else { format!("__moba_lane_{lane}__") },
                pidx: 0,
                path_remaining_distance: self.config.lane_length,
                block_tower: None,
                status: CreepStatus::Walk,
                td_layer: None,
            })
            .with(faction(team as u8, self.config.teams[team]))
            .with(ReplicationScope {
                kind: ReplicationScopeKind::OwnerTeam,
                owner_team: Some(self.config.teams[team]),
            })
            .with(VisionSource {
                team: self.config.teams[team],
                radius: Fixed64::from_i32(700),
                detection_level: 0,
            })
            .with(Pos(spawn))
            // Born facing its next waypoint; every later step keeps it on its motion.
            .with(Facing(route.get(cursor).map_or(omoba_sim::Angle::ZERO, |next| direction_angle(spawn, *next).unwrap_or(omoba_sim::Angle::ZERO))))
            .with(CProperty { def_physic: Fixed64::from_i32(armor),
                ..property(Fixed64::from_i32(hp), Fixed64::from_i32(definition.move_speed)) })
            .with(CircularVision::new(700.0, 500.0))
            .build();
        self.track(entity, team, LaneRole::Creep);
        let tracked = self.units.get_mut(&entity_key(entity)).expect("tracked creep");
        tracked.lane = lane;
        tracked.next_waypoint = cursor;
        // Content validation bounds the integer; quantize once, never
        // reconstruct authored cadence from an approximate reciprocal.
        tracked.base_attack_interval=Fixed64::from_raw(i64::from(definition.attack_interval_ms)*1024/1000).max(Fixed64::from_raw(1));
    }
}

#[cfg(feature = "kcp")]
fn gameplay_command_interrupts_recall(action: &Option<crate::runtime::PlayerInputEnum>) -> bool {
    use crate::runtime::PlayerInputEnum as I;
    matches!(
        action,
        Some(
            I::MoveTo(_)
                | I::AttackMove(_)
                | I::AttackTarget(_)
                | I::HoldPosition(_)
                | I::Stop(_)
                | I::CastAbility(_)
                | I::ItemUse(_)
        )
    )
}

/// Gameplay commands win over Recall within the same input batch, independent
/// of ordering. Stop is included. Recall itself is consumed here.
#[cfg(feature = "kcp")]
fn apply_recall_commands(world: &mut World, state: &mut MobaMatch, previous_elapsed: Fixed64, direction_begins: &BTreeSet<u32>) {
    use crate::runtime::PlayerInputEnum as I;
    let mut interrupted: std::collections::BTreeSet<u32> = world
        .read_resource::<PendingPlayerInputs>()
        .inputs
        .iter()
        .filter_map(|(player, input)| gameplay_command_interrupts_recall(&input.action).then_some(*player))
        .collect();
    interrupted.extend(direction_begins.iter().copied());
    world.write_resource::<PendingPlayerInputs>().inputs.retain(|(player, input)| {
        let side = state.heroes.iter().position(|slot| slot.player_id == *player).expect("roster filtered");
        let team = state.heroes[side].side;
        if matches!(input.action, Some(I::Recall(_))) {
            if interrupted.contains(player) {
                state.heroes[side].recall = None;
                return false;
            }
            if let Some(entity) = state.heroes[side].entity {
                if world.read_storage::<CProperty>().get(entity).is_some_and(|property| property.hp > Fixed64::ZERO)
                    && !recall_control_blocked(&world.read_resource::<crate::runtime::ability_runtime::BuffStore>(), entity)
                    && state.bases[team].is_some()
                    && state.heroes[side].recall.is_none()
                {
                    let origin = world.read_storage::<Pos>().get(entity).expect("hero position").0;
                    state.heroes[side].recall = Some((
                        origin,
                        previous_elapsed.max(state.config.warmup)
                            + Fixed64::from_i32(omoba_template_ids::MOBA_RECALL_CHANNEL_SECONDS as i32),
                    ));
                    state.heroes[side].input_scheme.neutralize();
                    if let Some(queue) = world.write_storage::<HeroCommandQueue>().get_mut(entity) {
                        queue.clear_all();
                    }
                    world.write_storage::<MoveTarget>().remove(entity);
                }
            }
            return false;
        }
        if gameplay_command_interrupts_recall(&input.action) {
            state.heroes[side].recall = None;
        }
        true
    });
}

/// Apply a previously authenticated directional event to its exact live hero.
/// Presses retire point commands and recall once, preserving attack commitment. Updates
/// only renew the same gesture, including after a packet-loss lease timeout.
pub fn apply_direction_input(world: &mut World, owner: u32, source: Entity,
    gesture: crate::runtime::input_scheme::DirectionGesture, x: i32, y: i32)
    -> Result<crate::runtime::input_scheme::DirectionAdmission, crate::runtime::input_scheme::InputSchemeError> {
    let mut state=world.remove::<MobaMatch>().ok_or(crate::runtime::input_scheme::InputSchemeError::InvalidPhase)?;
    let allow_movement=!world.try_fetch::<GamePause>().is_some_and(|pause|pause.is_paused)
        && world.read_resource::<DeltaTime>().0>Fixed64::ZERO;
    let result=apply_direction_with_state(world,&mut state,owner,source,gesture,x,y,allow_movement);
    world.insert(state);result
}

fn apply_direction_with_state(world: &mut World, state: &mut MobaMatch, owner: u32, source: Entity,
    gesture: crate::runtime::input_scheme::DirectionGesture, x: i32, y: i32, allow_movement: bool)
    -> Result<crate::runtime::input_scheme::DirectionAdmission, crate::runtime::input_scheme::InputSchemeError> {
    use crate::runtime::input_scheme::{DirectionAdmission, DirectionGesture, InputSchemeError};
    if !allow_movement
        && !matches!(gesture, DirectionGesture::End(_)) { return Err(InputSchemeError::InvalidPhase); }
    if !world.entities().is_alive(source)
        || world.read_storage::<Hero>().get(source).is_none()
        || !world.read_storage::<PlayerOwner>().get(source).is_some_and(|value| value.player_id==owner)
        || !world.read_storage::<CProperty>().get(source).is_some_and(|value| value.hp>Fixed64::ZERO)
    { return Err(InputSchemeError::InvalidSource); }
    let index=state.input_scheme_owner_index(owner,owner)?;
    let life=crate::runtime::selective::CanonicalEntityKey {id:source.id(),generation:source.gen().id() as u32};
    let was_held=state.heroes[index].input_scheme.active_press(life)!=0;
    let admission = {
        let admission=state.admit_direction(owner,source,gesture,x,y)?;
        if admission==DirectionAdmission::Began {
            let index=state.input_scheme_owner_index(owner,owner)?;
            state.heroes[index].recall=None;
            state.input_reset_sources.insert(source);
        }
        admission
    };
    if admission==DirectionAdmission::Began {
        super::game_processor::clear_hero_command_queue(world,source);
        // A new keyboard press replaces navigation, not an attack in progress.
    } else if admission==DirectionAdmission::Ended && was_held {
        // The next command tick keeps an explicit attack, but no stale movement
        // waypoint may outlive focus loss or a matching key release.
        world.write_storage::<MoveTarget>().remove(source);
    }
    Ok(admission)
}

fn apply_input_scheme_with_state(world: &mut World,state:&mut MobaMatch,owner:u32,raw:u32)
    -> Result<bool,crate::runtime::input_scheme::InputSchemeError> {
    let index=state.input_scheme_owner_index(owner,owner)?;
    let previous=state.heroes[index].input_scheme.scheme();
    state.admit_input_scheme(owner,owner,raw)?;
    if state.heroes[index].input_scheme.scheme()==previous {return Ok(false);}
    state.heroes[index].recall=None;
    if let Some(source)=state.heroes[index].entity.filter(|entity|world.entities().is_alive(*entity)
        && world.read_storage::<Hero>().get(*entity).is_some()
        && world.read_storage::<PlayerOwner>().get(*entity).is_some_and(|value|value.player_id==owner)) {
        state.input_reset_sources.insert(source);
        state.input_attack_reset_sources.insert(source);
        super::game_processor::clear_hero_command_queue(world,source);
        super::game_processor::interrupt_attack_for_accepted_command(world,source);
    }
    Ok(true)
}

/// Roster-only setting: works while dead and during warmup; a genuine mode
/// change retires held input and commands once. Idempotent retries are inert.
pub fn apply_input_scheme_update(world:&mut World,owner:u32,raw:u32)
    -> Result<bool,crate::runtime::input_scheme::InputSchemeError> {
    let mut state=world.remove::<MobaMatch>().ok_or(crate::runtime::input_scheme::InputSchemeError::InvalidPhase)?;
    let result=apply_input_scheme_with_state(world,&mut state,owner,raw);
    world.insert(state);result
}

#[cfg(feature="kcp")]
fn apply_owner_scheme_inputs(world:&mut World,state:&mut MobaMatch,allow_movement:bool) -> BTreeSet<u32> {
    let inputs=std::mem::take(&mut world.write_resource::<PendingPlayerInputs>().inputs);
    let mut retained=Vec::with_capacity(inputs.len());
    let mut direction_begins=BTreeSet::new();
    for (owner,input) in inputs {
        if let Some(crate::runtime::PlayerInputEnum::InputScheme(value))=input.action.as_ref() {
            if crate::runtime::input_scheme_transport::validate_update(value).is_err() {
                log::warn!("input scheme rejected for owner {}: invalid shape",owner);
            } else if let Err(reason)=apply_input_scheme_with_state(world,state,owner,value.scheme) {
                log::warn!("input scheme rejected for owner {}: {:?}",owner,reason);
            }
        } else if let Some(crate::runtime::PlayerInputEnum::Direction(value))=input.action.as_ref() {
            let result=crate::runtime::direction_transport::validate_sealed(value).map_err(|_|crate::runtime::input_scheme::InputSchemeError::InvalidGesture)
                .and_then(|gesture| {
                    let source=Entity::new(value.sealed_source as u32,specs::world::Generation::new((value.sealed_source>>32) as i32));
                    apply_direction_with_state(world,state,owner,source,gesture,value.x,value.y,allow_movement)
                });
            match result {
                Ok(crate::runtime::input_scheme::DirectionAdmission::Began)=>{
                    if let Some(entity)=state.heroes.iter().find(|h|h.player_id==owner).and_then(|h|h.entity) {
                        super::recovery_channel::cancel(world,entity);
                        super::ability_channel::cancel(world,entity);
                    }
                    direction_begins.insert(owner);
                },
                Ok(_)=>{},Err(reason)=>log::warn!("direction rejected for owner {}: {:?}",owner,reason),
            }
        } else {retained.push((owner,input));}
    }
    world.write_resource::<PendingPlayerInputs>().inputs=retained;
    direction_begins
}

/// Pre-dispatch hook. Timers use accumulated scaled fixed delta, never wall time.
/// Returns false outside active play so callers can freeze the whole gameplay
/// pipeline, not merely the lane AI. A paused world is inactive even when
/// `DeltaTime` is positive: match elapsed does not advance, so absolute ward
/// deadlines cannot absorb the paused span on resume. Existing worlds without
/// this resource pass.
impl MobaMatch {
    /// The map trees currently down (E242).
    pub fn fallen_trees(&self) -> std::collections::BTreeSet<u32> { self.trees.fallen() }
    /// The live ground pickup bodies (E243).
    pub fn pickup_bodies(&self) -> Vec<Entity> { self.pickups.0.values().map(|pickup| pickup.entity).collect() }
}

pub fn begin_moba_match_tick(world: &mut World) -> bool {
    #[cfg(feature = "kcp")]
    super::cheats::begin(world);
    let lap = crate::runtime::span_probe::span("mb.head");
    super::game_processor::settle_inventory_modifiers(world);
    if world.try_fetch::<MobaMatch>().is_some_and(|state|state.phase!=MobaMatchPhase::Playing) {
        super::recovery_channel::clear(world);
        super::ability_channel::clear(world);
    }
    // Results are never replay state and must not survive an inactive tick.
    {
        let mut queue = world.write_resource::<PendingItemUseQueue>();
        queue.settlements.clear();
        queue.undo_settlements.clear();
    }
    let Some(mut state) = world.remove::<MobaMatch>() else {
        return true;
    };
    // The stage's bodies (E630) stay findable in every phase, warmup and pause included.
    refresh_showcase_corpses(world, false);
    run_showcase_casts(world, &state);
    run_showcase_refills(world, &state);
    run_showcase_low_hp(world, &state);
    // An inactive tick must overwrite the previous active controls too.
    state.input_step = Some(crate::runtime::input_scheme::InputSchemeStepSnapshot {
        tick: world.read_resource::<Tick>().0, rows: BTreeMap::new(),
    });
    state.pending_income_delta_raw = 0;
    #[cfg(feature = "kcp")]
    world
        .write_resource::<PendingPlayerInputs>()
        .inputs
        .retain(|(player, input)| state.heroes.iter().any(|s| s.player_id == *player) && single_lane_input_action_allowed(input));
    if matches!(state.phase, MobaMatchPhase::Finished { .. }) {
        objective_comeback::begin(world,&mut state);
        objective_notice::settle(world,&mut state);
        tower_plating::synchronize(world,&state,Fixed64::ZERO);
        objective_buffs::synchronize(world,&mut state,Fixed64::ZERO);
        personal_buffs::synchronize(world,&mut state,Fixed64::ZERO);
        home_aura::synchronize(world,&mut state);
        #[cfg(feature="kcp")]
        apply_owner_scheme_inputs(world,&mut state,false);
        let records = super::ward_world::take_ward_records(&mut state);
        super::ward_world::destroy_ward_records(world, &records);
        reject_inactive_shop_inputs(world, &state);
        emit_replica_delta(world, &state, false);
        world.insert(state);
        return false;
    }
    let dt = world.read_resource::<DeltaTime>().0;
    if world
        .try_fetch::<GamePause>()
        .is_some_and(|pause| pause.is_paused)
    {
        #[cfg(feature="kcp")]
        apply_owner_scheme_inputs(world,&mut state,false);
        reject_inactive_shop_inputs(world, &state);
        emit_replica_delta(world, &state, false);
        world.insert(state);
        return false;
    }
    let previous_elapsed = state.elapsed;
    state.elapsed += dt;
    let active=state.elapsed>=state.config.warmup && dt>Fixed64::ZERO;
    if active && state.phase == MobaMatchPhase::Warmup {
        state.phase = MobaMatchPhase::Playing;
        state.next_wave_at = state.elapsed + state.config.first_wave_delay;
    }
    #[cfg(feature="kcp")]
    let direction_begins=apply_owner_scheme_inputs(world,&mut state,active);
    if !active {
        reject_inactive_shop_inputs(world, &state);
        emit_replica_delta(world, &state, false);
        world.insert(state);
        return false;
    }
    // Count only the playing portion of the warmup-crossing tick.
    state.pending_income_delta_raw = (state.elapsed - previous_elapsed.max(state.config.warmup))
        .raw()
        .max(0);
    let summoner_delta = Fixed64::from_raw(state.pending_income_delta_raw);
    let paused = world.read_resource::<GamePause>().is_paused;
    super::summoner_world::tick_match_loadouts(&mut state, summoner_delta, paused);
    super::ward_world::tick_match_wards(world, &mut state, summoner_delta, paused);
    #[cfg(feature = "kcp")]
    apply_recall_commands(world, &mut state, previous_elapsed, &direction_begins);
    emit_replica_delta(world, &state, true);
    drop(lap);
    let lap = crate::runtime::span_probe::span("mb.rules");
    // Trees cut since the last active tick fall, and due ones regrow, before any movement (E242).
    if let Some(map) = state.config.map_id.as_deref().and_then(omoba_template_ids::moba_map_by_name) {
        let elapsed = state.elapsed;
        super::tree_cut::tick(world, &mut state.trees, map, elapsed);
    }
    // v3 stat `when` on the time of day (E508): rows follow a night that started or ended.
    super::rules::world::sync_when_rows(world, state.elapsed);
    // Summons that block pathing appear and leave as public terrain, before any movement (E426).
    super::unit_blockers::tick(world);
    // Ground pickups spawn, expire and are taken before any movement (E243).
    super::pickup::tick(world, &mut state);
    for team in 0..state.heroes.len() {
        if state.heroes[team].entity.is_none() {
            state.heroes[team].hero.tick_cooldowns(dt);
        }
        if state.heroes[team]
            .respawn_at
            .is_some_and(|time| state.elapsed >= time)
        {
            state.heroes[team].respawns = state.heroes[team].respawns.saturating_add(1);
            state.spawn_hero(world, team);
            // A showcase stand-in comes back on its place, as at the stage's start.
            if let (Some((_, [x, y])), Some(entity)) = (ShowcaseConfig::held_respawn(&state.config, state.heroes[team].player_id), state.heroes[team].entity) {
                if let Some(pos) = world.write_storage::<Pos>().get_mut(entity) { pos.0 = Vec2::new(Fixed64::from_i32(x), Fixed64::from_i32(y)); }
            }
        }
    }
    courier::tick(world, &mut state);
    objective_comeback::begin(world,&mut state);
    state.tick_base_structures(world);
    state.grow_tower_damage(world);
    state.regenerate_structures(world, summoner_delta);
    tower_plating::synchronize(world,&state,dt);
    personal_buffs::synchronize(world,&mut state,dt);
    let minion_waves = state.config.showcase.as_ref().is_none_or(|showcase| showcase.minion_waves);
    while state.elapsed >= state.next_wave_at {
        if minion_waves {state.spawn_wave(world);}
        state.next_wave_at += state.config.wave_interval;
    }
    // Extra waves called by fallen inhibitors (E187), after this tick's regular wave.
    state.tick_fall_reinforcements(world);
    state.fill_crowd(world);
    jungle::tick(world, &mut state, dt);
    // Include newly spawned waves before their first combat decision.
    objective_buffs::synchronize(world,&mut state,dt);
    home_aura::synchronize(world,&mut state);
    drop(lap);
    let lap = crate::runtime::span_probe::span("mb.read");
    // Units and decisions are always reduced in (entity ID, generation) order.
    let positions = world.read_storage::<Pos>();
    let properties = world.read_storage::<CProperty>();
    let regions = world.read_resource::<BlockedRegions>();
    let bodies = world.read_storage::<Unit>();
    // Attack reach is edge to edge (E555); a body without CollisionRadius is zero.
    let radii = world.has_value::<specs::storage::MaskedStorage<CollisionRadius>>().then(|| world.read_storage::<CollisionRadius>());
    let visibility = world.try_fetch::<crate::runtime::TeamVisibilityRuntime>();
    let mut movement = Vec::new();
    // (creep, its position, the target it is attacking): attack direction is its front.
    let mut attack_faces = Vec::new();
    let mut damage = Vec::new();
    let mut brush_attacks = Vec::new();
    let mut npc_attack_commits = Vec::new();
    let units: Vec<_> = state.units.values().cloned().collect();
    let buffs=world.read_resource::<crate::runtime::BuffStore>();
    state.champion_aggression.retain(|_, aggression| aggression.expires > state.elapsed
        && properties.get(aggression.attacker).is_some_and(|p| p.hp > Fixed64::ZERO));
    state.brush_attack_reveals.retain(|_, reveal| reveal.expires > state.elapsed
        && properties.get(reveal.attacker).is_some_and(|p| p.hp > Fixed64::ZERO));
    drop(lap);
    let lap = crate::runtime::span_probe::span("mb.decide");
    let decisions = {
        let pool = world.try_fetch::<crate::runtime::OwnedEcsPool>();
        lane_combat::decisions(&state, &units, &lane_combat::Field { positions: &positions, properties: &properties, bodies: &bodies,
            radii: radii.as_ref(), regions: &regions, buffs: &buffs, visibility: visibility.as_deref() }, dt, pool.as_ref().map(|pool| &*pool.0))
    };
    drop(lap);
    let lap = crate::runtime::span_probe::span("mb.commit");
    // `units` is a copy of these values in their order, and so are the decisions.
    let mut rows = state.units.values_mut().enumerate();
    for decision in decisions {
        let unit = &units[decision.unit];
        let creep = unit.role == LaneRole::Creep;
        let (_, tracked) = rows.find(|(at, _)| *at == decision.unit).expect("tracked unit");
        tracked.attack_remaining = decision.remaining;
        tracked.target = decision.aim.map(|aim| aim.entity);
        tracked.target_protected = decision.protects;
        if unit.role.is_tower() {
            tracked.tower_focus.reconcile(decision.aim.filter(|aim| aim.role == LaneRole::Hero).map(|aim| aim.entity),
                state.elapsed, state.config.tower_focus_rules);
        }
        match decision.act {
            lane_combat::Act::Stay => {}
            lane_combat::Act::Engage { strike } => {
                let aim = decision.aim.expect("an engaged unit has a target");
                if creep { attack_faces.push((unit.entity, decision.from, aim.at)); }
                let Some((base, interval)) = strike else { continue };
                let amount = if unit.role.is_tower() && aim.role == LaneRole::Hero {
                    tracked.tower_focus.commit(aim.entity, state.elapsed, base, state.config.tower_focus_rules)
                } else { base };
                damage.push(DamageInstance::new_attack(unit.entity, aim.entity, amount));
                if creep { npc_attack_commits.push(unit.entity); }
                tracked.attack_duration = interval;
                tracked.attack_remaining = interval;
                brush_attacks.push((unit.entity, aim.entity));
                tracked.attack_sequence = crate::runtime::lane_rules::next_seq(tracked.attack_sequence);
            }
            lane_combat::Act::Walk { to, waypoint } => {
                tracked.next_waypoint = waypoint;
                if to != decision.from { movement.push((unit.entity, decision.from, to)); }
            }
        }
    }
    drop(properties);
    drop(positions);
    drop(regions);
    drop(bodies);
    drop(radii);
    drop(visibility);
    drop(buffs);
    for entity in npc_attack_commits {world.write_resource::<crate::runtime::BuffStore>().consume_next_attack_bonus(entity);}
    drop(lap);
    let lap = crate::runtime::span_probe::span("mb.poses");
    let mut poses = BTreeMap::new();
    {
        let (mut positions, mut facings) = (world.write_storage::<Pos>(), world.write_storage::<Facing>());
        for (entity, from, pos) in movement {
            if let Some(current) = positions.get_mut(entity) {
                current.0 = pos;
            }
            poses.insert(entity, (pos, turn_toward(&mut facings, entity, from, pos)));
        }
        for (entity, from, target) in attack_faces {
            if let Some(ticks) = turn_toward(&mut facings, entity, from, target) { poses.entry(entity).or_insert((from, None)).1 = Some(ticks); }
        }
    }
    // The positions these facts commit (E580: the end of the tick sends only what moved after).
    if !world.has_value::<CommittedLanePoses>() { world.insert(CommittedLanePoses::default()); }
    {
        let mut committed = world.write_resource::<CommittedLanePoses>();
        for (entity, (pos, _)) in &poses { committed.0.insert(*entity, *pos); }
    }
    drop(lap);
    let lap = crate::runtime::span_probe::span("mb.facts");
    for (entity, (pos, facing_ticks)) in poses {
        let source = crate::runtime::canonical_entity_id(entity);
        world
            .read_resource::<crate::runtime::ObservableFactBuffer>()
            .emit(crate::runtime::OrderedFact {
                key: crate::runtime::FactOrderingKey {
                    tick: world.read_resource::<Tick>().0,
                    phase: crate::runtime::FactPhase::PreStep,
                    canonical_source_order: source,
                    local_ordinal: 0,
                    fact_kind: crate::runtime::FactKind::PreStepMovement,
                },
                audience: crate::runtime::FactAudience::VisibilityPolicy(
                    omb_script_abi::types::projection_policy_ids::MOVEMENT.into(),
                ),
                fact: crate::runtime::ObservableFact::Movement {
                    source,
                    x_mm: pos.x.raw(),
                    y_mm: pos.y.raw(),
                    facing_ticks,
                },
            })
            .expect("valid lane movement fact");
    }
    drop(lap);
    let _lap = crate::runtime::span_probe::span("mb.tail");
    world.write_resource::<Vec<DamageInstance>>().extend(damage);
    capture_input_scheme_step(world, &mut state);
    world.insert(state);
    // After NPC movement: a displaced unit is rooted, so only this writes its position.
    super::forced_motion::step(world);
    super::impulse::step(world);
    super::reveal_zone::step(world);
    for (attacker,victim) in brush_attacks {record_brush_attack_reveal(world,attacker,victim);}
    // Positions the team replicas also hold now; approach-to-cast reads them (E210).
    super::cast_approach::capture_tick_start(world);
    true
}

fn capture_input_scheme_step(world: &World, state: &mut MobaMatch) {
    use crate::runtime::input_scheme::{InputSchemeStepSnapshot, OwnerDirectionalStep};
    let entities = world.entities();
    let heroes = world.read_storage::<Hero>();
    let owners = world.read_storage::<PlayerOwner>();
    let health = world.read_storage::<CProperty>();
    let mut rows = BTreeMap::new();
    for slot in &state.heroes {
        let Some(source) = slot.entity else { continue; };
        if state.input_scheme_owner_index(slot.player_id, slot.player_id).is_err()
            || slot.lethal_pending || !entities.is_alive(source) || heroes.get(source).is_none()
            || !owners.get(source).is_some_and(|owner| owner.player_id == slot.player_id)
            || !health.get(source).is_some_and(|property| property.hp > Fixed64::ZERO) { continue; }
        let key = crate::runtime::selective::CanonicalEntityKey { id: source.id(), generation: source.gen().id() as u32 };
        rows.insert(slot.player_id, OwnerDirectionalStep {
            source, scheme: slot.input_scheme().scheme(),
            direction: if slot.recall.is_some() { Vec2::ZERO } else { state.direction_for_source(slot.player_id, source) },
            press_id: slot.input_scheme().active_press(key),
            navigation_reset: state.input_reset_sources.contains(&source),
            attack_reset: state.input_attack_reset_sources.contains(&source),
        });
    }
    state.input_step = Some(InputSchemeStepSnapshot { tick: world.read_resource::<Tick>().0, rows });
    state.input_reset_sources.clear();
    state.input_attack_reset_sources.clear();
}

fn reject_inactive_shop_inputs(world: &mut World, state: &MobaMatch) {
    #[cfg(feature = "kcp")]
    {
        use crate::runtime::{
            shop::{ShopCommand, ShopError, ShopSettlement},
            PlayerInputEnum,
        };
        let mut results = Vec::new();
        let mut undo_results = Vec::new();
        for (player, input) in &world.read_resource::<PendingPlayerInputs>().inputs {
            match &input.action {
                Some(PlayerInputEnum::ItemBuy(buy)) => results.push(ShopSettlement {
                    player_id: *player,
                    command: ShopCommand::Buy(buy.item_id.clone()),
                    result: Err(ShopError::MatchUnavailable),
                }),
                Some(PlayerInputEnum::ItemSell(sell)) => results.push(ShopSettlement {
                    player_id: *player,
                    command: ShopCommand::Sell(sell.item_slot as usize),
                    result: Err(ShopError::MatchUnavailable),
                }),
                Some(PlayerInputEnum::ShopUndo(undo)) => {
                    let request = if undo.mode == crate::runtime::shop_undo_wire::SHOP_UNDO_MODE_SEQUENCE {
                        crate::runtime::shop::ShopUndoRequest::Sequence(undo.sequence)
                    } else {
                        crate::runtime::shop::ShopUndoRequest::Sequence(0)
                    };
                    let (gold, catalogs, cooldowns) = crate::runtime::shop::projected_owner_wallet_in(world, state, *player);
                    undo_results.push(crate::runtime::shop::ShopUndoSettlement {
                        player_id: *player,
                        request,
                        result: Err(ShopError::MatchUnavailable),
                        gold,
                        catalogs,
                        cooldowns,
                    });
                }
                _ => {}
            }
        }
        let mut queue = world.write_resource::<PendingItemUseQueue>();
        queue.settlements.extend(results);
        queue.undo_settlements.extend(undo_results);
    }
}

impl SingleLaneConfig {
    /// A hero XP award after the map's multiplier: floor(xp * per-mille / 1000), deterministic integers.
    pub fn scale_hero_xp(&self, xp: u32) -> u32 {
        (u64::from(xp) * u64::from(self.hero_xp_scale_permille) / 1000).min(u64::from(u32::MAX)) as u32
    }

    /// Tower plating is a training rule: the original game's rules have none (E187).
    pub fn active_tower_plating_rules(&self) -> Option<TowerPlatingRules> {
        self.tower_plating_rules.filter(|_| self.game_rules.is_none())
    }
}

/// A test match's cheat (cheats.rs): the ordinary progression up to `level`; its level before and after.
pub(crate) fn raise_hero_level(world: &World, entity: Entity, level: i32) -> Option<(i32, i32)> {
    let rules = world.try_fetch::<MobaMatch>()?.config.game_rules;
    let now = || world.read_storage::<Hero>().get(entity).map(|hero| (hero.level, (hero.experience_to_next - hero.experience).max(1) as u32));
    let before = now()?.0;
    for _ in 0..25 {
        let (held, missing) = now()?;
        if held >= level { break; }
        award_live_moba_xp(world, entity, missing, rules.as_ref());
    }
    Some((before, now()?.0))
}

fn award_live_moba_xp(world: &World, entity: Entity, amount: u32, rules: Option<&omoba_template_ids::GameRulesConst>) {
    let growth = {
        let mut heroes = world.write_storage::<Hero>();
        let Some(hero) = heroes.get_mut(entity) else { return; };
        let before = hero.level;
        hero.add_moba_experience(amount, rules);
        let levels = hero.level - before;
        (hero.level_growth.hp_per_level * levels, hero.level_growth.damage_per_level * levels)
    };
    // Apply only level deltas; item bonuses remain intact. XP is not a heal and
    // cannot resurrect an entity already queued for death in this outcome batch.
    if let Some(prop) = world.write_storage::<CProperty>().get_mut(entity) { prop.mhp += growth.0; }
    if let Some(attack) = world.write_storage::<TAttack>().get_mut(entity) {
        attack.atk_physic = Vf32::new(attack.atk_physic.clone().val() + growth.1);
    }
}

/// Credit the authenticated player's current life or admitted respawn wallet.
/// The projectile source itself can already have retired or changed generation.
fn credit_moba_player(world:&World,state:&mut MobaMatch,index:usize,gold:u32,xp:u32)->bool {
    // Every kill, assist and jungle XP award passes here; gold is never scaled.
    let xp=state.config.scale_hero_xp(xp);
    let rules=state.config.game_rules;
    let slot=&mut state.heroes[index];
    let paid;
    let amount=gold.min(i32::MAX as u32) as i32;
    if let Some(entity)=slot.entity {
        if !world.entities().is_alive(entity) {return false;}
        {
            let mut balances=world.write_storage::<Gold>();
            let Some(balance)=balances.get_mut(entity) else {return false;};
            let before=balance.0;
            balance.0=balance.0.saturating_add(amount);
            paid=(i64::from(balance.0)-i64::from(before)) as u64;
        }
        if xp>0 {award_live_moba_xp(world,entity,xp,rules.as_ref());}
    } else if let Some((_,balance))=slot.admitted_dead_wallet() {
        let before=balance.0;
        balance.0=balance.0.saturating_add(amount);
        paid=(i64::from(balance.0)-i64::from(before)) as u64;
        if xp>0 {slot.hero.add_moba_experience(xp,rules.as_ref());}
    } else {return false;}
    state.earned_gold[slot.side]=state.earned_gold[slot.side].saturating_add(paid);
    true
}

/// Positive generic reward outcomes count too; shop refunds and sales never use this path.
pub(crate) fn record_moba_gold_gain(world:&World,target:Entity,paid:u64) {
    if paid==0 || world.read_resource::<GamePause>().is_paused {return;}
    let Some(mut state)=world.try_fetch_mut::<MobaMatch>() else {return;};
    if state.phase!=MobaMatchPhase::Playing {return;}
    let Some(side)=state.heroes.iter().find(|s|s.entity==Some(target)).map(|s|s.side) else {return;};
    state.earned_gold[side]=state.earned_gold[side].saturating_add(paid);
}

/// All positive damage paths retire a creep's first lethal hit, even when it
/// has no credited hero. Forced Death and a later Heal cannot manufacture gold.
pub(crate) fn record_moba_lane_damage(world:&World,source:Option<Entity>,target:Entity,lethal:bool) {
    let Some(mut state)=world.try_fetch_mut::<MobaMatch>() else {return;};
    if !lethal || state.phase!=MobaMatchPhase::Playing || world.read_resource::<GamePause>().is_paused {return;}
    let victim_side={
        let Some(unit)=state.units.get_mut(&entity_key(target)) else {return;};
        if unit.role!=LaneRole::Creep || unit.last_hit_retired {return;}
        unit.last_hit_retired=true;
        usize::from(unit.team)
    };
    let Some(credit)=jungle_credit::resolve(world,&state,source).filter(|c|c.side!=victim_side) else {return;};
    let Some(index)=state.heroes.iter().position(|slot|Some(slot.player_id)==credit.player && slot.side==credit.side) else {return;};
    // Original rules (E187): the minion type's gold and, for gunners and cavalry, the killer's XP.
    let (gold,xp)=match state.config.game_rules {
        Some(rules)=>original_rewards::lane_minion_last_hit(world,&rules,target),
        None=>(state.config.lane_creep_gold,0),
    };
    roster_info::last_hit(world,state.heroes[index].player_id);
    credit_moba_player(world,&mut state,index,gold,xp);
}

/// Called after actual positive damage to a live target, not after an input ACK.
/// Anonymous script damage can retire a life but cannot claim participation.
pub(crate) fn record_moba_hero_damage(world: &World, source: Option<Entity>, target: Entity, lethal: bool) {
    use super::moba_assist::AssistParticipant;
    if let Some(source) = source { record_moba_champion_aggression(world, source, target, false); }
    let Some(mut state) = world.try_fetch_mut::<MobaMatch>() else { return; };
    if state.phase != MobaMatchPhase::Playing || world.read_resource::<GamePause>().is_paused {
        return;
    }
    let Some(victim) = state.heroes.iter().position(|slot| slot.entity == Some(target)) else { return; };
    if state.heroes[victim].lethal_pending { return; }
    let roster: Vec<_> = state.heroes.iter().map(|slot| AssistParticipant {
        player_id: slot.player_id, team_id: state.config.teams[slot.side],
    }).collect();
    let killer = jungle_credit::resolve(world,&state,source)
        .and_then(|credit|state.heroes.iter().position(|slot|Some(slot.player_id)==credit.player && slot.side==credit.side))
        .filter(|index| *index != victim && roster[*index].team_id != roster[victim].team_id);
    let key = crate::runtime::canonical_entity_id(target);
    let now = state.elapsed.raw();
    if let Some(side) = killer { state.assist_ledger.record(key, roster[victim], roster[side], now, true); }
    if !lethal { return; }
    // Even an uncredited lethal hit retires participation. Heal cannot turn a
    // queued death into a second reward for this life.
    state.heroes[victim].lethal_pending = true;
    let window = i64::from(state.config.assist_window_seconds) * 1024;
    let assistants = state.assist_ledger.settle(key, killer.map(|side| roster[side]), now, window, &roster);
    let rules = state.config.game_rules;
    // The victim before this death touches it (original rules read its level, streaks and gold).
    let victim_state = original_rewards::Victim {
        level: world.read_storage::<Hero>().get(target).map_or(state.heroes[victim].hero.level, |hero| hero.level),
        kill_streak: state.heroes[victim].kill_streak,
        deaths: state.heroes[victim].unanswered_deaths,
        gold: world.read_storage::<Gold>().get(target).map_or(0, |gold| i64::from(gold.0)),
    };
    let killer_level = killer.map(|index| original_rewards::slot_level(world, &state.heroes[index]));
    if let (Some(rules), Some(origin)) = (rules, world.read_storage::<Pos>().get(target).map(|p| p.0)) {
        original_rewards::hero_death_xp(world, &state, &rules, victim, victim_state.level, origin);
    }
    let bonus=state.config.kill_bounty_rules.bonus(state.heroes[victim].kill_streak);
    state.heroes[victim].kill_streak=0;
    let Some(killer) = killer else { return; };
    // Original rules (E187) replace the training kill-streak bounty, death-streak reduction,
    // kill XP and first-kill bonus.
    let (kill_gold, kill_xp, chain) = match rules {
        Some(rules) => {
            let (gold, xp, chain) = original_rewards::killer_reward(&state, &rules, killer, killer_level.unwrap_or(1), victim_state);
            (gold, xp, Some(chain))
        }
        None => {
            let base_gold=state.config.death_streak_rules.gold(state.config.hero_kill_gold,state.heroes[victim].unanswered_deaths);
            (base_gold.saturating_add(bonus),state.config.hero_kill_xp,None)
        }
    };
    if !credit_moba_player(world,&mut state,killer,kill_gold,kill_xp) {return;}
    if let Some(chain) = chain { state.heroes[killer].multi_kill = chain; }
    personal_buffs::transfer(world,&mut state,killer,victim);
    state.heroes[victim].unanswered_deaths=state.heroes[victim].unanswered_deaths.saturating_add(1);
    state.heroes[killer].unanswered_deaths=0;
    state.heroes[killer].kills = state.heroes[killer].kills.saturating_add(1);
    state.heroes[killer].kill_streak = state.heroes[killer].kill_streak.saturating_add(1);
    let first_kill_bonus = if rules.is_some() { 0 } else { state.config.first_kill_bonus_gold };
    let (winner,loser,bonus)=(state.heroes[killer].player_id,state.heroes[victim].player_id,first_kill_bonus);
    state.first_kill.observe(world.read_resource::<Tick>().0,key,winner,loser,bonus);
    kill_log::credit(&mut state,loser,Some(winner),assistants.clone());
    // library/common/assist.lua: 300 + the streak term per assisting hero, no XP (the proximity XP
    // above covers it).
    let (assist_gold, assist_xp) = rules.map_or((state.config.hero_assist_gold, state.config.hero_assist_xp),
        |rules| (rules.hero_kill.assist_gold(victim_state.kill_streak, victim_state.deaths), 0));
    for player in assistants {
        let index=state.heroes.iter().position(|slot|slot.player_id==player).expect("validated roster");
        if credit_moba_player(world,&mut state,index,assist_gold,assist_xp) {
            state.heroes[index].assists=state.heroes[index].assists.saturating_add(1);
        }
    }
}

/// Brush exposure is not true sight and never creates an observing source.
/// Called only by admitted basic-attack paths, never by a submitted request.
pub(crate) fn record_brush_attack_reveal(world: &World, attacker: Entity, victim: Entity) {
    let Some(mut state)=world.try_fetch_mut::<MobaMatch>() else {return};
    record_brush_attack_reveal_in(world,&mut state,attacker,victim);
}

const BRUSH_ATTACK_REVEAL_DURATION:Fixed64=Fixed64::from_raw(2048);

fn record_brush_attack_reveal_in(world:&World,state:&mut MobaMatch,attacker:Entity,victim:Entity) {
    // A committed basic attack discloses only its attacker to the opposing
    // victim team, even outside normal vision. Hidden attacks grant no timer.
    if world.read_storage::<Pos>().get(attacker).is_none() {return;}
    let profile = world.read_storage::<crate::runtime::StealthProfile>()
        .get(attacker).map_or(0, |profile| profile.stealth_level);
    if world.try_fetch::<crate::runtime::BuffStore>().map_or(profile, |buffs|
        buffs.visible_stealth_level(attacker, profile)) != 0 { return; }
    let factions=world.read_storage::<Faction>();
    let (Some(source),Some(target))=(factions.get(attacker),factions.get(victim)) else {return};
    if target.team_id<=0 || source.team_id==target.team_id {return;}
    let properties=world.read_storage::<CProperty>();
    if [attacker,victim].iter().any(|entity| !world.entities().is_alive(*entity)
        || properties.get(*entity).is_none_or(|p|p.hp<=Fixed64::ZERO)) {return;}
    if state.phase!=MobaMatchPhase::Playing || world.try_fetch::<GamePause>().is_some_and(|pause|pause.is_paused) {return;}
    let expires=state.elapsed+BRUSH_ATTACK_REVEAL_DURATION;
    state.brush_attack_reveals.insert((entity_key(attacker),target.team_id as u32),BrushAttackReveal {attacker,expires});
}

impl MobaMatch {
    pub(crate) fn brush_reveal_teams(&self, attacker:Entity) -> impl Iterator<Item=u32> + '_ {
        let key=entity_key(attacker);
        self.brush_attack_reveals.range((key,0)..=(key,u32::MAX))
            .filter(|(_,reveal)|reveal.expires>self.elapsed)
            .map(|((_,team),_)|*team)
    }
}

/// [`MobaMatch::disclosed_unit_attack_states`] and [`MobaMatch::disclosed_npc_attack_ranges`] for one unit.
pub(crate) struct DisclosedNpcs<'a> {
    state: &'a MobaMatch,
    camps: std::collections::HashMap<Entity, &'a jungle::MobaJungleCamp>,
    protected: std::collections::HashSet<Entity>,
}

impl DisclosedNpcs<'_> {
    pub(crate) fn attackable(&self, target: Entity) -> bool {
        self.state.target_attackable_with(target, || self.protected.contains(&target))
    }

    fn unit(&self, entity: Entity) -> Option<&LaneUnit> {
        self.state.units.get(&entity_key(entity)).filter(|unit| unit.entity == entity
            && matches!(unit.role, LaneRole::Creep | LaneRole::Tower | LaneRole::NexusTower))
    }
    pub(crate) fn attack_state(&self, entity: Entity, paused: bool) -> Option<crate::runtime::attack_visual_state::AttackVisualState> {
        use crate::runtime::attack_visual_state::AttackVisualState;
        let playing = self.state.phase == MobaMatchPhase::Playing;
        if let Some(unit) = self.unit(entity) {
            return Some(if playing && unit.attack_sequence > 0 && unit.attack_remaining > Fixed64::ZERO {
                AttackVisualState { critical: false, sequence: unit.attack_sequence, phase: 2, paused,
                    elapsed_raw: (unit.attack_duration - unit.attack_remaining).max(Fixed64::ZERO).raw(), duration_raw: unit.attack_duration.raw() }
            } else { Default::default() });
        }
        self.camps.get(&entity).map(|body| if playing { body.attack_visual_state(paused) } else { Default::default() })
    }
    pub(crate) fn attack_range(&self, entity: Entity, body: Option<&Unit>, buffs: Option<&crate::runtime::BuffStore>, living: bool) -> Option<Fixed64> {
        let modified = |base| buffs.map_or(base, |buffs| crate::runtime::UnitStats::from_refs(buffs, false).final_attack_range(base, entity));
        if let Some(camp) = self.camps.get(&entity) {
            return Some(if living { modified(Fixed64::from_i32(camp.definition.attack_range)) } else { Fixed64::ZERO });
        }
        let unit = self.unit(entity)?;
        let base = body.map_or_else(|| Fixed64::from_i32(if unit.role.is_tower() { 650 } else { 140 }), |body| body.attack_range);
        Some(if !living { Fixed64::ZERO } else if unit.role == LaneRole::Creep { modified(base) } else { base })
    }
}

/// Authority-only protection signal. Basic attack windup is deliberate aggression;
/// damage-only signals never make area abilities trigger minion assistance.
pub(crate) fn record_moba_champion_aggression(world: &World, attacker: Entity, victim: Entity, minion_help: bool) {
    let Some(mut state) = world.try_fetch_mut::<MobaMatch>() else { return; };
    if state.phase != MobaMatchPhase::Playing || world.read_resource::<GamePause>().is_paused { return; }
    let Some(source) = state.heroes.iter().find(|s| s.entity == Some(attacker) && !s.lethal_pending) else { return; };
    let Some(target) = state.heroes.iter().find(|s| s.entity == Some(victim) && !s.lethal_pending) else { return; };
    if source.side == target.side { return; }
    let defender_team = target.side as u8;
    let victim_player=u64::from(target.player_id);
    let Some(victim_position) = world.read_storage::<Pos>().get(victim).map(|p|p.0) else { return; };
    let properties = world.read_storage::<CProperty>();
    if [attacker, victim].iter().any(|e| properties.get(*e).is_none_or(|p| p.hp <= Fixed64::ZERO)) { return; }
    let key = (entity_key(attacker),victim_player);
    let expires = state.elapsed + Fixed64::from_raw(2560);
    // Damage from the same attack cannot erase its already admitted minion help.
    let minion_expires=if minion_help {expires} else {state.champion_aggression.get(&key)
        .filter(|a|a.victim==victim).map_or(Fixed64::ZERO,|a|a.minion_expires)};
    let minion_help=minion_expires>state.elapsed;
    state.champion_aggression.insert(key, ChampionAggression { attacker, victim, expires, minion_help, minion_expires, defender_team, victim_position });
}

pub(crate) fn interrupt_moba_recall(world: &World, target: Entity) {
    if let Some(mut state) = world.try_fetch_mut::<MobaMatch>() {
        if let Some(slot) = state.heroes.iter_mut().find(|s| s.entity == Some(target)) { slot.recall = None; }
    }
}

/// Captures progression before the normal death outcome deletes the entity.
/// Duplicate death outcomes cannot schedule multiple respawns.
pub fn record_moba_death(world: &mut World, entity: Entity) {
    let Some(mut state) = world.remove::<MobaMatch>() else {
        return;
    };
    state.brush_attack_reveals.retain(|(source,_),_|*source!=entity_key(entity));
    for unit in state.units.values_mut() {unit.tower_focus.retire_target(entity);}
    jungle::death(world, &mut state, entity);
    summon_bounty::death(world, &mut state, entity);
    tower_plating::retire(world,&state,entity);
    if let Some(unit) = state.units.remove(&entity_key(entity)) {
        state.assist_ledger.retire(crate::runtime::canonical_entity_id(entity));
        let team = unit.team as usize;
        // One structured line per structure loss and hero death, for match summaries (E154).
        if matches!(unit.role, LaneRole::Tower | LaneRole::Inhibitor | LaneRole::NexusTower | LaneRole::Base) {
            log::info!("[match] structure_destroyed tick={} side={} role={:?} lane={}", world.read_resource::<Tick>().0, team, unit.role, unit.lane);
        }
        match unit.role {
            LaneRole::Hero => {
                let slot = state.heroes.iter_mut().find(|slot| slot.entity == Some(entity)).expect("tracked hero slot");
                slot.hero = world
                    .read_storage::<Hero>()
                    .get(entity)
                    .expect("dying hero")
                    .clone();
                slot.inventory = world
                    .read_storage::<Inventory>()
                    .get(entity)
                    .cloned()
                    .unwrap_or_default();
                slot.gold = world
                    .read_storage::<Gold>()
                    .get(entity)
                    .copied()
                    .unwrap_or_default();
                slot.entity = None;
                slot.input_scheme.neutralize();
                slot.recall = None;
                slot.deaths = slot.deaths.saturating_add(1);
                slot.kill_streak = 0;
                let retired_player = slot.player_id;
                log::info!("[match] hero_death tick={} player={} side={} deaths={}", world.read_resource::<Tick>().0, retired_player, team, slot.deaths);
                super::shop::retire_owner_shop_undo(world, retired_player);
                // The original game's respawn table by hero level, else the fixed delay; a showcase
                // stand-in at once (ShowcaseConfig::held_respawn).
                let respawn = ShowcaseConfig::held_respawn(&state.config, retired_player).map(|(delay, _)| delay)
                    .unwrap_or_else(|| state.config.game_rules.map_or(state.config.respawn_delay,
                        |rules| Fixed64::from_i32(rules.respawn_seconds(slot.hero.level).min(i32::MAX as u32) as i32)));
                slot.respawn_at = Some(state.elapsed + respawn);
                kill_log::death(&mut state,retired_player);
                fight_info::death(world,&state,retired_player);
                objective_buffs::retire_hero(&mut state,retired_player);
                personal_buffs::retire_hero(&mut state,retired_player);
                let statuses = super::status_scope::persisting(&world.read_resource::<crate::runtime::BuffStore>(), entity, state.elapsed);
                let inactive = super::ability_slots::inactive_abilities(&world.read_resource::<crate::runtime::BuffStore>(), entity);
                // The body keeps only its hero variables, readable until it goes (unit_var::retire).
                let kept = super::unit_var::retire(&mut world.write_resource::<crate::runtime::BuffStore>(), entity);
                if let Some(slot) = state.heroes.iter_mut().find(|s| s.player_id == retired_player) {
                    slot.hero_vars = kept;
                    slot.hero_statuses = statuses;
                    slot.retired_body = Some(entity);
                    slot.retired_inactive = inactive;
                }
                minion_aura::synchronize(world,&mut state);
            }
            LaneRole::Inhibitor | LaneRole::NexusTower => state.retire_base_structure(world, entity),
            LaneRole::Tower => {
                if !unit.last_hit_retired && state.phase==MobaMatchPhase::Playing
                    && !world.read_resource::<GamePause>().is_paused {
                    state.first_tower.observe(world.read_resource::<Tick>().0,entity_key(entity),None,BTreeSet::new());
                }
                for layers in [&mut state.lane_tower_layers, &mut state.lane_tower_partners] {
                    for layer in layers.get_mut(unit.lane).into_iter().flatten() {
                        if layer[team] == Some(entity) { layer[team] = None; }
                    }
                }
                state.refresh_lane_towers(unit.lane, team);
            }
            LaneRole::Base => state.bases[team] = None,
            LaneRole::Creep => {
                if state.phase == MobaMatchPhase::Playing
                    && !world.read_resource::<GamePause>().is_paused
                    && world.read_storage::<CProperty>().get(entity).is_some_and(|p| p.hp <= Fixed64::ZERO)
                {
                    let origin = world.read_storage::<Pos>().get(entity).map(|p| p.0);
                    // Original rules (E187): XP by minion type, each hero in range the whole share.
                    if let (Some(rules), Some(origin)) = (state.config.game_rules, origin) {
                        original_rewards::lane_minion_death_xp(world, &state, &rules, entity, team, origin);
                    } else if let Some(origin) = origin {
                        let radius = Fixed64::from_i32(state.config.lane_xp_radius as i32);
                        let recipients: Vec<_> = state.heroes.iter().filter(|slot|
                            slot.side != team && !slot.lethal_pending).filter_map(|slot| slot.entity)
                            .filter(|hero| world.entities().is_alive(*hero)
                                && world.read_storage::<CProperty>().get(*hero).is_some_and(|p| p.hp > Fixed64::ZERO)
                                && world.read_storage::<Pos>().get(*hero).is_some_and(|p|
                                    (p.0 - origin).length_squared() <= radius * radius))
                            .collect();
                        if !recipients.is_empty() {
                            // Equal floor shares, no iteration-order remainder bonus.
                            let share = state.config.scale_hero_xp(state.config.lane_creep_xp) / recipients.len() as u32;
                            for hero in recipients { award_live_moba_xp(world, hero, share, state.config.game_rules.as_ref()); }
                        }
                    }
                }
            }
        }
    }
    world.insert(state);
}

/// Checked at the damage boundary, not only by AI. A client cannot bypass the
/// tower prerequisite by issuing a direct attack/skill on the base.
pub(crate) fn capture_projectile_origin(world:&World,source:Entity)->Option<ProjectileOrigin> {
    if !world.entities().is_alive(source) {return None;}
    let state=world.try_fetch::<MobaMatch>();
    let credit=state.as_deref().and_then(|state|jungle_credit::resolve(world,state,Some(source)));
    Some(ProjectileOrigin {source,script_attack:false,attack_missed:false,normal_attack:false,attack_critical:false,attack_lifesteal:Fixed64::ZERO,launch_position:world.read_storage::<Pos>().get(source).map(|p|p.0),
        credit_team:credit.and_then(|c|state.as_deref().map(|state|state.config.teams[c.side])),
        credit_player:credit.and_then(|c|c.player), script:ProjectileScriptSource::capture(world,source)})
}

pub fn moba_damage_from_allowed(world:&World,source:Option<Entity>,target:Entity)->bool {
    moba_damage_allowed(world,target) && jungle::damage_allowed(world,source,target)
}

#[test]
fn compiled_base_policy_and_legacy_all_lane_policy_are_distinct() {
    let (_world,hero)=stop_command_world();
    let mut state=stop_command_match(hero,MobaMatchPhase::Playing);
    state.lane_tower_layers=vec![vec![[Some(hero),None]],vec![[Some(hero),Some(hero)]]];
    state.config.map_id=Some("three_lane_training".into());
    assert!(state.base_unlocked(1));assert!(!state.base_unlocked(0));assert!(!state.base_unlocked(2));
    state.config.map_id=None;
    assert!(!state.base_unlocked(1));
    state.lane_tower_layers[1][0][1]=None;
    assert!(state.base_unlocked(1));assert!(!state.base_unlocked(0));
}

pub fn moba_damage_allowed(world: &World, target: Entity) -> bool {
    if let Some(state) = world.try_fetch::<MobaMatch>() {
        // The live match wins over a disclosed gate. Filtered worlds without a
        // match continue into the gate below; legacy worlds with neither stay open.
        return state.current_match_target_attackable(target);
    }
    if let Some(gate) = world.try_fetch::<crate::runtime::filtered_specs::DisclosedAttackabilityGate>() {
        return gate.allows(target);
    }
    true
}

/// Synchronize settled buffs before script admission, including their expiry.
/// Both server and headless drivers use the shared script dispatcher. Never
/// invent a managed pool, apply to unrelated heroes, or mutate inactive matches.
pub fn refresh_moba_mana_capacities(world:&mut World) {
    let Some(state)=world.try_fetch::<MobaMatch>() else {return;};
    if !state.config.mana_enabled || state.phase!=MobaMatchPhase::Playing
        || state.pending_income_delta_raw<=0 || world.read_resource::<GamePause>().is_paused {return;}
    let properties=world.read_storage::<CProperty>();
    let buffs=world.read_resource::<crate::runtime::BuffStore>();
    let mut heroes=world.write_storage::<Hero>();
    for slot in &state.heroes {
        let Some(entity)=slot.entity.filter(|_|!slot.lethal_pending) else {continue;};
        if !properties.get(entity).is_some_and(|p|p.hp>Fixed64::ZERO) {continue;}
        if let Some(hero)=heroes.get_mut(entity) {refresh_managed_moba_capacity(hero,&buffs,entity);}
    }
}

fn refresh_managed_moba_capacity(hero:&mut Hero,buffs:&crate::runtime::BuffStore,entity:Entity) {
    let base=hero.moba_mana_capacity().expect("validated MOBA mana capacity");
    let maximum=crate::runtime::UnitStats::from_refs(buffs,false)
        .checked_mana_capacity(base,entity).unwrap_or(base);
    if let Some(pool)=&mut hero.mana_pool {
        pool.set_maximum(maximum).expect("checked MOBA mana capacity");
    }
}

/// Commit hook. Both destroyed bases in the same tick produce a draw.
/// The committed attack clock (elapsed, sequence, phase) of one attacker after
/// this tick's step, for every team whose policy discloses it.
fn emit_committed_attack(world: &World, tick: u64, entity: Entity, attack: &TAttack) {
    let source = crate::runtime::canonical_entity_id(entity);
    world
        .read_resource::<crate::runtime::ObservableFactBuffer>()
        .emit(crate::runtime::OrderedFact {
            key: crate::runtime::FactOrderingKey {
                tick,
                phase: crate::runtime::FactPhase::PostStep,
                canonical_source_order: source,
                local_ordinal: 0,
                fact_kind: crate::runtime::FactKind::CommittedAttack,
            },
            audience: crate::runtime::FactAudience::VisibilityPolicy(
                omb_script_abi::types::projection_policy_ids::HERO_ABILITY.into(),
            ),
            fact: crate::runtime::ObservableFact::CommittedAttack {
                source,
                elapsed_raw: attack.asd_count.raw(),
                sequence: attack.attack_seq,
                phase: match attack.attack_phase {
                    AttackSequencePhase::Idle => 0,
                    AttackSequencePhase::Windup => 1,
                    AttackSequencePhase::Backswing => 2,
                },
            },
        })
        .expect("valid disclosed attack clock");
}

pub fn finish_moba_match_tick(world: &mut World) {
    { let _lap = crate::runtime::span_probe::span("mf.rules"); finish_moba_match_rules(world); }
    // Last, after every HP change of the tick (E551).
    if world.try_fetch::<MobaMatch>().is_some() {
        { let _lap = crate::runtime::span_probe::span("mf.vitals"); super::game_processor::emit_changed_vitals(world); super::damage_types::emit(world); super::battle_log::emit(world); }
        super::cheats::keep(world);
        super::game_processor::emit_failed_cast_cooldowns(world);
        let _lap = crate::runtime::span_probe::span("mf.moved");
        emit_moved_lane_units(world);
    }
}

/// How wide a lane creep takes itself to be among its own. Reach and aim do not read it.
const CREEP_BODY_RADIUS: i32 = 24;

/// The position each lane unit's last movement fact committed (E580).
#[derive(Default)]
pub struct CommittedLanePoses(pub super::fast_hash::FastMap<Entity, Vec2>);

/// The lane units whose position at the end of the tick is not the one their last movement fact
/// committed, with that position (and the record brought up to date). A replica never steps a
/// lane or camp creep (filtered_specs `CreepWave`): it holds the creep where the facts put it.
fn moved_lane_units(committed: &mut CommittedLanePoses, alive: impl Fn(Entity) -> bool,
    now: impl IntoIterator<Item = (Entity, Vec2)>) -> Vec<(Entity, Vec2)> {
    committed.0.retain(|entity, _| alive(*entity));
    let mut moved: Vec<(Entity, Vec2)> = now.into_iter().filter(|(entity, pos)| committed.0.get(entity) != Some(pos)).collect();
    moved.sort_by_key(|(entity, _)| (entity.id(), entity.gen().id()));
    moved.dedup_by_key(|(entity, _)| *entity);
    for (entity, pos) in &moved { committed.0.insert(*entity, *pos); }
    moved
}

/// E580: a lane unit moved after its movement fact this tick (a script's set_pos, a blink
/// landing, any other writer) gets its committed pose now, like a summon's, so every replica
/// that discloses it ends the tick where the authority has it. Only moved units send one.
fn emit_moved_lane_units(world: &mut World) {
    if !world.has_value::<CommittedLanePoses>() { world.insert(CommittedLanePoses::default()); }
    let tick = world.read_resource::<Tick>().0;
    let moved: Vec<_> = {
        let state = world.read_resource::<MobaMatch>();
        let entities = world.entities();
        let positions = world.read_storage::<Pos>();
        let facings = world.read_storage::<Facing>();
        let (summons, heroes) = (world.read_storage::<SummonedUnit>(), world.read_storage::<Hero>());
        let mut committed = world.write_resource::<CommittedLanePoses>();
        // heroes and summons already end every tick with their committed pose
        // jungle camp NPCs too (E584): replicas step them no more than lane creeps
        let mut camps = Vec::new();
        fn camp_entities(camp: &jungle::MobaJungleCamp, out: &mut Vec<Entity>) {
            out.extend(camp.entity);
            for member in &camp.members { camp_entities(member, out); }
        }
        for camp in &state.jungle_camps { camp_entities(camp, &mut camps); }
        let now = state.units.values().map(|unit| unit.entity).chain(camps)
            .filter(|entity| summons.get(*entity).is_none() && heroes.get(*entity).is_none())
            .filter_map(|entity| positions.get(entity).map(|pos| (entity, pos.0)));
        moved_lane_units(&mut committed, |entity| entities.is_alive(entity), now).into_iter()
            .map(|(entity, pos)| (entity, pos, facings.get(entity).map(|facing| facing.0.ticks()))).collect()
    };
    for (entity, pos, facing_ticks) in moved {
        let source = crate::runtime::canonical_entity_id(entity);
        world.read_resource::<crate::runtime::ObservableFactBuffer>()
            .emit(crate::runtime::OrderedFact {
                key: crate::runtime::FactOrderingKey { tick, phase: crate::runtime::FactPhase::PostStep,
                    canonical_source_order: source, local_ordinal: 0, fact_kind: crate::runtime::FactKind::Movement },
                audience: crate::runtime::FactAudience::VisibilityPolicy(
                    omb_script_abi::types::projection_policy_ids::MOVEMENT.into()),
                fact: crate::runtime::ObservableFact::Movement { source, x_mm: pos.x.raw(), y_mm: pos.y.raw(), facing_ticks },
            })
            .expect("valid committed lane pose");
    }
}

fn finish_moba_match_rules(world: &mut World) {
    super::recovery_channel::finish_tick(world);
    let tick = world.read_resource::<Tick>().0;
    if world.try_fetch::<MobaMatch>().is_some() {
        super::cast_windup::anchor_started_windups(world);
        super::cast_windup::synchronize_preparation(world);
        super::summoner_world::emit_committed_summoner_facts(world);
        emit_incoming_damage_observations(world, tick);
    }
    let Some(mut state) = world.try_fetch_mut::<MobaMatch>() else {
        return;
    };
    if state.phase != MobaMatchPhase::Playing {
        drop(state);
        jungle::synchronize_returning(world);
        emit_structure_observations(world,tick);
        return;
    }
    if !world.read_resource::<GamePause>().is_paused {
        for side in 0..state.heroes.len() {
            let team = state.heroes[side].side;
            let Some((origin, deadline)) = state.heroes[side].recall else { continue; };
            let valid = state.heroes[side].entity.filter(|entity| {
                world.read_storage::<CProperty>().get(*entity).is_some_and(|p| p.hp > Fixed64::ZERO)
                    && world.read_storage::<Pos>().get(*entity).is_some_and(|p| p.0 == origin)
                    // Check after outcomes, before testing the completion deadline.
                    // Damage-free control arriving on the final tick must still cancel.
                    && !recall_control_blocked(&world.read_resource::<crate::runtime::ability_runtime::BuffStore>(),*entity)
            });
            if valid.is_none() || state.bases[team].is_none() {
                state.heroes[side].recall = None;
            } else if state.elapsed >= deadline {
                let base = state.bases[team].unwrap();
                // The fountain on a map that authors one (E187), else the base.
                let destination = state.authored_fountain(team)
                    .unwrap_or_else(|| world.read_storage::<Pos>().get(base).expect("base position").0);
                world.write_storage::<Pos>().get_mut(valid.unwrap()).expect("hero position").0 = destination;
                state.heroes[side].recall = None;
            }
        }
    }
    // Commit once, after gameplay; replicas receive the settled owner economy
    // rather than independently predicting income or mutating private timers.
    first_tower::settle(world,&mut state);
    first_kill::settle(world,&mut state);
    objective_notice::settle(world,&mut state);
    objective_comeback::settle(world,&mut state);
    let delta = std::mem::take(&mut state.pending_income_delta_raw);
    // Public home geometry and living authority state; shared by HP and mana.
    // Compute once after combat/recall, never inside the owner-side planner.
    let mut home_recovery = HashSet::new();
    if state.config.base_recovery_enabled && delta > 0 {
        let positions=world.read_storage::<Pos>();
        let properties=world.read_storage::<CProperty>();
        let radius=Fixed64::from_i32(omoba_template_ids::MOBA_BASE_RECOVERY_RADIUS as i32);
        for slot in &state.heroes {
            let Some(entity)=slot.entity.filter(|_|!slot.lethal_pending) else {continue;};
            let Some(base)=state.bases[slot.side] else {continue;};
            if !properties.get(base).is_some_and(|p|p.hp>Fixed64::ZERO)
                || !properties.get(entity).is_some_and(|p|p.hp>Fixed64::ZERO) {continue;}
            let (Some(own),Some(base))=(positions.get(entity),positions.get(base)) else {continue;};
            // Around the fountain on a map that authors one (E187), else around the base.
            let home=state.authored_fountain(slot.side).unwrap_or(base.0);
            if (own.0-home).length_squared()<=radius*radius {home_recovery.insert(entity);}
        }
    }
    if state.config.mana_enabled && delta > 0 {
        let properties = world.read_storage::<CProperty>();
        let buffs = world.read_resource::<crate::runtime::BuffStore>();
        let mut heroes = world.write_storage::<Hero>();
        let rate = Fixed64::from_i32(omoba_template_ids::MOBA_MANA_REGEN_PER_SECOND as i32);
        for slot in &state.heroes {
            let Some(entity) = slot.entity.filter(|_| !slot.lethal_pending) else { continue; };
            if !properties.get(entity).is_some_and(|p| p.hp > Fixed64::ZERO) { continue; }
            let Some(hero) = heroes.get_mut(entity) else { continue; };
            refresh_managed_moba_capacity(hero,&buffs,entity);
            if let Some(pool) = &mut hero.mana_pool {
                let base_rate=if home_recovery.contains(&entity) {
                    Fixed64::from_i32(omoba_template_ids::MOBA_BASE_RECOVERY_MANA_PER_SECOND as i32)
                } else {Fixed64::ZERO};
                // Combine rates before applying dt so one remainder carries
                // both contributions and a full pool cannot retain stale credit.
                // Natural regen plus the per-second share of max mana and its amplification (rules::regen).
                let natural=super::rules::regen::mana_per_second(&crate::runtime::UnitStats::from_refs(&buffs,false),rate,pool.maximum(),entity);
                let combined=i128::from(natural.raw())+i128::from(base_rate.raw());
                // Buff overflow cannot panic or wrap into a giant refill.
                let combined=i64::try_from(combined).map(Fixed64::from_raw).unwrap_or(base_rate);
                pool.regenerate(combined, Fixed64::from_raw(delta)).expect("nonnegative active time and rate");
            }
        }
    }
    // Summons with mana (unit_mana): their own rate plus mana regen buffs.
    if state.config.mana_enabled && delta > 0 {
        super::unit_mana::regenerate(world, Fixed64::from_raw(delta));
    }
    // Authoritative post-combat settlement, never executed by a Bot or replica.
    // Use the same active-time delta as income; warmup/pause cannot heal.
    if state.config.base_recovery_enabled && delta>0 {
        let mut properties=world.write_storage::<CProperty>();
        let amount=i128::from(delta)*i128::from(omoba_template_ids::MOBA_BASE_RECOVERY_HP_PER_SECOND);
        for slot in &state.heroes {
            let Some(entity)=slot.entity.filter(|entity|home_recovery.contains(entity)) else {continue;};
            let Some(health)=properties.get_mut(entity).filter(|p|p.hp>Fixed64::ZERO && p.mhp>Fixed64::ZERO) else {continue;};
            health.hp=Fixed64::from_raw((i128::from(health.hp.raw())+amount)
                .min(i128::from(health.mhp.raw())) as i64);
        }
    }
    let accrued = i128::from(state.income_remainder_raw) + i128::from(delta);
    let seconds = accrued / i128::from(omoba_sim::fixed::SCALE);
    state.income_remainder_raw = (accrued % i128::from(omoba_sim::fixed::SCALE)) as i64;
    // The game rules' schedule replaces the flat per-second income.
    let per_second = if state.config.game_rules.is_some() { 0 } else { state.config.passive_gold_per_second };
    let mut award = (seconds * i128::from(per_second))
        .min(i128::from(i32::MAX)) as i32;
    // The original game's schedule: from a start time, a fixed amount each interval, plus a
    // periodic grant (game_rules.lua), counted on playing time (after warmup).
    if let (Some(rules), true) = (state.config.game_rules, delta > 0) {
        let after = i128::from((state.elapsed - state.config.warmup).raw());
        let before = after - i128::from(delta);
        let scheduled = |start: u32, interval: u32, amount: u32| {
            let scale = i128::from(omoba_sim::fixed::SCALE);
            let (start, interval) = (i128::from(start) * scale, i128::from(interval.max(1)) * scale);
            let reached = |t: i128| if t < start { 0 } else { (t - start) / interval + 1 };
            (reached(after) - reached(before.max(0))).max(0) * i128::from(amount)
        };
        let extra = scheduled(rules.gold_passive_start_seconds, rules.gold_passive_interval_seconds, rules.gold_passive_amount)
            + scheduled(rules.gold_periodic_interval_seconds, rules.gold_periodic_interval_seconds, rules.gold_periodic_amount);
        award = (i128::from(award) + extra).min(i128::from(i32::MAX)) as i32;
    }
    if award > 0 {
        for index in 0..state.heroes.len() {
            credit_moba_player(world,&mut state,index,award as u32,0);
        }
    }
    // Hero movement can finish before the final turn/attack phase. Publish the
    // committed visible pose, not an intermediate system pose or private target.
    let positions = world.read_storage::<Pos>();
    let facings = world.read_storage::<Facing>();
    let attacks = world.read_storage::<TAttack>();
    for hero in &state.heroes {
        if let Some(entity) = hero.entity {
            let source = crate::runtime::canonical_entity_id(entity);
            let economy =
                crate::runtime::native::economy_projection::CommittedEconomyState::capture(
                    *world
                        .read_storage::<Gold>()
                        .get(entity)
                        .expect("MOBA hero gold"),
                    world
                        .read_storage::<Inventory>()
                        .get(entity)
                        .expect("MOBA hero inventory"),
                    *world
                        .read_storage::<ItemEffects>()
                        .get(entity)
                        .expect("MOBA item effects"),
                )
                .expect("valid MOBA economy state");
            let team = state.config.teams[hero.side];
            world
                .read_resource::<crate::runtime::ObservableFactBuffer>()
                .emit(crate::runtime::OrderedFact {
                    key: crate::runtime::FactOrderingKey {
                        tick,
                        phase: crate::runtime::FactPhase::PostStep,
                        canonical_source_order: source,
                        local_ordinal: 0,
                        fact_kind: crate::runtime::FactKind::CommittedEconomy,
                    },
                    audience: crate::runtime::FactAudience::Team(team),
                    fact: crate::runtime::ObservableFact::CommittedEconomy {
                        source,
                        state: economy,
                    },
                })
                .expect("valid owner-team economy settlement");
            if let (Some(property), Some(attack)) = (
                world.read_storage::<CProperty>().get(entity),
                attacks.get(entity),
            ) {
                world
                    .read_resource::<crate::runtime::ObservableFactBuffer>()
                    .emit(crate::runtime::OrderedFact {
                        key: crate::runtime::FactOrderingKey {
                            tick,
                            phase: crate::runtime::FactPhase::PostStep,
                            canonical_source_order: source,
                            local_ordinal: 0,
                            fact_kind: crate::runtime::FactKind::CommittedEquipmentStats,
                        },
                        audience: crate::runtime::FactAudience::VisibilityPolicy(
                            omb_script_abi::types::projection_policy_ids::HERO_ABILITY.into(),
                        ),
                        fact: crate::runtime::ObservableFact::CommittedEquipmentStats {
                            source,
                            hp_raw: property.hp.raw(),
                            max_hp_raw: property.mhp.raw(),
                            speed_raw: property.msd.raw(),
                            armor_raw: property.def_physic.raw(),
                            attack_raw: attack.atk_physic.clone().val().raw(),
                        },
                    })
                    .expect("valid visible equipment stats");
            }
            // The derived attributes every team that sees the hero can show, without its items (E374).
            if let Some(hero) = world.read_storage::<Hero>().get(entity) {
                let [strength, agility, intelligence] = hero.attribute_totals;
                world
                    .read_resource::<crate::runtime::ObservableFactBuffer>()
                    .emit(crate::runtime::OrderedFact {
                        key: crate::runtime::FactOrderingKey {
                            tick,
                            phase: crate::runtime::FactPhase::PostStep,
                            canonical_source_order: source,
                            local_ordinal: 0,
                            fact_kind: crate::runtime::FactKind::CommittedAttributes,
                        },
                        audience: crate::runtime::FactAudience::VisibilityPolicy(
                            omb_script_abi::types::projection_policy_ids::HERO_ABILITY.into(),
                        ),
                        fact: crate::runtime::ObservableFact::CommittedAttributes {
                            source,
                            strength_raw: strength.raw(),
                            agility_raw: agility.raw(),
                            intelligence_raw: intelligence.raw(),
                            attribute_hp_raw: hero.attribute_hp.raw(),
                            base: [hero.strength, hero.agility, hero.intelligence],
                        },
                    })
                    .expect("valid visible attributes");
            }
            if let Some(progression) = world.read_storage::<Hero>().get(entity) {
                let source = crate::runtime::canonical_entity_id(entity);
                world
                    .read_resource::<crate::runtime::ObservableFactBuffer>()
                    .emit(crate::runtime::OrderedFact {
                        key: crate::runtime::FactOrderingKey {
                            tick,
                            phase: crate::runtime::FactPhase::PostStep,
                            canonical_source_order: source,
                            local_ordinal: 0,
                            fact_kind: crate::runtime::FactKind::CommittedProgression,
                        },
                        audience: crate::runtime::FactAudience::VisibilityPolicy(
                            omb_script_abi::types::projection_policy_ids::HERO_ABILITY.into(),
                        ),
                        fact: crate::runtime::ObservableFact::CommittedProgression {
                            source,
                            level: progression.level,
                            experience: progression.experience,
                            experience_to_next: progression.experience_to_next,
                            skill_points: progression.skill_points,
                        },
                    })
                    .expect("valid disclosed hero progression");
                // Four ranks (16 bytes) for every Q-R hero; a fifth only for a hero with the extra slot.
                let ranks = (0..progression.abilities.len().clamp(LEGACY_HERO_ABILITY_SLOTS, HERO_ABILITY_SLOTS))
                    .map(|slot| progression.abilities.get(slot).map_or(0, |id| progression.get_ability_level(id))).collect();
                world.read_resource::<crate::runtime::ObservableFactBuffer>()
                    .emit(crate::runtime::OrderedFact {
                        key: crate::runtime::FactOrderingKey {tick,
                            phase:crate::runtime::FactPhase::PostStep,canonical_source_order:source,
                            local_ordinal:0,fact_kind:crate::runtime::FactKind::CommittedAbilityRanks},
                        audience:crate::runtime::FactAudience::VisibilityPolicy(
                            omb_script_abi::types::projection_policy_ids::HERO_ABILITY.into()),
                        fact:crate::runtime::ObservableFact::CommittedAbilityRanks {source,ranks},
                    }).expect("valid disclosed ability ranks");
                // The ability in each slot, the same slots as the ranks (E401: swap_abilities).
                let abilities = (0..progression.abilities.len().clamp(LEGACY_HERO_ABILITY_SLOTS, HERO_ABILITY_SLOTS))
                    .map(|slot| progression.abilities.get(slot).and_then(|id| omoba_template_ids::ability_by_name(id)).map_or(0, |id| id.raw()))
                    .collect();
                world.read_resource::<crate::runtime::ObservableFactBuffer>()
                    .emit(crate::runtime::OrderedFact {
                        key: crate::runtime::FactOrderingKey {tick,
                            phase:crate::runtime::FactPhase::PostStep,canonical_source_order:source,
                            local_ordinal:0,fact_kind:crate::runtime::FactKind::CommittedAbilitySlots},
                        audience:crate::runtime::FactAudience::VisibilityPolicy(
                            omb_script_abi::types::projection_policy_ids::HERO_ABILITY.into()),
                        fact:crate::runtime::ObservableFact::CommittedAbilitySlots {source,abilities},
                    }).expect("valid disclosed ability slots");
                // Legacy matches must not receive unknown committed fact 26.
                if state.config.mana_enabled || progression.mana_pool.is_some() {
                    world.read_resource::<crate::runtime::ObservableFactBuffer>()
                        .emit(crate::runtime::OrderedFact {
                            key: crate::runtime::FactOrderingKey { tick,
                                phase: crate::runtime::FactPhase::PostStep, canonical_source_order: source,
                                local_ordinal: 0, fact_kind: crate::runtime::FactKind::CommittedMana },
                            audience: crate::runtime::FactAudience::VisibilityPolicy(
                                omb_script_abi::types::projection_policy_ids::HERO_ABILITY.into()),
                            fact: crate::runtime::ObservableFact::CommittedMana { source,
                                state: crate::runtime::ability_runtime::CommittedManaState(progression.mana_pool.clone()) },
                        }).expect("valid disclosed mana state");
                }
            }
            if let Some(attack) = attacks.get(entity) {
                emit_committed_attack(world, tick, entity, attack);
            }
            if let Some(pos) = positions.get(entity) {
                let source = crate::runtime::canonical_entity_id(entity);
                world
                    .read_resource::<crate::runtime::ObservableFactBuffer>()
                    .emit(crate::runtime::OrderedFact {
                        key: crate::runtime::FactOrderingKey {
                            tick,
                            phase: crate::runtime::FactPhase::PostStep,
                            canonical_source_order: source,
                            local_ordinal: 0,
                            fact_kind: crate::runtime::FactKind::Movement,
                        },
                        audience: crate::runtime::FactAudience::VisibilityPolicy(
                            omb_script_abi::types::projection_policy_ids::MOVEMENT.into(),
                        ),
                        fact: crate::runtime::ObservableFact::Movement {
                            source,
                            x_mm: pos.0.x.raw(),
                            y_mm: pos.0.y.raw(),
                            facing_ticks: facings.get(entity).map(|facing| facing.0.ticks()),
                        },
                    })
                    .expect("valid committed visible hero pose");
            }
        }
    }
    // Summons too (split39): a script turns one toward an enemy after this tick's
    // movement, and the owner team's replica cannot predict an enemy's new order.
    // The committed pose (position and facing) is the authority's; every replica
    // that discloses the summon adopts it after its step.
    {
        use specs::Join;
        let summons = world.read_storage::<SummonedUnit>();
        for (entity, _, pos) in (&world.entities(), &summons, &positions).join() {
            let source = crate::runtime::canonical_entity_id(entity);
            world.read_resource::<crate::runtime::ObservableFactBuffer>()
                .emit(crate::runtime::OrderedFact {
                    key: crate::runtime::FactOrderingKey { tick, phase: crate::runtime::FactPhase::PostStep,
                        canonical_source_order: source, local_ordinal: 0, fact_kind: crate::runtime::FactKind::Movement },
                    audience: crate::runtime::FactAudience::VisibilityPolicy(
                        omb_script_abi::types::projection_policy_ids::MOVEMENT.into()),
                    fact: crate::runtime::ObservableFact::Movement { source, x_mm: pos.0.x.raw(), y_mm: pos.0.y.raw(),
                        facing_ticks: facings.get(entity).map(|facing| facing.0.ticks()) },
                })
                .expect("valid committed visible summon pose");
        }
    }
    // A summon's mana (unit_mana), like a hero's: the authority regenerates it and enemy scripts
    // burn it, so every replica that discloses the summon adopts the committed pool.
    if super::unit_mana::registered(world) {
        use specs::Join;
        let manas = world.read_storage::<super::unit_mana::UnitMana>();
        for (entity, mana) in (&world.entities(), &manas).join() {
            let source = crate::runtime::canonical_entity_id(entity);
            world.read_resource::<crate::runtime::ObservableFactBuffer>()
                .emit(crate::runtime::OrderedFact {
                    key: crate::runtime::FactOrderingKey { tick, phase: crate::runtime::FactPhase::PostStep,
                        canonical_source_order: source, local_ordinal: 0, fact_kind: crate::runtime::FactKind::CommittedMana },
                    audience: crate::runtime::FactAudience::VisibilityPolicy(
                        omb_script_abi::types::projection_policy_ids::HERO_ABILITY.into()),
                    fact: crate::runtime::ObservableFact::CommittedMana { source,
                        state: crate::runtime::ability_runtime::CommittedManaState(Some(mana.pool.clone())) },
                })
                .expect("valid disclosed summon mana state");
        }
    }
    // Every other attacker too (E083): an attack clock advances only while a
    // target is in range, and a replica decides that against its prediction of
    // enemy positions (the enemy's orders are never sent to it). A summon whose
    // enemy stood at the edge of its range therefore counted differently. The
    // authority's committed clock is published after the step, like a hero's,
    // so every replica that discloses the attacker adopts it.
    {
        use specs::Join;
        let heroes: std::collections::BTreeSet<Entity> = state.heroes.iter().filter_map(|hero| hero.entity).collect();
        for (entity, attack) in (&world.entities(), &attacks).join() {
            if !heroes.contains(&entity) {
                emit_committed_attack(world, tick, entity, attack);
            }
        }
    }
    drop(positions);
    drop(facings);
    drop(attacks);
    // A passed surrender vote (E187, surrender.lua:98-106 -> :147-193 kills the conceding
    // side's base) ends the match through this same finish. It was committed before this
    // tick's combat, so it decides before a base that fell in the same tick.
    let winner = surrender::conceded_winner(world, &state).or(match state.bases {
        [None, None] => Some(None),
        [None, Some(_)] => Some(Some(1)),
        [Some(_), None] => Some(Some(0)),
        _ => None,
    });
    if let Some(winner) = winner {
        state.phase = MobaMatchPhase::Finished { winner, tick };
        super::cast_windup::clear_preparation(world);
        objective_comeback::begin(world,&mut state);
        objective_notice::settle(world,&mut state);
        tower_plating::synchronize(world,&state,Fixed64::ZERO);
        objective_buffs::synchronize(world,&mut state,Fixed64::ZERO);
        personal_buffs::synchronize(world,&mut state,Fixed64::ZERO);
    }
    emit_owner_economy(world, &state, crate::runtime::FactPhase::PostStep);
    emit_owner_score(world, &state, crate::runtime::FactPhase::PostStep);
    emit_recall_state(world, &state, crate::runtime::FactPhase::PostStep);
    super::cast_windup::emit_progress(world,&state);
    if let Some(winner) = winner {
        state.phase = MobaMatchPhase::Finished { winner, tick };
        log::info!("[match] finished tick={} winner_side={:?}", tick, winner);
        let winner_team = winner.map(|side| state.config.teams[side as usize]);
        let records = super::ward_world::take_ward_records(&mut state);
        drop(state);
        super::ward_world::destroy_ward_records(world, &records);
        world
            .read_resource::<crate::runtime::ObservableFactBuffer>()
            .emit(crate::runtime::OrderedFact {
                key: crate::runtime::FactOrderingKey {
                    tick,
                    phase: crate::runtime::FactPhase::PostStep,
                    canonical_source_order: 0,
                    local_ordinal: 0,
                    fact_kind: crate::runtime::FactKind::Terminal,
                },
                audience: crate::runtime::FactAudience::AllPlayers,
                fact: crate::runtime::ObservableFact::Terminal {
                    result_code: if winner_team.is_some() { 1 } else { 2 },
                    winning_team: winner_team,
                },
            })
            .expect("valid public match terminal");
        world
            .write_resource::<crate::runtime::RuntimeEvents>()
            .push(
                crate::runtime::RuntimeEvent::new(
                    "game.end",
                    "game",
                    "end",
                    serde_json::json!({"winner_team": winner_team, "tick": tick}),
                )
                .with_broadcast(crate::runtime::RuntimeBroadcast::All),
            );
    } else {
        drop(state);
    }
    jungle::synchronize_returning(world);
    emit_structure_observations(world,tick);
}

/// Absolute, change-only public aggregate. Capture after gameplay, before the
/// fact barrier; visibility policy owns disclosure and hide/reveal handling.
#[derive(Default)]
struct IncomingDamageObservationCache(super::observed::Observed<i64>);

#[derive(Default)]
struct StructureObservationCache(BTreeMap<u64,[u8;2]>);

fn emit_structure_observations(world:&mut World,tick:u64) {
    use crate::runtime::{FactAudience, FactKind, FactOrderingKey, FactPhase, ObservableFact, OrderedFact};
    if world.try_fetch::<StructureObservationCache>().is_none() {
        world.insert(StructureObservationCache::default());
    }
    let next=world.read_resource::<MobaMatch>().disclosed_structure_states();
    let mut cache=world.write_resource::<StructureObservationCache>();
    for (&source,&state) in &next {
        if cache.0.get(&source)==Some(&state) {continue;}
        world.read_resource::<crate::runtime::ObservableFactBuffer>().emit(OrderedFact {
            key:FactOrderingKey {tick,phase:FactPhase::PostStep,canonical_source_order:source,
                local_ordinal:0,fact_kind:FactKind::CommittedStructure},
            audience:FactAudience::VisibilityPolicy(omb_script_abi::types::projection_policy_ids::HERO_ABILITY.into()),
            fact:ObservableFact::CommittedStructure {source,state},
        }).expect("valid structure observation");
    }
    cache.0=next;
}

fn emit_incoming_damage_observations(world: &mut World, tick: u64) {
    use specs::Join;
    use crate::runtime::{FactAudience, FactKind, FactOrderingKey, FactPhase, ObservableFact, OrderedFact};
    if world.try_fetch::<IncomingDamageObservationCache>().is_none() {
        world.insert(IncomingDamageObservationCache::default());
    }
    let mut cache = world.write_resource::<IncomingDamageObservationCache>();
    let mut changed = Vec::new();
    {
        let entities = world.entities();
        let properties = world.read_storage::<CProperty>();
        let positions = world.read_storage::<Pos>();
        let buffs = world.read_resource::<crate::runtime::BuffStore>();
        cache.0.observe((&entities,&properties,&positions).join().map(|(entity,_,_)|
            (entity,crate::runtime::ability_runtime::unit_stats::damage_taken_bonus(&buffs,entity).raw())),
            |entity,last,now| if last!=Some(now) {changed.push((crate::runtime::canonical_entity_id(entity),*now));});
    }
    for (source,bonus_raw) in changed {
        world.read_resource::<crate::runtime::ObservableFactBuffer>().emit(OrderedFact {
            key:FactOrderingKey {tick,phase:FactPhase::PostStep,canonical_source_order:source,
                local_ordinal:0,fact_kind:FactKind::CommittedIncomingDamage},
            audience:FactAudience::VisibilityPolicy(omb_script_abi::types::projection_policy_ids::HERO_ABILITY.into()),
            fact:ObservableFact::CommittedIncomingDamage {source,bonus_raw},
        }).expect("valid incoming damage observation");
    }
}

/// Canonical trace digest for the lane rules and their live ECS combat state.
/// This is a replay diagnostic, not the selective-replica wire hash.
impl MobaMatch {
    /// A status of a dead hero's body set one of its abilities (in)active (ability_slots::apply).
    pub(crate) fn set_retired_inactive(&mut self, body: specs::Entity, ability: &str, inactive: bool) {
        let Some(slot) = self.heroes.iter_mut().find(|slot| slot.retired_body == Some(body)) else { return };
        slot.retired_inactive.retain(|id| id != ability);
        if inactive {
            slot.retired_inactive.push(ability.to_owned());
            slot.retired_inactive.sort();
        }
    }
}

pub fn single_lane_replay_digest(world: &World) -> String {
    use sha2::{Digest, Sha256};
    let state = world.read_resource::<MobaMatch>();
    let mut hash = Sha256::new();
    if let Some(zones)=world.try_fetch::<crate::runtime::BuffStore>().and_then(|buffs|buffs.damage_zone_diagnostic()){
        hash.update(b"|damage-zones:");hash_json(&mut hash,&zones);
    }
    if let Some(channel)=super::recovery_channel::diagnostic(world) {hash.update(format!("|recovery-channel:{channel}"));}
    if let Some(channel)=super::ability_channel::diagnostic(world) {hash.update(format!("|ability-channel:{channel}"));}
    if let Some(windups)=world.try_fetch::<super::cast_windup::AbilityWindups>() {
        hash.update(format!("|cast-windups:{:?}|cast-view:{:?}",windups.0,windups.1));
    }
    hash.update(format!("|jungle:{:?}", state.jungle_camps));
    hash.update(format!("|objective-buffs:{:?}|personal-buffs:{:?}",state.objective_buffs,state.personal_buffs));
    hash.update(format!("|minion-auras:{:?}",state.minion_aura_targets));
    hash.update(format!("|tower-plating:{:?}:{:?}",state.config.tower_plating_rules,state.tower_plates));
    hash.update(format!("|base-structures:{:?}|barracks-fall:{:?}",state.base_structures,state.barracks_fall));
    if !state.trees.is_empty() { hash.update(format!("|trees:{:?}",state.trees)); }
    if !state.pickups.is_empty() { hash.update(format!("|pickups:{:?}",state.pickups)); }
    if let Some(material) = surrender::hash_material(&state) { hash.update(material); }
    // The step envelope must keep the current wire tick even while no gameplay
    // can execute. It is not a running gameplay clock during pause/terminal.
    // Preserve the entire active snapshot (including controls and tick) in the
    // diagnostic; inactive envelope churn must not defeat the freeze check.
    if state.phase==MobaMatchPhase::Playing
        && !world.try_fetch::<GamePause>().is_some_and(|pause|pause.is_paused) {
        hash.update(format!("|input-step:{:?}", state.input_step));
    } else {
        hash.update(b"|input-step:inactive");
    }
    hash.update(format!("|input-resets:{:?}", state.input_reset_sources));
    hash.update(format!("|input-attack-resets:{:?}", state.input_attack_reset_sources));
    for camp in &state.jungle_camps {
        for entity in camp.entities() {
            hash_json(&mut hash, &serde_json::to_value((world.read_storage::<Pos>().get(entity),
                world.read_storage::<CProperty>().get(entity))).expect("jungle replay JSON"));
        }
    }
    hash.update(format!("|map:{:?}|routes:{:?}|towers:{:?}|layers:{:?}",state.config.map_id,state.routes,state.lane_towers,state.lane_tower_layers));
    // Paired towers (E187 §5.2) only exist on maps that author them; others keep their digest.
    if !state.lane_tower_partners.is_empty() { hash.update(format!("|partners:{:?}",state.lane_tower_partners)); }
    hash.update(format!("|authored-minions:{}",state.config.authored_minion_waves));
    hash.update(format!(
        "{:?}|{}|{}|{}|{}",
        state.phase,
        state.elapsed.raw(),
        state.next_wave_at.raw(),
        state.waves,
        state.config.seed
    ));
    hash.update(format!(
        "|income:{}|{}|{}|kill-gold:{}",
        state.config.passive_gold_per_second,
        state.income_remainder_raw,
        state.pending_income_delta_raw,
        state.config.hero_kill_gold
    ));
    for slot in &state.heroes {
        hash.update(format!("|side:{}", slot.side));
        hash.update(format!("|assists:{}|kill-streak:{}|unanswered-deaths:{}", slot.assists,slot.kill_streak,slot.unanswered_deaths));
        // Only a started kill chain (original rules) adds material.
        if slot.multi_kill.0 > 0 { hash.update(format!("|multi-kill:{}:{}", slot.multi_kill.0, slot.multi_kill.1.raw())); }
        hash.update(format!(
            "|{}|{:?}|{}|{}|{:?}|{}|{}|kills:{}|lethal:{}|recall:{:?}",
            slot.player_id,
            slot.entity,
            slot.deaths,
            slot.respawns,
            slot.respawn_at,
            slot.hero.level,
            slot.hero.experience,
            slot.kills,
            slot.lethal_pending,
            slot.recall
        ));
        hash_json(
            &mut hash,
            &serde_json::to_value((&slot.hero, &slot.inventory, slot.gold)).expect("slot JSON"),
        );
        // Roster identity and committed clocks. This diagnostic is not the
        // selective-replica wire hash and is not a hostile projection.
        hash.update(format!(
            "|summoner-owner:{}|summoner-revision:{}|summoner-slot0:{:?}|summoner-cd0:{}|summoner-slot1:{:?}|summoner-cd1:{}",
            slot.summoners.owner_player_id(),
            slot.summoners.revision(),
            slot.summoners.spell_id(0),
            slot.summoners.cooldown_remaining(0).map(|clock| clock.raw()).unwrap_or(0),
            slot.summoners.spell_id(1),
            slot.summoners.cooldown_remaining(1).map(|clock| clock.raw()).unwrap_or(0),
        ));
        super::ward_world::hash_roster_wards(&mut hash, world, slot);
        hash_json(&mut hash, &serde_json::to_value(slot.combat_preferences).expect("combat preferences JSON"));
        let mut input_material=Vec::new();slot.input_scheme.append_material(&mut input_material);hash.update(input_material);
    }
    hash.update(format!("|assist-rules:{}:{}|ledger:{:?}", state.config.hero_assist_gold,
        state.config.assist_window_seconds, state.assist_ledger));
    hash.update(format!("|champion-aggression:{:?}", state.champion_aggression));
    hash.update(format!("|brush-attack-reveals:{:?}", state.brush_attack_reveals));
    hash.update(format!("|tower-focus-rules:{:?}",state.config.tower_focus_rules));
    hash.update(format!("|building-reward-rules:{:?}|kill-bounty-rules:{:?}",state.config.building_reward_rules,state.config.kill_bounty_rules));
    hash.update(format!("|death-streak-rules:{:?}",state.config.death_streak_rules));
    hash.update(format!("|objective-notices:{:?}",state.objective_notices));
    hash.update(format!("|earned-gold:{:?}|comeback:{:?}|comeback-rules:{:?}",state.earned_gold,state.comeback,state.config.objective_comeback_rules));
    hash.update(format!("|first-tower:{:?}|first-kill:{:?}|first-kill-bonus:{}",state.first_tower,state.first_kill,state.config.first_kill_bonus_gold));
    hash.update(format!("|minion-growth-rules:{:?}",state.config.minion_growth_rules));
    hash.update(format!("|input-scheme-rules:{}:{}",state.config.input_scheme_rules.lock_after().raw(),state.config.input_scheme_rules.direction_lease().raw()));
    hash.update(format!("|xp-rules:{}:{}", state.config.hero_kill_xp, state.config.hero_assist_xp));
    hash.update(format!("|lane-xp-rules:{}:{}", state.config.lane_creep_xp, state.config.lane_xp_radius));
    // Only a scaled map adds material, so every unscaled map keeps its existing hash.
    if state.config.hero_xp_scale_permille != 1000 {
        hash.update(format!("|hero-xp-scale:{}", state.config.hero_xp_scale_permille));
    }
    hash.update(format!("|lane-gold-rules:{}", state.config.lane_creep_gold));
    let positions = world.read_storage::<Pos>();
    let properties = world.read_storage::<CProperty>();
    let heroes = world.read_storage::<Hero>();
    let commands = world.read_storage::<HeroCommandQueue>();
    let attacks = world.read_storage::<TAttack>();
    for (key, unit) in &state.units {
        hash.update(format!("|lane:{}|waypoint:{}",unit.lane,unit.next_waypoint));
        hash.update(format!("|last-hit-retired:{}",unit.last_hit_retired));
        hash.update(format!("|target:{:?}:{}",unit.target,unit.target_protected));
        hash.update(format!("|tower-focus:{:?}",unit.tower_focus));
        hash.update(format!("|attack-sequence:{}",unit.attack_sequence));
        hash.update(format!("|attack-duration:{}",unit.attack_duration.raw()));
        hash.update(format!("|base-attack-interval:{}",unit.base_attack_interval.raw()));
        let pos = positions.get(unit.entity).expect("lane position");
        let hp = properties.get(unit.entity).expect("lane hp");
        hash_json(
            &mut hash,
            &serde_json::to_value((
                hp,
                world.read_storage::<Unit>().get(unit.entity),
                world.read_storage::<Inventory>().get(unit.entity),
                world.read_storage::<Gold>().get(unit.entity),
                world.read_storage::<ItemEffects>().get(unit.entity),
                world.read_storage::<Facing>().get(unit.entity),
                world.read_storage::<MoveTarget>().get(unit.entity),
            ))
            .expect("lane components JSON"),
        );
        hash.update(format!(
            "|{key}|{}|{:?}|{}|{}|{}|{}",
            unit.team,
            unit.role,
            unit.attack_remaining.raw(),
            pos.0.x.raw(),
            pos.0.y.raw(),
            hp.hp.raw()
        ));
        if let Some(hero) = heroes.get(unit.entity) {
            hash.update(format!("|{}|{}", hero.level, hero.experience));
            let cooldowns: BTreeMap<_, _> = hero.ability_cooldowns.iter().collect();
            for (id, value) in cooldowns {
                hash.update(format!("|{id}|{}", value.raw()));
            }
            hash_json(&mut hash, &serde_json::to_value(hero).expect("hero JSON"));
        }
        if let Some(attack) = attacks.get(unit.entity) {
            hash.update(format!(
                "|{}|{}|{:?}",
                attack.asd_count.raw(),
                attack.attack_seq,
                attack.attack_phase
            ));
            hash.update(format!("|commit:{:?}", attack.committed_target.map(entity_key)));
        }
        if let Some(command) = commands.get(unit.entity) {
            hash.update(format!("|{:?}", command));
        }
    }
    // Summons are independent of the authored lane-unit registry. Their lifetime,
    // ownership, position and attack state all influence future gameplay.
    {
        use specs::Join;
        let summons=world.read_storage::<SummonedUnit>();
        let factions=world.read_storage::<Faction>();
        let owners=world.read_storage::<PlayerOwner>();
        for (entity,summon) in (&world.entities(),&summons).join() {
            hash.update(format!("|summon:{}",entity_key(entity)));
            hash_json(&mut hash,&serde_json::to_value((summon,positions.get(entity),properties.get(entity),
                attacks.get(entity),factions.get(entity),owners.get(entity),
                world.read_storage::<Unit>().get(entity),world.read_storage::<Facing>().get(entity),
                world.read_storage::<crate::runtime::scripting::ScriptUnitTag>().get(entity),
                world.read_storage::<MoveTarget>().get(entity))).expect("summon JSON"));
        }
    }
    // In-flight projectiles and queued deaths are future gameplay state too.
    // Excluding them could hide a divergence until the projectile hits.
    use specs::Join;
    let projectiles = world.read_storage::<Projectile>();
    for (entity, projectile, pos) in (&world.entities(), &projectiles, &positions).join() {
        hash.update(entity_key(entity).to_le_bytes());
        if let Some(origins)=world.try_fetch::<ProjectileOrigins>() {
            if let Some(origin)=origins.0.get(&entity) {
                hash_json(&mut hash,&serde_json::to_value(origin).expect("projectile origin JSON"));
            }
        }
        hash_json(
            &mut hash,
            &serde_json::to_value((projectile, pos)).expect("projectile JSON"),
        );
    }
    if let Some(orbs) = world.try_fetch::<super::attack_orb::OrbAttacks>() {
        if !orbs.0.is_empty() {
            hash.update(b"|attack-orbs:");
            hash_json(&mut hash, &serde_json::to_value(orbs.0.iter().map(|(entity, hit)|
                (entity_key(*entity), hit)).collect::<Vec<_>>()).expect("orb JSON"));
        }
    }
    if let Some(rows) = world.try_fetch::<super::perform_attack::CannotMissAttacks>() {
        if !rows.0.is_empty() {
            hash.update(b"|cannot-miss-attacks:");
            hash_json(&mut hash, &serde_json::to_value(rows.0.iter().map(|entity| entity_key(*entity)).collect::<Vec<_>>())
                .expect("cannot-miss JSON"));
        }
    }
    if let Some(rows) = world.try_fetch::<super::ability_projectile::AbilityProjectiles>() {
        if !rows.0.is_empty() {
            hash.update(b"|ability-projectiles:");
            hash_json(&mut hash, &rows.hash_value());
        }
    }
    if let Some(rows) = world.try_fetch::<super::forced_motion::ForcedMotions>() {
        if !rows.0.is_empty() {
            hash.update(b"|forced-motions:");
            hash_json(&mut hash, &rows.hash_value());
        }
    }
    if let Some(rows) = world.try_fetch::<super::impulse::Impulses>() {
        if !rows.is_empty() {
            hash.update(b"|impulses:");
            hash_json(&mut hash, &rows.hash_value());
        }
    }
    if let Some(rows) = world.try_fetch::<super::reveal_zone::RevealZones>() {
        if !rows.zones.is_empty() {
            hash.update(b"|reveal-zones:");
            hash_json(&mut hash, &rows.hash_value());
        }
    }
    hash_json(
        &mut hash,
        &serde_json::to_value(&*world.read_resource::<Vec<Outcome>>()).expect("outcome JSON"),
    );
    // Absent and empty ledgers hash the same, so worlds that never buy stay stable.
    if let Some(ledger) = world.try_fetch::<super::shop::ShopUndoLedger>() {
        if !ledger.materially_empty() {
            hash.update(b"|shop-undo:");
            hash_json(&mut hash, &serde_json::to_value(&*ledger).expect("shop undo JSON"));
        }
    }
    format!("{:x}", hash.finalize())
}

fn hash_json(hash: &mut sha2::Sha256, value: &serde_json::Value) {
    use sha2::Digest;
    match value {
        serde_json::Value::Object(map) => {
            hash.update(b"{");
            let ordered: BTreeMap<_, _> = map.iter().collect();
            for (key, value) in ordered {
                hash.update(serde_json::to_vec(key).expect("JSON key"));
                hash.update(b":");
                hash_json(hash, value);
                hash.update(b",");
            }
            hash.update(b"}");
        }
        serde_json::Value::Array(array) => {
            hash.update(b"[");
            for value in array {
                hash_json(hash, value);
                hash.update(b",");
            }
            hash.update(b"]");
        }
        value => hash.update(serde_json::to_vec(value).expect("JSON value")),
    }
}

#[cfg(feature = "kcp")]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SingleLaneBotPolicy {
    Push,
    Guard,
}

/// Bots submit the exact PlayerInput schema used by network players. They do
/// not mutate HP, position, command queues, or invoke script hooks themselves.
#[cfg(feature = "kcp")]
pub fn single_lane_bot_inputs(
    world: &World,
    policies: [SingleLaneBotPolicy; 2],
) -> Vec<(u32, crate::runtime::PlayerInput)> {
    use crate::runtime::{
        AttackMove, AttackTarget, CastAbility, PlayerInput, PlayerInputEnum, Vec2I,
    };
    let state = world.read_resource::<MobaMatch>();
    if state.phase != MobaMatchPhase::Playing {
        return Vec::new();
    }
    let positions = world.read_storage::<Pos>();
    let properties = world.read_storage::<CProperty>();
    let heroes = world.read_storage::<Hero>();
    let mut inputs = Vec::new();
    let commands = world.read_storage::<HeroCommandQueue>();
    for slot in &state.heroes {
        let team = slot.side;
        let policy = policies[team];
        let Some(entity) = slot.entity else {
            continue;
        };
        let Some(hero) = heroes.get(entity) else {
            continue;
        };
        let source = positions.get(entity).expect("bot position").0;
        let hp = properties.get(entity).expect("bot hp");
        let enemy_team = 1 - team;
        let objective = state.towers[enemy_team].or(state.bases[enemy_team]);
        let target = state
            .units
            .values()
            .filter(|u| u.team as usize != team)
            .filter(|u| state.structure_unlocked(u))
            .filter(|u| {
                properties
                    .get(u.entity)
                    .is_some_and(|p| p.hp > Fixed64::ZERO)
            })
            .filter_map(|u| {
                positions
                    .get(u.entity)
                    .map(|p| (u, (p.0 - source).length_squared()))
            })
            .filter(|(_, d)| *d <= Fixed64::from_i32(550) * Fixed64::from_i32(550))
            .min_by_key(|(u, d)| (Some(u.entity) != objective, d.raw(), entity_key(u.entity)));
        let ready = |index: usize| {
            hero.abilities
                .get(index)
                .is_some_and(|id| hero.can_use_ability(id) && hero.cast_ready(id))
        };
        // The training hero is declarative. This policy's slot choice is data
        // convention for this fixture, not a universal hero-specific engine.
        let heal = hp.hp < hp.mhp * Fixed64::from_raw(614);
        let cast = if heal && ready(3) {
            Some((3, None))
        } else if heal && ready(1) {
            Some((1, None))
        } else if policy == SingleLaneBotPolicy::Push && target.is_some() && ready(2) {
            Some((2, target.map(|(u, _)| u.entity.id())))
        } else if policy == SingleLaneBotPolicy::Push && target.is_some() && ready(0) {
            Some((0, target.map(|(u, _)| u.entity.id())))
        } else {
            None
        };
        let action = if let Some((ability_index, target_entity)) = cast {
            PlayerInputEnum::CastAbility(CastAbility {
                ability_index,
                target_entity,
                target_pos: None,
                ..Default::default()
            })
        } else if policy == SingleLaneBotPolicy::Push && state.base_unlocked(enemy_team) {
            let Some(base) = state.bases[enemy_team] else {
                continue;
            };
            if commands.get(entity).is_some_and(|queue| {
                matches!(queue.active,
                Some(HeroCommand::AttackTarget { target, .. }) if target == base)
            }) {
                continue;
            }
            PlayerInputEnum::AttackTarget(AttackTarget {
                target_id: base.id(),
                queued: false,
            })
        } else {
            let destination = if policy == SingleLaneBotPolicy::Guard {
                if state.config.map_id.is_some() {
                    state.towers[team].and_then(|tower| positions.get(tower)).map_or(
                        position(&state.config,team,Fixed64::ZERO), |p| p.0)
                } else { position(&state.config, team, Fixed64::from_i32(700)) }
            } else if state.config.map_id.is_some() {
                let destination=objective.and_then(|entity| positions.get(entity)).map_or(
                    position(&state.config,1 - team,Fixed64::ZERO), |p| p.0);
                if let Some(tracked)=objective.and_then(|entity|state.units.get(&entity_key(entity))) {
                    let route=&state.routes[tracked.lane][team];
                    let segment=route.windows(2).enumerate().min_by_key(|(_,points)| {
                        let delta=points[1]-points[0];let length=delta.length_squared();
                        let fraction=if length>Fixed64::ZERO {((destination-points[0]).dot(delta)/length)
                            .max(Fixed64::ZERO).min(Fixed64::ONE)} else {Fixed64::ZERO};
                        (destination-(points[0]+delta*fraction)).length_squared().raw()
                    }).map_or(0,|(index,_)|index);
                    let mut prefix=route[..=segment].to_vec();prefix.push(destination);
                    let active=commands.get(entity).and_then(|queue|match queue.active {
                        Some(HeroCommand::AttackMove {pos})=>Some(pos),_=>None});
                    bots::route_destination(&prefix,source,active).unwrap_or(destination)
                } else {destination}
            } else {
                position(&state.config, 1 - team, Fixed64::ZERO)
            };
            if (destination - source).length_squared() <= Fixed64::ONE
                || commands.get(entity).is_some_and(|queue| {
                    matches!(queue.active,
                    Some(HeroCommand::AttackMove { pos }) if pos == destination)
                })
            {
                continue;
            }
            PlayerInputEnum::AttackMove(AttackMove {
                target: Some(Vec2I {
                    x: destination.x.raw() as i32,
                    y: destination.y.raw() as i32,
                }),
                queued: false,
            })
        };
        inputs.push((
            slot.player_id,
            PlayerInput {
                action: Some(action),
            },
        ));
    }
    inputs
}

#[cfg(test)]
pub(crate) fn stop_command_match(hero: Entity, phase: MobaMatchPhase) -> MobaMatch {
    MobaMatch {
        config: SingleLaneConfig::default(),
        phase,
        elapsed: Fixed64::ZERO,
        input_step: None,
        input_reset_sources: BTreeSet::new(),
        input_attack_reset_sources: BTreeSet::new(),
        earned_gold: [0;2],
        comeback: objective_comeback::ComebackState::default(),
        income_remainder_raw: 0,
        pending_income_delta_raw: 0,
        waves: 0,
        heroes: vec![MobaHeroSlot {
            player_id: 7,
            combat_preferences: crate::runtime::combat_controls::OwnerCombatPreferences::legacy(7).expect("fixture owner"),
            input_scheme: crate::runtime::input_scheme::OwnerInputScheme::default(),
            side: 0,
            entity: Some(hero),
            deaths: 0,
            kills: 0,
        kill_streak: 0,
        unanswered_deaths: 0,
            assists: 0,
            multi_kill: (0, Fixed64::ZERO),
            lethal_pending: false,
            recall: None,
            respawns: 0,
            respawn_at: None,
            hero: Hero::default(),
            inventory: Inventory::default(),
            gold: Gold(0),
            summoners: crate::runtime::summoner_runtime::SummonerLoadout::default(),
            trinket: super::ward_world::WardRosterState::unavailable(),
            hero_vars: Vec::new(),
            hero_statuses: Vec::new(),
            retired_body: None,
            retired_inactive: Vec::new(),
            courier: None,
            courier_spawn: None,
        }],
        towers: [None, None],
        lane_towers: Vec::new(),
        lane_tower_layers: Vec::new(),
        lane_tower_partners: Vec::new(),
        base_structures: Vec::new(),
        barracks_fall: Default::default(),
        home_speed_refresh: None,
        routes: Vec::new(),
        bases: [None, None],
        jungle_camps: Vec::new(),
        assist_ledger: super::moba_assist::AssistLedger::default(),
        first_tower:first_tower::FirstTowerState::default(),
        first_kill:first_kill::FirstKillState::default(),
        kill_log:kill_log::KillLog::default(),
        surrender:surrender::SurrenderState::default(),
        objective_notices:objective_notice::ObjectiveNotices::default(),
        objective_buffs:BTreeMap::new(),
        tower_plates:BTreeMap::new(),
        minion_aura_targets:BTreeMap::new(),
        personal_buffs:BTreeMap::new(),
        champion_aggression: BTreeMap::new(),
        brush_attack_reveals: BTreeMap::new(),
        next_wave_at: Fixed64::ZERO,
        units: BTreeMap::new(),
        summoner_catalog: None,
        ward_policies: BTreeMap::new(),
        invulnerable_summons: std::collections::BTreeSet::new(),
        trees: Default::default(),
        pickups: Default::default(),
    }
}

#[cfg(test)]
pub(crate) fn communication_roster_match(
    heroes: Vec<MobaHeroSlot>,
    phase: MobaMatchPhase,
    elapsed: Fixed64,
    map_id: Option<&str>,
) -> MobaMatch {
    let mut config = SingleLaneConfig::default();
    config.map_id = map_id.map(str::to_string);
    let mut jungle_camps = Vec::new();
    if let Some(id) = map_id {
        if let Some(map) = omoba_template_ids::moba_map_by_name(id) {
            config.lane_length = Fixed64::from_i32(map.lane_length);
            jungle_camps = map.jungle_camps.iter().copied().map(MobaJungleCamp::new).collect();
        }
    }
    MobaMatch {
        config,
        phase,
        elapsed,
        input_step: None,
        input_reset_sources: BTreeSet::new(),
        input_attack_reset_sources: BTreeSet::new(),
        earned_gold: [0;2],
        comeback: objective_comeback::ComebackState::default(),
        income_remainder_raw: 0,
        pending_income_delta_raw: 0,
        waves: 0,
        heroes,
        towers: [None, None],
        lane_towers: Vec::new(),
        lane_tower_layers: Vec::new(),
        lane_tower_partners: Vec::new(),
        base_structures: Vec::new(),
        barracks_fall: Default::default(),
        home_speed_refresh: None,
        routes: Vec::new(),
        bases: [None, None],
        jungle_camps,
        assist_ledger: super::moba_assist::AssistLedger::default(),
        first_tower:first_tower::FirstTowerState::default(),
        first_kill:first_kill::FirstKillState::default(),
        kill_log:kill_log::KillLog::default(),
        surrender:surrender::SurrenderState::default(),
        objective_notices:objective_notice::ObjectiveNotices::default(),
        objective_buffs:BTreeMap::new(),
        tower_plates:BTreeMap::new(),
        minion_aura_targets:BTreeMap::new(),
        personal_buffs:BTreeMap::new(),
        champion_aggression: BTreeMap::new(),
        brush_attack_reveals: BTreeMap::new(),
        next_wave_at: Fixed64::ZERO,
        units: BTreeMap::new(),
        summoner_catalog: None,
        ward_policies: BTreeMap::new(),
        invulnerable_summons: std::collections::BTreeSet::new(),
        trees: Default::default(),
        pickups: Default::default(),
    }
}

#[cfg(test)]
pub(crate) fn shop_fixture_slot(player_id: u32, side: usize, entity: Option<Entity>) -> MobaHeroSlot {
    MobaHeroSlot {
        player_id,
        combat_preferences: crate::runtime::combat_controls::OwnerCombatPreferences::legacy(player_id).expect("fixture roster owner"),
        input_scheme: crate::runtime::input_scheme::OwnerInputScheme::default(),
        side,
        entity,
        deaths: 0,
        kills: 0,
        kill_streak: 0,
        unanswered_deaths: 0,
        assists: 0,
        multi_kill: (0, Fixed64::ZERO),
        lethal_pending: false,
        recall: None,
        respawns: 0,
        respawn_at: None,
        hero: Hero::default(),
        inventory: Inventory::default(),
        gold: Gold(0),
        summoners: crate::runtime::summoner_runtime::SummonerLoadout::default(),
        trinket: super::ward_world::WardRosterState::unavailable(),
        hero_vars: Vec::new(),
        hero_statuses: Vec::new(),
        retired_body: None,
        retired_inactive: Vec::new(),
        courier: None,
        courier_spawn: None,
    }
}

/// Test fixtures: bring in every jungle camp still waiting for its first appearance (the bosses'
/// `first_spawn_seconds`, E187) now, for fixtures that fight a boss at match start.
#[cfg(any(test, feature = "test-support"))]
pub fn spawn_waiting_jungle_camps_for_test(world: &mut World) {
    let Some(mut state) = world.remove::<MobaMatch>() else { return; };
    jungle::spawn_waiting_camps(world, &mut state);
    world.insert(state);
}

#[cfg(test)]
impl MobaMatch {
    pub(crate) fn track_lane_unit_for_attackability_test(
        &mut self,
        entity: Entity,
        team: u8,
        role: LaneRole,
        lane: usize,
    ) {
        self.units.insert(entity_key(entity), LaneUnit {
            entity,
            team,
            role,
            attack_remaining: Fixed64::ZERO,
            attack_duration: Fixed64::ONE,
            base_attack_interval: Fixed64::ONE,
            lane,
            next_waypoint: 0,
            last_hit_retired: false,
            target: None,
            target_protected: false,
            tower_focus: Default::default(),
            attack_sequence: 0,
        });
    }

    pub(crate) fn track_jungle_for_attackability_test(&mut self, entity: Entity, returning: bool) {
        let mut camp = MobaJungleCamp::new(omoba_template_ids::MobaJungleConst {
                objective_buff:None,
                personal_buff:None,
                additional_objective_buffs:&[],
                death_children:&[],members:&[],patience_seconds:0,soft_reset_seconds:0,
                id: "current_match_attackability",
                position: (0, 0),
                hp: 1,
                damage: 0,
                move_speed: 0,
                attack_range: 0,
                leash_radius: 0,
                attack_interval_seconds: 1,
                respawn_seconds: 1,
                gold: 0,
                xp: 0,
                attack_interval_ms: 1000,
                first_spawn_seconds: 0,
                respawn_growth_hp: 0,
                respawn_growth_damage: 0,
                armor: 0,
                magic_resistance: 0,
                tags: &[],
                original_reward: None,
                unit: "current_match_attackability",
                leader_offset: (0, 0),
                unit_respawn: false,
                side: None,
        });
        camp.entity = Some(entity);
        camp.returning = returning;
        self.jungle_camps.push(camp);
    }
}

#[cfg(test)]
pub(crate) fn stop_command_world() -> (World, Entity) {
    let mut world = World::new();
    world.register::<Hero>();
    world.register::<PlayerOwner>();
    world.register::<CProperty>();
    world.register::<MoveTarget>();
    world.register::<HeroCommandQueue>();
    world.register::<TAttack>();
    world.register::<Pos>();
    world.insert(PendingMoveQueue::default());
    world.insert(Tick(0));
    world.insert(GamePause { is_paused: false });
    let hero = world.create_entity()
        .with(Hero::default())
        .with(PlayerOwner::new(7))
        .with(CProperty {
            hp: Fixed64::from_i32(100),
            mhp: Fixed64::from_i32(100),
            msd: Fixed64::ONE,
            def_physic: Fixed64::ZERO,
            def_magic: Fixed64::ZERO,
        })
        .with(Pos(Vec2::new(Fixed64::from_i32(3), Fixed64::from_i32(4))))
        .with(MoveTarget(Vec2::new(Fixed64::from_i32(9), Fixed64::ZERO)))
        .with(HeroCommandQueue {
            active: Some(HeroCommand::HoldPosition),
            queued: vec![HeroCommand::MoveTo { pos: Vec2::new(Fixed64::ONE, Fixed64::ZERO) }],
        })
        .build();
    (world, hero)
}

#[cfg(test)]
fn stop_command_still_holding(world: &World, hero: Entity) -> bool {
    world.read_storage::<HeroCommandQueue>().get(hero).is_some_and(|queue| {
        queue.active == Some(HeroCommand::HoldPosition) && queue.queued.len() == 1
    }) && world.read_storage::<MoveTarget>().get(hero).is_some()
}

#[cfg(test)]
fn push_stop(world: &mut World) {
    world.write_resource::<PendingMoveQueue>().requests.push(PendingHeroCommand { admitted_correlation: 0,
        owner_pid: 7,
        queued: false,
        kind: PendingHeroCommandKind::Stop,
    });
}

#[cfg(test)]
fn stop_command_active(world: &World, hero: Entity) -> Option<HeroCommand> {
    world.read_storage::<HeroCommandQueue>().get(hero).and_then(|queue| queue.active)
}

#[cfg(test)]
#[test]
fn stop_command_rejects_inactive_phase_pause_and_foreign_hero() {
    let (mut world, hero) = stop_command_world();
    world.insert(stop_command_match(hero, MobaMatchPhase::Finished { winner: None, tick: 4 }));
    push_stop(&mut world);
    super::game_processor::drain_pending_moves(&mut world);
    assert!(stop_command_still_holding(&world, hero));
    world.write_resource::<MobaMatch>().phase = MobaMatchPhase::Warmup;
    push_stop(&mut world);
    super::game_processor::drain_pending_moves(&mut world);
    assert!(stop_command_still_holding(&world, hero));
    world.write_resource::<MobaMatch>().phase = MobaMatchPhase::Playing;
    world.write_resource::<GamePause>().is_paused = true;
    world.write_resource::<PendingMoveQueue>().requests.push(PendingHeroCommand { admitted_correlation: 0,
        owner_pid: 7,
        queued: false,
        kind: PendingHeroCommandKind::HoldPosition,
    });
    super::game_processor::drain_pending_moves(&mut world);
    assert_eq!(stop_command_active(&world, hero), Some(HeroCommand::HoldPosition));
    assert!(world.read_storage::<HeroCommandQueue>().get(hero).is_some_and(|queue| queue.queued.is_empty()));
    assert!(world.read_storage::<MoveTarget>().get(hero).is_none());
    assert!(crate::runtime::command_claims_movement_priority(false, stop_command_active(&world, hero)));
    push_stop(&mut world);
    super::game_processor::drain_pending_moves(&mut world);
    assert_eq!(stop_command_active(&world, hero), Some(HeroCommand::HoldPosition));
    world.write_resource::<GamePause>().is_paused = false;
    let decoy = world.create_entity().build();
    {
        let mut state = world.write_resource::<MobaMatch>();
        state.heroes[0].entity = Some(decoy);
    }
    push_stop(&mut world);
    super::game_processor::drain_pending_moves(&mut world);
    assert_eq!(stop_command_active(&world, hero), Some(HeroCommand::HoldPosition));
    {
        let mut state = world.write_resource::<MobaMatch>();
        state.heroes[0].entity = Some(hero);
    }
    push_stop(&mut world);
    super::game_processor::drain_pending_moves(&mut world);
    assert_eq!(stop_command_active(&world, hero), None);
    assert!(world.read_storage::<MoveTarget>().get(hero).is_none());
    assert!(!crate::runtime::command_claims_movement_priority(false, None));
}

#[cfg(all(test, feature = "kcp"))]
#[test]
fn stop_command_interrupts_recall_and_blocks_same_batch_start() {
    use crate::runtime::{PlayerInput, PlayerInputEnum};
    let stop = || (7, PlayerInput { action: Some(PlayerInputEnum::Stop(crate::game_proto::Stop {})) });
    let recall = || (7, PlayerInput { action: Some(PlayerInputEnum::Recall(crate::game_proto::Recall {})) });
    let prepare = || {
        let (mut world, hero) = stop_command_world();
        world.insert(PendingPlayerInputs::default());
        world.insert(crate::runtime::ability_runtime::BuffStore::default());
        let mut state = stop_command_match(hero, MobaMatchPhase::Playing);
        state.bases[0] = Some(hero);
        assert!(state.allows_player_input(7, &stop().1));
        assert!(!state.allows_player_input(8, &stop().1));
        assert!(single_lane_input_action_allowed(&stop().1));
        (world, state, hero)
    };
    {
        let (mut world, mut state, hero) = prepare();
        world.write_resource::<PendingPlayerInputs>().inputs = vec![recall()];
        apply_recall_commands(&mut world, &mut state, Fixed64::ZERO, &BTreeSet::new());
        assert!(state.heroes[0].recall.is_some());
        assert_eq!(state.disclosed_channel_states()[&crate::runtime::canonical_entity_id(hero)],crate::runtime::channel_visual_state::ChannelVisualState::Recall);
        assert!(world.read_resource::<PendingPlayerInputs>().inputs.is_empty());
        assert!(world.read_storage::<HeroCommandQueue>().get(hero).is_some_and(|queue| queue.active.is_none()));
        assert!(world.read_storage::<MoveTarget>().get(hero).is_none());
        // Exercise the authority producer, not just a handcrafted replica baseline.
        world.register::<Faction>();
        world.register::<crate::runtime::ReplicationScope>();
        world.register::<crate::runtime::StealthProfile>();
        world.register::<crate::runtime::VisibilityOverride>();
        world.register::<crate::runtime::RememberPolicy>();
        world.register::<crate::runtime::VisionSource>();
        world.register::<Unit>();
        world.register::<crate::runtime::DemoPatrol>();
        world.register::<Facing>();
        world.register::<TurnSpeed>();
        world.register::<CollisionRadius>();
        world.register::<Inventory>();
        world.register::<Gold>();
        world.register::<ItemEffects>();
        world.register::<Tower>();
        world.register::<crate::scripting::ScriptUnitTag>();
        world.register::<crate::runtime::PlacedWard>();
        world.insert(crate::runtime::VisionOccluderSet::default());
        world.insert(state);
        let disclosed = |world: &World| {
            let view = crate::runtime::build_wave_b_read_view(world, 0);
            let row = view.entities.iter().find(|row| row.canonical_id == crate::runtime::canonical_entity_id(hero)).unwrap();
            let components = crate::runtime::decode_disclosed_components(&row.disclosed_baseline).unwrap();
            crate::runtime::channel_visual_state::ChannelVisualState::decode(
                components[&crate::runtime::channel_visual_state::SCHEMA_ID],
            ).unwrap()
        };
        assert_eq!(disclosed(&world), crate::runtime::channel_visual_state::ChannelVisualState::Recall);
        let mut state = world.remove::<MobaMatch>().unwrap();
        world.write_resource::<PendingPlayerInputs>().inputs = vec![stop()];
        apply_recall_commands(&mut world, &mut state, Fixed64::ZERO, &BTreeSet::new());
        world.insert(state);
        assert_eq!(disclosed(&world), crate::runtime::channel_visual_state::ChannelVisualState::None);
    }
    {
        let (mut world, mut state, hero) = prepare();
        state.heroes[0].recall = Some((Vec2::new(Fixed64::from_i32(3), Fixed64::from_i32(4)), Fixed64::from_i32(50)));
        world.write_resource::<PendingPlayerInputs>().inputs = vec![stop()];
        apply_recall_commands(&mut world, &mut state, Fixed64::ZERO, &BTreeSet::new());
        assert!(state.heroes[0].recall.is_none());
        assert_eq!(state.disclosed_channel_states()[&crate::runtime::canonical_entity_id(hero)],crate::runtime::channel_visual_state::ChannelVisualState::None);
        assert!(matches!(
            world.read_resource::<PendingPlayerInputs>().inputs[0].1.action,
            Some(PlayerInputEnum::Stop(_))
        ));
        assert!(stop_command_still_holding(&world, hero));
        push_stop(&mut world);
        world.insert(state);
        super::game_processor::drain_pending_moves(&mut world);
        assert!(world.read_storage::<HeroCommandQueue>().get(hero).is_some_and(|queue| {
            queue.active.is_none() && queue.queued.is_empty()
        }));
    }
    {
        let (mut world, mut state, hero) = prepare();
        world.write_resource::<PendingPlayerInputs>().inputs = vec![recall(), stop()];
        apply_recall_commands(&mut world, &mut state, Fixed64::ZERO, &BTreeSet::new());
        assert!(state.heroes[0].recall.is_none());
        let inputs = &world.read_resource::<PendingPlayerInputs>().inputs;
        assert_eq!(inputs.len(), 1);
        assert!(matches!(inputs[0].1.action, Some(PlayerInputEnum::Stop(_))));
        assert!(stop_command_still_holding(&world, hero));
    }
}

#[cfg(test)]
#[test]
fn disclosed_attackability_gate_never_overrides_authority_match() {
    use crate::runtime::filtered_specs::{DisclosedAttackabilityGate, DisclosedAttackabilityRecord};
    use specs::{Builder, WorldExt};
    let mut world = World::new();
    let target = world.create_entity().build();
    assert!(moba_damage_allowed(&world, target), "no match and no gate stays open");
    let mut gate = DisclosedAttackabilityGate::default();
    gate.record(target, DisclosedAttackabilityRecord::Governed { admitted: false });
    world.insert(gate);
    assert!(!moba_damage_allowed(&world, target));
    world.insert(stop_command_match(target, MobaMatchPhase::Playing));
    assert!(moba_damage_allowed(&world, target), "a playing authority match ignores the gate");
}

#[test]
fn invulnerable_summons_are_never_attackable_and_dead_lives_are_pruned() {
    let (mut world, hero) = stop_command_world();
    let mut state = stop_command_match(hero, MobaMatchPhase::Playing);
    let arrow = world.create_entity().build();
    assert!(state.current_match_target_attackable(arrow));
    state.add_invulnerable_summon(&world.entities(), arrow);
    assert!(!state.current_match_target_attackable(arrow));
    assert!(state.current_match_target_attackable(hero), "only the registered life");
    world.delete_entity(arrow).unwrap();world.maintain();
    let next = world.create_entity().build();
    state.add_invulnerable_summon(&world.entities(), next);
    assert_eq!(state.invulnerable_summons.len(), 1, "the dead arrow is pruned");
    assert!(!state.current_match_target_attackable(next));
}

#[cfg(test)]
mod committed_lane_pose_tests {
    use super::*;

    /// E580: only a lane unit whose position differs from its last committed fact is sent, once;
    /// a dead unit leaves the record.
    #[test]
    fn only_lane_units_moved_after_their_fact_are_sent() {
        let mut world = World::new();
        let (a, b) = (world.create_entity().build(), world.create_entity().build());
        let p = |x: i32| Vec2::new(Fixed64::from_i32(x), Fixed64::ZERO);
        let mut committed = CommittedLanePoses::default();
        committed.0.insert(a, p(10));
        committed.0.insert(b, p(20));
        assert_eq!(moved_lane_units(&mut committed, |_| true, [(a, p(10)), (b, p(20))]), vec![], "where their facts put them");
        assert_eq!(moved_lane_units(&mut committed, |_| true, [(a, p(10)), (b, p(385))]), vec![(b, p(385))], "moved after its fact");
        assert_eq!(moved_lane_units(&mut committed, |_| true, [(a, p(10)), (b, p(385))]), vec![], "sent once");
        let fresh = world.create_entity().build();
        assert_eq!(moved_lane_units(&mut committed, |e| e != a, [(fresh, p(1))]), vec![(fresh, p(1))], "a new unit has no fact yet");
        assert!(!committed.0.contains_key(&a), "a dead unit leaves the record");
    }
}
