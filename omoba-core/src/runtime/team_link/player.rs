//! The receiving end: packets of several ticks come in, single ticks go out at the pace of the match.
//!
//! No packet means that all went as foretold, that there will be one soon for several ticks, or that it is
//! late; nobody can tell them apart when it matters. So a tick is played as foretold when its packet did
//! not come, about as late as packets are on this line, and when one comes that tells of it after all, the next tick also carries what those ticks lacked, as absolute values:
//! ticks never go back, and an effect plays once, late.
use super::{happens, place, Link, Row, Unit, ATTACK, MOVE, T};
use crate::game_proto::*;
use crate::runtime::FactKind;
use std::collections::{BTreeMap, BTreeSet, VecDeque};
use std::time::{Duration, Instant};

const TICK: Duration = Duration::from_nanos(1_000_000_000 / crate::lockstep_timing::LOCKSTEP_TPS_U64);
const MOST_DELAY: Duration = Duration::from_millis(350);
/// Without a word from the server for this long it is asked whether it is still there.
pub const ASK_AFTER: Duration = Duration::from_secs(5);
/// And if it does not answer for this long, nothing is foretold any longer.
const ANSWER_WITHIN: Duration = Duration::from_millis(1500);
/// How long the lateness of a packet is remembered.
const REMEMBER: Duration = Duration::from_secs(6);
/// The most ticks that go out in one [`LinkPlayer::due`].
const AT_ONCE: usize = 64;

/// What a tick that sets others right leaves for the next one.
#[derive(Default)]
struct Carry {
    /// 0: nothing waits.
    tick: u64,
    /// The dead leave after the tick that shows their last blow.
    dead: Vec<Transition>,
    /// Of units that came into sight in the ticks set right: their body is taken as it is at the end of the
    /// tick, so what was told of them since then follows it.
    events: Vec<TeamPublicEvent>,
    effects: Vec<SanitizedExternalEffect>,
}

/// Where a unit truly is that is shown elsewhere and on its way there.
/// From tick `from` on: before, it may not be there yet.
struct Glide { from: u64, at: [i64; 2], facing: i32 }

/// The furthest a unit on its way back to its place goes in one tick.
const GLIDE: i64 = 20 * 1024;
/// Further than this it did not walk: it was thrown or it leapt, and is shown there at once.
const LEAP: i64 = 400 * 1024;

pub struct LinkPlayer {
    /// What the server told, and the ticks of it that are still to be played.
    told: Link,
    ready: VecDeque<TeamTickFrame>,
    /// The ticks played as foretold after the last one told, and the model they came from.
    ahead: Option<Link>,
    played: u64,
    /// The tick that sets right what was foretold wrongly.
    mended: u64,
    /// What of the ticks set right waits for the tick after.
    carry: Carry,
    /// Units played away from their place glide back to it.
    glides: BTreeMap<u64, Glide>,
    /// Where the creeps were shown last.
    shown: BTreeMap<u64, [i64; 2]>,
    /// When tick zero would have come, were every packet as fast as the fastest.
    start: Instant,
    /// How much later than that the packets came, lately.
    waits: VecDeque<(Instant, Duration)>,
    delay: Duration,
    wanted: Duration,
    heard: Instant,
}

impl LinkPlayer {
    /// Joins the stream after the last tick of `state`, which is a [`Link::save`].
    pub fn join(state: &[u8], now: Instant) -> Option<Self> {
        Self::from_model(Link::load(state)?, now)
    }

    pub(super) fn from_model(told: Link, now: Instant) -> Option<Self> {
        let played = told.tick();
        let shown = told.places();
        Some(Self { told, ready: VecDeque::new(), ahead: None, played, mended: 0, carry: Carry::default(), glides: BTreeMap::new(), shown, start: now.checked_sub(TICK * played as u32)?, waits: VecDeque::new(), delay: TICK, wanted: TICK, heard: now })
    }

    /// The server showed that it is there.
    pub fn hear(&mut self, now: Instant) { self.heard = now; }

