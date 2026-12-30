//! Stateless transform for a separately negotiated, disclosed TeamTickFrame.
//! Do not pass transformed messages to prost. Undo before normal validation.
fn var(x: &mut &[u8]) -> Option<u64> {
    let mut n = 0;
    for shift in (0..64).step_by(7) {
        let (&b, tail) = x.split_first()?;
        *x = tail;
        if shift == 63 && b > 1 {
            return None;
        }
        n |= u64::from(b & 127) << shift;
        if b < 128 {
            return Some(n);
        }
    }
    None
}
fn fields(mut x: &[u8], field: u64, mut f: impl FnMut(&[u8]) -> Option<()>) -> Option<()> {
    while !x.is_empty() {
        let k = var(&mut x)?;
        if k < 8 || k > u32::MAX as u64 {
            return None;
        }
        match k & 7 {
            0 => {
                var(&mut x)?;
            }
            1 => x = x.get(8..)?,
            5 => x = x.get(4..)?,
            2 => {
                let len = usize::try_from(var(&mut x)?).ok()?;
                let (s, rest) = x.split_at_checked(len)?;
                if k >> 3 == field {
                    f(s)?
                }
                x = rest
            }
            _ => return None,
        }
    }
    Some(())
}
pub fn transform(x: &[u8], undo: bool, limit: usize) -> Option<Vec<u8>> {
    if x.len() > limit {
        return None;
    }
    let mut grouped = std::collections::BTreeMap::new();
    fields(x, 11, |step| {
        fields(step, 2, |s| {
            if (3..128).contains(&s.len()) && s[0] == 8 && s[1] < 128 {
                grouped
                    .entry((s.len(), s[1]))
                    .or_insert_with(Vec::new)
                    .push(s.as_ptr() as usize - x.as_ptr() as usize + 2);
            }
            Some(())
        })
    })?;
    let mut out = x.to_vec();
    for (&(len, _), rows) in &grouped {
        if rows.len() < 8 {
            continue;
        }
        let width = len - 2;
        let (mut row, mut offset) = (0, 0);
        for col in 0..width {
            let mut last = 0u8;
            for &start in rows {
                let dest = rows[row] + offset;
                offset += 1;
                if offset == width {
                    row += 1;
                    offset = 0;
                }
                if undo {
                    last = last.wrapping_add(x[dest]);
                    out[start + col] = last
                } else {
                    let v = x[start + col];
                    out[dest] = v.wrapping_sub(last);
                    last = v
                }
            }
        }
    }
    Some(out)
}

