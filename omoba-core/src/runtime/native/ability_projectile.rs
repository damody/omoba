//! Generic ability projectiles (G-1): linear or homing flight, authored by Lua
//! effects or Rust scripts through the closed `add_stat_buff` envelope.
//!
//! Lifecycle:
//! 1. Launch: a cast emits `AddBuff { target: caster, buff_id: BUFF, payload: {KEY: ..} }`.
//!    Cast admission and serial settlement both run [`admitted`]; [`launch`]
//!    creates a position-only entity plus private state in [`AbilityProjectiles`].
//! 2. Flight: `tick::ability_projectile_tick` advances every projectile one fixed
//!    step (BTreeMap order) and emits `Outcome::AbilityProjectileStep`.
//! 3. Hits: [`settle_step`] runs at serial settlement against the current world,
//!    after earlier damage of the same tick. Candidates are ordered by first
//!    contact time, then canonical entity identity; each target is hit once.
//!
//! Allegiance and kill credit are captured at launch, so a projectile whose
//! caster dies keeps its original team unless `caster_death = expire`.
//!
//! Bounce chain (homing only, optional `bounce` row in the payload, E163): after
//! each hit the same projectile re-locks a random other live hostile hero or
//! basic unit within `radius` of the unit it just hit that the owner's team can
//! see (only the unit just hit is excluded), until `hits` hits in total. The
//! random pick is deterministic (master seed, tick, projectile identity).
//!
//! Optional payload rows (absent = previous behaviour), added by helpers so the
//! closed `Spec` literal every script builds stays unchanged:
//! - `dodgeable` (homing, [`with_dodgeable`]): a [`dodge`] of the locked unit
//!   retires the flight without settling (Dota `ProjectileDodge`).
//! - `end_radius` (linear, [`with_end_radius`]): the hit radius grows linearly
//!   with the distance flown, from `radius` to `end_radius` (frontal cone).
//! - `dot_interval` (with `dot`, [`with_dot_interval`]): the on-hit DoT settles
//!   `rate × interval` once per interval instead of continuously.
//! - `hit_stack` (any, [`with_hit_stack`]): each hit asks the host to apply the
//!   stacking rule carried by the named caster buff (see `hit_stack`), only if
//!   the caster still has that buff when the hit settles.
//! - `healing_reduction` (any, [`with_healing_reduction`]): each hit grants the
//!   shared healing reduction (strongest multiplier, longest time; E184).
//! - `vision` (any, [`with_vision`]): the flight gives the caster's team plain sight of
//!   that radius around itself while it lasts (原作 ProvidesVision / VisionRadius; E185),
//!   a following `reveal_zone` that closes with the projectile.
//! - `on_hit` (any, [`with_on_hit`]): each hit schedules the owning ability's
//!   `on_scheduled(step)` on the owner with the authored captures plus the unit hit and the
//!   impact point (scheduled_effect, due on the next script dispatch; v3 `projectile.on_hit`).
use omoba_content_model::ControlEffectKind;
use omoba_sim::{Fixed64, Vec2};
use omb_script_abi::types::{DamageKind, DamageProfile};
use serde_json::{json, Value};
use specs::{Builder, Entity, Join, World, WorldExt};
use std::collections::{BTreeMap, BTreeSet};

use super::comp::*;

