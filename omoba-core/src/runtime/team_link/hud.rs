//! A predicted value is usable only after the sender's row comparison.
use crate::game_proto::TeamTickFrame;

fn word(bytes: &[u8], at: usize) -> i64 {
    i64::from_le_bytes(bytes[at..at + 8].try_into().expect("validated 20-byte HUD metric"))
}

const DELTA: u64 = 0x4d4f424144543031;
const ELAPSED: u64 = 0x4d4f4241544d3031;
const OBJECTIVE: u64 = 0x4d4f54494d453031;
const NIGHT: u64 = 0x4d4e494748543031;
const COST_TICK: u32 = 0x4d4d4354;

pub(super) fn continues(old: &TeamTickFrame, new: &TeamTickFrame) -> bool {
    old.team_id == new.team_id && old.view_epoch == new.view_epoch
        && old.replica_tick.checked_add(1) == Some(new.replica_tick)
        && old.team_sequence.checked_add(1) == Some(new.team_sequence)
        && old.authority_revision.zip(new.authority_revision)
            .is_some_and(|(a, b)| a.value.checked_add(2) == Some(b.value))
}

pub(super) fn stamp(bytes: &[u8]) -> bool {
    bytes.len() == 20 && (word(bytes, 4) as u64 >> 32) as u32 == COST_TICK
}

pub(super) fn step<'a>(rows: impl Iterator<Item = &'a [u8]>, nominal: i64) -> i64 {
    // No clock on this view, frozen match or unknown delta: hold until corrected.
    rows.filter(|r| r.len() == 20 && r[..4] == [0; 4] && word(r, 4) as u64 == DELTA)
        .next().filter(|r| word(r, 12) > 0).map_or(0, |_| nominal)
}

pub(super) fn predict(bytes: &[u8], tick: u64, dt: i64) -> Vec<u8> {
    let mut out = bytes.to_vec();
    if bytes.len() != 20 { return out; }
    let id = word(bytes, 4) as u64;
    let was = word(bytes, 12);
    let family = (id >> 32) as u32;
    let next = match id {
        DELTA => dt,
        ELAPSED => was.saturating_add(dt),
        // Advance only a previously valid stamp. A missing stamp is never synthesized.
        _ if family == COST_TICK && u64::try_from(was).ok().and_then(|t| t.checked_add(1)) == Some(tick)
            => i64::try_from(tick).unwrap_or(-1),
        // MRSP, MRPU, MRMN, MCSR, MCRS, MSSC, MSSD. Do not extrapolate IDs, prices or bindings.
        _ if was > 0 && (matches!(id, OBJECTIVE | NIGHT) || matches!(family,
            0x4d525350 | 0x4d525055 | 0x4d524d4e | 0x4d435352 | 0x4d435253 | 0x4d535343 | 0x4d535344))
            => was.saturating_sub(dt).max(0),
        _ => was,
    };
    out[12..].copy_from_slice(&next.to_le_bytes());
    out
}


// Only a previously active, team-scoped fact can be revoked. Positive clocks
// changing normally and a valid cost stamp advancing one tick are not news.
fn live(bytes: &[u8], tick: u64) -> Option<[u8; 12]> {
    if bytes.len() != 20 || bytes[..4] == [0; 4] { return None; }
    let family = (word(bytes, 4) as u64 >> 32) as u32;
    let value = word(bytes, 12);
    let active = match family {
        COST_TICK => u64::try_from(value).ok() == Some(tick),
        0x4d4d4330..=0x4d4d4335 => value >= 0, // MMC0..5: zero is affordable
        0x4d4d5230..=0x4d4d5235 => value > 0, // MMR0..5
        0x4d435350 | 0x4d435354 | 0x4d524143 => value > 0, // cast slot/state, recall active
        _ => false,
    };
    active.then(|| bytes[..12].try_into().unwrap())
}

pub(super) fn revoked(link: &super::Link, queued: Option<&TeamTickFrame>, next: &TeamTickFrame) -> bool {
    let Some(old) = queued.or(link.last.as_ref()) else { return false };
    if !continues(old, next) { return true; }
    fn keys(frame: &TeamTickFrame) -> impl Iterator<Item = [u8; 12]> + Clone + '_ {
        frame.step.iter().flat_map(|s| &s.public_events)
            .filter(|e| e.event_kind == super::FactKind::Hud as u32)
            .filter_map(move |e| live(&e.sanitized_payload, frame.replica_tick))
    }
    fn missing(a: impl Iterator<Item = [u8; 12]> + Clone, b: impl Iterator<Item = [u8; 12]> + Clone) -> bool {
        if a.clone().eq(b.clone()) { return false; }
        // A different order or an addition alone is not a withdrawal.
        let current: std::collections::BTreeSet<_> = b.collect();
        !a.into_iter().all(|key| current.contains(&key))
    }
    if queued.is_some() {
        missing(keys(old), keys(next))
    } else {
        let rows = link.rows.iter().filter(|r| r.kind == super::FactKind::Hud as u32)
            .filter_map(|r| live(&r.payload, old.replica_tick));
        missing(rows, keys(next))
    }
}
