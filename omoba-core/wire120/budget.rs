//! One per match/player. Keep across reconnects and all sockets of that seat.
use std::{io,sync::Mutex,time::{Duration,Instant}};
pub const MAX_UDP:usize=1400;
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub enum Way { Down=0, Up=1 }
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub enum Phase { Opening=0, Rejoin=1, Playing=2 }
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub struct Lease { owner:u64, generation:u64, phase:Phase }
impl Lease {
    pub(crate) fn is_playing(self)->bool { self.phase==Phase::Playing }
}
#[derive(Debug,PartialEq,Eq)]
pub enum Status { Sent, NeedWritable, Retired }
#[derive(Debug)]
struct Seat {
    network_frame:u64, next_frame:Instant,
    replica:Option<u64>, player:u32, trace:bool,
    current:Lease, totals:[[u64;2];3],
    recent:std::collections::VecDeque<(Instant,Way,u32)>,
    round_trip:Option<std::time::Duration>,
}
/// One second of a player's own connection, as `[up, down]`.
#[derive(Clone,Copy,Debug,Default,PartialEq,Eq)]
pub struct Usage {pub packets:[u32;2],pub bytes:[u32;2]}
impl Seat {
    fn carried(&mut self,way:Way,bytes:usize,now:Instant) {
        self.recent.push_back((now,way,bytes as u32));
        while self.recent.front().is_some_and(|row|now.duration_since(row.0)>=std::time::Duration::from_secs(1)) {self.recent.pop_front();}
    }
}
#[derive(Debug)]
pub struct Budget(Mutex<Seat>);
/// Snapshot of work already in KCP before the current UDP try_send.
pub(crate) struct AckReady {
    pub(crate) pending_ack: usize,
    pub(crate) ack: usize,
    pub(crate) queue_parts: usize,
    pub(crate) head_bytes: usize,
    pub(crate) fresh_room: usize,
    pub(crate) fresh_bytes: usize,
    pub(crate) retries: usize,
    pub(crate) window_open: bool,
}

pub(crate) fn ack_ready_enabled() -> bool {
    static ENABLED: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ENABLED.get_or_init(|| std::env::var_os("OM_ACK_READY_DIAG").as_deref()
        == Some(std::ffi::OsStr::new("1")))
}

fn rto_trace_full() -> Option<bool> {
    static FULL: std::sync::OnceLock<Option<bool>> = std::sync::OnceLock::new();
    *FULL.get_or_init(|| match std::env::var("OM_ACK_RTO_DIAG").as_deref() {
        Ok("1") => Some(true),
        Ok("pair") => Some(false),
        _ => None,
    })
}

