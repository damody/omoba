// Appended inside kcp 0.5.3's kcp module. Do not mix legacy flush and this path.
use crate::budget::{ack_ready_enabled,AckReady,Budget,Lease,Way,Status,MAX_UDP};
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
        for &(sn,ts) in &self.acklist{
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
            let timeout=timediff(now,old.resendts)>=0;
            if !timeout && !(old.fastack>=limit&&(self.fastlimit==0||old.xmit<=self.fastlimit)){continue}
            if buf.len()+old.encoded_len()>self.mtu{room=false;break}
            let mut next=old.clone();
            next.ts=now;next.wnd=h.wnd;next.una=h.una;next.xmit+=1;
            if timeout{
                next.rto+=if self.nodelay{next.rto/2}else{next.rto.max(self.rx_rto)};
            }else{next.fastack=0}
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
        if room && window_open {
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
                next.sn=sn;next.una=h.una;next.xmit=1;next.rto=self.rx_rto;
                next.resendts=now.wrapping_add(self.rx_rto).wrapping_add(if self.nodelay{0}else{self.rx_rto>>3});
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
        self.acklist.drain(..acks);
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
