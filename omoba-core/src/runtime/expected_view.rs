//! What a team may see of one unit's committed baseline, read from the baseline itself. The authority
//! keeps the shared bytes a unit was last disclosed with and reads a component when a checkpoint, a
//! join or an event asks; nothing is copied for a unit that only walked.
use std::borrow::Cow;
use std::collections::BTreeMap;
use std::sync::Arc;

use crate::runtime::native::owner_script_rows;
use crate::runtime::visibility::{decode_demo_render_state, disclosed_slices, Baseline, DEMO_RENDER_COMPONENT_SCHEMA_ID,
    DISCLOSED_ENEMY_SIGHT_COMPONENT_SCHEMA_ID, DISCLOSED_GOLD_COMPONENT_SCHEMA_ID, DISCLOSED_INVENTORY_COMPONENT_SCHEMA_ID,
    DISCLOSED_ITEM_EFFECTS_COMPONENT_SCHEMA_ID};
use crate::runtime::{buff_visual_state, runtime_fact_state};

/// Who looks at a baseline: what the unit's render state and components say about its owner.
#[derive(Clone, Copy)]
struct Viewer { own_team: bool, owns: bool, gold: bool }

impl Viewer {
    fn of(baseline: &[u8], team: u32) -> Self {
        let (mut render, mut gold) = (None, false);
        for (schema, bytes) in disclosed_slices(baseline) {
            if schema == DEMO_RENDER_COMPONENT_SCHEMA_ID { render = decode_demo_render_state(bytes); }
            gold |= schema == DISCLOSED_GOLD_COMPONENT_SCHEMA_ID;
        }
        let own_team = render.as_ref().is_some_and(|state| state.team_id == team);
        Self { own_team, owns: own_team && render.is_some_and(|state| state.owner_player_id != 0), gold }
    }

    /// The component as this viewer may have it.
    fn sees<'a>(self, schema: u32, bytes: &'a [u8]) -> Option<Cow<'a, [u8]>> {
        let shown = match schema {
            // Never part of a replica's world: the projector sends them per team (runtime_fact_state).
            runtime_fact_state::SCHEMA_ID => false,
            owner_script_rows::SCHEMA_ID => self.owns,
            DISCLOSED_ENEMY_SIGHT_COMPONENT_SCHEMA_ID => self.own_team,
            DISCLOSED_GOLD_COMPONENT_SCHEMA_ID | DISCLOSED_INVENTORY_COMPONENT_SCHEMA_ID | DISCLOSED_ITEM_EFFECTS_COMPONENT_SCHEMA_ID =>
                !self.gold || self.owns,
            // Another team sees only the public statuses' icons (v3 `reveal = "public"`, E216); the owner team sees all.
            buff_visual_state::SCHEMA_ID if !self.owns => return buff_visual_state::public_snapshot(bytes).map(Cow::Owned),
            _ => true,
        };
        shown.then_some(Cow::Borrowed(bytes))
    }
}

/// The team's form of every component, in schema order.
pub(crate) fn team_slices<'a>(baseline: &'a [u8], team: u32) -> Vec<(u32, Cow<'a, [u8]>)> {
    let viewer = Viewer::of(baseline, team);
    let mut rows: Vec<_> = disclosed_slices(baseline).filter_map(|(schema, bytes)| Some((schema, viewer.sees(schema, bytes)?))).collect();
    rows.sort_by_key(|row| row.0);
    rows
}

/// One disclosed unit's components as its team's replica holds them.
#[derive(Clone, Debug)]
pub struct Held(From);

#[derive(Clone, Debug)]
enum From {
    /// The team's form of these committed bytes.
    Committed(u32, Baseline),
    /// Written one by one: a reveal's own bytes, or a unit that has no baseline any more.
    Own(Arc<BTreeMap<u32, Vec<u8>>>),
}

impl Default for Held { fn default() -> Self { Self::own(BTreeMap::new()) } }

impl Held {
    pub(crate) fn committed(team: u32, baseline: Baseline) -> Self { Self(From::Committed(team, baseline)) }
    /// Whether it is the team's form of these very bytes.
    pub(crate) fn follows(&self, now: &Baseline) -> bool { matches!(&self.0, From::Committed(_, baseline) if Arc::ptr_eq(baseline, now)) }
    pub(crate) fn own(components: BTreeMap<u32, Vec<u8>>) -> Self { Self(From::Own(Arc::new(components))) }

