//! Library of KCP on Tokio

pub use self::{
    config::{KcpConfig, KcpNoDelayConfig},
    listener::KcpListener,
    stream::KcpStream,
};

#[path="tokio20/config.rs"] mod config;
#[path="tokio20/listener.rs"] mod listener;
mod session;
mod skcp;
mod stream;
#[path="tokio20/utils.rs"] mod utils;

mod lane;
pub use lane::{Seats,Lane};