// Both endpoints seed the same local public catalog before the first update.
// No occupancy query, live identifier, private payload or proximity trigger.
pub(super) fn preload() -> &'static [u8] {
    static DICT: std::sync::OnceLock<Vec<u8>> = std::sync::OnceLock::new();
    DICT.get_or_init(|| {
        let mut rows = Vec::new();
        for &id in omoba_template_ids::HERO_PLAYABLE_IDS {
            if let Some(name) =
                omoba_template_ids::hero_source_ref(id).and_then(|s| s.rsplit(':').next())
            {
                if let Some(bytes) =
                    crate::runtime::visibility::encode_disclosed_presentation_identity(name)
                {
                    rows.extend(
                        crate::runtime::visibility::DISCLOSED_PRESENTATION_IDENTITY_SCHEMA_ID
                            .to_be_bytes(),
                    );
                    rows.extend((bytes.len() as u32).to_be_bytes());
                    rows.extend(bytes);
                }
            }
        }
        rows.truncate(65535);
        rows
    })
}
pub(super) const LIMIT: usize = 4 * 1024 * 1024;
// EX04: per-seat ordered history, discarded together with the model on a new grant.
fn remember(history: &mut Vec<u8>, row: &[u8]) {
    const MAX: usize = 65535;
    let tail = &row[row.len().saturating_sub(MAX)..];
    if history.len() + tail.len() > MAX {
        history.drain(..history.len().min(MAX / 2 + tail.len()));
    }
    history.extend_from_slice(tail);
}
fn dictionary(history: &[u8]) -> &[u8] {
    if history.is_empty() { preload() } else { history }
}
pub(super) fn encode(bytes: Vec<u8>, history: &mut Vec<u8>) -> Option<Vec<u8>> {
    if bytes.is_empty() || bytes.len() > LIMIT {
        return None;
    }
    let reordered = transform(&bytes, false, LIMIT)?;
    let packed = lz4_flex::block::compress_with_dict(&reordered, dictionary(history));
    remember(history, &reordered);
    if packed.len() + 5 >= bytes.len() + 1 {
        let mut out = vec![0];
        out.extend(bytes);
        return Some(out);
    }
    let mut out = Vec::with_capacity(packed.len() + 5);
    out.push(1);
    out.extend((bytes.len() as u32).to_le_bytes());
    out.extend(packed);
    Some(out)
}
pub(super) fn decode(input: &[u8], history: &mut Vec<u8>) -> Option<Vec<u8>> {
    let (&mode, rest) = input.split_first()?;
    if mode == 0 {
        if rest.is_empty() || rest.len() > LIMIT { return None; }
        remember(history, &transform(rest, false, LIMIT)?);
        return Some(rest.to_vec());
    }
    if mode != 1 {
        return None;
    }
    let n = u32::from_le_bytes(rest.get(..4)?.try_into().ok()?) as usize;
    if n > LIMIT || n <= rest.len() {
        return None;
    }
    let mut buf = vec![0; n];
    if lz4_flex::block::decompress_into_with_dict(&rest[4..], &mut buf, dictionary(history)).ok()? != n {
        return None;
    }
    let row = transform(&buf, true, LIMIT)?;
    remember(history, &buf);
    Some(row)
}
// EX05: one prior public row per kind/occurrence, belonging to one scoped stream.
// A missing subject or a reordered row can hurt compression but never changes order.
// The predictor consumes packed rows (before movement reconstruction on receive).
#[derive(Clone, Default)]
pub(super) struct History {
    fog: Vec<u8>,
    rows: std::collections::BTreeMap<u32, Vec<(Option<u64>, Vec<u8>)>>,
}
impl History {
    pub(super) fn apply(&mut self, frame: &mut crate::game_proto::TeamTickFrame, decode: bool) -> Option<()> {
        let mut next = Self::default();
        next.fog = std::mem::take(&mut self.fog);
        let mut index = 0u32;
        let mut restored = 0usize;
        for event in frame.step.iter_mut().flat_map(|s| &mut s.public_events) {
            let slot = next.rows.entry(event.event_kind).or_default();
            let subject = event.subject.as_ref().map(|id| id.value);
            let ordinal = slot.len();
            let mut prior = self.rows.get(&event.event_kind).and_then(|v| v.get(slot.len()))
                .filter(|(id,_)| *id == subject).map(|(_,bytes)| bytes.as_slice());
            let payload = &mut event.sanitized_payload;
            let original = event.stable_sub_index;
            if decode {
                event.stable_sub_index = original.wrapping_add(index);
                index = event.stable_sub_index.wrapping_add(1);
            } else {
                event.stable_sub_index = original.wrapping_sub(index);
                index = original.wrapping_add(1);
                slot.push((subject, payload.clone()));
            }
            // The public fog plane arrives every few ticks. Its key is the current
            // stream, never a hidden actor. Preserve its original tick and metadata.
            if event.event_kind==crate::runtime::fog_grid::FOG_GRID_EVENT_KIND && subject.is_none() {
                if decode {
                    match payload.first()? {
                        0 => { payload.remove(0); next.fog.clone_from(payload); }
                        1 => {
                            if next.fog.is_empty() || (payload.len()-1)%3 != 0 {return None;}
                            let mut min=0;
                            for row in payload[1..].chunks_exact(3) {
                                let at=u16::from_le_bytes([row[0],row[1]]) as usize;
                                if at<min {return None;}
                                *next.fog.get_mut(at)?=row[2];
                                min=at+1;
                            }
                            payload.clone_from(&next.fog);
                        }
                        _=>return None,
                    }
                    restored=restored.checked_add(payload.len())?;
                    if restored>LIMIT {return None;}
                    slot.push((subject,payload.clone()));
                } else {
                    let mut diff=vec![1];
                    if payload.len()==next.fog.len() && payload.len()<=65536 {
                        for (at,(&a,&b)) in next.fog.iter().zip(payload.iter()).enumerate() {
                            if a!=b {diff.extend((at as u16).to_le_bytes()); diff.push(b);}
                            if diff.len()>=payload.len() {break;}
                        }
                    }
                    let sparse=diff.len()<payload.len() && payload.len()==next.fog.len() && payload.len()<=65536;
                    next.fog.clone_from(payload);
                    if sparse {*payload=diff;} else {payload.insert(0,0);}
                }
                continue;
            }
            // Metric insertion shifts subsequent ordinals. A marker below always
            // references a row from the same seat, kind, subject and previous tick.
            // Standard 20-byte patches have first byte 0..20 (or are empty).
            let mut marker = None;
            if event.event_kind == crate::runtime::FactKind::Hud as u32
                && prior.is_some_and(|p| p.len() == 20) {
                let rows = self.rows.get(&event.event_kind)?;
                if decode {
                    if let Some(&m) = payload.first().filter(|&&m| m >= 32) {
                        let delta = m as isize - 144;
                        let (id, raw) = rows.get(ordinal.checked_add_signed(delta)?)?;
                        if *id != subject || raw.len()!=20 { return None; }
                        prior = Some(raw);
                        payload.remove(0);
                    }
                } else if payload.len()==20 && prior?[..12]!=payload[..12] {
                    for distance in 1..=32isize {
                        let mut found = false;
                        for d in [-distance,distance] {
                            if let Some((id,raw))=ordinal.checked_add_signed(d).and_then(|i|rows.get(i)) {
                                if *id==subject && raw.len()==20 && raw[..12]==payload[..12] {
                                    prior=Some(raw);
                                    marker=Some((144+d) as u8);
                                    found=true;
                                    break;
                                }
                            }
                        }
                        if found { break; }
                    }
                }
            }
            if let Some(old) = prior {
                if decode {
                    if payload.is_empty() {
                        payload.extend_from_slice(old);
                    } else if payload[0] == 0 {
                        payload.remove(0);
                    } else {
                        let offset = usize::from(payload[0] - 1);
                        let end = offset.checked_add(payload.len() - 1)?;
                        if end > old.len() { return None; }
                        let mut full = old.to_vec();
                        for (a,b) in full[offset..end].iter_mut().zip(&payload[1..]) {
                            *a = a.wrapping_add(*b);
                        }
                        *payload = full;
                    }
                } else if payload.as_slice() == old {
                    payload.clear();
                } else if payload.len() != old.len() {
                    payload.insert(0,0);
                } else {
                    let start = old.iter().zip(payload.iter()).take_while(|(a,b)| a == b).count().min(254);
                    let end = old.iter().zip(payload.iter()).rposition(|(a,b)| a != b)? + 1;
                    for i in start..end { payload[i] = payload[i].wrapping_sub(old[i]); }
                    payload.copy_within(start..end,0);
                    payload.truncate(end-start);
                    payload.insert(0,(start+1) as u8);
                }
            }
            if let Some(m)=marker {payload.insert(0,m);}
            if decode {
                restored = restored.checked_add(payload.len())?;
                if restored > LIMIT { return None; }
                slot.push((subject,payload.clone()));
            }
        }
        *self = next;
        Some(())
    }
}

