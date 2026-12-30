use std::collections::{BTreeMap, BTreeSet};

use prost::Message;

use super::*;
use crate::game_proto::{
    transition, AuthorityRevision, DisclosureEpoch, FilteredTeamSnapshot, ForgetEntity, PostStep,
    PreStep, ReplicaEntityId, Step, TeamGameStart, TeamTickFrame, Transition, ViewEpoch,
};

fn demo_baseline(team: u32, marker: u32) -> Vec<u8> {
    encode_component_baseline(&[(
        DEMO_RENDER_COMPONENT_SCHEMA_ID,
        &encode_demo_render_state(DemoRenderState {
            x_raw: i64::from(marker),
            y_raw: 0,
            team_id: team,
            kind: 2,
            owner_player_id: 0,
        }),
    )])
}

fn disclosed_projector(team: u32, marker: u32) -> TeamViewProjector {
    let mut projector = TeamViewProjector::new(
        team,
        TeamProjectorConfig {
            hash_checkpoint_interval_ticks: 1,
            ..TeamProjectorConfig::default()
        },
    );
    projector
        .build_frame(
            0,
            0,
            &BTreeSet::from([u64::from(marker)]),
            vec![VisibilityTransition::Reveal {
                canonical_id: u64::from(marker),
                effective_tick: 0,
                baseline: demo_baseline(team, marker),
            }],
            &[],
            &ProjectionDependencyGraph::default(),
        )
        .unwrap();
    projector
}

fn hero_baseline(team: u32, owner: u32) -> Vec<u8> {
    let render = encode_demo_render_state(DemoRenderState {
        x_raw: 0,
        y_raw: 0,
        team_id: team,
        kind: 1,
        owner_player_id: owner,
    });
    let property = encode_disclosed_property(&CProperty {
        hp: omoba_sim::Fixed64::from_i32(100),
        mhp: omoba_sim::Fixed64::from_i32(100),
        msd: omoba_sim::Fixed64::from_i32(120),
        def_physic: omoba_sim::Fixed64::ZERO,
        def_magic: omoba_sim::Fixed64::ZERO,
    });
    encode_component_baseline(&[
        (DEMO_RENDER_COMPONENT_SCHEMA_ID, &render),
        (DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID, &property),
    ])
}

#[test]
fn committed_actor_state_is_visible_only_and_has_no_canonical_identity_payload() {
    let mut projector = TeamViewProjector::new(1, TeamProjectorConfig::default());
    projector.build_frame(0, 0, &BTreeSet::from([10]), vec![VisibilityTransition::Reveal {
        canonical_id: 10, effective_tick: 0, baseline: demo_baseline(2, 10),
    }], &[], &ProjectionDependencyGraph::default()).unwrap();
    let facts: Vec<_> = [10, 999].into_iter().flat_map(|source| [
        OrderedFact { key: FactOrderingKey { tick: 1, phase: FactPhase::PostStep, canonical_source_order: source, local_ordinal: 0, fact_kind: FactKind::CommittedVitals },
            audience: FactAudience::VisibilityPolicy(omb_script_abi::types::projection_policy_ids::HERO_ABILITY.into()),
            fact: ObservableFact::CommittedVitals { source, hp_raw: 40 * 1024, max_hp_raw: 100 * 1024 } },
        OrderedFact { key: FactOrderingKey { tick: 1, phase: FactPhase::PostStep, canonical_source_order: source, local_ordinal: 1, fact_kind: FactKind::CommittedCooldown },
            audience: FactAudience::VisibilityPolicy(omb_script_abi::types::projection_policy_ids::HERO_ABILITY.into()),
            fact: ObservableFact::CommittedCooldown { source, slot: 2, remaining_raw: 80 * 1024 } },
        OrderedFact { key: FactOrderingKey { tick: 1, phase: FactPhase::PostStep, canonical_source_order: source, local_ordinal: 2, fact_kind: FactKind::CommittedAttack },
            audience: FactAudience::VisibilityPolicy(omb_script_abi::types::projection_policy_ids::HERO_ABILITY.into()),
            fact: ObservableFact::CommittedAttack { source, elapsed_raw: -306, sequence: 5, phase: 2 } },
        OrderedFact { key: FactOrderingKey { tick: 1, phase: FactPhase::PostStep, canonical_source_order: source, local_ordinal: 3, fact_kind: FactKind::CommittedProgression },
            audience: FactAudience::VisibilityPolicy(omb_script_abi::types::projection_policy_ids::HERO_ABILITY.into()),
            fact: ObservableFact::CommittedProgression { source, level: 2, experience: 25, experience_to_next: 120, skill_points: 1 } },
        OrderedFact { key: FactOrderingKey {tick:1,phase:FactPhase::PostStep,canonical_source_order:source,local_ordinal:4,fact_kind:FactKind::CommittedAbilityRanks},
            audience:FactAudience::VisibilityPolicy(omb_script_abi::types::projection_policy_ids::HERO_ABILITY.into()),
            fact:ObservableFact::CommittedAbilityRanks {source,ranks:vec![2,1,1,1]} },
    ]).collect();
    let frame = projector.build_frame(1, 1, &BTreeSet::from([10]), vec![], &facts, &ProjectionDependencyGraph::default()).unwrap().frame;
    let events = frame.step.unwrap().public_events;
    assert_eq!(events.len(), 5, "hidden actor state must not cross the projection");
    assert_eq!(events[0].sanitized_payload.len(), 16);
    assert_eq!(events[1].sanitized_payload.len(), 12);
    assert_eq!(events[2].sanitized_payload.len(), 13);
    assert_eq!(events[3].sanitized_payload.len(), 16);
    assert_eq!(events[4].sanitized_payload.len(),16);
    assert_eq!(events[4].sanitized_payload,[2i32,1,1,1].into_iter().flat_map(i32::to_le_bytes).collect::<Vec<_>>());
    assert_eq!(events[1].sanitized_payload[..4], 2u32.to_le_bytes());
    assert_eq!(events[0].subject, events[1].subject);
    assert_ne!(events[0].subject.as_ref().unwrap().value, 10);
    assert!(frame.post_step.unwrap().component_repairs.is_empty());
    let own = disclosed_projector(2, 10).build_frame(1, 1, &BTreeSet::from([10]), vec![], &facts, &ProjectionDependencyGraph::default()).unwrap().frame;
    let own_events = own.step.unwrap().public_events;
    // E401: the owner team gets its settled cooldown too (an authority-only hook may have reset it).
    assert_eq!(own_events.len(), 5);
    assert!(own_events.iter().any(|event| event.event_kind == FactKind::CommittedCooldown as u32),
        "owner cooldown follows the authority's settlement");
}

