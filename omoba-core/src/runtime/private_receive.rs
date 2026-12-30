//! Player-only consumer of the verified W7 envelope. Never forward its bytes
//! to observers, evidence, renderer, public events or the world resource hash.
use super::*;
use crate::game_proto::{SnapshotId, TeamGameStart, TeamViewRebase};
use crate::private_wire::{self as wire, Binding, Decisions, Deferral, Visible};
use crate::runtime::native::scripting::{ScriptUnitTag, tick_mana::Reply};
use omoba_sim::Fixed64;
use prost::Message;
use std::sync::Mutex;

fn bind(id: &SnapshotId, player: u32, revision: u64, sequence: u64, session: u64, tag: u8) -> Option<Binding> {
    Some(Binding {
        instance: id.match_instance_id.as_slice().try_into().ok()?,
        schema: id.snapshot_schema_version, team: id.team_id,
        epoch: id.view_epoch.as_ref()?.value, next_tick: id.authoritative_tick,
        ordinal: id.monotonic_snapshot_ordinal, player, revision, sequence, session, tag,
    })
}

/// Cloning LockstepInbound does not clone a decision. One consumer wins.
#[derive(Clone)]
pub struct Packet {
    binding: Binding,
    original: Option<Receipt>,
    rows: Arc<Mutex<Option<Decisions>>>,
}

impl std::fmt::Debug for Packet {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("PrivateDecisions(<redacted>)")
    }
}

impl Packet {
    pub fn session(&self) -> u64 { self.binding.session }

    pub fn take_delivery(&self, player: u32, id: &SnapshotId, sequence: u64, session: u64,
                         lease: Lease) -> Option<Delivery> {
        let b = self.binding;
        if b != bind(id, player, b.revision, sequence, session, b.tag)? { return None; }
        let view = ViewCut {
            // The entire 16-byte identity stays in PrivateResume, never truncate it.
            cut: Cut { match_id: 0, revision: b.revision, next_tick: b.next_tick },
            team: b.team, view_epoch: b.epoch, resume_sequence: b.sequence, session,
        };
        let rows = self.rows.lock().ok()?.take()?;
        Some(Delivery {
            proof: PrivateResume { domain: b.instance, snapshot: id.clone(), player,
                view, lease, previous: None, projected: Some(rows) },
            expected: view,
            // Projected rows take the typed path. Never authorize a local fallback.
            active: Box::new(|_,_| false),
        })
    }
}

#[derive(Default)]
pub struct Reader(Option<Binding>);

impl Reader {
    pub fn start(&mut self, bytes: &[u8]) -> Option<(TeamGameStart, Packet)> {
        if self.0.is_some() { return None; }
        let (base, body) = wire::split(bytes)?;
        let msg = TeamGameStart::decode(base).ok()?;
        let id = msg.snapshot_id.as_ref()?;
        let inner = msg.filtered_snapshot.as_ref()?;
        if msg.protocol_version != wire::OUTER_PROTOCOL || id.team_id != msg.team_id
            || id.view_epoch != msg.view_epoch || id.authoritative_tick != msg.replica_start_tick
            || id.snapshot_schema_version != msg.snapshot_schema_version
            || inner.snapshot_schema_version != msg.snapshot_schema_version
            || inner.snapshot_id.as_ref() != Some(id) || inner.team_id != msg.team_id
            || inner.view_epoch != msg.view_epoch || inner.authoritative_tick != id.authoritative_tick {
            return None;
        }
        // The initial generation is issued by the authority on this stream.
        // The base start has no session or authority_revision field. Read only
        // those two values first; open then validates every field and count.
        #[derive(serde::Deserialize)]
        struct Header { binding: Binding }
        let Header { binding: hint } = serde_json::from_slice(body).ok()?;
        let b = bind(id, msg.player_id, hint.revision, msg.next_team_sequence, hint.session, 0x20)?;
        let (_, rows) = wire::open(bytes, &b)?;
        self.0 = Some(b);
        Some((msg, Packet { binding: b, original: None, rows: Arc::new(Mutex::new(Some(rows))) }))
    }