impl Budget {
    pub fn current(&self,l:Lease)->bool {self.0.lock().is_ok_and(|s|s.current==l)}
    pub fn opening(generation:u64)->(Self,Lease) {Self::for_player(generation,0)}
    pub fn for_player(generation:u64,player:u32)->(Self,Lease){
        use std::sync::atomic::{AtomicU64,Ordering};
        static NEXT:AtomicU64=AtomicU64::new(1);
        let owner=NEXT.try_update(Ordering::Relaxed,Ordering::Relaxed,|x|x.checked_add(1)).expect("seat id exhausted");
        let current=Lease{owner,generation,phase:Phase::Opening};
        (Self(Mutex::new(Seat{current,network_frame:0,next_frame:Instant::now(),replica:None,player,trace:std::env::var_os("OM_W7_UDP30").as_deref()==Some(std::ffi::OsStr::new("1")),totals:[[0;2];3],recent:Default::default(),round_trip:None})),current)
    }
    pub fn rejoin(&self,generation:u64)->Option<Lease>{
        let mut s=self.0.lock().ok()?;
        if generation<=s.current.generation{return None}
        s.replica=None;
        s.current=Lease{owner:s.current.owner,generation,phase:Phase::Rejoin};
        Some(s.current)
    }
    // Drain bootstrap before this barrier. Never retag queued packets.
    pub fn playing(&self,old:Lease)->Option<Lease>{
        let mut s=self.0.lock().ok()?;
        if s.current!=old||old.phase==Phase::Playing{return None}
        s.current.phase=Phase::Playing;
        Some(s.current)
    }
    /// A datagram the player's own end sent or took in.
    pub fn carried(&self,way:Way,bytes:usize,now:Instant) {
        if let Ok(mut s)=self.0.lock() {s.carried(way,bytes,now);}
    }
    /// The last second up to `now`.
    /// The round trip as it was when the match began: no datagram is acknowledged by itself after that.
    pub fn measured(&self,round_trip:Option<std::time::Duration>) {
        if let Ok(mut s)=self.0.lock() {s.round_trip=round_trip.or(s.round_trip);}
    }
    pub fn round_trip(&self)->Option<std::time::Duration> {self.0.lock().ok()?.round_trip}
    pub fn usage(&self,now:Instant)->Option<Usage> {
        let s=self.0.lock().ok()?;
        let mut out=Usage::default();
        for (_,way,bytes) in s.recent.iter().filter(|row|now.duration_since(row.0)<std::time::Duration::from_secs(1)) {
            let i=usize::from(*way==Way::Down);
            out.packets[i]+=1;out.bytes[i]+=bytes;
        }
        Some(out)
    }
    pub fn counts(&self)->Option<[[u64;2];3]>{Some(self.0.lock().ok()?.totals)}
    // The closure is exactly one nonblocking try_send_to, never a queue or write_all.
    // Keep the prepared batch in KCP on NeedWritable, commit only on Sent.
    pub(crate) fn attempt(&self,lease:Lease,way:Way,packet:&[u8],ready:Option<AckReady>,
        append_rto:impl FnOnce(&mut String, bool),
        send:impl FnOnce(&[u8])->io::Result<usize>)->io::Result<Status>{
        if packet.is_empty()||packet.len()>MAX_UDP{return Err(io::ErrorKind::InvalidInput.into())}
        let mut s=self.0.lock().map_err(|_|io::Error::other("seat closed"))?;
        if lease!=s.current{return Ok(Status::Retired)}
        let i=way as usize;
        let active=lease.phase==Phase::Playing;
        // The clock cannot advance between selection and a successful UDP write.
        let authority=if active && way==Way::Down {
            Some(DOWN_TICK.read().map_err(|_|io::Error::other("tick clock"))?)
        }else{None};
        // Observability only. Missing or repeated ticks never delay a send.
        let tick=authority.as_ref().map(|t| **t).unwrap_or(Some(s.network_frame));
        let before=if s.trace{qpc()}else{0};
        match send(packet){
            Ok(n) if n==packet.len()=>{
                let stamp=if s.trace{qpc()}else{0};

                drop(authority);
                if way==Way::Up {s.carried(way,n,Instant::now());}
                s.totals[lease.phase as usize][i]+=1;
                if s.trace {
                    let number=s.totals[lease.phase as usize][i];
                    let player=s.player; let replica=s.replica.unwrap_or_default();
                    drop(s);
                    let word=|k:usize|packet.get(k..k+4).map(|b|u32::from_le_bytes([b[0],b[1],b[2],b[3]])).unwrap_or_default();
                    use std::fmt::Write as _;
                    let mut line=String::with_capacity(256); let _=writeln!(line,
                        "W7UDP p={} g={} phase={} dir={} n={} tick={} bytes={} qpc={} cmd={} ts={} sn={} conv={} before_qpc={} applied={}",
                        player,lease.generation,lease.phase as u8,i,number,tick.unwrap_or_default(),n,stamp,
                        packet.get(4).copied().unwrap_or_default(),word(8),word(12),word(0),before,replica);
                    if let Some(r) = ready.filter(|_| active) {
                        line.pop(); // append to the existing W7UDP record, then restore its newline
                        let _ = writeln!(line,
                            " ready_ack={} send_ack={} ready_parts={} head_bytes={} fresh_room={} fresh_bytes={} retries={} window_open={}",
                            r.pending_ack, r.ack, r.queue_parts, r.head_bytes,
                            r.fresh_room, r.fresh_bytes, r.retries, u8::from(r.window_open));
                    }
                    if let Some(full) = active.then(rto_trace_full).flatten() {
                        line.pop(); // append to the existing background trace record
                        append_rto(&mut line, full);
                        line.push('\n');
                    }
                    trace_line(line);
                }
                Ok(Status::Sent)
            }

            Ok(_)=>Err(io::Error::other("partial UDP datagram")),
            Err(e) if e.kind()==io::ErrorKind::WouldBlock=>Ok(Status::NeedWritable),
            Err(e)=>Err(e),
        }
    }
}

