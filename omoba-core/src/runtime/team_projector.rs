//! Safe per-team projection from committed facts/state into protocol-v2 frames.

use std::borrow::Cow;
use std::collections::{BTreeMap, BTreeSet, VecDeque};

use prost::Message;
use rayon::prelude::*;
use sha2::{Digest, Sha256};

use crate::game_proto::{
    transition, AuthoritativeModePresentation, AuthorityRevision, ComponentRepair,
    DeterministicMetadata, DisclosureEpoch,
    EntityReplace, FilteredTeamSnapshot, ForgetEntity, HideEntity, PostStep, PreStep,
    ReplicaEntityId as ProtoReplicaEntityId, RevealEntity, SanitizedExternalEffect, SnapshotId,
    Step, TeamGameStart, TeamHashCheckpoint, TeamPublicEvent, TeamTickFrame, TeamViewRebase,
    TeamViewRebaseChunk, TeamViewRebaseNotice, Transition, ViewEpoch,
};
use crate::runtime::{
    CanonicalEntityKey, ClassifiedComponentRecord, DisclosureClass, FactAudience,
    MappingVisibility, ObservableFact, OrderedFact, RememberDisposition, TeamIdentityError,
    BaselineChanges, DisclosedBaselines, TeamIdentityState, VisibilityTransition,
};
use crate::runtime::expected_view::{BaselineChange, Held, UnitTable, WATCHED};
use specs::{SystemData, World, WorldExt, Write};

pub const TEAM_FRAME_SCHEMA_VERSION: u32 = 1;
pub const CONTENT_SCHEMA_VERSION: u32 = 1;
/// Bounded production padding policy for full 5v5 maps and authored wave bursts.
/// This is a projector capacity, independent of the KCP stream's framing length.
/// Two thousand units on one field, a thousand of them hit by one cast, take about 150 KiB; the sizes
/// an ordinary match pads to are the same as with a smaller bound.
pub const MAX_PADDED_TEAM_FRAME_BYTES: usize = 256 * 1024;

pub(crate) fn next_tick_after_committed(committed_tick: u64) -> u64 {
    committed_tick.saturating_add(1)
}

pub(crate) fn resume_sequence_after_committed(
    requested_resume: u64,
    committed_frame_sequence: u64,
) -> u64 {
    requested_resume.max(committed_frame_sequence.saturating_add(1))
}

fn evidence_sentinel_metadata(team_id: u32) -> Vec<DeterministicMetadata> {
    let name = match team_id {
        1 => Cow::Borrowed("OMOBA_TEAM_1_SENTINEL_HEX"),
        2 => Cow::Borrowed("OMOBA_TEAM_2_SENTINEL_HEX"),
        _ => Cow::Owned(format!("OMOBA_TEAM_{team_id}_SENTINEL_HEX")),
    };
    let Some(value) = std::env::var(&*name).ok().and_then(|hex| decode_hex_16(&hex)) else {
        return Vec::new();
    };
    vec![
        DeterministicMetadata {
            namespace: "fog-evidence".into(),
            key: "team-sentinel".into(),
            schema_version: 1,
            value: value.to_vec(),
        },
        DeterministicMetadata {
            namespace: "fog-evidence".into(),
            key: "property-pattern".into(),
            schema_version: 1,
            value: Sha256::digest([value.as_slice(), b"property"].concat()).to_vec(),
        },
        DeterministicMetadata {
            namespace: "fog-evidence".into(),
            key: "position-pattern".into(),
            schema_version: 1,
            value: Sha256::digest([value.as_slice(), b"position"].concat()).to_vec(),
        },
    ]
}

fn decode_hex_16(hex: &str) -> Option<[u8; 16]> {
    if hex.len() != 32 {
        return None;
    }
    let mut output = [0; 16];
    for (index, byte) in output.iter_mut().enumerate() {
        *byte = u8::from_str_radix(&hex[index * 2..index * 2 + 2], 16).ok()?;
    }
    Some(output)
}

#[derive(Clone, Debug, Default)]
pub struct ProjectionDependencyGraph {
    pub edges: BTreeMap<u64, BTreeSet<u64>>,
    pub server_only: BTreeSet<u64>,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum ProjectionError {
    Identity(TeamIdentityError),
    ServerOnlyDependency(u64),
    HiddenDependency(u64),
    ServerOnlyComponent(u32),
    EmptyPaddingBuckets,
    FrameTooLarge,
    MalformedDisclosedState,
    MissingProjectionPolicy(String),
    InvalidFog(&'static str),
}

impl From<TeamIdentityError> for ProjectionError {
    fn from(value: TeamIdentityError) -> Self {
        Self::Identity(value)
    }
}

pub fn redact_component_fields(
    components: &[ClassifiedComponentRecord],
    allowlist: &BTreeSet<u32>,
) -> Result<Vec<ClassifiedComponentRecord>, ProjectionError> {
    let mut safe = Vec::new();
    for component in components {
        if component.class == DisclosureClass::ServerOnly {
            return Err(ProjectionError::ServerOnlyComponent(component.schema_id));
        }
        if allowlist.contains(&component.schema_id) {
            safe.push(component.clone());
        }
    }
    safe.sort_by_key(|component| component.schema_id);
    Ok(safe)
}

pub fn disclosed_dependency_closure(
    root: u64,
    visible: &BTreeSet<u64>,
    graph: &ProjectionDependencyGraph,
) -> Result<Vec<u64>, ProjectionError> {
    let mut pending = vec![root];
    let mut visited = BTreeSet::new();
    while let Some(entity) = pending.pop() {
        if !visited.insert(entity) {
            continue;
        }
        if graph.server_only.contains(&entity) {
            return Err(ProjectionError::ServerOnlyDependency(entity));
        }
        if entity != root && !visible.contains(&entity) {
            return Err(ProjectionError::HiddenDependency(entity));
        }
        if let Some(dependencies) = graph.edges.get(&entity) {
            pending.extend(dependencies.iter().rev().copied());
        }
    }
    visited.remove(&root);
    Ok(visited.into_iter().collect())
}

/// Public per-unit states and the event that carries a change of each. A replica keeps what it was
/// last told (its reveal's baseline first) and lets attacks run on, so an unchanged unit costs nothing.
const VISUAL_STATES: [(u32, crate::runtime::FactKind); 5] = [
    (crate::runtime::attack_visual_state::RANGE_SCHEMA_ID, crate::runtime::FactKind::DisclosedAttackRange),
    (crate::runtime::DISCLOSED_COMBAT_RELATION_COMPONENT_SCHEMA_ID, crate::runtime::FactKind::DisclosedCombatRelation),
    (crate::runtime::channel_visual_state::SCHEMA_ID, crate::runtime::FactKind::ChannelVisual),
    (crate::runtime::attack_visual_state::SCHEMA_ID, crate::runtime::FactKind::AttackVisual),
    (crate::runtime::buff_visual_state::SCHEMA_ID, crate::runtime::FactKind::OwnerBuffVisual),
];

/// Components sent every step while a unit holds them (E541).
const STEP_COMPONENTS: [(crate::runtime::FactKind, u32); 3] = [
    (crate::runtime::FactKind::TargetState, crate::runtime::DISCLOSED_TARGET_STATE_COMPONENT_SCHEMA_ID),
    (crate::runtime::FactKind::Shield, crate::runtime::DISCLOSED_SHIELD_COMPONENT_SCHEMA_ID),
    (crate::runtime::FactKind::UnitAbilities, crate::runtime::native::unit_abilities::SCHEMA_ID),
];

/// Records which of them the unit holds now; None: it is not disclosed any more.
fn note_step_components(holders: &mut [BTreeSet<u64>; 3], replica: u64, held: Option<&Held>) {
    for (rows, (_, schema)) in holders.iter_mut().zip(STEP_COMPONENTS) {
        if held.is_some_and(|held| held.get(schema).is_some()) { rows.insert(replica); } else { rows.remove(&replica); }
    }
}

#[derive(Clone, Debug)]
pub struct TeamProjectorConfig {
    pub component_allowlist: BTreeSet<u32>,
    pub size_buckets: Vec<usize>,
    pub mass_reveal_chunk_entities: usize,
    pub rebase_chunks_per_tick: usize,
    pub hash_checkpoint_interval_ticks: u64,
    pub fog_sample_interval_ticks: u64,
}

impl Default for TeamProjectorConfig {
    fn default() -> Self {
        Self {
            component_allowlist: crate::runtime::secure_replica_component_allowlist(),
            size_buckets: (8..=MAX_PADDED_TEAM_FRAME_BYTES.ilog2()).map(|power|1usize<<power).collect(),
            mass_reveal_chunk_entities: 64,
            rebase_chunks_per_tick: 2,
            hash_checkpoint_interval_ticks: 120,
            fog_sample_interval_ticks: 6,
        }
    }
}

#[derive(Clone, Debug)]
pub struct PaddedTeamFrame {
    pub frame: TeamTickFrame,
    pub canonical_bytes: Vec<u8>,
    pub wire_bytes: Vec<u8>,
    pub padding_len: usize,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct SafeMismatchMetadata {
    pub team_id: u32,
    pub replica_tick: u64,
    pub expected_hash_prefix: [u8; 8],
    pub received_hash_prefix: [u8; 8],
    pub disclosed_entity_count: u32,
}

/// One disclosed unit as the replica holds it: disclosure epoch, kind and components. A join's copy
/// ([`DisclosedWorld`]) shares the bytes behind them.
type ExpectedUnit = (u64, u32, Held);const POSE_SCHEMAS: [u32; 2] = [
    crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID,
    crate::runtime::DISCLOSED_FACING_COMPONENT_SCHEMA_ID,
];

// Only retired byte storage crosses ticks. The previous published frame stays
// intact until every team succeeds, including on a projection error.
#[derive(Default)]
struct FrameBuffers {
    canonical: Vec<u8>,
    wire: Vec<u8>,
    padding: Vec<u8>,
}

impl FrameBuffers {
    fn retire(old: PaddedTeamFrame) -> Self {
        fn empty(mut bytes: Vec<u8>) -> Vec<u8> {
            if bytes.capacity() > MAX_PADDED_TEAM_FRAME_BYTES { return Vec::new(); }
            bytes.clear();
            bytes
        }
        Self {
            canonical: empty(old.canonical_bytes),
            wire: empty(old.wire_bytes),
            padding: empty(old.frame.padding),
        }
    }
}

type EncodedFact = (Option<u64>, Option<u64>, Vec<u8>);

// The input index is both the tie breaker for stable wire order and the
// reference back to this tick's facts. No borrowed rows survive a step.
struct StepRow {
    kind: crate::runtime::FactKind,
    subject: Option<ProtoReplicaEntityId>,
    ordinal: u32,
    index: usize,
    encoded: EncodedFact,
}

/// The team stream serves every player. Supply a complete roster at a tick
/// boundary to override individual caps. Replacing it does not erase history.
#[derive(Clone, Debug)]
pub struct RevealLimits {
    pub fallback: u32,
    pub players: BTreeMap<u32, u32>,
}
impl Default for RevealLimits {
    fn default() -> Self { Self { fallback: 50, players: BTreeMap::new() } }
}

#[derive(Default)]
struct RevealGate {
    limits: RevealLimits,
    // Full canonical generation and slot. No coordinates or stale baseline.
    waiting: BTreeSet<u64>,
    shown: VecDeque<(u64, usize)>,
    turn: u32,
    last: Option<u64>,
}

impl TeamProjectionRuntime {
    pub fn set_reveal_limits(&mut self, team: u32, limits: RevealLimits) -> bool {
        if !crate::runtime::SUPPORTED_REPLICA_TEAMS.contains(&team) {
            return false;
        }
        if let Some(projector) = self.projectors.get_mut(&team) {
            projector.gate.limits = limits;
        } else {
            // No projector before bind_match_instance. Keep only the last settings.
            self.initial_reveal_limits.insert(team, limits);
        }
        true
    }
}

impl RevealGate {
    fn select<'a>(
        &mut self, state: &'a crate::runtime::TeamVisibilityState,
        roster: &crate::runtime::MobaMatch,
        view: &crate::runtime::WaveBReadView, baselines: &DisclosedBaselines,
        transitions: &mut Vec<VisibilityTransition>, chunk: usize,
    ) -> Result<Cow<'a, BTreeSet<u64>>, ProjectionError> {
        use crate::runtime::visibility::{
            disclosed_component, decode_demo_render_state, DEMO_RENDER_COMPONENT_SCHEMA_ID,
            DISCLOSED_STRUCTURE_COMPONENT_SCHEMA_ID,
        };
        let tick = view.tick;
        if self.last.is_some_and(|prior| tick <= prior) {
            return Err(ProjectionError::MalformedDisclosedState);
        }
        self.last = Some(tick);
        while self.shown.front().is_some_and(|(at, _)| tick - *at >= crate::lockstep_timing::LOCKSTEP_TPS_U64) {
            self.shown.pop_front();
        }
        transitions.retain(|event| match event {
            VisibilityTransition::Reveal { canonical_id, .. } => {
                self.waiting.insert(*canonical_id);
                false
            }
            // No client identity was minted for this visibility interval.
            VisibilityTransition::Hide { canonical_id, .. } => !self.waiting.remove(canonical_id),
        });
        let current = &state.index.current;
        self.waiting.retain(|id| current.contains(id));
        if self.waiting.is_empty() { return Ok(Cow::Borrowed(current)); }

        let mut members = BTreeMap::new();
        let policy = &self.limits;
        let mut cap = None;
        for slot in &roster.heroes {
            if roster.config.teams.get(slot.side).copied() != Some(state.team) { continue; }
            let value = policy.players.get(&slot.player_id).copied().unwrap_or(policy.fallback);
            cap = Some(cap.map_or(value, |previous: u32| previous.min(value)));
            if let Some(entity) = slot.entity {
                members.insert(crate::runtime::canonical_entity_id(entity), slot.player_id);
            }
        }
        let cap = cap.unwrap_or(policy.fallback) as usize;
        let mut anchors = BTreeMap::new();
        let mut map = Vec::new();
        let mut units = Vec::new();
        for entity in view.entities.iter() {
            let id = entity.canonical_id;
            let queued = self.waiting.contains(&id);
            if (!queued && entity.team != state.team) || !state.sighted.contains(&id) { continue; }
            let base = &entity.disclosed_baseline;
            let hero = disclosed_component(base, DEMO_RENDER_COMPONENT_SCHEMA_ID)
                .and_then(decode_demo_render_state).filter(|row| row.kind == 1);
            if let Some(row) = hero.as_ref().filter(|row| entity.team == state.team
                && row.team_id == state.team && row.owner_player_id != 0
                && members.get(&id) == Some(&row.owner_player_id)) {
                anchors.entry(row.owner_player_id).or_insert(entity.position);
            }
            if !queued || baselines.get(&id).is_none() { continue; }
            if disclosed_component(base, DISCLOSED_STRUCTURE_COMPONENT_SCHEMA_ID).is_some() {
                map.push(id);
            } else {
                // Unknown kinds and summons count until reconstruction is proven.
                units.push((id, entity.position));
            }
        }
        let used = self.shown.iter().map(|(_, count)| count).sum::<usize>();
        map.truncate(chunk);
        let take = cap.saturating_sub(used).min(chunk - map.len()).min(units.len());
        let mut selected = map;
        if take == units.len() || anchors.is_empty() {
            selected.extend(units.iter().take(take).map(|item| item.0));
        } else if take != 0 {
            // One sorted prefix per owner suffices: before the last pick at
            // most take-1 entries of any prefix can have been claimed.
            let mut orders = Vec::with_capacity(anchors.len());
            for (owner, origin) in anchors {
                let mut rank: Vec<_> = units.iter().map(|(id, point)| {
                    let dx = origin.x.raw().abs_diff(point.x.raw()) as u128;
                    let dy = origin.y.raw().abs_diff(point.y.raw()) as u128;
                    let (low, carry) = (dx * dx).overflowing_add(dy * dy);
                    (carry, low, *id)
                }).collect();
                rank.select_nth_unstable(take);
                rank.truncate(take);
                rank.sort_unstable();
                orders.push((owner, rank.into_iter()));
            }
            let mut at = orders.partition_point(|(owner, _)| *owner <= self.turn) % orders.len();
            let mut picked = BTreeSet::new();
            for _ in 0..take {
                let (owner, order) = &mut orders[at];
                let (_, _, id) = order.find(|(_, _, id)| !picked.contains(id))
                    .ok_or(ProjectionError::MalformedDisclosedState)?;
                picked.insert(id);
                self.turn = *owner;
                at = (at + 1) % orders.len();
            }
            selected.extend(picked);
        }
        if take > 0 { self.shown.push_back((tick, take)); }
        for id in selected {
            self.waiting.remove(&id);
            let baseline = baselines.get(&id).ok_or(ProjectionError::MalformedDisclosedState)?;
            transitions.push(VisibilityTransition::Reveal {
                canonical_id: id, effective_tick: tick, baseline: baseline.to_vec(),
            });
        }
        transitions.sort_unstable_by_key(|event| match event {
            VisibilityTransition::Hide { canonical_id, .. } |
            VisibilityTransition::Reveal { canonical_id, .. } => *canonical_id,
        });
        Ok(if self.waiting.is_empty() { Cow::Borrowed(current) }
            else { Cow::Owned(current.difference(&self.waiting).copied().collect()) })
    }
}


pub struct TeamViewProjector {
    gate: RevealGate,
    match_instance_id: [u8; 16],
    step_rows: Vec<StepRow>,
    step_cues: Vec<(u64, crate::runtime::presentation_cue::CueEnd)>,
    team_id: u32,
    sequence: u64,
    view_epoch: u64,
    authority_revision: u64,
    frame_buffers: FrameBuffers,
    identity: TeamIdentityState,
    config: TeamProjectorConfig,
    pending_reveals: VecDeque<VisibilityTransition>,
    flight_cues: FlightCues,
    pending_rebase_chunks: VecDeque<Vec<u8>>,
    hash_entities: UnitTable,
    /// This team's own units that left in this frame's pre-step and sent a cue as they went.
    own_leavers: BTreeSet<u64>,
    /// Units that died in this team's sight this step, by the identity it had of them: the hit
    /// that killed one is still told.
    fallen: Vec<(u64, u64)>,
    /// Still disclosed this frame but deleted during the step (input grace, E175): no baseline
    /// describes it, so its expected pose follows the movement facts the replica gets.
    graced_deleted: BTreeSet<u64>,
    frozen_pose: Vec<u64>,
    pending_component_repairs: VecDeque<ComponentRepair>,
    pending_entity_replaces: VecDeque<EntityReplace>,
    pending_rebase_notice: Option<TeamViewRebaseNotice>,
    next_snapshot_ordinal: u64,
    fog_grid: Option<crate::runtime::fog_grid::AuthorityFogGrid>,
    pending_fog_event: Option<TeamPublicEvent>,
    /// This tick's committed view: a cast's ground-point target is projected on the team's vision.
    point_view: Option<std::sync::Arc<crate::runtime::visibility::WaveBReadView>>,
    /// Public states of units the replica already holds that this step changed otherwise than by time
    /// (schema, replica id): only these are sent (`VISUAL_STATES`).
    changed_visuals: Vec<(u32, u64, Vec<u8>)>,
    /// The Wave B the expected view was last brought up to (`BaselineChanges::serial`).
    refreshed: Option<u64>,
    /// `TeamInputValidationView::serial` of the last update, and whether that one had graced units.
    validated: u64,
    validated_graced: bool,
    /// Units whose expected attack runs on by itself, and units the last frame revealed: looked at
    /// next time whether or not their baseline changed.
    running: Vec<u64>,
    fresh: Vec<u64>,
    /// The match time this step covers, as its public clock fact tells the replica.
    step_delta_raw: Option<i64>,
    /// This frame's runtime facts per replica id, already in the team form (runtime_fact_state).
    runtime_facts: BTreeMap<u64, Vec<u8>>,
    /// Replica ids whose step-changing component (target state, unit abilities) the last step
    /// sent, per event kind: the step it goes away sends one empty event (E541).
    shown_step_components: BTreeMap<u32, BTreeSet<u64>>,
    /// Replica ids that hold each of those components now, in `STEP_COMPONENTS` order.
    step_holders: [BTreeSet<u64>; 3],
    prepared_mode: Option<AuthoritativeModePresentation>,
    /// M3' ② script DLLs the authority swapped before this tick (dev hot reload).
    pending_script_swaps: Vec<crate::game_proto::ScriptModuleSwap>,
    combat_preferences: Option<crate::game_proto::CombatPreferencesProjection>,
    /// Last step's owner-undo hash material. Empty before the first frame and
    /// whenever that step had no owner-undo fact. The next bootstrap and rebase
    /// carry this vector; they do not recompute it from private ledger state.
    retained_owner_undo_material: Vec<u8>,
    /// Recent checkpoint views as cheap per-component digests, so an observer
    /// mismatch can name the diverging (entity, schema) instead of a bare hash.
    expected_digests: std::collections::VecDeque<(u64, std::sync::Arc<std::sync::OnceLock<Vec<ComponentDigestRow>>>)>,
    /// Full expected components of the last few checkpoints, for mismatch diagnostics.
    expected_snapshots: std::collections::VecDeque<(u64, DisclosedWorld)>,
}

#[derive(Default)]
pub struct TeamProjectionRuntime {
    initial_reveal_limits: BTreeMap<u32, RevealLimits>,
    match_instance_id: [u8; 16],
    projectors: BTreeMap<u32, TeamViewProjector>,
    pub latest_frames: BTreeMap<u32, PaddedTeamFrame>,
    pub dependency_graph: ProjectionDependencyGraph,
    pub pending_filtered_rebases: BTreeMap<u32, (u64, u64)>,
    pub safe_terminations: Vec<crate::runtime::SafeTerminationDiagnostic>,
    pub latest_rebases: BTreeMap<u32, RecoveryRebaseBundle>,
    pending_rebase_outbound: BTreeMap<u32, PendingRebaseOutbound>,
    pub pending_accepted_inputs: Vec<CanonicalAcceptedInput>,
    /// Wall-clock ns of the latest projection per team (diagnostics only).
    pub last_projection_ns: BTreeMap<u32, u128>,
}

impl TeamProjectionRuntime {
    /// 必須在第一次投影前綁定，重接或重建不換局。
    pub fn bind_match_instance(&mut self, id: [u8; 16]) {
        assert_ne!(id, [0; 16]);
        assert!(self.match_instance_id == id || (self.match_instance_id == [0; 16] && self.projectors.is_empty()));
        self.match_instance_id = id;
    }

    /// Current team disclosure and view epoch. The caller must not keep this
    /// borrow across a later mutable world fetch.
    pub fn communication_disclosure(&self, team_id: u32) -> Option<(&TeamIdentityState, u64)> {
        self.projectors.get(&team_id).map(|projector| (&projector.identity, projector.view_epoch))
    }

    /// Gameplay input fog rule shared by authority admission and projection:
    /// an input may name only an entity its team's replica can resolve. A team
    /// without a projector (non-selective modes) keeps every target.
    pub fn target_disclosed(&self, team_id: u32, canonical: u64) -> bool {
        self.projectors.get(&team_id).map_or(true, |projector| replica_proto(&projector.identity, canonical).is_some())
    }

    /// The id `team_id`'s replica knows this unit by, while it is disclosed to that team.
    pub fn replica_id(&self, team_id: u32, canonical: u64) -> Option<u64> {
        self.projectors.get(&team_id).and_then(|projector| replica_proto(&projector.identity, canonical)).map(|id| id.value)
    }

    /// Full admission fog rule: the target must be disclosed to the team's
    /// replica and actually sighted at the latest wave B (not merely kept by
    /// a previous tick's input grace).
    pub fn input_target_admissible(&self, visibility: &crate::runtime::TeamVisibilityRuntime, team_id: u32, canonical: u64) -> bool {
        self.target_disclosed(team_id, canonical)
            && visibility.teams.get(&team_id).map_or(true, |state| state.sighted.contains(&canonical))
    }