    /// A packet. `false`: it does not fit, and the stream has to be joined anew.
    pub fn receive(&mut self, bytes: &[u8], now: Instant) -> bool {
        self.receive_inner(bytes, now, None)
    }

    pub(super) fn receive_adopted(&mut self, bytes: &[u8], now: Instant) -> bool {
        self.receive_inner(bytes, now, Some(super::CATCH_UP))
    }

    fn receive_inner(&mut self, bytes: &[u8], now: Instant, limit: Option<usize>) -> bool {
        self.heard = now;
        let from = self.told.tick();
        let before = self.ahead.is_some().then(|| self.told.clone());
        let Some(last_frame) = self.told.last.as_ref() else { return false };
        let team = last_frame.team_id;
        let view = last_frame.view_epoch.as_ref().map(|v| v.value);
        let mut cursor = (last_frame.replica_tick, last_frame.team_sequence);
        let Some((_, frames)) = self.told.receive_bounded(bytes, limit) else { return false };
        // Validate the entire wire history before make_up can collapse missed ticks.
        for f in &frames {
            let Some(next) = cursor.0.checked_add(1).zip(cursor.1.checked_add(1)) else { return false };
            if next != (f.replica_tick, f.team_sequence) || f.team_id != team
                || f.view_epoch.as_ref().map(|v| v.value) != view { return false; }
            cursor = next;
        }
        let last = self.told.tick();
        // The clock runs by the packets that came fastest; it also follows one that runs slower.
        let came = now.checked_sub(TICK * last as u32).unwrap_or(now);
        self.start = if came < self.start { came } else { self.start + (came - self.start).min(Duration::from_micros(50)) };
        // Most packets make it within this; a tick whose packet does not is foretold and set right later.
        self.waits.push_back((now, now.saturating_duration_since(self.start + TICK * last as u32)));
        while self.waits.front().is_some_and(|(at, _)| now.saturating_duration_since(*at) > REMEMBER) { self.waits.pop_front(); }
        let mut waits: Vec<Duration> = self.waits.iter().map(|(_, wait)| *wait).collect();
        waits.sort_unstable();
        self.wanted = (waits[waits.len() * 3 / 4] + Duration::from_millis(3)).min(MOST_DELAY);
        match (self.ahead.take(), before) {
            (Some(ahead), Some(before)) => self.make_up(ahead, before, from, frames),
            _ => self.ready.extend(frames),
        }
        true
    }

    /// `frames` came after some of their ticks were played as foretold.
    fn make_up(&mut self, ahead: Link, before: Link, from: u64, frames: Vec<TeamTickFrame>) {
        self.mended = ahead.tick() + 1;
        // Set right twice before the first could be shown: those still leave.
        let gone = (ahead.tick() - from) as usize;
        if frames.len() <= gone {
            // All of them are past. From here on both go as foretold, but from another state.
            let mut now = self.told.clone();
            now.foretell(gone - frames.len());
            let mut next = now.clone();
            let frame = foretold(&mut next);
            let truth = now.places();
            self.glide(&ahead, &truth);
            self.ready.push_back(merge(&frames, frame, &before, &ahead, &truth, &mut self.carry));
            self.ahead = Some(next);
            // The frame is made, not told: it goes out next, and the model ahead is after it already.
            return;
        }
        let mut frames = VecDeque::from(frames);
        let missed: Vec<_> = frames.drain(..gone).collect();
        if missed.is_empty() { self.ready.extend(frames); return; }
        let next = frames.pop_front().expect("more frames than those past");
        let truth = standing(&before, &missed);
        self.glide(&ahead, &truth);
        self.ready.push_back(merge(&missed, next, &before, &ahead, &truth, &mut self.carry));
        self.ready.extend(frames);
    }

    /// From where the units were played to where they are.
    fn glide(&mut self, ahead: &Link, truth: &BTreeMap<u64, [i64; 2]>) {
        for (id, at) in truth {
            let (Some(unit), Some(shown)) = (ahead.units.get(id), self.shown.get(id)) else { continue };
            let from = self.glides.get(id).map_or(self.mended, |glide| glide.from);
            if shown == at || (0..2).any(|on| (shown[on] - at[on]).abs() > LEAP) { self.glides.remove(id); } else { self.glides.insert(*id, Glide { from, at: *at, facing: unit.facing }); }
        }
    }

