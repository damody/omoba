use omoba_core::{
    game_proto::TeamGameStart,
    kcp::client::{KcpClient, LockstepInbound},
    scripting::loader::ScriptSource,
};
use tokio::sync::mpsc;

use crate::{config::ClientRuntimeConfig, ClientRuntimeError};

/// How long a player with an admission ticket keeps trying to enter the match.
const TICKET_ADMISSION_WINDOW: std::time::Duration = std::time::Duration::from_secs(60);

/// The server said that the two sides run different versions. Trying again here does not help; the
/// lobby reads this from the error, tells the player, and decides whether to try once more.
fn other_version(error: &ClientRuntimeError) -> bool {
    error.to_string().contains("_MISMATCH")
}

/// Issued by the authenticated control path, never inferred from a model.
/// Both inclusive frontiers must cover the authority's pinned journal.
pub struct RequiredCut {
    pub scope: omoba_core::runtime::team_link::bootstrap::Seat,
    pub deadline: std::time::Instant,
    pub through_tick: u64,
    pub through_sequence: u64,
}

impl RequiredCut {
    // W7 reserves the snapshot and its first projected row together. Later
    // rows may extend the bridge, but must not move the original start.
    fn admitted(&self, session: &SelectiveSession) -> bool {
        let start = &session.start;
        let seat = self.scope;
        std::time::Instant::now() < self.deadline
            && session.client.admitted_ml20(seat.generation)
            && start.player_id == seat.player && start.team_id == seat.team
            && start.view_epoch.as_ref().map(|v| v.value) == Some(seat.epoch)
            && start.replica_start_tick == self.through_tick
            && start.next_team_sequence == self.through_sequence
            && start.snapshot_id.as_ref().is_some_and(|id| {
                id.match_instance_id.as_slice() == seat.match_id
                    && id.team_id == seat.team && id.view_epoch == start.view_epoch
                    && id.authoritative_tick == self.through_tick
                    && start.filtered_snapshot.as_ref().is_some_and(|inner| {
                        inner.snapshot_id.as_ref() == Some(id) && inner.team_id == seat.team
                            && inner.view_epoch == start.view_epoch
                            && inner.authoritative_tick == id.authoritative_tick
                    })
            })
    }
}

pub type CutReply = std::pin::Pin<Box<dyn std::future::Future<Output = Result<RequiredCut, ClientRuntimeError>> + Send>>;
pub type CutSource = Box<dyn FnMut(Option<u64>, Option<(u64, u64, u64)>) -> CutReply + Send>;

#[derive(Default)]
pub(crate) struct Cuts {
    source: Option<CutSource>,
    last: Option<RequiredCut>,
    floor: Option<(u64, u64, u64)>,
    // An interrupted control exchange has no known peer cursor. Never
    // queue another request on it, and never discard source to select Raw.
    control_failed: bool,
}

impl Cuts {
    pub(crate) fn control_failed(&self) -> bool { self.control_failed }

    pub(crate) fn linked(source: CutSource) -> Self { Self { source: Some(source), ..Default::default() } }

    // Preserve only the verified cursor; dictionaries and pending messages
    // belong to one physical connection and never cross this boundary.
    pub(crate) fn remember(&mut self, epoch: u64, next_tick: u64, next_sequence: u64) {
        self.floor = Some((epoch, next_tick.saturating_sub(1), next_sequence.saturating_sub(1)));
    }