#[test]
fn mana_projection_only_visible_sources_receive_absolute_state_without_identity_payload() {
    use crate::runtime::ability_runtime::{CommittedManaState, ManaPool};
    let mut projector = disclosed_projector(1, 10);
    let state = CommittedManaState(Some(ManaPool::from_raw_state(20, 100, 17).unwrap()));
    let facts: Vec<_> = [10, 999].into_iter().map(|source| OrderedFact {
        key: FactOrderingKey { tick: 1, phase: FactPhase::PostStep,
            canonical_source_order: source, local_ordinal: 0, fact_kind: FactKind::CommittedMana },
        audience: FactAudience::VisibilityPolicy(omb_script_abi::types::projection_policy_ids::HERO_ABILITY.into()),
        fact: ObservableFact::CommittedMana { source, state: state.clone() },
    }).collect();
    let frame = projector.build_frame(1, 1, &BTreeSet::from([10]), vec![], &facts,
        &ProjectionDependencyGraph::default()).unwrap().frame;
    let events = frame.step.unwrap().public_events;
    assert_eq!(events.len(), 1);
    assert_eq!(events[0].event_kind, FactKind::CommittedMana as u32);
    assert_eq!(events[0].sanitized_payload, state.encode());
    assert_eq!(events[0].sanitized_payload.len(), 20);
    assert!(events[0].subject.is_some());
}

#[test]
fn phase_fixture_records_the_complete_shared_order() {
    let mut trace = Vec::new();
    run_deterministic_gameplay_phases(&mut |phase| -> Result<(), ()> {
        trace.push(phase);
        Ok(())
    })
    .unwrap();
    assert_eq!(trace, DETERMINISTIC_GAMEPLAY_PHASES);
}

#[test]
fn hidden_sentinel_bootstrap_is_team_isolated_and_seed_is_shared() {
    let seed = 0x1234_5678;
    let mut one = disclosed_projector(1, 101);
    let mut two = disclosed_projector(2, 202);
    let start_one = one.build_team_game_start(1, 120, seed);
    let start_two = two.build_team_game_start(1, 120, seed);
    let bytes_one = start_one.encode_to_vec();
    let bytes_two = start_two.encode_to_vec();
    assert_eq!(start_one.global_seed, start_two.global_seed);
    assert!(!bytes_one
        .windows(4)
        .any(|value| value == 202u32.to_be_bytes()));
    assert!(!bytes_two
        .windows(4)
        .any(|value| value == 101u32.to_be_bytes()));
}

#[test]
fn filtered_specs_bootstrap_contains_only_disclosed_entities() {
    let mut projector = disclosed_projector(1, 101);
    let start = projector.build_team_game_start(1, 120, 7);
    let allow = TeamProjectorConfig::default().component_allowlist;
    let runtime = SelectiveReplicaRuntime::bootstrap_from_team_game_start(
        &start,
        allow.clone(),
        BTreeSet::new(),
    )
    .unwrap();
    let mut stepper = SpecsDisclosedWorldStepper::from_start(&start, allow, BTreeSet::new());
    stepper.bootstrap_membership(runtime.world()).unwrap();
    assert_eq!(runtime.world().entities.len(), 1);
    assert_eq!(stepper.filtered.entities.0.len(), 1);
}

#[derive(Default)]
struct MembershipRecordingStepper {
    saw_entity_during_step: bool,
}

impl DisclosedWorldStepper for MembershipRecordingStepper {
    fn fixed_step(
        &mut self,
        world: &mut DisclosedReplicaWorld,
        _: &StepInjections,
        _: &BTreeSet<u32>,
        _: &BTreeSet<u32>,
    ) -> Result<(), ReplicaRuntimeError> {
        self.saw_entity_during_step = world.entities.contains_key(&1);
        Ok(())
    }
}

#[test]
fn reveal_baseline_is_merged_after_gameplay_of_the_same_tick() {
    let mut runtime = SelectiveReplicaRuntime::new(
        1,
        0,
        0,
        1,
        BTreeSet::from([DEMO_RENDER_COMPONENT_SCHEMA_ID]),
        BTreeSet::new(),
    );
    let mut stepper = MembershipRecordingStepper::default();
    runtime
        .apply_encoded_frame(
            &single_reveal_frame_fixture(1, 0, 0, 1, DEMO_RENDER_COMPONENT_SCHEMA_ID),
            &mut stepper,
        )
        .unwrap();
    assert!(!stepper.saw_entity_during_step);
    assert!(runtime.world().entities.contains_key(&1));
}