pub const KEY: &str = "__ability_projectile_v1";
pub const BUFF: &str = "ability_projectile";
/// Live projectile caps. Launches beyond them are rejected at admission.
pub const MAX_LIVE: usize = 512;
pub const MAX_LIVE_PER_SOURCE: usize = 32;
pub const MAX_HITS: u16 = 64;
/// Longest linear flight. A map-crossing wave is authored that way (B08T_old 一刀．空牙 flies
/// 30000 at 3000, about ten seconds); the 30 s lifetime cap bounds the flight time anyway.
pub const MAX_LINEAR_DISTANCE: i32 = 60_000;
/// Bounce chains: at most this many hits in total, radius 1..=MAX_BOUNCE_RADIUS.
pub const MAX_BOUNCE_HITS: u16 = 16;
pub const MAX_BOUNCE_RADIUS: i32 = 2_000;
/// Optional launch delay (`delay` row in the payload): the projectile is
/// created at the launch point and direction now, but waits this long before
/// its flight (and lifetime) starts; it cannot hit while waiting. Source B04T
/// fires its extra bullets 0.05 / 0.1 s after the attack (B04.lua:199-210).
pub const MAX_LAUNCH_DELAY: Fixed64 = Fixed64::ONE;
/// Disclosed-render kind for `DemoRenderState::kind` (0 other, 1 hero, 2 unit,
/// 3 neutral, 4 summon).
pub const RENDER_KIND: u8 = 5;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Motion {
    /// Flies the full `distance` toward the aim point, even if the point is nearer.
    Linear { aim: Vec2 },
    /// Tracks one exact entity life; only that entity can be hit.
    Homing { target_id: u32, target_generation: u32 },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum WallPolicy { Pass, Stop }
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TargetLostPolicy {
    Expire,
    LastPosition,
    /// Homing only (`retarget_on_death`): when the locked target dies or is
    /// gone, lock the nearest live hostile non-building unit within this radius
    /// of the projectile (canonical id breaks ties); none left: expire.
    Retarget(Fixed64),
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CasterDeathPolicy { Continue, Expire }

#[derive(Clone, Debug, PartialEq)]
pub struct Spec {
    pub source_id: u32,
    pub source_generation: u32,
    /// Authored ability id; also the public presentation identity.
    pub ability: String,
    pub motion: Motion,
    pub speed: Fixed64,
    pub radius: Fixed64,
    /// Linear travel distance; zero for homing.
    pub distance: Fixed64,
    pub lifetime: Fixed64,
    /// 1 stops on the first hit; more pierces. Homing is always 1.
    pub max_hits: u16,
    pub wall: WallPolicy,
    pub target_lost: TargetLostPolicy,
    pub caster_death: CasterDeathPolicy,
    pub amount: Fixed64,
    pub kind: DamageKind,
    pub profile: u32,
    pub slow: Option<(Fixed64, Fixed64)>,
    pub control: Option<(ControlEffectKind, Fixed64)>,
    /// Damage over time each hit applies: (damage per second, duration), same
    /// kind as `amount`, through the generic periodic-damage buff.
    pub dot: Option<(Fixed64, Fixed64)>,
    /// Homing only: the locked target may be an enemy building.
    pub buildings: bool,
    /// Each hit displaces the target from (or toward) the owner:
    /// (mode, distance, duration), through the generic forced-motion buff.
    pub forced: Option<(super::forced_motion::Mode, Fixed64, Fixed64)>,
}

fn kind_name(kind: DamageKind) -> &'static str {
    match kind { DamageKind::Physical => "physical", DamageKind::Magical => "magical", DamageKind::Pure => "pure" }
}

fn supported(p: Vec2) -> bool {
    let max = omoba_sim::terrain::MAX_GEOMETRY_RAW as u64;
    p.x.raw().unsigned_abs() <= max && p.y.raw().unsigned_abs() <= max
}

impl Spec {
    pub fn valid(&self) -> bool {
        let ranged = |v: Fixed64, min: Fixed64, max: Fixed64| v >= min && v <= max;
        let motion = match self.motion {
            Motion::Linear { aim } => supported(aim)
                && ranged(self.distance, Fixed64::from_raw(1), Fixed64::from_i32(MAX_LINEAR_DISTANCE))
                && (1..=MAX_HITS).contains(&self.max_hits) && !self.buildings,
            Motion::Homing { target_id, target_generation } => target_id != u32::MAX
                && target_generation > 0 && target_generation <= i32::MAX as u32
                && self.distance == Fixed64::ZERO && self.max_hits == 1 && self.wall == WallPolicy::Pass,
        };
        let retarget = match (self.target_lost, self.motion) {
            (TargetLostPolicy::Retarget(radius), Motion::Homing { .. }) => ranged(radius, Fixed64::ONE, Fixed64::from_i32(2_000)),
            (TargetLostPolicy::Retarget(_), Motion::Linear { .. }) => false,
            _ => true,
        };
        motion && retarget && self.source_id != u32::MAX && self.source_generation > 0 && self.source_generation <= i32::MAX as u32
            && crate::runtime::encode_disclosed_presentation_identity(&self.ability).is_some()
            && ranged(self.speed, Fixed64::ONE, Fixed64::from_i32(20_000))
            && ranged(self.radius, Fixed64::ZERO, Fixed64::from_i32(1_000))
            && ranged(self.lifetime, Fixed64::from_raw(1), Fixed64::from_i32(30))
            && ranged(self.amount, Fixed64::ZERO, Fixed64::from_i32(1_000_000))
            && self.profile != 0 && DamageProfile::from_bits(self.profile).is_some()
            && self.slow.is_none_or(|(reduction, duration)| ranged(reduction, Fixed64::from_raw(1), Fixed64::ONE)
                && ranged(duration, Fixed64::from_raw(1), Fixed64::from_i32(60)))
            && self.control.is_none_or(|(_, duration)| ranged(duration, Fixed64::from_raw(1), Fixed64::from_i32(60)))
            && self.dot.is_none_or(|(rate, duration)| ranged(rate, Fixed64::from_raw(1), Fixed64::from_i32(1_000_000))
                && ranged(duration, Fixed64::from_raw(1), Fixed64::from_i32(60)))
            && self.forced.is_none_or(|(_, distance, duration)| ranged(distance, Fixed64::from_raw(1), Fixed64::from_i32(super::forced_motion::MAX_DISTANCE))
                && super::forced_motion::valid_duration(duration))
    }

    /// Strict JSON envelope. Every numeric field is a raw Fixed64 integer.
    pub fn payload(&self) -> Value {
        let mut row = json!({
            "source_id": self.source_id, "source_generation": self.source_generation,
            "ability": self.ability, "speed": self.speed.raw(), "radius": self.radius.raw(),
            "distance": self.distance.raw(), "lifetime": self.lifetime.raw(), "max_hits": self.max_hits,
            "wall": match self.wall { WallPolicy::Pass => "pass", WallPolicy::Stop => "stop" },
            "target_lost": match self.target_lost { TargetLostPolicy::Expire => "expire", TargetLostPolicy::LastPosition => "last_position",
                TargetLostPolicy::Retarget(_) => "retarget" },
            "caster_death": match self.caster_death { CasterDeathPolicy::Continue => "continue", CasterDeathPolicy::Expire => "expire" },
            "amount": self.amount.raw(), "kind": kind_name(self.kind), "profile": self.profile,
        });
        match self.motion {
            Motion::Linear { aim } => { row["linear"] = json!({"x": aim.x.raw(), "y": aim.y.raw()}); }
            Motion::Homing { target_id, target_generation } => {
                row["homing"] = json!({"target_id": target_id, "target_generation": target_generation});
            }
        }
        if let Some((reduction, duration)) = self.slow {
            row["slow"] = json!({"reduction": reduction.raw(), "duration": duration.raw()});
        }
        if let Some((control, duration)) = self.control {
            row["control"] = json!({"kind": control.as_str(), "duration": duration.raw()});
        }
        if let Some((rate, duration)) = self.dot {
            row["dot"] = json!({"rate": rate.raw(), "duration": duration.raw()});
        }
        // Canonical: present only when true.
        if let Some((mode, distance, duration)) = self.forced {
            row["forced"] = json!({"mode": mode.as_str(), "distance": distance.raw(), "duration": duration.raw()});
        }
        if self.buildings { row["buildings"] = json!(true); }
        if let TargetLostPolicy::Retarget(radius) = self.target_lost { row["retarget_radius"] = json!(radius.raw()); }
        json!({ (KEY): row })
    }

    pub fn from_payload(buff_id: &str, duration: Fixed64, payload: &Value) -> Option<Self> {
        if buff_id != BUFF || payload.as_object()?.len() != 1 { return None; }
        let row = payload.get(KEY)?.as_object()?;
        let optional = ["slow", "control", "dot", "buildings", "forced", "retarget_radius", "bounce",
            "dodgeable", "only", "end_radius", "dot_interval", "hit_stack", "delay", "healing_reduction", "vision", "on_hit", "start", "on_end", "cue"].iter().filter(|key| row.contains_key(**key)).count();
        if row.len() != 15 + optional { return None; }
        let raw = |name: &str| row.get(name)?.as_i64().map(Fixed64::from_raw);
        let id = |value: &Value, name: &str| value.get(name)?.as_u64().and_then(|v| u32::try_from(v).ok());
        let text = |name: &str| row.get(name)?.as_str();
        let motion = match (row.get("linear"), row.get("homing")) {
            (Some(linear), None) if linear.as_object()?.len() == 2 => Motion::Linear {
                aim: Vec2::new(Fixed64::from_raw(linear.get("x")?.as_i64()?), Fixed64::from_raw(linear.get("y")?.as_i64()?)) },
            (None, Some(homing)) if homing.as_object()?.len() == 2 => Motion::Homing {
                target_id: id(homing, "target_id")?, target_generation: id(homing, "target_generation")? },
            _ => return None,
        };
        let slow = match row.get("slow") {
            None => None,
            Some(slow) if slow.as_object()?.len() == 2 => Some((Fixed64::from_raw(slow.get("reduction")?.as_i64()?),
                Fixed64::from_raw(slow.get("duration")?.as_i64()?))),
            _ => return None,
        };
        let control = match row.get("control") {
            None => None,
            Some(control) if control.as_object()?.len() == 2 => Some((match control.get("kind")?.as_str()? {
                "stun" => ControlEffectKind::Stun, "root" => ControlEffectKind::Root, "silence" => ControlEffectKind::Silence,
                _ => return None }, Fixed64::from_raw(control.get("duration")?.as_i64()?))),
            _ => return None,
        };
        let dot = match row.get("dot") {
            None => None,
            Some(dot) if dot.as_object()?.len() == 2 => Some((Fixed64::from_raw(dot.get("rate")?.as_i64()?),
                Fixed64::from_raw(dot.get("duration")?.as_i64()?))),
            _ => return None,
        };
        let buildings = match row.get("buildings") { None => false, Some(Value::Bool(true)) => true, _ => return None };
        let forced = match row.get("forced") {
            None => None,
            Some(forced) if forced.as_object()?.len() == 3 => Some((super::forced_motion::Mode::parse(forced.get("mode")?.as_str()?)?,
                Fixed64::from_raw(forced.get("distance")?.as_i64()?), Fixed64::from_raw(forced.get("duration")?.as_i64()?))),
            _ => return None,
        };
        let spec = Self {
            source_id: u32::try_from(row.get("source_id")?.as_u64()?).ok()?,
            source_generation: u32::try_from(row.get("source_generation")?.as_u64()?).ok()?,
            ability: text("ability")?.to_owned(), motion,
            speed: raw("speed")?, radius: raw("radius")?, distance: raw("distance")?, lifetime: raw("lifetime")?,
            max_hits: u16::try_from(row.get("max_hits")?.as_u64()?).ok()?,
            wall: match text("wall")? { "pass" => WallPolicy::Pass, "stop" => WallPolicy::Stop, _ => return None },
            target_lost: match (text("target_lost")?, row.get("retarget_radius")) {
                ("expire", None) => TargetLostPolicy::Expire,
                ("last_position", None) => TargetLostPolicy::LastPosition,
                ("retarget", Some(radius)) => TargetLostPolicy::Retarget(Fixed64::from_raw(radius.as_i64()?)),
                _ => return None },
            caster_death: match text("caster_death")? { "continue" => CasterDeathPolicy::Continue,
                "expire" => CasterDeathPolicy::Expire, _ => return None },
            amount: raw("amount")?,
            kind: match text("kind")? { "physical" => DamageKind::Physical, "magical" => DamageKind::Magical,
                "pure" => DamageKind::Pure, _ => return None },
            profile: u32::try_from(row.get("profile")?.as_u64()?).ok()?,
            slow, control, dot, buildings, forced,
        };
        // The buff duration is the authored lifetime; a mismatch is ambiguous.
        if row.contains_key("bounce") && bounce_of(payload).is_none() { return None; }
        if row.contains_key("dodgeable") && !dodgeable_of(payload) { return None; }
        if row.contains_key("only") && only_of(payload).is_none() { return None; }
        if row.contains_key("end_radius") && end_radius_of(payload).is_none() { return None; }
        if row.contains_key("dot_interval") && dot_interval_of(payload).is_none() { return None; }
        if row.contains_key("hit_stack") && hit_stack_of(payload).is_none() { return None; }
        if row.contains_key("delay") && delay_of(payload) == Fixed64::ZERO { return None; }
        if row.contains_key("healing_reduction") && healing_reduction_of(payload).is_none() { return None; }
        if row.contains_key("vision") && vision_of(payload).is_none() { return None; }
        if row.contains_key("on_hit") && on_hit_of(payload).is_none() { return None; }
        if row.contains_key("start") && start_of(payload).is_none() { return None; }
        if row.contains_key("on_end") && on_end_of(payload).is_none() { return None; }
        if row.contains_key("cue") && cue_of(payload).is_none() { return None; }
        (spec.valid() && duration == spec.lifetime).then_some(spec)
    }
}

/// Adds a bounce chain to a homing payload: `hits` hits in total, re-locking
/// within `radius` of each unit hit.
pub fn with_bounce(mut payload: Value, hits: u16, radius: Fixed64) -> Value {
    if let Some(row) = payload.get_mut(KEY).and_then(Value::as_object_mut) {
        row.insert("bounce".into(), json!({"hits": hits, "radius": radius.raw()}));
    }
    payload
}

/// The payload's bounce chain as (hits in total, radius); None when absent or invalid.
pub fn bounce_of(payload: &Value) -> Option<(u16, Fixed64)> {
    let row = payload.get(KEY)?.as_object()?;
    if row.get("homing").is_none() { return None; }
    let bounce = row.get("bounce")?.as_object()?;
    if bounce.len() != 2 { return None; }
    let hits = u16::try_from(bounce.get("hits")?.as_u64()?).ok()?;
    let radius = Fixed64::from_raw(bounce.get("radius")?.as_i64()?);
    ((2..=MAX_BOUNCE_HITS).contains(&hits) && radius >= Fixed64::ONE && radius <= Fixed64::from_i32(MAX_BOUNCE_RADIUS))
        .then_some((hits, radius))
}

fn with_row(mut payload: Value, key: &str, value: Value) -> Value {
    if let Some(row) = payload.get_mut(KEY).and_then(Value::as_object_mut) { row.insert(key.into(), value); }
    payload
}

/// Each hit schedules `template` (scheduled_effect) on the owner, with the unit hit and the
/// impact point appended to its captures; at most `MAX_ARGS - 2` authored captures.
pub fn with_on_hit(payload: Value, template: &super::scheduled_effect::Spec) -> Value {
    with_row(payload, "on_hit", template.payload()[super::scheduled_effect::KEY].clone())
}

/// When the flight retires, schedules `template` once on the owner with its end point appended
/// (v3 `projectile.on_end`); at most `MAX_ARGS - 1` authored captures.
pub fn with_on_end(payload: Value, template: &super::scheduled_effect::Spec) -> Value {
    with_row(payload, "on_end", template.payload()[super::scheduled_effect::KEY].clone())
}

/// The on-end schedule template of a payload, if valid.
pub fn on_end_of(payload: &Value) -> Option<super::scheduled_effect::Spec> {
    use super::scheduled_effect as se;
    let row = payload.get(KEY)?.as_object()?.get("on_end")?.clone();
    let probe = row.as_object()?;
    let id = format!("{}{}:{}:{}", se::PREFIX, probe.get("ability")?.as_str()?, probe.get("instance")?.as_u64()?, probe.get("step")?.as_u64()?);
    let spec = se::Spec::from_buff(&id, &serde_json::json!({ (se::KEY): row }))?;
    (spec.args.len() + 1 <= se::MAX_ARGS).then_some(spec)
}

/// The on-hit schedule template of a payload, if valid.
pub fn on_hit_of(payload: &Value) -> Option<super::scheduled_effect::Spec> {
    use super::scheduled_effect as se;
    let row = payload.get(KEY)?.as_object()?.get("on_hit")?.clone();
    let probe = row.as_object()?;
    let id = format!("{}{}:{}:{}", se::PREFIX, probe.get("ability")?.as_str()?, probe.get("instance")?.as_u64()?, probe.get("step")?.as_u64()?);
    let spec = se::Spec::from_buff(&id, &serde_json::json!({ (se::KEY): row }))?;
    (spec.args.len() + 2 <= se::MAX_ARGS).then_some(spec)
}

/// Marks a homing payload dodgeable: [`dodge`] of the locked unit retires it.
pub fn with_dodgeable(payload: Value) -> Value { with_row(payload, "dodgeable", json!(true)) }

/// E586 (v3 `team = "any"` with `where = "it == unit"`, B24R): a linear flight hits only `unit`,
/// whatever its team.
pub fn with_only(payload: Value, id: u32, generation: u32) -> Value {
    with_row(payload, "only", json!([id, generation]))
}

/// The one unit a linear flight hits ([`with_only`]); `None` for any other payload.
pub fn only_of(payload: &Value) -> Option<Entity> {
    let row = payload.get(KEY)?;
    row.get("linear")?;
    let unit = row.get("only")?.as_array().filter(|unit| unit.len() == 2)?;
    let (id, gen) = (u32::try_from(unit[0].as_u64()?).ok()?, i32::try_from(unit[1].as_u64()?).ok().filter(|gen| *gen > 0)?);
    Some(Entity::new(id, specs::world::Generation::new(gen)))
}

/// Whether the payload is a dodgeable homing flight (canonical: present only when true).
pub fn dodgeable_of(payload: &Value) -> bool {
    payload.get(KEY).and_then(Value::as_object)
        .is_some_and(|row| row.get("homing").is_some() && row.get("dodgeable") == Some(&Value::Bool(true)))
}

/// Linear widening: the hit radius grows from `radius` to `end` over the flight distance.
pub fn with_end_radius(payload: Value, end: Fixed64) -> Value { with_row(payload, "end_radius", json!(end.raw())) }

/// The linear payload's end radius; None when absent or invalid (0..=1000, linear only).
pub fn end_radius_of(payload: &Value) -> Option<Fixed64> {
    let row = payload.get(KEY)?.as_object()?;
    if row.get("linear").is_none() { return None; }
    let end = Fixed64::from_raw(row.get("end_radius")?.as_i64()?);
    (end >= Fixed64::ZERO && end <= Fixed64::from_i32(1_000)).then_some(end)
}

/// Discrete DoT: the on-hit `dot` settles `rate × interval` once per interval.
pub fn with_dot_interval(payload: Value, interval: Fixed64) -> Value { with_row(payload, "dot_interval", json!(interval.raw())) }

/// The payload's DoT interval; None when absent, without `dot`, or outside 1 raw..=60 s.
pub fn dot_interval_of(payload: &Value) -> Option<Fixed64> {
    let row = payload.get(KEY)?.as_object()?;
    if row.get("dot").is_none() { return None; }
    let interval = Fixed64::from_raw(row.get("dot_interval")?.as_i64()?);
    (interval >= Fixed64::from_raw(1) && interval <= Fixed64::from_i32(60)).then_some(interval)
}

/// Each hit applies the stacking rule carried by the caster's `caster_buff`
/// (`hit_stack::RULE_KEY`), if the caster still has it when the hit settles.
pub fn with_hit_stack(payload: Value, caster_buff: &str) -> Value { with_row(payload, "hit_stack", json!(caster_buff)) }

/// The caster buff id a hit's stacking rule comes from; None when absent or invalid.
pub fn hit_stack_of(payload: &Value) -> Option<String> {
    let id = payload.get(KEY)?.as_object()?.get("hit_stack")?.as_str()?;
    super::hit_stack::valid_buff_id(id).then(|| id.to_owned())
}

/// Each hit grants healing reduction: heal received × `multiplier` (0 <= m < 1) for `duration` (<= 60 s).
pub fn with_healing_reduction(payload: Value, multiplier: Fixed64, duration: Fixed64) -> Value {
    with_row(payload, "healing_reduction", json!({"multiplier": multiplier.raw(), "duration": duration.raw()}))
}

/// The payload's on-hit healing reduction; None when absent or invalid.
pub fn healing_reduction_of(payload: &Value) -> Option<(Fixed64, Fixed64)> {
    let row = payload.get(KEY)?.as_object()?.get("healing_reduction")?.as_object()?;
    if row.len() != 2 { return None; }
    let multiplier = Fixed64::from_raw(row.get("multiplier")?.as_i64()?);
    let duration = Fixed64::from_raw(row.get("duration")?.as_i64()?);
    (multiplier >= Fixed64::ZERO && multiplier < Fixed64::ONE && duration > Fixed64::ZERO && duration <= Fixed64::from_i32(60))
        .then_some((multiplier, duration))
}

/// The flight gives its caster's team plain sight of `radius` (1..=reveal_zone::MAX_RADIUS) around itself.
pub fn with_vision(payload: Value, radius: Fixed64) -> Value { with_row(payload, "vision", json!(radius.raw())) }

/// The presentation cue that rides on the flight (its FNV-1a id, see `emit_launch`).
pub fn with_cue(payload: Value, cue: u64) -> Value { with_row(payload, "cue", json!(cue)) }

fn cue_of(payload: &Value) -> Option<u64> {
    payload.get(KEY)?.as_object()?.get("cue")?.as_u64().filter(|cue| *cue != 0)
}

/// The flight starts at `at` instead of at its caster (v3 `projectile.from` a point).
pub fn with_start(payload: Value, at: Vec2) -> Value { with_row(payload, "start", json!([at.x.raw(), at.y.raw()])) }

/// The payload's start point; None when absent or off the supported map.
pub fn start_of(payload: &Value) -> Option<Vec2> {
    let row = payload.get(KEY)?.as_object()?.get("start")?.as_array()?;
    if row.len() != 2 { return None; }
    let at = Vec2::new(Fixed64::from_raw(row[0].as_i64()?), Fixed64::from_raw(row[1].as_i64()?));
    supported(at).then_some(at)
}

/// The payload's flight vision radius; None when absent or out of range.
pub fn vision_of(payload: &Value) -> Option<Fixed64> {
    let radius = Fixed64::from_raw(payload.get(KEY)?.as_object()?.get("vision")?.as_i64()?);
    (radius > Fixed64::ZERO && radius <= Fixed64::from_i32(super::reveal_zone::MAX_RADIUS)).then_some(radius)
}

/// Dodge request: a script sends `add_stat_buff(unit, DODGE_BUFF, duration, dodge_payload(caster))`
/// for its caster or a unit of the caster's side; the host retires every dodgeable homing
/// ability projectile and every normal-attack projectile currently tracking that unit, without
/// settling them. Never stored.
pub const DODGE_KEY: &str = "__projectile_dodge_v1";
pub const DODGE_BUFF: &str = "__projectile_dodge";

pub fn dodge_payload(source_id: u32, source_generation: u32) -> Value {
    json!({ (DODGE_KEY): { "source_id": source_id, "source_generation": source_generation } })
}

/// The unit a dodge request is for: the buff's target, a live unit of the live sender's team —
/// the sender itself (`dodge_projectiles`) or another unit of its side, e.g. its illusion
/// (`dodge_projectiles.of`, E557). The payload names the sender.
pub fn dodge_admitted(world: &World, target: Entity, buff_id: &str, payload: &Value, expected_source: Option<Entity>) -> Option<Entity> {
    if buff_id != DODGE_BUFF || payload.as_object()?.len() != 1 { return None; }
    let row = payload.get(DODGE_KEY)?.as_object()?;
    if row.len() != 2 { return None; }
    let id = u32::try_from(row.get("source_id")?.as_u64()?).ok()?;
    let generation = u32::try_from(row.get("source_generation")?.as_u64()?).ok()?;
    let source = world.entities().entity(id);
    let live = |unit: Entity| world.entities().is_alive(unit)
        && world.read_storage::<CProperty>().get(unit).is_some_and(|p| p.hp > Fixed64::ZERO);
    let factions = world.read_storage::<Faction>();
    let same_side = source == target || factions.get(source).zip(factions.get(target)).is_some_and(|(a, b)| a.team_id == b.team_id);
    (generation > 0 && source.gen().id() as u32 == generation && live(source) && live(target) && same_side
        && expected_source.is_none_or(|expected| expected == source)).then_some(target)
}

/// Serial dodge. Returns the retired projectiles' Death outcomes in canonical order.
pub fn dodge(world: &mut World, target: Entity, buff_id: &str, payload: &Value) -> Vec<Outcome> {
    let Some(unit) = dodge_admitted(world, target, buff_id, payload, None) else { return Vec::new(); };
    let mut outcomes = Vec::new();
    // Ability projectiles: BTreeMap order.
    let retired: Vec<Entity> = world.try_fetch::<AbilityProjectiles>().map(|rows| rows.0.iter()
        .filter(|(_, state)| state.dodgeable && !state.target_lost && state.target == Some(unit)
            && matches!(state.spec.motion, Motion::Homing { .. }))
        .map(|(entity, _)| *entity).collect()).unwrap_or_default();
    for projectile in retired {
        world.write_resource::<AbilityProjectiles>().0.remove(&projectile);
        let pos = world.read_storage::<Pos>().get(projectile).map_or(Vec2::ZERO, |p| p.0);
        emit_fact(world, projectile, 1, crate::runtime::FactKind::Projectile,
            crate::runtime::ObservableFact::Projectile { source: crate::runtime::canonical_entity_id(projectile),
                target: None, effect_id: 0, active: false });
        outcomes.push(Outcome::Death { pos, ent: projectile });
    }
    // Normal-attack projectiles (Dota attack projectiles are dodgeable).
    let attacks: Vec<(Entity, Vec2, u16)> = {
        let origins = world.try_fetch::<ProjectileOrigins>();
        let entities = world.entities();
        let projectiles = world.read_storage::<Projectile>();
        let positions = world.read_storage::<Pos>();
        let mut rows: Vec<_> = (&entities, &projectiles, &positions).join()
            .filter(|(entity, projectile, _)| projectile.target == Some(unit) && projectile.time_left > Fixed64::ZERO
                && origins.as_ref().and_then(|o| o.0.get(entity)).is_some_and(|origin| origin.normal_attack))
            .map(|(entity, projectile, pos)| (entity, pos.0, projectile.kind_id)).collect();
        rows.sort_by_key(|(entity, _, _)| identity(*entity));
        rows
    };
    for (projectile, pos, kind_id) in attacks {
        if let Some(row) = world.write_storage::<Projectile>().get_mut(projectile) { row.time_left = Fixed64::ZERO; }
        let source = crate::runtime::canonical_entity_id(projectile);
        if let (Some(tick), Some(facts)) = (world.try_fetch::<Tick>().map(|t| t.0), world.try_fetch::<crate::runtime::ObservableFactBuffer>()) {
            let _ = facts.emit(crate::runtime::OrderedFact {
                key: crate::runtime::FactOrderingKey { tick, phase: crate::runtime::FactPhase::PostStep,
                    canonical_source_order: source, local_ordinal: 0, fact_kind: crate::runtime::FactKind::Projectile },
                audience: crate::runtime::FactAudience::VisibilityPolicy(
                    omb_script_abi::types::projection_policy_ids::PROJECTILE.into()),
                fact: crate::runtime::ObservableFact::Projectile { source, target: Some(crate::runtime::canonical_entity_id(unit)),
                    effect_id: u64::from(kind_id), active: false },
            });
        }
        outcomes.push(Outcome::Death { pos, ent: projectile });
    }
    outcomes
}

/// Adds a launch delay (raw Fixed64 seconds, 0 < delay <= [`MAX_LAUNCH_DELAY`]).
pub fn with_delay(mut payload: Value, delay: Fixed64) -> Value {
    if let Some(row) = payload.get_mut(KEY).and_then(Value::as_object_mut) {
        row.insert("delay".into(), json!(delay.raw()));
    }
    payload
}

/// The payload's launch delay; zero when absent or invalid.
pub fn delay_of(payload: &Value) -> Fixed64 {
    payload.get(KEY).and_then(|row| row.get("delay")).and_then(Value::as_i64).map(Fixed64::from_raw)
        .filter(|delay| *delay > Fixed64::ZERO && *delay <= MAX_LAUNCH_DELAY).unwrap_or(Fixed64::ZERO)
}

/// Authority-private in-flight state. Never disclosed; see [`disclosed_state`].
#[derive(Clone, Debug)]
pub struct State {
    pub spec: Spec,
    /// Presentation only: the cue attached to the flight when it launches.
    pub cue: Option<u64>,
    pub owner: Entity,
    pub faction: Faction,
    pub team: u32,
    pub origin: ProjectileOrigin,
    /// Linear endpoint, or the last known homing target position.
    pub end: Vec2,
    pub target: Option<Entity>,
    pub target_lost: bool,
    pub age: Fixed64,
    pub hits: BTreeSet<(u32, u32)>,
    /// Last committed step delta; public motion direction for presentation.
    pub heading: Vec2,
    /// Bounce chain: (hits left including the current flight, radius).
    pub bounce: Option<(u16, Fixed64)>,
    /// Payload extensions (see the module doc); fixed for the flight's life.
    pub dodgeable: bool,
    /// The one unit a linear flight hits, any team ([`with_only`]).
    pub only: Option<Entity>,
    pub end_radius: Option<Fixed64>,
    pub dot_interval: Option<Fixed64>,
    pub hit_stack: Option<String>,
    pub healing_reduction: Option<(Fixed64, Fixed64)>,
    /// The `on_hit` schedule template (scheduled_effect).
    pub on_hit: Option<super::scheduled_effect::Spec>,
    /// The `on_end` schedule template, due once when the flight retires.
    pub on_end: Option<super::scheduled_effect::Spec>,
    /// Launch delay still to wait before the first step (see [`MAX_LAUNCH_DELAY`]).
    pub delay_left: Fixed64,
}

impl State {
    /// Linear hit radius after `age`: `radius` widening to `end_radius` over the
    /// flight distance (exact i128 lerp on the distance flown, capped at the end).
    pub fn hit_radius(&self) -> Fixed64 {
        let (Some(end), Motion::Linear { .. }) = (self.end_radius, self.spec.motion) else { return self.spec.radius; };
        let distance = i128::from(self.spec.distance.raw().max(1));
        let flown = (i128::from(self.spec.speed.raw()) * i128::from(self.age.raw()) / 1024).clamp(0, distance);
        let start = i128::from(self.spec.radius.raw());
        Fixed64::from_raw((start + (i128::from(end.raw()) - start) * flown / distance) as i64)
    }
}

#[derive(Clone, Debug, Default)]
pub struct AbilityProjectiles(pub BTreeMap<Entity, State>);

impl AbilityProjectiles {
    /// Canonical authority state for the lockstep desync hash.
    pub fn hash_value(&self) -> Value {
        Value::Array(self.0.iter().map(|(entity, state)| {
            let mut row = json!({
                "entity": crate::runtime::canonical_entity_id(*entity), "spec": state.spec.payload(),
                "owner": crate::runtime::canonical_entity_id(state.owner), "faction": state.faction, "team": state.team,
                "origin": state.origin, "end": [state.end.x.raw(), state.end.y.raw()],
                "target": state.target.map(crate::runtime::canonical_entity_id), "target_lost": state.target_lost,
                "age": state.age.raw(), "hits": state.hits, "heading": [state.heading.x.raw(), state.heading.y.raw()],
                "bounce": state.bounce.map(|(hits, radius)| [i64::from(hits), radius.raw()]),
            });
            // Extensions join the hash only when set, so older flights hash as before.
            if state.dodgeable { row["dodgeable"] = json!(true); }
            if let Some(only) = state.only { row["only"] = json!(crate::runtime::canonical_entity_id(only)); }
            if let Some(end) = state.end_radius { row["end_radius"] = json!(end.raw()); }
            if let Some(interval) = state.dot_interval { row["dot_interval"] = json!(interval.raw()); }
            if let Some(buff) = &state.hit_stack { row["hit_stack"] = json!(buff); }
            if let Some(on_hit) = &state.on_hit { row["on_hit"] = on_hit.payload(); }
            if let Some(on_end) = &state.on_end { row["on_end"] = on_end.payload(); }
            row["delay_left"] = json!(state.delay_left.raw());
            row
        }).collect())
    }
    fn per_source(&self, owner: Entity) -> usize { self.0.values().filter(|state| state.owner == owner).count() }
}

fn attackable(world: &World, target: Entity) -> bool {
    world.try_fetch::<crate::runtime::MobaMatch>().is_none_or(|state| state.current_match_target_attackable(target))
}

/// A live, hostile, non-building unit that ability projectiles may hit.
/// A living, placed, attackable body of any team (an `only` flight's one unit, E586).
fn reachable_body(world: &World, target: Entity, removed: &[Entity]) -> bool {
    world.entities().is_alive(target) && !removed.contains(&target)
        && world.read_storage::<CProperty>().get(target).is_some_and(|p| p.hp > Fixed64::ZERO)
        && world.read_storage::<Pos>().get(target).is_some() && attackable(world, target)
}

fn hittable(world: &World, faction: &Faction, target: Entity, removed: &[Entity], buildings: bool) -> bool {
    world.entities().is_alive(target) && !removed.contains(&target)
        && world.read_storage::<CProperty>().get(target).is_some_and(|p| p.hp > Fixed64::ZERO)
        && (buildings || world.read_storage::<IsBuilding>().get(target).is_none())
        && world.read_storage::<Pos>().get(target).is_some()
        && world.read_storage::<Faction>().get(target).is_some_and(|other| faction.is_hostile_to(other))
        && attackable(world, target)
}

/// Launch admission shared by cast settlement and the final serial launch.
pub fn admitted(world: &World, target: Entity, buff_id: &str, duration: Fixed64, payload: &Value,
    expected_source: Option<Entity>) -> Option<Spec> {
    let mut spec = Spec::from_payload(buff_id, duration, payload)?;
    let entities = world.entities();
    let source = entities.entity(spec.source_id);
    if source.gen().id() as u32 != spec.source_generation || source != target || !entities.is_alive(source)
        || expected_source.is_some_and(|expected| expected != source) { return None; }
    if world.read_storage::<CProperty>().get(source).is_none_or(|p| p.hp <= Fixed64::ZERO) { return None; }
    let faction = world.read_storage::<Faction>().get(source).cloned()?;
    let origin = start_of(payload).or_else(|| world.read_storage::<Pos>().get(source).map(|p| p.0)).filter(|p| supported(*p))?;
    if let Some(live) = world.try_fetch::<AbilityProjectiles>() {
        if live.0.len() >= MAX_LIVE || live.per_source(source) >= MAX_LIVE_PER_SOURCE { return None; }
    }
    match spec.motion {
        Motion::Linear { aim } => {
            // Aimed at the very spot it starts from: no direction of its own, so straight ahead.
            if aim == origin {
                let facing = world.read_storage::<Facing>().get(source)?.0;
                let ahead = Vec2::new(omoba_sim::trig::cos(facing), omoba_sim::trig::sin(facing)) * Fixed64::from_i32(100);
                spec.motion = Motion::Linear { aim: origin + ahead };
            }
            Some(spec)
        }
        Motion::Homing { target_id, target_generation } => {
            let victim = entities.entity(target_id);
            (victim.gen().id() as u32 == target_generation && victim != source
                && hittable(world, &faction, victim, &[], spec.buildings)).then_some(spec)
        }
    }
}

/// Point at exactly `distance` from `origin` toward `aim`, never clamped to `aim`.
fn extended_endpoint(origin: Vec2, aim: Vec2, distance: Fixed64) -> Option<Vec2> {
    if !supported(origin) || !supported(aim) || origin == aim || distance <= Fixed64::ZERO { return None; }
    let (dx, dy) = (i128::from((aim - origin).x.raw()), i128::from((aim - origin).y.raw()));
    let squared = (dx * dx + dy * dy) as u128;
    let floor = squared.isqrt();
    let length = (if floor * floor == squared { floor } else { floor + 1 }) as i128;
    let component = |raw: i128| Fixed64::from_raw((raw * i128::from(distance.raw()) / length) as i64);
    let end = origin + Vec2::new(component(dx), component(dy));
    supported(end).then_some(end)
}

/// Serial launch. Returns the new projectile entity.
/// Fog: a visible tracking flight toward an enemy the caster's team cannot see
/// would reveal its position. Such a launch is dropped silently at serial
/// settlement; the rest of an admitted multi-target cast still applies.
fn homing_target_disclosed(world: &World, faction: &Faction, motion: Motion) -> bool {
    let Motion::Homing { target_id, target_generation } = motion else { return true; };
    let visibility = world.try_fetch::<crate::runtime::TeamVisibilityRuntime>();
    super::combat_acquisition::DisclosureContext::resolve(
        world.try_fetch::<super::cast_windup::FormalCastRules>().is_some(),
        world.try_fetch::<crate::runtime::MobaMatch>().is_some(),
        visibility.as_deref())
        .allows(Some(faction), crate::runtime::selective::CanonicalEntityKey { id: target_id, generation: target_generation })
}

pub fn launch(world: &mut World, target: Entity, buff_id: &str, duration: Fixed64, payload: &Value) -> Option<Entity> {
    let spec = admitted(world, target, buff_id, duration, payload, None)?;
    let source = target;
    if !homing_target_disclosed(world, world.read_storage::<Faction>().get(source)?, spec.motion) { return None; }
    let from = match start_of(payload) { Some(at) => at, None => world.read_storage::<Pos>().get(source)?.0 };
    let faction = world.read_storage::<Faction>().get(source).cloned()?;
    let mut origin = super::moba_match::capture_projectile_origin(world, source)?;
    origin.script = None;
    let (end, victim) = match spec.motion {
        Motion::Linear { aim } => (extended_endpoint(from, aim, spec.distance)?, None),
        Motion::Homing { target_id, .. } => {
            let victim = world.entities().entity(target_id);
            (world.read_storage::<Pos>().get(victim)?.0, Some(victim))
        }
    };
    let team = faction.team_id.max(0) as u32;
    let lifetime = spec.lifetime;
    let entity = world.create_entity()
        .with(Pos(from))
        .with(ReplicationScope { kind: ReplicationScopeKind::OwnerTeam, owner_team: Some(team) })
        .build();
    if world.try_fetch::<AbilityProjectiles>().is_none() { world.insert(AbilityProjectiles::default()); }
    world.write_resource::<AbilityProjectiles>().0.insert(entity, State {
        spec, owner: source, faction, team, origin, end, target: victim, target_lost: false,
        age: Fixed64::ZERO, hits: BTreeSet::new(), heading: Vec2::ZERO,
        bounce: bounce_of(payload),
        dodgeable: dodgeable_of(payload), only: only_of(payload), end_radius: end_radius_of(payload),
        dot_interval: dot_interval_of(payload), hit_stack: hit_stack_of(payload),
        delay_left: delay_of(payload), healing_reduction: healing_reduction_of(payload), on_hit: on_hit_of(payload),
        on_end: on_end_of(payload), cue: cue_of(payload),
    });
    // Flight vision: the team sees around the projectile until it retires (the zone follows
    // the entity and closes when it is removed; the duration only bounds it).
    if let Some(radius) = vision_of(payload) {
        let lasting = (lifetime + delay_of(payload)).min(Fixed64::from_i32(super::reveal_zone::MAX_DURATION));
        super::reveal_zone::open_following(world, team, entity, radius, lasting);
    }
    Some(entity)
}

/// Contact fraction (Q32) to a point on the segment.
fn point_at(from: Vec2, to: Vec2, q32: u64) -> Vec2 {
    let lerp = |a: Fixed64, b: Fixed64| Fixed64::from_raw(a.raw() + ((i128::from(b.raw() - a.raw()) * i128::from(q32)) >> 32) as i64);
    Vec2::new(lerp(from.x, to.x), lerp(from.y, to.y))
}

fn identity(entity: Entity) -> (u32, u32) { (entity.id(), entity.gen().id() as u32) }

fn emit_fact(world: &World, projectile: Entity, ordinal: u32, kind: crate::runtime::FactKind, fact: crate::runtime::ObservableFact) {
    let Some(tick) = world.try_fetch::<Tick>().map(|tick| tick.0) else { return; };
    let Some(facts) = world.try_fetch::<crate::runtime::ObservableFactBuffer>() else { return; };
    let _ = facts.emit(crate::runtime::OrderedFact {
        key: crate::runtime::FactOrderingKey {
            tick, phase: crate::runtime::FactPhase::PostStep,
            canonical_source_order: crate::runtime::canonical_entity_id(projectile),
            local_ordinal: ordinal, fact_kind: kind,
        },
        audience: crate::runtime::FactAudience::VisibilityPolicy(
            omb_script_abi::types::projection_policy_ids::PROJECTILE.into()),
        fact,
    });
}

/// A flight's cue ordinal starts here: above the tick's scripted cue range, and unique to the flight.
pub const FLIGHT_CUE_ORDINAL_BASE: u32 = super::game_processor::CUE_FACT_ORDINAL_BASE + 1024;

/// Public launch fact, emitted after a successful [`launch`].
pub fn emit_launch(world: &World, projectile: Entity) {
    let Some(row) = world.try_fetch::<AbilityProjectiles>().and_then(|rows| rows.0.get(&projectile).map(|s| (s.owner, s.target, s.cue))) else { return; };
    emit_fact(world, projectile, 0, crate::runtime::FactKind::Projectile, crate::runtime::ObservableFact::Projectile {
        source: crate::runtime::canonical_entity_id(row.0), target: row.1.map(crate::runtime::canonical_entity_id),
        effect_id: 0, active: true });
    // The flight's own effect rides on its entity and ends with it.
    if let Some(cue) = row.2.filter(|_| super::game_processor::publishes_cues(world)) {
        let ordinal = FLIGHT_CUE_ORDINAL_BASE + (projectile.id() & 0xFFFF);
        emit_fact(world, projectile, ordinal, crate::runtime::FactKind::Cue, crate::runtime::ObservableFact::Cue {
            cue, source: Some(crate::runtime::canonical_entity_id(row.0)),
            at_unit: Some(crate::runtime::canonical_entity_id(projectile)), at_point: (0, 0),
            to_unit: None, to_point: None, radius_raw: 0, duration_raw: 0 });
    }
}

/// Serial hit resolution for one fixed step. Returns child outcomes in order:
/// per hit (damage, slow, control), then the projectile's own Death.
pub fn settle_step(world: &mut World, projectile: Entity, from: Vec2, to: Vec2, arrival: bool, terminal: bool,
    removed: &[Entity]) -> Vec<Outcome> {

    let mut writes = HitWrites::default();
    let children = settle_recording(world, projectile, from, to, arrival, terminal, removed, &mut writes);
    writes.flush(world);
    children
}

const HIT_WINDOW: usize = 32;
type Contacts = Vec<(u64, Entity)>;

/// Only the private, per-flight hit set can wait. Damage, credit, impact facts
/// and child insertion stay in the processor's original order. No other step
/// may read a flight whose previous contacts have not yet been committed.
#[derive(Default)]
pub(super) struct HitWrites {
    // Steps arrive in flight order. Split on an inversion instead of sorting.
    rows: [Option<(Entity, Contacts)>; HIT_WINDOW],
    len: usize,
    scan: FlightScan,
}

// Only consecutive flight steps share geometry. Keep join order for equal sort keys.
#[derive(Default)]
struct FlightScan {
    faction: Option<Faction>,
    ready: bool,
    bodies: Vec<(Entity, Vec2, Fixed64)>,
    contacts: Contacts,
}

impl FlightScan {
    fn recycle(&mut self, mut contacts: Contacts) {
        if contacts.capacity() > self.contacts.capacity() {
            contacts.clear();
            self.contacts = contacts;
        }
    }
}

impl HitWrites {
    pub(super) fn before(&mut self, world: &World, outcome: &Outcome) {
        // Even raw damage breaks the scan run, independently of the history barrier.
        if !matches!(outcome, Outcome::AbilityProjectileStep { .. }) {
            self.scan.faction = None;
            self.scan.ready = false;
        }
        if self.len == 0 { return; }
        let last = self.rows[self.len - 1].as_ref().unwrap().0;
        match outcome {
            Outcome::AbilityProjectileStep { projectile, .. }
                if self.len < HIT_WINDOW && *projectile > last => {}
            // This conversion and its damage handler never inspect flight history.
            Outcome::RawDamage { origin: Some(_), .. } => {}
            _ => self.flush(world),
        }
    }

    pub(super) fn flush(&mut self, world: &World) {
        use rayon::prelude::*;
        if self.len == 0 { return; }
        let rows = &mut self.rows[..std::mem::take(&mut self.len)];
        let mut flights = world.write_resource::<AbilityProjectiles>();
        let pool = (rows.len() > 1).then(|| world.try_fetch::<crate::runtime::OwnedEcsPool>()).flatten();
        let Some(pool) = pool.filter(|p| p.0.current_num_threads() > 1) else {
            for slot in rows {
                let (id, contacts) = slot.take().unwrap();
                let row = flights.0.get_mut(&id).expect("active linear flight");
                row.hits.extend(contacts.iter().map(|(_, target)| identity(*target)));
                self.scan.recycle(contacts);
            }
            return;
        };
        let first = rows[0].as_ref().unwrap().0;
        let last = rows.last().unwrap().as_ref().unwrap().0;
        let mut writes = [const { None }; HIT_WINDOW];
        let mut count = 0;
        // range_mut proves disjointness, even when two flights hit the same body.
        for (id, row) in flights.0.range_mut(first..=last) {
            if rows[count].as_ref().unwrap().0 == *id {
                writes[count] = Some((&mut row.hits, rows[count].take().unwrap().1));
                count += 1;
                if count == rows.len() { break; }
            }
        }
        assert_eq!(count, rows.len(), "flight removed across a history barrier");
        pool.0.install(|| {
            writes[..count].par_iter_mut().for_each(|slot| {
                let (history, contacts) = slot.take().unwrap();
                history.extend(contacts.into_iter().map(|(_, target)| identity(target)));
            });
        });
    }
}


pub(super) fn settle_recording(world: &mut World, projectile: Entity, from: Vec2, to: Vec2,
    arrival: bool, terminal: bool, removed: &[Entity], writes: &mut HitWrites) -> Vec<Outcome> {

    let Some(flights) = world.try_fetch::<AbilityProjectiles>() else { return Vec::new() };
    let Some(state) = flights.0.get(&projectile) else {
        return Vec::new();
    };
    let remaining = usize::from(state.spec.max_hits).saturating_sub(state.hits.len());
    let mut hits: Vec<(u64, Entity)> = Vec::new();
    match (state.spec.motion, state.target) {
        (Motion::Homing { .. }, Some(target)) if arrival && !state.target_lost => {
            if hittable(world, &state.faction, target, removed, state.spec.buildings) && !state.hits.contains(&identity(target)) {
                hits.push((1 << 32, target));
            }
        }
        (Motion::Linear { .. }, _) if remaining > 0 => {
            let entities = world.entities();
            let positions = world.read_storage::<Pos>();
            let radii = world.read_storage::<CollisionRadius>();
            // Widening flights test this step at the radius reached by its end.
            let radius = state.hit_radius();
            let _scan = crate::runtime::span_probe::tally("flight.scan");
            let factions = world.read_storage::<Faction>();
            let scan = &mut writes.scan;
            let mut rows = std::mem::take(&mut scan.contacts);
            let extra = |target| radii.get(target).map_or(Fixed64::ZERO, |r| r.0.max(Fixed64::ZERO));
            let mut contact = |target: Entity, pos: Vec2, body_radius: Fixed64| {
                if target == state.owner { return; }
                let reach = radius + body_radius;
                // Most candidates miss. Avoid a tree lookup for them.
                if let Some(time) = omoba_sim::terrain::swept_circle_contact_q32(pos, from, to, reach) {
                    if !state.hits.contains(&identity(target)) { rows.push((time, target)); }
                }
            };
            if let Some(target) = state.only {
                if let Some(pos) = positions.get(target)
                    .filter(|_| entities.is_alive(target) && factions.get(target).is_some()) {
                    contact(target, pos.0, extra(target));
                }
            } else {
                let repeated = scan.faction.as_ref().is_some_and(|f|
                    f.team_id == state.faction.team_id && f.faction_id == state.faction.faction_id);
                if repeated && scan.ready {
                    for &(target, pos, r) in &scan.bodies { contact(target, pos, r); }
                } else {
                    // Single shots never allocate a snapshot. Materialize on the second pass.
                    scan.bodies.clear();
                    for (target, pos, other) in (&entities, &positions, &factions).join() {
                        if !state.faction.is_hostile_to(other) { continue; }
                        let r = extra(target);
                        if repeated { scan.bodies.push((target, pos.0, r)); }
                        contact(target, pos.0, r);
                    }
                    scan.ready = repeated;
                    scan.faction = Some(state.faction.clone());
                }
            }
            drop((entities, positions, radii, factions));
            drop(_scan);
            rows.retain(|(_, target)| if state.only.is_some() { reachable_body(world, *target, removed) }
                else { hittable(world, &state.faction, *target, removed, false) });
            // Units it reaches at the same moment: never by entity id, which a team replica numbers
            // its own way (a flight that stops at the first unit hit another one there).
            let order = super::scripting::parallel_world_adapter::world_unit_order;
            rows.sort_by_cached_key(|(contact, target)| (*contact, order(world, state.faction.team_id, *target)));
            rows.truncate(remaining);
            if rows.is_empty() {
                scan.contacts = rows;
            } else {
                hits = rows;
            }
        }
        _ => {}
    }
    // No effects or history update on an uneventful step. An arrival or a
    // spent flight still retires even when its last step missed.
    let homing_resolved = matches!(state.spec.motion, Motion::Homing { .. }) && arrival;
    if hits.is_empty() && !terminal && remaining > 0 && !homing_resolved {
        return Vec::new();
    }
    let zero = Fixed64::ZERO;
    let (phys, magi, real) = match state.spec.kind {
        DamageKind::Physical => (state.spec.amount, zero, zero),
        DamageKind::Magical => (zero, state.spec.amount, zero),
        DamageKind::Pure => (zero, zero, state.spec.amount),
    };
    let caster = omb_script_abi::types::EntityHandle { id: state.owner.id(), gen: state.owner.gen().id() as u32 };
    let mut outcomes = Vec::new();
    let mut last_contact = None;
    for (ordinal, (contact, target)) in hits.iter().enumerate() {
        let pos = world.read_storage::<Pos>().get(*target).map(|p| p.0).unwrap_or(to);
        // A flight that only carries its effects (generated `projectile` with `on_hit`) deals no damage row.
        if state.spec.amount > Fixed64::ZERO {
            if crate::runtime::native::damage_types::tells(world) {
                outcomes.push(Outcome::ScriptDamageTag { ability: state.spec.ability.clone(), path: String::new() });
            }
            outcomes.push(Outcome::RawDamage { pos, phys, magi, real, source: state.owner, target: *target,
                damage_profile: state.spec.profile, origin: Some(state.origin.clone()) });
        }
        if let Some((reduction, duration)) = state.spec.slow {
            outcomes.push(Outcome::AddBuff { target: *target,
                buff_id: omb_script_abi::buff_ids::generic_slow_buff_id(&state.spec.ability, caster), duration,
                payload: json!({"move_speed_bonus": -reduction.raw(), "__aggregation_family": "generic_ability_slow"}).into() });
        }
        if let Some((control, duration)) = state.spec.control {
            outcomes.push(Outcome::AddBuff { target: *target, buff_id: control.as_str().to_owned(), duration,
                payload: Value::Null.into() });
        }
        if let Some((rate, duration)) = state.spec.dot {
            // Same identity and payload as the declarative DoT, so stacking and
            // refresh rules are the existing periodic-damage ones.
            outcomes.push(Outcome::AddBuff { target: *target,
                buff_id: omb_script_abi::buff_ids::generic_dot_buff_id(&state.spec.ability, caster), duration,
                payload: {
                    let mut payload = crate::runtime::ability_runtime::periodic_damage::PeriodicDamageSpec::payload(rate, caster, state.spec.kind);
                    // A spell flight's DoT is the same ability's damage (E188, e.g. A34R).
                    if state.spec.profile & DamageProfile::SPELL.bits() != 0 {
                        payload = crate::runtime::ability_runtime::periodic_damage::PeriodicDamageSpec::with_spell(payload);
                    }
                    match state.dot_interval {
                        Some(interval) => crate::runtime::ability_runtime::periodic_damage::PeriodicDamageSpec::with_interval(payload, interval).into(),
                        None => payload.into(),
                    }
                } });
        }
        if let Some(caster_buff) = &state.hit_stack {
            // Decided at hit settlement: the caster must still carry the rule buff.
            if world.read_resource::<crate::runtime::BuffStore>().has(state.owner, caster_buff) {
                outcomes.push(Outcome::AddBuff { target: *target, buff_id: super::hit_stack::APPLY_BUFF.to_owned(),
                    duration: Fixed64::ONE, payload: super::hit_stack::apply_payload(caster.id, caster.gen, caster_buff).into() });
            }
        }
        if let Some(template) = &state.on_hit {
            // One schedule per hit, due on the next dispatch: captures + the unit hit + the impact
            // point. The instance mixes in this flight's hit count so hits never share a row.
            use super::scheduled_effect as se;
            let mut args = template.args.clone();
            args.push(omb_script_abi::types::ScheduleArg { kind: se::ARG_UNIT, num: Fixed64::ZERO,
                unit: omb_script_abi::types::EntityHandle { id: target.id(), gen: target.gen().id() as u32 }, point: Vec2::ZERO });
            args.push(omb_script_abi::types::ScheduleArg { kind: se::ARG_POINT, num: Fixed64::ZERO,
                unit: omb_script_abi::types::EntityHandle::INVALID, point: pos });
            let instance = template.instance.wrapping_mul(64).wrapping_add((state.hits.len() + ordinal) as u32);
            let spec = se::Spec { instance, args, ..template.clone() };
            outcomes.push(Outcome::AddBuff { target: state.owner, buff_id: spec.buff_id(), duration: se::GRACE, payload: spec.payload().into() });
        }
        if let Some((multiplier, duration)) = state.healing_reduction {
            // BuffStore merges it (and keeps it off a magic-immune unit) like every other grant.
            world.write_resource::<crate::runtime::BuffStore>().grant_healing_reduction(*target, multiplier, duration);
        }
        if let Some((mode, distance, duration)) = state.spec.forced {
            // The hit already proved contact; range only bounds the owner link.
            let spec = super::forced_motion::Spec { to: None, source_id: state.owner.id(), source_generation: state.owner.gen().id() as u32,
                mode, distance, cast_range: Fixed64::from_i32(10_000) };
            outcomes.push(Outcome::AddBuff { target: *target, buff_id: super::forced_motion::BUFF.to_owned(), duration,
                payload: spec.payload().into() });
        }
        emit_fact(world, projectile, ordinal as u32 + 1, crate::runtime::FactKind::ProjectileImpact,
            crate::runtime::ObservableFact::ProjectileImpact { target: crate::runtime::canonical_entity_id(*target) });
        last_contact = Some(*contact);
    }
    let spent = state.hits.len() + hits.len() >= usize::from(state.spec.max_hits);
    // Bounce chain: the same projectile re-locks the next unit instead of retiring.
    let next = match (state.bounce, hits.first()) {
        (Some((left, radius)), Some((_, hit))) if left > 1 => next_bounce(world, state, projectile, *hit, radius, removed),
        _ => None,
    };
    if let (Some((next, at)), Some((left, radius))) = (next, state.bounce) {
        drop(flights);
        let mut rows = world.write_resource::<AbilityProjectiles>();
        if let Some(row) = rows.0.get_mut(&projectile) {
            row.spec.motion = Motion::Homing { target_id: next.id(), target_generation: next.gen().id() as u32 };
            row.target = Some(next);
            row.end = at;
            row.target_lost = false;
            row.age = Fixed64::ZERO;
            row.bounce = Some((left - 1, radius));
        }
        return outcomes;
    }
    let end_pos = match (spent, last_contact) {
        (true, Some(contact)) if matches!(state.spec.motion, Motion::Linear { .. }) => point_at(from, to, contact),
        _ => to,
    };
    let done = terminal || spent || homing_resolved;

    if !done && !hits.is_empty() && state.bounce.is_none()
        && matches!(state.spec.motion, Motion::Linear { .. }) {
        // Move the already ordered contacts. The next step for this exact
        // generation must pass the processor's read barrier first.
        writes.rows[writes.len] = Some((projectile, hits));
        writes.len += 1;
        return outcomes;
    }

    drop(flights);
    let retired = {
        let mut rows = world.write_resource::<AbilityProjectiles>();
        if done {
            rows.0.remove(&projectile)
        } else {
            if let Some(row) = rows.0.get_mut(&projectile) {
                row.hits.extend(hits.iter().map(|(_, target)| identity(*target)));
            }
            None
        }
    };
    if let Some(state) = retired {
        // Retirement can write Pos before the queued Death reaches before().
        writes.scan.faction = None;
        writes.scan.ready = false;
        if let Some(template) = &state.on_end {
            // Once, captures + where the flight ended. A round after the last hit's on_hit, whose
            // state writes settle with its round (E661: on_end read a hit's mark as unset and sent
            // another bolt, C11W and C11T split at every hit).
            use super::scheduled_effect as se;
            let mut args = template.args.clone();
            args.push(omb_script_abi::types::ScheduleArg { kind: se::ARG_POINT, num: Fixed64::ZERO,
                unit: omb_script_abi::types::EntityHandle::INVALID, point: end_pos });
            let spec = se::Spec { instance: template.instance.wrapping_mul(64).wrapping_add(63), args, ..template.clone() };
            let dt = world.read_resource::<crate::comp::DeltaTime>().0;
            outcomes.push(Outcome::AddBuff { target: state.owner, buff_id: spec.buff_id(), duration: se::GRACE + dt, payload: spec.payload().into() });
        }
        if let Some(pos) = world.write_storage::<Pos>().get_mut(projectile) { pos.0 = end_pos; }
        emit_fact(world, projectile, hits.len() as u32 + 1, crate::runtime::FactKind::Projectile,
            crate::runtime::ObservableFact::Projectile { source: crate::runtime::canonical_entity_id(projectile),
                target: None, effect_id: 0, active: false });
        outcomes.push(Outcome::Death { pos: end_pos, ent: projectile });
    }
    // Deferred history owns its vector and returned above. These contacts are settled.
    writes.scan.recycle(hits);
    outcomes
}

/// The next unit of a bounce chain: a random live hostile non-building unit
/// within `radius` of `from_unit`, other than it, that the owner's team can see.
fn next_bounce(world: &World, state: &State, projectile: Entity, from_unit: Entity, radius: Fixed64, removed: &[Entity])
    -> Option<(Entity, Vec2)> {
    let at = world.read_storage::<Pos>().get(from_unit)?.0;
    let mut candidates: Vec<(Entity, Vec2)> = {
        let entities = world.entities();
        let positions = world.read_storage::<Pos>();
        (&entities, &positions).join()
            .filter(|(e, pos)| *e != from_unit && *e != state.owner
                && omoba_sim::terrain::point_in_swept_circle(pos.0, at, at, radius))
            .map(|(e, pos)| (e, pos.0)).collect()
    };
    candidates.retain(|(e, _)| hittable(world, &state.faction, *e, removed, false)
        && homing_target_disclosed(world, &state.faction, Motion::Homing { target_id: e.id(), target_generation: e.gen().id() as u32 }));
    if candidates.is_empty() { return None; }
    use super::scripting::parallel_world_adapter::{shared_unit_id, world_unit_order};
    candidates.sort_by_cached_key(|(e, _)| world_unit_order(world, state.faction.team_id, *e));
    let seed = world.try_fetch::<MasterSeed>().map_or(0, |seed| seed.0);
    let tick = world.try_fetch::<Tick>().map_or(0, |tick| tick.0);
    let roll = crate::runtime::tick_random_u64(seed, u64::from(tick),
        shared_unit_id(world, state.faction.team_id, from_unit).unwrap_or_else(|| crate::runtime::canonical_entity_id(projectile)));
    Some(candidates[(roll % candidates.len() as u64) as usize])
}

/// Schema for the public flight component. Version 2, 18 bytes, big endian:
/// version u8 (=2), motion u8 (1 linear, 2 homing), speed raw i64, radius raw i64.
/// Immutable for the projectile's life: team replicas cannot predict
/// authority-private flight, so per-step motion reaches them only as public
/// `Movement` facts (position). Direction is derived from those positions.
/// Never carries the homing target. v1 (34 bytes, mutable heading) is rejected.
pub const DISCLOSED_SCHEMA_ID: u32 = 0x464f4718;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct DisclosedFlight { pub motion: u8, pub speed_raw: i64, pub radius_raw: i64 }

pub fn disclosed_state(state: &State) -> DisclosedFlight {
    DisclosedFlight {
        motion: match state.spec.motion { Motion::Linear { .. } => 1, Motion::Homing { .. } => 2 },
        speed_raw: state.spec.speed.raw(), radius_raw: state.spec.radius.raw(),
    }
}

pub fn encode_disclosed_flight(flight: DisclosedFlight) -> Vec<u8> {
    let mut bytes = vec![2, flight.motion];
    for value in [flight.speed_raw, flight.radius_raw] {
        bytes.extend_from_slice(&value.to_be_bytes());
    }
    bytes
}

pub fn decode_disclosed_flight(bytes: &[u8]) -> Option<DisclosedFlight> {
    if bytes.len() != 18 || bytes[0] != 2 || !(1..=2).contains(&bytes[1]) { return None; }
    let read = |index: usize| i64::from_be_bytes(bytes[2 + index * 8..10 + index * 8].try_into().expect("bounded"));
    let flight = DisclosedFlight { motion: bytes[1], speed_raw: read(0), radius_raw: read(1) };
    (flight.speed_raw > 0 && flight.radius_raw >= 0).then_some(flight)
}

#[cfg(test)]
#[path = "ability_projectile_tests.rs"]
mod tests;

#[cfg(test)]
mod only_tests {
    use super::*;

    /// E586: a linear flight can name the one unit it hits; a homing flight or a malformed unit
    /// cannot, and the spec still admits the payload.
    #[test]
    fn a_linear_flight_names_the_one_unit_it_hits() {
        let linear = json!({ (KEY): { "linear": { "x": 0, "y": 0 } } });
        let marked = with_only(linear, 12, 3);
        assert_eq!(only_of(&marked), Some(Entity::new(12, specs::world::Generation::new(3))));
        assert_eq!(only_of(&with_only(json!({ (KEY): { "homing": {} } }), 12, 3)), None, "homing hits its target anyway");
        assert_eq!(only_of(&with_only(json!({ (KEY): { "linear": {} } }), 12, 0)), None, "no such generation");
    }
}
