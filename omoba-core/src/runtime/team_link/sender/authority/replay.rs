//! Model producer only. The session owner validates adoption and owns the normal window.
use super::{Authorized, Route, Seat, SeatModel, TeamPacket, TeamTickFrame, Result20};
use super::super::super::MOST_TICKS;
use std::collections::VecDeque;

/// Owned once per match/player, outside the connection. Only sender pacing;
/// W7 remains the sole owner of actual datagram credits.
pub struct SenderWindow {
    identity: ([u8; 16], u32),
    sent: VecDeque<u64>,
    // Outstanding journal coverage, independent of the KCP budget.
    required: Option<(Seat, u64, u64)>,
}

impl SenderWindow {
    /// Check before reserving a new prefix. A view change needs a fresh
    /// authorized raw baseline, not replay of the previous view's history.
    pub fn covers(&self, seat: Seat, tick: u64, seq: u64) -> bool {
        self.identity == (seat.match_id, seat.player)
            && self.required.is_none_or(|(old, end_tick, end_seq)| {
                seat.generation != old.generation && seat.epoch == old.epoch
                    && seat.team == old.team && tick >= end_tick && seq >= end_seq
                    && tick - end_tick == seq - end_seq
            })
    }

    pub fn new(seat: Seat) -> Self {
        Self { identity: (seat.match_id, seat.player), sent: VecDeque::new(), required: None }
    }
}

#[derive(Default)]
pub(super) struct Replay {
    fifo: VecDeque<TeamTickFrame>,
    ready: Option<TeamPacket>,
    // Preserve the last accepted dictionary and withdrawal priority while W7 is full.
    working: Option<super::TeamLinkSender>,
    base_window: VecDeque<u64>,
}

#[must_use]
pub enum Refused {
    /// Leave the authority cursor here. Pump before offering this frame again.
    Full(TeamTickFrame),
    /// Keep the journal pinned for a fresh authorized snapshot.
    Rebuild(TeamTickFrame),
}

#[must_use]
pub enum Progress {
    Awaiting, Empty, Advanced, Blocked, Published,
    /// Terminal. Rebuild from the pinned journal, covering all accepted input.
    Rebuild { after_tick: u64, through_tick: u64, through_sequence: u64 },
}

impl SeatModel {
    /// The caller must attest that the bridge starts from a complete visible
    /// model baseline. A game snapshot alone is not a Link dictionary.
    pub(super) fn rebuild(
        seat: Seat, grant: &Authorized<'_>, mut approved: impl FnMut(Seat, &TeamTickFrame) -> bool,
    ) -> Result20<Self> {
        let start = grant.snapshot;
        if grant.seat != seat || start.player_id != seat.player || start.team_id != seat.team
            || start.view_epoch.as_ref().map(|e| e.value) != Some(seat.epoch)
            || grant.bridge.is_empty() || grant.bridge.len() > MOST_TICKS
        {
            return Err("missing scoped model baseline");
        }
        let mut source = Self::negotiated(seat);
        source.next = Some((start.replica_start_tick, start.next_team_sequence));
        for (frame, _) in grant.bridge {
            if !frame.padding.is_empty() { return Err("unfiltered bridge padding"); }
            source.seed(frame, &mut approved)?;
        }
        Ok(source)
    }
}

impl Route {
    /// The caller retains its authoritative journal until a covering snapshot
    /// or normal delivery. Never submit a player input to simulation twice.
    pub fn offer(
        &mut self, live: Option<Seat>, frame: TeamTickFrame,
        approved: impl FnOnce(Seat, &TeamTickFrame) -> bool,
    ) -> Result<(), Refused> {
        if self.retired || !self.linked.as_ref().is_some_and(|a| a.valid(live)) {
            self.retired = true;
            return Err(Refused::Rebuild(frame));
        }
        if self.exact.is_some() { return Err(Refused::Rebuild(frame)); }
        let Some(source) = self.source.as_mut() else {
            self.retired = true;
            return Err(Refused::Rebuild(frame));
        };
        let buffered = self.replay.working.as_ref().unwrap_or(&source.sender);
        if self.replay.fifo.len() + buffered.pending.len() >= MOST_TICKS {
            return Err(Refused::Full(frame));
        }
        if source.check_projection(&frame, approved).is_err() {
            self.retired = true;
            return Err(Refused::Rebuild(frame));
        }
        self.replay.fifo.push_back(frame);
        Ok(())
    }

