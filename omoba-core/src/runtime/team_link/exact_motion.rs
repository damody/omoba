//! A distinct, negotiated frame transform, never input to the lossy Link::digest.
//! Empty payloads are reserved here for exact predictions. Restore before dispatch.
use crate::game_proto::{transition::Transition as T, TeamTickFrame};
use crate::runtime::{self, FactKind, attack_visual_state::AttackVisualState};
use prost::Message;
use std::collections::{BTreeMap, BTreeSet};

#[path="public_lane.rs"] mod public_lane;
#[cfg(feature="kcp")] #[path="lane_frame.rs"] mod lane_frame;
const WALK: u32 = FactKind::PreStepMovement as u32;
const SET: u32 = FactKind::Movement as u32;
const ATTACK: u32 = FactKind::AttackVisual as u32;

#[derive(Clone, Default)]
struct Body {
    pawn:public_lane::Pawn,
    epoch: u64,
    // Last two consecutive original walking samples, including the facing suffix.
    last: Option<(u64, Vec<u8>)>,
    velocity: Option<[i64; 2]>,
    attack: Option<Vec<u8>>,
}

fn coord(bytes: &[u8], axis: usize) -> i64 {
    i64::from_le_bytes(bytes[8*axis..8*axis+8].try_into().unwrap())
}

impl Body {
    fn advance(&self, tick: u64) -> Option<Vec<u8>> {
        let (when, previous) = self.last.as_ref()?;
        if when.checked_add(1)? != tick { return None; }
        let mut predicted = previous.clone();
        for (i, delta) in self.velocity?.into_iter().enumerate() {
            let value = coord(previous, i).checked_add(delta)?;
            predicted[8*i..8*i+8].copy_from_slice(&value.to_le_bytes());
        }
        Some(predicted)
    }

    fn remember(&mut self, tick: u64, raw: &[u8]) {
        self.velocity = self.last.as_ref().and_then(|(when, old)| {
            if when.checked_add(1)? != tick || old.len()!=raw.len() { return None; }
            Some([coord(raw,0).checked_sub(coord(old,0))?, coord(raw,1).checked_sub(coord(old,1))?])
        });
        self.last = Some((tick, raw.to_vec()));
    }
}

#[derive(Clone, Default)]
pub struct ExactMotion {
    #[cfg(feature="kcp")] dictionary: lane_frame::Residual,
    #[cfg(feature="kcp")] correction_probe: Option<Vec<(usize,Vec<u8>)>>,
    #[cfg(feature="kcp")] pub(super) correction_metrics: Option<[usize;7]>,
    #[cfg(feature="kcp")] history: lane_frame::History,
    #[cfg(feature="kcp")] columns: lane_frame::Columns,
    field:public_lane::Field,
    audit:bool,
    // team, view, server tick, replica tick, sequence
    first: Option<(u32,u64,u64,u64)>,
    revision: Option<u64>,
    cursor: Option<(u32,u64,u64,u64,u64)>,
    bodies: BTreeMap<u64,Body>,
    failed: bool,
    compact: bool,
    previous_dt: Option<i64>,
    pub compact_rows: usize,
    #[cfg(feature = "kcp")]
    walk_residual: u8,
    short_walk: u8,
    walk_columns: bool,
    #[cfg(feature = "kcp")]
    walk_face_rows: usize,
    #[cfg(feature = "kcp")]
    walk_position_rows: usize,
}

#[derive(Default, Debug)]
pub struct Counts {
    pub walks: usize,
    pub attacks: usize,
    pub raw_bytes_omitted: usize,
    pub corrections: usize,
}

fn reveal(id: u64, epoch: u64, bytes: &[u8]) -> Option<Body> {
    disclosed(id,epoch,runtime::visibility::disclosed_slices(bytes))
}

fn disclosed<'a>(id: u64, epoch: u64, parts: impl Iterator<Item=(u32,&'a [u8])>) -> Option<Body> {
    if id==0 || epoch==0 { return None; }
    let mut eligible = false;
    let mut body = Body { epoch, ..Body::default() };
    for (schema, raw) in parts {
        match schema {
            runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID => {
                let render = runtime::decode_demo_render_state(raw)?;
                body.pawn.side=render.team_id.saturating_sub(1) as usize;body.pawn.at=omoba_sim::Vec2::new(omoba_sim::Fixed64::from_raw(render.x_raw),omoba_sim::Fixed64::from_raw(render.y_raw));eligible = render.kind==2 && render.owner_player_id==0 && matches!(render.team_id,1|2);
            }
            runtime::DISCLOSED_TOWER_COMPONENT_SCHEMA_ID | runtime::DISCLOSED_STRUCTURE_COMPONENT_SCHEMA_ID => return None,
            runtime::visibility::DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID if raw.len()==40=>{
 body.pawn.alive=i64::from_be_bytes(raw[0..8].try_into().ok()?)>0;
 body.pawn.speed=omoba_sim::Fixed64::from_raw(i64::from_be_bytes(raw[16..24].try_into().ok()?).clamp(0,4096*1024));
}
runtime::attack_visual_state::RANGE_SCHEMA_ID=>{body.pawn.range=runtime::attack_visual_state::decode_range(raw)?;}
runtime::attack_visual_state::SCHEMA_ID => {
 body.pawn.clock(raw);
                AttackVisualState::decode(raw)?;
                body.attack=Some(raw.to_vec());
            }
            _ => {}
        }
    }
    eligible.then_some(body)
}

