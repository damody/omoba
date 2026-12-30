use std::collections::{BTreeMap, BTreeSet};
use std::time::Instant;

use prost::Message;
use specs::{Builder, Component, DenseVecStorage, Entity, World, WorldExt};

use crate::game_proto::TeamGameStart;
use crate::runtime::{
    run_deterministic_gameplay_phases, DeterministicGameplayPhase, DisclosedReplicaWorld,
    DisclosedWorldStepper, ReplicaRuntimeError, ScriptRegistry, StepInjections,
    TickDeterministicRng,
};

#[derive(Default)]
pub struct AcceptedInputInjectionQueue(pub Vec<crate::game_proto::TeamAcceptedInput>);

#[derive(Default)]
pub struct ExternalEffectInjectionQueue(pub Vec<crate::game_proto::SanitizedExternalEffect>);

#[derive(Default)]
pub struct ReplicaPhaseTrace(pub Vec<DeterministicGameplayPhase>);

/// Visible movement priority only; never contains an enemy destination/input.
#[derive(Default)]
pub struct DisclosedMovementPriority(pub BTreeMap<Entity, bool>);

/// Per-entity disclosed attackability for a filtered world.
///
/// An empty gate stays open. A denied entity refuses. A governed entity that
/// was not admitted refuses. Authority worlds do not insert this resource, and
/// [`crate::runtime::moba_damage_allowed`] ignores it whenever `MobaMatch` exists.
#[derive(Default)]
pub struct DisclosedAttackabilityGate {
    governed: BTreeSet<Entity>,
    admitted: BTreeSet<Entity>,
    denied: BTreeSet<Entity>,
    /// Independent of `denied`. A missing ward body is not an entry here.
    pub ward_direct_denied: BTreeSet<Entity>,
    pub ward_automatic_disabled: BTreeSet<Entity>,
}

/// How one filtered entity contributes to [`DisclosedAttackabilityGate`].
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum DisclosedAttackabilityRecord {
    /// No combat component and no locked structure. Legacy damage stays open.
    LegacyOpen,
    /// Structure admission 0 without a combat component.
    LegacyDenied,
    /// Combat bytes are present. `admitted` already intersects alive, HP, and structure.
    Governed { admitted: bool },
}

impl DisclosedAttackabilityGate {
    pub fn clear(&mut self) {
        self.governed.clear();
        self.admitted.clear();
        self.denied.clear();
        self.ward_direct_denied.clear();
        self.ward_automatic_disabled.clear();
    }

    pub fn note_disclosed_ward(&mut self, entity: Entity, body: Option<&crate::runtime::DisclosedWardBody>) {
        self.ward_direct_denied.remove(&entity);
        self.ward_automatic_disabled.remove(&entity);
        let Some(body) = body else { return };
        if !crate::runtime::ward_transport::disclosed_direct_attack_allowed(body.direct_attack) {
            self.ward_direct_denied.insert(entity);
        }
        if !crate::runtime::ward_transport::disclosed_automatic_acquisition_allowed(body.automatic_acquisition) {
            self.ward_automatic_disabled.insert(entity);
        }
    }

    pub fn record(&mut self, entity: Entity, record: DisclosedAttackabilityRecord) {
        match record {
            DisclosedAttackabilityRecord::LegacyOpen => {
                self.governed.remove(&entity);
                self.admitted.remove(&entity);
                self.denied.remove(&entity);
            }
            DisclosedAttackabilityRecord::LegacyDenied => {
                self.governed.remove(&entity);
                self.admitted.remove(&entity);
                self.denied.insert(entity);
            }
            DisclosedAttackabilityRecord::Governed { admitted: true } => {
                self.governed.insert(entity);
                self.admitted.insert(entity);
                self.denied.remove(&entity);
            }
            DisclosedAttackabilityRecord::Governed { admitted: false } => {
                self.governed.insert(entity);
                self.admitted.remove(&entity);
                self.denied.insert(entity);
            }
        }
    }

    pub fn allows(&self, entity: Entity) -> bool {
        if self.denied.contains(&entity) {
            return false;
        }
        if self.governed.contains(&entity) && !self.admitted.contains(&entity) {
            return false;
        }
        true
    }
}

/// One currently disclosed ward. The row is the replica identity, not a Specs generation.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct DisclosedWardCandidate {
    pub replica_id: u64,
    pub disclosure_epoch: u64,
    pub catalog_id: u16,
    pub generation: u32,
}

/// Bounded index of disclosed wards on a filtered world.
/// Authority matches do not consult it. Membership clear drops every row.
#[derive(Default)]
pub struct DisclosedWardCandidates {
    pub rows: BTreeMap<Entity, DisclosedWardCandidate>,
}

/// Insert or remove the disclosed ward body. Absence clears the component and
/// the independent direct/automatic gate entries. Malformed bytes fail closed.
/// This does not insert `Unit` and does not copy charges or lifetime.
pub fn apply_disclosed_ward_component(
    world: &mut World,
    entity: Entity,
    components: &BTreeMap<u32, Vec<u8>>,
) -> Result<(), ReplicaRuntimeError> {
    let decoded = match components.get(&crate::runtime::DISCLOSED_WARD_BODY_COMPONENT_SCHEMA_ID) {
        Some(bytes) => Some(
            crate::runtime::ward_transport::decode_disclosed_ward_body(bytes)
                .ok_or(ReplicaRuntimeError::MalformedBaseline)?,
        ),
        None => None,
    };
    let body = decoded.map(|decoded| crate::runtime::DisclosedWardBody {
        catalog_id: decoded.catalog_id,
        generation: decoded.generation,
        direct_attack: decoded.direct_attack,
        automatic_acquisition: decoded.automatic_acquisition,
    });
    {
        let mut storage = world.write_storage::<crate::runtime::DisclosedWardBody>();
        match body {
            Some(component) => {
                storage
                    .insert(entity, component)
                    .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
            }
            None => {
                storage.remove(entity);
            }
        }
    }
    if world.try_fetch::<DisclosedAttackabilityGate>().is_some() {
        world
            .write_resource::<DisclosedAttackabilityGate>()
            .note_disclosed_ward(entity, body.as_ref());
    }
    if world.try_fetch::<DisclosedWardCandidates>().is_some() {
        let identity = world.read_storage::<ReplicaIdentity>().get(entity).cloned();
        let mut index = world.write_resource::<DisclosedWardCandidates>();
        match (body.as_ref(), identity) {
            (Some(component), Some(identity)) => {
                index.rows.insert(
                    entity,
                    DisclosedWardCandidate {
                        replica_id: identity.replica_id,
                        disclosure_epoch: identity.disclosure_epoch,
                        catalog_id: component.catalog_id,
                        generation: component.generation,
                    },
                );
            }
            _ => {
                index.rows.remove(&entity);
            }
        }
    }
    Ok(())
}

/// Single-lane combat settles on authority: private opponent targets and
/// projectile lifetimes are not mirrored. Visible vitals apply after gameplay.
#[derive(Default)]
pub(crate) struct DisclosedAuthorityCombatTargets(pub BTreeSet<Entity>);

/// Of those, the ones the authority removes in this very step ([`StepInjections::died`]).
#[derive(Default)]
pub(crate) struct DisclosedRetiring(pub BTreeSet<Entity>);
struct GeneratedMobaEconomyCatalogInstalled;

#[derive(Clone, Debug, Component)]
#[storage(DenseVecStorage)]
pub struct ReplicaIdentity {
    pub replica_id: u64,
    pub disclosure_epoch: u64,
    pub authority_revision: u64,
}

#[derive(Clone, Debug, Component)]
#[storage(DenseVecStorage)]
pub struct FilteredComponents(pub BTreeMap<u32, Vec<u8>>);

#[derive(Clone, Debug)]
pub struct ReplicaEntityMapEntry {
    pub entity: Entity,
    pub disclosure_epoch: u64,
    pub authority_revision: u64,
}

#[derive(Default)]
pub struct ReplicaEntityMap(pub BTreeMap<u64, ReplicaEntityMapEntry>);

pub struct FilteredReplicaWorld {
    pub world: World,
    pub entities: ReplicaEntityMap,
    pub component_allowlist: BTreeSet<u32>,
    pub resource_allowlist: BTreeSet<u32>,
    pub public_metadata: Vec<crate::game_proto::DeterministicMetadata>,
    pub team_private_metadata: Vec<crate::game_proto::DeterministicMetadata>,
}

pub struct FilteredReplicaWorldBuilder {
    component_allowlist: BTreeSet<u32>,
    resource_allowlist: BTreeSet<u32>,
}

impl FilteredReplicaWorldBuilder {
    pub fn new(component_allowlist: BTreeSet<u32>, resource_allowlist: BTreeSet<u32>) -> Self {
        Self {
            component_allowlist,
            resource_allowlist,
        }
    }

    /// Creates an empty Specs world. It deliberately does not call scene/story
    /// initialization, so hidden gameplay entities never exist and cannot be queried.
    pub fn empty(self, start: &TeamGameStart) -> FilteredReplicaWorld {
        let thread_pool = crate::runtime::StateInitializer::create_thread_pool();
        self.empty_with_pool(start, &thread_pool)
    }

    fn empty_with_pool(self, start: &TeamGameStart, thread_pool: &std::sync::Arc<rayon::ThreadPool>) -> FilteredReplicaWorld {
        let mut world = crate::runtime::StateInitializer::setup_standard_ecs_world(thread_pool);
        world.register::<FilteredComponents>();
        world.register::<crate::runtime::attack_visual_state::DisclosedAttackRange>();
        world.insert(TickDeterministicRng::new(start.global_seed));
        world.insert(crate::runtime::MasterSeed(start.global_seed));
        world.insert(AcceptedInputInjectionQueue::default());
        world.insert(ExternalEffectInjectionQueue::default());
        world.insert(ReplicaPhaseTrace::default());
        world.insert(DisclosedMovementPriority::default());
        world.insert(crate::runtime::native::owner_control::OwnerControlInjections::default());
        world.insert(crate::runtime::native::owner_status_end::EndedStatuses::default());
        world.insert(crate::runtime::native::order_filter::OrderFilterInjections::default());
        world.insert(crate::runtime::native::heard_damage::HeardDamage::default());
        world.insert(crate::runtime::input_scheme::DirectionalStepPlan::default());
        world.insert(crate::runtime::input_scheme::AdmittedDirectionalSteps::default());
        world.insert(DisclosedAttackabilityGate::default());
        world.insert(DisclosedWardCandidates::default());
        world.insert(crate::runtime::summoner_transport::DisclosedSummonerAuthority(start.team_id));
        world.insert(crate::runtime::native::cast_windup::FormalCastRules);
        world.insert(crate::runtime::vitals_guard::VitalsGuard::new(start.team_id));
        world.insert(crate::runtime::summoner_transport::disclosed_summoner_projection_from_metadata(
            &start.team_private_metadata,
        ));
        world.write_resource::<crate::runtime::Tick>().0 = start.replica_start_tick;
        world.write_resource::<crate::runtime::Time>().0 =
            start.replica_start_tick as f64 / f64::from(start.tick_rate_hz.max(1));
        world.write_resource::<crate::runtime::DeltaTime>().0 =
            omoba_sim::Fixed64::from_raw(crate::lockstep_timing::fixed_raw_for_tick_at_fps(
                start.replica_start_tick,
                u64::from(start.tick_rate_hz.max(1)),
            ));
        if let Some(metadata) = start.public_metadata.iter().find(|metadata| {
            metadata.namespace == crate::runtime::PUBLIC_BLOCKED_REGIONS_NAMESPACE
                && metadata.key == crate::runtime::PUBLIC_BLOCKED_REGIONS_KEY
                && metadata.schema_version == 1
        }) {
            if let Some(regions) = crate::runtime::decode_public_blocked_regions(&metadata.value) {
                *world.write_resource::<crate::runtime::BlockedRegions>() = regions;
            }
        }
        // A map with trees: the fallen set the start's regions carry (E242).
        let map = crate::runtime::moba_map_layout::decode(&start.public_metadata).ok().flatten();
        let trees = crate::runtime::native::tree_cut::replica_trees(map, &world.read_resource::<crate::runtime::BlockedRegions>());
        if let Some(trees) = trees { world.insert(trees); }
        // The shared dispatcher always schedules damage processing. Campaign
        // initialization normally installs this queue, but a filtered world
        // intentionally skips campaign/story spawning and must install the
        // deterministic runtime resource explicitly.
        world.insert(Vec::<crate::runtime::DamageInstance>::new());
        install_disclosed_content(&mut world, &ScriptRegistry::default());
        FilteredReplicaWorld {
            world,
            entities: ReplicaEntityMap::default(),
            component_allowlist: self.component_allowlist,
            resource_allowlist: self.resource_allowlist,
            public_metadata: start.public_metadata.clone(),
            team_private_metadata: start.team_private_metadata.clone(),
        }
    }
}

// Static script metadata is shared content, not authority entity state. Install
// the same registries for initial bootstrap and repair without spawning a story.
fn install_disclosed_content(world: &mut World, registry: &ScriptRegistry) {
    crate::runtime::populate_tower_template_registry(world, registry);
    crate::runtime::populate_tower_upgrade_registry(world);
    crate::runtime::populate_ability_registry(world, registry);
}

/// What a replica needs from its process: where its scripts come from and how many ECS workers
/// it may use. A standalone runtime reads the environment; an embedding app passes values.
#[derive(Clone, Debug)]
pub struct ReplicaEnvironment {
    pub scripts: crate::scripting::loader::ScriptSource,
    pub ecs_workers: usize,
}

impl ReplicaEnvironment {
    /// `OMB_SCRIPTS_DIR` and `OM_ECS_WORKER_THREADS`.
    pub fn from_env() -> Result<Self, String> {
        Ok(Self {
            scripts: crate::scripting::loader::ScriptSource::from_env(),
            ecs_workers: crate::runtime::StateInitializer::ecs_workers_from_env()?,
        })
    }
}

pub struct SpecsDisclosedWorldStepper {
    pub filtered: FilteredReplicaWorld,
    pub global_seed: u64,
    pub replica_tick: u64,
    pub script_registry: ScriptRegistry,
    pub last_script_phase_ns: u64,
    dispatcher: crate::runtime::SystemDispatcher,
    tick_rate_hz: u32,
    /// Units that died in this step ([`StepInjections::died`]): kept until it ends.
    dying: BTreeSet<u64>,
}

impl SpecsDisclosedWorldStepper {
    /// Test content in place of the scripts directory's.
    #[cfg(test)]
    pub(crate) fn replace_scripts(&mut self, registry: ScriptRegistry) {
        install_disclosed_content(&mut self.filtered.world, &registry);
        self.script_registry = registry;
    }
    /// Owner inputs this replica's last steps rejected under the authority's
    /// own admission rules, as (input id, code). Drained on read.
    pub fn take_owner_command_rejections(&mut self, player_id: u32) -> Vec<(u32, &'static str)> {
        self.filtered
            .world
            .try_fetch_mut::<crate::runtime::native::command_outcome::OwnerCommandOutcomes>()
            .map(|mut outcomes| outcomes.take_for(player_id))
            .unwrap_or_default()
    }

    pub fn inject_test_only_position_fault(&mut self) -> bool {
        use specs::Join;
        let mut positions = self.filtered.world.write_storage::<crate::runtime::Pos>();
        if let Some(position) = (&mut positions).join().next() {
            position.0.x += omoba_sim::Fixed64::from_i32(1);
            true
        } else {
            false
        }
    }
    /// [`Self::open`] with the process environment; panics on a bad one (authority, tests).
    pub fn from_start(
        start: &TeamGameStart,
        component_allowlist: BTreeSet<u32>,
        resource_allowlist: BTreeSet<u32>,
    ) -> Self {
        ReplicaEnvironment::from_env()
            .and_then(|environment| Self::open(start, component_allowlist, resource_allowlist, &environment))
            .unwrap_or_else(|error| panic!("{error}"))
    }

    pub fn open(
        start: &TeamGameStart,
        component_allowlist: BTreeSet<u32>,
        resource_allowlist: BTreeSet<u32>,
        environment: &ReplicaEnvironment,
    ) -> Result<Self, String> {
        let thread_pool = crate::runtime::StateInitializer::create_thread_pool_with(environment.ecs_workers)?;
        Self::open_on(start, component_allowlist, resource_allowlist, environment, thread_pool)
    }

    /// [`Self::open`] on a pool the caller has.
    pub fn open_on(
        start: &TeamGameStart,
        component_allowlist: BTreeSet<u32>,
        resource_allowlist: BTreeSet<u32>,
        environment: &ReplicaEnvironment,
        thread_pool: std::sync::Arc<rayon::ThreadPool>,
    ) -> Result<Self, String> {
        let script_registry = environment.scripts.load()?;
        let mut filtered =
            FilteredReplicaWorldBuilder::new(component_allowlist, resource_allowlist).empty_with_pool(start, &thread_pool);
        install_disclosed_content(&mut filtered.world, &script_registry);
        Ok(Self {
            filtered,
            global_seed: start.global_seed,
            replica_tick: start.replica_start_tick,
            script_registry,
            last_script_phase_ns: 0,
            dispatcher: crate::runtime::SystemDispatcher::new(thread_pool),
            tick_rate_hz: start.tick_rate_hz.max(1),
            dying: BTreeSet::new(),
        })
    }

    pub fn bootstrap_membership(
        &mut self,
        disclosed: &DisclosedReplicaWorld,
    ) -> Result<(), ReplicaRuntimeError> {
        self.synchronize_specs_membership(disclosed)
    }

    /// Indices of the map trees that are down in this replica (E242), ascending; None on a map
    /// without destructible trees.
    pub fn fallen_trees(&self) -> Option<Vec<u32>> {
        self.filtered
            .world
            .try_fetch::<crate::runtime::native::tree_cut::ReplicaTrees>()
            .map(|trees| trees.fallen.iter().copied().collect())
    }

    /// Read-only copy of the roster installed at bootstrap and refreshed by
    /// `fixed_step`. This is the only disclosed summoner store.
    pub fn disclosed_summoners(
        &self,
    ) -> crate::runtime::summoner_transport::DisclosedSummonerProjection {
        self.filtered
            .world
            .try_fetch::<crate::runtime::summoner_transport::DisclosedSummonerProjection>()
            .map(|projection| (*projection).clone())
            .unwrap_or_default()
    }

    /// What a cooldown of `base` is for a cast of this unit now, with the statuses this team knows of.
    pub fn disclosed_cooldown(&self, replica_id: u64, base: omoba_sim::Fixed64) -> Option<omoba_sim::Fixed64> {
        use crate::runtime::{ability_runtime::{BuffStore, UnitStats}, IsBuilding};
        let entity = self.filtered.entities.0.get(&replica_id)?.entity;
        let world = &self.filtered.world;
        let buffs = world.try_fetch::<BuffStore>()?;
        UnitStats::from_refs(&buffs, world.read_storage::<IsBuilding>().get(entity).is_some()).checked_cooldown(base, entity)
    }

    /// Current filtered hero components and modifiers only. This never imports
    /// authority actors or retains a prior disclosure. Iterate heroes, not every
    /// render entity; duplicate owners invalidate that owner's projection.
    pub fn disclosed_hero_attributes(
        &self,
    ) -> BTreeMap<(u64, u64), crate::runtime::hero_attributes::DisclosedHeroAttributes> {
        use specs::Join;
        use crate::runtime::{ability_runtime::{BuffStore, UnitStats}, CProperty, Hero, IsBuilding, PlayerOwner, TAttack};
        use crate::runtime::hero_attributes::{DisclosedHeroAttributes, query_attributes};
        let world = &self.filtered.world;
        let Some(buffs) = world.try_fetch::<BuffStore>() else { return BTreeMap::new(); };
        let entities = world.entities();
        let heroes = world.read_storage::<Hero>();
        let owners = world.read_storage::<PlayerOwner>();
        let identities = world.read_storage::<ReplicaIdentity>();
        let properties = world.read_storage::<CProperty>();
        let attacks = world.read_storage::<TAttack>();
        let buildings = world.read_storage::<IsBuilding>();
        let mut seen = BTreeSet::new();
        let mut conflicts = BTreeSet::new();
        let mut by_owner = BTreeMap::new();
        for (entity, _, owner, identity) in (&entities, &heroes, &owners, &identities).join() {
            if owner.player_id == 0 || identity.replica_id == 0 || identity.disclosure_epoch == 0 { continue; }
            let Some(mapping) = self.filtered.entities.0.get(&identity.replica_id) else { continue; };
            if mapping.entity != entity || mapping.disclosure_epoch != identity.disclosure_epoch
                || mapping.authority_revision != identity.authority_revision { continue; }
            if !seen.insert(owner.player_id) {
                conflicts.insert(owner.player_id); by_owner.remove(&owner.player_id); continue;
            }
            if seen.len() > 10 { return BTreeMap::new(); }
            if conflicts.contains(&owner.player_id) { continue; }
            let (Some(property), Some(attack)) = (properties.get(entity), attacks.get(entity)) else { continue; };
            let stats = UnitStats::from_refs(&buffs, buildings.get(entity).is_some());
            let Some(values) = query_attributes(property, attack, &stats, entity) else { continue; };
            by_owner.insert(owner.player_id, ((identity.replica_id, identity.disclosure_epoch), DisclosedHeroAttributes {
                player_id: owner.player_id, replica_tick: self.replica_tick, values,
            }));
        }
        by_owner.into_values().collect()
    }

    /// Rebuilds only the filtered Specs world while retaining the worker-local
    /// script registry and dispatcher. Re-loading the same dynamic library on
    /// every filtered rebootstrap makes process RSS grow for the whole match.
    pub fn rebootstrap(
        &mut self,
        start: &TeamGameStart,
        component_allowlist: BTreeSet<u32>,
        resource_allowlist: BTreeSet<u32>,
        disclosed: &DisclosedReplicaWorld,
    ) -> Result<(), ReplicaRuntimeError> {
        let pool = std::sync::Arc::clone(self.dispatcher.thread_pool());
        self.filtered = FilteredReplicaWorldBuilder::new(component_allowlist, resource_allowlist)
            .empty_with_pool(start, &pool);
        install_disclosed_content(&mut self.filtered.world, &self.script_registry);
        self.global_seed = start.global_seed;
        self.replica_tick = start.replica_start_tick;
        self.last_script_phase_ns = 0;
        self.synchronize_specs_membership(disclosed)
    }

    /// Keep the existing pool, registry and complete old world until installation.
    pub fn rebootstrap_pending(
        &mut self, start: &TeamGameStart, disclosed: &DisclosedReplicaWorld,
        revision: u64, next_tick: u64, fence: &mut crate::runtime::tick_checkpoint::Fence,
        install: impl FnOnce(&mut FilteredReplicaWorld, &crate::runtime::tick_checkpoint::Fence) -> Result<crate::runtime::tick_checkpoint::Fence, ReplicaRuntimeError>,
    ) -> Result<(), ReplicaRuntimeError> {
        use crate::runtime::tick_checkpoint::PendingRollback;
        let pool = std::sync::Arc::clone(self.dispatcher.thread_pool());
        let mut staged = FilteredReplicaWorldBuilder::new(self.filtered.component_allowlist.clone(),
            self.filtered.resource_allowlist.clone()).empty_with_pool(start, &pool);
        install_disclosed_content(&mut staged.world, &self.script_registry);
        let rollback = PendingRollback::begin(&mut self.filtered.world, revision, next_tick)
            .map_err(|_| ReplicaRuntimeError::UnverifiedRebase)?;
        let mut old = std::mem::replace(&mut self.filtered, staged);
        let dying = std::mem::take(&mut self.dying);
        let original = (self.global_seed, self.replica_tick, self.last_script_phase_ns);
        self.global_seed = start.global_seed;
        self.replica_tick = start.replica_start_tick;
        self.last_script_phase_ns = 0;
        match self.synchronize_specs_membership(disclosed).and_then(|_| install(&mut self.filtered, fence)) {
            Ok(next) => { *fence = next; Ok(()) }
            Err(error) => {
                let restored = rollback.map(|cut| cut.abort(&mut old.world, fence)).transpose();
                self.filtered = old;
                self.dying = dying;
                (self.global_seed, self.replica_tick, self.last_script_phase_ns) = original;
                restored.map_err(|_| ReplicaRuntimeError::UnverifiedRebase)?;
                Err(error)
            }
        }
    }

    fn synchronize_specs_membership(
        &mut self,
        disclosed: &DisclosedReplicaWorld,
    ) -> Result<(), ReplicaRuntimeError> {
        self.synchronize_specs_membership_after_inputs(disclosed, &BTreeSet::new())
    }

