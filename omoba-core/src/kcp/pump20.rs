use super::outbound::Activity;
use std::{
    io,
    net::SocketAddr,
    sync::Arc,
    time::{Duration, Instant},
};
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt, DuplexStream},
    net::UdpSocket,
    sync::oneshot,
};
use w7kcp::{
    budget::{Budget, Lease, Status, Way},
    Kcp,
};

/// Owned by one runtime across reconnects, never global or keyed only by a player number.
pub struct Seat {
    budget: Arc<Budget>,
    lease: Option<Lease>,
    generation: u64,
    player: u32,
    peer: SocketAddr,
}
impl Seat {
    pub fn new(player: u32, peer: SocketAddr) -> Self {
        let (budget, lease) = Budget::for_player(1,player);
        Self {
            budget: Arc::new(budget),
            lease: Some(lease),
            generation: 1,
            player,
            peer,
        }
    }
    pub(super) fn acquire(
        &mut self,
        player: u32,
        peer: SocketAddr,
    ) -> io::Result<(Arc<Budget>, Lease)> {
        if player == 0 || player != self.player || peer != self.peer {
            return Err(io::ErrorKind::PermissionDenied.into());
        }
        if let Some(l) = self.lease.take() {
            return Ok((self.budget.clone(), l));
        }
        self.generation = self
            .generation
            .checked_add(1)
            .ok_or(io::ErrorKind::InvalidData)?;
        let l = self
            .budget
            .rejoin(self.generation)
            .ok_or(io::ErrorKind::NotConnected)?;
        Ok((self.budget.clone(), l))
    }
}
pub(super) struct Control {
    pub ready: oneshot::Sender<oneshot::Sender<()>>,
    pub done: oneshot::Receiver<()>,
    pub abort: tokio::task::AbortHandle,
}
pub(super) fn start(
    udp: UdpSocket,
    peer: SocketAddr,
    budget: Arc<Budget>,
    lease: Lease,
    activity: Activity,
) -> (DuplexStream, Control) {
    let (app, pump) = tokio::io::duplex(128 * 1024);
    let (ready, rx) = oneshot::channel();
    let (end, done) = oneshot::channel();
    let task = tokio::spawn(async move {
        match run(pump, udp, peer, budget, lease, activity, rx).await {
            Ok(()) => {
                let _ = end.send(());
            }
            Err(e) => log::warn!("client KCP pump stopped: {e}"),
        }
    });
    (
        app,
        Control {
            ready,
            done,
            abort: task.abort_handle(),
        },
    )
}
async fn run(
    pipe: DuplexStream,
    udp: UdpSocket,
    peer: SocketAddr,
    budget: Arc<Budget>,
    mut lease: Lease,
    activity: Activity,
    mut transition: oneshot::Receiver<oneshot::Sender<()>>,
) -> io::Result<()> {
    let mut conv = rand::random::<u32>();
    while conv == 0 {
        conv = rand::random()
    }
    let mut kcp = Kcp::new(conv, io::sink());
    // Room for more than the tolerated outage: nothing is confirmed packet by packet in a match.
    kcp.set_wndsize(2048, 2048);
    kcp.set_nodelay(true, 10, 1, true);
    let (mut from_app, mut to_app) = tokio::io::split(pipe);
    let mut input = [0u8; 1501];
    let mut buf = [0u8; 1300];
    let (mut sent, mut len) = (0, 0);
    let mut recv = Vec::new();
    let mut pos = 0;
    let mut eof = false;
    let mut playing = false;
    let mut gate = None;
    let start = Instant::now();
    let mut last_receive = start;
    let mut blocked = false;
    loop {
        if playing {budget.network_turn(lease,Instant::now());}
        if !budget.current(lease) {
            return Err(io::ErrorKind::NotConnected.into());
        }
        if kcp.is_dead_link() || last_receive.elapsed() >= crate::lockstep_timing::LINK_LOST_AFTER {
            return Err(io::ErrorKind::TimedOut.into());
        }
        // Poll once for already-buffered application traffic before flushing ACKs.
        // Pending means send now, without a timer or an extra scheduling turn.
        if playing && !blocked && !eof && sent==len {
            use std::{pin::Pin,task::Poll};
            use tokio::io::{AsyncRead,ReadBuf};
            let mut read=ReadBuf::new(&mut buf);
            std::future::poll_fn(|cx|match Pin::new(&mut from_app).poll_read(cx,&mut read) {
                Poll::Pending=>Poll::Ready(Ok(())),
                Poll::Ready(res)=>{
                    len=read.filled().len();sent=0;eof=len==0;
                    Poll::Ready(res)
                }
            }).await?;
        }
        if sent < len {
            if let Some(n) = kcp.enqueue20(&buf[sent..len]).map_err(io::Error::other)? {
                sent += n;
            }
        }
        let mut wake = Instant::now() + Duration::from_millis(10);
        if !blocked {
            match kcp.datagram20(
                start.elapsed().as_millis() as u32,
                &budget,
                lease,
                Way::Up,
                &udp,
                peer,
            )? {
                Some(Status::Sent) => {
                    activity.observed();
                    wake = Instant::now();
                }
                Some(Status::Retired) => return Err(io::ErrorKind::NotConnected.into()),
                Some(Status::NeedWritable) => blocked = true,
                None => {
                }
            }
        }
        if sent == len && kcp.drained20() {
            if eof {
                return Ok(());
            }
            if let Some(ack) = gate.take() {
                lease = budget.playing(lease).ok_or(io::ErrorKind::NotConnected)?;
                playing = true;
                budget.measured(kcp.round_trip20());
                oneshot::Sender::send(ack, ()).map_err(|_| io::ErrorKind::BrokenPipe)?;
            }
        }
        if pos == recv.len() {
            if let Ok(size) = kcp.peeksize() {
                if size > 256 * 1024 || size == 0 {
                    return Err(io::ErrorKind::InvalidData.into());
                }
                recv.resize(size, 0);
                let n = kcp.recv(&mut recv).map_err(io::Error::other)?;
                recv.truncate(n);
                pos = 0;
            }
        }
        tokio::select! {
            res=&mut transition,if !playing && gate.is_none()=>gate=Some(res.map_err(|_|io::ErrorKind::BrokenPipe)?),
            res=udp.writable(),if blocked=>{res?;blocked=false;}
            r=udp.recv_from(&mut input)=>{
                let mut ready=r?;
                loop {
                let (n,addr)=ready;
                if addr==peer && (24..=1400).contains(&n) && w7kcp::get_conv(&input[..n])==conv {
                    if kcp.input(&input[..n]).map_err(io::Error::other)? != n {
                        return Err(io::ErrorKind::InvalidData.into())
                    }
                    budget.carried(Way::Down,n,Instant::now());
                    activity.observed();last_receive=Instant::now();
                } else {break;}
                match udp.try_recv_from(&mut input) {
                    Ok(next)=>ready=next,
                    Err(err) if err.kind()==io::ErrorKind::WouldBlock=>break,
                    Err(err)=>return Err(err),
                }
                }
            }
            r=from_app.read(&mut buf),if !eof && sent==len && gate.is_none()=>{
                len=r?;sent=0;eof=len==0;
            }
            r=to_app.write(&recv[pos..]),if pos<recv.len()=>{
                let n=r?;if n==0{return Err(io::ErrorKind::WriteZero.into())}pos+=n;
            }
            _=tokio::time::sleep_until(wake.into())=>{}
        }
    }
}
