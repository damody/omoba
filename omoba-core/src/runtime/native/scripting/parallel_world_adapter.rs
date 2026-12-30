pub(crate) mod spawn_batch;
use abi_stable::std_types::{RNone, ROption, RSome, RStr, RVec};
use omb_script_abi::{
    stat_keys::StatKey,
    types::{
        Angle, DamageKind, DamageProfile as AbiDamageProfile, EntityHandle, Fixed64, PathSpec,
        ProjectileSpec, Target, Vec2,
    },
    world::{GameWorld, ProjectileQuery, TowerActiveAbilityAccess, TowerCooldownAccess},
};
use specs::world::Generation;
use specs::{Entities, Entity, Join, Read, ReadStorage, World, WorldExt};
use std::collections::HashMap;
use std::sync::Mutex;

use crate::comp::*;
use crate::runtime::ability_runtime::{BuffStore, UnitStats};

use super::tag::ScriptUnitTag;

/// Where removed units last stood (E526, 原作 a dead unit's position stays readable in its death
/// and later hooks: C16 鬼影 rises where its holder died, B23's channel end reads its dead caster).
/// `EntityRemoved` records the unit before deleting it; a script's `get_pos` of a unit that is
/// gone reads it here. Rows older than [`RetiredPositions::KEEP_TICKS`] go, and at most
/// [`RetiredPositions::MAX`] are kept (the oldest go first).
#[derive(Default)]
pub struct RetiredPositions {
    rows: std::collections::BTreeMap<Entity, (Vec2, u64)>,
    /// The team of a removed combat unit (hero, creep, neutral, summon...; E532): what a dead
    /// selector (`include_dead`) finds. Dummies, buildings and effects have none.
    teams: std::collections::BTreeMap<Entity, i32>,
    /// The same rows, oldest first (tick, entity id, generation).
    by_age: std::collections::BTreeSet<(u64, u32, i32, Entity)>,
}

impl RetiredPositions {
    /// How long the engine keeps a removed unit's body (its position, and its team for dead
    /// selectors): one minute. A dead selector without its own `dead_within` uses this (E539).
    pub const KEEP_SECONDS: i32 = 60;
    /// [`RetiredPositions::KEEP_SECONDS`] at the shared authority and replica rate.
    pub const KEEP_TICKS: u64 = Self::KEEP_SECONDS as u64 * crate::lockstep_timing::LOCKSTEP_TPS_U64;
    pub const MAX: usize = 4_096;

    pub fn record(&mut self, entity: Entity, at: Vec2, tick: u64) {
        while self.by_age.first().is_some_and(|(when, ..)| tick.saturating_sub(*when) > Self::KEEP_TICKS) { self.forget_oldest(); }
        if self.rows.len() >= Self::MAX { self.forget_oldest(); }
        if let Some((_, when)) = self.rows.insert(entity, (at, tick)) { self.by_age.remove(&(when, entity.id(), entity.gen().id(), entity)); }
        self.by_age.insert((tick, entity.id(), entity.gen().id(), entity));
    }
    fn forget_oldest(&mut self) {
        let Some((.., entity)) = self.by_age.pop_first() else { return };
        self.rows.remove(&entity);
        self.teams.remove(&entity);
    }
    /// [`RetiredPositions::record`] of a combat unit of `team` (E532).
    pub fn record_unit(&mut self, entity: Entity, at: Vec2, tick: u64, team: i32) {
        self.record(entity, at, tick);
        self.teams.insert(entity, team);
    }
    pub fn get(&self, entity: Entity) -> Option<Vec2> { self.rows.get(&entity).map(|(at, _)| *at) }
    /// Combat units removed at `since` or later within `radius` of `center`, with their team,
    /// nearest first (then by position, which a replica shares, then entity id).
    pub fn units_in_range(&self, center: Vec2, radius: Fixed64, since: u64) -> Vec<(Entity, i32)> {
        let r2 = radius * radius;
        let mut found: Vec<_> = self.teams.iter().filter_map(|(entity, team)| {
            let (at, when) = self.rows.get(entity)?;
            (*when >= since && at.distance_squared(center) <= r2).then(|| ((at.distance_squared(center).raw(), at.x.raw(), at.y.raw(), entity.id()), *entity, *team))
        }).collect();
        found.sort_by_key(|(order, _, _)| *order);
        found.into_iter().map(|(_, entity, team)| (entity, team)).collect()
    }
}

/// One generated hook's `Err` (ext SCRIPT_ERROR, E517).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ScriptErrorRow { pub tick: u64, pub entity: (u32, u32), pub ability: String, pub hook: String, pub message: String }

/// The hook errors since the last [`ScriptErrorLog::take`], when the world keeps this resource
/// (a conformance harness inserts it); a diagnostic, never a simulation input.
#[derive(Default)]
pub struct ScriptErrorLog { rows: std::sync::Mutex<Vec<ScriptErrorRow>> }

impl ScriptErrorLog {
    /// The rows so far in tick then entity order (hooks may run in parallel), emptying the log.
    pub fn take(&self) -> Vec<ScriptErrorRow> {
        let mut rows = self.rows.lock().map(|mut rows| std::mem::take(&mut *rows)).unwrap_or_default();
        rows.sort_by(|a, b| (a.tick, a.entity).cmp(&(b.tick, b.entity)));
        rows
    }
    fn push(&self, row: ScriptErrorRow) {
        if let Ok(mut rows) = self.rows.lock() { if rows.len() < 4096 { rows.push(row); } }
    }
}

pub struct ParallelAdapterCache<'a> {
    other_team_keys: std::sync::OnceLock<HashMap<i32, String>>,
    pub entities: Entities<'a>,
    pub tattack: ReadStorage<'a, TAttack>,
    pub pos: ReadStorage<'a, Pos>,
    move_targets: Option<ReadStorage<'a, MoveTarget>>,
    summoned: Option<ReadStorage<'a, SummonedUnit>>,
    unit_tags: Option<ReadStorage<'a, UnitTags>>,
    commands: Option<ReadStorage<'a, HeroCommandQueue>>,
    summon_host_movement: Option<Read<'a, super::super::tick::summon_tick::HostMovement>>,
    script_errors: Option<Read<'a, ScriptErrorLog>>,
    retired_positions: Option<Read<'a, RetiredPositions>>,
    /// What a team's replica calls a unit: known to the authority for every team, to a replica for
    /// its own ([`ParallelWorldAdapter::unit_order`]).
    projection: Option<Read<'a, crate::runtime::TeamProjectionRuntime>>,
    replica_identities: Option<ReadStorage<'a, crate::runtime::filtered_specs::ReplicaIdentity>>,
    pub facing: ReadStorage<'a, Facing>,
    pub cprop: ReadStorage<'a, CProperty>,
    pub unit: ReadStorage<'a, Unit>,
    pub hero: ReadStorage<'a, Hero>,
    /// A non-hero unit's mana (unit_mana); read through [`Self::unit_mana`].
    unit_manas: Option<ReadStorage<'a, super::super::unit_mana::UnitMana>>,
    pub faction: ReadStorage<'a, Faction>,
    pub creep: ReadStorage<'a, Creep>,
    pub tower: ReadStorage<'a, Tower>,
    pub is_building: ReadStorage<'a, IsBuilding>,
    pub collision: ReadStorage<'a, CollisionRadius>,
    pub tags: ReadStorage<'a, ScriptUnitTag>,
    pub player_owner: ReadStorage<'a, PlayerOwner>,
    pub buffs: Read<'a, BuffStore>,
    pub searcher: Read<'a, Searcher>,
    pub blocked: Read<'a, BlockedRegions>,
    pub tick: Read<'a, Tick>,
    pub rng_seed: u64,
    pub walls: Option<Read<'a, crate::runtime::VisionOccluderSet>>,
    visibility: Option<Read<'a, crate::runtime::TeamVisibilityRuntime>>,
    moba: Option<Read<'a, crate::runtime::MobaMatch>>,
    attack_gate: Option<Read<'a, crate::runtime::filtered_specs::DisclosedAttackabilityGate>>,
    pub(crate) filtered: bool,
    /// Every unit with a place, by where it stands: made at the first range query (`Self::near`).
    field: LazyField,
    summon_placements: super::super::summon_navigation::PlacementReservations,
    /// Test worlds with a `DamageTrace`: scripts tag their damage (ext DAMAGE_TAG).
    damage_trace: bool,
    /// Gold pools (unit attribute `gold`, E243); absent in worlds that keep none.
    gold: Option<ReadStorage<'a, Gold>>,
    /// A team replica's disclosed component bytes per entity (ext IS_VISIBLE_TO reads the enemy sight).
    filtered_components: Option<ReadStorage<'a, crate::runtime::filtered_specs::FilteredComponents>>,
    /// Worn items (`source_passive_scripts`: their generated passives hear the owner's attacks).
    inventories: Option<ReadStorage<'a, crate::runtime::Inventory>>,
    /// `game.is_night` this tick (ext GAME_ATTR).
    night: bool,
    /// `game.dt`: this tick's match time step (ext GAME_ATTR).
    dt: Fixed64,
    /// Each attacker's current attack (unit attributes `attack_damage` / `attack_effect_multiplier`).
    attacks: Option<Read<'a, super::super::rules::attack::AttackRecords>>,
    /// This tick's scripted attack multipliers (E562).
    scripted_multipliers: Option<Read<'a, super::super::rules::attack::ScriptedAttackMultipliers>>,
}

// Reuse storage only. Hooks in the next dispatch phase may see a different
// world, even within the same tick. Nested caches always own separate buffers.
#[derive(Default)]
struct LazyField(std::sync::OnceLock<QueryField>);

impl Drop for LazyField {
    fn drop(&mut self) {
        if let Some(field) = self.0.take() {
            let _ = SPARE_FIELD.try_with(|slot| slot.set(Some(field)));
        }
    }
}

#[derive(Default)]
struct QueryField {
    units: Vec<Entity>,
    points: Vec<Vec2>,
    grid: super::super::spatial_grid::PointGrid,
}

thread_local! {
    static SPARE_FIELD: std::cell::Cell<Option<QueryField>> = const { std::cell::Cell::new(None) };
}
impl<'a> ParallelAdapterCache<'a> {
    /// A non-hero unit's mana (unit_mana).
    pub fn unit_mana(&self, entity: Entity) -> Option<&super::super::unit_mana::UnitMana> {
        self.unit_manas.as_ref().and_then(|manas| manas.get(entity))
    }

    /// The living units of the world within `radius` of `center`, and some a little beyond it: the
    /// caller's own test decides. In no order.
    fn near(&self, center: Vec2, radius: Fixed64) -> Vec<Entity> {
        // A squared distance loses less than two raw units.
        const SLACK_RAW: i64 = 64;
        let field = self.field.0.get_or_init(|| {
            let _lap = crate::runtime::span_probe::tally("wa.field");
            let mut field = SPARE_FIELD.take().unwrap_or_default();
            field.units.clear();
            field.points.clear();
            for (entity, pos) in (&self.entities, &self.pos).join() {
                field.units.push(entity);
                field.points.push(pos.0);
            }
            field.grid.rebuild(&field.points);
            field
        });
        let mut near = Vec::new();
        field.grid.each_near(center, radius.raw().saturating_abs().saturating_add(SLACK_RAW), |at| near.push(field.units[at as usize]));
        near
    }

    /// Undoes the reservation of a summon whose outcomes were refused after `finish`.
    pub(crate) fn release_reserved(&self, entity: Entity) {
        self.summon_placements.release(entity);
        let _ = self.entities.delete(entity);
    }

    pub fn new(world: &'a World, rng_seed: u64) -> Self {
        let _lap = crate::runtime::span_probe::tally("wa.cache");
        let summon_placements=world.try_fetch::<super::super::summon_navigation::PlacementReservations>()
            .map(|ledger|(*ledger).clone()).unwrap_or_default();
        let entities = world.entities();
        summon_placements.0.lock().unwrap_or_else(|p|p.into_inner())
            .retain(|entity,_|entities.is_alive(*entity));
        let faction=world.read_storage::<Faction>();
        Self {
            other_team_keys: Default::default(),
            field: Default::default(),
            summon_placements,
            entities,
            tattack: world.read_storage::<TAttack>(),
            pos: world.read_storage::<Pos>(),
            move_targets: world.has_value::<specs::storage::MaskedStorage<MoveTarget>>()
                .then(||world.read_storage::<MoveTarget>()),
            summoned: world.has_value::<specs::storage::MaskedStorage<SummonedUnit>>()
                .then(||world.read_storage::<SummonedUnit>()),
            unit_tags: world.has_value::<specs::storage::MaskedStorage<UnitTags>>()
                .then(||world.read_storage::<UnitTags>()),
            commands: world.has_value::<specs::storage::MaskedStorage<HeroCommandQueue>>()
                .then(||world.read_storage::<HeroCommandQueue>()),
            summon_host_movement: world.try_fetch::<super::super::tick::summon_tick::HostMovement>().map(Into::into),
            script_errors: world.try_fetch::<ScriptErrorLog>().map(Into::into),
            retired_positions: world.try_fetch::<RetiredPositions>().map(Into::into),
            projection: world.try_fetch::<crate::runtime::TeamProjectionRuntime>().map(Into::into),
            replica_identities: world.has_value::<specs::storage::MaskedStorage<crate::runtime::filtered_specs::ReplicaIdentity>>()
                .then(||world.read_storage::<crate::runtime::filtered_specs::ReplicaIdentity>()),
            facing: world.read_storage::<Facing>(),
            cprop: world.read_storage::<CProperty>(),
            unit: world.read_storage::<Unit>(),
            hero: world.read_storage::<Hero>(),
            unit_manas: world.has_value::<specs::storage::MaskedStorage<super::super::unit_mana::UnitMana>>()
                .then(||world.read_storage::<super::super::unit_mana::UnitMana>()),
            faction,
            creep: world.read_storage::<Creep>(),
            tower: world.read_storage::<Tower>(),
            is_building: world.read_storage::<IsBuilding>(),
            collision: world.read_storage::<CollisionRadius>(),
            tags: world.read_storage::<ScriptUnitTag>(),
            player_owner: world.read_storage::<PlayerOwner>(),
            buffs: world.read_resource::<BuffStore>().into(),
            searcher: world.read_resource::<Searcher>().into(),
            blocked: world.read_resource::<BlockedRegions>().into(),
            tick: world.read_resource::<Tick>().into(),
            rng_seed,
            walls: world.try_fetch::<crate::runtime::VisionOccluderSet>().map(Into::into),
            visibility: world.try_fetch::<crate::runtime::TeamVisibilityRuntime>().map(Into::into),
            moba: world.try_fetch::<crate::runtime::MobaMatch>().map(Into::into),
            attack_gate: world.try_fetch::<crate::runtime::filtered_specs::DisclosedAttackabilityGate>().map(Into::into),
            filtered: world.try_fetch::<crate::runtime::filtered_specs::DisclosedMovementPriority>().is_some(),
            damage_trace: super::super::damage_trace::enabled(world) || super::super::damage_types::tells(world),
            gold: world.has_value::<specs::storage::MaskedStorage<Gold>>().then(||world.read_storage::<Gold>()),
            filtered_components: world.has_value::<specs::storage::MaskedStorage<crate::runtime::filtered_specs::FilteredComponents>>()
                .then(||world.read_storage::<crate::runtime::filtered_specs::FilteredComponents>()),
            inventories: world.has_value::<specs::storage::MaskedStorage<crate::runtime::Inventory>>()
                .then(||world.read_storage::<crate::runtime::Inventory>()),
            night: super::super::rules::world::is_night(world),
            dt: world.try_fetch::<super::super::comp::DeltaTime>().map_or(Fixed64::ZERO, |dt| dt.0),
            attacks: world.try_fetch::<super::super::rules::attack::AttackRecords>().map(Into::into),
            scripted_multipliers: world.try_fetch::<super::super::rules::attack::ScriptedAttackMultipliers>().map(Into::into),
        }
    }
}

pub struct ParallelWorldAdapter<'a> {
    pub cache: &'a ParallelAdapterCache<'a>,
    invocation_rng_op: u32,
    random_request_base: u64,
    outcomes: Vec<Outcome>,
    overlay_pos: HashMap<Entity, Vec2>,
    /// A due scheduled step: statuses that expired in this tick still count as held.
    held_through_expiry: bool,
    /// A new life gets a held rank back (`ScriptEvent::SkillRelearn`): what the upgrade itself would
    /// schedule is dropped (`scheduled_effect::OF_UPGRADE`).
    relearning: bool,
    /// The invocation runs an accepted input (a cast or item use and its phase start): a team
    /// replica predicts the cooldown changes of this unit, its user. Any other (passive triggers,
    /// schedules, delays) and any other unit's takes them from the authority's CommittedCooldown only.
    input_driven: Option<Entity>,
    /// An order filter (status event ORDER_FILTER): `Some(refused)` while one runs (ext CANCEL_ORDER).
    order_filter: Option<bool>,
    cast_succeeded: bool,
    /// v3 `refund { cooldown = true }` (ext REFUND, E455): this cast's cooldown does not start.
    refund_cooldown: bool,
    /// v3 `refund { mana = true }` in an item's cast: the use commits without spending its mana.
    refund_mana: bool,
    /// Owner-visible code for a cast handler that did not succeed.
    cast_rejection: Option<&'static str>,
    /// The `Err` text of a cast handler that did not succeed (test cast trace).
    script_error: Option<String>,
    // An error before the first spawn must not look like an idle passive.
    tentacle_hook_failed: bool,
    /// The cast running now was released from a windup (ext CAST_RELEASED).
    cast_released: bool,
    /// The end of the vector cast running now (ext VECTOR_END).
    vector_end: Option<omoba_sim::Vec2>,
    /// The inventory slot of the item whose cast runs now (ext EVENT_ITEM_SLOT, E571).
    event_item_slot: Option<u32>,
    hook_panicked: bool,
    pub(super) tick_mana: Option<super::tick_mana::Hook>,
    pub(super) capped_caster: Option<(Entity, (u64,u64))>,
    pub(super) unmetered_forest: Option<Entity>,
    capped_limit: Option<Fixed64>,
    mana_transaction: bool,
    mana_views: HashMap<Entity, crate::runtime::ability_runtime::ManaPool>,
    mana_dirty: Vec<Entity>,
    mana_originals: HashMap<Entity, crate::runtime::ability_runtime::ManaPool>,
    overlay_facing: HashMap<Entity, Angle>,
    overlay_asd_count: HashMap<Entity, Fixed64>,
    projectile_hit_generation: Option<u8>,
    /// Test matches only (battle_log): the ability or item this hook runs, told before its heals.
    pub(crate) label: Option<String>,
    /// The ability an `on_ability_executed` status event is for (ext EVENT_ABILITY_ATTR).
    pub(crate) event_ability: Option<EventAbility>,
    /// A landed hit's total before mitigation in a damage status event (event_ability_attr::RAW_DAMAGE, E478).
    pub(crate) event_raw_damage: Fixed64,
    /// A status event hearing a landed hit: its holder, and the life that hit left it (FC-031).
    pub(crate) event_holder_life: Option<(Entity, Fixed64)>,
    /// A serial effect hook without a cast mana ledger (a status event) may spend a hero's mana
    /// as a one-shot relative set the host settles in order (E506; an orb's cost per attack).
    pub(crate) relative_mana: bool,
    projectile_origin: Option<ProjectileOrigin>,
    projectile_source_buffs: Option<BuffStore>,
    projectile_team_key: Option<String>,
    capture_cast_areas: bool,
    cues_emitted: u32,
    /// The last contents a hook gave, newest last: as text, whether it is an upgrade's, and read. A
    /// status goes on in as many rows as it has states.
    last_payloads: Vec<(String, bool, crate::runtime::ability_runtime::payload::Payload)>,
    cast_areas: Vec<(Vec2, Fixed64, Fixed64)>,
    pub(crate) allocation_allowed: bool,
    pub(crate) allocation_requested: bool,
    reserved_entities: Vec<Entity>,
}

pub struct ParallelProjectileQuery<'a> {
    cache: &'a ParallelAdapterCache<'a>,
    origin: Option<&'a ProjectileOrigin>,
}

/// The ability an `on_ability_executed` status event is for: its id (`item:<id>` for an item),
/// its cast point at the caster's rank, whether it toggles.
#[derive(Clone, Debug, PartialEq)]
pub(crate) struct EventAbility {
    pub id: String,
    pub cast_point: Fixed64,
    pub toggle: bool,
    /// Its v3 tags besides `toggle` (op::EVENT_ABILITY_TAG): an item used, an ultimate, a passive,
    /// `no_cast_trigger`.
    pub item: bool,
    pub ultimate: bool,
    pub passive: bool,
    pub no_cast_trigger: bool,
    /// Where it was cast (event_ability_attr::POINT).
    pub point: Vec2,
    /// Its cast range at the caster's rank (event_ability_attr::CAST_RANGE).
    pub cast_range: Fixed64,
    /// Its mana cost at the caster's rank (event_ability_attr::MANA_COST).
    pub mana_cost: Fixed64,
}

impl Drop for ParallelWorldAdapter<'_> {
    fn drop(&mut self) {
        for entity in self.reserved_entities.drain(..) {
            self.cache.summon_placements.release(entity);
            let _ = self.cache.entities.delete(entity);
        }
    }
}

pub struct ParallelTowerCooldownAccess<'a> {
    cache: &'a ParallelAdapterCache<'a>,
    outcomes: Vec<Outcome>,
    overlay: HashMap<Entity, Fixed64>,
}

pub struct ParallelTowerActiveAbilityAccess<'a> {
    cache: &'a ParallelAdapterCache<'a>,
    outcomes: Mutex<Vec<Outcome>>,
}

impl<'a> ParallelTowerActiveAbilityAccess<'a> {
    pub fn new(cache: &'a ParallelAdapterCache<'a>) -> Self {
        Self {
            cache,
            outcomes: Mutex::new(Vec::new()),
        }
    }

    pub fn finish(self) -> Vec<Outcome> {
        self.outcomes
            .into_inner()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
    }

    fn matching_state(
        &self,
        e: EntityHandle,
        ability_id: RStr<'_>,
    ) -> Option<&TowerActiveAbilityState> {
        let entity = ParallelWorldAdapter::handle_to_entity(e)?;
        let state = self.cache.tower.get(entity)?.active_ability.as_ref()?;
        (state.ability_id == ability_id.as_str()).then_some(state)
    }
}

impl TowerActiveAbilityAccess for ParallelTowerActiveAbilityAccess<'_> {
    fn get_tower_ability_active_remaining(&self, e: EntityHandle, ability_id: RStr<'_>) -> Fixed64 {
        self.matching_state(e, ability_id)
            .map(|state| state.active_remaining)
            .unwrap_or(Fixed64::ZERO)
    }

    fn get_tower_ability_activation_serial(&self, e: EntityHandle, ability_id: RStr<'_>) -> u32 {
        self.matching_state(e, ability_id)
            .map(|state| state.activation_serial)
            .unwrap_or(0)
    }

    fn reset_attack_backswing(&self, e: EntityHandle) {
        let Some(entity) = ParallelWorldAdapter::handle_to_entity(e) else {
            return;
        };
        let Some(base_interval) = self.cache.tattack.get(entity).map(|attack| attack.asd.v) else {
            return;
        };
        let stats = UnitStats::from_refs(
            &self.cache.buffs,
            self.cache.is_building.get(entity).is_some(),
        );
        let interval =
            (stats.base_attack_interval(base_interval, entity) / stats.final_attack_speed_mult(entity)).max(Fixed64::from_raw(1));
        self.outcomes
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .push(Outcome::ScriptSetAsdCount {
                entity,
                asd_count: interval,
            });
    }

    fn query_friendly_towers_in_range(
        &self,
        center: Vec2,
        radius: Fixed64,
        exclude: EntityHandle,
    ) -> RVec<EntityHandle> {
        let Some(excluded) = ParallelWorldAdapter::handle_to_entity(exclude) else {
            return RVec::new();
        };
        if radius < Fixed64::ZERO {
            return RVec::new();
        }
        let Some(origin_faction) = self.cache.faction.get(excluded) else {
            return RVec::new();
        };
        let origin_owner = self
            .cache
            .player_owner
            .get(excluded)
            .map(|owner| owner.player_id);
        let radius_squared = radius * radius;
        let mut matches = (
            &self.cache.entities,
            &self.cache.tower,
            &self.cache.pos,
            &self.cache.faction,
        )
            .join()
            .filter_map(|(entity, _, pos, faction)| {
                if entity == excluded || faction.team_id != origin_faction.team_id {
                    return None;
                }
                if let Some(owner) = origin_owner {
                    if self
                        .cache
                        .player_owner
                        .get(entity)
                        .map(|candidate| candidate.player_id)
                        != Some(owner)
                    {
                        return None;
                    }
                }
                let delta = pos.0 - center;
                (delta.x * delta.x + delta.y * delta.y <= radius_squared)
                    .then(|| ParallelWorldAdapter::entity_to_handle(entity))
            })
            .collect::<Vec<_>>();
        matches.sort_by_key(|handle| (handle.id, handle.gen));
        matches.into()
    }

    fn query_first_enemy_in_range(
        &self,
        center: Vec2,
        radius: Fixed64,
        of: EntityHandle,
    ) -> ROption<EntityHandle> {
        query_script_tower_enemy(self.cache, center, radius, of, TowerTargetPriority::First)
    }
}

impl<'a> ParallelTowerCooldownAccess<'a> {
    pub fn new(cache: &'a ParallelAdapterCache<'a>) -> Self {
        Self {
            cache,
            outcomes: Vec::new(),
            overlay: HashMap::new(),
        }
    }

    pub fn finish(self) -> Vec<Outcome> {
        self.outcomes
    }
}

impl TowerCooldownAccess for ParallelTowerCooldownAccess<'_> {
    fn get_tower_internal_cooldown(&self, e: EntityHandle) -> Fixed64 {
        let Some(ent) = ParallelWorldAdapter::handle_to_entity(e) else {
            return Fixed64::ZERO;
        };
        self.overlay
            .get(&ent)
            .copied()
            .or_else(|| {
                self.cache
                    .tower
                    .get(ent)
                    .map(|tower| tower.ultimate_cooldown)
            })
            .unwrap_or(Fixed64::ZERO)
    }

    fn start_tower_internal_cooldown(&mut self, e: EntityHandle, duration: Fixed64) {
        if let Some(ent) = ParallelWorldAdapter::handle_to_entity(e) {
            let duration = duration.max(Fixed64::ZERO);
            self.overlay.insert(ent, duration);
            self.outcomes.push(Outcome::ScriptSetTowerInternalCooldown {
                entity: ent,
                duration,
            });
        }
    }
}

impl<'a> ParallelProjectileQuery<'a> {
    pub fn new(cache: &'a ParallelAdapterCache<'a>) -> Self {
        Self { cache, origin: None }
    }

    pub fn with_origin(cache: &'a ParallelAdapterCache<'a>, origin: Option<&'a ProjectileOrigin>) -> Self {
        Self {cache, origin}
    }
}

impl ProjectileQuery for ParallelProjectileQuery<'_> {
    fn enemy_candidates_bounded(
        &self,
        center: Vec2,
        radius: Fixed64,
        of: EntityHandle,
        exclude: ROption<EntityHandle>,
        cap: u16,
    ) -> RVec<EntityHandle> {
        let Some(of_entity) = ParallelWorldAdapter::handle_to_entity(of) else {
            return RVec::new();
        };
        let Some(my_faction) = self.cache.faction.get(of_entity).or_else(||
            self.origin.filter(|origin|origin.source==of_entity && !self.cache.entities.is_alive(of_entity))
                .and_then(|origin|origin.script.as_ref()).and_then(|source|source.faction.as_ref())) else {
            return RVec::new();
        };
        let cap = usize::from(cap);
        if cap == 0 || radius <= Fixed64::ZERO {
            return RVec::new();
        }
        let excluded = match exclude {
            RSome(handle) => ParallelWorldAdapter::handle_to_entity(handle),
            RNone => None,
        };
        // Spatial retrieval stays explicitly bounded. Small overscan absorbs the one
        // exclusion plus allied/stale entries without falling back to a full ECS join.
        let search_cap = cap.saturating_mul(4).saturating_add(1).min(64);
        let spatial = self.cache.searcher.creep.search_nn_bounded(
            vek::Vec2::new(center.x.to_f32_for_render(), center.y.to_f32_for_render()),
            radius.to_f32_for_render(),
            search_cap,
        );
        let radius_squared = radius * radius;
        let mut candidates: Vec<(Fixed64, EntityHandle)> = spatial
            .into_iter()
            .filter_map(|candidate| {
                if Some(candidate.e) == excluded {
                    return None;
                }
                let faction = self.cache.faction.get(candidate.e)?;
                if faction.team_id == my_faction.team_id {
                    return None;
                }
                let pos = self.cache.pos.get(candidate.e)?.0;
                let distance_squared = pos.distance_squared(center);
                if distance_squared > radius_squared {
                    return None;
                }
                Some((
                    distance_squared,
                    ParallelWorldAdapter::entity_to_handle(candidate.e),
                ))
            })
            .collect();
        candidates.sort_by(|(distance_a, entity_a), (distance_b, entity_b)| {
            distance_a
                .partial_cmp(distance_b)
                .unwrap_or(std::cmp::Ordering::Equal)
                .then_with(|| (entity_a.id, entity_a.gen).cmp(&(entity_b.id, entity_b.gen)))
        });
        candidates.truncate(cap);
        candidates
            .into_iter()
            .map(|(_, entity)| entity)
            .collect::<Vec<_>>()
            .into()
    }
}

fn select_script_tower_target(
    priority: TowerTargetPriority,
    candidates: &[DisIndex],
    creeps: &ReadStorage<'_, Creep>,
    cprops: &ReadStorage<'_, CProperty>,
) -> Option<Entity> {
    candidates
        .iter()
        .min_by(|a, b| compare_script_tower_targets(priority, a, b, creeps, cprops))
        .map(|candidate| candidate.e)
}