    /// INPUT_TARGETS: replica ids targeted by this frame's accepted inputs. The
    /// authority keeps such a target disclosed one more frame when it was deleted
    /// during the step (visibility input_grace, E175); when this replica's own step
    /// settled the same death, the local entity is already gone (E190). It stays
    /// gone: its disclosed row is not written back, and the next frame retires it.
    fn synchronize_specs_membership_after_inputs(
        &mut self,
        disclosed: &DisclosedReplicaWorld,
        input_targets: &BTreeSet<u64>,
    ) -> Result<(), ReplicaRuntimeError> {
        self.filtered
            .world
            .write_resource::<DisclosedAttackabilityGate>()
            .clear();
        self.filtered
            .world
            .write_resource::<DisclosedWardCandidates>()
            .rows
            .clear();
        let stale: Vec<_> = self
            .filtered
            .entities
            .0
            .iter()
            .filter(|(id, entry)| disclosed.entities.get(*id)
                .map_or(!self.dying.contains(*id), |state| state.disclosure_epoch != entry.disclosure_epoch))
            .map(|(id, _)| *id)
            .collect();
        for replica_id in stale {
            if let Some(entry) = self.filtered.entities.0.remove(&replica_id) {
                // A disclosure generation is a new local life. Permanent derived
                // modifiers must not survive either absence or an in-batch reveal.
                if let Some(mut buffs) = self.filtered.world.try_fetch_mut::<crate::runtime::ability_runtime::BuffStore>() {
                    buffs.remove_all_for(entry.entity);
                }
                // Already deleted by this replica's own step (a graced input target, E190).
                if !self.filtered.world.entities().is_alive(entry.entity) { continue; }
                self.filtered
                    .world
                    .delete_entity(entry.entity)
                    .map_err(|_| ReplicaRuntimeError::UnknownEntity)?;
            }
        }
        for state in disclosed.entities.values() {
            if state
                .components
                .keys()
                .any(|id| !self.filtered.component_allowlist.contains(id))
            {
                return Err(ReplicaRuntimeError::ComponentNotAllowlisted);
            }
            if let Some(entry) = self.filtered.entities.0.get_mut(&state.replica_id) {
                if !self.filtered.world.entities().is_alive(entry.entity) {
                    // Any other locally deleted, still disclosed entity is a divergence.
                    if !input_targets.contains(&state.replica_id) { return Err(ReplicaRuntimeError::MalformedBaseline); }
                    continue;
                }
                entry.disclosure_epoch = state.disclosure_epoch;
                entry.authority_revision = state.authority_revision;
                self.filtered
                    .world
                    .write_storage::<ReplicaIdentity>()
                    .insert(
                        entry.entity,
                        ReplicaIdentity {
                            replica_id: state.replica_id,
                            disclosure_epoch: state.disclosure_epoch,
                            authority_revision: state.authority_revision,
                        },
                    )
                    .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
                self.filtered
                    .world
                    .write_storage::<FilteredComponents>()
                    .insert(entry.entity, FilteredComponents(state.components.clone()))
                    .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
            } else {
                // The body this team's script already raised here for it, or a new one.
                let entity = predicted_summon(&self.filtered.world, state)
                    .unwrap_or_else(|| self.filtered.world.create_entity().build());
                self.filtered.world.write_storage::<ReplicaIdentity>().insert(entity, ReplicaIdentity {
                    replica_id: state.replica_id,
                    disclosure_epoch: state.disclosure_epoch,
                    authority_revision: state.authority_revision,
                }).map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
                self.filtered.world.write_storage::<FilteredComponents>().insert(entity, FilteredComponents(state.components.clone()))
                    .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
                self.filtered.entities.0.insert(
                    state.replica_id,
                    ReplicaEntityMapEntry {
                        entity,
                        disclosure_epoch: state.disclosure_epoch,
                        authority_revision: state.authority_revision,
                    },
                );
                crate::runtime::native::game_processor::note_disclosed_life(&mut self.filtered.world, entity);
                // A new local life (bootstrap, rebase or reveal) starts from the
                // owner-only baseline: exact controls and channel statuses (split16).
                if let Some(visual) = state.components.get(&crate::runtime::buff_visual_state::SCHEMA_ID)
                    .and_then(|bytes| crate::runtime::buff_visual_state::BuffVisualSnapshot::decode(bytes)) {
                    crate::runtime::native::owner_control::seed_from_visual(&self.filtered.world, entity, &visual);
                }
                // And its own script rows, before the learn replay (owner_script_rows).
                if let Some(rows) = state.components.get(&crate::runtime::native::owner_script_rows::SCHEMA_ID)
                    .and_then(|bytes| crate::runtime::native::owner_script_rows::decode(bytes)) {
                    let equipped = self.filtered.world.try_fetch_mut::<crate::runtime::ability_runtime::BuffStore>()
                        .map(|mut buffs| crate::runtime::native::owner_script_rows::seed(&mut buffs, entity, &rows)).unwrap_or_default();
                    // Its items' effects came with those rows: only later changes are gains and losses.
                    crate::runtime::native::item_equip::already_equipped(&mut self.filtered.world, entity, equipped);
                }
            }
            self.synchronize_gameplay_components(state)?;
        }
        self.filtered.world.maintain();
        Ok(())
    }

    /// The public targeting states (magic immune, unselectable, invulnerable) of every unit but the
    /// team's own heroes, where the replica's rules and scripts read them: a script may branch on
    /// them (松姬's 癱瘓毒 strikes an immune target at once, any other by a projectile). Own heroes
    /// keep the statuses this replica runs itself. So does an own summon where it holds the row, but
    /// what its script gave the body it raised here is not on the disclosed one (加藤清正's walls:
    /// 月輪鏡 jumped onto them). A unit this team does not see has no disclosed row.
    fn mirror_target_states(&self, entity: Entity, state: &crate::runtime::ReplicaEntityState) {
        use crate::runtime::{native::{magic_immunity, rules::vocab::state as vocab}, TARGET_STATE_INVULNERABLE, TARGET_STATE_MAGIC_IMMUNE, TARGET_STATE_UNSELECTABLE};
        const MARK: &str = "__disclosed_state";
        let world = &self.filtered.world;
        let own = world.try_fetch::<crate::runtime::summoner_transport::DisclosedSummonerAuthority>().map(|team| i64::from(team.0));
        let team = world.read_storage::<crate::runtime::Faction>().get(entity).map(|faction| i64::from(faction.team_id));
        if own.is_none() || (own == team && world.read_storage::<crate::runtime::Hero>().get(entity).is_some()) { return; }
        let states = state.components.get(&crate::runtime::DISCLOSED_TARGET_STATE_COMPONENT_SCHEMA_ID)
            .and_then(|bytes| crate::runtime::visibility::decode_disclosed_target_state(bytes)).unwrap_or(0);
        let Some(mut buffs) = world.try_fetch_mut::<crate::runtime::ability_runtime::BuffStore>() else { return };
        for (bit, buff, mut payload) in [(TARGET_STATE_MAGIC_IMMUNE, magic_immunity::BUFF, magic_immunity::status_payload()),
            (TARGET_STATE_UNSELECTABLE, vocab::UNSELECTABLE, serde_json::json!({})), (TARGET_STATE_INVULNERABLE, vocab::INVULNERABLE, serde_json::json!({}))] {
            let mirrored = buffs.get(entity, buff).map(|entry| entry.payload.get(MARK).is_some());
            if states & bit != 0 {
                if mirrored != Some(false) {
                    payload[MARK] = 1.into();
                    // Held until the authority says otherwise: the lease outlasts any gap between frames.
                    buffs.seed(entity, buff, omoba_sim::Fixed64::from_i32(60), payload);
                }
            } else if mirrored == Some(true) { buffs.remove(entity, buff); }
        }
    }

    fn synchronize_gameplay_components(
        &mut self,
        state: &crate::runtime::ReplicaEntityState,
    ) -> Result<(), ReplicaRuntimeError> {
        use crate::runtime::{
            CProperty, CollisionRadius, Facing, Faction, FactionType, Hero, HeroCommandQueue,
            PlayerOwner, Pos, TurnSpeed, Unit,
        };
        let entity = self.filtered.entities.0[&state.replica_id].entity;
        // Losing a disclosed capability must also retire its Specs storage;
        // otherwise a later export could reintroduce private bytes after rebase.
        if self.filtered.world.try_fetch::<GeneratedMobaEconomyCatalogInstalled>().is_some()
            && !state.components.contains_key(&crate::runtime::DISCLOSED_GOLD_COMPONENT_SCHEMA_ID) {
            self.filtered.world.write_storage::<crate::runtime::Gold>().remove(entity);
            self.filtered.world.write_storage::<crate::runtime::ItemEffects>().remove(entity);
        }
        if !state.components.contains_key(&crate::runtime::DISCLOSED_INVENTORY_COMPONENT_SCHEMA_ID) {
            self.filtered.world.write_storage::<crate::runtime::Inventory>().remove(entity);
        }
        if let Some(render_bytes) = state
            .components
            .get(&crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID)
        {
            let render = crate::runtime::decode_demo_render_state(render_bytes)
                .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            self.filtered
                .world
                .write_storage::<Pos>()
                .insert(
                    entity,
                    Pos(omoba_sim::Vec2::new(
                        omoba_sim::Fixed64::from_raw(render.x_raw),
                        omoba_sim::Fixed64::from_raw(render.y_raw),
                    )),
                )
                .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
            self.filtered
                .world
                .write_storage::<Faction>()
                .insert(
                    entity,
                    Faction {
                        faction_id: if render.kind == 3 && render.team_id == 0 {
                            FactionType::HostileNeutral
                        } else if render.team_id == 0 {
                            FactionType::Neutral
                        } else {
                            FactionType::Player
                        },
                        team_id: render.team_id as i32,
                    },
                )
                .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
            if render.owner_player_id != 0 {
                self.filtered
                    .world
                    .write_storage::<PlayerOwner>()
                    .insert(
                        entity,
                        PlayerOwner {
                            player_id: render.owner_player_id,
                        },
                    )
                    .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
            }
            if render.kind == 1 {
                macro_rules! insert_default_if_missing {
                    ($ty:ty) => {{
                        let mut storage = self.filtered.world.write_storage::<$ty>();
                        if storage.get(entity).is_none() {
                            storage
                                .insert(entity, <$ty>::default())
                                .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
                        }
                    }};
                }
                insert_default_if_missing!(Hero);
                insert_default_if_missing!(HeroCommandQueue);
                insert_default_if_missing!(Facing);
                insert_default_if_missing!(crate::runtime::FacingBroadcast);
                insert_default_if_missing!(TurnSpeed);
                insert_default_if_missing!(CollisionRadius);
            } else if matches!(render.kind,2|3|4) {
                let mut units = self.filtered.world.write_storage::<Unit>();
                if units.get(entity).is_none() {
                    units
                        .insert(entity, Unit::default())
                        .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
                }
                units.get_mut(entity).expect("inserted presentation unit").unit_type=if render.kind==4 {crate::runtime::UnitType::Summon}else{crate::runtime::UnitType::Creep};
            }
        }
        // Present combat bytes replace the lossy kind/team inference above.
        // Old snapshots without this component keep that inference.
        let combat = if let Some(bytes) = state.components.get(&crate::runtime::DISCLOSED_COMBAT_RELATION_COMPONENT_SCHEMA_ID) {
            let relation = crate::runtime::decode_disclosed_combat_relation(bytes)
                .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            let faction = crate::runtime::faction_from_disclosed_kind(relation.faction_kind, relation.team_id)
                .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            self.filtered
                .world
                .write_storage::<Faction>()
                .insert(entity, faction)
                .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
            Some(relation)
        } else {
            None
        };
        self.mirror_target_states(entity, state);
        if let Some(visual) = state.components.get(&crate::runtime::attack_visual_state::SCHEMA_ID) {
            if crate::runtime::attack_visual_state::AttackVisualState::decode(visual).is_none() { return Err(ReplicaRuntimeError::MalformedBaseline); }
        }
        let range=state.components.get(&crate::runtime::attack_visual_state::RANGE_SCHEMA_ID).map(|bytes|
            crate::runtime::attack_visual_state::decode_range(bytes).ok_or(ReplicaRuntimeError::MalformedBaseline)).transpose()?;
        {let mut ranges=self.filtered.world.write_storage::<crate::runtime::attack_visual_state::DisclosedAttackRange>();
            if let Some(range)=range{ranges.insert(entity,crate::runtime::attack_visual_state::DisclosedAttackRange(range)).map_err(|_|ReplicaRuntimeError::MalformedBaseline)?;}else{ranges.remove(entity);}}
        if let Some(visual) = state.components.get(&crate::runtime::channel_visual_state::SCHEMA_ID) {
            if crate::runtime::channel_visual_state::ChannelVisualState::decode(visual).is_none() { return Err(ReplicaRuntimeError::MalformedBaseline); }
        }
        if let Some(visual)=state.components.get(&crate::runtime::buff_visual_state::SCHEMA_ID) {
            if crate::runtime::buff_visual_state::BuffVisualSnapshot::decode(visual).is_none() {return Err(ReplicaRuntimeError::MalformedBaseline);}
        }
        if let Some(bytes) = state.components.get(&crate::runtime::DISCLOSED_STRUCTURE_COMPONENT_SCHEMA_ID) {
            if crate::runtime::visibility::decode_disclosed_structure(bytes).is_none() {
                return Err(ReplicaRuntimeError::MalformedBaseline);
            }
        }
        if let Some(bytes) = state.components.get(&crate::runtime::DISCLOSED_PRESENTATION_IDENTITY_SCHEMA_ID) {
            if crate::runtime::decode_disclosed_presentation_identity(bytes).is_none() {
                return Err(ReplicaRuntimeError::MalformedBaseline);
            }
        }
        if let Some(bytes) = state.components.get(&crate::runtime::DISCLOSED_INCOMING_DAMAGE_COMPONENT_SCHEMA_ID) {
            if crate::runtime::visibility::decode_disclosed_incoming_damage(bytes).is_none() {
                return Err(ReplicaRuntimeError::MalformedBaseline);
            }
        }
        if let Some(bytes) = state.components.get(&crate::runtime::DISCLOSED_ENEMY_SIGHT_COMPONENT_SCHEMA_ID) {
            if crate::runtime::visibility::decode_disclosed_enemy_sight(bytes).is_none() {
                return Err(ReplicaRuntimeError::MalformedBaseline);
            }
        }
        if let Some(bytes) = state
            .components
            .get(&crate::runtime::DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID)
        {
            if bytes.len() != 40 {
                return Err(ReplicaRuntimeError::MalformedBaseline);
            }
            let raw = |offset| i64::from_be_bytes(bytes[offset..offset + 8].try_into().unwrap());
            let own = self.filtered.world.read_storage::<CProperty>().get(entity).map(|property| property.mhp);
            let change = own.map_or(omoba_sim::Fixed64::ZERO, |own| omoba_sim::Fixed64::from_raw(raw(8)) - own);
            if change != omoba_sim::Fixed64::ZERO {
                crate::runtime::native::game_processor::note_disclosed_max_hp(&mut self.filtered.world, entity, change);
            }
            self.filtered
                .world
                .write_storage::<CProperty>()
                .insert(
                    entity,
                    CProperty {
                        hp: omoba_sim::Fixed64::from_raw(raw(0)),
                        mhp: omoba_sim::Fixed64::from_raw(raw(8)),
                        msd: omoba_sim::Fixed64::from_raw(raw(16)),
                        def_physic: omoba_sim::Fixed64::from_raw(raw(24)),
                        def_magic: omoba_sim::Fixed64::from_raw(raw(32)),
                    },
                )
                .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
        }
        if let Some(bytes) = state
            .components
            .get(&crate::runtime::DISCLOSED_DEMO_PATROL_COMPONENT_SCHEMA_ID)
        {
            if bytes.len() != 45 {
                return Err(ReplicaRuntimeError::MalformedBaseline);
            }
            let raw = |offset| i64::from_be_bytes(bytes[offset..offset + 8].try_into().unwrap());
            self.filtered
                .world
                .write_storage::<crate::runtime::DemoPatrol>()
                .insert(
                    entity,
                    crate::runtime::DemoPatrol {
                        stable_index: u32::from_be_bytes(bytes[0..4].try_into().unwrap()),
                        endpoint_a: omoba_sim::Vec2::new(
                            omoba_sim::Fixed64::from_raw(raw(4)),
                            omoba_sim::Fixed64::from_raw(raw(12)),
                        ),
                        endpoint_b: omoba_sim::Vec2::new(
                            omoba_sim::Fixed64::from_raw(raw(20)),
                            omoba_sim::Fixed64::from_raw(raw(28)),
                        ),
                        target_b: bytes[36] != 0,
                        speed_per_tick: omoba_sim::Fixed64::from_raw(raw(37)),
                    },
                )
                .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
        }
        macro_rules! restore_json_component {
            ($schema:expr, $ty:ty) => {
                if let Some(bytes) = state.components.get(&$schema) {
                    let value: $ty = serde_json::from_slice(bytes)
                        .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
                    self.filtered
                        .world
                        .write_storage::<$ty>()
                        .insert(entity, value)
                        .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
                }
            };
        }
        restore_json_component!(crate::runtime::DISCLOSED_HERO_COMPONENT_SCHEMA_ID, Hero);
        if let Some(hero) = self
            .filtered
            .world
            .read_storage::<Hero>()
            .get(entity)
            .cloned()
        {
            let mut units = self.filtered.world.write_storage::<Unit>();
            if units.get(entity).is_none() {
                units
                    .insert(
                        entity,
                        Unit::new(hero.id, hero.name, crate::runtime::UnitType::Hero),
                    )
                    .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
            }
        }
        restore_json_component!(
            crate::runtime::DISCLOSED_ATTACK_COMPONENT_SCHEMA_ID,
            crate::runtime::TAttack
        );
        restore_json_component!(crate::runtime::DISCLOSED_FACING_COMPONENT_SCHEMA_ID, Facing);
        restore_json_component!(
            crate::runtime::DISCLOSED_TURN_SPEED_COMPONENT_SCHEMA_ID,
            TurnSpeed
        );
        restore_json_component!(crate::runtime::native::unit_mana::SCHEMA_ID, crate::runtime::native::unit_mana::UnitMana);
        if crate::runtime::native::unit_abilities::registered(&self.filtered.world) {
            restore_json_component!(crate::runtime::native::unit_abilities::SCHEMA_ID, crate::runtime::native::unit_abilities::UnitAbilityState);
        }
        restore_json_component!(
            crate::runtime::DISCLOSED_COLLISION_RADIUS_COMPONENT_SCHEMA_ID,
            CollisionRadius
        );
        restore_json_component!(
            crate::runtime::DISCLOSED_INVENTORY_COMPONENT_SCHEMA_ID,
            crate::runtime::Inventory
        );
        restore_json_component!(crate::runtime::DISCLOSED_GOLD_COMPONENT_SCHEMA_ID, crate::runtime::Gold);
        restore_json_component!(crate::runtime::DISCLOSED_ITEM_EFFECTS_COMPONENT_SCHEMA_ID, crate::runtime::ItemEffects);
        restore_json_component!(
            crate::runtime::DISCLOSED_TOWER_COMPONENT_SCHEMA_ID,
            crate::runtime::Tower
        );
        restore_json_component!(
            crate::runtime::DISCLOSED_SCRIPT_UNIT_TAG_COMPONENT_SCHEMA_ID,
            crate::runtime::ScriptUnitTag
        );
        // A disclosed lane structure is a building on the replica too (E170): scripts that skip
        // buildings (`is_building`, ally_area_restore exclude_buildings, point_blast) decide the
        // same on the authority and every team replica.
        // So is a disclosed summon whose template is a building (E428).
        let building_summon = self.filtered.world.read_storage::<crate::runtime::ScriptUnitTag>().get(entity)
            .and_then(|tag| omoba_template_ids::summon_by_name(&tag.unit_id))
            .and_then(omoba_template_ids::active_summon_stats)
            .is_some_and(|stats| stats.building);
        if building_summon || state.components.contains_key(&crate::runtime::DISCLOSED_STRUCTURE_COMPONENT_SCHEMA_ID) {
            self.filtered
                .world
                .write_storage::<crate::runtime::IsBuilding>()
                .insert(entity, crate::runtime::IsBuilding)
                .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
        }
        let structure_denied = state
            .components
            .get(&crate::runtime::DISCLOSED_STRUCTURE_COMPONENT_SCHEMA_ID)
            .and_then(|bytes| crate::runtime::visibility::decode_disclosed_structure(bytes))
            .is_some_and(|(_, admitted)| !admitted);
        let hp_positive = self
            .filtered
            .world
            .read_storage::<CProperty>()
            .get(entity)
            .is_some_and(|property| property.hp > omoba_sim::Fixed64::ZERO);
        let record = if let Some(relation) = combat {
            DisclosedAttackabilityRecord::Governed {
                admitted: relation.attackable && relation.alive && hp_positive && !structure_denied,
            }
        } else if structure_denied {
            DisclosedAttackabilityRecord::LegacyDenied
        } else {
            DisclosedAttackabilityRecord::LegacyOpen
        };
        self.filtered
            .world
            .write_resource::<DisclosedAttackabilityGate>()
            .record(entity, record);
        apply_disclosed_ward_component(&mut self.filtered.world, entity, &state.components)?;
        Ok(())
    }

    fn export_gameplay_components(
        &self,
        disclosed: &mut DisclosedReplicaWorld,
    ) -> Result<(), ReplicaRuntimeError> {
        use crate::runtime::{CProperty, Pos};
        let authority_vitals = self.filtered.world.has_value::<GeneratedMobaEconomyCatalogInstalled>();
        let positions = self.filtered.world.read_storage::<Pos>();
        let properties = self.filtered.world.read_storage::<CProperty>();
        let patrols = self
            .filtered
            .world
            .read_storage::<crate::runtime::DemoPatrol>();
        let heroes = self.filtered.world.read_storage::<crate::runtime::Hero>();
        let gold = self.filtered.world.read_storage::<crate::runtime::Gold>();
        let effects = self.filtered.world.read_storage::<crate::runtime::ItemEffects>();
        let attacks = self
            .filtered
            .world
            .read_storage::<crate::runtime::TAttack>();
        let facings = self.filtered.world.read_storage::<crate::runtime::Facing>();
        let turn_speeds = self
            .filtered
            .world
            .read_storage::<crate::runtime::TurnSpeed>();
        let unit_manas = crate::runtime::native::unit_mana::registered(&self.filtered.world)
            .then(|| self.filtered.world.read_storage::<crate::runtime::native::unit_mana::UnitMana>());
        let unit_abilities = crate::runtime::native::unit_abilities::registered(&self.filtered.world)
            .then(|| self.filtered.world.read_storage::<crate::runtime::native::unit_abilities::UnitAbilityState>());
        let collision_radii = self
            .filtered
            .world
            .read_storage::<crate::runtime::CollisionRadius>();
        let inventories = self
            .filtered
            .world
            .read_storage::<crate::runtime::Inventory>();
        let towers = self.filtered.world.read_storage::<crate::runtime::Tower>();
        let script_tags = self
            .filtered
            .world
            .read_storage::<crate::runtime::ScriptUnitTag>();
        for (replica_id, mapping) in self.filtered.entities.0.iter().filter(|(id, _)| !self.dying.contains(*id)) {
            let state = disclosed
                .entities
                .get_mut(replica_id)
                .ok_or(ReplicaRuntimeError::UnknownEntity)?;
            if let (Some(position), Some(bytes)) = (
                positions.get(mapping.entity),
                state
                    .components
                    .get_mut(&crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID),
            ) {
                let mut render = crate::runtime::decode_demo_render_state(bytes)
                    .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
                render.x_raw = position.0.x.raw();
                render.y_raw = position.0.y.raw();
                *bytes = crate::runtime::encode_demo_render_state(render);
            }
            if let Some(property) = properties.get(mapping.entity) {
                let mut bytes = crate::runtime::encode_disclosed_property(property);
                // Health and maximum health are the authority's: it commits every change of them this
                // tick (emit_changed_vitals), so what this replica settled itself (a heal of a use the
                // authority refused) never stands. The first 16 bytes are the two. What differed is
                // counted (vitals_guard).
                if authority_vitals {
                    if let Some(last) = state.components.get(&crate::runtime::DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID)
                        .filter(|last| last.len() == bytes.len() && last[..16] != bytes[..16]) {
                        let vitals = |bytes: &[u8]| { let raw = |at: usize| i64::from_be_bytes(bytes[at..at + 8].try_into().unwrap()); (raw(0), raw(8)) };
                        if let Some(mut guard) = self.filtered.world.try_fetch_mut::<crate::runtime::vitals_guard::VitalsGuard>() {
                            guard.differs(state.replica_id, mapping.entity, heroes.get(mapping.entity).is_some(), vitals(&bytes), vitals(last));
                        }
                        bytes[..16].copy_from_slice(&last[..16]);
                    }
                }
                state.components.insert(crate::runtime::DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID, bytes);
            }
            if let Some(patrol) = patrols.get(mapping.entity) {
                state.components.insert(
                    crate::runtime::DISCLOSED_DEMO_PATROL_COMPONENT_SCHEMA_ID,
                    crate::runtime::encode_disclosed_demo_patrol(patrol),
                );
            }
            macro_rules! export_json_component {
                ($storage:expr, $schema:expr) => {
                    if let Some(value) = $storage.get(mapping.entity) {
                        state.components.insert(
                            $schema,
                            crate::runtime::visibility::canonical_disclosed_json(value),
                        );
                    }
                };
            }
            export_json_component!(heroes, crate::runtime::DISCLOSED_HERO_COMPONENT_SCHEMA_ID);
            export_json_component!(gold, crate::runtime::DISCLOSED_GOLD_COMPONENT_SCHEMA_ID);
            export_json_component!(effects, crate::runtime::DISCLOSED_ITEM_EFFECTS_COMPONENT_SCHEMA_ID);
            export_json_component!(
                attacks,
                crate::runtime::DISCLOSED_ATTACK_COMPONENT_SCHEMA_ID
            );
            export_json_component!(
                facings,
                crate::runtime::DISCLOSED_FACING_COMPONENT_SCHEMA_ID
            );
            export_json_component!(
                turn_speeds,
                crate::runtime::DISCLOSED_TURN_SPEED_COMPONENT_SCHEMA_ID
            );
            if let Some(unit_manas) = &unit_manas { export_json_component!(unit_manas, crate::runtime::native::unit_mana::SCHEMA_ID); }
            if let Some(unit_abilities) = &unit_abilities { export_json_component!(unit_abilities, crate::runtime::native::unit_abilities::SCHEMA_ID); }
            export_json_component!(
                collision_radii,
                crate::runtime::DISCLOSED_COLLISION_RADIUS_COMPONENT_SCHEMA_ID
            );
            export_json_component!(
                inventories,
                crate::runtime::DISCLOSED_INVENTORY_COMPONENT_SCHEMA_ID
            );
            export_json_component!(
                script_tags,
                crate::runtime::DISCLOSED_SCRIPT_UNIT_TAG_COMPONENT_SCHEMA_ID
            );
            if let Some(tower) = towers.get(mapping.entity) {
                let mut safe = tower.clone();
                safe.nearby_creeps.clear();
                safe.block_creeps.clear();
                state.components.insert(
                    crate::runtime::DISCLOSED_TOWER_COMPONENT_SCHEMA_ID,
                    crate::runtime::visibility::canonical_disclosed_json(&safe),
                );
            }
        }
        Ok(())
    }