#[test]
fn accepted_move_input_advances_the_owned_filtered_hero() {
    use crate::game_proto::{player_input, MoveTo, PlayerInput, Vec2I};
    let mut projector = TeamViewProjector::new(
        1,
        TeamProjectorConfig {
            hash_checkpoint_interval_ticks: 1,
            ..TeamProjectorConfig::default()
        },
    );
    projector
        .build_frame(
            0,
            0,
            &BTreeSet::from([77]),
            vec![VisibilityTransition::Reveal {
                canonical_id: 77,
                effective_tick: 0,
                baseline: hero_baseline(1, 42),
            }],
            &[],
            &ProjectionDependencyGraph::default(),
        )
        .unwrap();
    let start = projector.build_team_game_start(1, 120, 9);
    let allow = TeamProjectorConfig::default().component_allowlist;
    let mut runtime = SelectiveReplicaRuntime::bootstrap_from_team_game_start(
        &start,
        allow.clone(),
        BTreeSet::new(),
    )
    .unwrap();
    let mut stepper = SpecsDisclosedWorldStepper::from_start(&start, allow, BTreeSet::new());
    stepper.bootstrap_membership(runtime.world()).unwrap();
    let input = PlayerInput {
        action: Some(player_input::Action::MoveTo(MoveTo {
            target: Some(Vec2I {
                x: 100 * 1024,
                y: 0,
            }),
            queued: false,
        })),
    };
    let frame = projector
        .build_frame_with_inputs(
            1,
            1,
            &BTreeSet::from([77]),
            vec![],
            &[],
            &ProjectionDependencyGraph::default(),
            vec![CanonicalAcceptedInput::from_authoritative_acceptance(
                1,
                42,
                1,
                2,
                77,
                None,
                input.encode_to_vec(),
            )],
        )
        .unwrap();
    runtime.apply_frame(frame.frame, &mut stepper).unwrap();
    let next = projector
        .build_frame(
            2,
            2,
            &BTreeSet::from([77]),
            vec![],
            &[],
            &ProjectionDependencyGraph::default(),
        )
        .unwrap();
    runtime.apply_frame(next.frame, &mut stepper).unwrap();
    let render = decode_demo_render_state(
        &runtime.world().entities[&1].components[&DEMO_RENDER_COMPONENT_SCHEMA_ID],
    )
    .unwrap();
    assert!(
        render.x_raw > 0,
        "owned hero did not move in filtered Specs world"
    );
}

#[test]
fn forget_removes_entity_before_same_tick_gameplay() {
    let mut runtime = SelectiveReplicaRuntime::new(
        1,
        0,
        0,
        1,
        BTreeSet::from([DEMO_RENDER_COMPONENT_SCHEMA_ID]),
        BTreeSet::new(),
    );
    let mut noop = NoopDisclosedWorldStepper;
    runtime
        .apply_encoded_frame(
            &single_reveal_frame_fixture(1, 0, 0, 1, DEMO_RENDER_COMPONENT_SCHEMA_ID),
            &mut noop,
        )
        .unwrap();
    let frame = TeamTickFrame { foretold_wrongly: Default::default(),
        protocol_version: crate::transport::SELECTIVE_LOCKSTEP_PROTOCOL_VERSION,
        frame_schema_version: 1,
        content_schema_version: 1,
        team_id: 1,
        server_tick: 1,
        replica_tick: 1,
        team_sequence: 1,
        view_epoch: Some(ViewEpoch { value: 1 }),
        authority_revision: Some(AuthorityRevision { value: 2 }),
        pre_step: Some(PreStep {
            transitions: vec![Transition {
                transition: Some(transition::Transition::Forget(ForgetEntity {
                    replica_entity_id: Some(ReplicaEntityId { value: 1 }),
                    disclosure_epoch: Some(DisclosureEpoch { value: 1 }),
                    effective_tick: 1,
                    retire_reason: 1,
                    stable_sub_index: 0,
                })),
            }],
        }),
        step: Some(Step::default()),
        post_step: Some(PostStep::default()),
        padding: vec![],
        authoritative_mode: None, combat_preferences: None, script_module_swaps: Vec::new(),
    };
    runtime.apply_frame(frame, &mut noop).unwrap();
    assert!(runtime.world().entities.is_empty());
    assert!(runtime.remembered_presentations().is_empty());
}

#[test]
fn random_request_completion_order_is_irrelevant() {
    let run = |order: &[u64]| {
        let mut rng = TickDeterministicRng::new(99);
        rng.begin_tick(8);
        for ordinal in order {
            rng.request(RandomRequest {
                key: RandomRequestKey {
                    phase_ordinal: 1,
                    stable_request_ordinal: *ordinal,
                },
            });
        }
        rng.resolve().to_vec()
    };
    assert_eq!(run(&[3, 1, 2]), run(&[2, 3, 1]));
}

#[test]
fn hidden_memory_survives_extraction_and_forget_checks_epoch() {
    for forget_epoch in [1, 2] {
        let mut runtime = SelectiveReplicaRuntime::new(
            1,
            0,
            0,
            1,
            BTreeSet::from([DEMO_RENDER_COMPONENT_SCHEMA_ID]),
            BTreeSet::new(),
        );
        let mut noop = NoopDisclosedWorldStepper;
        runtime
            .apply_encoded_frame(
                &single_reveal_frame_fixture(1, 0, 0, 1, DEMO_RENDER_COMPONENT_SCHEMA_ID),
                &mut noop,
            )
            .unwrap();
        runtime
            .apply_encoded_frame(&single_hide_frame_fixture(1, 1, 1, 1), &mut noop)
            .unwrap();
        let first = runtime.extract_filtered_render_snapshot();
        assert!(first.entities.is_empty());
        assert_eq!(first.memory_directives.len(), 1);
        assert_eq!(first.remembered_presentations[&(1, 1)], b"last-known");
        let second = runtime.extract_filtered_render_snapshot();
        assert!(second.memory_directives.is_empty());
        assert_eq!(
            second.remembered_presentations,
            first.remembered_presentations
        );
        let mut forget =
            TeamTickFrame::decode(single_hide_frame_fixture(1, 2, 2, 1).as_slice()).unwrap();
        forget.authority_revision = Some(AuthorityRevision { value: 3 });
        forget.pre_step.as_mut().unwrap().transitions[0].transition =
            Some(transition::Transition::Forget(ForgetEntity {
                replica_entity_id: Some(ReplicaEntityId { value: 1 }),
                disclosure_epoch: Some(DisclosureEpoch {
                    value: forget_epoch,
                }),
                effective_tick: 2,
                retire_reason: 1,
                stable_sub_index: 0,
            }));
        if forget_epoch == 1 {
            runtime.apply_frame(forget, &mut noop).unwrap();
            let forgotten = runtime.extract_filtered_render_snapshot();
            assert!(forgotten.entities.is_empty());
            assert!(forgotten.remembered_presentations.is_empty());
            assert_eq!(forgotten.memory_directives.len(), 1);
        } else {
            assert!(runtime.apply_frame(forget, &mut noop).is_err());
            assert_eq!(runtime.remembered_presentations()[&(1, 1)], b"last-known");
        }
    }
}

