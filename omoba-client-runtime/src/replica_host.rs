use omoba_core::{
    comp::replica_stage::{ReplicaStageDurations, ReplicaStagePhase},
    game_proto::{FilteredTeamSnapshot, TeamGameStart, TeamViewRebase, TeamViewRebaseChunk},
    runtime::{
        secure_replica_component_allowlist, secure_replica_resource_allowlist,
        FilteredRenderSnapshot, FrameApplyResult, IncompleteSnapshotStaging, ReplicaEnvironment,
        SelectiveReplicaRuntime, SpecsDisclosedWorldStepper,
    },
};

use crate::ClientRuntimeError;

fn private_cut_regresses(m: &omoba_core::game_proto::TeamViewRebase,
    next_tick:u64, next_sequence:u64, revision:u64) -> bool {
    m.authoritative_tick < next_tick || m.resume_team_sequence < next_sequence
        || m.authority_revision.as_ref().is_none_or(|r| r.value < revision)
}

#[derive(Clone, Debug)]
pub struct ReplicaApplyReport {
    pub replica_tick: u64,
    pub team_sequence: u64,
    pub authority_revision: u64,
    pub pre_repair_hash: [u8; 32],
    pub post_repair_hash: [u8; 32],
    pub encoded_frame_hash: [u8; 32],
}

#[derive(Default)]
struct HealthCorrections {
    scope: Option<(u32, u64)>,
    applied: Option<(u64, u64)>,
    totals: std::collections::BTreeMap<u64, (u64, i64)>,
}

impl HealthCorrections {
    fn observe(&mut self, team: u32, view: u64, sequence: u64, shown_tick: u64,
        frame: &omoba_core::game_proto::TeamTickFrame, epoch: impl Fn(u64) -> Option<u64>) {
        if self.scope != Some((team, view)) {
            self.scope = Some((team, view));
            self.applied = None;
            self.totals.clear();
        }
        if self.applied.is_some_and(|(seq, last)| sequence <= seq || shown_tick < last) {
            return;
        }
        self.applied = Some((sequence, shown_tick));
        // Retire even on non-rendered ticks. Reusing a render ID never revives its total.
        self.totals.retain(|id, (old, _)| epoch(*id) == Some(*old));
        if team != frame.team_id || view == 0 || frame.view_epoch.as_ref().map(|e| e.value) != Some(view)
            || sequence != frame.team_sequence || frame.replica_tick.checked_add(1) != Some(shown_tick) {
            return;
        }
        // The local team-link player emits one entry per subject. A strike is
        // not a health delta and must not generate a second presentation effect.
        for row in &frame.foretold_wrongly {
            let id = row.replica_entity_id;
            if id == 0 || row.health_raw == 0 || id > u64::from(u32::MAX) { continue; }
            let Some(generation) = epoch(id) else { continue };
            if generation == 0 || generation > u64::from(u32::MAX) { continue; }
            let entry = self.totals.entry(id).or_insert((generation, 0));
            entry.1 = entry.1.saturating_add(row.health_raw);
            if entry.1 == 0 { self.totals.remove(&id); }
        }
    }

    fn project(&self, snapshot: &mut omoba_core::game_proto::TeamPresentationSnapshot) {
        use omoba_core::game_proto::HealthSetRight;
        snapshot.health_set_right.clear();
        if self.totals.is_empty() || self.scope != Some((snapshot.team_id, snapshot.view_epoch))
            || self.applied.map(|(_, tick)| tick) != Some(snapshot.replica_tick) { return; }
        // Only the final filtered roster may disclose a correction. Preserve its order.
        for entity in &snapshot.entities {
            let Some(&(generation, total_raw)) = self.totals.get(&entity.render_id) else { continue };
            if generation == entity.disclosure_epoch {
                snapshot.health_set_right.push(HealthSetRight {
                    render_id: entity.render_id, disclosure_epoch: generation, total_raw,
                });
            }
        }
    }
}

#[cfg(test)]
mod map_contract_tests {
    use omoba_core::comp::replica_stage::{ReplicaStageDurations, ReplicaStagePhase};

    use super::*;

