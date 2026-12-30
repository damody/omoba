//! Child of team_link::sender. Only the authenticated writer owns an Authority.
//! No socket, timer task, credit, generation counter or additional outbound queue.
use super::{TeamLinkSender, TeamPacket};
use super::super::bootstrap::{Bootstrap, Cut, Seat};
use crate::game_proto::{TeamGameStart, TeamTickFrame};
use crate::wire_tags::TAG_TEAM_LINK_STATE as STATE;
use std::{sync::Arc, time::Instant};

mod replay;
pub use replay::{Progress, Refused, SenderWindow};

const SIZE: usize = 60;
type Frame = Arc<[u8]>;
type Result20<T> = Result<T, &'static str>;

/// Reserve outside all authority/router/session locks. Keep the original
/// sender identity for comparison to the live channel after the await.
pub struct StateSlot<'a> {
    tx: &'a tokio::sync::mpsc::Sender<Frame>,
    permit: tokio::sync::mpsc::Permit<'a, Frame>,
    end: Instant,
}

impl<'a> StateSlot<'a> {
    pub async fn reserve(tx: &'a tokio::sync::mpsc::Sender<Frame>, end: Instant) -> Result20<Self> {
        let remaining = end.saturating_duration_since(Instant::now());
        if remaining.is_zero() || remaining > crate::lockstep_timing::LINK_LOST_AFTER {
            return Err("invalid model queue deadline");
        }
        let permit = tokio::time::timeout_at(end.into(), tx.reserve()).await
            .map_err(|_| "model queue deadline")?.map_err(|_| "retired model channel")?;
        Ok(Self { tx, permit, end })
    }
}

fn prefix(seat: Seat, tick: u64, sequence: u64) -> [u8; SIZE] {
    let mut b = [0u8; SIZE];
    b[..4].copy_from_slice(b"TL20");
    b[4..20].copy_from_slice(&seat.match_id);
    b[20..24].copy_from_slice(&seat.player.to_be_bytes());
    b[24..28].copy_from_slice(&seat.team.to_be_bytes());
    b[28..36].copy_from_slice(&seat.generation.to_be_bytes());
    b[36..44].copy_from_slice(&seat.epoch.to_be_bytes());
    b[44..52].copy_from_slice(&tick.to_be_bytes());
    b[52..60].copy_from_slice(&sequence.to_be_bytes());
    b
}

/// This input must come from the authority's authorized projection, never from
/// a raw world, another seat's private state or a request parsed off the wire.
pub struct Authorized<'a> {
    pub seat: Seat,
    pub snapshot: &'a TeamGameStart,
    pub start: &'a Frame,
    pub bridge: &'a [(&'a TeamTickFrame, Frame)],
    pub last_tick: u64,
    pub last_sequence: u64,
}

/// Construct only after successful additional model negotiation. Each view
/// starts with a fresh encoder, never a clone of a prior occupant's history.
pub struct SeatModel {
    seat: Seat,
    sender: TeamLinkSender,
    next: Option<(u64, u64)>,
    retired: bool,
}

impl SeatModel {
    fn negotiated(seat: Seat) -> Self {
        let mut sender = TeamLinkSender::default();
        sender.people.push(seat.player);
        Self { seat, sender, next: None, retired: false }
    }

    /// Only pass the approved projected frame at the authority route, never
    /// the unrestricted world. The callback must recheck authorization and
    /// disclosure before every push. Failure permanently invalidates history.
    fn check_projection(
        &mut self,
        frame: &TeamTickFrame,
        approved: impl FnOnce(Seat, &TeamTickFrame) -> bool,
    ) -> Result20<()> {
        if self.retired || frame.team_id != self.seat.team
            || frame.view_epoch.as_ref().map(|e| e.value) != Some(self.seat.epoch)
            || !frame.foretold_wrongly.is_empty()
            || self.next.is_some_and(|at| at != (frame.replica_tick, frame.team_sequence))
            || !approved(self.seat, frame)
        {
            self.retired = true;
            return Err("unauthorized or discontinuous projection");
        }
        self.next = frame.replica_tick.checked_add(1).zip(frame.team_sequence.checked_add(1));
        if self.next.is_none() {
            self.retired = true;
            return Err("team projection exhausted");
        }
        Ok(())
    }