// One authority per server process. Per-player replica clocks live in Budget.
static DOWN_TICK:std::sync::RwLock<Option<u64>>=std::sync::RwLock::new(None);
pub fn authority_tick(tick:u64){
    static TRACE:std::sync::OnceLock<bool>=std::sync::OnceLock::new();
    let trace=*TRACE.get_or_init(||std::env::var("OM_W7_UDP30").as_deref()==Ok("1"));
    let Ok(mut t)=DOWN_TICK.write() else{return};
    if t.is_some_and(|v|tick<=v){return}
    *t=Some(tick);
    if trace {
        let stamp=qpc();
        drop(t);
        use std::fmt::Write as _;
        let mut line=String::with_capacity(256); let _=writeln!(line,"W7TICK tick={} qpc={}",tick,stamp);
        trace_line(line);
    }
}
#[cfg(windows)]
fn qpc()->i64 {
    #[link(name="kernel32")]
    extern "system"{fn QueryPerformanceCounter(t:*mut i64)->i32;}
    let mut t=0;
    if unsafe{QueryPerformanceCounter(&mut t)}==0 {0} else {t}
}
#[cfg(not(windows))]
fn qpc()->i64 {0}

impl Budget {
    // Called on every client pump turn, independently of receive/decode,
    // credits, packet availability and game simulation. No packet is generated.
    pub fn network_turn(&self,lease:Lease,now:Instant){
        if let Ok(mut s)=self.0.lock(){
            if s.current!=lease || lease.phase!=Phase::Playing || now<s.next_frame{return;}
            let frame=Duration::from_nanos(33_333_334);
            let missed=now.duration_since(s.next_frame).as_nanos()/frame.as_nanos();
            let frames=u32::try_from(missed+1).unwrap_or(u32::MAX);
            s.network_frame=s.network_frame.saturating_add(u64::from(frames));
            s.next_frame+=frame*frames;
            if s.trace{
                use std::fmt::Write as _;
                let mut line=String::with_capacity(256); let _=writeln!(line,"W7CLIENTFRAME p={} g={} tick={} qpc={}",s.player,lease.generation,s.network_frame,qpc());
                trace_line(line);
            }
        }
    }
    pub fn replica_tick(&self,lease:Lease,tick:u64){
        if let Ok(mut s)=self.0.lock(){
            if (lease.owner,lease.generation)==(s.current.owner,s.current.generation)
                && s.replica.is_none_or(|v|tick>v){s.replica=Some(tick)}
        }
    }
}

pub fn stamp21(stage:&str,p:u32,team:u32,epoch:u64,tick:u64,replica:u64,seq:u64){
    stamp21_detail(stage, p, team, epoch, tick, replica, seq, None);
}

pub fn stamp21_detail(
    stage: &str, p: u32, team: u32, epoch: u64, tick: u64, replica: u64, seq: u64,
    detail: Option<std::fmt::Arguments<'_>>,
) {
    #[cfg(windows)] {
        static FREQ:std::sync::OnceLock<i64>=std::sync::OnceLock::new();
        let freq=*FREQ.get_or_init(||{
            if std::env::var_os("OM_W7_UDP30").as_deref()!=Some(std::ffi::OsStr::new("1")) {return 0;}
            #[link(name="kernel32")]
            extern "system"{fn QueryPerformanceFrequency(x:*mut i64)->i32;}
            let mut f=0;
            if unsafe{QueryPerformanceFrequency(&mut f)}==0 {0}else{f}
        });
        if freq<=0{return;}
        let now=qpc();
        use std::fmt::Write as _;
        let mut line=String::with_capacity(448); let _=writeln!(line,"W21Q stage={stage} p={p} team={team} epoch={epoch} tick={tick} replica={replica} seq={seq} qpc={now} freq={freq}");
        // W21Q remains the inline observation. Preserve every sample, report
        // previous producer timings on this thread without a second stderr write.
        #[link(name="kernel32")]
        extern "system" {
            fn GetCurrentThreadId() -> u32;
            fn GetCurrentThread() -> *mut std::ffi::c_void;
            fn QueryThreadCycleTime(thread:*mut std::ffi::c_void, cycles:*mut u64) -> i32;
        }
        std::thread_local! {
            static PRIOR: std::cell::Cell<(i64,i64,i64,i64)> = const { std::cell::Cell::new((0,0,0,0)) };
        }
        let tid=unsafe{GetCurrentThreadId()};
        let mut cycles=0;
        if unsafe{QueryThreadCycleTime(GetCurrentThread(),&mut cycles)}==0 { cycles=0; }
        let (prev,ready,locked,end)=PRIOR.with(|v|v.get());
        let _=writeln!(line,"W23CPU p={p} tick={tick} stage={stage} qpc={now} tid={tid} cycles={cycles} prev={prev} ready={ready} locked={locked} end={end}");
        if let Some(detail) = detail {
            let _ = writeln!(line, "FEAPPLY p={p} team={team} epoch={epoch} tick={tick} replica={replica} seq={seq} qpc={now} freq={freq} {detail}");
        }
        let ready=qpc();
        let locked=trace_line(line);
        PRIOR.with(|v|v.set((now,ready,locked,qpc())));
    }
}