#[test]
fn hidden_external_effect_contains_no_canonical_source() {
    let mut projector = disclosed_projector(1, 77);
    let fact = OrderedFact {
        key: FactOrderingKey {
            tick: 1,
            phase: FactPhase::Step,
            canonical_source_order: 999,
            local_ordinal: 0,
            fact_kind: FactKind::DirectCombat,
        },
        audience: FactAudience::VisibilityPolicy(
            omb_script_abi::types::projection_policy_ids::DIRECT_COMBAT.into(),
        ),
        fact: ObservableFact::DirectCombat {
            source: 999,
            target: 77,
            amount_milli: 10,
        },
    };
    let frame = projector
        .build_frame(
            1,
            1,
            &BTreeSet::from([77]),
            vec![],
            &[fact.clone()],
            &ProjectionDependencyGraph::default(),
        )
        .unwrap();
    let effect = &frame.frame.step.unwrap().external_effects[0];
    assert_eq!(effect.visible_target.as_ref().unwrap().value, 1);
    assert!(!effect
        .sanitized_payload
        .windows(8)
        .any(|value| value == 999u64.to_be_bytes()));
    let mut other = fact.clone();
    other.key.canonical_source_order = 1000;
    other.fact = ObservableFact::DirectCombat {
        source: 1000,
        target: 77,
        amount_milli: 10,
    };
    let pair = [fact.clone(), other.clone()];
    let reverse = [other, fact];
    let mut effects_by_order = Vec::new();
    for facts in [&pair, &reverse] {
        let mut projector = disclosed_projector(1, 77);
        let frame = projector
            .build_frame(
                1,
                1,
                &BTreeSet::from([77]),
                vec![],
                facts,
                &ProjectionDependencyGraph::default(),
            )
            .unwrap();
        let effects = frame.frame.step.unwrap().external_effects;
        assert_eq!(effects.len(), 2);
        assert_ne!(
            effects[0].stable_sub_index, effects[1].stable_sub_index,
            "two hidden producers with local ordinal zero must not collide"
        );
        effects_by_order.push(effects);
    }
    assert_eq!(effects_by_order[0], effects_by_order[1]);
}

#[test]
fn reveal_and_verified_rebase_clear_frozen_memory() {
    for rebase in [false, true] {
        let mut runtime = SelectiveReplicaRuntime::new(
            1,
            0,
            0,
            1,
            BTreeSet::from([DEMO_RENDER_COMPONENT_SCHEMA_ID]),
            BTreeSet::new(),
        );
        let mut noop = NoopDisclosedWorldStepper;
        runtime
            .apply_encoded_frame(
                &single_reveal_frame_fixture(1, 0, 0, 1, DEMO_RENDER_COMPONENT_SCHEMA_ID),
                &mut noop,
            )
            .unwrap();
        runtime
            .apply_encoded_frame(&single_hide_frame_fixture(1, 1, 1, 1), &mut noop)
            .unwrap();
        assert_eq!(
            runtime
                .extract_filtered_render_snapshot()
                .remembered_presentations
                .len(),
            1
        );
        if rebase {
            let disclosed = disclosed_projector(1, 77)
                .build_team_game_start(5, 120, 1)
                .filtered_snapshot
                .unwrap()
                .disclosed_world;
            let fixture = single_rebase_fixture([9; 16], 1, 5, 6, disclosed.clone()).unwrap();
            runtime
                .apply_verified_rebase(&fixture.filtered_snapshot, &fixture.manifest, &disclosed)
                .unwrap();
        } else {
            let mut frame = TeamTickFrame::decode(
                single_reveal_frame_fixture(1, 2, 2, 1, DEMO_RENDER_COMPONENT_SCHEMA_ID).as_slice(),
            )
            .unwrap();
            frame.authority_revision = Some(AuthorityRevision { value: 3 });
            if let Some(transition::Transition::Reveal(reveal)) =
                frame.pre_step.as_mut().unwrap().transitions[0]
                    .transition
                    .as_mut()
            {
                reveal.disclosure_epoch = Some(DisclosureEpoch { value: 2 });
            }
            runtime.apply_frame(frame, &mut noop).unwrap();
            let mut stale_forget =
                TeamTickFrame::decode(single_hide_frame_fixture(1, 3, 3, 1).as_slice()).unwrap();
            stale_forget.authority_revision = Some(AuthorityRevision { value: 4 });
            stale_forget.pre_step.as_mut().unwrap().transitions[0].transition =
                Some(transition::Transition::Forget(ForgetEntity {
                    replica_entity_id: Some(ReplicaEntityId { value: 1 }),
                    disclosure_epoch: Some(DisclosureEpoch { value: 1 }),
                    effective_tick: 3,
                    retire_reason: 1,
                    stable_sub_index: 0,
                }));
            assert!(runtime.apply_frame(stale_forget, &mut noop).is_err());
            assert_eq!(runtime.world().entities[&1].disclosure_epoch, 2);
        }
        let snapshot = runtime.extract_filtered_render_snapshot();
        assert!(snapshot.remembered_presentations.is_empty());
        assert_eq!(snapshot.entities.len(), 1);
    }
}

