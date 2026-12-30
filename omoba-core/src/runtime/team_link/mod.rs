//! The team stream as both ends can foretell it. Sender and receiver keep the same small model of what
//! the team was last told; for every tick the model says what would happen if nothing new did (rows said
//! every tick are said again, who walked walks on, who strikes strikes at its interval, who was hit has
//! that much less health), and a packet holds only where the match went otherwise, for several ticks.
//!
//! [`Link::receive`] gives back the very frames [`Link::send`] returned. They are the projector's
//! frames, except that creeps, summons and neutrals stand where the model has them: off by no more than
//! [`Allowance::near`] when there is room. The model is made of what was sent, so it knows nothing its team does not.
mod coder;
pub mod exact_motion;
#[cfg(feature = "kcp")]
pub mod cast_news;
#[cfg(feature = "kcp")]
pub mod frame_stream;
#[cfg(feature = "kcp")]
mod set_motion;
mod hud;
pub mod player;
pub mod sender;
pub mod bootstrap;
pub mod capability;
pub(crate) mod adopt;
#[cfg(test)]
mod tests;

use crate::game_proto::{transition::Transition as T, *};
use crate::runtime::FactKind;
use coder::{Bit, Bits, Bytes, Coder, Count, Number, Reader, Silent, Writer};
use prost::Message;
use std::collections::{BTreeMap, BTreeSet};

const MOVE: u32 = FactKind::PreStepMovement as u32;
const CONTROL: u32 = FactKind::OwnerControl as u32;
/// A time left that never runs out.
const ENDLESS: i64 = 1 << 32;
const VITALS: u32 = FactKind::CommittedVitals as u32;
const ATTACK: u32 = FactKind::AttackVisual as u32;
const ABILITY: u32 = FactKind::Ability as u32;
const CUE: u32 = FactKind::Cue as u32;
const HIT: u32 = FactKind::DirectCombat as u32;
const FOG: u32 = crate::runtime::fog_grid::FOG_GRID_EVENT_KIND;
/// Positions of loose units are told in steps of two units.
const GRID: i64 = 2048;
/// Ticks one packet covers at most.
pub const MOST_TICKS: usize = 30;
// One negotiated delta may expand to two batches, including predicted frames.
const CATCH_UP: usize = 2 * MOST_TICKS;

/// What a packet may take, and how far a loose unit may stand from its true place.
#[derive(Clone, Copy, Debug)]
pub struct Allowance { pub bytes: usize, pub miss: i64 }

/// How often a unit strikes, from its last strikes.
#[derive(Clone, Debug, Default)]
struct Attack { bytes: Vec<u8>, tick: u64, period: u64, armed: bool }

impl Attack {
    /// The next strike when all goes on as before.
    fn next(&self) -> Option<(u64, Vec<u8>)> {
        if !self.armed || self.period == 0 || self.bytes.len() != 27 { return None; }
        let mut bytes = self.bytes.clone();
        let sequence = u32::from_le_bytes(bytes[4..8].try_into().unwrap()).wrapping_add(1);
        bytes[4..8].copy_from_slice(&sequence.to_le_bytes());
        Some((self.tick + self.period, bytes))
    }

    fn strike(&mut self, tick: u64, bytes: Vec<u8>) {
        let same = self.bytes.len() == 27 && bytes.len() == 27 && self.bytes[8] == bytes[8];
        if same && tick > self.tick { self.period = tick - self.tick; self.armed = true; } else if !same { self.armed = false; }
        (self.tick, self.bytes) = (tick, bytes);
    }
}

#[derive(Clone, Debug, Default)]
struct Unit {
    hero: bool, epoch: u64, property: Vec<u8>, hp: i64, most: i64,
    at: [i64; 2], step: [i64; 2], facing: i32, told: bool,
    attack: Attack, hit: u64, amount: i64,
}

/// One public event as it was last said, and the time before.
#[derive(Clone, Debug, Default)]
struct Row { kind: u32, subject: u64, payload: Vec<u8>, before: Vec<u8>, older: Vec<u8>, again: bool }

impl Row {
    /// Whether one of its numbers begins at `at`.
    fn starts(&self, at: usize) -> bool {
        let mut start = 0;
        while start < at { start += layout(self.kind, start, self.payload.len(), &self.payload).0; }
        start == at
    }

    /// What it says next when all goes on: a clock runs, and what changed by as much twice changes so again.
    /// `left` is the nominal duration of the next tick. HUD clocks use the match step separately.
    fn next(&self, left: i64) -> Vec<u8> {
        let size = self.payload.len();
        let mut next = self.payload.clone();
        let mut at = 0;
        while at < size {
            let (width, clock) = layout(self.kind, at, size, &self.payload);
            let read = |bytes: &[u8]| { let mut word = [0; 8]; for (to, from) in word[..width].iter_mut().zip(&bytes[at..]) { *to = *from; } i64::from_le_bytes(word) };
            let was = read(&self.payload);
            let on = if self.kind == CONTROL || self.kind == FactKind::OwnerBuffVisual as u32 { if clock && was > 0 && was < ENDLESS { (was - left).max(0) } else { was } }
                else if self.before.len() == size && self.older.len() == size && self.payload != self.before { let step = was.wrapping_sub(read(&self.before)); if step == read(&self.before).wrapping_sub(read(&self.older)) { was.wrapping_add(step) } else { was } }
                else { was };
            next[at..at + width].copy_from_slice(&on.to_le_bytes()[..width]);
            at += width;
        }
        if self.kind != FactKind::Movement as u32 {
            // No amount falls below nothing by going on.
            for at in (0..size).filter(|at| at + 8 <= size && layout(self.kind, *at, size, &self.payload) == (8, false) && self.starts(*at)) { if word(&self.payload, at) >= 0 && word(&next, at) < 0 { next[at..at + 8].copy_from_slice(&self.payload[at..at + 8]); } }
        }
        // Health and mana stop at their most, and nobody is foretold dead.
        let start = if self.kind == FactKind::CommittedMana as u32 { 2 } else { 0 };
        if [FactKind::CommittedEquipmentStats, FactKind::CommittedMana, FactKind::CommittedVitals].iter().any(|kind| *kind as u32 == self.kind) && size >= start + 16 {
            let now = word(&next, start).max(word(&self.payload, start).min(1024)).min(word(&next, start + 8));
            next[start..start + 8].copy_from_slice(&now.to_le_bytes());
        }
        // A channel that is over has no length either.
        if self.kind == CONTROL && size > 80 { for at in [49, 65] { if word(&next, at) == 0 { next[at + 8..at + 16].fill(0); } } }
        if self.kind == FactKind::OwnerBuffVisual as u32 && size > 6 {
            // What has run out is there no longer.
            let lasts: Vec<&[u8]> = next[6..].chunks(buff_width(&next)).filter(|part| part.len() < 10 || word(part, 2) != 0 && word(part, 2) >= -1).collect();
            // The second form is for lists with a whole time in them.
            let whole = lasts.iter().any(|part| word(part, 10) != 0);
            let mut rest = if whole { b"BVS2" } else { b"BVS1" }.to_vec();
            rest.extend((lasts.len() as u16).to_le_bytes());
            for part in lasts { rest.extend(if whole { part } else { &part[..part.len().min(10)] }); }
            next = rest;
        }
        next
    }
}

#[derive(Clone, Debug, Default, PartialEq)]
struct Moment { at: usize, amounts: Vec<i64>, vitals: Option<[i64; 2]>, rest: Option<Vec<u8>> }

/// Where a loose unit is at the end of the packet.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
struct Path { off: [i64; 2], goes_on: bool, facing: Option<u32> }

#[derive(Clone, Debug, Default)]
struct Change { gone: Option<(usize, u32)>, moments: Vec<Moment>, attacks: Vec<(usize, Vec<u8>)>, /* health and property before these ticks */ body: ([i64; 2], Vec<u8>) }

#[derive(Clone, Debug, Default)]
struct Tick { fog: Option<Vec<u8>>, shell: Option<TeamTickFrame>, checkpoint: Option<TeamHashCheckpoint>, odd: Vec<Transition>, rows: Vec<(u32, u64, Vec<u8>)>, effects: Vec<(u32, u64, Vec<u8>)>, inputs: Vec<TeamAcceptedInput> }

/// The team's sight as last told, and how many ticks lie between two of them.
#[derive(Clone, Debug, Default)]
struct Fog { payload: Vec<u8>, tick: u64, period: u64 }

impl Fog {
    fn at(&self, tick: u64) -> Vec<u8> {
        let mut payload = self.payload.clone();
        if payload.len() > 52 { let told = word(&payload, 16) + (tick - self.tick) as i64; payload[16..24].copy_from_slice(&told.to_le_bytes()); }
        payload
    }
}

/// What happened in the ticks of one packet, sorted by how it is told.
#[derive(Clone, Debug, Default)]
struct Batch { ticks: Vec<Tick>, born: Vec<(usize, RevealEntity)>, changes: BTreeMap<u64, Change>, paths: BTreeMap<u64, Path> }

#[derive(Clone)]
struct Contexts {
    header: Count, checked: Bit, shell: Bit, shell_bytes: Bytes, checkpoint: Bit, odd: Count, odd_bytes: Bytes,
    keep: Vec<[Bit; 2]>, same_row: Vec<[Bit; 2]>, fresh: Count, kind: Count, inputs: Count, input_bytes: Bytes,
    length: Bit, long: Count, word: Vec<[[Bit; 3]; 16]>, off: Vec<Number>, fog: [[Bit; 3]; 4], sight: Bit, seen: Bit,
    common: Vec<Bit>, which_common: Vec<[Bit; 64]>, step: Vec<Count>, onward: Vec<Bit>,
    same_unit: Bit, hero: Bit, known: Bit, heroes: [Bit; 32],
    effects: Count, born: Count, gap: Count, id: Number, epoch: Count, usual: Bit, mold: Bit, cast: [Bit; 64], plain: Bytes, part: Vec<Bit>, numbers: Vec<Number>, text: Bit, deps: Count,
    gone: [Bit; 16], reason: Bit, moments: [Bit; 8], more: Count, amounts: Count, same: Bit, listed: Bit, which: [Bit; 16], amount: Count, told: Bit, health: Number, rest: Bit, rests: Vec<Number>,
    strike: [Bit; 2], strikes: Count, attack: Vec<Number>,
    moved: [Bit; 16], dx: Number, dy: Number, goes_on: Bit, turned: Bit, turn: [Bit; 64],
}

