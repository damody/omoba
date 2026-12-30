//! Per authorized connection, never part of the shared team model.
use std::collections::VecDeque;
use std::sync::{Arc, Weak};
use std::time::{Duration, Instant};
use crate::game_proto::{TeamGameStart, TeamTickFrame};
use crate::wire_tags::{TAG_TEAM_GAME_START_V2 as START, TAG_TEAM_LINK as LINK,
    TAG_TEAM_LINK_STATE as STATE, TAG_TEAM_TICK_FRAME_V2 as RAW};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Seat {
    pub match_id: [u8; 16],
    pub player: u32,
    pub team: u32,
    pub generation: u64,
    pub epoch: u64,
}

/// Construct only from the authoritative sender, never from a client tag.
/// Use the start's first expected tick, not the server's wall tick.
pub struct Cut<'a> {
    pub seat: Seat,
    pub snapshot: &'a TeamGameStart,
    pub model: &'a TeamTickFrame,
    pub start: &'a Arc<[u8]>,
    pub bridge: &'a [(&'a TeamTickFrame, Arc<[u8]>)],
    pub state: &'a Arc<[u8]>,
}

#[derive(Default)]
enum Phase {
    #[default]
    Raw,
    Joining { deadline: Instant, pending: VecDeque<Weak<[u8]>> },
    Paid { linked: bool },
}

#[derive(Default)]
pub struct Bootstrap(Phase);

fn tag(frame: &[u8]) -> Option<u8> {
    let length = u32::from_be_bytes(frame.get(1..5)?.try_into().ok()?);
    (length as usize == frame.len() - 5).then_some(frame[0] & 0x7f)
}

impl Bootstrap {
    /// Arm once, before enqueueing this exact FIFO prefix. Failure retires the
    /// session. Each entry must be the very Arc passed to the session writer.
    pub fn arm(&mut self, current: Seat, cut: Cut<'_>, timeout: Duration) -> Result<(), &'static str> {
        if !matches!(self.0, Phase::Raw) || current != cut.seat || timeout.is_zero()
            || cut.bridge.len() > super::MOST_TICKS || tag(cut.start) != Some(START)
            || tag(cut.state) != Some(STATE) || cut.state.len() == 5
        {
            return Err("invalid team link bootstrap");
        }
        let start = cut.snapshot;
        if start.player_id != current.player || start.team_id != current.team
            || start.view_epoch.as_ref().map(|e| e.value) != Some(current.epoch)
        {
            return Err("team link snapshot scope mismatch");
        }
        let mut tick = start.replica_start_tick;
        let mut sequence = start.next_team_sequence;
        let mut pending = VecDeque::with_capacity(cut.bridge.len() + 2);
        pending.push_back(Arc::downgrade(cut.start));
        for (next, frame) in cut.bridge {
            if next.replica_tick != tick || next.team_sequence != sequence || tag(frame) != Some(RAW)
                || next.team_id != current.team
                || next.view_epoch.as_ref().map(|e| e.value) != Some(current.epoch)
            {
                return Err("non-contiguous team link catch-up");
            }
            tick = tick.checked_add(1).ok_or("team link tick overflow")?;
            sequence = sequence.checked_add(1).ok_or("team link sequence overflow")?;
            pending.push_back(Arc::downgrade(frame));
        }
        if cut.model.team_id != current.team
            || cut.model.view_epoch.as_ref().map(|e| e.value) != Some(current.epoch)
            || cut.model.replica_tick.checked_add(1) != Some(tick)
            || cut.model.team_sequence.checked_add(1) != Some(sequence)
            || cut.bridge.last().is_some_and(|(last, _)| last.authority_revision != cut.model.authority_revision)
        {
            return Err("team link model cut mismatch");
        }
        pending.push_back(Arc::downgrade(cut.state));
        let deadline = Instant::now().checked_add(timeout).ok_or("invalid bootstrap deadline")?;
        self.0 = Phase::Joining { deadline, pending };
        Ok(())
    }

    pub fn deadline(&self) -> Option<Instant> {
        match self.0 { Phase::Joining { deadline, .. } => Some(deadline), _ => None }
    }

    pub fn permits(&self, frame: &Arc<[u8]>) -> bool {
        match &self.0 {
            Phase::Joining { deadline, pending } => Instant::now() < *deadline
                && pending.front().is_some_and(|next| std::ptr::eq(next.as_ptr(), Arc::as_ptr(frame))),
            Phase::Paid { linked: true } => true,
            _ => !matches!(frame.first().map(|b| b & 0x7f), Some(LINK | STATE)),
        }
    }

    /// Called by the sole writer after write_all, never on partial progress.
    /// true requests W7's existing drain barrier, not a second budget charge.
    pub fn written(&mut self, frame: &Arc<[u8]>) -> Result<bool, &'static str> {
        if !self.permits(frame) { return Err("unexpected or expired bootstrap frame"); }
        let linked = match &mut self.0 {
            Phase::Raw if frame.first().map(|b| b & 0x7f) == Some(START) => false,
            Phase::Joining { pending, .. } => {
                pending.pop_front();
                if !pending.is_empty() { return Ok(false); }
                true
            }
            _ => return Ok(false),
        };
        self.0 = Phase::Paid { linked };
        Ok(true)
    }
}