fn query_script_tower_enemy(
    cache: &ParallelAdapterCache<'_>,
    center: Vec2,
    radius: Fixed64,
    of: EntityHandle,
    priority: TowerTargetPriority,
) -> ROption<EntityHandle> {
    query_script_tower_enemy_with_source(cache,center,radius,of,priority,None)
}

fn query_script_tower_enemy_with_source(
    cache:&ParallelAdapterCache<'_>,center:Vec2,radius:Fixed64,of:EntityHandle,
    priority:TowerTargetPriority,source:Option<&ProjectileScriptSource>,
) -> ROption<EntityHandle> {
    let Some(of_ent) = ParallelWorldAdapter::handle_to_entity(of) else {
        return RNone;
    };
    let my_team = match cache.faction.get(of_ent).or_else(||source.and_then(|source|source.faction.as_ref())) {
        Some(faction) => faction.team_id,
        None => return RNone,
    };
    let center_f = vek::Vec2::new(center.x.to_f32_for_render(), center.y.to_f32_for_render());
    let radius_f = radius.to_f32_for_render();
    let mut candidates = Vec::new();
    for candidate in
        cache
            .searcher
            .creep
            .search_nn(center_f, radius_f, cache.searcher.creep.count().max(1))
    {
        let Some(faction) = cache.faction.get(candidate.e) else {
            continue;
        };
        let target_creep = cache.creep.get(candidate.e);
        let camo_visible = match (cache.tower.get(of_ent).or_else(||source.and_then(|source|source.tower.as_ref())), target_creep) {
            (Some(tower), Some(creep)) => tower_can_target_creep(tower, creep),
            _ => true,
        };
        if faction.team_id != my_team && target_creep.is_some() && camo_visible {
            candidates.push(candidate);
        }
    }
    select_script_tower_target(priority, &candidates, &cache.creep, &cache.cprop)
        .map(ParallelWorldAdapter::entity_to_handle)
        .map_or(RNone, RSome)
}

fn compare_script_tower_targets(
    priority: TowerTargetPriority,
    a: &DisIndex,
    b: &DisIndex,
    creeps: &ReadStorage<'_, Creep>,
    cprops: &ReadStorage<'_, CProperty>,
) -> std::cmp::Ordering {
    use std::cmp::Ordering;
    let primary = match priority {
        TowerTargetPriority::First => {
            let ar = creeps
                .get(a.e)
                .map(|c| c.path_remaining_distance)
                .unwrap_or_else(|| Fixed64::from_i32(1_000_000));
            let br = creeps
                .get(b.e)
                .map(|c| c.path_remaining_distance)
                .unwrap_or_else(|| Fixed64::from_i32(1_000_000));
            ar.partial_cmp(&br).unwrap_or(Ordering::Equal)
        }
        TowerTargetPriority::Last => {
            let ar = creeps
                .get(a.e)
                .map(|c| c.path_remaining_distance)
                .unwrap_or_else(|| Fixed64::from_i32(1_000_000));
            let br = creeps
                .get(b.e)
                .map(|c| c.path_remaining_distance)
                .unwrap_or_else(|| Fixed64::from_i32(1_000_000));
            br.partial_cmp(&ar).unwrap_or(Ordering::Equal)
        }
        TowerTargetPriority::Nearest => a.dis.partial_cmp(&b.dis).unwrap_or(Ordering::Equal),
        TowerTargetPriority::Farthest => b.dis.partial_cmp(&a.dis).unwrap_or(Ordering::Equal),
        TowerTargetPriority::HighestHealth => {
            let ahp = cprops.get(a.e).map(|p| p.hp).unwrap_or(Fixed64::ZERO);
            let bhp = cprops.get(b.e).map(|p| p.hp).unwrap_or(Fixed64::ZERO);
            bhp.partial_cmp(&ahp).unwrap_or(Ordering::Equal)
        }
        TowerTargetPriority::LowestHealth => {
            let ahp = cprops.get(a.e).map(|p| p.hp).unwrap_or(Fixed64::ZERO);
            let bhp = cprops.get(b.e).map(|p| p.hp).unwrap_or(Fixed64::ZERO);
            ahp.partial_cmp(&bhp).unwrap_or(Ordering::Equal)
        }
    };
    primary.then_with(|| a.e.id().cmp(&b.e.id()))
}

/// The id `team`'s replica knows `entity` by, from either side: a replica holds its own, the
/// authority every team's. None while that team has no such unit.
pub(crate) fn shared_unit_id(world: &World, team: i32, entity: Entity) -> Option<u64> {
    use crate::runtime::filtered_specs::{DisclosedMovementPriority, ReplicaIdentity};
    if world.has_value::<DisclosedMovementPriority>() {
        return world.has_value::<specs::storage::MaskedStorage<ReplicaIdentity>>()
            .then(|| world.read_storage::<ReplicaIdentity>().get(entity).map(|id| id.replica_id)).flatten();
    }
    world.try_fetch::<crate::runtime::TeamProjectionRuntime>()?.replica_id(u32::try_from(team).ok()?, crate::runtime::canonical_entity_id(entity))
}

/// [`ParallelWorldAdapter::unit_order`] outside a script: the order of units for something `team` owns.
pub(crate) fn world_unit_order(world: &World, team: i32, entity: Entity) -> (i64, i64, u64, u32, i32) {
    let at = world.read_storage::<Pos>().get(entity).map_or((0, 0), |pos| (pos.0.x.raw(), pos.0.y.raw()));
    (at.0, at.1, shared_unit_id(world, team, entity).unwrap_or(u64::MAX), entity.id(), entity.gen().id())
}

impl ParallelAdapterCache<'_> {
    /// What the replica of `faction`'s team calls `entity`, on either side ([`shared_unit_id`]).
    fn shared_id(&self, faction: Option<&Faction>, entity: Entity) -> Option<u64> {
        match (&self.replica_identities, &self.projection) {
            (Some(ids), _) if self.filtered => ids.get(entity).map(|id| id.replica_id),
            (_, Some(projection)) => faction.and_then(|faction| u32::try_from(faction.team_id).ok())
                .and_then(|team| projection.replica_id(team, crate::runtime::canonical_entity_id(entity))),
            _ => None,
        }
    }

    /// What `unit`'s own team calls it; without teams' replicas (TD, a bare world) its entity id.
    pub(crate) fn own_shared_id(&self, unit: Entity) -> u64 {
        if !self.filtered && self.projection.is_none() { return u64::from(unit.id()); }
        self.shared_id(self.faction.get(unit), unit).unwrap_or(0)
    }
}

impl<'a> ParallelWorldAdapter<'a> {
    /// Whether a query lists the unit: on a team replica, only what the authority disclosed. The
    /// body a script raised here ahead of the authority (a summon) stands beside its disclosed one,
    /// so listing both would count that unit twice.
    fn listed(&self, entity: Entity) -> bool {
        !self.cache.filtered || self.cache.replica_identities.as_ref().is_none_or(|ids| ids.get(entity).is_some())
    }

    /// The order of units for `of`'s script, the same on the authority and on the replica of `of`'s
    /// team, the only one that runs it: position, then the id that replica knows the unit by. Not
    /// health: the replica hears of this tick's damage and healing only as the tick ends, so two
    /// teams casting at once saw the same units in another order. The entity id comes last, for units the replica does not have: the two worlds number
    /// theirs differently, so an entity id picked different units among equally near lane creeps
    /// (靈都宮燈, W13's seeds 1107 and 1202).
    fn unit_order(&self, of: Entity, entity: Entity) -> (i64, i64, u64, u32, i32) {
        self.order_for_faction(self.source_faction(of), entity)
    }

    fn order_for_faction(&self, faction: Option<&Faction>, entity: Entity) -> (i64, i64, u64, u32, i32) {
        let at = self.cache.pos.get(entity).map_or((0, 0), |pos| (pos.0.x.raw(), pos.0.y.raw()));
        let shared = self.cache.shared_id(faction, entity);
        (at.0, at.1, shared.unwrap_or(u64::MAX), entity.id(), entity.gen().id())
    }

    pub fn new(cache: &'a ParallelAdapterCache<'a>, invocation_entity: Entity) -> Self {
        Self::new_with_random_ordinal(cache, invocation_entity, 0)
    }

    pub fn new_with_random_ordinal(
        cache: &'a ParallelAdapterCache<'a>,
        _invocation_entity: Entity,
        stable_invocation_ordinal: u64,
    ) -> Self {
        Self {
            cache,
            invocation_rng_op: 0,
            random_request_base: stable_invocation_ordinal.saturating_mul(1024),
            outcomes: Vec::new(),
            overlay_pos: HashMap::new(),
            held_through_expiry: false,
            relearning: false,
            input_driven: None,
            order_filter: None,
            cast_succeeded: false,
            refund_cooldown: false,
            refund_mana: false,
            cast_rejection: None,
            script_error: None,
            tentacle_hook_failed: false,
            cast_released: false,
            vector_end: None,
            event_item_slot: None,
            hook_panicked: false,
            tick_mana: None,
            capped_caster: None,
            unmetered_forest: None,
            capped_limit: None,
            mana_transaction: false,
            mana_views: HashMap::new(),
            mana_dirty: Vec::new(),
            mana_originals: HashMap::new(),
            overlay_facing: HashMap::new(),
            overlay_asd_count: HashMap::new(),
            projectile_hit_generation: None,
            projectile_origin: None,
            projectile_source_buffs: None,
            projectile_team_key: None,
            capture_cast_areas: false,
            cues_emitted: 0,
            last_payloads: Vec::new(),
            cast_areas: Vec::new(),
            allocation_allowed: true,
            allocation_requested: false,
            reserved_entities: Vec::new(),
            label: None,
            event_ability: None,
            event_raw_damage: Fixed64::ZERO,
            event_holder_life: None,
            relative_mana: false,
        }
    }

    pub fn finish(self) -> Vec<Outcome> {
        let mut this = self;
        this.reserved_entities.clear(); // ownership transfers to outcomes
        let mut outcomes = std::mem::take(&mut this.outcomes);
        // A team replica does not predict a cooldown change no accepted input caused: it may lack
        // the authority's state that decided it (a rebased replica relearns its passives without
        // their statuses or schedule phase, 小島貞興舊版 法術護盾). The settled remaining arrives as
        // CommittedCooldown in the same frame. Nor another unit's cooldown (茶茶's 重創 puts a random
        // ready ability of its target on cooldown): the replica may pick another one.
        if this.cache.filtered {
            let user = this.input_driven;
            outcomes.retain(|outcome| !matches!(outcome, Outcome::AddBuff { target, buff_id, payload, .. }
                if user != Some(*target) && super::super::hero_command::cooldown_ability(buff_id, payload).is_some()));
        }
        outcomes
    }

    /// See `input_driven`.
    pub(crate) fn mark_input_driven(&mut self, user: Entity) { self.input_driven = Some(user); }
    /// This invocation is an order filter; [`Self::order_refused`] tells whether it refused.
    pub(crate) fn mark_order_filter(&mut self) { self.order_filter = Some(false); }
    pub(crate) fn order_refused(&self) -> bool { self.order_filter == Some(true) }

    pub fn mark_cast_succeeded(&mut self) { self.cast_succeeded = true; }

    /// Only the A09 owner hook may prefix W with T's two passive summons.
    /// A generated passive can report an error without failing execute; reject
    /// truncated output here, before the dispatch ledger or cues are committed.
    pub(super) fn complete_elder_cast(&self, caster: Entity, hook: usize, body: usize) -> bool {
        if self.tentacle_hook_failed { return false; }
        let Some(prefix) = self.outcomes.get(hook..body) else { return false };
        let Some(main) = self.outcomes.get(body..) else { return false };
        let mut elders = main.iter().filter_map(|row| match row {
            Outcome::SpawnSummoned { entity, owner, unit_id, .. } => Some((*entity, *owner, unit_id.as_str())),
            _ => None,
        });
        let Some((elder, owner, "a09_treant_elder")) = elders.next() else { return false };
        if owner != caster || elders.next().is_some() { return false; }
        let mut summons = prefix.iter().filter_map(|row| match row {
            Outcome::SpawnSummoned { entity, owner, unit_id, .. } => Some((*entity, *owner, unit_id.as_str())),
            _ => None,
        });
        let Some(first) = summons.next() else { return true };
        let Some(second) = summons.next() else { return false };
        const HERO: &str = "hachisuka_masakatsu";
        if summons.next().is_some() || first.0 == second.0 || self.retired_source(caster).is_some()
            || self.cache.unit.get(caster).is_none_or(|u| u.id != HERO)
            || self.cache.tags.get(caster).is_none_or(|tag| tag.unit_id != HERO)
            || !self.cache.buffs.has(caster, "a09_deep_tentacles")
            || self.cache.buffs.has(caster, "a09t_lock")
        { return false; }
        let marked = |entity, name: &str| prefix.iter().any(|row| matches!(row,
            Outcome::AddBuff { target, buff_id, .. } if *target == entity && buff_id == name));
        // The on-hit marker records the original caster including generation.
        let sourced = |entity| prefix.iter().any(|row| match row {
            Outcome::AddBuff { target, buff_id, payload, .. }
                if *target == entity && buff_id == "a09t_tentacle" =>
                super::super::status_event::Spec::from_payload(payload).is_some_and(|event|
                    event.ability == "a09_deep_tentacles" && event.status == "a09t_tentacle"
                        && Self::handle_to_entity(event.source) == Some(caster)),
            _ => false,
        });
        [first, second].into_iter().all(|(entity, owner, id)|
            owner == caster && entity != elder && id == "a09_tentacle"
                && marked(entity, "a09_tentacle_passive") && sourced(entity))
            && marked(caster, "a09t_lock")
    }

    /// How many outcomes this invocation has produced so far.
    pub(crate) fn outcome_count(&self) -> usize { self.outcomes.len() }

    /// Life steal of a landed attack (the items' own `on_attack_hit`, scaled by the target's bonus
    /// armor): a team replica knows neither an enemy's bonus armor nor whether it evaded, so it
    /// leaves the heals produced since `at` to the authority's vitals.
    pub(crate) fn leave_attack_heals_to_authority(&mut self, at: usize) {
        if !self.cache.filtered { return; }
        let since = self.outcomes.split_off(at.min(self.outcomes.len()));
        self.outcomes.extend(since.into_iter().filter(|outcome| !matches!(outcome, Outcome::ScriptHeal { .. })));
    }

    /// Puts `outcomes` before everything produced since `at` (a rule that precedes a cast's own effects).
    pub(crate) fn insert_outcomes(&mut self, at: usize, outcomes: Vec<Outcome>) {
        let at = at.min(self.outcomes.len());
        self.outcomes.splice(at..at, outcomes);
    }

