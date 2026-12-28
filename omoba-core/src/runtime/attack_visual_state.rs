//! Current resolved phase only: no target or modifier source. The critical is the one rolled at windup start
//! (使用者 2026-11-24「改到攻擊開始」): enemies see it when the attack starts, as they see the critical clip.
use crate::runtime::{AttackSequencePhase, TAttack};
use specs::{Component, Join, WorldExt};
use omoba_sim::Fixed64;
pub const SCHEMA_ID: u32 = 0x464f4712;
pub const RANGE_SCHEMA_ID: u32 = 0x464f4717;
const MAX_RANGE_RAW: i64 = 1_000_000 * 1024;
/// Read-only replica presentation, never an attack capability.
#[derive(Clone,Copy,Debug,Component)]
#[storage(specs::VecStorage)]
pub struct DisclosedAttackRange(pub Fixed64);
pub fn checked_range(range:Fixed64)->Option<Fixed64>{(0..=MAX_RANGE_RAW).contains(&range.raw()).then_some(range)}
pub fn encode_range(range:Fixed64)->Option<Vec<u8>> {
    checked_range(range)?;
    let mut bytes = Vec::with_capacity(9);
    bytes.push(1);
    bytes.extend(range.raw().to_be_bytes());
    Some(bytes)
}
pub fn decode_range(bytes:&[u8])->Option<Fixed64> {
    if bytes.len()!=9||bytes[0]!=1{return None;}
    let raw=i64::from_be_bytes(bytes[1..].try_into().ok()?);
    (0..=MAX_RANGE_RAW).contains(&raw).then(||Fixed64::from_raw(raw))
}
/// One collection per snapshot/WaveB; no private modifier source is exported.
pub fn resolved_attack_ranges(world:&specs::World)->std::collections::BTreeMap<u64,Fixed64> {
    let entities=world.entities();let attacks=world.has_value::<specs::storage::MaskedStorage<TAttack>>().then(||world.read_storage::<TAttack>());
    let buildings=world.has_value::<specs::storage::MaskedStorage<crate::runtime::IsBuilding>>().then(||world.read_storage::<crate::runtime::IsBuilding>());let buffs=world.try_fetch::<crate::runtime::BuffStore>();
    let mut out=std::collections::BTreeMap::new();
    if let Some(attacks)=attacks {for (e,a) in (&entities,&attacks).join(){let range=buffs.as_ref().map_or(a.range.v,|b|
        crate::runtime::UnitStats::from_refs(b,buildings.as_ref().is_some_and(|s|s.get(e).is_some())).final_attack_range(a.range.v,e));
        out.insert(crate::runtime::canonical_entity_id(e),checked_range(range).unwrap_or(Fixed64::ZERO));}}
    if let Some(state)=world.try_fetch::<crate::runtime::MobaMatch>(){out.extend(state.disclosed_npc_attack_ranges(world));}
    if world.has_value::<specs::storage::MaskedStorage<DisclosedAttackRange>>(){
        for (e,range) in (&entities,&world.read_storage::<DisclosedAttackRange>()).join(){out.insert(crate::runtime::canonical_entity_id(e),checked_range(range.0).unwrap_or(Fixed64::ZERO));}
    }
    out
}
/// [`resolved_attack_ranges`] of one unit at a time, without the map of all.
pub(crate) struct AttackRanges<'a> {
    attacks: Option<specs::ReadStorage<'a, TAttack>>,
    buildings: Option<specs::ReadStorage<'a, crate::runtime::IsBuilding>>,
    buffs: Option<specs::shred::Fetch<'a, crate::runtime::BuffStore>>,
    properties: Option<specs::ReadStorage<'a, crate::runtime::CProperty>>,
    bodies: Option<specs::ReadStorage<'a, crate::runtime::Unit>>,
    disclosed: Option<specs::ReadStorage<'a, DisclosedAttackRange>>,
}
impl<'a> AttackRanges<'a> {
    pub(crate) fn of(world: &'a specs::World) -> Self {
        fn storage<C: specs::Component>(world: &specs::World) -> Option<specs::ReadStorage<'_, C>> {
            world.has_value::<specs::storage::MaskedStorage<C>>().then(|| world.read_storage::<C>())
        }
        Self { attacks: storage(world), buildings: storage(world), buffs: world.try_fetch(), properties: storage(world),
            bodies: storage(world), disclosed: storage(world) }
    }
    /// `entity` is alive in the world this was made of.
    pub(crate) fn get(&self, entity: specs::Entity, npcs: Option<&crate::runtime::native::moba_match::DisclosedNpcs>) -> Option<Fixed64> {
        let (bodies, buffs) = (self.bodies.as_ref(), self.buffs.as_deref());
        let range = if let Some(range) = self.disclosed.as_ref().and_then(|rows| rows.get(entity)) { range.0 }
        else if let Some(range) = npcs.and_then(|npcs| npcs.attack_range(entity, bodies.and_then(|rows| rows.get(entity)), buffs,
            self.properties.as_ref().and_then(|rows| rows.get(entity)).is_some_and(|body| body.hp > Fixed64::ZERO))) { range }
        else {
            let attack = self.attacks.as_ref()?.get(entity)?;
            buffs.map_or(attack.range.v, |buffs| crate::runtime::UnitStats::from_refs(buffs,
                self.buildings.as_ref().is_some_and(|rows| rows.get(entity).is_some())).final_attack_range(attack.range.v, entity))
        };
        Some(checked_range(range).unwrap_or(Fixed64::ZERO))
    }
}
const MAX_DURATION_RAW: i64 = 86_400 * 1024;
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct AttackVisualState {
    pub sequence: u32,
    /// 0 idle, 1 windup, 2 recovery; no fabricated impact event.
    pub phase: u8,
    pub paused: bool,
    pub elapsed_raw: i64,
    pub duration_raw: i64,
    /// This attack crits (rolled at windup start); false while idle.
    pub critical: bool,
}
impl AttackVisualState {
    pub fn from_attack(attack: &TAttack) -> Self {
        let Some(timing) = attack.animation_timing else { return Self::default(); };
        let (windup, backswing) = (timing.windup, timing.backswing);
        let (phase, duration, elapsed) = match attack.attack_phase {
            AttackSequencePhase::Idle => return Self::default(),
            // A windup whose clock is past the impact never struck (the impact tick missed the strike branch:
            // hero_tick / tower_tick leave the phase and run the clock on to Ready). Shown as idle, not as a pose held
            // on the impact frame (B 2026-11-24, 巡檢: the frozen first attack after idle; damage and timing unchanged).
            AttackSequencePhase::Windup if attack.asd_count.raw() >= 0 => return Self::default(),
            AttackSequencePhase::Windup => (1, windup.raw(), i128::from(windup.raw()) + i128::from(attack.asd_count.raw())),
            AttackSequencePhase::Backswing => (2, backswing.raw(), i128::from(attack.asd_count.raw()) - i128::from(windup.raw())),
        };
        if !(1..=MAX_DURATION_RAW).contains(&duration) { return Self::default(); }
        Self { sequence: attack.attack_seq, phase, paused: timing.paused, elapsed_raw: elapsed.clamp(0, i128::from(duration)) as i64, duration_raw: duration, critical: timing.critical }
    }
    pub fn is_valid(self) -> bool {
        self.phase <= 2 && if self.phase == 0 { self == Self::default() }
        else { (1..=MAX_DURATION_RAW).contains(&self.duration_raw) && (0..=self.duration_raw).contains(&self.elapsed_raw) }
    }
    /// The state one step later when nothing but time happens. The team projector and the replica both
    /// run it, so an attack's progress is sent only where time alone does not explain it.
    pub fn advanced(self, delta_raw: i64) -> Self {
        if self.phase == 0 || self.paused || delta_raw <= 0 { return self; }
        let elapsed_raw = self.elapsed_raw.saturating_add(delta_raw);
        if elapsed_raw >= self.duration_raw { Self::default() } else { Self { elapsed_raw, ..self } }
    }
    /// [`Self::advanced`] on the encoded component, in place; malformed bytes stay as they are.
    pub fn advance_encoded(bytes: &mut Vec<u8>, delta_raw: i64) {
        // An idle unit, the usual one, is told by its phase byte alone.
        if delta_raw <= 0 || bytes.get(8).is_none_or(|phase| *phase == 0) { return; }
        if let Some(next) = Self::decode(bytes).and_then(|state| state.advanced(delta_raw).encode()) { *bytes = next; }
    }
    pub fn encode(self) -> Option<Vec<u8>> { self.bytes().map(|bytes| bytes.to_vec()) }