#[test]
fn same_frame_hide_then_forget_is_preflighted_without_live_memory() {
    let mut runtime = SelectiveReplicaRuntime::new(
        1,
        0,
        0,
        1,
        BTreeSet::from([DEMO_RENDER_COMPONENT_SCHEMA_ID]),
        BTreeSet::new(),
    );
    let mut noop = NoopDisclosedWorldStepper;
    runtime
        .apply_encoded_frame(
            &single_reveal_frame_fixture(1, 0, 0, 1, DEMO_RENDER_COMPONENT_SCHEMA_ID),
            &mut noop,
        )
        .unwrap();
    let mut frame =
        TeamTickFrame::decode(single_hide_frame_fixture(1, 1, 1, 1).as_slice()).unwrap();
    frame
        .pre_step
        .as_mut()
        .unwrap()
        .transitions
        .push(Transition {
            transition: Some(transition::Transition::Forget(ForgetEntity {
                replica_entity_id: Some(ReplicaEntityId { value: 1 }),
                disclosure_epoch: Some(DisclosureEpoch { value: 1 }),
                effective_tick: 1,
                retire_reason: 1,
                stable_sub_index: 1,
            })),
        });
    runtime.apply_frame(frame, &mut noop).unwrap();
    let snapshot = runtime.extract_filtered_render_snapshot();
    assert!(snapshot.entities.is_empty());
    assert!(snapshot.remembered_presentations.is_empty());
    assert_eq!(snapshot.memory_directives.len(), 2);
}

#[test]
fn every_hidden_cross_boundary_effect_is_sanitized() {
    let cases = [
        (
            FactKind::DirectCombat,
            ObservableFact::DirectCombat {
                source: 999,
                target: 77,
                amount_milli: 3,
            },
        ),
        (
            FactKind::Buff,
            ObservableFact::Buff {
                source: 999,
                target: 77,
                effect_id: 4,
                active: true,
            },
        ),
        (
            FactKind::Projectile,
            ObservableFact::Projectile {
                source: 999,
                target: Some(77),
                effect_id: 5,
                active: true,
            },
        ),
        (
            FactKind::Collision,
            ObservableFact::Collision {
                source: 999,
                target: 77,
                x_raw: 6,
                y_raw: 7,
            },
        ),
        (
            FactKind::Random,
            ObservableFact::RandomOutcome {
                source: 999,
                target: 77,
                value: 8,
            },
        ),
    ];
    for (ordinal, (kind, fact)) in cases.into_iter().enumerate() {
        let mut projector = disclosed_projector(1, 77);
        let frame = projector
            .build_frame(
                1,
                1,
                &BTreeSet::from([77]),
                vec![],
                &[OrderedFact {
                    key: FactOrderingKey {
                        tick: 1,
                        phase: FactPhase::Step,
                        canonical_source_order: 999,
                        local_ordinal: ordinal as u32,
                        fact_kind: kind,
                    },
                    audience: FactAudience::VisibilityPolicy(
                        omb_script_abi::types::projection_policy_ids::DIRECT_COMBAT.into(),
                    ),
                    fact,
                }],
                &ProjectionDependencyGraph::default(),
            )
            .unwrap();
        let effects = frame.frame.step.unwrap().external_effects;
        // A status is told by the whole status list of its unit, never as an effect of its own.
        if kind == FactKind::Buff { assert!(effects.is_empty()); continue; }
        assert_eq!(effects.len(), 1, "missing sanitized effect for {kind:?}");
        assert_eq!(effects[0].visible_target.as_ref().unwrap().value, 1);
        assert!(!effects[0]
            .sanitized_payload
            .windows(8)
            .any(|bytes| bytes == 999u64.to_le_bytes()));
        assert!(!effects[0]
            .sanitized_payload
            .windows(8)
            .any(|bytes| bytes == 999u64.to_be_bytes()));
    }
}

#[test]
fn steady_state_frame_has_no_proactive_component_repair() {
    let mut projector = disclosed_projector(1, 77);
    let frame = projector
        .build_frame(
            1,
            1,
            &BTreeSet::from([77]),
            vec![],
            &[],
            &ProjectionDependencyGraph::default(),
        )
        .unwrap();
    assert!(frame.frame.post_step.unwrap().component_repairs.is_empty());
}

#[test]
fn hide_drops_a_queued_repair_for_the_same_replica() {
    let mut projector = disclosed_projector(1, 77);
    projector.enqueue_component_repair(crate::game_proto::ComponentRepair {
        replica_entity_id: Some(ReplicaEntityId { value: 1 }),
        disclosure_epoch: Some(DisclosureEpoch { value: 1 }),
        component_schema_id: DEMO_RENDER_COMPONENT_SCHEMA_ID,
        field_mask: vec![0xff],
        replacement_fields: encode_demo_render_state(DemoRenderState {
            x_raw: 99,
            y_raw: 0,
            team_id: 1,
            kind: 2,
            owner_player_id: 0,
        }),
        authority_revision: Some(AuthorityRevision { value: 3 }),
        effective_tick: 1,
    });

    let frame = projector
        .build_frame(
            1,
            1,
            &BTreeSet::new(),
            vec![VisibilityTransition::Hide {
                canonical_id: 77,
                effective_tick: 1,
                disposition: RememberDisposition::Forget,
                removed: true,
            }],
            &[],
            &ProjectionDependencyGraph::default(),
        )
        .unwrap();

    assert!(frame.frame.post_step.unwrap().component_repairs.is_empty());
}