    /// Owned copies so the authority drain can release this borrow before admission.
    pub fn communication_disclosures(&self) -> Vec<(u32, u64, TeamIdentityState)> {
        self.projectors.iter().map(|(team_id, projector)| (*team_id, projector.view_epoch, projector.identity.clone())).collect()
    }
}

/// Server input acceptance shared by omb and replica parity harnesses: the
/// action kind and named target of one input. The target and other host-local
/// identities are stripped from the payload replicas receive. `None` refuses
/// the input (an unsealed client payload).
pub fn sanitize_accepted_action(
    action: &mut crate::game_proto::player_input::Action,
) -> Option<(u32, Option<u32>, Option<u32>)> {
    use crate::game_proto::player_input::Action;
    Some(match action {
        Action::SummonCommand(_) => return None, // unsealed client payload
        Action::OwnedSummonOrder(value) => {
            let (_,summon)=crate::runtime::summon_transport::validate_authority(value).ok()?;
            let id=summon as u32;let generation=(summon>>32)as u32;
            crate::runtime::summon_transport::redact(value).ok()?;
            (crate::runtime::summon_transport::ACTION_KIND,Some(id),Some(generation))
        }
        Action::Stop(_) => (21, None, None),
        Action::ShowcaseResetHero(_) => (31, None, None),
        Action::Cheat(_) => (crate::runtime::native::cheats::ACTION_KIND, None, None),
        Action::HoldPosition(_) => (20, None, None),
        Action::Recall(_) => (19, None, None),
        Action::NoOp(_) => (1, None, None),
        Action::MoveTo(_) => (2, None, None),
        Action::AttackTarget(value) => {
            let id = value.target_id;
            value.target_id = 0;
            (3, Some(id), None)
        }
        Action::CastAbility(value) => {
            let id = value.target_entity.take();
            (4, id, None)
        }
        Action::TowerPlace(_) => (5, None, None),
        Action::TowerUpgrade(value) => {
            let id = value.tower_entity_id;
            value.tower_entity_id = 0;
            (6, Some(id), None)
        }
        Action::TowerSell(value) => {
            let id = value.tower_entity_id;
            value.tower_entity_id = 0;
            (7, Some(id), None)
        }
        Action::ItemUse(value) => {
            let id = value.target_entity.take();
            let generation = value.target_generation.take();
            value.owner_entity = None;
            value.owner_generation = None;
            (8, id, generation)
        }
        Action::StartRound(_) => (9, None, None),
        Action::ItemBuy(_) => (17, None, None),
        Action::ItemSell(_) => (18, None, None),
        Action::ShopUndo(_) => (crate::runtime::shop_undo_wire::SHOP_UNDO_ACTION_KIND, None, None),
        Action::UpgradeAbility(_) => (10, None, None),
        Action::AttackMove(_) => (11, None, None),
        Action::SetTowerTargetPriority(value) => {
            let id = value.tower_entity_id;
            value.tower_entity_id = 0;
            (12, Some(id), None)
        }
        Action::TogglePause(_) => (13, None, None),
        Action::ToggleGameSpeed(_) => (14, None, None),
        Action::DebugSpawnCreep(_) => (15, None, None),
        Action::TowerAbilityCast(value) => {
            let id = value.tower_entity_id;
            value.tower_entity_id = 0;
            (16, Some(id), None)
        }
        Action::SummonerCast(_) => (22, None, None),
        Action::WardPlacement(_) => (25, None, None),
        Action::CombatPreferences(_) => (26, None, None),
        Action::InputScheme(_) => (27, None, None),
        Action::Direction(value) => {
            value.source=None;value.sealed_source=0;
            (crate::runtime::direction_transport::ACTION_KIND,None,None)
        }
    })
}

/// Canonical id of an accepted input's named target. An explicit generation is
/// the exact life (a dead life is not replaced by the recycled index); without
/// one the current index is used. The outer `None` refuses the whole input.
pub fn resolve_accepted_target(world: &specs::World, index: Option<u32>, generation: Option<u32>) -> Option<Option<u64>> {
    use specs::WorldExt;
    let entities = world.entities();
    let target = match (index, generation) {
        (Some(id), Some(generation)) => i32::try_from(generation).ok().filter(|gen| *gen > 0).and_then(|gen| {
            let entity = specs::world::Entity::new(id, specs::world::Generation::new(gen));
            entities.is_alive(entity).then(|| crate::runtime::canonical_entity_id(entity))
        }),
        (Some(id), None) => {
            let entity = entities.entity(id);
            entities.is_alive(entity).then(|| crate::runtime::canonical_entity_id(entity))
        }
        (None, _) => None,
    };
    if (index.is_some() || generation.is_some()) && target.is_none() { return None; }
    Some(target)
}

#[derive(Clone, Debug)]
pub struct CanonicalAcceptedInput {
    pub team_id: u32,
    pub player_id: u32,
    pub input_id: u64,
    pub action_kind: u32,
    pub actor_canonical_id: u64,
    pub target_canonical_id: Option<u64>,
    pub sanitized_payload: Vec<u8>,
}

impl CanonicalAcceptedInput {
    pub fn from_authoritative_acceptance(
        team_id: u32,
        player_id: u32,
        stable_order: u64,
        action_kind: u32,
        actor_canonical_id: u64,
        target_canonical_id: Option<u64>,
        sanitized_payload: Vec<u8>,
    ) -> Self {
        Self {
            team_id,
            player_id,
            input_id: stable_order,
            action_kind,
            actor_canonical_id,
            target_canonical_id,
            sanitized_payload,
        }
    }
}

#[derive(Clone, Debug)]
pub struct RecoveryRebaseBundle {
    pub chunks: Vec<TeamViewRebaseChunk>,
    pub manifest: TeamViewRebase,
}

#[derive(Clone, Debug)]
struct PendingRebaseOutbound {
    chunks: VecDeque<Vec<u8>>,
    manifest: Option<Vec<u8>>,
}

impl TeamProjectionRuntime {
    pub fn take_rate_limited_rebase_outbound(
        &mut self,
    ) -> Vec<(u32, Vec<Vec<u8>>, Option<Vec<u8>>)> {
        let teams: Vec<_> = self.pending_rebase_outbound.keys().copied().collect();
        let mut result = Vec::new();
        for team_id in teams {
            let limit = self.projectors.get(&team_id).map_or(1, |projector| {
                projector.config.rebase_chunks_per_tick.max(1)
            });
            let pending = self
                .pending_rebase_outbound
                .get_mut(&team_id)
                .expect("known pending rebase");
            let chunks = (0..limit)
                .filter_map(|_| pending.chunks.pop_front())
                .collect::<Vec<_>>();
            let manifest = pending
                .chunks
                .is_empty()
                .then(|| pending.manifest.take())
                .flatten();
            let finished = pending.chunks.is_empty() && pending.manifest.is_none();
            result.push((team_id, chunks, manifest));
            if finished {
                self.pending_rebase_outbound.remove(&team_id);
            }
        }
        result
    }
    pub fn apply_recovery_actions(
        &mut self,
        coordinator: &mut crate::runtime::AuthorityRepairCoordinator,
    ) {
        let teams: Vec<_> = self.projectors.keys().copied().collect();
        for team in teams {
            for action in coordinator.drain_actions(team) {
                match action {
                    crate::runtime::RecoveryAction::ComponentRepair { repair, .. } => {
                        if let Some(projector) = self.projectors.get_mut(&team) {
                            projector.enqueue_component_repair(repair);
                        }
                    }
                    crate::runtime::RecoveryAction::EntityReplace(replace) => {
                        if let Some(projector) = self.projectors.get_mut(&team) {
                            projector.enqueue_entity_replace(replace);
                        }
                    }
                    crate::runtime::RecoveryAction::FilteredRebase {
                        resume_sequence,
                        view_epoch,
                        ..
                    } => {
                        self.pending_filtered_rebases
                            .insert(team, (resume_sequence, view_epoch));
                    }
                    crate::runtime::RecoveryAction::SafeTerminate(diagnostic) => {
                        self.safe_terminations.push(diagnostic)
                    }
                }
            }
        }
    }

    pub fn build_team_bootstraps(
        &mut self,
        server_tick: u64,
        tick_rate_hz: u32,
        global_seed: u64,
    ) -> BTreeMap<u32, TeamGameStart> {
        self.projectors
            .iter_mut()
            .map(|(team, projector)| {
                (
                    *team,
                    projector.build_team_game_start(server_tick, tick_rate_hz, global_seed),
                )
            })
            .collect()
    }

    /// [`Self::build_team_bootstraps`] with each world still to be sealed into its start.
    pub fn build_open_team_bootstraps(&mut self, server_tick: u64, tick_rate_hz: u32, global_seed: u64)
        -> BTreeMap<u32, (TeamGameStart, DisclosedWorld)> {
        self.projectors.iter_mut().map(|(team, projector)| (*team, projector.build_open_team_game_start(server_tick, tick_rate_hz, global_seed))).collect()
    }

    /// Brings the input validators' view of this tick's disclosure up to date. Only the mappings that
    /// changed since the last call are written; a snapshot this runtime did not update last is
    /// written whole.
    pub fn update_input_validation_snapshot(&mut self, visibility: &crate::runtime::TeamVisibilityRuntime,
        snapshot: &mut crate::runtime::SecureInputValidationSnapshot) {
        snapshot.teams.retain(|team, _| self.projectors.contains_key(team) && visibility.teams.contains_key(team));
        for (team_id, projector) in &mut self.projectors {
            let Some(team_visibility) = visibility.teams.get(team_id) else { continue };
            let view = snapshot.teams.entry(*team_id).or_default();
            let touched = projector.identity.take_touched();
            // A unit grace keeps for a frame has no owner any more.
            let graced = !team_visibility.deleted_in_grace.is_empty();
            let whole = view.serial != projector.validated || projector.validated == 0 || visibility.baseline_changes.owners
                || graced || std::mem::replace(&mut projector.validated_graced, graced);
            projector.validated = projector.validated.wrapping_add(1).max(1);
            view.serial = projector.validated;
            view.view_epoch = projector.view_epoch;
            team_visibility.history.update(&mut view.visible_by_tick);
            let record = |canonical: CanonicalEntityKey, mapping: &crate::runtime::TeamEntityMapping| {
                let canonical_id = (u64::from(canonical.generation) << 32) | u64::from(canonical.id);
                crate::runtime::ReplicaValidationRecord { canonical_id, disclosure_epoch: mapping.disclosure_epoch,
                    owner_team: visibility.owner_team(canonical_id) }
            };
            if whole {
                view.replicas = projector.identity.disclosed_mappings().into_iter()
                    .map(|(canonical, mapping)| (mapping.replica_id.get(), record(canonical, &mapping))).collect();
                continue;
            }
            for (canonical, replica) in touched {
                match projector.identity.replica_for(canonical).filter(|mapping| mapping.replica_id == replica && mapping.visibility == MappingVisibility::Disclosed) {
                    Some(mapping) => { view.replicas.insert(replica.get(), record(canonical, &mapping)); }
                    None => { view.replicas.remove(&replica.get()); }
                }
            }
        }
    }
}

pub fn run_team_projection_after_wave_b(
    world: &mut World,
    server_tick: u64,
) -> Result<(), ProjectionError> {
    let lap = crate::runtime::span_probe::span("tp.head");
    let world: &World = world;
    let visibility = world.read_resource::<crate::runtime::TeamVisibilityRuntime>();
    let visibility: &crate::runtime::TeamVisibilityRuntime = &visibility;
    let committed = world.read_resource::<crate::runtime::CommittedProjectionBatch>();
    let committed: &crate::runtime::CommittedProjectionBatch = &committed;
    if !committed.barrier_reached {
        return Ok(());
    }
    let (settlements, undo_settlements) = {
        let mut queue = world.write_resource::<crate::runtime::PendingItemUseQueue>();
        (
            std::mem::take(&mut queue.settlements),
            std::mem::take(&mut queue.undo_settlements),
        )
    };
    // Read the authority roster before the mutable projection borrow. An empty
    // decode, or no MOBA match, leaves the manifest field empty.
    let authoritative_game_mode = world
        .try_fetch::<crate::runtime::native::comp::GameMode>()
        .map(|mode| *mode);
    // M3' ②: the swaps the authority applied before this tick, announced in every team frame.
    let script_swaps = world
        .try_fetch::<crate::scripting::loader::ScriptSwapsThisTick>()
        .map(|swaps| swaps.0.clone())
        .unwrap_or_default();
    let match_ref = world.try_fetch::<crate::runtime::MobaMatch>();
    let match_state = match_ref.as_deref();
    let admitted_summoners = world.try_fetch::<crate::runtime::MobaMatch>().map(|state| {
        let mut rows = BTreeMap::new();
        for team in state.config.teams {
            let bytes = crate::runtime::project_team_summoners(&state, team);
            if crate::runtime::summoner_transport::decode_projected_summoners(&bytes)
                .is_some_and(|decoded| !decoded.is_empty())
            {
                rows.insert(team, bytes);
            }
        }
        rows
    }).unwrap_or_default();
    let (mut runtime, mut coordinator) = <(
        Write<TeamProjectionRuntime>,
        Write<crate::runtime::AuthorityRepairCoordinator>,
    )>::fetch(world);
    runtime.apply_recovery_actions(&mut coordinator);
    let runtime: &mut TeamProjectionRuntime = &mut runtime;
    let mut frames = BTreeMap::new();
    let instance = runtime.match_instance_id;
    let pending_rebases = std::mem::take(&mut runtime.pending_filtered_rebases);
    let pending_inputs = std::mem::take(&mut runtime.pending_accepted_inputs);
    let mut rebases = BTreeMap::new();
    for team in visibility.teams.keys() {
        runtime
            .projectors
            .entry(*team)
            .or_insert_with(|| {
                let mut projector = TeamViewProjector::new(*team, TeamProjectorConfig::default());
                projector.match_instance_id = instance;
                if let Some(limits) = runtime.initial_reveal_limits.remove(team) {
                    projector.gate.limits = limits;
                }
                projector
            });
    }
    let step_delta_raw = committed.facts.iter().find_map(|fact| match fact.fact {
        ObservableFact::Hud { team: 0, metric_id: crate::runtime::SINGLE_LANE_DELTA_METRIC_ID, value } => Some(value),
        _ => None,
    });
    let graph = &runtime.dependency_graph;
    let jobs: Vec<_> = runtime
        .projectors
        .iter_mut()
        .filter_map(|(team, projector)| visibility.teams.get(team).map(|state| (team, state, projector)))
        .collect();
    // A team's frame reads committed state and writes only its own projector: one job per team,
    // settled below in team order.
    let project = |(team, state, projector): (&u32, &crate::runtime::TeamVisibilityState, &mut TeamViewProjector)|
        -> Result<_, ProjectionError> {
        let team_started = std::time::Instant::now();
        let mut rebase = None;
        let mut transitions = visibility
            .last_transitions
            .get(team)
            .cloned()
            .unwrap_or_default();
        let visible = if let Some(roster) = match_state {
            let view = visibility.latest_read_view.as_deref().filter(|view| view.tick == committed.tick)
                .ok_or(ProjectionError::MalformedDisclosedState)?;
            if !projector.pending_reveals.is_empty() {
                return Err(ProjectionError::MalformedDisclosedState);
            }
            // Rebase resumes after this frame. It cannot carry fresh identities
            // introduced after the pre-frame snapshot was sealed.
            let chunk = if pending_rebases.contains_key(team) { 0 }
                else { projector.config.mass_reveal_chunk_entities.max(1) };
            projector.gate.select(state, roster, view, &visibility.latest_disclosed_baseline_by_canonical,
                &mut transitions, chunk)?
        } else { Cow::Borrowed(&state.index.current) };
        // Input grace preserves a target for execution, not its live controls.
        let combat_projection = match_state.and_then(|roster| {
            crate::runtime::combat_transport::project_sighted(
                roster, *team, &visible, &state.sighted, projector.view_epoch,
            )
        });
        projector.prepare_combat_preferences(combat_projection)?;
        projector.step_delta_raw = step_delta_raw;
        let lap = crate::runtime::span_probe::span("tp.refresh");
        // Identity grace is not sight. On reacquisition even a stationary target
        // needs a correction, since its final movement may have been withheld.
        for &id in &projector.frozen_pose {
            if !state.sighted.contains(&id) || !visible.contains(&id) { continue; }
            let Some(mapping) = projector.identity.replica_for(unpack_canonical(id)) else { continue };
            let replica = mapping.replica_id.get();
            let Some((_, _, held)) = projector.hash_entities.get(&replica) else { continue };
            let Some(base) = visibility.latest_disclosed_baseline_by_canonical.get(&id) else { continue };
            projector.fresh.push(id);
            for (schema, bytes) in crate::runtime::visibility::disclosed_slices(base) {
                if !POSE_SCHEMAS.contains(&schema) || held.get(schema).as_deref() == Some(bytes) { continue; }
                projector.pending_component_repairs.push_back(ComponentRepair {
                    replica_entity_id: Some(ProtoReplicaEntityId { value: replica }),
                    disclosure_epoch: Some(DisclosureEpoch { value: mapping.disclosure_epoch }),
                    component_schema_id: schema,
                    field_mask: vec![0xff],
                    replacement_fields: bytes.to_vec(),
                    authority_revision: Some(AuthorityRevision { value: projector.authority_revision }),
                    effective_tick: committed.tick,
                });
            }
        }
        projector.frozen_pose.clone_from(&state.held_without_sight);
        // A deleted input target is absent from the sight pass, but can have
        // moved before retirement. Keep its identity, not that final pose.
        if !state.deleted_in_grace.is_empty() {
            // Neither the last render team nor a temporary combat faction
            // authorizes a new position after the sight row has gone away.
            projector.frozen_pose.extend_from_slice(&state.deleted_in_grace);
            projector.frozen_pose.sort_unstable();
        }
        projector.refresh_committed(&visible, &visibility.latest_disclosed_baseline_by_canonical,
            Some(&visibility.baseline_changes), &state.deleted_in_grace, &state.sighted);
        drop(lap);
        let lap = crate::runtime::span_probe::span("tp.fog");
        if let (Some(geometry), Some(view)) = (visibility.fog_geometry, &visibility.latest_read_view) {
            if view.tick != committed.tick { return Err(ProjectionError::InvalidFog("fog barrier tick mismatch")); }
            projector.sample_authority_fog(geometry, view)?;
        }
        drop(lap);
        projector.point_view = visibility.latest_read_view.clone().filter(|view| view.tick == committed.tick);
        if let Some((resume_sequence, view_epoch)) = pending_rebases.get(team) {
            let view_epoch = (*view_epoch).max(projector.view_epoch);
            // Recovery requests may refer to the frame where divergence was
            // detected.  A rebase snapshot represents the current world, so
            // replay must resume at the projector's next sequence, never at
            // an older sequence whose replica tick predates the snapshot.
            // The rebase baseline already contains the committed result for
            // the frame about to be emitted at projector.sequence. Resume at
            // the following sequence; replaying the current frame would also
            // replay its replica tick from the completed baseline.
            let resume_sequence =
                resume_sequence_after_committed(*resume_sequence, projector.sequence);
            // hash_entities is the committed result of replica tick T. A
            // rebase consumer must resume by executing T+1, not execute T a
            // second time from an already-completed baseline.
            let mut bundle = projector.build_filtered_rebase(
                next_tick_after_committed(committed.tick),
                resume_sequence,
                view_epoch,
            )?;
            if let Some(bytes) = admitted_summoners.get(team) {
                bundle.manifest.admitted_summoner_projection = bytes.clone();
                bundle.manifest.manifest_hash =
                    crate::runtime::manifest_hash(&bundle.manifest).to_vec();
            }
            projector.enqueue_rebase_notice(crate::runtime::rebase_notice(
                bundle
                    .manifest
                    .snapshot_id
                    .clone()
                    .expect("rebase snapshot id"),
                bundle.manifest.manifest_hash.clone(),
                resume_sequence,
                view_epoch,
                bundle
                    .manifest
                    .authority_revision
                    .as_ref()
                    .map_or(0, |revision| revision.value),
            ));
            rebase = Some(bundle);
        }
        projector.prepare_authoritative_mode(authoritative_game_mode);
        projector.pending_script_swaps = script_swaps.clone();
        let frame = projector.build_frame_with_undo_settlements(
            server_tick,
            committed.tick,
            &visible,
            transitions,
            &committed.facts,
            graph,
            pending_inputs
                .iter()
                .filter(|input| input.team_id == *team)
                .cloned()
                .collect(),
            &settlements,
            &undo_settlements,
        )?;
        if committed.tick % projector.config.hash_checkpoint_interval_ticks.max(1) == 0 {
            record_expected_component_evidence(
                *team,
                committed.tick,
                || projector.expected_component_digests(),
            );
        }
        Ok((*team, frame, rebase, team_started.elapsed().as_nanos()))
    };
    drop(lap);
    let run = || jobs.into_par_iter().map(project).collect();
    // On the match's own workers, like the visibility step before it.
    let projected: Vec<Result<_, ProjectionError>> = match world.try_fetch::<crate::runtime::OwnedEcsPool>() {
        Some(pool) => pool.0.install(run),
        None => run(),
    };
    for row in projected {
        let (team, frame, rebase, elapsed_ns) = row?;
        frames.insert(team, frame);
        if let Some(bundle) = rebase {
            rebases.insert(team, bundle);
        }
        runtime.last_projection_ns.insert(team, elapsed_ns);
    }
    let retired = std::mem::replace(&mut runtime.latest_frames, frames);
    for (team, old) in retired {
        if old.frame.team_id == team {
            if let Some(projector) = runtime.projectors.get_mut(&team) {
                projector.frame_buffers = FrameBuffers::retire(old);
            }
        }
    }
    for (team_id, bundle) in &rebases {
        coordinator.rebuild_sent(*team_id, bundle.manifest.resume_team_sequence);
        runtime.pending_rebase_outbound.insert(
            *team_id,
            PendingRebaseOutbound {
                chunks: bundle.chunks.iter().map(Message::encode_to_vec).collect(),
                manifest: Some(bundle.manifest.encode_to_vec()),
            },
        );
    }
    runtime.latest_rebases = rebases;
    Ok(())
}

pub(super) fn evidence_dir(team_id: u32) -> Option<std::path::PathBuf> {
    let mut dir = std::path::PathBuf::from(std::env::var("OMOBA_FOG_EVIDENCE_DIR").ok()?);
    dir.push("server");
    match team_id {
        1 => dir.push("team-1"),
        2 => dir.push("team-2"),
        _ => dir.push(format!("team-{team_id}")),
    }
    Some(dir)
}

fn record_expected_component_evidence(
    team_id: u32,
    replica_tick: u64,
    // Built only when the evidence is wanted: every disclosed byte as hex, milliseconds a team.
    rows: impl FnOnce() -> Vec<crate::runtime::DisclosedComponentDigest>,
) {
    let Some(mut dir) = evidence_dir(team_id) else { return; };
    if std::fs::create_dir_all(&dir).is_err() {
        return;
    }
    dir.push(format!("expected-components-{replica_tick}.json"));
    if let Ok(bytes) = serde_json::to_vec_pretty(&rows()) {
        let _ = std::fs::write(dir, bytes);
    }
}

fn presentation_trace_enabled() -> bool {
    std::env::var("OMOBA_PRESENTATION_TRACE")
        .ok()
        .is_some_and(|value| matches!(value.as_str(), "1" | "true" | "TRUE" | "yes" | "YES"))
}

impl TeamViewProjector {
    pub fn expected_component_digests(&self) -> Vec<crate::runtime::DisclosedComponentDigest> {
        let mut rows = Vec::new();
        for (replica_id, (epoch, entity_kind, components)) in self.hash_entities.iter() {
            for (schema_id, bytes) in &components.rows() {
                rows.push(crate::runtime::DisclosedComponentDigest {
                    replica_id,
                    disclosure_epoch: *epoch,
                    entity_kind: *entity_kind,
                    component_schema_id: *schema_id,
                    byte_len: bytes.len(),
                    sha256: {
                        let digest = Sha256::digest(bytes);
                        super::selective_replica::evidence_hex(&digest)
                    },
                    disclosed_value_hex: super::selective_replica::evidence_hex(bytes),
                });
            }
        }
        rows
    }
    pub fn new(team_id: u32, config: TeamProjectorConfig) -> Self {
        Self {
            team_id,
            match_instance_id: [0; 16],
            sequence: 1,
            view_epoch: 1,
            authority_revision: 1,
            identity: TeamIdentityState::new(team_id),
            config,
            gate: RevealGate::default(),
            pending_reveals: VecDeque::new(),
            flight_cues: FlightCues::new(),
            pending_rebase_chunks: VecDeque::new(),
            hash_entities: UnitTable::default(),
            own_leavers: BTreeSet::new(),
            fallen: Vec::new(),
            graced_deleted: BTreeSet::new(),
            frozen_pose: Vec::new(),
            pending_component_repairs: VecDeque::new(),
            pending_entity_replaces: VecDeque::new(),
            pending_rebase_notice: None,
            next_snapshot_ordinal: 1,
            fog_grid: None,
            pending_fog_event: None,
            point_view: None,
            changed_visuals: Vec::new(),
            refreshed: None,
            validated: 0,
            validated_graced: false,
            running: Vec::new(),
            fresh: Vec::new(),
            step_delta_raw: None,
            runtime_facts: BTreeMap::new(),
            shown_step_components: BTreeMap::new(),
            frame_buffers: FrameBuffers::default(),
            step_rows: Vec::new(),
            step_cues: Vec::new(),
            step_holders: Default::default(),
            prepared_mode: None,
            pending_script_swaps: Vec::new(),
            combat_preferences: None,
            retained_owner_undo_material: Vec::new(),
            expected_digests: std::collections::VecDeque::new(),
            expected_snapshots: std::collections::VecDeque::new(),
        }
    }

    pub fn prepare_authoritative_mode(
        &mut self,
        mode: Option<crate::runtime::native::comp::GameMode>,
    ) {
        self.prepared_mode = mode.and_then(|mode| {
            crate::runtime::authoritative_mode::presentation(mode, self.view_epoch)
        });
    }

    pub fn prepare_combat_preferences(&mut self, projection: Option<crate::game_proto::CombatPreferencesProjection>)
        -> Result<(), ProjectionError> {
        crate::runtime::combat_transport::decode_projection(projection.as_ref(), self.view_epoch)
            .map_err(|_| ProjectionError::MalformedDisclosedState)?;
        self.combat_preferences = projection;
        Ok(())
    }

    pub fn sample_authority_fog(
        &mut self,
        geometry: crate::runtime::fog_grid::FogGridGeometry,
        view: &crate::runtime::visibility::WaveBReadView,
    ) -> Result<(), ProjectionError> {
        use crate::runtime::fog_grid::{AuthorityFogGrid, FOG_GRID_EVENT_KIND};
        if let Some(latest) = self.fog_grid.as_ref().and_then(|grid| grid.latest()) {
            if latest.view_epoch != self.view_epoch {
                self.fog_grid = None;
            } else if latest.geometry != geometry {
                return Err(ProjectionError::InvalidFog("fog geometry changed within view"));
            }
        }
        if self.fog_grid.is_none() {
            self.fog_grid = Some(AuthorityFogGrid::new(self.team_id, self.view_epoch, geometry)
                .map_err(ProjectionError::InvalidFog)?);
        }
        let grid = self.fog_grid.as_mut().unwrap();
        if let Some(latest) = grid.latest() {
            if view.tick < latest.tick { return Err(ProjectionError::InvalidFog("stale fog view")); }
            if view.tick - latest.tick < self.config.fog_sample_interval_ticks.max(1) { return Ok(()); }
        }
        let snapshot = grid.sample(view).map_err(ProjectionError::InvalidFog)?;
        self.pending_fog_event = Some(TeamPublicEvent {
            event_kind: FOG_GRID_EVENT_KIND,
            subject: None,
            sanitized_payload: snapshot.encode().map_err(ProjectionError::InvalidFog)?,
            stable_sub_index: 0,
        });
        Ok(())
    }