    /// The joining seat consumes raw authorized catch-up frames instead.
    /// Never return the simultaneous delta to this seat as a second delivery.
    fn seed(
        &mut self,
        frame: &TeamTickFrame,
        approved: impl FnOnce(Seat, &TeamTickFrame) -> bool,
    ) -> Result20<()> {
        self.check_projection(frame, approved)?;
        // These frames already travel as RAW. Build the model privately,
        // without the normal sender's wait, silent ticks or sent-window debit.
        let _ = self.sender.link.send(0, std::slice::from_ref(frame),
            super::Allowance { bytes: super::PACKET_BYTES, miss: super::MISS });
        Ok(())
    }

}

enum Phase { Writing, Awaiting, Adopted, Retired }

pub struct Authority {
    gate: Bootstrap,
    seat: Seat,
    deadline: Instant,
    expected: [u8; SIZE],
    phase: Phase,
}

impl Authority {
    /// Not called on the raw route. Use a dedicated, disclosure-checked model
    /// with an uninterrupted history for precisely this seat and view epoch.
    /// Reserve the bounded FIFO prefix first, then revalidate before publishing.
    fn prepare(
        source: &SeatModel,
        current: Seat,
        grant: Authorized<'_>,
        deadline: Instant,
        frame: impl FnOnce(u8, &[u8]) -> Vec<u8>,
    ) -> Result20<(Self, Frame)> {
        let sender = &source.sender;
        let timeout = deadline.saturating_duration_since(Instant::now());
        if source.retired || source.seat != current || current != grant.seat
            || !sender.pending.is_empty() || timeout.is_zero()
            || timeout > crate::lockstep_timing::LINK_LOST_AFTER
        {
            return Err("unavailable team model");
        }
        let model = sender.link.last.as_ref().ok_or("missing team model")?;
        if model.team_id != current.team || model.replica_tick != grant.last_tick
            || model.team_sequence != grant.last_sequence
            || model.view_epoch.as_ref().map(|e| e.value) != Some(current.epoch)
        {
            return Err("wrong team model cut");
        }
        let model_bytes = sender.state().ok_or("model not synchronized")?;
        let mut expected = prefix(current, model.replica_tick, model.team_sequence);
        let mut payload = Vec::with_capacity(SIZE + model_bytes.len());
        payload.extend_from_slice(&expected);
        payload.extend_from_slice(&model_bytes);
        let state: Frame = frame(STATE, &payload).into();
        let mut gate = Bootstrap::default();
        gate.arm(current, Cut {
            seat: grant.seat, snapshot: grant.snapshot, model,
            start: grant.start, bridge: grant.bridge, state: &state,
        }, deadline.saturating_duration_since(Instant::now()))?;
        expected[..4].copy_from_slice(b"TA20");
        Ok((Self { gate, seat: current, deadline, expected, phase: Phase::Writing }, state))
    }

    pub fn deadline(&self) -> Option<Instant> {
        matches!(self.phase, Phase::Writing | Phase::Awaiting).then_some(self.deadline)
    }

    pub fn may_publish(&self, live: Option<Seat>) -> bool {
        live == Some(self.seat) && matches!(self.phase, Phase::Adopted)
    }

    fn valid(&self, live: Option<Seat>) -> bool {
        live == Some(self.seat) && !matches!(self.phase, Phase::Retired)
            && self.deadline().is_none_or(|end| Instant::now() < end)
    }

    fn reject<T>(&mut self) -> Result20<T> {
        self.phase = Phase::Retired;
        Err("invalid or expired team model handoff")
    }

    /// Hold ordinary publication upstream while awaiting adoption. Never park
    /// the read loop waiting for a packet that only the read loop can receive.
    pub fn permits(&self, live: Option<Seat>, frame: &Frame) -> bool {
        if !self.valid(live) { return false; }
        match self.phase {
            Phase::Writing => self.gate.permits(frame),
            Phase::Adopted => frame.first().is_some_and(|tag| tag & 0x7f != STATE),
            _ => false,
        }
    }

    /// A successful true is the only handoff to W7's end_bootstrap().
    pub fn written(&mut self, live: Option<Seat>, frame: &Frame) -> Result20<bool> {
        if !self.permits(live, frame) { return self.reject(); }
        if matches!(self.phase, Phase::Adopted) { return Ok(false); }
        match self.gate.written(frame) {
            Ok(true) => { self.phase = Phase::Awaiting; Ok(true) }
            Ok(false) => Ok(false),
            Err(_) => self.reject(),
        }
    }

