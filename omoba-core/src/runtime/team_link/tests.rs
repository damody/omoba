//! A small made-up match over the stream: a hero (unit 1) and creeps (units 2 and on) that walk.
use super::player::LinkPlayer;
use super::sender::{TeamLinkSender, DATAGRAMS, PACKET_BYTES};
use super::*;
use crate::game_proto::ReplicaEntityId;
use crate::runtime::{encode_component_baseline, encode_demo_render_state, encode_disclosed_property, DemoRenderState, DEMO_RENDER_COMPONENT_SCHEMA_ID, DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID};
use std::time::{Duration, Instant};

const PLAYER: u32 = 7;
const SPEED: i64 = 3 * 1024;

fn unit(id: u64) -> Option<ReplicaEntityId> { Some(ReplicaEntityId { value: id }) }

fn reveal(id: u64, hero: bool, at: [i64; 2], tick: u64) -> Transition {
    let render = encode_demo_render_state(DemoRenderState { x_raw: at[0], y_raw: at[1], team_id: 1, kind: if hero { 1 } else { 2 }, owner_player_id: if hero { PLAYER } else { 0 } });
    let full = omoba_sim::Fixed64::from_i32(100);
    let property = encode_disclosed_property(&crate::runtime::native::comp::CProperty { hp: full, mhp: full, msd: full, def_physic: omoba_sim::Fixed64::ZERO, def_magic: omoba_sim::Fixed64::ZERO });
    let safe_baseline = encode_component_baseline(&[(DEMO_RENDER_COMPONENT_SCHEMA_ID, &render), (DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID, &property)]);
    Transition { transition: Some(T::Reveal(RevealEntity { replica_entity_id: unit(id), disclosure_epoch: Some(DisclosureEpoch { value: 1 }), effective_tick: tick, entity_kind: 0, safe_baseline, disclosed_dependencies: Vec::new(), stable_sub_index: 0 })) }
}

fn forget(id: u64, tick: u64) -> Transition {
    Transition { transition: Some(T::Forget(ForgetEntity { replica_entity_id: unit(id), disclosure_epoch: Some(DisclosureEpoch { value: 1 }), effective_tick: tick, ..Default::default() })) }
}

fn event(kind: u32, id: u64, payload: Vec<u8>) -> TeamPublicEvent { TeamPublicEvent { event_kind: kind, subject: unit(id), sanitized_payload: payload, stable_sub_index: 0 } }

fn walk(id: u64, at: [i64; 2]) -> TeamPublicEvent { event(MOVE, id, [&at[0].to_le_bytes()[..], &at[1].to_le_bytes(), &0i32.to_le_bytes()].concat()) }

fn frame(tick: u64, transitions: Vec<Transition>, public_events: Vec<TeamPublicEvent>) -> TeamTickFrame {
    let mut frame = TeamTickFrame { team_id: 1, server_tick: tick, replica_tick: tick, team_sequence: tick, view_epoch: Some(ViewEpoch { value: 1 }),
        authority_revision: Some(AuthorityRevision { value: 2 * tick }), pre_step: Some(PreStep { transitions, ..Default::default() }),
        step: Some(Step { public_events, ..Default::default() }), post_step: Some(PostStep::default()), ..Default::default() };
    settle(&mut frame);
    frame
}

const CREEPS: std::ops::Range<u64> = 2..12;
fn creep(id: u64, tick: u64) -> [i64; 2] { [tick as i64 * SPEED, id as i64 * 40 * 1024] }

/// Tick 1 shows everyone; then the creeps walk on.
fn quiet(tick: u64) -> TeamTickFrame {
    if tick == 1 { return frame(1, std::iter::once(reveal(1, true, [0; 2], 1)).chain(CREEPS.map(|id| reveal(id, false, creep(id, 1), 1))).collect(), Vec::new()); }
    frame(tick, Vec::new(), CREEPS.map(|id| walk(id, creep(id, tick))).collect())
}

/// Hero news that nobody can foretell.
fn loud(tick: u64) -> TeamTickFrame {
    let mut frame = quiet(tick);
    if tick > 1 { frame.step.as_mut().unwrap().public_events.push(event(CUE, 1, tick.wrapping_mul(0x9E37_79B9_7F4A_7C15).to_le_bytes().to_vec())); settle(&mut frame); }
    frame
}

fn moves(frame: &TeamTickFrame, id: u64) -> Option<[i64; 2]> {
    frame.step.iter().flat_map(|step| &step.public_events).find(|event| event.event_kind == MOVE && place(&event.subject) == id).map(|event| [word(&event.sanitized_payload, 0), word(&event.sanitized_payload, 8)])
}