    pub(crate) fn note_cast_rejection(&mut self, code: &'static str) { self.cast_rejection = Some(code); }

    pub(crate) fn cast_rejection(&self) -> Option<&'static str> { self.cast_rejection }
    pub(crate) fn note_script_error(&mut self, error: String) { self.script_error = Some(error); }
    /// The cast about to run was released from a windup (ext CAST_RELEASED).
    pub(crate) fn set_cast_released(&mut self, released: bool) { self.cast_released = released; }
    /// The end of the vector cast about to run (ext VECTOR_END).
    pub(crate) fn set_vector_end(&mut self, end: Option<omoba_sim::Vec2>) { self.vector_end = end; }
    /// The item cast about to run is the one in this inventory slot (ext EVENT_ITEM_SLOT).
    pub(crate) fn set_event_item_slot(&mut self, slot: Option<u32>) { self.event_item_slot = slot; }
    pub(crate) fn take_script_error(&mut self) -> Option<String> { self.script_error.take() }

    pub(crate) fn stage_recovery_channel(&mut self,caster:Entity,spec:super::super::recovery_channel::Spec)->bool {
        let Some(owner)=self.cache.player_owner.get(caster).map(|owner|owner.player_id).filter(|owner|*owner>0)else{return false;};
        let Some(state)=self.cache.moba.as_ref()else{return false;};
        if !spec.valid() || !self.cache.entities.is_alive(caster) || self.cache.hero.get(caster).is_none()
            || self.cache.cprop.get(caster).is_none_or(|props|props.hp<=Fixed64::ZERO)
            || self.cache.buffs.is_silenced(caster) || self.cache.buffs.is_stunned(caster)
            || state.phase!=crate::runtime::MobaMatchPhase::Playing || state.is_recalling(caster)
            || !state.heroes.iter().any(|hero|hero.player_id==owner&&hero.entity==Some(caster))
            || self.cache.pos.get(caster).is_none_or(|pos|pos.0.x.raw().unsigned_abs()>omoba_sim::terrain::MAX_GEOMETRY_RAW as u64
                ||pos.0.y.raw().unsigned_abs()>omoba_sim::terrain::MAX_GEOMETRY_RAW as u64) {return false;}
        self.outcomes.push(Outcome::ScriptRecoveryChannel {caster,owner,amount:spec.amount,duration:spec.duration,interval:spec.interval});true
    }

    /// G-2 pulse channel start. Range and target are checked here so the owner
    /// sees OUT_OF_RANGE/INVALID_TARGET; settlement rechecks on live state.
    pub(crate) fn stage_ability_channel(&mut self,caster:Entity,skill_id:&str,level:u8,target:&Target,
        spec:super::super::ability_channel::Spec)->bool {
        use super::super::ability_channel::Anchor;
        use super::super::command_outcome as code;
        use omoba_content_model::ChannelAnchor;
        let Some(owner)=self.cache.player_owner.get(caster).map(|owner|owner.player_id).filter(|owner|*owner>0)else{return false;};
        // A replica has no MobaMatch: it admits from the same caster state, so
        // its own-team cooldown and channel stay deterministic (split16).
        // A hero channels for itself; its summon channels for it (ability_channel::controller, E633).
        let controller=if self.cache.hero.get(caster).is_some() {Some(caster)} else {
            self.cache.summoned.as_ref().and_then(|summoned|summoned.get(caster)).filter(|summon|!summon.is_expired())
                .map(|summon|summon.summoner).filter(|hero|self.cache.entities.is_alive(*hero)&&self.cache.hero.get(*hero).is_some())
        };
        let Some(controller)=controller else {return false;};
        if !spec.valid() || !self.cache.entities.is_alive(caster)
            || self.cache.cprop.get(caster).is_none_or(|props|props.hp<=Fixed64::ZERO)
            || self.cache.moba.as_ref().is_some_and(|state|state.phase!=crate::runtime::MobaMatchPhase::Playing || state.is_recalling(caster)
                || !state.heroes.iter().any(|hero|hero.player_id==owner&&hero.entity==Some(controller))) {return false;}
        if self.cache.buffs.is_silenced(caster) {self.note_cast_rejection(code::SILENCED);return false;}
        let Some(origin)=self.cache.pos.get(caster).map(|pos|pos.0)else{return false;};
        let (anchor,point)=match (spec.anchor,target) {
            (ChannelAnchor::SelfOrigin,_)=>(Anchor::Origin,origin),
            (ChannelAnchor::Point,Target::Point(point))=>(Anchor::Point(*point),*point),
            (ChannelAnchor::Unit,Target::Entity(handle))=>{
                let unit=Self::handle_to_entity(*handle).filter(|unit|*unit!=caster && self.cache.entities.is_alive(*unit)
                    && self.cache.cprop.get(*unit).is_some_and(|props|props.hp>Fixed64::ZERO)
                    && match (self.cache.faction.get(caster),self.cache.faction.get(*unit)) {(Some(own),Some(other))=>own.is_hostile_to(other),_=>false});
                let Some(unit)=unit else {self.note_cast_rejection(code::INVALID_TARGET);return false;};
                let Some(point)=self.cache.pos.get(unit).map(|pos|pos.0) else {self.note_cast_rejection(code::INVALID_TARGET);return false;};
                (Anchor::Unit(unit),point)
            }
            _=>{self.note_cast_rejection(code::INVALID_TARGET);return false;}
        };
        if anchor!=Anchor::Origin && !crate::runtime::native::ability_channel::within_range(&spec,origin,point) {self.note_cast_rejection(code::OUT_OF_RANGE);return false;}
        self.outcomes.push(Outcome::ScriptAbilityChannel {caster,owner,skill_id:skill_id.to_owned(),level,spec,anchor});true
    }

    pub fn set_projectile_origin(&mut self, origin: Option<ProjectileOrigin>) {
        self.projectile_team_key=origin.as_ref().and_then(|origin|origin.script.as_ref())
            .and_then(|source|source.faction.as_ref()).map(|faction|format!("team:{}",faction.team_id));
        self.projectile_source_buffs = origin.as_ref()
            .filter(|origin|!self.cache.entities.is_alive(origin.source))
            .and_then(|origin|origin.script.as_ref().map(|source| {
                let mut buffs=BuffStore::default();
                for (id,remaining,payload) in &source.buffs {buffs.add(origin.source,id,*remaining,payload.clone());}
                buffs
            }));
        self.projectile_origin=origin;
    }

    fn retired_source(&self, entity: Entity) -> Option<&ProjectileScriptSource> {
        self.projectile_origin.as_ref().filter(|origin|origin.source==entity && !self.cache.entities.is_alive(entity))
            .and_then(|origin|origin.script.as_deref())
    }
    pub(crate) fn projectile_script_id(&self, entity:Entity)->Option<String> {
        self.retired_source(entity).map(|source|source.unit_id.clone())
    }
    fn source_attack(&self, entity:Entity)->Option<&TAttack> {
        match self.retired_source(entity) {Some(source)=>source.attack.as_ref(),None=>self.cache.tattack.get(entity)}
    }
    fn source_property(&self, entity:Entity)->Option<&CProperty> {
        match self.retired_source(entity) {Some(source)=>source.property.as_ref(),None=>self.cache.cprop.get(entity)}
    }
    fn source_unit(&self, entity:Entity)->Option<&Unit> {
        match self.retired_source(entity) {Some(source)=>source.unit.as_ref(),None=>self.cache.unit.get(entity)}
    }
    pub(crate) fn source_ability_levels(&self,entity:Entity)->Vec<(String,u8)> {
        if let Some(source)=self.retired_source(entity) {return source.ability_levels.clone();}
        let Some(hero)=self.cache.hero.get(entity).filter(|h|h.ability_levels.len()<=64) else{return Vec::new();};
        let mut levels:Vec<_>=hero.ability_levels.iter().filter_map(|(id,rank)|
            u8::try_from(*rank).ok().filter(|rank|*rank>0).map(|rank|(id.clone(),rank))).collect();
        levels.sort();levels
    }
    /// The scripts whose passives hear `entity`'s attacks: its learned abilities (`false`) and, once
    /// per item kind it wears, each worn item's generated script at rank 1 (`true`; the item's own
    /// ability id, game_processor::item_script_id). An item's passive is the item's, so a retired
    /// source (a projectile whose owner is gone) carries only its abilities.
    pub(crate) fn source_passive_scripts(&self,entity:Entity)->Vec<(String,u8,bool)> {
        let mut rows:Vec<(String,u8,bool)>=self.source_ability_levels(entity).into_iter().map(|(id,rank)|(id,rank,false)).collect();
        if self.retired_source(entity).is_none() {
            if let Some(inventory)=self.cache.inventories.as_ref().and_then(|rows|rows.get(entity)) {
                let mut items:Vec<&'static str>=inventory.items()
                    .filter_map(|(_,item)|super::super::game_processor::item_script_id(&item.item_id)).collect();
                items.sort();items.dedup();
                for script in items {
                    if !rows.iter().any(|(id,_,_)|id==script) {rows.push((script.to_owned(),1,true));}
                }
            }
        }
        rows
    }
    fn source_faction(&self, entity:Entity)->Option<&Faction> {
        match self.retired_source(entity) {Some(source)=>source.faction.as_ref(),None=>self.cache.faction.get(entity)}
    }
    fn source_tower(&self, entity:Entity)->Option<&Tower> {
        match self.retired_source(entity) {Some(source)=>source.tower.as_ref(),None=>self.cache.tower.get(entity)}
    }
    fn source_is_building(&self, entity:Entity)->bool {
        match self.retired_source(entity) {Some(source)=>source.building,None=>self.cache.is_building.get(entity).is_some()}
    }
    /// v3 `is_visible_to(x, u)` (E312): whether `u`'s team can see `x`, from what the authority and
    /// the team replica both hold. A team always sees its own units. The authority reads the team's
    /// disclosed set of the latest Wave B; a replica holds exactly its team's disclosed units, and for
    /// its own units the disclosed enemy sight (`DISCLOSED_ENEMY_SIGHT_COMPONENT_SCHEMA_ID`), written
    /// from that same Wave B. A viewer outside the two teams sees nothing.
    fn is_visible_to(&self, x: EntityHandle, u: EntityHandle) -> bool {
        use crate::runtime::native::combat_acquisition::DisclosureContext;
        let alive = |handle| Self::handle_to_entity(handle).filter(|entity| self.cache.entities.is_alive(*entity));
        let (Some(x), Some(u)) = (alive(x), alive(u)) else { return false; };
        let Some(viewer) = self.cache.faction.get(u) else { return false; };
        let team = viewer.team_id.max(0) as u32;
        if crate::runtime::opposing_team(team).is_none() { return false; }
        if self.cache.faction.get(x).is_some_and(|faction| faction.team_id.max(0) as u32 == team) { return true; }
        if let Some(bytes) = self.cache.filtered_components.as_ref().and_then(|rows| rows.get(x))
            .and_then(|row| row.0.get(&crate::runtime::DISCLOSED_ENEMY_SIGHT_COMPONENT_SCHEMA_ID)) {
            return crate::runtime::decode_disclosed_enemy_sight(bytes) == Some(true);
        }
        DisclosureContext::resolve(self.cache.filtered, self.cache.moba.is_some(), self.cache.visibility.as_deref())
            .allows(Some(viewer), crate::runtime::selective::CanonicalEntityKey { id: x.id(), generation: x.gen().id() as u32 })
    }
    fn source_buffs(&self, entity:Entity)->&BuffStore {
        if self.retired_source(entity).is_some() {self.projectile_source_buffs.as_ref().unwrap_or(&self.cache.buffs)}
        else {&self.cache.buffs}
    }
    /// ext UNIT_ATTR: a v3 unit attribute (omb_script_abi::ext::unit_attr); `None` for an unknown name.
    fn unit_attr(&self, unit:EntityHandle, attr:&str)->Option<omb_script_abi::ext::ExtValue> {
        use omb_script_abi::ext::{unit_attr as name, ExtValue as V};
        let _lap=crate::runtime::span_probe::tally(match attr {name::GOLD=>"at.gold",name::GOLD_BOUNTY=>"at.bounty",name::LOOK=>"at.look",
            name::ATTACK_SPEED_MULT|name::AVG_ATTACK|name::BONUS_ARMOR=>"at.stats",tag if tag.starts_with(name::STATUS_TAG_PREFIX)=>"at.status_tag",tag if tag.starts_with(name::TAG_PREFIX)=>"at.tag",_=>"at.rest"});
        use super::super::attributes::AttributeTotals;
        use super::super::rules::vocab::state;
        let entity=Self::handle_to_entity(unit).filter(|entity|self.cache.entities.is_alive(*entity));
        let buffs=|entity:Entity|self.source_buffs(entity);
        let has=|state:&str|entity.is_some_and(|entity|buffs(entity).has(entity,state));
        let num=|f:&dyn Fn(Entity)->Option<Fixed64>|V::Num(entity.and_then(f).unwrap_or(Fixed64::ZERO));
        let hero=entity.and_then(|entity|self.cache.hero.get(entity));
        let totals=|entity:Entity|hero.map(|hero|AttributeTotals::of(hero,buffs(entity),entity));
        let handle=|of:Option<Entity>|of.filter(|of|self.cache.entities.is_alive(*of)).map_or(V::None,|of|V::Unit(Self::entity_to_handle(of)));
        Some(match attr {
            name::LEVEL=>V::Num(match (entity,hero) {(Some(_),Some(hero))=>Fixed64::from_i32(hero.level),(Some(_),None)=>Fixed64::ONE,_=>Fixed64::ZERO}),
            name::STR=>num(&|e|totals(e).map(|t|t.strength)),
            name::AGI=>num(&|e|totals(e).map(|t|t.agility)),
            name::INT=>num(&|e|totals(e).map(|t|t.intelligence)),
            name::MAX_MANA=>num(&|e|self.mana_views.get(&e).map(|pool|pool.maximum())
                .or_else(||hero.and_then(|hero|hero.mana_pool.as_ref()).map(|pool|pool.maximum()))
                .or_else(||self.cache.unit_mana(e).map(|mana|mana.pool.maximum()))),
            name::IS_ILLUSION=>V::Bool(has(state::ILLUSION)),
            name::IS_SUMMON=>V::Bool(!has(state::ILLUSION)
                && entity.is_some_and(|e|self.cache.summoned.as_ref().is_some_and(|rows|rows.get(e).is_some()))),
            name::ILLUSION_DAMAGE=>num(&|e|Some(super::super::illusion::physical_outgoing(buffs(e),e))),
            name::IS_CHANNELING=>V::Bool(has(super::super::ability_channel::STATUS)),
            name::IS_INVULNERABLE=>V::Bool(has(state::INVULNERABLE)),
            name::IS_INVISIBLE=>V::Bool(entity.is_some_and(|e|buffs(e).stealth_level(e)>0)),
            name::IS_CREEP=>V::Bool(entity.is_some_and(|e|self.cache.creep.get(e).is_some())),
            name::IS_NEUTRAL=>V::Bool(entity.and_then(|e|self.cache.faction.get(e)).is_some_and(|faction|
                matches!(faction.faction_id,FactionType::Neutral|FactionType::HostileNeutral))),
            name::IS_RANGED=>V::Bool(entity.is_some_and(|e|self.source_attack(e).is_some()
                && super::super::rules::attack::is_ranged(buffs(e),e,true))),
            // A dead owner stays one while its last position is kept: its own on_death finds its summons (E672, FC-107).
            name::OWNER=>entity.and_then(|e|self.cache.summoned.as_ref()?.get(e).map(|summon|summon.summoner))
                .filter(|of|self.cache.entities.is_alive(*of)
                    ||self.cache.retired_positions.as_ref().is_some_and(|rows|rows.get(*of).is_some()))
                .map_or(V::None,|of|V::Unit(Self::entity_to_handle(of))),
            name::HERO=>handle(entity.and_then(|mut e|{
                // a bounded walk: a summon chain is short and never a cycle, but a script cannot loop the host
                for _ in 0..8 {
                    if self.cache.hero.get(e).is_some() { return Some(e); }
                    e=self.cache.summoned.as_ref()?.get(e)?.summoner;
                }
                None
            })),
            name::LOOK=>match entity.and_then(|e|self.cache.hero.get(e).map(|hero|hero.id.clone())
                .or_else(||crate::runtime::native::illusion::look(self.source_buffs(e),e).map(str::to_owned))) {
                Some(id)=>V::Str(id.as_str().into()),None=>V::None,
            },
            name::ATTACK_TARGET=>handle(entity.and_then(|e|self.source_attack(e)?.committed_target)),
            name::ATTACK_SPEED_MULT=>num(&|e|Some(UnitStats::from_refs(buffs(e),self.source_is_building(e)).final_attack_speed_mult(e))),
            name::PROJECTILE_SPEED=>num(&|e|self.source_attack(e).map(|attack|attack.bullet_speed)),
            // The launch amount of rules::attack (game_processor's launch), before the critical.
            name::AVG_ATTACK=>num(&|e|self.source_attack(e).map(|attack|
                UnitStats::from_refs(buffs(e),self.source_is_building(e)).normal_attack_physical(attack.atk_physic.v,e))),
            name::BONUS_ARMOR=>num(&|e|self.source_property(e).map(|property|
                UnitStats::from_refs(buffs(e),self.source_is_building(e)).final_armor(property.def_physic,e)-property.def_physic)),
            name::BASE_MAGIC_RESIST=>num(&|e|self.source_property(e).map(|property|property.def_magic)),
            name::BASE_ATTACK_RANGE=>num(&|e|self.source_attack(e).map(|attack|attack.range.v)),
            // E538: the faction's team id (LANDMARK's team).
            name::TEAM=>num(&|e|Some(self.source_faction(e).map_or(Fixed64::ZERO,|f|Fixed64::from_i32(f.team_id)))),
            name::COLLISION_RADIUS=>num(&|e|Some(self.cache.collision.get(e).map_or(Fixed64::ZERO,|r|r.0.max(Fixed64::ZERO)))),
            name::CAST_RANGE_BONUS=>num(&|e|Some(buffs(e).sum_add(e,omb_script_abi::stat_keys::StatKey::CastRangeBonus)
                +buffs(e).sum_add(e,omb_script_abi::stat_keys::StatKey::CastRangeBonusStacking))),
            // The unit's own pool, else the pool of a unit its player owns that has one (a summon's hero).
            name::ATTACK_DAMAGE=>num(&|e|self.cache.attacks.as_ref()?.0.get(&e).filter(|record|record.launched)
                .map(|record|record.launch_physical*record.critical.unwrap_or(Fixed64::ONE))),
            name::ATTACK_EFFECT_MULTIPLIER=>num(&|e|self.cache.scripted_multipliers.as_ref().and_then(|rows|rows.of(e,self.cache.tick.0))
                .or_else(||self.cache.attacks.as_ref()?.0.get(&e).map(|record|record.effect_multiplier))),
            name::GOLD_BOUNTY=>num(&|e|{
                let gold=super::super::moba_match::unit_gold_bounty(self.cache.moba.as_deref()?,&self.cache.creep,self.cache.summoned.as_ref(),e);
                Some(Fixed64::from_i32(i32::try_from(gold).unwrap_or(i32::MAX)))
            }),
            name::GOLD=>num(&|e|{
                let pools=self.cache.gold.as_ref()?;
                pools.get(e).map(|pool|pool.0).or_else(||{
                    let player=self.cache.player_owner.get(e)?.player_id;
                    (&self.cache.entities,&self.cache.player_owner,pools).join()
                        .find(|(_,owner,_)|owner.player_id==player).map(|(_,_,pool)|pool.0)
                }).map(Fixed64::from_i32)
            }),
            tag if tag.starts_with(name::STATUS_TAG_PREFIX)=>V::Bool(entity.is_some_and(|e|
                crate::runtime::native::dispel::holds_tag(self.source_buffs(e),e,&tag[name::STATUS_TAG_PREFIX.len()..]))),
            tag if tag.starts_with(name::TAG_PREFIX)=>V::Bool(entity.is_some_and(|e|match &tag[name::TAG_PREFIX.len()..] {
                "boss"=>self.cache.unit_tags.as_ref().and_then(|tags|tags.get(e)).is_some_and(|tags|tags.has(omoba_template_ids::MobaUnitTag::Boss))
                    || self.source_unit(e).is_some_and(|unit|matches!(unit.unit_type,UnitType::Boss)),
                "dummy"=>self.source_unit(e).is_some_and(|unit|matches!(unit.unit_type,UnitType::TrainingDummy)),
                "courier"=>self.source_unit(e).is_some_and(|unit|matches!(unit.unit_type,UnitType::Courier)),
                "summon"=>self.is_summon(e) || self.cache.summoned.as_ref().is_some_and(|summoned|summoned.get(e).is_some()),
                "neutral"=>self.cache.faction.get(e).is_some_and(|f|f.faction_id==FactionType::HostileNeutral),
                // v3 tag ward (E530): a summon whose template is tagged ward
                "ward"=>self.cache.summoned.as_ref().and_then(|summoned|summoned.get(e)).is_some_and(|s|s.ward),
                _=>false,
            })),
            _=>return None,
        })
    }
    /// Test matches only (battle_log): the ability or item this hook runs.
    pub(crate) fn set_label(&mut self, ability: &str) {
        if self.cache.damage_trace { self.label = Some(ability.to_owned()); }
    }
    fn attribute_projectile_outcome(&self, outcome:Outcome, source:Entity)->Outcome {
        match self.projectile_origin.as_ref().filter(|origin|origin.source==source) {
            Some(origin)=>Outcome::ProjectileContext {origin:origin.clone(),outcome:Box::new(outcome)},
            None=>outcome,
        }
    }
    fn is_summon(&self, entity:Entity)->bool {
        self.source_unit(entity).is_some_and(|unit|matches!(unit.unit_type,UnitType::Summon))
    }

    /// A preference from this summon owner's active command, never target admission.
    fn summon_focus_target(&self,source:Entity)->Option<Entity> {
        // An owner script's assignment (`summon_target` buff on the summon) wins
        // over the template priority while that exact life is alive.
        if let Some(target)=self.summon_assigned_target(source) {return Some(target);}
        let stats=omoba_template_ids::summon_by_name(&self.source_unit(source)?.id)
            .and_then(omoba_template_ids::active_summon_stats)?;
        if stats.target_priority!=omoba_template_ids::SummonTargetPriority::OwnerFocus {return None;}
        let summon=self.cache.summoned.as_ref()?.get(source)?;
        let owner=summon.summoner;
        if summon.is_expired() || !self.cache.entities.is_alive(owner)
            || self.cache.hero.get(owner).is_none()
            || !self.cache.cprop.get(owner).is_some_and(|p|p.hp>Fixed64::ZERO) {return None;}
        let player=self.cache.player_owner.get(owner)?.player_id;
        if player==0 || self.cache.player_owner.get(source)?.player_id!=player {return None;}
        let faction=self.source_faction(source)?;let owner_faction=self.cache.faction.get(owner)?;
        if faction.team_id<=0 || faction.team_id!=owner_faction.team_id || faction.faction_id!=owner_faction.faction_id {return None;}
        match self.cache.commands.as_ref()?.get(owner)?.active? {
            HeroCommand::AttackTarget {target,..}=>Some(target),
            _=>None,
        }
    }

    fn summon_assigned_target(&self,source:Entity)->Option<Entity> {
        let row=self.cache.buffs.get(source,omb_script_abi::buff_ids::SUMMON_TARGET_BUFF)?.payload
            .get(omb_script_abi::buff_ids::SUMMON_TARGET_BUFF)?.as_array()?;
        if row.len()!=2 {return None;}
        let id=u32::try_from(row[0].as_u64()?).ok()?;let generation=i32::try_from(row[1].as_i64()?).ok()?;
        let target=self.cache.entities.entity(id);
        (target.gen().id()==generation && self.cache.entities.is_alive(target)
            && self.cache.cprop.get(target).is_some_and(|p|p.hp>Fixed64::ZERO)).then_some(target)
    }

    /// `attack_reach`: `radius` is the source's attack range, measured edge to edge
    /// (E555; range 0 is melee contact). Otherwise it is a script query radius, centre to centre.
    fn summon_target_allowed(&self,source:Entity,target:Entity,center:Vec2,radius:Fixed64,attack_reach:bool)->bool {
        use crate::runtime::native::combat_acquisition::DisclosureContext;
        // An already committed projectile is independent of its source's later
        // death/stun. Ordinary summon acquisition keeps all source admission.
        let committed=self.projectile_origin.as_ref().is_some_and(|origin|origin.source==source);
        let no_reach=if attack_reach {radius<Fixed64::ZERO || self.source_attack(source).is_none()} else {radius<=Fixed64::ZERO};
        if no_reach || source==target
            || (!committed && (!self.cache.entities.is_alive(source) || self.cache.buffs.is_disarmed(source)
                || !self.cache.cprop.get(source).is_some_and(|h|h.hp>Fixed64::ZERO)))
            || !self.cache.entities.is_alive(target)
            || !self.cache.cprop.get(target).is_some_and(|h|h.hp>Fixed64::ZERO) {return false;}
        let Some((faction,other))=self.source_faction(source).zip(self.cache.faction.get(target)) else {return false;};
        let Some(position)=self.cache.pos.get(target).map(|p|p.0) else {return false;};
        let disclosure=DisclosureContext::resolve(self.cache.filtered,self.cache.moba.is_some(),self.cache.visibility.as_deref());
        let radius_of=|e|self.cache.collision.get(e).map_or(Fixed64::ZERO,|r|r.0);
        let outside=if attack_reach {
            !crate::runtime::combat_controls::within_attack_reach(center,position,radius,radius_of(source),radius_of(target))
        } else {position.distance_squared(center)>radius*radius};
        if !faction.is_hostile_to(other) || outside
            || !disclosure.allows(Some(faction),crate::runtime::selective::CanonicalEntityKey {
                id:target.id(),generation:target.gen().id() as u32}) {return false;}
        let attackable=if let Some(state)=self.cache.moba.as_deref() {
            state.current_match_target_attackable(target) && state.ward_automatic_acquisition_allowed(target)
        }else {self.cache.attack_gate.as_deref().is_none_or(|gate|
            gate.allows(target) && !gate.ward_automatic_disabled.contains(&target))};
        attackable && self.cache.walls.as_ref().is_none_or(|walls|
            walls.line_of_sight(center,position)==crate::runtime::LosResult::Clear)
    }
    pub fn cast_succeeded(&self) -> bool { self.cast_succeeded && !self.hook_panicked }
    pub fn capture_formal_cast_areas(&mut self) { self.capture_cast_areas = true; }
    pub fn successful_cast_areas(&self) -> &[(Vec2, Fixed64, Fixed64)] {
        if self.cast_succeeded() { &self.cast_areas } else { &[] }
    }

    /// A relocation submitted by this successful invocation, not its requested
    /// target or a later world snapshot. Other entities' movement is excluded.
    pub fn successful_caster_relocation(&self, caster: Entity) -> Option<Vec2> {
        if !self.cast_succeeded() { return None; }
        let point = *self.overlay_pos.get(&caster)?;
        (self.cache.pos.get(caster).is_some_and(|origin| origin.0 != point)).then_some(point)
    }
    /// A unit this event spawned has no properties until settlement: it reads as born at full
    /// life, its template's or the `hp` its create_unit overrides set (FC-124, E675).
    fn spawned_life(&self, ent: Entity) -> Option<Fixed64> {
        let unit_id = self.outcomes.iter().find_map(|outcome| match outcome {
            Outcome::SpawnSummoned { entity, unit_id, .. } if *entity == ent => Some(unit_id.as_str()),
            _ => None,
        })?;
        let overridden = self.outcomes.iter().rev().find_map(|outcome| match outcome {
            Outcome::AddBuff { target, buff_id, payload, .. } if *target == ent && buff_id == super::super::unit_overrides::BUFF =>
                payload.get("hp")?.as_i64().map(Fixed64::from_raw),
            _ => None,
        });
        overridden.or_else(|| omoba_template_ids::summon_by_name(unit_id).and_then(omoba_template_ids::active_summon_stats).map(|stats| stats.hp))
    }
    /// For a scheduled step due now: a status that expired in this very tick still counts as held,
    /// so a periodic trigger whose interval divides the duration ticks once more at expiry (Dota
    /// thinks before the modifier is destroyed; the v3 periodic contract, 火計之書 5 x 80).
    pub fn hold_statuses_through_expiry(&mut self) { self.held_through_expiry = true; }
    pub fn relearn(&mut self) { self.relearning = true; }
    pub fn mark_hook_panicked(&mut self) { self.hook_panicked = true; }
    pub fn hook_panicked(&self) -> bool { self.hook_panicked }
    pub fn has_mana_changes(&self) -> bool { !self.mana_dirty.is_empty() }
    /// Only the serial dispatcher can enable read/modify/write resource admission.
    pub fn begin_mana_transaction(&mut self, ledger: &HashMap<Entity, Hero>) {
        self.mana_transaction = true;
        self.mana_views = ledger.iter().filter_map(|(entity,hero)|
            hero.mana_pool.clone().map(|pool|(*entity,pool))).collect();
        self.mana_originals = self.mana_views.clone();
    }
    pub fn stage_mana_pool(&mut self, entity: Entity, pool: crate::runtime::ability_runtime::ManaPool) {
        if !self.mana_originals.contains_key(&entity) {
            if let Some(original)=self.mana_views.get(&entity).cloned()
                .or_else(||self.cache.hero.get(entity).and_then(|hero|hero.mana_pool.clone())) {
                self.mana_originals.insert(entity,original);
            }
        }
        self.mana_views.insert(entity,pool);
        if !self.mana_dirty.contains(&entity) { self.mana_dirty.push(entity); }
    }
    pub fn stage_mana_spent(&mut self, entity:Entity, amount:Fixed64, ability_id:String) {
        if amount>Fixed64::ZERO {
            self.outcomes.push(Outcome::ScriptManaSpent {entity,amount,ability_id});
        }
    }
    /// Deterministic absolute commits; notifications are deferred until outcomes
    /// settle, and their callbacks run in a later dispatch (never recursively).
    pub fn commit_mana_transaction(&mut self) -> Vec<(Entity,crate::runtime::ability_runtime::ManaPool)> {
        self.mana_dirty.sort_by_key(|e|(e.id(),e.gen().id()));
        let dirty=std::mem::take(&mut self.mana_dirty);
        let mut changes=Vec::new();
        let mut result=dirty.into_iter().map(|entity| {
            let pool=self.mana_views[&entity].clone();
            let expected=self.mana_originals.insert(entity,pool.clone()).expect("managed mana baseline");
            changes.push(crate::comp::ManaSettlementChange {entity,expected,pool:pool.clone()});
            (entity,pool)
        }).collect::<Vec<_>>();
        if !changes.is_empty() {
            let mut notifications=Vec::new();
            let changed:std::collections::HashSet<_>=changes.iter().map(|row|row.entity).collect();
            self.outcomes.retain(|effect|match effect {
                Outcome::ScriptManaGained {entity,amount} if changed.contains(entity)=>{
                    notifications.push(crate::comp::ManaSettlementNotification::Gained {entity:*entity,amount:*amount});false
                },
                Outcome::ScriptManaSpent {entity,amount,ability_id} if changed.contains(entity)=>{
                    notifications.push(crate::comp::ManaSettlementNotification::Spent {entity:*entity,amount:*amount,ability_id:ability_id.clone()});false
                },
                _=>true,
            });
            if let Some(limit) = self.capped_limit.take() {
                // Predict only for later casts in this dispatch. Settlement checks the original
                // pool and repeats the clamp on the post-cost balance, never charging twice.
                let (payer, (issued_tick, attempt)) = self.capped_caster.expect("validated capped cast");
                let at = changes.iter().position(|c| c.entity == payer).expect("reserved metadata");
                let projected = &mut result[at].1;
                let debit = limit.min(projected.current());
                projected.spend(debit).expect("bounded projected mana");
                let change = changes.remove(at);
                let (own, other) = notifications.into_iter().partition(|n| match n {
                    crate::comp::ManaSettlementNotification::Spent {entity,..}
                    | crate::comp::ManaSettlementNotification::Gained {entity,..} => *entity == payer,
                });
                self.outcomes.push(Outcome::CappedCastMana { change, notifications: own, limit, issued_tick, attempt });
                if !changes.is_empty() {
                    self.outcomes.push(Outcome::ScriptManaCommit { changes, notifications: other });
                }
            } else {
                self.outcomes.push(Outcome::ScriptManaCommit {changes,notifications});
            }
        }
        result
    }
    /// A living summon's mana as this hook sees it: its committed pool plus this hook's own
    /// spends and restores (unit_mana); None for a unit without mana.
    fn unit_mana_view(&self, entity:Entity) -> Option<crate::runtime::ability_runtime::ManaPool> {
        if !self.cache.entities.is_alive(entity) || self.cache.cprop.get(entity).is_none_or(|health|health.hp<=Fixed64::ZERO) {return None;}
        self.mana_views.get(&entity).cloned().or_else(||self.cache.unit_mana(entity).map(|mana|mana.pool.clone()))
    }

    fn managed_mana_entity(&self, e:EntityHandle) -> Option<Entity> {
        let entity=Self::handle_to_entity(e)?;
        if !self.cache.entities.is_alive(entity)
            || !self.cache.cprop.get(entity).is_some_and(|health|health.hp>Fixed64::ZERO)
            || self.cache.hero.get(entity)?.mana_pool.is_none() {return None;}
        Some(entity)
    }

    /// Each queued event owns a fresh adapter. Failed managed casts discard
    /// both unit pre-hooks and ability outcomes, including their local overlays.
    /// The random numbers of this hook, those before it in the same stream included.
    pub(crate) fn drawn(&self) -> u32 { self.invocation_rng_op }
    /// The hook goes on in a stream that `before` numbers were taken from.
    pub(crate) fn draw_after(&mut self, before: u32) { self.invocation_rng_op = before; }

    pub fn discard_cast(&mut self) {
        for entity in self.reserved_entities.drain(..) {
            self.cache.summon_placements.release(entity);
            let _ = self.cache.entities.delete(entity);
        }
        self.outcomes.clear();
        self.overlay_pos.clear();
        self.overlay_facing.clear();
        self.overlay_asd_count.clear();
        self.cast_succeeded = false;
        self.refund_cooldown = false;
        self.refund_mana = false;
        self.hook_panicked = false;
        self.capped_caster = None;
        self.unmetered_forest = None;
        self.capped_limit = None;
        self.mana_transaction = false;
        self.mana_views.clear();
        self.mana_dirty.clear();
        self.mana_originals.clear();
    }

    pub fn commit_mana(&mut self, entity: Entity, pool: crate::runtime::ability_runtime::ManaPool) {
        self.outcomes.push(Outcome::ScriptSetMana { entity, pool });
    }

    /// The cast refunded its cooldown (v3 `refund cooldown`): it starts none.
    pub(crate) fn cooldown_refunded(&self) -> bool { self.refund_cooldown }
    /// The item cast refunded its mana (v3 `refund mana`): the use spends none.
    pub(crate) fn mana_refunded(&self) -> bool { self.refund_mana }

    pub fn start_cooldown(&mut self, entity: Entity, ability_id: String, duration: Fixed64) {
        if self.refund_cooldown { return; }
        self.outcomes.push(Outcome::ScriptStartCooldown {
            entity,
            ability_id,
            duration,
        });
    }

    pub fn consume_charge(&mut self, entity: Entity, ability_id: String) {
        self.outcomes.push(Outcome::ScriptConsumeCharge { entity, ability_id });
    }

    pub fn set_projectile_hit_generation(&mut self, generation: u8) {
        self.projectile_hit_generation = Some(generation);
    }

    #[inline]
    pub fn entity_to_handle(e: Entity) -> EntityHandle {
        EntityHandle {
            id: e.id(),
            gen: e.gen().id() as u32,
        }
    }

    #[inline]
    pub fn handle_to_entity(h: EntityHandle) -> Option<Entity> {
        if !h.is_valid() {
            return None;
        }
        let gen_i = h.gen as i32;
        if gen_i == 0 {
            return None;
        }
        Some(Entity::new(h.id, Generation::new(gen_i)))
    }

    fn angle_to_rad_f32(angle: Angle) -> f32 {
        angle.ticks() as f32 / omoba_sim::trig::TAU_TICKS as f32 * std::f32::consts::TAU
    }

    fn push_tower_fire_fx(&mut self, owner: Entity, dir_rad: f32) {
        if self.cache.tower.get(owner).is_none() {
            return;
        }
        if self.outcomes.iter().any(|outcome| {
            matches!(
                outcome,
                Outcome::ScriptTowerFireFx { entity, .. } if *entity == owner
            )
        }) {
            return;
        }
        self.outcomes.push(Outcome::ScriptTowerFireFx {
            entity: owner,
            dir_rad,
        });
    }
}

/// Cues one adapter (one hook batch) may emit.
const MAX_CUES_PER_HOOK: u32 = 64;

impl<'a> GameWorld for ParallelWorldAdapter<'a> {
    fn get_pos(&self, e: EntityHandle) -> ROption<Vec2> {
        let Some(ent) = Self::handle_to_entity(e) else {
            return RNone;
        };
        if let Some(p) = self.overlay_pos.get(&ent) {
            return RSome(*p);
        }
        match self.retired_source(ent) {Some(source)=>source.pos,None=>self.cache.pos.get(ent).map(|p|p.0)}
            // A removed unit: where it last stood (E526).
            .or_else(|| (!self.cache.entities.is_alive(ent)).then(|| self.cache.retired_positions.as_ref().and_then(|rows| rows.get(ent))).flatten())
            .map_or(RNone, RSome)
    }

    fn get_hp(&self, e: EntityHandle) -> ROption<Fixed64> {
        let Some(ent) = Self::handle_to_entity(e) else {
            return RNone;
        };
        if let Some((_, life)) = self.event_holder_life.filter(|(holder, _)| *holder == ent) {
            return RSome(life);
        }
        if let Some(p) = self.source_property(ent) {
            return RSome(p.hp);
        }
        if let Some(life) = self.spawned_life(ent) {
            return RSome(life);
        }
        self.source_unit(ent)
            .map(|u| Fixed64::from_i32(u.current_hp))
            .map_or(RNone, RSome)
    }

    fn get_max_hp(&self, e: EntityHandle) -> ROption<Fixed64> {
        let Some(ent) = Self::handle_to_entity(e) else {
            return RNone;
        };
        if let Some(p) = self.source_property(ent) {
            return RSome(p.mhp);
        }
        if let Some(life) = self.spawned_life(ent) {
            return RSome(life);
        }
        self.source_unit(ent)
            .map(|u| Fixed64::from_i32(u.max_hp))
            .map_or(RNone, RSome)
    }

    fn is_alive(&self, e: EntityHandle) -> bool {
        Self::handle_to_entity(e)
            .map(|ent| self.cache.entities.is_alive(ent))
            .unwrap_or(false)
    }

    fn faction_of(&self, e: EntityHandle) -> ROption<RStr<'_>> {
        let Some(entity)=Self::handle_to_entity(e) else {return RNone;};
        if self.retired_source(entity).is_some() {
            return self.projectile_team_key.as_deref().map_or(RNone,|key|RSome(RStr::from_str(key)));
        }
        let Some(faction) = self.cache.faction.get(entity) else { return RNone };
        // Most dispatches only need these three borrowed ABI strings.
        let key = match faction.team_id {
            0 => "team:0",
            1 => "team:1",
            2 => "team:2",
            team => {
                let keys = self.cache.other_team_keys.get_or_init(|| {
                    let mut keys = HashMap::new();
                    for row in (&self.cache.faction).join() {
                        keys.entry(row.team_id).or_insert_with(|| format!("team:{}", row.team_id));
                    }
                    keys
                });
                let Some(key) = keys.get(&team) else { return RNone };
                key.as_str()
            }
        };
        RSome(RStr::from_str(key))
    }