    #[test]
    fn summon_wire_client_constructor_uses_only_current_owned_kind4_disclosure() {
        use omoba_core::runtime::*;use std::collections::BTreeSet;
        let mut projector=TeamViewProjector::new(1,TeamProjectorConfig::default());
        let ids=[(1_u64<<32)|1,(1_u64<<32)|2,(1_u64<<32)|3,(1_u64<<32)|4];
        let visible:BTreeSet<_>=ids.into_iter().collect();
        let transitions=ids.into_iter().zip([(1,7),(4,7),(4,8),(2,7)]).map(|(canonical_id,(kind,owner_player_id))| {
            let bytes=encode_demo_render_state(DemoRenderState{x_raw:0,y_raw:0,team_id:1,kind,owner_player_id});
            VisibilityTransition::Reveal{canonical_id,effective_tick:1,baseline:encode_component_baseline(&[
                (DEMO_RENDER_COMPONENT_SCHEMA_ID,bytes.as_slice())])}
        }).collect();
        projector.build_frame_with_inputs(1,1,&visible,transitions,&[],&ProjectionDependencyGraph::default(),vec![]).unwrap();
        let mut start=projector.build_team_game_start(1,60,0);start.player_id=7;
        let host=ReplicaHost::bootstrap_disclosed(&start).unwrap();
        let rows:Vec<_>=host.runtime.world().entities.iter().map(|(id,e)|(*id,decode_demo_render_state(&e.components[&DEMO_RENDER_COMPONENT_SCHEMA_ID]).unwrap())).collect();
        let summon=rows.iter().find(|(_,r)|r.kind==4&&r.owner_player_id==7).unwrap().0;
        // D19: operation 4 here is a cast at the owner's hero, a unit target this replica discloses.
        let hero=rows.iter().find(|(_,r)|r.kind==1&&r.owner_player_id==7).unwrap().0;
        for case in [1,2,3,4] {let operation=case.min(3);
            let input=host.owned_summon_command(7,summon,operation,(operation==1).then_some(omoba_core::game_proto::Vec2I{x:100,y:0}),
            if operation==3 {"fixture_cast"} else {""},(case==4).then_some(hero)).unwrap();
            let intent=omoba_core::renderer_protocol::player_input_to_renderer_intent(&input).unwrap();
            let renderer=omoba_core::game_proto::RendererInput{request_id:91,player_id:7,disclosure_epoch:host.view_epoch(),intent:Some(intent)};
            let mut gateway=crate::input_bridge::InputBridge::resume_after(0);
            assert!(matches!(gateway.validate(renderer.clone(),7,&host),crate::input_bridge::InputDecision::Rejected{..}));
            assert_eq!(gateway.reserved_input_id(),0);gateway.set_commands_enabled(true);
            let crate::input_bridge::InputDecision::Accepted{input:admitted,..}=gateway.validate(renderer.clone(),7,&host) else {panic!("current summon renderer command refused");};
            assert_eq!(admitted,input);
            let mut stale=renderer;
            if let Some(omoba_core::game_proto::renderer_input::Intent::SummonCommand(value))=stale.intent.as_mut(){value.summon.as_mut().unwrap().disclosure_epoch.as_mut().unwrap().value+=1;}
            assert!(matches!(gateway.validate(stale,7,&host),crate::input_bridge::InputDecision::Rejected{..}));assert_eq!(gateway.reserved_input_id(),1);
            let Some(omoba_core::game_proto::player_input::Action::SummonCommand(value))=input.action else {panic!("wrong client action");};
            summon_transport::validate_client(&value).unwrap();assert_eq!(value.owner.unwrap(),host.owned_hero_reference(7).unwrap());}
        for (id,row) in &rows {if *id!=summon {assert!(host.owned_summon_command(7,*id,2,None,"",None).is_none(),"kind{} owner{}",row.kind,row.owner_player_id);}}
        assert!(host.owned_summon_command(0,summon,2,None,"",None).is_none());
        assert!(host.owned_summon_command(8,summon,2,None,"",None).is_none());
        assert!(host.owned_summon_command(7,u64::MAX,2,None,"",None).is_none());
        assert!(host.owned_summon_command(7,summon,2,Some(Default::default()),"",None).is_none());
        // A target: only on a cast, never the summon itself, never a unit this replica does not disclose.
        assert!(host.owned_summon_command(7,summon,2,None,"",Some(hero)).is_none());
        assert!(host.owned_summon_command(7,summon,3,None,"fixture_cast",Some(summon)).is_none());
        assert!(host.owned_summon_command(7,summon,3,None,"fixture_cast",Some(u64::MAX)).is_none());
        assert!(host.owned_summon_command(7,summon,3,Some(omoba_core::game_proto::Vec2I{x:100,y:0}),"fixture_cast",Some(hero)).is_none());
    }

    #[test]
    fn bootstrap_rejects_geometry_mismatch_before_loading_scripts() {
        let map = omoba_template_ids::moba_map_by_name("three_lane_training").unwrap();
        let mut metadata = omoba_core::runtime::moba_map_layout::bootstrap_metadata(map);
        metadata[1].value.clear();
        let result = ReplicaHost::bootstrap(&TeamGameStart {
            public_metadata: metadata,
            ..Default::default()
        });
        assert!(matches!(result, Err(ClientRuntimeError::Replica(error))
            if error == "compiled MOBA terrain mismatch"));
    }

    #[test]
    fn replica_stage_host_finalize_keeps_only_an_applied_profile() {
        let mut stale = ReplicaStageDurations::default();
        stale.set_phase(ReplicaStagePhase::Decode, 12);
        stale.set_phase(ReplicaStagePhase::FixedStep, 40);
        assert!(super::commit_stage_profile(true, false, Some(stale), 9).is_none());
        assert!(super::commit_stage_profile(false, true, Some(stale), 9).is_none());
        let kept = super::commit_stage_profile(true, true, Some(stale), 7).unwrap();
        assert_eq!(kept.phase_ns(ReplicaStagePhase::Decode), 12);
        assert_eq!(kept.phase_ns(ReplicaStagePhase::FixedStep), 40);
        assert_eq!(kept.phase_ns(ReplicaStagePhase::HostFinalize), 7);
        assert_eq!(kept.phase_ns(ReplicaStagePhase::Staging), 0);
    }

    #[test]
    fn replica_host_coalesces_owner_ward_recovery_after_a_rejected_envelope() {
        use omoba_core::game_proto::{FilteredTeamSnapshot, TeamGameStart, ViewEpoch};
        use omoba_core::runtime::ward_transport::{
            encode_owner_ward_projection, hash_owner_ward_projection, owner_ward_session_binding,
            seal_owner_ward_envelope, stamp_owner_ward_admission, OwnerWardProjection,
        };
        use sha2::{Digest, Sha256};
        let row = omoba_template_ids::TRINKET_CATALOG.iter().find(|row| row.catalog_id == 1).unwrap();
        let projection = OwnerWardProjection {
            player_id: 7,
            view_epoch: 1,
            catalog_id: row.catalog_id,
            charges: 1,
            max_charges: row.max_charges,
            recharge_remaining_raw: 0,
            revision: 2,
            placement_capable: true,
            elapsed_raw: 8,
        };
        let bytes = encode_owner_ward_projection(&projection).unwrap();
        let disclosed_world = Vec::new();
        let mut start = TeamGameStart {
            protocol_version: omoba_core::transport::SELECTIVE_LOCKSTEP_PROTOCOL_VERSION,
            player_id: 7,
            team_id: 1,
            replica_start_tick: 1,
            next_team_sequence: 1,
            tick_rate_hz: 20,
            view_epoch: Some(ViewEpoch { value: 1 }),
            filtered_snapshot: Some(FilteredTeamSnapshot {
                team_id: 1,
                authoritative_tick: 1,
                view_epoch: Some(ViewEpoch { value: 1 }),
                disclosed_world: disclosed_world.clone(),
                filtered_snapshot_hash: Sha256::digest(&disclosed_world).to_vec(),
                ..Default::default()
            }),
            ..Default::default()
        };
        let session = owner_ward_session_binding("host-recovery", 7);
        stamp_owner_ward_admission(&mut start, true, session, &bytes);
        assert_eq!(
            start.owner_ward_envelope.as_ref().unwrap().projection_hash.as_slice(),
            hash_owner_ward_projection(&bytes),
        );
        let mut host = ReplicaHost::bootstrap_disclosed(&start).unwrap();
        assert!(host.owner_ward_recovery_enabled());
        assert_eq!(host.runtime.owner_ward_projection(), bytes.as_slice());
        let mut poisoned = start.owner_ward_envelope.clone().unwrap();
        poisoned.authoritative_tick = u64::MAX;
        poisoned.projection_hash[0] ^= 0xff;
        assert!(host.apply_owner_ward_envelope(&poisoned).is_err());
        assert!(host.runtime.owner_ward_projection().is_empty());
        assert_eq!(host.runtime.owner_ward_tick(), 1);
        assert_eq!(host.poll_owner_ward_recovery(), Some((1, 1)));
        assert_eq!(host.poll_owner_ward_recovery(), Some((2, 1)));
        assert_eq!(host.poll_owner_ward_recovery(), None);
        let recovered = seal_owner_ward_envelope(7, session, 1, 1, &bytes);
        host.apply_owner_ward_envelope(&recovered).unwrap();
        assert_eq!(host.runtime.owner_ward_projection(), bytes.as_slice());
        assert_eq!(host.poll_owner_ward_recovery(), None);
    }
}

