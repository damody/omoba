//! The team frames of one connection, in order. Both ends start from the same `TeamGameStart` and keep
//! the same model of what the team was told, so a frame carries only what the model does not foretell.
//! A raw frame always works: both ends then start over from it. The sender falls back to that by itself
//! (a gap, a rebase), so nothing has to be negotiated beyond the protocol version.
use super::{exact_motion::ExactMotion, set_motion::SetMotion};
use crate::game_proto::{TeamGameStart, TeamTickFrame};

#[derive(Default)]
pub struct FrameStream(Option<(SetMotion, ExactMotion)>);

impl FrameStream {
    fn encode_with((sets, model): &mut (SetMotion, ExactMotion), frame: &TeamTickFrame) -> Option<Vec<u8>> {
        let mut frame = frame.clone();
        sets.apply(&mut frame, false)?;
        Some(model.encode_frame(frame)?.0)
    }

    pub fn start(&mut self, start: &TeamGameStart) {
        self.0 = ExactMotion::for_stream(Some(start)).map(|model| (SetMotion::default(), model));
    }

    /// This frame goes out, or came in, as it is.
    pub fn raw(&mut self, frame: &TeamTickFrame) {
        // The first frame after the start leaves the model of the start in place.
        if self.0.as_mut().is_some_and(|both| Self::encode_with(both, frame).is_some()) { return; }
        self.0 = ExactMotion::for_stream(None).map(|model| (SetMotion::default(), model))
            .and_then(|mut both| Self::encode_with(&mut both, frame).map(|_| both));
    }

    /// `None`: send this frame raw (and tell this stream with [`Self::raw`]).
    pub fn encode(&mut self, frame: &TeamTickFrame) -> Option<Vec<u8>> {
        let mut both = self.0.take()?;
        let bytes = Self::encode_with(&mut both, frame)?;
        self.0 = Some(both);
        Some(bytes)
    }

    /// `None`: the two ends no longer agree; the connection has to start over.
    pub fn decode(&mut self, bytes: &[u8]) -> Option<TeamTickFrame> {
        let (sets, model) = self.0.as_mut()?;
        let mut frame = model.decode_frame(bytes)?.0;
        sets.apply(&mut frame, true)?;
        Some(frame)
    }
}