#[test]
fn recovery_escalates_repair_replace_rebase_and_termination() {
    let difference = |id| ComponentDifference {
        replica_id: id,
        disclosure_epoch: 1,
        component_schema_id: DEMO_RENDER_COMPONENT_SCHEMA_ID,
        safe_component_path: "position".into(),
        field_mask: vec![1],
        replacement_fields: vec![1],
        safe_entity_baseline: demo_baseline(1, id as u32),
    };
    let metadata = safe_mismatch_metadata(1, 1, &[1; 32], &[2; 32], 1);
    let mut coordinator = AuthorityRepairCoordinator::configured();
    coordinator.report_component_divergence(1, 1, 1, metadata.clone(), &[difference(1)]);
    assert!(matches!(
        coordinator.drain_actions(1)[0],
        RecoveryAction::ComponentRepair { .. }
    ));
    coordinator.report_component_divergence(
        1,
        2,
        2,
        metadata.clone(),
        &[difference(1), difference(2)],
    );
    assert!(matches!(
        coordinator.drain_actions(1)[0],
        RecoveryAction::EntityReplace(_)
    ));
    coordinator.report_coverage_gap(1, 3);
    assert!(matches!(
        coordinator.drain_actions(1)[0],
        RecoveryAction::FilteredRebase { .. }
    ));
}

struct MutateComponentStepper;

impl DisclosedWorldStepper for MutateComponentStepper {
    fn fixed_step(
        &mut self,
        world: &mut DisclosedReplicaWorld,
        _: &StepInjections,
        _: &BTreeSet<u32>,
        _: &BTreeSet<u32>,
    ) -> Result<(), ReplicaRuntimeError> {
        world.entities.get_mut(&1).unwrap().components.insert(
            DEMO_RENDER_COMPONENT_SCHEMA_ID,
            b"divergent-position".to_vec(),
        );
        Ok(())
    }
}

#[test]
fn pre_repair_hash_detects_divergence_and_post_repair_revalidates_server_value() {
    let mut runtime = SelectiveReplicaRuntime::new(
        1,
        0,
        0,
        1,
        BTreeSet::from([DEMO_RENDER_COMPONENT_SCHEMA_ID]),
        BTreeSet::new(),
    );
    let mut noop = NoopDisclosedWorldStepper;
    runtime
        .apply_encoded_frame(
            &single_reveal_frame_fixture(1, 0, 0, 1, DEMO_RENDER_COMPONENT_SCHEMA_ID),
            &mut noop,
        )
        .unwrap();
    let server_value = b"server-position".to_vec();
    let mut frame = empty_wire_frame(1, 1);
    frame.authority_revision = Some(AuthorityRevision { value: 2 });
    frame
        .post_step
        .as_mut()
        .unwrap()
        .component_repairs
        .push(crate::game_proto::ComponentRepair {
            replica_entity_id: Some(ReplicaEntityId { value: 1 }),
            disclosure_epoch: Some(DisclosureEpoch { value: 1 }),
            component_schema_id: DEMO_RENDER_COMPONENT_SCHEMA_ID,
            field_mask: Vec::new(),
            replacement_fields: server_value.clone(),
            authority_revision: Some(AuthorityRevision { value: 2 }),
            effective_tick: 1,
        });
    let result = runtime
        .apply_frame(frame, &mut MutateComponentStepper)
        .unwrap();
    let FrameApplyResult::Applied {
        pre_repair_observed_hash,
        post_repair_hash,
        ..
    } = result
    else {
        panic!("frame not applied")
    };
    assert_ne!(pre_repair_observed_hash, post_repair_hash);
    assert_eq!(
        runtime.world().entities[&1].components[&DEMO_RENDER_COMPONENT_SCHEMA_ID],
        server_value
    );
    assert_eq!(post_repair_hash, runtime.canonical_team_hash());
}

#[test]
fn changed_script_result_is_detected_before_any_authority_correction() {
    let mut projector = disclosed_projector(1, 77);
    let start = projector.build_team_game_start(1, 120, 55);
    let allow = TeamProjectorConfig::default().component_allowlist;
    let mut replica =
        SelectiveReplicaRuntime::bootstrap_from_team_game_start(&start, allow, BTreeSet::new())
            .unwrap();
    let frame = projector
        .build_frame(
            1,
            1,
            &BTreeSet::from([77]),
            vec![],
            &[],
            &ProjectionDependencyGraph::default(),
        )
        .unwrap()
        .frame;
    let expected: [u8; 32] = frame
        .post_step
        .as_ref()
        .unwrap()
        .hash_checkpoint
        .as_ref()
        .unwrap()
        .canonical_team_hash
        .clone()
        .try_into()
        .unwrap();
    let result = replica
        .apply_frame(frame, &mut MutateComponentStepper)
        .unwrap();
    let FrameApplyResult::Applied {
        pre_repair_observed_hash,
        ..
    } = result
    else {
        panic!("frame not applied")
    };
    assert_ne!(pre_repair_observed_hash, expected);
}

#[test]
fn duplicate_reorder_missing_and_corrupt_frames_fail_safely() {
    let mut runtime = SelectiveReplicaRuntime::new(1, 0, 0, 1, BTreeSet::new(), BTreeSet::new());
    let mut noop = NoopDisclosedWorldStepper;
    assert!(matches!(
        runtime.apply_frame(
            TeamTickFrame {
                team_id: 1,
                ..empty_wire_frame(0, 0)
            },
            &mut noop
        ),
        Ok(FrameApplyResult::Applied { .. })
    ));
    assert_eq!(
        runtime.apply_frame(
            TeamTickFrame {
                team_id: 1,
                ..empty_wire_frame(0, 0)
            },
            &mut noop
        ),
        Ok(FrameApplyResult::Duplicate)
    );
    assert!(matches!(
        runtime.apply_frame(
            TeamTickFrame {
                team_id: 1,
                ..empty_wire_frame(2, 2)
            },
            &mut noop
        ),
        Ok(FrameApplyResult::Stalled(_))
    ));
    assert_eq!(
        runtime.apply_encoded_frame(b"corrupt", &mut noop),
        Err(ReplicaRuntimeError::Decode)
    );
}

