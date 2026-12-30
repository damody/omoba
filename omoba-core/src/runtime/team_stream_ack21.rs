// Included inside runtime::team_stream. Only the authorized per-socket
// route owns its wait. No snapshot credentials enter the team replay ring.
use crate::private_wire::Binding as Cut21;
use crate::game_proto::{SnapshotId as Id21, TeamRebaseAck as Ack21};

#[derive(Default)]
struct Wait21 {
    assembling: Option<Id21>,
    last: Option<Cut21>,
    armed: bool,
    sent: Option<(Arc<[u8]>,Arc<[u8]>)>,
}

#[derive(PartialEq,Eq)]
pub enum AckResult21 { Ignored, Applied, RetryNeeded }

impl TeamStreamRouter {
    // A new chunk group invalidates the preceding receipt, even before the
    // manifest has been produced. Do not use the ring's expired lower bound
    // as an acknowledgement of the real manifest.
    pub fn chunk21(&mut self, id:&str, snapshot:&Id21) -> bool {
        let Some(route)=self.sessions.get_mut(id) else {return false};
        if !route.binding.active || !route.binding.secure_match_capability
            || route.binding.protocol!=MatchProtocol::SelectiveV2
            || route.binding.authenticated_team_id!=snapshot.team_id {return false;}
        let Some(epoch)=snapshot.view_epoch.as_ref().map(|v|v.value) else {return false};
        if epoch<route.binding.current_view_epoch || epoch==0 {return false;}
        let w=self.private21.entry(id.to_owned()).or_default();
        if let Some(last)=w.last {
            if snapshot.match_instance_id.as_slice()!=last.instance || epoch<last.epoch
                || snapshot.authoritative_tick<last.next_tick {return false;}
            if matches_id(last,snapshot) {return w.armed && w.assembling.is_none();}
            if epoch==last.epoch && snapshot.monotonic_snapshot_ordinal<=last.ordinal {return false;}
        }
        if let Some(old)=&w.assembling {
            if old==snapshot {return true;}
            if old.match_instance_id!=snapshot.match_instance_id
                || old.view_epoch.as_ref().is_some_and(|v|v.value>epoch)
                || old.authoritative_tick>snapshot.authoritative_tick
                || (old.view_epoch==snapshot.view_epoch && old.monotonic_snapshot_ordinal>=snapshot.monotonic_snapshot_ordinal)
            {return false;}
        }
        w.armed=false;
        w.sent=None;
        w.assembling=Some(snapshot.clone());
        route.rebase_resume_sequence=None;
        true
    }

    // The manifest and the wait become visible together under the router
    // guard. One (team,epoch,sequence) can never refer to two different cuts.
    pub fn publish21(&mut self,id:&str,b:Cut21,raw:Arc<[u8]>,emit:impl FnOnce()->Option<Arc<[u8]>>)->bool {
        let Some(route)=self.sessions.get_mut(id) else {return false};
        let Some(w)=self.private21.get_mut(id) else {return false};
        if !w.assembling.as_ref().is_some_and(|s|matches_id(b,s))
            || b.session==0 || b.player==0 || b.instance==[0;16] || b.tag!=0x23
            || b.team!=route.binding.authenticated_team_id || !route.binding.active
            || !route.binding.secure_match_capability || b.epoch<route.binding.current_view_epoch
            || w.last.is_some_and(|last|last.instance!=b.instance || last.session!=b.session
                || last.player!=b.player || b.epoch<last.epoch || b.sequence<last.sequence
                || (b.epoch==last.epoch && b.sequence==last.sequence))
            {return false;}
        let Some(frame)=emit() else {return false};
        route.binding.current_view_epoch=b.epoch;
        route.rebase_resume_sequence=Some(b.sequence);
        w.last=Some(b);
        w.assembling=None;
        w.armed=true;
        w.sent=Some((raw,frame));
        true
    }

    pub fn repeat21(&self,id:&str,domain:[u8;16],player:u32,generation:u64,
        raw:&[u8])->Option<Arc<[u8]>> {
        let w=self.private21.get(id)?;
        let b=w.last?;
        let (manifest,frame)=w.sent.as_ref()?;
        if !w.armed || w.assembling.is_some() || b.instance!=domain || b.player!=player
            || b.session!=generation || manifest.as_ref()!=raw {return None;}
        Some(frame.clone())
    }

