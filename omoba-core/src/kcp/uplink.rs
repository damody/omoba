//! Application writes only. Drain the ready FIFO without a pacing timer.
use super::{frame, Item, PingRequest, TAG_PING_REQ, TAG_SESSION_CLOSE};
use std::time::{Duration, Instant};
use tokio::{
    io::{AsyncWrite, AsyncWriteExt},
    sync::mpsc,
};

const SILENCE: Duration = Duration::from_secs(5);
#[derive(Clone)]
pub struct Activity(std::sync::Arc<std::sync::Mutex<Instant>>);
impl Activity {
    pub(crate) fn new(now: Instant) -> Self {
        Self(std::sync::Arc::new(std::sync::Mutex::new(now)))
    }
    // Call on authenticated peer ingress and W7 Status::Sent, including pure ACK.
    pub fn observed(&self) {
        if let Ok(mut t) = self.0.lock() {
            *t = Instant::now()
        }
    }
}

pub(super) async fn send(
    mut writer: impl AsyncWrite + Unpin,
    mut rx: mpsc::UnboundedReceiver<Item>,
    epoch: Instant,
    activity: Activity,
) {
    let mut last = epoch;
    let mut paced = false;
    let mut pending = Vec::new();
    let mut cursor = 0;
    let mut due = None;
    let mut close = None;
    loop {
        let now = Instant::now();
        let deadline: Option<Instant> = due;
        let first = if !pending.is_empty() && deadline.is_some_and(|t| t <= now) {
            None
        } else {
            tokio::select! {
                biased;
                item=rx.recv(),if close.is_none()=>match item{Some(i)=>Some(i),None=>return},
                _=async{match deadline{Some(t)=>tokio::time::sleep_until(t.into()).await,None=>std::future::pending().await}}=>None,
            }
        };
        if let Some(item) = first {
            let mut next = Some(item);
            // Do not let an active producer starve the write indefinitely.
            for _ in 0..=rx.len() {
                let Some(item) = next.take().or_else(|| rx.try_recv().ok()) else {
                    break;
                };
                let at = Instant::now();
                match item {
                    Item::Frame(bytes) => {
                        if bytes.len() < 5 {
                            log::warn!("incomplete frame on uplink");
                            return;
                        }
                        pending.extend(bytes);
                        due = Some(at);
                    }
                    Item::Heard => {
                        last = at;
                        if pending.is_empty() {
                            due = None
                        }
                    }
                    Item::Ping => {
                        if paced && pending.is_empty() {
                            due = Some(last + SILENCE);
                        }
                    }
                    Item::Pace(value) => {
                        paced = value;
                        if !paced {
                            due = (!pending.is_empty()).then_some(at)
                        }
                    }
                    Item::Close(tx) => {
                        pending.extend([TAG_SESSION_CLOSE, 0, 0, 0, 0]);
                        close = Some(tx);
                        due = Some(at);
                        break;
                    }
                }
            }
            if due.is_none_or(|t| t > Instant::now()) {
                continue;
            }

        }
        let now = Instant::now();
        if pending.is_empty() {
            // A reader or socket-activity notification can beat the timer.
            let Ok(observed) = activity.0.lock().map(|t| *t) else {
                return;
            };
            last = last.max(observed);
            if !paced || now.saturating_duration_since(last) < SILENCE {
                due = paced.then_some(last + SILENCE);
                continue;
            }
            frame(
                &mut pending,
                TAG_PING_REQ,
                &PingRequest {
                    client_send_us: now.duration_since(epoch).as_micros() as i64,
                },
            );
        }
        let end = pending.len();
        let send = async {
            writer.write_all(&pending[cursor..end]).await?;
            writer.flush().await?;
            if close.is_some() && end == pending.len() {
                writer.shutdown().await?;
            }
            std::io::Result::Ok(())
        };
        if !matches!(
            tokio::time::timeout(crate::lockstep_timing::LINK_LOST_AFTER, send).await,
            Ok(Ok(()))
        ) {
            log::warn!("upstream write failed or timed out");
            return;
        }
        last = Instant::now();

        cursor = end;
        if cursor == pending.len() {
            pending.clear();
            cursor = 0;
            if let Some(done) = close.take() {
                let _ = done.send(());
                return;
            }
            due = None;
        } else {
            due = Some(last)
        }
    }
}