    pub fn rebase(&mut self, bytes: &[u8]) -> Option<(TeamViewRebase, Packet)> {
        let last = self.0?;
        let (base, _) = wire::split(bytes)?;
        let msg = TeamViewRebase::decode(base).ok()?;
        let id = msg.snapshot_id.as_ref()?;
        let b = bind(id, last.player, msg.authority_revision.as_ref()?.value,
            msg.resume_team_sequence, last.session, 0x23)?;
        if msg.protocol_version != wire::OUTER_PROTOCOL || b.instance != last.instance
            || b.team != last.team || b.team != msg.team_id || b.schema != msg.snapshot_schema_version
            || b.next_tick != msg.authoritative_tick || id.view_epoch != msg.view_epoch
            || b.schema != last.schema || b.revision < last.revision || b.ordinal < last.ordinal
            || b.epoch < last.epoch || b.sequence < last.sequence || b.next_tick < last.next_tick {
            return None;
        }
        let (_, rows) = wire::open(bytes, &b)?;
        // Permit retransmission after a chunk failure. ReplicaHost separately
        // rejects an ordinal already installed into the world.
        self.0 = Some(b);
        Some((msg, Packet { binding: b, original: Some(Receipt(Arc::from(bytes))), rows: Arc::new(Mutex::new(Some(rows))) }))
    }
}

fn resolve(fresh: &FilteredReplicaWorld, v: Visible) -> Result<Entity, Fault> {
    let entry = fresh.entities.0.get(&v.0).ok_or(Fault::Missing)?;
    if entry.disclosure_epoch != v.1 || entry.authority_revision != v.2
        || !fresh.world.entities().is_alive(entry.entity) { return Err(Fault::WrongCut); }
    Ok(entry.entity)
}

pub(super) fn install(player: u32, rows: Decisions, view: ViewCut, fresh: &mut FilteredReplicaWorld,
                      fence: &mut Fence) -> Result<(), Fault> {
    // W7 open() checked all three counts and the exact key partition.
    // No identity may be manufactured for retired sources, even if two
    // entries have identical local ordinals. Preserve their order verbatim.
    // Only enable in a paired build after the W7 dispatch and W16 hook are wired.
    const CANCEL_HOOK_CONNECTED: bool = true;
    let mut retired = Vec::new();
    let mut cancel = Vec::new();
    for decision in rows.revoked {
        match decision {
            wire::Revoked::Retired { issued, ordinal, paid } => retired.push((issued,ordinal,paid)),
            wire::Revoked::Cancel { key, order, script, ability, slot, paid } => {
                if !CANCEL_HOOK_CONNECTED { return Err(Fault::Missing); }
                let source = resolve(fresh, key.1)?;
                let stamp = life(&fresh.world,source).ok_or(Fault::WrongCut)?;
                if ability.is_empty() || stamp.team.and_then(|t|u32::try_from(t).ok()) != Some(view.team) {
                    return Err(Fault::Unauthorized);
                }
                cancel.push(Cancellation { key:(key.0,source,key.2), life:stamp, script, slot, order, paid });
            }
        }
    }
    if rows.settled.len() != rows.replies.len() + cancel.len()
        || (rows.settled.is_empty() && retired.is_empty()
            && !matches!(rows.deferred_through, Deferral::None)) {
        return Err(Fault::Missing);
    }
    let mut bound = PendingLives { player, retired, cancel, rows: Vec::with_capacity(rows.replies.len()) };
    let mut inbox = TickManaInbox {
        settled: Vec::with_capacity(rows.settled.len()),
        replies: Vec::with_capacity(rows.replies.len()),
        deferred_through: match rows.deferred_through { Deferral::None => None, Deferral::Through(t) => Some(t) },
    };
    let team = i32::try_from(view.team).map_err(|_| Fault::Unauthorized)?;
    for k in rows.settled {
        if k.2 >= 64 { return Err(Fault::BadPayload); }
        inbox.settled.push((k.0, resolve(fresh, k.1)?, k.2));
    }
    {
        let tags = fresh.world.read_storage::<ScriptUnitTag>();
        let hp = fresh.world.read_storage::<crate::comp::CProperty>();
        for r in rows.replies {
            let source = resolve(fresh, r.key.1)?;
            let owner = resolve(fresh, r.payer)?;
            let target = resolve(fresh, r.target)?;
            if !tags.get(source).is_some_and(|tag| tag.unit_id == r.script)
                || ![source,owner,target].into_iter().all(|e| hp.get(e).is_some_and(|p| p.hp > Fixed64::ZERO)) {
                return Err(Fault::WrongCut);
            }
            let (s,g) = handle(source);
            let (o,h) = handle(owner);
            let (t,j) = handle(target);
            // Preserve even unpaid rows: W16 consumes false as Rejected, not Empty.
            let context = serde_json::to_string(&(1u8,r.order,s,g,o,h,t,j,r.cost,r.damage,r.count,&r.ability))
                .map_err(|_| Fault::BadPayload)?;
            inbox.replies.push(Reply { paid: r.paid, request: Request {
                source, owner, tick: r.key.0, ordinal: r.key.2, script: r.script,
                amount: Fixed64::from_raw(r.cost), ability: r.ability, slot: r.slot,
                issued_team: Some(team), context,
            }});
            bound.bind(&fresh.world, inbox.replies.last().ok_or(Fault::Missing)?, target)?;
        }
    }
    bound.check_retired(&inbox, view.cut.next_tick)?;
    bound.check(&fresh.world, &inbox, None)?;
    let staged = ReplicaInbox::stage(view, view, Some(inbox),
        |e| life(&fresh.world,e)?.team?.try_into().ok(),
        |r| r.issued_team == Some(team) && r.amount > Fixed64::ZERO)?;
    staged.install(view, &mut fresh.world, fence)?;
    replace_pending(&mut fresh.world, (!bound.cancel.is_empty() || !bound.rows.is_empty() || !bound.retired.is_empty()).then(|| Arc::new(bound)));
    Ok(())
}