    fn inject_accepted_inputs(
        &mut self,
        injections: &StepInjections,
    ) -> Result<(), ReplicaRuntimeError> {
        use crate::game_proto::player_input::Action;
        #[cfg(feature = "kcp")]
        use crate::runtime::PendingPlayerInputs;
        use crate::runtime::PlayerOwner;
        let mut decoded = Vec::new();
        for accepted in &injections.accepted_inputs {
            if crate::runtime::input_scheme_transport::is_owner_setting_action(accepted.action_kind) {
                crate::runtime::input_scheme_transport::validate_owner_setting_ack(accepted).map_err(|_| ReplicaRuntimeError::Decode)?;
                continue;
            }
            let actor_id = accepted.actor.as_ref().map_or(0, |id| id.value);
            let actor = self
                .filtered
                .entities
                .0
                .get(&actor_id)
                .ok_or(ReplicaRuntimeError::UnknownEntity)?
                .entity;
            let owned = self
                .filtered
                .world
                .read_storage::<PlayerOwner>()
                .get(actor)
                .is_some_and(|owner| owner.player_id == accepted.player_id);
            if !owned {
                return Err(ReplicaRuntimeError::WrongTeam);
            }
            crate::runtime::summon_transport::reject_kind_alias(accepted).map_err(|_|ReplicaRuntimeError::Decode)?;
            if accepted.action_kind==crate::runtime::summon_transport::ACTION_KIND {
                crate::runtime::summon_transport::validate_projected_ack(accepted).map_err(|_|ReplicaRuntimeError::Decode)?;
                if self.filtered.world.read_storage::<crate::runtime::Hero>().get(actor).is_none() {
                    return Err(ReplicaRuntimeError::WrongTeam);
                }
                let summon_id=accepted.target.as_ref().ok_or(ReplicaRuntimeError::Decode)?.value;
                let summon=self.filtered.entities.0.get(&summon_id).ok_or(ReplicaRuntimeError::UnknownEntity)?.entity;
                if !self.filtered.world.read_storage::<PlayerOwner>().get(summon).is_some_and(|owner|owner.player_id==accepted.player_id)
                    || !self.filtered.world.read_storage::<crate::runtime::Unit>().get(summon).is_some_and(|unit|matches!(unit.unit_type,crate::runtime::UnitType::Summon)) {
                    return Err(ReplicaRuntimeError::WrongTeam);
                }
                // This is a post-step ACK. SummonedUnit is private; never invent
                // its behavior or feed this notification into hero commands.
                continue;
            }
            if accepted.action_kind==crate::runtime::direction_transport::ACTION_KIND {
                crate::runtime::direction_transport::validate_projected_ack(accepted).map_err(|_|ReplicaRuntimeError::Decode)?;
                if self.filtered.world.read_storage::<crate::runtime::Hero>().get(actor).is_none() {
                    return Err(ReplicaRuntimeError::WrongTeam);
                }
                continue; // exact-tick controls drive movement, never a post-step ACK
            }
            let mut input =
                crate::game_proto::PlayerInput::decode(accepted.sanitized_payload.as_slice())
                    .map_err(|_| ReplicaRuntimeError::Decode)?;
            if matches!(input.action,Some(Action::Direction(_))) {return Err(ReplicaRuntimeError::Decode);}
            let target_entity = accepted
                .target
                .as_ref()
                .map(|id| {
                    self.filtered
                        .entities
                        .0
                        .get(&id.value)
                        .map(|entry| entry.entity)
                        .ok_or(ReplicaRuntimeError::UnknownEntity)
                })
                .transpose()?;
            // Other combat actions keep the local index only. ItemUse translates
            // both the accepted actor and the target to this replica's own
            // entity lives. Authority generation is not copied from the payload.
            let target_local = target_entity.map(|entity| entity.id());
            match input.action.as_mut() {
                Some(Action::AttackTarget(value)) => {
                    value.target_id = target_local.ok_or(ReplicaRuntimeError::UnknownEntity)?
                }
                Some(Action::CastAbility(value)) => value.target_entity = target_local,
                Some(Action::TowerUpgrade(value)) => {
                    value.tower_entity_id =
                        target_local.ok_or(ReplicaRuntimeError::UnknownEntity)?
                }
                Some(Action::TowerSell(value)) => {
                    value.tower_entity_id =
                        target_local.ok_or(ReplicaRuntimeError::UnknownEntity)?
                }
                Some(Action::ItemUse(value)) => {
                    // A payload that still names a target, with no accepted life, is not
                    // a no-target point. Do not clear that shape into absence.
                    if accepted.target.is_none()
                        && (value.target_entity.is_some() || value.target_generation.is_some())
                    {
                        return Err(ReplicaRuntimeError::Decode);
                    }
                    crate::runtime::write_local_item_actor(value, actor);
                    value.target_entity = target_local;
                    value.target_generation = target_entity.and_then(|entity| {
                        let generation = entity.gen().id();
                        (generation > 0).then_some(generation as u32)
                    });
                }
                Some(Action::SetTowerTargetPriority(value)) => {
                    value.tower_entity_id =
                        target_local.ok_or(ReplicaRuntimeError::UnknownEntity)?
                }
                Some(Action::TowerAbilityCast(value)) => {
                    value.tower_entity_id =
                        target_local.ok_or(ReplicaRuntimeError::UnknownEntity)?
                }
                Some(_) => {}
                None => return Err(ReplicaRuntimeError::Decode),
            }
            // A shop input is acknowledged as accepted, but its actual result
            // is settled once by authority. Never buy, sell, or undo in this replica.
            if matches!(input.action, Some(Action::ItemBuy(_) | Action::ItemSell(_) | Action::ShopUndo(_) | Action::CombatPreferences(_) | Action::ShowcaseResetHero(_) | Action::Cheat(_))) {
                continue;
            }
            let correlation = u32::try_from(accepted.input_id).unwrap_or(0);
            let actor_generation = self
                .filtered
                .world
                .entities()
                .is_alive(actor)
                .then_some(actor.gen().id() as u32);
            decoded.push((accepted.player_id, input, correlation, actor_generation));
        }
        #[cfg(feature = "kcp")]
        {
            let mut pending = self.filtered.world.write_resource::<PendingPlayerInputs>();
            pending.tick = self.replica_tick as u32;
            pending.inputs = decoded
                .iter()
                .map(|(player_id, input, _, _)| (*player_id, input.clone()))
                .collect();
            self.filtered
                .world
                .write_resource::<crate::runtime::AdmittedCommandIdentities>()
                .rows = decoded
                .iter()
                .map(|(player_id, _, correlation, actor_generation)| {
                    crate::runtime::AdmittedCommandIdentity {
                        player_id: *player_id,
                        correlation: *correlation,
                        actor_generation: *actor_generation,
                    }
                })
                .collect();
        }
        #[cfg(not(feature = "kcp"))]
        let _ = decoded;
        Ok(())
    }
}

/// The summon a script of this team raised on this replica ahead of the authority and the
/// authority now discloses as `state`: the same template and owner, not disclosed yet, the nearest
/// one, then the first raised. It stays the same body, so what its script knows of it (its handle,
/// the target the skill named) holds; beside a second one it ran every script twice.
fn predicted_summon(world: &specs::World, state: &crate::runtime::ReplicaEntityState) -> Option<Entity> {
    use crate::runtime::{PlayerOwner, Pos, ScriptUnitTag, SummonedUnit};
    use specs::{Join, WorldExt};
    let tag: ScriptUnitTag = serde_json::from_slice(state.components.get(&crate::runtime::DISCLOSED_SCRIPT_UNIT_TAG_COMPONENT_SCHEMA_ID)?).ok()?;
    let render = crate::runtime::decode_demo_render_state(state.components.get(&crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID)?)?;
    if render.kind != 4 { return None; }
    let at = omoba_sim::Vec2::new(omoba_sim::Fixed64::from_raw(render.x_raw), omoba_sim::Fixed64::from_raw(render.y_raw));
    let (entities, tags, summons, positions) = (world.entities(), world.read_storage::<ScriptUnitTag>(),
        world.read_storage::<SummonedUnit>(), world.read_storage::<Pos>());
    let (identities, owners, factions) = (world.read_storage::<ReplicaIdentity>(), world.read_storage::<PlayerOwner>(), world.read_storage::<crate::runtime::Faction>());
    (&entities, &tags, &summons, &positions, &factions, !&identities).join()
        .filter(|(entity, own, summon, _, faction, _)| own.unit_id == tag.unit_id && !summon.is_expired()
            && faction.team_id == render.team_id as i32
            && owners.get(*entity).map_or(0, |owner| owner.player_id) == render.owner_player_id)
        .map(|(entity, _, _, pos, _, _)| (pos.0.distance_squared(at), entity))
        .min_by_key(|(distance, entity)| (*distance, entity.id())).map(|(_, entity)| entity)
}

impl DisclosedWorldStepper for SpecsDisclosedWorldStepper {
    fn fixed_step(
        &mut self,
        world: &mut DisclosedReplicaWorld,
        injections: &StepInjections,
        _component_allowlist: &BTreeSet<u32>,
        resource_allowlist: &BTreeSet<u32>,
    ) -> Result<(), ReplicaRuntimeError> {
        self.fixed_step_impl(world, injections, resource_allowlist, false).map(|_| ())
    }

    fn fixed_step_profiled(
        &mut self,
        world: &mut DisclosedReplicaWorld,
        injections: &StepInjections,
        _component_allowlist: &BTreeSet<u32>,
        resource_allowlist: &BTreeSet<u32>,
    ) -> Result<Option<crate::comp::fixed_step_detail::FixedStepDetail>, ReplicaRuntimeError> {
        self.fixed_step_impl(world, injections, resource_allowlist, true)
    }
}

impl SpecsDisclosedWorldStepper {
    fn fixed_step_impl(
        &mut self, world: &mut DisclosedReplicaWorld,
        injections: &StepInjections, resource_allowlist: &BTreeSet<u32>, profiled: bool,
    ) -> Result<Option<crate::comp::fixed_step_detail::FixedStepDetail>, ReplicaRuntimeError> {
        // M3' ② dev hot reload: the authority swapped these DLLs before stepping this tick.
        for swap in &injections.script_module_swaps {
            crate::scripting::loader::apply_hot_swap(&mut self.script_registry, &mut self.filtered.world, swap)
                .map_err(|error| {
                    log::error!("[scripting] replica hot swap failed: {error}");
                    ReplicaRuntimeError::GameplayStep
                })?;
        }
        let preparation_started = profiled.then(Instant::now);
        let cpu_start = if profiled { crate::comp::process_cpu::process_cpu_ns() } else { None };
        let mut detail = profiled.then(crate::comp::fixed_step_detail::FixedStepDetail::default);
        if world
            .resources
            .keys()
            .any(|id| !resource_allowlist.contains(id))
        {
            return Err(ReplicaRuntimeError::ResourceNotAllowlisted);
        }
        self.replica_tick = world.tick;
        let preferences = crate::runtime::combat_transport::decode_projection(
            injections.combat_preferences.as_ref(),
            injections.combat_preferences.as_ref().map_or(0, |projection| projection.view_epoch),
        ).map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
        crate::runtime::input_scheme_transport::decode_direction_steps(
            injections.combat_preferences.as_ref(),
            injections.combat_preferences.as_ref().map_or(0, |projection| projection.view_epoch), self.replica_tick,
        ).map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
        self.filtered.world.insert(crate::runtime::native::combat_acquisition::AdmittedCombatPreferences { by_owner: preferences });
        self.filtered
            .world
            .write_resource::<crate::runtime::Tick>()
            .0 = self.replica_tick;
        let fixed_raw = crate::lockstep_timing::fixed_raw_for_tick_at_fps(
            self.replica_tick,
            u64::from(self.tick_rate_hz),
        );
        let lane_delta = lane_delta_raw(&injections.public_events);
        if lane_delta.is_some_and(|raw| raw < 0) {
            return Err(ReplicaRuntimeError::MalformedBaseline);
        }
        let fixed_raw = lane_delta.unwrap_or(fixed_raw);
        // Tree changes disclosed for this step, before any movement (E242).
        let hud: Vec<&[u8]> = injections.public_events.iter()
            .filter(|event| event.event_kind == crate::runtime::FactKind::Hud as u32)
            .map(|event| event.sanitized_payload.as_slice()).collect();
        crate::runtime::native::tree_cut::apply_disclosed(&self.filtered.world, &hud)
            .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
        // Pathing blockers disclosed for this step (E426), after the trees.
        crate::runtime::native::unit_blockers::apply_disclosed(&self.filtered.world, &hud)
            .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
        // The public night (E453): `game.is_night` reads the same on every peer.
        crate::runtime::native::rules::world::apply_disclosed(&mut self.filtered.world, &hud);
        let gameplay_active = fixed_raw != 0;
        if !gameplay_active { crate::runtime::tick_checkpoint::inactive(&mut self.filtered.world); }
        self.filtered
            .world
            .write_resource::<crate::runtime::DeltaTime>()
            .0 = omoba_sim::Fixed64::from_raw(fixed_raw);
        let elapsed = injections.public_events.iter().find_map(|event| {
            let bytes = &event.sanitized_payload;
            (event.event_kind == crate::runtime::FactKind::Hud as u32
                && bytes.len() == 20
                && bytes[0..4] == 0_u32.to_le_bytes()
                && bytes[4..12] == crate::runtime::SINGLE_LANE_ELAPSED_METRIC_ID.to_le_bytes())
            .then(|| i64::from_le_bytes(bytes[12..20].try_into().unwrap()))
        });
        let mut time = self.filtered.world.write_resource::<crate::runtime::Time>();
        if let Some(raw) = elapsed {
            if raw < 0 {
                return Err(ReplicaRuntimeError::MalformedBaseline);
            }
            time.0 = raw as f64 / omoba_sim::fixed::SCALE as f64;
        } else {
            time.0 += 1.0 / f64::from(self.tick_rate_hz);
        }
        drop(time);
        self.dying = injections.died.iter().copied().collect();
        self.synchronize_specs_membership(world)?;
        let authority_targets = if lane_delta.is_some() {
            world.entities.keys().chain(&self.dying)
                .filter_map(|id| self.filtered.entities.0.get(id)).map(|row| row.entity).collect()
        } else { BTreeSet::new() };
        self.filtered.world.insert(DisclosedAuthorityCombatTargets(authority_targets));
        let retiring = self.dying.iter().filter_map(|id| self.filtered.entities.0.get(id)).map(|row| row.entity).collect();
        self.filtered.world.insert(DisclosedRetiring(retiring));
        if lane_delta.is_some() && self.filtered.world.try_fetch::<GeneratedMobaEconomyCatalogInstalled>().is_none() {
            self.filtered.world.insert(crate::runtime::ItemRegistry::generated_moba());
            self.filtered.world.insert(GeneratedMobaEconomyCatalogInstalled);
        }
        let pre_step = StepInjections {
            public_events: injections
                .public_events
                .iter()
                .filter(|event| {
                    event.event_kind == crate::runtime::FactKind::PreStepMovement as u32
                })
                .cloned()
                .collect(),
            ..StepInjections::default()
        };
        apply_authoritative_movement_outcomes(self, &pre_step)?;
        let mut priorities = BTreeMap::new();
        for event in &injections.public_events {
            if event.event_kind != crate::runtime::FactKind::MovementPriority as u32 {
                continue;
            }
            if event.sanitized_payload.len() != 1 || event.sanitized_payload[0] > 1 {
                return Err(ReplicaRuntimeError::MalformedBaseline);
            }
            let id = event
                .subject
                .as_ref()
                .ok_or(ReplicaRuntimeError::UnknownEntity)?
                .value;
            let entity = self
                .filtered
                .entities
                .0
                .get(&id)
                .ok_or(ReplicaRuntimeError::UnknownEntity)?
                .entity;
            priorities.insert(entity, event.sanitized_payload[0] == 1);
        }
        self.filtered
            .world
            .write_resource::<DisclosedMovementPriority>()
            .0 = priorities;
        // Own-team control rows, applied after the matching outcome batch (split16).
        let mut controls = Vec::new();
        for event in &injections.public_events {
            if event.event_kind != crate::runtime::FactKind::OwnerControl as u32 { continue; }
            let (batch, row) = crate::runtime::native::owner_control::OwnerControlRow::decode(&event.sanitized_payload)
                .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            let id = event.subject.as_ref().ok_or(ReplicaRuntimeError::UnknownEntity)?.value;
            // A subject this replica does not hold cannot affect its gameplay.
            let Some(entity) = self.filtered.entities.0.get(&id).map(|row| row.entity) else { continue };
            controls.push((entity, batch, row));
        }
        self.filtered.world.write_resource::<crate::runtime::native::owner_control::OwnerControlInjections>().0 = controls;
        let ended = crate::runtime::native::owner_status_end::injections(&injections.public_events,
            |id| self.filtered.entities.0.get(&id).map(|row| row.entity)).ok_or(ReplicaRuntimeError::MalformedBaseline)?;
        *self.filtered.world.write_resource::<crate::runtime::native::owner_status_end::EndedStatuses>() = ended;
        // The authority's order filter refusals this tick (order_filter.rs), before the scripts run.
        let filters = crate::runtime::native::order_filter::injections(&injections.public_events,
            |id| self.filtered.entities.0.get(&id).map(|row| row.entity)).ok_or(ReplicaRuntimeError::MalformedBaseline)?;
        *self.filtered.world.write_resource::<crate::runtime::native::order_filter::OrderFilterInjections>() = filters;
        // The damage this team's units took that their statuses hear (heard_damage).
        let heard = crate::runtime::native::heard_damage::injections(&injections.public_events,
            |id| self.filtered.entities.0.get(&id).map(|row| row.entity)).ok_or(ReplicaRuntimeError::MalformedBaseline)?;
        *self.filtered.world.write_resource::<crate::runtime::native::heard_damage::HeardDamage>() = heard;
        self.filtered
            .world
            .write_resource::<AcceptedInputInjectionQueue>()
            .0 = injections.accepted_inputs.clone();
        self.filtered
            .world
            .write_resource::<ExternalEffectInjectionQueue>()
            .0 = injections.external_effects.clone();
        self.filtered
            .world
            .write_resource::<ReplicaPhaseTrace>()
            .0
            .clear();
        self.filtered
            .world
            .write_resource::<TickDeterministicRng>()
            .begin_tick(self.replica_tick);
        self.inject_accepted_inputs(injections)?;
        install_direction_steps(&mut self.filtered.world, injections, self.replica_tick)?;

        // Only an authoritative active-channel fact clears old commands. An
        // accepted Recall alone may be rejected by phase or same-batch movement.
        // These HUD facts are team-private; never infer enemy channel state.
        let recalling_owners: std::collections::BTreeSet<(u32, u32)> = injections.public_events.iter()
            .filter_map(|event| {
                let p = &event.sanitized_payload;
                if event.event_kind != crate::runtime::FactKind::Hud as u32 || p.len() != 20
                    || p[12..20] != 1_i64.to_le_bytes() { return None; }
                let metric = u64::from_le_bytes(p[4..12].try_into().unwrap());
                crate::runtime::single_lane_metric_player(metric, crate::runtime::SINGLE_LANE_RECALL_ACTIVE_METRIC_ID)
                    .map(|player| (u32::from_le_bytes(p[0..4].try_into().unwrap()), player))
            }).collect();
        let owners: Vec<u32> = {
            use specs::Join;
            let entities = self.filtered.world.entities();
            let factions = self.filtered.world.read_storage::<crate::runtime::Faction>();
            let owners = self.filtered.world.read_storage::<crate::runtime::PlayerOwner>();
            let heroes = self.filtered.world.read_storage::<crate::runtime::Hero>();
            (&entities, &factions, &owners, &heroes).join()
                .filter(|(_, faction, owner, _)| recalling_owners.contains(&(faction.team_id as u32, owner.player_id)))
                .map(|(_, _, owner, _)| owner.player_id).collect()
        };
        self.filtered.world.insert(super::native::cast_windup::DisclosedRecallingOwners(owners.iter().copied().collect()));
        self.filtered.world.write_resource::<crate::runtime::PendingHeroCommandClearQueue>()
            .requests.extend(owners);

        if let (Some(start), Some(detail)) = (preparation_started, detail.as_mut()) {
            detail.preparation_ns = start.elapsed().as_nanos();
        }
        // The tick-start positions the authority captured too (approach to cast, E210).
        crate::runtime::native::cast_approach::capture_tick_start(&mut self.filtered.world);
        // Item passives from the inventories committed by the previous tick, as the authority
        // settles them at the start of begin_moba_match_tick (E353).
        crate::runtime::native::game_processor::settle_inventory_modifiers(&mut self.filtered.world);
        run_deterministic_gameplay_phases(&mut |phase| -> Result<(), ReplicaRuntimeError> {
            let phase_started = Instant::now();
            self.filtered
                .world
                .write_resource::<ReplicaPhaseTrace>()
                .0
                .push(phase);
            use DeterministicGameplayPhase as P;
            if !gameplay_active && phase != P::RuntimeEventBoundary {
                if let Some(detail) = detail.as_mut() {
                    detail.phases_ns[phase as usize] = phase_started.elapsed().as_nanos();
                }
                return Ok(());
            }
            match phase {
                P::Dispatcher => {
                    if let Some(detail) = detail.as_mut() {
                        detail.dispatcher = self.dispatcher.run_systems_profiled(&self.filtered.world)
                            .map_err(|_| ReplicaRuntimeError::GameplayStep)?;
                    } else {
                        self.dispatcher.run_systems(&self.filtered.world)
                            .map_err(|_| ReplicaRuntimeError::GameplayStep)?;
                    }
                    // Where the authority's own movement step put each unit: the first of its two Movement
                    // facts (the last one is where it ended the tick, applied after the step; a unit with
                    // only that one did not walk: a script moved it, later). An enemy's orders and an idle
                    // hero's own pursuit are not simulated here, and the scripts run next.
                    let mut walked: std::collections::BTreeMap<u64, (&crate::game_proto::TeamPublicEvent, bool)> = Default::default();
                    for event in injections.public_events.iter().filter(|event| event.event_kind == crate::runtime::FactKind::Movement as u32) {
                        if let Some(id) = event.subject.as_ref() {
                            walked.entry(id.value).and_modify(|row| row.1 = true).or_insert((event, false));
                        }
                    }
                    let walked = StepInjections {
                        public_events: walked.into_values().filter(|row| row.1).map(|row| row.0.clone()).collect(),
                        ..StepInjections::default()
                    };
                    apply_authoritative_movement_outcomes(self, &walked)?;
                }
                P::RuntimeEventBoundary => self
                    .filtered
                    .world
                    .write_resource::<crate::runtime::RuntimeEvents>()
                    .clear(),
                P::HeroCommandClears => {
                    crate::runtime::drain_pending_hero_command_clears(&mut self.filtered.world)
                }
                P::TowerSpawns => {
                    crate::runtime::drain_pending_tower_spawns(&mut self.filtered.world)
                }
                P::TowerSells => {
                    crate::runtime::drain_pending_tower_sells(&mut self.filtered.world)
                }
                P::TowerTargetPriorities => {
                    crate::runtime::drain_pending_tower_target_priorities(&mut self.filtered.world)
                }
                P::ItemUses => crate::runtime::drain_pending_item_uses(&mut self.filtered.world),
                P::AbilityUpgrades => {
                    crate::runtime::drain_pending_ability_upgrades(&mut self.filtered.world)
                }
                P::AbilityCasts => {
                    crate::runtime::drain_pending_ability_casts(&mut self.filtered.world)
                }
                P::SummonerCasts => {
                    crate::runtime::drain_pending_summoner_casts(&mut self.filtered.world)
                }
                P::Moves => {
                    crate::runtime::drain_pending_ward_placements(&mut self.filtered.world);
                    crate::runtime::drain_pending_moves(&mut self.filtered.world)
                }
                P::PreScriptOutcomes | P::PostScriptOutcomes => {
                    if crate::runtime::native::game_processor::publishes_cues(&self.filtered.world) {
                        self.filtered.world.insert(crate::runtime::native::game_processor::ReplicaDropsCues);
                    }
                    let mut sink = crate::runtime::RuntimeEventVecSink::default();
                    // The damage pipeline reaches on_damage_pre hooks through the registry (damage_pre).
                    self.filtered.world.insert(std::mem::take(&mut self.script_registry));
                    let settled = crate::runtime::process_outcomes(&mut self.filtered.world, &mut sink);
                    self.script_registry = self.filtered.world.remove::<ScriptRegistry>().unwrap_or_default();
                    settled.map_err(|error| { log::error!("[replica] outcomes failed: {error}"); ReplicaRuntimeError::GameplayStep })?;
                }
                P::TowerUpgrades => {
                    crate::runtime::drain_pending_tower_upgrades(&mut self.filtered.world)
                }
                P::TowerAbilityCasts => {
                    crate::runtime::drain_pending_tower_ability_casts(&mut self.filtered.world)
                }
                P::TowerAbilityScheduler => {
                    let dt = self
                        .filtered
                        .world
                        .read_resource::<crate::runtime::DeltaTime>()
                        .0;
                    crate::runtime::tick_tower_abilities(&mut self.filtered.world, dt);
                }
                P::TowerAbilityCallbacks => {
                    crate::runtime::drain_pending_tower_ability_callbacks(
                        &mut self.filtered.world,
                        &self.script_registry,
                        self.global_seed,
                    );
                }
                P::ScriptDispatch => {
                    let dt = self
                        .filtered
                        .world
                        .read_resource::<crate::runtime::DeltaTime>()
                        .0;
                    crate::runtime::scripting::forget_script_visuals(&self.filtered.world);
                    crate::runtime::tick_checkpoint::private_receive::before_dispatch(&mut self.filtered.world)
                        .map_err(|_| ReplicaRuntimeError::UnverifiedRebase)?;
                    crate::runtime::run_script_dispatch(
                        &mut self.filtered.world,
                        &self.script_registry,
                        self.global_seed,
                        dt,
                    );
                    crate::runtime::tick_checkpoint::private_receive::after_dispatch(&mut self.filtered.world)
                        .map_err(|_| ReplicaRuntimeError::UnverifiedRebase)?;
                }
                P::CreepWave => {}
            }
            if matches!(phase, P::PreScriptOutcomes | P::PostScriptOutcomes) {
                self.filtered.world.maintain();
            }
            if phase == P::PostScriptOutcomes {
                crate::runtime::tick_checkpoint::post_outcomes(&mut self.filtered.world);
            }
            if phase == DeterministicGameplayPhase::ScriptDispatch {
                self.last_script_phase_ns =
                    phase_started.elapsed().as_nanos().min(u128::from(u64::MAX)) as u64;
            }
            if let Some(detail) = detail.as_mut() {
                detail.phases_ns[phase as usize] = phase_started.elapsed().as_nanos();
            }
            Ok(())
        })?;
        let finalization_started = profiled.then(Instant::now);
        self.filtered
            .world
            .write_resource::<TickDeterministicRng>()
            .resolve();
        self.filtered
            .world
            .write_resource::<TickDeterministicRng>()
            .finish_tick();
        self.filtered
            .world
            .write_resource::<AcceptedInputInjectionQueue>()
            .0
            .clear();
        self.filtered
            .world
            .write_resource::<ExternalEffectInjectionQueue>()
            .0
            .clear();
        apply_authoritative_movement_outcomes(self, injections)?;
        // Replayed learn hooks leave the heroes' cooldowns as disclosed (E582).
        crate::runtime::native::game_processor::restore_relearn_cooldowns(&mut self.filtered.world);
        crate::runtime::native::cast_windup::anchor_started_windups(&self.filtered.world);
        self.export_gameplay_components(world)?;
        if let Some(mut guard) = self.filtered.world.try_fetch_mut::<crate::runtime::vitals_guard::VitalsGuard>() {
            let committed: BTreeSet<u64> = injections.public_events.iter()
                .filter(|event| event.event_kind == crate::runtime::FactKind::CommittedVitals as u32)
                .filter_map(|event| event.subject.as_ref().map(|id| id.value))
                .chain(injections.external_effects.iter().filter_map(|effect| effect.visible_target.as_ref().map(|id| id.value))).collect();
            let tick = self.filtered.world.read_resource::<crate::runtime::Tick>().0;
            guard.settle(tick, |id| committed.contains(&id));
        }
        apply_disclosed_events(world, injections)?;
        apply_disclosed_summoner_projection(self, injections);
        let input_targets = injections.accepted_inputs.iter().filter_map(|input| input.target.as_ref().map(|id| id.value)).collect();
        // Where it died stays readable, as on the authority: a chain jumps on from a dead unit.
        for id in std::mem::take(&mut self.dying) {
            if let Some(row) = self.filtered.entities.0.get(&id) {
                crate::runtime::native::game_processor::retire_position(&mut self.filtered.world, row.entity);
            }
        }
        self.synchronize_specs_membership_after_inputs(world, &input_targets)?;
        if let (Some(start), Some(detail)) = (finalization_started, detail.as_mut()) {
            detail.finalization_ns = start.elapsed().as_nanos();
            detail.process_cpu_ns = crate::comp::process_cpu::process_cpu_delta(
                cpu_start, crate::comp::process_cpu::process_cpu_ns());
        }
        Ok(detail)
    }
}

