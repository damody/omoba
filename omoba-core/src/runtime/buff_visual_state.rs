//! Catalog/time presentation; versioned optional canonical total, never arbitrary payload or source.
use crate::runtime::ability_runtime::payload::Icon;
use omoba_template_ids::{buff_by_name, try_buff_id_str, BuffId};
pub const SCHEMA_ID: u32 = 0x464f4711;
pub const MAX_VISUAL_BUFFS: usize = 64;
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct BuffVisualState(pub Vec<(u16, i64)>);
/// The snapshot of a unit without one, encoded.
pub const NO_ICONS: &[u8] = b"BVS1\0\0";

impl BuffVisualState {
    pub fn from_store(store: &crate::runtime::BuffStore, entity: specs::Entity) -> Self {
        let mut values = std::collections::BTreeMap::<u16, i64>::new();
        for (id, remaining) in store.iter_for(entity).filter_map(|(name, entry)| {
            let timed=crate::runtime::BuffStore::timed_modifier_visual(name,entry).ok()?;
            if is_channel_status(name) && !channel_status_valid(name,entry) {return None;}
            use crate::runtime::ability_runtime::damage_zone::{DamageZoneSpec,KEY};
            let zone=entry.payload.get(KEY).is_some();
            if (zone || name=="ground_damage_zone") && (DamageZoneSpec::from_payload(&entry.payload).is_none()
                || entry.remaining<=omoba_sim::Fixed64::ZERO || entry.remaining>omoba_sim::Fixed64::from_i32(30)) {return None;}
            let id = (if let Some(id)=timed {buff_by_name(id)}else if zone {buff_by_name("ground_damage_zone")}else{None})
                .or_else(|| named_icon(name))?
                .raw();
            let raw = entry.remaining.raw();
            (raw != 0).then_some((id, if raw < 0 { -1 } else { raw }))
        }) {
            // A public icon means at least one source remains; no source count,
            // caster identity or internal key crosses the presentation boundary.
            values
                .entry(id)
                .and_modify(|old| {
                    *old = if *old == -1 || remaining == -1 {
                        -1
                    } else {
                        (*old).max(remaining)
                    };
                })
                .or_insert(remaining);
        }
        Self(values.into_iter().take(MAX_VISUAL_BUFFS).collect())
    }
    pub fn encode(&self) -> Option<Vec<u8>> {
        if self.0.len() > MAX_VISUAL_BUFFS {
            return None;
        }
        let mut bytes = b"BVS1".to_vec();
        bytes.extend((self.0.len() as u16).to_le_bytes());
        let mut previous = 0;
        for &(id, raw) in &self.0 {
            if id <= previous || try_buff_id_str(BuffId(id)).is_none() || (raw != -1 && raw <= 0) {
                return None;
            }
            previous = id;
            bytes.extend(id.to_le_bytes());
            bytes.extend(raw.to_le_bytes());
        }
        Some(bytes)
    }
    pub fn decode(bytes: &[u8]) -> Option<Self> {
        if bytes.len() < 6 || &bytes[..4] != b"BVS1" {
            return None;
        }
        let count = u16::from_le_bytes(bytes[4..6].try_into().ok()?) as usize;
        if count > MAX_VISUAL_BUFFS || bytes.len() != 6 + 10 * count {
            return None;
        }
        let state = Self(
            bytes[6..]
                .chunks_exact(10)
                .map(|row| {
                    (
                        u16::from_le_bytes(row[..2].try_into().unwrap()),
                        i64::from_le_bytes(row[2..].try_into().unwrap()),
                    )
                })
                .collect(),
        );
        state.encode()?;
        Some(state)
    }
    pub fn render_buffs(&self) -> Vec<crate::runtime::BuffSnapshot> {
        self.0
            .iter()
            .filter_map(|&(id, raw)| {
                Some(crate::runtime::BuffSnapshot {
                    buff_id: try_buff_id_str(BuffId(id))?.into(),
                    remaining_secs: if raw == -1 {
                        -1.0
                    } else {
                        omoba_sim::Fixed64::from_raw(raw).to_f32_for_render()
                    },
                    payload_json: String::new(),
                })
            })
            .collect()
    }
}
/// Public channel bars: remaining time plus an exact `total_raw`.
const CHANNEL_STATUSES:[&str;2]=[crate::runtime::native::recovery_channel::STATUS,crate::runtime::native::ability_channel::STATUS];
fn is_channel_status(name:&str)->bool {CHANNEL_STATUSES.contains(&name)}
/// The forced motion status carries its arc's peak height in the same detail column (E331): the
/// presentation draws the arc (`{"__forced_motion_v1":{"height_raw"}}`), nothing else of the payload.
const ARC_STATUS:&str=crate::runtime::native::forced_motion::BUFF;
fn arc_height_raw(entry:&crate::runtime::native::ability_runtime::BuffEntry)->Option<i64> {
    let raw=entry.payload.get(crate::runtime::native::forced_motion::KEY)?.get("height_raw")?.as_i64()?;
    arc_height_valid(raw).then_some(raw)
}
fn arc_height_valid(raw:i64)->bool {raw>0&&raw<=i64::from(crate::runtime::native::forced_motion::MAX_HEIGHT)*1024}
fn is_arc_id(id:u16)->bool {static ID:std::sync::OnceLock<Option<BuffId>>=std::sync::OnceLock::new();ID.get_or_init(||buff_by_name(ARC_STATUS)).is_some_and(|known|known.raw()==id)}
/// The shared stun carries a mark in the same detail column while the unit holds it only by its own
/// doing (a cast's follow-through): the name plate then does not call it stunned. Who applied a
/// stun never crosses. Presentation only: the stun itself is unchanged.
const STUN:&str="stun";
const OWN_STUN:i64=1;
fn is_stun_id(id:u16)->bool {static ID:std::sync::OnceLock<Option<BuffId>>=std::sync::OnceLock::new();ID.get_or_init(||buff_by_name(STUN)).is_some_and(|known|known.raw()==id)}
/// Every status holding the stun was put on the unit by itself. Statuses leave a `__ctl:<status>`
/// row (dispel::CONTROL_SOURCE_PREFIX) next to their own row, which names the applier. A stun that
/// outlasts all of them, or has no such row, came from elsewhere.
fn stun_is_own(store:&crate::runtime::BuffStore,entity:specs::Entity)->bool {
    use crate::runtime::native::dispel::{control_states,CONTROL_SOURCE_PREFIX};
    let Some(stun)=store.iter_for(entity).find(|(name,_)|*name==STUN).map(|(_,entry)|entry.remaining.raw()) else {return false;};
    let own=|status:&str| {
        let mut sources=store.iter_for(entity).filter(|(name,_)|name.strip_prefix(status).is_some_and(|rest|rest.is_empty()||rest.starts_with(':')))
            .map(|(_,entry)|(entry.payload.get("source_entity_id").and_then(|v|v.as_u64()),entry.payload.get("source_entity_gen").and_then(|v|v.as_i64()))).peekable();
        // A status held under the shared key itself has no row naming its applier; its id says it.
        if sources.peek().is_none() {return status.ends_with("_self_stun");}
        sources.all(|source|source==(Some(u64::from(entity.id())),Some(i64::from(entity.gen().id()))))
    };
    let mut longest=None;
    for (name,entry) in store.iter_for(entity) {
        let Some(status)=name.strip_prefix(CONTROL_SOURCE_PREFIX) else {continue;};
        if !control_states(&entry.payload).iter().any(|state|state==STUN) {continue;}
        if !own(status) {return false;}
        longest=longest.max(Some(entry.remaining.raw()));
    }
    // Rows of one cast land on the same tick; two ticks of slack for the order they count down in.
    longest.is_some_and(|longest|stun>0&&stun<=longest.saturating_add(36))
}
/// One `{name:{"total_raw"}}` object, total within 60 s and not below the remaining time.
fn channel_status_valid(name:&str,entry:&crate::runtime::native::ability_runtime::BuffEntry)->bool {
    entry.payload.as_object().is_some_and(|o|o.len()==1)
        && entry.payload.get(name).and_then(|v|v.as_object()).is_some_and(|o|o.len()==1)
        && entry.payload[name]["total_raw"].as_i64().is_some_and(|raw|
            raw>0 && raw<=60*1024 && entry.remaining>omoba_sim::Fixed64::ZERO && entry.remaining.raw()<=raw)
}
/// A windup shows on a unit in sight, so the other team is told of it, and at once when it is
/// cancelled (user, 2026-12-30: 「如果玩家要取消前搖的話 其它玩家也要即時知道」).
fn seen_by_others(id: BuffId) -> bool {
    static WINDUP: std::sync::OnceLock<Option<BuffId>> = std::sync::OnceLock::new();
    *WINDUP.get_or_init(|| buff_by_name("cast_preparation")) == Some(id) || omoba_template_ids::buff_is_public(id)
}
/// The snapshot another team may see (E216): only a windup and the icons whose statuses are all
/// `reveal = "public"`, with their channel totals; empty when none is. Malformed bytes give None.
pub fn public_snapshot(bytes: &[u8]) -> Option<std::borrow::Cow<'_, [u8]>> {
    use std::borrow::Cow;
    // Without details, the usual one: the rows as they are, or those that may be seen.
    if let Some(rows) = bytes.strip_prefix(b"BVS1").filter(|rows| rows.len() >= 2 && (rows.len() - 2) % 10 == 0) {
        let count = usize::from(u16::from_le_bytes([rows[0], rows[1]]));
        let id = |row: &[u8]| u16::from_le_bytes([row[0], row[1]]);
        let rows = rows[2..].chunks_exact(10);
        let mut previous = 0;
        if count > MAX_VISUAL_BUFFS || rows.len() != count { return None; }
        for row in rows.clone() {
            let raw = i64::from_le_bytes(row[2..].try_into().unwrap());
            if id(row) <= previous || try_buff_id_str(BuffId(id(row))).is_none() || (raw != -1 && raw <= 0) { return None; }
            previous = id(row);
        }
        let shown = rows.clone().filter(|row| seen_by_others(BuffId(id(row)))).count();
        if shown == count { return Some(Cow::Borrowed(bytes)); }
        let mut out = Vec::with_capacity(6 + 10 * shown);
        out.extend_from_slice(b"BVS1");
        out.extend_from_slice(&(shown as u16).to_le_bytes());
        for row in rows.filter(|row| seen_by_others(BuffId(id(row)))) { out.extend_from_slice(row); }
        return Some(Cow::Owned(out));
    }
    let mut snapshot = BuffVisualSnapshot::decode(bytes)?;
    snapshot.buffs.0.retain(|(id, _)| seen_by_others(BuffId(*id)));
    let kept = snapshot.buffs.0.clone();
    snapshot.channel_totals.retain(|(id, _)| kept.iter().any(|row| row.0 == *id));
    snapshot.encode().map(Cow::Owned)
}