use omoba_core::runtime::tick_checkpoint::{Delivery, Fence, Lease, has_local_inbox};
/// One trusted source per running match. No implementation on protocol 19.
pub trait PrivateDecisions: Send + Sync {
    fn take(&self, player: u32, snapshot: &omoba_core::game_proto::SnapshotId,
        sequence: u64, session: u64, lease: Lease) -> Option<Delivery>;
}

impl<F> PrivateDecisions for F
where F: Fn(u32, &omoba_core::game_proto::SnapshotId, u64, u64, Lease) -> Option<Delivery> + Send + Sync {
    fn take(&self, player: u32, snapshot: &omoba_core::game_proto::SnapshotId,
        sequence: u64, session: u64, lease: Lease) -> Option<Delivery> {
        self(player, snapshot, sequence, session, lease)
    }
}

use omoba_core::runtime::tick_checkpoint::private_receive::{Packet, Receipt, ChunkRun};
pub(crate) enum RebaseResult { Installed, AckOnly }
pub(crate) struct Received(pub Packet);
impl PrivateDecisions for Received {
    fn take(&self, player: u32, id: &omoba_core::game_proto::SnapshotId,
            sequence: u64, session: u64, lease: Lease) -> Option<Delivery> {
        self.0.take_delivery(player, id, sequence, session, lease)
    }
}

pub struct ReplicaHost {
    // Local presentation only. Never included in team state, repairs or hashes.
    corrections: HealthCorrections,
    tick_fence: Fence,
    decisions: Option<std::sync::Arc<dyn PrivateDecisions>>,
    bootstrap_id: Option<omoba_core::game_proto::SnapshotId>,
    tick_player: u32,
    tick_session: u64,
    installed_ordinal: u64,
    installed_receipt: Option<(Receipt, Lease)>,
    chunk_run: ChunkRun,
    tick_domain: Option<[u8; 16]>,
    team_id: u32,
    tick_rate_hz: u32,
    public_metadata: Vec<omoba_core::game_proto::DeterministicMetadata>,
    runtime: SelectiveReplicaRuntime,
    stepper: SpecsDisclosedWorldStepper,
    staging: IncompleteSnapshotStaging,
    expected_team_sequence: u64,
    fog: omoba_core::runtime::fog_grid::FogGridRetention,
    /// Runtime facts of the latest applied frame (runtime_fact_state), replayed until the next.
    runtime_facts: Vec<omoba_core::game_proto::TeamPublicEvent>,
    stage_profile: Option<ReplicaStageDurations>,
    owner_ward_recovery: bool,
    owner_ward_recovery_budget: omoba_core::runtime::ward_transport::OwnerWardRecoveryBudget,
}

pub(crate) fn commit_stage_profile(
    measured: bool,
    applied: bool,
    mut core: Option<ReplicaStageDurations>,
    host_finalize_ns: u128,
) -> Option<ReplicaStageDurations> {
    if !measured || !applied {
        return None;
    }
    if let Some(durations) = core.as_mut() {
        durations.set_phase(ReplicaStagePhase::HostFinalize, host_finalize_ns);
    }
    core
}

/// 一筆傷害換成前端畫的傷害數字；看不到目標就沒有。
pub(crate) fn damage_effect(tick: u64, effect: omoba_core::game_proto::SanitizedExternalEffect, live_epoch: impl Fn(u64) -> Option<u64>)
    -> Option<omoba_core::game_proto::PresentationEffect>
{
    use omoba_core::runtime::presentation_cue::{DamagePresentationCue, presentation_effect_id};
    let target_id = effect.visible_target?.value;
    let disclosure_epoch = live_epoch(target_id).filter(|epoch| *epoch != 0)?;
    let amount_milli = i64::from_le_bytes(effect.sanitized_payload.get(..8)?.try_into().ok()?);
    if amount_milli <= 0 { return None; }
    Some(omoba_core::game_proto::PresentationEffect {
        effect_id: presentation_effect_id(tick, effect.stable_sub_index)?,
        safe_payload: DamagePresentationCue { tick, target_id, disclosure_epoch, amount_milli }.encode(),
    })
}

impl ReplicaHost {
    /// [`Self::bootstrap_with`] and the process environment (`OMB_SCRIPTS_DIR`, …).
    pub fn bootstrap(start: &TeamGameStart) -> Result<Self, ClientRuntimeError> {
        Self::open(start, None, true)
    }

    /// Scripts and worker count from ENVIRONMENT; a script set that does not load is an error.
    pub fn bootstrap_with(start: &TeamGameStart, environment: &ReplicaEnvironment) -> Result<Self, ClientRuntimeError> {
        Self::open(start, Some(environment), true)
    }

