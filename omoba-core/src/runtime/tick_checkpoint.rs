//! Private post-settlement state, never a public component or render snapshot.
use crate::runtime::native::scripting::tick_mana::{Request, TickManaInbox};
use crate::scripting::handshake::SCRIPT_BEHAVIOR_VERSION;
use specs::{Entity, World, WorldExt};
use std::{collections::HashSet, sync::Arc};

/// First on_tower_tick NOT executed yet. Not a packet sequence.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Cut {
    pub match_id: u64,
    pub revision: u64,
    pub next_tick: u64,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct ViewCut {
    pub cut: Cut,
    pub team: u32,
    pub view_epoch: u64,
    pub resume_sequence: u64,
    pub session: u64,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Fault { WrongCut, Duplicate, BadPayload, Missing, Unauthorized }

/// Includes in-place respawns and changes of allegiance even when specs::Entity
/// stays the same. Read these from the same world revision as the request.
#[derive(Clone, Copy, Eq, PartialEq)]
pub struct Life {
    pub team: Option<i32>,
    pub incarnation: u64,
}

#[derive(Clone)]
struct Stamp {
    source: Life,
    owner: Life,
}

/// No Debug or public serializer: context may name an undisclosed entity.
#[derive(Clone)]
pub struct Checkpoint {
    journal: Option<super::decision_issue::Journal>,
    version: u32,
    cut: Cut,
    inbox: TickManaInbox,
    stamps: Vec<Stamp>,
}

fn validate(cut: Cut, inbox: &TickManaInbox) -> Result<(), Fault> {
    // Hash sets are membership-only. Never reorder replies or settled keys.
    let mut keys = HashSet::with_capacity(inbox.settled.len());
    for &key in &inbox.settled {
        if !inbox.valid_cut(key.0, cut.next_tick) { return Err(Fault::WrongCut); }
        if !keys.insert(key) { return Err(Fault::Duplicate); }
    }
    let mut slots = HashSet::with_capacity(inbox.replies.len());
    for reply in &inbox.replies {
        let r = &reply.request;
        if !keys.remove(&(r.tick, r.source, r.ordinal))
            || !slots.insert((r.source, r.slot.as_str())) { return Err(Fault::Duplicate); }
        if !(1..=256).contains(&r.slot.len()) || !(1..=256).contains(&r.ability.len())
            || r.context.len() > 4096 { return Err(Fault::BadPayload); }
    }
    // A cancelled reply may have left an intentional dedup-only key.
    Ok(())
}

/// Use only after TickManaBatch and preceding writes have joined. A missing
/// resource on an idle authority is empty. Missing remote evidence is not.
pub fn capture(
    world: &World, cut: Cut, outstanding: usize,
    mut at_issue: impl FnMut(Entity) -> Option<Life>,
) -> Result<Checkpoint, Fault> {
    if outstanding != 0 || world.read_resource::<crate::runtime::Tick>().0.checked_add(1) != Some(cut.next_tick) {
        return Err(Fault::WrongCut);
    }
    let inbox = world.try_fetch::<TickManaInbox>().map(|v| (*v).clone()).unwrap_or_default();
    validate(cut, &inbox)?;
    let mut stamps = Vec::with_capacity(inbox.replies.len());
    for reply in &inbox.replies {
        let r = &reply.request;
        let source = at_issue(r.source).ok_or(Fault::Missing)?;
        let owner = at_issue(r.owner).ok_or(Fault::Missing)?;
        if source.team != owner.team || r.issued_team != source.team
            || (r.source != r.owner && !source.team.is_some_and(|t| t > 0)) {
            return Err(Fault::Unauthorized);
        }
        stamps.push(Stamp { source, owner });
    }
    let journal = world.try_fetch::<super::decision_issue::Journal>().map(|j| (*j).clone());
    if journal.as_ref().is_some_and(|j| j.image(cut.next_tick).is_none()) {return Err(Fault::Missing);}
    Ok(Checkpoint { version: SCRIPT_BEHAVIOR_VERSION, cut, inbox, stamps, journal })
}

/// Outside rollback state. Pointer identity also rejects completions from
/// a different instance with identical match/tick numbers.
#[derive(Default)]
pub struct Fence(Arc<()>);
#[derive(Clone)]
pub struct Lease(Arc<()>);

impl Fence {
    pub fn accepts(&self, lease: &Lease) -> bool { Arc::ptr_eq(&self.0, &lease.0) }
    pub fn lease(&self) -> Lease { Lease(self.0.clone()) }

    // Install with the matching, already charged pools, event queue and RNG.
    // No mana commit or SpentMana event is issued during restoration.
    pub fn restore(
        &mut self, staged: &mut World, image: &Checkpoint, expected: Cut,
        mut now: impl FnMut(Entity) -> Option<Life>,
        mut valid: impl FnMut(&Request) -> bool,
    ) -> Result<(), Fault> {
        if image.version != SCRIPT_BEHAVIOR_VERSION || image.cut != expected
            || staged.read_resource::<crate::runtime::Tick>().0.checked_add(1) != Some(expected.next_tick) {
            return Err(Fault::WrongCut);
        }
        let mut inbox = image.inbox.clone();
        let mut stamps = image.stamps.iter();
        inbox.replies.retain(|reply| {
            let stamp = stamps.next().expect("private checkpoint has one stamp per reply");
            let r = &reply.request;
            now(r.source) == Some(stamp.source) && now(r.owner) == Some(stamp.owner)
                && valid(r)
        });
        if image.journal.is_none() && staged.has_value::<super::decision_issue::Journal>() {
            return Err(Fault::Unauthorized);
        }
        if let Some(j) = &image.journal {
            if inbox.replies.len()!=image.inbox.replies.len() {return Err(Fault::WrongCut);}
            staged.insert(j.clone());
        }
        self.replace(staged, inbox);
        Ok(())
    }

    fn replace(&mut self, world: &mut World, inbox: TickManaInbox) {
        world.insert(inbox);
        self.0 = Arc::new(());
    }
}

/// Only local entities after the verified disclosure mapping has been rebuilt.
/// Never accept a raw authority TickManaInbox from the network.
struct ReplicaInbox {
    at: ViewCut,
    inbox: TickManaInbox,
}

impl ReplicaInbox {
    /// Input must be reconstructed from team-authorized data. No raw script
    /// context copying: the caller must validate each slot's typed payload.
    pub fn stage(
        expected: ViewCut, received: ViewCut, local: Option<TickManaInbox>,
        mut current_team: impl FnMut(Entity) -> Option<u32>,
        mut authorized: impl FnMut(&Request) -> bool,
    ) -> Result<Self, Fault> {
        if expected != received || expected.view_epoch == 0 || expected.team == 0 {
            return Err(Fault::WrongCut);
        }
        let inbox = local.ok_or(Fault::Missing)?;
        validate(expected.cut, &inbox)?;
        let team = Some(expected.team);
        if !inbox.settled.iter().all(|k| current_team(k.1) == team)
            || !inbox.replies.iter().all(|r| r.request.issued_team.and_then(|t| u32::try_from(t).ok()) == team
                && current_team(r.request.owner) == team
                && authorized(&r.request)) {
            return Err(Fault::Unauthorized);
        }
        Ok(Self { at: expected, inbox })
    }

    /// Consume once after Specs rebootstrap, before the first resumed dispatch.
    pub fn install(self, at: ViewCut, world: &mut World, fence: &mut Fence) -> Result<(), Fault> {
        if at != self.at || world.read_resource::<crate::runtime::Tick>().0 != at.cut.next_tick {
            return Err(Fault::WrongCut);
        }
        fence.replace(world, self.inbox);
        Ok(())
    }
}

use crate::runtime::filtered_specs::FilteredReplicaWorld;
use std::collections::HashMap;

fn handle(e: Entity) -> (u32, u32) { (e.id(), e.gen().id() as u32) }

/// W16's local Pulse v1. A different context requires its own codec.
type Pulse = (u8,u64,u32,u32,u32,u32,u32,u32,i64,i64,u16,String);

/// Same-cut rollback/rebuild only. A new view or cold connection needs fresh
/// evidence. Never infer a successful debit from the remaining pool.
fn rebuild_pulses(
    old: &FilteredReplicaWorld,
    fresh: &mut FilteredReplicaWorld,
    previous: ViewCut,
    verified: ViewCut,
    fence: &mut Fence,
    mut life: impl FnMut(Entity, Entity) -> Option<(Life, Life)>,
    mut active: impl FnMut(&Request, u64) -> bool,
) -> Result<(), Fault> {
    if previous != verified || previous.team == 0 || previous.view_epoch == 0
        || old.world.read_resource::<crate::runtime::Tick>().0.checked_add(1) != Some(previous.cut.next_tick) {
        return Err(Fault::WrongCut);
    }
    let mut inbox = old.world.try_fetch::<TickManaInbox>()
        .map(|v| (*v).clone()).ok_or(Fault::Missing)?;
    validate(previous.cut, &inbox)?;
    // No numeric reuse of a Specs handle across two independently built worlds.
    let mut mapping = HashMap::new();
    let mut teams = HashMap::new();
    for (id, from) in &old.entities.0 {
        let Some(to) = fresh.entities.0.get(id) else { continue };
        if from.disclosure_epoch != to.disclosure_epoch
            || from.authority_revision != to.authority_revision
            || !old.world.entities().is_alive(from.entity)
            || !fresh.world.entities().is_alive(to.entity) { continue; }
        let Some((stamp, current)) = life(from.entity, to.entity) else { continue };
        if stamp != current { continue; }
        if mapping.insert(handle(from.entity), to.entity).is_some()
            || teams.insert(to.entity, stamp.team).is_some() {
            return Err(Fault::Duplicate);
        }
    }
    let resolve = |key| mapping.get(&key).copied().ok_or(Fault::Missing);
    for (_, source, _) in &mut inbox.settled { *source = resolve(handle(*source))?; }
    for reply in &mut inbox.replies {
        let r = &mut reply.request;
        let (v, order, sid, sg, oid, og, tid, tg, cost, damage, count, name): Pulse =
            serde_json::from_str(&r.context).map_err(|_| Fault::BadPayload)?;
        if v != 1 || handle(r.source) != (sid,sg) || handle(r.owner) != (oid,og)
            || cost <= 0 || cost != r.amount.raw() || damage <= 0 || count == 0
            || name != r.ability || !active(r, order) {
            return Err(Fault::BadPayload);
        }
        r.source = resolve((sid,sg))?;
        r.owner = resolve((oid,og))?;
        let target = resolve((tid,tg))?;
        let (s,g) = handle(r.source);
        let (o,h) = handle(r.owner);
        let (t,j) = handle(target);
        r.context = serde_json::to_string(&(v,order,s,g,o,h,t,j,cost,damage,count,name))
            .map_err(|_| Fault::BadPayload)?;
    }
    // Includes denial rows. A denial must not turn into an empty slot that
    // would plan a new action. No copy into DisclosedReplicaWorld.resources.
    ReplicaInbox::stage(verified, previous, Some(inbox),
        |e| teams.get(&e).copied().flatten().and_then(|t| u32::try_from(t).ok()), |_| true)?
        .install(verified, &mut fresh.world, fence)
}

use crate::game_proto::{FilteredTeamSnapshot, TeamGameStart, TeamViewRebase};
use crate::runtime::{
    filtered_specs::SpecsDisclosedWorldStepper,
    secure_replica_contract::{secure_replica_component_allowlist, secure_replica_resource_allowlist},
    selective_replica::SelectiveReplicaRuntime,
};

/// Staging owns neither the active renderer nor an ACK sender. The caller
/// publishes both worlds together only on success. Drop staging on any error.
pub struct Rebuilt {
    pub runtime: SelectiveReplicaRuntime,
    pub stepper: SpecsDisclosedWorldStepper,
    pub fence: Fence,
}

impl Rebuilt {
    /// Cold start or new view: old rows are forbidden. This is only the
    /// explicit no-continuations case; protocol 19 has no general proof.
    pub fn cold_empty(
        mut self, at: ViewCut, start: &TeamGameStart,
        verified_empty: Option<ViewCut>,
    ) -> Result<Self, Fault> {
        if verified_empty != Some(at) { return Err(Fault::Missing); }
        let snapshot = start.filtered_snapshot.as_ref().ok_or(Fault::Missing)?;
        if snapshot.team_id != at.team || start.team_id != at.team
            || start.next_team_sequence != at.resume_sequence
            || start.view_epoch.as_ref().map(|v| v.value) != Some(at.view_epoch)
            || self.runtime.global_seed() != start.global_seed
            || self.runtime.next_replica_tick() != at.cut.next_tick
            || self.runtime.view_epoch() != at.view_epoch
            || start.replica_start_tick != at.cut.next_tick
            || snapshot.authoritative_tick != at.cut.next_tick
            || snapshot.view_epoch.as_ref().map(|v| v.value) != Some(at.view_epoch) {
            return Err(Fault::WrongCut);
        }
        ReplicaInbox::stage(at, at, Some(TickManaInbox::default()), |_| None, |_| false)?
            .install(at, &mut self.stepper.filtered.world, &mut self.fence)?;
        Ok(self)
    }

    pub fn stage_same_cut(
        mut self, previous: &FilteredReplicaWorld, previous_cut: ViewCut, expected: ViewCut,
        start: &TeamGameStart, snapshot: &FilteredTeamSnapshot, manifest: &TeamViewRebase,
        bytes: &[u8],
        life: impl FnMut(Entity, Entity) -> Option<(Life, Life)>,
        active: impl FnMut(&Request, u64) -> bool,
        // Must attest the complete decision set including denials, not only
        // individual rows. A team hash alone cannot provide this attestation.
        complete: impl FnOnce(ViewCut, &TickManaInbox) -> bool,
    ) -> Result<Self, Fault> {
        if previous_cut != expected || start.team_id != expected.team
            || start.global_seed != self.runtime.global_seed()
            || start.replica_start_tick != expected.cut.next_tick
            || manifest.team_id != expected.team || manifest.authoritative_tick != expected.cut.next_tick
            || manifest.view_epoch.as_ref().map(|v| v.value) != Some(expected.view_epoch)
            || manifest.authority_revision.as_ref().map(|r| r.value) != Some(expected.cut.revision)
            || manifest.resume_team_sequence != expected.resume_sequence {
            return Err(Fault::WrongCut);
        }
        self.runtime.apply_verified_rebase(snapshot, manifest, bytes).map_err(|_| Fault::BadPayload)?;
        {
            let prior = previous.world.try_fetch::<TickManaInbox>().ok_or(Fault::Missing)?;
            if !complete(expected, &prior) { return Err(Fault::Missing); }
        }
        self.stepper.rebootstrap(start, secure_replica_component_allowlist(),
            secure_replica_resource_allowlist(), self.runtime.world()).map_err(|_| Fault::BadPayload)?;
        rebuild_pulses(previous, &mut self.stepper.filtered, previous_cut, expected,
            &mut self.fence, life, active)?;
        Ok(self)
    }
}

// One row per reused ECS index. Absence means the original body. This table
// belongs to the world image, not the transient Respawns.fresh/armed queues.
#[derive(Clone, Default)]
pub struct Lives(HashMap<u32, (Entity, u64)>);

impl Lives {
    fn epoch(&self, e: Entity) -> u64 {
        self.0.get(&e.id()).filter(|(old,_)| *old == e).map_or(0, |(_,n)| *n)
    }
}

pub fn note_respawn(world: &mut World, e: Entity) {
    if !world.has_value::<Lives>() { world.insert(Lives::default()); }
    let mut lives = world.write_resource::<Lives>();
    let next = lives.epoch(e).checked_add(1).expect("life sequence exhausted");
    lives.0.insert(e.id(), (e, next));
    // Backend v2 note_respawn already calls inbox.invalidate_life.
}

pub fn life(world: &World, e: Entity) -> Option<Life> {
    if !world.entities().is_alive(e) { return None; }
    let team = world.read_storage::<crate::comp::Faction>().get(e).map(|f| f.team_id);
    Some(Life { team, incarnation: world.try_fetch::<Lives>().map_or(0, |l| l.epoch(e)) })
}

/// The outer rollback owner must save its matching world and this value together.
/// Never treat this value alone as a world rollback.
#[derive(Clone)]
pub struct PrivateCut {
    image: Checkpoint,
    lives: Lives,
    bound: Option<Arc<private_receive::PendingLives>>,
    paused: bool,
}

fn paused(world: &World) -> bool {
    world.try_fetch::<crate::comp::GamePause>().is_some_and(|p| p.is_paused)
}

impl PrivateCut {
    pub fn save(world: &World, cut: Cut, outstanding: usize) -> Result<Self, Fault> {
        if private_receive::dispatch_open(world) { return Err(Fault::WrongCut); }
        let image = capture(world, cut, outstanding, |e| life(world, e))?;
        let lives = world.try_fetch::<Lives>().map(|l| (*l).clone()).unwrap_or_default();
        let bound = private_receive::pending(world);
        if let Some(rows) = &bound { rows.check_retired(&image.inbox, cut.next_tick)?; rows.check(world, &image.inbox, None)?; }
        Ok(Self { image, lives, bound, paused: paused(world) })
    }

    pub fn rollback(&self, staged: &mut World, cut: Cut, fence: &mut Fence,
                    mut valid: impl FnMut(&Request) -> bool) -> Result<(), Fault> {
        if private_receive::dispatch_open(staged) { return Err(Fault::WrongCut); }
        if self.paused != paused(staged) { return Err(Fault::WrongCut); }
        let mut current = HashMap::new();
        for row in &self.image.inbox.replies {
            for e in [row.request.source, row.request.owner] {
                if let Some(mut stamp) = life(staged, e) {
                    // The world is staged from the matching historical cut.
                    // Reject an already installed, conflicting lifetime table.
                    if !staged.has_value::<Lives>() { stamp.incarnation = self.lives.epoch(e); }
                    if stamp.incarnation != self.lives.epoch(e) { return Err(Fault::WrongCut); }
                    current.insert(e, stamp);
                }
            }
        }
        if let Some(rows) = &self.bound {
            rows.check_retired(&self.image.inbox, cut.next_tick)?;
            rows.check(staged, &self.image.inbox, Some(&self.lives))?;
            if self.image.inbox.replies.iter().any(|r| !valid(&r.request)) { return Err(Fault::WrongCut); }
        }
        fence.restore(staged, &self.image, cut, |e| current.get(&e).copied(),
            |r| self.bound.is_some() || valid(r))?;
        private_receive::replace_pending(staged, self.bound.clone());
        staged.insert(self.lives.clone());
        Ok(())
    }
}

/// One-shot barrier request. No copying on normal frames.
pub struct SaveAt(pub Cut);
pub struct Saved(pub Result<PrivateCut, Fault>);

/// After PostScriptOutcomes + maintain on both sides. No extra settlement.
pub fn post_outcomes(world: &mut World) {
    if world.has_value::<super::decision_issue::Journal>() {
        let tick = world.read_resource::<crate::runtime::Tick>().0;
        let drained = world.try_fetch::<Vec<crate::comp::Outcome>>().is_some_and(|q| q.is_empty());
        super::decision_issue::complete(world,tick,drained);
    }
    let Some(SaveAt(cut)) = world.remove::<SaveAt>() else { return };
    let pending = world.try_fetch::<Vec<crate::comp::Outcome>>().map_or(0, |q| q.len());
    let result = PrivateCut::save(world, cut, pending);
    world.insert(Saved(result));
}

/// Both host and replica bypass script dispatch when lane delta is zero.
/// Retain only a continuous stretch of skipped ticks. Never renumber keys.
pub fn inactive(world: &mut World) {
    use crate::runtime::native::scripting::cast_mana::CastManaReceipts;
    // No process_outcomes on skipped ticks. Keep same-tick rows without creating a resource.
    if world.has_value::<CastManaReceipts>() {
        CastManaReceipts::begin(world);
    }
    let tick = world.read_resource::<crate::runtime::Tick>().0;
    if let Some(mut inbox) = world.try_fetch_mut::<TickManaInbox>() {
        if inbox.deferred_through != Some(tick) {
            let previous = inbox.deferred_through;
            let retain = |issued: u64| issued == tick ||
                previous.unwrap_or(issued).checked_add(1) == Some(tick);
            inbox.replies.retain(|r| retain(r.request.tick));
            inbox.settled.retain(|k| retain(k.0));
            inbox.deferred_through = Some(tick);
        }
    }
    post_outcomes(world);
}

/// Restore only into an independently staged matching world. On failure
/// discard the staging world; the active world and fence remain untouched.
pub fn restore_saved(
    saved: Saved, mut staged: World, expected: Cut, fence: &mut Fence,
    valid: impl FnMut(&Request) -> bool,
) -> Result<World, Fault> {
    saved.0?.rollback(&mut staged, expected, fence, valid)?;
    Ok(staged)
}

// Inside runtime::tick_checkpoint, after the v2 checkpoint implementation.
// This cut never leaves this stack. No packet field is used as a local world ID.
pub struct PendingRollback {
    saved: Saved,
    cut: Cut,
    identity: Lease,
}

struct LocalCut(Lease);

impl PendingRollback {
    /// Hold the old Specs world until the replacement (including pending data)
    /// is ready. Capture only at a completed simulation boundary.
    pub fn begin(world: &mut World, revision: u64, next_tick: u64) -> Result<Option<Self>, Fault> {
        if private_receive::dispatch_open(world) { return Err(Fault::WrongCut); }
        if !world.has_value::<TickManaInbox>() { return Ok(None); }
        // Rebase immediately following bootstrap: this world has not run a
        // step yet. It stays intact behind the swap, with no completed frame
        // to capture (its Tick already points at the next step).
        if world.read_resource::<crate::runtime::Tick>().0 == next_tick {
            validate(Cut { match_id: 0, revision, next_tick }, &world.read_resource::<TickManaInbox>())?;
            return Ok(None);
        }
        if world.has_value::<SaveAt>() || world.has_value::<Saved>() || world.has_value::<LocalCut>() {
            return Err(Fault::WrongCut);
        }
        let cut = Cut { match_id: 0, revision, next_tick };
        // Zero is reserved for the borrowed, in-process world. It cannot be
        // converted into a remote receipt or taken to another match.
        world.insert(SaveAt(cut));
        post_outcomes(world);
        let saved = world.remove::<Saved>().ok_or(Fault::Missing)?;
        if let Err(error) = &saved.0 { return Err(*error); }
        let identity = Fence::default().lease();
        world.insert(LocalCut(identity.clone()));
        Ok(Some(Self { saved, cut, identity }))
    }

    pub fn abort(self, old: &mut World, fence: &mut Fence) -> Result<(), Fault> {
        if !old.try_fetch::<LocalCut>().is_some_and(|s| Arc::ptr_eq(&(s.0).0, &self.identity.0)) {
            return Err(Fault::WrongCut);
        }
        old.remove::<LocalCut>();
        let captured = self.saved.0?;
        // The retained world was never advanced. Validate the script tag
        // against that world, not a new world's coincidentally equal handles.
        let mut allowed = HashSet::new();
        {
            let tags = old.read_storage::<crate::runtime::native::scripting::ScriptUnitTag>();
            for row in &captured.image.inbox.replies {
                let r = &row.request;
                if tags.get(r.source).is_some_and(|t| t.unit_id == r.script) {
                    allowed.insert((r.source, r.ordinal));
                } else {
                    return Err(Fault::WrongCut);
                }
            }
        }
        captured.rollback(old, self.cut, fence, |r| allowed.contains(&(r.source, r.ordinal)))
    }
}

/// In-process only. Source and destination use the same verified cut and
/// projection. Serialization and Debug are deliberately absent.
pub struct PrivateResume {
    domain: [u8; 16],
    snapshot: crate::game_proto::SnapshotId,
    player: u32,
    view: ViewCut,
    lease: Lease,
    previous: Option<FilteredReplicaWorld>,
    projected: Option<crate::private_wire::Decisions>,
}

impl PrivateResume {
    /// Construct only from the private decision provider, after validating
    /// completeness (including false decisions) against the authority.
    pub fn from_verified(
        snapshot: crate::game_proto::SnapshotId, player: u32, view: ViewCut,
        lease: Lease, previous: FilteredReplicaWorld,
        complete: impl FnOnce(&TickManaInbox) -> bool,
    ) -> Result<Self, Fault> {
        let domain: [u8; 16] = snapshot.match_instance_id.as_slice().try_into().map_err(|_| Fault::WrongCut)?;
        if domain == [0; 16] || view.team == 0 || view.view_epoch == 0 || view.session == 0
            || snapshot.team_id != view.team || snapshot.authoritative_tick != view.cut.next_tick
            || snapshot.view_epoch.as_ref().map(|v| v.value) != Some(view.view_epoch) {
            return Err(Fault::WrongCut);
        }
        {
            let local = previous.world.try_fetch::<TickManaInbox>().ok_or(Fault::Missing)?;
            validate(view.cut, &local)?;
            if !complete(&local) { return Err(Fault::Missing); }
        }
        let empty = {
            let inbox = previous.world.read_resource::<TickManaInbox>();
            inbox.replies.is_empty() && inbox.settled.is_empty() && inbox.deferred_through.is_none()
        };
        Ok(Self { domain, snapshot, player, view, lease, projected: None, previous: (!empty).then_some(previous) })
    }

    pub fn install(
        self, id: &crate::game_proto::SnapshotId, player: u32, expected: ViewCut,
        fresh: &mut FilteredReplicaWorld, fence: &mut Fence,
        active: impl FnMut(&Request, u64) -> bool,
    ) -> Result<(), Fault> {
        if self.snapshot != *id || self.domain.as_slice() != id.match_instance_id
            || player != self.player || expected != self.view || !fence.accepts(&self.lease) {
            return Err(Fault::WrongCut);
        }
        if let Some(rows) = self.projected {
            return private_receive::install(player, rows, expected, fresh, fence);
        }
        let Some(previous) = &self.previous else {
            return ReplicaInbox::stage(expected, self.view, Some(TickManaInbox::default()),
                |_| None, |_| false)?.install(expected, &mut fresh.world, fence);
        };
        // Read all destination stamps before the exclusive world install.
        let lives: HashMap<_,_> = fresh.entities.0.values().filter_map(|entry|
            life(&fresh.world, entry.entity).map(|stamp| (entry.entity, stamp))).collect();
        rebuild_pulses(previous, fresh, self.view, expected, fence,
            |a,b| Some((life(&previous.world,a)?, *lives.get(&b)?)), active)
    }
}

/// Prepared by a trusted receiver for this one connection. Not Clone,
/// not an event, and never read from the unverified TeamGameStart metadata.
pub struct Delivery {
    pub proof: PrivateResume,
    pub expected: ViewCut,
    pub active: Box<dyn FnMut(&Request, u64) -> bool + Send + Sync>,
}

impl Delivery {
    pub fn install(self, id: &crate::game_proto::SnapshotId, player: u32,
                   sequence: u64, fresh: &mut FilteredReplicaWorld, current: &Fence) -> Result<Fence, Fault> {
        if sequence != self.expected.resume_sequence { return Err(Fault::WrongCut); }
        let mut fence = Fence(current.0.clone());
        self.proof.install(id, player, self.expected, fresh, &mut fence, self.active)?;
        Ok(fence)
    }
}

pub fn has_local_inbox(world: &World) -> bool { world.has_value::<TickManaInbox>() }

#[path="private_receive.rs"]
pub mod private_receive;