/// The part of [`BuffVisualState::from_store`] that a row's id and content decide.
fn icon(name: &str, payload: &serde_json::Value) -> Icon {
    use crate::runtime::ability_runtime::{buff_store::AGGREGATION_FAMILY_KEY, damage_zone::KEY};
    let family = payload.get(AGGREGATION_FAMILY_KEY).and_then(serde_json::Value::as_str);
    if matches!(name, "movement_boost" | "damage_reduction" | "ground_damage_zone") || name == ARC_STATUS || name == STUN || is_channel_status(name)
        || matches!(family, Some("item_sprint" | "item_damage_reduce")) || payload.get(KEY).is_some() { return Icon::Depends; }
    named_icon(name).map_or(Icon::None, |id| Icon::Buff(id.raw()))
}
fn named_icon(name: &str) -> Option<BuffId> {
    buff_by_name(name).or_else(|| {
        let (ability, stat) = omb_script_abi::buff_ids::declarative_buff_source(name)?;
        omoba_template_ids::declarative_buff_visual_id(ability, stat)
    })
    // A v3 status's own buff, by its runtime id (E218).
    .or_else(|| omoba_template_ids::status_buff_by_key(name))
}
/// The most bytes [`plain_icons`] writes.
pub const PLAIN_BYTES: usize = 6 + 10 * MAX_VISUAL_BUFFS;
/// The encoded snapshot of a unit whose rows all show what their id and content say, the usual one,
/// into `out`: how many bytes. None: ask [`BuffVisualSnapshot::from_store`].
pub fn plain_icons(store: &crate::runtime::BuffStore, entity: specs::Entity, out: &mut [u8; PLAIN_BYTES]) -> Option<usize> {
    let (mut rows, mut count) = ([(0u16, 0i64); MAX_VISUAL_BUFFS], 0);
    for (name, entry) in store.iter_for(entity) {
        let id = match entry.payload.icon(name, |payload| icon(name, payload)) { Icon::None => continue, Icon::Buff(id) => id, Icon::Depends => return None };
        let raw = entry.remaining.raw().max(-1);
        if raw == 0 { continue; }
        match rows[..count].iter_mut().find(|row| row.0 == id) {
            Some(row) => row.1 = if row.1 == -1 || raw == -1 { -1 } else { row.1.max(raw) },
            None => { *rows.get_mut(count)? = (id, raw); count += 1; }
        }
    }
    let rows = &mut rows[..count];
    rows.sort_unstable();
    out[..4].copy_from_slice(b"BVS1");
    out[4..6].copy_from_slice(&(count as u16).to_le_bytes());
    for ((id, raw), at) in rows.iter().zip(out[6..].chunks_exact_mut(10)) {
        at[..2].copy_from_slice(&id.to_le_bytes());
        at[2..].copy_from_slice(&raw.to_le_bytes());
    }
    Some(6 + 10 * count)
}