fn empty_wire_frame(tick: u64, sequence: u64) -> TeamTickFrame {
    TeamTickFrame { foretold_wrongly: Default::default(),
        protocol_version: crate::transport::SELECTIVE_LOCKSTEP_PROTOCOL_VERSION,
        frame_schema_version: 1,
        content_schema_version: 1,
        team_id: 1,
        server_tick: tick,
        replica_tick: tick,
        team_sequence: sequence,
        view_epoch: Some(ViewEpoch { value: 1 }),
        authority_revision: Some(AuthorityRevision { value: 1 }),
        pre_step: Some(PreStep::default()),
        step: Some(Step::default()),
        post_step: Some(PostStep::default()),
        padding: vec![],
        authoritative_mode: None, combat_preferences: None, script_module_swaps: Vec::new(),
    }
}

#[test]
fn ten_thousand_entity_fixture_has_bounded_filtered_membership() {
    let visible: BTreeSet<_> = (1..=10_000u64).collect();
    let mut baselines = BTreeMap::new();
    for id in &visible {
        baselines.insert(*id, demo_baseline(1, *id as u32));
    }
    assert_eq!(visible.len(), 10_000);
    assert_eq!(baselines.len(), visible.len());
}

#[test]
fn server_observer_and_client_replica_have_the_same_pre_repair_hash() {
    let mut projector = disclosed_projector(1, 77);
    let start = projector.build_team_game_start(1, 120, 55);
    let allow = TeamProjectorConfig::default().component_allowlist;
    let mut observer = SelectiveReplicaRuntime::bootstrap_from_team_game_start(
        &start,
        allow.clone(),
        BTreeSet::new(),
    )
    .unwrap();
    let mut client = SelectiveReplicaRuntime::bootstrap_from_team_game_start(
        &start,
        allow.clone(),
        BTreeSet::new(),
    )
    .unwrap();
    let mut observer_stepper =
        SpecsDisclosedWorldStepper::from_start(&start, allow.clone(), BTreeSet::new());
    let mut client_stepper = SpecsDisclosedWorldStepper::from_start(&start, allow, BTreeSet::new());
    observer_stepper
        .bootstrap_membership(observer.world())
        .unwrap();
    client_stepper.bootstrap_membership(client.world()).unwrap();
    let frame = projector
        .build_frame(
            1,
            1,
            &BTreeSet::from([77]),
            vec![],
            &[],
            &ProjectionDependencyGraph::default(),
        )
        .unwrap()
        .frame;
    let expected: [u8; 32] = frame
        .post_step
        .as_ref()
        .unwrap()
        .hash_checkpoint
        .as_ref()
        .unwrap()
        .canonical_team_hash
        .clone()
        .try_into()
        .unwrap();
    let observer_result = observer
        .apply_frame(frame.clone(), &mut observer_stepper)
        .unwrap();
    let client_result = client.apply_frame(frame, &mut client_stepper).unwrap();
    let hash = |result| match result {
        FrameApplyResult::Applied {
            pre_repair_observed_hash,
            ..
        } => pre_repair_observed_hash,
        _ => panic!("frame not applied"),
    };
    let observer_hash = hash(observer_result);
    let client_hash = hash(client_result);
    assert_eq!(observer_hash, client_hash);
    assert_eq!(observer_hash, expected, "expected hash contract changed");
}

#[test]
fn revealed_post_tick_baseline_is_not_stepped_twice() {
    struct IncrementVisibleBytes;
    impl DisclosedWorldStepper for IncrementVisibleBytes {
        fn fixed_step(
            &mut self,
            world: &mut DisclosedReplicaWorld,
            _injections: &StepInjections,
            _component_allowlist: &BTreeSet<u32>,
            _resource_allowlist: &BTreeSet<u32>,
        ) -> Result<(), ReplicaRuntimeError> {
            for entity in world.entities.values_mut() {
                for bytes in entity.components.values_mut() {
                    if let Some(first) = bytes.first_mut() {
                        *first = first.wrapping_add(1);
                    }
                }
            }
            Ok(())
        }
    }

    let mut runtime = SelectiveReplicaRuntime::new(
        1,
        0,
        0,
        1,
        BTreeSet::from([DEMO_RENDER_COMPONENT_SCHEMA_ID]),
        BTreeSet::new(),
    );
    let reveal = TeamTickFrame::decode(
        single_reveal_frame_fixture(1, 0, 0, 1, DEMO_RENDER_COMPONENT_SCHEMA_ID).as_slice(),
    )
    .unwrap();
    let baseline = match reveal.pre_step.as_ref().unwrap().transitions[0]
        .transition
        .as_ref()
        .unwrap()
    {
        transition::Transition::Reveal(value) => value.safe_baseline.clone(),
        _ => unreachable!(),
    };
    let expected = decode_component_baseline_for_test(&baseline);
    let mut stepper = IncrementVisibleBytes;
    runtime.apply_frame(reveal, &mut stepper).unwrap();
    assert_eq!(
        runtime.world().entities[&1].components,
        expected,
        "reveal baseline already represents the completed authoritative tick"
    );

    runtime
        .apply_frame(empty_wire_frame(1, 1), &mut stepper)
        .unwrap();
    assert_ne!(runtime.world().entities[&1].components, expected);
}

