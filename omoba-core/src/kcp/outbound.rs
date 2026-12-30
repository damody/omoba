//! What this side still has to tell the server. A game client must never wait for a write: a slow
//! client fills its inbound queue, the server then blocks on its own write and stops reading, and a
//! client that also waits for its write would never empty that queue again. So callers queue whole
//! frames here and one task writes them; a dead path shows up as missing progress instead.
use super::framing::write_framed;
use crate::wire_tags::TAG_SESSION_CLOSE;
use anyhow::{anyhow, Result};
use std::time::Duration;
use tokio::io::{AsyncWrite, AsyncWriteExt};
use tokio::sync::{mpsc, oneshot};

/// How long a closing client waits for the queued frames to go out.
const CLOSE_WITHIN: Duration = Duration::from_secs(1);

use crate::wire_tags::TAG_PING_REQ;
const DATAGRAM_BYTES:usize=1300;
use crate::game_proto::PingRequest;
use std::time::Instant;
#[path="uplink.rs"] mod uplink;
pub use uplink::Activity;
fn frame(bytes:&mut Vec<u8>, tag:u8, msg:&impl prost::Message){
    let payload=msg.encode_to_vec();
    bytes.push(tag);
    bytes.extend((payload.len() as u32).to_be_bytes());
    bytes.extend(payload);
}

enum Item {
    Heard, Ping, Pace(bool),
    Frame(Vec<u8>),
    Close(oneshot::Sender<()>),
}

#[derive(Clone)]
pub struct Outbound(mpsc::UnboundedSender<Item>);

impl Outbound {
    pub fn start20(writer:impl AsyncWrite+Unpin+Send+'static,epoch:Instant,activity:Activity)->(Self,tokio::task::JoinHandle<()>){
        let (tx,rx)=mpsc::unbounded_channel();
        (Self(tx),tokio::spawn(uplink::send(writer,rx,epoch,activity)))
    }
    pub fn heard(&self){let _=self.put(Item::Heard);}
    pub fn play(&self)->Result<()>{self.put(Item::Pace(true))}
    pub fn probe(&self)->Result<()>{self.put(Item::Ping)}
    /// The task ends when a write fails or the last `Outbound` is gone.
    pub fn start(mut writer: impl AsyncWrite + Unpin + Send + 'static) -> (Self, tokio::task::JoinHandle<()>) {
        let (tx, mut rx) = mpsc::unbounded_channel();
        let task = tokio::spawn(async move {
            while let Some(item) = rx.recv().await {
                let (bytes, closed) = match item {
                    Item::Frame(bytes) => (bytes, None),
                    Item::Heard|Item::Ping|Item::Pace(_)=>continue,
                    Item::Close(closed) => ([&[TAG_SESSION_CLOSE][..], &0_u32.to_be_bytes()].concat(), Some(closed)),
                };
                let written = async {
                    writer.write_all(&bytes).await?;
                    writer.flush().await?;
                    if closed.is_some() { writer.shutdown().await } else { Ok(()) }
                };
                if let Err(error) = written.await {
                    log::warn!("KCP write failed: {error}");
                    return;
                }
                if let Some(closed) = closed {
                    let _ = closed.send(());
                    return;
                }
            }
        });
        (Self(tx), task)
    }

    pub(super) fn adopt(&self, ack: [u8; 60]) -> Result<()> {
        let mut bytes = Vec::with_capacity(65);
        bytes.extend_from_slice(&[crate::wire_tags::TAG_TEAM_LINK_STATE, 0, 0, 0, 60]);
        bytes.extend_from_slice(&ack);
        self.put(Item::Frame(bytes))
    }

    pub async fn frame(&self, tag: u8, payload: &[u8]) -> Result<()> {
        let mut bytes = Vec::with_capacity(payload.len() + 5);
        write_framed(&mut bytes, tag, payload).await?;
        self.put(Item::Frame(bytes))
    }

    pub async fn message(&self, tag: u8, message: &impl prost::Message) -> Result<()> {
        self.frame(tag, &message.encode_to_vec()).await
    }

    /// Tells the server that this session ends, after everything queued before it.
    pub async fn close(&self) -> Result<()> {
        let (closed, done) = oneshot::channel();
        self.put(Item::Close(closed))?;
        match tokio::time::timeout(CLOSE_WITHIN, done).await {
            Ok(Ok(())) => Ok(()),
            Ok(Err(_)) => Err(anyhow!("the connection failed before it was closed")),
            Err(_) => Err(anyhow!("the server did not take the closing message within {} ms", CLOSE_WITHIN.as_millis())),
        }
    }

    fn put(&self, item: Item) -> Result<()> {
        self.0.send(item).map_err(|_| anyhow!("the connection to the server is closed"))
    }
}

#[cfg(test)]
mod tests {
    use super::super::framing::read_framed;
    use super::*;

    #[tokio::test]
    async fn frames_arrive_whole_and_in_order_and_the_close_comes_last() {
        let (client, mut server) = tokio::io::duplex(16);
        let (outbound, _task) = Outbound::start(client);
        let reads = async {
            let mut seen = Vec::new();
            while let Some((tag, payload, _)) = read_framed(&mut server).await.unwrap() {
                seen.push((tag, payload));
            }
            seen
        };
        let writes = async {
            outbound.frame(1, &[7; 40]).await.unwrap();
            outbound.frame(2, b"b").await.unwrap();
            outbound.close().await.unwrap();
        };
        let (seen, ()) = tokio::join!(reads, writes);
        assert_eq!(seen, [(1, vec![7; 40]), (2, b"b".to_vec()), (TAG_SESSION_CLOSE, vec![])]);
        assert!(outbound.frame(1, b"late").await.is_err());
    }

    #[tokio::test]
    async fn a_server_that_reads_nothing_never_makes_the_caller_wait() {
        let (client, _server) = tokio::io::duplex(8);
        let (outbound, _task) = Outbound::start(client);
        let all = async {
            for _ in 0..1000 {
                outbound.frame(1, &[0; 200]).await.unwrap();
            }
        };
        tokio::time::timeout(Duration::from_millis(500), all).await.expect("queued without waiting");
        let started = std::time::Instant::now();
        assert!(outbound.close().await.is_err());
        assert!(started.elapsed() < CLOSE_WITHIN * 2);
    }
}
