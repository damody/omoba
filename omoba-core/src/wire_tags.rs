//! Transport-independent wire tag identities. No socket or feature dependency.

// KCP 成幀協定的標記常數
pub const TAG_PLAYER_COMMAND: u8 = 0x01;
pub const TAG_GAME_EVENT: u8 = 0x02;
pub const TAG_COMMAND_ACK: u8 = 0x03;
pub const TAG_SUBSCRIBE_REQUEST: u8 = 0x04;
pub const TAG_GAME_STATE_REQUEST: u8 = 0x05;
pub const TAG_GAME_STATE_RESPONSE: u8 = 0x06;
pub const TAG_VIEWPORT_UPDATE: u8 = 0x07;

// 第 2 階段鎖步標籤。範圍 0x10..=0x18。 COMPRESSION_FLAG (0x80) 位
// 這些也未使用，因此相同的 write_framed / read_framed 路徑可以工作。
pub const TAG_INPUT_SUBMIT: u8 = 0x10; // C→S
pub const TAG_TICK_BATCH: u8 = 0x11; // S→C broadcast (lockstep_joined sessions)
pub const TAG_STATE_HASH: u8 = 0x12; // S→C broadcast (lockstep_joined sessions)
pub const TAG_JOIN_REQUEST: u8 = 0x13; // C→S
pub const TAG_GAME_START: u8 = 0x14; // S→C unicast (reply to JoinRequest)
pub const TAG_SNAPSHOT_REQ: u8 = 0x15; // C→S
pub const TAG_SNAPSHOT_RESP: u8 = 0x16; // S→C unicast
pub const TAG_PING_REQ: u8 = 0x17; // C→S RTT probe
pub const TAG_PING_RESP: u8 = 0x18; // S→C echo

// Secure selective-lockstep V2. V1 and V2 are negotiated per match and must
// never be mixed within one player session.
pub const TAG_TEAM_GAME_START_V2: u8 = 0x20; // S→C unicast bootstrap
pub const TAG_TEAM_TICK_FRAME_V2: u8 = 0x21; // S→C team stream
pub const TAG_TEAM_REBASE_CHUNK_V2: u8 = 0x22; // S→C rebase chunk
pub const TAG_TEAM_REBASE_MANIFEST_V2: u8 = 0x23; // S→C verified manifest
pub const TAG_TEAM_REPLAY_REQUEST_V2: u8 = 0x24; // C→S
pub const TAG_CLIENT_TEAM_HASH_MISMATCH_V2: u8 = 0x25; // C→S
pub const TAG_TEAM_REBASE_ACK_V2: u8 = 0x26; // C→S
pub const TAG_SECURE_TARGET_INPUT_V2: u8 = 0x27; // C→S
pub const TAG_SECURE_TARGET_INPUT_RESULT_V2: u8 = 0x28; // S→C
pub const TAG_CLIENT_REPLICA_CHECKPOINT_V2: u8 = 0x29; // C→S
pub const TAG_SESSION_CLOSE: u8 = 0x2A; // C→S graceful session teardown
pub const TAG_SHOP_RECEIPT_QUERY: u8 = 0x2B; // C→S read-only owner result query
pub const TAG_SHOP_RECEIPT_REPLAY: u8 = 0x2C; // S→C original result, no gameplay replay
pub const TAG_OWNER_WARD_ENVELOPE: u8 = 0x2D; // S→C owner-addressed private ward state
pub const TAG_OWNER_WARD_RECOVERY_QUERY: u8 = 0x2E; // C→S read-only owner ward recovery
// Team communication. Negotiated separately from lockstep, RTT, shop, and ward.
// Unsupported peers leave these tags unread as any existing command.
pub const TAG_COMMUNICATION_HELLO: u8 = 0x2F; // C→S capability
pub const TAG_COMMUNICATION_HELLO_RESULT: u8 = 0x30; // S→C fail-closed result
pub const TAG_COMMUNICATION_SUBMIT: u8 = 0x31; // C→S bounded request
pub const TAG_COMMUNICATION_RECEIPT: u8 = 0x32; // S→C admission or refusal, not a gameplay ACK
pub const TAG_COMMUNICATION_EVENT: u8 = 0x33; // S→C one authorized recipient
pub const TAG_COMMUNICATION_REPLAY_QUERY: u8 = 0x34; // C→S one recovery read
pub const TAG_COMMUNICATION_REPLAY: u8 = 0x35; // S→C retained authorized events
pub const TAG_MATCH_TERMINATED: u8 = 0x36; // S→C terminal: authority ended the secure match
// Loading progress of the human players. Not an input, not simulated, not recorded in a replay.
// A peer that does not know these tags logs a warning and keeps the connection.
pub const TAG_LOADING_PROGRESS: u8 = 0x37; // C→S [u16 BE permille]
pub const TAG_LOADING_ROSTER: u8 = 0x38; // S→C repeated [u32 BE player_id][u16 BE permille]