#[test]
fn a_match_that_goes_as_foretold_is_silent() {
    let mut sender = TeamLinkSender::default();
    let sent: Vec<u64> = (1..=900).filter(|tick| sender.push(quiet(*tick), false).is_some()).collect();
    assert!(sent.iter().all(|tick| *tick < 60), "{sent:?}");
}

#[test]
fn no_second_has_more_datagrams_than_the_budget_and_each_fits_one() {
    let mut sender = TeamLinkSender::default();
    let mut sent = Vec::new();
    for tick in 1..=1200 {
        let Some(packet) = sender.push(loud(tick), false) else { continue };
        assert!(packet.bytes.len() <= PACKET_BYTES);
        sent.push(tick);
    }
    assert!(sent.windows(DATAGRAMS + 1).all(|some| some[DATAGRAMS] - some[0] >= crate::lockstep_timing::LOCKSTEP_TPS_U64), "{sent:?}");
    assert!(sent.windows(2).all(|two| two[1] - two[0] <= super::sender::HOLD as u64 + 1), "{sent:?}");
}

#[test]
fn what_an_order_did_is_told_at_once_however_much_else_there_is() {
    let mut sender = TeamLinkSender::default();
    sender.people = vec![PLAYER];
    let mut told = Vec::new();
    for tick in 1..=1200 {
        let mut frame = loud(tick);
        if tick >= 100 && tick % 40 == 0 { frame.step.as_mut().unwrap().accepted_inputs.push(TeamAcceptedInput { player_id: PLAYER, ..Default::default() }); }
        if let Some(packet) = sender.push(frame, false) { told.push((tick, packet.last_tick)); }
    }
    for order in (120..1200).step_by(40) { assert!(told.contains(&(order + 1, order + 1)), "order at {order}: {told:?}"); }
}

/// Sends `frames` over a line on which packet n takes `late(n)`, and plays them. Gives the ticks as played, and when.
fn play(frames: impl Iterator<Item = TeamTickFrame>, late: impl Fn(usize) -> u64) -> Vec<TeamTickFrame> {
    let start = Instant::now();
    let mut sender = TeamLinkSender::default();
    let (mut player, mut line, mut out, mut count) = (None::<LinkPlayer>, Vec::new(), Vec::new(), 0);
    let mut arrives = start;
    for frame in frames {
        let tick = frame.replica_tick;
        let now = start + Duration::from_nanos(tick * 1_000_000_000 / 60);
        if let Some(packet) = sender.push(frame, player.is_none()) {
            if player.is_none() { player = LinkPlayer::join(&sender.state().unwrap(), now); }
            // In order, as the connection gives them.
            else { count += 1; arrives = arrives.max(now + Duration::from_millis(late(count))); line.push((arrives, packet.bytes)); }
        }
        let Some(player) = &mut player else { continue };
        for part in 0..4 {
            let now = now + Duration::from_millis(part * 4);
            while line.first().is_some_and(|(at, _)| *at <= now) { assert!(player.receive(&line.remove(0).1, now)); }
            out.extend(player.due(now));
        }
    }
    out
}

#[test]
fn a_blow_and_a_death_that_come_late_show_once_and_in_order() {
    let frames = (1..=600).map(|tick| {
        let mut frame = loud(tick);
        let step = frame.step.as_mut().unwrap();
        if tick >= 300 { step.public_events.retain(|event| place(&event.subject) != 5); }
        if tick == 299 { step.public_events.push(event(ABILITY, 1, vec![9; 12])); }
        if tick == 300 { frame.pre_step.as_mut().unwrap().transitions.push(forget(5, 300)); }
        settle(&mut frame);
        frame
    });
    let played = play(frames, |n| if n % 5 == 0 { 180 } else { 20 });
    assert!(played.windows(2).all(|two| two[1].replica_tick == two[0].replica_tick + 1));
    let blow: Vec<u64> = played.iter().flat_map(|frame| frame.step.iter().flat_map(|step| &step.public_events).filter(|event| event.event_kind == ABILITY).map(|_| frame.replica_tick)).collect();
    let death: Vec<u64> = played.iter().flat_map(|frame| frame.pre_step.iter().flat_map(|pre| &pre.transitions).filter(|row| matches!(row.transition, Some(T::Forget(_)))).map(|_| frame.replica_tick)).collect();
    assert_eq!((blow.len(), death.len()), (1, 1));
    assert!(blow[0] >= 299 && blow[0] <= death[0], "{blow:?} {death:?}");
    // Every cue of the hero shows, each once.
    let cues: Vec<&Vec<u8>> = played.iter().flat_map(|frame| frame.step.iter().flat_map(|step| &step.public_events)).filter(|event| event.event_kind == CUE).map(|event| &event.sanitized_payload).collect();
    let mut once = cues.clone();
    once.sort_unstable();
    once.dedup();
    assert_eq!(once.len(), cues.len());
    assert!(cues.len() > 550);
}

