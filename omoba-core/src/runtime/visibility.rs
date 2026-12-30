//! Two-wave selective visibility pipeline.
//!
//! Wave A commits ordered gameplay outputs. Wave B receives an immutable view
//! of State[T+1] and resolves each team independently (and in parallel).

use std::collections::{BTreeMap, BTreeSet, VecDeque};
use std::sync::Arc;

use omoba_sim::{Fixed64, Vec2};
use rayon::prelude::*;
use serde::Serialize;

use crate::runtime::native::comp::{
    IndexedVisionOccluders, LineOfSight, LosResult, RememberDisposition, ReplicationScopeKind,
    VisibilityOverrideKind, VisionOccluder,
};
use crate::runtime::expected_view::BaselineChange;
use crate::runtime::{OrderedFact, OrderedOutput, StableOutputError};
use specs::{Join, World, WorldExt};

pub const DEMO_RENDER_COMPONENT_SCHEMA_ID: u32 = 0x464f4701;
pub const DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID: u32 = 0x464f4702;
pub const DISCLOSED_DEMO_PATROL_COMPONENT_SCHEMA_ID: u32 = 0x464f4704;
pub const DISCLOSED_HERO_COMPONENT_SCHEMA_ID: u32 = 0x464f4705;
pub const DISCLOSED_ATTACK_COMPONENT_SCHEMA_ID: u32 = 0x464f4706;
pub const DISCLOSED_FACING_COMPONENT_SCHEMA_ID: u32 = 0x464f4707;
pub const DISCLOSED_TURN_SPEED_COMPONENT_SCHEMA_ID: u32 = 0x464f4708;
pub const DISCLOSED_COLLISION_RADIUS_COMPONENT_SCHEMA_ID: u32 = 0x464f4709;
pub const DISCLOSED_INVENTORY_COMPONENT_SCHEMA_ID: u32 = 0x464f470a;
pub const DISCLOSED_TOWER_COMPONENT_SCHEMA_ID: u32 = 0x464f470b;
pub const DISCLOSED_SCRIPT_UNIT_TAG_COMPONENT_SCHEMA_ID: u32 = 0x464f470c;
pub const DISCLOSED_GOLD_COMPONENT_SCHEMA_ID: u32 = 0x464f470d;
pub const DISCLOSED_ITEM_EFFECTS_COMPONENT_SCHEMA_ID: u32 = 0x464f470e;
/// Version 1: one signed Q10 incoming damage bonus, big endian.
pub const DISCLOSED_INCOMING_DAMAGE_COMPONENT_SCHEMA_ID: u32 = 0x464f470f;
/// Version 1: role (1 tower, 2 base), current damage admission (0 or 1).
pub const DISCLOSED_STRUCTURE_COMPONENT_SCHEMA_ID: u32 = 0x464f4710;
/// Version 1 combat relation. 0x464f4703 stays unallocated. 0x464f4711 and
/// 0x464f4712 are visual schemas. Eight bytes: version, faction discriminant,
/// big-endian team id, attackable, alive. Absence is unknown, not team 0.
pub const DISCLOSED_COMBAT_RELATION_COMPONENT_SCHEMA_ID: u32 = 0x464f4713;
pub const DISCLOSED_COMBAT_RELATION_VERSION: u8 = 1;
/// Version 1 disclosed ward body: catalog, generation, direct policy, automatic
/// policy. Not a unit, and not private owner charge state.
pub const DISCLOSED_WARD_BODY_COMPONENT_SCHEMA_ID: u32 = 0x464f4714;

/// Presentation template identity only. Does not bind or execute a script.
/// Version, ASCII byte length, then a bounded author-defined template name.
pub const DISCLOSED_PRESENTATION_IDENTITY_SCHEMA_ID: u32 = 0x464f4715;

/// Version 1, then 1 when the opposing team currently has the unit disclosed (v3 `is_visible_to`
/// of an own unit and an enemy, E312). Kept only for the unit's own team (`team_safe_components`):
/// the opposing team learns nothing it does not already see.
pub const DISCLOSED_ENEMY_SIGHT_COMPONENT_SCHEMA_ID: u32 = 0x464f4719;

pub fn encode_disclosed_enemy_sight(seen: bool) -> Vec<u8> { vec![1, u8::from(seen)] }

/// Version 1, then the unit's public targeting states (E460): every team that sees the unit sees
/// them (原作 magic immunity, unselectable and invulnerable all show on the unit), so a bot does not
/// aim a unit cast the authority refuses. Absent when the unit has none of them.
pub const DISCLOSED_TARGET_STATE_COMPONENT_SCHEMA_ID: u32 = 0x464f471b;
pub const TARGET_STATE_MAGIC_IMMUNE: u8 = 1;
pub const TARGET_STATE_UNSELECTABLE: u8 = 2;
pub const TARGET_STATE_INVULNERABLE: u8 = 4;

pub fn encode_disclosed_target_state(states: u8) -> Option<Vec<u8>> { (1..=7).contains(&states).then(|| vec![1, states]) }

pub fn decode_disclosed_target_state(bytes: &[u8]) -> Option<u8> {
    match bytes { [1, states] if (1..=7).contains(states) => Some(*states), _ => None }
}

/// The unit's targeting states from the authority's BuffStore (dispatch's own predicates).
pub fn target_states(buffs: &crate::runtime::BuffStore, entity: specs::Entity) -> u8 {
    let mut states = 0;
    if crate::runtime::native::magic_immunity::is_magic_immune(buffs, entity) { states |= TARGET_STATE_MAGIC_IMMUNE; }
    if crate::runtime::native::rules::vocab::unselectable(buffs, entity) { states |= TARGET_STATE_UNSELECTABLE; }
    if crate::runtime::native::rules::vocab::invulnerable(buffs, entity) { states |= TARGET_STATE_INVULNERABLE; }
    states
}

/// Version 1, then the damage the unit's shields still take off, in raw Fixed64 (little endian).
/// Every team that sees the unit sees it, as its hp (使用者 wants the LoL bars, which show both
/// teams' shields). Absent when it has none.
pub const DISCLOSED_SHIELD_COMPONENT_SCHEMA_ID: u32 = 0x464f471d;

pub fn encode_disclosed_shield(remaining: Fixed64) -> Option<Vec<u8>> {
    (remaining > Fixed64::ZERO).then(|| [&[1u8][..], &remaining.raw().to_le_bytes()].concat())
}

pub fn decode_disclosed_shield(bytes: &[u8]) -> Option<Fixed64> {
    let (version, raw) = bytes.split_first()?;
    let raw = i64::from_le_bytes(raw.try_into().ok()?);
    (*version == 1 && raw > 0).then(|| Fixed64::from_raw(raw))
}

pub fn decode_disclosed_enemy_sight(bytes: &[u8]) -> Option<bool> {
    match bytes { [1, 0] => Some(false), [1, 1] => Some(true), _ => None }
}

/// Authority: the team-owned units the opposing team has disclosed after the latest Wave B
/// (`settle_enemy_sight`). Read by scripts through the disclosed component on both sides.
#[derive(Default)]
pub struct EnemySight(pub BTreeSet<u64>);

/// The other replica team of a team-owned unit; None for neutrals and unknown teams.
pub fn opposing_team(team: u32) -> Option<u32> {
    crate::runtime::SUPPORTED_REPLICA_TEAMS.contains(&team).then(|| {
        crate::runtime::SUPPORTED_REPLICA_TEAMS.into_iter().find(|other| *other != team)
    }).flatten()
}

/// Replaces one component of a committed baseline in place, keeping the framing order.
fn replace_disclosed_component(baseline: &[u8], schema: u32, value: &[u8]) -> Option<Vec<u8>> {
    let count = u32::from_be_bytes(baseline.get(..4)?.try_into().ok()?) as usize;
    let mut rows = Vec::with_capacity(count);
    let mut cursor = 4usize;
    for _ in 0..count {
        let id = u32::from_be_bytes(baseline.get(cursor..cursor + 4)?.try_into().ok()?);
        let len = u32::from_be_bytes(baseline.get(cursor + 4..cursor + 8)?.try_into().ok()?) as usize;
        let bytes = baseline.get(cursor + 8..cursor + 8 + len)?;
        cursor += 8 + len;
        rows.push((id, if id == schema { value.to_vec() } else { bytes.to_vec() }));
    }
    (cursor == baseline.len() && rows.iter().any(|(id, _)| *id == schema)).then(|| encode_disclosed_baseline(&rows))
}

fn disclosed_presentation_id(id: &str) -> bool {
    !id.is_empty() && id.len() <= 96 && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_')
}

pub fn encode_disclosed_presentation_identity(id: &str) -> Option<Vec<u8>> {
    if !disclosed_presentation_id(id) { return None; }
    let mut bytes = vec![1, id.len() as u8];
    bytes.extend_from_slice(id.as_bytes());
    Some(bytes)
}

pub fn decode_disclosed_presentation_identity(bytes: &[u8]) -> Option<&str> {
    if bytes.len() < 3 || bytes[0] != 1 || usize::from(bytes[1]) + 2 != bytes.len() {
        return None;
    }
    let id = std::str::from_utf8(&bytes[2..]).ok()?;
    encode_disclosed_presentation_identity(id)?;
    Some(id)
}

/// Disclosed faction/team/attackability. This is not owner identity and not a
/// minimap team. `faction_kind` is 1 Player, 2 Enemy, 3 Neutral, 4 Ally,
/// 5 HostileNeutral.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct DisclosedCombatRelation {
    pub faction_kind: u8,
    pub team_id: i32,
    pub attackable: bool,
    pub alive: bool,
}

pub fn faction_kind_discriminant(kind: &crate::runtime::FactionType) -> Option<u8> {
    Some(match kind {
        crate::runtime::FactionType::Player => 1,
        crate::runtime::FactionType::Enemy => 2,
        crate::runtime::FactionType::Neutral => 3,
        crate::runtime::FactionType::Ally => 4,
        crate::runtime::FactionType::HostileNeutral => 5,
    })
}

pub fn faction_from_disclosed_kind(kind: u8, team_id: i32) -> Option<crate::runtime::Faction> {
    let faction_id = match kind {
        1 => crate::runtime::FactionType::Player,
        2 => crate::runtime::FactionType::Enemy,
        3 => crate::runtime::FactionType::Neutral,
        4 => crate::runtime::FactionType::Ally,
        5 => crate::runtime::FactionType::HostileNeutral,
        _ => return None,
    };
    Some(crate::runtime::Faction::new(faction_id, team_id))
}

/// Attackable only while the body is alive, a published structure admits
/// damage when that byte exists, and a jungle camp is not returning.
pub fn disclosed_attackable(alive: bool, structure_admission: Option<bool>, jungle_returning: bool) -> bool {
    alive && structure_admission.unwrap_or(true) && !jungle_returning
}

pub fn encode_disclosed_combat_relation(relation: DisclosedCombatRelation) -> Option<Vec<u8>> {
    combat_relation_bytes(relation).map(|bytes| bytes.to_vec())
}

fn combat_relation_bytes(relation: DisclosedCombatRelation) -> Option<[u8; 8]> {
    if !matches!(relation.faction_kind, 1..=5) || (relation.attackable && !relation.alive) {
        return None;
    }
    let [a, b, c, d] = relation.team_id.to_be_bytes();
    Some([DISCLOSED_COMBAT_RELATION_VERSION, relation.faction_kind, a, b, c, d, u8::from(relation.attackable), u8::from(relation.alive)])
}

pub fn decode_disclosed_combat_relation(bytes: &[u8]) -> Option<DisclosedCombatRelation> {
    if bytes.len() != 8 || bytes[0] != DISCLOSED_COMBAT_RELATION_VERSION || !matches!(bytes[1], 1..=5) {
        return None;
    }
    if bytes[6] > 1 || bytes[7] > 1 { return None; }
    let attackable = bytes[6] == 1;
    let alive = bytes[7] == 1;
    if attackable && !alive { return None; }
    Some(DisclosedCombatRelation {
        faction_kind: bytes[1],
        team_id: i32::from_be_bytes(bytes[2..6].try_into().ok()?),
        attackable,
        alive,
    })
}

/// Presentation admission. Native entity id 0 is a different namespace and is
/// not a render id. A missing, malformed, dead, or non-hostile row refuses.
/// The lowest owned living hero with a valid combat component is the source.
pub fn disclosed_attack_target_admitted(
    entities: &[(u64, &BTreeMap<u32, Vec<u8>>)],
    source_player_id: u32,
    target_render_id: u64,
) -> bool {
    if source_player_id == 0 || target_render_id == 0 { return false; }
    let mut source: Option<(u64, DisclosedCombatRelation, bool)> = None;
    for (render_id, components) in entities {
        let Some((render, combat, hp_positive)) = disclosed_relation_row(components) else { continue };
        if render.kind != 1 || render.owner_player_id != source_player_id { continue; }
        let replace = source.as_ref().map(|(current, _, _)| render_id < current).unwrap_or(true);
        if replace { source = Some((*render_id, combat, hp_positive)); }
    }
    let Some((_, source_combat, source_hp)) = source else { return false; };
    if !source_combat.alive || !source_hp { return false; }
    let Some(source_faction) = faction_from_disclosed_kind(source_combat.faction_kind, source_combat.team_id) else {
        return false;
    };
    let Some((_, target_components)) = entities.iter().find(|(render_id, _)| *render_id == target_render_id) else {
        return false;
    };
    let Some((_, target_combat, target_hp)) = disclosed_relation_row(target_components) else { return false; };
    if !target_combat.alive || !target_combat.attackable || !target_hp { return false; }
    if let Some(bytes) = target_components.get(&DISCLOSED_WARD_BODY_COMPONENT_SCHEMA_ID) {
        let Some(body) = crate::runtime::ward_transport::decode_disclosed_ward_body(bytes) else {
            return false;
        };
        if !crate::runtime::ward_transport::disclosed_direct_attack_allowed(body.direct_attack) {
            return false;
        }
    }
    faction_from_disclosed_kind(target_combat.faction_kind, target_combat.team_id)
        .is_some_and(|target_faction| source_faction.is_hostile_to(&target_faction))
}

fn disclosed_relation_row(components: &BTreeMap<u32, Vec<u8>>) -> Option<(DemoRenderState, DisclosedCombatRelation, bool)> {
    let render = decode_demo_render_state(components.get(&DEMO_RENDER_COMPONENT_SCHEMA_ID)?)?;
    let combat = decode_disclosed_combat_relation(components.get(&DISCLOSED_COMBAT_RELATION_COMPONENT_SCHEMA_ID)?)?;
    let hp_positive = components.get(&DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID)
        .and_then(|bytes| decode_disclosed_health(bytes))
        .is_some_and(|(hp, _)| hp > 0);
    Some((render, combat, hp_positive))
}

