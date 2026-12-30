//! Private player envelope. Never put this in the team store or observer tap.
use serde::{Deserialize, Serialize};
use std::collections::HashSet;
use std::io::{self, Write};

/// Outer selective protocol. The mandatory private envelope keeps its PD21 layout.
pub const OUTER_PROTOCOL: u32 = 20;
pub const VERSION: u32 = 21;
const MAGIC: &[u8; 4] = b"PD21";
const LIMIT: usize = 256 * 1024;
const ROWS: usize = 1024;

#[derive(Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Binding {
    pub instance: [u8; 16],
    pub schema: u32,
    pub team: u32,
    pub epoch: u64,
    pub next_tick: u64,
    pub ordinal: u64,
    pub player: u32,
    pub revision: u64,
    pub sequence: u64,
    pub session: u64,
    pub tag: u8,
}

// Projected replica identity only. Neither Specs nor authority handles.
#[derive(Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Visible(pub u64, pub u64, pub u64);
#[derive(Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Key(pub u64, pub Visible, pub u32);

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Pulse {
    pub key: Key,
    pub payer: Visible,
    pub target: Visible,
    pub order: u64,
    pub cost: i64,
    pub damage: i64,
    pub count: u16,
    pub script: String,
    pub ability: String,
    pub slot: String,
    pub paid: bool,
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub enum Revoked {
    Retired { issued:u64, ordinal:u32, paid:bool },
    Cancel { key:Key, order:u64, script:String, ability:String, slot:String, paid:bool },
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Decisions {
    pub revoked: Vec<Revoked>,
    pub settled: Vec<Key>,
    pub replies: Vec<Pulse>,
    // Mandatory field, including the no-deferral case.
    pub deferred_through: Deferral,
}
#[derive(Clone, Copy, Serialize, Deserialize)]
pub enum Deferral { None, Through(u64) }

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Complete<T> {
    binding: Binding,
    settled_count: u32,
    reply_count: u32,
    revoked_count: u32,
    decisions: T,
    complete: bool,
}

impl Decisions {
    fn valid(&self, b: Binding) -> bool {
        if b.instance == [0;16] || b.schema == 0 || b.player == 0 || b.team == 0
            || b.epoch == 0 || b.session == 0 || !matches!(b.tag, 0x20 | 0x23)
            || self.revoked.len() > ROWS || self.settled.len() > ROWS || self.replies.len() > self.settled.len()
        { return false; }
        let through = match self.deferred_through {
            Deferral::None => None,
            Deferral::Through(t) if t.checked_add(1) == Some(b.next_tick) => Some(t),
            _ => return false,
        };
        let mut keys = HashSet::new();
        for &key in &self.settled {
            let last = through.unwrap_or(key.0);
            if key.2 >= 64 || last < key.0 || last.checked_add(1) != Some(b.next_tick) || !keys.insert(key) {
                return false;
            }
        }
let mut slots = HashSet::new();
        let mut retired=0usize;
        for r in &self.revoked {
            match r {
                Revoked::Retired { issued,ordinal,.. } => {
                    let last=through.unwrap_or(*issued);
                    if *ordinal>=64 || *issued>last || last.checked_add(1)!=Some(b.next_tick) {return false;}
                    retired+=1;
                }
                Revoked::Cancel {key,script,ability,slot,..} => {
                    if !keys.remove(key) || !slots.insert((key.1,slot))
                        || ![script,ability,slot].into_iter().all(|s|(1..=256).contains(&s.len())) {
                        return false;
                    }
                }
            }
        }
        if retired+self.settled.len()>ROWS {return false;}
        self.replies.iter().all(|r| keys.remove(&r.key)
            && slots.insert((r.key.1, &r.slot)) && r.cost > 0 && r.damage > 0 && r.count > 0
            && [&r.script, &r.ability, &r.slot].iter().all(|s| (1..=256).contains(&s.len())))
            && keys.is_empty()
    }
}

struct Limited(Vec<u8>);
impl Write for Limited {
    fn write(&mut self, data: &[u8]) -> io::Result<usize> {
        if data.len() > LIMIT - self.0.len() { return Err(io::ErrorKind::InvalidData.into()); }
        self.0.extend_from_slice(data);
        Ok(data.len())
    }
    fn flush(&mut self) -> io::Result<()> { Ok(()) }
}

// The producer supplies counts independently, before mapping any private rows.
pub fn seal(base: &[u8], binding: Binding, rows: &Decisions, counts: (u32,u32,u32)) -> Option<Vec<u8>> {
    if base.is_empty() || !rows.valid(binding)
        || counts != (rows.settled.len() as u32, rows.replies.len() as u32, rows.revoked.len() as u32) { return None; }
    let mut body = Limited(Vec::new());
    serde_json::to_writer(&mut body, &Complete {
        binding, settled_count: counts.0, reply_count: counts.1, revoked_count: counts.2, decisions: rows, complete: true
    }).ok()?;
    let length = 8usize.checked_add(body.0.len())?.checked_add(base.len())?;
    u32::try_from(length).ok()?;
    let mut out = Vec::with_capacity(length);
    out.extend_from_slice(MAGIC);
    out.extend_from_slice(&(body.0.len() as u32).to_be_bytes());
    out.extend_from_slice(&body.0);
    out.extend_from_slice(base);
    Some(out)
}

pub fn split(bytes: &[u8]) -> Option<(&[u8], &[u8])> {
    let bytes = bytes.strip_prefix(MAGIC)?;
    let n = u32::from_be_bytes(bytes.get(..4)?.try_into().ok()?) as usize;
    if n == 0 || n > LIMIT || bytes.len() <= 4+n { return None; }
    Some((&bytes[4+n..], &bytes[4..4+n]))
}

/// The public start or manifest inside a private one.
pub fn public_part(bytes: &[u8]) -> Option<&[u8]> { split(bytes).map(|(base, _)| base) }

pub fn open<'a>(bytes: &'a [u8], expected: &Binding) -> Option<(&'a [u8], Decisions)> {
    let (base, body) = split(bytes)?;
    let msg: Complete<Decisions> = serde_json::from_slice(body).ok()?;
    let rows = msg.decisions;
    if !msg.complete || msg.binding != *expected || !rows.valid(*expected)
        || msg.revoked_count as usize != rows.revoked.len()
        || msg.settled_count as usize != rows.settled.len()
        || msg.reply_count as usize != rows.replies.len() { return None; }
    Some((base, rows))
}