    /// Same production open as [`Self::bootstrap`]. Tests skip only the script
    /// registry requirement so a disclosed roster can be read without
    /// `base_content.dll`.
    #[cfg(test)]
    pub(crate) fn bootstrap_disclosed(start: &TeamGameStart) -> Result<Self, ClientRuntimeError> {
        Self::open(start, None, false)
    }

    fn open(start: &TeamGameStart, environment: Option<&ReplicaEnvironment>, require_scripts: bool) -> Result<Self, ClientRuntimeError> {
        omoba_core::runtime::moba_map_layout::validate_metadata(&start.public_metadata)
            .map_err(|error| ClientRuntimeError::Replica(error.into()))?;
        let fog = omoba_core::runtime::fog_grid::FogGridRetention::bootstrap(start)
            .map_err(|error| ClientRuntimeError::Replica(error.into()))?;
        let components = secure_replica_component_allowlist();
        let resources = secure_replica_resource_allowlist();
        let runtime = SelectiveReplicaRuntime::bootstrap_from_team_game_start(
            start,
            components.clone(),
            resources.clone(),
        )
        .map_err(|error| ClientRuntimeError::Replica(format!("bootstrap: {error:?}")))?;
        let environment = match environment {
            Some(environment) => environment.clone(),
            None => ReplicaEnvironment::from_env().map_err(ClientRuntimeError::Config)?,
        };
        let mut stepper = SpecsDisclosedWorldStepper::open(start, components, resources, &environment)
            .map_err(|error| ClientRuntimeError::Replica(format!("scripts: {error}")))?;
        if require_scripts && stepper.script_registry.is_empty() {
            return Err(ClientRuntimeError::Replica(
                "no gameplay scripts loaded; set OMB_SCRIPTS_DIR to the directory containing base_content".into(),
            ));
        }
        stepper
            .bootstrap_membership(runtime.world())
            .map_err(|error| ClientRuntimeError::Replica(format!("Specs bootstrap: {error:?}")))?;
        Ok(Self {
            bootstrap_id: start.snapshot_id.clone(),
            tick_player: start.player_id,
            corrections: HealthCorrections::default(),
            tick_fence: Fence::default(),
            tick_session: 0,
            installed_ordinal: 0,
            installed_receipt: None,
            chunk_run: ChunkRun::default(),
            tick_domain: None,
            decisions: None,
            team_id: start.team_id,
            tick_rate_hz: start.tick_rate_hz.max(1),
            public_metadata: start.public_metadata.clone(),
            runtime,
            stepper,
            staging: IncompleteSnapshotStaging::default(),
            expected_team_sequence: start.next_team_sequence,
            fog,
            runtime_facts: Vec::new(),
            stage_profile: None,
            owner_ward_recovery: omoba_core::runtime::ward_transport::negotiate_ward_protocol(
                start.ward_protocol_version,
                &start.ward_rules_hash,
            )
            .unwrap_or(false),
            owner_ward_recovery_budget: omoba_core::runtime::ward_transport::OwnerWardRecoveryBudget::default(),
        })
    }

    pub fn owner_ward_recovery_enabled(&self) -> bool {
        self.owner_ward_recovery
    }

    pub fn owner_ward_protocol(&self) -> u32 {
        if self.owner_ward_recovery {
            omoba_core::runtime::ward_transport::WARD_PROTOCOL_VERSION
        } else {
            0
        }
    }

    /// The private bytes for display at `server_tick`. The server sends them only when something
    /// changed, so the recharge is counted down here.
    pub fn owner_ward_bytes_at(&self, server_tick: u64) -> Vec<u8> {
        let ticks = server_tick.saturating_sub(self.runtime.owner_ward_tick());
        let raw = i64::try_from(ticks.saturating_mul(omoba_core::lockstep_timing::LOCKSTEP_FIXED_SCALE as u64)
            / omoba_core::lockstep_timing::LOCKSTEP_TPS_U64).unwrap_or(i64::MAX);
        omoba_core::runtime::ward_transport::owner_ward_after(self.runtime.owner_ward_projection(), raw)
    }

    /// Verified private bytes currently held by the replica. Empty means unavailable.
    pub fn verified_owner_ward_bytes(&self) -> &[u8] {
        self.runtime.owner_ward_projection()
    }

