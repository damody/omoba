// Appended inside kcp 0.5.3's kcp module. Do not mix legacy flush and this path.
use crate::budget::{ack_ready_enabled,AckReady,Budget,Lease,Way,Status,MAX_UDP};

/// How often the server sends what it has queued during a match. Not a limit: a bundle is
/// always sent whole, however many datagrams it takes, and resends never wait for one.
const BUNDLE_MS: u32 = 100;
/// About a tick: see `nudge20`.
const NEAR_MS: u32 = 34;
const SLACK_MS: u32 = 10;
/// A hole must outlast plain reordering before it is reported.
const GAP_MS: u32 = 15;
/// Between two reports of the same hole.
const ASK_AGAIN_MS: u32 = 60;
/// The server confirms with its next bundle; this is for when it has nothing to send.
const SERVER_CONFIRM_MS: u32 = BUNDLE_MS + 30;
/// A silent client still says once in a while what it has. This also keeps home routers from
/// closing the path and lets the server tell an idle player from a dead one (30 s).
const CLIENT_CONFIRM_MS: u32 = 4_000;
/// Nothing new to send for this long: repeat the last segment, so that a lost tail is noticed.
const TAIL_MS: u32 = 300;
const RETRY_MAX_MS: u32 = 1_000;

fn bundle_ms() -> u32 {
    static MS: std::sync::OnceLock<u32> = std::sync::OnceLock::new();
    *MS.get_or_init(|| std::env::var("OM_NET_BUNDLE_MS").ok().and_then(|v| v.parse().ok())
        .filter(|ms| (10..=500).contains(ms)).unwrap_or(BUNDLE_MS))
}

/// During a match neither side acknowledges each datagram. Every datagram names the next segment
/// its sender waits for, which confirms all before it; a receiver speaks up on its own only about
/// a hole, about a repeat (its confirmation was lost), or when it was silent for too long.
#[derive(Default)]
struct Quiet {
    /// Something arrived again that was already here.
    repeat: bool,
    /// The last `rcv_nxt` the peer was told.
    confirmed: u32,
    owed_since: Option<u32>,
    gap_since: Option<u32>,
    asked: Option<u32>,
    /// When the next bundle may start, and what is left of the one being sent.
    bundle_due: Option<u32>,
    bundle_left: usize,
    /// The bundle starting now was sent early.
    hurried: bool,
    last_fresh: u32,
}

/// What the receiving half has to say in this turn.
#[derive(Clone,Copy,Default)]
struct Speak { gap: bool, confirm: bool }

impl<O:Write> Kcp<O>{
    /// Join a write already ready on the same playing downlink to its unsent
    /// byte-stream tail. Never repack a numbered segment or wait for a carrier.
    pub fn join_ready_downlink20(&mut self, bytes: &[u8]) -> bool {
        if bytes.is_empty() || bytes.len() >= 512 - KCP_OVERHEAD as usize || self.waiting_conv() {
            return false;
        }
        let Some(tail) = self.snd_queue.back_mut() else { return false; };
        let room = (self.mss as usize).saturating_sub(tail.data.len());
        if tail.frg != 0 || tail.xmit != 0 || bytes.len() > room {
            return false;
        }
        tail.data.extend_from_slice(bytes);
        true
    }
    /// The FIFO owner retains the untouched suffix. None means wait for ACK/window.
    /// On non-stream KCP the reader still consumes length-framed bytes across writes.
    pub fn enqueue20(&mut self, bytes:&[u8])->KcpResult<Option<usize>>{
        if bytes.is_empty(){return Ok(Some(0))}
        let slots=usize::from(self.snd_wnd.min(self.rmt_wnd)).saturating_sub(self.wait_snd());
        if slots==0{return Ok(None)}
        let n=bytes.len().min(65536).min(slots.min(KCP_WND_RCV as usize-1)*self.mss);
                // This lane is a length-prefixed byte stream. Every new segment
        // is independently receivable, including the tail of a large write.
        let start=self.snd_queue.len();
        let sent=self.send(&bytes[..n])?;
        for part in self.snd_queue.iter_mut().skip(start){part.frg=0;}
        Ok(Some(sent))
    }

    /// Do not switch phases with unacknowledged opening or recovery data.
    pub fn drained20(&self)->bool {
        self.wait_snd()==0 && self.acklist.is_empty() && self.probe==0 && self.buf.is_empty()
    }