    /// Shows the gliding units on their way.
    fn show(&mut self, frame: &mut TeamTickFrame) {
        for transition in frame.pre_step.iter().flat_map(|pre| &pre.transitions) {
            match &transition.transition {
                Some(T::Forget(row)) => { self.glides.remove(&place(&row.replica_entity_id)); self.shown.remove(&place(&row.replica_entity_id)); }
                Some(T::Reveal(row)) => {
                    self.glides.remove(&place(&row.replica_entity_id));
                    let unit = Unit::new(row);
                    if !unit.hero { self.shown.insert(place(&row.replica_entity_id), unit.at); }
                }
                _ => {}
            }
        }
        let step = frame.step.get_or_insert_with(Step::default);
        // Nobody walks this far in a tick: what was told of the unit was not quite where it is.
        for event in step.public_events.iter().filter(|event| event.event_kind == MOVE) {
            let id = place(&event.subject);
            let Some(shown) = self.shown.get(&id).filter(|_| !self.glides.contains_key(&id)) else { continue };
            let at = [super::word(&event.sanitized_payload, 0), super::word(&event.sanitized_payload, 8)];
            let off = [shown[0] - at[0], shown[1] - at[1]];
            if off.iter().any(|off| off.abs() > GLIDE) && off.iter().all(|off| off.abs() <= LEAP) { self.glides.insert(id, Glide { from: frame.replica_tick, at, facing: 0 }); }
        }
        let mut rows: BTreeMap<u64, usize> = step.public_events.iter().enumerate().filter(|(_, event)| event.event_kind == MOVE).map(|(at, event)| (place(&event.subject), at)).collect();
        let tick = frame.replica_tick;
        self.glides.retain(|id, glide| {
            if tick < glide.from { return true; }
            let row = rows.remove(id);
            if let Some(payload) = row.map(|row| &step.public_events[row].sanitized_payload) {
                glide.at = [super::word(payload, 0), super::word(payload, 8)];
                if let Some(facing) = payload.get(16..20) { glide.facing = i32::from_le_bytes(facing.try_into().unwrap()); }
            }
            let shown = self.shown.get(id).copied().unwrap_or(glide.at);
            let off = [shown[0] - glide.at[0], shown[1] - glide.at[1]];
            let far = off[0].abs().max(off[1].abs());
            // Thrown on its way, it is there at once.
            let off = if far <= GLIDE || far > LEAP { [0; 2] } else { off.map(|off| off * (far - GLIDE) / far) };
            let mut payload = [(glide.at[0] + off[0]).to_le_bytes(), (glide.at[1] + off[1]).to_le_bytes()].concat();
            payload.extend(glide.facing.to_le_bytes());
            match row {
                Some(row) => step.public_events[row].sanitized_payload = payload,
                None => step.public_events.push(TeamPublicEvent { event_kind: MOVE, subject: Some(ReplicaEntityId { value: *id }), sanitized_payload: payload, stable_sub_index: 0 }),
            }
            off != [0; 2]
        });
        for event in step.public_events.iter().filter(|event| event.event_kind == MOVE) {
            if let Some(shown) = self.shown.get_mut(&place(&event.subject)) { *shown = [super::word(&event.sanitized_payload, 0), super::word(&event.sanitized_payload, 8)]; }
        }
        super::settle(frame);
    }

    /// The last tick the server has reached by now, as far as one can know.
    pub fn server_tick(&self, now: Instant) -> u64 {
        let seen = self.told.tick().max(self.played);
        if self.silent(now) { return seen; }
        seen.max((now.saturating_duration_since(self.start).as_nanos() / TICK.as_nanos()) as u64)
    }

    fn silent(&self, now: Instant) -> bool { now.saturating_duration_since(self.heard) > ASK_AFTER + ANSWER_WITHIN }