    /// Dispatch only the negotiated upstream 0x3A after ordinary deframing.
    /// KCP acknowledgements never enter this handler.
    pub fn accept(&mut self, live: Option<Seat>, tag: u8, payload: &[u8]) -> Result20<()> {
        if !self.valid(live) || !matches!(self.phase, Phase::Awaiting)
            || tag != STATE || payload != self.expected.as_slice()
        {
            return self.reject();
        }
        self.phase = Phase::Adopted;
        Ok(())
    }
}

/// Replace the previous per-writer Bootstrap with one Route, not two gates.
/// Installs only with a trusted, complete grant, before the first FIFO write.
#[derive(Default)]
pub struct Route {
    raw: Bootstrap,
    linked: Option<Authority>,
    exact_offer: Option<super::super::capability::Agreed>,
    exact: Option<super::super::capability::Active>,
    source: Option<SeatModel>,
    replay: replay::Replay,
    started: bool,
    retired: bool,
}

impl Route {
    pub fn negotiate_exact(&mut self, agreed: super::super::capability::Agreed) -> Result20<()> {
        if self.started || self.retired || self.linked.is_some() || self.exact_offer.is_some() {
            self.retired=true;
            return Err("late or duplicate exact offer");
        }
        self.exact_offer=Some(agreed);
        Ok(())
    }

    /// No second producer. A dedicated exact carrier must reserve a W7 slot
    /// before calling this and retire the route if the commit fails.
    pub fn may_publish_exact(&self, live: Option<Seat>) -> bool {
        self.exact.is_some() && self.may_publish_link(live)
    }

    pub fn exact_wire(&mut self, live: Option<Seat>, frame: TeamTickFrame,
        approved: impl FnOnce(Seat,&TeamTickFrame)->bool) -> Result20<Frame> {
        let out = self.encode_exact(live, frame, approved)
            .ok().and_then(|bytes| self.exact.as_ref()?.wrap(live?, &bytes));
        if out.is_none() { self.retired = true; }
        out.ok_or("rebuild exact stream")
    }

    fn encode_exact(&mut self, live: Option<Seat>, frame: TeamTickFrame,
        approved: impl FnOnce(Seat,&TeamTickFrame)->bool) -> Result20<Vec<u8>> {
        if !self.may_publish_link(live) { return Err("exact not adopted"); }
        let seat=live.ok_or("no seat")?;
        self.retired=true;
        if !frame.foretold_wrongly.is_empty() || !approved(seat,&frame) { return Err("unapproved exact frame"); }
        let bytes=self.exact.as_mut().and_then(|x| x.encode(seat,frame)).ok_or("wrong exact stream")?;
        self.retired=false;
        Ok(bytes)
    }


