//! Authority link liveness from replica progress. Frames stop arriving when
//! the network path is down (KCP keeps the stream open and resumes in order),
//! so the runtime publishes STALLED after `LINK_STALL_AFTER` without progress,
//! READY on the first progress after a stall, and gives an explicit
//! SERVER_DISCONNECTED verdict once `LINK_LOST_AFTER` elapses; the authority
//! closes the silent session after the same tolerance.

use std::time::{Duration, Instant};

pub use omoba_core::lockstep_timing::{LINK_LOST_AFTER, LINK_STALL_AFTER};

/// A matchmade server holds the first tick until everybody has joined (60 s at most,
/// `omb/src/match_host.rs`), so silence before the match began is not an outage until this long.
pub const START_WAIT: Duration = Duration::from_secs(90);

/// An accepted input settles in a team frame near its target tick; the
/// authority refuses inputs later than its one-second late grace. Once the
/// authority has advanced this far past the target without settling it, the
/// input can never be accepted (typically sent into an outage) and the
/// renderer gets an explicit `INPUT_EXPIRED` instead of waiting forever.
pub const INPUT_SETTLE_DEADLINE_TICKS: u64 = 2 * omoba_core::lockstep_timing::LOCKSTEP_TPS_U64;

/// Plain forwarded inputs awaiting settlement, keyed by input id.
#[derive(Default)]
pub struct InputSettleDeadlines(std::collections::BTreeMap<u32, u64>);

impl InputSettleDeadlines {
    pub fn track(&mut self, input_id: u32, target_server_tick: u64) {
        self.0.insert(input_id, target_server_tick.saturating_add(INPUT_SETTLE_DEADLINE_TICKS));
    }