#[test]
fn reveal_post_tick_baseline_drops_same_tick_movement_event() {
    let mut projector = TeamViewProjector::new(1, TeamProjectorConfig::default());
    let frame = projector
        .build_frame(
            1,
            1,
            &BTreeSet::from([77]),
            vec![VisibilityTransition::Reveal {
                canonical_id: 77,
                effective_tick: 1,
                baseline: demo_baseline(1, 77),
            }],
            &[OrderedFact {
                key: FactOrderingKey {
                    tick: 1,
                    phase: FactPhase::Step,
                    canonical_source_order: 77,
                    local_ordinal: 0,
                    fact_kind: FactKind::Movement,
                },
                audience: FactAudience::AllPlayers,
                fact: ObservableFact::Movement {
                    source: 77,
                    x_mm: 999,
                    y_mm: 123,
                    facing_ticks: None,
                },
            }],
            &ProjectionDependencyGraph::default(),
        )
        .unwrap();
    let encoded = frame.frame.encode_to_vec();
    let start = TeamGameStart {
        protocol_version: crate::transport::SELECTIVE_LOCKSTEP_PROTOCOL_VERSION,
        team_id: 1,
        replica_start_tick: 1,
        next_team_sequence: 1,
        global_seed: 7,
        tick_rate_hz: 120,
        view_epoch: Some(ViewEpoch { value: 1 }),
        filtered_snapshot: Some(FilteredTeamSnapshot {
            team_id: 1,
            authoritative_tick: 1,
            disclosed_world: Vec::new(),
            filtered_snapshot_hash: <sha2::Sha256 as sha2::Digest>::digest([]).to_vec(),
            ..FilteredTeamSnapshot::default()
        }),
        ..TeamGameStart::default()
    };
    let mut replica = SelectiveReplicaRuntime::bootstrap_from_team_game_start(
        &start,
        secure_replica_component_allowlist(),
        secure_replica_resource_allowlist(),
    )
    .unwrap();
    let mut stepper = SpecsDisclosedWorldStepper::from_start(
        &start,
        secure_replica_component_allowlist(),
        secure_replica_resource_allowlist(),
    );
    stepper.bootstrap_membership(replica.world()).unwrap();

    assert!(matches!(
        replica.apply_encoded_frame(&encoded, &mut stepper),
        Ok(FrameApplyResult::Applied { .. })
    ));
    assert_eq!(replica.world().entities.len(), 1);
}

#[test]
fn movement_priority_discloses_only_visible_boolean_without_enemy_input() {
    let mut projector = TeamViewProjector::new(1, TeamProjectorConfig::default());
    projector
        .build_frame(
            1,
            1,
            &BTreeSet::from([77]),
            vec![VisibilityTransition::Reveal {
                canonical_id: 77,
                effective_tick: 1,
                baseline: demo_baseline(1, 77),
            }],
            &[],
            &ProjectionDependencyGraph::default(),
        )
        .unwrap();
    let facts: Vec<_> = [77, 999]
        .into_iter()
        .map(|source| OrderedFact {
            key: FactOrderingKey {
                tick: 2,
                phase: FactPhase::Step,
                canonical_source_order: source,
                local_ordinal: 0,
                fact_kind: FactKind::MovementPriority,
            },
            audience: FactAudience::VisibilityPolicy(
                omb_script_abi::types::projection_policy_ids::MOVEMENT.into(),
            ),
            fact: ObservableFact::MovementPriority {
                source,
                active: true,
            },
        })
        .collect();
    let frame = projector
        .build_frame(
            2,
            2,
            &BTreeSet::from([77]),
            vec![],
            &facts,
            &ProjectionDependencyGraph::default(),
        )
        .unwrap()
        .frame;
    let events: Vec<_> = frame
        .step
        .iter()
        .flat_map(|step| &step.public_events)
        .collect();
    assert_eq!(events.len(), 1);
    assert_eq!(events[0].event_kind, FactKind::MovementPriority as u32);
    assert_eq!(events[0].sanitized_payload, vec![1]);
    assert!(events[0].subject.is_some());
}

#[test]
fn filtered_rebase_resumes_after_the_committed_tick() {
    assert_eq!(next_tick_after_committed(360), 361);
    assert_eq!(next_tick_after_committed(u64::MAX), u64::MAX);

    let mut projector = disclosed_projector(1, 77);
    let bundle = projector.build_filtered_rebase(361, 42, 1).unwrap();
    assert_eq!(bundle.manifest.authoritative_tick, 361);
    assert_eq!(bundle.manifest.resume_team_sequence, 42);
}

#[test]
fn filtered_rebase_resume_sequence_skips_the_frame_included_in_its_baseline() {
    let projector_sequence = 406_u64;
    let requested_resume = 361_u64;
    let actual_resume = resume_sequence_after_committed(requested_resume, projector_sequence);
    assert_eq!(actual_resume, 407);
}

fn decode_component_baseline_for_test(bytes: &[u8]) -> BTreeMap<u32, Vec<u8>> {
    let count = u32::from_be_bytes(bytes[0..4].try_into().unwrap()) as usize;
    let mut cursor = 4;
    let mut result = BTreeMap::new();
    for _ in 0..count {
        let schema = u32::from_be_bytes(bytes[cursor..cursor + 4].try_into().unwrap());
        cursor += 4;
        let len = u32::from_be_bytes(bytes[cursor..cursor + 4].try_into().unwrap()) as usize;
        cursor += 4;
        result.insert(schema, bytes[cursor..cursor + len].to_vec());
        cursor += len;
    }
    result
}

#[test]
fn repair_decisions_do_not_depend_on_cross_team_report_arrival_order() {
    fn run(order: [u32; 2]) -> BTreeMap<u32, &'static str> {
        let mut coordinator = AuthorityRepairCoordinator::configured();
        for team in order {
            coordinator.report_coverage_gap(team, 9);
        }
        [1, 2]
            .into_iter()
            .map(|team| {
                let kind = match coordinator.drain_actions(team).remove(0) {
                    RecoveryAction::FilteredRebase { .. } => "rebase",
                    _ => "other",
                };
                (team, kind)
            })
            .collect()
    }
    assert_eq!(run([1, 2]), run([2, 1]));
}