    pub(crate) fn get(&self, schema: u32) -> Option<Cow<'_, [u8]>> {
        match &self.0 {
            From::Committed(team, baseline) => {
                let (_, bytes) = disclosed_slices(baseline).find(|row| row.0 == schema)?;
                Viewer::of(baseline, *team).sees(schema, bytes)
            }
            From::Own(components) => components.get(&schema).map(|bytes| Cow::Borrowed(bytes.as_slice())),
        }
    }

    /// Every component in schema order.
    pub(crate) fn rows(&self) -> Vec<(u32, Cow<'_, [u8]>)> {
        match &self.0 {
            From::Committed(team, baseline) => team_slices(baseline, *team),
            From::Own(components) => components.iter().map(|(schema, bytes)| (*schema, Cow::Borrowed(bytes.as_slice()))).collect(),
        }
    }

    /// The components to write to; from here on they no longer follow the baseline they came from.
    pub(crate) fn own_mut(&mut self) -> &mut BTreeMap<u32, Vec<u8>> {
        if matches!(self.0, From::Committed(..)) {
            *self = Self::own(self.rows().into_iter().map(|(schema, bytes)| (schema, bytes.into_owned())).collect());
        }
        let From::Own(components) = &mut self.0 else { unreachable!("made own just now") };
        Arc::make_mut(components)
    }
}

/// The units a team holds, by replica id: one array in order, because a tick goes over all of them on
/// several workers. Ids only grow, so a new unit nearly always goes to the end.
#[derive(Clone, Debug, Default)]
pub(crate) struct UnitTable {
    rows: Vec<UnitRow>,
    /// The last property bytes of units that have left: an effect may still name one.
    gone: BTreeMap<u64, PropertyBytes>,
}

pub(crate) type PropertyBytes = [u8; 40];

#[derive(Clone, Debug)]
pub(crate) struct UnitRow {
    pub replica: u64,
    /// Disclosure epoch, kind, components.
    pub unit: (u64, u32, Held),
    /// The property bytes of its last refresh, which effects on it carry along.
    pub property: Option<PropertyBytes>,
}

impl UnitTable {
    fn at(&self, replica: u64) -> Result<usize, usize> { self.rows.binary_search_by_key(&replica, |row| row.replica) }
    pub fn len(&self) -> usize { self.rows.len() }
    pub fn get(&self, replica: &u64) -> Option<&(u64, u32, Held)> { self.at(*replica).ok().map(|at| &self.rows[at].unit) }
    pub fn get_mut(&mut self, replica: &u64) -> Option<&mut (u64, u32, Held)> { self.at(*replica).ok().map(|at| &mut self.rows[at].unit) }
    pub fn contains_key(&self, replica: &u64) -> bool { self.at(*replica).is_ok() }
    pub fn insert(&mut self, replica: u64, unit: (u64, u32, Held)) {
        match self.at(replica) {
            Ok(at) => self.rows[at].unit = unit,
            Err(at) => self.rows.insert(at, UnitRow { replica, unit, property: None }),
        }
    }
    pub fn remove(&mut self, replica: &u64) {
        let Ok(at) = self.at(*replica) else { return };
        if let Some(property) = self.rows.remove(at).property { self.gone.insert(*replica, property); }
    }
    /// The property bytes last refreshed for this id, whether it is still held or not.
    pub fn property(&self, replica: u64) -> Option<&PropertyBytes> {
        self.at(replica).ok().and_then(|at| self.rows[at].property.as_ref()).or_else(|| self.gone.get(&replica))
    }
    pub fn iter(&self) -> impl ExactSizeIterator<Item = (u64, &(u64, u32, Held))> { self.rows.iter().map(|row| (row.replica, &row.unit)) }
    pub fn rows_mut(&mut self) -> &mut [UnitRow] { &mut self.rows }
    #[cfg(test)]
    pub fn clear(&mut self) { self.rows.clear(); }
}

/// How a changed baseline differs from the one before, found once for both teams.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct BaselineChange {
    /// The set of components, or whose unit it is, changed: every component has to be read.
    pub whole: bool,
    /// Bit `i`: the component `WATCHED[i]` has other bytes.
    pub watched: u8,
}

/// The components whose change a projector acts on in the tick it happens: the public states it
/// sends (`VISUAL_STATES`, in that order) and the properties an effect carries along.
pub(crate) const WATCHED: [u32; 6] = [crate::runtime::attack_visual_state::RANGE_SCHEMA_ID,
    crate::runtime::DISCLOSED_COMBAT_RELATION_COMPONENT_SCHEMA_ID, crate::runtime::channel_visual_state::SCHEMA_ID,
    crate::runtime::attack_visual_state::SCHEMA_ID, buff_visual_state::SCHEMA_ID, crate::runtime::DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID];

impl BaselineChange {
    pub(crate) const WHOLE: Self = Self { whole: true, watched: 0 };

    pub(crate) fn between(before: &[u8], now: &[u8]) -> Self {
        let mut watched = 0;
        let mut old = disclosed_slices(before);
        if before.get(..4) != now.get(..4) { return Self::WHOLE; }
        for (schema, bytes) in disclosed_slices(now) {
            let Some((was, last)) = old.next().filter(|row| row.0 == schema) else { return Self::WHOLE };
            if last == bytes { continue; }
            // Past the position: whose unit, and what kind.
            if was == DEMO_RENDER_COMPONENT_SCHEMA_ID && last.get(16..) != bytes.get(16..) { return Self::WHOLE; }
            if let Some(at) = WATCHED.iter().position(|watched| *watched == schema) { watched |= 1 << at; }
        }
        if old.next().is_some() { return Self::WHOLE; }
        Self { whole: false, watched }
    }
}
