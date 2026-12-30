//! Managed on_tower_tick only. The host owns the inbox, serials and mana.
use abi_stable::std_types::{RSlice, RSome, RString};
use omb_script_abi::{
    ext::{ExtArg, ExtValue},
    types::{DamageKind, DamageProfile, EntityHandle, Fixed64, Target},
    script::UnitScript,
    world::{GameWorldDyn, TowerCooldownAccessDyn},
};

const REQUEST: u32 = 29;
const REPLY: u32 = 30;
const CONTEXT: u32 = 31;
type Result<T> = std::result::Result<T, RString>;

#[derive(Debug)]
#[must_use]
pub enum Progress {
    Idle,
    Waiting,
    Rejected,
    Cancelled,
    PaidCancelled { order: u64 },
    Completed,
}

#[must_use]
pub enum Inbox {
    Empty,
    Waiting,
    Rejected,
    PaidCancelled { order: u64 },
    Accepted(RString),
}

fn valid_name(s: &str) -> bool {
    (1..=256).contains(&s.len())
}

// The host consumed the slot already. Never treat a malformed token as
// empty, or compare its order with a replacement action to grant a retry.
fn cancelled_order(token: &str) -> Result<u64> {
    token.strip_prefix("cancelled:")
        .filter(|s| (1..=20).contains(&s.len()) && s.bytes().all(|b| b.is_ascii_digit())
            && (s.len() == 1 || !s.starts_with('0')))
        .and_then(|s| s.parse::<u64>().ok())
        .ok_or_else(|| "invalid paid cancellation".into())
}

pub fn poll(world: &mut GameWorldDyn<'_>, slot: &str) -> Result<Inbox> {
    if !valid_name(slot) { return Err("invalid mana slot".into()); }
    let args = [ExtArg::Str(slot.into())];
    let args = RSlice::from_slice(&args);
    let context = match world.ext(CONTEXT, args).into_result()? {
        ExtValue::Str(s) => Some(s),
        ExtValue::None => None,
        _ => return Err("invalid mana context response".into()),
    };
    match world.ext(REPLY, args).into_result()? {
        ExtValue::None => Ok(if context.is_some() { Inbox::Waiting } else { Inbox::Empty }),
        ExtValue::Bool(false) => Ok(Inbox::Rejected),
        ExtValue::Str(token) if context.is_none() =>
            Ok(Inbox::PaidCancelled { order: cancelled_order(token.as_str())? }),
        ExtValue::Bool(true) => context.filter(|s| s.len() <= 4096)
            .map(Inbox::Accepted).ok_or_else(|| "missing or oversized mana context".into()),
        _ => Err("invalid mana reply".into()),
    }
}

pub fn request(world: &mut GameWorldDyn<'_>, owner: EntityHandle, amount: Fixed64,
               ability: &str, slot: &str, context: &str) -> Result<Progress> {
    if !owner.is_valid() || amount <= Fixed64::ZERO || !valid_name(ability)
        || !valid_name(slot) || context.len() > 4096 {
        return Err("invalid tick mana request".into());
    }
    let args = [ExtArg::Unit(owner), ExtArg::Num(amount), ExtArg::Str(ability.into()),
        ExtArg::Str(slot.into()), ExtArg::Str(context.into())];
    match world.ext(REQUEST, RSlice::from_slice(&args)).into_result()? {
        ExtValue::None => Ok(Progress::Waiting),
        _ => Err("unexpected synchronous mana decision".into()),
    }
}

/// Mirrors Cx::spend_mana's *snapshot* cap. This is not settlement-time
/// "take whatever remains": a later conflict may still reject the request.
/// Only use for a standalone debit, never a metadata cost or order-filter burn.
pub fn request_capped(world: &mut GameWorldDyn<'_>, owner: EntityHandle, limit: Fixed64,
                      ability: &str, slot: &str, context: &str) -> Result<Progress> {
    if !owner.is_valid() || !world.is_alive(owner) { return Ok(Progress::Cancelled); }
    let amount = limit.min(world.current_mana(owner));
    if amount <= Fixed64::ZERO { return Ok(Progress::Idle); }
    request(world,owner,amount,ability,slot,context)
}