impl Default for Contexts {
    fn default() -> Self {
        let rare = Bit::RARE;
        Self {
            header: Default::default(), checked: rare, shell: rare, shell_bytes: Default::default(), checkpoint: rare, odd: Default::default(), odd_bytes: Default::default(),
            keep: vec![Default::default(); 64], same_row: vec![Default::default(); 64], fresh: Default::default(), kind: Default::default(), inputs: Default::default(), input_bytes: Default::default(),
            length: rare, long: Default::default(), word: vec![[[rare; 3]; 16]; 64], off: vec![Default::default(); 64], fog: Default::default(), sight: rare, seen: rare,
            common: vec![Default::default(); 64], which_common: vec![[Default::default(); 64]; 64], step: vec![Default::default(); 64], onward: vec![Default::default(); 64],
            same_unit: Default::default(), hero: Default::default(), known: rare, heroes: Default::default(),
            effects: Default::default(), born: Default::default(), gap: Default::default(), id: Default::default(), epoch: Default::default(), usual: rare, mold: rare, cast: [Default::default(); 64], plain: Default::default(), part: vec![Default::default(); 64], numbers: vec![Default::default(); 64], text: rare, deps: Default::default(),
            gone: [rare; 16], reason: Default::default(), moments: [rare; 8], more: Default::default(), amounts: Default::default(), same: Default::default(), listed: Default::default(), which: Default::default(), amount: Default::default(), told: rare, health: Default::default(), rest: rare, rests: vec![Default::default(); 3],
            strike: [rare; 2], strikes: Default::default(), attack: vec![Default::default(); 6],
            moved: Default::default(), dx: Default::default(), dy: Default::default(), goes_on: Default::default(), turned: Default::default(), turn: [Default::default(); 64],
        }
    }
}

impl Bits for Contexts {
    fn bits(&mut self, each: &mut dyn FnMut(&mut Bit)) {
        let Self {
            header, checked, shell, shell_bytes, checkpoint, odd, odd_bytes, keep, same_row, fresh, kind, inputs,
            input_bytes, length, long, word, off, fog, sight, seen, common, which_common, step, onward,
            same_unit, hero, known, heroes, effects, born, gap, id, epoch, usual, mold, cast,
            plain, part, numbers, text, deps, gone, reason, moments, more, amounts, same, listed,
            which, amount, told, health, rest, rests, strike, strikes, attack, moved, dx, dy,
            goes_on, turned, turn,
        } = self;
        header.bits(each); checked.bits(each); shell.bits(each); shell_bytes.bits(each); checkpoint.bits(each); odd.bits(each); odd_bytes.bits(each); keep.bits(each);
        same_row.bits(each); fresh.bits(each); kind.bits(each); inputs.bits(each); input_bytes.bits(each); length.bits(each); long.bits(each); word.bits(each);
        off.bits(each); fog.bits(each); sight.bits(each); seen.bits(each); common.bits(each); which_common.bits(each); step.bits(each); onward.bits(each);
        same_unit.bits(each); hero.bits(each); known.bits(each); heroes.bits(each); effects.bits(each); born.bits(each); gap.bits(each); id.bits(each);
        epoch.bits(each); usual.bits(each); mold.bits(each); cast.bits(each); plain.bits(each); part.bits(each); numbers.bits(each); text.bits(each);
        deps.bits(each); gone.bits(each); reason.bits(each); moments.bits(each); more.bits(each); amounts.bits(each); same.bits(each); listed.bits(each);
        which.bits(each); amount.bits(each); told.bits(each); health.bits(each); rest.bits(each); rests.bits(each); strike.bits(each); strikes.bits(each);
        attack.bits(each); moved.bits(each); dx.bits(each); dy.bits(each); goes_on.bits(each); turned.bits(each); turn.bits(each);
    }
}

/// Bytes each kind of content took, for the study of a stream.
pub type Weights = BTreeMap<String, usize>;

/// One end of a team's stream: what this team was told so far.
#[derive(Clone, Default)]
pub struct Link {
    last: Option<TeamTickFrame>,
    /// Whether each player's input clock ran in the last tick.
    runs: Vec<bool>,
    units: BTreeMap<u64, Unit>,
    rows: Vec<Row>,
    recent: BTreeMap<(u32, u64), (Vec<u8>, Vec<u8>)>,
    /// What was said last under each kind, the latest first.
    common: BTreeMap<u32, Vec<Vec<u8>>>,
    amounts: Vec<i64>,
    fog: Fog,
    /// The last body of each kind of unit, the latest kind first.
    molds: Vec<Vec<(u32, Vec<u8>)>>,
    born: u64,
    /// `None` until the first packet, and while one is coded.
    contexts: Option<Box<Contexts>>,
    truth: BTreeMap<u64, Truth>,
    /// Counted when set, for the study of a stream.
    weights: Option<Weights>,
}

/// Where a loose unit really is: the sender's own, no part of the model.
#[derive(Clone, Copy, Debug, Default)]
struct Truth { at: [i64; 2], facing: i32, moved: u32, last: bool }

fn word(bytes: &[u8], at: usize) -> i64 { bytes.get(at..at + 8).map_or(0, |bytes| i64::from_le_bytes(bytes.try_into().unwrap())) }
fn big(bytes: &[u8], at: usize) -> i64 { bytes.get(at..at + 8).map_or(0, |bytes| i64::from_be_bytes(bytes.try_into().unwrap())) }
fn place(id: &Option<ReplicaEntityId>) -> u64 { id.as_ref().map_or(0, |id| id.value) }

/// The components of a reveal's baseline, when it is framed as the projector frames it.
fn parts(baseline: &[u8]) -> Option<Vec<(u32, Vec<u8>)>> {
    let parts: Vec<_> = crate::runtime::visibility::disclosed_slices(baseline).map(|(schema, bytes)| (schema, bytes.to_vec())).collect();
    (crate::runtime::visibility::encode_disclosed_baseline(&parts) == baseline).then_some(parts)
}

/// What makes a body one of a kind: its name and its side.
fn kind_of(parts: &[(u32, Vec<u8>)]) -> (Option<&[u8]>, Option<&[u8]>) {
    let part = |schema| parts.iter().find(|part| part.0 == schema).map(|part| &part.1[..]);
    (part(crate::runtime::DISCLOSED_PRESENTATION_IDENTITY_SCHEMA_ID), part(crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID).and_then(|render| render.get(16..21)))
}

impl Unit {
    fn new(reveal: &RevealEntity) -> Self {
        let mut unit = Self { epoch: reveal.disclosure_epoch.as_ref().map_or(0, |epoch| epoch.value), told: true, ..Self::default() };
        for (schema, bytes) in crate::runtime::visibility::disclosed_slices(&reveal.safe_baseline) {
            match schema {
                crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID => if let Some(render) = crate::runtime::decode_demo_render_state(bytes) {
                    unit.hero = render.kind == 1;
                    unit.at = [render.x_raw, render.y_raw];
                },
                crate::runtime::DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID => { unit.property = bytes.to_vec(); unit.hp = big(bytes, 0); unit.most = big(bytes, 8); }
                crate::runtime::DISCLOSED_FACING_COMPONENT_SCHEMA_ID => unit.facing = std::str::from_utf8(bytes).ok().and_then(|text| text.parse().ok()).unwrap_or_default(),
                crate::runtime::attack_visual_state::SCHEMA_ID => unit.attack.bytes = bytes.to_vec(),
                _ => {}
            }
        }
        unit
    }

    /// The payload of a hit of `amount`: the settled amount and the body it left.
    fn hit_payload(&self, amount: i64) -> Vec<u8> {
        let mut payload = amount.to_le_bytes().to_vec();
        payload.extend_from_slice(b"PROP");
        payload.extend(self.hp.to_be_bytes());
        payload.extend(self.most.to_be_bytes());
        payload.extend_from_slice(self.property.get(16..).unwrap_or_default());
        payload
    }
}

fn angle(step: [i64; 2]) -> i32 {
    omoba_sim::trig::atan2(omoba_sim::Fixed64::from_raw(step[1]), omoba_sim::Fixed64::from_raw(step[0])).ticks()
}

fn context(kind: u32) -> usize { (kind & 63) as usize }

/// What the clock takes off in a tick.
fn passed(tick: u64) -> i64 { crate::lockstep_timing::fixed_raw_for_tick_at_fps(tick, crate::lockstep_timing::LOCKSTEP_TPS_U64) }

/// Which of several rows of one kind and unit this is.
fn name(kind: u32, payload: &[u8]) -> Vec<u8> {
    match kind { CONTROL => payload.get(..1).unwrap_or(payload).to_vec(), 11 => payload.get(..12).unwrap_or(payload).to_vec(), 18 | 39 => payload.get(..4).unwrap_or(payload).to_vec(), _ => Vec::new() }
}

/// Kinds that tell what happened, never said again for the next tick.
fn happens(kind: u32, payload: &[u8]) -> bool {
    use FactKind::*;
    use crate::runtime::native::{tree_cut, unit_blockers};
    // Trees that fall and grow again, and what blocks the way.
    if kind == Hud as u32 { return [tree_cut::CUT_METRIC_ID, tree_cut::REGROW_METRIC_ID, unit_blockers::ADD_METRIC_ID, unit_blockers::REMOVE_METRIC_ID].contains(&(word(payload, 4) as u64)); }
    [Spawn, Death, Ownership, DirectCombat, Projectile, AreaEffect, Buff, Ability, Tower, Item, Collision, Random, CommittedVitals, CommittedCooldown, CommittedCharge, CommittedIncomingDamage, CommittedStructure, ShopReceipt, ProjectileImpact, ShopUndoReceipt,
        DisclosedCombatRelation, AttackAvoided, CriticalHit, DisclosedAttackRange, EnemySight, Cue, OrderFiltered, DamageHeard, OwnerStatusEnded, DamageTypes, BattleLog].iter().any(|event| *event as u32 == kind) || kind > 63 && kind != FOG
}