fn install_direction_steps(world: &mut specs::World, injections: &StepInjections, tick: u64) -> Result<(), ReplicaRuntimeError> {
    use specs::{Join, WorldExt};
    let projection = injections.combat_preferences.as_ref();
    let admitted = crate::runtime::input_scheme_transport::decode_direction_steps(
        projection, projection.map_or(0, |value| value.view_epoch), tick,
    ).map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
    let mut rows = std::collections::BTreeMap::new();
    let mut seen = std::collections::BTreeSet::new();
    {
        let entities = world.entities();
        let heroes = world.read_storage::<crate::runtime::Hero>();
        let owners = world.read_storage::<crate::runtime::PlayerOwner>();
        for (entity, _, owner) in (&entities, &heroes, &owners).join() {
            if let Some(step) = admitted.get(&owner.player_id) {
                if !seen.insert(owner.player_id) { return Err(ReplicaRuntimeError::MalformedBaseline); }
                rows.insert(entity, *step);
            }
        }
    }
    // Newly revealed post-tick baselines are deliberately absent here; staging
    // merges them after this step. Never create an actor from a roster row.
    for (entity, step) in &rows {
        if step.navigation_reset { crate::runtime::native::game_processor::clear_hero_command_queue(world, *entity); }
        if step.attack_reset { crate::runtime::native::game_processor::interrupt_attack_for_accepted_command(world, *entity); }
    }
    world.insert(crate::runtime::input_scheme::AdmittedDirectionalSteps { tick, rows });
    Ok(())
}

fn apply_disclosed_summoner_projection(stepper: &mut SpecsDisclosedWorldStepper, injections: &StepInjections) {
    let payloads: Vec<&[u8]> = injections.public_events.iter()
        .filter(|event| event.event_kind == crate::runtime::FactKind::Hud as u32)
        .map(|event| event.sanitized_payload.as_slice())
        .collect();
    let updated = {
        let authority = stepper.filtered.world.try_fetch::<crate::runtime::summoner_transport::DisclosedSummonerAuthority>();
        let current = stepper.filtered.world.try_fetch::<crate::runtime::summoner_transport::DisclosedSummonerProjection>();
        match (authority.as_ref(), current.as_ref()) {
            (Some(authority), Some(current)) => {
                crate::runtime::summoner_transport::refresh_disclosed_summoner_projection(
                    current, authority.0, payloads,
                )
            }
            _ => None,
        }
    };
    if let Some(next) = updated {
        *stepper.filtered.world.write_resource::<crate::runtime::summoner_transport::DisclosedSummonerProjection>() = next;
    }
}

fn apply_committed_economy_and_equipment(
    world: &mut DisclosedReplicaWorld,
    injections: &StepInjections,
) -> Result<(), ReplicaRuntimeError> {
    for event in &injections.public_events {
        // E541: the step's target state / unit abilities, or none (an empty payload).
        let step_schema = if event.event_kind == crate::runtime::FactKind::TargetState as u32 {
            Some(crate::runtime::DISCLOSED_TARGET_STATE_COMPONENT_SCHEMA_ID)
        } else if event.event_kind == crate::runtime::FactKind::UnitAbilities as u32 {
            Some(crate::runtime::native::unit_abilities::SCHEMA_ID)
        } else if event.event_kind == crate::runtime::FactKind::Shield as u32 {
            Some(crate::runtime::DISCLOSED_SHIELD_COMPONENT_SCHEMA_ID)
        } else { None };
        if let Some(schema) = step_schema {
            let valid = event.sanitized_payload.is_empty() || if schema == crate::runtime::DISCLOSED_TARGET_STATE_COMPONENT_SCHEMA_ID {
                crate::runtime::visibility::decode_disclosed_target_state(&event.sanitized_payload).is_some()
            } else if schema == crate::runtime::DISCLOSED_SHIELD_COMPONENT_SCHEMA_ID {
                crate::runtime::visibility::decode_disclosed_shield(&event.sanitized_payload).is_some()
            } else {
                serde_json::from_slice::<crate::runtime::native::unit_abilities::UnitAbilityState>(&event.sanitized_payload).is_ok()
            };
            if !valid { return Err(ReplicaRuntimeError::MalformedBaseline); }
            let id = event.subject.as_ref().map_or(0, |id| id.value);
            let entity = world.entities.get_mut(&id).ok_or(ReplicaRuntimeError::UnknownEntity)?;
            if event.sanitized_payload.is_empty() { entity.components.remove(&schema); }
            else { entity.components.insert(schema, event.sanitized_payload.clone()); }
            continue;
        }
        if event.event_kind==crate::runtime::FactKind::DisclosedCombatRelation as u32 {
            crate::runtime::decode_disclosed_combat_relation(&event.sanitized_payload)
                .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            let id=event.subject.as_ref().map_or(0,|id|id.value);
            let entity=world.entities.get_mut(&id).ok_or(ReplicaRuntimeError::UnknownEntity)?;
            let bytes=entity.components.get_mut(&crate::runtime::DISCLOSED_COMBAT_RELATION_COMPONENT_SCHEMA_ID)
                .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            *bytes=event.sanitized_payload.clone();
        }
        if event.event_kind == crate::runtime::FactKind::ChannelVisual as u32 {
            crate::runtime::channel_visual_state::ChannelVisualState::decode(&event.sanitized_payload).ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            let id = event.subject.as_ref().map_or(0, |id| id.value);
            let entity = world.entities.get_mut(&id).ok_or(ReplicaRuntimeError::UnknownEntity)?;
            let bytes = entity.components.get_mut(&crate::runtime::channel_visual_state::SCHEMA_ID).ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            *bytes = event.sanitized_payload.clone();
        }
        if event.event_kind == crate::runtime::FactKind::AttackVisual as u32 {
            crate::runtime::attack_visual_state::AttackVisualState::decode(&event.sanitized_payload).ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            let id = event.subject.as_ref().map_or(0, |id| id.value);
            let entity = world.entities.get_mut(&id).ok_or(ReplicaRuntimeError::UnknownEntity)?;
            let bytes = entity.components.get_mut(&crate::runtime::attack_visual_state::SCHEMA_ID).ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            *bytes = event.sanitized_payload.clone();
        }
        if event.event_kind==crate::runtime::FactKind::DisclosedAttackRange as u32 {
            crate::runtime::attack_visual_state::decode_range(&event.sanitized_payload).ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            let id=event.subject.as_ref().map_or(0,|id|id.value);let entity=world.entities.get_mut(&id).ok_or(ReplicaRuntimeError::UnknownEntity)?;
            let bytes=entity.components.get_mut(&crate::runtime::attack_visual_state::RANGE_SCHEMA_ID).ok_or(ReplicaRuntimeError::MalformedBaseline)?;*bytes=event.sanitized_payload.clone();
        }
        if event.event_kind == crate::runtime::FactKind::CommittedEconomy as u32 {
            let state = crate::runtime::native::economy_projection::CommittedEconomyState::decode(&event.sanitized_payload)
                .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
            let (gold, inventory, effects) = state.components().map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
            let id = event.subject.as_ref().map_or(0, |id| id.value);
            let entity = world.entities.get_mut(&id).ok_or(ReplicaRuntimeError::UnknownEntity)?;
            let schemas = [crate::runtime::DISCLOSED_GOLD_COMPONENT_SCHEMA_ID,
                crate::runtime::DISCLOSED_INVENTORY_COMPONENT_SCHEMA_ID,
                crate::runtime::DISCLOSED_ITEM_EFFECTS_COMPONENT_SCHEMA_ID];
            if schemas.iter().any(|schema| !entity.components.contains_key(schema)) {
                return Err(ReplicaRuntimeError::MalformedBaseline);
            }
            // Validate the whole payload and capability before any write.
            let values = [crate::runtime::visibility::canonical_disclosed_json(&gold),
                crate::runtime::visibility::canonical_disclosed_json(&inventory),
                crate::runtime::visibility::canonical_disclosed_json(&effects)];
            for (schema, bytes) in schemas.into_iter().zip(values) { entity.components.insert(schema, bytes); }
        }
        if event.event_kind == crate::runtime::FactKind::CommittedEquipmentStats as u32 {
            let bytes = &event.sanitized_payload;
            if bytes.len() != 40 { return Err(ReplicaRuntimeError::MalformedBaseline); }
            let raw = |offset| i64::from_le_bytes(bytes[offset..offset + 8].try_into().unwrap());
            let (hp, max_hp, speed, armor, attack) = (raw(0), raw(8), raw(16), raw(24), raw(32));
            if hp < 0 || max_hp <= 0 || hp > max_hp || speed < 0 || armor < 0 || attack < 0 {
                return Err(ReplicaRuntimeError::MalformedBaseline);
            }
            let id = event.subject.as_ref().map_or(0, |id| id.value);
            let entity = world.entities.get_mut(&id).ok_or(ReplicaRuntimeError::UnknownEntity)?;
            let property = entity.components.get(&crate::runtime::DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID)
                .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            if property.len() != 40 { return Err(ReplicaRuntimeError::MalformedBaseline); }
            let mut property = property.clone();
            let mut atk: crate::runtime::TAttack = serde_json::from_slice(entity.components
                .get(&crate::runtime::DISCLOSED_ATTACK_COMPONENT_SCHEMA_ID).ok_or(ReplicaRuntimeError::MalformedBaseline)?)
                .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
            property[..8].copy_from_slice(&hp.to_be_bytes());
            property[8..16].copy_from_slice(&max_hp.to_be_bytes());
            property[16..24].copy_from_slice(&speed.to_be_bytes());
            property[24..32].copy_from_slice(&armor.to_be_bytes());
            atk.atk_physic = crate::runtime::Vf32::new(omoba_sim::Fixed64::from_raw(attack));
            let atk_bytes = crate::runtime::visibility::canonical_disclosed_json(&atk);
            entity.components.insert(crate::runtime::DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID, property);
            entity.components.insert(crate::runtime::DISCLOSED_ATTACK_COMPONENT_SCHEMA_ID, atk_bytes);
        }
    }
    Ok(())
}

/// Movement settles into Specs before component export. Economy/equipment
/// settles into the disclosed map after export, then membership is refreshed.
fn apply_authoritative_movement_outcomes(
    stepper: &mut SpecsDisclosedWorldStepper,
    injections: &StepInjections,
) -> Result<(), ReplicaRuntimeError> {
    let settled = post_step_movers(injections);
    for event in &injections.public_events {
        if (event.event_kind != crate::runtime::FactKind::Movement as u32
            && event.event_kind != crate::runtime::FactKind::PreStepMovement as u32)
            || event.sanitized_payload.len() < 16
            || superseded_pre_step(&settled, event)
        {
            continue;
        }
        let replica_id = event.subject.as_ref().map_or(0, |id| id.value);
        let mapping = stepper
            .filtered
            .entities
            .0
            .get(&replica_id)
            .ok_or(ReplicaRuntimeError::UnknownEntity)?;
        // Removed in this step, as on the authority (DisclosedRetiring).
        if !stepper.filtered.world.entities().is_alive(mapping.entity) { continue; }
        let x = i64::from_le_bytes(event.sanitized_payload[0..8].try_into().unwrap());
        let y = i64::from_le_bytes(event.sanitized_payload[8..16].try_into().unwrap());
        stepper
            .filtered
            .world
            .write_storage::<crate::runtime::Pos>()
            .insert(
                mapping.entity,
                crate::runtime::Pos(omoba_sim::Vec2::new(
                    omoba_sim::Fixed64::from_raw(x),
                    omoba_sim::Fixed64::from_raw(y),
                )),
            )
            .map_err(|_| ReplicaRuntimeError::GameplayStep)?;
        if event.sanitized_payload.len() >= 20 {
            let ticks = i32::from_le_bytes(event.sanitized_payload[16..20].try_into().unwrap());
            stepper
                .filtered
                .world
                .write_storage::<crate::runtime::Facing>()
                .insert(
                    mapping.entity,
                    crate::runtime::Facing(omoba_sim::Angle::from_ticks(ticks)),
                )
                .map_err(|_| ReplicaRuntimeError::GameplayStep)?;
        }
    }
    Ok(())
}

/// CommittedAbilitySlots: the ability in each slot (0 = empty).
fn decode_ability_slots(payload: &[u8]) -> Result<Vec<String>, ReplicaRuntimeError> {
    if payload.len() % 2 != 0
        || !(crate::runtime::LEGACY_HERO_ABILITY_SLOTS..=crate::runtime::HERO_ABILITY_SLOTS).contains(&(payload.len() / 2)) {
        return Err(ReplicaRuntimeError::MalformedBaseline);
    }
    (0..payload.len() / 2).map(|slot| {
        let raw = u16::from_le_bytes([payload[slot * 2], payload[slot * 2 + 1]]);
        if raw == 0 { return Ok(String::new()); }
        let id = omoba_template_ids::AbilityId(raw);
        // An unknown id is a malformed fact, never a debug assertion (try_ability_id_str).
        let name = omoba_template_ids::try_ability_id_str(id).ok_or(ReplicaRuntimeError::MalformedBaseline)?;
        if name.is_empty() || omoba_template_ids::ability_by_name(name) != Some(id) { return Err(ReplicaRuntimeError::MalformedBaseline); }
        Ok(name.to_owned())
    }).collect()
}

/// A swap the authority made takes the slot here too, and the ability swapped in takes the
/// swapped-out one's rank when it has none (ability_slots::swap). Adopting the same slots twice
/// changes nothing.
/// The same tick's slots first (E407 for ranks, E606 for cooldowns and charges): a slot fact
/// names the ability in that slot as the authority ends the tick, so a swap this tick must not
/// put the swapped-in ability's cooldown on the one it hid (原作 A12T copies A12R's cooldown onto
/// its replacement in the tick it swaps). Fact kinds sort cooldowns before slots.
fn adopt_same_tick_slots(hero: &mut crate::runtime::Hero, injections: &StepInjections, id: u64) -> Result<(), ReplicaRuntimeError> {
    if let Some(slots_event) = injections.public_events.iter().find(|other|
        other.event_kind == crate::runtime::FactKind::CommittedAbilitySlots as u32
            && other.subject.as_ref().map_or(0, |subject| subject.value) == id) {
        adopt_ability_slots(hero, decode_ability_slots(&slots_event.sanitized_payload)?)?;
    }
    Ok(())
}

/// A hidden-slot cooldown's ability (Hero::committed_slot, E615): a ranked ability of the hero's
/// (no slot holds it on the authority); an unranked or unknown one is a malformed fact.
fn hidden_ability(hero: &crate::runtime::Hero, raw: u32) -> Result<String, ReplicaRuntimeError> {
    let id = omoba_template_ids::AbilityId(u16::try_from(raw).map_err(|_| ReplicaRuntimeError::MalformedBaseline)?);
    let name = omoba_template_ids::try_ability_id_str(id).filter(|name| !name.is_empty()).ok_or(ReplicaRuntimeError::MalformedBaseline)?;
    if hero.get_ability_level(name) <= 0 { return Err(ReplicaRuntimeError::MalformedBaseline); }
    Ok(name.to_owned())
}

fn adopt_ability_slots(hero: &mut crate::runtime::Hero, names: Vec<String>) -> Result<(), ReplicaRuntimeError> {
    if hero.abilities.len() > names.len() { return Err(ReplicaRuntimeError::MalformedBaseline); }
    // Past the four Q-R slots the authority sends exactly the slots its hero has: a slot it
    // granted there (ability_slots::SlotSpec, E578) is a slot here too.
    if names.len() > crate::runtime::LEGACY_HERO_ABILITY_SLOTS {
        while hero.abilities.len() < names.len() { hero.abilities.push(String::new()); }
    }
    for (slot, name) in names.into_iter().enumerate().take(hero.abilities.len()) {
        if hero.abilities[slot] == name { continue; }
        let rank = hero.get_ability_level(&hero.abilities[slot]);
        hero.inherit_swapped_rank(&name, rank);
        let old = std::mem::replace(&mut hero.abilities[slot], name);
        hero.release_granted_rank(slot, &old);
    }
    Ok(())
}

/// The units a step's post-step Movement fact places (E594): the lane step's PreStepMovement of
/// the same unit (it walked, then a pull or a set_pos moved it) is superseded, whatever order the
/// facts come in (the fact kinds sort Movement first).
fn post_step_movers(injections: &StepInjections) -> std::collections::BTreeSet<u64> {
    injections.public_events.iter()
        .filter(|event| event.event_kind == crate::runtime::FactKind::Movement as u32 && event.sanitized_payload.len() >= 16)
        .filter_map(|event| event.subject.as_ref().map(|id| id.value)).collect()
}

fn superseded_pre_step(settled: &std::collections::BTreeSet<u64>, event: &crate::game_proto::TeamPublicEvent) -> bool {
    event.event_kind == crate::runtime::FactKind::PreStepMovement as u32
        && event.subject.as_ref().is_some_and(|id| settled.contains(&id.value))
}

/// The match time this step covers, as its public clock fact says.
pub(crate) fn lane_delta_raw(events: &[crate::game_proto::TeamPublicEvent]) -> Option<i64> {
    events.iter().find_map(|event| {
        let bytes = &event.sanitized_payload;
        (event.event_kind == crate::runtime::FactKind::Hud as u32
            && bytes.len() == 20
            && bytes[0..4] == 0_u32.to_le_bytes()
            && bytes[4..12] == crate::runtime::SINGLE_LANE_DELTA_METRIC_ID.to_le_bytes())
        .then(|| i64::from_le_bytes(bytes[12..20].try_into().unwrap()))
    })
}