#[test]
fn a_foretold_tick_kills_nobody_and_a_creep_that_turned_is_led_back_in_small_steps() {
    // All creeps turn back at tick 300, unforeseen, and that packet is late.
    let place_of = |id: u64, tick: u64| { let at = creep(id, tick.min(300)); [at[0] - tick.saturating_sub(300) as i64 * SPEED, at[1]] };
    let frames = (1..=600).map(|tick| { let mut frame = loud(tick); for event in &mut frame.step.as_mut().unwrap().public_events { if event.event_kind == MOVE { let id = place(&event.subject); *event = walk(id, place_of(id, tick)); } } frame });
    let played = play(frames, |n| if n % 6 == 0 { 250 } else { 20 });
    assert!(played.iter().all(|frame| frame.pre_step.iter().all(|pre| pre.transitions.is_empty())));
    let path: Vec<[i64; 2]> = played.iter().filter_map(|frame| moves(frame, 4)).collect();
    assert!(path.len() > 400);
    for two in path.windows(2) { assert!((two[1][0] - two[0][0]).abs() <= 20 * 1024 + 2, "{two:?}"); }
    let last = played.last().unwrap();
    let truth = place_of(4, last.replica_tick);
    assert!(moves(last, 4).is_none_or(|at| (at[0] - truth[0]).abs() <= 30 * 1024), "{:?} {truth:?}", moves(last, 4));
}

#[test]
fn a_packet_after_a_missing_one_is_refused() {
    let mut sender = TeamLinkSender::default();
    let mut packets = (1..=200).filter_map(|tick| { let packet = sender.push(loud(tick), true)?; Some((packet, sender.state().unwrap())) });
    let mut player = LinkPlayer::join(&packets.next().unwrap().1, Instant::now()).unwrap();
    assert!(player.receive(&packets.next().unwrap().0.bytes, Instant::now()));
    packets.next().unwrap();
    assert!(!player.receive(&packets.next().unwrap().0.bytes, Instant::now()));
}

/// The connection players use: who goes straight on costs nothing, and whatever it does otherwise
/// (turns, stops, is thrown, leaves and comes back) comes out as it was, also after a raw frame.
#[test]
#[cfg(feature = "kcp")]
fn a_hero_that_goes_straight_on_is_not_told_and_every_row_comes_back_exactly() {
    use super::frame_stream::FrameStream;
    let set = |id: u64, at: [i64; 2], face: Option<i32>| event(FactKind::Movement as u32, id,
        [&at[0].to_le_bytes()[..], &at[1].to_le_bytes(), &face.map_or(Vec::new(), |v| v.to_le_bytes().to_vec())].concat());
    let (mut here, mut there) = (FrameStream::default(), FrameStream::default());
    let mut at = [0_i64, 0_i64];
    for tick in 1..=200_u64 {
        let (step, face) = match tick {
            0..=60 => ([3000, 1200], Some(77)),
            61..=100 => ([-900, 2500], Some(300 + tick as i32)),
            110 => ([1 << 45, -(1 << 44)], None),
            101..=130 => ([0, 0], Some(9)),
            _ => ([3000, 1200], Some(omoba_sim::trig::atan2(omoba_sim::Fixed64::from_raw(1200), omoba_sim::Fixed64::from_raw(3000)).ticks())),
        };
        at = [at[0] + step[0], at[1] + step[1]];
        let mut rows = vec![set(1 << 32 | 5, at, face)];
        if tick % 7 == 0 { rows.push(set(1 << 32 | 6, [tick as i64, 5], None)); }
        if tick == 90 { rows.push(event(FactKind::Movement as u32, 1 << 32 | 7, vec![1, 2, 3])); }
        let mut sent = frame(tick, if tick == 150 { vec![forget(1 << 32 | 5, tick)] } else { Vec::new() }, rows);
        sent.protocol_version = crate::transport::SELECTIVE_LOCKSTEP_PROTOCOL_VERSION;
        match here.encode(&sent) {
            Some(bytes) => {
                assert_eq!(there.decode(&bytes).as_ref(), Some(&sent), "tick {tick}");
            }
            None => { assert!(tick == 1, "tick {tick}"); here.raw(&sent); there.raw(&sent); }
        }
    }
    let mut sets = super::set_motion::SetMotion::default();
    let told: Vec<_> = (1..=4_i64).map(|tick| {
        let mut one = frame(tick as u64, Vec::new(), vec![set(9, [tick * 3000, 7], Some(5))]);
        sets.apply(&mut one, false).unwrap();
        one.step.unwrap().public_events[0].sanitized_payload.len()
    }).collect();
    assert_eq!(told[2..], [1, 1], "straight on: {told:?}");
}
