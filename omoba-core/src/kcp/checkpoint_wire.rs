//! Lossless checkpoint encoding on negotiated Exact sessions.
use prost::{DecodeError, Message, encoding::{decode_varint, encode_varint}};
use crate::game_proto::{AuthorityRevision, ClientReplicaCheckpointReport, ViewEpoch};

const HASH_LEN: usize = 32;

pub(super) fn pack(report: &ClientReplicaCheckpointReport) -> Option<Vec<u8>> {
    let revision = report.authority_revision.as_ref()?.value;
    let epoch = report.view_epoch.as_ref()?.value;
    if [&report.pre_repair_hash, &report.post_repair_hash, &report.encoded_frame_hash]
        .iter().any(|hash| hash.len() != HASH_LEN)
    {
        return None;
    }
    let equal = report.pre_repair_hash == report.post_repair_hash;
    // Protobuf cannot start with a field tag of zero.
    let mut bytes = Vec::with_capacity(2 + 5 * 10 + 3 * HASH_LEN);
    bytes.extend_from_slice(&[0, u8::from(equal)]);
    for value in [u64::from(report.team_id), report.frame_sequence, report.replica_tick, revision, epoch] {
        encode_varint(value, &mut bytes);
    }
    bytes.extend_from_slice(&report.pre_repair_hash);
    if !equal {
        bytes.extend_from_slice(&report.post_repair_hash);
    }
    bytes.extend_from_slice(&report.encoded_frame_hash);
    Some(bytes)
}

pub fn decode(payload: &[u8], exact: bool) -> Result<ClientReplicaCheckpointReport, DecodeError> {
    if payload.first() != Some(&0) {
        return ClientReplicaCheckpointReport::decode(payload);
    }
    if !exact {
        return Err(DecodeError::new("compact checkpoint without Exact agreement"));
    }
    let Some((&kind, mut bytes)) = payload[1..].split_first() else {
        return Err(DecodeError::new("missing compact checkpoint flags"));
    };
    let equal = match kind {
        0 => false,
        1 => true,
        _ => return Err(DecodeError::new("invalid compact checkpoint flags")),
    };
    let team_id = u32::try_from(decode_varint(&mut bytes)?)
        .map_err(|_| DecodeError::new("compact checkpoint team out of range"))?;
    let frame_sequence = decode_varint(&mut bytes)?;
    let replica_tick = decode_varint(&mut bytes)?;
    let authority_revision = Some(AuthorityRevision { value: decode_varint(&mut bytes)? });
    let view_epoch = Some(ViewEpoch { value: decode_varint(&mut bytes)? });
    if bytes.len() != HASH_LEN * if equal { 2 } else { 3 } {
        return Err(DecodeError::new("invalid compact checkpoint digest length"));
    }
    let pre = &bytes[..HASH_LEN];
    let post = if equal { pre } else { &bytes[HASH_LEN..2 * HASH_LEN] };
    let encoded = &bytes[bytes.len() - HASH_LEN..];
    Ok(ClientReplicaCheckpointReport {
        team_id,
        frame_sequence,
        replica_tick,
        authority_revision,
        view_epoch,
        pre_repair_hash: pre.to_vec(),
        post_repair_hash: post.to_vec(),
        encoded_frame_hash: encoded.to_vec(),
    })
}