    /// upstream has reserved all FIFO slots plus the final state slot, under
    /// a single publisher. This method submits only the last framed Arc to
    /// W7. It must not call a socket, KCP send, or a new fragmentation loop.
    pub fn install(
        &mut self,
        grant: Authorized<'_>,
        complete: impl FnOnce(&Authorized<'_>) -> bool,
        approved: impl FnMut(Seat, &TeamTickFrame) -> bool,
        live: impl Fn() -> Option<Seat>,
        frame: impl FnOnce(u8, &[u8]) -> Vec<u8>,
        state_slot: StateSlot<'_>,
        session_tx: &tokio::sync::mpsc::Sender<Frame>,
    ) -> Result20<()> {
        if session_tx.is_closed() || !state_slot.tx.same_channel(session_tx) {
            self.retired = true;
            return Err("wrong channel");
        }
        let state = self.prepare_inline(grant, complete, approved, live, frame, state_slot.end)?;
        state_slot.permit.send(state);
        Ok(())
    }

    /// Sole writer reserves its next frame before consuming a projected tick.
    /// Return the state to that writer, never to the tail behind later ticks.
    pub fn prepare_inline(
        &mut self, grant: Authorized<'_>,
        complete: impl FnOnce(&Authorized<'_>) -> bool,
        approved: impl FnMut(Seat, &TeamTickFrame) -> bool,
        live: impl Fn() -> Option<Seat>,
        frame: impl FnOnce(u8, &[u8]) -> Vec<u8>,
        end: Instant,
    ) -> Result20<Frame> {
        if self.retired || self.started || self.linked.is_some() {
            self.retired = true;
            return Err("duplicate team model install");
        }
        self.retired = true;
        let current = live().ok_or("no live team seat")?;
        if current.match_id == [0; 16] || current.player == 0 || current.generation == 0
            || current != grant.seat
            || !grant.snapshot.snapshot_id.as_ref().is_some_and(|id| id.match_instance_id == current.match_id)
        {
            return Err("wrong snapshot or unbound model seat");
        }
        if !complete(&grant) { return Err("incomplete visible model baseline"); }
        let source = SeatModel::rebuild(current, &grant, approved)?;
        let seed = self.exact_offer.take().map(|offer| {
            let frames: Vec<_> = grant.bridge.iter().map(|(frame,_)| *frame).collect();
            let mut ack=prefix(current,grant.last_tick,grant.last_sequence);
            ack[..4].copy_from_slice(b"TA20");
            offer.activate(current,&ack,grant.snapshot,&frames).ok_or("invalid exact prefix")
        }).transpose()?;
        let (authority, state) = Authority::prepare(&source, current, grant, end, frame)?;
        if !authority.valid(live()) {
            return Err("team seat changed before publication");
        }
        self.linked = Some(authority);
        self.exact=seed;
        self.source = Some(source);
        self.retired = false;
        Ok(state)
    }

    pub fn deadline(&self) -> Option<Instant> {
        self.linked.as_ref().and_then(Authority::deadline)
    }

    /// The projection cursor includes pending and silent rows. Rewinding it
    /// would encode the same tick a second time against a different baseline.
    pub fn accepts_replay(&self, live: Option<Seat>, from: u64) -> bool {
        self.exact.is_none() && self.may_publish_link(live)
            && self.source.as_ref().and_then(|s| s.next).is_some_and(|(_, seq)| seq == from)
    }

    pub fn may_publish_link(&self, live: Option<Seat>) -> bool {
        !self.retired && self.linked.as_ref().is_some_and(|a| a.may_publish(live))
    }

    pub fn permits(&self, live: Option<Seat>, frame: &Frame) -> bool {
        if self.retired { return false; }
        let Some(&tag) = frame.first() else { return false; };
        if tag & 0x7f == crate::wire_tags::TAG_TEAM_EXACT {
            return self.may_publish_exact(live)
                && tag == crate::wire_tags::TAG_TEAM_EXACT && frame.len() >= 5
                && frame[1..5] == ((frame.len()-5) as u32).to_be_bytes()
                && live.is_some_and(|seat| self.exact.as_ref()
                    .is_some_and(|exact| exact.accepts(seat, &frame[5..])));
        }
        if self.exact.is_some() && (tag & 0x7f == 0x39
            || (self.may_publish_link(live) && matches!(tag & 0x7f, 0x20..=0x23))) {
            return false;
        }
        match &self.linked {
            Some(a) => a.permits(live, frame),
            None => self.raw.permits(frame),
        }
    }

    pub fn written(&mut self, live: Option<Seat>, frame: &Frame) -> Result20<bool> {
        if self.retired { return Err("retired team route"); }
        if frame.first().is_some_and(|t| t & 0x7f == crate::wire_tags::TAG_TEAM_EXACT)
            && !self.permits(live, frame) {
            self.retired = true;
            return Err("invalid team route write");
        }
        let result = match &mut self.linked {
            Some(a) => a.written(live, frame),
            None => self.raw.written(frame),
        };
        if result.is_err() { self.retired = true; }
        if result == Ok(true) { self.started = true; }
        result
    }

    /// Called after normal framing. Ok(false) dispatches other tags as usual.
    /// Ok(true) consumes only the adoption reply. Err closes this session.
    pub fn incoming(&mut self, live: Option<Seat>, tag: u8, payload: &[u8]) -> Result20<bool> {
        if self.retired { return Err("retired team route"); }
        if tag != STATE { return Ok(false); }
        self.retired = true;
        let authority = self.linked.as_mut().ok_or("model mode not negotiated")?;
        authority.accept(live, tag, payload)?;
        self.retired = false;
        Ok(true)
    }
}
