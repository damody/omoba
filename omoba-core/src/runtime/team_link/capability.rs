//! Optional extension of the private-format handshake, not a tag allocation.
use super::{bootstrap::Seat, exact_motion::ExactMotion};
use crate::game_proto::{TeamGameStart, TeamTickFrame};

#[path = "exact_profile.rs"]
mod exact_profile;
pub use exact_profile::{short48_observation_enabled, Agreed, Offer, LEGACY};
pub(super) use exact_profile::Profile;

// A token is consumed once, only after a validated seat's actual adoption.
// The link model is never converted to an exact pose. Both ends replay the
// same verified snapshot and original prefix, with no reference to Link::load.
pub struct Active {
    seat: Seat,
    model: ExactMotion,
    profile: Profile,
}
impl Agreed {
    pub(super) fn profile(&self) -> Profile { self.0 }

    pub(super) fn activate(self, seat: Seat, ack: &[u8], start: &TeamGameStart,
        prefix: &[&TeamTickFrame]) -> Option<Active> {
        let last=prefix.last()?;
        if prefix.len()>super::MOST_TICKS || seat.generation==0 || seat.player==0
            || seat.match_id==[0;16] || seat.epoch==0 || seat.team==0
            || start.player_id!=seat.player || start.team_id!=seat.team
            || start.view_epoch.as_ref()?.value!=seat.epoch
            || start.snapshot_id.as_ref()?.match_instance_id.as_slice()!=seat.match_id
            || ack.len()!=60 || &ack[..4]!=b"TA20" || ack[4..20]!=seat.match_id
            || ack[20..24]!=seat.player.to_be_bytes() || ack[24..28]!=seat.team.to_be_bytes()
            || ack[28..36]!=seat.generation.to_be_bytes() || ack[36..44]!=seat.epoch.to_be_bytes()
            || ack[44..52]!=last.replica_tick.to_be_bytes() || ack[52..60]!=last.team_sequence.to_be_bytes()
        { return None; }
        let profile = self.profile();
        let mut model = profile.seed(start)?;
        for frame in prefix { model.encode_frame((**frame).clone())?; }
        Some(Active { seat, model, profile })
    }
}

impl Active {
    pub(super) fn wrap(&self, live: Seat, body: &[u8]) -> Option<std::sync::Arc<[u8]>> {
        if self.seat != live { return None; }
        self.profile.wrap(live, body)
    }

    pub(super) fn accepts(&self, live: Seat, payload: &[u8]) -> bool {
        self.seat == live && self.profile.body(live, payload).is_some()
    }

    pub(super) fn encode(&mut self, live: Seat, frame: TeamTickFrame) -> Option<Vec<u8>> {
        if self.seat!=live { return None; }
        let frame_check = self.profile.frame_check(&frame);
        #[cfg(feature="kcp")]
        let scope=(frame.server_tick,frame.replica_tick,frame.team_sequence);
        #[cfg(feature="kcp")]
        {
            static ENABLED: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
            if self.profile == Profile::Exact33 && matches!(live.player,1|9|10) && matches!(scope.1,1463|1548|1576|1793..=1795)
                && *ENABLED.get_or_init(|| std::env::var_os("OM_CORRECTION_MEASURE38").as_deref()
                    == Some(std::ffi::OsStr::new("1")))
            {
                self.model.arm_correction38();
            }
        }
        #[cfg(feature="kcp")]
        let shadow = {
            static I8_ENABLED: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
            (self.profile == Profile::Exact33 && matches!(live.player, 1|9|10)
                && matches!(scope.1, 1463|1548|1576|1793..=1795)
                && *I8_ENABLED.get_or_init(|| std::env::var_os("OM_EXACT_I8_MEASURE40").as_deref()
                    == Some(std::ffi::OsStr::new("1"))))
                .then(|| (self.model.clone(), frame.clone()))
        };
        #[cfg(feature="kcp")]
        let walk_shadow = {
            static ENABLED: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
            (self.profile == Profile::Exact33 && matches!(live.player, 1|9|10)
                && matches!(scope.1, 1463|1548|1576|1793..=1795)
                && *ENABLED.get_or_init(|| std::env::var_os("OM_EXACT_WALK_RESIDUAL_DIAG").as_deref()
                    == Some(std::ffi::OsStr::new("1"))))
                .then(|| (self.model.clone(), frame.clone()))
        };
        let mut bytes=self.model.encode_frame(frame)?.0;
        #[cfg(feature="kcp")]
        if let Some((model, frame)) = walk_shadow {
            use sha2::{Digest, Sha256};
            let actual = bytes.len();
            let digest = Sha256::digest(&bytes);
            let context = format!("seat={} generation={} team={} view={} server={} replica={} seq={}",
                live.player, live.generation, live.team, live.epoch, scope.0, scope.1, scope.2);
            let status = match model.compare_walk_shapes(frame, &bytes) {
                Some([(face_body, face, _), (position_body, _, position), (both_body, _, _)]) => {
                    let best = actual.min(face_body).min(position_body).min(both_body);
                    format!("status=ok actual={actual} face_body={face_body} position_body={position_body} both_body={both_body} best={best} face={face} position={position} sha256={digest:x}")
                }
                None => format!("status=rejected actual={actual} sha256={digest:x}"),
            };
            crate::kcp::trace_lane_audit(format!("EXWALKRES {context} {status}"));
        }
        #[cfg(feature="kcp")]
        if let Some((model, input)) = shadow {
            use sha2::{Digest, Sha256};
            let actual_len = bytes.len();
            let digest = Sha256::digest(&bytes);
            let context = format!("seat={} generation={} team={} view={} server={} replica={} seq={}",
                live.player, live.generation, live.team, live.epoch, scope.0, scope.1, scope.2);
            let result = match model.compare_i8(input, &bytes) {
                Some((shadow_len, rows)) => format!("status=ok actual={} shadow={} rows={} sha256={:x}",
                    actual_len, shadow_len, rows, digest),
                None => format!("status=rejected actual={} sha256={:x}", actual_len, digest),
            };
            crate::kcp::trace_lane_audit(format!("EX40I8 {context} {result}"));
        }

        #[cfg(feature="kcp")]
        if let Some([n,selected,literal,raw,body,alt_raw,alt_body])=self.model.correction_metrics.take() {
            eprintln!("W9CORR38,{},{},{},{},{},{},{},{n},{selected},{literal},{raw},{body},{alt_raw},{alt_body}",
                live.player,live.generation,live.team,live.epoch,scope.0,scope.1,scope.2);
        }
        if let Some(check) = frame_check { bytes.extend_from_slice(&check); }
        if !self.profile.fits(live, bytes.len()) { return None; }
        Some(bytes)
    }
}