    fn unit_id_of(&self, e: EntityHandle) -> ROption<RStr<'_>> {
        let Some(entity)=Self::handle_to_entity(e) else {return RNone;};
        self.retired_source(entity).map(|source|source.unit_id.as_str())
            .or_else(||self.cache.tags.get(entity).map(|tag|tag.unit_id.as_str()))
            // MOBA heroes carry no script tag: report their hero template id so
            // scripts can identify heroes (e.g. per-target-class bonuses).
            .or_else(||self.cache.hero.get(entity).map(|hero|hero.id.as_str()))
            .map_or(RNone,|id|RSome(RStr::from_str(id)))
    }

    fn query_enemies_in_range(
        &self,
        center: Vec2,
        radius: Fixed64,
        of: EntityHandle,
    ) -> RVec<EntityHandle> {
        let _lap = crate::runtime::span_probe::tally("wa.enemies");
        let Some(of_ent) = Self::handle_to_entity(of) else {
            return RVec::new();
        };
        if self.is_summon(of_ent) {
            let mut found:Vec<_>=self.cache.near(center,radius).into_iter()
                .filter(|e|self.summon_target_allowed(of_ent,*e,center,radius,false))
                .filter_map(|e|self.cache.pos.get(e).map(|p|((p.0.distance_squared(center).raw(),self.unit_order(of_ent,e)),e))).collect();
            found.sort_by_key(|(order,_)|*order);
            return found.into_iter().map(|(_,e)|Self::entity_to_handle(e)).collect::<Vec<_>>().into();
        }
        let Some(source) = self.source_faction(of_ent) else { return RVec::new() };
        let r2 = radius * radius;
        let source_tower = self.source_tower(of_ent);
        let mut out = self.cache.near(center, radius);
        out.retain(|&ent| {
            let (Some(pos), Some(fac)) = (self.cache.pos.get(ent), self.cache.faction.get(ent)) else { return false };
            if fac.team_id == source.team_id || !self.listed(ent) || pos.0.distance_squared(center) > r2 {
                return false;
            }
            match (source_tower, self.cache.creep.get(ent)) {
                (Some(tower), Some(creep)) => tower_can_target_creep(tower, creep),
                _ => true,
            }
        });
        out.sort_by_cached_key(|ent| self.order_for_faction(Some(source), *ent));
        out.into_iter().map(Self::entity_to_handle).collect::<Vec<_>>().into()
    }

    fn set_pos(&mut self, e: EntityHandle, p: Vec2) {
        let Some(ent) = Self::handle_to_entity(e) else {
            return;
        };
        self.overlay_pos.insert(ent, p);
        self.outcomes.push(Outcome::ScriptSetPos {
            entity: ent,
            pos: p,
        });
    }

    fn advance_with_collision(&mut self, e: EntityHandle, target: Vec2, step: Fixed64) -> Vec2 {
        let Some(ent) = Self::handle_to_entity(e) else {
            return target;
        };
        let pos = match self
            .overlay_pos
            .get(&ent)
            .copied()
            .or_else(|| self.cache.pos.get(ent).map(|p| p.0))
        {
            Some(p) => p,
            None => return target,
        };
        // Voluntary collision-aware movement obeys the same owner control
        // state as ordinary hero movement. Direct set_pos remains available
        // for explicit authority/forced relocation; do not silently drop it.
        if self.cache.buffs.is_rooted(ent) { return pos; }
        // Host movement already ran before scripts. An active destination owns
        // this summon's movement; autonomous pursuit must not add another step.
        if self.is_summon(ent) && (self.cache.move_targets.as_ref().is_some_and(|targets|targets.get(ent).is_some())
            || self.cache.summon_host_movement.as_ref().is_some_and(|record|record.owns(self.cache.tick.0,ent))) {
            return pos;
        }
        let radius = self
            .cache
            .collision
            .get(ent)
            .map(|r| r.0)
            .unwrap_or(Fixed64::from_i32(30));
        if self.is_summon(ent) {
            return crate::tick::hero_command_tick::static_step_toward(pos,target,step,radius,&self.cache.blocked);
        }
        let (new_pos, _) = crate::tick::hero_move_tick::advance_with_collision(
            pos,
            target,
            step,
            radius,
            &self.cache.searcher,
            &self.cache.collision,
            ent,
            &self.cache.blocked,
        );
        new_pos
    }

    fn deal_damage(
        &mut self,
        target: EntityHandle,
        amount: Fixed64,
        kind: DamageKind,
        profile: AbiDamageProfile,
        source: ROption<EntityHandle>,
    ) {
        let source = match source {
            ROption::RSome(source) => source,
            ROption::RNone => {
                log::error!(
                    "reject direct damage without source identity mask={:#x}",
                    profile.bits()
                );
                return;
            }
        };
        let Some(valid_profile) = AbiDamageProfile::from_bits(profile.bits()) else {
            log::error!(
                "reject direct damage from source={} with unknown damage profile mask={:#x}",
                source.id,
                profile.bits()
            );
            return;
        };
        let (Some(target), Some(source)) = (
            Self::handle_to_entity(target),
            Self::handle_to_entity(source),
        ) else {
            return;
        };
        let pos = self
            .cache
            .pos
            .get(target)
            .map(|pos| pos.0)
            .unwrap_or_default();
        let (phys, magi, real) = match kind {
            DamageKind::Physical => (amount, Fixed64::ZERO, Fixed64::ZERO),
            DamageKind::Magical => (Fixed64::ZERO, amount, Fixed64::ZERO),
            DamageKind::Pure => (Fixed64::ZERO, Fixed64::ZERO, amount),
        };
        let outcome = self.attribute_projectile_outcome(Outcome::RawDamage {
            pos,
            phys,
            magi,
            real,
            source,
            target,
            damage_profile: valid_profile.bits(),
            origin: None,
        },source);
        self.outcomes.push(outcome);
    }

    fn heal(&mut self, target: EntityHandle, amount: Fixed64) {
        if let Some(ent) = Self::handle_to_entity(target) {
            if let Some(ability) = self.label.as_ref().filter(|label| self.cache.damage_trace && !label.is_empty()) {
                self.outcomes.push(Outcome::ScriptDamageTag { ability: ability.clone(), path: String::new() });
            }
            self.outcomes.push(Outcome::ScriptHeal {
                target: ent,
                amount,
            });
        }
    }

    fn add_buff(&mut self, target: EntityHandle, buff_id: RStr<'_>, duration: Fixed64) {
        if let Some(ent) = Self::handle_to_entity(target) {
            self.outcomes.push(Outcome::AddBuff {
                target: ent,
                buff_id: buff_id.as_str().to_string(),
                duration,
                payload: serde_json::Value::Null.into(),
            });
        }
    }

    fn remove_buff(&mut self, target: EntityHandle, buff_id: RStr<'_>) {
        if let Some(ent) = Self::handle_to_entity(target) {
            self.outcomes.push(Outcome::ScriptRemoveBuff {
                target: ent,
                buff_id: buff_id.as_str().to_string(),
            });
        }
    }

    fn has_buff(&self, target: EntityHandle, buff_id: RStr<'_>) -> bool {
        Self::handle_to_entity(target)
            .map(|ent| self.source_buffs(ent).has(ent, buff_id.as_str())
                || (self.held_through_expiry && self.source_buffs(ent).expired_last_tick(ent, buff_id.as_str())))
            .unwrap_or(false)
    }

    fn add_stat_buff(
        &mut self,
        target: EntityHandle,
        buff_id: RStr<'_>,
        duration: Fixed64,
        modifiers_json: RStr<'_>,
    ) {
        let _lap = crate::runtime::span_probe::tally("wa.add_buff");
        if let Some(ent) = Self::handle_to_entity(target) {
            // One hook gives a whole crowd the same content.
            let known = self.last_payloads.iter().position(|last| last.0 == modifiers_json.as_str());
            if known.is_none() {
                let mut payload: serde_json::Value = serde_json::from_str(modifiers_json.as_str()).unwrap_or(serde_json::Value::Null);
                let of_upgrade = payload.as_object_mut().is_some_and(|row| row.remove(super::super::scheduled_effect::OF_UPGRADE).is_some());
                if self.last_payloads.len() >= 4 { self.last_payloads.remove(0); }
                self.last_payloads.push((modifiers_json.as_str().to_owned(), of_upgrade, payload.into()));
            }
            let (_, of_upgrade, payload) = &self.last_payloads[known.unwrap_or(self.last_payloads.len() - 1)];
            let (of_upgrade, payload) = (*of_upgrade, payload.clone());
            if of_upgrade && self.relearning { return; }
            // A blink landing moves its caster at once for the rest of this event (FC-168): the
            // same pure landing serial settlement computes, from the position the script sees.
            if let Some(spec) = super::super::blink_landing::Spec::from_payload(buff_id.as_str(), duration, &payload)
                .filter(|spec| spec.source_id == ent.id() && spec.source_generation == ent.gen().id() as u32) {
                let origin = self.overlay_pos.get(&ent).copied().or_else(|| self.cache.pos.get(ent).map(|p| p.0));
                let alive = self.cache.cprop.get(ent).is_some_and(|p| p.hp > Fixed64::ZERO);
                if let Some(origin) = origin.filter(|o| alive && (spec.anchor - *o).length_squared() <= spec.cast_range * spec.cast_range) {
                    let radius = self.cache.collision.get(ent).map_or(Fixed64::ZERO, |r| r.0);
                    let at = super::super::blink_landing::landing_in(Some(&self.cache.blocked), radius, &spec).unwrap_or(origin);
                    self.overlay_pos.insert(ent, at);
                }
            }
            self.outcomes.push(Outcome::AddBuff {
                target: ent,
                buff_id: buff_id.as_str().to_string(),
                duration,
                payload,
            });
        }
    }

    fn spawn_summoned_unit(
        &mut self,
        pos: Vec2,
        unit_type: RStr<'_>,
        owner: EntityHandle,
        duration: Fixed64,
    ) -> EntityHandle {
        let Some(owner) = Self::handle_to_entity(owner).filter(|e|
            self.cache.entities.is_alive(*e)
                && self.cache.cprop.get(*e).is_some_and(|p| p.hp > Fixed64::ZERO)) else {
            return EntityHandle::INVALID;
        };
        let Some(faction) = self.cache.faction.get(owner).cloned() else {return EntityHandle::INVALID;};
        let Some(stats) = omoba_template_ids::summon_by_name(unit_type.as_str())
            .and_then(omoba_template_ids::active_summon_stats) else {return EntityHandle::INVALID;};
        if duration < Fixed64::ZERO || duration > Fixed64::from_i32(3600) || !crate::runtime::native::dummy_unit::body_valid(stats)
            || stats.move_speed < Fixed64::ZERO || stats.collision_radius < Fixed64::ZERO
            || stats.vision_radius<Fixed64::ZERO || stats.vision_radius>Fixed64::from_i32(10_000)
            || self.reserved_entities.len() >= 128 {return EntityHandle::INVALID;}
        self.allocation_requested = true;
        if !self.allocation_allowed {return EntityHandle::INVALID;}
        let mut occupied:Vec<_>=(&self.cache.entities,&self.cache.pos,&self.cache.collision,&self.cache.faction)
            .join().filter(|(_,_,_,f)|f.team_id==faction.team_id).map(|(_,p,r,_)|(p.0,r.0)).collect();
        let mut reservations=self.cache.summon_placements.0.lock().unwrap_or_else(|p|p.into_inner());
        if reservations.len()>=4096 {return EntityHandle::INVALID;}
        occupied.extend(reservations.values().filter(|(team,_,_)|*team==faction.team_id)
            .map(|(_,pos,radius)|(*pos,*radius)));
        // A pathing blocker stands where the script raises it, beside its siblings (原作 B22W's 16
        // rocks overlap on their circle), as the settlement places it (E599); terrain still holds (E609).
        if stats.blocks_pathing {occupied.clear();}
        // ... and need not be reachable from its owner: it never walks (E620, a rock beyond a wall).
        let anchor=if stats.blocks_pathing {None} else {self.overlay_pos.get(&owner).copied().or_else(||self.cache.pos.get(owner).map(|p|p.0))};
        let Some(pos)=crate::runtime::native::summon_navigation::placement(pos,anchor,stats.collision_radius,
            &self.cache.blocked,&occupied) else {return EntityHandle::INVALID;};
        let entity = self.cache.entities.create();
        reservations.insert(entity,(faction.team_id,pos,stats.collision_radius));
        self.reserved_entities.push(entity);
        self.overlay_pos.insert(entity, pos);
        self.outcomes.push(Outcome::SpawnSummoned {entity, pos, unit_id:unit_type.as_str().into(),
            owner, faction, player_owner:self.cache.player_owner.get(owner).map(|p| p.player_id), duration});
        Self::entity_to_handle(entity)
    }

    fn spawn_projectile_ex(&mut self, spec: ProjectileSpec) -> EntityHandle {
        let Some(profile) = AbiDamageProfile::from_bits(spec.damage_profile.bits()) else {
            log::error!(
                "reject projectile from source={} with unknown damage profile mask={:#x}",
                spec.owner.id,
                spec.damage_profile.bits()
            );
            return EntityHandle::INVALID;
        };
        let Some(owner_ent) = Self::handle_to_entity(spec.owner) else {
            return EntityHandle::INVALID;
        };
        let basic_attack=matches!(spec.path,PathSpec::AttackHoming {..});
        if basic_attack && (self.projectile_hit_generation.is_some() || self.projectile_origin.is_some()
            || self.capture_cast_areas || !self.is_alive(spec.owner)
            || spec.splash_radius!=Fixed64::ZERO || spec.hit_radius!=Fixed64::ZERO
            || spec.speed<=Fixed64::ZERO || spec.damage<Fixed64::ZERO) {return EntityHandle::INVALID;}
        // Script attackers (summons, script towers) roll by entity id (rules::chance::roll_key).
        let roll_key=crate::runtime::native::rules::chance::roll_key(owner_ent,None);
        let missed=basic_attack && crate::runtime::native::attack_accuracy::source_misses(
            self.cache.rng_seed,self.cache.tick.0 as u32,roll_key,
            UnitStats::from_refs(&self.cache.buffs,false).miss_chance(owner_ent));
        let mut critical=false;
        let mut attack_damage=if missed {Fixed64::ZERO}else{spec.damage};
        if basic_attack&&!missed {
            // Each critical source rolls; the highest multiplier wins (rules::attack).
            let sources=crate::runtime::native::rules::attack::critical_sources(&self.cache.buffs,owner_ent,
                Fixed64::ZERO,Fixed64::from_i32(2));
            if let Some(multiplier)=crate::runtime::native::rules::attack::roll_critical(&sources,
                self.cache.rng_seed,self.cache.tick.0 as u32,roll_key,owner_ent,None) {
                critical=true;
                attack_damage=attack_damage*multiplier;
            }
        }
        let from = spec.from;
        let (target_opt, tpos) = match spec.path {
            PathSpec::Homing { target } | PathSpec::AttackHoming { target } => {
                let Some(target_ent) = Self::handle_to_entity(target) else {
                    return EntityHandle::INVALID;
                };
                if basic_attack && !self.summon_target_allowed(owner_ent,target_ent,from,self.get_tower_range(spec.owner),true) {
                    return EntityHandle::INVALID;
                }
                let tp = self.cache.pos.get(target_ent).map(|p| p.0).unwrap_or(from);
                (Some(target_ent), tp)
            }
            PathSpec::Straight { end_pos } => (None, end_pos),
        };
        let fire_angle = omoba_sim::trig::atan2(tpos.y - from.y, tpos.x - from.x);
        self.overlay_facing.insert(owner_ent, fire_angle);
        self.outcomes.push(Outcome::ScriptSetFacing {
            entity: owner_ent,
            facing: fire_angle,
        });
        self.push_tower_fire_fx(owner_ent, Self::angle_to_rad_f32(fire_angle));
        let outcome = self.attribute_projectile_outcome(Outcome::ScriptProjectile {
            basic_attack:basic_attack&&!missed&&spec.damage>Fixed64::ZERO,
            source_missed:basic_attack&&missed,source_critical:critical,
            pos: from,
            owner: owner_ent,
            target: target_opt,
            tpos,
            radius: spec.splash_radius,
            msd: spec.speed,
            // An attack's damage goes to its type (a summon's attack.damage_type, E503); other
            // projectiles keep their physical amount under any profile, as before.
            damage_phys: if basic_attack && ((profile.bits() & AbiDamageProfile::ENERGY.bits() != 0) || (profile.bits() & AbiDamageProfile::TRUE.bits() != 0)) { Fixed64::ZERO } else { attack_damage },
            damage_magi: if basic_attack && (profile.bits() & AbiDamageProfile::ENERGY.bits() != 0) { attack_damage } else { Fixed64::ZERO },
            damage_real: if basic_attack && (profile.bits() & AbiDamageProfile::TRUE.bits() != 0) && !(profile.bits() & AbiDamageProfile::ENERGY.bits() != 0) { attack_damage } else { Fixed64::ZERO },
            damage_profile: profile.bits(),
            slow_factor: if missed {Fixed64::ZERO}else{spec.slow_factor},
            slow_duration: if missed {Fixed64::ZERO}else{spec.slow_duration},
            hit_radius: spec.hit_radius,
            stun_duration: if missed {Fixed64::ZERO}else{spec.stun_duration},
            kind_id: spec.kind_id,
            generation: self
                .projectile_hit_generation
                .map(|generation| generation.saturating_add(1))
                .unwrap_or(0),
        },owner_ent);
        self.outcomes.push(outcome);
        EntityHandle::INVALID
    }

    fn emit_explosion(&mut self, pos: Vec2, radius: Fixed64, duration: Fixed64) {
        if self.capture_cast_areas {
            // Formal casts use a caster-attributed, team-safe cue instead of
            // an anonymous legacy Explosion whose source is only an ordinal.
            if self.cast_areas.len() < 128 { self.cast_areas.push((pos, radius, duration)); }
            return;
        }
        self.outcomes.push(Outcome::Explosion {
            pos,
            radius,
            duration,
        });
    }

    fn despawn(&mut self, e: EntityHandle) {
        if let Some(ent) = Self::handle_to_entity(e) {
            self.outcomes.push(Outcome::EntityRemoved { entity: ent });
        }
    }

    fn get_tower_range(&self, e: EntityHandle) -> Fixed64 {
        let Some(ent)=Self::handle_to_entity(e) else {return Fixed64::ZERO;};
        let base=self.source_attack(ent).map(|t|t.range.v).unwrap_or(Fixed64::ZERO);
        if self.is_summon(ent) {UnitStats::from_refs(self.source_buffs(ent),false).final_attack_range(base,ent)} else {base}
    }

    fn get_tower_atk(&self, e: EntityHandle) -> Fixed64 {
        let Some(ent)=Self::handle_to_entity(e) else {return Fixed64::ZERO;};
        let base=self.source_attack(ent).map(|t|t.atk_physic.v).unwrap_or(Fixed64::ZERO);
        if self.is_summon(ent) {UnitStats::from_refs(self.source_buffs(ent),false).final_atk(base,ent)} else {base}
    }

    fn get_asd_interval(&self, e: EntityHandle) -> Fixed64 {
        let Some(ent) = Self::handle_to_entity(e) else {
            return Fixed64::ZERO;
        };
        let Some(base_interval) = self.source_attack(ent).map(|t| t.asd.v) else {
            return Fixed64::ZERO;
        };
        let stats =
            UnitStats::from_refs(self.source_buffs(ent), self.source_is_building(ent));
        let interval = stats.base_attack_interval(base_interval, ent) / stats.final_attack_speed_mult(ent);
        interval.max(Fixed64::from_raw(1))
    }

    fn get_asd_count(&self, e: EntityHandle) -> Fixed64 {
        let Some(ent) = Self::handle_to_entity(e) else {
            return Fixed64::ZERO;
        };
        self.overlay_asd_count
            .get(&ent)
            .copied()
            .or_else(|| self.source_attack(ent).map(|t| t.asd_count))
            .unwrap_or(Fixed64::ZERO)
    }

    fn set_asd_count(&mut self, e: EntityHandle, v: Fixed64) {
        if let Some(ent) = Self::handle_to_entity(e) {
            self.overlay_asd_count.insert(ent, v);
            self.outcomes.push(Outcome::ScriptSetAsdCount {
                entity: ent,
                asd_count: v,
            });
        }
    }

    fn set_tower_atk(&mut self, e: EntityHandle, v: Fixed64) {
        if let Some(ent) = Self::handle_to_entity(e) {
            self.outcomes.push(Outcome::ScriptSetTowerAtk {
                entity: ent,
                value: v,
            });
        }
    }

    fn set_tower_range(&mut self, e: EntityHandle, v: Fixed64) {
        if let Some(ent) = Self::handle_to_entity(e) {
            self.outcomes.push(Outcome::ScriptSetTowerRange {
                entity: ent,
                value: v,
            });
        }
    }

    fn set_asd_interval(&mut self, e: EntityHandle, v: Fixed64) {
        if let Some(ent) = Self::handle_to_entity(e) {
            self.outcomes.push(Outcome::ScriptSetAsdInterval {
                entity: ent,
                value: v,
            });
        }
    }

    fn set_facing(&mut self, e: EntityHandle, angle: Angle) {
        if let Some(ent) = Self::handle_to_entity(e) {
            self.overlay_facing.insert(ent, angle);
            self.outcomes.push(Outcome::ScriptSetFacing {
                entity: ent,
                facing: angle,
            });
        }
    }

    fn get_facing(&self, e: EntityHandle) -> Angle {
        let Some(ent) = Self::handle_to_entity(e) else {
            return Angle::ZERO;
        };
        self.overlay_facing
            .get(&ent)
            .copied()
            .or_else(|| self.cache.facing.get(ent).map(|f| f.0))
            .or_else(|| self.retired_source(ent).and_then(|source|source.facing.map(|f|f.0)))
            .unwrap_or(Angle::ZERO)
    }

    fn query_nearest_enemy(
        &self,
        center: Vec2,
        radius: Fixed64,
        of: EntityHandle,
    ) -> ROption<EntityHandle> {
        let Some(of_ent) = Self::handle_to_entity(of) else {
            return RNone;
        };
        if self.is_summon(of_ent) {
            let focus=self.summon_focus_target(of_ent);
            return self.cache.near(center,radius).into_iter()
                .filter(|e|self.summon_target_allowed(of_ent,*e,center,radius,false))
                .filter_map(|e|self.cache.pos.get(e).map(|p|(e,p.0.distance_squared(center).raw())))
                .min_by_key(|(e,distance)|(Some(*e)!=focus,*distance,self.unit_order(of_ent,*e)))
                .map(|(e,_)|RSome(Self::entity_to_handle(e))).unwrap_or(RNone);
        }
        let priority = self.source_tower(of_ent)
            .map(|tower| tower.target_priority)
            .unwrap_or(TowerTargetPriority::Nearest);
        query_script_tower_enemy_with_source(self.cache, center, radius, of, priority,self.retired_source(of_ent))
    }

    fn play_vfx(&mut self, id: RStr<'_>, at: Vec2) {
        log::debug!(
            "[scripting] play_vfx id={} at=({},{})",
            id.as_str(),
            at.x.to_f32_for_render(),
            at.y.to_f32_for_render()
        );
    }

    fn play_sfx(&mut self, id: RStr<'_>, at: Vec2) {
        log::debug!(
            "[scripting] play_sfx id={} at=({},{})",
            id.as_str(),
            at.x.to_f32_for_render(),
            at.y.to_f32_for_render()
        );
    }

    fn rand_unit(&mut self) -> Fixed64 {
        let request_ordinal = self
            .random_request_base
            .saturating_add(u64::from(self.invocation_rng_op));
        self.invocation_rng_op = self.invocation_rng_op.wrapping_add(1);
        Fixed64::from_raw(
            (crate::runtime::tick_random_u64(
                self.cache.rng_seed,
                self.cache.tick.0,
                request_ordinal,
            ) % 1024) as i64,
        )
    }

    fn log_info(&self, msg: RStr<'_>) {
        log::debug!("[script] {}", msg.as_str());
    }

    fn log_at(&self, level: u8, msg: RStr<'_>) {
        match level {
            1 => log::warn!("[script] {}", msg.as_str()),
            2 => log::error!("[script] {}", msg.as_str()),
            _ => log::info!("[script] {}", msg.as_str()),
        }
    }

    fn sum_stat(&self, e: EntityHandle, stat_key: StatKey) -> Fixed64 {
        Self::handle_to_entity(e)
            .map(|ent| self.source_buffs(ent).sum_add(ent, stat_key))
            .unwrap_or(Fixed64::ZERO)
    }

    fn product_stat(&self, e: EntityHandle, stat_key: StatKey) -> Fixed64 {
        Self::handle_to_entity(e)
            .map(|ent| self.source_buffs(ent).product_mult(ent, stat_key))
            .unwrap_or(Fixed64::ONE)
    }

    fn get_final_move_speed(&self, e: EntityHandle) -> Fixed64 {
        let Some(ent) = Self::handle_to_entity(e) else {
            return Fixed64::ZERO;
        };
        let base = self.source_property(ent)
            .map(|p| p.msd)
            .unwrap_or(Fixed64::ZERO);
        UnitStats::from_refs(
            self.source_buffs(ent),
            self.source_is_building(ent),
        )
        .final_move_speed(base, ent)
    }

    fn get_final_atk(&self, e: EntityHandle) -> Fixed64 {
        let Some(ent) = Self::handle_to_entity(e) else {
            return Fixed64::ZERO;
        };
        let base = self.source_attack(ent)
            .map(|t| t.atk_physic.v)
            .unwrap_or(Fixed64::ZERO);
        UnitStats::from_refs(
            self.source_buffs(ent),
            self.source_is_building(ent),
        )
        .final_atk(base, ent)
    }

    fn get_tower_upgrade(&self, e: EntityHandle, path: u8) -> u8 {
        Self::handle_to_entity(e)
            .and_then(|ent| self.source_tower(ent))
            .and_then(|tower| tower.upgrade_levels.get(path as usize))
            .copied()
            .unwrap_or(0)
    }

    fn has_tower_flag(&self, e: EntityHandle, flag: RStr<'_>) -> bool {
        Self::handle_to_entity(e)
            .and_then(|ent| self.source_tower(ent))
            .map(|t| t.upgrade_flags.iter().any(|f| f == flag.as_str()))
            .unwrap_or(false)
    }

    fn apply_tower_permanent_buff(
        &mut self,
        e: EntityHandle,
        buff_id: RStr<'_>,
        modifiers_json: RStr<'_>,
    ) {
        self.add_stat_buff(e, buff_id, Fixed64::from_raw(i64::MAX), modifiers_json);
    }

    fn get_final_attack_range(&self, e: EntityHandle) -> Fixed64 {
        let Some(ent) = Self::handle_to_entity(e) else {
            return Fixed64::ZERO;
        };
        let base = self.source_attack(ent)
            .map(|t| t.range.v)
            .unwrap_or(Fixed64::ZERO);
        UnitStats::from_refs(
            self.source_buffs(ent),
            self.source_is_building(ent),
        )
        .final_attack_range(base, ent)
    }

    fn get_buff_payload(&self, e: EntityHandle, buff_id: RStr<'_>) -> ROption<abi_stable::std_types::RString> {
        Self::handle_to_entity(e)
            .and_then(|ent| {
                // A unit variable written earlier in this event reads back: a cast's passive runs
                // before its on_cast (E267), and the on_cast acts on what the passive just set.
                if buff_id.as_str().starts_with(super::super::unit_var::PREFIX) {
                    for outcome in self.outcomes.iter().rev() {
                        match outcome {
                            Outcome::AddBuff {target,buff_id:id,payload,..} if *target==ent && id.as_str()==buff_id.as_str() => return Some(payload.to_string().into()),
                            Outcome::ScriptRemoveBuff {target,buff_id:id} if *target==ent && id.as_str()==buff_id.as_str() => return None,
                            _ => {}
                        }
                    }
                }
                self.source_buffs(ent).get(ent, buff_id.as_str()).map(|b| b.payload.to_string().into())
            })
            .into()
    }

    fn get_buff_remaining(&self, e: EntityHandle, buff_id: RStr<'_>) -> Fixed64 {
        Self::handle_to_entity(e)
            .and_then(|ent| {
                self.source_buffs(ent).get(ent, buff_id.as_str())
                    .map(|b| b.remaining)
            })
            .unwrap_or(Fixed64::ZERO)
    }

    fn current_mana(&self, e: EntityHandle) -> Fixed64 {
        Self::handle_to_entity(e)
            .and_then(|ent| {
                if let Some(pool)=self.mana_views.get(&ent) {return Some(pool.current());}
                self.cache.hero.get(ent).map(|hero| hero.mana_pool.as_ref()
                    .map(|pool| pool.current()).unwrap_or_else(|| hero.get_max_mana()))
                    .or_else(|| self.cache.unit_mana(ent).map(|mana| mana.pool.current()))
            })
            .unwrap_or(Fixed64::ZERO)
    }

    fn spend_mana(&mut self, e: EntityHandle, amount: Fixed64, ability_id: RStr<'_>) -> bool {
        let Some(entity)=Self::handle_to_entity(e) else {return false;};
        if !self.cache.entities.is_alive(entity) {return false;}
        // A summon with mana (unit_mana) spends from its own pool, settled as a delta.
        if self.cache.hero.get(entity).is_none() {
            let Some(mut pool)=self.unit_mana_view(entity) else {return false;};
            if ability_id.len()>256 || pool.spend(amount).is_err() {return false;}
            if amount>Fixed64::ZERO {
                self.mana_views.insert(entity,pool);
                self.outcomes.push(Outcome::ScriptUnitManaDelta {entity,amount:-amount});
                self.stage_mana_spent(entity,amount,ability_id.as_str().to_owned());
            }
            return true;
        }
        let Some(hero)=self.cache.hero.get(entity) else {return false;};
        if hero.mana_pool.is_none() {return amount>=Fixed64::ZERO;}
        if !self.mana_transaction && self.relative_mana && self.managed_mana_entity(e).is_some() && ability_id.len()<=256 {
            // No ledger (E506): the spend is the relative set `seen - amount` against the mana this
            // hook saw (mana_burn SET_BUFF, as restore_mana, E437), so a cost paid in between stays.
            use crate::runtime::native::mana_burn::{SetSpec, SET_BUFF};
            let mut pool=self.mana_views.get(&entity).cloned().unwrap_or_else(||hero.mana_pool.clone().unwrap());
            let seen=pool.current();
            if pool.spend(amount).is_err() {return false;}
            if amount>Fixed64::ZERO {
                let Some(spec)=SetSpec::checked(pool.current()).and_then(|spec|spec.relative_to(seen)) else {return false;};
                self.mana_views.insert(entity,pool);
                self.outcomes.push(Outcome::AddBuff {target:entity,buff_id:SET_BUFF.into(),duration:Fixed64::ONE,payload:spec.payload().into()});
            }
            return true;
        }
        if !self.mana_transaction || self.managed_mana_entity(e).is_none()
            || ability_id.len()>256 {return false;}
        let mut pool=self.mana_views.get(&entity).cloned().unwrap_or_else(||hero.mana_pool.clone().unwrap());
        if pool.spend(amount).is_err() {return false;}
        if amount>Fixed64::ZERO {
            self.stage_mana_pool(entity,pool);
            self.stage_mana_spent(entity,amount,ability_id.as_str().to_owned());
        }
        true
    }

    fn restore_mana(&mut self, e: EntityHandle, amount: Fixed64) {
        if let Some(entity)=Self::handle_to_entity(e).filter(|entity|self.cache.hero.get(*entity).is_none()) {
            let Some(mut pool)=self.unit_mana_view(entity) else {return;};
            let Ok(restored)=pool.restore(amount) else {return;};
            if restored>Fixed64::ZERO {
                self.mana_views.insert(entity,pool);
                self.outcomes.push(Outcome::ScriptUnitManaDelta {entity,amount:restored});
                self.outcomes.push(Outcome::ScriptManaGained {entity,amount:restored});
            }
            return;
        }
        if !self.mana_transaction {
            // No cast mana ledger (a status event, aura or damage hook): a one-shot relative mana
            // set the host settles serially, clamped to the pool, as v3 set_mana (E437).
            use crate::runtime::native::mana_burn::{SetSpec, SET_BUFF};
            let Some(entity)=Self::handle_to_entity(e) else {return;};
            let Some(seen)=self.cache.hero.get(entity).and_then(|hero|hero.mana_pool.as_ref()).map(|pool|pool.current()) else {return;};
            if amount<=Fixed64::ZERO {return;}
            let Some(spec)=SetSpec::checked(seen+amount).and_then(|spec|spec.relative_to(seen)) else {return;};
            self.outcomes.push(Outcome::AddBuff {target:entity,buff_id:SET_BUFF.into(),duration:Fixed64::ONE,payload:spec.payload().into()});
            return;
        }
        let Some(entity)=self.managed_mana_entity(e) else {return;};
        let mut pool=self.mana_views.get(&entity).cloned()
            .unwrap_or_else(||self.cache.hero.get(entity).unwrap().mana_pool.clone().unwrap());
        let Ok(restored)=pool.restore(amount) else {return;};
        if restored>Fixed64::ZERO {
            self.stage_mana_pool(entity,pool);
            self.outcomes.push(Outcome::ScriptManaGained {entity,amount:restored});
        }
    }

    fn ext(&mut self, op: u32, args: abi_stable::std_types::RSlice<'_, omb_script_abi::ext::ExtArg>)
        -> abi_stable::std_types::RResult<omb_script_abi::ext::ExtValue, abi_stable::std_types::RString> {
        use abi_stable::std_types::{RErr, ROk};
        use omb_script_abi::ext::{op, ExtArg as A, ExtValue as V};
        let _lap = crate::runtime::span_probe::tally(match op { op::STATUS_IMMUNE => "ext.immune", op::UNITS_IN_RANGE => "ext.units", op::UNIT_ATTR => "ext.attr", op::IS_VISIBLE_TO => "ext.visible",
            op::CUE => "ext.cue", op::TREE_ALIVE => "ext.tree", op::STATUS_INSTANCES => "ext.instances", op::RETIRED_IN_RANGE => "ext.retired", op::UNIT_ABILITY_ATTR => "ext.ability", _ => "ext.rest" });
        if let Some(hook) = self.tick_mana.as_mut() {
            if hook.summoning { return RErr("spawn continuation closed".into()); }
            // An intervening ext call ends the old grant, including an empty slot read.
            if op != 32 { hook.grant = None; }
        }
        match (op, args.as_slice()) {
            (33, [A::Unit(from), A::Num(limit), A::Str(ability)]) => {
                if self.unmetered_forest.is_some() && self.unmetered_forest == Self::handle_to_entity(*from)
                    && self.mana_transaction && *limit >= Fixed64::ZERO
                    && ability.as_str() == super::cast_mana::FOREST_PULSE {
                    self.unmetered_forest = None;
                    return ROk(V::None);
                }
                let payer = self.managed_mana_entity(*from);
                if payer.is_none() || payer != self.capped_caster.map(|row| row.0) || !self.mana_transaction
                    || self.capped_limit.is_some() || *limit < Fixed64::ZERO
                    || ability.as_str() != super::cast_mana::FOREST_PULSE {
                    return RErr("invalid capped cast debit".into());
                }
                self.capped_limit = Some(*limit);
                ROk(V::None)
            }
            (29, [A::Unit(owner), A::Num(amount), A::Str(ability), A::Str(slot), A::Str(context)]) => {
                let Some(owner) = self.managed_mana_entity(*owner) else { return RErr("invalid mana owner".into()) };
                let Some(hook) = self.tick_mana.as_mut() else { return RErr("not a tick hook".into()) };
                let source = hook.source;
                let Some(tag) = self.cache.tags.get(source) else { return RErr("missing tick source".into()) };
                if *amount <= Fixed64::ZERO || !(1..=256).contains(&ability.len())
                    || !(1..=256).contains(&slot.len()) || context.len() > 4096
                    || !hook.spawns.is_empty()
                    || hook.replies.iter().any(|r| r.request.slot == slot.as_str())
                    || hook.cancellations.iter().any(|r| r.slot == slot.as_str())
                    || hook.requests.len() >= 64 || hook.requests.iter().any(|r| r.slot == slot.as_str())
                    || !super::tick_mana::same_team(&self.cache.faction, source, owner) {
                    return RErr("invalid tick mana request".into());
                }
                hook.requests.push(super::tick_mana::Request {
                    issued_team: self.cache.faction.get(source).map(|f| f.team_id),
                    tick: self.cache.tick.0, source, owner, ordinal: hook.requests.len() as u32,
                    amount: *amount, script: tag.unit_id.clone(), ability: ability.as_str().to_owned(),
                    slot: slot.as_str().to_owned(), context: context.as_str().to_owned(),
                });
                ROk(V::None)
            }
            (30 | 31, [A::Str(slot)]) => {
                if !(1..=256).contains(&slot.len()) { return RErr("invalid mana slot".into()); }
                let Some(hook) = self.tick_mana.as_mut() else { return RErr("not a tick hook".into()) };
                if let Some((index,c)) = hook.cancellations.iter().enumerate().find(|(_,c)| c.slot == slot.as_str()) {
                    if index >= 64 || hook.cancellation_used & (1u64 << index) != 0 {
                        return RErr("cancelled slot already consumed".into());
                    }
                    if op == 31 { return ROk(V::None); }
                    hook.cancellation_used |= 1u64 << index;
                    hook.consumed = true;
                    hook.grant = None;
                    return if c.paid { ROk(V::Str(format!("cancelled:{}",c.order).into())) }
                        else { ROk(V::Bool(false)) };
                }
                let Some(i) = hook.replies.iter().position(|row| row.request.slot == slot.as_str()) else {
                    if op == 31 {
                        if let Some(pending) = hook.requests.iter().find(|r| r.slot == slot.as_str()) {
                            return ROk(V::Str(pending.context.as_str().into()));
                        }
                    }
                    return ROk(V::None);
                };
                if op == 31 { ROk(V::Str(hook.replies[i].request.context.as_str().into())) }
                else {
                    let reply = hook.replies.remove(i);
                    let paid = reply.paid;
                    hook.paid |= paid;
                    hook.grant = paid.then_some(reply.request);
                    hook.consumed = true;
                    ROk(V::Bool(paid))
                }
            }
            (32, [A::Unit(owner), A::Str(unit), A::Point(pos), A::Num(duration), A::Str(slot)]) => {
                let Some(hook) = self.tick_mana.as_mut() else { return RErr("not a tick hook".into()) };
                let Some(grant) = hook.grant.take() else { return RErr("missing spawn grant".into()) };
                if !self.outcomes.is_empty() { return RErr("requires a dedicated spawn continuation".into()); }
                let Some(owner) = Self::handle_to_entity(*owner) else { return RErr("bad summon owner".into()) };
                if grant.owner != owner || grant.source != hook.source || grant.slot != slot.as_str()
                    || grant.tick >= self.cache.tick.0 || grant.amount <= Fixed64::ZERO
                    || grant.issued_team != self.cache.faction.get(hook.source).map(|f| f.team_id)
                    || !self.cache.tags.get(hook.source).is_some_and(|t| t.unit_id == grant.script) {
                    return RErr("wrong spawn payment".into());
                }
                let Some(faction) = self.cache.faction.get(owner).cloned() else { return RErr("missing faction".into()) };
                if !hook.paid || !hook.requests.is_empty() || hook.spawns.len() >= 128
                    || !(1..=256).contains(&unit.len()) || self.overlay_pos.contains_key(&owner)
                    || !super::tick_mana::same_team(&self.cache.faction, hook.source, owner) {
                    return RErr("invalid deferred summon".into());
                }
                hook.summoning = true;
                hook.spawns.push(spawn_batch::Request {
                    key: spawn_batch::Key { tick: self.cache.tick.0, source: hook.source, local: hook.spawns.len() as u32 },
                    ordinal: hook.ordinal, owner, faction, player: self.cache.player_owner.get(owner).map(|p| p.player_id),
                    unit: unit.as_str().to_owned(), pos: *pos, duration: *duration, cancelled: false,
                });
                ROk(V::None)
            }
            (32, _) => {
                if let Some(hook) = self.tick_mana.as_mut() { hook.grant = None; }
                RErr("expected payer, template, point, duration, slot".into())
            }
            (op::DAMAGE_TRACE_ENABLED, []) => ROk(V::Bool(self.cache.damage_trace)),
            (op::CUE, [A::Num(cue), A::Unit(source), at, to, A::Num(radius), A::Num(duration)]) => {
                // One hook over a crowd stops here: the tick's bound would drop these anyway.
                if self.cues_emitted >= MAX_CUES_PER_HOOK { return ROk(V::None); }
                let (at_unit, at_point) = match at {
                    A::Unit(unit) => match Self::handle_to_entity(*unit) {
                        Some(entity) => (Some(entity), (0, 0)),
                        None => return ROk(V::None),
                    },
                    A::Point(point) => (None, (point.x.raw(), point.y.raw())),
                    _ => return RErr("cue: at must be a unit or a point".into()),
                };
                let (to_unit, to_point) = match to {
                    A::Unit(unit) => (Self::handle_to_entity(*unit), None),
                    A::Point(point) => (None, Some((point.x.raw(), point.y.raw()))),
                    A::Bool(false) => (None, None),
                    _ => return RErr("cue: to must be a unit, a point or false".into()),
                };
                self.cues_emitted += 1;
                self.outcomes.push(Outcome::Cue { cue: cue.raw() as u64, source: Self::handle_to_entity(*source),
                    at_unit, at_point, to_unit, to_point, radius_raw: radius.raw().max(0), duration_raw: duration.raw().max(0) });
                ROk(V::None)
            }
            (op::CANCEL_ORDER, []) => match &mut self.order_filter {
                Some(refused) => { *refused = true; ROk(V::None) }
                None => RErr("GameWorld::ext: CANCEL_ORDER outside an order filter".into()),
            },
            (op::END_CHANNEL, [A::Unit(unit)]) => {
                if let Some(entity) = Self::handle_to_entity(*unit) {
                    self.outcomes.push(Outcome::ScriptEndChannel { entity });
                }
                ROk(V::None)
            }
            (op::DAMAGE_TAG, [A::Str(ability), A::Str(path)]) => {
                if self.cache.damage_trace {
                    self.outcomes.push(Outcome::ScriptDamageTag { ability: ability.to_string(), path: path.to_string() });
                }
                ROk(V::None)
            }
            (op::ABILITY_LEVEL, [A::Unit(unit), A::Str(ability)]) => {
                // A hero's rank, else the rank an illusion copied (v3 copy.abilities).
                let level = Self::handle_to_entity(*unit).map_or(0, |entity| match self.cache.hero.get(entity) {
                    Some(hero) => hero.get_ability_level(ability.as_str()).max(0),
                    None => crate::runtime::native::illusion::ability_level(self.source_buffs(entity), entity, ability.as_str()),
                });
                ROk(V::Num(Fixed64::from_i32(level)))
            }
            (op::DAMAGE_CREDIT, [A::Unit(credit)]) => {
                match Self::handle_to_entity(*credit).filter(|credit| self.cache.entities.is_alive(*credit)) {
                    Some(credit) => { self.outcomes.push(Outcome::ScriptDamageCredit { credit }); ROk(V::None) }
                    None => ROk(V::None),
                }
            }
            (op::UNITS_IN_RANGE, [A::Point(center), A::Num(radius), A::Unit(of), A::Str(team)]) => {
                let Some(team) = (match team.as_str() { "ally" => Some(Some(true)), "enemy" => Some(Some(false)), "both" => Some(None), _ => None })
                    else { return RErr(abi_stable::std_types::RString::from(format!("GameWorld::ext: unknown team {team}"))) };
                let Some(viewer) = Self::handle_to_entity(*of) else { return ROk(V::Units(abi_stable::std_types::RVec::new())) };
                let Some(mine) = Self::handle_to_entity(*of).and_then(|of| self.source_faction(of)).map(|f| f.team_id)
                    else { return ROk(V::Units(abi_stable::std_types::RVec::new())) };
                if *radius < Fixed64::ZERO { return ROk(V::Units(abi_stable::std_types::RVec::new())); }
                let r2 = *radius * *radius;
                let _lap = crate::runtime::span_probe::tally("wa.units");
                let mut found: Vec<_> = self.cache.near(*center, *radius).into_iter()
                    .filter_map(|entity| Some((entity, self.cache.pos.get(entity)?.0.distance_squared(*center), self.cache.faction.get(entity)?)))
                    .filter(|(entity, distance, faction)| self.listed(*entity) && *distance <= r2 && team.is_none_or(|ally| (faction.team_id == mine) == ally))
                    .map(|(entity, distance, _)| ((distance.raw(), self.unit_order(viewer, entity)), entity)).collect();
                found.sort_by_key(|(order, _)| *order);
                ROk(V::Units(found.into_iter().map(|(_, entity)| Self::entity_to_handle(entity)).collect()))
            }
            // E532: combat units removed within the last `within` seconds, for `include_dead`.
            (op::RETIRED_IN_RANGE, [A::Point(center), A::Num(radius), A::Unit(of), A::Str(team), A::Num(within)]) => {
                let Some(team) = (match team.as_str() { "ally" => Some(Some(true)), "enemy" => Some(Some(false)), "both" => Some(None), _ => None })
                    else { return RErr(abi_stable::std_types::RString::from(format!("GameWorld::ext: unknown team {team}"))) };
                let Some(mine) = Self::handle_to_entity(*of).and_then(|of| self.source_faction(of)).map(|f| f.team_id)
                    else { return ROk(V::Units(abi_stable::std_types::RVec::new())) };
                let (Some(rows), true) = (self.cache.retired_positions.as_ref(), *radius >= Fixed64::ZERO && *within >= Fixed64::ZERO)
                    else { return ROk(V::Units(abi_stable::std_types::RVec::new())) };
                let now = self.cache.tick.0 as u64;
                // Nonnegative Q10 seconds. Widen before multiplying and keep the inclusive lower bound.
                let span = (u128::from(within.raw() as u64) * u128::from(crate::lockstep_timing::LOCKSTEP_TPS)
                    / crate::lockstep_timing::LOCKSTEP_FIXED_SCALE as u128) as u64;
                let found = rows.units_in_range(omoba_sim::Vec2::new(center.x, center.y), *radius, now.saturating_sub(span));
                ROk(V::Units(found.into_iter().filter(|(_, t)| team.is_none_or(|ally| (*t == mine) == ally))
                    .map(|(entity, _)| Self::entity_to_handle(entity)).collect()))
            }
            // E534: a team's match landmark (its base for base / fort).
            (op::LANDMARK, [A::Num(team), A::Str(kind)]) => {
                let team = u32::try_from(team.raw() >> 10).ok();
                let found = self.cache.moba.as_ref().zip(team).and_then(|(state, team)| {
                    let side = state.config.teams.iter().position(|t| *t == team)?;
                    match kind.as_str() { "base" | "fort" => state.bases[side], _ => None }
                }).filter(|e| self.cache.entities.is_alive(*e));
                ROk(found.map_or(V::None, |e| V::Unit(Self::entity_to_handle(e))))
            }
            (op::CAST_RELEASED, []) => ROk(V::Bool(self.cast_released)),
            (op::VECTOR_END, []) => ROk(self.vector_end.map_or(V::None, V::Point)),
            (op::EVENT_ITEM_SLOT, []) => ROk(self.event_item_slot.and_then(|slot| i32::try_from(slot).ok())
                .map_or(V::None, |slot| V::Num(Fixed64::from_i32(slot)))),
            (op::IS_VISIBLE_TO, [A::Unit(x), A::Unit(u)]) => ROk(V::Bool(self.is_visible_to(*x, *u))),
            (op::REFUND, [A::Str(what)]) if what.as_str() == "cooldown" => { self.refund_cooldown = true; ROk(V::None) }
            (op::REFUND, [A::Str(what)]) if what.as_str() == "mana" && self.event_item_slot.is_some() => { self.refund_mana = true; ROk(V::None) }
            (op::STATUS_IMMUNE, [A::Unit(unit), A::Str(status), states @ ..]) => {
                let mut held = Vec::with_capacity(states.len());
                for state in states { let A::Str(state) = state else { return RErr("STATUS_IMMUNE: states are strings".into()) }; held.push(state.as_str()); }
                ROk(V::Bool(Self::handle_to_entity(*unit).filter(|entity| self.source_buffs(*entity).may_refuse(*entity)).is_some_and(|entity|
                    super::super::dispel::registry().immune(self.source_buffs(entity), entity, status.as_str(), &held))))
            }
            (op::TREE_ALIVE, [A::Point(p)]) => ROk(V::Bool(super::super::tree_cut::standing_tree_near(&self.cache.blocked,
                omoba_sim::Vec2::new(p.x, p.y), Fixed64::ZERO).is_some())),
            (op::STATUS_INSTANCES, [A::Unit(unit), A::Str(runtime_id)]) => {
                let count = Self::handle_to_entity(*unit).map_or(0, |entity| self.source_buffs(entity).iter_for(entity)
                    .filter(|(key, _)| omoba_template_ids::instance_number(key).is_some()
                        && omoba_template_ids::instance_base(key) == runtime_id.as_str()).count());
                ROk(V::Num(Fixed64::from_i32(i32::try_from(count).unwrap_or(i32::MAX))))
            }
            (op::EVENT_ABILITY_TAG, [A::Str(tag)]) => {
                use omb_script_abi::ext::ability_tag as name;
                let Some(ability) = &self.event_ability else {
                    return if [name::ULTIMATE, name::TOGGLE, name::PASSIVE, name::ITEM, name::NO_CAST_TRIGGER].contains(&tag.as_str()) { ROk(V::Bool(false)) }
                        else { RErr(abi_stable::std_types::RString::from(format!("GameWorld::ext: unknown ability tag {tag}"))) };
                };
                match tag.as_str() {
                    name::ULTIMATE => ROk(V::Bool(ability.ultimate)),
                    name::TOGGLE => ROk(V::Bool(ability.toggle)),
                    name::PASSIVE => ROk(V::Bool(ability.passive)),
                    name::ITEM => ROk(V::Bool(ability.item)),
                    name::NO_CAST_TRIGGER => ROk(V::Bool(ability.no_cast_trigger)),
                    _ => RErr(abi_stable::std_types::RString::from(format!("GameWorld::ext: unknown ability tag {tag}"))),
                }
            }
            (op::EVENT_ABILITY_ATTR, [A::Str(attr)]) => {
                use omb_script_abi::ext::event_ability_attr as name;
                if attr.as_str() == name::RAW_DAMAGE { return ROk(V::Num(self.event_raw_damage)); }
                match (&self.event_ability, attr.as_str()) {
                    (None, name::ID | name::CAST_POINT | name::IS_TOGGLE | name::POINT | name::CAST_RANGE | name::MANA_COST) => ROk(V::None),
                    (Some(ability), name::CAST_RANGE) => ROk(V::Num(ability.cast_range)),
                    (Some(ability), name::MANA_COST) => ROk(V::Num(ability.mana_cost)),
                    (Some(ability), name::POINT) => ROk(V::Point(ability.point)),
                    (Some(ability), name::ID) => ROk(V::Str(ability.id.as_str().into())),
                    (Some(ability), name::CAST_POINT) => ROk(V::Num(ability.cast_point)),
                    (Some(ability), name::IS_TOGGLE) => ROk(V::Bool(ability.toggle)),
                    _ => RErr(abi_stable::std_types::RString::from(format!("GameWorld::ext: unknown event ability attribute {attr}"))),
                }
            }
            (op::UNIT_ATTR, [A::Unit(unit), A::Str(attr)]) => match self.unit_attr(*unit, attr.as_str()) {
                Some(value) => ROk(value),
                None => RErr(abi_stable::std_types::RString::from(format!("GameWorld::ext: unknown unit attribute {attr}"))),
            },
            (op::UNIT_ABILITY_ATTR, [A::Unit(unit), A::Str(ability), A::Str(attr)]) => {
                use omb_script_abi::ext::ability_attr as name;
                let hero = Self::handle_to_entity(*unit).and_then(|entity| self.cache.hero.get(entity));
                let ability = ability.as_str();
                let def = omoba_template_ids::ability_by_name(ability).and_then(omoba_template_ids::ability_const);
                let level = hero.map_or(0, |hero| hero.get_ability_level(ability).max(0));
                match attr.as_str() {
                    name::COOLDOWN_REMAINING => ROk(V::Num(hero.map_or(Fixed64::ZERO, |hero| hero.get_cooldown(ability)))),
                    name::IS_READY => ROk(V::Bool(hero.is_some_and(|hero| hero.get_ability_level(ability) > 0 && hero.cast_ready(ability)))),
                    // E497: its full cooldown at the level held, and its kind.
                    name::COOLDOWN => ROk(V::Num(full_cooldown(ability, level))),
                    name::IS_PASSIVE => ROk(V::Bool(def.is_some_and(|def| def.ability_type == omoba_template_ids::AbilityTypeC::Passive))),
                    name::IS_TOGGLE => ROk(V::Bool(def.is_some_and(|def| def.ability_type == omoba_template_ids::AbilityTypeC::Toggle))),
                    _ => RErr(abi_stable::std_types::RString::from(format!("GameWorld::ext: unknown ability attribute {attr}"))),
                }
            }
            (op::SCRIPT_ERROR, [A::Unit(holder), A::Str(ability), A::Str(hook), A::Str(message)]) => {
                if ability.as_str() == "a09_deep_tentacles" && hook.as_str() == "on_ability_executed" {
                    self.tentacle_hook_failed = true;
                }
                log::warn!("[scripting] {} {} on {}:{}: {}", ability.as_str(), hook.as_str(), holder.id, holder.gen, message.as_str());
                if let Some(log) = &self.cache.script_errors {
                    let clip = |text: &str| text.chars().take(512).collect::<String>();
                    log.push(ScriptErrorRow { tick: self.cache.tick.0, entity: (holder.id, holder.gen), ability: clip(ability.as_str()),
                        hook: clip(hook.as_str()), message: clip(message.as_str()) });
                }
                ROk(V::None)
            }
            (op::ABILITY_IN_SLOT, [A::Unit(unit), A::Num(slot)]) => {
                let hero = Self::handle_to_entity(*unit).and_then(|entity| self.cache.hero.get(entity));
                let slot = usize::try_from(slot.raw() >> 10).ok().filter(|_| *slot >= Fixed64::ZERO);
                // an empty slot ("", E578) holds nothing
                ROk(match hero.zip(slot).and_then(|(hero, slot)| hero.abilities.get(slot)).filter(|id| !id.is_empty()) {
                    Some(id) => V::Str(id.as_str().into()),
                    None => V::None,
                })
            }
            (op::ITEM_IN_SLOT, [A::Unit(unit), A::Num(slot)]) => {
                let inventory = Self::handle_to_entity(*unit)
                    .and_then(|entity| self.cache.inventories.as_ref().and_then(|rows| rows.get(entity)));
                let slot = usize::try_from(slot.raw() >> 10).ok().filter(|_| *slot >= Fixed64::ZERO);
                ROk(match inventory.zip(slot).and_then(|(inventory, slot)| inventory.slots.get(slot)?.as_ref()) {
                    Some(item) => V::Str(item.item_id.as_str().into()),
                    None => V::None,
                })
            }
            (op::ITEM_COOLDOWN, [A::Unit(unit), A::Num(slot)]) => {
                let inventory = Self::handle_to_entity(*unit)
                    .and_then(|entity| self.cache.inventories.as_ref().and_then(|rows| rows.get(entity)));
                let slot = usize::try_from(slot.raw() >> 10).ok().filter(|_| *slot >= Fixed64::ZERO);
                ROk(match inventory.zip(slot).and_then(|(inventory, slot)| inventory.slots.get(slot)?.as_ref()) {
                    Some(item) => V::Num(Fixed64::from_raw((f64::from(item.cooldown_remaining.max(0.0)) * 1024.0).round() as i64)),
                    None => V::None,
                })
            }
            (op::GAME_ATTR, [A::Str(attr)]) => {
                use omb_script_abi::ext::game_attr as name;
                match attr.as_str() {
                    name::IS_NIGHT => ROk(V::Bool(self.cache.night)),
                    name::TIME => ROk(V::Num(self.cache.moba.as_ref().map_or(Fixed64::ZERO, |state| state.elapsed))),
                    name::DT => ROk(V::Num(self.cache.dt)),
                    name::CREEP_WAVE => ROk(V::Num(Fixed64::from_i32(self.cache.moba.as_ref()
                        .map_or(-1, |state| i32::try_from(state.waves).unwrap_or(i32::MAX) - 1)))),
                    name::CREEP_ARMOR_BONUS => ROk(V::Num(Fixed64::from_i32(self.cache.moba.as_ref()
                        .map_or(0, |state| state.config.minion_growth_rules.armor_bonus(state.elapsed))))),
                    _ => RErr(abi_stable::std_types::RString::from(format!("GameWorld::ext: unknown game attribute {attr}"))),
                }
            }
            (op, _) => RErr(abi_stable::std_types::RString::from(format!("GameWorld::ext: unknown op {op} or arguments"))),
        }
    }

    fn get_final_armor(&self, e: EntityHandle) -> Fixed64 {
        let Some(ent) = Self::handle_to_entity(e) else {
            return Fixed64::ZERO;
        };
        let base = self.source_property(ent)
            .map(|c| c.def_physic)
            .unwrap_or(Fixed64::ZERO);
        UnitStats::from_refs(
            self.source_buffs(ent),
            self.source_is_building(ent),
        )
        .final_armor(base, ent)
    }

    fn get_final_magic_resist(&self, e: EntityHandle) -> Fixed64 {
        let Some(ent) = Self::handle_to_entity(e) else {
            return Fixed64::ZERO;
        };
        let base = self.source_property(ent)
            .map(|c| c.def_magic)
            .unwrap_or(Fixed64::ZERO);
        UnitStats::from_refs(
            self.source_buffs(ent),
            self.source_is_building(ent),
        )
        .final_magic_resist(base, ent)
    }

    fn get_evasion_chance(&self, e: EntityHandle) -> Fixed64 {
        let Some(ent) = Self::handle_to_entity(e) else {
            return Fixed64::ZERO;
        };
        UnitStats::from_refs(
            self.source_buffs(ent),
            self.source_is_building(ent),
        )
        .evasion_chance(ent)
    }

    fn get_miss_chance(&self, e: EntityHandle) -> Fixed64 {
        let Some(ent) = Self::handle_to_entity(e) else {
            return Fixed64::ZERO;
        };
        UnitStats::from_refs(
            self.source_buffs(ent),
            self.source_is_building(ent),
        )
        .miss_chance(ent)
    }

    fn get_crit_chance(&self, e: EntityHandle) -> Fixed64 {
        let Some(ent) = Self::handle_to_entity(e) else {
            return Fixed64::ZERO;
        };
        UnitStats::from_refs(
            self.source_buffs(ent),
            self.source_is_building(ent),
        )
        .crit(ent)
        .0
    }

    fn get_crit_multiplier(&self, e: EntityHandle) -> Fixed64 {
        let Some(ent) = Self::handle_to_entity(e) else {
            return Fixed64::ONE;
        };
        UnitStats::from_refs(
            self.source_buffs(ent),
            self.source_is_building(ent),
        )
        .crit(ent)
        .1
    }

    fn get_cooldown_mult(&self, e: EntityHandle) -> Fixed64 {
        let Some(ent) = Self::handle_to_entity(e) else {
            return Fixed64::ONE;
        };
        UnitStats::from_refs(
            self.source_buffs(ent),
            self.source_is_building(ent),
        )
        .cooldown_mult(ent)
    }

    fn is_building(&self, e: EntityHandle) -> bool {
        Self::handle_to_entity(e)
            .map(|ent| self.source_is_building(ent))
            .unwrap_or(false)
    }

    fn get_max_hp_bonus(&self, e: EntityHandle) -> Fixed64 {
        let Some(ent) = Self::handle_to_entity(e) else {
            return Fixed64::ZERO;
        };
        UnitStats::from_refs(
            self.source_buffs(ent),
            self.source_is_building(ent),
        )
        .max_hp_bonus(ent)
    }

    fn get_hp_regen(&self, e: EntityHandle) -> Fixed64 {
        let Some(ent) = Self::handle_to_entity(e) else {
            return Fixed64::ZERO;
        };
        UnitStats::from_refs(
            self.source_buffs(ent),
            self.source_is_building(ent),
        )
        .hp_regen(Fixed64::ZERO, ent)
    }

    fn get_stat_bonus(&self, e: EntityHandle, key: StatKey) -> Fixed64 {
        Self::handle_to_entity(e)
            .map(|ent| self.source_buffs(ent).sum_add(ent, key))
            .unwrap_or(Fixed64::ZERO)
    }

    fn deal_damage_splash(
        &mut self,
        at: Vec2,
        radius: Fixed64,
        damage: Fixed64,
        kind: DamageKind,
        profile: AbiDamageProfile,
        source: ROption<EntityHandle>,
    ) {
        let of = match source {
            ROption::RSome(h) => h,
            ROption::RNone => return,
        };
        if let Some(source_ent) = Self::handle_to_entity(of) {
            let dir = Self::angle_to_rad_f32(self.get_facing(Self::entity_to_handle(source_ent)));
            self.push_tower_fire_fx(source_ent, dir);
        }
        let targets = self.query_enemies_in_range(at, radius, of);
        for th in targets.iter() {
            self.deal_damage(*th, damage, kind, profile, source);
        }
    }

    fn emit_attack_phase_fx(
        &mut self,
        entity: EntityHandle,
        target: Target,
        windup_ms: u32,
        backswing_ms: u32,
    ) {
        let Some(ent) = Self::handle_to_entity(entity) else {
            return;
        };
        let Some(pos) = self.cache.pos.get(ent).map(|p| p.0) else {
            return;
        };
        let (target_entity, target_pos) = match target {
            Target::Entity(handle) => {
                let target_ent = Self::handle_to_entity(handle);
                let tpos = target_ent.and_then(|te| self.cache.pos.get(te).map(|p| p.0));
                (target_ent, tpos)
            }
            Target::Point(point) => (None, Some(point)),
            Target::None => (None, None),
        };
        let dir_angle = if let Some(tpos) = target_pos {
            omoba_sim::trig::atan2(tpos.y - pos.y, tpos.x - pos.x)
        } else {
            self.get_facing(entity)
        };
        self.overlay_facing.insert(ent, dir_angle);
        self.outcomes.push(Outcome::ScriptSetFacing {
            entity: ent,
            facing: dir_angle,
        });
        self.outcomes.push(Outcome::ScriptAttackPhaseCue {
            entity: ent,
            target: target_entity,
            target_pos,
            windup_ms,
            backswing_ms,
            dir_rad: Self::angle_to_rad_f32(dir_angle),
        });
    }
}