    /// The ticks to play by `now`.
    pub fn due(&mut self, now: Instant) -> Vec<TeamTickFrame> {
        // The delay grows at once with what a tick had to wait and shrinks slowly.
        self.delay = if self.wanted > self.delay { self.wanted } else { self.delay - (self.delay - self.wanted).min(Duration::from_millis(1)) };
        let mut out = Vec::new();
        while out.len() < AT_ONCE {
            let when = self.start + TICK * (self.played + 1) as u32;
            let frame = if self.ready.front().is_some() {
                if when + self.delay > now { break; }
                self.ready.pop_front().expect("just seen")
            } else {
                if when + self.delay > now || self.silent(now) { break; }
                let ahead = self.ahead.get_or_insert_with(|| self.told.clone());
                foretold(ahead)
            };
            self.played = frame.replica_tick;
            let mut frame = frame;
            if self.carry.tick != 0 && frame.replica_tick >= self.carry.tick { std::mem::take(&mut self.carry).deliver(&mut frame); }
            self.show(&mut frame);
            // The hash is of the state as told, which this one is not yet.
            if !self.exact() { if let Some(post) = &mut frame.post_step { post.hash_checkpoint = None; } }
            out.push(frame);
        }
        out
    }

    /// Whether what was played up to now comes to what was told.
    pub fn exact(&self) -> bool { self.ahead.is_none() && self.played >= self.mended && self.carry.tick == 0 }

    /// When [`Self::due`] has something next, if no packet comes before.
    pub fn next(&self) -> Instant {
        self.start + TICK * (self.played + 1) as u32 + self.delay
    }
}

/// The next tick of `link` as it is foretold.
fn foretold(link: &mut Link) -> TeamTickFrame {
    let mut frame = link.foretell(1).remove(0);
    // The team's sight is one picture of its tick: a wrong one could not be set right.
    // An unconfirmed local tick cannot certify a price. Keep the shared codec state intact.
    if let Some(step) = &mut frame.step {
        step.public_events.retain(|event| event.event_kind != super::FOG
            && !(event.event_kind == FactKind::Hud as u32 && super::hud::stamp(&event.sanitized_payload)));
    }
    frame
}

/// Where the loose units stand after `frames`.
fn standing(before: &Link, frames: &[TeamTickFrame]) -> BTreeMap<u64, [i64; 2]> {
    let mut at: BTreeMap<u64, [i64; 2]> = before.places();
    for frame in frames {
        for transition in frame.pre_step.iter().flat_map(|pre| &pre.transitions) {
            match &transition.transition {
                Some(T::Reveal(row)) => { let unit = Unit::new(row); if !unit.hero { at.insert(place(&row.replica_entity_id), unit.at); } }
                Some(T::Forget(row)) => { at.remove(&place(&row.replica_entity_id)); }
                _ => {}
            }
        }
        for event in frame.step.iter().flat_map(|step| &step.public_events).filter(|event| event.event_kind == MOVE) {
            if let Some(at) = at.get_mut(&place(&event.subject)) { *at = [super::word(&event.sanitized_payload, 0), super::word(&event.sanitized_payload, 8)]; }
        }
    }
    at
}

type Key = (u32, u64, Vec<u8>);

fn key(event: &TeamPublicEvent) -> Key { (event.event_kind, place(&event.subject), super::name(event.event_kind, &event.sanitized_payload)) }

fn row(kind: u32, subject: u64, payload: Vec<u8>) -> TeamPublicEvent {
    TeamPublicEvent { event_kind: kind, subject: (subject != 0).then_some(ReplicaEntityId { value: subject }), sanitized_payload: payload, stable_sub_index: 0 }
}

/// How long each tick of `frames` was: the time of a match stands while it is paused and after its end.
struct Clock(BTreeMap<u64, i64>);

impl Clock {
    fn of<'a>(frames: impl Iterator<Item = &'a TeamTickFrame>) -> Self {
        Self(frames.filter_map(|frame| Some((frame.replica_tick, crate::runtime::filtered_specs::lane_delta_raw(&frame.step.as_ref()?.public_events)?))).collect())
    }

    /// The length of the ticks after `from` up to `to`; one that is not known goes as the one before it.
    fn ran(&self, from: u64, to: u64) -> impl Iterator<Item = i64> + '_ {
        (from + 1..=to).map(|at| self.0.get(&at).copied().unwrap_or_else(|| if self.0.range(..at).next_back().is_some_and(|row| *row.1 == 0) { 0 } else { super::passed(at) }))
    }
}

