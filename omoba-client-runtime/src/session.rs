use omoba_core::{
    game_proto::TeamGameStart,
    kcp::client::{KcpClient, LockstepInbound},
    scripting::loader::ScriptSource,
};
use tokio::sync::mpsc;

use crate::{config::ClientRuntimeConfig, ClientRuntimeError};

pub struct SelectiveSession {
    pub client: KcpClient,
    pub inbound: mpsc::Receiver<LockstepInbound>,
    pub start: TeamGameStart,
}

impl SelectiveSession {
    /// SCRIPTS is what the client declares: the set its replica will load.
    pub async fn connect(config: &ClientRuntimeConfig, scripts: &ScriptSource) -> Result<Self, ClientRuntimeError> {
        Self::connect_resuming(config, scripts, config.join_ticket.0.clone()).await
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