    pub fn bytes(self) -> Option<[u8; 27]> {
        if !self.is_valid() { return None; }
        let mut bytes = [0; 27];
        bytes[..4].copy_from_slice(b"AVS3");
        bytes[4..8].copy_from_slice(&self.sequence.to_le_bytes());
        bytes[8] = self.phase;
        bytes[9] = u8::from(self.paused);
        bytes[10..18].copy_from_slice(&self.elapsed_raw.to_le_bytes());
        bytes[18..26].copy_from_slice(&self.duration_raw.to_le_bytes());
        bytes[26] = u8::from(self.critical);
        Some(bytes)
    }
    pub fn decode(bytes: &[u8]) -> Option<Self> {
        if bytes.len() != 27 || &bytes[..4] != b"AVS3" || bytes[9] > 1 || bytes[26] > 1 { return None; }
        let state = Self { sequence:u32::from_le_bytes(bytes[4..8].try_into().ok()?),phase:bytes[8],
            paused: bytes[9] == 1, elapsed_raw:i64::from_le_bytes(bytes[10..18].try_into().ok()?),duration_raw:i64::from_le_bytes(bytes[18..26].try_into().ok()?),
            critical: bytes[26] == 1 };
        state.is_valid().then_some(state)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn time_alone_carries_an_attack_to_its_end() {
        let start = AttackVisualState { sequence: 4, phase: 2, paused: false, elapsed_raw: 90, duration_raw: 100, critical: true };
        assert_eq!(start.advanced(9), AttackVisualState { elapsed_raw: 99, ..start });
        assert_eq!(start.advanced(10), AttackVisualState::default());
        assert_eq!(start.advanced(0), start);
        let paused = AttackVisualState { paused: true, ..start };
        assert_eq!(paused.advanced(17), paused);
        let mut bytes = start.encode().unwrap();
        AttackVisualState::advance_encoded(&mut bytes, 9);
        assert_eq!(AttackVisualState::decode(&bytes), Some(start.advanced(9)));
        let mut malformed = vec![7u8; 12];
        AttackVisualState::advance_encoded(&mut malformed, 9);
        assert_eq!(malformed, vec![7u8; 12]);
    }
    use omoba_sim::Fixed64;
    #[test]
    fn public_range_closed_codec_read_only_component_and_lifecycle() {
        use specs::Builder;
        for raw in [0,1,256001,MAX_RANGE_RAW]{let r=Fixed64::from_raw(raw);let bytes=encode_range(r).unwrap();assert_eq!(bytes.len(),9);assert_eq!(decode_range(&bytes),Some(r));}
        for raw in [-1,MAX_RANGE_RAW+1,i64::MAX]{assert!(encode_range(Fixed64::from_raw(raw)).is_none());let mut bytes=vec![1];bytes.extend(raw.to_be_bytes());assert!(decode_range(&bytes).is_none());}
        for bytes in [vec![],vec![0;9],vec![1;8],vec![1;10]]{assert!(decode_range(&bytes).is_none());}
        let mut w=specs::World::new();w.register::<DisclosedAttackRange>();
        let e=w.create_entity().with(DisclosedAttackRange(Fixed64::from_i32(250))).build();assert!(!w.has_value::<specs::storage::MaskedStorage<TAttack>>());assert_eq!(resolved_attack_ranges(&w)[&crate::runtime::canonical_entity_id(e)],Fixed64::from_i32(250));
        w.write_storage::<DisclosedAttackRange>().get_mut(e).unwrap().0=Fixed64::from_raw(-1);assert_eq!(resolved_attack_ranges(&w)[&crate::runtime::canonical_entity_id(e)],Fixed64::ZERO);
        w.write_storage::<DisclosedAttackRange>().remove(e);assert!(resolved_attack_ranges(&w).is_empty());w.delete_entity(e).unwrap();assert!(resolved_attack_ranges(&w).is_empty());
    }
    #[test]
    fn attack_visual_state_resolved_timing_codec_and_clear() {
        let mut attack = TAttack::new(Fixed64::ONE, Fixed64::from_i32(8), Fixed64::ONE, Fixed64::ONE);
        attack.begin_attack_windup();
        assert_eq!(AttackVisualState::from_attack(&attack), AttackVisualState::default());
        attack.animation_timing = Some(crate::runtime::AttackAnimationTiming::new((Fixed64::from_raw(100), Fixed64::from_raw(200)), false));
        attack.asd_count = Fixed64::from_raw(-40);
        let windup = AttackVisualState::from_attack(&attack);
        assert_eq!((windup.phase,windup.elapsed_raw,windup.duration_raw),(1,60,100));
        // Past the impact with no strike: idle, never a full windup held on the impact frame.
        for raw in [0, 1, 100, 150] {
            let mut missed = attack.clone(); missed.asd_count = Fixed64::from_raw(raw);
            assert_eq!(AttackVisualState::from_attack(&missed), AttackVisualState::default(), "asd {raw}");
        }
        let mut last = attack.clone(); last.asd_count = Fixed64::from_raw(-1);
        assert_eq!(AttackVisualState::from_attack(&last).elapsed_raw, 99, "the windup's last tick still shows");
        assert_eq!(AttackVisualState::decode(&windup.encode().unwrap()),Some(windup));
        attack.animation_timing.as_mut().unwrap().paused = true;
        let paused = AttackVisualState::from_attack(&attack);
        assert!(paused.paused);
        assert_eq!(AttackVisualState::decode(&paused.encode().unwrap()), Some(paused));
        let mut malformed = paused.encode().unwrap(); malformed[9] = 2;
        assert!(AttackVisualState::decode(&malformed).is_none());
        let mut old = windup.encode().unwrap(); old[..4].copy_from_slice(b"AVS2");
        assert!(AttackVisualState::decode(&old).is_none());
        assert!(AttackVisualState::decode(&old[..26]).is_none(), "the AVS2 length is refused");
        let mut flag = windup.encode().unwrap(); flag[26] = 2;
        assert!(AttackVisualState::decode(&flag).is_none());
        // The windup's critical rides the timing into the state and over the wire.
        attack.animation_timing.as_mut().unwrap().critical = true;
        let critical = AttackVisualState::from_attack(&attack);
        assert!(critical.critical);
        assert_eq!(AttackVisualState::decode(&critical.encode().unwrap()), Some(critical));
        attack.animation_timing.as_mut().unwrap().critical = false;
        assert!(!serde_json::to_string(&attack).unwrap().contains("animation_timing"));
        attack.mark_attack_impact(); attack.asd_count = Fixed64::from_raw(150);
        let recovery = AttackVisualState::from_attack(&attack);
        assert_eq!((recovery.phase,recovery.elapsed_raw,recovery.duration_raw),(2,50,200));
        for state in [AttackVisualState {phase:3,..recovery},AttackVisualState {duration_raw:0,..recovery},
            AttackVisualState {elapsed_raw:201,..recovery},AttackVisualState {elapsed_raw:-1,..recovery},
            AttackVisualState {sequence:1,..Default::default()}] { assert!(state.encode().is_none()); }
        for bytes in [vec![], vec![0;25], windup.encode().unwrap()[..24].to_vec()] {assert!(AttackVisualState::decode(&bytes).is_none());}
        attack.clear_attack_sequence(); assert_eq!(AttackVisualState::from_attack(&attack),AttackVisualState::default());
    }
}