    fn speak(&mut self, now:u32, way:Way)->Speak {
        let (wait,many)=match way {
            Way::Up=>(CLIENT_CONFIRM_MS,u32::from(self.rcv_wnd)/4),
            Way::Down=>(SERVER_CONFIRM_MS,u32::MAX),
        };
        let hole=self.rcv_buf.front().is_some_and(|seg|seg.sn!=self.rcv_nxt);
        let q=&mut self.quiet;
        let owed=self.rcv_nxt.wrapping_sub(q.confirmed);
        if owed==0 && !q.repeat {q.owed_since=None}
        let confirm=(owed!=0 || q.repeat) && {
            let since=*q.owed_since.get_or_insert(now);
            timediff(now,since)>=wait as i32 || owed>=many || (q.repeat && way==Way::Up)
        };
        if !hole {q.gap_since=None;q.asked=None}
        let gap=hole && timediff(now,*q.gap_since.get_or_insert(now))>=GAP_MS as i32
            && q.asked.is_none_or(|at|timediff(now,at)>=ASK_AGAIN_MS as i32);
        Speak{gap,confirm}
    }

    /// The round trip measured while every datagram was still acknowledged; `None` before the first.
    pub fn round_trip20(&self)->Option<std::time::Duration> {
        (self.rx_srtt!=0).then(||std::time::Duration::from_millis(u64::from(self.rx_srtt)))
    }

    /// What is queued leaves at once; the rhythm starts anew from there.
    pub fn hurry20(&mut self) {(self.quiet.bundle_due,self.quiet.hurried)=(None,true)}

    /// What is queued leaves now if its bundle is due within a tick anyway: the same bundle, a little
    /// earlier, instead of one that just misses it.
    pub fn nudge20(&mut self, now:u32) {
        if self.quiet.bundle_due.is_some_and(|due|timediff(due,now)<=NEAR_MS as i32) {self.hurry20()}
    }

    /// Whether unsent bytes may leave now. The server collects them into bundles.
    fn may_send_fresh(&mut self, now:u32, way:Way)->bool {
        let queued:usize=self.snd_queue.iter().map(|part|part.data.len()).sum();
        if way==Way::Up || queued==0 {return queued!=0}
        let q=&mut self.quiet;
        if q.bundle_left==0 {
            let period=bundle_ms();
            let due=q.bundle_due.unwrap_or(now);
            if timediff(now,due)<0 {return false}
            // Keep the rhythm; start it anew after a pause.
            let due=if timediff(now,due)>=period as i32 {now} else {due};
            // A windup of whole bundles ends just as one is due; without the slack it would miss it.
            let slack=if std::mem::take(&mut q.hurried) {SLACK_MS} else {0};
            q.bundle_due=Some(due.wrapping_add(period+slack));
            q.bundle_left=queued;
        }
        true
    }