// EX06 is private to this ordered stream. Transpose only already projected
// residuals. Restore before history lookup; never construct a simulation event
// from the column container itself.
use crate::game_proto::{TeamPublicEvent, TeamTickFrame, CombatPreferencesProjection};
#[derive(Clone, Default)]
pub(super) struct Columns(Option<CombatPreferencesProjection>, Words, Vec<Option<u64>>);

// EX08. Cache only words already present on this disclosed, ordered stream.
// References are to exact bit patterns, never to inferred damage or a hidden ID.
#[derive(Clone, Default)]
struct Words(std::collections::VecDeque<u64>);
impl Words {
    fn word(&mut self, out:&mut Vec<u8>, x:u64) {
        use prost::encoding::encode_varint as put;
        if let Some(i)=self.0.iter().position(|&v|v==x) {
            put(i as u64,out);
        } else {
            put(64,out);
            put(x,out);
            if self.0.len()==64 {self.0.pop_front();}
            self.0.push_back(x);
        }
    }
    fn read(&mut self, input:&mut &[u8])->Option<u64>{
        let k=var(input)?;
        if k!=64 {return self.0.get(usize::try_from(k).ok()?).copied();}
        let x=var(input)?;
        if self.0.len()==64 {self.0.pop_front();}
        self.0.push_back(x);
        Some(x)
    }
    fn pack(&mut self, p:&mut Vec<u8>)->Option<()>{
        let mut out=Vec::new();
        if p.len()==52 && &p[8..12]==b"PROP" {
            out.push(1);
            self.word(&mut out,u64::from_le_bytes(p[..8].try_into().ok()?));
            for x in p[12..].chunks_exact(8){
                self.word(&mut out,u64::from_be_bytes(x.try_into().ok()?));
            }
        } else if p.len()==16 {
            out.push(2);
            for x in p.chunks_exact(8){self.word(&mut out,u64::from_le_bytes(x.try_into().ok()?));}
        } else if !p.is_empty(){p.insert(0,0);return Some(());}
        *p=out;
        Some(())
    }
    fn unpack(&mut self, p:&mut Vec<u8>)->Option<()>{
        let Some((&mode,mut tail))=p.split_first() else{return Some(())};
        let mut out=Vec::new();
        match mode {
            0=>{p.remove(0);return Some(());}
            1=>{
                out.extend(self.read(&mut tail)?.to_le_bytes());
                out.extend(b"PROP");
                for _ in 0..5 {out.extend(self.read(&mut tail)?.to_be_bytes());}
            }
            2=>for _ in 0..2 {out.extend(self.read(&mut tail)?.to_le_bytes());},
            _=>return None,
        }
        if !tail.is_empty(){return None;}
        *p=out;
        Some(())
    }
}
impl Columns {
    pub(super) fn pack(&mut self, f: &mut TeamTickFrame) -> Option<()> {
        let Some(step) = &mut f.step else { self.0 = None; self.2.clear(); return Some(()) };
        let mut buf = Vec::new();
        let clock = f.combat_preferences.as_ref().and_then(|p| p.rows.iter()
            .find_map(|r| r.input_scheme.as_ref().map(|s| s.playing_elapsed_raw)));
        let mut predicted = self.0.take();
        if let (Some(p),Some(t)) = (&mut predicted,clock) {
            for s in p.rows.iter_mut().filter_map(|r|r.input_scheme.as_mut()) { s.playing_elapsed_raw=t; }
        }
        let small = clock.is_some() && predicted == f.combat_preferences;
        buf.push(u8::from(small));
        if small {
            buf.extend(clock?.to_le_bytes());
            self.0 = f.combat_preferences.take();
        } else { self.0 = f.combat_preferences.clone(); }
        let rows = &mut step.public_events;
        use prost::encoding::encode_varint as put;
        let public=rows.len();
        put(public as u64,&mut buf);
        let mut index=rows.iter().fold(0u32,|n,e| n.wrapping_add(e.stable_sub_index).wrapping_add(1));
        for e in step.external_effects.drain(..){
            rows.push(TeamPublicEvent{event_kind:e.effect_kind,subject:e.visible_target,
                sanitized_payload:e.sanitized_payload,stable_sub_index:e.stable_sub_index.wrapping_sub(index)});
            index=e.stable_sub_index.wrapping_add(1);
        }
        for (i,e) in rows.iter_mut().enumerate(){
            if i>=public || e.event_kind==17 {self.1.pack(&mut e.sanitized_payload)?;}
        }
        put(rows.len() as u64, &mut buf);
        for e in rows.iter() { put(e.event_kind as u64,&mut buf); }
        for e in rows.iter() { put(e.stable_sub_index as u64,&mut buf); }
        // An exact prefix of subjects already disclosed to this ordered stream.
        let subjects = rows.iter().map(|event| event.subject.as_ref().map(|id| id.value));
        let prefix = subjects.clone().zip(&self.2)
            .take_while(|(current, previous)| current == *previous).count();
        let prefix = if prefix >= 3 { prefix } else { 0 };
        if prefix != 0 {
            buf[0] |= 2;
            put(prefix as u64, &mut buf);
        }
        let mut last = self.2[..prefix].iter().rev().flatten().next().copied().unwrap_or(0);
        self.2.clear();
        self.2.extend(subjects);
        for e in rows.iter().skip(prefix) {
            if let Some(id)=e.subject.as_ref() {
                let delta=id.value.wrapping_sub(last) as i64;
                let zig=((delta as u64)<<1)^((delta>>63) as u64);
                if zig>=u64::MAX-1 { put(1,&mut buf); put(id.value,&mut buf); }
                else { put(zig+2,&mut buf); }
                last=id.value;
            } else { put(0,&mut buf); }
        }
        for e in rows.iter() { put(e.sanitized_payload.len() as u64,&mut buf); }
        for e in rows.drain(..) { buf.extend(e.sanitized_payload); }
        rows.push(TeamPublicEvent{sanitized_payload:buf,..Default::default()});
        Some(())
    }
    pub(super) fn unpack(&mut self, f:&mut TeamTickFrame) -> Option<()> {
        let Some(step) = &mut f.step else { self.0 = None; self.2.clear(); return Some(()) };
        let rows=&mut step.public_events;
        if rows.len()!=1 {return None;}
        let marker=rows.pop()?;
        if marker.event_kind!=0 || marker.subject.is_some() || marker.stable_sub_index!=0 {return None;}
        let (&flag,mut bytes)=marker.sanitized_payload.split_first()?;
        if flag & !3 != 0 {return None;}
        if flag & 1 != 0 {
            if f.combat_preferences.is_some() {return None;}
            let t=i64::from_le_bytes(bytes.get(..8)?.try_into().ok()?);
            bytes=&bytes[8..];
            let mut previous=self.0.take()?;
            for s in previous.rows.iter_mut().filter_map(|r|r.input_scheme.as_mut()) {s.playing_elapsed_raw=t;}
            f.combat_preferences=Some(previous);
        }
        self.0=f.combat_preferences.clone();
        let public=usize::try_from(var(&mut bytes)?).ok()?;
        let count=usize::try_from(var(&mut bytes)?).ok()?;
        if public>count || count>bytes.len()/3 || count>LIMIT/4 {return None;}
        rows.reserve(count);
        for _ in 0..count { rows.push(TeamPublicEvent{event_kind:var(&mut bytes)?.try_into().ok()?,..Default::default()}); }
        for e in rows.iter_mut(){e.stable_sub_index=var(&mut bytes)?.try_into().ok()?;}
        let prefix = if flag & 2 != 0 {
            let length = usize::try_from(var(&mut bytes)?).ok()?;
            if length < 3 || length > count || length > self.2.len() { return None; }
            length
        } else { 0 };
        if count - prefix > bytes.len() { return None; }
        for (event, subject) in rows.iter_mut().zip(&self.2[..prefix]) {
            event.subject = subject.map(|value| crate::game_proto::ReplicaEntityId { value });
        }
        let mut last = self.2[..prefix].iter().rev().flatten().next().copied().unwrap_or(0);
        for e in rows.iter_mut().skip(prefix){
            let code=var(&mut bytes)?;
            if code==0 {continue;}
            last=if code==1 {var(&mut bytes)?} else {
                let z=code-2;
                last.wrapping_add((z>>1)^0u64.wrapping_sub(z&1))
            };
            e.subject=Some(crate::game_proto::ReplicaEntityId{value:last});
        }
        let mut lengths=bytes;
        for _ in 0..count {var(&mut bytes)?;}
        for e in rows.iter_mut() {
            let (raw,tail)=bytes.split_at_checked(var(&mut lengths)?.try_into().ok()?)?;
            e.sanitized_payload=raw.to_vec(); bytes=tail;
        }
        if !bytes.is_empty() || !step.external_effects.is_empty() || public>count {return None;}
        let mut index=0u32;
        let mut total=0usize;
        for (i,e) in rows.iter_mut().enumerate(){
            if i>=public || e.event_kind==17 {self.1.unpack(&mut e.sanitized_payload)?;}
            total=total.checked_add(e.sanitized_payload.len())?;
            if total>LIMIT {return None;}
            if i<public {index=index.wrapping_add(e.stable_sub_index).wrapping_add(1);}
        }
        self.2.clear();
        self.2.extend(rows.iter().map(|event| event.subject.as_ref().map(|id| id.value)));
        for e in rows.drain(public..){
            let stable_sub_index=index.wrapping_add(e.stable_sub_index);
            index=stable_sub_index.wrapping_add(1);
            step.external_effects.push(crate::game_proto::SanitizedExternalEffect{
                effect_kind:e.event_kind,visible_target:e.subject,sanitized_payload:e.sanitized_payload,stable_sub_index
            });
        }
        Some(())
    }
}