/// The bytes of one status in a list of them.
fn buff_width(list: &[u8]) -> usize { if list.get(3) == Some(&b'2') { 18 } else { 10 } }

/// The number at `at` of a payload of this kind: its width, and whether it counts the time left.
/// `held` is the payload it follows.
fn layout(kind: u32, at: usize, size: usize, held: &[u8]) -> (usize, bool) {
    const BUFFS: u32 = FactKind::OwnerBuffVisual as u32;
    const MANA: u32 = FactKind::CommittedMana as u32;
    let (width, clock) = match (kind, at) {
        // A metric's or a slot's name comes first; then 64-bit numbers.
        (11 | 18 | 39, 0) => (4, false),
        (BUFFS, 0) => (6, false),
        // A name and the time left, and in the second form the whole time.
        (BUFFS, _) => match (at - 6) % buff_width(held) { 0 => (2, false), 2 => (8, true), _ => (8, false) },
        (MANA, 0) => (2, false),
        // Which row of its tick, what is left of each control, twice what is left of a whole, and one more.
        (CONTROL, 0) => (1, false),
        (CONTROL, _) => (8, !matches!(at, 57 | 73)),
        _ => (8, false),
    };
    (width.min(size - at), clock)
}

/// Brings a frame's rows into the projector's order, with their places in it.
fn settle(frame: &mut TeamTickFrame) {
    let tick = frame.replica_tick;
    if let Some(pre) = &mut frame.pre_step {
        for transition in &mut pre.transitions {
            match &mut transition.transition {
                Some(T::Reveal(row)) => row.effective_tick = tick,
                Some(T::Replace(row)) => row.effective_tick = tick,
                Some(T::Hide(row)) => row.effective_tick = tick,
                Some(T::Forget(row)) => row.effective_tick = tick,
                None => {}
            }
        }
        crate::runtime::team_projector::sort_transitions(&mut pre.transitions);
        for (at, transition) in pre.transitions.iter_mut().enumerate() { if let Some(T::Forget(row)) = &mut transition.transition { row.stable_sub_index = at as u32; } }
    }
    if let Some(step) = &mut frame.step {
        step.public_events.sort_by_key(|event| (event.event_kind, place(&event.subject)));
        step.external_effects.sort_by_key(|effect| (effect.effect_kind, place(&effect.visible_target)));
        crate::runtime::team_projector::assign_presentation_ordinals(&mut step.public_events, &mut step.external_effects);
    }
}

impl Link {
    fn note(&mut self, name: &str, from: &mut usize, now: usize) {
        if let Some(weights) = &mut self.weights { *weights.entry(name.into()).or_default() += now.saturating_sub(*from); *from = now; }
    }
    fn note_row(&mut self, how: &str, kind: u32, from: &mut usize, now: usize) { if self.weights.is_some() { self.note(&format!("{how} {kind}"), from, now); } }

    /// Sorts the projector's frames by how they are told. `None`: this tick cannot follow in one packet.
    fn digest(&mut self, frames: &[TeamTickFrame]) -> Batch {
        let mut batch = Batch::default();
        for truth in self.truth.values_mut() { (truth.moved, truth.last) = (0, false); }
        let mut loose: BTreeMap<u64, (bool, i64, i64, Vec<u8>)> = BTreeMap::new();
        // The health and the rest of a body as told up to here.
        let mut bodies: BTreeMap<u64, ([i64; 2], Vec<u8>)> = BTreeMap::new();
        let body = |id: u64, units: &BTreeMap<u64, Unit>, loose: &BTreeMap<u64, (bool, i64, i64, Vec<u8>)>| loose.get(&id).map(|unit| ([unit.1, unit.2], unit.3.get(16..).unwrap_or_default().to_vec()))
            .or_else(|| units.get(&id).map(|unit| ([unit.hp, unit.most], unit.property.get(16..).unwrap_or_default().to_vec()))).unwrap_or_default();
        for (at, frame) in frames.iter().enumerate() {
            let mut tick = Tick::default();
            let mut shell = frame.clone();
            for transition in shell.pre_step.take().into_iter().flat_map(|pre| pre.transitions) {
                match transition.transition {
                    Some(T::Reveal(reveal)) if self.units.contains_key(&place(&reveal.replica_entity_id)) => {
                        let unit = Unit::new(&reveal);
                        self.truth.insert(place(&reveal.replica_entity_id), Truth { at: unit.at, facing: unit.facing, ..Truth::default() });
                        tick.odd.push(Transition { transition: Some(T::Reveal(reveal)) });
                    }
                    Some(T::Reveal(reveal)) => {
                        let unit = Unit::new(&reveal);
                        let id = place(&reveal.replica_entity_id);
                        self.truth.insert(id, Truth { at: unit.at, facing: unit.facing, ..Truth::default() });
                        loose.insert(id, (unit.hero, unit.hp, unit.most, unit.property));
                        bodies.remove(&id);
                        batch.born.push((at, reveal));
                    }
                    Some(T::Forget(row)) if row.disclosure_epoch.as_ref().map(|epoch| epoch.value) == self.units.get(&place(&row.replica_entity_id)).map(|unit| unit.epoch)
                        .or_else(|| batch.born.iter().find(|(_, born)| born.replica_entity_id == row.replica_entity_id).and_then(|(_, born)| born.disclosure_epoch.as_ref()).map(|epoch| epoch.value)) =>
                        batch.changes.entry(place(&row.replica_entity_id)).or_default().gone = Some((at, row.retire_reason)),
                    other => tick.odd.push(Transition { transition: other }),
                }
            }
            let step = shell.step.take().unwrap_or_default();
            tick.inputs = step.accepted_inputs;
            let known = |id: u64, units: &BTreeMap<u64, Unit>| units.get(&id).map(|unit| unit.hero).or_else(|| loose.get(&id).map(|unit| unit.0));
            for event in step.public_events {
                let id = place(&event.subject);
                let payload = event.sanitized_payload;
                match (event.event_kind, known(id, &self.units), payload.len()) {
                    (MOVE, Some(false), 16 | 20) => {
                        let truth = self.truth.entry(id).or_default();
                        let to = [word(&payload, 0), word(&payload, 8)];
                        if to != truth.at { truth.moved += 1; truth.last = at + 1 == frames.len(); }
                        truth.at = to;
                        if let Some(facing) = payload.get(16..20) { truth.facing = i32::from_le_bytes(facing.try_into().unwrap()); }
                    }
                    (VITALS, Some(_), 16) => {
                        let moments = &mut batch.changes.entry(id).or_default().moments;
                        let place = moments.iter().position(|moment| moment.at >= at).unwrap_or(moments.len());
                        if moments.get(place).is_none_or(|moment| moment.at != at) { moments.insert(place, Moment { at, ..Moment::default() }); }
                        // Told twice in a tick: the earlier goes with the plain rows, before it.
                        bodies.entry(id).or_insert_with(|| body(id, &self.units, &loose)).0 = [word(&payload, 0), word(&payload, 8)];
                        if let Some([hp, most]) = moments[place].vitals.replace([word(&payload, 0), word(&payload, 8)]) {
                            tick.rows.push((VITALS, id, [hp.to_le_bytes(), most.to_le_bytes()].concat()));
                        }
                    }
                    (ATTACK, Some(_), 27) => batch.changes.entry(id).or_default().attacks.push((at, payload)),
                    (FOG, _, _) if id == 0 && tick.fog.is_none() => tick.fog = Some(payload),
                    (kind, _, _) => tick.rows.push((kind, id, payload)),
                }
            }
            for effect in step.external_effects {
                let id = place(&effect.visible_target);
                let payload = &effect.sanitized_payload;
                // A hit tells the body it left, which is the one told in the same tick.
                let told = effect.effect_kind == HIT && payload.len() == 52 && &payload[8..12] == b"PROP" && known(id, &self.units).is_some() && {
                    let held = bodies.entry(id).or_insert_with(|| body(id, &self.units, &loose));
                    held.0 == [big(payload, 12), big(payload, 20)] && held.1.len() == 24
                        // All hits of a tick leave one body.
                        && (held.1[..] == payload[28..] || batch.changes.get(&id).is_none_or(|change| change.moments.iter().all(|moment| moment.at != at || moment.amounts.is_empty())))
                };
                if !told { tick.effects.push((effect.effect_kind, id, effect.sanitized_payload)); continue; }
                let moments = &mut batch.changes.entry(id).or_default().moments;
                let place = moments.iter().position(|moment| moment.at >= at).unwrap_or(moments.len());
                if moments.get(place).is_none_or(|moment| moment.at != at) { moments.insert(place, Moment { at, ..Moment::default() }); }
                moments[place].amounts.push(word(payload, 0));
                let rest = &mut bodies.get_mut(&id).unwrap().1;
                if rest[..] != payload[28..] { *rest = payload[28..].to_vec(); moments[place].rest = Some(rest.clone()); }
            }
            if let Some(post) = &mut shell.post_step { tick.checkpoint = post.hash_checkpoint.take(); }
            tick.shell = Some(shell);
            batch.ticks.push(tick);
        }
        batch
    }