impl ExactMotion {
    pub fn enable_compact(&mut self) { self.compact = true; }
    pub fn disable_compact(&mut self) { self.compact = false; }
    /// The model of one ordered connection ([`super::frame_stream`]). Without a start it learns the
    /// units from the frames themselves.
    #[cfg(feature = "kcp")]
    pub fn for_stream(start: Option<&crate::game_proto::TeamGameStart>) -> Option<Self> {
        let _ = lane_frame::preload();
        let mut model = match start { Some(start) => Self::from_start(start)?, None => Self::default() };
        model.enable_short_walk();
        model.enable_walk_columns();
        Some(model)
    }
    /// Seed only from a verified team start, never from the full authority world.
    pub fn from_start(start: &crate::game_proto::TeamGameStart) -> Option<Self> {
        #[cfg(feature="kcp")] let _=lane_frame::preload();
        let snapshot = start.filtered_snapshot.as_ref()?;
        let view = start.view_epoch.as_ref()?.value;
        if view == 0 || start.team_id == 0 || snapshot.view_epoch.as_ref()?.value != view
            || snapshot.authoritative_tick != start.server_tick || snapshot.snapshot_id != start.snapshot_id
        { return None; }
        let identity = start.snapshot_id.as_ref()?;
        if identity.team_id != start.team_id || identity.view_epoch.as_ref()?.value != view
            || identity.authoritative_tick != start.server_tick { return None; }
        let replica = runtime::SelectiveReplicaRuntime::bootstrap_from_team_game_start(
            start, runtime::secure_replica_component_allowlist(), BTreeSet::new(),
        ).ok()?;
        let mut out = Self { field:public_lane::Field::from_start(start), audit:std::env::var("OM_LANE_STATS").as_deref()==Ok("1"), first: Some((start.team_id, view, start.replica_start_tick,
                                         start.next_team_sequence)), ..Self::default() };
        for (&id,row) in &replica.world().entities {
            if let Some(body) = disclosed(id, row.disclosure_epoch,
                row.components.iter().map(|(&schema,raw)| (schema,raw.as_slice()))) {
                out.bodies.insert(id,body);
            }
        }
        Some(out)
    }


    #[cfg(feature="kcp")]
    pub(super) fn arm_correction38(&mut self) {
        self.correction_probe=Some(Vec::new());
        self.correction_metrics=None;
    }

    #[cfg(feature="kcp")]
    fn correction38_body(&self, mut frame: TeamTickFrame) -> Option<(usize,Vec<u8>)> {
        let mut history=self.history.clone();
        let mut columns=self.columns.clone();
        let mut dictionary=self.dictionary.clone();
        history.apply(&mut frame,false)?;
        columns.pack(&mut frame)?;
        if frame.pre_step.as_ref().is_some_and(|s|s.transitions.len()>1) {
            if frame.encoded_len()>lane_frame::LIMIT {return None}
            reveal_delta(&mut frame,false)?;
        }
        let raw=frame.encode_to_vec();
        let size=raw.len();
        Some((size,dictionary.pack(raw)?))
    }

