//! Connection-local, never stored in RuntimeContext or the team projection.
use super::{bootstrap::Seat, Link, TeamGameStart, TeamTickFrame, MOST_TICKS};
use anyhow::{ensure, Result};
use std::time::Instant;

pub(crate) struct Adoption {
    seat: Seat,
    observed_em48: u64,
    observed_em49: u64,
    observed_em49_first_seq: u64,
    observed_em49_last_seq: u64,
    observed_exact: bool,
    deadline: Instant,
    next: Option<(u64, u64)>,
    bridge: usize,
    revision: Option<Option<u64>>,
    staged: Option<([u8; 60], Box<Link>)>,
    active: Option<Box<Link>>,
    player: Option<Box<super::player::LinkPlayer>>,
    retired: bool,
    restored: bool,
    agreed: Option<super::capability::Agreed>,
    profile: Option<super::capability::Profile>,
    warming: Option<super::exact_motion::ExactMotion>,
    exact: Option<super::exact_motion::ExactMotion>,
}

impl Adoption {
    pub(crate) fn reserved_generation(&self)->u64 { self.seat.generation }
    pub(crate) fn new(seat: Seat, deadline: Instant) -> Result<Self> {
        ensure!(seat.match_id != [0; 16] && seat.player != 0 && seat.generation != 0
            && deadline > Instant::now()
            && deadline.saturating_duration_since(Instant::now()) <= crate::lockstep_timing::LINK_LOST_AFTER,
            "invalid link authorization");
        Ok(Self { seat, observed_em48: 0, observed_em49: 0, observed_em49_first_seq: 0, observed_em49_last_seq: 0, observed_exact: false, deadline, next: None, bridge: 0, revision: None,
            staged: None, active: None, player: None, retired: false, restored: false, agreed:None, profile:None, warming:None, exact:None })
    }
    pub(crate) fn negotiate(&mut self, grant:super::capability::Agreed) -> Result<()> {
        self.joining()?;
        ensure!(self.next.is_none() && self.agreed.is_none(), "duplicate exact grant");
        if super::capability::short48_observation_enabled() {
            let (version, flags) = grant.diagnostic_codec();
            eprintln!("EXNEG side=client seat={} generation={} version={version} flags={flags}",
                self.seat.player, self.seat.generation);
            self.observed_exact = true;
        }
        self.agreed=Some(grant);
        Ok(())
    }

