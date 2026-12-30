use serde::{Deserialize, Serialize};
use serde_json::json;

/// Selective lockstep wire and hash contract. Version 6 is rejected: it hashed
/// the canonical team view as v1 and did not commit moba economy or the undo
/// ledger. Version 8 also commits disclosed channel state; version 7 is rejected.
/// Presentation layout is unchanged.
/// The V2 name still means the selective mode, not this version number.
// Version 10 admits persistent combat preferences and discloses the policy
// before replica combat runs. Earlier peers cannot predict that selection.
// Version 11 also hashes the persistent input scheme and stable hero profile identity.
// Version14 admits opaque summon commands and redacted notification-only ACKs.
// Version 16 discloses ability projectile flight components (G-1); v15 peers cannot decode them.
// Version 17 discloses Hero.ability_charges (G-2 stored uses) and admits ScriptConsumeCharge.
// Version 18 adds the CommittedCharge fact (39) for opponents' stored uses.
// Version 19 sends a unit's public states only when they change and lets attack progress run on in
// the replica, and hashes a team view by one digest per unit; a v18 replica would freeze its attack
// bars and fail the first checkpoint.
// Paired authority and player only. Player starts and manifests require PD21.
pub const SELECTIVE_LOCKSTEP_PROTOCOL_VERSION: u32 = crate::private_wire::OUTER_PROTOCOL;
pub const SELECTIVE_LOCKSTEP_PROTOCOL_V2: u32 = SELECTIVE_LOCKSTEP_PROTOCOL_VERSION;

/// Only these protobuf message types may cross the secure V2 player boundary.
/// Legacy `GameStart`, `SnapshotResp`, `TickBatch`, and `StateHash` are
/// intentionally absent because they expose global state or global cadence.
pub const V2_PLAYER_MESSAGE_ALLOWLIST: &[&str] = &[
    "TeamGameStart",
    "TeamTickFrame",
    "TeamViewRebaseChunk",
    "TeamViewRebase",
];

/// Defense-in-depth field-name denylist applied by the V2 encoder/schema audit.
pub const V2_PLAYER_FORBIDDEN_FIELDS: &[&str] = &[
    "master_seed",
    "canonical_entity_id",
    "raw_ecs_id",
    "specs_entity_id",
];

pub fn is_v2_player_message_allowed(message_name: &str) -> bool {
    V2_PLAYER_MESSAGE_ALLOWLIST.contains(&message_name)
}

#[derive(Clone, Copy, Debug, Serialize, Deserialize, PartialEq, Eq)]
pub enum MatchProtocol {
    LegacyV1,
    SelectiveV2,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
pub struct MatchCapabilityNegotiation {
    pub requested_protocol: u32,
    pub supported_protocols: Vec<u32>,
    pub secure_fog_required: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum NegotiationError {
    V2Required,
    UnsupportedProtocol,
    MixedMatchProtocol,
}

impl MatchCapabilityNegotiation {
    pub fn resolve(
        &self,
        established_match_protocol: Option<MatchProtocol>,
    ) -> Result<MatchProtocol, NegotiationError> {
        let supports_requested = self.supported_protocols.contains(&self.requested_protocol);
        if !supports_requested {
            return Err(NegotiationError::UnsupportedProtocol);
        }
        let selected = match self.requested_protocol {
            1 if !self.secure_fog_required => MatchProtocol::LegacyV1,
            SELECTIVE_LOCKSTEP_PROTOCOL_VERSION => MatchProtocol::SelectiveV2,
            1 => return Err(NegotiationError::V2Required),
            _ => return Err(NegotiationError::UnsupportedProtocol),
        };
        if established_match_protocol.is_some_and(|protocol| protocol != selected) {
            return Err(NegotiationError::MixedMatchProtocol);
        }
        Ok(selected)
    }
}

#[derive(Clone, Debug, Serialize, Deserialize, Default)]
pub struct OutboundMsg {
    pub topic: String,
    pub msg: String,
    #[serde(skip)]
    pub entity_pos: Option<(f32, f32)>,
}

#[cfg(test)]
mod selective_version_tests {
    use super::*;

    #[test]
    fn channel_visual_state_protocol_rejects_old_selective_versions() {
        let mut request = MatchCapabilityNegotiation {
            requested_protocol: SELECTIVE_LOCKSTEP_PROTOCOL_VERSION,
            supported_protocols: vec![SELECTIVE_LOCKSTEP_PROTOCOL_VERSION],
            secure_fog_required: true,
        };
        assert_eq!(SELECTIVE_LOCKSTEP_PROTOCOL_VERSION, 19);
        assert_eq!(request.resolve(None), Ok(MatchProtocol::SelectiveV2));
        request.requested_protocol = 7;
        request.supported_protocols = vec![SELECTIVE_LOCKSTEP_PROTOCOL_VERSION - 1];
        assert_eq!(request.resolve(None), Err(NegotiationError::UnsupportedProtocol));
        request.requested_protocol = SELECTIVE_LOCKSTEP_PROTOCOL_VERSION;
        assert_eq!(request.resolve(None), Err(NegotiationError::UnsupportedProtocol));
        request.supported_protocols = vec![SELECTIVE_LOCKSTEP_PROTOCOL_VERSION];
        assert_eq!(request.resolve(Some(MatchProtocol::LegacyV1)), Err(NegotiationError::MixedMatchProtocol));
    }
}

impl OutboundMsg {
    pub fn new_s(topic: &str, t: &str, a: &str, v: serde_json::Value) -> Self {
        Self {
            topic: topic.to_string(),
            msg: json!({ "t": t, "a": a, "d": v }).to_string(),
            entity_pos: None,
        }
    }

    pub fn new_s_all(topic: &str, t: &str, a: &str, v: serde_json::Value) -> Self {
        Self::new_s(topic, t, a, v)
    }

    pub fn new_s_at(topic: &str, t: &str, a: &str, v: serde_json::Value, x: f32, y: f32) -> Self {
        let mut msg = Self::new_s(topic, t, a, v);
        msg.entity_pos = Some((x, y));
        msg
    }
}