    /// Inner body only. No KCP, tag allocation, pacing or retransmission here.
    pub fn encode_frame(&mut self, frame: TeamTickFrame) -> Option<(Vec<u8>, Counts)> {
        let (mut packed, stats) = self.pack(frame)?;
        if self.walk_columns { walk_columns(&mut packed, false); }
        #[cfg(feature="kcp")]
        let sample=self.correction_probe.take().map(|rows| {
            let control=self.correction38_body(packed.clone());
            let mut literal=packed.clone();
            let mut selected_bytes=0usize;
            let mut literal_bytes=0usize;
            let alternative=(|| {
                for (index,raw) in &rows {
                    let event=literal.step.as_mut()?.public_events.get_mut(*index)?;
                    selected_bytes+=event.sanitized_payload.len();
                    literal_bytes+=raw.len();
                    event.sanitized_payload.clone_from(raw);
                }
                self.correction38_body(literal)
            })();
            (rows.len(),selected_bytes,literal_bytes,control,alternative)
        });
        #[cfg(feature="kcp")] self.history.apply(&mut packed,false)?;
        #[cfg(feature="kcp")] self.columns.pack(&mut packed)?;
        #[cfg(feature="kcp")] if packed.pre_step.as_ref().is_some_and(|s|s.transitions.len()>1) {
            if packed.encoded_len()>lane_frame::LIMIT {return None}
            reveal_delta(&mut packed, false)?;
        }
        let bytes=packed.encode_to_vec();
        #[cfg(feature="kcp")] let raw_size=bytes.len();
        #[cfg(feature="kcp")] let bytes=self.dictionary.pack(bytes)?;
        #[cfg(feature="kcp")]
        if let Some((count,selected,literal,control,alternative))=sample {
            let checked=control.is_some_and(|(n,body)| n==raw_size && body==bytes);
            if let Some((alt_raw,alt_body))=alternative.filter(|_| checked) {
                self.correction_metrics=Some([count,selected,literal,raw_size,bytes.len(),alt_raw,alt_body.len()]);
            }
        }
        Some((bytes, stats))
    }

    pub fn decode_frame(&mut self, bytes: &[u8]) -> Option<(TeamTickFrame, Counts)> {
        #[cfg(feature="kcp")] let Some(decoded)=self.dictionary.unpack(bytes) else {self.failed=true;return None};
        #[cfg(feature="kcp")] let bytes=decoded.as_slice();
        let Ok(mut frame)=TeamTickFrame::decode(bytes) else {
            self.failed=true;
            return None;
        };
        #[cfg(feature="kcp")] reveal_delta(&mut frame, true)?;
        #[cfg(feature="kcp")] self.columns.unpack(&mut frame)?;
        #[cfg(feature="kcp")] self.history.apply(&mut frame,true)?;
        if self.walk_columns { walk_columns(&mut frame, true); }
        self.restore(frame)
    }

    /// Use a separate instance per reliable ordered stream. Commit a send only
    /// once; retransmissions use the saved bytes. On error discard this stream.
    fn pack(&mut self, frame: TeamTickFrame) -> Option<(TeamTickFrame, Counts)> {
        self.transform(frame,false)
    }

    fn restore(&mut self, frame: TeamTickFrame) -> Option<(TeamTickFrame, Counts)> {
        self.transform(frame,true)
    }

    fn transform(&mut self, mut frame: TeamTickFrame, decode: bool) -> Option<(TeamTickFrame, Counts)> {
        if self.failed { return None; }
        // A partially consumed frame must never become the basis of a retry.
        self.failed=true;
        let mut counts=Counts::default();
        let team=frame.team_id;
        let view=frame.view_epoch.as_ref()?.value;
        let tick=frame.replica_tick;
        if view==0 || team==0 || frame.protocol_version != crate::transport::SELECTIVE_LOCKSTEP_PROTOCOL_VERSION {
            return None;
        }
        if self.first.is_some_and(|start| start!=(team,view,tick,frame.team_sequence)) { return None; }
        self.first=None;
        let revision=frame.authority_revision.as_ref()?.value;
        if self.revision.is_some_and(|prev| prev.checked_add(2)!=Some(revision)) { return None; }
        self.revision=Some(revision);
        if let Some((old_team,old_view,server,t,seq))=self.cursor {
            if old_team!=team || old_view!=view || server.checked_add(1)?!=frame.server_tick
                || t.checked_add(1)?!=tick || seq.checked_add(1)?!=frame.team_sequence {
                return None;
            }
        }
        // No state carried across snapshot/rebase, even if an ID is reused.
        if frame.post_step.as_ref().is_some_and(|post| post.rebase_notice.is_some()) { return None; }
        if !frame.script_module_swaps.is_empty() {
            self.bodies.clear();
        }
        let mut blocked=BTreeSet::new();
        for row in frame.pre_step.iter().flat_map(|s| &s.transitions) {
            let (id,baseline)=match row.transition.as_ref()? {
                T::Reveal(r)=>(r.replica_entity_id.as_ref()?.value,Some((r.disclosure_epoch.as_ref()?.value,&r.safe_baseline))),
                T::Replace(r)=>(r.replica_entity_id.as_ref()?.value,Some((r.disclosure_epoch.as_ref()?.value,&r.safe_baseline))),
                T::Hide(r)=>(r.replica_entity_id.as_ref()?.value,None),
                T::Forget(r)=>(r.replica_entity_id.as_ref()?.value,None),
            };
            self.bodies.remove(&id);
            blocked.insert(id);
            if let Some((epoch,bytes))=baseline {
                if let Some(body)=reveal(id,epoch,bytes) { self.bodies.insert(id,body); }
            }
        }
        if let Some(post)=&frame.post_step {
            for id in post.component_repairs.iter().map(|r| &r.replica_entity_id)
                .chain(post.entity_replaces.iter().map(|r| &r.replica_entity_id)) {
                let id=id.as_ref()?.value;
                self.bodies.remove(&id);
                blocked.insert(id);
            }
        }
        let events=frame.step.as_mut().map(|s| s.public_events.as_mut_slice()).unwrap_or_default();
        let delta=runtime::filtered_specs::lane_delta_raw(events);
        for (id,body) in &mut self.bodies {
            if blocked.contains(id) { continue; }
            match delta {
                Some(dt) if dt>=0 => if let Some(bytes)=&mut body.attack {
                    AttackVisualState::advance_encoded(bytes,dt);
                },
                _ => { body.attack=None; body.last=None; body.velocity=None; }
            }
        }
        // A post-step set wins irrespective of order. Duplicates are literal.
        let mut seen=BTreeSet::new();
        for event in events.iter() {
            if !matches!(event.event_kind,WALK|SET|ATTACK) { continue; }
            let id=event.subject.as_ref()?.value;
            if event.event_kind==SET || !seen.insert((id,event.event_kind)) {
                blocked.insert(id);
                if let Some(body)=self.bodies.get_mut(&id) {
                    body.last=None; body.velocity=None; body.attack=None;
                }
            }
        }
        public_lane::decide(&self.field,&mut self.bodies,&blocked,delta.unwrap_or(0));
        for (index,event) in events.iter_mut().enumerate() {
            let kind=event.event_kind;
            if !matches!(kind,WALK|ATTACK) { continue; }
            let id=event.subject.as_ref()?.value;
            let raw=&mut event.sanitized_payload;
            let eligible=self.bodies.get_mut(&id).filter(|b| b.epoch!=0 && !blocked.contains(&id));
            let Some(body)=eligible else {
                if raw.is_empty() { return None; }
                if decode && self.short_walk != 0 && kind == WALK && !matches!(raw.len(), 16 | 20) {
                    return None;
                }
                continue;
            };
            let prediction=if kind==WALK { body.pawn.guess.take().or_else(||body.advance(tick)) } else { body.pawn.wind.take().or_else(||body.attack.clone()) };
            let scaled = if self.compact && kind==WALK { body.scaled_base(tick,delta,self.previous_dt) } else { None };
            if decode && self.compact && kind==WALK && matches!(raw.len(),2|6) {
                *raw = decode_i8(raw,scaled?)?;
            }
            // Turning and holding still are common while fighting. Only reuse
            // coordinates from this visible body, never across a replacement.
            let prior=body.last.as_ref().map(|(_,row)| row.as_slice());
            if decode && kind==WALK && matches!(raw.len(),1|5) {
                let old=prior?;
                *raw=match raw.as_slice(){
                    [1]=>old.to_vec(),
                    [2]=>old.get(..16)?.to_vec(),
                    [3,a,b,c,d]=>{
                        let mut v=old.get(..16)?.to_vec();
                        v.extend([*a,*b,*c,*d]);v
                    }
                    _=>return None,
                };
            }
            #[cfg(feature = "kcp")]
            let walk_bases = (self.walk_residual != 0 && kind == WALK).then(|| WalkBases {
                predicted: prediction.as_deref().map(walk_axes),
                previous: prior.map(walk_axes),
                facing: body.pawn.face,
            });
            #[cfg(feature = "kcp")]
            if decode && self.short_walk != 0 && kind == WALK &&
                (matches!(raw.len(), 2 | 6) || (raw.len() == 3 && raw[0] >= 16)) {
                *raw = decode_short_walk(raw, walk_bases?)?;
            } else if decode && matches!(raw.len(), 3 | 7) {
                if let Some(bases) = walk_bases {
                    *raw = decode_walk_residual(raw, bases)?;
                }
            }
            let same_position=!decode && kind==WALK && prior.is_some_and(|old| old.get(..16)==raw.get(..16));
            let same_sample=same_position && prior==Some(raw.as_slice());
            // A legal pre-move used to be exactly 16 or 20 bytes. Version 2
            // uses 4/8 for a pair of signed residuals and optional facing.
            if decode && kind==WALK && matches!(raw.len(),4|8) {
                let base=prediction.as_ref()?;
                let mut restored=Vec::with_capacity(raw.len()+12);
                for axis in 0..2 {
                    let gap=i16::from_le_bytes(raw[2*axis..2*axis+2].try_into().ok()?);
                    restored.extend(coord(base,axis).checked_add(i64::from(gap))?.to_le_bytes());
                }
                restored.extend_from_slice(&raw[4..]);
                *raw=restored;
            }
            let omitted=if decode && raw.is_empty() {
                *raw=prediction.clone()?;
                true
            } else {
                if raw.is_empty() { return None; }
                let same=prediction.as_ref()==Some(raw);
                if prediction.is_some() && !same {
                    counts.corrections+=1;
                    #[cfg(feature="kcp")]
                    if kind==WALK {
                        if let Some(rows)=self.correction_probe.as_mut() {
                            rows.push((index,raw.clone()));
                        }
                    }
                }
                !decode && same
            };
            if kind==WALK {
                if !matches!(raw.len(),16|20) { return None; }
                let compact = if !decode && !omitted { scaled.and_then(|base| encode_i8(raw,base)) } else { None };
                #[cfg(feature = "kcp")]
                let walk_residual = if !decode && !omitted {
                    walk_bases.and_then(|bases| encode_walk_residual(raw,bases))
                } else {
                    None
                };
                #[cfg(feature = "kcp")]
                let short_walk = if !decode && !omitted && self.short_walk != 0 {
                    walk_bases.and_then(|bases| encode_short_walk(raw, bases, self.short_walk))
                } else {
                    None
                };
                body.pawn.applied(raw);
                body.remember(tick,raw);
                if !decode && !omitted {
                    if same_position {
                        let len=raw.len();
                        if same_sample {raw.clear();raw.push(1);}
                        else if len==16 {raw.clear();raw.push(2);}
                        else {raw.copy_within(16..,1);raw.truncate(5);raw[0]=3;}
                        counts.raw_bytes_omitted+=len-raw.len();
                    } else if let Some(base)=prediction.as_ref(){
                        let gap=|i|i16::try_from(coord(raw,i).checked_sub(coord(base,i))?).ok();
                        if let (Some(x),Some(y))=(gap(0),gap(1)){
                            raw.copy_within(16..,4);raw.truncate(raw.len()-12);
                            raw[..2].copy_from_slice(&x.to_le_bytes());
                            raw[2..4].copy_from_slice(&y.to_le_bytes());
                            counts.raw_bytes_omitted+=12;
                        }
                    }
                }
                if let Some(candidate) = compact.filter(|candidate| candidate.len()<raw.len()) {
                    counts.raw_bytes_omitted+=raw.len()-candidate.len();
                    self.compact_rows+=1;
                    *raw=candidate;
                }
                #[cfg(feature = "kcp")]
                if let Some(candidate)=walk_residual.filter(|candidate| {
                    let mask = if classify_walk_residual(candidate) { 1 } else { 2 };
                    self.walk_residual & mask != 0 && candidate.len() < raw.len()
                }) {
                    counts.raw_bytes_omitted+=raw.len()-candidate.len();
                    if classify_walk_residual(&candidate) { self.walk_face_rows+=1; }
                    else { self.walk_position_rows+=1; }
                    *raw=candidate;
                }
                #[cfg(feature = "kcp")]
                if let Some(candidate) = short_walk.filter(|candidate| candidate.len() < raw.len()) {
                    counts.raw_bytes_omitted += raw.len() - candidate.len();
                    *raw = candidate;
                }
            } else {
                AttackVisualState::decode(raw)?;
                body.pawn.clock(raw);body.attack=Some(raw.clone());
            }
            if omitted {
                if kind==WALK { counts.walks+=1; } else { counts.attacks+=1; }
                counts.raw_bytes_omitted+=raw.len();
                if !decode { raw.clear(); }
            }
        }
        self.cursor=Some((team,view,frame.server_tick,tick,frame.team_sequence));
        if self.audit && tick%60==0 {
            let line = format!("LANE28 tick={tick} team={team} decode={decode} bodies={} walks={} attacks={} corrected={} omitted_bytes={}",self.bodies.len(),counts.walks,counts.attacks,counts.corrections,counts.raw_bytes_omitted);
            #[cfg(feature = "kcp")]
            crate::kcp::trace_lane_audit(line);
            #[cfg(not(feature = "kcp"))]
            eprintln!("{line}");
        }
        self.previous_dt=delta;
        self.failed=false;
        Some((frame,counts))
    }
}

