//! What a player has to see at once (user, 2026-12-30): 「平時照合包節奏，但放招、前搖開始、前搖取消這些要即時
//! 發包；如果沒有前搖取消時間到就放招也不需要再發包」.
//!
//! The server sends its bundle early when a frame holds such news (wire120/hook.rs `hurry20`), and the
//! client shows them before it gets to that tick (client runtime `early.rs`). Both read the same frame.
//!
//! A windup that ran its time costs no datagram, but the bundle that is due then waits for no later
//! tick than the release, and the client shows the release too as soon as it is there (user,
//! 2026-12-30: 「那對手應該是 0.13秒就能看到招式」).
use std::collections::{BTreeMap, BTreeSet};

use crate::game_proto::{TeamPublicEvent, TeamTickFrame};
use crate::lockstep_timing::LOCKSTEP_TPS_U64;
use crate::runtime::{buff_visual_state::BuffVisualSnapshot, FactKind};

/// A windup may seem to end this much early without having been cancelled: its time is rounded.
const ROUNDING_TICKS: u64 = 1;

/// The windups a team sees: unit, and the tick it should end.
#[derive(Default)]
pub struct CastNews(BTreeMap<u64, u64>);

impl CastNews {
    /// The tick a unit's windup should end.
    pub fn ends(&self, unit: u64) -> Option<u64> { self.0.get(&unit).copied() }

    /// Looks at the next frame.
    pub fn see<'a>(&mut self, frame: &'a TeamTickFrame) -> News<'a> {
        let tick = frame.server_tick;
        let mut news = News::default();
        let Some(step) = &frame.step else { return news };
        let of = |kind: FactKind| step.public_events.iter().filter(move |event| event.event_kind == kind as u32)
            .filter_map(|event| Some((event.subject.as_ref()?.value, event)));
        let winding: BTreeSet<u64> = self.0.keys().copied().collect();
        for (unit, event) in of(FactKind::OwnerBuffVisual) {
            let Some(state) = BuffVisualSnapshot::decode(&event.sanitized_payload) else { continue };
            let ends = preparation(&state).map(|raw| tick + (raw.max(0) as u64 * LOCKSTEP_TPS_U64).div_ceil(1024));
            let before = self.0.get(&unit).copied();
            let (urgent, told) = match (before, ends) {
                (None, Some(_)) => (true, true),
                (Some(due), None) => (tick + ROUNDING_TICKS < due, true),
                (Some(due), Some(ends)) => (ends > due + ROUNDING_TICKS, ends > due + ROUNDING_TICKS),
                (None, None) => (false, false),
            };
            match ends { Some(ends) => self.0.insert(unit, ends), None => self.0.remove(&unit) };
            news.urgent |= urgent;
            if told { news.shown.push(event); }
        }
        // Who casts in this frame: at the end of a windup, or without one.
        let casting: BTreeSet<u64> = of(FactKind::Ability).map(|(unit, _)| unit).collect();
        news.urgent |= casting.iter().any(|unit| !winding.contains(unit) && !self.0.contains_key(unit));
        news.release = casting.iter().any(|unit| winding.contains(unit));
        for kind in [FactKind::Ability, FactKind::Cue] {
            news.shown.extend(of(kind).filter(|(unit, _)| casting.contains(unit)).map(|(_, event)| event));
        }
        // Out of sight before it ended.
        self.0.retain(|_, due| *due + LOCKSTEP_TPS_U64 > tick);
        news
    }
}

/// What of a frame a player should see before its turn.
#[derive(Default)]
pub struct News<'a> {
    /// The status lists of units whose windup began or ended, and the casts with their effects.
    pub shown: Vec<&'a TeamPublicEvent>,
    /// A windup began or was cancelled, or a cast had none: it leaves at once.
    pub urgent: bool,
    /// A windup ran its time: it leaves with the bundle that is about due.
    pub release: bool,
}

fn preparation(state: &BuffVisualSnapshot) -> Option<i64> {
    static ID: std::sync::OnceLock<Option<u16>> = std::sync::OnceLock::new();
    let id = (*ID.get_or_init(|| omoba_template_ids::buff_by_name("cast_preparation").map(|id| id.raw())))?;
    state.buffs.0.iter().find(|row| row.0 == id).map(|row| row.1)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::game_proto::{ReplicaEntityId, Step};
    use crate::runtime::buff_visual_state::BuffVisualState;

    #[test]
    fn only_a_start_a_cancel_and_a_cast_without_windup_are_news() {
        let id = omoba_template_ids::buff_by_name("cast_preparation").unwrap().raw();
        let status = |left: Option<i64>| TeamPublicEvent { event_kind: FactKind::OwnerBuffVisual as u32, subject: Some(ReplicaEntityId { value: 7 }),
            sanitized_payload: BuffVisualState(left.map(|raw| (id, raw)).into_iter().collect()).encode().unwrap(), stable_sub_index: 0 };
        let cast = || TeamPublicEvent { event_kind: FactKind::Ability as u32, subject: Some(ReplicaEntityId { value: 7 }), ..Default::default() };
        let mut news = CastNews::default();
        let mut see = |tick, events: Vec<TeamPublicEvent>| {
            let frame = TeamTickFrame { server_tick: tick, step: Some(Step { public_events: events, ..Default::default() }), ..Default::default() };
            let news = news.see(&frame);
            (news.urgent, news.release, news.shown.len())
        };
        let spark = || TeamPublicEvent { event_kind: FactKind::Cue as u32, subject: Some(ReplicaEntityId { value: 7 }), ..Default::default() };
        // 0.2 s: ends at tick 16.
        assert_eq!(see(10, vec![status(Some(205))]), (true, false, 1), "starts");
        assert_eq!(see(11, vec![status(Some(171))]), (false, false, 0), "runs");
        assert_eq!(see(16, vec![status(None), cast(), spark()]), (false, true, 3), "time is up: shown early, but no datagram of its own");
        assert_eq!(see(20, vec![status(Some(205))]), (true, false, 1));
        assert_eq!(see(23, vec![status(None)]), (true, false, 1), "cancelled");
        assert_eq!(see(30, vec![cast(), spark()]), (true, false, 2), "no windup");
        assert_eq!(see(31, vec![status(None), spark()]), (false, false, 0), "some other status and effect");
        assert_eq!(see(32, vec![]), (false, false, 0));
    }
}