    /// The frame around a tick's content when nothing about it is new.
    fn next_shell(&self) -> TeamTickFrame {
        let mut next = self.last.clone().unwrap_or_default();
        next.server_tick += 1;
        next.replica_tick += 1;
        next.team_sequence += 1;
        if let Some(revision) = &mut next.authority_revision { revision.value += 2; }
        next.post_step = Some(PostStep::default());
        next.script_module_swaps.clear();
        let rows = next.combat_preferences.iter_mut().flat_map(|all| &mut all.rows).filter_map(|row| row.input_scheme.as_mut());
        for (at, scheme) in rows.enumerate() {
            if self.runs.get(at) == Some(&true) { scheme.playing_elapsed_raw += passed(next.replica_tick); }
            if let Some(step) = scheme.direction_step.as_mut().filter(|step| step.tick + 1 == next.replica_tick) { step.tick += 1; }
        }
        next
    }

    /// `want`, told as what lies between its beginning and its end like `held`'s.
    fn middle<C: Coder>(coder: &mut C, contexts: &mut Bytes, sizes: &mut Count, held: &[u8], want: &[u8]) -> Vec<u8> {
        let most = held.len().min(want.len());
        let head = (0..most).take_while(|at| held[*at] == want[*at]).count();
        let tail = (0..most - head).take_while(|at| held[held.len() - 1 - at] == want[want.len() - 1 - at]).count();
        let head = (coder.count(sizes, head as u64) as usize).min(held.len());
        let tail = (coder.count(sizes, tail as u64) as usize).min(held.len() - head);
        let middle = coder.bytes(contexts, want.get(head..want.len().saturating_sub(tail)).unwrap_or_default());
        [&held[..head], &middle[..], &held[held.len() - tail..]].concat()
    }

    fn payload<C: Coder>(coder: &mut C, contexts: &mut Contexts, kind: u32, left: i64, held: &[u8], before: &[u8], want: &[u8]) -> Vec<u8> {
        let place = context(kind);
        let mut size = held.len();
        if coder.bit(&mut contexts.length, want.len() != held.len()) { size = coder.count(&mut contexts.long, want.len() as u64).min(1 << 16) as usize; }
        let mut out = Vec::with_capacity(size);
        let (cells, columns) = if kind == FOG && size == held.len() && size > 52 { (52, usize::from(u16::from_le_bytes([held[48], held[49]])).max(1)) } else { (size, 1) };
        let mut at = 0;
        while at < cells {
            let (width, clock) = layout(kind, at, cells, held);
            let read = |bytes: &[u8]| { let mut word = [0; 8]; for (to, from) in word[..width].iter_mut().zip(bytes.get(at..).unwrap_or_default()) { *to = *from; } i64::from_le_bytes(word) };
            let (value, was) = (read(want), read(held));
            let on = if clock && was > 0 && was < ENDLESS { was - left } else if before.len() == held.len() { was.wrapping_add(was.wrapping_sub(read(before))) } else { was };
            let bits = &mut contexts.word[place][(at / 8).min(15)];
            let got = if !coder.bit(&mut bits[0], value != was) { was }
                else if on != was && !coder.bit(&mut bits[1], value != on) { on }
                else { was.wrapping_add(coder.number(&mut contexts.off[place], value.wrapping_sub(was))) };
            out.extend_from_slice(&got.to_le_bytes()[..width]);
            at += width;
        }
        for at in cells..size {
            let changed = |at: usize| usize::from(out.get(at) != held.get(at));
            let near = usize::from(at > 52) * changed(at - 1) + 2 * if at >= 52 + columns { changed(at - columns) } else { 0 };
            let bits = &mut contexts.fog[near];
            let (value, was) = (want.get(at).copied().unwrap_or_default(), held[at]);
            let got = if !coder.bit(&mut bits[0], value != was) { was } else if coder.bit(&mut bits[1], value != (was + 1) % 3) { (was + 2) % 3 } else { (was + 1) % 3 };
            out.push(got);
        }
        out
    }

    fn unit_name<C: Coder>(coder: &mut C, contexts: &mut Contexts, ids: &[u64], heroes: &[u64], last: &mut u64, want: u64) -> u64 {
        if !coder.bit(&mut contexts.same_unit, want != *last) { return *last; }
        *last = if !coder.bit(&mut contexts.known, want != 0 && ids.binary_search(&want).is_err()) {
            // A hero, with "nobody" at place 0; else any unit.
            let hero = if want == 0 { Some(0) } else { heroes.iter().take(31).position(|id| *id == want).map(|place| place + 1) };
            if !coder.bit(&mut contexts.hero, hero.is_none()) {
                let place = coder.tree(&mut contexts.heroes, 5, hero.unwrap_or_default() as u32) as usize;
                heroes.get(place.wrapping_sub(1)).copied().unwrap_or_default()
            } else {
                let bits = usize::BITS - ids.len().leading_zeros();
                ids.get(coder.plain(bits, ids.binary_search(&want).unwrap_or_default() as u64) as usize).copied().unwrap_or_default()
            }
        } else { coder.plain(64, want) };
        *last
    }

    /// Hands `want` over and returns what both ends have of it. The sender's `paths` are chosen here, last,
    /// from what room is left.
    fn code<C: Coder>(&mut self, coder: &mut C, want: &Batch, ticks: usize, size: impl Fn(&C) -> usize, allowance: Allowance) -> Batch {
        let mut contexts = self.contexts.take().unwrap_or_default();
        let c = &mut contexts;
        let mut have = Batch::default();
        let mut weight = size(coder);
        let nothing = Tick::default();
        // Who came into sight.
        let born = coder.count(&mut c.born, want.born.len() as u64).min(1 << 16);
        let mut at = 0;
        for place in 0..born as usize {
            let given = want.born.get(place).cloned().unwrap_or_default();
            at += coder.count(&mut c.gap, given.0.saturating_sub(at) as u64) as usize;
            have.born.push((at, self.reveal(coder, c, &given.1)));
        }
        self.note("born", &mut weight, size(coder));
        for (_, reveal) in &have.born { self.units.insert(place(&reveal.replica_entity_id), Unit::new(reveal)); }
        let ids: Vec<u64> = self.units.keys().copied().collect();
        let heroes: Vec<u64> = self.units.iter().filter(|(_, unit)| unit.hero).map(|(id, _)| *id).collect();
        // Everything that is no unit's own, tick by tick.
        let mut rows = std::mem::take(&mut self.rows);
        for place in 0..ticks {
            let given = want.ticks.get(place).unwrap_or(&nothing);
            let tick = self.tell(coder, c, given, &mut rows, &ids, &heroes, &size, &mut weight);
            have.ticks.push(tick);
        }
        self.rows = rows;
        // The units, one after the other: whatever happened to each in these ticks.
        let from = self.last.as_ref().map_or(0, |last| last.replica_tick) + 1 - ticks as u64;
        let quiet = Change::default();
        for (id, unit) in &mut self.units {
            let given = want.changes.get(id).unwrap_or(&quiet);
            let mut change = Change::default();
            let low = if unit.most > 0 { (unit.hp.max(0) * 8 / unit.most).min(7) as usize } else { 7 };
            let fresh = usize::from(from.saturating_sub(unit.hit) > 30);
            if coder.bit(&mut c.gone[low * 2 + fresh], given.gone.is_some()) {
                let (at, reason) = given.gone.unwrap_or_default();
                let at = coder.count(&mut c.gap, at as u64) as usize;
                change.gone = Some((at, if coder.bit(&mut c.reason, reason != crate::runtime::RETIRE_REMOVED) { 1 } else { crate::runtime::RETIRE_REMOVED }));
            }
            let busy = (from.saturating_sub(unit.hit).min(90) / 30) as usize + 4 * usize::from(unit.hero);
            if coder.bit(&mut c.moments[busy], !given.moments.is_empty()) {
                change.body = ([unit.hp, unit.most], unit.property.clone());
                let many = coder.count(&mut c.more, given.moments.len().saturating_sub(1) as u64).min(255) + 1;
                let mut at = 0;
                for place in 0..many as usize {
                    let moment = given.moments.get(place).cloned().unwrap_or_default();
                    at += coder.count(&mut c.gap, moment.at.saturating_sub(at) as u64) as usize;
                    let mut amounts = Vec::new();
                    for place in 0..coder.count(&mut c.amounts, moment.amounts.len() as u64).min(255) as usize {
                        let given = moment.amounts.get(place).copied().unwrap_or_default();
                        let amount = if !coder.bit(&mut c.same, given != unit.amount) { unit.amount } else {
                            let listed = self.amounts.iter().position(|amount| *amount == given);
                            if !coder.bit(&mut c.listed, listed.is_none()) {
                                let place = (coder.tree(&mut c.which, 4, listed.unwrap_or_default() as u32) as usize).min(self.amounts.len().saturating_sub(1));
                                if self.amounts.is_empty() { 0 } else { self.amounts.remove(place) }
                            } else { coder.count(&mut c.amount, given as u64) as i64 }
                        };
                        if self.amounts.first() != Some(&amount) { self.amounts.retain(|known| *known != amount); self.amounts.insert(0, amount); self.amounts.truncate(16); }
                        unit.amount = amount;
                        amounts.push(amount);
                    }
                    let next = [(unit.hp - amounts.iter().sum::<i64>()).max(0), unit.most];
                    let expected = (!amounts.is_empty()).then_some(next);
                    let mut vitals = expected;
                    if coder.bit(&mut c.told, moment.vitals != expected) {
                        let given = moment.vitals.unwrap_or(next);
                        vitals = (!coder.bit(&mut c.usual, moment.vitals.is_none())).then(|| [next[0] + coder.number(&mut c.health, given[0] - next[0]), next[1] + coder.number(&mut c.health, given[1] - next[1])]);
                    }
                    if let Some(vitals) = vitals { [unit.hp, unit.most] = vitals; }
                    let rest = coder.bit(&mut c.rest, moment.rest.is_some()).then(|| {
                        let want = moment.rest.clone().unwrap_or_else(|| vec![0; 24]);
                        (0..24).step_by(8).flat_map(|at| { let was = big(&unit.property, 16 + at); was.wrapping_add(coder.number(&mut c.rests[at / 8], big(&want, at).wrapping_sub(was))).to_be_bytes() }).collect::<Vec<u8>>()
                    });
                    if let Some(rest) = &rest { unit.property.resize(40, 0); unit.property[16..].copy_from_slice(rest); }
                    unit.hit = from + at as u64;
                    change.moments.push(Moment { at, amounts, vitals, rest });
                }
            }
            let expected: Vec<(usize, Vec<u8>)> = unit.attack.next().filter(|(tick, _)| (from..from + ticks as u64).contains(tick)).map(|(tick, bytes)| ((tick - from) as usize, bytes)).into_iter().collect();
            if coder.bit(&mut c.strike[usize::from(!expected.is_empty())], given.attacks != expected) {
                let mut at = 0;
                let mut last = unit.attack.bytes.clone();
                last.resize(27, 0);
                for place in 0..coder.count(&mut c.strikes, given.attacks.len() as u64).min(255) as usize {
                    let (when, bytes) = given.attacks.get(place).cloned().unwrap_or((0, vec![0; 27]));
                    at += coder.count(&mut c.gap, when.saturating_sub(at) as u64) as usize;
                    let int = |bytes: &[u8]| i64::from(u32::from_le_bytes(bytes[4..8].try_into().unwrap()));
                    let mut next = b"AVS3".to_vec();
                    next.extend(((int(&last) + coder.number(&mut c.attack[0], int(&bytes) - int(&last))) as u32).to_le_bytes());
                    for place in [8, 9] { next.push((i64::from(last[place]) + coder.number(&mut c.attack[place - 7], i64::from(bytes[place]) - i64::from(last[place]))) as u8); }
                    for (place, context) in [(10, 3), (18, 4)] { next.extend((word(&last, place).wrapping_add(coder.number(&mut c.attack[context], word(&bytes, place).wrapping_sub(word(&last, place))))).to_le_bytes()); }
                    next.push((i64::from(last[26]) + coder.number(&mut c.attack[5], i64::from(bytes[26]) - i64::from(last[26]))) as u8);
                    last.clone_from(&next);
                    change.attacks.push((at, next));
                }
                if change.attacks.is_empty() { unit.attack.armed = false; }
            } else { change.attacks = expected; }
            for (at, bytes) in &change.attacks { unit.attack.strike(from + *at as u64, bytes.clone()); }
            if change.gone.is_some() || !change.moments.is_empty() || !change.attacks.is_empty() { have.changes.insert(*id, change); }
        }
        self.note("units", &mut weight, size(coder));
        // Where the loose ones stand.
        let since: BTreeMap<u64, usize> = have.born.iter().map(|(at, reveal)| (place(&reveal.replica_entity_id), *at)).collect();
        let mut paths = if C::READS { BTreeMap::new() } else { self.choose(ticks, &since, &have, allowance, allowance.bytes.saturating_sub(size(coder))) };
        for (id, unit) in self.units.iter_mut().filter(|(_, unit)| !unit.hero) {
            if have.changes.get(id).is_some_and(|change| change.gone.is_some()) { continue; }
            let given = paths.remove(id);
            let fighting = from.saturating_sub(unit.hit.max(unit.attack.tick)) < 90;
            let state = usize::from(unit.step != [0; 2]) + 2 * usize::from(fighting) + 4 * usize::from(unit.told);
            unit.told = coder.bit(&mut c.moved[state], given.is_some());
            if !unit.told { continue; }
            let given = given.unwrap_or_default();
            let off = [coder.number(&mut c.dx, given.off[0]), coder.number(&mut c.dy, given.off[1])];
            let goes_on = coder.bit(&mut c.goes_on, given.goes_on);
            let facing = (!goes_on && coder.bit(&mut c.turned, given.facing.is_some())).then(|| coder.tree(&mut c.turn, 5, given.facing.unwrap_or_default()));
            have.paths.insert(*id, Path { off, goes_on, facing });
        }
        self.note("moves", &mut weight, size(coder));
        self.contexts = Some(contexts);
        have
    }

