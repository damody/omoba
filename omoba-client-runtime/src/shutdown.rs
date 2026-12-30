use tokio::sync::watch;

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum ShutdownReason {
    Requested,
    ServerDisconnected,
    UnsafeSession(String),
    MatchEnded,
    /// The authority ended the secure match (team-opaque reason class).
    MatchTerminated(String),
}

#[derive(Clone)]
pub struct ShutdownToken {
    tx: watch::Sender<Option<ShutdownReason>>,
}

impl ShutdownToken {
    pub fn new() -> (Self, watch::Receiver<Option<ShutdownReason>>) {
        let (tx, rx) = watch::channel(None);
        (Self { tx }, rx)
    }

    // Serialize the short, synchronous adoption enqueue with cancellation.
    pub(crate) fn while_running(&self, send: impl FnOnce() -> anyhow::Result<()>) -> anyhow::Result<()> {
        let state = self.tx.borrow();
        anyhow::ensure!(state.is_none(), "session stopping");
        send()
    }

    pub fn cancel(&self, reason: ShutdownReason) {
        let _ = self.tx.send_if_modified(|current| {
            if current.is_none() {
                *current = Some(reason);
                true
            } else {
                false
            }
        });
    }
}
