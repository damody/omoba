use kcp::budget::{Budget,Lease,Way,Status};
use std::{collections::HashMap,io,sync::{Arc,Mutex},time::{Duration,Instant},net::SocketAddr};

#[derive(Clone,Default)]
pub struct Seats(Arc<Mutex<HashMap<u32,(Arc<Budget>,u64)>>>);
#[derive(Debug)]
struct Bound { budget:Arc<Budget>, lease:Lease, draining:bool, playing:bool }
#[derive(Clone,Default,Debug)]
pub struct Lane(Arc<Mutex<Option<Bound>>>);
impl Lane {
    // Called under the authority seat lock; separate generation per player, per match.
    pub fn install(&self,seats:&Seats,player:u32)->Result<(),String>{
        let mut lane=self.0.lock().map_err(|_|"lane poisoned")?;
        if lane.is_some(){return Err("lane already used".into())}
        let mut book=seats.0.lock().map_err(|_|"book poisoned")?;
        let (budget,lease)=if let Some((budget,g))=book.get_mut(&player){
            let next=g.checked_add(1).ok_or("generation exhausted")?;
            let lease=budget.rejoin(next).ok_or("stale seat")?;
            *g=next;
            (budget.clone(),lease)
        }else{
            let (b,l)=Budget::for_player(1,player);let b=Arc::new(b);
            book.insert(player,(b.clone(),1));(b,l)
        };
        *lane=Some(Bound{budget,lease,draining:false,playing:false});
        Ok(())
    }
    pub fn end_bootstrap(&self){
        if let Some(b)=self.0.lock().unwrap().as_mut(){if !b.playing{b.draining=true}}
    }
    pub(crate) fn active(&self)->bool{self.0.lock().unwrap().is_some()}
    pub(crate) fn writable(&self)->bool{
        self.0.lock().unwrap().as_ref().is_none_or(|b|!b.draining)
    }
    pub(crate) fn join_ready_downlink<O:io::Write>(&self,k:&mut kcp::Kcp<O>,bytes:&[u8])->bool{
        static ENABLED: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
        if !*ENABLED.get_or_init(|| std::env::var_os("OM_KCP_DOWNLINK_TAIL_JOIN").as_deref()
            ==Some(std::ffi::OsStr::new("1"))) { return false; }
        let Ok(lane)=self.0.lock() else { return false; };
        lane.as_ref().is_some_and(|b| b.playing && !b.draining && b.budget.current(b.lease)
            && k.join_ready_downlink20(bytes))
    }
    pub(crate) fn pump<O:io::Write>(&self,k:&mut kcp::Kcp<O>,socket:&tokio::net::UdpSocket,
        peer:SocketAddr)->io::Result<Instant>{
        let mut guard=self.0.lock().map_err(|_|io::ErrorKind::BrokenPipe)?;
        let b=guard.as_mut().ok_or(io::ErrorKind::NotConnected)?;
        if !b.budget.current(b.lease){return Err(io::ErrorKind::BrokenPipe.into())}
        loop {
            if b.draining&&k.drained20(){
                b.lease=b.budget.playing(b.lease).ok_or(io::ErrorKind::BrokenPipe)?;
                b.draining=false;b.playing=true;
            }
            match k.datagram20(crate::utils::now_millis(),&b.budget,b.lease,Way::Down,socket,peer)?{
                Some(Status::Sent)=>continue,

                Some(Status::Retired)=>return Err(io::ErrorKind::BrokenPipe.into()),
                Some(Status::NeedWritable)=>return Ok(Instant::now()+Duration::from_millis(1)),
                None=>return Ok(Instant::now()+Duration::from_millis(10)),
            }
        }

    }
}