pub const TAG_TEAM_LINK: u8 = 0x39;
pub const TAG_TEAM_LINK_STATE: u8 = 0x3A;
/// Downstream only, after EX/EA and adoption. No outer compression.
pub const TAG_TEAM_EXACT: u8 = 0x3D;
/// S→C one team frame against what this connection already told (`team_link::frame_stream`).
pub const TAG_TEAM_FRAME: u8 = 0x3E;
pub const EXACT_HEADER_MIN: usize = 20 + 4;
pub const EXACT_MAX: usize = 64 * 1024 - 5;

/// One player and how far they have loaded, 0..=1000.
pub type LoadingSeat = (u32, u16);
pub const LOADING_DONE: u16 = 1000;
const LOADING_SEATS_MAX: usize = 32;

/// Values above [`LOADING_DONE`] count as done.
pub fn decode_loading_progress(bytes: &[u8]) -> Option<u16> {
    Some(u16::from_be_bytes(bytes.try_into().ok()?).min(LOADING_DONE))
}

pub fn encode_loading_roster(seats: &[LoadingSeat]) -> Vec<u8> {
    let seats = seats.iter().take(LOADING_SEATS_MAX);
    seats.flat_map(|(player, permille)| player.to_be_bytes().into_iter().chain(permille.to_be_bytes())).collect()
}

pub fn decode_loading_roster(bytes: &[u8]) -> Option<Vec<LoadingSeat>> {
    if bytes.len() % 6 != 0 || bytes.len() > LOADING_SEATS_MAX * 6 {
        return None;
    }
    bytes.chunks_exact(6).map(|seat| Some((u32::from_be_bytes(seat[..4].try_into().ok()?), decode_loading_progress(&seat[4..])?))).collect()
}

/// `[u64 BE last_safe_sequence][u8 len][ascii reason_class]`, reason <= 64 bytes.
pub fn encode_match_terminated(reason_class: &str, last_safe_sequence: u64) -> Vec<u8> {
    let reason: Vec<u8> = reason_class.bytes().filter(|b| b.is_ascii_graphic()).take(64).collect();
    let mut bytes = last_safe_sequence.to_be_bytes().to_vec();
    bytes.push(reason.len() as u8);
    bytes.extend(reason);
    bytes
}

pub fn decode_match_terminated(bytes: &[u8]) -> Option<(String, u64)> {
    let sequence = u64::from_be_bytes(bytes.get(..8)?.try_into().ok()?);
    let len = usize::from(*bytes.get(8)?);
    let reason = bytes.get(9..)?;
    (len <= 64 && reason.len() == len && reason.iter().all(u8::is_ascii_graphic))
        .then(|| (String::from_utf8_lossy(reason).into_owned(), sequence))
}


#[cfg(test)]
mod match_terminated_tests {
    use super::*;

    #[test]
    fn match_terminated_round_trips_and_rejects_malformed_frames() {
        let bytes = encode_match_terminated("observer-mismatch-after-rebase", 9_001);
        assert_eq!(decode_match_terminated(&bytes), Some(("observer-mismatch-after-rebase".into(), 9_001)));
        // Non-graphic bytes are stripped and the reason is capped at 64 bytes.
        let long = format!("a b\n{}", "x".repeat(100));
        let (reason, _) = decode_match_terminated(&encode_match_terminated(&long, 1)).unwrap();
        assert_eq!(reason.len(), 64);
        assert!(reason.starts_with("abxx"));
        assert_eq!(decode_match_terminated(&bytes[..7]), None);
        let mut truncated = bytes.clone();
        truncated.pop();
        assert_eq!(decode_match_terminated(&truncated), None);
        let mut control = bytes;
        control[9] = b'\n';
        assert_eq!(decode_match_terminated(&control), None);
    }
}

#[cfg(test)]
mod loading_tests {
    use super::*;

    #[test]
    fn loading_messages_round_trip_and_reject_malformed_frames() {
        assert_eq!(decode_loading_progress(&400u16.to_be_bytes()), Some(400));
        assert_eq!(decode_loading_progress(&u16::MAX.to_be_bytes()), Some(LOADING_DONE));
        assert_eq!(decode_loading_progress(&[1]), None);
        let seats = vec![(1, 400), (6, 1000)];
        let bytes = encode_loading_roster(&seats);
        assert_eq!(decode_loading_roster(&bytes), Some(seats));
        assert_eq!(decode_loading_roster(&bytes[..11]), None);
        assert_eq!(decode_loading_roster(&[0; 33 * 6]), None);
    }
}
