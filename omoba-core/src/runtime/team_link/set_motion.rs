//! Where heroes, summons and shots stand after a step, as both ends of one connection can work it out:
//! who moved goes on as it did, facing where it goes. A row holds only what came out otherwise.
use crate::game_proto::{transition::Transition as T, TeamTickFrame};
use crate::runtime::FactKind;
use omoba_sim::{Fixed64, Vec2};
use std::collections::BTreeMap;

const SET: u32 = FactKind::Movement as u32;

#[derive(Clone, Copy)]
struct Track { tick: u64, at: [i64; 2], step: [i64; 2], face: Option<i32> }

#[derive(Clone, Default)]
pub(super) struct SetMotion(BTreeMap<u64, Track>);

fn axis(raw: &[u8], i: usize) -> i64 { i64::from_le_bytes(raw[8 * i..8 * i + 8].try_into().unwrap()) }

fn put(mut v: u64, out: &mut Vec<u8>) {
    while v >= 128 { out.push(v as u8 | 128); v >>= 7; }
    out.push(v as u8);
}
fn get(bytes: &mut &[u8]) -> Option<u64> {
    let mut v = 0_u64;
    for shift in (0..64).step_by(7) {
        let (first, rest) = bytes.split_first()?;
        *bytes = rest;
        v |= u64::from(first & 127) << shift;
        if first & 128 == 0 { return Some(v); }
    }
    None
}
fn fold(v: i64) -> u64 { ((v << 1) ^ (v >> 63)) as u64 }
fn unfold(v: u64) -> i64 { (v >> 1) as i64 ^ -((v & 1) as i64) }

/// Facing of who goes from `from` to `to`.
fn heading(from: [i64; 2], to: [i64; 2]) -> Option<i32> {
    let point = |[x, y]: [i64; 2]| Vec2::new(Fixed64::from_raw(x), Fixed64::from_raw(y));
    let moved = point(to) - point(from);
    (moved.length_squared() > Fixed64::ZERO).then(|| omoba_sim::trig::atan2(moved.y, moved.x).ticks())
}

// First byte: 0 as foretold, else 1 + the way the facing is told (0 none, 1 as before, 2 as it goes, 3 told).
impl SetMotion {
    fn foretold(&self, id: u64, tick: u64) -> Option<(Track, [i64; 2])> {
        let track = *self.0.get(&id)?;
        // Who stood still for a while sets out from where it stood.
        let step = if track.tick.checked_add(1)? == tick { track.step } else { [0; 2] };
        Some((track, [track.at[0].checked_add(step[0])?, track.at[1].checked_add(step[1])?]))
    }
    fn face(way: u64, track: &Track, at: [i64; 2]) -> Option<Option<i32>> {
        match way { 0 => Some(None), 1 => Some(Some(track.face?)), 2 => Some(Some(heading(track.at, at)?)), _ => None }
    }
    /// Straight on, the facing kept.
    fn usual(track: &Track) -> u64 { u64::from(track.face.is_some()) }

    /// Forgets who left or was set anew, then every row of the frame in turn.
    pub fn apply(&mut self, frame: &mut TeamTickFrame, decode: bool) -> Option<()> {
        if frame.post_step.as_ref().is_some_and(|post| post.rebase_notice.is_some()) { self.0.clear(); }
        for row in frame.pre_step.iter().flat_map(|s| &s.transitions) {
            let id = match row.transition.as_ref()? {
                T::Reveal(r) => &r.replica_entity_id, T::Replace(r) => &r.replica_entity_id,
                T::Hide(r) => &r.replica_entity_id, T::Forget(r) => &r.replica_entity_id,
            };
            self.0.remove(&id.as_ref()?.value);
        }
        let tick = frame.replica_tick;
        for event in frame.step.iter_mut().flat_map(|s| &mut s.public_events) {
            if event.event_kind != SET { continue; }
            let Some(id) = event.subject.as_ref().map(|id| id.value) else { continue; };
            let foretold = self.foretold(id, tick);
            let raw = &mut event.sanitized_payload;
            if decode {
                let mut bytes = &raw[..];
                let (first, rest) = bytes.split_first()?;
                bytes = rest;
                if *first == 255 {
                    *raw = bytes.to_vec();
                } else {
                    let (track, mut at) = foretold?;
                    let way = if *first == 0 { Self::usual(&track) } else {
                        for axis in &mut at { *axis = axis.checked_add(unfold(get(&mut bytes)?))?; }
                        u64::from(first - 1)
                    };
                    let face = if way == 3 { Some(i32::try_from(unfold(get(&mut bytes)?)).ok()?.checked_add(track.face.unwrap_or(0))?) }
                        else { Self::face(way, &track, at)? };
                    if !bytes.is_empty() { return None; }
                    let mut out = Vec::with_capacity(20);
                    for axis in at { out.extend(axis.to_le_bytes()); }
                    if let Some(face) = face { out.extend(face.to_le_bytes()); }
                    *raw = out;
                }
            }
            let plain = matches!(raw.len(), 16 | 20);
            let told = plain.then(|| ([axis(raw, 0), axis(raw, 1)],
                raw.get(16..20).map(|v| i32::from_le_bytes(v.try_into().unwrap()))));
            if !decode {
                let short = told.zip(foretold).and_then(|((at, face), (track, guess))| {
                    let gap = [at[0].checked_sub(guess[0])?, at[1].checked_sub(guess[1])?];
                    if gap.iter().any(|v| v.abs() > 1 << 40) { return None; }
                    let way = [Self::usual(&track), 0, 1, 2].into_iter().find(|way| Self::face(*way, &track, at) == Some(face)).unwrap_or(3);
                    if gap == [0; 2] && way == Self::usual(&track) { return Some(vec![0]); }
                    let mut out = vec![1 + way as u8];
                    for gap in gap { put(fold(gap), &mut out); }
                    if way == 3 { put(fold(i64::from(face?) - i64::from(track.face.unwrap_or(0))), &mut out); }
                    Some(out)
                });
                *raw = short.unwrap_or_else(|| { let mut out = vec![255]; out.extend_from_slice(raw); out });
            }
            match told {
                Some((at, face)) => {
                    let step = foretold.map_or([0; 2], |(track, _)| [at[0].wrapping_sub(track.at[0]), at[1].wrapping_sub(track.at[1])]);
                    self.0.insert(id, Track { tick, at, step, face });
                }
                None => { self.0.remove(&id); }
            }
        }
        Some(())
    }
}