// EX27. A baseline's high count bit cannot occur in a valid Exact carrier:
// even an empty component needs eight bytes. Only full, earlier reveals in
// this same authorized row may serve as anchors. No chain or cross-row state.
#[cfg(feature="kcp")]
fn reveal_delta(frame: &mut TeamTickFrame, decode: bool) -> Option<()> {
    type Layout = Vec<(u32,usize)>;
    fn layout(raw: &[u8]) -> Option<Layout> {
        let count = u32::from_be_bytes(raw.get(..4)?.try_into().ok()?) as usize;
        if count > (raw.len()-4)/8 { return None; }
        let mut shape = Vec::with_capacity(count);
        let mut pos = 4;
        for (schema,value) in runtime::visibility::disclosed_slices(raw) {
            pos += 8 + value.len();
            shape.push((schema,value.len()));
        }
        (count == shape.len() && pos == raw.len()).then_some(shape)
    }
    const REF: u32 = 1 << 31;
    let mut anchors: Vec<Vec<u8>> = Vec::new();
    let mut by_layout = BTreeMap::<Layout,usize>::new();
    let mut remaining = lane_frame::LIMIT;
    let mut expanded = false;
    let Some(step) = frame.pre_step.as_mut() else { return Some(()) };
    for transition in &mut step.transitions {
        let Some(T::Reveal(reveal)) = transition.transition.as_mut() else {continue};
        let raw = &mut reveal.safe_baseline;
        let word = u32::from_be_bytes(raw.get(..4)?.try_into().ok()?);
        if word & REF != 0 {
            if !decode {return None}
            let anchor = anchors.get((word ^ REF) as usize)?;
            remaining = remaining.checked_sub(anchor.len())?;
            let width = anchor.len().div_ceil(8);
            if raw.len() >= anchor.len() {return None}
            let (mask,mut payload) = raw.get(4..)?.split_at_checked(width)?;
            let bits = anchor.len()%8;
            if bits != 0 && mask.last()? >> bits != 0 {return None}
            let mut restored = anchor.clone();
            for (i,dst) in restored.iter_mut().enumerate() {
                if mask[i/8] & (1 << (i%8)) != 0 {
                    let (&value,rest) = payload.split_first()?;
                    *dst=value;
                    payload=rest;
                }
            }
            if !payload.is_empty() || layout(&restored)? != layout(anchor)? {return None}
            expanded=true;
            *raw=restored;
            continue;
        }
        remaining = remaining.checked_sub(raw.len())?;
        if decode {
            anchors.push(raw.clone());
            continue;
        }
        let shape=layout(raw)?;
        if let Some(&index)=by_layout.get(&shape) {
            let anchor=&anchors[index];
            let mut delta=Vec::with_capacity(raw.len());
            delta.extend_from_slice(&(REF | u32::try_from(index).ok()?).to_be_bytes());
            delta.resize(4+raw.len().div_ceil(8),0);
            for (i,(&now,&prior)) in raw.iter().zip(anchor).enumerate() {
                if now!=prior {
                    delta[4+i/8] |= 1 << (i%8);
                    delta.push(now);
                }
            }
            if delta.len() < raw.len() {
                *raw=delta;
                continue;
            }
        }
        // A literal consumes an index on BOTH peers even if a previous
        // anchor with this shape remains the preferred reference.
        by_layout.entry(shape).or_insert(anchors.len());
        anchors.push(raw.clone());
    }
    if expanded && frame.encoded_len()>lane_frame::LIMIT {return None}
    Some(())
}

