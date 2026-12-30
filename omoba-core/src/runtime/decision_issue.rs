//! Private, authority-only witnesses. Do not register in replica worlds.
use super::{tick_checkpoint::{life, Life}, native::scripting::{ScriptUnitTag,
    tick_mana::{Request, Reply, TickManaInbox}}};
use crate::comp::{CProperty,PlayerOwner};
use specs::{Entity,World,WorldExt};
use std::collections::{HashMap,HashSet};

type Key = (u64,Entity,u32);
type Pulse = (u8,u64,u32,u32,u32,u32,u32,u32,i64,i64,u16,String);
fn handle(e: Entity)->(u32,u32) { (e.id(), e.gen().id() as u32) }
fn owner(w: &World,e: Entity)->Option<u32> {
    w.read_storage::<PlayerOwner>().get(e).map(|o| o.player_id).filter(|p| *p != 0)
}
fn alive(w: &World,e: Entity)->bool {
    w.entities().is_alive(e) && w.read_storage::<CProperty>().get(e)
        .is_some_and(|p| p.hp.raw()>0)
}

#[derive(Clone)]
struct Issue {
    request: Request,
    player: u32,
    order: u64,
    target: Entity,
    lives: [Life;3],
    result: Option<bool>,
}
impl Issue {
    fn witness(w: &World,r: &Request)->Option<Self> {
        if r.ordinal >= 64 || r.context.len()>4096 || r.script.is_empty() || r.script.len()>256
            || !(1..=256).contains(&r.ability.len()) || !(1..=256).contains(&r.slot.len()) {return None;}
        let (v,order,s,g,o,h,t,j,cost,damage,count,name): Pulse = serde_json::from_str(&r.context).ok()?;
        if v!=1 || (s,g)!=handle(r.source) || (o,h)!=handle(r.owner) || r.amount.raw()!=cost
            || cost<=0 || damage<=0 || count==0 || r.ability!=name {return None;}
        let target = w.entities().entity(t);
        if handle(target)!=(t,j) || ![r.source,r.owner,target].into_iter().all(|e| alive(w,e)) {return None;}
        let player = owner(w,r.source)?;
        if owner(w,r.owner)?!=player || w.read_storage::<ScriptUnitTag>().get(r.source)?.unit_id!=r.script {return None;}
        let lives=[life(w,r.source)?,life(w,r.owner)?,life(w,target)?];
        let team=r.issued_team.filter(|t| *t>0)?;
        if lives[0].team!=Some(team) || lives[1].team!=Some(team) || lives[2].team?==team {return None;}
        Some(Self {request:r.clone(),player,order,target,lives,result:None})
    }
    fn agrees(&self,r:&Request)->bool {
        let q=&self.request;
        (q.tick,q.source,q.ordinal,q.owner,q.issued_team,q.amount)==(r.tick,r.source,r.ordinal,r.owner,r.issued_team,r.amount)
            && q.script==r.script && q.slot==r.slot && q.ability==r.ability && q.context==r.context
    }
    fn current(&self,w:&World)->bool {
        let r=&self.request;
        [r.source,r.owner,self.target].into_iter().zip(self.lives).all(|(e,l)| life(w,e)==Some(l) && alive(w,e))
            && owner(w,r.source)==Some(self.player) && owner(w,r.owner)==Some(self.player)
            && w.read_storage::<ScriptUnitTag>().get(r.source).is_some_and(|t| t.unit_id==r.script)
    }
}

#[derive(Clone,Default)]
pub struct Journal {
    entries: HashMap<Key,Issue>,
    invalid: HashSet<Key>,
    completed: Option<u64>,
    image: Option<TickManaInbox>,
    had_inbox: bool,
    removed: HashSet<Key>,
    exits: HashMap<Key,Exit>,
    consumed: Option<u64>,
}

