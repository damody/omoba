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

pub struct SelectiveSession {
    pub client: KcpClient,
    pub inbound: mpsc::Receiver<LockstepInbound>,
    pub start: TeamGameStart,
}

impl SelectiveSession {
    /// SCRIPTS is what the client declares: the set its replica will load.
    pub async fn connect(config: &ClientRuntimeConfig, scripts: &ScriptSource) -> Result<Self, ClientRuntimeError> {
        if config.join_ticket.0.is_empty() {
            return Self::connect_resuming(config, scripts, Vec::new()).await;
        }
        // Matchmade: the ticket also lets a player back in after their game crashed. The server
        // refuses it (without an answer) while the old connection still speaks.
        let started = std::time::Instant::now();
        loop {
            let attempt = Self::connect_resuming(config, scripts, config.join_ticket.0.clone());
            let error = match tokio::time::timeout(crate::rejoin::ATTEMPT_TIMEOUT, attempt).await {
                Ok(Ok(session)) => return Ok(session),
                Ok(Err(error)) => error,
                Err(_) => ClientRuntimeError::Session("the server did not admit this player".into()),
            };
            if started.elapsed() >= TICKET_ADMISSION_WINDOW || other_version(&error) {
                return Err(error);
            }
            log::warn!("client-runtime not admitted yet, trying again: {error}");
            tokio::time::sleep(crate::rejoin::FIRST_DELAY).await;
        }
    }

    /// Join, or rejoin the same match with the resume token of the previous
    /// TeamGameStart (`start.resume_token`). A first join presents the admission ticket
    /// there, or nothing in a private match.
    pub async fn connect_resuming(config: &ClientRuntimeConfig, scripts: &ScriptSource, resume_token: Vec<u8>) -> Result<Self, ClientRuntimeError> {
        let mut client =
            KcpClient::connect(&config.server_addr.to_string(), config.player_name.clone())
                .await
                .map_err(|error| ClientRuntimeError::Session(error.to_string()))?;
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
        Ok(Self {
            client,
            inbound,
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