fn apply_disclosed_events(
    world: &mut DisclosedReplicaWorld,
    injections: &StepInjections,
) -> Result<(), ReplicaRuntimeError> {
    // Attacks and status countdowns run on by themselves; an event below corrects the ones that did anything else.
    if let Some(delta) = lane_delta_raw(&injections.public_events) {
        for entity in world.entities.values_mut() {
            if let Some(bytes) = entity.components.get_mut(&crate::runtime::attack_visual_state::SCHEMA_ID) {
                crate::runtime::attack_visual_state::AttackVisualState::advance_encoded(bytes, delta);
            }
            if let Some(bytes) = entity.components.get_mut(&crate::runtime::buff_visual_state::SCHEMA_ID) {
                crate::runtime::buff_visual_state::advance_encoded(bytes, delta);
            }
        }
    }
    let settled = post_step_movers(injections);
    for event in &injections.public_events {
        // Presentation only, and a cue's unit may be gone by now: it never touches the replica.
        if event.event_kind==crate::runtime::FactKind::Cue as u32 { continue; }
        if event.event_kind==crate::runtime::FactKind::OwnerBuffVisual as u32 {
            crate::runtime::buff_visual_state::BuffVisualSnapshot::decode(&event.sanitized_payload).ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            let id=event.subject.as_ref().map_or(0,|id|id.value);
            let entity=world.entities.get_mut(&id).ok_or(ReplicaRuntimeError::UnknownEntity)?;
            let bytes=entity.components.get_mut(&crate::runtime::buff_visual_state::SCHEMA_ID).ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            *bytes=event.sanitized_payload.clone();
        }
        if event.event_kind == crate::runtime::FactKind::CommittedMana as u32 {
            let state = crate::runtime::ability_runtime::CommittedManaState::decode(&event.sanitized_payload)
                .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
            let id = event.subject.as_ref().map_or(0, |id| id.value);
            let entity = world.entities.get_mut(&id).ok_or(ReplicaRuntimeError::UnknownEntity)?;
            // A summon's mana (unit_mana) rides its own component; it always has a pool.
            if let Some(bytes) = entity.components.get_mut(&crate::runtime::native::unit_mana::SCHEMA_ID) {
                let mut mana: crate::runtime::native::unit_mana::UnitMana = serde_json::from_slice(bytes)
                    .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
                mana.pool = state.0.ok_or(ReplicaRuntimeError::MalformedBaseline)?;
                *bytes = crate::runtime::visibility::canonical_disclosed_json(&mana);
                continue;
            }
            let bytes = entity.components.get_mut(&crate::runtime::DISCLOSED_HERO_COMPONENT_SCHEMA_ID)
                .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            let mut hero: crate::runtime::Hero = serde_json::from_slice(bytes)
                .map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
            hero.mana_pool = state.0;
            *bytes = crate::runtime::visibility::canonical_disclosed_json(&hero);
        }
        if event.event_kind == crate::runtime::FactKind::CommittedAbilityRanks as u32 {
            let payload=&event.sanitized_payload;
            // Four ranks, or five/six for a hero that owns the extra action slots.
            if payload.len()%4!=0 || !(crate::runtime::LEGACY_HERO_ABILITY_SLOTS..=crate::runtime::HERO_ABILITY_SLOTS).contains(&(payload.len()/4)) {
                return Err(ReplicaRuntimeError::MalformedBaseline);
            }
            let id=event.subject.as_ref().map_or(0,|id|id.value);
            let entity=world.entities.get_mut(&id).ok_or(ReplicaRuntimeError::UnknownEntity)?;
            let bytes=entity.components.get_mut(&crate::runtime::DISCLOSED_HERO_COMPONENT_SCHEMA_ID)
                .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            let mut hero:crate::runtime::Hero=serde_json::from_slice(bytes)
                .map_err(|_|ReplicaRuntimeError::MalformedBaseline)?;
            // The same tick's slots first (E407): the ranks are per slot as the authority ends the
            // tick, so a swap this tick must not put the swapped-in ability's rank on the one it hid.
            if let Some(slots_event)=injections.public_events.iter().find(|other|
                other.event_kind==crate::runtime::FactKind::CommittedAbilitySlots as u32
                    && other.subject.as_ref().map_or(0,|subject|subject.value)==id) {
                adopt_ability_slots(&mut hero,decode_ability_slots(&slots_event.sanitized_payload)?)?;
            }
            let slots=payload.len()/4;
            if hero.abilities.len()>slots {return Err(ReplicaRuntimeError::MalformedBaseline);}
            let ranks:Vec<i32>=(0..slots).map(|slot|
                i32::from_le_bytes(payload[slot*4..slot*4+4].try_into().unwrap())).collect();
            for (slot,rank) in ranks.iter().enumerate() {
                // An empty slot ("") is never learned: like a slot past the row, its rank is 0.
                if let Some(ability)=hero.abilities.get(slot).filter(|ability|!ability.is_empty()) {
                    let def=omoba_template_ids::ability_by_name(ability)
                        .and_then(omoba_template_ids::active_ability_const)
                        .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
                    if *rank<0 || *rank>i32::from(def.max_level) {return Err(ReplicaRuntimeError::MalformedBaseline);}
                } else if *rank!=0 {return Err(ReplicaRuntimeError::MalformedBaseline);}
            }
            for (slot,rank) in ranks.iter().enumerate() {
                if let Some(ability)=hero.abilities.get(slot).filter(|ability|!ability.is_empty()) {
                    // An unlearned ability the authority holds no rank for (a swapped-in or D/F
                    // ability, E579) stays without one here: rank 0 reads the same either way.
                    if *rank==0 && !hero.ability_levels.contains_key(ability) {continue;}
                    hero.ability_levels.insert(ability.clone(),*rank);
                }
            }
            *bytes=crate::runtime::visibility::canonical_disclosed_json(&hero);
        }
        // A visible hero's slots (E401): a swap the authority made takes the slot here too, and the
        // ability swapped in takes the swapped-out one's rank when it has none (ability_slots::swap).
        if event.event_kind == crate::runtime::FactKind::CommittedAbilitySlots as u32 {
            let names = decode_ability_slots(&event.sanitized_payload)?;
            let id = event.subject.as_ref().map_or(0, |id| id.value);
            let entity = world.entities.get_mut(&id).ok_or(ReplicaRuntimeError::UnknownEntity)?;
            let bytes = entity.components.get_mut(&crate::runtime::DISCLOSED_HERO_COMPONENT_SCHEMA_ID)
                .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            let mut hero: crate::runtime::Hero = serde_json::from_slice(bytes).map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
            adopt_ability_slots(&mut hero, names)?;
            *bytes = crate::runtime::visibility::canonical_disclosed_json(&hero);
        }
        // A visible hero's derived attributes: a replica without its inventory takes them as they
        // are (attributes.rs skips deriving them, E374).
        if event.event_kind == crate::runtime::FactKind::CommittedAttributes as u32 {
            let payload = &event.sanitized_payload;
            if payload.len() != 44 { return Err(ReplicaRuntimeError::MalformedBaseline); }
            let raw = |offset| i64::from_le_bytes(payload[offset..offset + 8].try_into().unwrap());
            let values = [raw(0), raw(8), raw(16), raw(24)];
            if values.iter().any(|value| *value < 0) { return Err(ReplicaRuntimeError::MalformedBaseline); }
            let point = |offset| i32::from_le_bytes(payload[offset..offset + 4].try_into().unwrap());
            let base = [point(32), point(36), point(40)];
            if base.iter().any(|value| *value < 0) { return Err(ReplicaRuntimeError::MalformedBaseline); }
            let id = event.subject.as_ref().map_or(0, |id| id.value);
            let entity = world.entities.get_mut(&id).ok_or(ReplicaRuntimeError::UnknownEntity)?;
            let bytes = entity.components.get_mut(&crate::runtime::DISCLOSED_HERO_COMPONENT_SCHEMA_ID)
                .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            let mut hero: crate::runtime::Hero = serde_json::from_slice(bytes).map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
            hero.attribute_totals = [values[0], values[1], values[2]].map(omoba_sim::Fixed64::from_raw);
            hero.attribute_hp = omoba_sim::Fixed64::from_raw(values[3]);
            [hero.strength, hero.agility, hero.intelligence] = base;
            *bytes = crate::runtime::visibility::canonical_disclosed_json(&hero);
        }
        if event.event_kind == crate::runtime::FactKind::CommittedProgression as u32 {
            let payload = &event.sanitized_payload;
            if payload.len() != 16 { return Err(ReplicaRuntimeError::MalformedBaseline); }
            let value = |offset| i32::from_le_bytes(payload[offset..offset + 4].try_into().unwrap());
            let (level, experience, experience_to_next, skill_points) = (value(0), value(4), value(8), value(12));
            if !(1..=25).contains(&level) || experience < 0 || experience_to_next <= 0 || skill_points < 0 {
                return Err(ReplicaRuntimeError::MalformedBaseline);
            }
            let id = event.subject.as_ref().map_or(0, |id| id.value);
            let entity = world.entities.get_mut(&id).ok_or(ReplicaRuntimeError::UnknownEntity)?;
            let bytes = entity.components.get_mut(&crate::runtime::DISCLOSED_HERO_COMPONENT_SCHEMA_ID)
                .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            let mut hero: crate::runtime::Hero = serde_json::from_slice(bytes).map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
            hero.level = level;
            hero.experience = experience;
            hero.experience_to_next = experience_to_next;
            hero.skill_points = skill_points;
            *bytes = crate::runtime::visibility::canonical_disclosed_json(&hero);
        }
        if event.event_kind == crate::runtime::FactKind::CommittedAttack as u32 {
            let payload = &event.sanitized_payload;
            if payload.len() != 13 || payload[12] > 2 { return Err(ReplicaRuntimeError::MalformedBaseline); }
            let id = event.subject.as_ref().map_or(0, |id| id.value);
            let entity = world.entities.get_mut(&id).ok_or(ReplicaRuntimeError::UnknownEntity)?;
            let bytes = entity.components.get_mut(&crate::runtime::DISCLOSED_ATTACK_COMPONENT_SCHEMA_ID)
                .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            let mut attack: crate::runtime::TAttack = serde_json::from_slice(bytes).map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
            attack.asd_count = omoba_sim::Fixed64::from_raw(i64::from_le_bytes(payload[..8].try_into().unwrap()));
            attack.attack_seq = u32::from_le_bytes(payload[8..12].try_into().unwrap());
            attack.attack_phase = match payload[12] {
                0 => crate::runtime::AttackSequencePhase::Idle,
                1 => crate::runtime::AttackSequencePhase::Windup,
                _ => crate::runtime::AttackSequencePhase::Backswing,
            };
            *bytes = crate::runtime::visibility::canonical_disclosed_json(&attack);
        }
        if event.event_kind == crate::runtime::FactKind::CommittedStructure as u32 {
            if crate::runtime::visibility::decode_disclosed_structure(&event.sanitized_payload).is_none() {
                return Err(ReplicaRuntimeError::MalformedBaseline);
            }
            let id=event.subject.as_ref().map_or(0,|id|id.value);
            let entity=world.entities.get_mut(&id).ok_or(ReplicaRuntimeError::UnknownEntity)?;
            let value=entity.components.get_mut(&crate::runtime::DISCLOSED_STRUCTURE_COMPONENT_SCHEMA_ID)
                .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            *value=event.sanitized_payload.clone();
        }
        if event.event_kind == crate::runtime::FactKind::EnemySight as u32 {
            if crate::runtime::visibility::decode_disclosed_enemy_sight(&event.sanitized_payload).is_none() {
                return Err(ReplicaRuntimeError::MalformedBaseline);
            }
            let id = event.subject.as_ref().map_or(0, |id| id.value);
            let entity = world.entities.get_mut(&id).ok_or(ReplicaRuntimeError::UnknownEntity)?;
            let value = entity.components.get_mut(&crate::runtime::DISCLOSED_ENEMY_SIGHT_COMPONENT_SCHEMA_ID)
                .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            *value = event.sanitized_payload.clone();
        }
        if event.event_kind == crate::runtime::FactKind::CommittedIncomingDamage as u32 {
            let raw = i64::from_le_bytes(event.sanitized_payload.as_slice().try_into()
                .map_err(|_|ReplicaRuntimeError::MalformedBaseline)?);
            let bytes = raw.to_be_bytes().to_vec();
            if crate::runtime::visibility::decode_disclosed_incoming_damage(&bytes).is_none() {
                return Err(ReplicaRuntimeError::MalformedBaseline);
            }
            let id = event.subject.as_ref().map_or(0, |id| id.value);
            let entity = world.entities.get_mut(&id).ok_or(ReplicaRuntimeError::UnknownEntity)?;
            let value = entity.components.get_mut(&crate::runtime::DISCLOSED_INCOMING_DAMAGE_COMPONENT_SCHEMA_ID)
                .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            *value = bytes;
        }
        if event.event_kind == crate::runtime::FactKind::CommittedVitals as u32 {
            if event.sanitized_payload.len() != 16 { return Err(ReplicaRuntimeError::MalformedBaseline); }
            if i64::from_le_bytes(event.sanitized_payload[8..16].try_into().unwrap()) < 0 { return Err(ReplicaRuntimeError::MalformedBaseline); }
            let id = event.subject.as_ref().map_or(0, |id| id.value);
            let entity = world.entities.get_mut(&id).ok_or(ReplicaRuntimeError::UnknownEntity)?;
            let property = entity.components.get_mut(&crate::runtime::DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID)
                .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            if property.len() != 40 { return Err(ReplicaRuntimeError::MalformedBaseline); }
            for offset in [0, 8] {
                let raw = i64::from_le_bytes(event.sanitized_payload[offset..offset + 8].try_into().unwrap());
                property[offset..offset + 8].copy_from_slice(&raw.to_be_bytes());
            }
        }
        if event.event_kind == crate::runtime::FactKind::CommittedCharge as u32 {
            let p = &event.sanitized_payload;
            if p.len() != 24 { return Err(ReplicaRuntimeError::MalformedBaseline); }
            let slot = u32::from_le_bytes(p[0..4].try_into().unwrap()) as usize;
            let charges = u16::from_le_bytes(p[4..6].try_into().unwrap());
            let max = u16::from_le_bytes(p[6..8].try_into().unwrap());
            let recharge = i64::from_le_bytes(p[8..16].try_into().unwrap());
            let remaining = i64::from_le_bytes(p[16..24].try_into().unwrap());
            // an item's charges: its catalog id past Hero::ITEM_CHARGE_SLOT
            let item = (slot as u32 & crate::runtime::Hero::ITEM_CHARGE_SLOT != 0).then(|| u16::try_from(slot as u32 & !crate::runtime::Hero::ITEM_CHARGE_SLOT).ok()
                .and_then(|catalog_id| omoba_template_ids::MOBA_ITEM_CATALOG.iter().find(|item| item.catalog_id == catalog_id && item.charges.is_some())));
            if matches!(item, Some(None)) || (item.is_none() && slot >= crate::runtime::HERO_ABILITY_SLOTS)
                || max == 0 || max > 10 || charges > max || recharge <= 0 || remaining < 0 || remaining > recharge
                || (charges == max) != (remaining == 0) { return Err(ReplicaRuntimeError::MalformedBaseline); }
            let id = event.subject.as_ref().map_or(0, |id| id.value);
            let entity = world.entities.get_mut(&id).ok_or(ReplicaRuntimeError::UnknownEntity)?;
            let bytes = entity.components.get_mut(&crate::runtime::DISCLOSED_HERO_COMPONENT_SCHEMA_ID)
                .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            let mut hero: crate::runtime::Hero = serde_json::from_slice(bytes).map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
            adopt_same_tick_slots(&mut hero, injections, id)?;
            let ability = match item {
                Some(Some(item)) => crate::runtime::native::game_processor::item_charge_key(item.id),
                _ => hero.abilities.get(slot).ok_or(ReplicaRuntimeError::MalformedBaseline)?.clone(),
            };
            hero.ability_charges.insert(ability, crate::runtime::comp::AbilityChargeState {
                charges, max, recharge: omoba_sim::Fixed64::from_raw(recharge), remaining: omoba_sim::Fixed64::from_raw(remaining) });
            *bytes = crate::runtime::visibility::canonical_disclosed_json(&hero);
        }
        if event.event_kind == crate::runtime::FactKind::CommittedCooldown as u32 {
            if event.sanitized_payload.len() != 12 { return Err(ReplicaRuntimeError::MalformedBaseline); }
            let slot = u32::from_le_bytes(event.sanitized_payload[0..4].try_into().unwrap());
            let raw = i64::from_le_bytes(event.sanitized_payload[4..12].try_into().unwrap());
            let hidden = slot & crate::runtime::Hero::HIDDEN_ABILITY_SLOT != 0;
            if (!hidden && slot as usize >= crate::runtime::HERO_ABILITY_SLOTS) || raw < 0 { return Err(ReplicaRuntimeError::MalformedBaseline); }
            let id = event.subject.as_ref().map_or(0, |id| id.value);
            let entity = world.entities.get_mut(&id).ok_or(ReplicaRuntimeError::UnknownEntity)?;
            let bytes = entity.components.get_mut(&crate::runtime::DISCLOSED_HERO_COMPONENT_SCHEMA_ID)
                .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            let mut hero: crate::runtime::Hero = serde_json::from_slice(bytes).map_err(|_| ReplicaRuntimeError::MalformedBaseline)?;
            adopt_same_tick_slots(&mut hero, injections, id)?;
            let ability = if hidden {
                // A ranked ability no slot holds, by its id (E615).
                hidden_ability(&hero, slot & !crate::runtime::Hero::HIDDEN_ABILITY_SLOT)?
            } else {
                hero.abilities.get(slot as usize).ok_or(ReplicaRuntimeError::MalformedBaseline)?.clone()
            };
            hero.commit_cooldown(&ability, omoba_sim::Fixed64::from_raw(raw));
            *bytes = crate::runtime::visibility::canonical_disclosed_json(&hero);
        }
        if (event.event_kind == crate::runtime::FactKind::Movement as u32
            || event.event_kind == crate::runtime::FactKind::PreStepMovement as u32)
            && event.sanitized_payload.len() >= 16
            && !superseded_pre_step(&settled, event)
        {
            let target = event.subject.as_ref().map_or(0, |id| id.value);
            let entity = world
                .entities
                .get_mut(&target)
                .ok_or(ReplicaRuntimeError::UnknownEntity)?;
            let bytes = entity
                .components
                .get_mut(&crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID)
                .ok_or(ReplicaRuntimeError::UnknownEntity)?;
            let mut render = crate::runtime::decode_demo_render_state(bytes)
                .ok_or(ReplicaRuntimeError::MalformedBaseline)?;
            render.x_raw = i64::from_le_bytes(event.sanitized_payload[0..8].try_into().unwrap());
            render.y_raw = i64::from_le_bytes(event.sanitized_payload[8..16].try_into().unwrap());
            *bytes = crate::runtime::encode_demo_render_state(render);
        }
    }
    for effect in &injections.external_effects {
        let target = effect.visible_target.as_ref().map_or(0, |id| id.value);
        let entity = world
            .entities
            .get_mut(&target)
            .ok_or(ReplicaRuntimeError::UnknownEntity)?;
        if effect.sanitized_payload.len() >= 44 {
            let marker = effect.sanitized_payload.len() - 44;
            if &effect.sanitized_payload[marker..marker + 4] == b"PROP" {
                entity.components.insert(
                    crate::runtime::DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID,
                    effect.sanitized_payload[marker + 4..].to_vec(),
                );
            }
        }
    }
    // Last: the end-of-tick hero snapshot follows every authority-only settlement
    // (base recovery, item stats), so it supersedes this tick's in-tick rows
    // (CommittedVitals right after damage, PROP effects) for the same hero.
    apply_committed_economy_and_equipment(world, injections)?;
    Ok(())
}