impl Body {
    fn scaled_base(&self, tick: u64, dt: Option<i64>, previous_dt: Option<i64>) -> Option<[i64; 2]> {
        let (when, previous) = self.last.as_ref()?;
        let (dt, previous_dt) = (dt?, previous_dt?);
        if when.checked_add(1)? != tick || dt <= 0 || previous_dt <= 0 {
            return None;
        }
        let velocity = self.velocity?;
        let mut base = [0; 2];
        for axis in 0..2 {
            let scaled = (i128::from(velocity[axis]) * i128::from(dt) + i128::from(previous_dt / 2))
                .div_euclid(i128::from(previous_dt));
            base[axis] = i64::try_from(i128::from(coord(previous, axis)) + scaled).ok()?;
        }
        Some(base)
    }
}

fn encode_i8(raw: &[u8], base: [i64; 2]) -> Option<Vec<u8>> {
    if !matches!(raw.len(), 16 | 20) {
        return None;
    }
    let mut bytes = Vec::with_capacity(raw.len() - 14);
    for axis in 0..2 {
        let delta = i8::try_from(coord(raw, axis).checked_sub(base[axis])?).ok()?;
        bytes.extend(delta.to_le_bytes());
    }
    bytes.extend_from_slice(&raw[16..]);
    Some(bytes)
}