/// Whether `now` is `last` one step later, when nothing but time happened and nothing ended.
pub fn ran_to(last: &[u8], now: &[u8], delta_raw: i64) -> bool {
    if last.len() != now.len() || last.get(..6) != now.get(..6) || delta_raw < 0 { return false; }
    let width = if last.starts_with(b"BVS2") { 18 } else { 10 };
    let mut rows = last[6..].chunks_exact(width).zip(now[6..].chunks_exact(width));
    rows.all(|(last, now)| {
        let raw = |row: &[u8]| i64::from_le_bytes(row[2..10].try_into().unwrap());
        last[..2] == now[..2] && last[10..] == now[10..]
            && match raw(last) { -1 => raw(now) == -1, before => before > delta_raw && raw(now) == before - delta_raw }
    })
}

/// Whether an encoded snapshot holds a status that runs out.
pub fn counts_down(bytes: &[u8]) -> bool {
    remaining_at(bytes).any(|at| bytes.get(at..at + 8).is_some_and(|raw| i64::from_le_bytes(raw.try_into().unwrap()) > 0))
}
/// Where each row's remaining time starts.
fn remaining_at(bytes: &[u8]) -> impl Iterator<Item = usize> {
    let width = if bytes.starts_with(b"BVS2") { 18 } else { 10 };
    (6..bytes.len()).step_by(width).map(|at| at + 2)
}
/// The snapshot one step later when nothing but time happens, in place. The team projector and the
/// replica both run it, so a countdown is sent only where time alone does not explain it.
/// Malformed bytes stay as they are.
pub fn advance_encoded(bytes: &mut Vec<u8>, delta_raw: i64) {
    if delta_raw <= 0 || !counts_down(bytes) { return; }
    let read = |bytes: &[u8], at: usize| bytes.get(at..at + 8).map(|raw| i64::from_le_bytes(raw.try_into().unwrap()));
    if remaining_at(bytes).any(|at| read(bytes, at).is_none_or(|raw| raw != -1 && raw <= delta_raw)) {
        // One ends: its row goes, with its detail.
        let Some(mut state) = BuffVisualSnapshot::decode(bytes) else { return };
        state.buffs.0.retain_mut(|(_, raw)| { if *raw > 0 { *raw -= delta_raw; } *raw == -1 || *raw > 0 });
        let kept = &state.buffs.0;
        state.channel_totals.retain(|(id, _)| kept.iter().any(|row| row.0 == *id));
        if let Some(next) = state.encode() { *bytes = next; }
        return;
    }
    for at in remaining_at(bytes) {
        if let Some(raw) = read(bytes, at).filter(|raw| *raw > 0) { bytes[at..at + 8].copy_from_slice(&(raw - delta_raw).to_le_bytes()); }
    }
}