    /// One scheduling turn. Rebuild on wake so an incoming ACK can cancel a retry.
    pub fn datagram20(&mut self, now:u32, seat:&Budget, lease:Lease, way:Way,
        socket:&tokio::net::UdpSocket, peer:std::net::SocketAddr)->io::Result<Option<Status>>{
        if self.mtu>MAX_UDP||!self.buf.is_empty(){return Err(io::ErrorKind::InvalidInput.into())}
        self.current=now;
        self.updated=true;
        self.ts_flush=now.wrapping_add(self.interval);
        self.probe_wnd_size();
        let mut buf=BytesMut::with_capacity(self.mtu);
        let mut h=KcpSegment{conv:self.conv,cmd:KCP_CMD_ACK,wnd:self.wnd_unused(),una:self.rcv_nxt,..Default::default()};
        let mut acks=0;
        let quiet=lease.is_playing();
        let speak=if quiet {self.speak(now,way)} else {Speak::default()};
        let fresh_allowed=!quiet || self.may_send_fresh(now,way);
        if speak.gap {
            // What is here beyond the hole; the sender resends what is missing before it.
            for seg in &self.rcv_buf {
                if buf.len()+24>self.mtu{break}
                h.sn=seg.sn;h.ts=seg.ts;h.encode(&mut buf);
            }
        } else if speak.confirm {
            h.cmd=KCP_CMD_WINS;h.encode(&mut buf);h.cmd=KCP_CMD_ACK;
        }
        for &(sn,ts) in self.acklist.iter().filter(|_|!quiet) {
            if buf.len()+24>self.mtu{break}
            h.sn=sn;h.ts=ts;h.encode(&mut buf);acks+=1;
        }
        let mut probes=0;
        for (bit,cmd) in [(KCP_ASK_SEND,KCP_CMD_WASK),(KCP_ASK_TELL,KCP_CMD_WINS)]{
            if self.probe&bit!=0&&buf.len()+24<=self.mtu{
                h.cmd=cmd;h.encode(&mut buf);probes|=bit;
            }
        }
        let mut window=self.snd_wnd.min(self.rmt_wnd);
        if !self.nocwnd{window=window.min(self.cwnd.max(1))}
        let limit=if self.fastresend>0{self.fastresend}else{u32::MAX};
        let mut retries=Vec::new();
        let mut room=true;
        for (i,old) in self.snd_buf.iter().enumerate(){
            if old.xmit==0{return Err(io::ErrorKind::InvalidData.into())}
            let timeout=if quiet && way==Way::Down {
                // Unconfirmed is normal here; only a silent sender has to check its tail.
                i+1==self.snd_buf.len() && timediff(now,self.quiet.last_fresh)>=TAIL_MS as i32
                    && timediff(now,old.ts)>=TAIL_MS as i32
            } else {timediff(now,old.resendts)>=0};
            let missing=if quiet {old.fastack>0}
                else {old.fastack>=limit&&(self.fastlimit==0||old.xmit<=self.fastlimit)};
            if !timeout && !missing {continue}
            if buf.len()+old.encoded_len()>self.mtu{room=false;break}
            let mut next=old.clone();
            next.ts=now;next.wnd=h.wnd;next.una=h.una;next.xmit+=1;
            if timeout{
                next.rto+=if self.nodelay{next.rto/2}else{next.rto.max(self.rx_rto)};
            }
            if !timeout || quiet {next.fastack=0}
            if quiet {
                // The link is given up by silence (LINK_LOST_AFTER), not by a count of resends.
                next.xmit=next.xmit.min(self.dead_link.saturating_sub(1));
                next.rto=next.rto.min(RETRY_MAX_MS);
            }
            next.resendts=now.wrapping_add(next.rto);
            next.encode(&mut buf);
            retries.push((i,next,timeout));
        }
        // Pack only unsent bytes. The ACK/retry prefix and outstanding SNs
        // remain immutable. No FIFO consumption until try_send_to succeeds.
        let mut fresh=None;
        let sn=self.snd_nxt;
        let window_open = timediff(sn,self.snd_una.wrapping_add(window as u32)) < 0;
        let fresh_room = if room { self.mss.min(self.mtu.saturating_sub(buf.len()+24)) } else { 0 };
        if room && window_open && fresh_allowed {
            let space=fresh_room;
            let mut bytes=BytesMut::with_capacity(space);
            for part in &self.snd_queue {
                if bytes.len()==space {break}
                if part.frg!=0 || part.data.is_empty(){return Err(io::ErrorKind::InvalidData.into())}
                bytes.extend_from_slice(&part.data[..part.data.len().min(space-bytes.len())]);
            }
            if !bytes.is_empty(){
                let mut next=KcpSegment::new_with_data(bytes);
                next.conv=self.conv;next.cmd=KCP_CMD_PUSH;next.ts=now;next.wnd=h.wnd;
                next.sn=sn;next.una=h.una;next.xmit=1;
                // In a match the confirmation comes with the server's next bundle.
                next.rto=if quiet {(self.rx_rto+SERVER_CONFIRM_MS).min(RETRY_MAX_MS)} else {self.rx_rto};
                next.resendts=now.wrapping_add(next.rto).wrapping_add(if self.nodelay{0}else{self.rx_rto>>3});
                next.encode(&mut buf);fresh=Some(next);
            }
        }
        if buf.is_empty(){return Ok(None)}
        let ready = ack_ready_enabled().then(|| AckReady {
            pending_ack: self.acklist.len(),
            ack: acks,
            queue_parts: self.snd_queue.len(),
            head_bytes: self.snd_queue.front().map_or(0, |part| part.data.len()),
            fresh_room,
            fresh_bytes: fresh.as_ref().map_or(0, |part| part.data.len()),
            retries: retries.len(),
            window_open,
        });
        let status=seat.attempt(lease,way,&buf,ready,|line,full| {
            use std::fmt::Write as _;

            let _ = write!(line,
                " rto_now_ms={} rto_peer_wnd={} rto_effective_wnd={} rto_inflight={} rto_queued={} rto_ack_pending={} rto_ack_una={}",
                now, self.rmt_wnd, window, self.snd_buf.len(), self.snd_queue.len(),
                self.acklist.len(), self.rcv_nxt);
            if full {
                let _ = write!(line,
                    " rto_current_ms={} rto_srtt_ms={} rto_var_ms={} rto_una={} rto_nxt={} rto_probe={}",
                    self.rx_rto, self.rx_srtt, self.rx_rttval, self.snd_una, self.snd_nxt, probes);
                if let Some(seg) = self.snd_buf.iter().min_by_key(|seg| timediff(seg.resendts, now)) {
                    let _ = write!(line, " rto_earliest={}:{}:{}", seg.sn, seg.resendts,
                        timediff(seg.resendts, now));
                } else {
                    line.push_str(" rto_earliest=-");
                }
            }

            line.push_str(" rto_ack=");
            if acks == 0 {
                line.push('-');
            }
            for (index, (sn, ts)) in self.acklist.iter().take(acks).enumerate() {
                if index != 0 {
                    line.push(',');
                }
                let _ = write!(line, "{sn}:{ts}");
            }

            line.push_str(" rto_push=");
            if retries.is_empty() && fresh.is_none() {
                line.push('-');
            }
            for (ordinal, (index, seg, timeout)) in retries.iter().enumerate() {
                if ordinal != 0 {
                    line.push(',');
                }
                let cause = if *timeout { 'T' } else { 'A' };
                let previous = &self.snd_buf[*index];
                let _ = write!(line, "{cause}:{}:{}:{}:{}:{}:{}:{}", seg.sn, seg.ts,
                    seg.xmit, seg.rto, seg.resendts, previous.resendts, previous.fastack);
            }
            if let Some(seg) = fresh.as_ref() {
                if !retries.is_empty() {
                    line.push(',');
                }
                let _ = write!(line, "F:{}:{}:{}:{}:{}:-:-", seg.sn, seg.ts,
                    seg.xmit, seg.rto, seg.resendts);
            }
        },|b|socket.try_send_to(b,peer))?;
        if status!=Status::Sent{return Ok(Some(status))}
        if quiet {
            self.acklist.clear();
            let q=&mut self.quiet;
            q.confirmed=self.rcv_nxt;q.owed_since=None;q.repeat=false;
            if speak.gap {q.asked=Some(now)}
            if let Some(seg)=&fresh {
                q.last_fresh=now;
                q.bundle_left=q.bundle_left.saturating_sub(seg.data.len());
            }
        } else {
            self.acklist.drain(..acks);
            self.quiet.confirmed=self.rcv_nxt;
        }
        self.probe&=!probes;
        let (mut lost,mut fast)=(false,false);
        for (idx,seg,timeout) in retries{
            if timeout{self.xmit+=1;lost=true}else{fast=true}
            if seg.xmit>=self.dead_link{self.state=-1}
            self.snd_buf[idx]=seg;
        }
        if let Some(seg)=fresh {
            let mut left=seg.data.len();
            while left>0 {
                let front=self.snd_queue.front_mut().expect("staged bytes");
                if left<front.data.len(){let _=front.data.split_to(left);break}
                left-=front.data.len();
                self.snd_queue.pop_front();
            }
            self.snd_nxt=self.snd_nxt.wrapping_add(1);
            if seg.xmit>=self.dead_link{self.state=-1}
            self.snd_buf.push_back(seg);
        }
        if fast{
            self.ssthresh=(self.snd_nxt.wrapping_sub(self.snd_una) as u16/2).max(KCP_THRESH_MIN);
            self.cwnd=self.ssthresh.saturating_add(limit as u16);
            self.incr=self.cwnd as usize*self.mss;
        }
        if lost{self.ssthresh=(window/2).max(KCP_THRESH_MIN);self.cwnd=1;self.incr=self.mss}
        if self.cwnd==0{self.cwnd=1;self.incr=self.mss}
        Ok(Some(status))
    }
}

