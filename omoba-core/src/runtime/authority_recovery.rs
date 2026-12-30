use std::collections::{BTreeMap, VecDeque};

use crate::game_proto::{
    AuthorityRevision, ComponentRepair, DisclosureEpoch, EntityReplace, ReplicaEntityId,
    TeamViewRebaseNotice, ViewEpoch,
};
use crate::runtime::{
    ObserverCheckpointReport, ObserverMismatch, ReplicaCheckpointKey, SafeMismatchMetadata,
};

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct ClientCheckpointReport {
    pub audit_id: Option<u64>,
    pub key: ReplicaCheckpointKey,
    pub pre_repair_hash: [u8; 32],
    pub post_repair_hash: [u8; 32],
    pub encoded_frame_hash: [u8; 32],
}

#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct ThreeWayCheckpoint {
    pub client_audit_id: Option<u64>,
    pub expected_hash: Option<[u8; 32]>,
    pub observer_pre_repair_hash: Option<[u8; 32]>,
    pub observer_post_repair_hash: Option<[u8; 32]>,
    pub client_pre_repair_hash: Option<[u8; 32]>,
    pub client_post_repair_hash: Option<[u8; 32]>,
    pub pre_repair_parity: Option<bool>,
    pub observer_frame_hash: Option<[u8; 32]>,
    pub client_frame_hash: Option<[u8; 32]>,
    /// Blocking convergence verdict. This intentionally describes post-repair
    /// parity; pre-repair parity is retained separately as divergence evidence.
    pub parity: Option<bool>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum CheckpointVerdict {
    Pass,
    Fail,
    Unverified,
}

impl ThreeWayCheckpoint {
    pub fn verdict(&self) -> CheckpointVerdict {
        match self.parity {
            Some(true) => CheckpointVerdict::Pass,
            Some(false) => CheckpointVerdict::Fail,
            None => CheckpointVerdict::Unverified,
        }
    }
}