    pub fn enqueue_rebase_chunks(&mut self, chunks: impl IntoIterator<Item = Vec<u8>>) {
        self.pending_rebase_chunks.extend(chunks);
    }

    pub fn take_rate_limited_rebase_chunks(&mut self) -> Vec<Vec<u8>> {
        (0..self.config.rebase_chunks_per_tick.max(1))
            .filter_map(|_| self.pending_rebase_chunks.pop_front())
            .collect()
    }

    pub fn enqueue_component_repair(&mut self, repair: ComponentRepair) {
        self.pending_component_repairs.push_back(repair);
    }

    /// The expected view of these baselines, every visible unit looked at.
    pub fn refresh_expected_visible_components(&mut self, _effective_tick: u64, visible: &BTreeSet<u64>, baselines: &BTreeMap<u64, Vec<u8>>) {
        let baselines = baselines.iter().map(|(canonical, bytes)| (*canonical, bytes.as_slice())).collect();
        self.refresh_committed(visible, &baselines, None, &[], visible);
    }

    /// Brings the server's own expected view (checkpoints, reveals, the public states to send) to the
    /// committed baselines. It is not a per-tick state replication path: visible entities continue
    /// through player-view lockstep, and only an explicit recovery decision may enqueue a
    /// ComponentRepair. With `changes` that follow the Wave B seen last, only what changed is read;
    /// `deleted` are the visible units without a baseline.
    pub(crate) fn refresh_committed(&mut self, visible: &BTreeSet<u64>, baselines: &DisclosedBaselines,
        changes: Option<&BaselineChanges>, deleted: &[u64], sighted: &BTreeSet<u64>) {
        use crate::runtime::{attack_visual_state::{self, AttackVisualState}, buff_visual_state};
        self.graced_deleted.clear();
        self.changed_visuals.clear();
        let delta = self.step_delta_raw.unwrap_or(0);
        // A reveal held back by the budget shows the unit as it is when it goes out.
        let budget = self.config.mass_reveal_chunk_entities.max(1);
        for item in self.pending_reveals.iter_mut().filter(|item| matches!(item, VisibilityTransition::Reveal { .. })).take(budget) {
            if let VisibilityTransition::Reveal { canonical_id, baseline, .. } = item {
                if let Some(now) = baselines.get(canonical_id) {
                    // A deferred reveal can span several ticks. Keep its team-local bytes when identical.
                    if baseline.as_slice() != now.as_ref() {
                        baseline.clear();
                        baseline.extend_from_slice(now);
                    }
                }
            }
        }
        let changes = changes.filter(|changes| self.refreshed.replace(changes.serial).is_some_and(|last| last.wrapping_add(1) == changes.serial));
        let frozen_pose = &self.frozen_pose;
        let (running, fresh) = (&self.running, &self.fresh);
        let team = self.team_id;
        // Running is already sorted. A full refresh looks at every visible unit.
        let mut merged = Vec::new();
        let extra = if changes.is_some() && !(deleted.is_empty() && fresh.is_empty()) {
            merged.reserve_exact(running.len() + deleted.len() + fresh.len());
            merged.extend_from_slice(running);
            merged.extend_from_slice(deleted);
            merged.extend_from_slice(fresh);
            merged.sort_unstable();
            merged.dedup();
            merged.as_slice()
        } else {
            running.as_slice()
        };
        let note_deleted = |canonical: &u64| {
            if baselines.get(canonical).is_none() && (changes.is_none() || visible.contains(canonical)) {
                if let Some(mapping) = self.identity.replica_for(unpack_canonical(*canonical)) {
                    self.graced_deleted.insert(mapping.replica_id.get());
                }
            }
        };
        if changes.is_none() {
            visible.iter().for_each(note_deleted);
        } else {
            extra.iter().for_each(note_deleted);
        }
        /// What the tick has to know of a unit beside its new bytes.
        struct Refreshed { canonical: u64, replica: u64, whole: bool, runs: bool, visuals: Vec<(u32, Vec<u8>)> }
        // The two states that time alone moves on, on both ends: the attack and the status countdowns.
        let runs = |schema: u32, bytes: &[u8]| match schema {
            attack_visual_state::SCHEMA_ID => bytes.get(8).is_some_and(|phase| *phase != 0),
            buff_visual_state::SCHEMA_ID => buff_visual_state::counts_down(bytes),
            _ => false,
        };
        let run_on = |schema: u32, bytes: &mut Vec<u8>| if schema == attack_visual_state::SCHEMA_ID {
            AttackVisualState::advance_encoded(bytes, delta);
        } else { buff_visual_state::advance_encoded(bytes, delta); };
        const TIMED: [u32; 2] = [attack_visual_state::SCHEMA_ID, buff_visual_state::SCHEMA_ID];
        let identity = &self.identity;
        let refreshed: Vec<Refreshed> = self.hash_entities.rows_mut().par_iter_mut().with_min_len(64).filter_map(|held_row| {
            let replica = held_row.replica;
            let (canonical, mapping) = identity.mapping_of(replica)?;
            let canonical = crate::runtime::combat_controls::pack_canonical_entity_id(canonical);
            let (epoch, kind, held) = &mut held_row.unit;
            let mut row = Refreshed { canonical, replica, whole: false, runs: false, visuals: Vec::new() };
            let looked_at = changes.is_none() || extra.binary_search(&canonical).is_ok();
            let Some(now) = baselines.get(&canonical) else {
                // The replica lets these run on, too.
                if looked_at && visible.contains(&canonical) {
                    for schema in TIMED {
                        if !held.get(schema).is_some_and(|bytes| runs(schema, &bytes)) { continue; }
                        row.runs = true;
                        if let Some(bytes) = held.own_mut().get_mut(&schema) { run_on(schema, bytes); }
                    }
                }
                return row.runs.then_some(row);
            };
            if !looked_at && held.follows(now) { return None; }
            // The bytes it had before when those are what the expected view holds, and what differs.
            let changed = changes.and_then(|changes| changes.units.binary_search_by_key(&canonical, |row| row.0).ok().map(|at| &changes.units[at]));
            let how = match (changes, changed) {
                (None, _) => BaselineChange::WHOLE,
                (Some(_), Some((_, before, how))) => if before.is_none() { BaselineChange::WHOLE } else { *how },
                (Some(_), None) if looked_at => BaselineChange::default(),
                (Some(_), None) => return None,
            };
            if !visible.contains(&canonical) { return None; }
            let mut next = Held::committed(team, now.clone());
            // Rebase and checkpoint read this same team-local state.
            if !frozen_pose.is_empty() && frozen_pose.binary_search(&canonical).is_ok() {
                for schema in POSE_SCHEMAS {
                    if let Some(last) = held.get(schema) {
                        next.own_mut().insert(schema, last.into_owned());
                    } else {
                        next.own_mut().remove(&schema);
                    }
                }
            }
            row.whole = how.whole || fresh.contains(&canonical);
            let ran = running.binary_search(&canonical).is_ok();
            for (at, schema) in WATCHED.iter().enumerate() {
                let timed = TIMED.contains(schema);
                // It runs on by itself, so an unchanged one differs from the expected one.
                if !row.whole && how.watched & (1 << at) == 0 && !(timed && ran) { continue; }
                let Some(bytes) = next.get(*schema) else { continue };
                if *schema == crate::runtime::DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID {
                    held_row.property = (&*bytes).try_into().ok();
                    continue;
                }
                if runs(*schema, &bytes) { row.runs = true; }
                let mut last = held.get(*schema);
                if *schema == buff_visual_state::SCHEMA_ID && last.as_deref().is_some_and(|last| buff_visual_state::ran_to(last, &bytes, delta)) { continue; }
                if let Some(last) = last.as_mut().filter(|last| runs(*schema, last)) { run_on(*schema, last.to_mut()); }
                if last.as_deref() != Some(&*bytes) { row.visuals.push((*schema, bytes.to_vec())); }
            }
            (*epoch, *kind, *held) = (mapping.disclosure_epoch, 0, next);
            (row.whole || row.runs || !row.visuals.is_empty()).then_some(row)
        }).collect();
        self.running.clear();
        self.fresh.clear();
        for Refreshed { canonical, replica, whole, runs, visuals } in refreshed {
            if runs { self.running.push(canonical); }
            self.changed_visuals.extend(visuals.into_iter().map(|(schema, bytes)| (schema, replica, bytes)));
            if whole { note_step_components(&mut self.step_holders, replica, self.hash_entities.get(&replica).map(|unit| &unit.2)); }
        }
        self.running.sort_unstable();
        // Runtime facts go to the team in its own form every step, changed or not.
        let team_facts = {
            let held = |canonical: u64| {
                if !visible.contains(&canonical) { return None; }
                let mapping = self.identity.replica_for(unpack_canonical(canonical))?;
                if mapping.visibility != MappingVisibility::Disclosed { return None; }
                let replica = mapping.replica_id.get();
                let (epoch, _, _) = self.hash_entities.get(&replica)?;
                (*epoch == mapping.disclosure_epoch).then_some((replica, *epoch))
            };
            let facts_of = |canonical: u64| {
                let (replica, _) = held(canonical)?;
                let baseline = baselines.get(&canonical)?;
                let mut state = crate::runtime::runtime_fact_state::RuntimeFactState::decode(
                    crate::runtime::visibility::disclosed_slices(baseline).find(|row| row.0 == crate::runtime::runtime_fact_state::SCHEMA_ID)?.1)?;
                let own = render_team(baseline).is_some_and(|(of, _)| of == team);
                // Action grace preserves the mapping, not sight of the zone owner
                // or tether target. Keep the owner's independent illusion marker.
                if !sighted.contains(&canonical) {
                    if !own || !state.illusion { return None; }
                    state.zones.clear();
                    state.links.clear();
                }
                let source = |id| if sighted.contains(&id) { held(id) } else { None };
                Some((replica, state.for_team(team, own, source)?.encode()?))
            };
            match changes {
                Some(changes) => changes.with_facts.iter().copied().filter_map(facts_of).collect(),
                None => visible.iter().copied().filter_map(facts_of).collect(),
            }
        };
        self.runtime_facts = team_facts;
    }

    /// The replica applies this step's pose facts to a deleted unit it still holds; so does the
    /// expected view. A post-step Movement wins over the lane step's PreStepMovement.
    fn follow_graced_movement(&mut self, events: &[TeamPublicEvent]) {
        use crate::runtime::FactKind;
        if self.graced_deleted.is_empty() { return; }
        for kind in [FactKind::PreStepMovement as u32, FactKind::Movement as u32] {
            for event in events.iter().filter(|event| event.event_kind == kind && event.sanitized_payload.len() >= 16) {
                let id = event.subject.as_ref().map_or(0, |id| id.value);
                if !self.graced_deleted.contains(&id) { continue; }
                let Some((_, _, components)) = self.hash_entities.get_mut(&id) else { continue; };
                let components = components.own_mut();
                let payload = &event.sanitized_payload;
                if let Some(bytes) = components.get_mut(&crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID) {
                    if let Some(mut render) = crate::runtime::decode_demo_render_state(bytes) {
                        render.x_raw = i64::from_le_bytes(payload[0..8].try_into().unwrap());
                        render.y_raw = i64::from_le_bytes(payload[8..16].try_into().unwrap());
                        *bytes = crate::runtime::encode_demo_render_state(render);
                    }
                }
                if payload.len() >= 20 {
                    if let Some(bytes) = components.get_mut(&crate::runtime::DISCLOSED_FACING_COMPONENT_SCHEMA_ID) {
                        let ticks = i32::from_le_bytes(payload[16..20].try_into().unwrap());
                        *bytes = crate::runtime::visibility::canonical_disclosed_json(&crate::runtime::Facing(omoba_sim::Angle::from_ticks(ticks)));
                    }
                }
            }
        }
    }

    pub fn enqueue_visible_demo_repairs(
        &mut self,
        effective_tick: u64,
        visible: &BTreeSet<u64>,
        components: &BTreeMap<u64, Vec<u8>>,
    ) {
        for canonical_id in visible {
            let Some(mapping) = self.identity.replica_for(unpack_canonical(*canonical_id)) else {
                continue;
            };
            let Some(value) = components.get(canonical_id) else {
                continue;
            };
            let current =
                self.hash_entities
                    .get(&mapping.replica_id.get())
                    .and_then(|(_, _, values)| {
                        values.get(crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID)
                    });
            if current.as_deref() == Some(value.as_slice()) {
                continue;
            }
            self.pending_component_repairs.push_back(ComponentRepair {
                replica_entity_id: Some(ProtoReplicaEntityId {
                    value: mapping.replica_id.get(),
                }),
                disclosure_epoch: Some(DisclosureEpoch {
                    value: mapping.disclosure_epoch,
                }),
                component_schema_id: crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID,
                field_mask: vec![0xff],
                replacement_fields: value.clone(),
                authority_revision: Some(AuthorityRevision {
                    value: self.authority_revision,
                }),
                effective_tick,
            });
            if let Some((_, _, stored)) = self.hash_entities.get_mut(&mapping.replica_id.get()) {
                stored.own_mut().insert(
                    crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID,
                    value.clone(),
                );
            }
        }
    }

    pub fn enqueue_entity_replace(&mut self, replace: EntityReplace) {
        self.pending_entity_replaces.push_back(replace);
    }

    pub fn enqueue_rebase_notice(&mut self, notice: TeamViewRebaseNotice) {
        self.pending_rebase_notice = Some(notice);
    }

    pub fn build_filtered_rebase(
        &mut self,
        authoritative_tick: u64,
        resume_sequence: u64,
        view_epoch: u64,
    ) -> Result<RecoveryRebaseBundle, ProjectionError> {
        if view_epoch == 0 || view_epoch < self.view_epoch { return Err(ProjectionError::InvalidFog("stale projector rebase epoch")); }
        let mut recovered_fog = self.fog_grid.clone();
        if let Some(grid) = &mut recovered_fog { grid.rebase_epoch(view_epoch).map_err(ProjectionError::InvalidFog)?; }
        let disclosed_world = self.encode_disclosed_world();
        let snapshot_id = SnapshotId {
            snapshot_schema_version: 1,
            match_instance_id: self.match_instance_id.to_vec(),
            team_id: self.team_id,
            view_epoch: Some(ViewEpoch { value: view_epoch }),
            authoritative_tick,
            monotonic_snapshot_ordinal: self.next_snapshot_ordinal,
        };
        self.next_snapshot_ordinal = self.next_snapshot_ordinal.saturating_add(1);
        let chunks =
            crate::runtime::encode_snapshot_chunks(&snapshot_id, &disclosed_world, 16 * 1024)
                .map_err(|_| ProjectionError::FrameTooLarge)?;
        let mut manifest = crate::runtime::build_snapshot_manifest(
            snapshot_id,
            self.team_id,
            view_epoch,
            authoritative_tick,
            resume_sequence,
            self.authority_revision,
            &disclosed_world,
            &chunks,
        );
        manifest.combat_preferences = self.combat_preferences.clone().map(|mut projection| {
            projection.view_epoch = view_epoch;
            projection
        });
        if !self.retained_owner_undo_material.is_empty() {
            manifest.retained_owner_undo_material = self.retained_owner_undo_material.clone();
        }
        if let Some(grid) = recovered_fog.as_ref().and_then(|grid| grid.latest()) {
            if grid.tick > authoritative_tick { return Err(ProjectionError::InvalidFog("future fog rebase")); }
            manifest.manifest_version = 2;
            manifest.fog_grid = Some(grid.to_presentation());
        }
        if manifest.fog_grid.is_some() || !manifest.retained_owner_undo_material.is_empty() || manifest.combat_preferences.is_some() {
            manifest.manifest_hash = crate::runtime::selective::manifest_hash(&manifest).to_vec();
        }
        if view_epoch != self.view_epoch {
            self.pending_fog_event = recovered_fog.as_ref().and_then(|grid| grid.latest())
                .map(|grid| grid.presentation_event()).transpose().map_err(ProjectionError::InvalidFog)?;
        }
        self.view_epoch = view_epoch;
        self.combat_preferences = manifest.combat_preferences.clone();
        self.fog_grid = recovered_fog;
        Ok(RecoveryRebaseBundle { chunks, manifest })
    }

    pub fn build_team_game_start(
        &mut self,
        server_tick: u64,
        tick_rate_hz: u32,
        global_seed: u64,
    ) -> TeamGameStart {
        let (mut start, world) = self.build_open_team_game_start(server_tick, tick_rate_hz, global_seed);
        world.seal(&mut start);
        start
    }

    /// The start without its world, and the world to [`DisclosedWorld::seal`] into it: encoding and
    /// hashing every unit is the work of whoever sends the start, not of each tick.
    pub fn build_open_team_game_start(&mut self, server_tick: u64, tick_rate_hz: u32, global_seed: u64) -> (TeamGameStart, DisclosedWorld) {
        let (disclosed_world, filtered_snapshot_hash) = (Vec::new(), Vec::new());
        let snapshot_id = SnapshotId {
            snapshot_schema_version: 1,
            match_instance_id: self.match_instance_id.to_vec(),
            team_id: self.team_id,
            view_epoch: Some(ViewEpoch {
                value: self.view_epoch,
            }),
            authoritative_tick: server_tick,
            monotonic_snapshot_ordinal: self.next_snapshot_ordinal,
        };
        self.next_snapshot_ordinal = self.next_snapshot_ordinal.saturating_add(1);
        let mut team_private_metadata = evidence_sentinel_metadata(self.team_id);
        if let Some(snapshot) = self.fog_grid.as_ref().and_then(|grid| grid.latest()) {
            team_private_metadata.push(DeterministicMetadata {
                namespace: crate::runtime::fog_grid::FOG_GRID_NAMESPACE.into(),
                key: crate::runtime::fog_grid::FOG_GRID_KEY.into(),
                schema_version: 1,
                value: snapshot.encode().expect("validated authority fog snapshot"),
            });
        }
        if let Some(entry) = crate::runtime::shop_undo_wire::retained_owner_undo_metadata(
            &self.retained_owner_undo_material,
        ) {
            team_private_metadata.push(entry);
        }
        let snapshot = FilteredTeamSnapshot {
            snapshot_schema_version: 1,
            snapshot_id: Some(snapshot_id.clone()),
            team_id: self.team_id,
            view_epoch: Some(ViewEpoch {
                value: self.view_epoch,
            }),
            authoritative_tick: server_tick,
            disclosed_world,
            public_metadata: Vec::new(),
            team_private_metadata: team_private_metadata.clone(),
            filtered_snapshot_hash,
        };
        let world = DisclosedWorld(self.hash_entities.iter().map(|(replica, unit)| (replica, unit.clone())).collect());
        (TeamGameStart {
            protocol_version: crate::transport::SELECTIVE_LOCKSTEP_PROTOCOL_VERSION,
            snapshot_schema_version: 1,
            content_schema_version: CONTENT_SCHEMA_VERSION,
            player_id: 0,
            team_id: self.team_id,
            server_tick,
            replica_start_tick: server_tick,
            tick_rate_hz,
            visibility_commit_delay_ticks: 1,
            replica_buffer_ticks: 2,
            view_epoch: Some(ViewEpoch {
                value: self.view_epoch,
            }),
            next_team_sequence: self.sequence,
            snapshot_id: Some(snapshot_id),
            snapshot_manifest_hash: Vec::new(),
            filtered_snapshot: Some(snapshot),
            public_metadata: Vec::new(),
            team_private_metadata,
            global_seed,
            shop_catalog_version: 0,
            shop_catalog_hash: String::new(),
            input_allocator_version: 0,
            last_seen_input_id: 0,
            shop_protocol_version: 0,
            shop_rules_hash: String::new(),
            recall_protocol_version: 0,
            recall_rules_hash: String::new(),
            mana_protocol_version: 0,
            mana_rules_hash: String::new(),
            command_protocol_version: 0,
            command_rules_hash: String::new(),
            summoner_protocol_version: 0,
            summoner_rules_hash: String::new(),
            ward_protocol_version: 0,
            ward_rules_hash: String::new(),
            owner_ward_projection: Vec::new(),
            owner_ward_envelope: None,
            combat_preferences: self.combat_preferences.clone(),
            // Per-player rejoin secret; stamped by the transport on each unicast join.
            resume_token: Vec::new(),
            script_handshake: 0,
        }, world)
    }

    fn encode_disclosed_world(&self) -> Vec<u8> { encode_expected_units(self.hash_entities.iter()) }

    pub fn build_frame(
        &mut self,
        server_tick: u64,
        replica_tick: u64,
        visible: &BTreeSet<u64>,
        transitions: Vec<VisibilityTransition>,
        facts: &[OrderedFact],
        graph: &ProjectionDependencyGraph,
    ) -> Result<PaddedTeamFrame, ProjectionError> {
        self.build_frame_with_inputs(
            server_tick,
            replica_tick,
            visible,
            transitions,
            facts,
            graph,
            Vec::new(),
        )
    }

    pub fn build_frame_with_inputs(
        &mut self,
        server_tick: u64,
        replica_tick: u64,
        visible: &BTreeSet<u64>,
        transitions: Vec<VisibilityTransition>,
        facts: &[OrderedFact],
        graph: &ProjectionDependencyGraph,
        accepted_inputs: Vec<CanonicalAcceptedInput>,
    ) -> Result<PaddedTeamFrame, ProjectionError> {
        self.build_frame_with_settlements(server_tick, replica_tick, visible,
            transitions, facts, graph, accepted_inputs, &[])
    }

    pub fn build_frame_with_settlements(
        &mut self,
        server_tick: u64,
        replica_tick: u64,
        visible: &BTreeSet<u64>,
        transitions: Vec<VisibilityTransition>,
        facts: &[OrderedFact],
        graph: &ProjectionDependencyGraph,
        accepted_inputs: Vec<CanonicalAcceptedInput>,
        settlements: &[crate::runtime::shop::ShopSettlement],
    ) -> Result<PaddedTeamFrame, ProjectionError> {
        self.build_frame_with_undo_settlements(
            server_tick, replica_tick, visible, transitions, facts, graph,
            accepted_inputs, settlements, &[],
        )
    }

    pub fn build_frame_with_undo_settlements(
        &mut self,
        server_tick: u64,
        replica_tick: u64,
        visible: &BTreeSet<u64>,
        transitions: Vec<VisibilityTransition>,
        facts: &[OrderedFact],
        graph: &ProjectionDependencyGraph,
        accepted_inputs: Vec<CanonicalAcceptedInput>,
        settlements: &[crate::runtime::shop::ShopSettlement],
        undo_settlements: &[crate::runtime::shop::ShopUndoSettlement],
    ) -> Result<PaddedTeamFrame, ProjectionError> {
        // A first reveal can leave sight while waiting for the per-team budget.
        // Cancel only the exact unsent pair, before assigning a replica ID.
        let mut transitions = transitions;
        if !self.pending_reveals.is_empty() && !transitions.is_empty() {
            let mut hides = BTreeMap::new();
            for item in &transitions {
                if let VisibilityTransition::Hide { canonical_id, effective_tick, .. } = item {
                    if *effective_tick <= replica_tick && !visible.contains(canonical_id)
                        && self.identity.replica_for(unpack_canonical(*canonical_id)).is_none()
                    {
                        hides.entry(*canonical_id).or_insert(*effective_tick);
                    }
                }
            }
            if !hides.is_empty() {
                let mut cancelled = BTreeSet::new();
                self.pending_reveals.retain(|item| {
                    if let VisibilityTransition::Reveal { canonical_id, effective_tick, .. } = item {
                        if hides.get(canonical_id).is_some_and(|hide| effective_tick <= hide) {
                            return !cancelled.insert(*canonical_id);
                        }
                    }
                    true
                });
                transitions.retain(|item| match item {
                    VisibilityTransition::Hide { canonical_id, effective_tick, .. }
                        if hides.get(canonical_id) == Some(effective_tick) => !cancelled.remove(canonical_id),
                    _ => true,
                });
            }
        }
        self.pending_reveals.extend(transitions);
        let lap = crate::runtime::span_probe::span("tp.pre");
        let mut leavers = self.own_cue_sources(facts);
        let pre_step = self.build_pre_step(replica_tick, visible, graph)?;
        leavers.retain(|(_, replica)| !self.hash_entities.contains_key(replica));
        self.own_leavers = leavers.into_iter().map(|(canonical, _)| canonical).collect();
        drop(lap);
        let lap = crate::runtime::span_probe::span("tp.step");
        let step = self.build_step(replica_tick, visible, facts, accepted_inputs, settlements, undo_settlements)?;
        drop(lap);
        let lap = crate::runtime::span_probe::span("tp.hash");
        // Recovery actions are queued before visibility transitions are
        // projected.  A unit can leave vision in that same frame; never emit a
        // post-step repair/replace for an entity pre-step just removed.
        let can_send_pose = |replica| self.frozen_pose.is_empty() ||
            self.identity.mapping_of(replica).is_some_and(|(canonical, _)| {
                let id = crate::runtime::combat_controls::pack_canonical_entity_id(canonical);
                self.frozen_pose.binary_search(&id).is_err()
            });
        self.pending_component_repairs.retain(|repair| {
            repair
                .replica_entity_id
                .as_ref()
                .is_some_and(|id| self.hash_entities.contains_key(&id.value) && (!POSE_SCHEMAS.contains(&repair.component_schema_id) || can_send_pose(id.value)))
        });
        self.pending_entity_replaces.retain(|replace| {
            replace
                .replica_entity_id
                .as_ref()
                .is_some_and(|id| self.hash_entities.contains_key(&id.value) && can_send_pose(id.value))
        });
        let undo_material = crate::runtime::shop_undo_wire::owner_undo_hash_material(&step.public_events);
        if crate::runtime::shop_undo_wire::canonical_retained_owner_undo_material(&undo_material).is_none() {
            return Err(ProjectionError::MalformedDisclosedState);
        }
        self.retained_owner_undo_material = undo_material.clone();
        let checkpoint_tick = replica_tick % self.config.hash_checkpoint_interval_ticks.max(1) == 0;
        // Only a checkpoint frame carries it: it reads every component this team sees.
        let hash = checkpoint_tick.then(|| expected_team_hash(
            self.team_id,
            replica_tick.saturating_add(1),
            &self.hash_entities,
            &undo_material,
            self.combat_preferences.as_ref(),
        ));
        if checkpoint_tick {
            if self.expected_digests.len() >= EXPECTED_DIGEST_TICKS { self.expected_digests.pop_front(); }
            // Read only when an observer disagrees: the rows are made beside the tick, from units
            // that are shared until they change.
            let world = DisclosedWorld(self.hash_entities.iter().map(|(replica, unit)| (replica, unit.clone())).collect());
            let rows = std::sync::Arc::new(std::sync::OnceLock::new());
            self.expected_digests.push_back((replica_tick, rows.clone()));
            if self.expected_snapshots.len() >= EXPECTED_SNAPSHOT_TICKS { self.expected_snapshots.pop_front(); }
            self.expected_snapshots.push_back((replica_tick, world.clone()));
            crate::runtime::behind::later(move || { let _ = rows.set(world.0.iter().flat_map(|(replica, unit)| digest_rows(*replica, unit.2.rows().iter().map(|(schema, bytes)| (*schema, &**bytes)))).collect()); });
        }
        let post_step = PostStep {
            component_repairs: self.pending_component_repairs.drain(..).collect(),
            entity_replaces: self.pending_entity_replaces.drain(..).collect(),
            hash_checkpoint: hash.map(|hash| TeamHashCheckpoint {
                replica_tick,
                canonical_team_hash: hash.to_vec(),
                authority_revision: Some(AuthorityRevision {
                    value: self.authority_revision,
                }),
            }),
            rebase_notice: self.pending_rebase_notice.take(),
        };
        let frame = TeamTickFrame {
            foretold_wrongly: Vec::new(),
            protocol_version: crate::transport::SELECTIVE_LOCKSTEP_PROTOCOL_VERSION,
            frame_schema_version: TEAM_FRAME_SCHEMA_VERSION,
            content_schema_version: CONTENT_SCHEMA_VERSION,
            team_id: self.team_id,
            server_tick,
            replica_tick,
            team_sequence: self.sequence,
            view_epoch: Some(ViewEpoch {
                value: self.view_epoch,
            }),
            authority_revision: Some(AuthorityRevision {
                value: self.authority_revision,
            }),
            pre_step: Some(pre_step),
            step: Some(step),
            post_step: Some(post_step),
            padding: Vec::new(),
            authoritative_mode: self.prepared_mode.take(),
            combat_preferences: self.combat_preferences.clone(),
            script_module_swaps: std::mem::take(&mut self.pending_script_swaps),
        };
        self.sequence = self.sequence.saturating_add(1);
        // Reserve the following revision for post-step authoritative repairs.
        self.authority_revision = self.authority_revision.saturating_add(2);
        drop(lap);
        let _lap = crate::runtime::span_probe::span("tp.pad");
        pad_frame_in(frame, &self.config.size_buckets, std::mem::take(&mut self.frame_buffers))
    }