    // Consume the grant before opening the socket. Even a timed-out attempt
    // must not be able to recycle its authorization on a new physical link.
    pub(crate) async fn attempt(&mut self, seat: &mut omoba_core::kcp::Seat, config: &ClientRuntimeConfig,
        scripts: &ScriptSource, token: Vec<u8>) -> Result<SelectiveSession, ClientRuntimeError> {
        let Some(source) = &mut self.source else {
            return SelectiveSession::connect_resuming(seat, config, scripts, token).await;
        };
        // Phase one: the authority reserves a generation and pins its history.
        // Empty private-match admission cannot claim a CutAuthority reservation.
        if self.control_failed {
            return Err(ClientRuntimeError::Session("CUT_CONTROL_MISMATCH".into()));
        }
        // Set before await so cancellation of the outer attempt is terminal
        // for this pipe too. Only a validated reservation reopens retries.
        self.control_failed = true;
        if token.is_empty() {
            return Err(ClientRuntimeError::Session("CUT_IDENTITY_MISMATCH".into()));
        }
        let grant = source(self.last.as_ref().map(|g| g.scope.generation), self.floor).await?;
        let scope = grant.scope;
        if scope.player != config.player_id || scope.team != config.team_id
            || scope.generation == 0 || scope.match_id == [0; 16]
            || grant.through_tick == u64::MAX || grant.through_sequence == u64::MAX
            || self.last.as_ref().is_some_and(|old| old.scope.match_id != scope.match_id
                || old.scope.generation >= scope.generation || old.scope.epoch > scope.epoch
                || old.through_tick > grant.through_tick
                || (old.scope.epoch == scope.epoch && old.through_sequence > grant.through_sequence))
        {
            return Err(ClientRuntimeError::Session("STALE_CUT_MISMATCH".into()));
        }
        let deadline = grant.deadline;
        let cover = (grant.through_tick, grant.through_sequence);
        let reserved = self.last.insert(grant);
        if let Some((epoch, tick, sequence)) = self.floor {
            // The verified client cursor can reject an insufficient grant,
            // but cannot extend the authority's pinned history.
            if epoch > scope.epoch || tick > cover.0 || (epoch == scope.epoch && sequence > cover.1) {
                return Err(ClientRuntimeError::Session("CUT_COVERAGE_MISMATCH".into()));
            }
        }
        if deadline <= std::time::Instant::now() {
            return Err(ClientRuntimeError::Session("expired authorization".into()));
        }
        self.control_failed = false;
        // Phase two: ML carries the reserved generation. The server consumes
        // its permit only for the authenticated JoinRequest on this socket.
        let joining = SelectiveSession::connect_inner(seat, config, scripts, token,
            Some((scope, deadline)), true);
        let mut session = tokio::time::timeout_at(deadline.into(), joining).await
            .map_err(|_| ClientRuntimeError::Session("reservation expired during join".into()))??;
        if !reserved.admitted(&session) {
            session.client.retire_link20();
            return Err(ClientRuntimeError::Session("CUT_ADMISSION_MISMATCH".into()));
        }
        // Only now can the replica consume the private start and eventually
        // acknowledge the complete bridge. Joining never sends TA20.
        session.cover = Some(cover);
        Ok(session)
    }
}

impl SelectiveSession {
    pub(crate) fn accept_cut(&mut self, epoch: u64, tick: u64, sequence: u64, complete: bool) {
        let covered = self.cover.is_some_and(|(t,s)| tick > t && sequence > s);
        if !complete || !covered || self.client.adopt_link20(epoch, tick, sequence).is_err() {
            self.client.retire_link20();
            return;
        }
        self.cover = None;
    }
}

pub struct SelectiveSession {
    pub(crate) cover: Option<(u64,u64)>,
    pub(crate) restored_generation: Option<u64>,
    pub client: KcpClient,
    pub inbound: mpsc::Receiver<LockstepInbound>,
    pub(crate) early: crate::early::Early,
    pub start: TeamGameStart,
}

impl SelectiveSession {
    /// SCRIPTS is what the client declares: the set its replica will load.
    pub async fn connect(seat:&mut omoba_core::kcp::Seat,config: &ClientRuntimeConfig, scripts: &ScriptSource) -> Result<Self, ClientRuntimeError> {
        Self::connect_series(seat,config,scripts,&mut Cuts::default()).await
    }