fn update_three_way_parity(checkpoint: &mut ThreeWayCheckpoint) {
    checkpoint.pre_repair_parity = match (
        checkpoint.expected_hash,
        checkpoint.observer_pre_repair_hash,
        checkpoint.client_pre_repair_hash,
    ) {
        (Some(expected), Some(observer), Some(client)) => {
            Some(expected == observer && expected == client)
        }
        _ => None,
    };
    checkpoint.parity = match (
        checkpoint.expected_hash,
        checkpoint.observer_post_repair_hash,
        checkpoint.client_post_repair_hash,
    ) {
        (Some(expected), Some(observer), Some(client)) => {
            Some(expected == observer && expected == client)
        }
        _ => None,
    };
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum MismatchControl {
    Observer(ObserverMismatch),
    Client(ClientHashMismatch),
    CoverageGapRebootstrap {
        team_id: u32,
        first_missing_sequence: u64,
    },
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct ClientHashMismatch {
    pub team_id: u32,
    pub frame_sequence: u64,
    pub replica_tick: u64,
    pub received_hash: [u8; 32],
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct RebaseFailureSignal {
    pub team_id: u32,
    pub last_safe_sequence: u64,
    pub replay_coverage_gap: bool,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct FirstDivergenceRecord {
    pub team_id: u32,
    pub frame_sequence: u64,
    pub replica_tick: u64,
    pub safe_component_path: Option<String>,
    pub metadata: SafeMismatchMetadata,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct ComponentDifference {
    pub replica_id: u64,
    pub disclosure_epoch: u64,
    pub component_schema_id: u32,
    pub safe_component_path: String,
    pub field_mask: Vec<u8>,
    pub replacement_fields: Vec<u8>,
    pub safe_entity_baseline: Vec<u8>,
}

#[derive(Clone, Debug)]
pub enum RecoveryAction {
    ComponentRepair {
        repair: ComponentRepair,
        reason: AuthorityCorrectionReason,
    },
    EntityReplace(EntityReplace),
    FilteredRebase {
        team_id: u32,
        resume_sequence: u64,
        view_epoch: u64,
    },
    SafeTerminate(SafeTerminationDiagnostic),
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum AuthorityCorrectionReason {
    MismatchRepair,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct SafeTerminationDiagnostic {
    pub team_id: u32,
    pub last_safe_sequence: u64,
    pub reason_class: String,
    pub safe_component_path: Option<String>,
    pub protocol_fallback_allowed: bool,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum RebaseRetryDisposition {
    Retry,
    Terminate,
}

#[derive(Clone, Debug)]
struct TeamRecoveryState {
    next_revision: u64,
    consecutive_failures: u32,
    retry_count: u32,
    first_divergence: Option<FirstDivergenceRecord>,
    pending: VecDeque<RecoveryAction>,
    staging_active: bool,
    desync: DesyncEpisode,
}

/// Which mismatch reports are one desync. A team has several replicas (the observer and every
/// client), and each reports what it sees: until the rebuild takes effect they all speak of the same one.
#[derive(Clone, Copy, Debug, Default)]
struct DesyncEpisode {
    /// Reported, and its rebuild not sent yet.
    awaiting_rebuild: bool,
    /// The first frame after the rebuild; what earlier frames show, the rebuild has already replaced.
    rebuilt_from: u64,
    /// The checkpoint that proved the rebuild good, and the count it cleared.
    proven: Option<(u64, u32)>,
}

impl TeamRecoveryState {
    /// Counts a desync once however many replicas report it.
    fn desynced(&mut self, team_id: u32, frame_sequence: u64, reporter: &str) {
        if self.desync.awaiting_rebuild || frame_sequence < self.desync.rebuilt_from {
            return;
        }
        if let Some((checkpoint, cleared)) = self.desync.proven.take() {
            // Another replica failed at the very checkpoint the observer passed: the rebuild did not work.
            if frame_sequence <= checkpoint {
                self.consecutive_failures = cleared;
            }
        }
        self.desync.awaiting_rebuild = true;
        self.consecutive_failures = self.consecutive_failures.saturating_add(1);
        log::warn!("team desync team={team_id} sequence={frame_sequence} reporter={reporter} consecutive={}", self.consecutive_failures);
    }

    /// The observer agrees with the authority at this checkpoint.
    fn in_sync(&mut self, team_id: u32, frame_sequence: u64) {
        if self.desync.awaiting_rebuild
            || frame_sequence < self.desync.rebuilt_from
            || self.desync.rebuilt_from == 0
            || self.desync.proven.is_some()
        {
            return;
        }
        self.desync.proven = Some((frame_sequence, self.consecutive_failures));
        log::info!("team rebuild verified team={team_id} sequence={frame_sequence} cleared={}", self.consecutive_failures);
        self.consecutive_failures = 0;
    }
}

impl Default for TeamRecoveryState {
    fn default() -> Self {
        Self {
            next_revision: 1,
            consecutive_failures: 0,
            retry_count: 0,
            first_divergence: None,
            pending: VecDeque::new(),
            staging_active: false,
            desync: DesyncEpisode::default(),
        }
    }
}

#[derive(Default)]
pub struct AuthorityRepairCoordinator {
    teams: BTreeMap<u32, TeamRecoveryState>,
    pub repair_count: u64,
    pub rebase_count: u64,
    pub termination_count: u64,
    pub replace_threshold: usize,
    pub rebase_threshold: usize,
    pub max_retries: u32,
    pub max_consecutive_component_repairs: u32,
    pub component_repair_count_by_team: BTreeMap<u32, u64>,
    pub entity_replace_count_by_team: BTreeMap<u32, u64>,
    pub filtered_rebase_count_by_team: BTreeMap<u32, u64>,
    pub three_way_checkpoints: BTreeMap<ReplicaCheckpointKey, ThreeWayCheckpoint>,
    pending_evidence: Vec<(ReplicaCheckpointKey, Option<u64>)>,
}

/// Keep a few seconds of in-memory three-way rows so observer/client lag can
/// still pair. Older rows are written to evidence jsonl before prune.
pub const THREE_WAY_CHECKPOINT_RETENTION_TICKS: u64 = 120 * 8;

impl AuthorityRepairCoordinator {
    pub fn checkpoint_verdicts(&self) -> BTreeMap<ReplicaCheckpointKey, CheckpointVerdict> {
        self.three_way_checkpoints
            .iter()
            .map(|(key, value)| (*key, value.verdict()))
            .collect()
    }
    pub fn configured() -> Self {
        Self {
            replace_threshold: 2,
            rebase_threshold: 8,
            max_retries: 3,
            max_consecutive_component_repairs: 3,
            component_repair_count_by_team: BTreeMap::new(),
            entity_replace_count_by_team: BTreeMap::new(),
            filtered_rebase_count_by_team: BTreeMap::new(),
            pending_evidence: Vec::new(),
            ..Self::default()
        }
    }

    pub fn report_observer_checkpoint(&mut self, report: ObserverCheckpointReport) {
        let checkpoint = self.three_way_checkpoints.entry(report.key).or_default();
        if let Some(expected_hash) = report.expected_hash {
            checkpoint.expected_hash = Some(expected_hash);
        }
        checkpoint.observer_pre_repair_hash = Some(report.observer_pre_repair_hash);
        checkpoint.observer_post_repair_hash = Some(report.observer_post_repair_hash);
        checkpoint.observer_frame_hash = Some(report.encoded_frame_hash);
        update_three_way_parity(checkpoint);
        self.pending_evidence.push((report.key, None));
        if report.expected_hash == Some(report.observer_post_repair_hash) {
            if let Some(state) = self.teams.get_mut(&report.key.team_id) {
                state.in_sync(report.key.team_id, report.key.team_sequence);
            }
        }
    }

    /// The team's rebuild was built this tick; its replicas go on from `resume_sequence`.
    pub fn rebuild_sent(&mut self, team_id: u32, resume_sequence: u64) {
        if let Some(state) = self.teams.get_mut(&team_id) {
            if std::mem::take(&mut state.desync.awaiting_rebuild) {
                state.desync.rebuilt_from = resume_sequence;
            }
        }
    }

    pub fn report_client_checkpoint(&mut self, report: ClientCheckpointReport) {
        let checkpoint = self.three_way_checkpoints.entry(report.key).or_default();
        checkpoint.client_audit_id = report.audit_id;
        checkpoint.client_pre_repair_hash = Some(report.pre_repair_hash);
        checkpoint.client_post_repair_hash = Some(report.post_repair_hash);
        checkpoint.client_frame_hash = Some(report.encoded_frame_hash);
        update_three_way_parity(checkpoint);
        self.pending_evidence.push((report.key, report.audit_id));
    }

    pub fn drain_pending_evidence_keys(&mut self) -> Vec<(ReplicaCheckpointKey, Option<u64>)> {
        std::mem::take(&mut self.pending_evidence)
    }

    pub fn prune_three_way_checkpoints(&mut self, latest_replica_tick: u64) {
        let min_tick = latest_replica_tick.saturating_sub(THREE_WAY_CHECKPOINT_RETENTION_TICKS);
        self.three_way_checkpoints
            .retain(|key, _| key.replica_tick >= min_tick);
    }

    fn allocate_revision(state: &mut TeamRecoveryState) -> u64 {
        let revision = state.next_revision;
        state.next_revision = revision.saturating_add(1);
        revision
    }

    pub fn report_component_divergence(
        &mut self,
        team_id: u32,
        frame_sequence: u64,
        replica_tick: u64,
        metadata: SafeMismatchMetadata,
        differences: &[ComponentDifference],
    ) {
        let state = self.teams.entry(team_id).or_default();
        if state.first_divergence.is_none() {
            state.first_divergence = Some(FirstDivergenceRecord {
                team_id,
                frame_sequence,
                replica_tick,
                safe_component_path: differences
                    .first()
                    .map(|difference| difference.safe_component_path.clone()),
                metadata,
            });
        }
        state.consecutive_failures = state.consecutive_failures.saturating_add(1);
        if state.consecutive_failures > self.max_consecutive_component_repairs.max(1) {
            state.pending.push_back(RecoveryAction::FilteredRebase {
                team_id,
                resume_sequence: frame_sequence.saturating_add(1),
                view_epoch: 1,
            });
            state.staging_active = true;
            self.rebase_count = self.rebase_count.saturating_add(1);
            *self
                .filtered_rebase_count_by_team
                .entry(team_id)
                .or_default() += 1;
            return;
        }
        if differences.len() >= self.rebase_threshold.max(1) {
            state.pending.push_back(RecoveryAction::FilteredRebase {
                team_id,
                resume_sequence: frame_sequence.saturating_add(1),
                view_epoch: 1,
            });
            state.staging_active = true;
            self.rebase_count = self.rebase_count.saturating_add(1);
            *self
                .filtered_rebase_count_by_team
                .entry(team_id)
                .or_default() += 1;
            return;
        }
        if differences.len() >= self.replace_threshold.max(1) {
            if let Some(difference) = differences.first() {
                let revision = Self::allocate_revision(state);
                state
                    .pending
                    .push_back(RecoveryAction::EntityReplace(EntityReplace {
                        replica_entity_id: Some(ReplicaEntityId {
                            value: difference.replica_id,
                        }),
                        disclosure_epoch: Some(DisclosureEpoch {
                            value: difference.disclosure_epoch,
                        }),
                        safe_baseline: difference.safe_entity_baseline.clone(),
                        authority_revision: Some(AuthorityRevision { value: revision }),
                        effective_tick: replica_tick.saturating_add(1),
                    }));
                *self
                    .entity_replace_count_by_team
                    .entry(team_id)
                    .or_default() += 1;
            }
        } else if let Some(difference) = differences.first() {
            let revision = Self::allocate_revision(state);
            state.pending.push_back(RecoveryAction::ComponentRepair {
                reason: AuthorityCorrectionReason::MismatchRepair,
                repair: ComponentRepair {
                    replica_entity_id: Some(ReplicaEntityId {
                        value: difference.replica_id,
                    }),
                    disclosure_epoch: Some(DisclosureEpoch {
                        value: difference.disclosure_epoch,
                    }),
                    component_schema_id: difference.component_schema_id,
                    field_mask: difference.field_mask.clone(),
                    replacement_fields: difference.replacement_fields.clone(),
                    authority_revision: Some(AuthorityRevision { value: revision }),
                    effective_tick: replica_tick.saturating_add(1),
                },
            });
            *self
                .component_repair_count_by_team
                .entry(team_id)
                .or_default() += 1;
        }
        self.repair_count = self.repair_count.saturating_add(1);
    }

    pub fn report_observer_mismatch(&mut self, mismatch: ObserverMismatch) {
        let state = self.teams.entry(mismatch.team_id).or_default();
        state.desynced(mismatch.team_id, mismatch.frame_sequence, "observer");
        // `max_retries` rebuilds in a row did not bring the team back.
        if state.staging_active && state.consecutive_failures > self.max_retries.max(1) {
            state
                .pending
                .push_back(RecoveryAction::SafeTerminate(SafeTerminationDiagnostic {
                    team_id: mismatch.team_id,
                    last_safe_sequence: mismatch.frame_sequence.saturating_sub(1),
                    reason_class: "observer-mismatch-after-rebase".to_owned(),
                    safe_component_path: None,
                    protocol_fallback_allowed: false,
                }));
            self.termination_count = self.termination_count.saturating_add(1);
            return;
        }
        state.pending.push_back(RecoveryAction::FilteredRebase {
            team_id: mismatch.team_id,
            resume_sequence: mismatch.frame_sequence.saturating_add(1),
            view_epoch: 1,
        });
        state.staging_active = true;
        self.rebase_count = self.rebase_count.saturating_add(1);
        *self
            .filtered_rebase_count_by_team
            .entry(mismatch.team_id)
            .or_default() += 1;
    }

    pub fn report_client_mismatch(&mut self, mismatch: ClientHashMismatch) {
        let state = self.teams.entry(mismatch.team_id).or_default();
        state.desynced(mismatch.team_id, mismatch.frame_sequence, "client");
        state.pending.push_back(RecoveryAction::FilteredRebase {
            team_id: mismatch.team_id,
            resume_sequence: mismatch.frame_sequence.saturating_add(1),
            view_epoch: 1,
        });
        state.staging_active = true;
        self.rebase_count = self.rebase_count.saturating_add(1);
        *self
            .filtered_rebase_count_by_team
            .entry(mismatch.team_id)
            .or_default() += 1;
    }

    pub fn report_coverage_gap(&mut self, team_id: u32, first_missing_sequence: u64) {
        let state = self.teams.entry(team_id).or_default();
        state.pending.push_back(RecoveryAction::FilteredRebase {
            team_id,
            resume_sequence: first_missing_sequence,
            view_epoch: 1,
        });
        state.staging_active = true;
        self.rebase_count = self.rebase_count.saturating_add(1);
        *self
            .filtered_rebase_count_by_team
            .entry(team_id)
            .or_default() += 1;
    }

    pub fn discard_interrupted_rebase(&mut self, team_id: u32) {
        if let Some(state) = self.teams.get_mut(&team_id) {
            state.staging_active = false;
        }
    }

    pub fn manifest_verification_failed(
        &mut self,
        team_id: u32,
        last_safe_sequence: u64,
    ) -> RebaseRetryDisposition {
        let state = self.teams.entry(team_id).or_default();
        state.staging_active = false;
        state.retry_count = state.retry_count.saturating_add(1);
        if state.retry_count <= self.max_retries {
            state.pending.push_back(RecoveryAction::FilteredRebase {
                team_id,
                resume_sequence: last_safe_sequence.saturating_add(1),
                view_epoch: 1,
            });
            RebaseRetryDisposition::Retry
        } else {
            state
                .pending
                .push_back(RecoveryAction::SafeTerminate(SafeTerminationDiagnostic {
                    team_id,
                    last_safe_sequence,
                    reason_class: "authority-recovery-exhausted".to_owned(),
                    safe_component_path: state
                        .first_divergence
                        .as_ref()
                        .and_then(|record| record.safe_component_path.clone()),
                    protocol_fallback_allowed: false,
                }));
            self.termination_count = self.termination_count.saturating_add(1);
            RebaseRetryDisposition::Terminate
        }
    }

    pub fn drain_actions(&mut self, team_id: u32) -> Vec<RecoveryAction> {
        self.teams
            .get_mut(&team_id)
            .map(|state| state.pending.drain(..).collect())
            .unwrap_or_default()
    }

    pub fn first_divergence(&self, team_id: u32) -> Option<&FirstDivergenceRecord> {
        self.teams
            .get(&team_id)
            .and_then(|state| state.first_divergence.as_ref())
    }
}

pub fn rebase_notice(
    snapshot_id: crate::game_proto::SnapshotId,
    manifest_hash: Vec<u8>,
    resume_sequence: u64,
    view_epoch: u64,
    authority_revision: u64,
) -> TeamViewRebaseNotice {
    TeamViewRebaseNotice {
        snapshot_id: Some(snapshot_id),
        manifest_hash,
        resume_team_sequence: resume_sequence,
        view_epoch: Some(ViewEpoch { value: view_epoch }),
        authority_revision: Some(AuthorityRevision {
            value: authority_revision,
        }),
    }
}

#[cfg(test)]
mod checkpoint_tests {
    use super::*;

    fn key() -> ReplicaCheckpointKey {
        ReplicaCheckpointKey {
            team_id: 1,
            replica_tick: 120,
            team_sequence: 120,
            authority_revision: 239,
        }
    }

    #[test]
    fn preserves_three_way_pre_and_post_repair_evidence() {
        let expected = [7; 32];
        let divergent = [9; 32];
        let mut coordinator = AuthorityRepairCoordinator::configured();
        coordinator.report_observer_checkpoint(ObserverCheckpointReport {
            key: key(),
            expected_hash: Some(expected),
            observer_pre_repair_hash: expected,
            observer_post_repair_hash: expected,
            encoded_frame_hash: [4; 32],
        });
        coordinator.report_client_checkpoint(ClientCheckpointReport {
            audit_id: None,
            key: key(),
            pre_repair_hash: divergent,
            post_repair_hash: expected,
            encoded_frame_hash: [4; 32],
        });

        let checkpoint = &coordinator.three_way_checkpoints[&key()];
        assert_eq!(checkpoint.observer_pre_repair_hash, Some(expected));
        assert_eq!(checkpoint.observer_post_repair_hash, Some(expected));
        assert_eq!(checkpoint.client_pre_repair_hash, Some(divergent));
        assert_eq!(checkpoint.client_post_repair_hash, Some(expected));
        assert_eq!(checkpoint.pre_repair_parity, Some(false));
        assert_eq!(checkpoint.verdict(), CheckpointVerdict::Pass);
    }

    #[test]
    fn incomplete_three_way_report_is_unverified() {
        let expected = [3; 32];
        let mut coordinator = AuthorityRepairCoordinator::configured();
        coordinator.report_client_checkpoint(ClientCheckpointReport {
            audit_id: None,
            key: key(),
            pre_repair_hash: expected,
            post_repair_hash: expected,
            encoded_frame_hash: [4; 32],
        });

        let checkpoint = &coordinator.three_way_checkpoints[&key()];
        assert_eq!(checkpoint.pre_repair_parity, None);
        assert_eq!(checkpoint.verdict(), CheckpointVerdict::Unverified);
    }

    #[test]
    fn prune_drops_checkpoints_older_than_retention_window() {
        let mut coordinator = AuthorityRepairCoordinator::configured();
        let old = ReplicaCheckpointKey {
            team_id: 1,
            replica_tick: 10,
            team_sequence: 10,
            authority_revision: 0,
        };
        let recent = ReplicaCheckpointKey {
            team_id: 1,
            replica_tick: 10 + THREE_WAY_CHECKPOINT_RETENTION_TICKS + 50,
            team_sequence: 10 + THREE_WAY_CHECKPOINT_RETENTION_TICKS + 50,
            authority_revision: 0,
        };
        coordinator.report_client_checkpoint(ClientCheckpointReport {
            audit_id: None,
            key: old,
            pre_repair_hash: [1; 32],
            post_repair_hash: [1; 32],
            encoded_frame_hash: [1; 32],
        });
        coordinator.report_client_checkpoint(ClientCheckpointReport {
            audit_id: None,
            key: recent,
            pre_repair_hash: [2; 32],
            post_repair_hash: [2; 32],
            encoded_frame_hash: [2; 32],
        });
        assert_eq!(coordinator.drain_pending_evidence_keys().len(), 2);

        coordinator.prune_three_way_checkpoints(recent.replica_tick);
        assert!(!coordinator.three_way_checkpoints.contains_key(&old));
        assert!(coordinator.three_way_checkpoints.contains_key(&recent));
    }
}

#[cfg(test)]
mod desync_count_tests {
    use super::*;

    const TEAM: u32 = 1;
    const CHECKPOINT: u64 = 120;

    #[derive(Clone, Copy, Debug, PartialEq)]
    enum From {
        Observer,
        Client,
    }

    struct Team {
        coordinator: AuthorityRepairCoordinator,
        ended: Vec<String>,
    }

    impl Team {
        fn new() -> Self {
            Self { coordinator: AuthorityRepairCoordinator::configured(), ended: Vec::new() }
        }

        fn observer_mismatch_at(sequence: u64) -> ObserverMismatch {
            ObserverMismatch {
                team_id: TEAM,
                frame_sequence: sequence,
                replica_tick: sequence,
                authority_revision: 0,
                first_divergent_tick: sequence,
                expected_hash: [1; 32],
                observed_hash: [2; 32],
                post_repair_hash: [2; 32],
                observed_components: Vec::new(),
                observed_bytes: Default::default(),
            }
        }

        fn mismatch(&mut self, from: From, sequence: u64) {
            match from {
                From::Observer => self.coordinator.report_observer_mismatch(Self::observer_mismatch_at(sequence)),
                From::Client => self.coordinator.report_client_mismatch(ClientHashMismatch {
                    team_id: TEAM,
                    frame_sequence: sequence,
                    replica_tick: sequence,
                    received_hash: [2; 32],
                }),
            }
        }

        fn observer_passes(&mut self, sequence: u64) {
            self.coordinator.report_observer_checkpoint(ObserverCheckpointReport {
                key: ReplicaCheckpointKey { team_id: TEAM, replica_tick: sequence, team_sequence: sequence, authority_revision: 0 },
                expected_hash: Some([1; 32]),
                observer_pre_repair_hash: [1; 32],
                observer_post_repair_hash: [1; 32],
                encoded_frame_hash: [0; 32],
            });
        }

        /// The projection step of the tick whose frame is `sequence`: rebuilds when asked to.
        fn project(&mut self, sequence: u64) -> bool {
            let mut rebuild = false;
            for action in self.coordinator.drain_actions(TEAM) {
                match action {
                    RecoveryAction::FilteredRebase { .. } => rebuild = true,
                    RecoveryAction::SafeTerminate(diagnostic) => self.ended.push(diagnostic.reason_class),
                    other => panic!("{other:?}"),
                }
            }
            if rebuild {
                self.coordinator.rebuild_sent(TEAM, sequence + 1);
            }
            rebuild
        }

        fn count(&self) -> u32 {
            self.coordinator.teams[&TEAM].consecutive_failures
        }
    }

    /// The observer and 0 to 5 clients of a team, the observer reporting first, in the middle and last.
    fn report_orders() -> impl Iterator<Item = Vec<From>> {
        (0..=5usize).flat_map(|clients| {
            [0, clients / 2, clients].map(|at| {
                let mut order = vec![From::Client; clients];
                order.insert(at, From::Observer);
                order
            })
        })
    }

    #[test]
    fn a_rebuild_that_works_clears_the_count_whatever_the_team_size() {
        for order in report_orders() {
            // `spread`: the reports arrive on different ticks, some after the rebuild went out.
            for spread in [0, 7] {
                let mut team = Team::new();
                for round in 1..=20 {
                    let failed = round * 1_000;
                    for (index, from) in order.iter().enumerate() {
                        team.mismatch(*from, failed);
                        assert_eq!(team.count(), 1, "{order:?} round {round}");
                        assert!(team.project(failed + 3 + index as u64 * spread), "every report still rebuilds");
                    }
                    team.observer_passes(failed + CHECKPOINT);
                    assert_eq!(team.count(), 0, "{order:?} round {round}");
                }
                assert!(team.ended.is_empty(), "{order:?}");
            }
        }
    }

    #[test]
    fn rebuilds_that_do_not_work_end_the_match_at_the_fourth_whatever_the_team_size() {
        for order in report_orders() {
            for spread in [0, 7] {
                let mut team = Team::new();
                for round in 1..=4 {
                    let failed = round * CHECKPOINT;
                    for (index, from) in order.iter().enumerate() {
                        team.mismatch(*from, failed);
                        team.project(failed + 3 + index as u64 * spread);
                    }
                    assert_eq!(team.count(), round as u32, "{order:?}");
                    assert_eq!(team.ended.len(), usize::from(round == 4), "{order:?} round {round}");
                }
                assert_eq!(team.ended, ["observer-mismatch-after-rebase"]);
            }
        }
    }

    #[test]
    fn checkpoints_the_rebuild_replaced_count_no_further() {
        let mut team = Team::new();
        // The observer runs behind: two checkpoints fail before the rebuild of the first is out,
        // a third one is read after it.
        team.mismatch(From::Observer, 120);
        team.mismatch(From::Observer, 240);
        team.project(400);
        team.mismatch(From::Observer, 360);
        assert_eq!(team.count(), 1);
        // A pass from before the rebuild proves nothing about it.
        team.observer_passes(400);
        assert_eq!(team.count(), 1);
        team.observer_passes(480);
        assert_eq!(team.count(), 0);
        // A slow client still reports the old one.
        team.mismatch(From::Client, 240);
        assert_eq!(team.count(), 0);
    }

    #[test]
    fn a_client_that_stays_out_of_sync_keeps_the_count() {
        let mut team = Team::new();
        for round in 1..=3u64 {
            let failed = round * CHECKPOINT;
            // The observer passes the checkpoint before the client's report of it arrives.
            team.observer_passes(failed);
            team.mismatch(From::Client, failed);
            team.project(failed + 5);
            assert_eq!(team.count(), round as u32);
        }
        // A later desync is a new one: the passes in between cleared the count.
        team.observer_passes(480);
        team.observer_passes(600);
        team.mismatch(From::Client, 600);
        assert_eq!(team.count(), 1);
        assert!(team.ended.is_empty());
    }

    /// The server's own projection step: the rebuild it builds is what the count waits for.
    #[test]
    fn the_projection_tells_the_count_where_the_rebuild_starts() {
        use specs::WorldExt;
        let mut world = specs::World::new();
        let mut visibility = crate::runtime::TeamVisibilityRuntime::default();
        visibility.ensure_team(TEAM);
        world.insert(visibility);
        world.insert(crate::runtime::native::comp::PendingItemUseQueue::default());
        world.insert(crate::runtime::TeamProjectionRuntime::default());
        world.insert(AuthorityRepairCoordinator::configured());
        let step = |world: &mut specs::World, tick: u64| {
            world.insert(crate::runtime::CommittedProjectionBatch { tick, barrier_reached: true, ..Default::default() });
            crate::runtime::run_team_projection_after_wave_b(world, tick).unwrap();
        };
        step(&mut world, 1);
        let failed = Team::observer_mismatch_at(1);
        world.write_resource::<AuthorityRepairCoordinator>().report_observer_mismatch(failed);
        step(&mut world, 2);
        let resume = world.read_resource::<crate::runtime::TeamProjectionRuntime>().latest_rebases[&TEAM].manifest.resume_team_sequence;
        let desync = world.read_resource::<AuthorityRepairCoordinator>().teams[&TEAM].desync;
        assert!(resume > 1 && !desync.awaiting_rebuild);
        assert_eq!(desync.rebuilt_from, resume);
    }

    #[test]
    fn teams_are_counted_apart() {
        let mut team = Team::new();
        team.mismatch(From::Observer, 120);
        team.coordinator.report_client_mismatch(ClientHashMismatch { team_id: 2, frame_sequence: 120, replica_tick: 120, received_hash: [2; 32] });
        team.project(125);
        team.observer_passes(240);
        assert_eq!(team.count(), 0);
        assert_eq!(team.coordinator.teams[&2].consecutive_failures, 1);
    }
}