// EX16: a bounded per-stream predictor over disclosed bytes. Each context
// remembers the last continuation; a matching run costs progressively less.
// No shared models across seats, and no dependence on packet boundaries.
#[derive(Clone, Default)]
pub(super) struct Residual {
    history:Vec<u8>,
    next:Vec<u8>,
    stats:Vec<[u8;2]>,
}
impl Residual {
    fn code(&mut self, src:&[u8], size:usize, decode:bool) -> Option<Vec<u8>> {
        if size==0 || size>LIMIT {return None;}
        self.next.resize(1<<16,0);
        self.stats.resize(65536+16*256,[0,0]);
        let mut out=Vec::with_capacity(size);
        let mut lo=0u32;
        let mut hi=u32::MAX;
        let mut value=if decode {u32::from_be_bytes(src.get(..4)?.try_into().ok()?)} else {0};
        let mut ptr=4usize;
        let mut tail=0u32;
        let mut streak=0usize;
        for pos in 0..size {
            let index=(tail.wrapping_mul(2654435761)>>16) as usize;
            let guess=self.next[index];
            let mut symbol=1usize;
            let mut byte=0u8;
            for shift in (0..8).rev() {
                let matching=streak>=2 && symbol==(256usize+guess as usize)>>(shift+1);
                let model=if matching {
                    65536+streak.min(15)*256+symbol
                } else {(tail as usize&255)*256+symbol};
                let counts=&mut self.stats[model];
                let span=u64::from(hi-lo)+1;
                let total=u64::from(counts[0])+u64::from(counts[1])+1;
                let width=(span*(2*u64::from(counts[0])+1)/(2*total)).clamp(1,span-1);
                let mid=lo+(width-1) as u32;
                let bit=if decode {u8::from(value>mid)} else {
                    ((src[pos]>>shift)&1) ^ if matching {(guess>>shift)&1}else{0}
                };
                if bit==0 {hi=mid;} else {lo=mid+1;}
                counts[bit as usize]+=1;
                if counts[bit as usize]>=128 {counts[0]>>=1;counts[1]>>=1;}
                while (lo^hi)<(1<<24) {
                    if decode {value=(value<<8)|u32::from(*src.get(ptr)?);ptr+=1;}
                    else {out.push((lo>>24) as u8);}
                    lo<<=8;hi=(hi<<8)|255;
                }
                let real=bit ^ if matching {(guess>>shift)&1}else{0};
                byte=(byte<<1)|real;
                symbol=(symbol<<1)|usize::from(real);
            }
            if decode {out.push(byte);}
            self.next[index]=byte;
            streak=if byte==guess {streak+1}else{0};
            tail=(tail<<8)|u32::from(byte);
        }
        if decode {
            if ptr!=src.len() || value!=lo {return None;}
        } else {out.extend(lo.to_be_bytes());}
        Some(out)
    }
    pub(super) fn pack(&mut self,src:Vec<u8>)->Option<Vec<u8>> {
        if src.len()>65536 {return encode(src,&mut self.history);}
        let alt=self.code(&src,src.len(),false)?;
        let len=src.len();
        let normal=encode(src,&mut self.history)?;
        if alt.len()+5>=normal.len(){return Some(normal);}
        let mut out=vec![2];
        out.extend((len as u32).to_le_bytes());out.extend(alt);
        Some(out)
    }
    pub(super) fn unpack(&mut self,src:&[u8])->Option<Vec<u8>> {
        if src.first()!=Some(&2) {
            let plain=decode(src,&mut self.history)?;
            if plain.len()<=65536 {self.code(&plain,plain.len(),false)?;}
            return Some(plain);
        }
        let n=u32::from_le_bytes(src.get(1..5)?.try_into().ok()?) as usize;
        if n>65536 || src.len()>=n+1 {return None;}
        let plain=self.code(&src[5..],n,true)?;
        remember(&mut self.history,&transform(&plain,false,LIMIT)?);
        Some(plain)
    }
}