    pub(crate) fn retire(&mut self) {
        self.agreed=None;
        self.profile=None;
        self.warming=None;
        self.exact=None;
        self.retired = true;
        self.staged = None;
        self.active = None;
        self.player = None;
    }
    pub(crate) fn deadline(&self) -> Option<Instant> {
        (self.active.is_none() && self.player.is_none()).then_some(self.deadline)
    }
    fn joining(&self) -> Result<()> {
        ensure!(!self.retired && self.player.is_none() && self.active.is_none() && Instant::now() < self.deadline, "link expired");
        Ok(())
    }
    pub(crate) fn start(&mut self, msg: &TeamGameStart, session: Option<u64>) -> Result<()> {
        self.joining()?;
        ensure!(self.next.is_none() && session == Some(self.seat.generation)
            && msg.snapshot_id.as_ref().is_some_and(|id| id.match_instance_id == self.seat.match_id)
            && msg.player_id == self.seat.player && msg.team_id == self.seat.team
            && msg.view_epoch.as_ref().map(|v| v.value) == Some(self.seat.epoch), "wrong link scope");
        if let Some(grant) = self.agreed.take() {
            let profile = grant.profile();
            self.warming = Some(profile.seed(msg)
                .ok_or_else(|| anyhow::anyhow!("invalid exact snapshot"))?);
            self.profile = Some(profile);
        }
        self.next = Some((msg.replica_start_tick, msg.next_team_sequence));
        Ok(())
    }
    pub(crate) fn restored(&mut self, id: [u8;16], generation: u64) -> Result<()> {
        self.joining()?;
        ensure!(self.next.is_some() && !self.restored && id == self.seat.match_id
            && generation == self.seat.generation, "unverified replica start");
        self.restored = true;
        Ok(())
    }
    fn scope(&self, f: &TeamTickFrame) -> bool {
        f.team_id == self.seat.team && f.view_epoch.as_ref().map(|e| e.value) == Some(self.seat.epoch)
            && f.foretold_wrongly.is_empty()
    }
    fn advance(&mut self, f: &TeamTickFrame) -> Result<()> {
        ensure!(f.foretold_wrongly.is_empty(), "wire correction");
        self.advance_cursor(f)
    }
    fn advance_cursor(&mut self, f: &TeamTickFrame) -> Result<()> {
        ensure!(f.team_id == self.seat.team
            && f.view_epoch.as_ref().map(|e| e.value) == Some(self.seat.epoch)
            && self.next == Some((f.replica_tick,f.team_sequence)), "link gap");
        self.next = f.replica_tick.checked_add(1).zip(f.team_sequence.checked_add(1));
        ensure!(self.next.is_some(), "link overflow");
        Ok(())
    }
    pub(crate) fn raw(&mut self, f: &TeamTickFrame) -> Result<()> {
        self.joining()?;
        ensure!(self.staged.is_none() && self.bridge < MOST_TICKS, "unexpected raw tick");
        ensure!(self.warming.is_some() || self.bridge == 0, "duplicate model warmup");
        ensure!(f.padding.iter().all(|&byte| byte == 0), "invalid bridge padding");
        self.advance(f)?;
        if let Some(warm)=self.warming.as_mut() {
            // Match the authority's canonical model input without altering the raw receipt.
            let mut canonical = f.clone();
            canonical.padding.clear();
            ensure!(warm.encode_frame(canonical).is_some(), "invalid exact bridge");
        }
        self.bridge += 1;
        self.revision = Some(f.authority_revision.as_ref().map(|v| v.value));
        Ok(())
    }
    pub(crate) fn stage(&mut self, bytes: &[u8]) -> Result<()> {
        self.joining()?;
        ensure!(self.staged.is_none() && bytes.len() > 60, "invalid link state");
        let mut head: [u8;60] = bytes[..60].try_into()?;
        let seat = self.seat;
        let tick = u64::from_be_bytes(head[44..52].try_into()?);
        let seq = u64::from_be_bytes(head[52..60].try_into()?);
        ensure!(&head[..4] == b"TL20" && head[4..20] == seat.match_id
            && head[20..24] == seat.player.to_be_bytes() && head[24..28] == seat.team.to_be_bytes()
            && head[28..36] == seat.generation.to_be_bytes() && head[36..44] == seat.epoch.to_be_bytes()
            && tick != 0 && self.next.is_some() && tick.checked_add(1).zip(seq.checked_add(1)) == self.next,
            "link prefix mismatch");
        let model = Box::new(Link::load(&bytes[60..]).ok_or_else(|| anyhow::anyhow!("invalid link model"))?);
        let last = model.last.as_ref().unwrap();
        ensure!(self.scope(last) && (last.replica_tick,last.team_sequence) == (tick,seq)
            && self.revision.is_none_or(|v| v == last.authority_revision.as_ref().map(|a| a.value))
            && model.save() == bytes[60..], "inconsistent link model");
        head[..4].copy_from_slice(b"TA20");
        self.staged = Some((head,model));
        Ok(())
    }
    pub(crate) fn adopt(&mut self, epoch: u64, tick: u64, seq: u64, send: impl FnOnce([u8;60])->Result<()>) -> Result<()> {
        self.joining()?;
        ensure!(self.restored && self.seat.epoch == epoch && self.next == Some((tick,seq)), "replica not at cut");
        let (ack,model) = self.staged.take().ok_or_else(|| anyhow::anyhow!("missing link state"))?;
        ensure!(self.bridge > 0, "empty model cut");
        self.active = Some(model);
        if let Err(e) = send(ack) { self.retire(); return Err(e); }
        self.exact=self.warming.take();
        Ok(())
    }
    // Only for a separately assigned exact carrier. Never dispatch 0x39 here.
    pub(crate) fn exact_wire(&mut self, tag: u8, payload: &[u8]) -> Result<TeamTickFrame> {
        // The reader owns one connection-local gate, initialized by authorize_link20.
        let live = self.seat;
        let result = (|| {
            ensure!(tag == crate::wire_tags::TAG_TEAM_EXACT, "wrong exact carrier");
            let profile = self.profile.ok_or_else(|| anyhow::anyhow!("missing exact codec"))?;
            let bytes = profile.body(live, payload)
                .ok_or_else(|| anyhow::anyhow!("invalid exact envelope"))?;
            self.restore_exact(live, profile, bytes)
        })();
        if result.is_ok() && self.observed_exact && payload.starts_with(b"EM48") {
            self.observed_em48 = self.observed_em48.saturating_add(1);
        }
        if self.observed_exact && payload.starts_with(b"EM49") {
            if let Ok(frame) = &result {
                if self.observed_em49 == 0 {
                    self.observed_em49_first_seq = frame.team_sequence;
                }
                self.observed_em49_last_seq = frame.team_sequence;
                self.observed_em49 = self.observed_em49.saturating_add(1);
            }
        }
        if result.is_err() { self.retire(); }
        result
    }