pub fn decode_disclosed_structure(bytes: &[u8]) -> Option<(u8,bool)> {
    if bytes.len()!=2 || !matches!(bytes[0],1|2) || bytes[1]>1 {return None;}
    Some((bytes[0],bytes[1]==1))
}

pub(crate) fn decode_disclosed_incoming_damage(bytes: &[u8]) -> Option<Fixed64> {
    let raw = i64::from_be_bytes(bytes.try_into().ok()?);
    raw.checked_add(Fixed64::ONE.raw())?;
    Some(Fixed64::from_raw(raw))
}

pub(crate) fn canonical_disclosed_json<T: Serialize>(value: &T) -> Vec<u8> {
    let value = serde_json::to_value(value).expect("safe disclosed component");
    // About 160 components each tick. Without serde_json's `preserve_order` a Map already iterates
    // in key order, so rebuilding every object changes no byte (E653).
    let value = if json_maps_keep_keys_sorted() { value } else { sort_disclosed_objects(value) };
    serde_json::to_vec(&value).expect("safe disclosed component")
}

/// Whether a serde_json Map iterates in key order in this build (no `preserve_order` feature).
fn json_maps_keep_keys_sorted() -> bool {
    static SORTED: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *SORTED.get_or_init(|| {
        let mut probe = serde_json::Map::new();
        probe.insert("b".to_owned(), serde_json::Value::Null);
        probe.insert("a".to_owned(), serde_json::Value::Null);
        probe.keys().next().is_some_and(|first| first == "a")
    })
}

fn sort_disclosed_objects(value: serde_json::Value) -> serde_json::Value {
    match value {
        serde_json::Value::Array(values) => {
            serde_json::Value::Array(values.into_iter().map(sort_disclosed_objects).collect())
        }
        serde_json::Value::Object(values) => {
            let mut entries: Vec<_> = values.into_iter().collect();
            entries.sort_by(|left, right| left.0.cmp(&right.0));
            let mut sorted = serde_json::Map::new();
            for (key, value) in entries {
                sorted.insert(key, sort_disclosed_objects(value));
            }
            serde_json::Value::Object(sorted)
        }
        scalar => scalar,
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct DemoRenderState {
    pub x_raw: i64,
    pub y_raw: i64,
    pub team_id: u32,
    /// Presentation category: 1 hero, 2 unit/creep, 3 neutral unit, 4 summon. Unknown values stay generic.
    pub kind: u8,
    pub owner_player_id: u32,
}

pub fn encode_demo_render_state(state: DemoRenderState) -> Vec<u8> { demo_render_bytes(state).to_vec() }

fn demo_render_bytes(state: DemoRenderState) -> [u8; 25] {
    let mut bytes = [0; 25];
    bytes[..8].copy_from_slice(&state.x_raw.to_be_bytes());
    bytes[8..16].copy_from_slice(&state.y_raw.to_be_bytes());
    bytes[16..20].copy_from_slice(&state.team_id.to_be_bytes());
    bytes[20] = state.kind;
    bytes[21..].copy_from_slice(&state.owner_player_id.to_be_bytes());
    bytes
}

pub fn decode_demo_render_state(bytes: &[u8]) -> Option<DemoRenderState> {
    if bytes.len() != 25 {
        return None;
    }
    Some(DemoRenderState {
        x_raw: i64::from_be_bytes(bytes[0..8].try_into().ok()?),
        y_raw: i64::from_be_bytes(bytes[8..16].try_into().ok()?),
        team_id: u32::from_be_bytes(bytes[16..20].try_into().ok()?),
        kind: bytes[20],
        owner_player_id: u32::from_be_bytes(bytes[21..25].try_into().ok()?),
    })
}

pub(crate) fn encode_disclosed_baseline(components: &[(u32, Vec<u8>)]) -> Vec<u8> {
    let mut bytes = Vec::with_capacity(4 + components.iter().map(|(_, value)| 8 + value.len()).sum::<usize>());
    bytes.extend_from_slice(&(components.len() as u32).to_be_bytes());
    for (schema_id, value) in components {
        bytes.extend_from_slice(&schema_id.to_be_bytes());
        bytes.extend_from_slice(&(value.len() as u32).to_be_bytes());
        bytes.extend_from_slice(value);
    }
    bytes
}

/// The components of a baseline in their framing order; ends at the first malformed one.
pub(crate) fn disclosed_slices(baseline: &[u8]) -> impl Iterator<Item = (u32, &[u8])> {
    let count = baseline.get(..4).map_or(0, |count| u32::from_be_bytes(count.try_into().unwrap()));
    let mut rest = baseline.get(4..).unwrap_or_default();
    (0..count).map_while(move |_| {
        let schema = u32::from_be_bytes(rest.get(..4)?.try_into().unwrap());
        let len = u32::from_be_bytes(rest.get(4..8)?.try_into().unwrap()) as usize;
        let bytes = rest.get(8..8 + len)?;
        rest = &rest[8 + len..];
        Some((schema, bytes))
    })
}

/// One component of a baseline this process wrote itself (the authority's own committed bytes).
pub(crate) fn own_component(baseline: &[u8], schema: u32) -> Option<&[u8]> {
    disclosed_slices(baseline).find(|row| row.0 == schema).map(|row| row.1)
}

/// Borrowed, bounded decoder for the committed baseline component framing.
/// Validate the entire frame before any caller uses a partial component.
pub fn disclosed_component<'a>(baseline: &'a [u8], schema: u32) -> Option<&'a [u8]> {
    decode_disclosed_components(baseline)?.remove(&schema)
}

pub(crate) fn decode_disclosed_components(bytes: &[u8]) -> Option<BTreeMap<u32, &[u8]>> {
    let count = u32::from_be_bytes(bytes.get(..4)?.try_into().ok()?) as usize;
    let mut rest = bytes.get(4..)?;
    if count > rest.len() / 8 { return None; }
    let mut result = BTreeMap::new();
    for _ in 0..count {
        let schema = u32::from_be_bytes(rest.get(..4)?.try_into().ok()?);
        let len = u32::from_be_bytes(rest.get(4..8)?.try_into().ok()?) as usize;
        rest = rest.get(8..)?;
        let value = rest.get(..len)?;
        if result.insert(schema,value).is_some() { return None; }
        rest = rest.get(len..)?;
    }
    rest.is_empty().then_some(result)
}

pub fn decode_disclosed_health(bytes: &[u8]) -> Option<(i64,i64)> {
    if bytes.len() != 40 { return None; }
    let hp = i64::from_be_bytes(bytes[..8].try_into().ok()?);
    let max_hp = i64::from_be_bytes(bytes[8..16].try_into().ok()?);
    (hp >= 0 && max_hp > 0 && hp <= max_hp).then_some((hp,max_hp))
}

pub fn encode_disclosed_property(property: &crate::runtime::CProperty) -> Vec<u8> { property_bytes(property).to_vec() }

fn property_bytes(property: &crate::runtime::CProperty) -> [u8; 40] {
    let mut bytes = [0; 40];
    for (place, value) in bytes.chunks_exact_mut(8).zip([property.hp, property.mhp, property.msd, property.def_physic, property.def_magic]) {
        place.copy_from_slice(&value.raw().to_be_bytes());
    }
    bytes
}

pub fn encode_disclosed_demo_patrol(patrol: &crate::runtime::DemoPatrol) -> Vec<u8> {
    let mut bytes = Vec::with_capacity(45);
    bytes.extend_from_slice(&patrol.stable_index.to_be_bytes());
    bytes.extend_from_slice(&patrol.endpoint_a.x.raw().to_be_bytes());
    bytes.extend_from_slice(&patrol.endpoint_a.y.raw().to_be_bytes());
    bytes.extend_from_slice(&patrol.endpoint_b.x.raw().to_be_bytes());
    bytes.extend_from_slice(&patrol.endpoint_b.y.raw().to_be_bytes());
    bytes.push(u8::from(patrol.target_b));
    bytes.extend_from_slice(&patrol.speed_per_tick.raw().to_be_bytes());
    bytes
}

/// A unit's committed, allowlisted component bytes. A tick that leaves them the same hands the same
/// allocation on.
pub type Baseline = Arc<[u8]>;

/// Every unit's baseline, by canonical id.
#[derive(Clone, Debug, Default)]
pub struct DisclosedBaselines {
    rows: Vec<(u64, Baseline)>,
    /// The owner team of each row in the view it came from.
    owners: Vec<Option<u32>>,
}

impl DisclosedBaselines {
    fn at(&self, canonical: u64) -> Result<usize, usize> { self.rows.binary_search_by_key(&canonical, |row| row.0) }
    /// `at`, tried first about where it is when few units before it came or went.
    pub(crate) fn at_about(&self, place: usize, canonical: u64) -> Option<usize> {
        (place..self.rows.len().min(place.saturating_add(4))).find(|at| self.rows[*at].0 == canonical).or_else(|| self.at(canonical).ok())
    }
    pub(crate) fn nth(&self, at: usize) -> &Baseline { &self.rows[at].1 }
    pub fn get(&self, canonical: &u64) -> Option<&Baseline> { self.at(*canonical).ok().map(|at| &self.rows[at].1) }
    pub fn insert(&mut self, canonical: u64, baseline: impl Into<Baseline>) {
        match self.at(canonical) {
            Ok(at) => self.rows[at].1 = baseline.into(),
            Err(at) => {
                self.rows.insert(at, (canonical, baseline.into()));
                self.owners.insert(at, None);
            }
        }
    }
}

impl<B: Into<Baseline>> FromIterator<(u64, B)> for DisclosedBaselines {
    fn from_iter<I: IntoIterator<Item = (u64, B)>>(rows: I) -> Self {
        let mut rows: Vec<_> = rows.into_iter().map(|(canonical, baseline)| (canonical, baseline.into())).collect();
        rows.sort_by_key(|row| row.0);
        Self { owners: vec![None; rows.len()], rows }
    }
}

/// What one Wave B changed in the baselines, so the projectors look at nothing else.
#[derive(Clone, Debug, Default)]
pub struct BaselineChanges {
    /// Counts the Wave Bs: a projector that missed one looks at every unit.
    pub serial: u64,
    /// Units whose bytes are not those of the Wave B before, with those (None: a new unit) and what
    /// differs. Ascending.
    pub units: Vec<(u64, Option<Baseline>, crate::runtime::expected_view::BaselineChange)>,
    /// A unit that was there before belongs to another team now.
    pub owners: bool,
    /// Units that carry runtime facts now (runtime_fact_state). Ascending.
    pub with_facts: Vec<u64>,
}