// At the end of parallel script dispatch, BEFORE the outcome queue is consumed.
pub fn issued(w:&World, requests:&[Request]) {
    let Some(mut log)=w.try_fetch_mut::<Journal>() else {return};
    for r in requests {
        let key=(r.tick,r.source,r.ordinal);
        if let Some(row)=Issue::witness(w,r) {
            if log.entries.insert(key,row).is_none() {continue;}
        }
        log.invalid.insert(key);
    }
}

// Called only after the real owner-group winners have been joined.
pub fn decided(w:&World,reply:&Reply) {
    let Some(mut log)=w.try_fetch_mut::<Journal>() else {return};
    let r=&reply.request;
    let key=(r.tick,r.source,r.ordinal);
    if let Some(row)=log.entries.get_mut(&key) {
        if row.agrees(r) && row.result.replace(reply.paid).is_none() {return;}
    }
    log.invalid.insert(key);
}

// No actor lookup is needed to route a row to its original recipient.
#[derive(Clone,Copy,Eq,PartialEq)]
pub enum Exit { Retired, Cancel }

// Only the real pre-spend rejection branch may retire an unadmitted issue.
// A vanished result, duplicate key or mismatched request remains an error.
pub fn unadmitted(w:&World,r:&Request) {
    let Some(mut log)=w.try_fetch_mut::<Journal>() else {return};
    let k=(r.tick,r.source,r.ordinal);
    if log.entries.get(&k).is_some_and(|row| row.result.is_none() && row.agrees(r)) {
        log.entries.remove(&k);
    } else {
        log.invalid.insert(k);
    }
}

fn ended(w:&World,e:Entity,stamp:Life)->bool {
    if !w.entities().is_alive(e) {return true;}
    if life(w,e).is_some_and(|now| now.incarnation!=stamp.incarnation) {return true;}
    w.read_storage::<CProperty>().get(e).is_some_and(|p|p.hp.raw()<=0)
}

// Called immediately before the existing invalidate_life. A missing row
// without this witness is not proof that the original reply was canceled.
pub fn invalidating(w:&World,e:Entity) {
    let Some(mut log)=w.try_fetch_mut::<Journal>() else {return};
    let Some(inbox)=w.try_fetch::<TickManaInbox>() else {return};
    for reply in &inbox.replies {
        let r=&reply.request;
        if r.source!=e && r.owner!=e {continue;}
        let k=(r.tick,r.source,r.ordinal);
        if let Some(row)=log.entries.get(&k) {
            if row.result==Some(reply.paid) && row.agrees(r) && log.removed.insert(k) {continue;}
        }
        log.invalid.insert(k);
    }
}

pub fn complete(w:&World, tick:u64, drained:bool) {
    let Some(mut log)=w.try_fetch_mut::<Journal>() else {return};
    log.completed=None;
    log.image=None;
    let mut image=if w.has_value::<TickManaInbox>() {
        log.had_inbox=true;
        (*w.read_resource::<TickManaInbox>()).clone()
    } else if log.had_inbox {return;} else {TickManaInbox::default()};
    let Some(next)=tick.checked_add(1) else {return};
    let pending:HashSet<_>=image.settled.iter().copied().collect();
    let required=|k:&Key| k.0==tick || image.deferred_through==Some(tick);
    let missing=log.entries.keys().any(|k|required(k) && !pending.contains(k))
        || log.invalid.iter().any(required);
    if missing || !drained || pending.len()!=image.settled.len() {return;}
    log.entries.retain(|k,_|pending.contains(k));
    log.invalid.retain(|k|pending.contains(k));
    log.removed.retain(|k|pending.contains(k));
    log.exits.retain(|k,_|pending.contains(k));
    if !log.invalid.is_empty() || pending.len()!=log.entries.len() {return;}
    let mut seen=HashSet::new();
    let mut slots=HashSet::new();
    for reply in &image.replies {
        let r=&reply.request;
        let k=(r.tick,r.source,r.ordinal);
        let Some(row)=log.entries.get(&k) else {return};
        if row.result!=Some(reply.paid) || !row.agrees(r) || !seen.insert(k)
            || log.removed.contains(&k) || log.exits.contains_key(&k) {return;}
    }
    let mut exits=log.exits.clone();
    for &k in &image.settled {
        let Some(row)=log.entries.get(&k) else {return};
        let r=&row.request;
        if !image.valid_cut(k.0,next) || row.result.is_none() || k.2>=64
            || !slots.insert((k.1,r.slot.as_str())) {return;}
        if !seen.contains(&k) && !log.removed.contains(&k) && !exits.contains_key(&k) {return;}
        if ended(w,r.source,row.lives[0]) {
            exits.insert(k,Exit::Retired);
        } else if !exits.contains_key(&k) && (ended(w,r.owner,row.lives[1]) || ended(w,row.target,row.lives[2])) {
            exits.insert(k,Exit::Cancel);
        }
        if !seen.contains(&k) && !exits.contains_key(&k) {return;}
    }
    // Commit only after the entire evidence set is consistent. Keep settled
    // keys and original payment facts; no second charge, refund or event.
    if !exits.is_empty() {
        let keep=|p:&Reply| !exits.contains_key(&(p.request.tick,p.request.source,p.request.ordinal));
        image.replies.retain(keep);
        w.write_resource::<TickManaInbox>().replies.retain(keep);
    }
    log.exits=exits;
    log.completed=Some(next);
    log.image=Some(image);
}