    pub(crate) async fn connect_series(seat:&mut omoba_core::kcp::Seat, config:&ClientRuntimeConfig,
        scripts:&ScriptSource, cuts:&mut Cuts) -> Result<Self, ClientRuntimeError> {
        if config.join_ticket.0.is_empty() {
            return cuts.attempt(seat,config, scripts, Vec::new()).await;
        }
        // Matchmade: the ticket also lets a player back in after their game crashed. The server
        // refuses it (without an answer) while the old connection still speaks.
        let started = std::time::Instant::now();
        loop {
            let attempt = cuts.attempt(seat,config, scripts, config.join_ticket.0.clone());
            let error = match tokio::time::timeout(crate::rejoin::ATTEMPT_TIMEOUT, attempt).await {
                Ok(Ok(session)) => return Ok(session),
                Ok(Err(error)) => error,
                Err(_) => ClientRuntimeError::Session("the server did not admit this player".into()),
            };
            if cuts.control_failed() || started.elapsed() >= TICKET_ADMISSION_WINDOW || other_version(&error) {
                return Err(error);
            }
            log::warn!("client-runtime not admitted yet, trying again: {error}");
            tokio::time::sleep(crate::rejoin::FIRST_DELAY).await;
        }
    }

    /// Join, or rejoin the same match with the resume token of the previous
    /// TeamGameStart (`start.resume_token`). A first join presents the admission ticket
    /// there, or nothing in a private match.
    pub async fn connect_resuming(seat:&mut omoba_core::kcp::Seat,config: &ClientRuntimeConfig, scripts: &ScriptSource, resume_token: Vec<u8>) -> Result<Self, ClientRuntimeError> {
        Self::connect_with_cut(seat, config, scripts, resume_token, None).await
    }

    /// Supply only a fresh grant from the separate per-connection negotiation.
    /// Never infer one from PD21, the previous session, or a received TL20.
    pub async fn connect_with_cut(
        seat: &mut omoba_core::kcp::Seat, config: &ClientRuntimeConfig,
        scripts: &ScriptSource, resume_token: Vec<u8>,
        grant: Option<(omoba_core::runtime::team_link::bootstrap::Seat, std::time::Instant)>,
    ) -> Result<Self, ClientRuntimeError> {
        Self::connect_inner(seat, config, scripts, resume_token, grant, false).await
    }

    async fn connect_inner(
        seat: &mut omoba_core::kcp::Seat, config: &ClientRuntimeConfig,
        scripts: &ScriptSource, resume_token: Vec<u8>,
        grant: Option<(omoba_core::runtime::team_link::bootstrap::Seat, std::time::Instant)>,
        reserved_ml: bool,
    ) -> Result<Self, ClientRuntimeError> {
        let mut client =
            KcpClient::connect20(config.server_addr,config.player_name.clone(),config.player_id,config.team_id,seat)
                .await
                .map_err(|error| ClientRuntimeError::Session(error.to_string()))?;
        // The legacy direct API lacks a pinned frontier and may only opt
        // into its separate EX carrier. Raw has no grant on either path.
        if grant.is_some() && reserved_ml != client.supports_reserved_ml20() {
            return Err(ClientRuntimeError::Session("CUT_CARRIER_MISMATCH".into()));
        }
        if let Some((scope, deadline)) = grant {
            client.authorize_link20(scope, deadline)
                .map_err(|error| ClientRuntimeError::Session(error.to_string()))?;
        }
        client.set_scripts(scripts.clone());
        let start = client
            .join_selective_lockstep_resuming(config.player_name.clone(), config.player_id, resume_token)
            .await
            .map_err(|error| ClientRuntimeError::Session(error.to_string()))?;
        if start.team_id != config.team_id {
            return Err(ClientRuntimeError::Session(format!(
                "secure bootstrap team mismatch: configured={} received={}",
                config.team_id, start.team_id
            )));
        }
        if start.protocol_version != config.protocol_version {
            return Err(ClientRuntimeError::Session(
                "secure protocol downgrade rejected".into(),
            ));
        }
        let inbound = client
            .subscribe_lockstep()
            .map_err(|error| ClientRuntimeError::Session(error.to_string()))?;
        let early = crate::early::Early::default();
        let inbound = crate::playout::paced(inbound, start.tick_rate_hz, early.clone());
        Ok(Self {
            cover: None,
            restored_generation: None,
            client,
            inbound,
            early,
            start,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_a_version_refusal_ends_the_admission_early() {
        let refused = |why: &str| ClientRuntimeError::Session(why.into());
        assert!(other_version(&refused("server refused the join: SCRIPT_VERSION_MISMATCH:client=9,server=8")));
        assert!(!other_version(&refused("lockstep stream closed before TeamGameStart")));
    }
}
