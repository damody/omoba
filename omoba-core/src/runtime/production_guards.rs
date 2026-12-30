#[test]
fn production_selective_consumers_cannot_use_noop_stepper() {
    let observer = include_str!("observer_validation.rs");
    assert!(!observer.contains("NoopDisclosedWorldStepper"));
}

#[test]
fn authoritative_runtime_consumes_the_shared_phase_table() {
    let backend = include_str!("../../../omb/src/state/core.rs");
    let filtered = include_str!("filtered_specs.rs");
    let driver = include_str!("native/simulation_driver.rs");
    assert!(backend.contains("run_deterministic_gameplay_phases"));
    assert!(!backend.contains("const DETERMINISTIC_GAMEPLAY_PHASES"));
    for source in [backend, filtered, driver] {
        assert!(source.contains("drain_pending_summoner_casts"));
    }
    let expected = super::DETERMINISTIC_GAMEPLAY_PHASES;
    assert_eq!(
        expected.first(),
        Some(&super::DeterministicGameplayPhase::Dispatcher)
    );
    assert_eq!(
        expected.last(),
        Some(&super::DeterministicGameplayPhase::PostScriptOutcomes)
    );
    assert_eq!(expected.len(), 19);
}

#[test]
fn maintained_drivers_drain_summoner_casts_between_ability_casts_and_moves() {
    for source in [
        include_str!("../../../omb/src/state/core.rs"),
        include_str!("filtered_specs.rs"),
        include_str!("native/simulation_driver.rs"),
    ] {
        let ability = source.find("drain_pending_ability_casts(").expect("ability drain call");
        let summoner = source.find("drain_pending_summoner_casts(").expect("summoner drain call");
        let ward = source.find("drain_pending_ward_placements(").expect("ward drain call");
        let moves = source.find("drain_pending_moves(").expect("move drain call");
        assert!(ability < summoner && summoner < ward && ward < moves);
    }
    let phases = super::DETERMINISTIC_GAMEPLAY_PHASES;
    let ability = phases.iter().position(|phase| *phase == super::DeterministicGameplayPhase::AbilityCasts).unwrap();
    let summoner = phases.iter().position(|phase| *phase == super::DeterministicGameplayPhase::SummonerCasts).unwrap();
    let moves = phases.iter().position(|phase| *phase == super::DeterministicGameplayPhase::Moves).unwrap();
    assert_eq!(summoner, ability + 1);
    assert_eq!(moves, summoner + 1);
    assert_eq!(phases[summoner] as u16 as usize, summoner);
}

#[test]
fn steady_state_projection_does_not_call_visible_demo_repairs() {
    let projector = include_str!("team_projector.rs");
    let production = projector
        .split("impl TeamViewProjector")
        .next()
        .unwrap_or(projector);
    assert!(!production.contains("enqueue_visible_demo_repairs("));
}

#[test]
fn fixed_observer_team_contract_is_exactly_two_teams() {
    assert_eq!(super::SUPPORTED_REPLICA_TEAMS, [1, 2]);
}

#[test]
fn broadcaster_fans_out_the_same_encoded_payload_to_network_and_observer() {
    let transport = include_str!("../../../omb/src/transport/kcp_transport.rs");
    assert!(transport.contains("bytes: Arc::clone(&encoded)"));
    assert!(transport.contains("build_framed_bytes(TAG_TEAM_TICK_FRAME_V2, &encoded)"));
    assert!(transport.contains("observer_tap_broadcast.try_frame"));
    assert!(transport.contains("Arc::clone(&encoded)"));
}

#[test]
fn initial_observer_bootstrap_has_only_the_actual_session_outbound_source() {
    let transport = include_str!("../../../omb/src/transport/kcp_transport.rs");
    let state = include_str!("../../../omb/src/state/core.rs");
    const TAP: &str = "observer_tap_broadcast.try_bootstrap";
    let arm = transport
        .split_once("LockstepFrame::TeamGameStartV2 { client_session_id, msg } => {")
        .and_then(|(_, rest)| rest.split_once("LockstepFrame::TeamTickFrameV2 {"))
        .expect("TeamGameStart broadcast arm")
        .0;
    // A player's start goes through the private outbox, any other session's straight to its queue.
    let (private, direct) = arm
        .split_once("let encoded: Arc<[u8]> = Arc::from(msg.encode_to_vec());")
        .expect("private and direct TeamGameStart paths");
    for (path, source, enqueue) in [
        ("private", private, "private_outbox.deliver("),
        ("direct", direct, "session.event_tx.try_send(frame_arc)"),
    ] {
        let enqueue = source.find(enqueue).unwrap_or_else(|| panic!("{path} TeamGameStart enqueue"));
        let tap = source.find(TAP).unwrap_or_else(|| panic!("{path} observer bootstrap tap"));
        assert!(
            enqueue < tap,
            "observer may not bootstrap before player enqueue ({path})"
        );
        assert_eq!(source.matches(TAP).count(), 1, "{path}");
    }
    // A refused private start never reaches the observer.
    let refused = private.find("refuse_private(s); }").expect("private refusal");
    let accepted = refused + private[refused..].find("} else {").expect("accepted private start");
    assert!(accepted < private.find(TAP).unwrap());
    assert_eq!(transport.matches(TAP).count(), 2, "no bootstrap outside the TeamGameStart arm");
    assert!(!state.contains("first_bootstrap || observer_rebootstrap_teams"));
}