// Included inside private_receive. Only the latest successful rebase may
// authorize an ACK retry. Never expose the private bytes via Debug.
#[derive(Clone, PartialEq, Eq)]
pub struct Receipt(Arc<[u8]>);

impl Packet {
    pub fn receipt(&self, manifest: &TeamViewRebase, player: u32, session: u64) -> Option<Receipt> {
        let raw = self.original.as_ref()?;
        let (base, _) = wire::split(&raw.0)?;
        if self.binding.tag != 0x23 || player != self.binding.player || session != self.binding.session
            || TeamViewRebase::decode(base).ok()?.ne(manifest) {
            return None;
        }
        Some(raw.clone())
    }

    // A duplicate must be another complete read, not an already-consumed
    // Packet clone. Drop its decisions without issuing a Delivery or Lease.
    pub fn discard_retry(self, installed: &Receipt) -> bool {
        self.original.as_ref() == Some(installed)
            && self.rows.lock().is_ok_and(|mut rows| rows.take().is_some())
    }
}

// KCP delivers chunks in order. IncompleteSnapshotStaging verifies payloads
// and ordered hashes. Also bind the headers its hash does not cover and
// require a complete fresh run even for a duplicate manifest.
#[derive(Default)]
pub struct ChunkRun {
    next: u32,
    offset: u64,
    count: u32,
}

impl ChunkRun {
    pub fn push(&mut self, c: &crate::game_proto::TeamViewRebaseChunk) -> bool {
        let Some(id) = &c.snapshot_id else { return false; };
        if c.protocol_version != wire::OUTER_PROTOCOL || c.snapshot_schema_version != id.snapshot_schema_version
            || c.compression_id != 0 || c.chunk_index != self.next || self.next >= c.chunk_count
            || (self.next != 0 && self.count != c.chunk_count)
            || c.uncompressed_offset != self.offset || c.uncompressed_len as usize != c.payload.len() {
            return false;
        }
        let Some(end) = self.offset.checked_add(u64::from(c.uncompressed_len)) else { return false; };
        self.offset = end;
        self.next += 1;
        self.count = c.chunk_count;
        true
    }

    pub fn finish(self, m: &TeamViewRebase) -> bool {
        self.next != 0 && self.next == self.count && self.count == m.chunk_count
            && m.ordered_chunk_hashes.len() == self.count as usize
            && m.total_uncompressed_len == self.offset && m.compression_id == 0
    }
}

