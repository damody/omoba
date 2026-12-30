//! Per-seat Exact codec negotiation and carrier identity.
use super::{ExactMotion, Seat, TeamGameStart, TeamTickFrame};
use prost::Message;
use sha2::{Digest, Sha256};

pub const LEGACY: &[u8] = b"PD21\x14\x00\x15\x00";
const EX33: &[u8] = b"PD21\x14\x00\x15\x00EX\x21\x01";
const EA33: &[u8] = b"PD21\x14\x00\x15\x00EA\x21\x01";
const EX48: &[u8] = b"PD21\x14\x00\x15\x00EX\x30\x03";
const EA48: &[u8] = b"PD21\x14\x00\x15\x00EA\x30\x03";
const EX49: &[u8] = b"PD21\x14\x00\x15\x00EX\x31\x07";
const EA49: &[u8] = b"PD21\x14\x00\x15\x00EA\x31\x07";
const HEADER_MAX: usize = 20 + 2 * 5 + 2 * 10;
const CHECK_LEN: usize = 32;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Profile { Exact33, Short48, Columns49 }

#[derive(Clone, Copy)]
pub struct Offer(Option<Profile>);
pub struct Agreed(pub(super) Profile);

impl Offer {
    pub fn raw() -> Self { Self(None) }
    pub fn local() -> Self {
        let enabled = |name| std::env::var_os(name).as_deref() == Some(std::ffi::OsStr::new("1"));
        if !enabled("OM_WIRE20_EXACT") {
            Self::raw()
        } else if cfg!(feature = "kcp") && enabled("OM_WIRE20_EXACT_WALK49") {
            Self(Some(Profile::Columns49))
        } else if cfg!(feature = "kcp") && enabled("OM_WIRE20_EXACT_WALK48") {
            Self(Some(Profile::Short48))
        } else {
            Self(Some(Profile::Exact33))
        }
    }
    pub fn bytes(self) -> &'static [u8] {
        match self.0 {
            None => LEGACY,
            Some(Profile::Exact33) => EX33,
            Some(Profile::Short48) => EX48,
            Some(Profile::Columns49) => EX49,
        }
    }
    pub fn answer(self, request: &[u8]) -> Option<(&'static [u8], Option<Agreed>)> {
        if request == LEGACY { return Some((LEGACY, None)); }
        let supported = self.0?;
        let profile = match request {
            EX33 => Profile::Exact33,
            EX48 if matches!(supported, Profile::Short48 | Profile::Columns49) => Profile::Short48,
            EX49 if supported == Profile::Columns49 => Profile::Columns49,
            _ => return None,
        };
        Some((profile.accept(), Some(Agreed(profile))))
    }
    pub fn confirm(self, reply: &[u8]) -> Option<Option<Agreed>> {
        match self.0 {
            None if reply == LEGACY => Some(None),
            Some(profile) if reply == profile.accept() => Some(Some(Agreed(profile))),
            _ => None,
        }
    }
}

impl Agreed {
    pub fn diagnostic_codec(&self) -> (u8, u8) {
        match self.0 {
            Profile::Exact33 => (33, 1),
            Profile::Short48 => (48, 3),
            Profile::Columns49 => (49, 7),
        }
    }
}

pub fn short48_observation_enabled() -> bool {
    static ENABLED: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ENABLED.get_or_init(|| std::env::var_os("OM_EXACT_NEG_DIAG").as_deref() == Some(std::ffi::OsStr::new("1")))
}

impl Profile {
    fn accept(self) -> &'static [u8] {
        match self { Self::Exact33 => EA33, Self::Short48 => EA48, Self::Columns49 => EA49 }
    }

    pub(crate) fn seed(self, start: &TeamGameStart) -> Option<ExactMotion> {
        let mut model = ExactMotion::from_start(start)?;
        if self != Self::Exact33 {
            #[cfg(not(feature = "kcp"))]
            return None;
            #[cfg(feature = "kcp")]
            model.enable_short_walk();
            #[cfg(feature = "kcp")]
            if self == Self::Columns49 { model.enable_walk_columns(); }
        }
        Some(model)
    }

    pub(crate) fn frame_check(self, frame: &TeamTickFrame) -> Option<[u8; CHECK_LEN]> {
        // Prost uses the preserved field/repeated-row order and this schema
        // contains no map in the encoded TeamTickFrame graph.
        (self != Self::Exact33).then(|| Sha256::digest(frame.encode_to_vec()).into())
    }

    fn header<'a>(self, seat: Seat, bytes: &'a mut [u8; HEADER_MAX]) -> &'a [u8] {
        let (fixed, mut suffix) = bytes.split_at_mut(20);
        fixed[..4].copy_from_slice(match self {
            Self::Exact33 => b"EM20", Self::Short48 => b"EM48", Self::Columns49 => b"EM49",
        });
        fixed[4..].copy_from_slice(&seat.match_id);
        for value in [u64::from(seat.player), u64::from(seat.team), seat.generation, seat.epoch] {
            prost::encoding::encode_varint(value, &mut suffix);
        }
        let written = HEADER_MAX - suffix.len();
        &bytes[..written]
    }

    pub(crate) fn body(self, seat: Seat, payload: &[u8]) -> Option<&[u8]> {
        use crate::wire_tags::{EXACT_HEADER_MIN, EXACT_MAX};
        if payload.len() <= EXACT_HEADER_MIN || payload.len() > EXACT_MAX { return None; }
        let mut scratch = [0; HEADER_MAX];
        let body = payload.strip_prefix(self.header(seat, &mut scratch))?;
        let check_len = if self != Self::Exact33 { CHECK_LEN } else { 0 };
        (body.len() > check_len).then_some(body)
    }

    pub(crate) fn wrap(self, seat: Seat, bytes: &[u8]) -> Option<std::sync::Arc<[u8]>> {
        use crate::wire_tags::{TAG_TEAM_EXACT, EXACT_MAX};
        let mut scratch = [0; HEADER_MAX];
        let header = self.header(seat, &mut scratch);
        let len = header.len().checked_add(bytes.len())?;
        let check_len = if self != Self::Exact33 { CHECK_LEN } else { 0 };
        if len > EXACT_MAX || bytes.len() <= check_len { return None; }
        let mut wire = Vec::with_capacity(len + 5);
        wire.push(TAG_TEAM_EXACT);
        wire.extend_from_slice(&(len as u32).to_be_bytes());
        wire.extend_from_slice(header);
        wire.extend_from_slice(bytes);
        Some(wire.into())
    }

    pub(crate) fn fits(self, seat: Seat, len: usize) -> bool {
        let mut scratch = [0; HEADER_MAX];
        len != 0 && self.header(seat, &mut scratch).len().checked_add(len)
            .is_some_and(|size| size <= crate::wire_tags::EXACT_MAX)
    }

    pub(crate) fn decode(self, model: &mut ExactMotion, body: &[u8]) -> Option<TeamTickFrame> {
        if self == Self::Exact33 { return Some(model.decode_frame(body)?.0); }
        let (encoded, check) = body.split_at_checked(body.len().checked_sub(CHECK_LEN)?)?;
        let (frame, _) = model.decode_frame(encoded)?;
        (self.frame_check(&frame)?.as_slice() == check).then_some(frame)
    }
}