fn decode_i8(bytes: &[u8], base: [i64; 2]) -> Option<Vec<u8>> {
    if !matches!(bytes.len(), 2 | 6) {
        return None;
    }
    let mut raw = Vec::with_capacity(bytes.len() + 14);
    for axis in 0..2 {
        let delta = i64::from(i8::from_le_bytes([bytes[axis]]));
        raw.extend(base[axis].checked_add(delta)?.to_le_bytes());
    }
    raw.extend_from_slice(&bytes[2..]);
    Some(raw)
}

pub fn check_boundaries() {
    let mut original = Vec::new();
    original.extend((-128_i64).to_le_bytes());
    original.extend(127_i64.to_le_bytes());
    original.extend([99, 22, 0, 128]);
    let packed = encode_i8(&original, [0, 0]).unwrap();
    assert_eq!(packed.len(), 6);
    assert_eq!(decode_i8(&packed, [0, 0]).unwrap(), original);
    assert!(encode_i8(&original, [1, 0]).is_none());
    assert!(encode_i8(&original, [0, -1]).is_none());
    assert!(decode_i8(&[1, 0], [i64::MAX, 0]).is_none());
    assert!(decode_i8(&[0, 0, 0], [0, 0]).is_none());
}

// No state or payload leaves the codec. Only validated numeric results are logged.
impl ExactMotion {
    #[cfg(feature = "kcp")]
    pub(super) fn compare_i8(
        mut self,
        frame: TeamTickFrame,
        formal: &[u8],
    ) -> Option<(usize, usize)> {
        self.audit = false;
        self.correction_probe = None;
        self.correction_metrics = None;
        let mut control = self.clone();
        let mut alternate = self.clone();
        alternate.enable_compact();
        let before = alternate.compact_rows;
        if control.encode_frame(frame.clone())?.0 != formal {
            return None;
        }
        let body = alternate.encode_frame(frame.clone())?.0;
        self.enable_compact();
        if self.decode_frame(&body)?.0 != frame {
            return None;
        }
        Some((body.len(), alternate.compact_rows - before))
    }
}

// Offline/diagnostic format. No legacy or live encoder enables this mode.
#[cfg(feature = "kcp")]
#[derive(Clone, Copy)]
struct WalkBases {
    predicted: Option<[i64; 2]>,
    previous: Option<[i64; 2]>,
    facing: Option<i32>,
}

#[cfg(feature = "kcp")]
fn walk_axes(raw: &[u8]) -> [i64; 2] {
    [coord(raw, 0), coord(raw, 1)]
}