    pub fn ack21(&mut self,id:&str,domain:[u8;16],player:u32,generation:u64,ack:&Ack21,
        enqueue:impl FnOnce(Vec<Arc<[u8]>>)->bool)->AckResult21 {
        use AckResult21::*;
        let Some(route)=self.sessions.get_mut(id) else {return Ignored};
        let Some(w)=self.private21.get_mut(id) else {return Ignored};
        let Some(b)=w.last else {return Ignored};
        if !w.armed || w.assembling.is_some() || !route.binding.active
            || !route.binding.secure_match_capability || route.binding.protocol!=MatchProtocol::SelectiveV2
            || route.binding.authenticated_team_id!=b.team || route.binding.current_view_epoch!=b.epoch
            || b.player!=player || b.instance!=domain || b.session!=generation
            || ack.team_id!=b.team || ack.view_epoch.as_ref().map(|v|v.value)!=Some(b.epoch)
            || ack.resume_team_sequence!=b.sequence || route.rebase_resume_sequence!=Some(b.sequence)
        {return Ignored;}
        w.sent=None;
        if !ack.manifest_verified {
            w.armed=false;
            return RetryNeeded;
        }
        let mut replay=Vec::new();
        if let Some(ring)=self.rings.get(&b.team) {
            for frame in ring.frames.iter().filter(|f| f.sequence>=b.sequence) {
                if frame.team_id!=b.team || frame.replica_tick<b.next_tick
                    || b.sequence.checked_add(replay.len() as u64)!=Some(frame.sequence) {
                    w.armed=false;
                    return RetryNeeded;
                }
                replay.push(frame.bytes.clone());
            }
        }
        if !enqueue(replay) {
            w.armed=false;
            return RetryNeeded;
        }
        w.armed=false;
        route.rebase_resume_sequence=None;
        Applied
    }
}
fn matches_id(b:Cut21,s:&Id21)->bool {
    b.instance.as_slice()==s.match_instance_id && b.schema==s.snapshot_schema_version
        && b.team==s.team_id && Some(b.epoch)==s.view_epoch.as_ref().map(|e|e.value)
        && b.next_tick==s.authoritative_tick && b.ordinal==s.monotonic_snapshot_ordinal
}
// A private replay must belong to the installed player cut. Do not share
// the team's request-id-only response cache across seats or incarnations.
impl TeamStreamRouter {
    pub fn player_replay21(&mut self, id:&str, b:Cut21, from:u64) -> Option<ReplayLookup> {
        let r=self.sessions.get(id)?;
        if !r.binding.active || !r.binding.secure_match_capability
            || r.binding.protocol!=MatchProtocol::SelectiveV2
            || r.binding.authenticated_team_id!=b.team || r.binding.current_view_epoch!=b.epoch
            || r.rebase_resume_sequence.is_some() || from<b.sequence {return None;}
        if let Some(w)=self.private21.get(id) {
            if w.armed || w.assembling.is_some() || w.last!=Some(b) {return None;}
        } else if b.tag!=0x20 {return None;}
        let ring=self.rings.get(&b.team)?;
        let oldest=ring.frames.front()?.sequence;
        if from<oldest {
            self.begin_filtered_rebase(id,oldest);
            return Some(ReplayLookup::FilteredRebaseRequired{oldest_retained_sequence:Some(oldest)});
        }
        let mut frames=Vec::new();
        for frame in ring.frames.iter().filter(|f|f.sequence>=from) {
            if frame.team_id!=b.team || frame.replica_tick<b.next_tick
                || from.checked_add(frames.len() as u64)!=Some(frame.sequence) {
                self.begin_filtered_rebase(id,from);
                return Some(ReplayLookup::FilteredRebaseRequired{oldest_retained_sequence:Some(from)});
            }
            frames.push(frame.bytes.clone());
        }
        Some(ReplayLookup::Exact(frames))
    }
}