/// Current owner-team snapshot. BVS1 remains an exact legacy codec.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct BuffVisualSnapshot {
    pub buffs: BuffVisualState,
    /// One public detail per status: a channel's exact total, the forced motion arc height (E331),
    /// or `OWN_STUN`.
    pub channel_totals: Vec<(u16,i64)>,
}
impl BuffVisualSnapshot {
    pub fn from_store(store:&crate::runtime::BuffStore,entity:specs::Entity)->Self {
        let buffs=BuffVisualState::from_store(store,entity);
        let mut channel_totals:Vec<(u16,i64)>=store.iter_for(entity).filter_map(|(name,entry)|{
            if name==ARC_STATUS {
                let id=buff_by_name(name)?.raw();if !buffs.0.iter().any(|row|row.0==id){return None;}
                return Some((id,arc_height_raw(entry)?));
            }
            if !is_channel_status(name) || !channel_status_valid(name,entry){return None;}
            let id=buff_by_name(name)?.raw();if !buffs.0.iter().any(|row|row.0==id){return None;}
            Some((id,entry.payload[name]["total_raw"].as_i64()?))
        }).collect();
        if let Some(&(id,_))=buffs.0.iter().find(|row|is_stun_id(row.0)).filter(|_|stun_is_own(store,entity)) {channel_totals.push((id,OWN_STUN));}
        channel_totals.sort_unstable();channel_totals.dedup_by_key(|row|row.0);
        Self {buffs,channel_totals}
    }
    fn valid(&self)->bool {
        if self.buffs.encode().is_none()||self.channel_totals.len()>MAX_VISUAL_BUFFS{return false;}
        let mut previous=0;
        for &(id,total) in &self.channel_totals {
            if id<=previous {return false;}
            previous=id;
            if is_stun_id(id) {
                if total!=OWN_STUN||!self.buffs.0.iter().any(|&(key,remaining)|key==id&&remaining>0){return false;}
                continue;
            }
            if is_arc_id(id) {
                if !arc_height_valid(total)||!self.buffs.0.iter().any(|&(key,remaining)|key==id&&remaining>0){return false;}
                continue;
            }
            if !CHANNEL_STATUSES.iter().any(|name|buff_by_name(name).is_some_and(|known|known.raw()==id))
                ||!(1..=60*1024).contains(&total)||!self.buffs.0.iter().any(|&(key,remaining)|key==id&&remaining>0&&remaining<=total){return false;}
        }
        true
    }
    pub fn encode(&self)->Option<Vec<u8>> {
        if !self.valid(){return None;}
        if self.channel_totals.is_empty(){return self.buffs.encode();}
        let mut bytes=b"BVS2".to_vec();bytes.extend((self.buffs.0.len() as u16).to_le_bytes());
        for &(id,remaining) in &self.buffs.0 {
            let total=self.channel_totals.iter().find(|row|row.0==id).map_or(0,|row|row.1);
            bytes.extend(id.to_le_bytes());bytes.extend(remaining.to_le_bytes());bytes.extend(total.to_le_bytes());
        }
        Some(bytes)
    }
    pub fn decode(bytes:&[u8])->Option<Self> {
        if bytes.starts_with(b"BVS1") {return Some(Self {buffs:BuffVisualState::decode(bytes)?,channel_totals:vec![]});}
        if bytes.len()<6||&bytes[..4]!=b"BVS2"{return None;}
        let count=u16::from_le_bytes(bytes[4..6].try_into().ok()?) as usize;
        if count>MAX_VISUAL_BUFFS||bytes.len()!=6+18*count{return None;}
        let mut buffs=vec![];let mut channel_totals=vec![];
        for row in bytes[6..].chunks_exact(18) {
            let id=u16::from_le_bytes(row[..2].try_into().ok()?);
            buffs.push((id,i64::from_le_bytes(row[2..10].try_into().ok()?)));
            let total=i64::from_le_bytes(row[10..18].try_into().ok()?);if total!=0{channel_totals.push((id,total));}
        }
        let state=Self {buffs:BuffVisualState(buffs),channel_totals};
        (state.valid()&&!state.channel_totals.is_empty()).then_some(state)
    }
    pub fn render_buffs(&self)->Vec<crate::runtime::BuffSnapshot> {
        if !self.valid(){return vec![];}
        let mut buffs=self.buffs.render_buffs();
        for row in &mut buffs {
            let Some(id)=buff_by_name(&row.buff_id)else{continue;};
            if let Some((_,total))=self.channel_totals.iter().find(|value|value.0==id.raw()) {
                row.payload_json=if row.buff_id==ARC_STATUS {
                    serde_json::json!({(crate::runtime::native::forced_motion::KEY):{"height_raw":total}}).to_string()
                } else if row.buff_id==STUN {serde_json::json!({STUN:{"own":true}}).to_string()
                } else {serde_json::json!({(row.buff_id.as_str()):{"total_raw":total}}).to_string()};
            }
        }
        buffs
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    use specs::{Builder, WorldExt};
    fn channel_snapshot(remaining:i64,total:i64)->BuffVisualSnapshot {
        let id=buff_by_name(crate::runtime::native::recovery_channel::STATUS).unwrap().raw();
        BuffVisualSnapshot {buffs:BuffVisualState(vec![(id,remaining)]),channel_totals:vec![(id,total)]}
    }
    #[test]
    fn the_short_ways_give_what_the_long_ones_do() {
        use omoba_sim::Fixed64;let mut world=specs::World::new();let unit=world.create_entity().build();
        let slow=|raw|(Fixed64::from_raw(raw),serde_json::json!({}));
        let rows:[(&str,(Fixed64,serde_json::Value));7]=[("slow",slow(700)),("root",slow(i64::MAX)),("nothing known",slow(9)),("a10w_stun",slow(50)),
            ("b24r_stun:7:1",slow(80)),("__passive:x",(Fixed64::from_raw(i64::MAX),serde_json::json!({"__passive":true}))),("silence",slow(-1))];
        let public=|bytes:&[u8]|{
            let mut long=BuffVisualSnapshot::decode(bytes)?;long.buffs.0.retain(|(id,_)|seen_by_others(BuffId(*id)));
            let kept=long.buffs.0.clone();long.channel_totals.retain(|(id,_)|kept.iter().any(|row|row.0==*id));long.encode()};
        for taken in 0..1u32<<rows.len() {
            let mut store=crate::runtime::BuffStore::default();
            for (at,(name,(time,payload))) in rows.iter().enumerate() {if taken&(1<<at)!=0 {store.seed(unit,name,*time,payload.clone());}}
            let mut out=[0;PLAIN_BYTES];let len=plain_icons(&store,unit,&mut out).unwrap();
            let long=BuffVisualSnapshot::from_store(&store,unit).encode().unwrap();
            assert_eq!(&out[..len],long,"{taken:b}");assert_eq!(public_snapshot(&long).map(|bytes|bytes.into_owned()),public(&long));
            for delta in [0,17,50,80] {
                let mut next=long.clone();advance_encoded(&mut next,delta);
                if ran_to(&long,&next,delta) {assert_eq!(next.len(),long.len());} else {assert_ne!(next.len(),long.len());}
            }
        }
        let mut store=crate::runtime::BuffStore::default();store.add(unit,"stun",Fixed64::ONE,serde_json::json!({}));
        assert!(plain_icons(&store,unit,&mut [0;PLAIN_BYTES]).is_none());
        for bytes in [&b"BVS1\x01\0"[..],b"BVS1\0\0\x01",b"BVS1",b"BVS1\x01\0\xff\xff\x01\0\0\0\0\0\0\0"] {assert!(public_snapshot(bytes).is_none());}
    }
    #[test]
    fn a_countdown_runs_on_by_itself_and_ends_with_its_detail() {
        let slow=buff_by_name("slow").unwrap().raw();
        let mut state=channel_snapshot(100,3072);let channel=state.buffs.0[0].0;
        state.buffs.0.push((slow,-1));state.buffs.0.sort_unstable();
        let mut bytes=state.encode().unwrap();assert!(counts_down(&bytes));
        advance_encoded(&mut bytes,0);assert_eq!(BuffVisualSnapshot::decode(&bytes),Some(state.clone()));
        advance_encoded(&mut bytes,40);let next=BuffVisualSnapshot::decode(&bytes).unwrap();
        assert!(next.buffs.0.contains(&(channel,60))&&next.buffs.0.contains(&(slow,-1)));assert_eq!(next.channel_totals,vec![(channel,3072)]);
        advance_encoded(&mut bytes,60);
        assert_eq!(BuffVisualSnapshot::decode(&bytes),Some(BuffVisualSnapshot {buffs:BuffVisualState(vec![(slow,-1)]),channel_totals:vec![]}));
        assert!(!counts_down(&bytes)&&!counts_down(NO_ICONS));
        let mut broken=b"BVS1\x01\0\x07".to_vec();let before=broken.clone();advance_encoded(&mut broken,10);assert_eq!(broken,before);
    }
    #[test]
    fn versioned_buff_snapshot_preserves_legacy_and_strict_channel_bounds() {
        let legacy=BuffVisualState(vec![(buff_by_name("slow").unwrap().raw(),1024)]).encode().unwrap();
        let old=BuffVisualSnapshot::decode(&legacy).unwrap();assert!(old.channel_totals.is_empty());assert_eq!(old.encode().unwrap(),legacy);
        assert!(old.render_buffs()[0].payload_json.is_empty());
        let current=channel_snapshot(1536,3072);let bytes=current.encode().unwrap();assert_eq!(bytes.len(),24);assert_eq!(&bytes[..4],b"BVS2");
        assert_eq!(BuffVisualSnapshot::decode(&bytes),Some(current.clone()));assert!(BuffVisualState::decode(&bytes).is_none(),"do not claim old binaries understand BVS2");
        for length in 0..bytes.len(){assert!(BuffVisualSnapshot::decode(&bytes[..length]).is_none());}
        let mut extra=bytes.clone();extra.push(0);assert!(BuffVisualSnapshot::decode(&extra).is_none());
        for (remaining,total) in [(0,3072),(-1,3072),(3073,3072),(1,0),(1,-1),(1,61441)] {assert!(channel_snapshot(remaining,total).encode().is_none());}
        for total in [0,-1,61441] {let mut malformed=bytes.clone();malformed[16..24].copy_from_slice(&i64::to_le_bytes(total));assert!(BuffVisualSnapshot::decode(&malformed).is_none());}
        let mut duplicate=bytes.clone();duplicate[4..6].copy_from_slice(&2u16.to_le_bytes());duplicate.extend_from_slice(&bytes[6..]);assert!(BuffVisualSnapshot::decode(&duplicate).is_none());
        let mut oversized=bytes.clone();oversized[4..6].copy_from_slice(&65u16.to_le_bytes());assert!(BuffVisualSnapshot::decode(&oversized).is_none());
        let mut unknown=bytes.clone();unknown[6..8].copy_from_slice(&u16::MAX.to_le_bytes());assert!(BuffVisualSnapshot::decode(&unknown).is_none());
        let slow=buff_by_name("slow").unwrap().raw();assert!(BuffVisualSnapshot {buffs:BuffVisualState(vec![(slow,1024)]),channel_totals:vec![(slow,3072)]}.encode().is_none());
        assert!(BuffVisualSnapshot {buffs:current.buffs.clone(),channel_totals:vec![current.channel_totals[0],current.channel_totals[0]]}.encode().is_none());
    }
    #[test]
    fn public_channel_snapshot_from_store_sanitizes_and_clears_without_inferred_total() {
        use omoba_sim::Fixed64;let mut world=specs::World::new();let entity=world.create_entity().build();let mut store=crate::runtime::BuffStore::default();
        let status=crate::runtime::native::recovery_channel::STATUS;
        store.add(entity,status,Fixed64::from_raw(1536),serde_json::json!({(status):{"total_raw":3072}}));
        store.add(entity,"slow",Fixed64::ONE,serde_json::json!({"private_origin":"never-disclose","clock":987654}));
        let first=BuffVisualSnapshot::from_store(&store,entity);assert_eq!(first.channel_totals.len(),1);
        let rows=BuffVisualSnapshot::decode(&first.encode().unwrap()).unwrap().render_buffs();
        let channel=rows.iter().find(|row|row.buff_id==status).unwrap();assert_eq!(channel.remaining_secs,1.5);
        assert_eq!(serde_json::from_str::<serde_json::Value>(&channel.payload_json).unwrap(),serde_json::json!({(status):{"total_raw":3072}}));
        assert!(rows.iter().find(|row|row.buff_id=="slow").unwrap().payload_json.is_empty());
        store.tick(Fixed64::from_raw(512));let later=BuffVisualSnapshot::from_store(&store,entity);assert_eq!(later.channel_totals,first.channel_totals);
        assert_eq!(later.buffs.0.iter().find(|row|row.0==first.channel_totals[0].0).unwrap().1,1024);
        store.remove(entity,status);let cleared=BuffVisualSnapshot::from_store(&store,entity);assert!(cleared.channel_totals.is_empty());assert_eq!(&cleared.encode().unwrap()[..4],b"BVS1");
        store.add(entity,status,Fixed64::ONE,serde_json::json!({(status):{"total_raw":3072,"origin":"private"}}));
        assert!(BuffVisualSnapshot::from_store(&store,entity).channel_totals.is_empty());
    }
    #[test]
    fn only_a_stun_from_the_unit_itself_is_marked() {
        use omoba_sim::Fixed64;use crate::runtime::native::dispel::{control_source_payload,CONTROL_SOURCE_PREFIX};
        let mut world=specs::World::new();let me=world.create_entity().build();let enemy=world.create_entity().build();
        type Store=crate::runtime::BuffStore;
        // As ability_kit `apply_status` leaves them: the status's row, the shared stun, the source row.
        let status=|store:&mut Store,id:&str,by:specs::Entity,raw:i64| {
            store.add(me,id,Fixed64::from_raw(raw),serde_json::json!({"source_entity_id":by.id(),"source_entity_gen":by.gen().id()}));
            store.add(me,"stun",Fixed64::from_raw(raw),serde_json::json!({}));
            store.add(me,&format!("{CONTROL_SOURCE_PREFIX}{}",id.split(':').next().unwrap()),Fixed64::from_raw(raw),control_source_payload(&["stun"]));
        };
        let payload=|store:&Store| {
            let bytes=BuffVisualSnapshot::from_store(store,me).encode().unwrap();
            BuffVisualSnapshot::decode(&bytes).unwrap().render_buffs().into_iter().find(|row|row.buff_id=="stun").unwrap().payload_json
        };
        let own=r#"{"stun":{"own":true}}"#;
        let mut store=Store::default();status(&mut store,"a13e_followthrough",me,307);
        assert_eq!(payload(&store),own);
        store.tick(Fixed64::from_raw(100));assert_eq!(payload(&store),own,"until it ends");
        for (id,raw) in [("a10w_stun",50),("a10w_stun",2048),("b24r_stun:7:1",50)] {
            let mut both=Store::default();status(&mut both,"a13e_followthrough",me,307);status(&mut both,id,enemy,raw);
            assert_eq!(payload(&both),"","{id} {raw}: an enemy's stun shows, shorter or longer than the own one");
        }
        let mut other=Store::default();status(&mut other,"a10w_stun",enemy,512);assert_eq!(payload(&other),"");
        let mut raw=Store::default();raw.add(me,"stun",Fixed64::ONE,serde_json::json!({}));assert_eq!(payload(&raw),"","no row says whose it is");
        status(&mut raw,"a13e_followthrough",me,307);assert_eq!(payload(&raw),"","it outlasts the own one");
        // b08d's own stun is held under the shared key itself; the target's `b08d_stun` is not own.
        for (id,expected) in [("b08d_self_stun",own),("b08d_stun","")] {
            let mut shared=Store::default();shared.add(me,"stun",Fixed64::ONE,serde_json::json!({}));
            shared.add(me,&format!("{CONTROL_SOURCE_PREFIX}{id}"),Fixed64::ONE,control_source_payload(&["stun"]));
            assert_eq!(payload(&shared),expected,"{id}");
        }
        let id=buff_by_name("stun").unwrap().raw();
        assert!(BuffVisualSnapshot {buffs:BuffVisualState(vec![(id,1024)]),channel_totals:vec![(id,2)]}.encode().is_none());
        assert!(BuffVisualSnapshot {buffs:BuffVisualState(vec![]),channel_totals:vec![(id,1)]}.encode().is_none());
    }
    #[test]
    fn forced_motion_arc_height_crosses_the_snapshot_e331() {
        use omoba_sim::Fixed64;use crate::runtime::native::forced_motion::{BUFF,KEY};
        let mut world=specs::World::new();let entity=world.create_entity().build();let mut store=crate::runtime::BuffStore::default();
        store.add(entity,BUFF,Fixed64::from_raw(154),serde_json::json!({(KEY):{"height_raw":200*1024,"origin":[1,2],"source":7}}));
        let snapshot=BuffVisualSnapshot::from_store(&store,entity);
        assert_eq!(snapshot.channel_totals,vec![(buff_by_name(BUFF).unwrap().raw(),200*1024)]);
        let rows=BuffVisualSnapshot::decode(&snapshot.encode().unwrap()).unwrap().render_buffs();
        let arc=rows.iter().find(|row|row.buff_id==BUFF).unwrap();
        assert_eq!(serde_json::from_str::<serde_json::Value>(&arc.payload_json).unwrap(),serde_json::json!({(KEY):{"height_raw":204800}}),
            "only the height crosses, not the origin or source");
        // No height, or one out of bounds: the status crosses without a detail.
        for payload in [serde_json::json!({(KEY):{"origin":[1,2]}}),serde_json::json!({(KEY):{"height_raw":0}}),serde_json::json!({(KEY):{"height_raw":2001*1024}})] {
            store.remove(entity,BUFF);store.add(entity,BUFF,Fixed64::ONE,payload);
            let flat=BuffVisualSnapshot::from_store(&store,entity);assert!(flat.channel_totals.is_empty());assert_eq!(flat.buffs.0.len(),1);
        }
        let id=buff_by_name(BUFF).unwrap().raw();
        assert!(BuffVisualSnapshot {buffs:BuffVisualState(vec![(id,1024)]),channel_totals:vec![(id,2001*1024)]}.encode().is_none(),"a forged height is refused");
        assert!(BuffVisualSnapshot {buffs:BuffVisualState(vec![]),channel_totals:vec![(id,1024)]}.encode().is_none(),"no height without its status");
    }
    #[test]
    fn pulse_channel_bar_uses_the_same_exact_public_total_contract() {
        use omoba_sim::Fixed64;let mut world=specs::World::new();let entity=world.create_entity().build();let mut store=crate::runtime::BuffStore::default();
        let status=crate::runtime::native::ability_channel::STATUS;
        store.add(entity,status,Fixed64::from_raw(2048),serde_json::json!({(status):{"total_raw":3264}}));
        let snapshot=BuffVisualSnapshot::from_store(&store,entity);
        assert_eq!(snapshot.channel_totals,vec![(buff_by_name(status).unwrap().raw(),3264)]);
        let rows=BuffVisualSnapshot::decode(&snapshot.encode().unwrap()).unwrap().render_buffs();
        let bar=rows.iter().find(|row|row.buff_id==status).unwrap();assert_eq!(bar.remaining_secs,2.0);
        assert_eq!(serde_json::from_str::<serde_json::Value>(&bar.payload_json).unwrap(),serde_json::json!({(status):{"total_raw":3264}}));
        // A total above 60 s or below the remaining time is not disclosed.
        store.remove(entity,status);store.add(entity,status,Fixed64::from_raw(4000),serde_json::json!({(status):{"total_raw":3264}}));
        assert!(BuffVisualSnapshot::from_store(&store,entity).channel_totals.is_empty());
    }
    #[test]
    fn timed_modifier_sources_publish_only_canonical_time_and_expire_independently() {
        use crate::runtime::ability_runtime::ItemTimedModifier;
        use omoba_sim::Fixed64;
        let mut world=specs::World::new();let e=world.create_entity().build();let other=world.create_entity().build();
        let mut store=crate::runtime::BuffStore::default();
        assert!(store.grant_timed_modifier(e,"@summoner:private-spell",ItemTimedModifier::Sprint,Fixed64::from_i32(80),Fixed64::from_i32(2)));
        assert!(store.grant_item_timed_modifier(e,"private-item",ItemTimedModifier::Sprint,Fixed64::from_i32(60),Fixed64::from_i32(6)));
        assert!(store.grant_item_timed_modifier(e,"private-defense",ItemTimedModifier::DamageReduction,Fixed64::from_raw(256),Fixed64::from_i32(3)));
        let state=BuffVisualSnapshot::from_store(&store,e);assert_eq!(state.buffs.0.len(),2);assert!(state.channel_totals.is_empty());
        let bytes=state.encode().unwrap();assert_eq!(&bytes[..4],b"BVS1");
        let rows=BuffVisualSnapshot::decode(&bytes).unwrap().render_buffs();
        assert_eq!(rows.iter().find(|r|r.buff_id=="movement_boost").unwrap().remaining_secs,6.);
        assert_eq!(rows.iter().find(|r|r.buff_id=="damage_reduction").unwrap().remaining_secs,3.);
        assert!(rows.iter().all(|r|r.payload_json.is_empty()));assert!(BuffVisualState::from_store(&store,other).0.is_empty());
        store.tick(Fixed64::from_i32(2));let rows=BuffVisualState::from_store(&store,e).render_buffs();
        assert_eq!(rows.iter().find(|r|r.buff_id=="movement_boost").unwrap().remaining_secs,4.);
        store.tick(Fixed64::ONE);let rows=BuffVisualState::from_store(&store,e).render_buffs();
        assert_eq!(rows.len(),1);assert_eq!(rows[0].buff_id,"movement_boost");assert_eq!(rows[0].remaining_secs,3.);
        store.tick(Fixed64::from_i32(3));assert!(BuffVisualState::from_store(&store,e).0.is_empty());
    }
    #[test]
    fn timed_modifier_public_status_rejects_forged_names_malformed_payloads_and_times() {
        use omoba_sim::Fixed64;
        let mut world=specs::World::new();let e=world.create_entity().build();
        for name in ["movement_boost","damage_reduction"] {
            let mut s=crate::runtime::BuffStore::default();s.add(e,name,Fixed64::ONE,serde_json::json!({}));
            assert!(BuffVisualState::from_store(&s,e).0.is_empty());
        }
        for case in 0..10 {
            let key=omb_script_abi::stat_keys::StatKey::MoveSpeedBonusBuff.as_str();
            let mut s=crate::runtime::BuffStore::default();let mut data=serde_json::json!({"__aggregation_family":"item_sprint",(key):81920});
            let time=match case {6=>Fixed64::ZERO,7=>Fixed64::from_i32(61),8=>Fixed64::from_raw(-1),_=>Fixed64::ONE};
            match case {0=>{data.as_object_mut().unwrap().remove(key);},1=>data[key]=serde_json::json!(80.0),2=>data[key]=serde_json::json!(0),
                3=>data[key]=serde_json::json!(-1),4=>data[key]=serde_json::json!(10_000*1024+1),5=>data["private"]=serde_json::json!(123),
                9=>data["__aggregation_family"]=serde_json::json!("item_damage_reduce"),_=>{}}
            s.add(e,"private-malformed",time,data);assert!(BuffVisualState::from_store(&s,e).0.is_empty(),"case{case}");
        }
    }
    #[test]
    fn timed_modifier_refresh_remove_and_reused_source_do_not_retain_stale_status() {
        use crate::runtime::ability_runtime::ItemTimedModifier;use omoba_sim::Fixed64;
        let mut world=specs::World::new();let e=world.create_entity().build();let mut s=crate::runtime::BuffStore::default();
        s.grant_item_timed_modifier(e,"same",ItemTimedModifier::Sprint,Fixed64::ONE,Fixed64::ONE);
        s.grant_item_timed_modifier(e,"same",ItemTimedModifier::Sprint,Fixed64::from_i32(2),Fixed64::from_i32(5));
        assert_eq!(BuffVisualState::from_store(&s,e).render_buffs()[0].remaining_secs,5.);
        s.remove_all_for(e);assert!(BuffVisualState::from_store(&s,e).0.is_empty());
        s.grant_item_timed_modifier(e,"same",ItemTimedModifier::DamageReduction,Fixed64::from_raw(128),Fixed64::ONE);
        let rows=BuffVisualState::from_store(&s,e).render_buffs();assert_eq!(rows.len(),1);assert_eq!(rows[0].buff_id,"damage_reduction");
    }
    fn zone_spec()->crate::runtime::ability_runtime::damage_zone::DamageZoneSpec {
        use omoba_sim::{Fixed64,Vec2};
        crate::runtime::ability_runtime::damage_zone::DamageZoneSpec {end:None,grow:None,linger:None,independent:false,center:Vec2::new(Fixed64::from_i32(123),Fixed64::ZERO),
            radius:Fixed64::from_i32(100),amount:Fixed64::from_i32(25),interval:Fixed64::from_raw(512),
            kind:omb_script_abi::types::DamageKind::Magical,profile:omb_script_abi::types::DamageProfile::FIRE.bits()}
    }
    #[test]
    fn public_zone_status_aggregates_time_and_never_exposes_private_source_or_geometry() {
        use omoba_sim::Fixed64;
        let mut world=specs::World::new();let source=world.create_entity().build();let mut store=crate::runtime::BuffStore::default();
        store.add(source,"private-zone-a:123:99",Fixed64::from_i32(3),zone_spec().payload());
        store.add(source,"private-zone-b:456:88",Fixed64::from_i32(2),zone_spec().payload());
        let state=BuffVisualState::from_store(&store,source);assert_eq!(state.0,vec![(buff_by_name("ground_damage_zone").unwrap().raw(),3072)]);
        let wire=state.encode().unwrap();let buffs=BuffVisualState::decode(&wire).unwrap().render_buffs();
        assert_eq!(buffs.len(),1);assert_eq!(buffs[0].buff_id,"ground_damage_zone");assert!(buffs[0].payload_json.is_empty());
        store.tick(Fixed64::from_raw(512));assert_eq!(BuffVisualState::from_store(&store,source).0[0].1,2560);
        store.add(source,"private-zone-a:123:99",Fixed64::ONE,zone_spec().payload());
        assert_eq!(BuffVisualState::from_store(&store,source).0[0].1,1536,"other active zone retains max remaining time");
        store.remove(source,"private-zone-b:456:88");assert_eq!(BuffVisualState::from_store(&store,source).0[0].1,1024);
        store.tick(Fixed64::ONE);assert!(BuffVisualState::from_store(&store,source).0.is_empty());
    }
    #[test]
    fn public_zone_status_rejects_forged_name_malformed_payload_and_invalid_lifetime() {
        use omoba_sim::Fixed64;
        let mut world=specs::World::new();let source=world.create_entity().build();
        for case in 0..5 {
            let mut store=crate::runtime::BuffStore::default();let mut payload=zone_spec().payload();
            let duration=match case {2=>Fixed64::ZERO,3=>Fixed64::from_i32(31),_=>Fixed64::ONE};
            if case==0 {payload=serde_json::json!({});}if case==1 {payload["damage_zone"]["amount"]=serde_json::json!("25");}
            if case==4 {payload["secret"]=serde_json::json!(123);}
            store.add(source,"ground_damage_zone",duration,payload);assert!(BuffVisualState::from_store(&store,source).0.is_empty(),"case{case}");
        }
    }
    #[test]
    fn explicit_death_retires_zone_status_before_next_buff_tick() {
        use crate::runtime::*;use omoba_sim::Fixed64;
        let mut world=StateInitializer::setup_campaign_ecs_world(&StateInitializer::create_thread_pool());world.insert(TowerTemplateRegistry::default());
        let source=world.create_entity().with(Pos(omoba_sim::Vec2::ZERO)).with(Faction::new(FactionType::Player,1))
            .with(CProperty{hp:Fixed64::from_i32(100),mhp:Fixed64::from_i32(100),msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO}).build();
        world.write_resource::<BuffStore>().add(source,"active-zone",Fixed64::ONE,zone_spec().payload());
        assert!(!BuffVisualState::from_store(&world.read_resource::<BuffStore>(),source).0.is_empty());
        world.write_resource::<Vec<Outcome>>().push(Outcome::Death{ent:source,pos:omoba_sim::Vec2::ZERO});
        process_outcomes(&mut world,&mut RuntimeEventVecSink::default()).unwrap();
        assert!(BuffVisualState::from_store(&world.read_resource::<BuffStore>(),source).0.is_empty());
    }
    #[test]
    fn buff_visual_state_codec_is_strict() {
        let id = buff_by_name("slow").unwrap().raw();
        let state = BuffVisualState(vec![(id, 1024)]);
        let bytes = state.encode().unwrap();
        assert_eq!(BuffVisualState::decode(&bytes), Some(state));
        for length in 0..bytes.len() {
            assert!(BuffVisualState::decode(&bytes[..length]).is_none());
        }
        let mut extra = bytes;
        extra.push(0);
        assert!(BuffVisualState::decode(&extra).is_none());
        for rows in [
            vec![(0, 1)],
            vec![(id, 0)],
            vec![(id, -2)],
            vec![(id, 1), (id, 2)],
            vec![(u16::MAX, 1)],
            vec![(id, 1); 65],
        ] {
            assert!(BuffVisualState(rows).encode().is_none());
        }
        assert!(BuffVisualState(vec![(id, -1)]).encode().is_some());
        assert_eq!(
            BuffVisualState::decode(&BuffVisualState(vec![]).encode().unwrap()),
            Some(BuffVisualState(vec![]))
        );
    }
    #[test]
    fn buff_visual_state_excludes_private_payload_and_dynamic_names() {
        let mut world = specs::World::new();
        let entity = world.create_entity().build();
        let mut store = crate::runtime::BuffStore::default();
        store.add(
            entity,
            "slow",
            omoba_sim::Fixed64::from_i32(2),
            serde_json::json!({"source":999,"secret":"private"}),
        );
        store.add(
            entity,
            "generic_mana:hidden:123:456",
            omoba_sim::Fixed64::ONE,
            serde_json::json!({}),
        );
        let state = BuffVisualState::from_store(&store, entity);
        assert_eq!(state.0.len(), 1);
        let buffs = state.render_buffs();
        assert_eq!(buffs[0].buff_id, "slow");
        assert!(buffs[0].payload_json.is_empty());
        assert_eq!(buffs[0].remaining_secs, 2.0);
    }

    #[test]
    fn v3_statuses_show_their_own_buff_by_runtime_id() {
        let mut world = specs::World::new();
        let entity = world.create_entity().build();
        let mut store = crate::runtime::BuffStore::default();
        for key in ["b01_sniper_mode", "generic_slow:a34_iceberg_strike:5:1", "a07_strongest_r2:5:1", "stun"] {
            store.add(entity, key, omoba_sim::Fixed64::from_i32(3), serde_json::json!({}));
        }
        let mut names: Vec<String> = BuffVisualState::from_store(&store, entity).render_buffs().into_iter().map(|b| b.buff_id.to_string()).collect();
        names.sort();
        // The status id names the buff; a key a hand-written buff names (stun) keeps it.
        assert_eq!(names, ["a07t_strongest", "a34e_slow", "b01w_sniper", "stun"]);
    }

    #[test]
    fn buff_visual_state_declared_sources_merge_without_private_identity() {
        let mut world = specs::World::new();
        let entity = world.create_entity().build();
        let mut store = crate::runtime::BuffStore::default();
        for (key, seconds) in [
            ("slow", 2),
            ("generic_slow:ranger_shot:100:3", 4),
            ("generic_slow:ranger_shot:101:3", 3),
            ("generic_dot:ranger_shot:100:3",4),
            ("generic_dot:ranger_shot:101:3",3),
            ("generic_mana:ranger_patch:mana_regen_constant:100:3", 5),
            ("generic_mana:vanguard_recover:mana_bonus:100:3", 6),
            ("generic_mana:ranger_patch:mana_bonus:100:3", 9),
            ("generic_slow:missing:100:3", 9),
            ("generic_slow:ranger_shot:0100:3", 9),
        ] {
            store.add(
                entity,
                key,
                omoba_sim::Fixed64::from_i32(seconds),
                serde_json::json!({"secret":999}),
            );
        }
        let state = BuffVisualState::from_store(&store, entity);
        assert_eq!(state.0.len(), 4);
        assert!(
            state.encode().is_some(),
            "merged sources keep strict unique catalog IDs"
        );
        let buffs = state.render_buffs();
        assert_eq!(buffs.iter().find(|b|b.buff_id=="bleed").unwrap().remaining_secs,4.0);
        assert!(buffs
            .iter()
            .all(|b| b.payload_json.is_empty() && !b.buff_id.contains(':')));
        assert_eq!(
            buffs
                .iter()
                .find(|b| b.buff_id == "slow")
                .unwrap()
                .remaining_secs,
            4.0
        );
        assert_eq!(
            buffs
                .iter()
                .find(|b| b.buff_id == "mana_regeneration")
                .unwrap()
                .remaining_secs,
            5.0
        );
        assert_eq!(
            buffs
                .iter()
                .find(|b| b.buff_id == "mana_capacity")
                .unwrap()
                .remaining_secs,
            6.0
        );
        store.remove(entity, "generic_slow:ranger_shot:100:3");
        assert_eq!(
            BuffVisualState::from_store(&store, entity)
                .render_buffs()
                .iter()
                .find(|b| b.buff_id == "slow")
                .unwrap()
                .remaining_secs,
            3.0
        );
        store.tick(omoba_sim::Fixed64::from_i32(6));
        assert!(BuffVisualState::from_store(&store, entity).0.is_empty());
    }
}
