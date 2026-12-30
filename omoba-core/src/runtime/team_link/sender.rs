//! When the server tells a team what: one packet for several ticks, never more datagrams in any second
//! than the budget has, and none at all while the match goes as both ends foretell.
pub mod authority;
use super::{Allowance, Link};
// Original content sizing estimate only. Actual datagrams are gated by W7.
const DATAGRAM_BYTES: usize = 1300;
use crate::game_proto::TeamTickFrame;
use std::collections::VecDeque;

/// Datagrams from the server that one player receives in any 30 ticks, the acknowledgements that go out
/// alone excepted (`kcp::outbound`).
pub const DATAGRAMS: usize = 20;
/// Bytes of a packet in one datagram, leaving some for what else the player is told.
pub const PACKET_BYTES: usize = 1240;
/// What only concerns creeps waits this long for more to come.
pub const HOLD: usize = 2;
/// How far from its place a creep may be shown, wherever it is: any place can be on a screen.
pub const MISS: i64 = 5 * 1024;

#[derive(Clone, Default)]
pub struct TeamLinkSender {
    link: Link,
    pending: Vec<TeamTickFrame>,
    /// Ticks at the end of the model that passed untold.
    silent: u64,
    sent: VecDeque<u64>,
    /// The last tick that took an order of one of them; what comes of it shows in the tick after.
    ordered: u64,
    /// Keep priority across a full budget or split until this tick actually leaves the queue.
    hud_due: Option<u64>,
    /// Players who sit at a client of this team, not bots.
    pub people: Vec<u32>,
    /// Goes up when the model starts anew; whoever follows it needs [`Self::state`] again.
    pub started: u32,
}

/// One packet for every player of the team.
pub struct TeamPacket { pub bytes: Vec<u8>, pub last_tick: u64 }

impl TeamLinkSender {
    /// The next tick. A packet when it is time for one. `joining`: someone waits for the model, which can be
    /// had only right after a packet ([`Self::state`]), so there is one even when all is quiet.
    pub fn push(&mut self, frame: TeamTickFrame, joining: bool) -> Option<TeamPacket> {
        let tick = frame.replica_tick;
        // A gap or a step back: nothing in the model holds any longer.
        if self.link.tick() != 0 && self.pending.last().map_or(self.link.tick(), |last| last.replica_tick) + 1 != tick { *self = Self { sent: std::mem::take(&mut self.sent), people: std::mem::take(&mut self.people), started: self.started + 1, ..Self::default() }; }
        if super::hud::revoked(&self.link, self.pending.last(), &frame) {
            self.hud_due = Some(tick);
        }
        self.pending.push(TeamTickFrame { padding: Vec::new(), ..frame });
        while self.sent.front().is_some_and(|at| at + 30 <= tick) { self.sent.pop_front(); }
        // News of a hero goes at once while the budget lasts, and then ever less often.
        let news = self.pending.iter().any(|frame| self.link.news(frame));
        // A state hash is of use only to who has its tick before playing it.
        let checked = self.pending.last().and_then(|frame| frame.post_step.as_ref()).is_some_and(|post| post.hash_checkpoint.is_some());
        let ordered = self.ordered != 0 && self.ordered < tick;
        if self.pending.last().and_then(|frame| frame.step.as_ref()).is_some_and(|step| step.accepted_inputs.iter().any(|input| self.people.contains(&input.player_id))) { self.ordered = tick; }
        let urgent = checked || ordered || self.hud_due.is_some();
        let wait = match self.sent.len() { _ if urgent => 1, _ if !news => HOLD, ..=3 => 1, 4..=5 => 1, _ => 2 };
        // An order waits only for the budget. For the rest what is left of it has to last until there is
        // more, so that no burst is followed by a long time without a word.
        let last = match (self.sent.front(), self.sent.back()) {
            (Some(first), Some(last)) if !urgent && self.sent.len() >= 4 => ((first + 30 - last) as usize).div_ceil(DATAGRAMS.saturating_sub(self.sent.len()) + 1),
            _ => 0,
        };
        if self.pending.len() < wait.max(last) || self.sent.len() >= DATAGRAMS { return None; }
        if !joining && self.quiet() {
            self.hud_due = None;
            return None;
        }
        if ordered && self.ordered < tick { self.ordered = 0; }
        let many = self.link.fit(&self.pending);
        // The rest waits for the next tick.
        let rest = self.pending.split_off(many);
        let pending = std::mem::replace(&mut self.pending, rest);
        if !self.pending.is_empty() { log::debug!("team packet split at tick {}", self.pending[0].replica_tick); }
        let (bytes, _) = self.link.send(std::mem::take(&mut self.silent), &pending, Allowance { bytes: PACKET_BYTES, miss: MISS });
        for _ in 0..bytes.len().div_ceil(DATAGRAM_BYTES).max(1) { self.sent.push_back(tick); }
        if self.hud_due.is_some_and(|due| due <= self.link.tick()) { self.hud_due = None; }
        Some(TeamPacket { bytes, last_tick: self.link.tick() })
    }

    /// Whether all that waits is as foretold; it is then told by silence.
    fn quiet(&mut self) -> bool {
        // The first packet makes the model.
        if self.link.tick() == 0 || self.pending.iter().any(eventful) { return false; }
        let many = self.link.fit(&self.pending);
        let plain = |frame: &TeamTickFrame| { let mut frame = frame.clone(); if let Some(post) = &mut frame.post_step { post.hash_checkpoint = None; } frame };
        let pending: Vec<_> = self.pending[..many].iter().map(plain).collect();
        let (mut told, mut foretold) = (self.link.clone(), self.link.clone());
        let (_, told) = told.send(self.silent, &pending, Allowance { bytes: PACKET_BYTES, miss: MISS });
        if told != foretold.foretell(many) { return false; }
        self.link.pass(&pending);
        self.silent += many as u64;
        self.pending.drain(..many);
        self.pending.is_empty()
    }

    /// The model for a player who joins after the last packet; `None` before the first one.
    pub fn state(&self) -> Option<Vec<u8>> {
        // What passed in silence since is in the model, so the joiner must not be told of it again.
        (self.link.tick() != 0 && self.silent == 0).then(|| self.link.save())
    }
}

/// Something in it can surely not be foretold.
fn eventful(frame: &TeamTickFrame) -> bool {
    frame.pre_step.as_ref().is_some_and(|pre| !pre.transitions.is_empty())
        || frame.step.as_ref().is_some_and(|step| !step.accepted_inputs.is_empty() || !step.external_effects.is_empty()
            || step.public_events.iter().any(|event| super::happens(event.event_kind, &event.sanitized_payload) || event.event_kind == super::VITALS))
}