/// A strike as it stands after the ticks from `from` up to `to`.
fn went_on(payload: &mut Vec<u8>, clock: &Clock, from: u64, to: u64) {
    for ran in clock.ran(from, to) { crate::runtime::attack_visual_state::AttackVisualState::advance_encoded(payload, ran); }
}

/// What was told of tick `from`, as it is in tick `to`.
fn late(event: &mut TeamPublicEvent, clock: &Clock, from: u64, to: u64) {
    // A cooldown and the wait for a charge.
    let left = match (event.event_kind, event.sanitized_payload.len()) {
        (ATTACK, _) => return went_on(&mut event.sanitized_payload, clock, from, to),
        (kind, 12 | 20) if kind == FactKind::CommittedCooldown as u32 => (4, 0),
        (kind, 24) if kind == FactKind::CommittedCharge as u32 => (16, 1),
        _ => return,
    };
    let was = super::word(&event.sanitized_payload, left.0);
    if was <= left.1 { return; }
    let now = (was - clock.ran(from, to).sum::<i64>()).max(left.1);
    event.sanitized_payload[left.0..left.0 + 8].copy_from_slice(&now.to_le_bytes());
    // What it was then says how long the whole of it is.
    if event.sanitized_payload.len() == 12 && now != was { event.sanitized_payload.extend(was.to_le_bytes()); }
}

/// The same for a body: its strike and its cooldowns go on.
fn late_body(baseline: &mut Vec<u8>, clock: &Clock, from: u64, to: u64) {
    if from == to { return; }
    let Some(mut parts) = super::parts(baseline) else { return };
    for (schema, bytes) in &mut parts {
        match *schema {
            crate::runtime::attack_visual_state::SCHEMA_ID => went_on(bytes, clock, from, to),
            // A hero's cooldowns and charges.
            crate::runtime::DISCLOSED_HERO_COMPONENT_SCHEMA_ID => if let Ok(mut hero) = serde_json::from_slice::<crate::runtime::Hero>(bytes) {
                for ran in clock.ran(from, to) { hero.tick_cooldowns(omoba_sim::Fixed64::from_raw(ran)); }
                *bytes = crate::runtime::visibility::canonical_disclosed_json(&hero);
            },
            _ => {}
        }
    }
    *baseline = crate::runtime::visibility::encode_disclosed_baseline(&parts);
}

fn sequence(payload: &[u8]) -> u32 { payload.get(4..8).map_or(0, |bytes| u32::from_le_bytes(bytes.try_into().unwrap())) }

/// The units that `transitions` take away.
fn left(transitions: &[Transition]) -> BTreeSet<u64> {
    transitions.iter().filter_map(|transition| match &transition.transition { Some(T::Forget(row)) => Some(place(&row.replica_entity_id)), _ => None }).collect()
}

/// Nothing more of these units.
fn without(step: &mut Step, gone: &BTreeSet<u64>) {
    if gone.is_empty() { return; }
    step.public_events.retain(|event| !gone.contains(&place(&event.subject)));
    step.external_effects.retain(|effect| !gone.contains(&place(&effect.visible_target)));
}

/// The bodies that several ticks left behind, told in their order. A hit carries the body it left, and a
/// replica takes the rows of a tick before its hits: shown together, an earlier hit would bring back a body
/// that is no more, so each carries the last.
#[derive(Default)]
struct Bodies(BTreeMap<u64, Vec<u8>>);

impl Bodies {
    fn body(effect: &SanitizedExternalEffect) -> Option<usize> { effect.sanitized_payload.len().checked_sub(44).filter(|at| &effect.sanitized_payload[*at..*at + 4] == b"PROP").map(|at| at + 4) }