// Receiver-local, never serialized. Keep only until the first active dispatch.
#[derive(Clone)]
pub(super) struct PendingLives {
    player: u32,
    rows: Vec<BoundReply>,
    cancel: Vec<Cancellation>,
    retired: Vec<(u64,u32,bool)>,
}

#[derive(Clone)]
struct BoundReply {
    bodies: [(Entity, Life); 3],
    tick: u64,
    ordinal: u32,
    paid: bool,
    script: String,
    slot: String,
    context: String,
}

impl PendingLives {
    pub(super) fn check_retired(&self, inbox: &TickManaInbox, next: u64) -> Result<(), Fault> {
        if self.retired.iter().any(|&(issued,ordinal,_)| ordinal >= 64 || !inbox.valid_cut(issued,next)) {
            return Err(Fault::WrongCut);
        }
        Ok(())
    }

    fn bind(&mut self, world: &World, reply: &Reply, target: Entity) -> Result<(), Fault> {
        let r = &reply.request;
        let stamp = |e| life(world, e).map(|s| (e,s)).ok_or(Fault::WrongCut);
        let bodies = [stamp(r.source)?, stamp(r.owner)?, stamp(target)?];
        if bodies[2].1.team.ok_or(Fault::Unauthorized)? == r.issued_team.ok_or(Fault::Unauthorized)? {
            return Err(Fault::Unauthorized);
        }
        self.rows.push(BoundReply { bodies, tick:r.tick, ordinal:r.ordinal, paid:reply.paid,
            script:r.script.clone(), slot:r.slot.clone(), context:r.context.clone() });
        Ok(())
    }

    pub(super) fn check(&self, world: &World, inbox: &TickManaInbox, saved: Option<&Lives>) -> Result<(), Fault> {
        if inbox.replies.len() != self.rows.len() || inbox.settled.len() != self.rows.len() + self.cancel.len() {
            return Err(Fault::Missing);
        }
        let owners = world.read_storage::<crate::comp::PlayerOwner>();
        let tags = world.read_storage::<ScriptUnitTag>();
        let health = world.read_storage::<crate::comp::CProperty>();
        let fresh = world.try_fetch::<crate::runtime::native::status_event::Respawns>();
        let mut keys: HashSet<_> = inbox.settled.iter().copied().collect();
        let mut slots = HashSet::new();
        // W7 cancellation_used is one u64 per hook. Fail before ACK,
        // including when deferred rows share a source across issue ticks.
        let mut counts = HashMap::<Entity,usize>::new();
        for row in &self.cancel {
            let count = counts.entry(row.key.1).or_default();
            *count += 1;
            if *count > 64 { return Err(Fault::BadPayload); }
            let e = row.key.1;
            let mut now = life(world,e).ok_or(Fault::WrongCut)?;
            if let Some(lives) = saved.filter(|_| !world.has_value::<Lives>()) { now.incarnation = lives.epoch(e); }
            if now != row.life || fresh.as_ref().is_some_and(|s| s.fresh.contains(&e))
                || !keys.remove(&row.key) || !slots.insert((e,row.slot.as_str()))
                || !tags.get(e).is_some_and(|t| t.unit_id == row.script)
                || !owners.get(e).is_some_and(|o| o.player_id == self.player)
                || !health.get(e).is_some_and(|p| p.hp > Fixed64::ZERO) { return Err(Fault::WrongCut); }
        }
        for (row, reply) in self.rows.iter().zip(&inbox.replies) {
            let r = &reply.request;
            if !keys.remove(&(r.tick,r.source,r.ordinal)) || !slots.insert((r.source,r.slot.as_str()))
                || row.bodies.iter().any(|(e,_)| fresh.as_ref().is_some_and(|s| s.fresh.contains(e)))
                || (r.source,r.owner,r.tick,r.ordinal,reply.paid) !=
                (row.bodies[0].0,row.bodies[1].0,row.tick,row.ordinal,row.paid)
                || row.context != r.context || row.slot != r.slot || row.script != r.script
                || !tags.get(r.source).is_some_and(|t| t.unit_id == row.script)
                || ![r.source,r.owner].into_iter().all(|e|
                    owners.get(e).is_some_and(|o| o.player_id == self.player)) {
                return Err(Fault::Unauthorized);
            }
            for (e, expected) in row.bodies {
                let mut now = life(world,e).ok_or(Fault::WrongCut)?;
                if let Some(lives) = saved.filter(|_| !world.has_value::<Lives>()) {
                    now.incarnation = lives.epoch(e);
                }
                if now != expected || !health.get(e).is_some_and(|p| p.hp > Fixed64::ZERO) {
                    return Err(Fault::WrongCut);
                }
            }
        }
        Ok(())
    }
}