    /// The moves worth telling, the worst first, as many as fit.
    fn choose(&self, ticks: usize, since: &BTreeMap<u64, usize>, have: &Batch, allowance: Allowance, room: usize) -> BTreeMap<u64, Path> {
        let heroes: Vec<[i64; 2]> = self.units.values().filter(|unit| unit.hero).map(|unit| unit.at).collect();
        let mut wrong: Vec<(i64, u64, Path)> = Vec::new();
        for (id, unit) in self.units.iter().filter(|(_, unit)| !unit.hero) {
            if have.changes.get(id).is_some_and(|change| change.gone.is_some()) { continue; }
            let Some(truth) = self.truth.get(id) else { continue };
            let many = (ticks - since.get(id).copied().unwrap_or_default()) as i64;
            let end = [unit.at[0] + unit.step[0] * many, unit.at[1] + unit.step[1] * many];
            let miss = [truth.at[0] - end[0], truth.at[1] - end[1]];
            let far = |a: i64, b: i64| a.abs().max(b.abs());
            let near = heroes.iter().map(|hero| far(hero[0] - truth.at[0], hero[1] - truth.at[1])).min().unwrap_or(0);
            let goes_on = truth.last && truth.moved * 2 > many as u32;
            let mut bad = far(miss[0], miss[1]) * 16 / allowance.miss.max(1);
            // One that stands is told which way it looks when it looks another way by an eighth of a turn.
            let looks = if unit.step == [0; 2] { unit.facing } else { angle(unit.step) };
            let turned = !goes_on && { let off = (truth.facing - looks).rem_euclid(4096); off.min(4096 - off) > 512 };
            if unit.step != [0; 2] && truth.moved == 0 { bad = bad.max(17); }
            if turned && have.changes.contains_key(id) { bad = bad.max(17); }
            if bad <= 16 { continue; }
            let round = |value: i64| (value + GRID / 2).div_euclid(GRID);
            // When not all fit, those near a hero first.
            if near < 1200 * 1024 { bad = bad.saturating_mul(4); }
            wrong.push((bad, *id, Path { off: [round(miss[0]), round(miss[1])], goes_on, facing: (!goes_on).then_some(((truth.facing + 64) / 128 % 32) as u32) }));
        }
        wrong.sort_by_key(|(bad, id, _)| (std::cmp::Reverse(*bad), *id));
        wrong.truncate(room / 3);
        wrong.into_iter().map(|(_, id, path)| (id, path)).collect()
    }

    fn reveal<C: Coder>(&mut self, coder: &mut C, c: &mut Contexts, want: &RevealEntity) -> RevealEntity {
        let id = (self.born as i64).wrapping_add(coder.number(&mut c.id, place(&want.replica_entity_id).wrapping_sub(self.born) as i64)) as u64;
        self.born = id;
        let mut out = RevealEntity { replica_entity_id: Some(ReplicaEntityId { value: id }), ..RevealEntity::default() };
        out.disclosure_epoch = Some(DisclosureEpoch { value: coder.count(&mut c.epoch, want.disclosure_epoch.as_ref().map_or(0, |epoch| epoch.value)) });
        out.entity_kind = coder.count(&mut c.kind, want.entity_kind.into()) as u32;
        for at in 0..coder.count(&mut c.deps, want.disclosed_dependencies.len() as u64).min(1 << 12) as usize {
            out.disclosed_dependencies.push(ReplicaEntityId { value: coder.plain(64, want.disclosed_dependencies.get(at).map_or(0, |id| id.value)) });
        }
        // The body as the last one of its kind, part by part.
        let given = parts(&want.safe_baseline);
        let fits = |mold: &Vec<(u32, Vec<u8>)>, parts: &Vec<(u32, Vec<u8>)>| mold.len() == parts.len() && mold.iter().zip(parts).all(|(a, b)| a.0 == b.0);
        let found = given.as_ref().and_then(|parts| self.molds.iter().position(|mold| kind_of(mold) == kind_of(parts) && fits(mold, parts))
            .or_else(|| self.molds.iter().position(|mold| fits(mold, parts))));
        let mut mold = if coder.bit(&mut c.mold, found.is_none()) {
            out.safe_baseline = coder.bytes(&mut c.plain, &want.safe_baseline);
            parts(&out.safe_baseline).unwrap_or_default()
        } else {
            let place = coder.tree(&mut c.cast, 5, found.unwrap_or_default() as u32) as usize;
            let mut mold = if place < self.molds.len() { self.molds.remove(place) } else { Vec::new() };
            for (at, (schema, held)) in mold.iter_mut().enumerate() {
                let want = given.as_ref().map_or(&[][..], |parts| &parts[at].1);
                let place = context(*schema);
                if !coder.bit(&mut c.part[place], want != &held[..]) { continue; }
                *held = Self::part(coder, c, *schema, held, want);
            }
            out.safe_baseline = crate::runtime::visibility::encode_disclosed_baseline(&mold);
            mold
        };
        mold.shrink_to_fit();
        self.molds.insert(0, mold);
        self.molds.truncate(32);
        out
    }