/// An ability's full cooldown at `level` from the catalog (the last rank's above its ranks; 0 when
/// not learned or unknown; E497).
fn full_cooldown(ability: &str, level: i32) -> Fixed64 {
    let Some(def) = omoba_template_ids::ability_by_name(ability).and_then(omoba_template_ids::ability_const) else { return Fixed64::ZERO };
    let Some(index) = usize::try_from(level).ok().and_then(|level| level.checked_sub(1)) else { return Fixed64::ZERO };
    def.levels.get(index.min(def.levels.len().saturating_sub(1))).map_or(Fixed64::ZERO, |row| row.cooldown)
}

#[cfg(test)]
mod tests {
    use super::*;
    use abi_stable::{sabi_trait::prelude::TD_Opaque, std_types::RStr};
    use omb_script_abi::{
        script::{UnitScript, UnitScript_TO},
        world::{GameWorld, GameWorldDyn, TowerActiveAbilityAccessDyn},
    };
    use serde_json::json;
    use specs::Builder;
    use std::sync::{
        atomic::{AtomicUsize, Ordering},
        Arc,
    };

    use crate::runtime::{
        comp::{
            PendingTowerAbilityActivation, PendingTowerAbilityActivationQueue,
            PendingTowerAbilityPulse, PendingTowerAbilityPulseQueue, PlayerOwner,
            TowerActiveAbilityState,
        },
        scripting::{dispatch::dispatch_tower_ability_callbacks, ScriptRegistry},
    };

    pub(super) fn world_for_adapter_tests() -> World {
        let mut world = World::new();
        world.register::<TAttack>();
        world.register::<Pos>();
        world.register::<Facing>();
        world.register::<CProperty>();
        world.register::<Unit>();
        world.register::<Hero>();
        world.register::<Faction>();
        world.register::<Creep>();
        world.register::<Tower>();
        world.register::<IsBuilding>();
        world.register::<CollisionRadius>();
        world.register::<ScriptUnitTag>();
        world.register::<PlayerOwner>();
        world.insert(BuffStore::default());
        world.insert(Searcher::default());
        world.insert(BlockedRegions::default());
        world.insert(Tick(42));
        world
    }