#[cfg(test)]
mod input_scheme_step_tests {
    use super::*;
    use crate::runtime::*;
    use specs::{Builder, Join, WorldExt};
    fn injection(tick: u64) -> StepInjections {
        StepInjections {combat_preferences:Some(crate::game_proto::CombatPreferencesProjection {
            schema_version:1,view_epoch:1,rows:vec![crate::game_proto::CombatPreferencesRow {
                player_id:7,acquisition:0,idle_auto_attack:true,
                input_scheme:Some(crate::game_proto::InputSchemeOwnerState {
                    schema_version:1,scheme:1,hero_content_id:"training_luminary".into(),
                    playing_elapsed_raw:34,lock_after_raw:600*1024,direction_lease_raw:307,
                    last_press_id:1,active_press_id:0,direction_protocol:1,
                    direction_step:Some(crate::game_proto::InputSchemeDirectionStep {
                        tick,scheme:1,direction_x_raw:1024,direction_y_raw:0,press_id:1,navigation_reset:true,attack_reset:false,
                    }),
                }),
            }],
        }),..Default::default()}
    }
    #[test]
    fn input_scheme_frame_staging_skips_reveal_then_replays_direction_to_authority_hash() {
        let mut fix=crate::runtime::native::combat_acquisition::test_support::CombatFixture::legacy();
        fix.owner(7);
        let property=crate::runtime::visibility::encode_disclosed_property(fix.world.read_storage::<CProperty>().get(fix.hero).unwrap());
        let attack=crate::runtime::visibility::canonical_disclosed_json(fix.world.read_storage::<TAttack>().get(fix.hero).unwrap());
        let body=vec![
            (DISCLOSED_HERO_COMPONENT_SCHEMA_ID,crate::runtime::visibility::canonical_disclosed_json(fix.world.read_storage::<Hero>().get(fix.hero).unwrap())),
            (DISCLOSED_FACING_COMPONENT_SCHEMA_ID,crate::runtime::visibility::canonical_disclosed_json(fix.world.read_storage::<Facing>().get(fix.hero).unwrap())),
            (DISCLOSED_TURN_SPEED_COMPONENT_SCHEMA_ID,crate::runtime::visibility::canonical_disclosed_json(fix.world.read_storage::<TurnSpeed>().get(fix.hero).unwrap())),
            (DISCLOSED_COLLISION_RADIUS_COMPONENT_SCHEMA_ID,crate::runtime::visibility::canonical_disclosed_json(fix.world.read_storage::<CollisionRadius>().get(fix.hero).unwrap())),
        ];
        let render=|x| encode_demo_render_state(DemoRenderState {x_raw:x,y_raw:0,team_id:1,kind:1,owner_player_id:7});
        let components=|x| { let mut components=vec![(DEMO_RENDER_COMPONENT_SCHEMA_ID,render(x)),
            (DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID,property.clone()),
            (DISCLOSED_ATTACK_COMPONENT_SCHEMA_ID,attack.clone())];
            components.extend(body.clone());components };
        let allow=secure_replica_component_allowlist();
        let empty=std::collections::BTreeSet::new();
        let canonical=(1_u64<<32)|55;
        let visible=std::collections::BTreeSet::from([canonical]);
        let mut projector=TeamViewProjector::new(1,TeamProjectorConfig {hash_checkpoint_interval_ticks:1,..Default::default()});
        projector.prepare_combat_preferences(injection(1).combat_preferences).unwrap();
        let start=projector.build_team_game_start(1,30,0);
        let mut replica=SelectiveReplicaRuntime::bootstrap_from_team_game_start(&start,allow.clone(),empty.clone()).unwrap();
        let mut stepper=SpecsDisclosedWorldStepper::from_start(&start,allow,empty);
        let graph=ProjectionDependencyGraph::default();
        let reveal=crate::runtime::visibility::VisibilityTransition::Reveal {
            canonical_id:canonical,effective_tick:1,
            baseline:crate::runtime::visibility::encode_disclosed_baseline(&components(0)),
        };
        let first=projector.build_frame_with_inputs(1,1,&visible,vec![reveal],&[],&graph,vec![]).unwrap().frame;
        replica.apply_frame(first.clone(),&mut stepper).unwrap();
        let render_id=*replica.world().entities.keys().next().unwrap();
        // The reveal was staged after the first Specs tick. Import its public
        // baseline for these direct admission checks without advancing time.
        stepper.bootstrap_membership(replica.world()).unwrap();
        let direction_payload=crate::game_proto::PlayerInput {action:Some(crate::game_proto::player_input::Action::Direction(
            crate::game_proto::HeroDirectionInput {schema_version:1,source:None,press_id:1,phase:1,x:1,y:0,sealed_source:0}))};
        let accepted=CanonicalAcceptedInput::from_authoritative_acceptance(1,7,91,crate::runtime::direction_transport::ACTION_KIND,
            canonical,None,direction_payload.encode_to_vec());
        let local=stepper.filtered.entities.0[&render_id].entity;
        let ack=crate::game_proto::TeamAcceptedInput {player_id:7,input_id:91,action_kind:crate::runtime::direction_transport::ACTION_KIND,
            actor:Some(crate::game_proto::ReplicaEntityId {value:render_id}),target:None,
            sanitized_payload:direction_payload.encode_to_vec(),stable_sub_index:0};
        let ack_injection=StepInjections {accepted_inputs:vec![ack],..Default::default()};
        stepper.filtered.world.write_storage::<PlayerOwner>().get_mut(local).unwrap().player_id=8;
        assert!(matches!(stepper.inject_accepted_inputs(&ack_injection),Err(ReplicaRuntimeError::WrongTeam)));
        stepper.filtered.world.write_storage::<PlayerOwner>().get_mut(local).unwrap().player_id=7;
        let hero=stepper.filtered.world.write_storage::<Hero>().remove(local).unwrap();
        assert!(matches!(stepper.inject_accepted_inputs(&ack_injection),Err(ReplicaRuntimeError::WrongTeam)));
        stepper.filtered.world.write_storage::<Hero>().insert(local,hero).unwrap();
        stepper.inject_accepted_inputs(&ack_injection).unwrap();
        let position=|replica:&SelectiveReplicaRuntime| decode_demo_render_state(
            &replica.world().entities[&render_id].components[&DEMO_RENDER_COMPONENT_SCHEMA_ID]).unwrap().x_raw;
        assert_eq!(position(&replica),0,"post-tick reveal must not move a second time");
        assert_eq!(replica.canonical_team_hash().as_slice(),first.post_step.unwrap().hash_checkpoint.unwrap().canonical_team_hash.as_slice());
        // Post-step lease is retired, but this tick still consumed a direction.
        projector.prepare_combat_preferences(injection(2).combat_preferences).unwrap();
        let dt=crate::lockstep_timing::fixed_raw_for_tick_at_fps(2,30);
        let expected=(fix.world.read_storage::<CProperty>().get(fix.hero).unwrap().msd
            *omoba_sim::Fixed64::from_raw(dt)).raw();
        let baselines=std::collections::BTreeMap::from([(canonical,
            crate::runtime::visibility::encode_disclosed_baseline(&components(expected)))]);
        projector.refresh_expected_visible_components(2,&visible,&baselines);
        let next=projector.build_frame_with_inputs(2,2,&visible,vec![],&[],&graph,vec![accepted]).unwrap().frame;
        assert_eq!(next.step.as_ref().unwrap().accepted_inputs.len(),1);
        let mut leaked=next.clone();
        if let Some(crate::game_proto::player_input::Action::Direction(value))=crate::game_proto::PlayerInput::decode(
            leaked.step.as_ref().unwrap().accepted_inputs[0].sanitized_payload.as_slice()).unwrap().action {
            let payload=crate::game_proto::PlayerInput {action:Some(crate::game_proto::player_input::Action::Direction(
                crate::game_proto::HeroDirectionInput {sealed_source:canonical,..value}))};
            leaked.step.as_mut().unwrap().accepted_inputs[0].sanitized_payload=payload.encode_to_vec();
        }
        let before=replica.canonical_team_hash();
        assert!(replica.apply_frame(leaked,&mut stepper).is_err());assert_eq!(replica.canonical_team_hash(),before);
        replica.apply_frame(next.clone(),&mut stepper).unwrap();
        assert_eq!(position(&replica),expected);
        assert!(expected>0);
        assert_eq!(replica.canonical_team_hash().as_slice(),next.post_step.unwrap().hash_checkpoint.unwrap().canonical_team_hash.as_slice());
    }
    /// The owner replica decodes its own accepted cast and rejects it under the
    /// authority's admission rule, keyed by the same input id.
    #[test]
    fn owner_replica_reports_authority_cast_rejection_by_input_id() {
        let mut fix=crate::runtime::native::combat_acquisition::test_support::CombatFixture::legacy();
        fix.owner(7);
        {
            let mut heroes=fix.world.write_storage::<Hero>();let hero=heroes.get_mut(fix.hero).unwrap();
            hero.abilities=vec!["q_probe".into(),"w_probe".into(),"e_probe".into(),"r_probe".into()];
            hero.ability_levels.clear();hero.ability_levels.insert("q_probe".into(),1);
            hero.ability_cooldowns.insert("q_probe".into(),omoba_sim::Fixed64::from_i32(9));
        }
        let property=crate::runtime::visibility::encode_disclosed_property(fix.world.read_storage::<CProperty>().get(fix.hero).unwrap());
        let attack=crate::runtime::visibility::canonical_disclosed_json(fix.world.read_storage::<TAttack>().get(fix.hero).unwrap());
        let hero_json=crate::runtime::visibility::canonical_disclosed_json(fix.world.read_storage::<Hero>().get(fix.hero).unwrap());
        let render=encode_demo_render_state(DemoRenderState {x_raw:0,y_raw:0,team_id:1,kind:1,owner_player_id:7});
        let components=vec![(DEMO_RENDER_COMPONENT_SCHEMA_ID,render),(DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID,property),
            (DISCLOSED_ATTACK_COMPONENT_SCHEMA_ID,attack),(DISCLOSED_HERO_COMPONENT_SCHEMA_ID,hero_json)];
        let allow=secure_replica_component_allowlist();let empty=std::collections::BTreeSet::new();
        let canonical=(1_u64<<32)|55;let visible=std::collections::BTreeSet::from([canonical]);
        let mut projector=TeamViewProjector::new(1,TeamProjectorConfig {hash_checkpoint_interval_ticks:1,..Default::default()});
        let start=projector.build_team_game_start(1,30,0);
        let mut replica=SelectiveReplicaRuntime::bootstrap_from_team_game_start(&start,allow.clone(),empty.clone()).unwrap();
        let mut stepper=SpecsDisclosedWorldStepper::from_start(&start,allow,empty);
        let reveal=crate::runtime::visibility::VisibilityTransition::Reveal {canonical_id:canonical,effective_tick:1,
            baseline:crate::runtime::visibility::encode_disclosed_baseline(&components)};
        let first=projector.build_frame_with_inputs(1,1,&visible,vec![reveal],&[],&ProjectionDependencyGraph::default(),vec![]).unwrap().frame;
        replica.apply_frame(first,&mut stepper).unwrap();
        stepper.bootstrap_membership(replica.world()).unwrap();
        let render_id=*replica.world().entities.keys().next().unwrap();
        let cast=|input_id:u64,slot:u32| {
            let payload=crate::game_proto::PlayerInput {action:Some(crate::game_proto::player_input::Action::CastAbility(
                crate::game_proto::CastAbility {ability_index:slot,..Default::default()}))};
            crate::game_proto::TeamAcceptedInput {player_id:7,input_id,action_kind:3,
                actor:Some(crate::game_proto::ReplicaEntityId {value:render_id}),target:None,
                sanitized_payload:payload.encode_to_vec(),stable_sub_index:0}
        };
        stepper.inject_accepted_inputs(&StepInjections {accepted_inputs:vec![cast(61,3),cast(62,0)],..Default::default()}).unwrap();
        // Two casts at once: the second is held until the first is decided, one tick later.
        for _ in 0..2 {
            crate::comp::run_now::<crate::tick::player_input_tick::Sys>(&stepper.filtered.world);
            crate::runtime::drain_pending_ability_casts(&mut stepper.filtered.world);
        }
        assert_eq!(stepper.take_owner_command_rejections(7),
            vec![(61,crate::runtime::native::command_outcome::NOT_LEARNED),(62,crate::runtime::native::command_outcome::ON_COOLDOWN)]);
        assert!(stepper.take_owner_command_rejections(7).is_empty(),"drained on read");
    }

    #[test]
    fn input_scheme_filtered_mode_reset_and_direction_begin_keep_distinct_attack_policy() {
        for reset in [false,true] {
            let mut fix=crate::runtime::native::combat_acquisition::test_support::CombatFixture::legacy();
            fix.owner(7);fix.filtered();
            fix.world.insert(AttackCancelFxQueue::default());
            fix.world.insert(DeltaTime(omoba_sim::Fixed64::from_raw(34)));
            fix.world.insert(crate::runtime::input_scheme::DirectionalStepPlan::default());
            { let mut attacks=fix.world.write_storage::<TAttack>();let attack=attacks.get_mut(fix.hero).unwrap();
                attack.attack_phase=AttackSequencePhase::Windup;attack.asd_count=omoba_sim::Fixed64::from_raw(-100); }
            let mut input=injection(1);
            input.combat_preferences.as_mut().unwrap().rows[0].input_scheme.as_mut().unwrap().direction_step.as_mut().unwrap().attack_reset=reset;
            install_direction_steps(&mut fix.world,&input,1).unwrap();
            assert_eq!(fix.world.read_resource::<AttackCancelFxQueue>().pending.len(),usize::from(reset));
            if !reset {assert_eq!(fix.world.read_storage::<TAttack>().get(fix.hero).unwrap().asd_count.raw(),-100);}
            crate::comp::run_now::<crate::tick::hero_command_tick::Sys>(&fix.world);
            crate::comp::run_now::<crate::tick::hero_move_tick::Sys>(&fix.world);
            assert_eq!(fix.world.read_storage::<Pos>().get(fix.hero).unwrap().0.x>omoba_sim::Fixed64::ZERO,reset);
        }
    }
    #[test]
    fn input_scheme_filtered_consumer_moves_from_frozen_step_and_expires_by_exact_tick() {
        let mut fix=crate::runtime::native::combat_acquisition::test_support::CombatFixture::legacy();
        fix.owner(7);fix.filtered();fix.command(HeroCommand::HoldPosition);
        fix.world.insert(DeltaTime(omoba_sim::Fixed64::from_raw(34)));
        fix.world.insert(crate::runtime::input_scheme::DirectionalStepPlan::default());
        install_direction_steps(&mut fix.world,&injection(1),1).unwrap();
        assert_eq!(fix.world.read_storage::<HeroCommandQueue>().get(fix.hero).unwrap().active,None);
        crate::comp::run_now::<crate::tick::hero_command_tick::Sys>(&fix.world);
        crate::comp::run_now::<crate::tick::hero_move_tick::Sys>(&fix.world);
        let moved=fix.world.read_storage::<Pos>().get(fix.hero).unwrap().0;
        assert!(moved.x>omoba_sim::Fixed64::ZERO);
        fix.world.write_resource::<Tick>().0=2;
        assert!(install_direction_steps(&mut fix.world,&injection(1),2).is_err());
        assert_eq!(fix.world.read_resource::<crate::runtime::input_scheme::AdmittedDirectionalSteps>().tick,1);
        crate::comp::run_now::<crate::tick::hero_command_tick::Sys>(&fix.world);
        crate::comp::run_now::<crate::tick::hero_move_tick::Sys>(&fix.world);
        assert_eq!(fix.world.read_storage::<Pos>().get(fix.hero).unwrap().0,moved);
        install_direction_steps(&mut fix.world,&StepInjections::default(),2).unwrap();
        assert!(fix.world.read_resource::<crate::runtime::input_scheme::AdmittedDirectionalSteps>().rows.is_empty());
    }
    #[test]
    fn input_scheme_filtered_step_never_creates_missing_bodies_or_accepts_duplicate_owners() {
        for duplicate in [false,true] {
            let mut fix=crate::runtime::native::combat_acquisition::test_support::CombatFixture::legacy();
            fix.owner(7);
            if duplicate {
                fix.world.create_entity().with(Hero::default()).with(PlayerOwner::new(7)).build();
                assert!(install_direction_steps(&mut fix.world,&injection(1),1).is_err());
                assert!(fix.world.try_fetch::<crate::runtime::input_scheme::AdmittedDirectionalSteps>().is_none());
            } else {
                fix.delete(fix.hero);
                install_direction_steps(&mut fix.world,&injection(1),1).unwrap();
                assert!(fix.world.read_resource::<crate::runtime::input_scheme::AdmittedDirectionalSteps>().rows.is_empty());
                assert_eq!((&fix.world.entities()).join().count(),0);
            }
        }
    }
}

#[cfg(test)]
mod committed_actor_state_tests {
    use super::*;
    use crate::runtime::*;
    use crate::game_proto::{ReplicaEntityId, TeamPublicEvent};

    fn world() -> DisclosedReplicaWorld {
        let mut hero = Hero::new("training_luminary".into(), "".into(), "".into());
        hero.abilities = vec!["lumen_bolt".into()];
        let mut property = vec![0; 40];
        property[8..16].copy_from_slice(&(100i64 * 1024).to_be_bytes());
        DisclosedReplicaWorld { entities: BTreeMap::from([(1, ReplicaEntityState {
            replica_id: 1, disclosure_epoch: 1, entity_kind: 1, authority_revision: 1,
            components: BTreeMap::from([
                (DISCLOSED_HERO_COMPONENT_SCHEMA_ID, crate::runtime::visibility::canonical_disclosed_json(&hero)),
                (DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID, property),
                (DISCLOSED_ATTACK_COMPONENT_SCHEMA_ID, crate::runtime::visibility::canonical_disclosed_json(&TAttack::new(
                    omoba_sim::Fixed64::from_i32(45), omoba_sim::Fixed64::ONE,
                    omoba_sim::Fixed64::from_i32(550), omoba_sim::Fixed64::from_i32(1200)))),
            ]),
        })]), ..Default::default() }
    }
    fn event(kind: FactKind, payload: Vec<u8>) -> StepInjections {
        StepInjections { public_events: vec![TeamPublicEvent {
            event_kind: kind as u32, subject: Some(ReplicaEntityId { value: 1 }), sanitized_payload: payload,
            ..Default::default()
        }], ..Default::default() }
    }
    #[test]
    fn disclosed_structure_state_replay_validates_and_is_absolute() {
        let mut world=world();
        world.entities.get_mut(&1).unwrap().components.insert(DISCLOSED_STRUCTURE_COMPONENT_SCHEMA_ID,vec![1,0]);
        for state in [vec![1,1],vec![1,0],vec![2,1],vec![2,0]] {
            let update=event(FactKind::CommittedStructure,state.clone());
            apply_disclosed_events(&mut world,&update).unwrap();
            let once=world.clone();apply_disclosed_events(&mut world,&update).unwrap();
            assert_eq!(world,once);
            assert_eq!(world.entities[&1].components[&DISCLOSED_STRUCTURE_COMPONENT_SCHEMA_ID],state);
        }
        for invalid in [vec![],vec![1],vec![0,1],vec![3,0],vec![1,2],vec![1,1,0]] {
            let before=world.clone();
            assert!(apply_disclosed_events(&mut world,&event(FactKind::CommittedStructure,invalid)).is_err());
            assert_eq!(world,before);
        }
    }

    #[test]
    fn incoming_damage_observation_replay_is_absolute_and_validates_before_write() {
        let mut world=world();
        world.entities.get_mut(&1).unwrap().components.insert(
            DISCLOSED_INCOMING_DAMAGE_COMPONENT_SCHEMA_ID,0i64.to_be_bytes().to_vec());
        for raw in [512i64,-512,-2048,0] {
            let update=event(FactKind::CommittedIncomingDamage,raw.to_le_bytes().to_vec());
            apply_disclosed_events(&mut world,&update).unwrap();
            let once=world.clone();apply_disclosed_events(&mut world,&update).unwrap();
            assert_eq!(world,once);
            assert_eq!(world.entities[&1].components[&DISCLOSED_INCOMING_DAMAGE_COMPONENT_SCHEMA_ID],
                raw.to_be_bytes().to_vec());
        }
        for invalid in [vec![0;7],vec![0;9],i64::MAX.to_le_bytes().to_vec()] {
            let before=world.clone();
            assert!(apply_disclosed_events(&mut world,&event(FactKind::CommittedIncomingDamage,invalid)).is_err());
            assert_eq!(world,before);
        }
    }

    #[test]
    fn buff_visual_state_updates_countdown_empty_and_rejects_missing_baseline() {
        use crate::runtime::buff_visual_state::{BuffVisualState,SCHEMA_ID};
        let mut world=world();let empty=BuffVisualState(vec![]).encode().unwrap();
        world.entities.get_mut(&1).unwrap().components.insert(SCHEMA_ID,empty.clone());
        let id=omoba_template_ids::buff_by_name("slow").unwrap().raw();
        for state in [BuffVisualState(vec![(id,2048)]),BuffVisualState(vec![(id,1024)]),BuffVisualState(vec![])] {
            let bytes=state.encode().unwrap();let update=event(FactKind::OwnerBuffVisual,bytes.clone());
            apply_disclosed_events(&mut world,&update).unwrap();let once=world.clone();
            apply_disclosed_events(&mut world,&update).unwrap();assert_eq!(world,once);
            assert_eq!(world.entities[&1].components[&SCHEMA_ID],bytes);
        }
        let before=world.clone();assert!(apply_disclosed_events(&mut world,&event(FactKind::OwnerBuffVisual,vec![])).is_err());assert_eq!(world,before);
        world.entities.get_mut(&1).unwrap().components.remove(&SCHEMA_ID);
        assert!(apply_disclosed_events(&mut world,&event(FactKind::OwnerBuffVisual,empty)).is_err());
    }

    #[test]
    fn public_channel_duration_updates_are_absolute_and_transactionally_bounded() {
        use crate::runtime::buff_visual_state::{BuffVisualSnapshot,BuffVisualState,SCHEMA_ID};
        let id=omoba_template_ids::buff_by_name("recovery_channel").unwrap().raw();let mut world=world();
        world.entities.get_mut(&1).unwrap().components.insert(SCHEMA_ID,BuffVisualState(vec![]).encode().unwrap());
        for remaining in [1536,1024,0] {
            let state=if remaining==0 {BuffVisualSnapshot {buffs:BuffVisualState(vec![]),channel_totals:vec![]}}
                else {BuffVisualSnapshot {buffs:BuffVisualState(vec![(id,remaining)]),channel_totals:vec![(id,3072)]}};
            let bytes=state.encode().unwrap();let update=event(FactKind::OwnerBuffVisual,bytes.clone());apply_disclosed_events(&mut world,&update).unwrap();
            let once=world.clone();apply_disclosed_events(&mut world,&update).unwrap();assert_eq!(world,once);
            assert_eq!(BuffVisualSnapshot::decode(&world.entities[&1].components[&SCHEMA_ID]),Some(state));
        }
        let mut bad=BuffVisualSnapshot {buffs:BuffVisualState(vec![(id,1536)]),channel_totals:vec![(id,3072)]}.encode().unwrap();
        bad[16..24].copy_from_slice(&1i64.to_le_bytes());let before=world.clone();assert!(apply_disclosed_events(&mut world,&event(FactKind::OwnerBuffVisual,bad)).is_err());assert_eq!(world,before);
    }

    #[test]
    fn combat_relation_updates_are_absolute_and_require_disclosed_capability() {
        use crate::runtime::{DisclosedCombatRelation,encode_disclosed_combat_relation,DISCLOSED_COMBAT_RELATION_COMPONENT_SCHEMA_ID as SCHEMA};
        let mut world=world();
        let state=|alive,attackable|encode_disclosed_combat_relation(DisclosedCombatRelation {
            faction_kind:2,team_id:2,alive,attackable}).unwrap();
        world.entities.get_mut(&1).unwrap().components.insert(SCHEMA,state(true,false));
        for bytes in [state(true,true),state(false,false),state(true,true),state(true,false)] {
            let update=event(FactKind::DisclosedCombatRelation,bytes.clone());
            apply_disclosed_events(&mut world,&update).unwrap();let once=world.clone();
            apply_disclosed_events(&mut world,&update).unwrap();assert_eq!(world,once);
            assert_eq!(world.entities[&1].components[&SCHEMA],bytes);
        }
        for bad in [vec![],vec![1,2,0,0,0,2,1,0],vec![1,2,0,0,0,2,2,1]] {
            let before=world.clone();assert!(apply_disclosed_events(&mut world,&event(FactKind::DisclosedCombatRelation,bad)).is_err());assert_eq!(world,before);
        }
        let bytes=state(true,true);world.entities.get_mut(&1).unwrap().components.remove(&SCHEMA);
        assert!(apply_disclosed_events(&mut world,&event(FactKind::DisclosedCombatRelation,bytes.clone())).is_err());
        world.entities.clear();assert!(apply_disclosed_events(&mut world,&event(FactKind::DisclosedCombatRelation,bytes)).is_err());
    }

    #[test]
    fn public_range_absolute_updates_are_closed_and_require_current_baseline() {
        use crate::runtime::attack_visual_state::{RANGE_SCHEMA_ID as SCHEMA,encode_range,decode_range};
        let mut world=world();world.entities.get_mut(&1).unwrap().components.insert(SCHEMA,encode_range(omoba_sim::Fixed64::ZERO).unwrap());
        for raw in [1,256001,0]{let bytes=encode_range(omoba_sim::Fixed64::from_raw(raw)).unwrap();let update=event(FactKind::DisclosedAttackRange,bytes.clone());apply_disclosed_events(&mut world,&update).unwrap();let once=world.clone();apply_disclosed_events(&mut world,&update).unwrap();assert_eq!(world,once);assert_eq!(decode_range(&world.entities[&1].components[&SCHEMA]).unwrap().raw(),raw);}
        let before=world.clone();assert!(apply_disclosed_events(&mut world,&event(FactKind::DisclosedAttackRange,vec![0;9])).is_err());assert_eq!(world,before);
        world.entities.get_mut(&1).unwrap().components.remove(&SCHEMA);assert!(apply_disclosed_events(&mut world,&event(FactKind::DisclosedAttackRange,encode_range(omoba_sim::Fixed64::ONE).unwrap())).is_err());world.entities.clear();assert!(apply_disclosed_events(&mut world,&event(FactKind::DisclosedAttackRange,encode_range(omoba_sim::Fixed64::ONE).unwrap())).is_err());
    }
    #[test]
    fn attack_visual_state_absolute_updates_require_live_baseline() {
        use crate::runtime::attack_visual_state::{AttackVisualState, SCHEMA_ID};
        let mut world = world();
        let idle = AttackVisualState::default().encode().unwrap();
        world.entities.get_mut(&1).unwrap().components.insert(SCHEMA_ID, idle.clone());
        for state in [AttackVisualState {critical:false, sequence: 9, phase: 1, paused: true, elapsed_raw: 40, duration_raw: 100 },
            AttackVisualState {critical:false, sequence: 9, phase: 2, paused: false, elapsed_raw: 60, duration_raw: 200 }, Default::default()] {
            let bytes = state.encode().unwrap();
            let update = event(FactKind::AttackVisual, bytes.clone());
            apply_disclosed_events(&mut world, &update).unwrap();
            let once = world.clone();
            apply_disclosed_events(&mut world, &update).unwrap();
            assert_eq!(world, once);
            assert_eq!(world.entities[&1].components[&SCHEMA_ID], bytes);
        }
        let before = world.clone();
        assert!(apply_disclosed_events(&mut world, &event(FactKind::AttackVisual, vec![0;25])).is_err());
        assert_eq!(world, before);
        world.entities.get_mut(&1).unwrap().components.remove(&SCHEMA_ID);
        assert!(apply_disclosed_events(&mut world, &event(FactKind::AttackVisual, idle.clone())).is_err());
        world.entities.clear();
        assert!(apply_disclosed_events(&mut world, &event(FactKind::AttackVisual, idle)).is_err());
    }

    /// E541 (demo10 observer-mismatch-after-rebase): a target state gained or lost within a
    /// disclosed life reaches the replica in the step's event; an empty payload removes it.
    #[test]
    fn target_state_and_unit_abilities_follow_the_step_events() {
        use crate::runtime::{DISCLOSED_TARGET_STATE_COMPONENT_SCHEMA_ID as TARGET, encode_disclosed_target_state};
        use crate::runtime::native::unit_abilities::{SCHEMA_ID as ABILITIES, UnitAbilityRow, UnitAbilityState};
        let mut world = world();
        let immune = encode_disclosed_target_state(crate::runtime::TARGET_STATE_MAGIC_IMMUNE).unwrap();
        apply_disclosed_events(&mut world, &event(FactKind::TargetState, immune.clone())).unwrap();
        assert_eq!(world.entities[&1].components.get(&TARGET), Some(&immune), "gained");
        apply_disclosed_events(&mut world, &event(FactKind::TargetState, Vec::new())).unwrap();
        assert!(!world.entities[&1].components.contains_key(&TARGET), "lost");
        let before = world.clone();
        assert!(apply_disclosed_events(&mut world, &event(FactKind::TargetState, vec![1, 9])).is_err());
        assert_eq!(world, before);
        let shown = UnitAbilityState { abilities: vec![UnitAbilityRow { ability: "a36_detonate".into(), level: 1, cooldown_raw: 2048 }] };
        let bytes = crate::runtime::visibility::canonical_disclosed_json(&shown);
        apply_disclosed_events(&mut world, &event(FactKind::UnitAbilities, bytes.clone())).unwrap();
        assert_eq!(world.entities[&1].components.get(&ABILITIES), Some(&bytes));
        assert!(apply_disclosed_events(&mut world, &event(FactKind::UnitAbilities, b"{".to_vec())).is_err());
        apply_disclosed_events(&mut world, &event(FactKind::UnitAbilities, Vec::new())).unwrap();
        assert!(!world.entities[&1].components.contains_key(&ABILITIES));
    }