// Low two bits describe the exact facing bytes present in the original event.
#[cfg(feature = "kcp")]
fn facing_part(raw: &[u8], known: Option<i32>) -> Option<(u8, [u8; 2])> {
    match raw.len() {
        16 => Some((0, [0; 2])),
        20 => {
            let actual = i32::from_le_bytes(raw[16..20].try_into().ok()?);
            if known == Some(actual) {
                return Some((1, [0; 2]));
            }
            if let Some(gap) = known.and_then(|v| actual.checked_sub(v))
                .and_then(|v| i16::try_from(v).ok()) {
                return Some((2, gap.to_le_bytes()));
            }
            u16::try_from(actual).ok().map(|angle| (3, angle.to_le_bytes()))
        }
        _ => None,
    }
}

#[cfg(feature = "kcp")]
fn restore_facing(mode: u8, bytes: [u8; 2], known: Option<i32>, out: &mut Vec<u8>) -> Option<()> {
    let value = match mode {
        0 if bytes == [0; 2] => return Some(()),
        1 if bytes == [0; 2] => known?,
        2 => known?.checked_add(i32::from(i16::from_le_bytes(bytes)))?,
        3 => i32::from(u16::from_le_bytes(bytes)),
        _ => return None,
    };
    out.extend(value.to_le_bytes());
    Some(())
}

// 3 bytes: predicted/prior position plus facing, or single-axis position
// correction with inferred/no facing. 7 bytes: dual-axis correction plus facing.
#[cfg(feature = "kcp")]
fn encode_walk_residual(raw: &[u8], bases: WalkBases) -> Option<Vec<u8>> {
    let (face, facing) = facing_part(raw, bases.facing)?;
    let actual = walk_axes(raw);
    if bases.predicted == Some(actual) {
        return Some(vec![face, facing[0], facing[1]]);
    }
    if bases.previous == Some(actual) {
        return Some(vec![4 | face, facing[0], facing[1]]);
    }
    let [x, y] = bases.predicted?;
    let dx = i16::try_from(actual[0].checked_sub(x)?).ok()?;
    let dy = i16::try_from(actual[1].checked_sub(y)?).ok()?;
    if face <= 1 && (dx == 0 || dy == 0) {
        let (axis, gap) = if dy == 0 { (0, dx) } else { (1, dy) };
        let [lo, hi] = gap.to_le_bytes();
        return Some(vec![8 | (axis << 2) | face, lo, hi]);
    }
    let mut body = Vec::with_capacity(7);
    body.push(face);
    body.extend(dx.to_le_bytes());
    body.extend(dy.to_le_bytes());
    body.extend(facing);
    Some(body)
}

#[cfg(feature = "kcp")]
fn decode_walk_residual(raw: &[u8], bases: WalkBases) -> Option<Vec<u8>> {
    let (mode, position, facing) = match raw {
        [mode, a, b] if *mode <= 7 => {
            let base = if mode & 4 == 0 { bases.predicted? } else { bases.previous? };
            (mode & 3, base, [*a, *b])
        }
        [mode, a, b] if matches!(mode, 8 | 9 | 12 | 13) => {
            let mut base = bases.predicted?;
            let axis = usize::from((mode >> 2) & 1);
            base[axis] = base[axis].checked_add(i64::from(i16::from_le_bytes([*a, *b])))?;
            (mode & 1, base, [0; 2])
        }
        [mode, a, b, c, d, e, f] if *mode <= 3 => {
            let [x, y] = bases.predicted?;
            (*mode, [x.checked_add(i64::from(i16::from_le_bytes([*a, *b])))?,
                y.checked_add(i64::from(i16::from_le_bytes([*c, *d])))?], [*e, *f])
        }
        _ => return None,
    };
    let mut out = Vec::with_capacity(20);
    for axis in position {
        out.extend(axis.to_le_bytes());
    }
    restore_facing(mode, facing, bases.facing, &mut out)?;
    Some(out)
}

#[cfg(feature = "kcp")]
fn classify_walk_residual(bytes: &[u8]) -> bool {
    bytes.len() == 3 && bytes[0] <= 7
}

impl ExactMotion {
    #[cfg(feature = "kcp")]
    pub(super) fn compare_walk_shapes(
        mut self,
        frame: TeamTickFrame,
        formal: &[u8],
    ) -> Option<[(usize, usize, usize); 3]> {
        self.audit = false;
        self.correction_probe = None;
        self.correction_metrics = None;
        if self.compact || self.walk_residual != 0 {
            return None;
        }
        let mut control = self.clone();
        if control.encode_frame(frame.clone())?.0 != formal {
            return None;
        }
        let mut samples = [(0, 0, 0); 3];
        for (index, sample) in samples.iter_mut().enumerate() {
            let mut alternate = self.clone();
            alternate.walk_residual = index as u8 + 1;
            let body = alternate.encode_frame(frame.clone())?.0;
            let mut decoder = self.clone();
            decoder.walk_residual = alternate.walk_residual;
            if decoder.decode_frame(&body)?.0 != frame {
                return None;
            }
            *sample = (body.len(), alternate.walk_face_rows - self.walk_face_rows,
                alternate.walk_position_rows - self.walk_position_rows);
        }
        Some(samples)
    }
}