    #[test]
    fn ext_reads_unit_ability_and_game_attributes() {
        use omb_script_abi::ext::{ability_attr, game_attr, op, unit_attr as name, ExtArg as A, ExtValue as V};
        use abi_stable::std_types::RSlice;
        use omb_script_abi::stat_keys::StatKey;
        let mut world=world_for_adapter_tests();world.register::<SummonedUnit>();
        let mut hero=Hero::new("inahime".into(),"inahime".into(),String::new());
        hero.strength=20;hero.level=3;hero.level_growth.strength_per_level=Fixed64::from_i32(2);
        hero.mana_pool=Some(crate::runtime::ability_runtime::ManaPool::new(Fixed64::from_i32(50),Fixed64::from_i32(300)).unwrap());
        hero.ability_levels.insert("a02_q".into(),2);hero.start_cooldown("a02_w",Fixed64::from_i32(4));
        hero.ability_levels.insert("a02_w".into(),1);hero.abilities=vec!["a02_q".into(),"a02_w".into(),"a02_e".into()];
        let me=world.create_entity().with(Pos(Vec2::ZERO)).with(Faction::new(FactionType::Player,1)).with(hero).with(TAttack::new(Fixed64::from_i32(30),Fixed64::ONE,Fixed64::from_i32(500),Fixed64::from_i32(900)))
            .with(CProperty {hp:Fixed64::ONE,mhp:Fixed64::ONE,msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::from_i32(25)}).build();
        let summon=world.create_entity().with(SummonedUnit::new_fixed(me,Some(Fixed64::from_i32(30)))).build();
        let pet=world.create_entity().with(SummonedUnit::new_fixed(me,Some(Fixed64::from_i32(30)))).build();
        let at=|x:i32|Pos(Vec2::new(Fixed64::from_i32(x),Fixed64::ZERO));
        let enemy=world.create_entity().with(at(50)).with(Faction::new(FactionType::Enemy,2)).build();
        let ally=world.create_entity().with(at(80)).with(Faction::new(FactionType::Player,1)).build();
        world.create_entity().with(at(500)).with(Faction::new(FactionType::Player,1)).build();
        let camp=world.create_entity().with(at(9000)).with(Faction::new(FactionType::HostileNeutral,0)).build();
        {
            let mut buffs=world.write_resource::<BuffStore>();
            buffs.add(me,"str_aura",Fixed64::from_i32(5),json!({ StatKey::StatsStrengthBonus.as_str(): 6 * 1024 }));
            buffs.add(summon,crate::runtime::native::rules::vocab::state::ILLUSION,Fixed64::from_i32(5),json!({"look":"inahime","abilities":{"a02_q":2},"outgoing":[-768,0,0]}));
            buffs.add(me,crate::runtime::native::ability_channel::STATUS,Fixed64::from_i32(5),json!({}));
            buffs.add(me,"plate",Fixed64::from_i32(5),json!({ StatKey::PhysicalArmorBonus.as_str(): 3 * 1024, StatKey::PreattackBonusDamage.as_str(): 12 * 1024 }));
        }
        crate::runtime::native::rules::world::start_temporary_night(&mut world,Fixed64::from_i32(3));
        // The hero's attack left with 40 physical and a 2x critical.
        world.insert(crate::runtime::native::rules::attack::AttackRecords([(me,crate::runtime::native::rules::attack::AttackRecord {
            seq:1,target:None,windup_tick:0,critical:Some(Fixed64::from_i32(2)),launched:true,missed:false,
            launch_physical:Fixed64::from_i32(40),procs_attack_effects:true,effect_multiplier:Fixed64::ONE,cannot_miss:false,is_orb:false})].into_iter().collect()));
        let cache=ParallelAdapterCache::new(&world,1);let mut adapter=ParallelWorldAdapter::new(&cache,me);
        let (h,s)=(ParallelWorldAdapter::entity_to_handle(me),ParallelWorldAdapter::entity_to_handle(summon));
        let c=ParallelWorldAdapter::entity_to_handle(camp);
        let mut unit=|u:EntityHandle,attr:&str|adapter.ext(op::UNIT_ATTR,RSlice::from_slice(&[A::Unit(u),A::Str(attr.into())])).into_result();
        let n=|v:i32|Ok(V::Num(Fixed64::from_i32(v)));
        assert_eq!(unit(h,name::LEVEL),n(3));
        assert_eq!(unit(s,name::LEVEL),n(1));
        assert_eq!(unit(EntityHandle::INVALID,name::LEVEL),n(0));
        assert_eq!(unit(h,name::STR),n(30),"20 + 2 per level above 1 + 6 bonus");
        assert_eq!(unit(s,name::STR),n(0));
        assert_eq!(unit(h,name::MAX_MANA),n(300));
        assert_eq!(unit(s,name::IS_ILLUSION),Ok(V::Bool(true)));
        assert_eq!(unit(h,name::IS_ILLUSION),Ok(V::Bool(false)));
        assert_eq!((unit(c,name::IS_NEUTRAL),unit(h,name::IS_NEUTRAL)),(Ok(V::Bool(true)),Ok(V::Bool(false))),"E447: the camp has no team");
        assert_eq!(unit(h,name::IS_CHANNELING),Ok(V::Bool(true)));
        assert_eq!(unit(h,name::IS_RANGED),Ok(V::Bool(true)));
        assert_eq!(unit(s,name::IS_RANGED),Ok(V::Bool(false)),"no attack");
        assert_eq!(unit(h,name::IS_CREEP),Ok(V::Bool(false)));
        assert_eq!(unit(s,name::OWNER),Ok(V::Unit(h)));
        let p=ParallelWorldAdapter::entity_to_handle(pet);
        assert_eq!((unit(p,name::IS_SUMMON),unit(s,name::IS_SUMMON),unit(h,name::IS_SUMMON),unit(c,name::IS_SUMMON)),
            (Ok(V::Bool(true)),Ok(V::Bool(false)),Ok(V::Bool(false)),Ok(V::Bool(false))),"a summon, not an illusion, the hero or the camp");
        assert_eq!((unit(s,name::ILLUSION_DAMAGE),unit(p,name::ILLUSION_DAMAGE),unit(h,name::ILLUSION_DAMAGE)),
            (Ok(V::Num(Fixed64::from_raw(256))),n(1),n(1)),"an illusion at -75% physical deals 0.25; others 1");
        assert_eq!(unit(h,name::ATTACK_DAMAGE),n(80),"the attack as it left, critical included");
        assert_eq!(unit(h,name::ATTACK_EFFECT_MULTIPLIER),n(1));
        assert_eq!(unit(s,name::ATTACK_DAMAGE),n(0),"no attack");
        assert_eq!(unit(h,name::OWNER),Ok(V::None));
        assert_eq!((unit(h,name::HERO),unit(s,name::HERO),unit(c,name::HERO)),(Ok(V::Unit(h)),Ok(V::Unit(h)),Ok(V::None)),
            "E575: a hero itself, its illusion its hero, a camp nobody");
        assert_eq!(unit(h,name::PROJECTILE_SPEED),n(900));
        assert_eq!(unit(h,name::AVG_ATTACK),n(42),"30 base + 12 bonus, no critical");
        assert_eq!(unit(h,name::BONUS_ARMOR),n(3));
        assert_eq!(unit(s,name::AVG_ATTACK),n(0),"no attack");
        assert_eq!(unit(h,name::BASE_ATTACK_RANGE),n(500));
        assert_eq!(unit(h,name::BASE_MAGIC_RESIST),n(25));
        assert_eq!(unit(h,name::ATTACK_SPEED_MULT),n(1));
        assert!(unit(h,"no_such_attribute").is_err());
        assert_eq!(unit(h,"tag:boss"),Ok(V::Bool(false)));
        assert_eq!(unit(h,"tag:fountain"),Ok(V::Bool(false)));
        assert_eq!((unit(s,"tag:summon"),unit(h,"tag:summon")),(Ok(V::Bool(true)),Ok(V::Bool(false))));
        // The hero a unit shows: its own id, an illusion's copied unit; nothing for others.
        assert_eq!((unit(h,name::LOOK),unit(s,name::LOOK),unit(c,name::LOOK)),
            (Ok(V::Str("inahime".into())),Ok(V::Str("inahime".into())),Ok(V::None)));
        assert_eq!((unit(c,"tag:neutral"),unit(h,"tag:neutral"),unit(c,"tag:summon")),(Ok(V::Bool(true)),Ok(V::Bool(false)),Ok(V::Bool(false))));
        let mut ability=|a:&str,attr:&str|adapter.ext(op::UNIT_ABILITY_ATTR,
            RSlice::from_slice(&[A::Unit(h),A::Str(a.into()),A::Str(attr.into())])).into_result();
        assert_eq!(ability("a02_q",ability_attr::IS_READY),Ok(V::Bool(true)));
        assert_eq!(ability("a02_w",ability_attr::IS_READY),Ok(V::Bool(false)),"cooling down");
        assert_eq!(ability("a02_e",ability_attr::IS_READY),Ok(V::Bool(false)),"not learned");
        assert_eq!(ability("a02_w",ability_attr::COOLDOWN_REMAINING),n(4));
        // E497: kind and full cooldown at the level held (none when not learned).
        assert_eq!(ability("a02_e",ability_attr::COOLDOWN),n(0),"not learned");
        assert_eq!((full_cooldown("a27_war_banner",2),full_cooldown("a27_war_banner",9),full_cooldown("a27_war_banner",0)),
            (Fixed64::from_i32(30),Fixed64::from_i32(30),Fixed64::ZERO),"its catalog cooldown at the level, the last rank above it");
        assert_eq!((ability("a02_q",ability_attr::IS_PASSIVE),ability("a02_q",ability_attr::IS_TOGGLE)),(Ok(V::Bool(false)),Ok(V::Bool(false))));
        let mut slot=|u:EntityHandle,k:i32|adapter.ext(op::ABILITY_IN_SLOT,RSlice::from_slice(&[A::Unit(u),A::Num(Fixed64::from_i32(k))])).into_result();
        assert_eq!((slot(h,0),slot(h,99),slot(c,0)),(Ok(V::Str("a02_q".into())),Ok(V::None),Ok(V::None)));
        // An illusion reads the ranks it copied (v3 copy.abilities).
        let rank=|adapter:&mut ParallelWorldAdapter<'_>,u:EntityHandle,a:&str|adapter.ext(op::ABILITY_LEVEL,
            RSlice::from_slice(&[A::Unit(u),A::Str(a.into())])).into_result();
        assert_eq!((rank(&mut adapter,s,"a02_q"),rank(&mut adapter,s,"a02_w"),rank(&mut adapter,h,"a02_q")),(n(2),n(0),n(2)));
        let mut game=|attr:&str|adapter.ext(op::GAME_ATTR,RSlice::from_slice(&[A::Str(attr.into())])).into_result();
        assert_eq!(game(game_attr::IS_NIGHT),Ok(V::Bool(true)));
        assert_eq!(game(game_attr::TIME),n(0));
        assert_eq!((game(game_attr::CREEP_WAVE),game(game_attr::CREEP_ARMOR_BONUS)),(n(-1),n(0)),"outside a MOBA match");
        // UNITS_IN_RANGE: allies of `me` (itself included), nearest first.
        let mut near=|team:&str|adapter.ext(op::UNITS_IN_RANGE,RSlice::from_slice(&[A::Point(omb_script_abi::types::Vec2::ZERO),
            A::Num(Fixed64::from_i32(100)),A::Unit(h),A::Str(team.into())])).into_result();
        let (e,a)=(ParallelWorldAdapter::entity_to_handle(enemy),ParallelWorldAdapter::entity_to_handle(ally));
        assert_eq!(near("ally"),Ok(V::Units(vec![h,a].into())),"the far ally and the factionless summon are out");
        assert_eq!(near("enemy"),Ok(V::Units(vec![e].into())));
        assert_eq!(near("both"),Ok(V::Units(vec![h,e,a].into())));
        assert!(near("nobody").is_err());
    }

    /// A summon with mana (unit_mana) spends and regains it like a hero: the hook sees its own
    /// changes at once and settles them as deltas; a unit without mana cannot pay.
    #[test]
    fn a_summon_spends_and_restores_its_own_mana_as_settled_deltas() {
        use crate::runtime::native::unit_mana::UnitMana;
        use omb_script_abi::world::GameWorld;
        let mut world=world_for_adapter_tests();world.register::<UnitMana>();
        let life=CProperty {hp:Fixed64::ONE,mhp:Fixed64::ONE,msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO};
        let summon=world.create_entity().with(life.clone()).with(UnitMana::of_template(Fixed64::from_i32(100),Fixed64::ZERO).unwrap()).build();
        let plain=world.create_entity().with(life).build();
        let cache=ParallelAdapterCache::new(&world,1);
        let mut adapter=ParallelWorldAdapter::new(&cache,summon);
        let (s,p)=(ParallelWorldAdapter::entity_to_handle(summon),ParallelWorldAdapter::entity_to_handle(plain));
        assert!(adapter.spend_mana(s,Fixed64::from_i32(70),"a28_flame".into()));
        assert_eq!(adapter.current_mana(s),Fixed64::from_i32(30),"the hook sees its own spend");
        assert!(!adapter.spend_mana(s,Fixed64::from_i32(40),"a28_flame".into()),"not enough left");
        adapter.restore_mana(s,Fixed64::from_i32(500));
        assert_eq!(adapter.current_mana(s),Fixed64::from_i32(100),"capped at the maximum");
        assert!(!adapter.spend_mana(p,Fixed64::ONE,"x".into()),"no mana, no payment");
        let deltas:Vec<_>=adapter.finish().into_iter().filter_map(|outcome|match outcome {
            Outcome::ScriptUnitManaDelta {entity,amount} if entity==summon=>Some(amount),_=>None}).collect();
        assert_eq!(deltas,vec![Fixed64::from_i32(-70),Fixed64::from_i32(70)]);
    }

    /// A point channel with range 0 has no range of its own (the cast's targeting bounds it):
    /// staging admits any distance, as the start (`ability_channel::can_start`) does.
    #[test]
    fn a_point_channel_of_range_zero_stages_at_any_distance() {
        use crate::runtime::native::ability_channel::Spec;
        let mut world=world_for_adapter_tests();
        let caster=world.create_entity().with(Pos(Vec2::ZERO)).with(Hero::new("h".into(),"h".into(),"h".into()))
            .with(PlayerOwner::new(1)).with(CProperty {hp:Fixed64::ONE,mhp:Fixed64::ONE,msd:Fixed64::ZERO,
                def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO}).build();
        let far=Target::Point(omb_script_abi::types::Vec2::new(Fixed64::from_i32(5000),Fixed64::ZERO));
        let spec=|range:i32|Spec {anchor:omoba_content_model::ChannelAnchor::Point,interval:Fixed64::ONE,pulses:3,
            radius:Some(Fixed64::from_i32(200)),range:Fixed64::from_i32(range)};
        let cache=ParallelAdapterCache::new(&world,1);
        let mut adapter=ParallelWorldAdapter::new(&cache,caster);
        assert!(adapter.stage_ability_channel(caster,"c05_flash_thunder",1,&far,spec(0)),"range 0 is unlimited");
        let mut adapter=ParallelWorldAdapter::new(&cache,caster);
        assert!(!adapter.stage_ability_channel(caster,"c05_flash_thunder",1,&far,spec(600)));
        assert_eq!(adapter.cast_rejection(),Some(crate::runtime::native::command_outcome::OUT_OF_RANGE));
    }

    #[test]
    fn summon_host_destination_blocks_script_chase_until_removed_without_blocking_other_units() {
        let mut world=world_for_adapter_tests();world.register::<MoveTarget>();
        let source=world.create_entity().with(Pos(Vec2::ZERO))
            .with(Unit::new("arbitrary_summon".into(),"arbitrary".into(),UnitType::Summon)).build();
        let destination=Vec2::new(Fixed64::ZERO,Fixed64::from_i32(100));
        world.write_storage::<MoveTarget>().insert(source,MoveTarget(destination)).unwrap();
        let aim=Vec2::new(Fixed64::from_i32(100),Fixed64::ZERO);
        let advance=|world:&World| {
            let cache=ParallelAdapterCache::new(world,1);let mut adapter=ParallelWorldAdapter::new(&cache,source);
            adapter.advance_with_collision(ParallelWorldAdapter::entity_to_handle(source),aim,Fixed64::from_i32(10))
        };
        assert_eq!(advance(&world),Vec2::ZERO);
        world.write_storage::<MoveTarget>().remove(source);
        assert_eq!(advance(&world),Vec2::new(Fixed64::from_i32(10),Fixed64::ZERO));
        world.write_resource::<BuffStore>().add(source,"root",Fixed64::ONE,json!({}));
        assert_eq!(advance(&world),Vec2::ZERO);world.write_resource::<BuffStore>().remove(source,"root");
        world.write_storage::<MoveTarget>().insert(source,MoveTarget(destination)).unwrap();
        world.write_storage::<Unit>().get_mut(source).unwrap().unit_type=UnitType::Hero;
        assert_eq!(advance(&world),Vec2::new(Fixed64::from_i32(10),Fixed64::ZERO));
    }

    #[test]
    fn summon_handles_are_reserved_only_serially_and_cancelled_on_failure_or_drop() {
        let mut world=world_for_adapter_tests();
        let owner=world.create_entity().with(Faction::new(FactionType::Player,7))
            .with(PlayerOwner::new(42)).with(CProperty {hp:Fixed64::ONE,mhp:Fixed64::ONE,
                msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO}).build();
        let cache=ParallelAdapterCache::new(&world,1);
        let mut probe=ParallelWorldAdapter::new(&cache,owner);probe.allocation_allowed=false;
        assert_eq!(probe.spawn_summoned_unit(Vec2::ZERO,"saika_gunner".into(),
            ParallelWorldAdapter::entity_to_handle(owner),Fixed64::ONE),EntityHandle::INVALID);
        assert!(probe.allocation_requested);assert!(probe.finish().is_empty());
        let mut adapter=ParallelWorldAdapter::new(&cache,owner);
        let handle=adapter.spawn_summoned_unit(Vec2::ZERO,"saika_gunner".into(),
            ParallelWorldAdapter::entity_to_handle(owner),Fixed64::ONE);
        assert_ne!(handle,EntityHandle::INVALID);
        let entity=ParallelWorldAdapter::handle_to_entity(handle).unwrap();
        assert!(cache.entities.is_alive(entity));
        adapter.discard_cast();assert!(adapter.outcomes.is_empty());
        let cancelled=entity;
        let handle=adapter.spawn_summoned_unit(Vec2::ZERO,"saika_gunner".into(),
            ParallelWorldAdapter::entity_to_handle(owner),Fixed64::ZERO);
        let entity=ParallelWorldAdapter::handle_to_entity(handle).unwrap();drop(adapter);
        drop(cache);world.maintain();
        assert!(!world.entities().is_alive(entity));assert!(!world.entities().is_alive(cancelled));
    }

    #[test]
    fn summon_rejects_unknown_template_stale_owner_and_negative_lifetime() {
        let mut world=world_for_adapter_tests();
        let owner=world.create_entity().with(Faction::new(FactionType::Player,1))
            .with(CProperty {hp:Fixed64::ONE,mhp:Fixed64::ONE,msd:Fixed64::ZERO,
                def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO}).build();
        let cache=ParallelAdapterCache::new(&world,1);let mut adapter=ParallelWorldAdapter::new(&cache,owner);
        let handle=ParallelWorldAdapter::entity_to_handle(owner);
        for (id,who,duration) in [("unknown",handle,Fixed64::ONE),("saika_gunner",handle,-Fixed64::ONE),
            ("saika_gunner",EntityHandle::INVALID,Fixed64::ONE)] {
            assert_eq!(adapter.spawn_summoned_unit(Vec2::ZERO,id.into(),who,duration),EntityHandle::INVALID);
        }
        assert!(adapter.finish().is_empty());
    }

    fn summon_combat_fixture()->(World,Entity,Entity) {
        use crate::runtime::{StateInitializer,setup_single_lane_match,SingleLaneConfig,MobaMatch,MobaMatchPhase,VisionSource};
        let pool=StateInitializer::create_thread_pool();
        let mut world=StateInitializer::setup_campaign_ecs_world(&pool);
        setup_single_lane_match(&mut world,SingleLaneConfig {warmup:Fixed64::ZERO,..SingleLaneConfig::default()}).unwrap();
        world.write_resource::<MobaMatch>().phase=MobaMatchPhase::Playing;
        world.write_storage::<VisionSource>().clear();
        let mut spawn=|team,position,kind|world.create_entity().with(Pos(position))
            .with(Faction::new(if team==1 {FactionType::Player}else{FactionType::Enemy},team))
            .with(CProperty {hp:Fixed64::from_i32(100),mhp:Fixed64::from_i32(100),msd:Fixed64::from_i32(100),
                def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO})
            .with(Unit::new("query_fixture".into(),"query".into(),kind)).build();
        let source=spawn(1,Vec2::ZERO,UnitType::Summon);
        let target=spawn(2,Vec2::new(Fixed64::from_i32(20),Fixed64::ZERO),UnitType::Creep);
        world.write_storage::<VisionSource>().insert(source,VisionSource {team:1,radius:Fixed64::from_i32(100),detection_level:0}).unwrap();
        (world,source,target)
    }

    fn summon_query(world:&World,source:Entity)->Vec<EntityHandle> {
        let cache=ParallelAdapterCache::new(world,1);let adapter=ParallelWorldAdapter::new(&cache,source);
        let handle=ParallelWorldAdapter::entity_to_handle(source);
        let all=adapter.query_enemies_in_range(Vec2::ZERO,Fixed64::from_i32(100),handle).into_vec();
        assert_eq!(adapter.query_nearest_enemy(Vec2::ZERO,Fixed64::from_i32(100),handle).into_option(),all.first().copied());
        all
    }

    #[test]
    fn summon_owner_focus_preserves_default_visibility_range_owner_life_and_generation() {
        use crate::runtime::{VisionSource,visibility::run_committed_visibility_wave_b};
        let (mut world,source,near)=summon_combat_fixture();
        let far=world.create_entity().with(Pos(Vec2::new(Fixed64::from_i32(80),Fixed64::ZERO)))
            .with(Faction::new(FactionType::Enemy,2)).with(Unit::new("focus_target".into(),"focus".into(),UnitType::Creep))
            .with(CProperty {hp:Fixed64::from_i32(100),mhp:Fixed64::from_i32(100),msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO}).build();
        let make_owner=|w:&mut World|w.create_entity().with(Pos(Vec2::ZERO))
            .with(Hero::new("owner".into(),"owner".into(),"owner".into())).with(PlayerOwner::new(7))
            .with(Faction::new(FactionType::Player,1))
            .with(CProperty {hp:Fixed64::ONE,mhp:Fixed64::ONE,msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO})
            .with(HeroCommandQueue {active:Some(HeroCommand::AttackTarget {target:far,chase_origin:None}),queued:Vec::new()}).build();
        let owner=make_owner(&mut world);
        world.write_storage::<SummonedUnit>().insert(source,SummonedUnit::new_fixed(owner,Some(Fixed64::from_i32(30)))).unwrap();
        world.write_storage::<PlayerOwner>().insert(source,PlayerOwner::new(7)).unwrap();
        let select=|w:&World| {let cache=ParallelAdapterCache::new(w,1);let adapter=ParallelWorldAdapter::new(&cache,source);
            adapter.query_nearest_enemy(Vec2::ZERO,Fixed64::from_i32(100),ParallelWorldAdapter::entity_to_handle(source)).into_option()};
        let handle=ParallelWorldAdapter::entity_to_handle;
        run_committed_visibility_wave_b(&mut world,1,0);
        assert_eq!(select(&world),Some(handle(near)),"unknown/default policy remains nearest");
        world.write_storage::<Unit>().get_mut(source).unwrap().id="saika_gunner".into();
        assert_eq!(select(&world),Some(handle(far)),"authored owner-focus policy assists the active command");
        world.write_storage::<VisionSource>().get_mut(source).unwrap().radius=Fixed64::from_i32(30);
        run_committed_visibility_wave_b(&mut world,2,0);
        assert_eq!(select(&world),Some(handle(near)),"last-known focused target is not current permission");
        world.write_storage::<VisionSource>().get_mut(source).unwrap().radius=Fixed64::from_i32(100);
        run_committed_visibility_wave_b(&mut world,3,0);assert_eq!(select(&world),Some(handle(far)));
        world.write_storage::<Pos>().get_mut(far).unwrap().0.x=Fixed64::from_i32(200);
        assert_eq!(select(&world),Some(handle(near)),"focus cannot extend the query range");
        world.write_storage::<Pos>().get_mut(far).unwrap().0.x=Fixed64::from_i32(80);
        world.write_storage::<CProperty>().get_mut(far).unwrap().hp=Fixed64::ZERO;
        assert_eq!(select(&world),Some(handle(near)));world.write_storage::<CProperty>().get_mut(far).unwrap().hp=Fixed64::from_i32(100);
        world.write_storage::<HeroCommandQueue>().get_mut(owner).unwrap().active=Some(HeroCommand::HoldPosition);
        assert_eq!(select(&world),Some(handle(near)));
        world.write_storage::<HeroCommandQueue>().get_mut(owner).unwrap().active=Some(HeroCommand::AttackTarget {target:far,chase_origin:None});
        world.write_storage::<PlayerOwner>().get_mut(owner).unwrap().player_id=8;
        assert_eq!(select(&world),Some(handle(near)));world.write_storage::<PlayerOwner>().get_mut(owner).unwrap().player_id=7;
        world.write_storage::<Faction>().get_mut(owner).unwrap().team_id=2;
        assert_eq!(select(&world),Some(handle(owner)),"foreign faction disables focus; that owner is now a legitimate nearest enemy");world.write_storage::<Faction>().get_mut(owner).unwrap().team_id=1;
        world.write_storage::<CProperty>().get_mut(owner).unwrap().hp=Fixed64::ZERO;
        assert_eq!(select(&world),Some(handle(near)));world.write_storage::<CProperty>().get_mut(owner).unwrap().hp=Fixed64::ONE;
        world.delete_entity(owner).unwrap();world.maintain();let fresh=make_owner(&mut world);
        assert_eq!(owner.id(),fresh.id());assert_ne!(owner,fresh);
        assert_eq!(select(&world),Some(handle(near)),"replacement life does not inherit old summon control");
    }

    #[test]
    fn summon_combat_uses_current_brush_disclosure_not_last_known_or_uncommitted_sight() {
        use crate::runtime::{VisionSource,visibility::run_committed_visibility_wave_b};
        use crate::runtime::brush_vision::{BrushVisionRegion,BrushVisionRegions};
        let (mut world,source,target)=summon_combat_fixture();
        assert!(summon_query(&world,source).is_empty(),"authority without committed view fails closed");
        world.insert(BrushVisionRegions::from(vec![BrushVisionRegion {
            min:Vec2::new(Fixed64::from_i32(10),Fixed64::from_i32(-5)),
            max:Vec2::new(Fixed64::from_i32(30),Fixed64::from_i32(5))}]));
        run_committed_visibility_wave_b(&mut world,1,0);
        assert!(summon_query(&world,source).is_empty(),"nearby concealed enemy stays hidden");
        let observer=world.create_entity().with(Pos(Vec2::new(Fixed64::from_i32(20),Fixed64::ZERO)))
            .with(VisionSource {team:1,radius:Fixed64::from_i32(100),detection_level:0}).build();
        run_committed_visibility_wave_b(&mut world,2,0);
        assert_eq!(summon_query(&world,source),vec![ParallelWorldAdapter::entity_to_handle(target)]);
        world.write_storage::<VisionSource>().remove(observer);
        run_committed_visibility_wave_b(&mut world,3,0);
        assert!(summon_query(&world,source).is_empty(),"last known body must not remain targetable");
        world.insert(crate::runtime::filtered_specs::DisclosedMovementPriority::default());
        assert_eq!(summon_query(&world,source),vec![ParallelWorldAdapter::entity_to_handle(target)],
            "admitted filtered worlds do not require an authority visibility stream");
    }

    #[test]
    fn summon_combat_respects_automatic_ward_gate_and_buffed_attack_stats() {
        let mut world=world_for_adapter_tests();
        let source=world.create_entity().with(Pos(Vec2::ZERO)).with(Unit::new("s".into(),"s".into(),UnitType::Summon))
            .with(Faction::new(FactionType::Player,1)).with(CProperty {hp:Fixed64::ONE,mhp:Fixed64::ONE,
                msd:Fixed64::ONE,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO})
            .with(TAttack::new(Fixed64::from_i32(35),Fixed64::ONE,Fixed64::from_i32(100),Fixed64::ONE)).build();
        let target=world.create_entity().with(Pos(Vec2::new(Fixed64::ONE,Fixed64::ZERO)))
            .with(Faction::new(FactionType::Enemy,2)).with(CProperty {hp:Fixed64::ONE,mhp:Fixed64::ONE,
                msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO}).build();
        assert_eq!(summon_query(&world,source).len(),1);
        let mut gate=crate::runtime::filtered_specs::DisclosedAttackabilityGate::default();
        gate.ward_automatic_disabled.insert(target);world.insert(gate);
        assert!(summon_query(&world,source).is_empty());
        world.insert(crate::runtime::filtered_specs::DisclosedAttackabilityGate::default());
        world.write_resource::<BuffStore>().add(source,"stun",Fixed64::from_i32(10),json!({}));
        assert!(summon_query(&world,source).is_empty());
        world.write_resource::<BuffStore>().remove(source,"stun");
        world.write_resource::<BuffStore>().add(source,"combat_bonus",Fixed64::from_i32(10),
            json!({"preattack_bonus_damage":10240,"attack_range_bonus":102400}));
        let cache=ParallelAdapterCache::new(&world,1);let adapter=ParallelWorldAdapter::new(&cache,source);
        let handle=ParallelWorldAdapter::entity_to_handle(source);
        assert_eq!(adapter.get_tower_atk(handle),Fixed64::from_i32(45));
        assert_eq!(adapter.get_tower_range(handle),Fixed64::from_i32(200));
    }

    #[test]
    fn summon_reservations_cross_caches_cancel_exactly_and_do_not_disclose_enemy_placements() {
        let mut world=world_for_adapter_tests();
        world.insert(super::super::super::summon_navigation::PlacementReservations::default());
        let mut owner=|team|world.create_entity().with(Faction::new(FactionType::Player,team))
            .with(CProperty {hp:Fixed64::ONE,mhp:Fixed64::ONE,msd:Fixed64::ZERO,
                def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO}).build();
        let friendly=owner(1);let enemy=owner(2);
        fn spawn<'a>(cache:&'a ParallelAdapterCache<'a>,owner:Entity)->(EntityHandle,Vec2,ParallelWorldAdapter<'a>) {
            let mut adapter=ParallelWorldAdapter::new(cache,owner);
            let handle=adapter.spawn_summoned_unit(Vec2::ZERO,"saika_gunner".into(),
                ParallelWorldAdapter::entity_to_handle(owner),Fixed64::ONE);
            assert_ne!(handle,EntityHandle::INVALID);
            let position=adapter.get_pos(handle).into_option().unwrap();
            (handle,position,adapter)
        }
        let cache=ParallelAdapterCache::new(&world,1);
        let (first,position,adapter)=spawn(&cache,friendly);assert_eq!(adapter.finish().len(),1);drop(cache);
        let cache=ParallelAdapterCache::new(&world,1);
        let (_,second,mut adapter)=spawn(&cache,friendly);
        assert!((second-position).length()>=Fixed64::from_i32(40));
        adapter.discard_cast();drop(adapter);
        let (_,again,adapter)=spawn(&cache,friendly);assert_eq!(again,second);drop(adapter);
        let (_,enemy_position,adapter)=spawn(&cache,enemy);assert_eq!(enemy_position,position);
        drop(adapter);
        assert_eq!(cache.summon_placements.0.lock().unwrap().len(),1);
        let old=ParallelWorldAdapter::handle_to_entity(first).unwrap();
        cache.entities.delete(old).unwrap();drop(cache);world.maintain();
        let cache=ParallelAdapterCache::new(&world,1);
        assert!(cache.summon_placements.0.lock().unwrap().is_empty());
    }

    #[test]
    fn summon_reservation_budget_rejects_without_consuming_a_handle_or_outcome() {
        let mut world=world_for_adapter_tests();
        let owner=world.create_entity().with(Faction::new(FactionType::Player,1))
            .with(CProperty {hp:Fixed64::ONE,mhp:Fixed64::ONE,msd:Fixed64::ZERO,
                def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO}).build();
        let cache=ParallelAdapterCache::new(&world,1);
        let mut ledger=cache.summon_placements.0.lock().unwrap();
        for _ in 0..4096 {ledger.insert(cache.entities.create(),(2,Vec2::ZERO,Fixed64::ONE));}
        drop(ledger);
        let mut adapter=ParallelWorldAdapter::new(&cache,owner);
        assert_eq!(adapter.spawn_summoned_unit(Vec2::ZERO,"saika_gunner".into(),
            ParallelWorldAdapter::entity_to_handle(owner),Fixed64::ONE),EntityHandle::INVALID);
        assert!(adapter.finish().is_empty());assert_eq!(cache.summon_placements.0.lock().unwrap().len(),4096);
    }

    fn spawn_and_face(e:EntityHandle,world:&mut GameWorldDyn<'_>) {
        let child=world.spawn_summoned_unit(Vec2::ZERO,"saika_gunner".into(),e,Fixed64::ONE);
        if child!=EntityHandle::INVALID {world.set_facing(child,Angle::from_ticks(123));}
    }
    /// An event hook runs serially and gets its summon's handle at once.
    struct SpawnOnEvent;
    impl UnitScript for SpawnOnEvent {
        fn unit_id(&self)->RStr<'_> {"spawn_hook_test".into()}
        fn on_spawn(&self,e:EntityHandle,world:&mut GameWorldDyn<'_>) {spawn_and_face(e,world);}
    }
    /// A tick hook runs in parallel: a summon that wants its handle at once is refused.
    struct SpawnOnTick;
    impl UnitScript for SpawnOnTick {
        fn unit_id(&self)->RStr<'_> {"spawn_hook_test".into()}
        fn on_tick(&self,e:EntityHandle,_dt:Fixed64,world:&mut GameWorldDyn<'_>) {
            world.set_facing(e,Angle::from_ticks(123));spawn_and_face(e,world);
        }
    }
    /// ... it pays first (ability_kit::tick_mana) and summons on the next tick.
    struct PaidSpawnOnTick;
    impl UnitScript for PaidSpawnOnTick {
        fn unit_id(&self)->RStr<'_> {"spawn_hook_test".into()}
        fn on_tick(&self,e:EntityHandle,_dt:Fixed64,world:&mut GameWorldDyn<'_>) {
            use abi_stable::std_types::RSlice;
            use omb_script_abi::ext::{ExtArg as A,ExtValue as V};
            match world.ext(30,RSlice::from_slice(&[A::Str("slot".into())])).into_result().unwrap() {
                V::None=>{world.ext(29,RSlice::from_slice(&[A::Unit(e),A::Num(Fixed64::ONE),A::Str("summon".into()),
                    A::Str("slot".into()),A::Str("".into())])).into_result().unwrap();}
                V::Bool(true)=>{world.ext(32,RSlice::from_slice(&[A::Unit(e),A::Str("saika_gunner".into()),A::Point(Vec2::ZERO),
                    A::Num(Fixed64::ONE),A::Str("slot".into())])).into_result().unwrap();}
                _=>panic!("unexpected reply"),
            }
        }
    }

    fn summon_hook_world(script:UnitScript_TO<'static,abi_stable::std_types::RBox<()>>)->(World,ScriptRegistry,Vec<Entity>) {
        use crate::runtime::StateInitializer;
        use crate::runtime::scripting::{ScriptEventQueue,ScriptVisualEventQueue};
        let pool=StateInitializer::create_thread_pool();
        let mut world=StateInitializer::setup_campaign_ecs_world(&pool);
        world.insert(ScriptEventQueue::default());world.insert(ScriptVisualEventQueue::default());
        world.insert(TickProfile::default());
        let owners=(0..8).map(|_| {
            let mut hero=Hero::new("payer".into(),"payer".into(),String::new());
            hero.mana_pool=Some(crate::runtime::ability_runtime::ManaPool::new(Fixed64::from_i32(5),Fixed64::from_i32(5)).unwrap());
            world.create_entity().with(hero)
                .with(Faction::new(FactionType::Player,1)).with(CProperty {hp:Fixed64::ONE,mhp:Fixed64::ONE,
                    msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO})
                .with(ScriptUnitTag {unit_id:"spawn_hook_test".into()}).build()
        }).collect();
        let mut registry=ScriptRegistry::new();
        registry.insert_unit_for_test("spawn_hook_test",script);
        (world,registry,owners)
    }

    /// The tick's summons follow the owners' order, stand apart and become the reserved entities.
    fn assert_canonical_summons(world:&mut World,owners:&[Entity],faced:bool) {
        let outcomes=world.read_resource::<Vec<Outcome>>();
        let spawned:Vec<_>=outcomes.iter().filter_map(|o|if let Outcome::SpawnSummoned {entity,owner,pos,..}=o {
            Some((*entity,*owner,*pos))}else{None}).collect();
        assert_eq!(spawned.len(),owners.len());
        for (index,(entity,owner,position)) in spawned.iter().enumerate() {
            assert_eq!(*owner,owners[index]);
            if index>0 {assert!(spawned[index-1].0.id()<entity.id());}
            for (_,_,other) in &spawned[..index] {assert!((*position-*other).length()>=Fixed64::from_i32(40));}
            assert_eq!(faced,outcomes.iter().any(|o|matches!(o,Outcome::ScriptSetFacing {entity:e,facing}
                if e==entity && facing.ticks()==123)));
        }
        drop(outcomes);
        crate::runtime::process_outcomes(world,&mut crate::runtime::RuntimeEventVecSink::default()).unwrap();
        for (entity,_,position) in spawned {assert_eq!(world.read_storage::<Pos>().get(entity).unwrap().0,position);}
        assert!(world.read_resource::<super::super::super::summon_navigation::PlacementReservations>().0.lock().unwrap().is_empty());
    }

    #[test]
    fn parallel_summon_hooks_allocate_in_canonical_order_and_keep_returned_handle_commands() {
        use crate::runtime::scripting::{run_script_dispatch,ScriptEvent,ScriptEventQueue};
        let dt=Fixed64::from_raw(17);
        // Event hooks: the handle is there at once and takes further commands.
        let (mut world,registry,owners)=summon_hook_world(UnitScript_TO::from_value(SpawnOnEvent,TD_Opaque));
        for e in &owners {world.write_resource::<ScriptEventQueue>().push(ScriptEvent::Spawn {e:*e});}
        run_script_dispatch(&mut world,&registry,1,dt);
        assert_canonical_summons(&mut world,&owners,true);

        // Tick hooks: paid on one tick, all eight allocated together on the next.
        let (mut world,registry,owners)=summon_hook_world(UnitScript_TO::from_value(PaidSpawnOnTick,TD_Opaque));
        run_script_dispatch(&mut world,&registry,1,dt);
        assert!(!world.read_resource::<Vec<Outcome>>().iter().any(|o|matches!(o,Outcome::SpawnSummoned {..})));
        crate::runtime::process_outcomes(&mut world,&mut crate::runtime::RuntimeEventVecSink::default()).unwrap();
        for e in &owners {
            assert_eq!(world.read_storage::<Hero>().get(*e).unwrap().mana_pool.as_ref().unwrap().current(),Fixed64::from_i32(4));
        }
        world.write_resource::<Tick>().0+=1;
        run_script_dispatch(&mut world,&registry,2,dt);
        assert_canonical_summons(&mut world,&owners,false);
    }

    #[test]
    fn a_tick_hook_that_summons_at_once_is_dropped_whole() {
        use crate::runtime::scripting::run_script_dispatch;
        let (mut world,registry,_)=summon_hook_world(UnitScript_TO::from_value(SpawnOnTick,TD_Opaque));
        let entities=(&world.entities()).join().count();
        run_script_dispatch(&mut world,&registry,1,Fixed64::from_raw(17));
        assert!(!world.read_resource::<Vec<Outcome>>().iter().any(|o|matches!(o,
            Outcome::SpawnSummoned {..}|Outcome::ScriptSetFacing {..})));
        assert!(world.read_resource::<super::super::super::summon_navigation::PlacementReservations>().0.lock().unwrap().is_empty());
        assert_eq!((&world.entities()).join().count(),entities);
    }

    #[derive(Clone)]
    struct ExactTowerAbilityScript {
        activations: Arc<AtomicUsize>,
        pulses: Arc<AtomicUsize>,
    }

    impl UnitScript for ExactTowerAbilityScript {
        fn unit_id(&self) -> RStr<'_> {
            "tower_exact".into()
        }

        fn on_tower_ability_activate(
            &self,
            _tower: EntityHandle,
            _ability_id: RStr<'_>,
            _w: &mut GameWorldDyn<'_>,
        ) {
            self.activations.fetch_add(1, Ordering::SeqCst);
        }

        fn on_tower_ability_pulse(
            &self,
            _tower: EntityHandle,
            _ability_id: RStr<'_>,
            _pulse_index: u16,
            _w: &mut GameWorldDyn<'_>,
        ) -> bool {
            self.pulses.fetch_add(1, Ordering::SeqCst);
            true
        }
    }

    #[derive(Clone)]
    struct AccessTowerAbilityScript {
        remaining_raw: Arc<AtomicUsize>,
        serial: Arc<AtomicUsize>,
        friendly_count: Arc<AtomicUsize>,
    }

    impl UnitScript for AccessTowerAbilityScript {
        fn unit_id(&self) -> RStr<'_> {
            "tower_access".into()
        }

        fn on_tower_ability_activate_with_access(
            &self,
            tower: EntityHandle,
            ability_id: RStr<'_>,
            access: &TowerActiveAbilityAccessDyn<'_>,
            _w: &mut GameWorldDyn<'_>,
        ) {
            self.remaining_raw.store(
                access
                    .get_tower_ability_active_remaining(tower, ability_id)
                    .raw() as usize,
                Ordering::SeqCst,
            );
            self.serial.store(
                access.get_tower_ability_activation_serial(tower, ability_id) as usize,
                Ordering::SeqCst,
            );
            self.friendly_count.store(
                access
                    .query_friendly_towers_in_range(Vec2::ZERO, Fixed64::from_i32(100), tower)
                    .len(),
                Ordering::SeqCst,
            );
            access.reset_attack_backswing(tower);
        }
    }

    struct DefaultTowerAbilityScript;

    impl UnitScript for DefaultTowerAbilityScript {
        fn unit_id(&self) -> RStr<'_> {
            "tower_default".into()
        }
    }

    #[test]
    fn tower_ability_dispatch_exact_hooks_run_once_and_acknowledge_pulse() {
        let mut world = world_for_adapter_tests();
        world.insert(PendingTowerAbilityActivationQueue::default());
        world.insert(PendingTowerAbilityPulseQueue::default());
        let mut tower_data = Tower::new();
        let mut state = TowerActiveAbilityState::ready("test_active");
        state
            .activate(Fixed64::from_i32(10), Fixed64::from_i32(3), Fixed64::ONE, 1)
            .unwrap();
        assert!(state.advance(Fixed64::ONE).pulse_due);
        tower_data.active_ability = Some(state);
        let tower = world
            .create_entity()
            .with(tower_data)
            .with(ScriptUnitTag {
                unit_id: "tower_exact".to_string(),
            })
            .build();
        world
            .write_resource::<PendingTowerAbilityActivationQueue>()
            .requests
            .push(PendingTowerAbilityActivation {
                entity: tower,
                ability_id: "test_active".to_string(),
                activation_serial: 1,
            });
        world
            .write_resource::<PendingTowerAbilityPulseQueue>()
            .requests
            .push(PendingTowerAbilityPulse {
                entity: tower,
                ability_id: "test_active".to_string(),
                activation_serial: 1,
                pulse_index: 0,
            });

        let activations = Arc::new(AtomicUsize::new(0));
        let pulses = Arc::new(AtomicUsize::new(0));
        let mut registry = ScriptRegistry::new();
        registry.insert_unit_for_test(
            "tower_exact",
            UnitScript_TO::from_value(
                ExactTowerAbilityScript {
                    activations: Arc::clone(&activations),
                    pulses: Arc::clone(&pulses),
                },
                TD_Opaque,
            ),
        );

        dispatch_tower_ability_callbacks(&mut world, &registry, 7);
        dispatch_tower_ability_callbacks(&mut world, &registry, 7);

        assert_eq!(activations.load(Ordering::SeqCst), 1);
        assert_eq!(pulses.load(Ordering::SeqCst), 1);
        let towers = world.read_storage::<Tower>();
        let state = towers.get(tower).unwrap().active_ability.as_ref().unwrap();
        assert_eq!(state.pulses_remaining, 0);
        assert!(!state.opportunity_outstanding);
    }

    #[test]
    fn tower_ability_dispatch_extension_reads_state_and_resets_backswing() {
        let mut world = world_for_adapter_tests();
        world.insert(PendingTowerAbilityActivationQueue::default());
        world.insert(PendingTowerAbilityPulseQueue::default());
        let mut tower_data = Tower::new();
        let mut state = TowerActiveAbilityState::ready("test_active");
        state
            .activate(
                Fixed64::from_i32(10),
                Fixed64::from_i32(3),
                Fixed64::ZERO,
                0,
            )
            .unwrap();
        tower_data.active_ability = Some(state);
        let tower = world
            .create_entity()
            .with(Pos(Vec2::ZERO))
            .with(Faction::new(FactionType::Player, 1))
            .with(PlayerOwner::new(7))
            .with(TAttack::new(
                Fixed64::ONE,
                Fixed64::from_i32(2),
                Fixed64::from_i32(100),
                Fixed64::ONE,
            ))
            .with(tower_data)
            .with(ScriptUnitTag {
                unit_id: "tower_access".to_string(),
            })
            .build();
        let _friendly = world
            .create_entity()
            .with(Pos(Vec2::new(Fixed64::from_i32(20), Fixed64::ZERO)))
            .with(Faction::new(FactionType::Player, 1))
            .with(PlayerOwner::new(7))
            .with(Tower::new())
            .build();
        let _other_owner = world
            .create_entity()
            .with(Pos(Vec2::new(Fixed64::from_i32(10), Fixed64::ZERO)))
            .with(Faction::new(FactionType::Player, 1))
            .with(PlayerOwner::new(8))
            .with(Tower::new())
            .build();
        world
            .write_resource::<PendingTowerAbilityActivationQueue>()
            .requests
            .push(PendingTowerAbilityActivation {
                entity: tower,
                ability_id: "test_active".to_string(),
                activation_serial: 1,
            });

        let remaining_raw = Arc::new(AtomicUsize::new(0));
        let serial = Arc::new(AtomicUsize::new(0));
        let friendly_count = Arc::new(AtomicUsize::new(0));
        let mut registry = ScriptRegistry::new();
        registry.insert_unit_for_test(
            "tower_access",
            UnitScript_TO::from_value(
                AccessTowerAbilityScript {
                    remaining_raw: Arc::clone(&remaining_raw),
                    serial: Arc::clone(&serial),
                    friendly_count: Arc::clone(&friendly_count),
                },
                TD_Opaque,
            ),
        );

        dispatch_tower_ability_callbacks(&mut world, &registry, 9);

        assert_eq!(
            remaining_raw.load(Ordering::SeqCst),
            Fixed64::from_i32(3).raw() as usize
        );
        assert_eq!(serial.load(Ordering::SeqCst), 1);
        assert_eq!(friendly_count.load(Ordering::SeqCst), 1);
        assert_eq!(
            world
                .read_storage::<TAttack>()
                .get(tower)
                .unwrap()
                .asd_count,
            Fixed64::from_i32(2)
        );
    }

    #[test]
    fn tower_ability_dispatch_default_hooks_are_safe_and_consume_pulse() {
        let mut world = world_for_adapter_tests();
        world.insert(PendingTowerAbilityActivationQueue::default());
        world.insert(PendingTowerAbilityPulseQueue::default());
        let mut tower_data = Tower::new();
        let mut state = TowerActiveAbilityState::ready("test_default");
        state
            .activate(Fixed64::ONE, Fixed64::ONE, Fixed64::ONE, 1)
            .unwrap();
        assert!(state.advance(Fixed64::ONE).pulse_due);
        tower_data.active_ability = Some(state);
        let tower = world
            .create_entity()
            .with(tower_data)
            .with(ScriptUnitTag {
                unit_id: "tower_default".to_string(),
            })
            .build();
        world
            .write_resource::<PendingTowerAbilityActivationQueue>()
            .requests
            .push(PendingTowerAbilityActivation {
                entity: tower,
                ability_id: "test_default".to_string(),
                activation_serial: 1,
            });
        world
            .write_resource::<PendingTowerAbilityPulseQueue>()
            .requests
            .push(PendingTowerAbilityPulse {
                entity: tower,
                ability_id: "test_default".to_string(),
                activation_serial: 1,
                pulse_index: 0,
            });
        let mut registry = ScriptRegistry::new();
        registry.insert_unit_for_test(
            "tower_default",
            UnitScript_TO::from_value(DefaultTowerAbilityScript, TD_Opaque),
        );

        dispatch_tower_ability_callbacks(&mut world, &registry, 11);

        let towers = world.read_storage::<Tower>();
        let state = towers.get(tower).unwrap().active_ability.as_ref().unwrap();
        assert_eq!(state.pulses_remaining, 0);
        assert!(!state.opportunity_outstanding);
    }

    #[test]
    fn tower_ability_dispatch_missing_script_cancels_matching_state_once() {
        let mut world = world_for_adapter_tests();
        world.insert(PendingTowerAbilityActivationQueue::default());
        world.insert(PendingTowerAbilityPulseQueue::default());
        let mut tower_data = Tower::new();
        let mut state = TowerActiveAbilityState::ready("test_missing");
        state
            .activate(Fixed64::from_i32(10), Fixed64::from_i32(3), Fixed64::ONE, 1)
            .unwrap();
        assert!(state.advance(Fixed64::ONE).pulse_due);
        tower_data.active_ability = Some(state);
        let tower = world
            .create_entity()
            .with(tower_data)
            .with(ScriptUnitTag {
                unit_id: "not_registered".to_string(),
            })
            .build();
        world
            .write_resource::<PendingTowerAbilityActivationQueue>()
            .requests
            .push(PendingTowerAbilityActivation {
                entity: tower,
                ability_id: "test_missing".to_string(),
                activation_serial: 1,
            });
        world
            .write_resource::<PendingTowerAbilityPulseQueue>()
            .requests
            .push(PendingTowerAbilityPulse {
                entity: tower,
                ability_id: "test_missing".to_string(),
                activation_serial: 1,
                pulse_index: 0,
            });

        let registry = ScriptRegistry::new();
        dispatch_tower_ability_callbacks(&mut world, &registry, 13);
        dispatch_tower_ability_callbacks(&mut world, &registry, 13);

        let towers = world.read_storage::<Tower>();
        let state = towers.get(tower).unwrap().active_ability.as_ref().unwrap();
        assert_eq!(state.active_remaining, Fixed64::ZERO);
        assert_eq!(state.pulses_remaining, 0);
        assert_eq!(state.pending_due, 0);
        assert!(!state.opportunity_outstanding);
        assert!(world
            .read_resource::<PendingTowerAbilityActivationQueue>()
            .requests
            .is_empty());
        assert!(world
            .read_resource::<PendingTowerAbilityPulseQueue>()
            .requests
            .is_empty());
    }

    #[test]
    fn tower_ability_dispatch_missing_tower_logs_once_and_drains_stale_records() {
        let mut world = world_for_adapter_tests();
        world.insert(PendingTowerAbilityActivationQueue::default());
        world.insert(PendingTowerAbilityPulseQueue::default());
        let missing_tower = world.create_entity().build();
        world
            .write_resource::<PendingTowerAbilityActivationQueue>()
            .requests
            .push(PendingTowerAbilityActivation {
                entity: missing_tower,
                ability_id: "test_deleted".to_string(),
                activation_serial: 5,
            });
        world
            .write_resource::<PendingTowerAbilityPulseQueue>()
            .requests
            .push(PendingTowerAbilityPulse {
                entity: missing_tower,
                ability_id: "test_deleted".to_string(),
                activation_serial: 5,
                pulse_index: 0,
            });

        let registry = ScriptRegistry::new();
        let first = dispatch_tower_ability_callbacks(&mut world, &registry, 17);
        let second = dispatch_tower_ability_callbacks(&mut world, &registry, 17);

        assert_eq!(first.missing_tower_diagnostics, 1);
        assert_eq!(second.missing_tower_diagnostics, 0);
        assert!(world
            .read_resource::<PendingTowerAbilityActivationQueue>()
            .requests
            .is_empty());
        assert!(world
            .read_resource::<PendingTowerAbilityPulseQueue>()
            .requests
            .is_empty());
    }

    fn add_targetable_creep(
        world: &mut World,
        pos: Vec2,
        remaining: i32,
        hp: i32,
        team_id: i32,
    ) -> Entity {
        world
            .create_entity()
            .with(Pos(pos))
            .with(Faction {
                faction_id: FactionType::Enemy,
                team_id,
            })
            .with(Creep {
                name: "test_creep".to_string(),
                label: None,
                path: "test_path".to_string(),
                pidx: 0,
                path_remaining_distance: Fixed64::from_i32(remaining),
                block_tower: None,
                status: CreepStatus::Walk,
                td_layer: None,
            })
            .with(CProperty {
                hp: Fixed64::from_i32(hp),
                mhp: Fixed64::from_i32(hp),
                msd: Fixed64::ZERO,
                def_physic: Fixed64::ZERO,
                def_magic: Fixed64::ZERO,
            })
            .build()
    }

    #[test]
    fn parallel_adapter_root_blocks_voluntary_advance_but_not_explicit_position() {
        let mut world=world_for_adapter_tests();
        let origin=Vec2::new(Fixed64::from_i32(1),Fixed64::from_i32(2));
        let target=Vec2::new(Fixed64::from_i32(20),Fixed64::from_i32(2));
        let entity=world.create_entity().with(Pos(origin)).build();
        world.write_resource::<BuffStore>().add(entity,"root",Fixed64::ONE,serde_json::json!({}));
        let handle=ParallelWorldAdapter::entity_to_handle(entity);
        let cache=ParallelAdapterCache::new(&world,123);
        let mut adapter=ParallelWorldAdapter::new(&cache,entity);
        assert_eq!(adapter.advance_with_collision(handle,target,Fixed64::from_i32(100)),origin);
        adapter.set_pos(handle,target);
        assert_eq!(adapter.get_pos(handle),RSome(target));
        assert_eq!(adapter.advance_with_collision(handle,origin,Fixed64::from_i32(100)),target,
            "blocked movement returns current overlay position, not stale cache");
        assert!(matches!(adapter.finish().as_slice(),[Outcome::ScriptSetPos {entity:actual,pos}]
            if *actual==entity && *pos==target));
    }

    #[test]
    fn a_unit_variable_written_in_this_event_reads_back_and_other_buffs_wait_for_settlement() {
        let mut world=world_for_adapter_tests();
        let (entity,other)=(world.create_entity().build(),world.create_entity().build());
        let cache=ParallelAdapterCache::new(&world,123);
        let mut adapter=ParallelWorldAdapter::new(&cache,entity);
        let (handle,other_handle)=(ParallelWorldAdapter::entity_to_handle(entity),ParallelWorldAdapter::entity_to_handle(other));
        let var=RStr::from_str("unit_var:x");
        let plain=RStr::from_str("plain");
        adapter.add_stat_buff(handle,var,Fixed64::ONE,RStr::from_str(r#"{"n":1}"#));
        adapter.add_stat_buff(handle,var,Fixed64::ONE,RStr::from_str(r#"{"n":2}"#));
        adapter.add_stat_buff(handle,plain,Fixed64::ONE,RStr::from_str(r#"{"n":3}"#));
        assert_eq!(adapter.get_buff_payload(handle,var).into_option().map(|s|s.to_string()),Some(r#"{"n":2}"#.to_string()),"the last write");
        assert!(adapter.get_buff_payload(other_handle,var).is_none(),"another unit's own");
        assert!(adapter.get_buff_payload(handle,plain).is_none(),"only unit variables read back");
        adapter.remove_buff(handle,var);
        assert!(adapter.get_buff_payload(handle,var).is_none(),"cleared");
    }

    /// FC-168：teleport_clear 之後同一事件讀施法者位置拿到落點（原作 FindClearSpaceForUnit 立即生效），
    /// 和結算算出的一樣；錨點超出範圍的封包結算會拒絕，位置也不變。
    #[test]
    fn a_blink_landing_moves_its_caster_for_the_rest_of_the_event() {
        use crate::runtime::native::blink_landing::{Spec,BUFF};
        let mut world=world_for_adapter_tests();
        let property=CProperty {hp:Fixed64::from_i32(100),mhp:Fixed64::from_i32(100),msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO};
        let caster=world.create_entity().with(Pos(Vec2::ZERO)).with(property).build();
        let cache=ParallelAdapterCache::new(&world,1);
        let mut adapter=ParallelWorldAdapter::new(&cache,caster);
        let handle=ParallelWorldAdapter::entity_to_handle(caster);
        let spec=|anchor:i32,preferred:i32,range:i32| Spec {source_id:caster.id(),source_generation:caster.gen().id() as u32,
            anchor:Vec2::new(Fixed64::from_i32(anchor),Fixed64::ZERO),preferred:Vec2::new(Fixed64::from_i32(preferred),Fixed64::ZERO),
            cast_range:Fixed64::from_i32(range)}.payload().to_string();
        adapter.add_stat_buff(handle,RStr::from_str(BUFF),Fixed64::ONE,RStr::from_str(&spec(900,800,500)));
        assert_eq!(adapter.get_pos(handle).into_option(),Some(Vec2::ZERO),"an anchor out of range: settlement refuses it");
        adapter.add_stat_buff(handle,RStr::from_str(BUFF),Fixed64::ONE,RStr::from_str(&spec(400,300,500)));
        assert_eq!(adapter.get_pos(handle).into_option(),Some(Vec2::new(Fixed64::from_i32(300),Fixed64::ZERO)),"landed");
    }

    #[test]
    fn parallel_adapter_buffers_mutations_and_reads_overlay() {
        let mut world = world_for_adapter_tests();
        let entity = world
            .create_entity()
            .with(Pos(Vec2::new(Fixed64::from_i32(1), Fixed64::from_i32(2))))
            .with(Facing(Angle::ZERO))
            .with(Tower::new())
            .with(TAttack::new(
                Fixed64::from_i32(10),
                Fixed64::from_i32(1),
                Fixed64::from_i32(100),
                Fixed64::from_i32(900),
            ))
            .build();
        let handle = ParallelWorldAdapter::entity_to_handle(entity);
        let cache = ParallelAdapterCache::new(&world, 123);
        let mut adapter = ParallelWorldAdapter::new(&cache, entity);

        let pos = Vec2::new(Fixed64::from_i32(5), Fixed64::from_i32(6));
        let facing = Angle::from_degrees_i32(90);
        adapter.set_pos(handle, pos);
        adapter.set_facing(handle, facing);
        adapter.set_asd_count(handle, Fixed64::from_raw(321));

        assert_eq!(adapter.get_pos(handle), RSome(pos));
        assert_eq!(adapter.get_facing(handle), facing);
        assert_eq!(adapter.get_asd_count(handle), Fixed64::from_raw(321));

        let outcomes = adapter.finish();
        assert!(
            matches!(outcomes[0], Outcome::ScriptSetPos { entity: e, pos: p } if e == entity && p == pos)
        );
        assert!(
            matches!(outcomes[1], Outcome::ScriptSetFacing { entity: e, facing: f } if e == entity && f == facing)
        );
        assert!(
            matches!(outcomes[2], Outcome::ScriptSetAsdCount { entity: e, asd_count } if e == entity && asd_count == Fixed64::from_raw(321))
        );
    }

    /// E437: outside a cast's mana ledger a hero's restore is a relative mana set the host settles.
    #[test]
    fn a_restore_outside_a_cast_is_a_relative_mana_set_on_a_hero() {
        use crate::runtime::ability_runtime::ManaPool;
        use crate::runtime::native::mana_burn::{apply_set, SET_BUFF};
        let mut world = world_for_adapter_tests();
        let mut hero = Hero::default();
        hero.mana_pool = Some(ManaPool::new(Fixed64::from_i32(50), Fixed64::from_i32(100)).unwrap());
        let entity = world.create_entity().with(hero).build();
        let handle = ParallelWorldAdapter::entity_to_handle(entity);
        let outcomes = {
            let cache = ParallelAdapterCache::new(&world, 123);
            let mut adapter = ParallelWorldAdapter::new(&cache, entity);
            adapter.restore_mana(handle, Fixed64::from_i32(30));
            adapter.restore_mana(handle, Fixed64::ZERO);
            adapter.finish()
        };
        assert_eq!(outcomes.len(), 1);
        let Outcome::AddBuff { target, buff_id, duration, payload } = &outcomes[0] else { panic!("{outcomes:?}") };
        assert_eq!((*target, buff_id.as_str()), (entity, SET_BUFF));
        // The mana spent in between is kept: +30 on what the hero has at settlement, capped at the pool.
        world.write_storage::<Hero>().get_mut(entity).unwrap().mana_pool.as_mut().unwrap().drain(Fixed64::from_i32(20)).unwrap();
        assert_eq!(apply_set(&mut world, entity, buff_id, *duration, payload), Some(Fixed64::from_i32(60)));
        assert_eq!(apply_set(&mut world, entity, buff_id, *duration, payload), Some(Fixed64::from_i32(90)));
        assert_eq!(apply_set(&mut world, entity, buff_id, *duration, payload), Some(Fixed64::from_i32(100)));
    }

    /// E455: a cast that refunds its cooldown starts none; a discarded cast forgets the refund.
    #[test]
    fn a_refunded_cast_starts_no_cooldown() {
        use omb_script_abi::ext::{op, ExtArg as A};
        let mut world = world_for_adapter_tests();
        let entity = world.create_entity().with(Hero::default()).build();
        let cache = ParallelAdapterCache::new(&world, 123);
        let mut adapter = ParallelWorldAdapter::new(&cache, entity);
        // a mana refund only in an item's cast (a hero ability's mana has none)
        assert!(adapter.ext(op::REFUND, abi_stable::std_types::RSlice::from_slice(&[A::Str("mana".into())])).into_result().is_err());
        assert!(!adapter.mana_refunded());
        adapter.set_event_item_slot(Some(2));
        assert!(adapter.ext(op::REFUND, abi_stable::std_types::RSlice::from_slice(&[A::Str("mana".into())])).into_result().is_ok());
        assert!(adapter.mana_refunded());
        adapter.set_event_item_slot(None);
        assert!(adapter.ext(op::REFUND, abi_stable::std_types::RSlice::from_slice(&[A::Str("cooldown".into())])).into_result().is_ok());
        adapter.start_cooldown(entity, "test".into(), Fixed64::from_i32(5));
        assert!(adapter.outcomes.is_empty(), "no cooldown");
        adapter.discard_cast();
        adapter.start_cooldown(entity, "test".into(), Fixed64::from_i32(5));
        assert!(matches!(adapter.finish().as_slice(), [Outcome::ScriptStartCooldown { .. }]));
    }

    /// E526: a removed unit's position stays readable where it last stood.
    #[test]
    fn a_removed_units_last_position_stays_readable() {
        let mut world = world_for_adapter_tests();
        let at = Vec2::new(Fixed64::from_i32(300), Fixed64::from_i32(-40));
        let unit = world.create_entity().with(Pos(at)).build();
        let handle = ParallelWorldAdapter::entity_to_handle(unit);
        world.insert(RetiredPositions::default());
        world.write_resource::<RetiredPositions>().record(unit, at, 10);
        world.entities().delete(unit).unwrap();
        world.maintain();
        let later = world.create_entity().build();
        let cache = ParallelAdapterCache::new(&world, 1);
        let adapter = ParallelWorldAdapter::new(&cache, unit);
        assert_eq!(adapter.get_pos(handle), RSome(at));
        let mut rows = RetiredPositions::default();
        rows.record(unit, at, 10);
        rows.record(later, at, 10 + RetiredPositions::KEEP_TICKS + 1);
        assert_eq!(rows.get(unit), None, "an old row goes");
        // E532: a removed combat unit is found by place, time and team.
        let mut rows = RetiredPositions::default();
        let (creep, effect) = (world.entities().create(), world.entities().create());
        rows.record_unit(creep, at, 100, 2);
        rows.record(effect, at, 100);
        assert_eq!(rows.units_in_range(at, Fixed64::from_i32(10), 90), vec![(creep, 2)]);
        assert!(rows.units_in_range(at, Fixed64::from_i32(10), 101).is_empty(), "too long ago");
        let far = Vec2::new(Fixed64::from_i32(900), Fixed64::ZERO);
        assert!(rows.units_in_range(far, Fixed64::from_i32(10), 90).is_empty(), "too far");
    }

    /// E517: a hook error is recorded when the world keeps the log, in tick then entity order.
    #[test]
    fn a_script_error_is_recorded_in_the_log_the_world_keeps() {
        use omb_script_abi::ext::{op, ExtArg as A};
        let mut world = world_for_adapter_tests();
        let unit = world.create_entity().build();
        let handle = ParallelWorldAdapter::entity_to_handle(unit);
        let report = |world: &World| {
            let cache = ParallelAdapterCache::new(world, 1);
            let mut adapter = ParallelWorldAdapter::new(&cache, unit);
            adapter.ext(op::SCRIPT_ERROR, abi_stable::std_types::RSlice::from_slice(&[A::Unit(handle), A::Str("a06_fury".into()), A::Str("on_attack_hit".into()),
                A::Str("v3: invalid state".into())])).into_result().map(|_| ())
        };
        assert!(report(&world).is_ok(), "no log: only a warning");
        world.insert(ScriptErrorLog::default());
        assert!(report(&world).is_ok());
        let rows = world.read_resource::<ScriptErrorLog>().take();
        assert_eq!(rows.len(), 1);
        assert_eq!((rows[0].ability.as_str(), rows[0].hook.as_str(), rows[0].message.as_str()), ("a06_fury", "on_attack_hit", "v3: invalid state"));
        assert!(world.read_resource::<ScriptErrorLog>().take().is_empty(), "taken");
    }

    #[test]
    fn mana_cast_discard_restores_local_views_and_drops_all_deferred_mutations() {
        let mut world = world_for_adapter_tests();
        let original = Vec2::new(Fixed64::from_i32(1), Fixed64::from_i32(2));
        let mut hero = Hero::default();
        hero.initialize_mana_pool().unwrap();
        let balance = hero.mana_pool.as_ref().unwrap().current();
        let entity = world.create_entity().with(Pos(original)).with(hero).build();
        let handle = ParallelWorldAdapter::entity_to_handle(entity);
        let cache = ParallelAdapterCache::new(&world, 123);
        let mut adapter = ParallelWorldAdapter::new(&cache, entity);
        adapter.begin_mana_transaction(&HashMap::new());
        adapter.stage_mana_pool(entity, crate::runtime::ability_runtime::ManaPool::full(Fixed64::from_i32(10)).unwrap());
        assert_eq!(adapter.current_mana(handle), Fixed64::from_i32(10));
        assert!(!adapter.spend_mana(handle, Fixed64::from_i32(1), "test".into()));
        adapter.set_pos(handle, Vec2::new(Fixed64::from_i32(9), Fixed64::ZERO));
        adapter.start_cooldown(entity, "test".into(), Fixed64::from_i32(5));
        adapter.commit_mana(entity, crate::runtime::ability_runtime::ManaPool::full(Fixed64::from_i32(10)).unwrap());
        adapter.mark_cast_succeeded();
        adapter.discard_cast();
        assert!(!adapter.cast_succeeded());
        assert_eq!(adapter.get_pos(handle), RSome(original));
        assert_eq!(adapter.current_mana(handle), balance);
        assert!(adapter.finish().is_empty());
    }

    #[test]
    fn mana_script_transaction_checks_amount_life_identity_capacity_and_rollback() {
        use crate::runtime::ability_runtime::ManaPool;
        let mut world=world_for_adapter_tests();
        let mut hero=Hero::default();
        hero.mana_pool=Some(ManaPool::new(Fixed64::from_i32(50),Fixed64::from_i32(100)).unwrap());
        let health=CProperty {hp:Fixed64::ONE,mhp:Fixed64::ONE,msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO};
        let entity=world.create_entity().with(hero.clone()).with(health.clone()).build();
        let dead=world.create_entity().with(hero).with(CProperty {hp:Fixed64::ZERO,..health}).build();
        let handle=ParallelWorldAdapter::entity_to_handle(entity);
        let cache=ParallelAdapterCache::new(&world,123);
        let mut adapter=ParallelWorldAdapter::new(&cache,entity);
        assert!(!adapter.spend_mana(handle,Fixed64::ONE,"extra".into()),"parallel snapshot cannot admit a spend");
        // E506: a status event spends as relative sets against what it saw, each after the last.
        let mut effect=ParallelWorldAdapter::new(&cache,entity);
        effect.relative_mana=true;
        assert!(effect.spend_mana(handle,Fixed64::from_i32(30),"orb".into()));
        assert!(!effect.spend_mana(handle,Fixed64::from_i32(30),"orb".into()),"only 20 left");
        assert!(effect.spend_mana(handle,Fixed64::from_i32(5),"orb".into()));
        assert_eq!(effect.current_mana(handle),Fixed64::from_i32(15));
        assert!(!effect.spend_mana(ParallelWorldAdapter::entity_to_handle(dead),Fixed64::ONE,"orb".into()));
        let set=|value:i32,seen:i32| crate::runtime::native::mana_burn::SetSpec::checked(Fixed64::from_i32(value)).unwrap()
            .relative_to(Fixed64::from_i32(seen)).unwrap().payload();
        let sets:Vec<_>=effect.finish().into_iter().map(|o| match o {
            Outcome::AddBuff {target,buff_id,payload,..} if target==entity && buff_id==crate::runtime::native::mana_burn::SET_BUFF => payload,
            other => panic!("only relative sets: {other:?}"),
        }).collect();
        assert_eq!(sets,vec![set(20,50),set(15,20)]);
        adapter.begin_mana_transaction(&HashMap::new());
        assert!(!adapter.spend_mana(handle,Fixed64::from_raw(-1),"extra".into()));
        assert!(!adapter.spend_mana(EntityHandle {gen:handle.gen+1,..handle},Fixed64::ONE,"extra".into()));
        assert!(!adapter.spend_mana(ParallelWorldAdapter::entity_to_handle(dead),Fixed64::ONE,"extra".into()));
        adapter.restore_mana(ParallelWorldAdapter::entity_to_handle(dead),Fixed64::ONE);
        assert!(adapter.spend_mana(handle,Fixed64::from_i32(30),"extra".into()));
        assert!(!adapter.spend_mana(handle,Fixed64::from_i32(30),"extra".into()));
        assert_eq!(adapter.current_mana(handle),Fixed64::from_i32(20));
        adapter.restore_mana(handle,Fixed64::from_raw(-1));
        adapter.restore_mana(handle,Fixed64::from_raw(i64::MAX));
        adapter.restore_mana(handle,Fixed64::ONE);
        assert_eq!(adapter.current_mana(handle),Fixed64::from_i32(100));
        let changes=adapter.commit_mana_transaction();
        assert_eq!(changes.len(),1);
        assert_eq!(changes[0].1.raw_state(),(100*1024,100*1024,0));
        assert_eq!(cache.hero.get(entity).unwrap().mana_pool.as_ref().unwrap().current(),Fixed64::from_i32(50));
        let outcomes=adapter.finish();
        assert_eq!(outcomes.len(),1);
        let Outcome::ScriptManaCommit {changes,notifications}=&outcomes[0] else {panic!("managed write must be guarded")};
        assert_eq!(changes.len(),1);assert_eq!(changes[0].expected.current(),Fixed64::from_i32(50));
        assert_eq!(changes[0].pool.current(),Fixed64::from_i32(100));
        assert_eq!(notifications.len(),2);
        assert!(matches!(&notifications[0],crate::comp::ManaSettlementNotification::Spent {amount,..} if *amount==Fixed64::from_i32(30)));
        assert!(matches!(&notifications[1],crate::comp::ManaSettlementNotification::Gained {amount,..} if *amount==Fixed64::from_i32(80)));
        let mut adapter=ParallelWorldAdapter::new(&cache,entity);
        adapter.begin_mana_transaction(&HashMap::new());
        adapter.restore_mana(handle,Fixed64::from_i32(10));
        assert!(adapter.spend_mana(handle,Fixed64::from_i32(60),"extra".into()));
        adapter.discard_cast();
        assert_eq!(adapter.current_mana(handle),Fixed64::from_i32(50));
        assert!(adapter.commit_mana_transaction().is_empty());
        assert!(adapter.finish().is_empty());
    }

    #[test]
    fn scripted_attack_interval_uses_final_attack_speed_multiplier() {
        let mut world = world_for_adapter_tests();
        let entity = world
            .create_entity()
            .with(TAttack::new(
                Fixed64::from_i32(10),
                Fixed64::from_i32(1),
                Fixed64::from_i32(100),
                Fixed64::from_i32(900),
            ))
            .build();
        world.write_resource::<BuffStore>().add(
            entity,
            "test_attack_speed",
            Fixed64::from_i32(10),
            json!({ StatKey::AttackSpeedMultiplier.as_str(): 1.2 }),
        );

        let cache = ParallelAdapterCache::new(&world, 123);
        let adapter = ParallelWorldAdapter::new(&cache, entity);
        let interval = adapter.get_asd_interval(ParallelWorldAdapter::entity_to_handle(entity));

        assert!(
            (interval.to_f32_for_render() - (1.0 / 1.2)).abs() < 0.002,
            "expected ~0.833 seconds, got {}",
            interval.to_f32_for_render()
        );
    }

    #[test]
    fn scripted_attack_interval_clamps_to_positive_minimum() {
        let mut world = world_for_adapter_tests();
        let entity = world
            .create_entity()
            .with(TAttack::new(
                Fixed64::from_i32(10),
                Fixed64::ZERO,
                Fixed64::from_i32(100),
                Fixed64::from_i32(900),
            ))
            .build();

        let cache = ParallelAdapterCache::new(&world, 123);
        let adapter = ParallelWorldAdapter::new(&cache, entity);

        assert_eq!(
            adapter.get_asd_interval(ParallelWorldAdapter::entity_to_handle(entity)),
            Fixed64::from_raw(1)
        );
    }

    #[test]
    fn parallel_adapter_rng_uses_stable_request_order_not_completion_order() {
        let mut world = world_for_adapter_tests();
        let a = world.create_entity().build();
        let b = world.create_entity().build();
        let cache = ParallelAdapterCache::new(&world, 98765);

        let mut first_a = ParallelWorldAdapter::new_with_random_ordinal(&cache, a, 0);
        let a_rolls = (first_a.rand_unit(), first_a.rand_unit());
        let mut first_b = ParallelWorldAdapter::new_with_random_ordinal(&cache, b, 1);
        let b_rolls = (first_b.rand_unit(), first_b.rand_unit());

        let mut second_b = ParallelWorldAdapter::new_with_random_ordinal(&cache, b, 1);
        let b_rolls_again = (second_b.rand_unit(), second_b.rand_unit());
        let mut second_a = ParallelWorldAdapter::new_with_random_ordinal(&cache, a, 0);
        let a_rolls_again = (second_a.rand_unit(), second_a.rand_unit());

        assert_eq!(a_rolls, a_rolls_again);
        assert_eq!(b_rolls, b_rolls_again);
        assert_ne!(a_rolls, b_rolls);
    }

    #[test]
    fn parallel_adapter_damage_splash_buffers_deterministic_outcomes() {
        let mut world = world_for_adapter_tests();
        let tower = world
            .create_entity()
            .with(Pos(Vec2::new(Fixed64::ZERO, Fixed64::ZERO)))
            .with(Facing(Angle::ZERO))
            .with(Faction {
                faction_id: FactionType::Player,
                team_id: 1,
            })
            .with(Tower::new())
            .build();
        let enemy = world
            .create_entity()
            .with(Pos(Vec2::new(Fixed64::from_i32(10), Fixed64::ZERO)))
            .with(Faction {
                faction_id: FactionType::Enemy,
                team_id: 2,
            })
            .with(Creep {
                name: "test_creep".to_string(),
                label: None,
                path: "test_path".to_string(),
                pidx: 0,
                path_remaining_distance: Fixed64::from_i32(1_000_000),
                block_tower: None,
                status: CreepStatus::Walk,
                td_layer: None,
            })
            .build();
        let cache = ParallelAdapterCache::new(&world, 123);
        let mut adapter = ParallelWorldAdapter::new(&cache, tower);

        adapter.deal_damage_splash(
            Vec2::new(Fixed64::ZERO, Fixed64::ZERO),
            Fixed64::from_i32(100),
            Fixed64::from_i32(7),
            DamageKind::Physical,
            AbiDamageProfile::NORMAL,
            RSome(ParallelWorldAdapter::entity_to_handle(tower)),
        );

        let outcomes = adapter.finish();
        assert!(
            matches!(outcomes[0], Outcome::ScriptTowerFireFx { entity, .. } if entity == tower)
        );
        assert!(
            matches!(outcomes[1], Outcome::RawDamage { target, phys, damage_profile, .. }
                if target == enemy
                    && phys == Fixed64::from_i32(7)
                    && damage_profile == AbiDamageProfile::NORMAL.bits())
        );
    }

    #[test]
    fn query_nearest_enemy_uses_selected_tower_priority_for_scripted_towers() {
        let mut world = world_for_adapter_tests();
        let tower = world
            .create_entity()
            .with(Pos(Vec2::new(Fixed64::ZERO, Fixed64::ZERO)))
            .with(Faction {
                faction_id: FactionType::Player,
                team_id: 1,
            })
            .with(Tower {
                target_priority: TowerTargetPriority::First,
                ..Tower::new()
            })
            .build();
        let nearest_to_tower = add_targetable_creep(
            &mut world,
            Vec2::new(Fixed64::from_i32(10), Fixed64::ZERO),
            500,
            10,
            2,
        );
        let closest_to_exit = add_targetable_creep(
            &mut world,
            Vec2::new(Fixed64::from_i32(90), Fixed64::ZERO),
            20,
            10,
            2,
        );
        {
            let mut searcher = world.write_resource::<Searcher>();
            searcher.creep.rebuild_from([
                (nearest_to_tower, vek::Vec2::new(10.0, 0.0)),
                (closest_to_exit, vek::Vec2::new(90.0, 0.0)),
            ]);
        }

        let cache = ParallelAdapterCache::new(&world, 123);
        let adapter = ParallelWorldAdapter::new(&cache, tower);
        let target = adapter.query_nearest_enemy(
            Vec2::new(Fixed64::ZERO, Fixed64::ZERO),
            Fixed64::from_i32(100),
            ParallelWorldAdapter::entity_to_handle(tower),
        );

        assert_eq!(
            target,
            RSome(ParallelWorldAdapter::entity_to_handle(closest_to_exit)),
            "First priority should choose the in-range creep nearest the path endpoint, not the closest creep to the tower"
        );
    }

    #[test]
    fn bounded_candidate_query_excludes_caps_and_uses_stable_ties() {
        let mut world = world_for_adapter_tests();
        let tower = world
            .create_entity()
            .with(Pos(Vec2::ZERO))
            .with(Faction::new(FactionType::Player, 1))
            .build();
        let excluded = add_targetable_creep(
            &mut world,
            Vec2::new(Fixed64::from_i32(5), Fixed64::ZERO),
            0,
            10,
            2,
        );
        let first_tie = add_targetable_creep(
            &mut world,
            Vec2::new(Fixed64::from_i32(10), Fixed64::ZERO),
            0,
            10,
            2,
        );
        let second_tie = add_targetable_creep(
            &mut world,
            Vec2::new(Fixed64::from_i32(10), Fixed64::ZERO),
            0,
            10,
            2,
        );
        let farther = add_targetable_creep(
            &mut world,
            Vec2::new(Fixed64::from_i32(20), Fixed64::ZERO),
            0,
            10,
            2,
        );
        let fixed_out_of_range = add_targetable_creep(
            &mut world,
            Vec2::new(Fixed64::from_i32(101), Fixed64::ZERO),
            0,
            10,
            2,
        );
        let decoys: Vec<_> = (0..70)
            .map(|_| {
                add_targetable_creep(
                    &mut world,
                    Vec2::new(Fixed64::from_i32(10), Fixed64::ZERO),
                    0,
                    10,
                    2,
                )
            })
            .collect();
        let mut spatial = decoys
            .iter()
            .rev()
            .map(|entity| (*entity, vek::Vec2::new(10.0, 0.0)))
            .collect::<Vec<_>>();
        spatial.extend([
            (farther, vek::Vec2::new(20.0, 0.0)),
            (second_tie, vek::Vec2::new(10.0, 0.0)),
            (fixed_out_of_range, vek::Vec2::new(1.0, 0.0)),
            (first_tie, vek::Vec2::new(10.0, 0.0)),
            (excluded, vek::Vec2::new(5.0, 0.0)),
        ]);
        world
            .write_resource::<Searcher>()
            .creep
            .rebuild_from(spatial);

        let cache = ParallelAdapterCache::new(&world, 123);
        let query = ParallelProjectileQuery::new(&cache);
        let candidates = query.enemy_candidates_bounded(
            Vec2::ZERO,
            Fixed64::from_i32(100),
            ParallelWorldAdapter::entity_to_handle(tower),
            RSome(ParallelWorldAdapter::entity_to_handle(excluded)),
            2,
        );

        assert_eq!(candidates.len(), 2);
        assert_ne!(
            candidates[0],
            ParallelWorldAdapter::entity_to_handle(excluded)
        );
        assert_ne!(
            candidates[1],
            ParallelWorldAdapter::entity_to_handle(excluded)
        );
        assert!(candidates[0].id < candidates[1].id);
        assert_eq!(
            query.enemy_candidates_bounded(
                Vec2::ZERO,
                Fixed64::from_i32(100),
                ParallelWorldAdapter::entity_to_handle(tower),
                RSome(ParallelWorldAdapter::entity_to_handle(excluded)),
                2,
            ),
            candidates
        );
    }
}

/// Cast-time disclosure query (see `omb_script_abi::world::DisclosureQuery`).
/// Same disclosure rule as summon acquisition, so authority and team replicas
/// select identical candidates before any handler-side cap.
pub(crate) struct CastDisclosureQuery<'a> {
    pub cache: &'a ParallelAdapterCache<'a>,
}

impl omb_script_abi::world::DisclosureQuery for CastDisclosureQuery<'_> {
    fn disclosed_enemies_in_range(&self, center: Vec2, radius: Fixed64, of: EntityHandle, cap: u16) -> RVec<EntityHandle> {
        use crate::runtime::native::combat_acquisition::DisclosureContext;
        let Some(source) = ParallelWorldAdapter::handle_to_entity(of).filter(|e| self.cache.entities.is_alive(*e)) else { return RVec::new(); };
        let Some(faction) = self.cache.faction.get(source) else { return RVec::new(); };
        if radius < Fixed64::ZERO || cap == 0 { return RVec::new(); }
        let disclosure = DisclosureContext::resolve(self.cache.filtered, self.cache.moba.is_some(), self.cache.visibility.as_deref());
        let mut rows: Vec<Entity> = self.cache.near(center, radius).into_iter()
            .filter_map(|entity| Some((entity, self.cache.pos.get(entity)?, self.cache.faction.get(entity)?, self.cache.cprop.get(entity)?)))
            .filter(|(entity, pos, other, property)| *entity != source && property.hp > Fixed64::ZERO
                && faction.is_hostile_to(other)
                && omoba_sim::terrain::point_in_swept_circle(pos.0, center, center, radius)
                && disclosure.allows(Some(faction), crate::runtime::selective::CanonicalEntityKey {
                    id: entity.id(), generation: entity.gen().id() as u32 }))
            .map(|(entity, ..)| entity).collect();
        let limit = usize::from(cap.min(256));
        let key = |entity: &Entity| (entity.id(), entity.gen().id());
        if rows.len() > limit {
            rows.select_nth_unstable_by_key(limit, key);
            rows.truncate(limit);
        }
        rows.sort_unstable_by_key(key);
        rows.into_iter().map(ParallelWorldAdapter::entity_to_handle).collect()
    }
}

#[cfg(test)]
mod disclosure_query_tests {
    use super::*;
    use omb_script_abi::world::DisclosureQuery;
    use specs::Builder;
    fn unit(world: &mut World, x: i32, team: i32, hp: i32) -> Entity {
        world.create_entity().with(Pos(Vec2::new(Fixed64::from_i32(x), Fixed64::ZERO)))
            .with(Faction::new(if team == 1 { FactionType::Player } else { FactionType::Enemy }, team))
            .with(CProperty { hp: Fixed64::from_i32(hp), mhp: Fixed64::from_i32(100), msd: Fixed64::ZERO,
                def_physic: Fixed64::ZERO, def_magic: Fixed64::ZERO }).build()
    }
    #[test]
    fn worn_items_join_the_passive_attack_scripts_once_per_kind() {
        // An item's generated passive (on_attack_hit / on_attack_launch) hears its wearer's attacks
        // like a learned passive: once per item kind it wears, at rank 1.
        use crate::runtime::{Hero, Inventory, ItemInstance};
        let item = omoba_template_ids::MOBA_ITEM_CATALOG.iter()
            .find_map(|row| super::super::super::game_processor::item_script_id(row.id).map(|script| (row.id, script)))
            .expect("an item with a generated script");
        let mut world = super::tests::world_for_adapter_tests();
        world.register::<Inventory>();
        let wearer = unit(&mut world, 0, 1, 100);
        let mut hero = Hero::default();hero.ability_levels.insert("b08_fang_slash".into(), 2);
        world.write_storage::<Hero>().insert(wearer, hero).unwrap();
        let mut inventory = Inventory::new();
        for slot in [0, 3] { inventory.slots[slot] = Some(ItemInstance { item_id: item.0.into(), cooldown_remaining: 0.0 }); }
        world.write_storage::<Inventory>().insert(wearer, inventory).unwrap();
        let cache = ParallelAdapterCache::new(&world, 1);
        let adapter = ParallelWorldAdapter::new(&cache, wearer);
        assert_eq!(adapter.source_passive_scripts(wearer),
            vec![("b08_fang_slash".to_owned(), 2, false), (item.1.to_owned(), 1, true)]);
    }

    #[test]
    fn is_visible_to_reads_own_units_and_the_disclosed_enemy_sight_on_a_replica() {
        // E312: a team replica answers v3 is_visible_to(x, u) from what it holds: its own units
        // always, an own unit from the enemy's side through the disclosed enemy sight, anything
        // else it holds as disclosed. A viewer outside the two teams sees nothing.
        use crate::runtime::filtered_specs::{DisclosedMovementPriority, FilteredComponents};
        use omb_script_abi::ext::{op, ExtArg as A, ExtValue as V};
        let mut world = super::tests::world_for_adapter_tests();
        world.register::<FilteredComponents>();
        world.insert(DisclosedMovementPriority::default());
        let (mine, seen, enemy) = (unit(&mut world, 0, 1, 100), unit(&mut world, 10, 1, 100), unit(&mut world, 20, 2, 100));
        let neutral = world.create_entity().with(Faction::new(FactionType::Neutral, 0)).build();
        let sight = |seen| FilteredComponents(std::collections::BTreeMap::from([(
            crate::runtime::DISCLOSED_ENEMY_SIGHT_COMPONENT_SCHEMA_ID, crate::runtime::encode_disclosed_enemy_sight(seen))]));
        world.write_storage::<FilteredComponents>().insert(mine, sight(false)).unwrap();
        world.write_storage::<FilteredComponents>().insert(seen, sight(true)).unwrap();
        let cache = ParallelAdapterCache::new(&world, 1);
        let mut adapter = ParallelWorldAdapter::new(&cache, mine);
        let h = ParallelWorldAdapter::entity_to_handle;
        let mut ask = |x, u| match adapter.ext(op::IS_VISIBLE_TO, abi_stable::std_types::RSlice::from_slice(&[A::Unit(h(x)), A::Unit(h(u))])) {
            abi_stable::std_types::RResult::ROk(V::Bool(b)) => b, other => panic!("{other:?}") };
        assert!(ask(mine, seen) && ask(enemy, mine), "own units; a disclosed enemy");
        assert!(!ask(mine, enemy) && ask(seen, enemy), "the enemy's sight of own units");
        assert!(!ask(mine, neutral), "no team, no sight");
    }

    #[test]
    fn disclosed_query_is_live_hostile_bounded_sorted_and_capped() {
        let mut world = super::tests::world_for_adapter_tests();
        let source = unit(&mut world, 0, 1, 100);
        let far = unit(&mut world, 300, 2, 100);
        let ally = unit(&mut world, 50, 1, 100);
        let dead = unit(&mut world, 60, 2, 0);
        let near = unit(&mut world, 100, 2, 100);
        let edge = unit(&mut world, 200, 2, 100);
        let cache = ParallelAdapterCache::new(&world, 1);
        let query = CastDisclosureQuery { cache: &cache };
        let handle = ParallelWorldAdapter::entity_to_handle;
        let got = query.disclosed_enemies_in_range(Vec2::ZERO, Fixed64::from_i32(200), handle(source), 8);
        // Closed disk, hostile, hp > 0, (id, gen) order; ally, dead and out-of-range rows excluded.
        assert_eq!(got.to_vec(), vec![handle(near), handle(edge)]);
        assert!(!got.contains(&handle(ally)) && !got.contains(&handle(dead)) && !got.contains(&handle(far)));
        assert_eq!(query.disclosed_enemies_in_range(Vec2::ZERO, Fixed64::from_i32(400), handle(source), 1).to_vec(),
            vec![handle(far)], "cap after canonical (id, gen) order");
        assert!(query.disclosed_enemies_in_range(Vec2::ZERO, Fixed64::from_i32(400), EntityHandle::INVALID, 8).is_empty());
        assert!(query.disclosed_enemies_in_range(Vec2::ZERO, Fixed64::from_raw(-1), handle(source), 8).is_empty());
    }
}