    /// A part of a body unlike the last one's.
    fn part<C: Coder>(coder: &mut C, c: &mut Contexts, schema: u32, held: &[u8], want: &[u8]) -> Vec<u8> {
        use crate::runtime as r;
        // Numbers at fixed places, with the order of their bytes; the rest of the part is as it was.
        let numbers: &[(usize, usize, bool)] = match schema {
            r::DEMO_RENDER_COMPONENT_SCHEMA_ID => &[(0, 8, true), (8, 8, true), (16, 4, true), (21, 4, true)],
            r::DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID => &[(0, 8, true), (8, 8, true), (16, 8, true), (24, 8, true), (32, 8, true)],
            r::attack_visual_state::SCHEMA_ID => &[(4, 4, false), (8, 1, false), (9, 1, false), (10, 8, false), (18, 8, false), (26, 1, false)],
            _ => &[],
        };
        let read = |bytes: &[u8], (at, width, big): (usize, usize, bool)| bytes[at..at + width].iter().enumerate()
            .fold(0u64, |sum, (place, byte)| sum | u64::from(*byte) << (8 * if big { width - 1 - place } else { place })) as i64;
        let write = |bytes: &mut [u8], (at, width, big): (usize, usize, bool), value: i64| for place in 0..width {
            bytes[at + place] = (value >> (8 * if big { width - 1 - place } else { place })) as u8;
        };
        let mut out = held.to_vec();
        let text = |bytes: &[u8]| std::str::from_utf8(bytes).ok().and_then(|text| text.parse::<i64>().ok()).filter(|value| value.to_string().as_bytes() == bytes);
        let looks = schema == r::DISCLOSED_FACING_COMPONENT_SCHEMA_ID && text(held).is_some();
        let fits = if looks { text(want).is_some() } else {
            !numbers.is_empty() && held.len() == want.len() && numbers.last().is_some_and(|(at, width, _)| at + width <= held.len()) && {
                let mut trial = held.to_vec();
                for number in numbers { write(&mut trial, *number, read(want, *number)); }
                trial == want
            }
        };
        if coder.bit(&mut c.text, !fits) { return coder.bytes(&mut c.plain, want); }
        if looks { return coder.count(&mut c.long, text(want).unwrap_or_default() as u64).cast_signed().to_string().into_bytes(); }
        for (place, number) in numbers.iter().enumerate() {
            if number.0 + number.1 > held.len() { break; }
            let was = read(held, *number);
            let value = was.wrapping_add(coder.number(&mut c.numbers[(context(schema) * 5 + place) & 63], if C::READS { 0 } else { read(want, *number).wrapping_sub(was) }));
            write(&mut out, *number, value);
        }
        out
    }

    /// `want`, when something of this kind said lately was just that.
    fn said<C: Coder>(&mut self, coder: &mut C, c: &mut Contexts, kind: u32, want: &[u8]) -> Option<Vec<u8>> {
        if kind == 11 { return None; }
        let common = self.common.entry(kind).or_default();
        let found = common.iter().position(|said| said == want);
        if coder.bit(&mut c.common[context(kind)], found.is_none()) { return None; }
        let place = coder.tree(&mut c.which_common[context(kind)], 6, found.unwrap_or_default() as u32) as usize;
        let payload = if place < common.len() { common.remove(place) } else { Vec::new() };
        common.insert(0, payload.clone());
        Some(payload)
    }

    fn say(&mut self, kind: u32, payload: &[u8]) {
        if kind == FactKind::Hud as u32 { return; }
        let common = self.common.entry(kind).or_default();
        common.insert(0, payload.to_vec());
        common.truncate(64);
    }

    fn tell<C: Coder>(&mut self, coder: &mut C, c: &mut Contexts, given: &Tick, rows: &mut Vec<Row>, ids: &[u64], heroes: &[u64],
        size: &impl Fn(&C) -> usize, weight: &mut usize) -> Tick {
        let mut out = Tick::default();
        let mut shell = self.next_shell();
        if coder.bit(&mut c.shell, given.shell.as_ref() != Some(&shell)) {
            let want = given.shell.as_ref().map(Message::encode_to_vec).unwrap_or_default();
            shell = TeamTickFrame::decode(&Self::middle(coder, &mut c.shell_bytes, &mut c.long, &shell.encode_to_vec(), &want)[..]).unwrap_or_default();
        }
        let clocks = |frame: &TeamTickFrame| frame.combat_preferences.iter().flat_map(|all| &all.rows).filter_map(|row| row.input_scheme.as_ref()).map(|scheme| scheme.playing_elapsed_raw).collect::<Vec<_>>();
        let before = self.last.as_ref().map(clocks).unwrap_or_default();
        self.runs = clocks(&shell).iter().zip(before).map(|(now, before)| *now > before).collect();
        self.note("frame", weight, size(coder));
        if !self.last.as_ref().is_some_and(|old| hud::continues(old, &shell)) {
            rows.retain(|r| r.kind != FactKind::Hud as u32);
        }
        self.last = Some(shell.clone());
        out.shell = Some(shell);
        if coder.bit(&mut c.checkpoint, given.checkpoint.is_some()) {
            let mut bytes = given.checkpoint.as_ref().map(Message::encode_to_vec).unwrap_or_default();
            for at in 0..coder.count(&mut c.long, bytes.len() as u64).min(1 << 10) as usize { if C::READS { bytes.push(0); } bytes[at] = coder.plain(8, bytes[at].into()) as u8; }
            out.checkpoint = TeamHashCheckpoint::decode(&bytes[..]).ok();
        }
        self.note("checkpoint", weight, size(coder));
        for place in 0..coder.count(&mut c.odd, given.odd.len() as u64).min(1 << 12) as usize {
            out.odd.push(Transition::decode(&coder.bytes(&mut c.odd_bytes, &given.odd.get(place).map(Message::encode_to_vec).unwrap_or_default())[..]).unwrap_or_default());
        }
        self.note("odd", weight, size(coder));
        for place in 0..coder.count(&mut c.inputs, given.inputs.len() as u64).min(1 << 12) as usize {
            out.inputs.push(TeamAcceptedInput::decode(&coder.bytes(&mut c.input_bytes, &given.inputs.get(place).map(Message::encode_to_vec).unwrap_or_default())[..]).unwrap_or_default());
        }
        self.note("inputs", weight, size(coder));
        let now_tick = self.last.as_ref().map_or(0, |last| last.replica_tick);
        let expected = (self.fog.period > 0 && now_tick == self.fog.tick + self.fog.period).then(|| self.fog.at(now_tick));
        out.fog = if !coder.bit(&mut c.sight, given.fog != expected) { expected } else {
            coder.bit(&mut c.seen, given.fog.is_none()).then_some(()).map_or_else(|| {
                let held = if self.fog.payload.is_empty() { Vec::new() } else { self.fog.at(now_tick) };
                Some(Self::payload(coder, c, FOG, 0, &held, &[], given.fog.as_deref().unwrap_or_default()))
            }, |()| None)
        };
        match &out.fog {
            Some(payload) => self.fog = Fog { payload: payload.clone(), tick: now_tick, period: if self.fog.payload.is_empty() { 0 } else { now_tick - self.fog.tick } },
            None if self.fog.period > 0 && now_tick >= self.fog.tick + self.fog.period => self.fog.period = 0,
            None => {}
        }
        self.note("sight", weight, size(coder));
        // Which of the last tick's rows are said again: found in order, by kind, subject and name.
        let mut taken = vec![false; given.rows.len()];
        let mut from = 0;
        let mut now: Vec<Row> = Vec::with_capacity(rows.len());
        let left = passed(self.last.as_ref().map_or(0, |last| last.replica_tick));
        let hud_step = hud::step(rows.iter().filter(|r| r.kind == FactKind::Hud as u32).map(|r| r.payload.as_slice()), left);
        for row in rows.drain(..) {
            if happens(row.kind, &row.payload) { continue; }
            while from < given.rows.len() && (given.rows[from].0, given.rows[from].1) < (row.kind, row.subject) { from += 1; }
            let found = (from..given.rows.len()).take_while(|at| (given.rows[*at].0, given.rows[*at].1) == (row.kind, row.subject))
                .find(|at| !taken[*at] && if row.kind == FactKind::Hud as u32 {
                    given.rows[*at].2.iter().take(12).eq(row.payload.iter().take(12))
                } else { name(row.kind, &given.rows[*at].2) == name(row.kind, &row.payload) });
            let next = if row.kind == FactKind::Hud as u32 {
                hud::predict(&row.payload, now_tick, hud_step)
            } else { row.next(left) };
            if !coder.bit(&mut c.same_row[context(row.kind)][usize::from(row.again)], found.is_none_or(|at| given.rows[at].2 != next)) {
                if let Some(at) = found { taken[at] = true; }
                now.push(Row { older: row.before, before: row.payload, payload: next, again: true, ..row });
                continue;
            }
            if coder.bit(&mut c.keep[context(row.kind)][usize::from(row.again)], found.is_none()) {
                if row.kind != FactKind::Hud as u32 {
                    self.recent.insert((row.kind, row.subject), (row.payload, row.before));
                }
                continue;
            }
            let want = found.map_or(&[][..], |at| { taken[at] = true; &given.rows[at].2 });
            let payload = match self.said(coder, c, row.kind, want) {
                Some(payload) => payload,
                None => { let payload = Self::payload(coder, c, row.kind, left, &row.payload, &row.before, want); self.say(row.kind, &payload); payload }
            };
            self.note_row("kept", row.kind, weight, size(coder));
            now.push(Row { older: row.before, before: row.payload, payload, again: true, ..row });
        }
        let new: Vec<_> = given.rows.iter().zip(&taken).filter(|(_, taken)| !**taken).map(|(row, _)| row).collect();
        let empty = Default::default();
        let mut last = 0;
        let (mut last_kind, mut last_at) = (0, 0);
        for place in 0..coder.count(&mut c.fresh, new.len() as u64).min(1 << 16) as usize {
            let (kind, subject, want) = new.get(place).copied().unwrap_or(&empty);
            let kind = coder.count(&mut c.kind, (*kind).into()) as u32;
            // One after the other in a kind go up in the order of units.
            let here = ids.binary_search(subject).unwrap_or_default();
            let subject = if kind == last_kind && !coder.bit(&mut c.onward[context(kind)], *subject == 0 || here < last_at || ids.get(here) != Some(subject)) {
                ids.get(last_at + coder.count(&mut c.step[context(kind)], here.saturating_sub(last_at) as u64) as usize).copied().unwrap_or_default()
            } else { Self::unit_name(coder, c, ids, heroes, &mut last, *subject) };
            (last_kind, last_at) = (kind, ids.binary_search(&subject).unwrap_or_default());
            if let Some(payload) = self.said(coder, c, kind, want) {
                self.note_row("same", kind, weight, size(coder));
                now.push(Row { kind, subject, before: payload.clone(), older: Vec::new(), payload, again: false });
                continue;
            }
            let (held, before) = self.recent.get(&(kind, subject)).cloned().or_else(|| self.recent.range((kind, 0)..(kind + 1, 0)).next_back().map(|(_, (held, _))| (held.clone(), Vec::new()))).unwrap_or_default();
            let payload = Self::payload(coder, c, kind, left, &held, &before, want);
            self.say(kind, &payload);
            self.note_row("new", kind, weight, size(coder));
            now.push(Row { kind, subject, payload, before: held, older: Vec::new(), again: false });
        }
        now.sort_by_key(|row| (row.kind, row.subject));
        out.rows = now.iter().map(|row| (row.kind, row.subject, row.payload.clone())).collect();
        *rows = now;
        for place in 0..coder.count(&mut c.effects, given.effects.len() as u64).min(1 << 16) as usize {
            let (kind, subject, want) = given.effects.get(place).unwrap_or(&empty);
            let kind = coder.count(&mut c.kind, (*kind).into()) as u32;
            let subject = Self::unit_name(coder, c, ids, heroes, &mut last, *subject);
            let key = (kind | 1 << 31, 0);
            let held = self.recent.get(&key).map(|row| row.0.clone()).unwrap_or_default();
            let payload = Self::payload(coder, c, kind, left, &held, &[], want);
            self.recent.insert(key, (payload.clone(), Vec::new()));
            out.effects.push((kind, subject, payload));
        }
        self.note("effects", weight, size(coder));
        out
    }

