//! Dedicated launcher control pipes, never a game packet or a file-based grant.
//! The parent is trusted to forward only grants reserved by the authority.
use omoba_client_runtime::{
    config::ClientRuntimeConfig,
    session::{CutSource, RequiredCut},
    ClientRuntimeError,
};
use omoba_core::{lockstep_timing::LINK_LOST_AFTER, runtime::team_link::bootstrap::Seat};
use std::{
    io::{BufRead, Read, Write},
    net::SocketAddr,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};
use tokio::sync::oneshot;

#[cfg(windows)]
fn private_stdio() -> bool {
    use std::os::windows::io::{AsRawHandle, RawHandle};
    #[link(name = "kernel32")]
    extern "system" {
        fn GetFileType(handle: RawHandle) -> u32;
    }
    const FILE_TYPE_PIPE: u32 = 3;
    // Borrow only. The launcher must isolate the handles per runtime process.
    unsafe {
        GetFileType(std::io::stdin().as_raw_handle()) == FILE_TYPE_PIPE
            && GetFileType(std::io::stdout().as_raw_handle()) == FILE_TYPE_PIPE
    }
}

#[cfg(not(windows))]
fn private_stdio() -> bool { false }

#[derive(serde::Serialize)]
struct Request {
    version: u8,
    attempt: u64,
    server: SocketAddr,
    match_id: [u8; 16],
    player: u32,
    team: u32,
    after_generation: Option<u64>,
    // A lower bound only, never an assertion that the server can replay it.
    minimum_epoch_tick_sequence: Option<(u64, u64, u64)>,
}

#[derive(serde::Deserialize)]
#[serde(deny_unknown_fields)]
struct Grant {
    version: u8,
    attempt: u64,
    server: SocketAddr,
    match_id: [u8; 16],
    player: u32,
    team: u32,
    generation: u64,
    epoch: u64,
    through_tick: u64,
    through_sequence: u64,
    expires_unix_ms: u64,
}

fn exchange(request: &Request) -> Option<RequiredCut> {
    let mut bytes = serde_json::to_vec(request).ok()?;
    bytes.push(b'\n');
    {
        let mut out = std::io::stdout().lock();
        out.write_all(&bytes).ok()?;
        out.flush().ok()?;
    }
    bytes.clear();
    std::io::stdin().lock().take(1024).read_until(b'\n', &mut bytes).ok()?;
    if bytes.last() != Some(&b'\n') || bytes.first() != Some(&b'{') { return None; }
    let g: Grant = serde_json::from_slice(&bytes).ok()?;
    if g.version != request.version || g.attempt != request.attempt || g.server != request.server
        || g.match_id != request.match_id || g.player != request.player || g.team != request.team
        || g.generation <= request.after_generation.unwrap_or(0) {
        return None;
    }
    // An absolute expiry cannot be refreshed by time spent waiting in the pipe.
    let now = Instant::now();
    let expiry = UNIX_EPOCH.checked_add(Duration::from_millis(g.expires_unix_ms))?;
    let remaining = expiry.duration_since(SystemTime::now()).ok()?;
    if remaining.is_zero() || remaining > LINK_LOST_AFTER { return None; }
    Some(RequiredCut {
        scope: Seat { match_id: g.match_id, player: g.player, team: g.team,
            generation: g.generation, epoch: g.epoch },
        deadline: now.checked_add(remaining)?,
        through_tick: g.through_tick,
        through_sequence: g.through_sequence,
    })
}

fn refused() -> ClientRuntimeError {
    ClientRuntimeError::Session("CUT_CONTROL_MISMATCH".into())
}

pub fn source(config: &ClientRuntimeConfig, id: [u8; 16]) -> anyhow::Result<CutSource> {
    use omoba_core::runtime::team_link::capability::Offer;
    anyhow::ensure!(config.join_ticket.0.len() == 32, "CUT_IDENTITY_MISMATCH");
    anyhow::ensure!(Offer::local().bytes() == Offer::raw().bytes() || Offer::local().bytes().len()==12, "CUT_CARRIER_MISMATCH");
    anyhow::ensure!(private_stdio(), "cut control requires private Windows launcher pipes");
    let (server, player, team) = (config.server_addr, config.player_id, config.team_id);
    type Job = (Request, oneshot::Sender<RequiredCut>);
    let (tx, rx) = std::sync::mpsc::sync_channel::<Job>(1);
    // A blocked pipe must not block Tokio shutdown or create readers per retry.
    std::thread::Builder::new().name("cut-control".into()).spawn(move || {
        for (request, reply) in rx {
            // Controller::answer requires consecutive attempts on one pipe.
            // Never silently skip a cancelled request and reuse the channel.
            if reply.is_closed() { break; }
            let Some(grant) = exchange(&request) else { break };
            // Never hand a delayed reply to the next connection.
            if reply.send(grant).is_err() { break; }
        }
    })?;
    let mut serial = Some(0u64);
    Ok(Box::new(move |after_generation, minimum_epoch_tick_sequence| {
        serial = serial.and_then(|n| n.checked_add(1));
        let attempt = serial;
        let sender = tx.clone();
        Box::pin(async move {
            let request = Request { version: 1, attempt: attempt.ok_or_else(refused)?,
                server, match_id: id, player, team, after_generation, minimum_epoch_tick_sequence };
            let (reply, result) = oneshot::channel();
            sender.try_send((request, reply)).map_err(|_| refused())?;
            tokio::time::timeout(Duration::from_secs(5), result).await
                .map_err(|_| refused())?.map_err(|_| refused())
        })
    }))
}