    #[test]
    fn channel_visual_state_absolute_updates_clear_and_require_live_baseline() {
        use crate::runtime::channel_visual_state::{ChannelVisualState,SCHEMA_ID};
        let mut world=world();
        world.entities.get_mut(&1).unwrap().components.insert(SCHEMA_ID,ChannelVisualState::None.encode());
        for state in [ChannelVisualState::Recall,ChannelVisualState::None,ChannelVisualState::Recall] {
            let update=event(FactKind::ChannelVisual,state.encode());
            apply_disclosed_events(&mut world,&update).unwrap();
            let once=world.clone();apply_disclosed_events(&mut world,&update).unwrap();assert_eq!(world,once);
            assert_eq!(ChannelVisualState::decode(&world.entities[&1].components[&SCHEMA_ID]),Some(state));
        }
        for bad in [b"CVS0\x01".to_vec(),b"CVS1\x02".to_vec(),b"CVS1\x01\0".to_vec()] {
            let before=world.clone();assert!(apply_disclosed_events(&mut world,&event(FactKind::ChannelVisual,bad)).is_err());assert_eq!(world,before);
        }
        world.entities.get_mut(&1).unwrap().components.remove(&SCHEMA_ID);
        assert!(apply_disclosed_events(&mut world,&event(FactKind::ChannelVisual,ChannelVisualState::Recall.encode())).is_err());
        world.entities.clear();
        assert!(apply_disclosed_events(&mut world,&event(FactKind::ChannelVisual,ChannelVisualState::None.encode())).is_err());
    }

    #[test]
    fn committed_state_replay_is_absolute_and_preserves_other_property_fields() {
        let mut world = world();
        let vitals = event(FactKind::CommittedVitals, [40960i64.to_le_bytes(), 102400i64.to_le_bytes()].concat());
        apply_disclosed_events(&mut world, &vitals).unwrap();
        let once = world.clone();
        apply_disclosed_events(&mut world, &vitals).unwrap();
        assert_eq!(once, world);
        let property = &world.entities[&1].components[&DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID];
        assert_eq!(i64::from_be_bytes(property[..8].try_into().unwrap()), 40960);
        assert_eq!(property[16..], [0; 24]);
        let cooldown = event(FactKind::CommittedCooldown, [0u32.to_le_bytes().as_slice(), 7168i64.to_le_bytes().as_slice()].concat());
        apply_disclosed_events(&mut world, &cooldown).unwrap();
        let hero: Hero = serde_json::from_slice(&world.entities[&1].components[&DISCLOSED_HERO_COMPONENT_SCHEMA_ID]).unwrap();
        assert_eq!(hero.get_cooldown("lumen_bolt").raw(), 7168);
    }

    #[test]
    fn mana_projection_filtered_state_is_absolute_and_invalid_payload_is_atomic() {
        use crate::runtime::ability_runtime::{CommittedManaState, ManaPool};
        let mut world = world();
        let state = CommittedManaState(Some(ManaPool::from_raw_state(20, 100, 17).unwrap()));
        let injected = event(FactKind::CommittedMana, state.encode());
        apply_disclosed_events(&mut world, &injected).unwrap();
        let once = world.clone();
        apply_disclosed_events(&mut world, &injected).unwrap();
        assert_eq!(world, once);
        let hero: Hero = serde_json::from_slice(&world.entities[&1].components[&DISCLOSED_HERO_COMPONENT_SCHEMA_ID]).unwrap();
        assert_eq!(hero.mana_pool, state.0);
        assert_eq!(hero.abilities, ["lumen_bolt"]);
        for invalid in [vec![1, 1], vec![1, 0, 0], vec![2, 0]] {
            assert!(apply_disclosed_events(&mut world, &event(FactKind::CommittedMana, invalid)).is_err());
            assert_eq!(world, once);
        }
        apply_disclosed_events(&mut world, &event(FactKind::CommittedMana, CommittedManaState(None).encode())).unwrap();
        let hero: Hero = serde_json::from_slice(&world.entities[&1].components[&DISCLOSED_HERO_COMPONENT_SCHEMA_ID]).unwrap();
        assert!(hero.mana_pool.is_none());
    }
    #[test]
    fn committed_attack_preserves_stats_and_is_idempotent() {
        let mut world = world();
        let injection = event(FactKind::CommittedAttack, [(-306i64).to_le_bytes().as_slice(),
            5u32.to_le_bytes().as_slice(), &[2]].concat());
        apply_disclosed_events(&mut world, &injection).unwrap();
        let once = world.clone();
        apply_disclosed_events(&mut world, &injection).unwrap();
        assert_eq!(once, world);
        let attack: TAttack = serde_json::from_slice(&world.entities[&1].components[&DISCLOSED_ATTACK_COMPONENT_SCHEMA_ID]).unwrap();
        assert_eq!(attack.asd_count.raw(), -306);
        assert_eq!(attack.attack_seq, 5);
        assert_eq!(attack.attack_phase, AttackSequencePhase::Backswing);
        assert_eq!(attack.atk_physic.v, omoba_sim::Fixed64::from_i32(45));
    }
    #[test]
    fn committed_progression_is_idempotent_and_does_not_override_cooldown() {
        let mut world = world();
        apply_disclosed_events(&mut world, &event(FactKind::CommittedCooldown,
            [0u32.to_le_bytes().as_slice(), 7168i64.to_le_bytes().as_slice()].concat())).unwrap();
        let injection = event(FactKind::CommittedProgression,
            [2i32, 25, 120, 1].into_iter().flat_map(i32::to_le_bytes).collect());
        apply_disclosed_events(&mut world, &injection).unwrap();
        let once = world.clone();
        apply_disclosed_events(&mut world, &injection).unwrap();
        assert_eq!(once, world);
        let hero: Hero = serde_json::from_slice(&world.entities[&1].components[&DISCLOSED_HERO_COMPONENT_SCHEMA_ID]).unwrap();
        assert_eq!((hero.level, hero.experience, hero.experience_to_next, hero.skill_points), (2, 25, 120, 1));
        assert_eq!(hero.get_cooldown("lumen_bolt").raw(), 7168);
        assert_eq!(hero.abilities, vec!["lumen_bolt"]);
        for fields in [[0i32, 25, 120, 1], [26, 25, 120, 1], [2, -1, 120, 1], [2, 25, 0, 1], [2, 25, 120, -1]] {
            let before = world.clone();
            assert!(apply_disclosed_events(&mut world, &event(FactKind::CommittedProgression,
                fields.into_iter().flat_map(i32::to_le_bytes).collect())).is_err());
            assert_eq!(world, before);
        }
    }

    /// E401: an opposing hero's swap_abilities reaches the replica: the swapped-in ability takes the
    /// slot and, having no rank, the swapped-out one's; unknown ids change nothing.
    #[test]
    fn committed_ability_slots_follow_the_authoritys_swaps() {
        let mut world=world();
        apply_disclosed_events(&mut world,&event(FactKind::CommittedAbilityRanks,
            [2i32,0,0,0].into_iter().flat_map(i32::to_le_bytes).collect())).unwrap();
        let id=|name:&str|omoba_template_ids::ability_by_name(name).unwrap().raw();
        let slots=|first:u16|event(FactKind::CommittedAbilitySlots,[first,0,0,0].into_iter().flat_map(u16::to_le_bytes).collect());
        apply_disclosed_events(&mut world,&slots(id("lumen_touch"))).unwrap();
        let hero:Hero=serde_json::from_slice(&world.entities[&1].components[&DISCLOSED_HERO_COMPONENT_SCHEMA_ID]).unwrap();
        assert_eq!(hero.abilities,vec!["lumen_touch"]);
        assert_eq!((hero.get_ability_level("lumen_touch"),hero.get_ability_level("lumen_bolt")),(2,2));
        let once=world.clone();
        apply_disclosed_events(&mut world,&slots(id("lumen_touch"))).unwrap();
        assert_eq!(world,once,"idempotent");
        apply_disclosed_events(&mut world,&slots(id("lumen_bolt"))).unwrap();
        let hero:Hero=serde_json::from_slice(&world.entities[&1].components[&DISCLOSED_HERO_COMPONENT_SCHEMA_ID]).unwrap();
        assert_eq!(hero.abilities,vec!["lumen_bolt"],"swapped back");
        let before=world.clone();
        for bad in [slots(u16::MAX),event(FactKind::CommittedAbilitySlots,vec![0;7]),event(FactKind::CommittedAbilitySlots,vec![0;2])] {
            assert!(apply_disclosed_events(&mut world,&bad).is_err());
            assert_eq!(world,before);
        }
    }

    #[test]
    fn a_swap_and_its_ranks_in_one_tick_leave_the_hidden_ability_its_own_rank() {
        // E407: the authority swaps lumen_bolt (rank 2) for lumen_touch (already rank 1) and the
        // tick's facts come ranks (25) before slots (43). The slot's rank is lumen_touch's.
        let mut world=world();
        apply_disclosed_events(&mut world,&event(FactKind::CommittedAbilityRanks,
            [2i32,0,0,0].into_iter().flat_map(i32::to_le_bytes).collect())).unwrap();
        let id=|name:&str|omoba_template_ids::ability_by_name(name).unwrap().raw();
        let mut tick=event(FactKind::CommittedAbilityRanks,[1i32,0,0,0].into_iter().flat_map(i32::to_le_bytes).collect());
        tick.public_events.extend(event(FactKind::CommittedAbilitySlots,
            [id("lumen_touch"),0,0,0].into_iter().flat_map(u16::to_le_bytes).collect()).public_events);
        apply_disclosed_events(&mut world,&tick).unwrap();
        let hero:Hero=serde_json::from_slice(&world.entities[&1].components[&DISCLOSED_HERO_COMPONENT_SCHEMA_ID]).unwrap();
        assert_eq!(hero.abilities,vec!["lumen_touch"]);
        assert_eq!((hero.get_ability_level("lumen_touch"),hero.get_ability_level("lumen_bolt")),(1,2));
    }

    /// E610: a one-level ability swapped in under a rank-2 one (B24's b24_shatter for
    /// b24_earth_prison) takes rank 1, the rank the authority sends for its slot; the hidden one
    /// keeps rank 2.
    #[test]
    fn a_swapped_in_ability_inherits_at_most_its_own_max_level() {
        let mut world=world();
        apply_disclosed_events(&mut world,&event(FactKind::CommittedAbilityRanks,
            [2i32,0,0,0].into_iter().flat_map(i32::to_le_bytes).collect())).unwrap();
        let id=|name:&str|omoba_template_ids::ability_by_name(name).unwrap().raw();
        let mut tick=event(FactKind::CommittedAbilityRanks,[1i32,0,0,0].into_iter().flat_map(i32::to_le_bytes).collect());
        tick.public_events.extend(event(FactKind::CommittedAbilitySlots,
            [id("b24_shatter"),0,0,0].into_iter().flat_map(u16::to_le_bytes).collect()).public_events);
        apply_disclosed_events(&mut world,&tick).unwrap();
        let hero:Hero=serde_json::from_slice(&world.entities[&1].components[&DISCLOSED_HERO_COMPONENT_SCHEMA_ID]).unwrap();
        assert_eq!(hero.abilities,vec!["b24_shatter"]);
        assert_eq!((hero.get_ability_level("b24_shatter"),hero.get_ability_level("lumen_bolt")),(1,2));
        let mut authority=Hero::default();
        authority.inherit_swapped_rank("b24_shatter",2);
        assert_eq!(authority.get_ability_level("b24_shatter"),1,"the authority's swap caps it the same way");
    }

    /// E611: the replica predicted another stolen F ability (C08's pick is random) than the one
    /// the authority's slot names; the replaced grant leaves no rank behind.
    #[test]
    fn a_replaced_granted_slot_leaves_no_rank_behind() {
        let mut world=world();
        let id=|name:&str|omoba_template_ids::ability_by_name(name).unwrap().raw();
        let slots=|fifth:&str|event(FactKind::CommittedAbilitySlots,
            [id("lumen_bolt"),0,0,0,id(fifth)].into_iter().flat_map(u16::to_le_bytes).collect());
        apply_disclosed_events(&mut world,&slots("b29_quake_axe")).unwrap();
        apply_disclosed_events(&mut world,&event(FactKind::CommittedAbilityRanks,
            [2i32,0,0,0,1].into_iter().flat_map(i32::to_le_bytes).collect())).unwrap();
        apply_disclosed_events(&mut world,&slots("b29_ground_slam")).unwrap();
        let hero:Hero=serde_json::from_slice(&world.entities[&1].components[&DISCLOSED_HERO_COMPONENT_SCHEMA_ID]).unwrap();
        assert_eq!(hero.abilities[4],"b29_ground_slam");
        assert!(!hero.ability_levels.contains_key("b29_quake_axe"),"{:?}",hero.ability_levels);
        assert_eq!((hero.get_ability_level("b29_ground_slam"),hero.get_ability_level("lumen_bolt")),(1,2));
    }

    /// E615: a cast that swaps its own ability out (原作 A13 影惑 → 替身) commits that ability's
    /// cooldown by its id past Hero::HIDDEN_ABILITY_SLOT; an unranked id is malformed.
    #[test]
    fn a_cooldown_of_an_ability_no_slot_holds_goes_to_that_ability() {
        let mut world=world();
        apply_disclosed_events(&mut world,&event(FactKind::CommittedAbilityRanks,
            [2i32,0,0,0].into_iter().flat_map(i32::to_le_bytes).collect())).unwrap();
        let id=|name:&str|omoba_template_ids::ability_by_name(name).unwrap().raw();
        let hidden=|name:&str|Hero::HIDDEN_ABILITY_SLOT|u32::from(id(name));
        let cooldown=|slot:u32|event(FactKind::CommittedCooldown,[slot.to_le_bytes().to_vec(),7441i64.to_le_bytes().to_vec()].concat());
        let mut tick=cooldown(hidden("lumen_bolt"));
        tick.public_events.extend(event(FactKind::CommittedAbilitySlots,
            [id("lumen_touch"),0,0,0].into_iter().flat_map(u16::to_le_bytes).collect()).public_events);
        apply_disclosed_events(&mut world,&tick).unwrap();
        let hero:Hero=serde_json::from_slice(&world.entities[&1].components[&DISCLOSED_HERO_COMPONENT_SCHEMA_ID]).unwrap();
        assert_eq!(hero.abilities,vec!["lumen_touch"]);
        assert_eq!((hero.get_cooldown("lumen_bolt").raw(),hero.get_cooldown("lumen_touch").raw()),(7441,0));
        assert_eq!(hero.committed_slot("lumen_bolt"),Some(hidden("lumen_bolt")),"the authority names it the same way");
        assert_eq!(hero.committed_slot("lumen_touch"),Some(0));
        let before=world.clone();
        assert!(apply_disclosed_events(&mut world,&cooldown(hidden("b24_shatter"))).is_err(),"an unranked ability");
        assert_eq!(world,before);
    }

    /// E606: a swap and a cooldown of its slot in one tick (cooldowns 18 sort before slots 43): the
    /// cooldown is the swapped-in ability's, and the hidden one keeps its own (原作 A12T).
    #[test]
    fn a_swap_and_its_slots_cooldown_in_one_tick_go_to_the_swapped_in_ability() {
        let mut world=world();
        let id=|name:&str|omoba_template_ids::ability_by_name(name).unwrap().raw();
        let mut tick=event(FactKind::CommittedCooldown,[0u32.to_le_bytes().to_vec(),7441i64.to_le_bytes().to_vec()].concat());
        tick.public_events.extend(event(FactKind::CommittedAbilitySlots,
            [id("lumen_touch"),0,0,0].into_iter().flat_map(u16::to_le_bytes).collect()).public_events);
        apply_disclosed_events(&mut world,&tick).unwrap();
        let hero:Hero=serde_json::from_slice(&world.entities[&1].components[&DISCLOSED_HERO_COMPONENT_SCHEMA_ID]).unwrap();
        assert_eq!(hero.abilities,vec!["lumen_touch"]);
        assert_eq!(hero.get_cooldown("lumen_touch").raw(),7441);
        assert_eq!(hero.get_cooldown("lumen_bolt").raw(),0,"the hidden ability keeps its own");
    }

    /// E579: an unlearned ability swapped in (no rank on the authority) gets no rank key from a
    /// rank 0 here either, so the replica's hero matches the authority's.
    #[test]
    fn an_unlearned_swapped_in_ability_gets_no_rank_key() {
        let mut world=world();
        let id=|name:&str|omoba_template_ids::ability_by_name(name).unwrap().raw();
        let mut tick=event(FactKind::CommittedAbilityRanks,[0i32,0,0,0].into_iter().flat_map(i32::to_le_bytes).collect());
        tick.public_events.extend(event(FactKind::CommittedAbilitySlots,
            [id("lumen_touch"),0,0,0].into_iter().flat_map(u16::to_le_bytes).collect()).public_events);
        apply_disclosed_events(&mut world,&tick).unwrap();
        let hero:Hero=serde_json::from_slice(&world.entities[&1].components[&DISCLOSED_HERO_COMPONENT_SCHEMA_ID]).unwrap();
        assert_eq!(hero.abilities,vec!["lumen_touch"]);
        assert!(!hero.ability_levels.contains_key("lumen_touch"),"no key the authority does not hold");
    }

    #[test]
    fn committed_unlearned_ranks_are_valid_and_first_learning_does_not_charge_twice() {
        let mut world=world();
        for rank in [0i32,1] {
            apply_disclosed_events(&mut world,&event(FactKind::CommittedAbilityRanks,
                [rank,0,0,0].into_iter().flat_map(i32::to_le_bytes).collect())).unwrap();
            let hero:Hero=serde_json::from_slice(&world.entities[&1].components[&DISCLOSED_HERO_COMPONENT_SCHEMA_ID]).unwrap();
            assert_eq!(hero.get_ability_level("lumen_bolt"),rank);
            assert_eq!(hero.skill_points,0);
        }
    }

    #[test]
    fn committed_ability_ranks_are_absolute_atomic_and_preserve_points_and_cooldowns() {
        let mut world=world();
        apply_disclosed_events(&mut world,&event(FactKind::CommittedCooldown,
            [0u32.to_le_bytes().as_slice(),7168i64.to_le_bytes().as_slice()].concat())).unwrap();
        let ranks=event(FactKind::CommittedAbilityRanks,[2i32,0,0,0].into_iter().flat_map(i32::to_le_bytes).collect());
        apply_disclosed_events(&mut world,&ranks).unwrap();
        let once=world.clone();
        apply_disclosed_events(&mut world,&ranks).unwrap();
        assert_eq!(world,once);
        let hero:Hero=serde_json::from_slice(&world.entities[&1].components[&DISCLOSED_HERO_COMPONENT_SCHEMA_ID]).unwrap();
        assert_eq!(hero.get_ability_level("lumen_bolt"),2);
        assert_eq!(hero.skill_points,0,"rank fact is not a second SP charge");
        assert_eq!(hero.get_cooldown("lumen_bolt").raw(),7168);
        for values in [[-1i32,0,0,0],[5,0,0,0],[2,1,0,0]] {
            let before=world.clone();
            assert!(apply_disclosed_events(&mut world,&event(FactKind::CommittedAbilityRanks,
                values.into_iter().flat_map(i32::to_le_bytes).collect())).is_err());
            assert_eq!(world,before);
        }
        for len in [0,15,17] {
            assert!(apply_disclosed_events(&mut world,&event(FactKind::CommittedAbilityRanks,vec![0;len])).is_err());
            assert_eq!(world,once);
        }
    }

    #[test]
    fn committed_economy_requires_private_capability_and_is_atomic_and_idempotent() {
        use crate::runtime::native::economy_projection::CommittedEconomyState;
        use crate::runtime::*;
        let state = CommittedEconomyState::capture(Gold(500), &Inventory::default(), ItemEffects::default()).unwrap();
        let injection = event(FactKind::CommittedEconomy, state.encode());
        let mut denied = world();
        let before = denied.clone();
        assert!(apply_disclosed_events(&mut denied, &injection).is_err());
        assert_eq!(denied, before, "must not create private state on an enemy");
        let mut owned = world();
        let components = &mut owned.entities.get_mut(&1).unwrap().components;
        components.insert(DISCLOSED_GOLD_COMPONENT_SCHEMA_ID, visibility::canonical_disclosed_json(&Gold(1000)));
        components.insert(DISCLOSED_INVENTORY_COMPONENT_SCHEMA_ID, visibility::canonical_disclosed_json(&Inventory::default()));
        components.insert(DISCLOSED_ITEM_EFFECTS_COMPONENT_SCHEMA_ID, visibility::canonical_disclosed_json(&ItemEffects::default()));
        apply_disclosed_events(&mut owned, &injection).unwrap();
        let once = owned.clone();
        apply_disclosed_events(&mut owned, &injection).unwrap();
        assert_eq!(owned, once, "duplicate settlement must not double charge");
        for case in 0..3 {
            let mut bytes = state.encode();
            match case {
                0 => bytes[4..6].copy_from_slice(&u16::MAX.to_le_bytes()),
                1 => bytes[40..44].copy_from_slice(&f32::NAN.to_bits().to_le_bytes()),
                _ => bytes[..4].copy_from_slice(&(-1i32).to_le_bytes()),
            }
            assert!(apply_disclosed_events(&mut owned, &event(FactKind::CommittedEconomy, bytes)).is_err());
            assert_eq!(owned, once);
        }
    }

    #[test]
    fn committed_equipment_stats_reject_malformed_records_before_writing() {
        for values in [[10, 100, -1, 5, 10], [101, 100, 300, 5, 10], [10, 0, 300, 5, 10], [10, 100, 300, -1, 10]] {
            let mut world = world();
            let before = world.clone();
            let bytes = values.into_iter().flat_map(i64::to_le_bytes).collect();
            assert!(apply_disclosed_events(&mut world, &event(FactKind::CommittedEquipmentStats, bytes)).is_err());
            assert_eq!(world, before);
        }
    }
    #[test]
    fn malformed_state_is_rejected_without_partial_component_mutation() {
        for injection in [
            event(FactKind::CommittedProgression, vec![0; 15]),
            event(FactKind::CommittedAttack, vec![0; 12]),
            event(FactKind::CommittedAttack, vec![3; 13]),
            event(FactKind::CommittedVitals, vec![0; 15]),
            event(FactKind::CommittedVitals, [40i64.to_le_bytes(), (-1i64).to_le_bytes()].concat()),
            event(FactKind::CommittedCooldown, [4u32.to_le_bytes().as_slice(), 7168i64.to_le_bytes().as_slice()].concat()),
            event(FactKind::CommittedCooldown, [0u32.to_le_bytes().as_slice(), (-1i64).to_le_bytes().as_slice()].concat()),
        ] {
            let mut world = world();
            let before = world.clone();
            assert!(apply_disclosed_events(&mut world, &injection).is_err());
            assert_eq!(world, before);
        }
        let mut world = world();
        world.entities.clear();
        assert!(apply_disclosed_events(&mut world, &event(FactKind::CommittedVitals, vec![0; 16])).is_err());
    }
}

#[cfg(test)]
mod canonical_json_tests {
    use crate::runtime::visibility::canonical_disclosed_json;
    use std::collections::{BTreeMap, HashMap};