    /// The frames both ends have of these ticks; the model is then at their end.
    fn rebuild(&mut self, batch: Batch, start: &BTreeMap<u64, [i64; 2]>) -> Vec<TeamTickFrame> {
        let ticks = batch.ticks.len();
        let mut frames: Vec<TeamTickFrame> = Vec::with_capacity(ticks);
        for tick in &batch.ticks {
            let mut frame = tick.shell.clone().unwrap_or_default();
            if tick.checkpoint.is_some() { frame.post_step.get_or_insert_with(Default::default).hash_checkpoint = tick.checkpoint.clone(); }
            let mut step = Step { accepted_inputs: tick.inputs.clone(), ..Step::default() };
            step.public_events.extend(tick.rows.iter().map(|(kind, subject, payload)| TeamPublicEvent { event_kind: *kind, subject: (*subject != 0).then_some(ReplicaEntityId { value: *subject }), sanitized_payload: payload.clone(), stable_sub_index: 0 }));
            step.public_events.extend(tick.fog.iter().map(|payload| TeamPublicEvent { event_kind: FOG, subject: None, sanitized_payload: payload.clone(), stable_sub_index: 0 }));
            step.external_effects.extend(tick.effects.iter().map(|(kind, subject, payload)| SanitizedExternalEffect { effect_kind: *kind, visible_target: (*subject != 0).then_some(ReplicaEntityId { value: *subject }), sanitized_payload: payload.clone(), stable_sub_index: 0 }));
            frame.pre_step = Some(PreStep { transitions: tick.odd.clone() });
            frame.step = Some(step);
            frames.push(frame);
        }
        let mut since = BTreeMap::new();
        let mut births = BTreeMap::<usize, u32>::new();
        for (at, mut reveal) in batch.born {
            let Some(frame) = frames.get_mut(at) else { continue };
            reveal.effective_tick = frame.replica_tick;
            let order = births.entry(at).or_default();
            reveal.stable_sub_index = *order;
            *order += 1;
            since.insert(place(&reveal.replica_entity_id), at);
            frame.pre_step.as_mut().unwrap().transitions.push(Transition { transition: Some(T::Reveal(reveal)) });
        }
        let subject = |id: u64| Some(ReplicaEntityId { value: id });
        let mut gone = Vec::new();
        for (id, change) in &batch.changes {
            // The health before these ticks, walked again as it changed.
            let Some(unit) = self.units.get(id) else { continue };
            let mut body = Unit { hp: change.body.0[0], most: change.body.0[1], property: change.body.1.clone(), ..Unit::default() };
            for moment in &change.moments {
                let Some(step) = frames.get_mut(moment.at).and_then(|frame| frame.step.as_mut()) else { continue };
                if let Some([hp, most]) = moment.vitals {
                    [body.hp, body.most] = [hp, most];
                    step.public_events.push(TeamPublicEvent { event_kind: VITALS, subject: subject(*id), sanitized_payload: [hp.to_le_bytes(), most.to_le_bytes()].concat(), stable_sub_index: 0 });
                }
                if let Some(rest) = &moment.rest { body.property.resize(40, 0); body.property[16..].copy_from_slice(rest); }
                for amount in &moment.amounts {
                    step.external_effects.push(SanitizedExternalEffect { effect_kind: HIT, visible_target: subject(*id), sanitized_payload: body.hit_payload(*amount), stable_sub_index: 0 });
                }
            }
            for (at, bytes) in &change.attacks {
                if let Some(step) = frames.get_mut(*at).and_then(|frame| frame.step.as_mut()) {
                    step.public_events.push(TeamPublicEvent { event_kind: ATTACK, subject: subject(*id), sanitized_payload: bytes.clone(), stable_sub_index: 0 });
                }
            }
            if let Some((at, reason)) = change.gone {
                gone.push(*id);
                if let Some(frame) = frames.get_mut(at) {
                    let tick = frame.replica_tick;
                    frame.pre_step.as_mut().unwrap().transitions.push(Transition { transition: Some(T::Forget(ForgetEntity { replica_entity_id: subject(*id),
                        disclosure_epoch: Some(DisclosureEpoch { value: unit.epoch }), effective_tick: tick, retire_reason: reason, stable_sub_index: 0 })) });
                }
            }
        }
        for (id, unit) in self.units.iter_mut().filter(|(_, unit)| !unit.hero) {
            let first = since.get(id).copied().unwrap_or_default();
            let until = batch.changes.get(id).and_then(|change| change.gone).map_or(ticks, |(at, _)| at.min(ticks));
            let from = start.get(id).copied().unwrap_or(unit.at);
            let many = (ticks - first.min(ticks)) as i64;
            let path = batch.paths.get(id);
            if path.is_none() && unit.step == [0; 2] { continue; }
            let foreseen = [from[0] + unit.step[0] * many, from[1] + unit.step[1] * many];
            let end = path.map_or(foreseen, |path| [foreseen[0] + path.off[0] * GRID, foreseen[1] + path.off[1] * GRID]);
            let mut facing = unit.facing;
            for at in first..until {
                let done = (at - first) as i64 + 1;
                let to = if path.is_none() { [unit.at[0] + unit.step[0], unit.at[1] + unit.step[1]] }
                    else { [from[0] + (end[0] - from[0]) * done / many, from[1] + (end[1] - from[1]) * done / many] };
                let before = (unit.at, facing);
                if path.is_some_and(|_| end != from) { facing = angle([end[0] - from[0], end[1] - from[1]]); }
                if let Some(look) = path.and_then(|path| path.facing).filter(|_| at + 1 == ticks || end == from) { facing = look as i32 * 128; }
                unit.at = to;
                if (unit.at, facing) != before {
                    let mut payload = [to[0].to_le_bytes(), to[1].to_le_bytes()].concat();
                    payload.extend(facing.to_le_bytes());
                    frames[at].step.as_mut().unwrap().public_events.push(TeamPublicEvent { event_kind: MOVE, subject: subject(*id), sanitized_payload: payload, stable_sub_index: 0 });
                }
            }
            unit.facing = facing;
            if let Some(path) = path { unit.step = if path.goes_on && many > 0 { [(end[0] - from[0]) / many, (end[1] - from[1]) / many] } else { [0; 2] }; }
        }
        for id in gone { self.units.remove(&id); self.truth.remove(&id); }
        for transition in batch.ticks.iter().flat_map(|tick| &tick.odd) {
            match &transition.transition {
                Some(T::Reveal(row)) => { self.units.insert(place(&row.replica_entity_id), Unit::new(row)); }
                Some(T::Hide(HideEntity { replica_entity_id, .. }) | T::Forget(ForgetEntity { replica_entity_id, .. })) => { self.units.remove(&place(replica_entity_id)); self.truth.remove(&place(replica_entity_id)); }
                _ => {}
            }
        }
        frames.iter_mut().for_each(settle);
        frames
    }

    pub fn study(&mut self) -> Weights { self.weights.replace(Weights::new()).unwrap_or_default() }

    /// The last tick this model tells of.
    pub fn tick(&self) -> u64 { self.last.as_ref().map_or(0, |last| last.replica_tick) }

    /// How many of `frames` one packet can tell: a unit told anew right after it was gone waits for the next.
    pub fn fit(&self, frames: &[TeamTickFrame]) -> usize {
        let mut born = BTreeSet::new();
        for (at, frame) in frames.iter().enumerate().take(MOST_TICKS) {
            for transition in frame.pre_step.iter().flat_map(|pre| &pre.transitions) {
                let Some(T::Reveal(reveal)) = &transition.transition else { continue };
                let id = place(&reveal.replica_entity_id);
                if at > 0 && (self.units.contains_key(&id) || born.contains(&id)) { return at; }
                born.insert(id);
            }
        }
        frames.len().min(MOST_TICKS)
    }

    /// The next `ticks` when nothing new happens. Neither end learns from them, so the sender may let
    /// them pass in silence ([`Self::send`]'s `silent`).
    pub fn foretell(&mut self, ticks: usize) -> Vec<TeamTickFrame> {
        let mut frames = Vec::with_capacity(ticks);
        while frames.len() < ticks {
            let some = (ticks - frames.len()).min(MOST_TICKS);
            let start = self.places();
            let have = self.code(&mut Silent, &Batch::default(), some, |_| 0, Allowance { bytes: 0, miss: 1 });
            frames.extend(self.rebuild(have, &start));
        }
        frames
    }

    /// The whole model, for one who joins the stream after its last packet.
    pub fn save(&self) -> Vec<u8> {
        let mut writer = Writer::default();
        self.clone().whole(&mut writer);
        writer.finish()
    }