#[cfg(test)]
mod ready_downlink_tests {
    use super::*;

    #[test]
    fn only_ready_small_write_fits_unsent_tail() {
        let mut kcp=Kcp::new(1,Vec::new());
        kcp.set_mtu(1400).unwrap();
        assert!(!kcp.join_ready_downlink20(b"alone"));
        assert_eq!(kcp.enqueue20(&[7; 1200]).unwrap(),Some(1200));
        assert!(!kcp.join_ready_downlink20(&[8; 177]));
        assert!(kcp.join_ready_downlink20(&[8; 176]));
        assert_eq!(kcp.snd_queue.len(),1);
        let tail=kcp.snd_queue.back().unwrap();
        assert_eq!(tail.data.len()+KCP_OVERHEAD as usize,1400);
        assert!(tail.data[..1200].iter().all(|&v|v==7));
        assert!(tail.data[1200..].iter().all(|&v|v==8));
        assert!(!kcp.join_ready_downlink20(b"over MTU"));
    }

    #[test]
    fn excludes_full_size_message_and_numbered_in_flight_tail() {
        let mut kcp=Kcp::new(1,Vec::new());
        assert_eq!(kcp.enqueue20(b"existing").unwrap(),Some(8));
        assert!(!kcp.join_ready_downlink20(&[0; 488]));
        let mut old=kcp.snd_queue.pop_back().unwrap();
        old.xmit=1;
        kcp.snd_buf.push_back(old);
        assert!(!kcp.join_ready_downlink20(b"never change a retransmit"));
        assert_eq!(kcp.snd_buf.back().unwrap().data.as_ref(),b"existing");
    }