/// A paid spell pulse. Each follow-up pulse is independently payable, never
/// a split of one atomic cast. Store the final rolled damage, not a reroll.
pub struct Pulse {
    pub owner: EntityHandle,
    pub target: EntityHandle,
    pub cost: Fixed64,
    pub damage: Fixed64,
    pub count: u16,
}

impl Pulse {
    fn live(&self, world: &GameWorldDyn<'_>, source: EntityHandle) -> bool {
        [source,self.owner,self.target].iter().all(|e| e.is_valid() && world.is_alive(*e))
            && matches!((world.faction_of(source),world.faction_of(self.target)),
                (RSome(a),RSome(b)) if a != b)
    }

    fn queue(&self, world: &mut GameWorldDyn<'_>, source: EntityHandle, order: u64,
             ability: &str, slot: &str) -> Result<Progress> {
        if self.count == 0 || self.damage <= Fixed64::ZERO || !self.live(world,source) {
            return Ok(Progress::Cancelled);
        }
        let text = serde_json::to_string(&(1u8,order,source.id,source.gen,self.owner.id,self.owner.gen,
            self.target.id,self.target.gen,self.cost.raw(),self.damage.raw(),self.count,ability))
            .map_err(|_| RString::from("mana context encoding failed"))?;
        request(world,self.owner,self.cost,ability,slot,&text)
    }
}

/// Explicit presentation for one paid pulse, never a confirmation of a hit.
/// Keep the existing content ID in the script, not in a private reply.
#[derive(Clone, Copy)]
pub enum Anchor { Source, Target }

#[derive(Clone, Copy)]
pub struct PaidCue {
    pub id: &'static str,
    pub at: Anchor,
    pub to: Option<Anchor>,
    pub radius: Option<Fixed64>,
    pub duration: Option<Fixed64>,
}

impl PaidCue {
    fn publish(self, world: &mut GameWorldDyn<'_>, source: EntityHandle, target: EntityHandle) {
        let anchor = |a| crate::CueTo::Unit(match a {
            Anchor::Source => source,
            Anchor::Target => target,
        });
        // Reuse the normal CUE packet and optional area ring. Rank is not
        // queried by cue_event; geometry comes from the authored descriptor.
        let mut cx = crate::Cx::new(world, source, Target::Entity(target), 0);
        cx.cue_event(self.id, anchor(self.at), self.to.map(anchor), self.radius, self.duration);
    }
}