    /// The units of this team that this tick's cues come from, (canonical, replica), as the team held them.
    fn own_cue_sources(&self, facts: &[OrderedFact]) -> Vec<(u64, u64)> {
        facts.iter().filter_map(|fact| match &fact.fact {
            ObservableFact::Cue { source: Some(source), at_unit: None, .. } => Some(*source),
            _ => None,
        }).filter_map(|source| {
            let replica = self.identity.replica_for(unpack_canonical(source))?.replica_id.get();
            let (_, _, components) = self.hash_entities.get(&replica)?;
            crate::runtime::decode_demo_render_state(&components.get(crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID)?)
                .is_some_and(|state| state.team_id == self.team_id).then_some((source, replica))
        }).collect()
    }

    fn build_pre_step(
        &mut self,
        replica_tick: u64,
        visible: &BTreeSet<u64>,
        graph: &ProjectionDependencyGraph,
    ) -> Result<PreStep, ProjectionError> {
        let mut transitions = Vec::new();
        self.fallen.clear();
        let budget = self.config.mass_reveal_chunk_entities.max(1);
        let mut reveal_count = 0usize;
        let mut deferred = VecDeque::new();
        while let Some(item) = self.pending_reveals.pop_front() {
            if matches!(item, VisibilityTransition::Reveal { .. }) && reveal_count >= budget {
                deferred.push_back(item);
                continue;
            }
            match item {
                VisibilityTransition::Reveal {
                    canonical_id,
                    effective_tick,
                    baseline,
                } => {
                    // Validate before assigning an identity. The wire and the held
                    // state must use exactly the same viewer as subsequent updates.
                    crate::runtime::visibility::decode_disclosed_components(&baseline)
                        .ok_or(ProjectionError::MalformedDisclosedState)?;
                    let rows = reveal_components(&baseline, self.team_id);
                    let baseline = crate::runtime::visibility::encode_disclosed_baseline(&rows);
                    let components: BTreeMap<_, _> = rows.into_iter().collect();
                    let effective_tick = effective_tick.max(replica_tick);
                    let key = unpack_canonical(canonical_id);
                    let mapping = self.identity.disclose(key)?;
                    if presentation_trace_enabled() {
                        if let Some(state) = components
                            .get(&crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID)
                            .and_then(|payload| crate::runtime::decode_demo_render_state(payload))
                            .filter(|state| state.kind == 1)
                        {
                            log::warn!(
                                "presentation_trace stage=server_projector team={} transition=Reveal canonical_id={} replica_id={} disclosure_epoch={} effective_tick={} player={} entity_team={} pos=({}, {})",
                                self.team_id,
                                canonical_id,
                                mapping.replica_id.get(),
                                mapping.disclosure_epoch,
                                effective_tick,
                                state.owner_player_id,
                                state.team_id,
                                state.x_raw,
                                state.y_raw,
                            );
                        }
                    }
                    let dependencies = disclosed_dependency_closure(canonical_id, visible, graph)?
                        .into_iter()
                        .filter_map(|dependency| {
                            self.identity
                                .replica_for(unpack_canonical(dependency))
                                .map(|mapping| ProtoReplicaEntityId {
                                    value: mapping.replica_id.get(),
                                })
                        })
                        .collect();
                    transitions.push(Transition {
                        transition: Some(transition::Transition::Reveal(RevealEntity {
                            replica_entity_id: Some(ProtoReplicaEntityId {
                                value: mapping.replica_id.get(),
                            }),
                            disclosure_epoch: Some(DisclosureEpoch {
                                value: mapping.disclosure_epoch,
                            }),
                            effective_tick,
                            entity_kind: 0,
                            safe_baseline: baseline,
                            disclosed_dependencies: dependencies,
                            stable_sub_index: reveal_count as u32,
                        })),
                    });
                    self.fresh.push(canonical_id);
                    self.hash_entities.insert(
                        mapping.replica_id.get(),
                        (
                            mapping.disclosure_epoch,
                            0,
                            Held::own(components),
                        ),
                    );
                    note_step_components(&mut self.step_holders, mapping.replica_id.get(), self.hash_entities.get(&mapping.replica_id.get()).map(|unit| &unit.2));
                    reveal_count += 1;
                }
                VisibilityTransition::Hide {
                    canonical_id,
                    effective_tick,
                    disposition,
                    removed,
                } => {
                    let effective_tick = effective_tick.max(replica_tick);
                    let key = unpack_canonical(canonical_id);
                    let mapping = self
                        .identity
                        .replica_for(key)
                        .ok_or(TeamIdentityError::UnknownCanonical)?;
                    if presentation_trace_enabled() {
                        if let Some(state) = self
                            .hash_entities
                            .get(&mapping.replica_id.get())
                            .and_then(|(_, _, components)| {
                                components.get(crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID)
                            })
                            .and_then(|payload| crate::runtime::decode_demo_render_state(&payload))
                            .filter(|state| state.kind == 1)
                        {
                            log::warn!(
                                "presentation_trace stage=server_projector team={} transition={:?} canonical_id={} replica_id={} disclosure_epoch={} effective_tick={} player={} entity_team={} pos=({}, {})",
                                self.team_id,
                                disposition,
                                canonical_id,
                                mapping.replica_id.get(),
                                mapping.disclosure_epoch,
                                effective_tick,
                                state.owner_player_id,
                                state.team_id,
                                state.x_raw,
                                state.y_raw,
                            );
                        }
                    }
                    let transition = match disposition {
                        RememberDisposition::Forget => {
                            self.identity.forget(key)?;
                            if removed { self.fallen.push((canonical_id, mapping.replica_id.get())); }
                            transition::Transition::Forget(ForgetEntity {
                                replica_entity_id: Some(ProtoReplicaEntityId {
                                    value: mapping.replica_id.get(),
                                }),
                                disclosure_epoch: Some(DisclosureEpoch {
                                    value: mapping.disclosure_epoch,
                                }),
                                effective_tick,
                                // 2: it died in sight; 1: it left sight (selective_replica::RETIRE_REMOVED)
                                retire_reason: if removed { crate::runtime::RETIRE_REMOVED } else { 1 },
                                stable_sub_index: transitions.len() as u32,
                            })
                        }
                        RememberDisposition::LastKnown | RememberDisposition::Silhouette => {
                            self.identity.remember(key)?;
                            let sanitized = self
                                .hash_entities
                                .get(&mapping.replica_id.get())
                                .and_then(|(_, _, components)| {
                                    components.get(crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID)
                                })
                                .map(Cow::into_owned)
                                .unwrap_or_default();
                            transition::Transition::Hide(HideEntity {
                                replica_entity_id: Some(ProtoReplicaEntityId {
                                    value: mapping.replica_id.get(),
                                }),
                                disclosure_epoch: Some(DisclosureEpoch {
                                    value: mapping.disclosure_epoch,
                                }),
                                effective_tick,
                                remember_policy: if disposition == RememberDisposition::LastKnown {
                                    1
                                } else {
                                    2
                                },
                                sanitized_remembered_presentation: sanitized,
                                stable_sub_index: transitions.len() as u32,
                            })
                        }
                    };
                    self.hash_entities.remove(&mapping.replica_id.get());
                    note_step_components(&mut self.step_holders, mapping.replica_id.get(), None);
                    transitions.push(Transition {
                        transition: Some(transition),
                    });
                }
            }
        }
        self.pending_reveals = deferred;
        transitions.sort_by_key(transition_sort_key);
        Ok(PreStep { transitions })
    }