    #[test]
    fn same_turn_already_coalesces_and_full_window_tail_can_join() {
        let runtime=tokio::runtime::Builder::new_current_thread().enable_all().build().unwrap();
        runtime.block_on(async {
            let sender=tokio::net::UdpSocket::bind("127.0.0.1:0").await.unwrap();
            let receiver=tokio::net::UdpSocket::bind("127.0.0.1:0").await.unwrap();
            sender.writable().await.unwrap();
            let peer=receiver.local_addr().unwrap();
            for join in [false,true] {
                let (budget,opening)=Budget::opening(1);
                let lease=budget.playing(opening).unwrap();
                let mut kcp=Kcp::new(7,Vec::new());
                kcp.set_mtu(1400).unwrap();
                assert_eq!(kcp.enqueue20(&[3;1310]).unwrap(),Some(1310));
                if join {
                    kcp.snd_wnd=1;
                    assert_eq!(kcp.enqueue20(&[5;50]).unwrap(),None);
                    assert!(kcp.join_ready_downlink20(&[5;50]));
                }
                else { assert_eq!(kcp.enqueue20(&[5;50]).unwrap(),Some(50)); }
                let mut sizes=Vec::new();
                let mut plain=Vec::new();
                while kcp.datagram20(1,&budget,lease,Way::Down,&sender,peer).unwrap()==Some(Status::Sent) {
                    let mut datagram=[0;1400];
                    let n=tokio::time::timeout(std::time::Duration::from_secs(1),receiver.recv(&mut datagram)).await.unwrap().unwrap();
                    sizes.push(n);
                    let mut at=0;
                    while at<n {
                        assert_eq!(datagram[at+4],KCP_CMD_PUSH);
                        let len=u32::from_le_bytes(datagram[at+20..at+24].try_into().unwrap()) as usize;
                        plain.extend_from_slice(&datagram[at+24..at+24+len]);
                        at+=24+len;
                    }
                }
                assert!(plain==[vec![3;1310],vec![5;50]].concat());
                assert_eq!(sizes,[1384]);
            }
        });
    }
}

#[cfg(test)]
mod quiet_tests {
    use super::*;

    struct Side { kcp:Kcp<Vec<u8>>, seat:Budget, lease:Lease, way:Way, socket:tokio::net::UdpSocket,
        peer:std::net::SocketAddr, sent:Vec<(u32,usize)>, plain:Vec<u8> }
    impl Side {
        fn new(way:Way,socket:tokio::net::UdpSocket,peer:std::net::SocketAddr)->Self {
            let (seat,opening)=Budget::opening(1);
            let lease=seat.playing(opening).unwrap();
            let mut kcp=Kcp::new(7,Vec::new());
            kcp.set_wndsize(2048,2048);kcp.set_nodelay(true,10,2,true);
            kcp.rmt_wnd=2048; // as told while joining
            Side{kcp,seat,lease,way,socket,peer,sent:vec![],plain:vec![]}
        }
        fn turn(&mut self,now:u32) {
            for _ in 0..200 {
                let before=self.seat.counts().unwrap()[2][self.way as usize];
                match self.kcp.datagram20(now,&self.seat,self.lease,self.way,&self.socket,self.peer).unwrap() {
                    Some(Status::Sent)=>{
                        assert_eq!(self.seat.counts().unwrap()[2][self.way as usize],before+1);
                        self.sent.push((now,0));
                    }
                    _=>return,
                }
            }
            panic!("a turn never ends");
        }
    }