#[derive(Clone, Debug)]
pub struct CommittedEntityView {
    pub canonical_id: u64,
    pub team: u32,
    pub position: Vec2,
    pub scope: ReplicationScopeKind,
    pub owner_team: Option<u32>,
    pub stealth_level: u16,
    pub overrides: Vec<CommittedVisibilityOverride>,
    pub remember: RememberDisposition,
    /// Fresh authoritative, already allowlisted component baseline.
    pub disclosed_baseline: Baseline,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct CommittedVisibilityOverride {
    pub team: Option<u32>,
    pub kind: VisibilityOverrideKind,
    pub priority: i16,
    pub stable_rule_id: u64,
}

/// The sight a [`PROVIDES_VISION`](crate::runtime::native::ability_runtime::PROVIDES_VISION) carrier
/// gives the other teams: the carrier itself (any position within it), not the area around it.
pub const PROVIDED_VISION_RADIUS: Fixed64 = Fixed64::from_raw(1024);

#[derive(Clone, Copy, Debug)]
pub struct CommittedVisionSource {
    pub canonical_id: u64,
    pub team: u32,
    pub position: Vec2,
    pub radius: Fixed64,
    pub detection_level: u16,
    /// Sight over terrain (v3 `reveal.ignore_terrain`, 原作 flying vision): trees and cliffs do not
    /// block it; brush still does.
    pub ignores_terrain: bool,
    /// Sees ground higher than its own (HighGround): flyers, reveal zones and provided vision.
    pub sees_high_ground: bool,
}

/// Immutable, stable-sorted Wave B copy of the validated map occluder.
pub type CommittedVisionOccluder = VisionOccluder;
/// The committed occluder list with its broad phase (E187 §5.5: the nobu map's trees).
pub type CommittedVisionOccluders = IndexedVisionOccluders;

#[derive(Clone, Debug)]
pub struct WaveBReadView {
    pub tick: u64,
    pub entities: Arc<Vec<CommittedEntityView>>,
    pub vision_sources: Arc<[CommittedVisionSource]>,
    pub vision_occluders: CommittedVisionOccluders,
    pub brush_regions: crate::runtime::brush_vision::BrushVisionRegions,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum VisibilityTransition {
    Reveal {
        canonical_id: u64,
        effective_tick: u64,
        baseline: Vec<u8>,
    },
    Hide {
        canonical_id: u64,
        effective_tick: u64,
        disposition: RememberDisposition,
        /// The unit is gone from the world (a creep died in sight), not only out of sight.
        removed: bool,
    },
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
struct VisibilityCandidate {
    desired_visible: bool,
    effective_tick: u64,
}

#[derive(Clone, Debug, Default)]
pub struct TeamVisibilityIndex {
    pub current: BTreeSet<u64>,
    candidates: BTreeMap<u64, VisibilityCandidate>,
}

/// One tick's committed visible set. Entries never change after `push`, so
/// snapshots and runtime clones share them instead of deep-copying 512 sets.
pub type SharedVisibleSet = Arc<BTreeSet<u64>>;

#[derive(Clone, Debug)]
pub struct VisibilityHistoryEntry {
    pub tick: u64,
    pub visible: SharedVisibleSet,
}

#[derive(Clone, Debug)]
pub struct TeamVisibilityHistory {
    capacity: usize,
    entries: VecDeque<VisibilityHistoryEntry>,
}

impl TeamVisibilityHistory {
    pub fn new(capacity: usize) -> Self {
        Self {
            capacity: capacity.max(1),
            entries: VecDeque::new(),
        }
    }
    pub fn push(&mut self, tick: u64, visible: &BTreeSet<u64>) {
        // Most ticks see what the last one saw: they share its set.
        let visible = self.entries.back().map(|last| &last.visible).filter(|last| ***last == *visible).cloned()
            .unwrap_or_else(|| Arc::new(visible.clone()));
        self.entries.push_back(VisibilityHistoryEntry { tick, visible });
        while self.entries.len() > self.capacity {
            self.entries.pop_front();
        }
    }
    pub fn was_visible(&self, tick: u64, entity: u64) -> bool {
        self.entries
            .iter()
            .rev()
            .find(|entry| entry.tick <= tick)
            .is_some_and(|entry| entry.visible.contains(&entity))
    }
    /// Brings an earlier [`Self::snapshot`] up to date.
    pub(crate) fn update(&self, snapshot: &mut BTreeMap<u64, SharedVisibleSet>) {
        let known = snapshot.last_key_value().map(|(tick, _)| *tick);
        let (Some(first), Some(from)) = (self.entries.front(), known.and_then(|known| self.entries.iter().rposition(|entry| entry.tick == known))) else {
            *snapshot = self.snapshot();
            return;
        };
        for entry in self.entries.range(from..) { snapshot.insert(entry.tick, entry.visible.clone()); }
        while snapshot.first_key_value().is_some_and(|(tick, _)| *tick < first.tick) { snapshot.pop_first(); }
    }
    pub fn snapshot(&self) -> BTreeMap<u64, SharedVisibleSet> {
        self.entries
            .iter()
            .map(|entry| (entry.tick, entry.visible.clone()))
            .collect()
    }
}

/// One team's sight sources by place, the nearest asked first: most units stand next to the source
/// that sees them. Which source answers never shows, only whether one does.
pub(crate) struct TeamSight {
    sources: Arc<[CommittedVisionSource]>,
    near: Vec<usize>,
    grid: crate::runtime::native::spatial_grid::PointGrid,
    reach_raw: i64,
    wide: Vec<usize>,
}

impl TeamSight {
    const WIDE: Fixed64 = Fixed64::from_i32(2600);
    const SLACK_RAW: i64 = 64;

    pub(crate) fn new(sources: &Arc<[CommittedVisionSource]>, team: u32) -> Arc<Self> {
        // Wave B and fog can run on different workers. Keep just the latest immutable
        // source allocation per supported team. Concurrent matches may evict, never alias.
        use std::sync::Mutex;
        static CACHE: [Mutex<Option<Arc<TeamSight>>>; crate::runtime::SUPPORTED_REPLICA_TEAMS.len()] =
            [const { Mutex::new(None) }; crate::runtime::SUPPORTED_REPLICA_TEAMS.len()];
        let slot = crate::runtime::SUPPORTED_REPLICA_TEAMS.iter().position(|id| *id == team).map(|i| &CACHE[i]);
        if let Some(slot) = slot {
            if let Ok(entry) = slot.try_lock() {
                if let Some(hit) = entry.as_ref().filter(|old| Arc::ptr_eq(&old.sources, sources)) {
                    return Arc::clone(hit);
                }
            }
        }
        let (mut near, mut wide, mut points) = (Vec::new(), Vec::new(), Vec::new());
        let mut reach_raw = 0;
        for (i, source) in sources.iter().enumerate().filter(|(_, source)| source.team == team) {
            if source.radius > Self::WIDE {
                wide.push(i);
            } else {
                near.push(i);
                points.push(source.position);
                reach_raw = reach_raw.max(source.radius.raw());
            }
        }
        let sight = Arc::new(Self {
            sources: Arc::clone(sources), near, wide, reach_raw: reach_raw + Self::SLACK_RAW,
            grid: crate::runtime::native::spatial_grid::PointGrid::new(&points),
        });
        if let Some(slot) = slot {
            if let Ok(mut entry) = slot.try_lock() { *entry = Some(Arc::clone(&sight)); }
        }
        sight
    }
    /// Whether `sees` holds for a source; `sees` must refuse whatever lies beyond its radius.
    pub(crate) fn any(&self, at: Vec2, sees: impl Fn(&CommittedVisionSource) -> bool) -> bool {
        let found = std::cell::Cell::new(false);
        self.grid.each_outward(at, self.reach_raw, |item| if !found.get() && sees(&self.sources[self.near[item as usize]]) { found.set(true); }, |_| !found.get());
        found.get() || self.wide.iter().any(|&i| sees(&self.sources[i]))
    }
}

#[derive(Clone, Debug)]
pub struct TeamVisibilityState {
    pub team: u32,
    pub index: TeamVisibilityIndex,
    pub history: TeamVisibilityHistory,
    last_remember: BTreeMap<u64, RememberDisposition>,
    /// Entities this team's vision actually covers at the latest wave B,
    /// before input grace. Gameplay input admission may target only these.
    pub sighted: BTreeSet<u64>,
    /// Targets of this tick's admitted inputs. A currently disclosed target
    /// stays disclosed for this frame so the team's replica can resolve the
    /// same input the authority executed; it never chains (admission needs
    /// `sighted`, which grace does not extend). The unit targets of this
    /// team's pending windups join it every frame (E294): the windup was judged
    /// against a disclosed target when it began, and the team's replica must see
    /// that target alive or dead exactly as the authority does until it releases.
    pub input_grace: BTreeSet<u64>,
    /// Units grace keeps disclosed this frame though they left the world during the step.
    pub deleted_in_grace: Vec<u64>,
    // Still held for action execution, without a current grant for its pose.
    pub(crate) held_without_sight: Vec<u64>,
    #[cfg(test)]
    pub(crate) witness_worker_count: usize,
    #[cfg(test)]
    pub(crate) witness_thread: Option<std::thread::ThreadId>,
}

impl TeamVisibilityState {
    pub fn new(team: u32, history_capacity: usize) -> Self {
        Self {
            team,
            index: TeamVisibilityIndex::default(),
            history: TeamVisibilityHistory::new(history_capacity),
            last_remember: BTreeMap::new(),
            sighted: BTreeSet::new(),
            input_grace: BTreeSet::new(),
            deleted_in_grace: Vec::new(),
            held_without_sight: Vec::new(),
            #[cfg(test)]
            witness_worker_count: 0,
            #[cfg(test)]
            witness_thread: None,
        }
    }

    pub fn resolve(
        &mut self,
        view: &WaveBReadView,
        transition_delay_ticks: u64,
    ) -> Vec<VisibilityTransition> {
        let sight = TeamSight::new(&view.vision_sources, self.team);
        let team = self.team;
        let sees = |entity: &CommittedEntityView| entity_grant(entity, team).unwrap_or_else(|| sight.any(entity.position, |source|
            source_sees(source, entity, team, &view.vision_occluders, &view.brush_regions)));
        // Each answer reads the view alone.
        let sighted: Vec<bool> = view.entities.par_iter().with_min_len(64).map(sees).collect();
        let mut transitions = Vec::new();
        let visible_ids = || view.entities.iter().zip(&sighted).filter(|(_, seen)| **seen).map(|(entity, _)| entity.canonical_id);
        // Compare actual sight before applying grace. Stable teams keep their tree.
        if !self.sighted.iter().copied().eq(visible_ids()) {
            self.sighted = visible_ids().collect();
        }
        let grace = std::mem::take(&mut self.input_grace);
        debug_assert!(view.entities.windows(2).all(|pair| pair[0].canonical_id < pair[1].canonical_id));
        // The disclosed units in step with the view's, both ascending.
        let mut disclosed = vec![false; view.entities.len()];
        let mut absent = Vec::new();
        self.deleted_in_grace.clear();
        self.held_without_sight.clear();
        let mut at = 0;
        for canonical_id in &self.index.current {
            while view.entities.get(at).is_some_and(|entity| entity.canonical_id < *canonical_id) { at += 1; }
            if view.entities.get(at).is_some_and(|entity| entity.canonical_id == *canonical_id) { disclosed[at] = true; }
            else if grace.contains(canonical_id) { self.deleted_in_grace.push(*canonical_id); }
            else { absent.push(*canonical_id); }
        }
        // Deleted/generation-replaced entities no longer occur in the view loop.
        // Retire only a previously disclosed identity, using its existing memory
        // policy; absence must not disclose a hidden death or hidden coordinates.
        // A target of this tick's admitted input that was deleted during the
        // step (it died) stays disclosed for this one frame, like a target that
        // left sight: the team's replica still holds it when it executes the
        // same input, and it retires on the next resolve (E175).
        for canonical_id in absent {
            self.index.current.remove(&canonical_id);
            self.index.candidates.remove(&canonical_id);
            transitions.push(VisibilityTransition::Hide {
                canonical_id,
                effective_tick: view.tick,
                disposition: self
                    .last_remember
                    .remove(&canonical_id)
                    .unwrap_or(RememberDisposition::Forget),
                removed: true,
            });
        }
        for ((entity, sighted), current) in view.entities.iter().zip(sighted).zip(disclosed) {
            let desired = sighted || (current && grace.contains(&entity.canonical_id));
            if current && !sighted { self.held_without_sight.push(entity.canonical_id); }
            if desired == current {
                if !self.index.candidates.is_empty() { self.index.candidates.remove(&entity.canonical_id); }
                continue;
            }
            let effective_tick = view.tick.saturating_add(transition_delay_ticks);
            let candidate =
                self.index
                    .candidates
                    .entry(entity.canonical_id)
                    .or_insert(VisibilityCandidate {
                        desired_visible: desired,
                        effective_tick,
                    });
            if candidate.desired_visible != desired {
                *candidate = VisibilityCandidate {
                    desired_visible: desired,
                    effective_tick,
                };
            }
            if view.tick < candidate.effective_tick {
                continue;
            }
            if desired {
                self.index.current.insert(entity.canonical_id);
                self.last_remember
                    .insert(entity.canonical_id, entity.remember);
                transitions.push(VisibilityTransition::Reveal {
                    canonical_id: entity.canonical_id,
                    effective_tick: view.tick,
                    baseline: entity.disclosed_baseline.to_vec(),
                });
            } else {
                self.index.current.remove(&entity.canonical_id);
                self.last_remember.remove(&entity.canonical_id);
                transitions.push(VisibilityTransition::Hide {
                    canonical_id: entity.canonical_id,
                    effective_tick: view.tick,
                    disposition: entity.remember,
                    removed: false,
                });
            }
            self.index.candidates.remove(&entity.canonical_id);
        }
        transitions.sort_by_key(|transition| match transition {
            VisibilityTransition::Reveal { canonical_id, .. }
            | VisibilityTransition::Hide { canonical_id, .. } => *canonical_id,
        });
        self.history.push(view.tick, &self.index.current);
        transitions
    }
}

#[cfg(test)]
fn entity_visible_to_team(
    entity: &CommittedEntityView, team: u32, sources: &[CommittedVisionSource], occluders: &[CommittedVisionOccluder],
) -> bool { entity_visible_with_brush(entity, team, sources, occluders, &Default::default()) }

pub(crate) fn has_brush_reveal(entity:&CommittedEntityView,team:u32)->bool {
    entity.overrides.iter().any(|rule|rule.kind==VisibilityOverrideKind::RevealBrush
        && (rule.team.is_none() || rule.team==Some(team)))
}

pub(crate) fn entity_visible_with_brush(
    entity: &CommittedEntityView,
    team: u32,
    sources: &[CommittedVisionSource],
    occluders: &(impl LineOfSight + ?Sized),
    brushes: &crate::runtime::brush_vision::BrushVisionRegions,
) -> bool {
    entity_grant(entity, team).unwrap_or_else(|| sources.iter().any(|source| source_sees(source, entity, team, occluders, brushes)))
}

/// What the unit's scope and rules answer before any sight; None leaves it to the team's sources.
fn entity_grant(entity: &CommittedEntityView, team: u32) -> Option<bool> {
    // Deny rules have absolute precedence.
    if entity.scope == ReplicationScopeKind::ServerOnly {
        return Some(false);
    }
    let rule = resolve_override(&entity.overrides, team);
    if rule == Some(VisibilityOverrideKind::ForceHide) {
        return Some(false);
    }
    // Explicit/public grants precede owner and geometry checks.
    if entity.scope == ReplicationScopeKind::Public || rule == Some(VisibilityOverrideKind::ForceShow) {
        return Some(true);
    }
    // 只有 OwnerTeam scope 才能讓擁有者無條件看見。Vision scope 即使是
    // 同隊單位也必須通過幾何視野，否則兩隊會各自直接取得整張地圖的同隊單位。
    if entity.scope == ReplicationScopeKind::OwnerTeam && entity.owner_team == Some(team) {
        return Some(true);
    }
    None
}

/// Whether one of `team`'s sources sees the unit.
fn source_sees(
    source: &CommittedVisionSource,
    entity: &CommittedEntityView,
    team: u32,
    occluders: &(impl LineOfSight + ?Sized),
    brushes: &crate::runtime::brush_vision::BrushVisionRegions,
) -> bool {
    if source.team != team {
        return false;
    }
    // Invisibility hides a unit from the other teams, never from its own (E645: A36's mine
    // went invisible and left its own team's disclosure).
    if entity.team != team && source.detection_level < entity.stealth_level {
        return false;
    }
    let delta = entity.position - source.position;
    delta.length_squared() <= source.radius * source.radius
        && (has_brush_reveal(entity,team)
            || crate::runtime::brush_vision::brush_allows_vision(brushes, source.position, entity.position))
        // Low ground does not see high ground; a team never loses its own units to it.
        && (entity.team == team || source.sees_high_ground || !occluders.high_ground_hides(source.position, entity.position))
        && (source.ignores_terrain || occluders.line_of_sight(source.position, entity.position) == LosResult::Clear)
}

#[cfg(test)]
mod tests {
    #[test]
    fn presentation_identity_is_bounded_and_canonical() {
        use super::*;
        for id in ["single_lane_tower", "single_lane_base", "single_lane_creep", "custom_42"] {
            let bytes = encode_disclosed_presentation_identity(id).unwrap();
            assert_eq!(decode_disclosed_presentation_identity(&bytes), Some(id));
            for end in 0..bytes.len() { assert!(decode_disclosed_presentation_identity(&bytes[..end]).is_none()); }
            let mut extra = bytes.clone(); extra.push(0);
            assert!(decode_disclosed_presentation_identity(&extra).is_none());
        }
        for id in ["", "../escape", "not a template", "單位", "unit.path"] {
            assert!(encode_disclosed_presentation_identity(id).is_none());
        }
        assert!(encode_disclosed_presentation_identity(&"a".repeat(96)).is_some());
        assert!(encode_disclosed_presentation_identity(&"a".repeat(97)).is_none());
        assert!(decode_disclosed_presentation_identity(&[2, 1, b'a']).is_none());
    }
    use super::*;

    /// E653: the shortcut writes the same bytes the full sort does: keys in order at every depth,
    /// a HashMap's too.
    #[test]
    fn canonical_json_without_the_sort_keeps_its_bytes() {
        assert!(json_maps_keep_keys_sorted(), "this workspace does not enable preserve_order");
        #[derive(serde::Serialize)]
        struct Row { zebra: u32, apple: Vec<Inner>, levels: std::collections::HashMap<String, i32> }
        #[derive(serde::Serialize)]
        struct Inner { y: i64, x: Option<String> }
        let levels = (0..32).map(|n| (format!("ability_{n}"), n)).collect();
        let row = Row { zebra: 1, apple: vec![Inner { y: 2, x: None }, Inner { y: 3, x: Some("é".into()) }], levels };
        let sorted = serde_json::to_vec(&sort_disclosed_objects(serde_json::to_value(&row).unwrap())).unwrap();
        assert_eq!(canonical_disclosed_json(&row), sorted);
        let text = String::from_utf8(sorted).unwrap();
        assert!(text.find("\"apple\"").unwrap() < text.find("\"levels\"").unwrap() && text.find("\"levels\"").unwrap() < text.find("\"zebra\"").unwrap());
        assert!(text.contains("{\"x\":null,\"y\":2}"), "{text}");
    }

    fn entity(scope: ReplicationScopeKind, owner_team: Option<u32>, x: i32) -> CommittedEntityView {
        CommittedEntityView {
            canonical_id: 7,
            team: owner_team.unwrap_or_default(),
            position: Vec2::new(Fixed64::from_i32(x), Fixed64::ZERO),
            scope,
            owner_team,
            stealth_level: 0,
            overrides: Vec::new(),
            remember: RememberDisposition::Forget,
            disclosed_baseline: Vec::new().into(),
        }
    }

    #[test]
    fn day_and_night_sight_bonuses_change_a_source_radius() {
        use omb_script_abi::stat_keys::StatKey;
        let mut world = World::new();
        let unit = specs::Builder::build(world.create_entity());
        let mut buffs = crate::runtime::BuffStore::new();
        buffs.add(unit, "lantern", Fixed64::ONE, serde_json::json!({ StatKey::BonusNightVision.as_str(): 300 * 1024,
            StatKey::BonusDayVision.as_str(): -2000 * 1024 }));
        let base = Fixed64::from_i32(1200);
        assert_eq!(sight_radius(base, Some(&buffs), unit, true), Fixed64::from_i32(1500));
        assert_eq!(sight_radius(base, Some(&buffs), unit, false), Fixed64::ZERO, "never below zero");
        assert_eq!(sight_radius(Fixed64::ZERO, Some(&buffs), unit, true), Fixed64::ZERO, "no sight stays none");
        assert_eq!(sight_radius(base, None, unit, true), base);
        buffs.add(unit, crate::runtime::native::rules::vocab::state::BLIND, Fixed64::ONE, serde_json::json!({}));
        assert_eq!(sight_radius(base, Some(&buffs), unit, true), Fixed64::ZERO, "E577: blind sees nothing");
    }

    fn source(team: u32, radius: i32) -> CommittedVisionSource {
        CommittedVisionSource {
            canonical_id: 1,
            team,
            position: Vec2::new(Fixed64::ZERO, Fixed64::ZERO),
            radius: Fixed64::from_i32(radius),
            detection_level: 0,
            ignores_terrain: false,
            sees_high_ground: false,
        }
    }

    #[test]
    fn brush_disclosure_respects_sources_detection_and_explicit_scope_grants() {
        use crate::runtime::brush_vision::BrushVisionRegion;
        let mut target=entity(ReplicationScopeKind::Vision,Some(2),15);
        let brushes=vec![BrushVisionRegion {min:Vec2::new(Fixed64::from_i32(10),Fixed64::from_i32(-5)),
            max:Vec2::new(Fixed64::from_i32(20),Fixed64::from_i32(5))}].into();
        let outside=source(1,100);
        assert!(!entity_visible_with_brush(&target,1,&[outside],&[],&brushes));
        let mut inside=outside;inside.position=target.position;
        assert!(entity_visible_with_brush(&target,1,&[inside],&[],&brushes));
        inside.team=2;
        assert!(!entity_visible_with_brush(&target,1,&[inside],&[],&brushes));
        inside.team=1;target.stealth_level=1;
        assert!(!entity_visible_with_brush(&target,1,&[inside],&[],&brushes));
        target.scope=ReplicationScopeKind::Public;
        assert!(entity_visible_with_brush(&target,1,&[outside],&[],&brushes));
        target.scope=ReplicationScopeKind::OwnerTeam;target.owner_team=Some(1);
        assert!(entity_visible_with_brush(&target,1,&[],&[],&brushes));
        target.scope=ReplicationScopeKind::ServerOnly;
        assert!(!entity_visible_with_brush(&target,1,&[inside],&[],&brushes));
    }

    #[test]
    fn same_team_vision_entity_outside_radius_is_hidden() {
        let target = entity(ReplicationScopeKind::Vision, Some(1), 100);
        assert!(!entity_visible_to_team(&target, 1, &[source(1, 20)], &[]));
    }

    #[test]
    fn compiled_wall_disclosure_blocks_then_reveals_from_another_friendly_source() {
        use omoba_template_ids::{MobaMapConst,MobaTerrainConst};
        const WALLS:[MobaTerrainConst;1]=[MobaTerrainConst {id:"custom_wall",min:(4,-3),max:(6,3),passes_vision:false}];
        let map=MobaMapConst {terrain:&WALLS,..omoba_template_ids::MOBA_MAPS[0]};
        let occluders=crate::runtime::moba_map_layout::compiled_vision_occluders(&map);
        let target=entity(ReplicationScopeKind::Vision,Some(2),10);
        assert!(!entity_visible_to_team(&target,1,&[source(1,20)],&occluders.0));
        // v3 reveal.ignore_terrain: the same sight over the wall.
        assert!(entity_visible_to_team(&target,1,&[CommittedVisionSource {ignores_terrain:true,..source(1,20)}],&occluders.0));
        let mut friendly=source(1,20);friendly.position=target.position;
        assert!(entity_visible_to_team(&target,1,&[source(1,20),friendly],&occluders.0));
        friendly.team=2;
        assert!(!entity_visible_to_team(&target,1,&[source(1,20),friendly],&occluders.0));
        let mut public=target;public.scope=ReplicationScopeKind::Public;
        assert!(entity_visible_to_team(&public,1,&[],&occluders.0));
    }

    #[test]
    fn owner_team_hero_is_visible_to_owner_outside_radius() {
        let target = entity(ReplicationScopeKind::OwnerTeam, Some(1), 100);
        assert!(entity_visible_to_team(&target, 1, &[source(1, 20)], &[]));
    }

    #[test]
    fn input_grace_keeps_a_targeted_entity_one_frame_without_extending_sight() {
        // split18: an admitted input's target left vision that same tick and
        // its Forget reached the replica before the input; grace holds it once.
        let enemy = entity(ReplicationScopeKind::Vision, Some(2), 10);
        let mut state = TeamVisibilityState::new(1, 4);
        let view = |tick, sources: Vec<CommittedVisionSource>| WaveBReadView { tick, entities: vec![enemy.clone()].into(),
            vision_sources: sources.into(), brush_regions: Vec::new().into(), vision_occluders: vec![].into() };
        assert_eq!(state.resolve(&view(1, vec![source(1, 20)]), 0).len(), 1);
        assert!(state.sighted.contains(&7));
        state.input_grace.insert(7);
        assert!(state.resolve(&view(2, vec![]), 0).is_empty(), "graced target is not hidden this frame");
        assert!(state.index.current.contains(&7) && !state.sighted.contains(&7), "grace is not sight");
        assert!(state.input_grace.is_empty(), "grace lasts exactly one resolve");
        assert!(matches!(state.resolve(&view(3, vec![]), 0).as_slice(), [VisibilityTransition::Hide { canonical_id: 7, .. }]));
        state.input_grace.insert(7);
        assert!(state.resolve(&view(4, vec![]), 0).is_empty() && !state.index.current.contains(&7), "grace never reveals");
    }

    #[test]
    fn enemy_sight_settles_into_the_baseline_and_this_ticks_owner_fact() {
        // E312: whether the opposing team has an own unit disclosed, after this Wave B, in the
        // expected baseline and in the committed batch the projector reads after Wave B.
        use specs::Builder;
        let mut world = World::new();
        world.register::<crate::Faction>();
        world.register::<crate::Unit>();
        let mut unit = |w: &mut World, team| specs::Builder::build(w.create_entity()
            .with(crate::Faction::new(if team == 1 { crate::FactionType::Player } else { crate::FactionType::Enemy }, team))
            .with(crate::Unit::new("u".into(), "u".into(), crate::UnitType::Creep)));
        let (mine, theirs) = (unit(&mut world, 1), unit(&mut world, 2));
        let neutral = specs::Builder::build(world.create_entity().with(crate::Faction::new(crate::FactionType::Neutral, 0))
            .with(crate::Unit::new("n".into(), "n".into(), crate::UnitType::Creep)));
        let id = crate::runtime::canonical_entity_id;
        world.insert(crate::runtime::native::moba_match::stop_command_match(mine, crate::runtime::MobaMatchPhase::Playing));
        let mut runtime = TeamVisibilityRuntime::default();
        runtime.ensure_team(1);runtime.ensure_team(2);
        runtime.teams.get_mut(&2).unwrap().index.current.extend([id(mine), id(neutral)]);
        let baseline = encode_disclosed_baseline(&[(DEMO_RENDER_COMPONENT_SCHEMA_ID, vec![7]),
            (DISCLOSED_ENEMY_SIGHT_COMPONENT_SCHEMA_ID, encode_disclosed_enemy_sight(false))]);
        runtime.latest_disclosed_baseline_by_canonical.insert(id(mine), baseline);
        world.insert(runtime);
        world.insert(CommittedProjectionBatch { tick: 5, ordered_outcome_count: 0, facts: Vec::new(), barrier_reached: true });
        let mut sided = [(id(mine), 1), (id(theirs), 2)];
        sided.sort();
        settle_enemy_sight(&mut world, 5, &sided);
        assert_eq!(world.read_resource::<EnemySight>().0, BTreeSet::from([id(mine)]), "team-owned units only");
        let runtime = world.read_resource::<TeamVisibilityRuntime>();
        let components = decode_disclosed_components(runtime.latest_disclosed_baseline_by_canonical.get(&id(mine)).unwrap()).unwrap();
        assert_eq!(components[&DISCLOSED_ENEMY_SIGHT_COMPONENT_SCHEMA_ID], [1, 1].as_slice());
        assert_eq!(components[&DEMO_RENDER_COMPONENT_SCHEMA_ID], [7].as_slice(), "other components untouched");
        drop(runtime);
        let facts = world.read_resource::<CommittedProjectionBatch>().facts.clone();
        assert!(matches!(facts.as_slice(), [OrderedFact { audience: crate::runtime::FactAudience::Team(1),
            fact: crate::runtime::ObservableFact::EnemySight { seen: true, .. }, .. }]), "{facts:?}");
        // Unchanged next tick: no fact; leaving sight: one `false` fact.
        world.write_resource::<CommittedProjectionBatch>().facts.clear();
        settle_enemy_sight(&mut world, 5, &sided);
        assert!(world.read_resource::<CommittedProjectionBatch>().facts.is_empty());
        world.write_resource::<TeamVisibilityRuntime>().teams.get_mut(&2).unwrap().index.current.clear();
        settle_enemy_sight(&mut world, 5, &sided);
        assert!(matches!(world.read_resource::<CommittedProjectionBatch>().facts.as_slice(),
            [OrderedFact { fact: crate::runtime::ObservableFact::EnemySight { seen: false, .. }, .. }]));
        assert!(!world.read_resource::<EnemySight>().0.contains(&id(theirs)));
        assert_eq!(opposing_team(0), None);
    }

    #[test]
    fn a_pending_windup_keeps_its_existing_unit_target_for_the_casters_team() {
        // E294 (e187 ue-nobu9): a jungle creep left the caster team's sight during b08_flash_cut's
        // windup; the replica deleted it and cancelled the windup while the authority released it.
        use crate::runtime::native::{cast_windup::{AbilityWindups, Windup}, scripting::SkillTarget};
        let mut world = World::new();
        let [caster, creep, gone] = [(); 3].map(|_| specs::Builder::build(world.create_entity()));
        let windup = |target| Windup { skill_id: "s".into(), target, vector_end: None, origin: Vec2::ZERO, remaining: Fixed64::ONE,
            rank: 1, interrupt_on_damage: false, last_tick: 0, anchored: false };
        let mut windups = AbilityWindups::default();
        windups.0.insert(caster, windup(SkillTarget::Entity(creep)));
        world.insert(windups);
        let row = |entity, team| CommittedEntityView { canonical_id: crate::runtime::canonical_entity_id(entity), team,
            ..entity_row_template() };
        let view = WaveBReadView { tick: 1, entities: vec![row(caster, 1), row(creep, 0)].into(),
            vision_sources: vec![].into(), brush_regions: Vec::new().into(), vision_occluders: vec![].into() };
        assert_eq!(windup_target_grace(&world, &view), vec![(1, crate::runtime::canonical_entity_id(creep))]);
        // A target that died (absent from the view) is not kept: its death reaches the replica.
        world.write_resource::<AbilityWindups>().0.insert(caster, windup(SkillTarget::Entity(gone)));
        assert!(windup_target_grace(&world, &view).is_empty());
        world.write_resource::<AbilityWindups>().0.insert(caster, windup(SkillTarget::None));
        assert!(windup_target_grace(&world, &view).is_empty());
    }

    fn entity_row_template() -> CommittedEntityView { entity(ReplicationScopeKind::Vision, None, 0) }

    #[test]
    fn input_grace_keeps_a_target_deleted_during_the_step_one_frame() {
        // E175: an admitted AttackTarget/CastAbility named a creep that died in the
        // same step. Its immediate Hide reached the team's replica before the
        // input, the projector dropped the input, and only the authority cleared
        // the queue and cancelled the windup. Grace holds a deleted target once.
        let enemy = entity(ReplicationScopeKind::Vision, Some(2), 10);
        let mut state = TeamVisibilityState::new(1, 4);
        let view = |tick, entities: Vec<CommittedEntityView>| WaveBReadView { tick, entities: entities.into(),
            vision_sources: vec![source(1, 20)].into(), brush_regions: Vec::new().into(), vision_occluders: vec![].into() };
        assert_eq!(state.resolve(&view(1, vec![enemy.clone()]), 0).len(), 1);
        state.input_grace.insert(7);
        assert!(state.resolve(&view(2, vec![]), 0).is_empty(), "a graced deleted target is not hidden this frame");
        assert!(state.index.current.contains(&7));
        assert!(matches!(state.resolve(&view(3, vec![]), 0).as_slice(), [VisibilityTransition::Hide { canonical_id: 7, .. }]),
            "it retires on the next resolve");
        assert!(!state.index.current.contains(&7));
        // Without grace a deletion still hides at once.
        let mut state = TeamVisibilityState::new(1, 4);
        state.resolve(&view(1, vec![enemy]), 0);
        assert!(matches!(state.resolve(&view(2, vec![]), 0).as_slice(), [VisibilityTransition::Hide { canonical_id: 7, .. }]));
    }

    #[test]
    fn missing_disclosed_entity_keeps_its_existing_last_known_policy() {
        let mut target = entity(ReplicationScopeKind::OwnerTeam, Some(1), 100);
        target.remember = RememberDisposition::LastKnown;
        let mut state = TeamVisibilityState::new(1, 4);
        let mut view = WaveBReadView { tick: 1, entities: vec![target].into(),
            vision_sources: vec![].into(), brush_regions: Vec::new().into(), vision_occluders: vec![].into() };
        assert_eq!(state.resolve(&view, 0).len(), 1);
        view.tick = 2; view.entities = vec![].into();
        assert!(matches!(state.resolve(&view, 0).as_slice(),
            [VisibilityTransition::Hide { canonical_id: 7, disposition: RememberDisposition::LastKnown, .. }]));
        assert!(state.index.current.is_empty());
        assert!(state.resolve(&view, 0).is_empty());
    }

    #[test]
    fn owner_team_entity_can_be_revealed_to_enemy_by_geometry() {
        let target = entity(ReplicationScopeKind::OwnerTeam, Some(1), 10);
        assert!(entity_visible_to_team(&target, 2, &[source(2, 20)], &[]));
        assert!(!entity_visible_to_team(&target, 2, &[source(2, 5)], &[]));
    }

    #[test]
    fn one_clear_source_reveals_target_while_all_blocked_sources_hide_it() {
        use crate::runtime::native::comp::{VisionAabb, VisionTreeCircle};
        let target = entity(ReplicationScopeKind::Vision, Some(2), 10);
        let radius = Fixed64::from_i32(2);
        let center = Vec2::new(Fixed64::from_i32(5), Fixed64::ZERO);
        let extent = Vec2::new(radius, radius);
        let tree = VisionOccluder::Tree(VisionTreeCircle {
            stable_id: 1,
            center,
            radius,
            aabb: VisionAabb {
                min: center - extent,
                max: center + extent,
            },
        });
        assert!(!entity_visible_to_team(
            &target,
            1,
            &[source(1, 20)],
            &[tree.clone()]
        ));
        let mut second = source(1, 20);
        second.canonical_id = 2;
        second.position = Vec2::new(Fixed64::ZERO, Fixed64::from_i32(10));
        assert!(entity_visible_to_team(
            &target,
            1,
            &[source(1, 20), second],
            &[tree]
        ));
    }

    #[test]
    fn occlusion_changes_emit_canonical_forget_then_fresh_reveal() {
        use crate::runtime::native::comp::{VisionAabb, VisionTreeCircle};
        let target = entity(ReplicationScopeKind::Vision, Some(2), 10);
        let source = source(1, 20);
        let mut state = TeamVisibilityState::new(1, 8);
        let clear = WaveBReadView {
            tick: 1,
            entities: vec![target.clone()].into(),
            vision_sources: vec![source].into(),
            brush_regions: Vec::new().into(),
            vision_occluders: Vec::new().into(),
        };
        assert!(state.resolve(&clear, 0).iter().any(|value| matches!(
            value,
            VisibilityTransition::Reveal {
                canonical_id: 7,
                ..
            }
        )));

        let radius = Fixed64::from_i32(2);
        let center = Vec2::new(Fixed64::from_i32(5), Fixed64::ZERO);
        let extent = Vec2::new(radius, radius);
        let blocked = WaveBReadView {
            tick: 2,
            entities: vec![target.clone()].into(),
            vision_sources: vec![source].into(),
            brush_regions: Vec::new().into(),
            vision_occluders: vec![VisionOccluder::Tree(VisionTreeCircle {
                stable_id: 1,
                center,
                radius,
                aabb: VisionAabb {
                    min: center - extent,
                    max: center + extent,
                },
            })]
            .into(),
        };
        assert_eq!(
            state.resolve(&blocked, 0),
            vec![VisibilityTransition::Hide {
                canonical_id: 7,
                effective_tick: 2,
                disposition: RememberDisposition::Forget,
                removed: false,
            }]
        );

        let clear_again = WaveBReadView { tick: 3, ..clear };
        assert!(state.resolve(&clear_again, 0).iter().any(|value| matches!(
            value,
            VisibilityTransition::Reveal {
                canonical_id: 7,
                effective_tick: 3,
                ..
            }
        )));
    }

    #[test]
    fn disclosed_combat_relation_codec_rejects_malformed_bytes_and_emits_only_real_factions() {
        use crate::runtime::*;
        use omoba_sim::{Fixed64, Vec2};
        use specs::{Builder, WorldExt};
        assert!(decode_disclosed_combat_relation(&[]).is_none());
        assert!(decode_disclosed_combat_relation(&[1, 1, 0, 0, 0, 1]).is_none());
        assert!(decode_disclosed_combat_relation(&[2, 1, 0, 0, 0, 1, 1, 1]).is_none());
        assert!(decode_disclosed_combat_relation(&[1, 0, 0, 0, 0, 1, 1, 1]).is_none());
        assert!(decode_disclosed_combat_relation(&[1, 6, 0, 0, 0, 1, 1, 1]).is_none());
        assert!(decode_disclosed_combat_relation(&[1, 2, 0, 0, 0, 2, 1, 0]).is_none());
        assert!(encode_disclosed_combat_relation(DisclosedCombatRelation {
            faction_kind: 2, team_id: 2, attackable: true, alive: false,
        }).is_none());
        assert!(!disclosed_attackable(false, Some(true), false));
        assert!(!disclosed_attackable(true, Some(false), false));
        assert!(!disclosed_attackable(true, Some(true), true));
        assert!(disclosed_attackable(true, None, false));
        let alive = encode_disclosed_combat_relation(DisclosedCombatRelation {
            faction_kind: 2, team_id: -3, attackable: true, alive: true,
        }).unwrap();
        assert_eq!(decode_disclosed_combat_relation(&alive), Some(DisclosedCombatRelation {
            faction_kind: 2, team_id: -3, attackable: true, alive: true,
        }));
        assert_eq!(
            faction_from_disclosed_kind(5, 0).unwrap().faction_id,
            FactionType::HostileNeutral
        );

        let mut world = specs::World::new();
        world.register::<Pos>();
        world.register::<Faction>();
        world.register::<ReplicationScope>();
        world.register::<StealthProfile>();
        world.register::<VisibilityOverride>();
        world.register::<RememberPolicy>();
        world.register::<VisionSource>();
        world.register::<Unit>();
        world.register::<Hero>();
        world.register::<PlayerOwner>();
        world.register::<CProperty>();
        world.register::<DemoPatrol>();
        world.register::<TAttack>();
        world.register::<Facing>();
        world.register::<TurnSpeed>();
        world.register::<CollisionRadius>();
        world.register::<Inventory>();
        world.register::<Gold>();
        world.register::<ItemEffects>();
        world.register::<Tower>();
        world.register::<ScriptUnitTag>();
        world.register::<PlacedWard>();
        world.insert(VisionOccluderSet::default());
        let property = |hp: i32| CProperty {
            hp: Fixed64::from_i32(hp),
            mhp: Fixed64::from_i32(10),
            msd: Fixed64::ZERO,
            def_physic: Fixed64::ZERO,
            def_magic: Fixed64::ZERO,
        };
        let place = |x: i32| Pos(Vec2::new(Fixed64::from_i32(x), Fixed64::ZERO));
        let presentation_only = world.create_entity().with(place(1))
            .with(Unit::new("custom_public_unit".into(), "Public".into(), UnitType::Creep)).build();
        world.create_entity().with(place(2)).with(Faction::new(FactionType::Enemy, 2))
            .with(property(10)).build();
        world.create_entity().with(place(3)).with(Faction::new(FactionType::Ally, 1))
            .with(property(0)).build();
        let view = build_wave_b_read_view(&world, 4);
        assert_eq!(view.entities.len(), 3);
        let row = view.entities.iter().find(|row| row.canonical_id == crate::runtime::canonical_entity_id(presentation_only)).unwrap();
        let components = decode_disclosed_components(&row.disclosed_baseline).unwrap();
        assert_eq!(decode_disclosed_presentation_identity(&components[&DISCLOSED_PRESENTATION_IDENTITY_SCHEMA_ID]), Some("custom_public_unit"));
        assert!(!components.contains_key(&DISCLOSED_SCRIPT_UNIT_TAG_COMPONENT_SCHEMA_ID));
        assert!(world.read_storage::<ScriptUnitTag>().get(presentation_only).is_none(), "read view cannot enable scripting");
        let mut saw_unfactioned = false;
        let mut saw_enemy = false;
        let mut saw_dead_ally = false;
        for entity in view.entities.iter() {
            let components = decode_disclosed_components(&entity.disclosed_baseline).unwrap();
            let render = decode_demo_render_state(
                components.get(&DEMO_RENDER_COMPONENT_SCHEMA_ID).copied().unwrap(),
            ).unwrap();
            let combat = components.get(&DISCLOSED_COMBAT_RELATION_COMPONENT_SCHEMA_ID).copied()
                .map(|bytes| decode_disclosed_combat_relation(bytes).unwrap());
            match render.x_raw {
                raw if raw == Fixed64::from_i32(1).raw() => {
                    assert!(combat.is_none(), "no faction stays unknown");
                    saw_unfactioned = true;
                }
                raw if raw == Fixed64::from_i32(2).raw() => {
                    assert_eq!(combat, Some(DisclosedCombatRelation {
                        faction_kind: 2, team_id: 2, attackable: true, alive: true,
                    }));
                    saw_enemy = true;
                }
                raw if raw == Fixed64::from_i32(3).raw() => {
                    assert_eq!(combat, Some(DisclosedCombatRelation {
                        faction_kind: 4, team_id: 1, attackable: false, alive: false,
                    }));
                    saw_dead_ally = true;
                }
                other => panic!("unexpected disclosed x {other}"),
            }
        }
        assert!(saw_unfactioned && saw_enemy && saw_dead_ally);
    }

    /// E392: `revealed` takes away the carrier's invisibility; `provides_vision` shows the carrier
    /// to the other teams through fog, but not while it is invisible.
    #[test]
    fn revealed_and_provided_vision_show_the_carrier_to_the_other_team() {
        use crate::runtime::*;
        use crate::runtime::native::ability_runtime::{PROVIDES_VISION, REVEALED};
        use omoba_sim::{Fixed64, Vec2};
        use specs::{Builder, Entity, World, WorldExt};
        let mut world = specs::World::new();
        for register in [World::register::<Pos>, World::register::<Faction>, World::register::<ReplicationScope>,
            World::register::<StealthProfile>, World::register::<VisibilityOverride>, World::register::<RememberPolicy>,
            World::register::<VisionSource>, World::register::<Unit>, World::register::<Hero>,
            World::register::<PlayerOwner>, World::register::<CProperty>, World::register::<DemoPatrol>,
            World::register::<TAttack>, World::register::<Facing>, World::register::<TurnSpeed>,
            World::register::<CollisionRadius>, World::register::<Inventory>, World::register::<Gold>,
            World::register::<ItemEffects>, World::register::<Tower>, World::register::<ScriptUnitTag>,
            World::register::<PlacedWard>] {
            register(&mut world);
        }
        world.insert(VisionOccluderSet::default());
        world.insert(BuffStore::new());
        let place = |x: i32| Pos(Vec2::new(Fixed64::from_i32(x), Fixed64::ZERO));
        world.create_entity().with(place(0)).with(Faction::new(FactionType::Ally, 1))
            .with(VisionSource { team: 1, radius: Fixed64::from_i32(1000), detection_level: 0 }).build();
        let near = world.create_entity().with(place(500)).with(Faction::new(FactionType::Enemy, 2))
            .with(StealthProfile { stealth_level: 1 }).build();
        let far = world.create_entity().with(place(5000)).with(Faction::new(FactionType::Enemy, 2)).build();
        let seen = |world: &World, unit: Entity| {
            let view = build_wave_b_read_view(world, 1);
            let row = view.entities.iter().find(|row| row.canonical_id == crate::runtime::canonical_entity_id(unit)).unwrap();
            let by_view = entity_visible_with_brush(row, 1, &view.vision_sources, &view.vision_occluders, &Default::default());
            assert_eq!(by_view, crate::runtime::native::game_processor::item_entity_visible_to_team(world, unit, 1),
                "the ECS read agrees with the committed view");
            by_view
        };
        assert!(!seen(&world, near) && !seen(&world, far), "invisible within sight; visible but out of sight");
        world.write_resource::<BuffStore>().add(near, REVEALED, Fixed64::from_i32(3), serde_json::json!({}));
        world.write_resource::<BuffStore>().add(far, PROVIDES_VISION, Fixed64::from_i32(3), serde_json::json!({}));
        assert!(seen(&world, near), "revealed: no longer invisible to the other team");
        assert!(seen(&world, far), "provides vision: seen through fog");
        world.write_storage::<StealthProfile>().insert(far, StealthProfile { stealth_level: 1 }).unwrap();
        assert!(!seen(&world, far), "an invisible carrier stays hidden");
        world.write_resource::<BuffStore>().add(far, REVEALED, Fixed64::from_i32(3), serde_json::json!({}));
        assert!(seen(&world, far), "unless it is revealed too");
    }

    /// E645: an invisible unit (A36's mine 1.5 s after it is planted) stays in its own team's
    /// sight; only the other team's sources must detect its stealth.
    #[test]
    fn an_invisible_unit_is_still_seen_by_its_own_team() {
        let mut mine = entity(ReplicationScopeKind::Vision, Some(1), 10);
        mine.stealth_level = 1;
        assert!(entity_visible_to_team(&mine, 1, &[source(1, 100)], &[]), "own team sees its invisible unit");
        assert!(!entity_visible_to_team(&mine, 2, &[source(2, 100)], &[]), "the other team does not");
        assert!(entity_visible_to_team(&mine, 2, &[CommittedVisionSource { detection_level: 1, ..source(2, 100) }], &[]),
            "unless its source detects the stealth");
        assert!(!entity_visible_to_team(&mine, 1, &[source(1, 5)], &[]), "own team still needs sight of it");
    }
}

fn resolve_override(
    overrides: &[CommittedVisibilityOverride],
    team: u32,
) -> Option<VisibilityOverrideKind> {
    if overrides.is_empty() { return None; }
    let matching: Vec<_> = overrides
        .iter()
        .filter(|rule| rule.team.is_none() || rule.team == Some(team))
        .copied()
        .collect();
    let kind = if matching
        .iter()
        .any(|rule| rule.kind == VisibilityOverrideKind::ForceHide)
    {
        VisibilityOverrideKind::ForceHide
    } else if matching
        .iter()
        .any(|rule| rule.kind == VisibilityOverrideKind::ForceShow)
    {
        VisibilityOverrideKind::ForceShow
    } else {
        return None;
    };
    matching
        .into_iter()
        .filter(|rule| rule.kind == kind)
        .min_by_key(|rule| (-i32::from(rule.priority), rule.stable_rule_id))
        .map(|rule| rule.kind)
}

pub fn run_team_wave_b_parallel(
    view: &WaveBReadView,
    teams: &mut [TeamVisibilityState],
    transition_delay_ticks: u64,
) -> Vec<(u32, Vec<VisibilityTransition>)> {
    let mut results: Vec<_> = teams
        .par_iter_mut()
        .map(|state| {
            #[cfg(test)]
            {
                state.witness_worker_count = rayon::current_num_threads();
                state.witness_thread = Some(std::thread::current().id());
            }
            (state.team, state.resolve(view, transition_delay_ticks))
        })
        .collect();
    results.sort_by_key(|(team, _)| *team);
    results
}

#[derive(Clone, Debug, Default)]
pub struct TeamVisibilityRuntime {
    /// Authority-only immutable view, reused by presentation sampling after
    /// the barrier. Never serialized as client metadata.
    pub latest_read_view: Option<Arc<WaveBReadView>>,
    pub fog_geometry: Option<crate::runtime::fog_grid::FogGridGeometry>,
    pub teams: BTreeMap<u32, TeamVisibilityState>,
    pub last_transitions: BTreeMap<u32, Vec<VisibilityTransition>>,
    pub latest_disclosed_baseline_by_canonical: DisclosedBaselines,
    pub baseline_changes: BaselineChanges,
}

impl TeamVisibilityRuntime {
    /// The team a unit belongs to in the latest view, for input validation.
    pub fn owner_team(&self, canonical: u64) -> Option<u32> {
        let view = self.latest_read_view.as_ref()?;
        view.entities.binary_search_by_key(&canonical, |entity| entity.canonical_id).ok().and_then(|at| view.entities[at].owner_team)
    }
    pub fn ensure_team(&mut self, team: u32) {
        self.teams
            .entry(team)
            .or_insert_with(|| TeamVisibilityState::new(team, 512));
    }
}

/// A vision source's radius with its holder's day or night sight bonus (StatKey BonusDayVision /
/// BonusNightVision + BonusNightVisionUnique, v3 `vision_day` / `vision_night`); never below zero.
/// A unit without sight keeps none.
pub fn sight_radius(base: Fixed64, buffs: Option<&crate::runtime::BuffStore>, entity: specs::Entity, night: bool) -> Fixed64 {
    use omb_script_abi::stat_keys::StatKey;
    let Some(buffs) = buffs.filter(|_| base > Fixed64::ZERO) else { return base };
    // v3 state `blind` (E577): no sight of its own
    if buffs.has(entity, crate::runtime::native::rules::vocab::state::BLIND) { return Fixed64::ZERO; }
    let bonus = if night {
        buffs.sum_add(entity, StatKey::BonusNightVision) + buffs.sum_add(entity, StatKey::BonusNightVisionUnique)
    } else {
        buffs.sum_add(entity, StatKey::BonusDayVision)
    };
    (base + bonus).max(Fixed64::ZERO)
}

pub fn build_wave_b_read_view(world: &World, tick: u64) -> WaveBReadView { committed_view(world, tick).view }

struct CommittedView {
    view: WaveBReadView,
    baselines: DisclosedBaselines,
    /// Units that carry runtime facts.
    with_facts: Vec<u64>,
    /// The units of a team that has an opposing one, with that team. Ascending.
    sided: Vec<(u64, u32)>,
    changed: Vec<(u64, Option<Baseline>, BaselineChange)>,
    /// A unit that was there before belongs to another team now.
    owners: bool,
}

/// One unit's part of the view, and whether it carries runtime facts, its own sight, its side.
/// The rows of some units, laid out as the tick keeps them.
#[derive(Default)]
struct CommittedPart {
    entities: Vec<CommittedEntityView>,
    baselines: DisclosedBaselines,
    with_facts: Vec<u64>,
    sided: Vec<(u64, u32)>,
    changed: Vec<(u64, Option<Baseline>, BaselineChange)>,
    sources: Vec<CommittedVisionSource>,
    owners: bool,
}

impl CommittedPart {
    fn push(&mut self, row: CommittedRow) {
        let canonical = row.entity.canonical_id;
        if row.facts { self.with_facts.push(canonical); }
        if let Some(side) = row.side { self.sided.push((canonical, side)); }
        if let Some((before, how)) = row.changed { self.changed.push((canonical, before, how)); }
        self.sources.extend(row.source);
        self.owners |= row.owner_changed;
        self.baselines.rows.push((canonical, row.entity.disclosed_baseline.clone()));
        self.baselines.owners.push(row.entity.owner_team);
        self.entities.push(row.entity);
    }

    fn with_units(units: usize) -> Self {
        let mut part = Self { entities: Vec::with_capacity(units), ..Self::default() };
        part.baselines.rows.reserve_exact(units);
        part.baselines.owners.reserve_exact(units);
        part
    }

    fn joined(mut parts: Vec<Self>, units: usize) -> Self {
        if parts.len() == 1 { return parts.pop().unwrap(); }
        let mut all = Self::with_units(units);
        all.with_facts.reserve_exact(parts.iter().map(|p| p.with_facts.len()).sum());
        all.sided.reserve_exact(parts.iter().map(|p| p.sided.len()).sum());
        all.changed.reserve_exact(parts.iter().map(|p| p.changed.len()).sum());
        all.sources.reserve_exact(parts.iter().map(|p| p.sources.len()).sum());
        for mut part in parts {
            all.entities.append(&mut part.entities);
            all.baselines.rows.append(&mut part.baselines.rows);
            all.baselines.owners.append(&mut part.baselines.owners);
            all.with_facts.append(&mut part.with_facts);
            all.sided.append(&mut part.sided);
            all.changed.append(&mut part.changed);
            all.sources.append(&mut part.sources);
            all.owners |= part.owners;
        }
        all
    }
}

struct CommittedRow {
    entity: CommittedEntityView,
    facts: bool,
    source: Option<CommittedVisionSource>,
    side: Option<u32>,
    /// Its bytes are not the last ones, with those (None: a new unit).
    changed: Option<(Option<Baseline>, BaselineChange)>,
    owner_changed: bool,
}

/// Components of one baseline, written straight into its framing.
struct BaselineWriter { bytes: Vec<u8>, count: u32 }

/// The status icons of a unit; `store` is None for one that carries nothing.
fn push_status_icons(disclosed: &mut BaselineWriter, store: Option<&crate::runtime::BuffStore>, entity: specs::Entity) {
    use crate::runtime::buff_visual_state::{plain_icons, BuffVisualSnapshot, NO_ICONS, PLAIN_BYTES, SCHEMA_ID};
    let mut plain = [0; PLAIN_BYTES];
    if let Some(len) = store.and_then(|store| plain_icons(store, entity, &mut plain)) { disclosed.push((SCHEMA_ID, &plain[..len])); return; }
    match store {
        Some(store) => disclosed.push((SCHEMA_ID, BuffVisualSnapshot::from_store(store, entity).encode().expect("bounded generated buff IDs"))),
        None => disclosed.push((SCHEMA_ID, NO_ICONS)),
    }
}

impl BaselineWriter {
    fn push_parts(&mut self, schema: u32, parts: &[&[u8]]) {
        self.count += 1;
        self.bytes.extend_from_slice(&schema.to_be_bytes());
        self.bytes.extend_from_slice(&(parts.iter().map(|part| part.len()).sum::<usize>() as u32).to_be_bytes());
        for part in parts { self.bytes.extend_from_slice(part); }
    }
    fn push(&mut self, (schema, value): (u32, impl AsRef<[u8]>)) {
        let value = value.as_ref();
        self.count += 1;
        self.bytes.extend_from_slice(&schema.to_be_bytes());
        self.bytes.extend_from_slice(&(value.len() as u32).to_be_bytes());
        self.bytes.extend_from_slice(value);
    }
    fn finish(mut self) -> Vec<u8> {
        self.bytes[..4].copy_from_slice(&self.count.to_be_bytes());
        self.bytes
    }
}

/// `canonical_disclosed_json` of a component that is one number, remembered: units share few values.
fn number_json<T: Serialize>(schema: u32, raw: i64, value: &T) -> Arc<[u8]> {
    thread_local! { static KNOWN: std::cell::RefCell<std::collections::HashMap<(u32, i64), Arc<[u8]>>> = Default::default(); }
    KNOWN.with(|known| {
        let mut known = known.borrow_mut();
        if known.len() > 16384 { known.clear(); }
        known.entry((schema, raw)).or_insert_with(|| canonical_disclosed_json(value).into()).clone()
    })
}

fn committed_view(world: &World, tick: u64) -> CommittedView {
    use crate::runtime::native::comp::*;
    let lap = crate::runtime::span_probe::span("vis.gather");
    let entities = world.entities();
    let positions = world.read_storage::<Pos>();
    let factions = world.read_storage::<Faction>();
    let scopes = world.read_storage::<ReplicationScope>();
    let stealth = world.read_storage::<StealthProfile>();
    let overrides = world.read_storage::<VisibilityOverride>();
    let remembers = world.read_storage::<RememberPolicy>();
    let vision = world.read_storage::<VisionSource>();
    let units = world.read_storage::<Unit>();
    let heroes = world.read_storage::<Hero>();
    let owners = world.read_storage::<PlayerOwner>();
    let properties = world.read_storage::<CProperty>();
    let patrols = world.read_storage::<DemoPatrol>();
    let attacks = world.read_storage::<crate::runtime::TAttack>();
    let summons = world.has_value::<specs::storage::MaskedStorage<crate::runtime::native::comp::SummonedUnit>>()
        .then(|| world.read_storage::<crate::runtime::native::comp::SummonedUnit>());
    let facings = world.read_storage::<crate::runtime::Facing>();
    let turn_speeds = world.read_storage::<crate::runtime::TurnSpeed>();
    let unit_manas = crate::runtime::native::unit_mana::registered(world)
        .then(|| world.read_storage::<crate::runtime::native::unit_mana::UnitMana>());
    let collision_radii = world.read_storage::<crate::runtime::CollisionRadius>();
    let inventories = world.read_storage::<crate::runtime::Inventory>();
    let gold = world.read_storage::<crate::runtime::Gold>();
    let item_effects = world.read_storage::<crate::runtime::ItemEffects>();
    let match_state = world.try_fetch::<crate::runtime::MobaMatch>();
    let moba = match_state.is_some();
    let paused = world.try_fetch::<crate::runtime::GamePause>().is_some_and(|pause| pause.is_paused);
    let npcs = match_state.as_ref().map(|state| state.disclosed_npcs());
    let attack_ranges = moba.then(|| crate::runtime::attack_visual_state::AttackRanges::of(world));
    let structures = match_state.as_ref().map(|state| state.disclosed_structure_states()).unwrap_or_default();
    let channels = match_state.as_ref().map(|state| state.disclosed_channel_states()).unwrap_or_default();
    let buffs = world.try_fetch::<crate::runtime::BuffStore>();
    let towers = world.read_storage::<crate::runtime::Tower>();
    let script_tags = world.read_storage::<crate::runtime::ScriptUnitTag>();
    let placed_wards = world.read_storage::<crate::runtime::PlacedWard>();
    let ability_projectiles = world.try_fetch::<crate::runtime::native::ability_projectile::AbilityProjectiles>();
    let enemy_sight = world.try_fetch::<EnemySight>();

    let last = world.try_fetch::<TeamVisibilityRuntime>();
    let last = last.as_deref();
    // Each row reads only committed state of its own unit, so the rows are built in parallel.
    let mut rows: Vec<(specs::Entity, &Pos)> = (&entities, &positions).join().collect();
    rows.sort_unstable_by_key(|(entity, _)| crate::runtime::canonical_entity_id(*entity));
    drop(lap);
    let lap = crate::runtime::span_probe::span("vis.rows");
    // v3 vision_day / vision_night: a unit's statuses add to its sight in the day or at night.
    let night = crate::runtime::native::rules::world::is_night(world);
    let controls = world.try_fetch::<crate::runtime::native::mind_control::MindControls>();
    let row = |place: usize, &(entity, position): &(specs::Entity, &Pos), canonical_id: u64, seen: bool| -> CommittedRow {
            // Most units carry no status: what the store would answer for them is known.
            let own = buffs.as_deref().filter(|store| !store.is_bare(entity));
            let faction = factions.get(entity);
            let hero = heroes.get(entity);
            let structure = structures.get(&canonical_id);
            let unit = units.get(entity);
            let property = properties.get(entity);
            let alive = property.is_some_and(|p| p.hp > Fixed64::ZERO);
            // Ability projectiles carry their launch team; flight state stays private.
            let flight = ability_projectiles.as_ref().and_then(|rows| rows.0.get(&entity));
            // A mind-controlled unit renders on its own team (mind_control.rs).
            let team = flight.map(|state| state.team).unwrap_or_else(|| controls.as_ref().and_then(|controls| controls.home_team(entity))
                .or_else(|| faction.map(|faction| faction.team_id))
                .map_or(0, |team| team.max(0) as u32));
            let scope = scopes.get(entity).copied().unwrap_or(ReplicationScope {
                kind: ReplicationScopeKind::Vision,
                owner_team: Some(team),
            });
            let render_state = DemoRenderState {
                x_raw: position.0.x.raw(),
                y_raw: position.0.y.raw(),
                team_id: team,
                kind: if flight.is_some() {
                    crate::runtime::native::ability_projectile::RENDER_KIND
                } else if hero.is_some() {
                    1
                } else if unit.is_some_and(|unit| matches!(unit.unit_type, UnitType::Summon)) {
                    4
                } else if unit.is_some() {
                    if faction.is_some_and(|f| f.faction_id == FactionType::HostileNeutral) { 3 } else { 2 }
                } else {
                    0
                },
                owner_player_id: owners.get(entity).map_or(0, |owner| owner.player_id),
            };
            let mut facts = false;
            let known_at = last.and_then(|last| last.latest_disclosed_baseline_by_canonical.at_about(place, canonical_id));
            let known = last.zip(known_at).map(|(last, at)| &last.latest_disclosed_baseline_by_canonical.rows[at].1);
            // Most units are as they were, or changed a number: one buffer a worker is written over and over.
            thread_local! { static ROW: std::cell::Cell<Vec<u8>> = const { std::cell::Cell::new(Vec::new()) }; }
            let mut disclosed = BaselineWriter { bytes: ROW.take(), count: 0 };
            disclosed.bytes.clear();
            disclosed.bytes.extend_from_slice(&[0; 4]);
            disclosed.push((
                DEMO_RENDER_COMPONENT_SCHEMA_ID,
                demo_render_bytes(render_state),
            ));
            let mut side = None;
            if let Some(state)=structure {
                disclosed.push((DISCLOSED_STRUCTURE_COMPONENT_SCHEMA_ID,state.to_vec()));
            }
            if let Some(state) = flight {
                use crate::runtime::native::ability_projectile as projectile;
                disclosed.push((projectile::DISCLOSED_SCHEMA_ID,
                    projectile::encode_disclosed_flight(projectile::disclosed_state(state))));
                if let Some(bytes) = encode_disclosed_presentation_identity(&state.spec.ability) {
                    disclosed.push((DISCLOSED_PRESENTATION_IDENTITY_SCHEMA_ID, bytes));
                }
            }
            if moba && flight.is_none() && unit.is_some()
                && faction.is_some_and(|faction| opposing_team(faction.team_id.max(0) as u32).is_some()) {
                side = faction.map(|faction| faction.team_id.max(0) as u32);
                disclosed.push((DISCLOSED_ENEMY_SIGHT_COMPONENT_SCHEMA_ID, [1, u8::from(seen)]));
            }
            if let Some(faction) = faction {
                if let Some(faction_kind) = faction_kind_discriminant(&faction.faction_id) {
                    let attackable = match npcs.as_ref() {
                        Some(npcs) => alive && npcs.attackable(entity),
                        None => disclosed_attackable(
                            alive,
                            structure.map(|state| state[1] == 1),
                            false,
                        ),
                    };
                    let relation = DisclosedCombatRelation {
                        faction_kind,
                        team_id: faction.team_id,
                        attackable,
                        alive,
                    };
                    if let Some(bytes) = combat_relation_bytes(relation) {
                        disclosed.push((DISCLOSED_COMBAT_RELATION_COMPONENT_SCHEMA_ID, bytes));
                    }
                    if let Some(bytes) = own.and_then(|store| encode_disclosed_target_state(target_states(store, entity))) {
                        disclosed.push((DISCLOSED_TARGET_STATE_COMPONENT_SCHEMA_ID, bytes));
                    }
                    if let Some(bytes) = own.and_then(|store| encode_disclosed_shield(crate::runtime::native::absorb::shield_total(store, entity))) {
                        disclosed.push((DISCLOSED_SHIELD_COMPONENT_SCHEMA_ID, bytes));
                    }
                }
            }
            if let Some(ward) = placed_wards.get(entity) {
                let generation = entity.gen().id() as u32;
                let policy = match_state.as_ref().and_then(|state| state.ward_policies.get(&canonical_id));
                let (direct, automatic) = if let Some(policy) = policy {
                    (
                        crate::runtime::ward_transport::direct_attack_token(policy.direct_attack),
                        crate::runtime::ward_transport::automatic_acquisition_token(policy.automatic_acquisition),
                    )
                } else if let Some(row) = omoba_template_ids::TRINKET_CATALOG.iter().find(|row| row.catalog_id == ward.catalog_id) {
                    (
                        crate::runtime::ward_transport::direct_attack_token(row.direct_attack),
                        crate::runtime::ward_transport::automatic_acquisition_token(row.automatic_acquisition),
                    )
                } else {
                    (0, 0)
                };
                if let Some(bytes) = crate::runtime::ward_transport::encode_disclosed_ward_body(
                    ward.catalog_id, generation, direct, automatic,
                ) {
                    disclosed.push((DISCLOSED_WARD_BODY_COMPONENT_SCHEMA_ID, bytes));
                }
            }
            if let Some(property) = property {
                disclosed.push((
                    DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID,
                    property_bytes(property),
                ));
                if moba {
                    if buffs.is_some() {
                        let bonus = own.map_or(Fixed64::ZERO, |own| crate::runtime::ability_runtime::unit_stats::damage_taken_bonus(own, entity));
                        disclosed.push((DISCLOSED_INCOMING_DAMAGE_COMPONENT_SCHEMA_ID, bonus.raw().to_be_bytes()));
                    }
                }
            }
            if let Some(patrol) = patrols.get(entity) {
                disclosed.push((
                    DISCLOSED_DEMO_PATROL_COMPONENT_SCHEMA_ID,
                    encode_disclosed_demo_patrol(patrol),
                ));
            }
            macro_rules! disclose_json {
                ($storage:expr, $schema:expr) => {
                    if let Some(value) = $storage.get(entity) {
                        disclosed.push(($schema, canonical_disclosed_json(value)));
                    }
                };
            }
            disclose_json!(heroes, DISCLOSED_HERO_COMPONENT_SCHEMA_ID);
            disclose_json!(attacks, DISCLOSED_ATTACK_COMPONENT_SCHEMA_ID);
            if let Some(range)=attack_ranges.as_ref().and_then(|ranges| ranges.get(entity, npcs.as_ref())) {disclosed.push((crate::runtime::attack_visual_state::RANGE_SCHEMA_ID,crate::runtime::attack_visual_state::encode_range(range).expect("bounded resolved range")));}
            if let Some(facing) = facings.get(entity) {
                disclosed.push((DISCLOSED_FACING_COMPONENT_SCHEMA_ID, number_json(DISCLOSED_FACING_COMPONENT_SCHEMA_ID, facing.0.ticks().into(), facing)));
            }
            if let Some(speed) = turn_speeds.get(entity) {
                disclosed.push((DISCLOSED_TURN_SPEED_COMPONENT_SCHEMA_ID, number_json(DISCLOSED_TURN_SPEED_COMPONENT_SCHEMA_ID, speed.0.raw(), speed)));
            }
            if let Some(unit_manas) = &unit_manas { disclose_json!(unit_manas, crate::runtime::native::unit_mana::SCHEMA_ID); }
            // A non-hero's own abilities (E531), from its BuffStore rows.
            if let Some(shown) = own.and_then(|own| crate::runtime::native::unit_abilities::state(own, entity)) {
                disclosed.push((crate::runtime::native::unit_abilities::SCHEMA_ID, canonical_disclosed_json(&shown)));
            }
            if let Some(radius) = collision_radii.get(entity) {
                disclosed.push((DISCLOSED_COLLISION_RADIUS_COMPONENT_SCHEMA_ID, number_json(DISCLOSED_COLLISION_RADIUS_COMPONENT_SCHEMA_ID, radius.0.raw(), radius)));
            }
            disclose_json!(inventories, DISCLOSED_INVENTORY_COMPONENT_SCHEMA_ID);
            if moba && hero.is_some() {
                disclose_json!(gold, DISCLOSED_GOLD_COMPONENT_SCHEMA_ID);
                disclose_json!(item_effects, DISCLOSED_ITEM_EFFECTS_COMPONENT_SCHEMA_ID);
            } else if inventories.get(entity).is_some() {
                // A non-hero's bag (a summon's given items, E587) has no gold or shop; its applied
                // item stats are public like the bag, so a replica rebuilds the same deltas.
                disclose_json!(item_effects, DISCLOSED_ITEM_EFFECTS_COMPONENT_SCHEMA_ID);
            }
            disclose_json!(script_tags, DISCLOSED_SCRIPT_UNIT_TAG_COMPONENT_SCHEMA_ID);
            // Unit identity is already public for this disclosed entity. Do not
            // synthesize ScriptUnitTag: that component also enables callbacks.
            // An illusion shows the unit it copies to every team (illusion.rs `look`).
            let presentation_id = own.and_then(|own| crate::runtime::native::illusion::look(own, entity))
                .or_else(|| script_tags.get(entity).map(|tag| tag.unit_id.as_str()).filter(|id| !id.is_empty()))
                .or_else(|| unit.map(|unit| unit.id.as_str()));
            if let Some(id) = presentation_id.filter(|id| disclosed_presentation_id(id)) {
                disclosed.push_parts(DISCLOSED_PRESENTATION_IDENTITY_SCHEMA_ID, &[&[1, id.len() as u8], id.as_bytes()]);
            }
            let attack = attacks.get(entity);
            let npc_attack = npcs.as_ref().and_then(|npcs| npcs.attack_state(entity, paused));
            if moba && (hero.is_some() || attack.is_some() || npc_attack.is_some()) {
                let state = npc_attack
                    .unwrap_or_else(|| attack.map(crate::runtime::attack_visual_state::AttackVisualState::from_attack).unwrap_or_default());
                // Diagnostic only (B 2026-11-24, 巡檢): a hero's windup as it leaves for the clients (its first tick).
                if state.phase == 1 && hero.is_some() && state.elapsed_raw <= 17 {
                    log::info!("OM_ATTACK_TRACE disclose tick={} e={} seq={} elapsed={} duration={} paused={}", tick, entity.id(),
                        state.sequence, state.elapsed_raw, state.duration_raw, state.paused);
                }
                disclosed.push((crate::runtime::attack_visual_state::SCHEMA_ID, state.bytes().expect("bounded resolved attack timing")));
                let channel = channels.get(&canonical_id).copied().unwrap_or_default();
                disclosed.push((crate::runtime::channel_visual_state::SCHEMA_ID, channel.bytes()));
                // Status icons: every fighting unit shows its own (原作 a summon's or a creep's
                // debuff is on its portrait too, E384); the team projector keeps the hidden ones
                // to the owner team.
                push_status_icons(&mut disclosed, own, entity);
                // A hero's own script rows seed its team replica's next local life (owner_script_rows).
                if let (Some(store), Some(hero)) = (buffs.as_ref(), hero) {
                    use crate::runtime::native::owner_script_rows as rows;
                    let equipped = world.try_fetch::<crate::runtime::native::item_equip::EquipLedger>();
                    if let Some(bytes) = rows::encode(&rows::of_equipped(store, entity, &hero.abilities, equipped.as_ref().and_then(|ledger| ledger.0.get(&entity)))) { disclosed.push((rows::SCHEMA_ID, bytes)); }
                }
            } else if moba && summons.as_ref().is_some_and(|summons| summons.get(entity).is_some()) {
                // A summon that never attacks (a dummy: B24's stele, E597) still shows its statuses
                // (its life countdown) like every other summon.
                push_status_icons(&mut disclosed, own, entity);
            }
            // Ground zones, tethers and the illusion flag (runtime_fact_state); the team projector
            // re-sends them per team and never forwards this component to a replica.
            if moba {
                if let Some(state)=own.and_then(|store|crate::runtime::runtime_fact_state::RuntimeFactState::from_store(store,entity)) {
                    disclosed.push((crate::runtime::runtime_fact_state::SCHEMA_ID,state.encode().expect("bounded runtime facts")));
                    facts = true;
                }
            }
            if let Some(tower) = towers.get(entity) {
                let mut safe = tower.clone();
                safe.nearby_creeps.clear();
                safe.block_creeps.clear();
                disclosed.push((
                    DISCLOSED_TOWER_COMPONENT_SCHEMA_ID,
                    canonical_disclosed_json(&safe),
                ));
            }
            let bytes = disclosed.finish();
            let baseline = &bytes;
            let (baseline, changed): (Baseline, _) = match known.filter(|known| ***known == **baseline) {
                Some(known) => (known.clone(), None),
                None => {
                    let how = known.map_or(BaselineChange::WHOLE, |known| BaselineChange::between(known, &baseline));
                    (baseline.as_slice().into(), Some((known.cloned(), how)))
                }
            };
            ROW.set(bytes);
            let owner_changed = last.zip(known_at).is_some_and(|(last, at)| last.latest_disclosed_baseline_by_canonical.owners[at] != scope.owner_team);
            let source = vision.get(entity).map(|source| {
                // A flyer sees over terrain and trees (E397), and up to high ground.
                let flying = own.is_some_and(|own| crate::runtime::native::rules::world::flying_sight(own, entity));
                CommittedVisionSource {
                    canonical_id,
                    team: source.team,
                    position: position.0,
                    radius: sight_radius(source.radius, own, entity, night),
                    detection_level: source.detection_level,
                    ignores_terrain: flying,
                    sees_high_ground: flying,
                }
            });
            let mut entity_overrides:Vec<_>=overrides.get(entity).map(|rule|CommittedVisibilityOverride {
                team:rule.team,kind:rule.kind,priority:rule.priority,stable_rule_id:rule.stable_rule_id,
            }).into_iter().collect();
            let profile = stealth.get(entity).map_or(0, |value| value.stealth_level);
            let stealth_level = own.map_or(profile, |b| b.visible_stealth_level(entity, profile));
            if alive && stealth_level == 0 {
                if let Some(state)=match_state.as_ref() {
                    for team in state.brush_reveal_teams(entity) {
                        // ForceHide and ServerOnly still win. RevealBrush marks
                        // the single fog cell without creating a vision source.
                        for kind in [VisibilityOverrideKind::ForceShow,VisibilityOverrideKind::RevealBrush] {
                            entity_overrides.push(CommittedVisibilityOverride {
                                team:Some(team),kind,priority:0,stable_rule_id:canonical_id,
                            });
                        }
                    }
                }
            }
            CommittedRow { facts, source, side, changed, owner_changed, entity: CommittedEntityView {
                canonical_id,
                team,
                position: position.0,
                scope: scope.kind,
                owner_team: scope.owner_team,
                stealth_level,
                overrides: entity_overrides,
                remember: remembers
                    .get(entity)
                    .map(|value| value.disposition)
                    .unwrap_or(RememberDisposition::Forget),
                disclosed_baseline: baseline,
            } }
        };
    let size = rows.len().div_ceil(rayon::current_num_threads() * 4).max(16);
    let parts: Vec<CommittedPart> = rows.par_chunks(size).enumerate().map(|(chunk, rows)| {
        let mut part = CommittedPart::with_units(rows.len());
        // Each nonempty chunk starts at its own full (generation, index) key.
        // Walk the previous sight set in order, skipping retired identities.
        let mut sight = enemy_sight.as_ref().filter(|s| moba && !s.0.is_empty())
            .map(|s| s.0.range(crate::runtime::canonical_entity_id(rows[0].0)..).peekable());
        for (at, unit) in rows.iter().enumerate() {
            let id = crate::runtime::canonical_entity_id(unit.0);
            let seen = sight.as_mut().is_some_and(|ids| {
                while ids.next_if(|old| **old < id).is_some() {}
                ids.next_if(|old| **old == id).is_some()
            });
            part.push(row(chunk * size + at, unit, id, seen));
        }
        part
    }).collect();
    drop(lap);
    let _lap = crate::runtime::span_probe::span("vis.sources");
    let CommittedPart { entities: views, baselines, with_facts, sided, changed, sources: mut vision_sources, owners } = CommittedPart::joined(parts, rows.len());
    let unit_sources = vision_sources.len();
    // A unit that provides vision (E392) is a sight of itself for every other team: a point
    // source at its position that detects no stealth, so an invisible carrier stays hidden.
    if let Some(store) = buffs.as_deref() {
        for holder in store.holders(crate::runtime::native::ability_runtime::PROVIDES_VISION) {
            let (Some(position), true) = (positions.get(holder), entities.is_alive(holder)) else { continue };
            let team = factions.get(holder).map_or(0, |faction| faction.team_id.max(0) as u32);
            let canonical_id = ((holder.gen().id() as u32 as u64) << 32) | u64::from(holder.id());
            vision_sources.extend(crate::runtime::SUPPORTED_REPLICA_TEAMS.into_iter().filter(|viewer| *viewer != team)
                .map(|viewer| CommittedVisionSource { canonical_id, team: viewer, position: position.0,
                    radius: PROVIDED_VISION_RADIUS, detection_level: 0, ignores_terrain: true, sees_high_ground: true }));
        }
    }
    // G-4 reveal zones: team sight; true sight detects every stealth level,
    // a plain zone (原作 AddFOWViewer) detects none.
    if let Some(zones) = world.try_fetch::<crate::runtime::native::reveal_zone::RevealZones>() {
        vision_sources.extend(zones.sources().map(|(canonical_id, zone)| CommittedVisionSource {
            canonical_id, team: zone.team, position: zone.center, radius: zone.radius, detection_level: zone.detection_level,
            ignores_terrain: zone.ignores_terrain,
            sees_high_ground: true,
        }));
    }
    // Ordered chunks emit at most one source per entity in canonical order.
    // Stable grouping preserves that order. Grants and zones can append arbitrary IDs.
    if vision_sources.len() == unit_sources {
        vision_sources.sort_by_key(|source| source.team);
    } else {
        vision_sources.sort_by_key(|source| (source.team, source.canonical_id));
    }
    // E187 §5.5: the indexed form, built once per distinct occluder set.
    let vision_occluders = world.read_resource::<VisionOccluderSet>().committed()
        .with_high_ground(world.try_fetch::<crate::runtime::comp::vision_occluder::HighGround>().map_or_else(Default::default, |ground| *ground));
    CommittedView { baselines, with_facts, sided, changed, owners, view: WaveBReadView {
        tick,
        entities: views.into(),
        vision_sources: vision_sources.into(),
        vision_occluders,
        brush_regions: world.try_fetch::<crate::runtime::brush_vision::BrushVisionRegions>()
            .map_or_else(Default::default, |regions| (*regions).clone()),
    } }
}

/// (caster team, target) for every pending windup aimed at a unit that still exists (E294).
/// Losing sight of that unit must not end the windup on the caster team's replica while the
/// authority releases it; a target that died is absent from the view and is not kept, so its
/// death reaches the replica as usual and ends the windup on both sides.
fn windup_target_grace(world: &World, view: &WaveBReadView) -> Vec<(u32, u64)> {
    let Some(windups) = world.try_fetch::<crate::runtime::native::cast_windup::AbilityWindups>() else { return Vec::new(); };
    // Committed rows are already ordered by canonical ID, including generation.
    let team_of = |id| view.entities.binary_search_by_key(&id, |row| row.canonical_id)
        .ok().map(|at| view.entities[at].team);
    windups.0.iter().filter_map(|(caster, cast)| {
        let crate::runtime::native::scripting::SkillTarget::Entity(target) = &cast.target else { return None; };
        let target = crate::runtime::canonical_entity_id(*target);
        team_of(target)?;
        Some((team_of(crate::runtime::canonical_entity_id(*caster))?, target))
    }).collect()
}

/// Called only after Wave A outcome/fact reduction and `World::maintain`.
pub fn run_committed_visibility_wave_b(world: &mut World, tick: u64, delay: u64) {
    let view = committed_view(world, tick);
    settle_wave_b(world, view, tick, delay);
}

/// The same with the reduction of the tick's outcomes and facts beside it: that only orders what the
/// tick has already emitted, and the committed state is read, not written. `store` puts its result
/// into the world before anything of Wave B is.
pub fn run_wave_b_beside<T: Send, E: Send>(world: &mut World, tick: u64, delay: u64, reduce: impl FnOnce() -> Result<T, E> + Send,
    store: impl FnOnce(&mut World, T)) -> Result<(), E> {
    let committed = &*world;
    let (reduced, view) = rayon::join(reduce, || committed_view(committed, tick));
    store(world, reduced?);
    settle_wave_b(world, view, tick, delay);
    Ok(())
}

fn settle_wave_b(world: &mut World, view: CommittedView, tick: u64, delay: u64) {
    let CommittedView { view, baselines, with_facts, sided, changed, owners } = view;
    let mut grace: BTreeMap<u32, BTreeSet<u64>> = BTreeMap::new();
    if let Some(projection) = world.try_fetch::<crate::runtime::TeamProjectionRuntime>() {
        for input in &projection.pending_accepted_inputs {
            if let Some(target) = input.target_canonical_id { grace.entry(input.team_id).or_default().insert(target); }
        }
    }
    for (team, target) in windup_target_grace(world, &view) {
        grace.entry(team).or_default().insert(target);
    }
    let lap = crate::runtime::span_probe::span("vis.maps");
    let mut runtime = world.write_resource::<TeamVisibilityRuntime>();
    // Freeing two thousand old baselines is nobody's hurry.
    let old = (std::mem::replace(&mut runtime.latest_disclosed_baseline_by_canonical, baselines), runtime.latest_read_view.take());
    crate::runtime::behind::later(move || drop(old));
    runtime.baseline_changes = BaselineChanges { serial: runtime.baseline_changes.serial.wrapping_add(1), units: changed, owners, with_facts };
    // This game mode is intentionally fixed to the two opposing LoL-style
    // teams. Neutral faction 0 never receives a disclosure stream.
    for team in crate::runtime::SUPPORTED_REPLICA_TEAMS {
        runtime.ensure_team(team);
    }
    for (team, targets) in grace {
        if let Some(state) = runtime.teams.get_mut(&team) { state.input_grace = targets; }
    }
    let mut states: Vec<_> = std::mem::take(&mut runtime.teams).into_values().collect();
    drop(lap);
    let lap = crate::runtime::span_probe::span("vis.resolve");
    let results = run_team_wave_b_parallel(&view, &mut states, delay);
    drop(lap);
    runtime.teams = states
        .into_iter()
        .map(|state| (state.team, state))
        .collect();
    runtime.last_transitions = results.into_iter().collect();
    runtime.latest_read_view = Some(Arc::new(view));
    drop(runtime);
    let _lap = crate::runtime::span_probe::span("vis.settle");
    settle_enemy_sight(world, tick, &sided);
}

/// E312: after this Wave B, which team-owned units the opposing team has disclosed. A change is
/// written into this tick's baselines (the projector's expected view and any reveal) and sent to
/// the unit's own team as an `EnemySight` fact in this tick's committed batch, so the authority's
/// next step and the team's replica read the same answer.
fn settle_enemy_sight(world: &mut World, tick: u64, sided: &[(u64, u32)]) {
    use crate::runtime::{FactAudience, FactKind, FactOrderingKey, FactPhase, ObservableFact};
    if world.try_fetch::<crate::runtime::MobaMatch>().is_none() { return; }
    if world.try_fetch::<EnemySight>().is_none() { world.insert(EnemySight::default()); }
    let mut changed: Vec<(u64, u32, bool)> = Vec::new();
    let mut seen = Vec::new();
    {
        let runtime = world.read_resource::<TeamVisibilityRuntime>();
        let sight = world.read_resource::<EnemySight>();
        // Every list ascends: each unit is looked for from where the last one was found.
        let mut disclosed = crate::runtime::SUPPORTED_REPLICA_TEAMS.map(|team| (team, runtime.teams.get(&team).map(|state| state.index.current.iter().peekable())));
        let mut last = sight.0.iter().peekable();
        let mut missing = Vec::new();
        let holds = |rows: &mut std::iter::Peekable<std::collections::btree_set::Iter<u64>>, canonical: u64| {
            while rows.next_if(|row| **row < canonical).is_some() {}
            rows.peek().is_some_and(|row| **row == canonical)
        };
        for (canonical, team) in sided.iter().copied() {
            let other = opposing_team(team);
            let now = disclosed.iter_mut().find(|row| Some(row.0) == other).and_then(|row| row.1.as_mut()).is_some_and(|rows| holds(rows, canonical));
            if now { seen.push(canonical); }
            // Keep missing identities in their original order for the second phase.
            while let Some(id) = last.next_if(|id| **id < canonical) { missing.push(id); }
            let before = last.next_if(|id| **id == canonical).is_some();
            if before != now { changed.push((canonical, team, now)); }
        }
        // A unit that had been seen and has no place any more, but still a side.
        let flights = world.try_fetch::<crate::runtime::native::ability_projectile::AbilityProjectiles>();
        let (entities, factions, units) = (world.entities(), world.read_storage::<crate::Faction>(), world.read_storage::<crate::Unit>());
        for canonical in missing.into_iter().chain(last) {
            let entity = entities.entity(*canonical as u32);
            if crate::runtime::canonical_entity_id(entity) != *canonical || !entities.is_alive(entity) || units.get(entity).is_none()
                || flights.as_ref().is_some_and(|rows| rows.0.contains_key(&entity)) { continue; }
            let Some(team) = factions.get(entity).map(|faction| faction.team_id.max(0) as u32).filter(|team| opposing_team(*team).is_some()) else { continue };
            changed.push((*canonical, team, false));
        }
    }
    {
        let mut sight = world.write_resource::<EnemySight>();
        if sight.0.len() != seen.len() || !sight.0.iter().eq(seen.iter()) { sight.0 = seen.into_iter().collect(); }
    }
    if changed.is_empty() { return; }
    {
        let mut runtime = world.write_resource::<TeamVisibilityRuntime>();
        for (canonical, _, seen) in &changed {
            let value = encode_disclosed_enemy_sight(*seen);
            let patched = |baseline: &[u8]| replace_disclosed_component(baseline, DISCLOSED_ENEMY_SIGHT_COMPONENT_SCHEMA_ID, &value);
            if let Ok(at) = runtime.latest_disclosed_baseline_by_canonical.at(*canonical) {
                let runtime = &mut *runtime;
                let baseline = &mut runtime.latest_disclosed_baseline_by_canonical.rows[at].1;
                if let Some(next) = patched(baseline) {
                    let units = &mut runtime.baseline_changes.units;
                    if let Err(at) = units.binary_search_by_key(canonical, |row| row.0) { units.insert(at, (*canonical, Some(baseline.clone()), BaselineChange::default())); }
                    *baseline = next.into();
                }
            }
            for transitions in runtime.last_transitions.values_mut() {
                for transition in transitions.iter_mut() {
                    if let VisibilityTransition::Reveal { canonical_id, baseline, .. } = transition {
                        if canonical_id == canonical { if let Some(next) = patched(baseline) { *baseline = next; } }
                    }
                }
            }
        }
    }
    let Some(mut batch) = world.try_fetch_mut::<CommittedProjectionBatch>() else { return; };
    if batch.tick != tick { return; }
    for (canonical, team, seen) in changed {
        batch.facts.push(OrderedFact {
            key: FactOrderingKey { tick, phase: FactPhase::PostStep, canonical_source_order: canonical,
                local_ordinal: u32::MAX, fact_kind: FactKind::EnemySight },
            audience: FactAudience::Team(team),
            fact: ObservableFact::EnemySight { source: canonical, seen },
        });
    }
    batch.facts.sort_by(|a, b| a.key.cmp(&b.key));
}

#[derive(Clone, Debug)]
pub struct WaveACommit<T> {
    pub tick: u64,
    pub ordered_outcomes: Vec<OrderedOutput<T>>,
    pub ordered_facts: Vec<OrderedFact>,
    pub barrier_reached: bool,
}

#[derive(Clone, Debug, Default)]
pub struct CommittedProjectionBatch {
    pub tick: u64,
    pub ordered_outcome_count: usize,
    pub facts: Vec<OrderedFact>,
    pub barrier_reached: bool,
}

pub fn commit_wave_a<T>(
    tick: u64,
    mut outcomes: Vec<OrderedOutput<T>>,
    mut facts: Vec<OrderedFact>,
) -> Result<WaveACommit<T>, StableOutputError> {
    for outcome in &outcomes {
        outcome.key.validate()?;
    }
    for fact in &facts {
        fact.key.validate()?;
    }
    outcomes.sort_by_key(|outcome| outcome.key);
    facts.sort();
    facts.dedup();
    Ok(WaveACommit {
        tick,
        ordered_outcomes: outcomes,
        ordered_facts: facts,
        barrier_reached: true,
    })
}