    pub fn apply_owner_ward_envelope(
        &mut self,
        envelope: &omoba_core::game_proto::OwnerWardEnvelope,
    ) -> Result<(), &'static str> {
        let result = self.runtime.apply_verified_owner_ward_envelope(envelope);
        if result.is_ok() {
            self.owner_ward_recovery_budget.reset();
        }
        result
    }

    /// View epoch for one coalesced read-only recovery query, when the replica
    /// still needs one and this epoch has attempts left.
    pub fn poll_owner_ward_recovery(&mut self) -> Option<(u64, u64)> {
        let epoch = self.owner_ward_recovery_budget.poll(
            self.owner_ward_recovery,
            self.runtime.owner_ward_needs_recovery(),
            self.runtime.view_epoch(),
        )?;
        Some((self.owner_ward_recovery_budget.request_id(), epoch))
    }

    pub fn apply_encoded_frame(
        &mut self,
        encoded: &[u8],
        authority_revision: u64,
    ) -> Result<Option<ReplicaApplyReport>, ClientRuntimeError> {
        self.apply_frame_inner(encoded, None, authority_revision, false)
    }

    pub fn apply_encoded_frame_profiled(
        &mut self,
        encoded: &[u8],
        authority_revision: u64,
    ) -> Result<Option<ReplicaApplyReport>, ClientRuntimeError> {
        self.apply_frame_inner(encoded, None, authority_revision, true)
    }

    pub(crate) fn apply_decoded_frame_profiled(
        &mut self,
        frame: &omoba_core::game_proto::TeamTickFrame,
        encoded: &[u8],
        authority_revision: u64,
    ) -> Result<Option<ReplicaApplyReport>, ClientRuntimeError> {
        self.apply_frame_inner(encoded, Some(frame), authority_revision, true)
    }

    pub fn take_stage_profile(&mut self) -> Option<ReplicaStageDurations> {
        self.stage_profile.take()
    }

    fn apply_frame_inner(
        &mut self,
        encoded: &[u8],
        decoded: Option<&omoba_core::game_proto::TeamTickFrame>,
        authority_revision: u64,
        measure: bool,
    ) -> Result<Option<ReplicaApplyReport>, ClientRuntimeError> {
        om_trace::scope!("tick 重算");
        om_trace::counter!("這一 tick 的位元組", encoded.len());
        self.stage_profile = None;
        let outcome = if let Some(frame) = decoded {
            self.runtime.apply_decoded_frame_profiled(frame, &mut self.stepper)
        } else if measure {
            self.runtime
                .apply_encoded_frame_profiled(encoded, &mut self.stepper)
        } else {
            self.runtime.apply_encoded_frame(encoded, &mut self.stepper)
        };
        match outcome {
            Ok(FrameApplyResult::Applied {
                replica_tick,
                team_sequence,
                pre_repair_observed_hash,
                post_repair_hash,
                ..
            }) => {
                if self.decisions.is_none() && has_local_inbox(&self.stepper.filtered.world) {
                    return Err(ClientRuntimeError::Replica("managed tick requires a private decision provider".into()));
                }
                let host_started = measure.then(std::time::Instant::now);
                let epoch = self.runtime.view_epoch();
                if self.fog.latest().is_some_and(|grid| grid.view_epoch != epoch) { self.fog.clear(); }
                if let Err(error) = self.fog.ingest_events(self.runtime.applied_public_events(), self.team_id, epoch, replica_tick) {
                    self.fog.clear();
                    log::warn!("fog presentation rejected: {error}");
                }
                let report = ReplicaApplyReport {
                    replica_tick,
                    team_sequence,
                    authority_revision,
                    pre_repair_hash: pre_repair_observed_hash,
                    post_repair_hash,
                    encoded_frame_hash: <sha2::Sha256 as sha2::Digest>::digest(encoded).into(),
                };
                self.expected_team_sequence = team_sequence.saturating_add(1);
                let host_finalize_ns = host_started.map(|started| started.elapsed().as_nanos()).unwrap_or(0);
                self.stage_profile = commit_stage_profile(
                    measure,
                    true,
                    self.runtime.take_stage_profile(),
                    host_finalize_ns,
                );
                Ok(Some(report))
            }
            Ok(FrameApplyResult::Duplicate) => {
                self.stage_profile = commit_stage_profile(
                    measure,
                    false,
                    self.runtime.take_stage_profile(),
                    0,
                );
                Ok(None)
            }
            Ok(FrameApplyResult::Stalled(state)) => {
                self.stage_profile = commit_stage_profile(
                    measure,
                    false,
                    self.runtime.take_stage_profile(),
                    0,
                );
                Err(ClientRuntimeError::Replica(format!(
                    "frame barrier stalled: {state:?}"
                )))
            }
            Err(error) => {
                self.stage_profile = commit_stage_profile(
                    measure,
                    false,
                    self.runtime.take_stage_profile(),
                    0,
                );
                let fault = self.runtime.last_apply_fault().cloned();
                Err(ClientRuntimeError::Replica(format!(
                    "frame rejected: {error:?} fault={fault:?}"
                )))
            }
        }
    }

    pub fn extract_presentation_source(&mut self) -> FilteredRenderSnapshot {
        om_trace::scope!("取出呈現資料");
        let mut source = self.runtime.extract_filtered_render_snapshot();
        let epoch = self.runtime.view_epoch();
        if self.fog.latest().is_some_and(|grid| grid.view_epoch != epoch) { self.fog.clear(); }
        source.public_events.retain(|event| {
            event.event_kind != omoba_core::runtime::fog_grid::FOG_GRID_EVENT_KIND
                && event.event_kind != crate::presentation_bridge::FALLEN_TREES_EVENT_KIND
        });
        if let Some(grid) = self.fog.latest() {
            source.public_events.push(grid.presentation_event().expect("validated retained fog"));
        }
        if let Some(fallen) = self.stepper.fallen_trees() {
            source.public_events.push(crate::presentation_bridge::fallen_trees_event(&fallen));
        }
        // Runtime facts and the night metric come with every applied MOBA frame; between frames
        // the latest ones stay (runtime_fact_state).
        if source.public_events.iter().any(crate::presentation_bridge::is_night_metric) {
            use omoba_core::game_proto::TeamPublicEvent;
            let facts = &mut self.runtime_facts;
            let previous = facts.len();
            let mut used = 0;
            for event in source.public_events.iter().filter(|e| crate::presentation_bridge::is_runtime_fact(e)) {
                if let Some(row) = facts.get_mut(used) {
                    // Reuse the payload allocation even when the fact changes.
                    let TeamPublicEvent { event_kind, subject, sanitized_payload, stable_sub_index } = event;
                    row.event_kind = *event_kind;
                    row.subject.clone_from(subject);
                    row.sanitized_payload.clone_from(sanitized_payload);
                    row.stable_sub_index = *stable_sub_index;
                } else {
                    facts.push(event.clone());
                }
                used += 1;
            }
            facts.truncate(used);
            if used != previous {
                log::info!("runtime facts: {} event(s) (night metric included)", used);
            }
        } else {
            source.public_events.retain(|event| !crate::presentation_bridge::is_runtime_fact(event));
            source.public_events.extend(self.runtime_facts.iter().cloned());
        }
        source.disclosed_summoners = self.stepper.disclosed_summoners();
        source.hero_attributes = self.stepper.disclosed_hero_attributes();
        // Read right now from the stepped world; the stepper still carries the tick it stepped from.
        for row in source.hero_attributes.values_mut() { row.replica_tick = source.replica_tick; }
        source
    }

    pub fn take_damage_presentation(&mut self, tick: u64) -> Vec<omoba_core::game_proto::PresentationEffect> {
        self.runtime.take_damage_presentation_effects().into_iter()
            .filter_map(|effect| damage_effect(tick, effect, |id| self.disclosure_epoch_of(id))).collect()
    }

    /// 這個單位現在放一招，基本冷卻 `base` 照身上的狀態縮減後是多少。
    pub fn cast_cooldown(&self, replica_id: u64, base: omoba_sim::Fixed64) -> Option<omoba_sim::Fixed64> {
        self.stepper.disclosed_cooldown(replica_id, base)
    }

    pub fn team_id(&self) -> u32 {
        self.team_id
    }

    pub fn disclosure_epoch_of(&self, id: u64) -> Option<u64> {
        self.runtime.world().entities.get(&id).map(|entity| entity.disclosure_epoch)
    }

    pub fn ability_presentation(&self, tick: u64) -> Vec<omoba_core::game_proto::PresentationEffect> {
        self.ability_effects(tick).collect()
    }

    pub(crate) fn ability_effects(&self, tick: u64)
        -> impl Iterator<Item = omoba_core::game_proto::PresentationEffect> + '_
    {
        use omoba_core::runtime::presentation_cue::PresentationCue;
        self.runtime.applied_public_events().iter().filter_map(move |event| {
            let (effect_id, cue) = PresentationCue::from_public_event(tick, event, |id| {
                self.runtime.world().entities.get(&id).map(|entity| entity.disclosure_epoch)
            })?;
            Some(omoba_core::game_proto::PresentationEffect {effect_id, safe_payload: cue.encode()})
        })
    }

    pub fn global_seed(&self) -> u64 {
        self.runtime.global_seed()
    }

    /// Own inputs the replica rejected under the authority's rules since the
    /// last call, as (input id, code). Drained on read.
    pub fn take_owner_command_rejections(&mut self, player_id: u32) -> Vec<(u32, &'static str)> {
        self.stepper.take_owner_command_rejections(player_id)
    }

    pub fn current_team_hash(&self) -> [u8; 32] {
        self.runtime.canonical_team_hash()
    }

    pub fn capture_digests(&self) -> Box<dyn FnOnce() -> Vec<omoba_core::runtime::DisclosedComponentDigest> + Send> {
        self.runtime.capture_digests()
    }
    pub fn disclosed_component_digests(
        &self,
    ) -> Vec<omoba_core::runtime::DisclosedComponentDigest> {
        self.runtime.disclosed_component_digests()
    }

    pub fn view_epoch(&self) -> u64 {
        self.runtime.view_epoch()
    }

    pub fn combat_preferences_for_owner(&self, owner: u32) -> Option<omoba_core::runtime::combat_controls::OwnerCombatPreferences> {
        self.runtime.combat_preferences_for_owner(owner)
    }

    pub fn input_scheme_for_owner(&self, owner: u32) -> Option<omoba_core::runtime::input_scheme_transport::AdmittedOwnerInputScheme> {
        self.runtime.input_scheme_for_owner(owner)
    }

    pub fn next_replica_tick(&self) -> u64 {
        self.runtime.next_replica_tick()
    }

    pub fn expected_team_sequence(&self) -> u64 {
        self.expected_team_sequence
    }

    pub fn receive_rebase_chunk(&mut self, chunk: &TeamViewRebaseChunk) -> bool {
        // Authority revokes the old ACK route when a different snapshot starts.
        if self.decisions.is_some() && chunk.snapshot_id.as_ref()
            .map(|id| id.monotonic_snapshot_ordinal) != Some(self.installed_ordinal) {
            self.installed_receipt = None;
        }
        if self.decisions.is_some() && !self.chunk_run.push(chunk) {
            self.installed_receipt = None;
            self.staging.discard();
            self.chunk_run = ChunkRun::default();
            return false;
        }
        if chunk.chunk_index == 0 {
            if let Some(snapshot_id) = chunk.snapshot_id.clone() {
                self.staging.begin(snapshot_id, chunk.chunk_count);
            }
        }
        let accepted = self.staging.insert(chunk);
        if !accepted && self.decisions.is_some() {
            self.installed_receipt = None;
            self.staging.discard();
            self.chunk_run = ChunkRun::default();
        }
        accepted
    }

    pub fn install_rejoin(&mut self, start: &TeamGameStart, session: u64, decisions: std::sync::Arc<dyn PrivateDecisions>)
        -> Result<(), ClientRuntimeError> {
        let missing = || ClientRuntimeError::Replica("unverified private tick decisions".into());
        let id = start.snapshot_id.as_ref().ok_or_else(missing)?;
        if self.decisions.is_some() || session == 0 || self.tick_player == 0
            || self.bootstrap_id.as_ref() != Some(id) || start.player_id != self.tick_player
            || start.team_id != self.team_id || start.next_team_sequence != self.expected_team_sequence
        {
            return Err(missing());
        }
        if start.filtered_snapshot.as_ref().and_then(|s| s.snapshot_id.as_ref()) != Some(id)
            || id.team_id != self.team_id || id.view_epoch != start.view_epoch
            || id.authoritative_tick != self.runtime.next_replica_tick() {
            return Err(missing());
        }
        let delivery = decisions.take(self.tick_player, id, self.expected_team_sequence, session, self.tick_fence.lease())
            .filter(|d| d.expected.session == session).ok_or_else(missing)?;
        self.tick_fence = delivery.install(id, self.tick_player,
            self.expected_team_sequence, &mut self.stepper.filtered, &self.tick_fence).map_err(|_| missing())?;
        self.bootstrap_id = None;
        self.corrections = HealthCorrections::default();
        self.tick_session = session;
        self.installed_receipt = None;
        self.staging.discard();
        self.chunk_run = ChunkRun::default();
        self.installed_ordinal = id.monotonic_snapshot_ordinal;
        self.tick_domain = Some(id.match_instance_id.as_slice().try_into().map_err(|_| missing())?);
        self.decisions = Some(decisions);
        Ok(())
    }

    pub fn receive_rebase_manifest(
        &mut self,
        manifest: &TeamViewRebase,
    ) -> Result<(), ClientRuntimeError> {
        self.receive_rebase_packet(manifest, None).map(|_| ())
    }

    pub(crate) fn receive_rebase_packet(&mut self, manifest: &TeamViewRebase, packet: Option<Packet>)
        -> Result<RebaseResult, ClientRuntimeError> {
        let previous = self.installed_receipt.take();
        if self.decisions.is_some() && !std::mem::take(&mut self.chunk_run).finish(manifest) {
            self.staging.discard();
            return Err(ClientRuntimeError::Replica("incomplete private chunks".into()));
        }
        om_trace::scope!("整份重建");
        if manifest.team_id != self.team_id {
            return Err(ClientRuntimeError::Replica("wrong team rebase".into()));
        }
        let recovered_fog = omoba_core::runtime::fog_grid::FogGridRetention::from_rebase(manifest)
            .map_err(|error| ClientRuntimeError::Replica(error.into()))?;
        let bytes = self
            .staging
            .finish(manifest)
            .ok_or_else(|| ClientRuntimeError::Replica("unverified rebase manifest".into()))?;
        let managed = self.decisions.is_some() || has_local_inbox(&self.stepper.filtered.world);
        let player = self.tick_player;
        let session = self.tick_session;
        let domain = self.tick_domain;
        if managed != packet.is_some() || packet.as_ref().is_some_and(|p| p.session() != session) {
            return Err(ClientRuntimeError::Replica("private rebase session mismatch".into()));
        }
        let ordinal = manifest.snapshot_id.as_ref().map_or(0, |id| id.monotonic_snapshot_ordinal);
        let receipt = packet.as_ref().and_then(|p| p.receipt(manifest, player, session));
        if managed && receipt.is_none() {
            return Err(ClientRuntimeError::Replica("private receipt mismatch".into()));
        }
        if managed && ordinal <= self.installed_ordinal {
            if ordinal == self.installed_ordinal
                && manifest.view_epoch.as_ref().map(|e| e.value) == Some(self.view_epoch())
                && previous.as_ref().is_some_and(|(last, lease)| self.tick_fence.accepts(lease)
                    && packet.is_some_and(|p| p.discard_retry(last))) {
                self.installed_receipt = previous;
                return Ok(RebaseResult::AckOnly);
            }
            return Err(ClientRuntimeError::Replica("stale private rebase".into()));
        }
        // Exact retries above can only acknowledge their old cut. A new
        // ordinal must never reinstall decisions from a world already consumed.
        if managed && private_cut_regresses(manifest, self.runtime.next_replica_tick(),
            self.expected_team_sequence, self.runtime.pending_revision()) {
            return Err(ClientRuntimeError::Replica("private rebase behind current world".into()));
        }
        let snapshot = FilteredTeamSnapshot {
            snapshot_schema_version: manifest.snapshot_schema_version,
            snapshot_id: manifest.snapshot_id.clone(),
            team_id: manifest.team_id,
            view_epoch: manifest.view_epoch.clone(),
            authoritative_tick: manifest.authoritative_tick,
            disclosed_world: bytes.clone(),
            public_metadata: Vec::new(),
            team_private_metadata: Vec::new(),
            filtered_snapshot_hash: manifest.filtered_snapshot_hash.clone(),
        };
        let team_private_metadata = if manifest.admitted_summoner_projection.is_empty() {
            Vec::new()
        } else {
            vec![omoba_core::game_proto::DeterministicMetadata {
                namespace: omoba_core::runtime::summoner_transport::SUMMONER_PROJECTION_NAMESPACE.into(),
                key: omoba_core::runtime::summoner_transport::SUMMONER_PROJECTION_KEY.into(),
                schema_version: omoba_core::runtime::summoner_transport::SUMMONER_PROJECTION_SCHEMA,
                value: manifest.admitted_summoner_projection.clone(),
            }]
        };
        let mut next = self.runtime.rebase_destination();
        let decisions = packet.map(Received);
        next.apply_verified_rebase(&snapshot, manifest, &bytes)
            .map_err(|error| ClientRuntimeError::Replica(format!("rebase: {error:?}")))?;
        self.stepper
            .rebootstrap_pending(
                &TeamGameStart {
                    team_id: self.team_id,
                    replica_start_tick: snapshot.authoritative_tick,
                    global_seed: self.runtime.global_seed(),
                    tick_rate_hz: self.tick_rate_hz,
                    public_metadata: self.public_metadata.clone(),
                    team_private_metadata,
                    ..TeamGameStart::default()
                },
                next.world(), self.runtime.pending_revision(), self.runtime.next_replica_tick(),
                &mut self.tick_fence, |fresh, current| {
                    if !managed { return Ok(Fence::default()); }
                    let bad = || omoba_core::runtime::selective_replica::ReplicaRuntimeError::UnverifiedRebase;
                    let id = manifest.snapshot_id.as_ref().ok_or_else(bad)?;
                    if domain.as_ref().map(|d| d.as_slice()) != Some(id.match_instance_id.as_slice()) {
                        return Err(bad());
                    }
                    let delivery = decisions.as_ref().and_then(|d|
                        d.take(player, id, manifest.resume_team_sequence, session, current.lease()))
                        .filter(|d| d.expected.session == session).ok_or_else(bad)?;
                    if id.team_id != manifest.team_id || id.view_epoch != manifest.view_epoch
                        || id.authoritative_tick != manifest.authoritative_tick
                        || manifest.authority_revision.as_ref().map(|r| r.value) != Some(delivery.expected.cut.revision) {
                        return Err(bad());
                    }
                    delivery.install(id, player, manifest.resume_team_sequence, fresh, current).map_err(|_| bad())
                },
            )
            .map_err(|error| ClientRuntimeError::Replica(format!("Specs rebase: {error:?}")))?;
        self.runtime = next;
        self.installed_ordinal = ordinal;
        self.installed_receipt = receipt.map(|r| (r, self.tick_fence.lease()));
        self.corrections = HealthCorrections::default();
        self.runtime_facts.clear();
        self.expected_team_sequence = manifest.resume_team_sequence;
        self.fog = recovered_fog;
        Ok(RebaseResult::Installed)
    }

    pub(crate) fn observe_corrections(&mut self, frame: &omoba_core::game_proto::TeamTickFrame, report: &ReplicaApplyReport) {
        let view = self.view_epoch();
        let team = self.team_id();
        let world = self.runtime.world();
        self.corrections.observe(team, view, report.team_sequence, world.tick, frame,
            |id| world.entities.get(&id).map(|entity| entity.disclosure_epoch));
    }

    pub(crate) fn project_corrections(&self, envelope: &mut omoba_core::game_proto::RendererIpcEnvelope) {
        use omoba_core::game_proto::renderer_ipc_envelope::Payload;
        if let Some(Payload::Snapshot(snapshot)) = &mut envelope.payload {
            self.corrections.project(snapshot);
        }
    }

    pub fn contains_render_id(&self, render_id: u64, disclosure_epoch: u64) -> bool {
        self.runtime
            .world()
            .entities
            .get(&render_id)
            .is_some_and(|entity| entity.disclosure_epoch == disclosure_epoch)
    }

    pub fn secure_reference(
        &self,
        render_id: u64,
    ) -> Option<omoba_core::game_proto::SecureReplicaTarget> {
        let entity = self.runtime.world().entities.get(&render_id)?;
        Some(omoba_core::game_proto::SecureReplicaTarget {
            replica_entity_id: Some(omoba_core::game_proto::ReplicaEntityId { value: render_id }),
            view_epoch: Some(omoba_core::game_proto::ViewEpoch {
                value: self.view_epoch(),
            }),
            disclosure_epoch: Some(omoba_core::game_proto::DisclosureEpoch {
                value: entity.disclosure_epoch,
            }),
        })
    }

    pub fn owned_hero_reference(
        &self,
        player_id: u32,
    ) -> Option<omoba_core::game_proto::SecureReplicaTarget> {
        let illusions = omoba_core::runtime::runtime_fact_state::illusions(&self.runtime_facts);
        let mut matches = self
            .runtime
            .world()
            .entities
            .iter()
            .filter_map(|(id, entity)| {
                entity
                    .components
                    .get(&omoba_core::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID)
                    .and_then(|bytes| omoba_core::runtime::decode_demo_render_state(bytes))
                    .filter(|render| {
                        render.team_id == self.team_id
                            && render.owner_player_id == player_id
                            && render.kind == 1
                    })
                    .map(|_| *id)
            })
            .filter(|id| !illusions.contains(id));
        let render_id=matches.next()?;
        if matches.next().is_some() {return None;}
        self.secure_reference(render_id)
    }

    /// Construct only from this committed disclosure. Never accept canonical
    /// entity IDs, another player's summon or a same-team creep as a source.
    /// A cast order (operation 3) names its unit ability: the order rebuilt here carries it, or no
    /// summon cast from the renderer ever matches (E613). A unit-target cast (D19) names its target
    /// by render id: any other unit this replica discloses, referenced like a hero's unit target.
    pub fn owned_summon_command(&self,player_id:u32,render_id:u64,operation:u32,point:Option<omoba_core::game_proto::Vec2I>,ability:&str,
        target:Option<u64>)->Option<omoba_core::game_proto::PlayerInput> {
        if player_id==0 {return None;}
        let entity=self.runtime.world().entities.get(&render_id)?;
        let render=entity.components.get(&omoba_core::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID)
            .and_then(|bytes|omoba_core::runtime::decode_demo_render_state(bytes))?;
        if render.kind!=4 || render.team_id!=self.team_id || render.owner_player_id!=player_id {return None;}
        let (owner,summon)=(self.owned_hero_reference(player_id)?,self.secure_reference(render_id)?);
        let target=match target {None=>None,Some(id) if id!=render_id=>Some(self.secure_reference(id)?),Some(_)=>return None};
        let value=if operation==3 {omoba_core::runtime::summon_transport::client_cast_from_references(owner,summon,ability,point,target)}
            else if target.is_some() {return None}
            else {omoba_core::runtime::summon_transport::client_from_references(owner,summon,operation,point)}.ok()?;
        Some(omoba_core::game_proto::PlayerInput {action:Some(omoba_core::game_proto::player_input::Action::SummonCommand(value))})
    }

    pub fn attack_relation_legal(&self, source_player_id: u32, render_id: u64) -> bool {
        let rows: Vec<_> = self.runtime.world().entities.iter()
            .map(|(id, entity)| (*id, &entity.components))
            .collect();
        omoba_core::runtime::disclosed_attack_target_admitted(&rows, source_player_id, render_id)
    }

    pub fn owns_hero(&self, player_id: u32) -> bool {
        let illusions = omoba_core::runtime::runtime_fact_state::illusions(&self.runtime_facts);
        self.runtime.world().entities.iter().filter(|(id, _)| !illusions.contains(id)).any(|(_, entity)| {
            entity
                .components
                .get(&omoba_core::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID)
                .and_then(|bytes| omoba_core::runtime::decode_demo_render_state(bytes))
                .is_some_and(|render| {
                    render.team_id == self.team_id
                        && render.owner_player_id == player_id
                        && render.kind == 1
                })
        })
    }

    pub fn owned_hero_position(&self, player_id: u32) -> Option<(i64, i64)> {
        // The hero itself, never its controllable illusion (E601).
        let illusions = omoba_core::runtime::runtime_fact_state::illusions(&self.runtime_facts);
        self.runtime.world().entities.iter().filter(|(id, _)| !illusions.contains(id)).find_map(|(_, entity)| {
            entity
                .components
                .get(&omoba_core::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID)
                .and_then(|bytes| omoba_core::runtime::decode_demo_render_state(bytes))
                .filter(|render| {
                    render.team_id == self.team_id
                        && render.owner_player_id == player_id
                        && render.kind == 1
                })
                .map(|render| (render.x_raw, render.y_raw))
        })
    }
    pub fn inject_test_only_fault(&mut self) -> bool {
        self.runtime.inject_test_only_disclosed_position_fault()
    }
}