    /// One bounded step. The callback must synchronously accept ownership
    /// into W7's ordered queue or return the unchanged packet on backpressure.
    pub fn pump(
        &mut self, live: Option<Seat>,
        window: &mut SenderWindow,
        approved: impl FnOnce(Seat, &TeamTickFrame) -> bool,
        enqueue: impl FnOnce(TeamPacket) -> Result<(), TeamPacket>,
    ) -> Result20<Progress> {
        if self.retired || !self.linked.as_ref().is_some_and(|a| a.valid(live)) {
            self.retired = true;
            return Err("expired model replay");
        }
        if self.exact.is_some() { return Err("exact mode excludes legacy pump"); }
        if !self.may_publish_link(live) { return Ok(Progress::Awaiting); }
        let source = self.source.as_mut().ok_or("missing replay model")?;
        if window.identity != (source.seat.match_id, source.seat.player) {
            self.retired = true;
            return Err("wrong sender window");
        }
        if window.required.is_some() {
            // This check runs only after adoption, against the installed cut,
            // never the cursor that can already include accepted FIFO entries.
            if !source.sender.link.last.as_ref().is_some_and(|last| {
                window.covers(source.seat, last.replica_tick, last.team_sequence)
            }) {
                self.retired = true;
                return Err("model snapshot does not cover pinned journal");
            }
            window.required = None;
        }
        if self.replay.ready.is_none() {
            let Some(head) = self.replay.fifo.front() else {
                let buffered = self.replay.working.as_ref().unwrap_or(&source.sender);
                if buffered.pending.len() >= MOST_TICKS {
                    self.retired = true;
                    return Err("sender saturated, rebuild from pinned journal");
                }
                return Ok(Progress::Empty);
            };
            if !approved(source.seat, head) {
                self.retired = true;
                return Err("replay disclosure changed");
            }
            let frame = self.replay.fifo.pop_front().expect("checked head");
            // One fork per batch. Waiting, predicted ticks and retries keep the fork.
            if self.replay.working.is_none() {
                let mut work = source.sender.clone();
                work.sent.clone_from(&window.sent);
                self.replay.base_window.clone_from(&window.sent);
                self.replay.working = Some(work);
            }
            if self.replay.base_window != window.sent {
                self.retired = true;
                return Err("sender window superseded");
            }
            let work = self.replay.working.as_mut().expect("staged sender");
            self.replay.ready = work.push(frame, false);
        }
        let Some(packet) = self.replay.ready.take() else { return Ok(Progress::Advanced); };
        // Never overwrite a window changed by another session while blocked.
        // An unwinding publisher cannot resume this route.
        self.retired = true;
        let mut staged = self.replay.working.take().ok_or("missing staged sender")?;
        if self.replay.base_window != window.sent || staged.link.tick() != packet.last_tick {
            return Err("stale staged packet");
        }
        // Quiet ticks never trigger a send. Only a real candidate can reach
        // this point. The committed dictionary is the receiver's base.
        let after_tick = source.sender.link.tick();
        let span = packet.last_tick.checked_sub(after_tick).ok_or("reversed model delta")?;
        if span == 0 { return Err("empty model delta"); }
        if span > super::super::super::CATCH_UP as u64 || packet.bytes.len() > 64 * 1024 {
            let (tick, seq) = source.next.ok_or("missing accepted cursor")?;
            let through_tick = tick.checked_sub(1).ok_or("invalid accepted tick")?;
            let through_sequence = seq.checked_sub(1).ok_or("invalid accepted sequence")?;
            window.required = Some((source.seat, through_tick, through_sequence));
            return Ok(Progress::Rebuild { after_tick, through_tick, through_sequence });
        }
        match enqueue(packet) {
            Ok(()) => {
                window.sent = std::mem::take(&mut staged.sent);
                source.sender = staged;
                self.retired = false;
                Ok(Progress::Published)
            }
            Err(packet) => {
                self.replay.working = Some(staged);
                self.replay.ready = Some(packet);
                self.retired = false;
                Ok(Progress::Blocked)
            }
        }
    }
}