// Each traced process installs one sink for network and tick diagnostics.
// A record retains its producer timestamps, including both lines of W21Q/W23CPU.
struct Output {
    tx: std::sync::mpsc::Sender<(i64,String)>,
    worker: std::thread::JoinHandle<io::Result<()>>,
    users: usize,
}
static OUTPUT: Mutex<Option<Output>> = Mutex::new(None);

fn trace_line(mut line:String)->i64 {
    use std::io::Write;
    let slot=OUTPUT.lock().unwrap_or_else(|e|e.into_inner());
    if let Some(out)=slot.as_ref() {
        let locked=qpc();
        match out.tx.send((locked,line)) {
            Ok(())=>return locked,
            Err(e)=>line=e.0.1,
        }
    }
    drop(slot);
    let mut sink=std::io::stderr().lock();
    let locked=qpc();
    let _=sink.write_all(line.as_bytes());
    locked
}

/// Record the periodic Exact audit through the same writer as the network trace.
pub fn trace_lane_audit(mut line: String) {
    use std::fmt::Write;
    let _ = writeln!(line, " qpc={}", qpc());
    trace_line(line);
}

pub struct TraceOutput(bool);
pub fn trace_output()->io::Result<TraceOutput> {
    let enabled = ["OM_W7_UDP30", "OM_LANE_STATS"].iter()
        .any(|key| std::env::var_os(key).as_deref() == Some(std::ffi::OsStr::new("1")));
    if !enabled {
        return Ok(TraceOutput(false));
    }
    let mut slot=OUTPUT.lock().unwrap_or_else(|e|e.into_inner());
    if let Some(out)=slot.as_mut(){
        out.users+=1;
    }else{
        let (tx,rx)=std::sync::mpsc::channel::<(i64,String)>();
        let worker=std::thread::Builder::new().name("network-trace".into()).spawn(move ||{
            use std::io::Write;
            let stderr=std::io::stderr();
            let (mut n,mut queue,mut write,mut at)=(0u64,0,0,0);
            let mut lane_records=0u64;
            let mut error=None;
            for (stamp,line) in rx {
                let begin=qpc();
                queue=queue.max(begin-stamp);
                if let Err(e)=stderr.lock().write_all(line.as_bytes()){
                    error.get_or_insert(e);
                }
                let elapsed=qpc()-begin;
                if elapsed>write {write=elapsed;at=stamp;}
                if line.starts_with("LANE28 ") { lane_records+=1; } else { n+=1; }
            }
            if let Some(e)=error{return Err(e);}
            let mut sink=stderr.lock();
            writeln!(sink,"W28IO records={n} max_queue_qpc={queue} max_write_qpc={write} write_origin_qpc={at} lane_records={lane_records}")?;
            sink.flush()
        })?;
        *slot=Some(Output{tx,worker,users:1});
    }
    Ok(TraceOutput(true))
}
impl TraceOutput {
    pub fn finish(&mut self)->io::Result<()> {
        if !std::mem::take(&mut self.0){return Ok(());}
        let mut slot=OUTPUT.lock().unwrap_or_else(|e|e.into_inner());
        let out=slot.as_mut().expect("registered trace output");
        out.users-=1;
        if out.users!=0{return Ok(());}
        let out=slot.take().unwrap();
        drop(slot);
        drop(out.tx);
        out.worker.join().map_err(|_|io::Error::other("trace writer panicked"))?
    }
}
impl Drop for TraceOutput {
    fn drop(&mut self){
        if let Err(e)=self.finish(){
            use std::io::Write;
            let _=writeln!(std::io::stderr(),"W28IO drain failed {e}");
        }
    }
}