/// Invoke exactly once per source/slot in the managed hook. Only an empty
/// slot may plan a new action; denial and expiry never fall through to plan.
pub fn drive_pulse(world: &mut GameWorldDyn<'_>, source: EntityHandle, slot: &str, ability: &str,
                   cue: Option<PaidCue>,
                   active: impl FnOnce(&GameWorldDyn<'_>) -> Option<u64>,
                   plan: impl FnOnce(&GameWorldDyn<'_>) -> Option<Pulse>) -> Result<Progress> {
    let text = match poll(world,slot)? {
        Inbox::Empty => {
            let Some(order) = active(world) else { return Ok(Progress::Idle) };
            return match plan(world) {
                Some(p) => p.queue(world,source,order,ability,slot),
                None => Ok(Progress::Idle),
            };
        }
        Inbox::Waiting => return Ok(Progress::Waiting),
        Inbox::Rejected => return Ok(Progress::Rejected),
        Inbox::PaidCancelled { order } => return Ok(Progress::PaidCancelled { order }),
        Inbox::Accepted(s) => s,
    };
    type Frame<'a> = (u8,u64,u32,u32,u32,u32,u32,u32,i64,i64,u16,std::borrow::Cow<'a,str>);
    let (v,order,id,g,oid,og,tid,tg,cost,damage,count,name): Frame<'_> =
        serde_json::from_str(text.as_str()).map_err(|_| RString::from("bad mana frame"))?;
    if v != 1 || (id,g) != (source.id,source.gen) || name != ability || !valid_name(ability)
        || cost <= 0 || damage <= 0 || count == 0 {
        return Err("stale or invalid mana frame".into());
    }
    let next = Pulse {owner: EntityHandle {id:oid,gen:og}, target: EntityHandle {id:tid,gen:tg},
        cost: Fixed64::from_raw(cost), damage: Fixed64::from_raw(damage), count: count-1};
    if active(world) != Some(order) || !next.live(world,source) { return Ok(Progress::Cancelled); }
    world.deal_damage(next.target,next.damage,DamageKind::Magical,
        DamageProfile::ENERGY.union(DamageProfile::SPELL),RSome(source));
    // The next debit may yield Waiting or fail. Neither outcome describes
    // this pulse, whose acceptance has already been consumed exactly once.
    if let Some(cue) = cue { cue.publish(world, source, next.target); }
    if next.count == 0 { return Ok(Progress::Completed); }
    next.queue(world,source,order,ability,slot)
}

/// Opt-in managed hook. No global registration or extra polling on unrelated units.
/// The script supplies a pure active/order check and a read-only initial plan.
pub struct ManagedPulse {
    pub unit: &'static str,
    pub ability: &'static str,
    pub slot: &'static str,
    pub paid_cue: Option<PaidCue>,
    /// A stable cast/life serial, changed on cancel, replacement and respawn.
    pub active: fn(EntityHandle, &GameWorldDyn<'_>) -> Option<u64>,
    pub plan: fn(EntityHandle, Fixed64, &GameWorldDyn<'_>) -> Option<Pulse>,
}

impl UnitScript for ManagedPulse {
    fn unit_id(&self) -> abi_stable::std_types::RStr<'_> { self.unit.into() }

    fn on_tower_tick(&self, source: EntityHandle, dt: Fixed64,
                     _: &mut TowerCooldownAccessDyn<'_>, world: &mut GameWorldDyn<'_>) {
        // This ABI hook has no error return. On any host/decoding error do
        // nothing further, in particular no synchronous fallback.
        let _ = drive_pulse(world, source, self.slot, self.ability, self.paid_cue,
            |w| (self.active)(source,w), |w| (self.plan)(source,dt,w));
    }
}

/// One payment, one dedicated continuation. No immediate EntityHandle.
pub struct SpawnPlan {
    pub payer: EntityHandle,
    pub cost: Fixed64,
    pub unit: &'static str,
    pub point: omb_script_abi::types::Vec2,
    pub duration: Fixed64,
}

#[derive(Debug)]
#[must_use]
pub enum SpawnProgress { Idle, Waiting, Rejected, Cancelled, PaidCancelled { order: u64 }, Queued }

// Private so callers cannot retain or pass an authorization between callbacks.
fn queue_paid_spawn(world: &mut GameWorldDyn<'_>, payer: EntityHandle, unit: &str,
                    point: omb_script_abi::types::Vec2, duration: Fixed64, slot: &str)
                    -> Result<SpawnProgress> {
    let args = [ExtArg::Unit(payer), ExtArg::Str(unit.into()), ExtArg::Point(point),
        ExtArg::Num(duration), ExtArg::Str(slot.into())];
    match world.ext(32, RSlice::from_slice(&args)).into_result()? {
        ExtValue::None => Ok(SpawnProgress::Queued),
        _ => Err("unexpected spawn response".into()),
    }
}

/// Plan once, persist the exact point and payer, never roll again on receipt.
/// All game queries precede the consuming REPLY. No intervening ext before 32.
pub fn drive_spawn(world: &mut GameWorldDyn<'_>, source: EntityHandle, slot: &str,
                   ability: &str, active: Option<u64>,
                   plan: impl FnOnce(&GameWorldDyn<'_>) -> Option<SpawnPlan>) -> Result<SpawnProgress> {
    use omb_script_abi::types::Vec2;
    if !valid_name(slot) || !valid_name(ability) || !source.is_valid() {
        return Err("invalid spawn identity".into());
    }
    let args = [ExtArg::Str(slot.into())];
    let args = RSlice::from_slice(&args);
    let context = match world.ext(CONTEXT, args).into_result()? {
        ExtValue::Str(text) if text.len() <= 4096 => Some(text),
        ExtValue::None => None,
        _ => return Err("invalid spawn context".into()),
    };
    type Frame = (String,u64,u32,u32,u32,u32,i64,String,i64,i64,i64,String,String);
    let ready = if let Some(text) = &context {
        let (kind,order,id,g,pid,pg,cost,unit,x,y,duration,name,key): Frame =
            serde_json::from_str(text.as_str()).map_err(|_| RString::from("bad spawn frame"))?;
        let payer = EntityHandle {id:pid,gen:pg};
        if kind != "spawn1" || (id,g) != (source.id,source.gen) || name != ability || key != slot
            || !valid_name(&unit) || !payer.is_valid() || cost <= 0 || duration < 0
            || duration > Fixed64::from_i32(3600).raw() {
            return Err("invalid spawn frame".into());
        }
        if active != Some(order) || !world.is_alive(source) || !world.is_alive(payer) {
            return Ok(SpawnProgress::Cancelled);
        }
        Some((payer,unit,Vec2::new(Fixed64::from_raw(x),Fixed64::from_raw(y)),Fixed64::from_raw(duration)))
    } else { None };
    match world.ext(REPLY, args).into_result()? {
        ExtValue::Bool(false) => Ok(SpawnProgress::Rejected),
        ExtValue::Str(token) if context.is_none() =>
            Ok(SpawnProgress::PaidCancelled { order: cancelled_order(token.as_str())? }),
        ExtValue::Bool(true) => {
            let (payer,unit,point,duration) = ready.ok_or_else(|| RString::from("missing spawn context"))?;
            queue_paid_spawn(world,payer,&unit,point,duration,slot)
        }
        ExtValue::None if ready.is_some() => Ok(SpawnProgress::Waiting),
        ExtValue::None => {
            let Some(order) = active else { return Ok(SpawnProgress::Idle) };
            let Some(p) = plan(world) else { return Ok(SpawnProgress::Idle) };
            if !p.payer.is_valid() || !valid_name(p.unit) || p.cost <= Fixed64::ZERO
                || p.duration < Fixed64::ZERO || p.duration > Fixed64::from_i32(3600) {
                return Err("invalid spawn plan".into());
            }
            if !world.is_alive(source) || !world.is_alive(p.payer) { return Ok(SpawnProgress::Cancelled); }
            let text = serde_json::to_string(&("spawn1",order,source.id,source.gen,p.payer.id,
                p.payer.gen,p.cost.raw(),p.unit,p.point.x.raw(),p.point.y.raw(),p.duration.raw(),ability,slot))
                .map_err(|_| RString::from("cannot encode spawn frame"))?;
            let _ = request(world,p.payer,p.cost,ability,slot,&text)?;
            Ok(SpawnProgress::Waiting)
        }
        _ => Err("invalid spawn reply".into()),
    }
}

/// Opt-in only. A script must supply a stable order ID, including the life serial.
pub struct ManagedSpawn {
    pub unit: &'static str,
    pub ability: &'static str,
    pub slot: &'static str,
    pub active: fn(EntityHandle, &GameWorldDyn<'_>) -> Option<u64>,
    pub plan: fn(EntityHandle, Fixed64, &GameWorldDyn<'_>) -> Option<SpawnPlan>,
}

impl UnitScript for ManagedSpawn {
    fn unit_id(&self) -> abi_stable::std_types::RStr<'_> { self.unit.into() }
    fn on_tower_tick(&self, source: EntityHandle, dt: Fixed64,
                     _: &mut TowerCooldownAccessDyn<'_>, world: &mut GameWorldDyn<'_>) {
        let order = (self.active)(source,world);
        let _ = drive_spawn(world,source,self.slot,self.ability,order,
            |w| (self.plan)(source,dt,w));
    }
}