// Short rows are enabled only on a negotiated Short48 model.
// Length 2: unchanged axes and a one-byte facing delta (or presence mode).
// Length 3, tag >= 16: two i8 axes and an inferred or absent facing.
// Length 6: two i16 axes and a one-byte facing delta (or presence mode).
// The earlier 3/7-byte formats remain available.
#[cfg(feature = "kcp")]
fn short_facing(raw: &[u8], prior: Option<i32>) -> Option<(u8, u8)> {
    match raw.len() {
        16 => Some((0, 0)),
        20 => {
            let prior = prior?;
            let actual = i32::from_le_bytes(raw[16..].try_into().ok()?);
            let delta = i8::try_from(actual.checked_sub(prior)?).ok()?;
            Some(if delta == 0 { (1, 0) } else { (2, delta as u8) })
        }
        _ => None,
    }
}

#[cfg(feature = "kcp")]
fn encode_short_walk(raw: &[u8], bases: WalkBases, flags: u8) -> Option<Vec<u8>> {
    let (face, angle) = short_facing(raw, bases.facing)?;
    let actual = walk_axes(raw);
    let shortest = [bases.predicted, bases.previous].into_iter().enumerate()
        .filter_map(|(base_index, base)| {
            let [x, y] = base?;
            let dx = actual[0].checked_sub(x)?;
            let dy = actual[1].checked_sub(y)?;
            let mode = (base_index as u8) << 2 | face;
            if dx == 0 && dy == 0 && flags & 1 != 0 {
                return Some(vec![mode, angle]);
            }
            if flags & 2 == 0 || (dx == 0 && dy == 0) {
                return None;
            }
            if face <= 1 {
                if let (Ok(dx), Ok(dy)) = (i8::try_from(dx), i8::try_from(dy)) {
                    return Some(vec![16 | mode, dx as u8, dy as u8]);
                }
            }
            let dx = i16::try_from(dx).ok()?.to_le_bytes();
            let dy = i16::try_from(dy).ok()?.to_le_bytes();
            Some(vec![mode, dx[0], dx[1], dy[0], dy[1], angle])
        }).min_by_key(Vec::len);
    shortest
}

#[cfg(feature = "kcp")]
fn decode_short_walk(raw: &[u8], bases: WalkBases) -> Option<Vec<u8>> {
    let (mode, dx, dy, angle) = match raw {
        [mode, angle] if *mode <= 6 => (*mode, 0, 0, *angle),
        [mode, x, y] if matches!(mode, 16 | 17 | 20 | 21) =>
            (*mode & 7, i64::from(*x as i8), i64::from(*y as i8), 0),
        [mode, lo_x, hi_x, lo_y, hi_y, angle] if *mode <= 6 =>
            (*mode, i64::from(i16::from_le_bytes([*lo_x, *hi_x])),
                i64::from(i16::from_le_bytes([*lo_y, *hi_y])), *angle),
        _ => return None,
    };
    let [x, y] = if mode & 4 == 0 { bases.predicted? } else { bases.previous? };
    let mut restored = Vec::with_capacity(20);
    restored.extend(x.checked_add(dx)?.to_le_bytes());
    restored.extend(y.checked_add(dy)?.to_le_bytes());
    match mode & 3 {
        0 if angle == 0 => {}
        1 if angle == 0 => restored.extend(bases.facing?.to_le_bytes()),
        2 if angle != 0 => restored.extend(
            bases.facing?.checked_add(i32::from(angle as i8))?.to_le_bytes()),
        _ => return None,
    }
    Some(restored)
}

impl ExactMotion {
    #[cfg(feature = "kcp")]
    pub(super) fn enable_short_walk(&mut self) {
        self.walk_residual = 3;
        self.short_walk = 3;
    }
}

// Length and row positions stay unchanged. Decode restores each payload before
// the authorized exact movement model sees any of the column bytes.
fn walk_columns(frame: &mut TeamTickFrame, decode: bool) {
    let Some(step)=frame.step.as_mut() else { return };
    let events=&mut step.public_events;
    for width in [2,3,4,5,6,7,8,16,20] {
        let indices: Vec<_> = events.iter().enumerate()
            .filter_map(|(i,row)| (row.event_kind==WALK && row.sanitized_payload.len()==width).then_some(i))
            .collect();
        let n=indices.len();
        if n<2 { continue; }
        let mut scratch=vec![0;n*width];
        for (r,&i) in indices.iter().enumerate() {
            for (c,&byte) in events[i].sanitized_payload.iter().enumerate() {
                let at=if decode { (r*width+c)%n*width+(r*width+c)/n } else { c*n+r };
                scratch[at]=byte;
            }
        }
        for (r,&i) in indices.iter().enumerate() {
            events[i].sanitized_payload.copy_from_slice(&scratch[r*width..(r+1)*width]);
        }
    }
}

impl ExactMotion {
    #[cfg(feature = "kcp")]
    pub(super) fn enable_walk_columns(&mut self) { self.walk_columns = true; }
}