pub(super) fn pending(world: &World) -> Option<Arc<PendingLives>> {
    world.try_fetch::<Arc<PendingLives>>().map(|p| Arc::clone(&p))
}

pub(super) fn replace_pending(world: &mut World, rows: Option<Arc<PendingLives>>) {
    if let Some(rows) = rows { world.insert(rows); }
    else { world.remove::<Arc<PendingLives>>(); }
}

pub(crate) fn before_dispatch(world: &mut World) -> Result<(), Fault> {
    verify_dispatch(world)?;
    prepare_slots(world)
}

fn verify_dispatch(world: &World) -> Result<(), Fault> {
    let Some(bound) = pending(world) else { return Ok(()); };
    let inbox = world.try_fetch::<TickManaInbox>().ok_or(Fault::Missing)?;
    let tick = world.read_resource::<crate::runtime::Tick>().0;
    // take_due may see the paused tick twice, or resume on that same tick.
    let next_tick = if inbox.deferred_through == Some(tick) {
        tick.checked_add(1).ok_or(Fault::WrongCut)?
    } else { tick };
    validate(Cut { match_id:0, revision:0, next_tick }, &inbox)?;
    bound.check_retired(&inbox,next_tick)?;
    if let Some(respawns) = world.try_fetch::<crate::runtime::native::status_event::Respawns>() {
        if bound.rows.iter().any(|r| r.bodies.iter().any(|(e,_)| respawns.fresh.contains(e))) {
            return Err(Fault::WrongCut);
        }
    }
    bound.check(world,&inbox,None)
}

pub(crate) fn after_dispatch(world: &mut World) -> Result<(), Fault> {
    if world.has_value::<DispatchSlots>() && world.remove::<DispatchSlots>().is_some_and(|s| s.0.is_some()) {
        return Err(Fault::Missing);
    }
    if !paused(world) && world.has_value::<Arc<PendingLives>>() {
        replace_pending(world,None);
    }
    Ok(())
}

#[derive(Clone)]
struct Cancellation {
    key: (u64, Entity, u32),
    life: Life,
    script: String,
    slot: String,
    order: u64,
    paid: bool,
}

// Created only after checking the installed image immediately before dispatch.
// Never captured in a rollback. The immutable cancellation list is captured.
struct DispatchSlots(Option<HashMap<Entity,Vec<crate::runtime::decision_issue::CancelSlot>>>);

fn prepare_slots(world: &mut World) -> Result<(),Fault> {
    if world.has_value::<DispatchSlots>() { return Err(Fault::WrongCut); }
    if paused(world) { return Ok(()); }
    let Some(bound) = pending(world) else { return Ok(()) };
    if bound.cancel.is_empty() { return Ok(()); }
    let mut due = HashMap::<Entity,Vec<_>>::new();
    for row in &bound.cancel {
        due.entry(row.key.1).or_default().push(crate::runtime::decision_issue::CancelSlot {
            slot:row.slot.clone(), order:row.order, paid:row.paid,
        });
    }
    world.insert(DispatchSlots(Some(due)));
    Ok(())
}

/// W7 calls this on the no-Journal branch, once per active dispatch.
pub(crate) fn take_cancelled(world: &World) -> HashMap<Entity,Vec<crate::runtime::decision_issue::CancelSlot>> {
    world.try_fetch_mut::<DispatchSlots>().and_then(|mut slots| slots.0.take()).unwrap_or_default()
}

// A borrowed or just consumed slot is not a completed simulation boundary.
pub(super) fn dispatch_open(world: &World) -> bool { world.has_value::<DispatchSlots>() }