    pub fn load(bytes: &[u8]) -> Option<Self> {
        let mut reader = Reader::new(bytes);
        let mut link = Self::default();
        link.whole(&mut reader);
        (!reader.exhausted() && link.last.as_ref().is_some_and(|f| f.foretold_wrongly.is_empty())).then_some(link)
    }

    /// The same walk over the model for the one who tells it and the one who hears it.
    fn whole<C: Coder>(&mut self, coder: &mut C) {
        fn list<C: Coder, T: Default + Clone>(coder: &mut C, size: &mut Count, list: &mut Vec<T>, mut each: impl FnMut(&mut C, &mut T)) {
            let many = coder.count(size, list.len() as u64).min(1 << 20) as usize;
            if C::READS { list.clear(); }
            for at in 0..many {
                if C::READS {
                    // A made-up count ends with the bytes, not with the memory.
                    if coder.over() { return; }
                    list.push(T::default());
                }
                each(coder, &mut list[at]);
            }
        }
        coder.learned(&mut *Box::<Contexts>::default(), &mut **self.contexts.get_or_insert_default());
        let mut names = Count::default();
        let (mut size, mut bytes, mut number, mut flag) = (Count::default(), Bytes::default(), Number::default(), Bit::default());
        let mut last = self.last.as_ref().map(Message::encode_to_vec).unwrap_or_default();
        last = coder.bytes(&mut bytes, &last);
        self.last = TeamTickFrame::decode(&last[..]).ok();
        let mut runs: Vec<u8> = self.runs.iter().map(|run| u8::from(*run)).collect();
        runs = coder.bytes(&mut bytes, &runs);
        self.runs = runs.iter().map(|run| *run == 1).collect();
        let mut units: Vec<(u64, Unit)> = std::mem::take(&mut self.units).into_iter().collect();
        let mut before = Unit::default();
        list(coder, &mut size, &mut units, |coder, (id, unit)| {
            *id = coder.count(&mut names, *id);
            unit.hero = coder.bit(&mut flag, unit.hero);
            unit.told = coder.bit(&mut flag, unit.told);
            unit.attack.armed = coder.bit(&mut flag, unit.attack.armed);
            unit.property = coder.bytes(&mut bytes, &unit.property);
            unit.attack.bytes = coder.bytes(&mut bytes, &unit.attack.bytes);
            for (value, was) in [(&mut unit.epoch, before.epoch), (&mut unit.attack.tick, before.attack.tick), (&mut unit.attack.period, before.attack.period), (&mut unit.hit, before.hit)] {
                *value = was.wrapping_add(coder.number(&mut number, value.wrapping_sub(was) as i64) as u64);
            }
            for value in [&mut unit.hp, &mut unit.most, &mut unit.amount].into_iter().chain(&mut unit.at).chain(&mut unit.step) { *value = coder.number(&mut number, *value); }
            unit.facing = coder.number(&mut number, unit.facing.into()) as i32;
            before = unit.clone();
        });
        self.units = units.into_iter().collect();
        list(coder, &mut size, &mut self.rows, |coder, row| {
            row.kind = coder.plain(32, row.kind.into()) as u32;
            row.subject = coder.count(&mut names, row.subject);
            for part in [&mut row.payload, &mut row.before, &mut row.older] { *part = coder.bytes(&mut bytes, part); }
            row.again = coder.bit(&mut flag, row.again);
        });
        let mut recent: Vec<((u32, u64), (Vec<u8>, Vec<u8>))> = std::mem::take(&mut self.recent).into_iter().collect();
        list(coder, &mut size, &mut recent, |coder, ((kind, subject), (now, before))| {
            *kind = coder.plain(32, (*kind).into()) as u32;
            *subject = coder.count(&mut names, *subject);
            *now = coder.bytes(&mut bytes, now);
            *before = coder.bytes(&mut bytes, before);
        });
        self.recent = recent.into_iter().collect();
        let mut common: Vec<(u32, Vec<Vec<u8>>)> = std::mem::take(&mut self.common).into_iter().collect();
        let mut many = Count::default();
        list(coder, &mut size, &mut common, |coder, (kind, said)| {
            *kind = coder.plain(32, (*kind).into()) as u32;
            list(coder, &mut many, said, |coder, payload| *payload = coder.bytes(&mut bytes, payload));
        });
        self.common = common.into_iter().collect();
        list(coder, &mut size, &mut self.amounts, |coder, amount| *amount = coder.number(&mut number, *amount));
        self.fog.payload = coder.bytes(&mut bytes, &self.fog.payload);
        for value in [&mut self.fog.tick, &mut self.fog.period, &mut self.born] { *value = coder.plain(64, *value); }
        list(coder, &mut size, &mut self.molds, |coder, mold| list(coder, &mut many, mold, |coder, (schema, held)| {
            *schema = coder.plain(32, (*schema).into()) as u32;
            *held = coder.bytes(&mut bytes, held);
        }));
    }

    /// Whether a tick tells of a hero more than that it walks on: an order taken, a cast, a blow, a death.
    pub fn news(&self, frame: &TeamTickFrame) -> bool {
        let hero = |id: &Option<ReplicaEntityId>| self.units.get(&place(id)).is_some_and(|unit| unit.hero);
        frame.pre_step.iter().flat_map(|pre| &pre.transitions).any(|transition| match &transition.transition {
            Some(T::Reveal(row)) => Unit::new(row).hero,
            Some(T::Forget(row)) => hero(&row.replica_entity_id),
            _ => true,
        }) || frame.step.as_ref().is_some_and(|step| !step.accepted_inputs.is_empty()
            || step.external_effects.iter().any(|effect| hero(&effect.visible_target))
            || step.public_events.iter().any(|event| matches!(event.event_kind, VITALS | ATTACK | ABILITY | CUE) && (event.subject.is_none() || hero(&event.subject))))
    }

    /// Lets `frames` pass in silence: they are as foretold.
    fn pass(&mut self, frames: &[TeamTickFrame]) {
        self.digest(frames);
        self.foretell(frames.len());
    }

    fn places(&self) -> BTreeMap<u64, [i64; 2]> { self.units.iter().filter(|(_, unit)| !unit.hero).map(|(id, unit)| (*id, unit.at)).collect() }

    /// A check of the model, for a receiver to know that its own is the same.
    fn check(&self) -> u64 {
        let mut sum = self.units.len() as u64;
        let mut mix = |value: u64| sum = (sum.rotate_left(23) ^ value).wrapping_mul(0x9e37_79b9_7f4a_7c15);
        for (id, unit) in &self.units { for value in [*id, unit.epoch, unit.hp as u64, unit.at[0] as u64, unit.at[1] as u64, unit.step[0] as u64, unit.step[1] as u64] { mix(value); } }
        for row in &self.rows { mix(u64::from(row.kind) << 32 ^ row.subject); for part in row.payload.chunks(8) { let mut word = [0; 8]; word[..part.len()].copy_from_slice(part); mix(u64::from_le_bytes(word)); } }
        sum ^ sum >> 32
    }

    /// Tells `frames` (at most [`Self::fit`]) and returns the packet with the frames the receivers will have.
    /// `silent` is how many ticks before them passed untold.
    pub fn send(&mut self, silent: u64, frames: &[TeamTickFrame], allowance: Allowance) -> (Vec<u8>, Vec<TeamTickFrame>) {
        let mut writer = Writer::default();
        writer.plain(8, self.tick().wrapping_sub(silent) & 255);
        let contexts = self.contexts.get_or_insert_default();
        writer.count(&mut contexts.header, silent);
        writer.count(&mut contexts.header, frames.len() as u64);
        // Checked with every state hash.
        let checked = frames.iter().any(|frame| frame.post_step.as_ref().is_some_and(|post| post.hash_checkpoint.is_some()));
        let check = if checked { self.check() } else { 0 };
        if writer.bit(&mut self.contexts.get_or_insert_default().checked, checked) { writer.plain(32, check & 0xffff_ffff); }
        let batch = self.digest(frames);
        let start = self.places();
        let have = self.code(&mut writer, &batch, frames.len(), Writer::size, allowance);
        (writer.finish(), self.rebuild(have, &start))
    }

    /// The ticks of a packet: how many passed in silence before it, and the frames, those first.
    /// `None`: the bytes are none a sender made for this model, which is of no more use then.
    pub fn receive(&mut self, bytes: &[u8]) -> Option<(usize, Vec<TeamTickFrame>)> {
        self.receive_bounded(bytes, None)
    }

    fn receive_bounded(&mut self, bytes: &[u8], max_total: Option<usize>) -> Option<(usize, Vec<TeamTickFrame>)> {
        let mut reader = Reader::new(bytes);
        if reader.plain(8, 0) != self.tick() & 255 { return None; }
        let contexts = self.contexts.get_or_insert_default();
        let silent = usize::try_from(reader.count(&mut contexts.header, 0)).ok().filter(|silent| *silent < 1 << 20)?;
        let ticks = usize::try_from(reader.count(&mut contexts.header, 0)).ok().filter(|ticks| *ticks <= MOST_TICKS)?;
        if let Some(limit) = max_total {
            if ticks == 0 || silent.checked_add(ticks)? > limit { return None; }
        }
        let check = reader.bit(&mut contexts.checked, false).then(|| reader.plain(32, 0));
        let mut frames = self.foretell(silent);
        if check.is_some_and(|check| check != self.check() & 0xffff_ffff) { return None; }
        let start = self.places();
        let have = self.code(&mut reader, &Batch::default(), ticks, |_| 0, Allowance { bytes: 0, miss: 1 });
        // The shell is remote protobuf, not a locally merged correction.
        if reader.exhausted() || have.ticks.iter().any(|tick| tick.shell.as_ref().is_some_and(|s| !s.foretold_wrongly.is_empty())) {
            return None;
        }
        frames.extend(self.rebuild(have, &start));
        if frames.iter().any(|f| !f.foretold_wrongly.is_empty()) { return None; }
        Some((silent, frames))
    }
}