    /// Runs both ends against a clock of our own.
    fn play(ms:u32, orders:&[u32])->(Side,Side,Vec<u8>) {
        let runtime=tokio::runtime::Builder::new_current_thread().enable_all().build().unwrap();
        runtime.block_on(async {
            let a=tokio::net::UdpSocket::bind("127.0.0.1:0").await.unwrap();
            let b=tokio::net::UdpSocket::bind("127.0.0.1:0").await.unwrap();
            a.writable().await.unwrap();b.writable().await.unwrap();
            let (at_a,at_b)=(a.local_addr().unwrap(),b.local_addr().unwrap());
            let mut server=Side::new(Way::Down,a,at_b);
            let mut client=Side::new(Way::Up,b,at_a);
            // One way takes 20 ms.
            let mut air:Vec<(u32,Way,Vec<u8>)>=vec![];
            let (mut said,mut tick)=(vec![],0u32);
            for now in (0..ms+4000).step_by(5) {
                if now<ms && now*30/1000>=tick {
                    tick+=1;
                    let frame:Vec<u8>=(0..300+(tick%7)*60).map(|i|(i*31+tick) as u8).collect();
                    assert_eq!(server.kcp.enqueue20(&frame).unwrap(),Some(frame.len()));
                    said.extend(frame);
                }
                if orders.contains(&now) {client.kcp.enqueue20(&now.to_le_bytes()).unwrap();}
                for way in [Way::Down,Way::Up] {
                    let (side,other)=if way==Way::Down {(&mut server,&client.socket)} else {(&mut client,&server.socket)};
                    let from=side.sent.len();
                    side.turn(now);
                    for k in from..side.sent.len() {
                        let mut raw=[0;1500];
                        let n=tokio::time::timeout(std::time::Duration::from_secs(1),other.recv(&mut raw)).await.unwrap().unwrap();
                        side.sent[k].1=n;
                        air.push((now+20,way,raw[..n].to_vec()));
                    }
                }
                let (due,rest):(Vec<_>,Vec<_>)=air.into_iter().partition(|p|p.0<=now);
                air=rest;
                for (_,way,raw) in due {
                    let side=if way==Way::Down {&mut client} else {&mut server};
                    side.kcp.current=now;
                    assert_eq!(side.kcp.input(&raw).unwrap(),raw.len());
                    let mut buf=[0;65536];
                    while let Ok(n)=side.kcp.recv(&mut buf) {side.plain.extend_from_slice(&buf[..n]);}
                }
            }
            (server,client,said)
        })
    }

    #[test]
    fn a_silent_player_sends_nothing_and_the_server_ten_bundles_a_second() {
        let (server,client,said)=play(10_000,&[]);
        assert!(client.plain==said);
        let during=|side:&Side|side.sent.iter().filter(|s|s.0<10_000).count();
        assert_eq!(during(&client),2,"one confirmation every four seconds");
        // 300..660 B per tick, three ticks to a bundle: one or two datagrams.
        assert!((100..=200).contains(&during(&server)),"{}",during(&server));
        let starts:std::collections::BTreeSet<u32>=server.sent.iter().filter(|s|s.0<10_000).map(|s|s.0).collect();
        assert!((99..=101).contains(&starts.len()),"{} bundles",starts.len());
    }

    #[test]
    fn an_order_costs_one_datagram_and_no_confirmation() {
        let orders=[1005,2300,2350,4000];
        let (server,client,said)=play(6_000,&orders);
        assert!(client.plain==said);
        assert_eq!(server.plain,orders.iter().flat_map(|o|o.to_le_bytes()).collect::<Vec<_>>());
        assert_eq!(client.sent.iter().filter(|s|s.0<6_000).map(|s|s.0).collect::<Vec<_>>(),orders);
        let (alone,..)=play(6_000,&[]);
        assert_eq!(server.sent.len(),alone.sent.len(),"a confirmation of its own");
    }

    #[test]
    fn a_long_silence_is_confirmed_before_the_server_gives_up() {
        let (_,client,said)=play(40_000,&[]);
        assert!(client.plain==said);
        let at:Vec<u32>=client.sent.iter().filter(|s|s.0<40_000).map(|s|s.0).collect();
        assert_eq!(at.len(),9,"{at:?}");
    }
}