    /// What came after all told before.
    fn tell(&mut self, events: &[TeamPublicEvent], effects: &[SanitizedExternalEffect]) {
        for event in events.iter().filter(|event| event.event_kind == super::VITALS && event.sanitized_payload.len() == 16) {
            let body = self.0.entry(place(&event.subject)).or_insert_with(|| vec![0; 16]);
            for at in [0, 8] { body[at..at + 8].copy_from_slice(&super::word(&event.sanitized_payload, at).to_be_bytes()); }
        }
        for effect in effects { if let Some(at) = Self::body(effect) { self.0.insert(place(&effect.visible_target), effect.sanitized_payload[at..].to_vec()); } }
    }

    fn give(&self, effects: &mut [SanitizedExternalEffect]) {
        for effect in effects { if let Some(at) = Self::body(effect) { if let Some(body) = self.0.get(&place(&effect.visible_target)) { effect.sanitized_payload[at..at + body.len()].copy_from_slice(body); } } }
    }
}

impl Carry {
    /// Into the tick after the one that set right.
    fn deliver(mut self, frame: &mut TeamTickFrame) {
        let step = frame.step.get_or_insert_with(Step::default);
        let mut bodies = Bodies::default();
        bodies.tell(&self.events, &self.effects);
        bodies.tell(&step.public_events, &step.external_effects);
        let told: BTreeSet<Key> = step.public_events.iter().filter(|event| !happens(event.event_kind, &event.sanitized_payload)).map(key).collect();
        self.events.retain(|event| !told.contains(&key(event)));
        self.events.append(&mut step.public_events);
        step.public_events = self.events;
        self.effects.append(&mut step.external_effects);
        step.external_effects = self.effects;
        bodies.give(&mut step.external_effects);
        let pre = frame.pre_step.get_or_insert_with(PreStep::default);
        pre.transitions.extend(self.dead);
        without(step, &left(&pre.transitions));
        super::settle(frame);
    }
}

/// The transitions of several ticks as those of one.
#[derive(Default)]
struct Came { transitions: Vec<Transition>, /* in sight only since these ticks */ fresh: BTreeSet<u64>, /* and gone within them */ passed_by: BTreeSet<u64> }

impl Came {
    /// Takes one in. The unit whose rows up to now say nothing any more, if there is one.
    fn take(&mut self, transition: Transition) -> Option<u64> {
        let of = |other: &Transition, id: u64| match &other.transition { Some(T::Reveal(row)) => place(&row.replica_entity_id) == id, Some(T::Replace(row)) => place(&row.replica_entity_id) == id, _ => false };
        match &transition.transition {
            Some(T::Reveal(row)) => { let id = place(&row.replica_entity_id); self.fresh.insert(id); self.transitions.push(transition); Some(id) }
            Some(T::Replace(row)) => {
                let id = place(&row.replica_entity_id);
                self.fresh.insert(id);
                match self.transitions.iter_mut().find(|other| of(other, id)).map(|other| &mut other.transition) {
                    // Come into sight and changed: as it is by now.
                    Some(Some(T::Reveal(first))) => { first.safe_baseline = row.safe_baseline.clone(); first.disclosure_epoch = row.disclosure_epoch.clone(); }
                    Some(first) => *first = transition.transition.clone(),
                    None => self.transitions.push(transition),
                }
                Some(id)
            }
            Some(T::Forget(row)) => {
                let id = place(&row.replica_entity_id);
                self.fresh.remove(&id);
                match self.transitions.iter().position(|other| of(other, id)) {
                    // Seen and gone while we were told of neither.
                    Some(at) if matches!(self.transitions[at].transition, Some(T::Reveal(_))) => { self.transitions.remove(at); self.passed_by.insert(id); }
                    Some(at) => self.transitions[at] = transition,
                    None => self.transitions.push(transition),
                }
                Some(id)
            }
            _ => { self.transitions.push(transition); None }
        }
    }
}