    fn build_step(
        &mut self,
        replica_tick: u64,
        visible: &BTreeSet<u64>,
        facts: &[OrderedFact],
        accepted: Vec<CanonicalAcceptedInput>,
        settlements: &[crate::runtime::shop::ShopSettlement],
        undo_settlements: &[crate::runtime::shop::ShopUndoSettlement],
    ) -> Result<Step, ProjectionError> {
        let mut public_events = crate::runtime::shop_receipt::project_shop_receipts(
            self.team_id, replica_tick, &accepted, settlements,
        )?;
        public_events.extend(crate::runtime::shop_undo_wire::project_shop_undo_receipts(
            self.team_id, replica_tick, &accepted, undo_settlements,
        )?);
        let mut external_effects = Vec::new();
        static POLICIES: std::sync::LazyLock<crate::runtime::ProjectionPolicyRegistry> =
            std::sync::LazyLock::new(crate::runtime::ProjectionPolicyRegistry::secure_defaults);
        if let Some(id) = facts.iter().find_map(|fact| match &fact.audience {
            FactAudience::VisibilityPolicy(id) if !POLICIES.contains(id) => Some(id.clone()),
            _ => None,
        }) {
            return Err(ProjectionError::MissingProjectionPolicy(id.into_owned()));
        }
        let lap = crate::runtime::span_probe::span("tp.step.encode");
        // Action grace keeps an identity executable, not a public cue endpoint.
        // Build a narrower set only when a cue actually needs one.
        let cue_set = std::cell::OnceCell::new();
        let frozen = &self.frozen_pose;
        let cue_visible = || {
            if frozen.is_empty() { return visible; }
            cue_set.get_or_init(|| {
                let mut ids = visible.clone();
                for id in frozen { ids.remove(id); }
                ids
            })
        };
        let ordered = &mut self.step_rows;
        for (index, fact) in facts.iter().enumerate() {
            if let ObservableFact::Movement { source, .. } = &fact.fact {
                if self.frozen_pose.binary_search(source).is_ok() { continue; }
            }
            // Buffs have no standalone wire event. Validate their policy above
            // like every other fact, and keep the original slice for flights.
            if !audience_allows(&fact.audience, self.team_id) || matches!(fact.fact, ObservableFact::Buff { .. }) {
                continue;
            }
            let mut encoded = fact_entities_and_payload(&fact.fact, self.identity.team_id());
            if let ObservableFact::DamageTypes { by, source, amounts, fatal, .. } = &fact.fact {
                if *by != 0 && visible.contains(source) {
                    encoded.2 = crate::runtime::presentation_cue::DamageTypesPresentationCue::payload(*amounts, *fatal, *by);
                }
            }
            // build_pre_step has finished, and no identity changes during build_step.
            let subject = encoded.0.and_then(|id| replica_proto(&self.identity, id));
            ordered.push(StepRow {
                kind: fact.key.fact_kind,
                subject,
                ordinal: fact.key.local_ordinal,
                index,
                encoded,
            });
        }
        ordered.sort_unstable_by_key(|row| {
            (row.kind, row.subject.as_ref().map_or(0, |id| id.value), row.ordinal, row.index)
        });
        drop(lap);
        let lap = crate::runtime::span_probe::span("tp.step.project");
        let mut cues_seen = std::mem::take(&mut self.step_cues);
        for row in ordered.drain(..) {
            let fact = &facts[row.index];
            let encoded = row.encoded;
            // Control rows exist only for this team's own heroes.
            if matches!(fact.fact, ObservableFact::OwnerControl { .. } | ObservableFact::OwnerStatusEnded { .. } | ObservableFact::EnemySight { .. })
                && !matches!(fact.audience, FactAudience::Team(value) if value == self.team_id) {
                continue;
            }
            if let ObservableFact::OwnerEconomy { team, .. } | ObservableFact::OwnerShopUndo { team, .. } = &fact.fact {
                if *team != self.team_id || !matches!(fact.audience, FactAudience::Team(value) if value == self.team_id) {
                    continue;
                }
            }
            if let ObservableFact::CommittedEconomy { source, .. } = &fact.fact {
                let owns_economy = self.identity.replica_for(unpack_canonical(*source))
                    .and_then(|mapping| self.hash_entities.get(&mapping.replica_id.get()))
                    .is_some_and(|(_, _, components)| components.get(crate::runtime::DISCLOSED_GOLD_COMPONENT_SCHEMA_ID).is_some());
                if !owns_economy || !matches!(fact.audience, FactAudience::Team(team) if team == self.team_id) {
                    continue;
                }
            }
            // Test matches only: a player's own hits, without what this team does not see.
            if let ObservableFact::BattleLog { team, entry } = &fact.fact {
                let seen = |unit: u64| self.fallen.iter().find(|(canonical, _)| *canonical == unit).map(|(_, replica)| *replica)
                    .or_else(|| cue_visible().contains(&unit).then(|| replica_proto(&self.identity, unit)).flatten().map(|replica| replica.value));
                if let Some(payload) = (*team == self.team_id).then(|| entry.project(seen)).flatten() {
                    public_events.push(TeamPublicEvent { event_kind: fact.key.fact_kind as u32, subject: None, sanitized_payload: payload, stable_sub_index: fact.key.local_ordinal });
                }
                continue;
            }
            if let ObservableFact::DamageTypes { target, .. } = &fact.fact {
                if let Some((_, replica)) = self.fallen.iter().find(|(canonical, _)| canonical == target) {
                    public_events.push(TeamPublicEvent { event_kind: fact.key.fact_kind as u32, subject: Some(ProtoReplicaEntityId { value: *replica }),
                        sanitized_payload: encoded.2, stable_sub_index: 0 });
                    continue;
                }
            }
            // Settled cooldowns and charges reach every team that sees the hero, its own included: a
            // hook the authority alone runs (a channel an opposing effect ended, its on_channel_end
            // resetting the cooldown) changes them where our replica cannot (E401). Where our
            // replica predicted the same value, applying it changes nothing.
            // A cue is projected end by end on this team's sight.
            if let ObservableFact::Cue { .. } = &fact.fact {
                if is_flight_cue(fact) { continue; }
                let view = self.point_view.as_deref();
                let team = self.team_id;
                // Its own unit goes and takes its sight along: its team still sees it go, at the spot
                // it stood on, even when nothing else of the team sees there.
                let own_parting = matches!(&fact.fact, ObservableFact::Cue { source: Some(source), at_unit: None, .. }
                    if self.own_leavers.contains(source));
                project_cue(fact, cue_visible(), &self.identity, &|x, y| own_parting || view.is_some_and(|view|
                    crate::runtime::fog_grid::team_sees_point(view, team,
                        omoba_sim::Vec2::new(omoba_sim::Fixed64::from_raw(x), omoba_sim::Fixed64::from_raw(y)))),
                    &mut cues_seen, &mut public_events);
                continue;
            }
            // A cast's ground-point target reaches only the teams whose vision covers the point.
            if let ObservableFact::AbilityTarget { target: None, point: Some((x, y)), .. } = &fact.fact {
                let point = omoba_sim::Vec2::new(omoba_sim::Fixed64::from_raw(*x), omoba_sim::Fixed64::from_raw(*y));
                if !self.point_view.as_deref().is_some_and(|view|
                    crate::runtime::fog_grid::team_sees_point(view, self.team_id, point)) {
                    continue;
                }
            }
            project_encoded_fact(
                fact,
                encoded,
                row.subject,
                match &fact.fact {
                    ObservableFact::AbilityTarget { .. } | ObservableFact::Ability { .. }
                    | ObservableFact::AbilityArea { .. } | ObservableFact::OrderFiltered { .. }
                    | ObservableFact::DamageHeard { .. } | ObservableFact::CommittedAttack { .. }
                        => cue_visible(),
                    _ => visible,
                },
                &self.identity,
                &mut public_events,
                &mut external_effects,
            );
        }
        drop(lap);
        let _lap = crate::runtime::span_probe::span("tp.step.rest");
        if let Some(event) = self.pending_fog_event.take() { public_events.push(event); }
        for (&id, bytes) in &self.runtime_facts {
            if !self.hash_entities.contains_key(&id) { continue; }
            public_events.push(TeamPublicEvent { event_kind: crate::runtime::runtime_fact_state::EVENT_KIND,
                subject: Some(ProtoReplicaEntityId { value: id }), sanitized_payload: bytes.clone(), stable_sub_index: 0 });
        }
        // Components that change within a disclosed life (E541): this step's bytes while present,
        // one empty event when gone, so the replica never keeps a stale copy from its baseline.
        for ((kind, schema), holders) in STEP_COMPONENTS.into_iter().zip(&self.step_holders) {
            let shown = self.shown_step_components.entry(kind as u32).or_default();
            let mut now = BTreeSet::new();
            for &id in holders.union(shown) {
                let Some((_, _, components)) = self.hash_entities.get(&id) else { continue };
                let payload = match components.get(schema) { Some(bytes) => { now.insert(id); bytes.into_owned() }, None if shown.contains(&id) => Vec::new(), None => continue };
                public_events.push(TeamPublicEvent { event_kind: kind as u32, subject: Some(ProtoReplicaEntityId { value: id }),
                    sanitized_payload: payload, stable_sub_index: 0 });
            }
            *shown = now;
        }
        for (schema, id, bytes) in std::mem::take(&mut self.changed_visuals) {
            // Gone from this team's sight in this very frame: its transition says so.
            if !self.hash_entities.contains_key(&id) { continue; }
            let Some((_, kind)) = VISUAL_STATES.iter().find(|(visual, _)| *visual == schema) else { continue };
            public_events.push(TeamPublicEvent { event_kind: *kind as u32, subject: Some(ProtoReplicaEntityId { value: id }),
                sanitized_payload: bytes, stable_sub_index: 0 });
        }
        if frozen.is_empty() || !self.flight_cues.is_empty() || facts.iter().any(is_flight_cue) {
            advance_flight_cues(&mut self.flight_cues, facts, cue_visible(), &self.identity, &mut cues_seen, &mut public_events);
        }
        cues_seen.clear();
        self.step_cues = cues_seen;
        public_events.sort_by_key(|event| {
            (
                event.event_kind,
                event.subject.as_ref().map_or(0, |id| id.value),
                event.stable_sub_index,
            )
        });
        external_effects.sort_by(|left, right| {
            (
                left.effect_kind,
                left.visible_target.as_ref().map_or(0, |id| id.value),
                left.stable_sub_index,
                &left.sanitized_payload,
            )
                .cmp(&(
                    right.effect_kind,
                    right.visible_target.as_ref().map_or(0, |id| id.value),
                    right.stable_sub_index,
                    &right.sanitized_payload,
                ))
        });
        // local_ordinal is only unique per producer. Assign a team-safe ordinal
        // after sorting sanitized facts, without exposing the hidden producer.
        assign_presentation_ordinals(&mut public_events, &mut external_effects);
        self.follow_graced_movement(&public_events);
        for effect in &mut external_effects {
            let replica_id = effect.visible_target.as_ref().map_or(0, |id| id.value);
            if let Some(property) = self.hash_entities.property(replica_id) {
                effect.sanitized_payload.reserve_exact(4 + property.len());
                effect.sanitized_payload.extend_from_slice(b"PROP");
                effect.sanitized_payload.extend_from_slice(property);
            }
        }
        let mut accepted_inputs = accepted
            .into_iter()
            .filter(|input| input.team_id == self.team_id)
            .filter(|input| !super::input_scheme_transport::is_owner_setting_action(input.action_kind) ||
                super::input_scheme_transport::owner_setting_available(self.combat_preferences.as_ref(),self.view_epoch,input.action_kind,input.player_id))
            .filter_map(|input| {
                // New summon acknowledgements are notifications with redacted lives.
                if input.action_kind==super::direction_transport::ACTION_KIND
                    && !super::direction_transport::available(self.combat_preferences.as_ref(),self.view_epoch,input.player_id) {return None;}
                let actor = if super::input_scheme_transport::is_owner_setting_action(input.action_kind) && input.actor_canonical_id == 0 {
                    None
                } else {
                    Some(replica_proto(&self.identity, input.actor_canonical_id)?)
                };
                let target = input
                    .target_canonical_id
                    .and_then(|id| replica_proto(&self.identity, id));
                if input.target_canonical_id.is_some() && target.is_none() {
                    return None;
                }
                let projected = crate::game_proto::TeamAcceptedInput {
                    player_id: input.player_id,
                    input_id: input.input_id,
                    action_kind: input.action_kind,
                    actor,
                    target,
                    sanitized_payload: input.sanitized_payload,
                    stable_sub_index: 0,
                };
                if super::input_scheme_transport::is_owner_setting_action(projected.action_kind)
                    && super::input_scheme_transport::validate_owner_setting_ack(&projected).is_err() { return None; }
                if projected.action_kind==super::direction_transport::ACTION_KIND
                    && super::direction_transport::validate_projected_ack(&projected).is_err() {return None;}
                if super::direction_transport::reject_kind_alias(&projected).is_err() {return None;}
                if super::summon_transport::reject_kind_alias(&projected).is_err() {return None;}
                if projected.action_kind==super::summon_transport::ACTION_KIND
                    && super::summon_transport::validate_projected_ack(&projected).is_err() {return None;}
                Some(projected)
            })
            .collect::<Vec<_>>();
        accepted_inputs.sort_by_key(|input| (input.player_id, input.input_id));
        for (index, input) in accepted_inputs.iter_mut().enumerate() {
            input.stable_sub_index = index as u32;
        }
        Ok(Step {
            accepted_inputs,
            public_events,
            random_tapes: Vec::new(),
            external_effects,
        })
    }
}

fn audience_allows(audience: &FactAudience, team: u32) -> bool {
    matches!(audience, FactAudience::AllPlayers)
        || matches!(audience, FactAudience::Team(value) if *value == team)
        || matches!(audience, FactAudience::VisibilityPolicy(_))
}

pub(crate) fn assign_presentation_ordinals(public: &mut [TeamPublicEvent], external: &mut [SanitizedExternalEffect]) {
    for (index, effect) in external.iter_mut().enumerate() {
        effect.stable_sub_index = u32::try_from(index).expect("bounded team frame effects");
    }
    // Both lists can become renderer one-shots. Producer-local ordinals are
    // neither globally unique nor safe event identities across these lists.
    for (index, event) in public.iter_mut().enumerate() {
        event.stable_sub_index = u32::try_from(external.len().checked_add(index)
            .expect("bounded team frame events")).expect("bounded team frame events");
    }
}

/// Cues one team receives in a tick.
const MAX_TEAM_CUES_PER_TICK: usize = 64;

/// A cue's public event. An end this team does not see is never named. When the `at` end is hidden
/// but the `to` end shows, the cue plays there alone: a hidden caster's bolt still lands on a visible
/// victim, and nothing says where it came from.
fn project_cue(
    ordered: &OrderedFact,
    visible: &BTreeSet<u64>,
    identity: &TeamIdentityState,
    sees_point: &dyn Fn(i64, i64) -> bool,
    seen: &mut Vec<(u64, crate::runtime::presentation_cue::CueEnd)>,
    public: &mut Vec<TeamPublicEvent>,
) {
    use crate::runtime::presentation_cue::{CueEnd, CuePresentationCue};
    let ObservableFact::Cue { cue, source, at_unit, at_point, to_unit, to_point, radius_raw, duration_raw } = &ordered.fact else { return };
    if seen.len() >= MAX_TEAM_CUES_PER_TICK { return; }
    let end = |unit: &Option<u64>, point: Option<(i64, i64)>| -> Option<CueEnd> {
        match unit {
            Some(id) => visible.contains(id).then(|| replica_proto(identity, *id)).flatten().map(|replica| CueEnd::Unit(replica.value)),
            None => point.filter(|(x, y)| sees_point(*x, *y)).map(|(x, y)| CueEnd::Point(x, y)),
        }
    };
    let at = end(at_unit, Some(*at_point));
    let to = end(to_unit, *to_point);
    let (at, to) = match (at, to) {
        (Some(at), to) => (at, to),
        (None, Some(to)) => (to, None),
        (None, None) => return,
    };
    // The same cue at the same place this tick reads as one.
    if seen.contains(&(*cue, at)) { return; }
    seen.push((*cue, at));
    let source = source.filter(|id| visible.contains(id)).and_then(|id| replica_proto(identity, id)).map_or(0, |replica| replica.value);
    public.push(TeamPublicEvent {
        event_kind: ordered.key.fact_kind as u32,
        subject: None,
        sanitized_payload: CuePresentationCue::public_payload(*cue, source, at, to, *radius_raw, *duration_raw),
        stable_sub_index: ordered.key.local_ordinal,
    });
}

/// A flight's launch cue per projectile, whether this team's current disclosure of it has played it, and
/// whether any disclosure ever did.
type FlightCues = BTreeMap<u64, (OrderedFact, bool, bool)>;
/// How long the stand-in of a flight this team never saw lasts on its caster (Fixed64 raw, 1024 = 1 s).
const UNSEEN_FLIGHT_CUE_RAW: i64 = 410;
const MAX_TEAM_FLIGHT_CUES: usize = 512;

fn is_flight_cue(ordered: &OrderedFact) -> bool {
    matches!(ordered.fact, ObservableFact::Cue { at_unit: Some(_), .. })
        && ordered.key.local_ordinal >= crate::runtime::native::ability_projectile::FLIGHT_CUE_ORDINAL_BASE
}

/// The body of a flight is drawn on the flight's own entity, and a team only has that entity once it
/// is disclosed: some ticks after the launch, or mid flight when the flight comes into sight. So the
/// launch cue waits here until the flight retires and plays on each disclosure.
/// A flight that retires before this team ever had it (a hit at close range lands in the tick or two before a
/// new entity is disclosed) still shows once: its cue plays briefly on its caster, for a team that sees the
/// caster (project_cue needs the caster visible). Presentation only: what hits and who sees what are unchanged
/// (vfx inventory batch 26; the flight entity itself is still never named to a team that did not have it).
fn advance_flight_cues(
    held: &mut FlightCues,
    facts: &[OrderedFact],
    visible: &BTreeSet<u64>,
    identity: &TeamIdentityState,
    seen: &mut Vec<(u64, crate::runtime::presentation_cue::CueEnd)>,
    public: &mut Vec<TeamPublicEvent>,
) {
    for fact in facts {
        if let (true, ObservableFact::Cue { at_unit: Some(flight), .. }) = (is_flight_cue(fact), &fact.fact) {
            if held.len() < MAX_TEAM_FLIGHT_CUES { held.insert(*flight, (fact.clone(), false, false)); }
        }
    }
    for fact in facts {
        if let ObservableFact::Projectile { source, active: false, .. } = &fact.fact {
            let Some((launch, _, ever)) = held.remove(source) else { continue };
            if ever { continue; }
            let mut stand_in = launch;
            if let ObservableFact::Cue { at_unit, source: Some(caster), duration_raw, .. } = &mut stand_in.fact {
                // only a caster other than the flight itself (the flight was never this team's)
                if *caster == *source { continue; }
                *at_unit = Some(*caster);
                if *duration_raw <= 0 { *duration_raw = UNSEEN_FLIGHT_CUE_RAW; }
                project_cue(&stand_in, visible, identity, &|_, _| false, seen, public);
            }
        }
    }
    for (flight, (fact, played, ever)) in held.iter_mut() {
        if !visible.contains(flight) || replica_proto(identity, *flight).is_none() {
            *played = false;
        } else if !*played {
            let before = public.len();
            project_cue(fact, visible, identity, &|_, _| false, seen, public);
            *played = public.len() > before;
            *ever |= *played;
        }
    }
}

#[cfg(test)]
fn project_fact(
    ordered: &OrderedFact,
    visible: &BTreeSet<u64>,
    identity: &TeamIdentityState,
    public: &mut Vec<TeamPublicEvent>,
    external: &mut Vec<SanitizedExternalEffect>,
) {
    let encoded = fact_entities_and_payload(&ordered.fact, identity.team_id());
    let subject = encoded.0.and_then(|id| replica_proto(identity, id));
    project_encoded_fact(ordered, encoded, subject, visible, identity, public, external);
}

/// `encoded` is `fact_entities_and_payload` of the fact for this team.
fn project_encoded_fact(
    ordered: &OrderedFact,
    encoded: EncodedFact,
    source_replica: Option<ProtoReplicaEntityId>,
    visible: &BTreeSet<u64>,
    identity: &TeamIdentityState,
    public: &mut Vec<TeamPublicEvent>,
    external: &mut Vec<SanitizedExternalEffect>,
) {
    let (source, target, payload) = encoded;
    let source_visible = source.is_some_and(|id| visible.contains(&id));
    let target_visible = target.is_some_and(|id| visible.contains(&id));
    // A visible killer alone cannot identify an undisclosed victim, nor
    // should its id become the subject of a death when the victim has no id.
    if matches!(ordered.fact, ObservableFact::Death { .. }) && (!source_visible || source_replica.is_none()) {
        return;
    }
    // Source-less impact is not a global event. Remembered/forgotten targets
    // cannot anchor it, even if an inconsistent visibility set contains them.
    if matches!(ordered.fact, ObservableFact::ProjectileImpact { .. } | ObservableFact::AttackAvoided { .. } | ObservableFact::CriticalHit { .. }
        | ObservableFact::DamageTypes { .. })
        // The dead see nothing and are seen by none, but the hit that killed one this team still held is told.
        && (!target_visible && !matches!(ordered.fact, ObservableFact::DamageTypes { fatal: true, .. }) || target.and_then(|id| replica_proto(identity, id)).is_none()) {
        return;
    }
    // Where a cast landed: projected on the target, never on the caster. A unit target must be
    // disclosed to this team (a ground point was checked against its vision by the caller); the
    // caster's identity rides along only when this team sees the caster, else it stays 0.
    if let ObservableFact::AbilityTarget { source: caster, ability_id, rank, target: target_unit, point } = &ordered.fact {
        let subject = match target_unit {
            Some(id) => match visible.contains(id).then(|| replica_proto(identity, *id)).flatten() {
                Some(replica) => Some(replica),
                None => return,
            },
            None if point.is_some() => None,
            None => return,
        };
        let caster_replica = visible.contains(caster).then(|| replica_proto(identity, *caster)).flatten().map_or(0, |replica| replica.value);
        public.push(TeamPublicEvent {
            event_kind: ordered.key.fact_kind as u32,
            subject,
            sanitized_payload: crate::runtime::presentation_cue::AbilityTargetPresentationCue::public_payload(
                *ability_id, *rank, caster_replica, if target_unit.is_some() { None } else { *point }),
            stable_sub_index: ordered.key.local_ordinal,
        });
        return;
    }
    // An order filter's refusal (status_event ORDER_FILTER) reaches the teams that see the caster
    // or the holder: "ORF1", both units' replica ids for this team (0 for one it does not see),
    // then the ability. The caster's team refuses the same cast; the holder's runs the same hooks.
    if let ObservableFact::OrderFiltered { caster, holder, ability, verdict } = &ordered.fact {
        let id = |unit: &u64| visible.contains(unit).then(|| replica_proto(identity, *unit)).flatten().map_or(0, |replica| replica.value);
        let (caster_id, holder_id) = (id(caster), id(holder));
        if caster_id == 0 && holder_id == 0 { return; }
        public.push(TeamPublicEvent {
            event_kind: ordered.key.fact_kind as u32,
            subject: None,
            sanitized_payload: crate::runtime::native::order_filter::encode(caster_id, holder_id, ability, *verdict),
            stable_sub_index: ordered.key.local_ordinal,
        });
        return;
    }
    // Damage a unit's own statuses heard goes to its team alone (the fact's audience), naming the
    // attacker only while that team sees it (0 otherwise).
    if let ObservableFact::DamageHeard { holder, source, hit } = &ordered.fact {
        let id = |unit: &u64| visible.contains(unit).then(|| replica_proto(identity, *unit)).flatten().map_or(0, |replica| replica.value);
        let holder_id = id(holder);
        if holder_id == 0 { return; }
        public.push(TeamPublicEvent {
            event_kind: ordered.key.fact_kind as u32,
            subject: None,
            sanitized_payload: crate::runtime::native::heard_damage::encode(holder_id, id(source), *hit),
            stable_sub_index: ordered.key.local_ordinal,
        });
        return;
    }
    // Ability payload identifies the caster's skill, not a target-only impact.
    // A visible victim must never disclose a hidden/remembered caster's cast.
    if matches!(ordered.fact, ObservableFact::Ability { .. } | ObservableFact::AbilityArea { .. })
        && (!source_visible || source_replica.is_none()) {
        return;
    }
    let target_replica = target.and_then(|id| replica_proto(identity, id));
    // In sight, but its reveal still waits for the per-tick budget: the replica holds none of these
    // units yet, and the reveal will bring them as they are then.
    if (source.is_some() || target.is_some()) && source_replica.is_none() && target_replica.is_none() {
        return;
    }
    let authority_owned_combat = matches!(&ordered.audience,
        FactAudience::VisibilityPolicy(id)
            if id == omb_script_abi::types::projection_policy_ids::EXTERNAL_DIRECT_COMBAT);
    // A status is told by the whole status list of its unit (OwnerBuffVisual, the baseline); nobody reads this.
    if matches!(ordered.fact, ObservableFact::Buff { .. }) { return; }
    let hidden_source_requires_sanitizing = (!source_visible || authority_owned_combat)
        && target_visible
        && matches!(
            ordered.fact,
            ObservableFact::DirectCombat { .. }
                | ObservableFact::Projectile { .. }
                | ObservableFact::AreaEffect { .. }
                | ObservableFact::Collision { .. }
                | ObservableFact::RandomOutcome { .. }
        );
    if hidden_source_requires_sanitizing {
        external.push(SanitizedExternalEffect {
            effect_kind: ordered.key.fact_kind as u32,
            visible_target: target_replica,
            sanitized_payload: payload,
            stable_sub_index: ordered.key.local_ordinal,
        });
    } else if !authority_owned_combat && (source_visible || target_visible || source.is_none()) {
        public.push(TeamPublicEvent {
            event_kind: ordered.key.fact_kind as u32,
            subject: source_replica.or(target_replica),
            sanitized_payload: payload,
            stable_sub_index: ordered.key.local_ordinal,
        });
    }
}

fn fact_entities_and_payload(fact: &ObservableFact, viewer_team: u32) -> EncodedFact {
    match fact {
        ObservableFact::ProjectileImpact { target } => (None, Some(*target), b"HIT1".to_vec()),
        ObservableFact::AttackAvoided { target } => (None, Some(*target), b"AVD1".to_vec()),
        ObservableFact::CriticalHit {target}=>(None,Some(*target),b"CRT1".to_vec()),
        ObservableFact::BattleLog { .. } => (None, None, Vec::new()),
        // Without the name: `build_step` adds it for a team that sees the source.
        ObservableFact::DamageTypes { target, amounts, fatal, .. } => (None, Some(*target), crate::runtime::presentation_cue::DamageTypesPresentationCue::payload(*amounts, *fatal, 0)),
        ObservableFact::CommittedMana { source, state } => (Some(*source), None, state.encode()),
        ObservableFact::OwnerControl { source, batch, row } => (Some(*source), None, row.encode(*batch)),
        ObservableFact::OwnerStatusEnded { source, batch, buffs } => (Some(*source), None, crate::runtime::native::owner_status_end::encode(*batch, buffs)),
        ObservableFact::EnemySight { source, seen } => (Some(*source), None, crate::runtime::visibility::encode_disclosed_enemy_sight(*seen)),
        ObservableFact::CommittedAbilityRanks { source, ranks } => {
            let mut payload = Vec::with_capacity(ranks.len() * 4);
            for rank in ranks { payload.extend(rank.to_le_bytes()); }
            (Some(*source), None, payload)
        }
        ObservableFact::OwnerEconomy { state, .. } => (None, None, state.encode()),
        ObservableFact::OwnerShopUndo { state, .. } => (None, None, state.encode()),
        ObservableFact::CommittedEconomy { source, state } => (Some(*source), None, state.encode()),
        ObservableFact::CommittedEquipmentStats { source, hp_raw, max_hp_raw, speed_raw, armor_raw, attack_raw } => {
            let mut payload = Vec::with_capacity(40);
            for value in [hp_raw, max_hp_raw, speed_raw, armor_raw, attack_raw] { payload.extend(value.to_le_bytes()); }
            (Some(*source), None, payload)
        }
        ObservableFact::CommittedAttributes { source, strength_raw, agility_raw, intelligence_raw, attribute_hp_raw, base } => {
            let mut payload = Vec::with_capacity(44);
            for value in [strength_raw, agility_raw, intelligence_raw, attribute_hp_raw] { payload.extend(value.to_le_bytes()); }
            for value in base { payload.extend(value.to_le_bytes()); }
            (Some(*source), None, payload)
        }
        ObservableFact::CommittedAbilitySlots { source, abilities } => {
            let mut payload = Vec::with_capacity(abilities.len() * 2);
            for id in abilities { payload.extend(id.to_le_bytes()); }
            (Some(*source), None, payload)
        }
        ObservableFact::CommittedProgression { source, level, experience, experience_to_next, skill_points } => {
            let mut payload = Vec::with_capacity(16);
            for value in [level, experience, experience_to_next, skill_points] { payload.extend(value.to_le_bytes()); }
            (Some(*source), None, payload)
        }
        ObservableFact::CommittedAttack { source, elapsed_raw, sequence, phase } => {
            let mut payload = Vec::with_capacity(13);
            payload.extend(elapsed_raw.to_le_bytes());
            payload.extend(sequence.to_le_bytes());
            payload.push(*phase);
            (Some(*source), None, payload)
        }
        ObservableFact::CommittedVitals { source, hp_raw, max_hp_raw } => {
            let mut payload = Vec::with_capacity(16);
            payload.extend(hp_raw.to_le_bytes());
            payload.extend(max_hp_raw.to_le_bytes());
            (Some(*source), None, payload)
        }
        ObservableFact::CommittedIncomingDamage { source, bonus_raw } => {
            let mut payload = Vec::with_capacity(8);
            payload.extend(bonus_raw.to_le_bytes());
            (Some(*source), None, payload)
        }
        ObservableFact::CommittedStructure { source, state } => {
            let mut payload = Vec::with_capacity(state.len());
            payload.extend(state);
            (Some(*source), None, payload)
        }
        ObservableFact::CommittedCooldown { source, slot, remaining_raw } => {
            let mut payload = Vec::with_capacity(12);
            payload.extend(slot.to_le_bytes());
            payload.extend(remaining_raw.to_le_bytes());
            (Some(*source), None, payload)
        }
        ObservableFact::CommittedCharge { source, slot, charges, max, recharge_raw, remaining_raw } => {
            let mut payload = Vec::with_capacity(24);
            // 24 bytes LE: slot u32, charges u16, max u16, recharge i64, remaining i64.
            payload.extend(slot.to_le_bytes());
            payload.extend(charges.to_le_bytes());
            payload.extend(max.to_le_bytes());
            payload.extend(recharge_raw.to_le_bytes());
            payload.extend(remaining_raw.to_le_bytes());
            (Some(*source), None, payload)
        }
        ObservableFact::MovementPriority { source, active } => {
            let mut payload = Vec::with_capacity(1);
            payload.push(u8::from(*active));
            (Some(*source), None, payload)
        }
        ObservableFact::Movement {
            source,
            x_mm,
            y_mm,
            facing_ticks,
        } => {
            let mut payload = Vec::with_capacity(if facing_ticks.is_some() { 20 } else { 16 });
            payload.extend(x_mm.to_le_bytes());
            payload.extend(y_mm.to_le_bytes());
            if let Some(ticks) = facing_ticks {
                payload.extend(ticks.to_le_bytes());
            }
            (Some(*source), None, payload)
        }
        ObservableFact::Spawn {
            source,
            template_id,
            team,
        } => {
            let mut payload = Vec::with_capacity(12);
            payload.extend(template_id.to_le_bytes());
            payload.extend(team.to_le_bytes());
            (*source, None, payload)
        }
        ObservableFact::Death { source, killer } => (Some(*source), *killer, Vec::new()),
        ObservableFact::Ownership { source, team } => {
            let mut payload = Vec::with_capacity(4);
            payload.extend(team.to_le_bytes());
            (Some(*source), None, payload)
        }
        ObservableFact::DirectCombat {
            source,
            target,
            amount_milli,
        } => {
            let mut payload = Vec::with_capacity(8);
            payload.extend(amount_milli.to_le_bytes());
            (Some(*source), Some(*target), payload)
        }
        ObservableFact::Projectile {
            source,
            target,
            effect_id,
            active,
        } => {
            let mut payload = Vec::with_capacity(9);
            payload.extend(effect_id.to_le_bytes());
            payload.push(u8::from(*active));
            (Some(*source), *target, payload)
        }
        ObservableFact::AreaEffect {
            source,
            x_mm,
            y_mm,
            radius_mm,
        } => {
            let mut payload = Vec::with_capacity(24);
            payload.extend(x_mm.to_le_bytes());
            payload.extend(y_mm.to_le_bytes());
            payload.extend(radius_mm.to_le_bytes());
            (Some(*source), None, payload)
        }
        ObservableFact::Buff {
            source,
            target,
            effect_id,
            active,
        } => {
            let mut payload = Vec::with_capacity(9);
            payload.extend(effect_id.to_le_bytes());
            payload.push(u8::from(*active));
            (Some(*source), Some(*target), payload)
        }
        // Projected on its own (project_fact) before this table is consulted.
        ObservableFact::AbilityTarget { source, target, .. } => (Some(*source), *target, Vec::new()),
        ObservableFact::Cue { source, .. } => (*source, None, Vec::new()),
        ObservableFact::OrderFiltered { caster, .. } => (Some(*caster), None, Vec::new()),
        ObservableFact::DamageHeard { holder, .. } => (None, Some(*holder), Vec::new()),
        ObservableFact::AbilityArea {source, team, ability_id,rank,x_raw,y_raw,radius_raw,duration_raw} => {
            if *team == 0 || *team != viewer_team {return (None,None,Vec::new());}
            let payload = crate::runtime::presentation_cue::AbilityAreaPresentationCue::public_payload(
                *ability_id,*rank,*x_raw,*y_raw,*radius_raw,*duration_raw);
            (Some(*source),None,payload)
        },
        ObservableFact::Ability {
            source,
            ability_id,
            rank,
            caster_relocation,
            target,
        } => {
            use crate::runtime::presentation_cue::AbilityPresentationCue;
            let payload = match caster_relocation.filter(|(team, _, _)| *team != 0 && *team == viewer_team) {
                Some((_, x, y)) => AbilityPresentationCue::public_relocation_payload(*ability_id, *rank, x, y),
                None => AbilityPresentationCue::public_payload(*ability_id, *rank),
            };
            (Some(*source), *target, payload)
        }
        ObservableFact::Tower { source, action_id } => {
            let mut payload = Vec::with_capacity(8);
            payload.extend(action_id.to_le_bytes());
            (Some(*source), None, payload)
        }
        ObservableFact::Item {
            source,
            item_id,
            target,
        } => {
            let mut payload = Vec::with_capacity(8);
            payload.extend(item_id.to_le_bytes());
            (Some(*source), *target, payload)
        }
        ObservableFact::Hud {
            team,
            metric_id,
            value,
        } => {
            let mut payload = Vec::with_capacity(20);
            payload.extend(team.to_le_bytes());
            payload.extend(metric_id.to_le_bytes());
            payload.extend(value.to_le_bytes());
            (None, None, payload)
        }
        ObservableFact::Terminal {
            result_code,
            winning_team,
        } => {
            let mut payload = Vec::with_capacity(8);
            payload.extend(result_code.to_le_bytes());
            if let Some(team) = winning_team {
                payload.extend(team.to_le_bytes());
            }
            (None, None, payload)
        }
        ObservableFact::Collision {
            source,
            target,
            x_raw,
            y_raw,
        } => {
            let mut payload = Vec::with_capacity(16);
            payload.extend(x_raw.to_le_bytes());
            payload.extend(y_raw.to_le_bytes());
            (Some(*source), Some(*target), payload)
        }
        ObservableFact::RandomOutcome {
            source,
            target,
            value,
        } => {
            let mut payload = Vec::with_capacity(8);
            payload.extend(value.to_le_bytes());
            (Some(*source), Some(*target), payload)
        }
    }
}

/// What a team knew of the world at one tick, unencoded.
#[derive(Clone, Debug, Default)]
pub struct DisclosedWorld(Vec<(u64, ExpectedUnit)>);

impl DisclosedWorld {
    fn component(&self, replica_id: u64, schema_id: u32) -> Option<Cow<'_, [u8]>> {
        let at = self.0.binary_search_by_key(&replica_id, |row| row.0).ok()?;
        self.0[at].1.2.get(schema_id).filter(|_| schema_id != crate::runtime::native::owner_script_rows::SCHEMA_ID)
    }
    /// Completes the start this world was taken with.
    pub fn seal(&self, start: &mut TeamGameStart) {
        let world = encode_expected_units(self.0.iter().map(|(replica, unit)| (*replica, unit)));
        let hash = Sha256::digest(&world).to_vec();
        start.snapshot_manifest_hash = hash.clone();
        if let Some(snapshot) = &mut start.filtered_snapshot {
            snapshot.disclosed_world = world;
            snapshot.filtered_snapshot_hash = hash;
        }
    }
}

fn encode_expected_units<'a>(units: impl Iterator<Item = (u64, &'a ExpectedUnit)>) -> Vec<u8> {
    let mut disclosed_world = Vec::new();
    for (replica_id, (epoch, entity_kind, components)) in units {
        disclosed_world.extend_from_slice(&replica_id.to_be_bytes());
        disclosed_world.extend_from_slice(&epoch.to_be_bytes());
        disclosed_world.extend_from_slice(&entity_kind.to_be_bytes());
        let components = components.rows();
        disclosed_world.extend_from_slice(&(components.len() as u32).to_be_bytes());
        for (schema_id, bytes) in &components {
            disclosed_world.extend_from_slice(&schema_id.to_be_bytes());
            disclosed_world.extend_from_slice(&(bytes.len() as u32).to_be_bytes());
            disclosed_world.extend_from_slice(bytes);
        }
    }
    disclosed_world
}

fn replica_proto(identity: &TeamIdentityState, canonical: u64) -> Option<ProtoReplicaEntityId> {
    identity
        .replica_for(unpack_canonical(canonical))
        .filter(|mapping| mapping.visibility == MappingVisibility::Disclosed)
        .map(|mapping| ProtoReplicaEntityId {
            value: mapping.replica_id.get(),
        })
}

fn unpack_canonical(value: u64) -> CanonicalEntityKey {
    CanonicalEntityKey {
        id: value as u32,
        generation: (value >> 32) as u32,
    }
}

pub(crate) fn sort_transitions(transitions: &mut [Transition]) {
    transitions.sort_by_key(transition_sort_key);
}

fn transition_sort_key(value: &Transition) -> (u8, u64, u32) {
    match value.transition.as_ref() {
        Some(transition::Transition::Reveal(item)) => (
            0,
            item.replica_entity_id.as_ref().map_or(0, |id| id.value),
            item.stable_sub_index,
        ),
        Some(transition::Transition::Replace(item)) => (
            1,
            item.replica_entity_id.as_ref().map_or(0, |id| id.value),
            item.stable_sub_index,
        ),
        Some(transition::Transition::Hide(item)) => (
            2,
            item.replica_entity_id.as_ref().map_or(0, |id| id.value),
            item.stable_sub_index,
        ),
        Some(transition::Transition::Forget(item)) => (
            3,
            item.replica_entity_id.as_ref().map_or(0, |id| id.value),
            item.stable_sub_index,
        ),
        None => (u8::MAX, 0, 0),
    }
}

/// One disclosed unit in a team view hash: the authority's expected units and a replica's own take
/// the same bytes. A digest per unit lets the authority make them in parallel.
pub(crate) fn unit_view_digest<'a>(replica_id: u64, epoch: u64, entity_kind: u32,
    components: impl Iterator<Item = (u32, &'a [u8])>) -> [u8; 32] {
    thread_local! { static BYTES: std::cell::RefCell<Vec<u8>> = const { std::cell::RefCell::new(Vec::new()) }; }
    BYTES.with(|bytes| {
        let mut out = bytes.borrow_mut();
        out.clear();
        out.extend_from_slice(&replica_id.to_be_bytes());
        out.extend_from_slice(&epoch.to_be_bytes());
        out.extend_from_slice(&entity_kind.to_be_bytes());
        for (schema_id, bytes) in components {
            // Baseline-only (owner_script_rows): kept as the new life read it, never hashed.
            if schema_id == crate::runtime::native::owner_script_rows::SCHEMA_ID { continue; }
            out.extend_from_slice(&schema_id.to_be_bytes());
            out.extend_from_slice(&(bytes.len() as u64).to_be_bytes());
            out.extend_from_slice(bytes);
        }
        Sha256::digest(out.as_slice()).into()
    })
}