    /// Input ids whose deadline the authority's server tick has passed.
    pub fn expire(&mut self, latest_server_tick: u64) -> Vec<u32> {
        let expired: Vec<u32> = self.0.iter().filter(|(_, deadline)| latest_server_tick > **deadline).map(|(id, _)| *id).collect();
        for id in &expired { self.0.remove(id); }
        expired
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LinkState {
    Live,
    Stalled,
    Lost,
}

#[derive(Debug, PartialEq, Eq)]
pub enum LinkTransition {
    Stalled { silent_for: Duration },
    Recovered { stalled_for: Duration },
    Lost { silent_for: Duration },
}

pub struct LinkLiveness {
    stall_after: Duration,
    lost_after: Duration,
    progress: u64,
    last_progress_at: Instant,
    state: LinkState,
    /// The match has not begun: nothing has advanced yet.
    before_start: bool,
}

impl LinkLiveness {
    pub fn new(now: Instant, progress: u64) -> Self {
        Self { before_start: progress <= 1, ..Self::with_limits(now, progress, LINK_STALL_AFTER, LINK_LOST_AFTER) }
    }

    pub fn with_limits(now: Instant, progress: u64, stall_after: Duration, lost_after: Duration) -> Self {
        Self { stall_after, lost_after: lost_after.max(stall_after), progress, last_progress_at: now, state: LinkState::Live, before_start: false }
    }

    pub fn state(&self) -> LinkState {
        self.state
    }

    /// `progress` is any monotonic authority-driven counter (next replica tick).
    pub fn poll(&mut self, now: Instant, progress: u64) -> Option<LinkTransition> {
        if self.state == LinkState::Lost {
            return None;
        }
        if progress != self.progress {
            let stalled_for = now.saturating_duration_since(self.last_progress_at);
            self.progress = progress;
            self.last_progress_at = now;
            self.before_start = false;
            if self.state == LinkState::Stalled {
                self.state = LinkState::Live;
                return Some(LinkTransition::Recovered { stalled_for });
            }
            return None;
        }
        let silent_for = now.saturating_duration_since(self.last_progress_at);
        if self.before_start && silent_for < START_WAIT {
            return None;
        }
        if silent_for >= self.lost_after {
            self.state = LinkState::Lost;
            return Some(LinkTransition::Lost { silent_for });
        }
        if silent_for >= self.stall_after && self.state == LinkState::Live {
            self.state = LinkState::Stalled;
            return Some(LinkTransition::Stalled { silent_for });
        }
        None
    }
}

/// This far behind the server and not catching up, playing on is pointless: every order takes
/// that long to show. Rejoining replaces the replica by the server's current state at once.
const FAR_BEHIND_SECONDS: u64 = 10;
/// Catching up after an outage is quick; this long without gaining a second means too slow.
const HOPELESS_AFTER: Duration = Duration::from_secs(5);

/// Notices a client that is too slow for the match, as opposed to one that recovers from an outage.
pub struct CatchUpWatch {
    /// Server ticks per second in this match (`TeamGameStart.tick_rate_hz`).
    rate: u64,
    /// Since when, and how far behind then.
    far: Option<(Instant, u64)>,
}

impl CatchUpWatch {
    pub fn new(tick_rate_hz: u32) -> Self {
        Self { rate: u64::from(tick_rate_hz.max(1)), far: None }
    }

    /// `behind`: server ticks received but not applied. True when the client should rejoin.
    pub fn hopeless(&mut self, now: Instant, behind: u64) -> bool {
        match self.far {
            _ if behind < FAR_BEHIND_SECONDS * self.rate => self.far = None,
            Some((since, best)) if behind.saturating_add(self.rate) > best => return now.saturating_duration_since(since) >= HOPELESS_AFTER,
            _ => self.far = Some((now, behind)),
        }
        false
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stalls_recovers_and_gives_one_lost_verdict() {
        let start = Instant::now();
        let at = |ms| start + Duration::from_millis(ms);
        let mut link = LinkLiveness::with_limits(start, 10, Duration::from_millis(2000), Duration::from_millis(30_000));
        assert_eq!(link.poll(at(1999), 10), None);
        assert_eq!(link.poll(at(2000), 10), Some(LinkTransition::Stalled { silent_for: Duration::from_millis(2000) }));
        assert_eq!(link.poll(at(5000), 10), None, "stall is published once");
        assert_eq!(link.poll(at(12_000), 11), Some(LinkTransition::Recovered { stalled_for: Duration::from_millis(12_000) }));
        assert_eq!(link.state(), LinkState::Live);
        assert_eq!(link.poll(at(12_500), 40), None, "steady progress stays live");
        assert_eq!(link.poll(at(14_500), 40), Some(LinkTransition::Stalled { silent_for: Duration::from_millis(2000) }));
        assert_eq!(link.poll(at(42_500), 40), Some(LinkTransition::Lost { silent_for: Duration::from_millis(30_000) }));
        assert_eq!(link.poll(at(43_000), 41), None, "lost is terminal");
        assert_eq!(link.state(), LinkState::Lost);
    }

    #[test]
    fn waiting_for_the_match_to_begin_is_not_an_outage() {
        let start = Instant::now();
        let at = |seconds| start + Duration::from_secs(seconds);
        let mut link = LinkLiveness::new(start, 1);
        assert_eq!(link.poll(at(60), 1), None);
        assert_eq!(link.poll(at(61), 2), None);
        assert!(matches!(link.poll(at(64), 2), Some(LinkTransition::Stalled { .. })), "the usual limits apply once it began");
        assert!(matches!(LinkLiveness::new(start, 1).poll(at(90), 1), Some(LinkTransition::Lost { .. })));
        assert!(matches!(LinkLiveness::new(start, 500).poll(at(3), 500), Some(LinkTransition::Stalled { .. })));
    }

    #[test]
    fn unsettled_inputs_expire_only_after_the_settle_deadline() {
        let mut deadlines = InputSettleDeadlines::default();
        deadlines.track(7, 1000);
        deadlines.track(8, 1100);
        assert!(deadlines.expire(1000 + INPUT_SETTLE_DEADLINE_TICKS).is_empty());
        assert_eq!(deadlines.expire(1001 + INPUT_SETTLE_DEADLINE_TICKS), vec![7]);
        assert!(deadlines.expire(1001 + INPUT_SETTLE_DEADLINE_TICKS).is_empty(), "expired once");
        assert_eq!(deadlines.expire(u64::MAX), vec![8]);
    }

    #[test]
    fn a_client_that_cannot_catch_up_rejoins_and_one_that_can_does_not() {
        let start = Instant::now();
        let at = |ms| start + Duration::from_millis(ms);
        // Half speed: falls one second behind every two seconds.
        let mut slow = CatchUpWatch::new(60);
        let gave_up = (0..60_000).step_by(500).find(|&ms| slow.hopeless(at(ms), ms * 60 / 2000));
        assert_eq!(gave_up, Some(25_000), "ten seconds behind after 20 s, then five more");
        // 25 s outage, then twice the match's speed.
        let mut back = CatchUpWatch::new(60);
        assert!((0..25_000).step_by(500).all(|ms| !back.hopeless(at(ms), (25_000 - ms) * 60 / 1000)));
        // A short dip below the limit starts the count again.
        let mut near = CatchUpWatch::new(60);
        let (over, under) = (610, 599);
        assert!(!near.hopeless(at(0), over) && !near.hopeless(at(4_900), under) && !near.hopeless(at(5_000), over) && !near.hopeless(at(9_900), over));
        assert!(near.hopeless(at(10_000), over));
    }

    #[test]
    fn lost_never_precedes_stall_threshold() {
        let start = Instant::now();
        let mut link = LinkLiveness::with_limits(start, 0, Duration::from_millis(5000), Duration::from_millis(1000));
        assert_eq!(link.poll(start + Duration::from_millis(4999), 0), None);
        assert!(matches!(link.poll(start + Duration::from_millis(5000), 0), Some(LinkTransition::Lost { .. })));
    }
}