/// `next` with what `missed` told and what was wrongly foretold instead: `truth` is where the units stand
/// before `next`, `ahead` where they were put; `before` is what both came from.
fn merge(missed: &[TeamTickFrame], mut next: TeamTickFrame, before: &Link, ahead: &Link, truth: &BTreeMap<u64, [i64; 2]>, carry: &mut Carry) -> TeamTickFrame {
    let tick = next.replica_tick;
    let clock = Clock::of(missed.iter().chain([&next]));
    let early = std::mem::take(carry);
    let mut came = Came::default();
    let mut bodies = Bodies::default();
    bodies.tell(&early.events, &early.effects);
    // The rows of a kind, a unit and a name that were told together last, with their tick.
    let mut last = BTreeMap::<Key, (u64, Vec<TeamPublicEvent>)>::new();
    let (mut once, mut effects, mut inputs, mut swaps) = (Vec::new(), early.effects, Vec::new(), Vec::new());
    for event in early.events { if happens(event.event_kind, &event.sanitized_payload) { once.push(event); } else { last.entry(key(&event)).or_default().1.push(event); } }
    for frame in missed {
        swaps.extend(frame.script_module_swaps.iter().cloned());
        if let Some(step) = &frame.step {
            bodies.tell(&step.public_events, &step.external_effects);
            inputs.extend(step.accepted_inputs.iter().cloned());
            effects.extend(step.external_effects.iter().cloned());
            for event in &step.public_events {
                // What runs goes on while it waits to be shown.
                let mut event = event.clone();
                late(&mut event, &clock, frame.replica_tick, tick);
                if happens(event.event_kind, &event.sanitized_payload) { once.push(event); continue; }
                let rows = last.entry(key(&event)).or_default();
                if rows.0 != frame.replica_tick { *rows = (frame.replica_tick, Vec::new()); }
                rows.1.push(event);
            }
        }
        for transition in frame.pre_step.iter().flat_map(|pre| &pre.transitions) {
            // A body says all there is of its unit up to its tick.
            let mut transition = transition.clone();
            if let Some(T::Reveal(RevealEntity { safe_baseline, .. }) | T::Replace(ReplaceEntity { safe_baseline, .. })) = &mut transition.transition { late_body(safe_baseline, &clock, frame.replica_tick, tick); }
            if let Some(id) = came.take(transition) { last.retain(|(_, subject, _), _| *subject != id); }
        }
    }
    let step = next.step.get_or_insert_with(Step::default);
    let pre = next.pre_step.get_or_insert_with(PreStep::default);
    let held_back = came.fresh.clone();
    for transition in std::mem::take(&mut pre.transitions) {
        if let Some(id) = came.take(transition) { last.retain(|(_, subject, _), _| *subject != id); came.fresh.remove(&id); }
    }
    let fresh: BTreeSet<u64> = held_back.intersection(&came.fresh).copied().collect();
    let (dead, mut rest): (Vec<_>, Vec<_>) = came.transitions.into_iter().partition(|transition| matches!(&transition.transition, Some(T::Forget(row)) if row.retire_reason == crate::runtime::RETIRE_REMOVED));
    rest.extend(early.dead);
    let gone: BTreeSet<u64> = left(&rest).union(&left(&dead)).copied().collect();
    let newly: BTreeSet<u64> = rest.iter().filter_map(|transition| match &transition.transition { Some(T::Reveal(row)) => Some(place(&row.replica_entity_id)), Some(T::Replace(row)) => Some(place(&row.replica_entity_id)), _ => None }).collect();
    let stays = |id: &u64| !gone.contains(id) && !newly.contains(id);
    let mut wrongly = BTreeMap::<u64, ForetoldWrongly>::new();
    // The units stand where they truly do.
    for (id, unit) in &ahead.units {
        let Some(at) = truth.get(id).filter(|at| **at != unit.at && !unit.hero && stays(id)) else { continue };
        let mut payload = [at[0].to_le_bytes(), at[1].to_le_bytes()].concat();
        payload.extend(unit.facing.to_le_bytes());
        last.entry((MOVE, *id, Vec::new())).or_insert_with(|| (tick, vec![row(MOVE, *id, payload)]));
    }
    // A strike that was foretold but never came: the one before it goes on, and its number is used up.
    for (id, unit) in &ahead.units {
        let Some(was) = before.units.get(id).filter(|was| was.attack.tick != unit.attack.tick && stays(id)) else { continue };
        let told = last.get(&(ATTACK, *id, Vec::new())).and_then(|rows| rows.1.last()).or_else(|| step.public_events.iter().find(|event| event.event_kind == ATTACK && place(&event.subject) == *id));
        let reached = told.map_or(sequence(&was.attack.bytes), |event| sequence(&event.sanitized_payload));
        let strikes = sequence(&unit.attack.bytes).wrapping_sub(reached);
        if (1..1 << 16).contains(&strikes) { wrongly.entry(*id).or_default().strikes = strikes; }
        let mut payload = was.attack.bytes.clone();
        went_on(&mut payload, &clock, was.attack.tick, tick);
        last.entry((ATTACK, *id, Vec::new())).or_insert_with(|| (tick, vec![row(ATTACK, *id, payload)]));
    }
    // A row that was foretold to change (a hero walking on) but was not told again: as it was last told.
    for now in ahead.rows.iter().filter(|row| !happens(row.kind, &row.payload) && (row.subject == 0 || stays(&row.subject))) {
        let name = super::name(now.kind, &now.payload);
        let same = |was: &&Row| was.kind == now.kind && was.subject == now.subject && super::name(was.kind, &was.payload) == name;
        if !before.rows.iter().any(|was| same(&was)) || before.rows.iter().filter(same).any(|was| was.payload == now.payload) { continue; }
        if now.kind == FactKind::CommittedEquipmentStats as u32 {
            // The health a hero was foretold to win or lose is taken back.
            let was = before.rows.iter().rfind(|was| same(was)).map_or(0, |was| super::word(&was.payload, 0));
            wrongly.entry(now.subject).or_default().health_raw = was - super::word(&now.payload, 0);
        }
        last.entry((now.kind, now.subject, name.clone())).or_insert_with(|| (tick, before.rows.iter().filter(same).map(|was| row(now.kind, now.subject, was.payload.clone())).collect()));
    }
    bodies.tell(&step.public_events, &step.external_effects);
    for event in &step.public_events { last.remove(&key(event)); }
    // The current frame is the complete HUD projection. Do not restore expired or hidden
    // state (including a stale price stamp) from a missed or speculative tick.
    step.public_events.extend(last.into_values().flat_map(|rows| rows.1)
        .filter(|event| event.event_kind != FactKind::Hud as u32));
    once.append(&mut step.public_events);
    step.public_events = once;
    effects.append(&mut step.external_effects);
    bodies.give(&mut effects);
    step.external_effects = effects;
    inputs.append(&mut step.accepted_inputs);
    step.accepted_inputs = inputs;
    swaps.append(&mut next.script_module_swaps);
    next.script_module_swaps = swaps;
    // Of who went out of sight nothing more is told; the dead leave a tick later.
    without(step, &left(&rest).union(&came.passed_by).copied().collect());
    let (mut later, now): (Vec<_>, Vec<_>) = std::mem::take(&mut step.public_events).into_iter().partition(|event| fresh.contains(&place(&event.subject)));
    let (effects, shown): (Vec<_>, Vec<_>) = std::mem::take(&mut step.external_effects).into_iter().partition(|effect| fresh.contains(&place(&effect.visible_target)));
    (step.public_events, step.external_effects) = (now, shown);
    for event in &mut later { late(event, &clock, tick, tick + 1); }
    pre.transitions = rest;
    next.foretold_wrongly = wrongly.into_iter().filter(|(id, wrong)| {
        *id != 0 && stays(id) && !came.passed_by.contains(id)
            && before.units.get(id).zip(ahead.units.get(id))
                .is_some_and(|(a,b)| a.epoch != 0 && a.epoch == b.epoch)
            && (wrong.strikes != 0 || wrong.health_raw != 0)
    }).map(|(id, wrong)| ForetoldWrongly { replica_entity_id: id, ..wrong }).collect();
    if !(dead.is_empty() && later.is_empty() && effects.is_empty()) { *carry = Carry { tick: tick + 1, dead, events: later, effects }; }
    super::settle(&mut next);
    next
}