fn expected_team_hash(
    team: u32,
    tick: u64,
    entities: &UnitTable,
    undo_material: &[u8],
    combat_preferences: Option<&crate::game_proto::CombatPreferencesProjection>,
) -> [u8; 32] {
    let mut hasher = Sha256::new();
    hasher.update(crate::runtime::shop_undo_wire::CANONICAL_TEAM_VIEW_DOMAIN);
    hasher.update(team.to_be_bytes());
    hasher.update(tick.to_be_bytes());
    let units: Vec<_> = entities.iter().collect();
    let digests: Vec<[u8; 32]> = units.par_iter().with_min_len(64)
        .map(|(replica_id, (epoch, kind, components))| unit_view_digest(*replica_id, *epoch, *kind, components.rows().iter().map(|(schema, bytes)| (*schema, &**bytes)))).collect();
    for digest in &digests { hasher.update(digest); }
    crate::runtime::shop_undo_wire::mix_team_undo_material(&mut hasher, undo_material);
    crate::runtime::combat_transport::mix_projection_hash(&mut hasher, combat_preferences);
    hasher.finalize().into()
}

fn reveal_components(bytes: &[u8], team: u32) -> Vec<(u32, Vec<u8>)> {
    crate::runtime::expected_view::team_slices(bytes, team)
        .into_iter().map(|(schema, value)| (schema, value.into_owned())).collect()
}

#[cfg(test)]
fn team_safe_components(bytes: &[u8], team: u32) -> BTreeMap<u32, Vec<u8>> {
    reveal_components(bytes, team).into_iter().collect()
}

/// The team and the owning player a baseline's render state names.
fn render_team(baseline: &[u8]) -> Option<(u32, u32)> {
    crate::runtime::visibility::disclosed_slices(baseline).find(|row| row.0 == crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID)
        .and_then(|(_, bytes)| crate::runtime::decode_demo_render_state(bytes)).map(|state| (state.team_id, state.owner_player_id))
}

#[cfg(test)]
fn pad_frame(frame: TeamTickFrame, buckets: &[usize]) -> Result<PaddedTeamFrame, ProjectionError> {
    pad_frame_in(frame, buckets, FrameBuffers::default())
}

fn pad_frame_in(
    mut frame: TeamTickFrame,
    buckets: &[usize],
    buffers: FrameBuffers,
) -> Result<PaddedTeamFrame, ProjectionError> {
    if buckets.is_empty() {
        return Err(ProjectionError::EmptyPaddingBuckets);
    }
    let FrameBuffers { canonical: mut canonical_bytes, mut wire, padding } = buffers;
    canonical_bytes.reserve_exact(frame.encoded_len());
    frame.encode_raw(&mut canonical_bytes);
    let steady_empty = frame
        .pre_step
        .as_ref()
        .is_none_or(|pre| pre.transitions.is_empty())
        && frame.step.as_ref().is_none_or(|step| {
            step.accepted_inputs.is_empty()
                && step.public_events.is_empty()
                && step.random_tapes.is_empty()
                && step.external_effects.is_empty()
        })
        && frame.post_step.as_ref().is_none_or(|post| {
            post.component_repairs.is_empty()
                && post.entity_replaces.is_empty()
                && post.hash_checkpoint.is_none()
                && post.rebase_notice.is_none()
        });
    // Hidden-only activity has already been filtered before this point, so an
    // empty heartbeat has one canonical shape and carries no activity oracle.
    // Avoiding padding here keeps 120 Hz steady-state traffic within budget.
    if steady_empty {
        wire.extend_from_slice(&canonical_bytes);
        return Ok(PaddedTeamFrame {
            frame,
            canonical_bytes,
            wire_bytes: wire,
            padding_len: 0,
        });
    }
    // What the padding field alone adds to the encoding: a frame's fields encode independently, so
    // the search needs no encoding of the whole frame per probe.
    let mut padding_only = TeamTickFrame { padding, ..TeamTickFrame::default() };
    for bucket in buckets
        .iter()
        .copied()
        .filter(|size| *size >= canonical_bytes.len() && *size <= MAX_PADDED_TEAM_FRAME_BYTES)
    {
        let mut low = 0usize;
        let mut high = bucket - canonical_bytes.len();
        while low <= high {
            let padding_len = low + (high - low) / 2;
            padding_only.padding.resize(padding_len, 0);
            let wire_len = canonical_bytes.len() + padding_only.encoded_len();
            if wire_len == bucket {
                frame.padding = padding_only.padding;
                wire.reserve_exact(bucket);
                frame.encode_raw(&mut wire);
                let wire_bytes = wire;
                debug_assert_eq!(wire_bytes.len(), bucket);
                return Ok(PaddedTeamFrame {
                    frame,
                    canonical_bytes,
                    wire_bytes,
                    padding_len,
                });
            }
            if wire_len < bucket {
                low = padding_len.saturating_add(1);
            } else if padding_len == 0 {
                break;
            } else {
                high = padding_len - 1;
            }
        }
    }
    Err(ProjectionError::FrameTooLarge)
}

pub fn safe_mismatch_metadata(
    team_id: u32,
    replica_tick: u64,
    expected: &[u8; 32],
    received: &[u8; 32],
    disclosed_entity_count: usize,
) -> SafeMismatchMetadata {
    let mut expected_hash_prefix = [0; 8];
    let mut received_hash_prefix = [0; 8];
    expected_hash_prefix.copy_from_slice(&expected[..8]);
    received_hash_prefix.copy_from_slice(&received[..8]);
    SafeMismatchMetadata {
        team_id,
        replica_tick,
        expected_hash_prefix,
        received_hash_prefix,
        disclosed_entity_count: disclosed_entity_count.min(u32::MAX as usize) as u32,
    }
}

/// Explicit sanitizer used when an authoritative hidden AOE changes a visible
/// target. Only the effect class, visible replica target and bounded numeric
/// result cross the boundary; source, origin, radius and affected count do not.
pub fn sanitize_hidden_aoe_effect(
    visible_target: u64,
    amount_milli: i64,
    stable_sub_index: u32,
) -> SanitizedExternalEffect {
    SanitizedExternalEffect {
        effect_kind: crate::runtime::FactKind::AreaEffect as u32,
        visible_target: Some(ProtoReplicaEntityId {
            value: visible_target,
        }),
        sanitized_payload: amount_milli.to_le_bytes().to_vec(),
        stable_sub_index,
    }
}

/// The metadata a team bootstrap carries besides `build_team_bootstraps`' own (E553): the
/// compiled map identity and the current blocked regions (public), and the team's summoner
/// projection (team-private). Every bootstrap producer adds these, the server and the
/// in-process observer alike; a replica started without them navigates and places summons
/// with no terrain.
pub fn attach_bootstrap_metadata(world: &World, starts: &mut BTreeMap<u32, TeamGameStart>) {
    let blocked = crate::runtime::encode_public_blocked_regions(&world.read_resource::<crate::runtime::BlockedRegions>());
    let state = world.try_fetch::<crate::runtime::MobaMatch>();
    let map = state.as_ref().and_then(|state| state.config.map_id.as_deref())
        .and_then(omoba_template_ids::moba_map_by_name).map(crate::runtime::moba_map_layout::encode);
    for start in starts.values_mut() {
        if let Some(map) = &map { start.public_metadata.push(map.clone()); }
        start.public_metadata.push(crate::game_proto::DeterministicMetadata {
            namespace: crate::runtime::PUBLIC_BLOCKED_REGIONS_NAMESPACE.into(),
            key: crate::runtime::PUBLIC_BLOCKED_REGIONS_KEY.into(),
            schema_version: 1,
            value: blocked.clone(),
        });
        if let Some(state) = state.as_ref() {
            if state.config.teams.contains(&start.team_id) {
                start.team_private_metadata.push(crate::runtime::summoner_projection_metadata(state, start.team_id));
            }
        }
    }
}

#[cfg(test)]
mod deferred_w10 {
    use super::*;

    fn id(n: u64) -> u64 { (1u64 << 32) | n }

    fn reveal(n: u64) -> VisibilityTransition {
        let render = crate::runtime::DemoRenderState {
            x_raw: n as i64, y_raw: 0, team_id: 2, kind: 2, owner_player_id: 0,
        };
        VisibilityTransition::Reveal {
            canonical_id: id(n), effective_tick: 1,
            baseline: crate::runtime::visibility::encode_disclosed_baseline(&[
                (crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID, crate::runtime::encode_demo_render_state(render))
            ]),
        }
    }

    fn hide(canonical_id: u64, removed: bool) -> VisibilityTransition {
        VisibilityTransition::Hide {
            canonical_id, effective_tick: 2, disposition: RememberDisposition::Forget, removed,
        }
    }

    fn burst(n: u64) -> (TeamViewProjector, BTreeSet<u64>) {
        let mut p = TeamViewProjector::new(1, TeamProjectorConfig::default());
        let mut visible: BTreeSet<_> = (1..=n).map(id).collect();
        let first = p.build_frame(1, 1, &visible, (1..=n).map(reveal).collect(), &[], &Default::default()).unwrap();
        assert_eq!(first.frame.pre_step.unwrap().transitions.len(), 64);
        assert_eq!(p.pending_reveals.len(), n as usize - 64);
        assert!(p.identity.replica_for(unpack_canonical(id(n))).is_none());
        visible.remove(&id(n));
        (p, visible)
    }

    #[test]
    fn hide_129_before_first_mapping() {
        for removed in [false, true] {
            let (mut p, visible) = burst(129);
            let second = p.build_frame(2, 2, &visible, vec![hide(id(129), removed)], &[], &Default::default())
                .expect("a Hide for a still deferred first Reveal must not fail");
            assert_eq!(second.frame.pre_step.unwrap().transitions.len(), 64);
            assert!(p.pending_reveals.is_empty());
            assert_eq!(p.hash_entities.len(), 128);
            assert!(p.identity.replica_for(unpack_canonical(id(129))).is_none());
            for n in 1..=128 {
                assert_eq!(p.identity.replica_for(unpack_canonical(id(n))).unwrap().replica_id.get(), n);
            }
        }
    }

    /// 2026-12-29: a unit in sight whose reveal waits for the budget moved, and its movement went out
    /// naming nobody: every replica refused the frame.
    #[test]
    fn a_unit_whose_reveal_waits_moves_unsaid() {
        let (mut projector, mut visible) = burst(65);
        visible.insert(id(65));
        let movement = |n: u64| OrderedFact {
            key: crate::runtime::FactOrderingKey { tick: 1, phase: crate::runtime::FactPhase::PreStep, canonical_source_order: id(n),
                local_ordinal: 0, fact_kind: crate::runtime::FactKind::PreStepMovement },
            audience: FactAudience::VisibilityPolicy(omb_script_abi::types::projection_policy_ids::MOVEMENT.into()),
            fact: ObservableFact::Movement { source: id(n), x_mm: 5, y_mm: 6, facing_ticks: None },
        };
        let waiting = (1..=65).find(|n| projector.identity.replica_for(unpack_canonical(id(*n))).is_none()).expect("one waits");
        let told = (1..=65).find(|n| *n != waiting).unwrap();
        let step = projector.build_step(1, &visible, &[movement(told), movement(waiting)], vec![], &[], &[]).unwrap();
        let moved: Vec<_> = step.public_events.iter().filter(|event| event.event_kind == crate::runtime::FactKind::PreStepMovement as u32).collect();
        assert_eq!(moved.len(), 1);
        assert!(moved[0].subject.is_some());
    }
    #[test]
    fn hide_65_must_not_publish_a_stale_baseline() {
        let (mut p, visible) = burst(65);
        let second = p.build_frame(2, 2, &visible, vec![hide(id(65), false)], &[], &Default::default()).unwrap();
        assert!(second.frame.pre_step.unwrap().transitions.is_empty());
        assert!(p.pending_reveals.is_empty());
        let mut visible = visible;
        visible.insert(id(65));
        let mut fresh = reveal(65);
        if let VisibilityTransition::Reveal { effective_tick, .. } = &mut fresh { *effective_tick = 3; }
        p.build_frame(3, 3, &visible, vec![fresh], &[], &Default::default()).unwrap();
        assert_eq!(p.identity.replica_for(unpack_canonical(id(65))).unwrap().replica_id.get(), 65);
    }

    #[test]
    fn unrelated_unknown_hides_still_fail() {
        for target in [id(130), id(129) + (1u64 << 32), id(129)] {
            let (mut p, visible) = burst(129);
            let result = p.build_frame(2, 2, &visible, vec![hide(id(129), false), hide(target, true)], &[], &Default::default());
            assert!(matches!(result, Err(ProjectionError::Identity(TeamIdentityError::UnknownCanonical))));
        }
        let mut other = TeamViewProjector::new(2, TeamProjectorConfig::default());
        assert!(matches!(other.build_frame(2, 2, &BTreeSet::new(), vec![hide(id(129), false)], &[], &Default::default()),
            Err(ProjectionError::Identity(TeamIdentityError::UnknownCanonical))));
    }

    #[test]
    fn no_cancellation_for_visible_or_out_of_order_hide() {
        for (still_visible, tick) in [(true, 2u64), (false, 0), (false, 3)] {
            let (mut p, mut visible) = burst(129);
            if still_visible { visible.insert(id(129)); }
            let mut row = hide(id(129), false);
            if let VisibilityTransition::Hide { effective_tick, .. } = &mut row { *effective_tick = tick; }
            let result = p.build_frame(2, 2, &visible, vec![row], &[], &Default::default());
            assert!(matches!(result, Err(ProjectionError::Identity(TeamIdentityError::UnknownCanonical))));
        }
    }

    #[test]
    fn mapped_forget_stays_ordered_after_reveals() {
        let (mut p, mut visible) = burst(130);
        visible.remove(&id(1));
        let second = p.build_frame(2, 2, &visible, vec![hide(id(1), true), hide(id(130), true)], &[], &Default::default()).unwrap();
        let rows = second.frame.pre_step.unwrap().transitions;
        assert_eq!(rows.len(), 65);
        assert!(matches!(&rows[64].transition, Some(transition::Transition::Forget(_))));
        assert_eq!(p.pending_reveals.len(), 1);
        assert!(matches!(p.pending_reveals.front(), Some(VisibilityTransition::Reveal {canonical_id,..}) if *canonical_id==id(129)));
    }
}

#[cfg(test)]
mod ability_cue_projection_tests {
    use super::*;

    #[test]
    fn enemy_sight_reaches_only_the_units_own_team() {
        // E312: the opposing team never holds the enemy sight of a unit (it is its own sight).
        let schema=crate::runtime::DISCLOSED_ENEMY_SIGHT_COMPONENT_SCHEMA_ID;
        for owner in [0,7] {
            let bytes=crate::runtime::encode_disclosed_baseline(&[
                (crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID,crate::runtime::encode_demo_render_state(
                    crate::runtime::DemoRenderState {x_raw:0,y_raw:0,team_id:1,kind:1,owner_player_id:owner})),
                (schema,crate::runtime::encode_disclosed_enemy_sight(true))]);
            assert_eq!(team_safe_components(&bytes,1).get(&schema),Some(&vec![1,1]),"owner {owner}");
            assert!(!team_safe_components(&bytes,2).contains_key(&schema),"owner {owner}");
        }
    }

    #[test]
    fn buff_visual_state_shows_every_icon_to_the_owner_team_and_public_ones_to_others() {
        use crate::runtime::buff_visual_state::{BuffVisualState,SCHEMA_ID};
        // E216: stun is public (every v3 status held as `stun`); a hand-written icon no v3 status declares is not.
        let stun=omoba_template_ids::buff_by_name("stun").unwrap();
        assert!(omoba_template_ids::buff_is_public(stun));
        let private=(1..u16::MAX).map(omoba_template_ids::BuffId).find(|id|omoba_template_ids::buff_id_str(*id)!=""
            && !omoba_template_ids::buff_is_public(*id)).expect("a non-public buff");
        let state=BuffVisualState(vec![(stun.raw(),1024),(private.raw(),2048)]);
        let public=BuffVisualState(vec![(stun.raw(),1024)]).encode().unwrap();
        for owner in [0,7] {
            let bytes=crate::runtime::encode_disclosed_baseline(&[
                (crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID,crate::runtime::encode_demo_render_state(
                    crate::runtime::DemoRenderState {x_raw:0,y_raw:0,team_id:1,kind:1,owner_player_id:owner})),
                (SCHEMA_ID,state.encode().unwrap())]);
            let own=team_safe_components(&bytes,1);
            assert_eq!(own.get(&SCHEMA_ID),Some(&if owner!=0 {state.encode().unwrap()} else {public.clone()}),"owner {owner}");
            assert_eq!(team_safe_components(&bytes,2).get(&SCHEMA_ID),Some(&public),"the other team sees the public icon only");
        }
    }

    #[test]
    fn a_hidden_status_look_reaches_its_owner_team_only() {
        use crate::runtime::buff_visual_state::{BuffVisualState,SCHEMA_ID};
        // vfx inventory batch 26: a hidden status with a cue has a cue-only buff, not public (one exception below).
        let look=(1..u16::MAX).map(omoba_template_ids::BuffId)
            .find(|id|omoba_template_ids::buff_is_cue_only(*id)&&!omoba_template_ids::buff_is_public(*id)).expect("a cue-only status that is not public");
        let stun=omoba_template_ids::buff_by_name("stun").unwrap();
        let state=BuffVisualState(vec![(stun.raw(),1024),(look.raw(),2048)]);
        let public=BuffVisualState(vec![(stun.raw(),1024)]).encode().unwrap();
        let bytes=crate::runtime::encode_disclosed_baseline(&[
            (crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID,crate::runtime::encode_demo_render_state(
                crate::runtime::DemoRenderState {x_raw:0,y_raw:0,team_id:1,kind:1,owner_player_id:7})),
            (SCHEMA_ID,state.encode().unwrap())]);
        assert_eq!(team_safe_components(&bytes,1).get(&SCHEMA_ID),Some(&state.encode().unwrap()),"the owner team gets the look");
        assert_eq!(team_safe_components(&bytes,2).get(&SCHEMA_ID),Some(&public),"the other team never does");
    }

    #[test]
    fn only_the_seal_flame_is_a_public_cue_only_look() {
        // 使用者 2026-11-19（島左近封火要顯示）: a35e_seal's flame is the one hidden status every team sees; every other
        // hidden status with a cue stays with the unit's own team (status_buffs.lua CUE_ONLY_PUBLIC).
        let public:Vec<_>=(1..u16::MAX).map(omoba_template_ids::BuffId)
            .filter(|id|omoba_template_ids::buff_is_cue_only(*id)&&omoba_template_ids::buff_is_public(*id)).collect();
        let seal=omoba_template_ids::buff_by_name("a35e_seal").expect("a35e_seal has a cue-only buff");
        assert!(omoba_template_ids::buff_is_cue_only(seal),"the seal draws no icon");
        assert_eq!(public,vec![seal],"no other hidden status became public");
    }

    #[test]
    fn the_seal_flame_reaches_every_team_and_other_hidden_looks_do_not() {
        use crate::runtime::buff_visual_state::{BuffVisualState,SCHEMA_ID};
        let seal=omoba_template_ids::buff_by_name("a35e_seal").expect("a35e_seal has a cue-only buff");
        let stun=omoba_template_ids::buff_by_name("stun").unwrap();
        let others:Vec<_>=(1..u16::MAX).map(omoba_template_ids::BuffId)
            .filter(|id|omoba_template_ids::buff_is_cue_only(*id)&&*id!=seal).collect();
        assert!(!others.is_empty());
        // a look state lists its buffs by id
        let sorted=|mut entries:Vec<(u16,i64)>|{entries.sort_by_key(|entry|entry.0);BuffVisualState(entries)};
        let public=sorted(vec![(stun.raw(),1024),(seal.raw(),2048)]).encode().unwrap();
        // every other hidden status with a cue, one at a time on the unit with the seal: an enemy hero (owner 7)
        // and a creep (no owner); the other team gets the stun and the seal flame, never that look
        for other in &others {
            let state=sorted(vec![(stun.raw(),1024),(seal.raw(),2048),(other.raw(),512)]);
            for owner in [7,0] {
                let bytes=crate::runtime::encode_disclosed_baseline(&[
                    (crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID,crate::runtime::encode_demo_render_state(
                        crate::runtime::DemoRenderState {x_raw:0,y_raw:0,team_id:1,kind:1,owner_player_id:owner})),
                    (SCHEMA_ID,state.encode().unwrap())]);
                assert_eq!(team_safe_components(&bytes,2).get(&SCHEMA_ID),Some(&public),
                    "owner {owner}, look {}: the other team sees the seal flame and not the other hidden look",other.raw());
            }
        }
    }

    #[cfg(feature="kcp")]
    #[tokio::test]
    async fn authored_map_bursts_use_bounded_padding_and_round_trip_real_kcp_framing() {
        let config=TeamProjectorConfig::default();
        assert_eq!(config.size_buckets.last(),Some(&MAX_PADDED_TEAM_FRAME_BYTES));
        for size in [17*1024,50*1024,MAX_PADDED_TEAM_FRAME_BYTES+1] {
            let frame=TeamTickFrame {step:Some(Step {public_events:vec![TeamPublicEvent {
                event_kind:1,sanitized_payload:vec![7;size],..Default::default()}],..Default::default()}),..Default::default()};
            let result=pad_frame(frame,&config.size_buckets);
            if size>MAX_PADDED_TEAM_FRAME_BYTES {assert!(matches!(result,Err(ProjectionError::FrameTooLarge)));continue;}
            let padded=result.unwrap();
            assert!(config.size_buckets.contains(&padded.wire_bytes.len()));
            assert!(padded.wire_bytes.len()<=MAX_PADDED_TEAM_FRAME_BYTES);
            let (mut writer,mut reader)=tokio::io::duplex(2*MAX_PADDED_TEAM_FRAME_BYTES);
            crate::kcp::framing::write_framed(&mut writer,crate::wire_tags::TAG_TEAM_TICK_FRAME_V2,&padded.wire_bytes).await.unwrap();
            let (tag,bytes,wire_len)=crate::kcp::framing::read_framed(&mut reader).await.unwrap().unwrap();
            assert_eq!(tag,crate::wire_tags::TAG_TEAM_TICK_FRAME_V2);
            assert_eq!(bytes,padded.wire_bytes);
            assert!(wire_len<=MAX_PADDED_TEAM_FRAME_BYTES+5);
            assert_eq!(TeamTickFrame::decode(bytes.as_slice()).unwrap(),padded.frame);
        }
    }

    /// A unit ordered as a target and deleted in the same step stays disclosed one more frame (E175):
    /// its expected pose follows the movement facts the replica gets, as a living unit's does.
    #[test]
    fn a_graced_deleted_target_is_expected_where_its_last_movement_put_it() {
        use crate::runtime::visibility::canonical_disclosed_json;
        use crate::runtime::{Facing, FactKind, FactOrderingKey, FactPhase};
        let facing=|ticks|canonical_disclosed_json(&Facing(omoba_sim::Angle::from_ticks(ticks)));
        let source=(1u64<<32)|7;
        let base=|ticks|crate::runtime::encode_disclosed_baseline(&[
            (crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID,crate::runtime::encode_demo_render_state(
                crate::runtime::DemoRenderState {x_raw:0,y_raw:0,team_id:2,kind:1,owner_player_id:0})),
            (crate::runtime::DISCLOSED_FACING_COMPONENT_SCHEMA_ID,facing(ticks))]);
        for deleted in [false,true] {
            let x=if deleted {250} else {0};
            let mut projector=TeamViewProjector::new(1,TeamProjectorConfig::default());
            let id=projector.identity.disclose(CanonicalEntityKey {id:7,generation:1}).unwrap();
            projector.hash_entities.insert(id.replica_id.get(),(id.disclosure_epoch,0,Default::default()));
            let visible=BTreeSet::from([source]);
            projector.refresh_expected_visible_components(1,&visible,&BTreeMap::from([(source,base(1108))]));
            // Tick 2: the creep turns to 1125; when deleted it has no baseline, but grace keeps it visible.
            let now=if deleted {BTreeMap::new()} else {BTreeMap::from([(source,base(1125))])};
            projector.refresh_expected_visible_components(2,&visible,&now);
            let turn=OrderedFact {key:FactOrderingKey {tick:2,phase:FactPhase::PreStep,canonical_source_order:source,local_ordinal:0,fact_kind:FactKind::PreStepMovement},
                audience:FactAudience::VisibilityPolicy(omb_script_abi::types::projection_policy_ids::MOVEMENT.into()),
                fact:ObservableFact::Movement {source,x_mm:x,y_mm:0,facing_ticks:Some(1125)}};
            let step=projector.build_step(2,&visible,&[turn],vec![],&[],&[]).unwrap();
            let sent=step.public_events.iter().filter(|e|e.event_kind==FactKind::PreStepMovement as u32)
                .map(|e|i32::from_le_bytes(e.sanitized_payload[16..20].try_into().unwrap())).collect::<Vec<_>>();
            let expected=projector.hash_entities.get(&id.replica_id.get()).unwrap().2.get(crate::runtime::DISCLOSED_FACING_COMPONENT_SCHEMA_ID).unwrap().into_owned();
            assert_eq!(sent,[1125],"deleted={deleted}");
            assert_eq!(expected,facing(1125),"deleted={deleted}");
            let sent_x=step.public_events.iter().find(|e|e.event_kind==FactKind::PreStepMovement as u32)
                .map(|e|i64::from_le_bytes(e.sanitized_payload[0..8].try_into().unwrap())).unwrap();
            let render=projector.hash_entities.get(&id.replica_id.get()).unwrap().2.get(crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID).unwrap();
            assert_eq!(crate::runtime::decode_demo_render_state(&render).unwrap().x_raw,sent_x,"deleted={deleted}");
        }
    }