impl Journal {
    pub fn image(&self,next:u64)->Option<&TickManaInbox> {
        if self.completed!=Some(next) {return None;}
        self.image.as_ref()
    }
    pub fn recipient(&self,key:Key)->Option<(u32,u32)> {
        let row=self.entries.get(&key)?;
        Some((row.player,row.request.issued_team?.try_into().ok()?))
    }
    pub fn withdrawn(&self,key:Key)->Option<(Exit,&Request,u64,bool)> {
        let row=self.entries.get(&key)?;
        Some((*self.exits.get(&key)?,&row.request,row.order,row.result?))
    }
    pub fn source_current(&self,w:&World,key:Key)->bool {
        let Some(row)=self.entries.get(&key) else {return false};
        life(w,key.1)==Some(row.lives[0]) && alive(w,key.1) && owner(w,key.1)==Some(row.player)
            && w.read_storage::<ScriptUnitTag>().get(key.1).is_some_and(|t| t.unit_id==row.request.script)
    }
    pub fn witness(&self,w:&World,key:Key)->Option<(u64,Entity)> {
        let row=self.entries.get(&key)?;
        if self.exits.contains_key(&key) || !row.current(w) {return None;}
        Some((row.order,row.target))
    }
}

// Active, owner-local suppressions are distinct from mana replies. They
// neither install a synthetic owner nor grant a spawn capability.
pub struct CancelSlot {
    pub slot:String, pub order:u64, pub paid:bool,
}
pub fn take_cancelled(w:&World)->HashMap<Entity,Vec<CancelSlot>> {
    let mut due=HashMap::<Entity,Vec<CancelSlot>>::new();
    let Some(mut log)=w.try_fetch_mut::<Journal>() else {return due};
    let tick=w.read_resource::<super::Tick>().0;
    let resumed=log.image.as_ref().is_some_and(|i| i.deferred_through==Some(tick))
        && tick.checked_add(1).is_some_and(|next|log.completed==Some(next));
    if (!resumed && log.completed!=Some(tick)) || log.consumed==Some(tick)
        || w.read_resource::<crate::comp::GamePause>().is_paused {return due;}
    // Dispatch has begun. Neither a new projection nor a rollback capture
    // may use this old cut until post_outcomes seals a new one. Previously
    // frozen network bytes and immutable historical checkpoints are separate.
    log.consumed=Some(tick);
    log.completed=None;
    let Some(image)=log.image.take() else {return due};
    for &k in &image.settled {
        if k.0>=tick {continue;}
        if let Some((Exit::Cancel,r,order,paid))=log.withdrawn(k) {
            if log.source_current(w,k) {
                due.entry(k.1).or_default().push(CancelSlot {slot:r.slot.clone(),order,paid});
            }
        }
    }
    due
}