    #[test]
    fn fixed_step_detail_specs_profile_keeps_world_identical() {
        use crate::runtime::*;
        use specs::WorldExt;
        let start = crate::game_proto::TeamGameStart { tick_rate_hz: 60, ..Default::default() };
        let allow = std::collections::BTreeSet::new();
        let mut plain = SpecsDisclosedWorldStepper::from_start(&start, allow.clone(), allow.clone());
        let mut measured = SpecsDisclosedWorldStepper::from_start(&start, allow.clone(), allow.clone());
        // Tick zero intentionally has zero delta and skips gameplay phases.
        let mut plain_world = DisclosedReplicaWorld { tick: 1, ..Default::default() };
        let mut measured_world = plain_world.clone();
        let injection = StepInjections::default();
        plain.fixed_step(&mut plain_world, &injection, &allow, &allow).unwrap();
        let detail = measured.fixed_step_profiled(&mut measured_world, &injection, &allow, &allow)
            .unwrap().expect("concrete profiled step");
        assert_eq!(plain_world, measured_world);
        assert!(detail.preparation_ns > 0);
        assert!(detail.finalization_ns > 0);
        let dispatcher = detail.dispatcher.expect("concrete dispatcher profile");
        assert_eq!(dispatcher.jobs.unwrap().observed_jobs, 19);
        assert!(dispatcher.residual_ns(detail.phases_ns[DeterministicGameplayPhase::Dispatcher as usize]).is_some());
        assert_eq!(plain.filtered.world.read_resource::<ReplicaPhaseTrace>().0,
            measured.filtered.world.read_resource::<ReplicaPhaseTrace>().0);
        assert!(measured.fixed_step_profiled(&mut measured_world,
            &StepInjections { public_events: vec![crate::game_proto::TeamPublicEvent {
                event_kind: FactKind::MovementPriority as u32,
                sanitized_payload: vec![99], ..Default::default()
            }], ..Default::default() }, &allow, &allow).is_err());
    }

    #[test]
    fn empty_filtered_world_has_combat_registries_without_authority_entities() {
        use crate::runtime::*;
        use specs::{Join, WorldExt};
        let filtered = super::FilteredReplicaWorldBuilder::new(
            std::collections::BTreeSet::new(),
            std::collections::BTreeSet::new(),
        )
        .empty(&crate::game_proto::TeamGameStart::default());
        let _ = filtered.world.read_resource::<TowerTemplateRegistry>();
        let _ = filtered.world.read_resource::<TowerUpgradeRegistry>();
        let _ = filtered.world.read_resource::<AbilityRegistry>();
        assert_eq!(filtered.world.entities().join().count(), 0);
        assert!(filtered.world.try_fetch::<DisclosedAttackabilityGate>().is_some());
    }

    #[test]
    fn disclosed_combat_relation_restores_faction_and_attackability_gate() {
        use crate::runtime::*;
        use specs::WorldExt;
        let start = crate::game_proto::TeamGameStart { tick_rate_hz: 60, global_seed: 7, ..Default::default() };
        let allow = secure_replica_component_allowlist();
        let mut stepper = SpecsDisclosedWorldStepper::from_start(&start, allow, std::collections::BTreeSet::new());
        let render = |team: u32, kind: u8| encode_demo_render_state(DemoRenderState {
            x_raw: 0, y_raw: 0, team_id: team, kind, owner_player_id: 0,
        });
        let mut property = vec![0u8; 40];
        property[..8].copy_from_slice(&(100i64 * 1024).to_be_bytes());
        property[8..16].copy_from_slice(&(100i64 * 1024).to_be_bytes());
        let combat = |kind: u8, team: i32, attackable: bool, alive: bool| {
            encode_disclosed_combat_relation(DisclosedCombatRelation {
                faction_kind: kind, team_id: team, attackable, alive,
            }).unwrap()
        };
        let row = |components: BTreeMap<u32, Vec<u8>>| ReplicaEntityState {
            replica_id: 0, disclosure_epoch: 1, entity_kind: 2, authority_revision: 1, components,
        };
        let legacy = BTreeMap::from([
            (DEMO_RENDER_COMPONENT_SCHEMA_ID, render(2, 2)),
            (DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID, property.clone()),
        ]);
        let mut enemy = legacy.clone();
        enemy.insert(DISCLOSED_COMBAT_RELATION_COMPONENT_SCHEMA_ID, combat(2, 2, true, true));
        let ally = BTreeMap::from([
            (DEMO_RENDER_COMPONENT_SCHEMA_ID, render(1, 2)),
            (DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID, property.clone()),
            (DISCLOSED_COMBAT_RELATION_COMPONENT_SCHEMA_ID, combat(4, 1, true, true)),
        ]);
        let neutral_camp = BTreeMap::from([
            (DEMO_RENDER_COMPONENT_SCHEMA_ID, render(0, 2)),
            (DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID, property.clone()),
            (DISCLOSED_COMBAT_RELATION_COMPONENT_SCHEMA_ID, combat(5, 0, true, true)),
        ]);
        let locked = BTreeMap::from([
            (DEMO_RENDER_COMPONENT_SCHEMA_ID, render(2, 2)),
            (DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID, property.clone()),
            (DISCLOSED_STRUCTURE_COMPONENT_SCHEMA_ID, vec![1, 0]),
        ]);
        let mut stale_attackable = enemy.clone();
        stale_attackable.insert(DISCLOSED_STRUCTURE_COMPONENT_SCHEMA_ID, vec![1, 0]);
        let open = BTreeMap::from([
            (DEMO_RENDER_COMPONENT_SCHEMA_ID, render(0, 2)),
            (DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID, property.clone()),
        ]);
        let mut disclosed = DisclosedReplicaWorld::default();
        for (id, components) in [
            (1u64, legacy),
            (2, enemy),
            (3, ally),
            (4, neutral_camp),
            (5, locked),
            (6, stale_attackable),
            (7, open),
        ] {
            let mut state = row(components);
            state.replica_id = id;
            disclosed.entities.insert(id, state);
        }
        stepper.bootstrap_membership(&disclosed).unwrap();
        let specs_entity = |id: u64| stepper.filtered.entities.0[&id].entity;
        {
            let factions = stepper.filtered.world.read_storage::<Faction>();
            assert_eq!(factions.get(specs_entity(1)).unwrap().faction_id, FactionType::Player);
            assert_eq!(factions.get(specs_entity(2)).unwrap().faction_id, FactionType::Enemy);
            assert_eq!(factions.get(specs_entity(2)).unwrap().team_id, 2);
            assert_eq!(factions.get(specs_entity(3)).unwrap().faction_id, FactionType::Ally);
            assert_eq!(factions.get(specs_entity(4)).unwrap().faction_id, FactionType::HostileNeutral);
            assert_eq!(factions.get(specs_entity(4)).unwrap().team_id, 0);
            assert_eq!(factions.get(specs_entity(7)).unwrap().faction_id, FactionType::Neutral);
        }
        assert!(moba_damage_allowed(&stepper.filtered.world, specs_entity(2)));
        assert!(moba_damage_allowed(&stepper.filtered.world, specs_entity(7)));
        assert!(!moba_damage_allowed(&stepper.filtered.world, specs_entity(5)));
        assert!(!moba_damage_allowed(&stepper.filtered.world, specs_entity(6)));
        {
            // E170: disclosed lane structures are buildings on the replica, other units are not.
            let buildings = stepper.filtered.world.read_storage::<crate::runtime::IsBuilding>();
            assert!(buildings.get(specs_entity(5)).is_some() && buildings.get(specs_entity(6)).is_some());
            for id in [1, 2, 3, 4, 7] { assert!(buildings.get(specs_entity(id)).is_none(), "entity {id}"); }
        }
        disclosed.entities.get_mut(&2).unwrap().components.insert(
            DISCLOSED_COMBAT_RELATION_COMPONENT_SCHEMA_ID, vec![1, 9, 0, 0, 0, 2, 1, 1]);
        assert!(stepper.bootstrap_membership(&disclosed).is_err());
    }

    /// E190: the authority keeps a target of this frame's accepted input disclosed one
    /// frame after it was deleted during the step (input_grace). When this replica's own
    /// step settled the same death, the entity stays deleted (no write into a dead entity,
    /// no resurrection) and the next frame retires it; any other locally deleted entity
    /// that is still disclosed remains a divergence.
    #[test]
    fn graced_input_target_deleted_by_the_replica_step_stays_deleted_until_retired() {
        use crate::runtime::*;
        use specs::{Join, WorldExt};
        let start = crate::game_proto::TeamGameStart { tick_rate_hz: 60, global_seed: 7, ..Default::default() };
        let render = encode_demo_render_state(DemoRenderState { x_raw: 0, y_raw: 0, team_id: 2, kind: 2, owner_player_id: 0 });
        let mut property = vec![0u8; 40];
        property[..8].copy_from_slice(&(100i64 * 1024).to_be_bytes());
        property[8..16].copy_from_slice(&(100i64 * 1024).to_be_bytes());
        let disclosed = || {
            let mut world = DisclosedReplicaWorld::default();
            for id in [1u64, 2] {
                world.entities.insert(id, ReplicaEntityState { replica_id: id, disclosure_epoch: 1, entity_kind: 2, authority_revision: 1,
                    components: BTreeMap::from([(DEMO_RENDER_COMPONENT_SCHEMA_ID, render.clone()),
                        (DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID, property.clone())]) });
            }
            world
        };
        let booted = |world: &DisclosedReplicaWorld| {
            let mut stepper = SpecsDisclosedWorldStepper::from_start(&start, secure_replica_component_allowlist(), std::collections::BTreeSet::new());
            stepper.bootstrap_membership(world).unwrap();
            stepper
        };
        let kill = |stepper: &mut SpecsDisclosedWorldStepper, id: u64| {
            let entity = stepper.filtered.entities.0[&id].entity;
            stepper.filtered.world.delete_entity(entity).unwrap();
            stepper.filtered.world.maintain();
            entity
        };
        let targets = |ids: &[u64]| ids.iter().copied().collect::<std::collections::BTreeSet<u64>>();

        let mut world = disclosed();
        let mut stepper = booted(&world);
        let dead = kill(&mut stepper, 1);
        let alive = stepper.filtered.entities.0[&2].entity;
        let count = |stepper: &SpecsDisclosedWorldStepper| stepper.filtered.world.entities().join().count();
        let before = count(&stepper);
        stepper.synchronize_specs_membership_after_inputs(&world, &targets(&[1])).unwrap();
        assert_eq!(stepper.filtered.entities.0[&1].entity, dead, "the graced row keeps its mapping");
        assert!(!stepper.filtered.world.is_alive(dead), "and is not resurrected");
        assert_eq!(count(&stepper), before, "no new local entity");
        assert!(stepper.filtered.world.read_storage::<CProperty>().get(alive).is_some(), "other rows still synchronize");
        // Next frame: the authority hides it; the mapping retires without a second delete.
        world.entities.remove(&1);
        stepper.synchronize_specs_membership_after_inputs(&world, &targets(&[])).unwrap();
        assert!(!stepper.filtered.entities.0.contains_key(&1));
        assert_eq!(count(&stepper), before);

        // Not a target of this frame's inputs: a local death the authority did not settle.
        let world = disclosed();
        let mut stepper = booted(&world);
        kill(&mut stepper, 2);
        assert!(matches!(stepper.synchronize_specs_membership_after_inputs(&world, &targets(&[1])),
            Err(ReplicaRuntimeError::MalformedBaseline)));
    }

    #[test]
    fn nested_hash_maps_are_encoded_in_key_order() {
        let mut nested = HashMap::new();
        nested.insert("z", 1_u32);
        nested.insert("a", 2_u32);
        let mut root = HashMap::new();
        root.insert("outer", nested);

        let encoded = canonical_disclosed_json(&root);
        assert_eq!(encoded, br#"{"outer":{"a":2,"z":1}}"#);
    }

    #[test]
    fn visible_movement_outcome_updates_specs_position_and_facing() {
        use crate::game_proto::{ReplicaEntityId, TeamPublicEvent};
        use crate::runtime::*;
        use specs::WorldExt;

        let mut projector = TeamViewProjector::new(1, TeamProjectorConfig::default());
        let render = encode_demo_render_state(DemoRenderState {
            x_raw: 0,
            y_raw: 0,
            team_id: 1,
            kind: 1,
            owner_player_id: 1,
        });
        projector
            .build_frame(
                0,
                0,
                &std::collections::BTreeSet::from([7]),
                vec![VisibilityTransition::Reveal {
                    canonical_id: 7,
                    effective_tick: 0,
                    baseline: encode_component_baseline(&[(
                        DEMO_RENDER_COMPONENT_SCHEMA_ID,
                        &render,
                    )]),
                }],
                &[],
                &ProjectionDependencyGraph::default(),
            )
            .unwrap();
        let start = projector.build_team_game_start(1, 120, 9);
        let allow = TeamProjectorConfig::default().component_allowlist;
        let disclosed = SelectiveReplicaRuntime::bootstrap_from_team_game_start(
            &start,
            allow.clone(),
            std::collections::BTreeSet::new(),
        )
        .unwrap();
        let replica_id = *disclosed.world().entities.keys().next().unwrap();
        let mut stepper = SpecsDisclosedWorldStepper::from_start(
            &start,
            allow,
            std::collections::BTreeSet::new(),
        );
        stepper.bootstrap_membership(disclosed.world()).unwrap();
        let mut payload = 123_i64.to_le_bytes().to_vec();
        payload.extend_from_slice(&(-456_i64).to_le_bytes());
        payload.extend_from_slice(&1024_i32.to_le_bytes());
        let injections = StepInjections {
            public_events: vec![TeamPublicEvent {
                event_kind: FactKind::Movement as u32,
                subject: Some(ReplicaEntityId { value: replica_id }),
                sanitized_payload: payload,
                stable_sub_index: 0,
            }],
            ..StepInjections::default()
        };

        super::apply_authoritative_movement_outcomes(&mut stepper, &injections).unwrap();

        let entity = stepper.filtered.entities.0[&replica_id].entity;
        let positions = stepper.filtered.world.read_storage::<Pos>();
        let facings = stepper.filtered.world.read_storage::<Facing>();
        assert_eq!(positions.get(entity).unwrap().0.x.raw(), 123);
        assert_eq!(positions.get(entity).unwrap().0.y.raw(), -456);
        assert_eq!(facings.get(entity).unwrap().0.ticks(), 1024);
        drop((positions, facings));

        // E594: a unit that walked (PreStepMovement) and was then pulled (Movement) the same step
        // ends where the pull put it, though the walk comes after in the step's facts.
        let fact = |kind: FactKind, x: i64| TeamPublicEvent { event_kind: kind as u32, subject: Some(ReplicaEntityId { value: replica_id }),
            sanitized_payload: [x.to_le_bytes(), 0_i64.to_le_bytes()].concat(), stable_sub_index: 0 };
        let injections = StepInjections {
            public_events: vec![fact(FactKind::Movement, 900), fact(FactKind::PreStepMovement, 50)],
            ..StepInjections::default()
        };
        super::apply_authoritative_movement_outcomes(&mut stepper, &injections).unwrap();
        assert_eq!(stepper.filtered.world.read_storage::<Pos>().get(entity).unwrap().0.x.raw(), 900);
        assert!(super::superseded_pre_step(&super::post_step_movers(&injections), &injections.public_events[1]));
        assert!(!super::superseded_pre_step(&super::post_step_movers(&injections), &injections.public_events[0]));
    }
}

#[cfg(test)]
mod worker_pool_ownership {
    use super::SpecsDisclosedWorldStepper;
    use crate::runtime::OwnedEcsPool;
    use specs::{Builder, Join, WorldExt};
    use std::collections::BTreeSet;
    use std::sync::Arc;

    #[test]
    fn rebootstrap_reuses_dispatcher_pool() {
        let start = crate::game_proto::TeamGameStart {
            tick_rate_hz: 60,
            ..Default::default()
        };
        let components = BTreeSet::new();
        let resources = BTreeSet::new();
        let mut stepper =
            SpecsDisclosedWorldStepper::from_start(&start, components.clone(), resources.clone());
        let pool = Arc::clone(stepper.dispatcher.thread_pool());
        let _stale = stepper.filtered.world.create_entity().build();
        let disclosed = crate::runtime::DisclosedReplicaWorld::default();
        stepper
            .rebootstrap(&start, components.clone(), resources, &disclosed)
            .expect("rebootstrap");
        assert!(Arc::ptr_eq(&pool, stepper.dispatcher.thread_pool()));
        let stored = stepper.filtered.world.read_resource::<OwnedEcsPool>();
        assert!(Arc::ptr_eq(&pool, &stored.0));
        assert_eq!(pool.current_num_threads(), stored.0.current_num_threads());
        drop(stored);
        assert_eq!(stepper.filtered.world.entities().join().count(), 0);
        assert_eq!(stepper.filtered.component_allowlist, components);
    }

    fn summoner_hud(team: u32, metric: u64, value: i64) -> crate::game_proto::TeamPublicEvent {
        let mut sanitized_payload = Vec::with_capacity(20);
        sanitized_payload.extend(team.to_le_bytes());
        sanitized_payload.extend(metric.to_le_bytes());
        sanitized_payload.extend(value.to_le_bytes());
        crate::game_proto::TeamPublicEvent {
            event_kind: crate::runtime::FactKind::Hud as u32,
            sanitized_payload,
            ..Default::default()
        }
    }

    fn summoner_stepper(team: u32, player: u32, slot1_cooldown: i64) -> crate::runtime::SpecsDisclosedWorldStepper {
        use crate::runtime::summoner_transport::{
            encode_projected_summoners, ProjectedSummonerPlayer, ProjectedSummonerSlot,
            SUMMONER_PROJECTION_KEY, SUMMONER_PROJECTION_NAMESPACE, SUMMONER_PROJECTION_SCHEMA,
        };
        let start = crate::game_proto::TeamGameStart {
            team_id: team,
            tick_rate_hz: 60,
            team_private_metadata: vec![crate::game_proto::DeterministicMetadata {
                namespace: SUMMONER_PROJECTION_NAMESPACE.into(),
                key: SUMMONER_PROJECTION_KEY.into(),
                schema_version: SUMMONER_PROJECTION_SCHEMA,
                value: encode_projected_summoners(&[ProjectedSummonerPlayer {
                    player_id: player,
                    slots: [
                        ProjectedSummonerSlot { catalog_id: 1, cooldown_raw: 0 },
                        ProjectedSummonerSlot { catalog_id: 2, cooldown_raw: slot1_cooldown },
                    ],
                }]),
            }],
            ..Default::default()
        };
        let allow = std::collections::BTreeSet::new();
        crate::runtime::SpecsDisclosedWorldStepper::from_start(&start, allow.clone(), allow)
    }

    fn step_hud(stepper: &mut crate::runtime::SpecsDisclosedWorldStepper, events: Vec<crate::game_proto::TeamPublicEvent>) {
        use crate::runtime::selective_replica::DisclosedWorldStepper;
        let allow = std::collections::BTreeSet::new();
        let mut world = crate::runtime::DisclosedReplicaWorld { tick: 1, ..Default::default() };
        stepper.fixed_step(&mut world, &crate::runtime::StepInjections {
            public_events: events, ..Default::default()
        }, &allow, &allow).unwrap();
    }

    fn slot1(stepper: &crate::runtime::SpecsDisclosedWorldStepper) -> (u16, i64) {
        let projection = stepper.filtered.world.read_resource::<crate::runtime::summoner_transport::DisclosedSummonerProjection>();
        let slot = projection.players[0].slots[1];
        (slot.catalog_id, slot.cooldown_raw)
    }

    #[test]
    fn disclosed_summoner_projection_refreshes_bootstrap_clock_for_dead_owner() {
        use crate::runtime::native::moba_match::{
            single_lane_player_metric, SINGLE_LANE_ELAPSED_METRIC_ID, SINGLE_LANE_SUMMONER_SLOT1_COOLDOWN,
            SINGLE_LANE_SUMMONER_SLOT1_SPELL,
        };
        use omoba_sim::Fixed64;
        use specs::Join;
        let committed = Fixed64::from_i32(240).raw();
        let mut stepper = summoner_stepper(1, 7, committed);
        assert_eq!(stepper.filtered.world.read_resource::<crate::runtime::summoner_transport::DisclosedSummonerAuthority>().0, 1);
        assert_eq!(slot1(&stepper), (2, committed));
        let decreased = Fixed64::from_i32(230).raw();
        step_hud(&mut stepper, vec![
            summoner_hud(1, single_lane_player_metric(SINGLE_LANE_SUMMONER_SLOT1_SPELL, 7), 2),
            summoner_hud(1, single_lane_player_metric(SINGLE_LANE_SUMMONER_SLOT1_COOLDOWN, 7), decreased),
            summoner_hud(0, SINGLE_LANE_ELAPSED_METRIC_ID, Fixed64::from_i32(1).raw()),
        ]);
        assert_eq!(slot1(&stepper), (2, decreased));
        assert_eq!(stepper.filtered.world.entities().join().count(), 0);
        let later = Fixed64::from_i32(220).raw();
        step_hud(&mut stepper, vec![
            summoner_hud(1, single_lane_player_metric(SINGLE_LANE_SUMMONER_SLOT1_COOLDOWN, 7), later),
        ]);
        assert_eq!(slot1(&stepper), (2, later));
        assert_eq!(stepper.filtered.world.read_resource::<crate::runtime::summoner_transport::DisclosedSummonerProjection>().players.len(), 1);
        assert_eq!(stepper.disclosed_summoners().players[0].slots[1].cooldown_raw, later);
    }

    #[test]
    fn disclosed_summoner_projection_rejects_foreign_unknown_and_malformed_facts() {
        use crate::runtime::native::moba_match::{
            single_lane_player_metric, SINGLE_LANE_SUMMONER_SLOT1_COOLDOWN, SINGLE_LANE_SUMMONER_SLOT1_SPELL,
        };
        use omoba_sim::Fixed64;
        let committed = Fixed64::from_i32(240).raw();
        let mut stepper = summoner_stepper(1, 7, committed);
        let cooldown = single_lane_player_metric(SINGLE_LANE_SUMMONER_SLOT1_COOLDOWN, 7);
        let spell = single_lane_player_metric(SINGLE_LANE_SUMMONER_SLOT1_SPELL, 7);
        for events in [
            vec![summoner_hud(2, cooldown, Fixed64::from_i32(10).raw())],
            vec![summoner_hud(1, single_lane_player_metric(SINGLE_LANE_SUMMONER_SLOT1_COOLDOWN, 8), 0)],
            vec![summoner_hud(1, cooldown, -1)],
            vec![summoner_hud(1, cooldown, committed + 1)],
            vec![summoner_hud(1, spell, 0)],
            vec![
                summoner_hud(1, cooldown, Fixed64::from_i32(10).raw()),
                summoner_hud(1, spell, 99),
            ],
            vec![crate::game_proto::TeamPublicEvent {
                event_kind: crate::runtime::FactKind::Hud as u32,
                sanitized_payload: {
                    let mut bytes = 1_u32.to_le_bytes().to_vec();
                    bytes.extend(cooldown.to_le_bytes());
                    bytes
                },
                ..Default::default()
            }],
        ] {
            step_hud(&mut stepper, events);
            assert_eq!(slot1(&stepper), (2, committed));
            assert_eq!(stepper.filtered.world.read_resource::<crate::runtime::summoner_transport::DisclosedSummonerProjection>().players[0].player_id, 7);
        }
        let mut hostile = summoner_stepper(2, 8, 0);
        step_hud(&mut hostile, vec![
            summoner_hud(1, single_lane_player_metric(SINGLE_LANE_SUMMONER_SLOT1_SPELL, 7), 2),
            summoner_hud(1, cooldown, committed),
        ]);
        let hidden = hostile.filtered.world.read_resource::<crate::runtime::summoner_transport::DisclosedSummonerProjection>();
        assert_eq!(hidden.players.len(), 1);
        assert_eq!(hidden.players[0].player_id, 8);
        assert_eq!(hidden.players[0].slots[1].catalog_id, 2);
        assert_eq!(hidden.players[0].slots[1].cooldown_raw, 0);
        assert!(hidden.players.iter().all(|row| row.player_id != 7));
    }

    #[test]
    fn disclosed_summoner_projection_accepts_atomic_equipment_clock_updates_in_either_order() {
        use crate::runtime::native::moba_match::{
            single_lane_player_metric, SINGLE_LANE_SUMMONER_SLOT1_COOLDOWN,
            SINGLE_LANE_SUMMONER_SLOT1_SPELL,
        };
        let total = omoba_template_ids::summoner_spell_by_name("training_self_heal_v1").unwrap().cooldown.raw();
        let cooldown = single_lane_player_metric(SINGLE_LANE_SUMMONER_SLOT1_COOLDOWN, 7);
        let spell = single_lane_player_metric(SINGLE_LANE_SUMMONER_SLOT1_SPELL, 7);
        for reverse in [false, true] {
            let mut stepper = summoner_stepper(1, 7, total);
            let mut clear = vec![summoner_hud(1, spell, 0), summoner_hud(1, cooldown, 0)];
            if reverse { clear.reverse(); }
            step_hud(&mut stepper, clear);
            assert_eq!(slot1(&stepper), (0, 0));
            let mut equip = vec![summoner_hud(1, spell, 2), summoner_hud(1, cooldown, total)];
            if reverse { equip.reverse(); }
            step_hud(&mut stepper, equip);
            assert_eq!(slot1(&stepper), (2, total));
        }
    }
}