    #[test]
    fn buff_visual_state_projector_publishes_current_countdown_and_empty_state() {
        use crate::runtime::buff_visual_state::{BuffVisualState,SCHEMA_ID};
        assert!(crate::runtime::secure_replica_component_allowlist().contains(&SCHEMA_ID));
        let canonical=CanonicalEntityKey {id:7,generation:1};let source=(1u64<<32)|7;
        let id=omoba_template_ids::buff_by_name("slow").unwrap().raw();
        let mut projector=TeamViewProjector::new(1,TeamProjectorConfig::default());
        let mapping=projector.identity.disclose(canonical).unwrap();
        projector.hash_entities.insert(mapping.replica_id.get(),(mapping.disclosure_epoch,0,Default::default()));
        for (tick,state) in [(1,BuffVisualState(vec![(id,2048)])),(2,BuffVisualState(vec![(id,1024)])),(3,BuffVisualState(vec![]))] {
            let baseline=crate::runtime::encode_disclosed_baseline(&[
                (crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID,crate::runtime::encode_demo_render_state(
                    crate::runtime::DemoRenderState {x_raw:0,y_raw:0,team_id:1,kind:1,owner_player_id:7})),
                (SCHEMA_ID,state.encode().unwrap())]);
            let visible=BTreeSet::from([source]);
            projector.refresh_expected_visible_components(tick,&visible,&BTreeMap::from([(source,baseline)]));
            let step=projector.build_step(tick,&visible,&[],vec![],&[],&[]).unwrap();
            let events:Vec<_>=step.public_events.iter().filter(|event|event.event_kind==crate::runtime::FactKind::OwnerBuffVisual as u32).collect();
            assert_eq!(events.len(),1);assert_eq!(events[0].subject.as_ref().unwrap().value,mapping.replica_id.get());
            assert_eq!(events[0].sanitized_payload,state.encode().unwrap());
        }
    }

    #[test]
    fn public_channel_duration_remains_owner_team_only_and_clears() {
        use crate::runtime::buff_visual_state::{BuffVisualSnapshot,BuffVisualState,SCHEMA_ID};
        let id=omoba_template_ids::buff_by_name("recovery_channel").unwrap().raw();
        let canonical=CanonicalEntityKey {id:7,generation:1};let source=(1u64<<32)|7;
        let mut projector=TeamViewProjector::new(1,TeamProjectorConfig::default());let mapping=projector.identity.disclose(canonical).unwrap();
        projector.hash_entities.insert(mapping.replica_id.get(),(mapping.disclosure_epoch,0,Default::default()));
        for (tick,remaining) in [(1,1536),(2,1024),(3,0)] {
            let state=if remaining==0 {BuffVisualSnapshot {buffs:BuffVisualState(vec![]),channel_totals:vec![]}}
                else {BuffVisualSnapshot {buffs:BuffVisualState(vec![(id,remaining)]),channel_totals:vec![(id,3072)]}};
            let bytes=state.encode().unwrap();let baseline=crate::runtime::encode_disclosed_baseline(&[
                (crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID,crate::runtime::encode_demo_render_state(crate::runtime::DemoRenderState {x_raw:0,y_raw:0,team_id:1,kind:1,owner_player_id:7})),(SCHEMA_ID,bytes.clone())]);
            // recovery_channel is no v3 status: the other team gets the empty public snapshot.
            assert!(team_safe_components(&baseline,1).contains_key(&SCHEMA_ID));
            assert_eq!(team_safe_components(&baseline,2).get(&SCHEMA_ID),Some(&BuffVisualState(vec![]).encode().unwrap()));
            let visible=BTreeSet::from([source]);projector.refresh_expected_visible_components(tick,&visible,&BTreeMap::from([(source,baseline)]));
            let step=projector.build_step(tick,&visible,&[],vec![],&[],&[]).unwrap();
            let events:Vec<_>=step.public_events.iter().filter(|event|event.event_kind==crate::runtime::FactKind::OwnerBuffVisual as u32).collect();assert_eq!(events.len(),1);assert_eq!(events[0].sanitized_payload,bytes);
        }
        projector.hash_entities.clear();let hidden=projector.build_step(4,&BTreeSet::new(),&[],vec![],&[],&[]).unwrap();
        assert!(!hidden.public_events.iter().any(|event|event.event_kind==crate::runtime::FactKind::OwnerBuffVisual as u32));
    }

    #[test]
    fn runtime_facts_reach_each_team_as_events_never_as_replica_components() {
        use crate::runtime::runtime_fact_state::{LinkFact, RuntimeFactState, ZoneFact, EVENT_KIND, SCHEMA_ID};
        let render = |team_id| (crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID, crate::runtime::encode_demo_render_state(
            crate::runtime::DemoRenderState { x_raw: 0, y_raw: 0, team_id, kind: 3, owner_player_id: 0 }));
        let (caster, target) = ((1u64 << 32) | 7, (1u64 << 32) | 8);
        let zone_buff = omoba_template_ids::buff_by_name("ground_damage_zone").unwrap().raw();
        // The caster (team 1) holds a zone and is an illusion; its target is tethered to it.
        let caster_facts = RuntimeFactState { zones: vec![ZoneFact { key: 5, buff: zone_buff, center: (0, 0), end: (0, 0), radius_raw: 1024 }],
            links: vec![], illusion: true }.encode().unwrap();
        let target_facts = RuntimeFactState { links: vec![LinkFact { key: 6, source: caster, source_epoch: 0 }], ..Default::default() }.encode().unwrap();
        let baselines = BTreeMap::from([
            (caster, crate::runtime::encode_disclosed_baseline(&[render(1), (SCHEMA_ID, caster_facts)])),
            (target, crate::runtime::encode_disclosed_baseline(&[render(2), (SCHEMA_ID, target_facts)])),
        ]);
        let view = |team: u32, visible: &[u64]| {
            let mut projector = TeamViewProjector::new(team, TeamProjectorConfig::default());
            let mut ids = BTreeMap::new();
            for canonical in visible {
                let mapping = projector.identity.disclose(unpack_canonical(*canonical)).unwrap();
                projector.hash_entities.insert(mapping.replica_id.get(), (mapping.disclosure_epoch, 0, Default::default()));
                ids.insert(*canonical, (mapping.replica_id.get(), mapping.disclosure_epoch));
            }
            let visible: BTreeSet<u64> = visible.iter().copied().collect();
            projector.refresh_expected_visible_components(1, &visible, &baselines);
            assert!(projector.hash_entities.iter().all(|(_, (_, _, components))| components.get(SCHEMA_ID).is_none()),
                "the raw facts never reach a replica baseline or checkpoint");
            let step = projector.build_step(1, &visible, &[], vec![], &[], &[]).unwrap();
            let facts: BTreeMap<u64, RuntimeFactState> = step.public_events.iter().filter(|e| e.event_kind == EVENT_KIND)
                .map(|e| (e.subject.as_ref().unwrap().value, RuntimeFactState::decode(&e.sanitized_payload).unwrap())).collect();
            (facts, ids)
        };
        let (own, ids) = view(1, &[caster, target]);
        assert!(own[&ids[&caster].0].illusion, "the owner team knows its illusion");
        assert_eq!(own[&ids[&caster].0].zones.len(), 1);
        let link = own[&ids[&target].0].links[0];
        assert_eq!((link.source, link.source_epoch), ids[&caster], "the tether source as this team's replica");
        let (enemy, enemy_ids) = view(2, &[caster, target]);
        assert!(!enemy[&enemy_ids[&caster].0].illusion, "another team never learns which unit is an illusion");
        assert_ne!(enemy[&enemy_ids[&caster].0].zones[0].key, own[&ids[&caster].0].zones[0].key, "keys never correlate across teams");
        let (hidden, hidden_ids) = view(2, &[target]);
        assert!(!hidden.contains_key(&hidden_ids[&target].0), "a tether whose source is hidden is not sent");
    }

    #[test]
    fn public_range_projector_only_updates_current_disclosures() {
        use crate::runtime::attack_visual_state::{RANGE_SCHEMA_ID as SCHEMA,encode_range};
        let canonical=CanonicalEntityKey{id:7,generation:1};let source=(1u64<<32)|7;let mut projector=TeamViewProjector::new(1,TeamProjectorConfig::default());let mapping=projector.identity.disclose(canonical).unwrap();projector.hash_entities.insert(mapping.replica_id.get(),(mapping.disclosure_epoch,0,Default::default()));
        for (tick,raw) in [(1,256001),(2,102400),(3,0)]{let bytes=encode_range(omoba_sim::Fixed64::from_raw(raw)).unwrap();let baseline=crate::runtime::encode_disclosed_baseline(&[(crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID,crate::runtime::encode_demo_render_state(crate::runtime::DemoRenderState{x_raw:0,y_raw:0,team_id:2,kind:3,owner_player_id:0})),(SCHEMA,bytes.clone())]);let visible=BTreeSet::from([source]);projector.refresh_expected_visible_components(tick,&visible,&BTreeMap::from([(source,baseline)]));let step=projector.build_step(tick,&visible,&[],vec![],&[],&[]).unwrap();let events:Vec<_>=step.public_events.iter().filter(|e|e.event_kind==crate::runtime::FactKind::DisclosedAttackRange as u32).collect();assert_eq!(events.len(),1);assert_eq!(events[0].subject.as_ref().unwrap().value,mapping.replica_id.get());assert_eq!(events[0].sanitized_payload,bytes);}
        projector.hash_entities.clear();assert!(!projector.build_step(4,&BTreeSet::new(),&[],vec![],&[],&[]).unwrap().public_events.iter().any(|e|e.event_kind==crate::runtime::FactKind::DisclosedAttackRange as u32));
    }
    #[test]
    fn attack_visual_state_projector_updates_visible_enemy_and_idle() {
        use crate::runtime::attack_visual_state::{AttackVisualState, SCHEMA_ID};
        assert!(crate::runtime::secure_replica_component_allowlist().contains(&SCHEMA_ID));
        let canonical = CanonicalEntityKey { id: 7, generation: 1 };
        let source = (1u64 << 32) | 7;
        let mut projector = TeamViewProjector::new(1, TeamProjectorConfig::default());
        let mapping = projector.identity.disclose(canonical).unwrap();
        projector.hash_entities.insert(mapping.replica_id.get(), (mapping.disclosure_epoch, 0, Default::default()));
        for (tick, state) in [(1, AttackVisualState {critical:false, sequence: 9, phase: 1, paused: true, elapsed_raw: 40, duration_raw: 100 }),
            (2, AttackVisualState {critical:false, sequence: 9, phase: 2, paused: false, elapsed_raw: 60, duration_raw: 200 }), (3, Default::default())] {
            let baseline = crate::runtime::encode_disclosed_baseline(&[
                (crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID, crate::runtime::encode_demo_render_state(
                    crate::runtime::DemoRenderState { x_raw: 0, y_raw: 0, team_id: 2, kind: 1, owner_player_id: 9 })),
                (SCHEMA_ID, state.encode().unwrap())]);
            let visible = BTreeSet::from([source]);
            projector.refresh_expected_visible_components(tick, &visible, &BTreeMap::from([(source, baseline)]));
            let step = projector.build_step(tick, &visible, &[], vec![], &[], &[]).unwrap();
            let events: Vec<_> = step.public_events.iter().filter(|event| event.event_kind == crate::runtime::FactKind::AttackVisual as u32).collect();
            assert_eq!(events.len(), 1);
            assert_eq!(events[0].subject.as_ref().unwrap().value, mapping.replica_id.get());
            assert_eq!(events[0].sanitized_payload, state.encode().unwrap());
        }
        projector.hash_entities.clear();
        let hidden = projector.build_step(4, &BTreeSet::new(), &[], vec![], &[], &[]).unwrap();
        assert!(!hidden.public_events.iter().any(|event| event.event_kind == crate::runtime::FactKind::AttackVisual as u32));
    }

    #[test]
    fn combat_relation_projector_updates_current_disclosure_only() {
        use crate::runtime::{DisclosedCombatRelation,encode_disclosed_combat_relation,decode_disclosed_combat_relation,DISCLOSED_COMBAT_RELATION_COMPONENT_SCHEMA_ID as SCHEMA};
        let canonical=CanonicalEntityKey{id:7,generation:1};let source=(1u64<<32)|7;
        let mut projector=TeamViewProjector::new(1,TeamProjectorConfig::default());
        let mapping=projector.identity.disclose(canonical).unwrap();
        projector.hash_entities.insert(mapping.replica_id.get(),(mapping.disclosure_epoch,0,Default::default()));
        for (tick,alive,attackable) in [(1,true,false),(2,true,true),(3,false,false),(4,true,true)] {
            let relation=DisclosedCombatRelation{faction_kind:2,team_id:2,alive,attackable};
            let baseline=crate::runtime::encode_disclosed_baseline(&[(SCHEMA,encode_disclosed_combat_relation(relation).unwrap())]);
            let visible=BTreeSet::from([source]);projector.refresh_expected_visible_components(tick,&visible,&BTreeMap::from([(source,baseline)]));
            let step=projector.build_step(tick,&visible,&[],vec![],&[],&[]).unwrap();
            let events:Vec<_>=step.public_events.iter().filter(|event|event.event_kind==crate::runtime::FactKind::DisclosedCombatRelation as u32).collect();
            assert_eq!(events.len(),1);assert_eq!(events[0].subject.as_ref().unwrap().value,mapping.replica_id.get());
            assert_eq!(decode_disclosed_combat_relation(&events[0].sanitized_payload),Some(relation));assert_eq!(events[0].sanitized_payload.len(),8);
        }
        projector.hash_entities.clear();let hidden=projector.build_step(5,&BTreeSet::new(),&[],vec![],&[],&[]).unwrap();
        assert!(!hidden.public_events.iter().any(|event|event.event_kind==crate::runtime::FactKind::DisclosedCombatRelation as u32));
    }

    #[test]
    fn channel_visual_state_projector_discloses_visible_enemy_and_clears_channel() {
        use crate::runtime::channel_visual_state::{ChannelVisualState,SCHEMA_ID};
        assert!(crate::runtime::secure_replica_component_allowlist().contains(&SCHEMA_ID));
        let canonical=CanonicalEntityKey{id:7,generation:1};let source=(1u64<<32)|7;
        let mut projector=TeamViewProjector::new(1,TeamProjectorConfig::default());
        let mapping=projector.identity.disclose(canonical).unwrap();
        projector.hash_entities.insert(mapping.replica_id.get(),(mapping.disclosure_epoch,0,Default::default()));
        for (tick,state) in [(1,ChannelVisualState::None),(2,ChannelVisualState::Recall),(3,ChannelVisualState::None)] {
            let baseline=crate::runtime::encode_disclosed_baseline(&[
                (crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID,crate::runtime::encode_demo_render_state(
                    crate::runtime::DemoRenderState{x_raw:0,y_raw:0,team_id:2,kind:1,owner_player_id:9})),
                (SCHEMA_ID,state.encode())]);
            let visible=BTreeSet::from([source]);
            projector.refresh_expected_visible_components(tick,&visible,&BTreeMap::from([(source,baseline)]));
            let step=projector.build_step(tick,&visible,&[],vec![],&[],&[]).unwrap();
            let events:Vec<_>=step.public_events.iter().filter(|event|event.event_kind==crate::runtime::FactKind::ChannelVisual as u32).collect();
            assert_eq!(events.len(),1);assert_eq!(events[0].subject.as_ref().unwrap().value,mapping.replica_id.get());
            assert_eq!(ChannelVisualState::decode(&events[0].sanitized_payload),Some(state));
            assert_eq!(events[0].sanitized_payload.len(),5,"channel projection carries no private countdown or destination");
        }
        projector.hash_entities.clear();
        let hidden=projector.build_step(4,&BTreeSet::new(),&[],vec![],&[],&[]).unwrap();
        assert!(!hidden.public_events.iter().any(|event|event.event_kind==crate::runtime::FactKind::ChannelVisual as u32));
    }

    fn cue_fact(at_unit: Option<u64>, at_point: (i64, i64), to_unit: Option<u64>, to_point: Option<(i64, i64)>) -> OrderedFact {
        use crate::runtime::{FactKind, FactOrderingKey, FactPhase};
        OrderedFact {
            key: FactOrderingKey {tick:17, phase:FactPhase::PostStep, canonical_source_order:1, local_ordinal:(1<<24)+1, fact_kind:FactKind::Cue},
            audience: FactAudience::VisibilityPolicy(omb_script_abi::types::projection_policy_ids::HERO_ABILITY.into()),
            fact: ObservableFact::Cue {cue: 99, source: at_unit, at_unit, at_point, to_unit, to_point, radius_raw: 2048, duration_raw: 1024},
        }
    }

    #[test]
    fn cue_names_only_the_ends_a_team_sees() {
        use crate::runtime::presentation_cue::CuePresentationCue as Cue;
        let caster_key = CanonicalEntityKey { id: 7, generation: 1 };
        let target_key = CanonicalEntityKey { id: 42, generation: 1 };
        let caster = (1u64 << 32) | 7;
        let target = (1u64 << 32) | 42;
        let mut identity = TeamIdentityState::new(2);
        let caster_replica = identity.disclose(caster_key).unwrap().replica_id.get();
        let target_replica = identity.disclose(target_key).unwrap().replica_id.get();
        let project = |fact: &OrderedFact, visible: &[u64], points: bool| {
            let (mut seen, mut public) = (Vec::new(), Vec::new());
            project_cue(fact, &visible.iter().copied().collect(), &identity, &|_, _| points, &mut seen, &mut public);
            public.iter().map(|event| Cue::from_public_event(17, event, |_| Some(1)).unwrap().1).collect::<Vec<_>>()
        };
        let line = cue_fact(Some(caster), (0, 0), Some(target), None);
        // Both seen: the whole line, the numbers from the package.
        let both = project(&line, &[caster, target], false);
        assert_eq!((both[0].at_id, both[0].to_id, both[0].source_id), (caster_replica, target_replica, caster_replica));
        assert_eq!((both[0].radius_raw, both[0].duration_raw), (2048, 1024));
        // A hidden caster's bolt lands on the visible victim alone; nothing names the caster.
        let hidden_caster = project(&line, &[target], false);
        assert_eq!((hidden_caster[0].at_id, hidden_caster[0].to_id, hidden_caster[0].source_id), (target_replica, 0, 0));
        // A hidden target loses the direction only.
        let hidden_target = project(&line, &[caster], false);
        assert_eq!((hidden_target[0].at_id, hidden_target[0].to_id), (caster_replica, 0));
        // Neither end: nothing at all.
        assert!(project(&line, &[], true).is_empty());
        // A ground point under fog reaches nobody, and a fogged `to` point is not named.
        let ground = cue_fact(None, (1024, 2048), None, Some((4096, 4096)));
        assert!(project(&ground, &[], false).is_empty());
        let seen_ground = project(&ground, &[], true);
        assert_eq!((seen_ground[0].at_point, seen_ground[0].to_point), (Some((1024, 2048)), Some((4096, 4096))));
        let unit_to_fogged_point = cue_fact(Some(caster), (0, 0), None, Some((4096, 4096)));
        assert_eq!(project(&unit_to_fogged_point, &[caster], false)[0].to_point, None);
    }

    #[test]
    fn cues_merge_at_one_place_and_stop_at_the_team_bound() {
        let key = CanonicalEntityKey { id: 7, generation: 1 };
        let caster = (1u64 << 32) | 7;
        let mut identity = TeamIdentityState::new(2);
        identity.disclose(key).unwrap();
        let visible = BTreeSet::from([caster]);
        let (mut seen, mut public) = (Vec::new(), Vec::new());
        let fact = cue_fact(Some(caster), (0, 0), None, None);
        for _ in 0..3 { project_cue(&fact, &visible, &identity, &|_, _| false, &mut seen, &mut public); }
        assert_eq!(public.len(), 1, "the same cue at the same place is one effect");
        for x in 0..200 {
            let fact = cue_fact(None, (x * 1024, 0), None, None);
            project_cue(&fact, &visible, &identity, &|_, _| true, &mut seen, &mut public);
        }
        assert_eq!(public.len(), MAX_TEAM_CUES_PER_TICK);
    }

    #[test]
    fn flight_cue_plays_when_its_flight_is_disclosed_and_stops_with_the_flight() {
        use crate::runtime::presentation_cue::CuePresentationCue as Cue;
        use crate::runtime::native::ability_projectile::FLIGHT_CUE_ORDINAL_BASE;
        let flight = (1u64 << 32) | 42;
        let mut launch = cue_fact(Some(flight), (0, 0), None, None);
        launch.key.local_ordinal = FLIGHT_CUE_ORDINAL_BASE + 42;
        let retire = OrderedFact { key: launch.key.clone(), audience: launch.audience.clone(),
            fact: ObservableFact::Projectile { source: flight, target: None, effect_id: 0, active: false } };
        let mut identity = TeamIdentityState::new(2);
        let mut held = FlightCues::new();
        let step = |held: &mut FlightCues, identity: &TeamIdentityState, facts: &[OrderedFact], visible: &[u64]| {
            let (mut seen, mut public) = (Vec::new(), Vec::new());
            advance_flight_cues(held, facts, &visible.iter().copied().collect(), identity, &mut seen, &mut public);
            public
        };
        // Launch tick: the entity is not disclosed to anybody yet, and nothing leaks.
        assert!(step(&mut held, &identity, std::slice::from_ref(&launch), &[]).is_empty());
        assert!(step(&mut held, &identity, &[], &[flight]).is_empty(), "sight without a replica id names nothing");
        // Disclosed: it plays once, on the flight's replica.
        let replica = identity.disclose(CanonicalEntityKey { id: 42, generation: 1 }).unwrap().replica_id.get();
        let played = step(&mut held, &identity, &[], &[flight]);
        assert_eq!(Cue::from_public_event(17, &played[0], |_| Some(1)).unwrap().1.at_id, replica);
        assert!(step(&mut held, &identity, &[], &[flight]).is_empty(), "once per disclosure");
        // Out of sight and back mid flight: the new actor gets its body again.
        assert!(step(&mut held, &identity, &[], &[]).is_empty());
        assert_eq!(step(&mut held, &identity, &[], &[flight]).len(), 1);
        // Retired, even on the tick it launched: nothing stays behind.
        assert!(step(&mut held, &identity, std::slice::from_ref(&retire), &[flight]).is_empty());
        assert!(held.is_empty());
        assert!(step(&mut held, &identity, &[launch.clone(), retire.clone()], &[flight]).is_empty());
        assert!(held.is_empty());
        // A flight never counts as an ordinary cue, and the held rows are bounded.
        assert!(is_flight_cue(&launch) && !is_flight_cue(&cue_fact(Some(flight), (0, 0), None, None)));
        let many: Vec<_> = (0..MAX_TEAM_FLIGHT_CUES as u64 + 9).map(|id| {
            let mut row = launch.clone();
            row.fact = ObservableFact::Cue { at_unit: Some(id), cue: 99, source: None, at_point: (0, 0),
                to_unit: None, to_point: None, radius_raw: 0, duration_raw: 0 };
            row
        }).collect();
        step(&mut held, &identity, &many, &[]);
        assert_eq!(held.len(), MAX_TEAM_FLIGHT_CUES);
    }

    #[test]
    fn a_flight_retired_before_this_team_had_it_plays_briefly_on_a_caster_it_sees() {
        use crate::runtime::presentation_cue::CuePresentationCue as Cue;
        use crate::runtime::native::ability_projectile::FLIGHT_CUE_ORDINAL_BASE;
        let (caster, flight) = ((1u64 << 32) | 7, (1u64 << 32) | 42);
        let mut launch = cue_fact(Some(flight), (0, 0), None, None);
        launch.key.local_ordinal = FLIGHT_CUE_ORDINAL_BASE + 42;
        if let ObservableFact::Cue { source, duration_raw, .. } = &mut launch.fact { *source = Some(caster); *duration_raw = 0; }
        let retire = OrderedFact { key: launch.key.clone(), audience: launch.audience.clone(),
            fact: ObservableFact::Projectile { source: flight, target: None, effect_id: 0, active: false } };
        let mut identity = TeamIdentityState::new(2);
        let caster_replica = identity.disclose(CanonicalEntityKey { id: 7, generation: 1 }).unwrap().replica_id.get();
        let step = |held: &mut FlightCues, identity: &TeamIdentityState, facts: &[OrderedFact], visible: &[u64]| {
            let (mut seen, mut public) = (Vec::new(), Vec::new());
            advance_flight_cues(held, facts, &visible.iter().copied().collect(), identity, &mut seen, &mut public);
            public
        };
        // Launched and hit in the same tick, the flight never disclosed: once, briefly, on the caster.
        let mut held = FlightCues::new();
        let shown = step(&mut held, &identity, &[launch.clone(), retire.clone()], &[caster]);
        assert_eq!(shown.len(), 1);
        let (_, cue) = Cue::from_public_event(17, &shown[0], |_| Some(1)).unwrap();
        assert_eq!(cue.at_id, caster_replica, "on the caster, never on the undisclosed flight");
        assert_eq!(cue.duration_raw, UNSEEN_FLIGHT_CUE_RAW, "a loop look ends on its own");
        assert!(held.is_empty());
        // A team that does not see the caster gets nothing (who sees what is unchanged).
        assert!(step(&mut held, &identity, &[launch.clone(), retire.clone()], &[]).is_empty());
        // A flight this team did see plays on it as before, and its retirement adds nothing.
        let flight_replica = identity.disclose(CanonicalEntityKey { id: 42, generation: 1 }).unwrap().replica_id.get();
        step(&mut held, &identity, std::slice::from_ref(&launch), &[caster]);
        let played = step(&mut held, &identity, &[], &[caster, flight]);
        assert_eq!(Cue::from_public_event(17, &played[0], |_| Some(1)).unwrap().1.at_id, flight_replica);
        assert!(step(&mut held, &identity, std::slice::from_ref(&retire), &[caster]).is_empty(), "seen once: no stand-in");
    }