#[test]
fn world_maintain_is_limited_to_the_two_outcome_boundaries() {
    for source in [
        include_str!("../../../omb/src/state/core.rs"),
        include_str!("filtered_specs.rs"),
    ] {
        assert!(source.contains("matches!(phase, P::PreScriptOutcomes | P::PostScriptOutcomes)"));
    }
}

#[test]
fn gameplay_rng_does_not_seed_by_entity_system_or_action() {
    for source in [
        include_str!("native/tick/tower_tick.rs"),
        include_str!("native/tick/hero_tick.rs"),
        include_str!("native/tick/damage_tick.rs"),
        include_str!("native/game_processor.rs"),
        include_str!("native/scripting/parallel_world_adapter.rs"),
    ] {
        assert!(!source.contains("from_master_entity("));
        assert!(!source.contains("from_master_ordinal("));
    }
}

#[test]
fn secure_replica_allowlists_have_one_production_source() {
    for source in [
        include_str!("team_projector.rs"),
        include_str!("observer_validation.rs"),
    ] {
        assert!(source.contains("secure_replica_component_allowlist"));
        assert!(!source.contains("component_allowlist: BTreeSet::from"));
        assert!(!source.contains("resource_allowlist: BTreeSet::from"));
    }
}

#[test]
fn fog_demo_contract_assets_are_explicit() {
    let map = include_str!("../../../scripts/lua_data/FOG_2TEAM_DEMO/map.lua");
    for required in [
        "Rows = 10",
        "Columns = 10",
        "VisionRadius = 700.0",
        "LastKnownIndexes",
        "VisionTrees",
        "VisionOccluderPolygons",
        "PatrolIndexes",
    ] {
        assert!(map.contains(required), "fog demo missing {required}");
    }
    let initialization = include_str!("native/initialization.rs");
    assert!(initialization.contains("assert_eq!(team_counts, [34, 33, 33])"));
    assert!(initialization.contains("grid=100 heroes=2"));
}

#[test]
fn evidence_tools_fail_closed_and_never_kill_by_image_name() {
    let compare = include_str!("../../../scripts/compare_fog_evidence.lua");
    assert!(compare.contains("UNVERIFIED"));
    assert!(compare.contains("opponent-sentinel-absence"));
    let launcher = include_str!("../../../run_2player.bat");
    assert!(!launcher.to_ascii_lowercase().contains("taskkill"));
    let process = include_str!("../../../tools/lua/lib/process.lua");
    assert!(process.contains("assert_identity"));
}

#[test]
fn netem_proxy_is_transport_only_and_launcher_termination_is_pid_scoped() {
    let manifest = include_str!("../../../omoba-netem-proxy/Cargo.toml");
    let source = [
        include_str!("../../../omoba-netem-proxy/src/lib.rs"),
        include_str!("../../../omoba-netem-proxy/src/route.rs"),
        include_str!("../../../omoba-netem-proxy/src/runtime.rs"),
    ]
    .join("\n");
    for forbidden in ["specs", "fyrox", "base_content", "omoba-core", "script-abi"] {
        assert!(
            !manifest.to_ascii_lowercase().contains(forbidden),
            "netem manifest contains gameplay dependency {forbidden}"
        );
        assert!(
            !source.to_ascii_lowercase().contains(forbidden),
            "netem source contains gameplay dependency {forbidden}"
        );
    }
    let stop = include_str!("../../../scripts/stop_netem_proxy.lua");
    assert!(!stop.to_ascii_lowercase().contains("taskkill"));
    assert!(stop.contains("assert_identity"));
    assert!(stop.contains("expected-exe"));
    let reveal_after_hide = include_str!(
        "../../../openspec/changes/simulate-client-rtt-delay/fixtures/reveal-after-hide.json"
    );
    let reveal_after_forget = include_str!(
        "../../../openspec/changes/simulate-client-rtt-delay/fixtures/reveal-after-forget.json"
    );
    assert!(reveal_after_hide.contains("\"arrival_order\": [2, 1]"));
    assert!(reveal_after_hide.contains("\"expected_final_state\": \"hidden\""));
    assert!(reveal_after_forget.contains("\"expected_final_state\": \"retired\""));
}