    fn restore_exact(&mut self, live:Seat, profile:super::capability::Profile, bytes:&[u8]) -> Result<TeamTickFrame> {
        ensure!(!self.retired && self.active.is_some() && live==self.seat, "inactive exact stream");
        let Some(frame) = self.exact.as_mut().and_then(|model| profile.decode(model, bytes)) else {
            self.retire();
            anyhow::bail!("invalid exact frame");
        };
        if let Err(e)=self.advance(&frame) { self.retire(); return Err(e); }
        Ok(frame)
    }
    // Opt in only when a local presentation clock is bound to this adopted seat.
    // The clock cannot supply messages or correction rows.
    pub(crate) fn bind_local_clock(&mut self, live: Seat, now: Instant) -> Result<()> {
        ensure!(!self.retired && live == self.seat && self.exact.is_none()
            && self.player.is_none(), "inactive prediction seat");
        let model = self.active.take().ok_or_else(|| anyhow::anyhow!("no adopted model"))?;
        let Some(player) = super::player::LinkPlayer::from_model(*model, now) else {
            self.retire();
            anyhow::bail!("invalid local clock");
        };
        self.player = Some(Box::new(player));
        Ok(())
    }
    pub(crate) fn local_due(&mut self, live: Seat, now: Instant) -> Result<Vec<TeamTickFrame>> {
        if self.retired || live != self.seat || self.exact.is_some() {
            self.retire();
            anyhow::bail!("stale local clock");
        }
        let frames = self.player.as_mut().ok_or_else(|| anyhow::anyhow!("no local clock"))?.due(now);
        // Only this owned player may originate corrections, never bytes from a caller.
        for frame in &frames {
            if let Err(e) = self.advance_cursor(frame) { self.retire(); return Err(e); }
        }
        Ok(frames)
    }
    pub(crate) fn delta(&mut self, bytes: &[u8]) -> Result<Vec<TeamTickFrame>> {
        ensure!(self.exact.is_none(), "legacy tag on exact stream");
        ensure!(!self.retired, "link retired");
        if let Some(player) = self.player.as_mut() {
            let now = Instant::now();
            if !player.receive_adopted(bytes, now) {
                self.retire();
                anyhow::bail!("invalid predicted delta");
            }
            return self.local_due(self.seat, now);
        }
        let (_,frames) = self.active.as_mut().and_then(|l| l.receive_bounded(bytes, Some(super::CATCH_UP)))
            .ok_or_else(|| anyhow::anyhow!("unexpected link delta"))?;
        ensure!(!frames.is_empty(), "empty link delta");
        for frame in &frames { self.advance(frame)?; }
        Ok(frames)
    }
}

impl Drop for Adoption {
    fn drop(&mut self) {
        if self.observed_exact {
            eprintln!("EXNEGCOUNT side=client seat={} generation={} em48={}",
                self.seat.player, self.seat.generation, self.observed_em48);
            eprintln!("EXNEG49 side=client seat={} generation={} adopted={} first_seq={} last_seq={}",
                self.seat.player, self.seat.generation, self.observed_em49,
                self.observed_em49_first_seq, self.observed_em49_last_seq);
        }
    }
}