    #[test]
    fn cue_payload_round_trips_and_rejects_bad_input() {
        use crate::runtime::presentation_cue::{CueEnd, CuePresentationCue as Cue, PresentationCue};
        let event = |payload: Vec<u8>| TeamPublicEvent { event_kind: crate::runtime::FactKind::Cue as u32, subject: None,
            sanitized_payload: payload, stable_sub_index: (1 << 24) + 2 };
        let good = event(Cue::public_payload(99, 5, CueEnd::Unit(6), Some(CueEnd::Point(1024, -2048)), 2048, 1024));
        let (id, cue) = Cue::from_public_event(17, &good, |_| Some(3)).unwrap();
        assert_eq!(id >> 32, 17);
        assert_eq!(Cue::decode(&cue.encode()), Some(cue));
        assert!(matches!(PresentationCue::from_effect(id, &cue.encode(), 17), Some(PresentationCue::Cue(_))));
        // An `at` unit no longer known plays nowhere and is no error.
        assert!(Cue::from_public_event(17, &good, |_| None).is_none());
        // A cue with no id, a negative radius, or a cut payload is refused.
        assert!(Cue::from_public_event(17, &event(Cue::public_payload(0, 0, CueEnd::Point(0, 0), None, 0, 0)), |_| Some(1)).is_none());
        assert!(Cue::from_public_event(17, &event(Cue::public_payload(9, 0, CueEnd::Point(0, 0), None, -1, 0)), |_| Some(1)).is_none());
        assert!(Cue::from_public_event(17, &event(vec![b'C', b'U', b'E', b'1']), |_| Some(1)).is_none());
    }

    fn cast_target_fact(caster: u64, target: Option<u64>, point: Option<(i64, i64)>) -> OrderedFact {
        use crate::runtime::{FactKind, FactOrderingKey, FactPhase};
        OrderedFact {
            key: FactOrderingKey {tick:17, phase:FactPhase::PostStep, canonical_source_order:caster, local_ordinal:1, fact_kind:FactKind::Ability},
            audience: FactAudience::VisibilityPolicy(omb_script_abi::types::projection_policy_ids::HERO_ABILITY.into()),
            fact: ObservableFact::AbilityTarget {source: caster, ability_id: 77, rank: 2, target, point},
        }
    }

    #[test]
    fn cast_target_cue_reaches_only_teams_that_see_the_target_and_names_only_a_seen_caster() {
        use crate::runtime::presentation_cue::AbilityTargetPresentationCue as Cue;
        let caster_key = CanonicalEntityKey { id: 7, generation: 1 };
        let target_key = CanonicalEntityKey { id: 42, generation: 1 };
        let caster = (u64::from(caster_key.generation) << 32) | u64::from(caster_key.id);
        let target = (u64::from(target_key.generation) << 32) | u64::from(target_key.id);
        let mut identity = TeamIdentityState::new(2);
        let caster_replica = identity.disclose(caster_key).unwrap().replica_id.get();
        let target_replica = identity.disclose(target_key).unwrap().replica_id.get();
        let fact = cast_target_fact(caster, Some(target), None);
        let decode = |event: &TeamPublicEvent| Cue::from_public_event(17, event, |_| Some(1)).unwrap().1;
        let project = |identity: &TeamIdentityState, visible: &[u64]| {
            let (mut public, mut external) = (Vec::new(), Vec::new());
            project_fact(&fact, &visible.iter().copied().collect(), identity, &mut public, &mut external);
            assert!(external.is_empty());
            public
        };
        // Both seen: the cue plays at the target and names the caster.
        let both = project(&identity, &[caster, target]);
        assert_eq!(both.len(), 1);
        assert_eq!(both[0].subject.as_ref().unwrap().value, target_replica);
        let cue = decode(&both[0]);
        assert_eq!((cue.caster_id, cue.target_id, cue.ability_id, cue.rank, cue.point), (caster_replica, target_replica, 77, 2, None));
        // A hidden caster: only the target-side effect, no caster identity.
        let target_only = project(&identity, &[target]);
        assert_eq!(target_only.len(), 1);
        assert_eq!(decode(&target_only[0]).caster_id, 0, "a hidden caster is never named");
        // A team that does not see the target receives nothing, even when it sees the caster.
        assert!(project(&identity, &[caster]).is_empty());
        assert!(project(&identity, &[]).is_empty());
        // A remembered (no longer disclosed) target does not anchor it either.
        identity.remember(target_key).unwrap();
        assert!(project(&identity, &[caster, target]).is_empty());
    }

    #[test]
    fn cast_target_cue_at_a_ground_point_reaches_only_teams_whose_vision_covers_it() {
        use crate::runtime::presentation_cue::AbilityTargetPresentationCue as Cue;
        use crate::runtime::visibility::{CommittedVisionSource, WaveBReadView};
        use omoba_sim::{Fixed64, Vec2};
        let caster_key = CanonicalEntityKey { id: 7, generation: 1 };
        let caster = (u64::from(caster_key.generation) << 32) | u64::from(caster_key.id);
        let point = (100 * 1024, 0);
        let fact = cast_target_fact(caster, None, Some(point));
        let view = |team: u32, x: i32| std::sync::Arc::new(WaveBReadView {
            tick: 17, entities: vec![].into(), brush_regions: Vec::new().into(), vision_occluders: vec![].into(),
            vision_sources: vec![CommittedVisionSource { canonical_id: 99, team, position: Vec2::new(Fixed64::from_i32(x), Fixed64::ZERO),
                radius: Fixed64::from_i32(10), detection_level: 0, ignores_terrain: false, sees_high_ground: false }].into(),
        });
        let mut projector = TeamViewProjector::new(1, TeamProjectorConfig::default());
        let cast_events = |step: &Step| step.public_events.iter()
            .filter(|event| event.sanitized_payload.starts_with(b"ATG1")).cloned().collect::<Vec<_>>();
        // Team 1 has vision on the point; the caster is not disclosed to it.
        projector.point_view = Some(view(1, 95));
        let seen = projector.build_step(17, &BTreeSet::new(), std::slice::from_ref(&fact), vec![], &[], &[]).unwrap();
        let events = cast_events(&seen);
        assert_eq!(events.len(), 1);
        assert!(events[0].subject.is_none(), "a ground point anchors on no unit");
        let cue = Cue::from_public_event(17, &events[0], |_| Some(1)).unwrap().1;
        assert_eq!((cue.caster_id, cue.target_id, cue.point), (0, 0, Some(point)));
        // Vision elsewhere, another team's vision there, or no committed view: nothing.
        projector.point_view = Some(view(1, -95));
        assert!(cast_events(&projector.build_step(17, &BTreeSet::new(), std::slice::from_ref(&fact), vec![], &[], &[]).unwrap()).is_empty());
        projector.point_view = Some(view(2, 95));
        assert!(cast_events(&projector.build_step(17, &BTreeSet::new(), std::slice::from_ref(&fact), vec![], &[], &[]).unwrap()).is_empty());
        projector.point_view = None;
        assert!(cast_events(&projector.build_step(17, &BTreeSet::new(), std::slice::from_ref(&fact), vec![], &[], &[]).unwrap()).is_empty());
    }

    #[test]
    fn critical_hit_cue_requires_visible_disclosed_target() {
        use crate::runtime::{FactKind, FactOrderingKey, FactPhase};
        let target = CanonicalEntityKey { id: 42, generation: 1 };
        let canonical = (u64::from(target.generation) << 32) | u64::from(target.id);
        let mut identity = TeamIdentityState::new(1);
        let mapping = identity.disclose(target).unwrap();
        let fact = OrderedFact {
            key: FactOrderingKey {tick:17, phase:FactPhase::PostStep,
                canonical_source_order:canonical, local_ordinal:2, fact_kind:FactKind::CriticalHit},
            audience:FactAudience::VisibilityPolicy(omb_script_abi::types::projection_policy_ids::PROJECTILE.into()),
            fact:ObservableFact::CriticalHit {target:canonical},
        };
        let mut public=Vec::new(); let mut external=Vec::new();
        let visible=BTreeSet::from([canonical]);
        project_fact(&fact,&visible,&identity,&mut public,&mut external);
        assert_eq!(public.len(),1);
        assert_eq!(public[0].subject.as_ref().unwrap().value,mapping.replica_id.get());
        assert_eq!(public[0].sanitized_payload,b"CRT1");
        assert!(external.is_empty());
        public.clear();
        project_fact(&fact,&BTreeSet::new(),&identity,&mut public,&mut external);
        assert!(public.is_empty());
        identity.remember(target).unwrap();
        project_fact(&fact,&visible,&identity,&mut public,&mut external);
        assert!(public.is_empty());
        identity.forget(target).unwrap();
        project_fact(&fact,&visible,&identity,&mut public,&mut external);
        assert!(public.is_empty() && external.is_empty());
    }

    /// The types of a hit are told only of a unit in sight, and read back as they were.
    #[test]
    fn damage_types_need_a_visible_target() {
        use crate::runtime::{presentation_cue::DamageTypesPresentationCue, FactKind, FactOrderingKey, FactPhase};
        let target = CanonicalEntityKey { id: 42, generation: 1 };
        let canonical = (u64::from(target.generation) << 32) | u64::from(target.id);
        let mut identity = TeamIdentityState::new(1);
        let mapping = identity.disclose(target).unwrap();
        let fact = OrderedFact {
            key: FactOrderingKey { tick: 17, phase: FactPhase::PostStep, canonical_source_order: canonical, local_ordinal: 0, fact_kind: FactKind::DamageTypes },
            audience: FactAudience::VisibilityPolicy(omb_script_abi::types::projection_policy_ids::PROJECTILE.into()),
            fact: ObservableFact::DamageTypes { target: canonical, by: 9, source: 77, amounts: [2, 387, 5, 40], fatal: true },
        };
        let (mut public, mut external) = (Vec::new(), Vec::new());
        let hurt = OrderedFact { fact: ObservableFact::DamageTypes { target: canonical, by: 9, source: 77, amounts: [2, 387, 5, 40], fatal: false }, ..fact.clone() };
        project_fact(&hurt, &BTreeSet::new(), &identity, &mut public, &mut external);
        project_fact(&fact, &BTreeSet::new(), &TeamIdentityState::new(1), &mut public, &mut external);
        assert!(public.is_empty());
        project_fact(&fact, &BTreeSet::new(), &identity, &mut public, &mut external);
        let (_, cue) = DamageTypesPresentationCue::from_public_event(17, &public[0], |id| (id == mapping.replica_id.get()).then_some(3)).unwrap();
        assert_eq!((cue.amounts, cue.fatal, cue.disclosure_epoch), ([2, 387, 5, 40], true, 3));
        assert_eq!(DamageTypesPresentationCue::decode(&cue.encode()), Some(cue));
    }

    #[test]
    fn attack_avoidance_cue_requires_visible_disclosed_target() {
        use crate::runtime::{FactKind, FactOrderingKey, FactPhase};
        let target = CanonicalEntityKey { id: 42, generation: 1 };
        let canonical = (u64::from(target.generation) << 32) | u64::from(target.id);
        let mut identity = TeamIdentityState::new(1);
        let mapping = identity.disclose(target).unwrap();
        let fact = OrderedFact {
            key: FactOrderingKey {tick:17, phase:FactPhase::PostStep,
                canonical_source_order:canonical, local_ordinal:2, fact_kind:FactKind::AttackAvoided},
            audience:FactAudience::VisibilityPolicy(omb_script_abi::types::projection_policy_ids::PROJECTILE.into()),
            fact:ObservableFact::AttackAvoided {target:canonical},
        };
        let mut public=Vec::new(); let mut external=Vec::new();
        let visible=BTreeSet::from([canonical]);
        project_fact(&fact,&visible,&identity,&mut public,&mut external);
        assert_eq!(public.len(),1);
        assert_eq!(public[0].subject.as_ref().unwrap().value,mapping.replica_id.get());
        assert_eq!(public[0].sanitized_payload,b"AVD1");
        assert!(external.is_empty());
        public.clear();
        project_fact(&fact,&BTreeSet::new(),&identity,&mut public,&mut external);
        assert!(public.is_empty());
        identity.remember(target).unwrap();
        project_fact(&fact,&visible,&identity,&mut public,&mut external);
        assert!(public.is_empty());
        identity.forget(target).unwrap();
        project_fact(&fact,&visible,&identity,&mut public,&mut external);
        assert!(public.is_empty() && external.is_empty());
    }

    #[test]
    fn projectile_impact_cue_requires_visible_disclosed_target() {
        use crate::runtime::{FactKind, FactOrderingKey, FactPhase};
        let target = CanonicalEntityKey { id: 42, generation: 1 };
        let canonical = (u64::from(target.generation) << 32) | u64::from(target.id);
        let mut identity = TeamIdentityState::new(1);
        let mapping = identity.disclose(target).unwrap();
        let fact = OrderedFact {
            key: FactOrderingKey {tick:17, phase:FactPhase::PostStep,
                canonical_source_order:canonical, local_ordinal:2, fact_kind:FactKind::ProjectileImpact},
            audience:FactAudience::VisibilityPolicy(omb_script_abi::types::projection_policy_ids::PROJECTILE.into()),
            fact:ObservableFact::ProjectileImpact {target:canonical},
        };
        let mut public=Vec::new(); let mut external=Vec::new();
        let visible=BTreeSet::from([canonical]);
        project_fact(&fact,&visible,&identity,&mut public,&mut external);
        assert_eq!(public.len(),1);
        assert_eq!(public[0].subject.as_ref().unwrap().value,mapping.replica_id.get());
        assert_eq!(public[0].sanitized_payload,b"HIT1");
        assert!(external.is_empty());
        public.clear();
        project_fact(&fact,&BTreeSet::new(),&identity,&mut public,&mut external);
        assert!(public.is_empty());
        identity.remember(target).unwrap();
        project_fact(&fact,&visible,&identity,&mut public,&mut external);
        assert!(public.is_empty());
        identity.forget(target).unwrap();
        project_fact(&fact,&visible,&identity,&mut public,&mut external);
        assert!(public.is_empty() && external.is_empty());
    }

    #[test]
    fn ability_cue_ordinals_do_not_collide_with_damage_or_other_producers() {
        let mut external = vec![SanitizedExternalEffect {stable_sub_index: 0, ..Default::default()}; 2];
        let mut public = vec![TeamPublicEvent {stable_sub_index: 0, ..Default::default()}; 3];
        assign_presentation_ordinals(&mut public, &mut external);
        let ids: Vec<_> = external.iter().map(|event| event.stable_sub_index)
            .chain(public.iter().map(|event| event.stable_sub_index)).collect();
        assert_eq!(ids, vec![0, 1, 2, 3, 4]);
        assign_presentation_ordinals(&mut public, &mut external);
        assert_eq!(public.iter().map(|event| event.stable_sub_index).collect::<Vec<_>>(), vec![2, 3, 4]);
    }

    #[test]
    fn ability_cue_projection_never_uses_visible_target_for_hidden_caster() {
        use crate::runtime::{FactKind, FactOrderingKey, FactPhase};
        let caster = CanonicalEntityKey { id: 41, generation: 1 };
        let target = CanonicalEntityKey { id: 42, generation: 1 };
        let canonical = |key: CanonicalEntityKey| (u64::from(key.generation) << 32) | u64::from(key.id);
        let mut identity = TeamIdentityState::new(1);
        let caster_mapping = identity.disclose(caster).unwrap();
        identity.disclose(target).unwrap();
        identity.remember(caster).unwrap();
        let mut fact = OrderedFact {
            key: FactOrderingKey { tick: 17, phase: FactPhase::PostStep,
                canonical_source_order: canonical(caster), local_ordinal: 2, fact_kind: FactKind::Ability },
            audience: FactAudience::AllPlayers,
            fact: ObservableFact::Ability {source: canonical(caster), ability_id: 123, rank: 0, caster_relocation: None, target: Some(canonical(target))},
        };
        let mut public = Vec::new();
        let mut external = Vec::new();
        let target_only = BTreeSet::from([canonical(target)]);
        project_fact(&fact, &target_only, &identity, &mut public, &mut external);
        assert!(public.is_empty() && external.is_empty());
        project_fact(&fact, &BTreeSet::from([canonical(caster), canonical(target)]),
            &identity, &mut public, &mut external);
        assert!(public.is_empty() && external.is_empty());
        identity.forget(caster).unwrap();
        project_fact(&fact, &target_only, &identity, &mut public, &mut external);
        assert!(public.is_empty() && external.is_empty());
        let current = identity.disclose(caster).unwrap();
        assert_ne!(current.replica_id, caster_mapping.replica_id);
        // Disclosed caster may cast at a hidden target, but the public payload
        // must remain exactly the skill ID, with no target or coordinates.
        project_fact(&fact, &BTreeSet::from([canonical(caster)]), &identity, &mut public, &mut external);
        assert_eq!(public.len(), 1);
        assert_eq!(public[0].subject.as_ref().unwrap().value, current.replica_id.get());
        assert_eq!(public[0].sanitized_payload, 123_u64.to_le_bytes());
        assert!(external.is_empty());
        public.clear();
        fact.fact = ObservableFact::Ability {source: canonical(caster), ability_id: 123, rank: 0, caster_relocation: None, target: None};
        project_fact(&fact, &BTreeSet::new(), &identity, &mut public, &mut external);
        assert!(public.is_empty() && external.is_empty());
    }
}

/// Ticks of expected checkpoint digests retained per team for diagnostics.
pub const EXPECTED_DIGEST_TICKS: usize = 128;
/// Full expected snapshots kept for the exact bytes of a recent mismatch.
pub const EXPECTED_SNAPSHOT_TICKS: usize = 4;

/// Every disclosed component's bytes keyed by (replica id, schema id).
pub type ComponentBytes = BTreeMap<(u64, u32), Vec<u8>>;

pub fn component_bytes<E: ComponentSource>(entities: &BTreeMap<u64, E>) -> ComponentBytes {
    let mut out = BTreeMap::new();
    for (replica_id, entity) in entities {
        for (schema_id, bytes) in entity.components() {
            if *schema_id == crate::runtime::native::owner_script_rows::SCHEMA_ID { continue; }
            out.insert((*replica_id, *schema_id), bytes.clone());
        }
    }
    out
}

/// One disclosed component of a team view: (replica id, schema, FNV-1a 64 of
/// the bytes). Carries no component content, only identity and a digest.
#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub struct ComponentDigestRow { pub replica_id: u64, pub schema_id: u32, pub digest: u64 }

fn fnv64(bytes: &[u8]) -> u64 {
    bytes.iter().fold(0xcbf2_9ce4_8422_2325_u64, |hash, byte| (hash ^ u64::from(*byte)).wrapping_mul(0x0000_0100_0000_01b3))
}

pub fn component_digest_rows<E>(entities: &BTreeMap<u64, E>) -> Vec<ComponentDigestRow>
where E: ComponentSource {
    entities.iter().flat_map(|(replica_id, entity)| digest_rows(*replica_id, entity.components().iter().map(|(schema, bytes)| (*schema, bytes.as_slice())))).collect()
}

fn digest_rows<'a>(replica_id: u64, components: impl Iterator<Item = (u32, &'a [u8])>) -> Vec<ComponentDigestRow> {
    let mut rows = Vec::new();
    {
        for (schema_id, bytes) in components {
            // Baseline-only (owner_script_rows): a new local life reads it once, nothing compares it.
            if schema_id == crate::runtime::native::owner_script_rows::SCHEMA_ID { continue; }
            rows.push(ComponentDigestRow { replica_id, schema_id, digest: fnv64(bytes) });
        }
    }
    rows
}

/// Both the projector's expected rows and a replica's disclosed world expose components.
pub trait ComponentSource { fn components(&self) -> &BTreeMap<u32, Vec<u8>>; }
impl ComponentSource for BTreeMap<u32, Vec<u8>> { fn components(&self) -> &BTreeMap<u32, Vec<u8>> { self } }
impl ComponentSource for crate::runtime::ReplicaEntityState { fn components(&self) -> &BTreeMap<u32, Vec<u8>> { &self.components } }

impl TeamProjectionRuntime {
    /// Canonical id behind a team's disclosed replica id (diagnostics only).
    pub fn canonical_for_replica(&self, team: u32, replica_id: u64) -> Option<u64> {
        self.projectors.get(&team)?.identity.disclosed_mappings().into_iter()
            .find(|(_, mapping)| mapping.replica_id.get() == replica_id)
            .map(|(key, _)| (u64::from(key.generation) << 32) | u64::from(key.id))
    }

    /// The team view's current expected bytes for one component (diagnostics only).
    pub fn expected_component_bytes(&self, team: u32, replica_id: u64, schema_id: u32) -> Option<Cow<'_, [u8]>> {
        self.projectors.get(&team)?.hash_entities.get(&replica_id)?.2.get(schema_id)
    }

    /// Exact expected bytes of one component at a retained checkpoint (diagnostics only).
    pub fn expected_checkpoint_bytes(&self, team: u32, replica_tick: u64, replica_id: u64, schema_id: u32) -> Option<Cow<'_, [u8]>> {
        self.projectors.get(&team)?.expected_snapshots.iter()
            .find(|(tick, _)| *tick == replica_tick)?.1.component(replica_id, schema_id)
    }

    /// Retained expected digests for `team` at checkpoint `replica_tick`.
    pub fn expected_component_digests(&self, team: u32, replica_tick: u64) -> Option<&[ComponentDigestRow]> {
        self.projectors.get(&team)?.expected_digests.iter()
            .find(|(tick, _)| *tick == replica_tick).map(|(_, rows)| rows.wait().as_slice())
    }
}

/// Human-readable, bounded diff of expected vs observed component digests.
/// Names only replica ids, schema ids and digests of the team's own disclosed
/// view, never undisclosed state.
pub fn describe_component_divergence(expected: Option<&[ComponentDigestRow]>, observed: &[ComponentDigestRow], limit: usize) -> String {
    describe_component_divergence_with(expected, observed, limit, &|_, _| String::new())
}

/// As [`describe_component_divergence`]; `label(replica_id, schema_id)` appends
/// host-side context (canonical id, kind, current team-view bytes) per row.
pub fn describe_component_divergence_with(expected: Option<&[ComponentDigestRow]>, observed: &[ComponentDigestRow], limit: usize,
    label: &dyn Fn(u64, u32) -> String) -> String {
    let Some(expected) = expected else {
        return format!("expected digests unavailable (older than {EXPECTED_DIGEST_TICKS} checkpoints); observed {} rows", observed.len());
    };
    let index = |rows: &[ComponentDigestRow]| rows.iter().map(|row| ((row.replica_id, row.schema_id), row.digest)).collect::<BTreeMap<_, _>>();
    let (expected, observed) = (index(expected), index(observed));
    let mut lines = Vec::new();
    let mut total = 0usize;
    for key in expected.keys().chain(observed.keys()).collect::<BTreeSet<_>>() {
        let (left, right) = (expected.get(key), observed.get(key));
        if left == right { continue; }
        total += 1;
        if lines.len() < limit {
            lines.push(format!("entity={} schema=0x{:08x} expected={} observed={}{}", key.0, key.1,
                left.map_or("absent".into(), |v| format!("{v:016x}")), right.map_or("absent".into(), |v| format!("{v:016x}")), label(key.0, key.1)));
        }
    }
    format!("{total} divergent component(s); first {}: [{}]", lines.len(), lines.join("; "))
}

#[cfg(test)]
mod component_divergence_tests {
    use super::*;

    fn row(replica_id: u64, schema_id: u32, digest: u64) -> ComponentDigestRow { ComponentDigestRow { replica_id, schema_id, digest } }

    #[test]
    fn divergence_report_lists_changed_missing_and_extra_components_up_to_limit() {
        let expected = [row(1, 0x10, 1), row(1, 0x11, 2), row(2, 0x10, 3), row(3, 0x10, 4)];
        let observed = [row(1, 0x10, 1), row(1, 0x11, 9), row(3, 0x10, 4), row(4, 0x10, 5)];
        let report = describe_component_divergence(Some(&expected), &observed, 2);
        assert!(report.starts_with("3 divergent component(s); first 2:"), "{report}");
        assert!(report.contains("entity=1 schema=0x00000011 expected=0000000000000002 observed=0000000000000009"), "{report}");
        assert!(report.contains("entity=2 schema=0x00000010 expected=0000000000000003 observed=absent"), "{report}");
        assert!(!report.contains("entity=4"), "limit keeps the log bounded: {report}");
        assert!(describe_component_divergence(Some(&expected), &expected, 16).starts_with("0 divergent"));
        assert!(describe_component_divergence(None, &observed, 16).contains("unavailable"));
    }

    #[test]
    fn digest_rows_cover_every_component_and_change_with_bytes() {
        let mut entities = BTreeMap::new();
        entities.insert(7u64, BTreeMap::from([(0x20u32, vec![1u8, 2]), (0x21, vec![3])]));
        let first = component_digest_rows(&entities);
        assert_eq!(first.len(), 2);
        entities.get_mut(&7).unwrap().insert(0x21, vec![4]);
        let second = component_digest_rows(&entities);
        assert_eq!(first[0], second[0]);
        assert_ne!(first[1].digest, second[1].digest);
    }

    #[test]
    fn target_disclosure_rule_requires_a_disclosed_mapping_for_selective_teams() {
        let mut runtime = TeamProjectionRuntime::default();
        assert!(runtime.target_disclosed(1, 42), "non-selective teams keep targets");
        let canonical = CanonicalEntityKey { id: 7, generation: 1 };
        let mut projector = TeamViewProjector::new(1, TeamProjectorConfig::default());
        projector.identity.disclose(canonical).unwrap();
        runtime.projectors.insert(1, projector);
        assert!(runtime.target_disclosed(1, (1u64 << 32) | 7));
        assert!(!runtime.target_disclosed(1, (1u64 << 32) | 8));
        runtime.projectors.get_mut(&1).unwrap().identity.remember(canonical).unwrap();
        assert!(!runtime.target_disclosed(1, (1u64 << 32) | 7), "a remembered silhouette is not targetable");
    }
}
