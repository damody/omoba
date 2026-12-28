use std::collections::{BTreeSet, HashMap};
use std::hash::Hash;

use vek::Vec2;

use super::{BoundedQueryResult, Bounds, Entry, SpatialIndex};

type Cell = (i32, i32);

pub struct SpatialHashGrid<Id, Item> {
    cell_size: f32,
    cells: HashMap<Cell, Vec<Entry<Id, Item>>, std::hash::BuildHasherDefault<CellHasher>>,
    /// Where each entry is, for the single changes; None after a whole rebuild, until one is made.
    id_cells: Option<HashMap<Id, Vec<Cell>>>,
    /// Every entry sits in one cell and no two share an id: a query cannot meet one twice.
    distinct: bool,
}

/// Cells are small integers the map itself chooses; mixing them is enough.
#[derive(Default)]
struct CellHasher(u64);

impl std::hash::Hasher for CellHasher {
    fn finish(&self) -> u64 { self.0 }
    fn write(&mut self, bytes: &[u8]) { for byte in bytes { self.write_u64(u64::from(*byte)); } }
    fn write_i32(&mut self, value: i32) { self.write_u64(value as u32 as u64); }
    fn write_u64(&mut self, value: u64) { self.0 = (self.0.rotate_left(29) ^ value).wrapping_mul(0x9e37_79b9_7f4a_7c15); self.0 ^= self.0 >> 32; }
}

impl<Id, Item> SpatialHashGrid<Id, Item>
where
    Id: Clone + Eq + Hash + Ord + Send + Sync + 'static,
    Item: Clone + Send + Sync + 'static,
{
    pub fn new(cell_size: f32) -> Self {
        let cell_size = if cell_size > 0.0 { cell_size } else { 128.0 };
        Self {
            cell_size,
            cells: HashMap::default(),
            id_cells: Some(HashMap::new()),
            distinct: false,
        }
    }

    fn entry_aabb(entry: &Entry<Id, Item>) -> (Vec2<f32>, Vec2<f32>) {
        let pos = entry.position;
        let r = entry.bounding_radius.max(0.0);
        (
            Vec2::new(pos.x - r, pos.y - r),
            Vec2::new(pos.x + r, pos.y + r),
        )
    }

    fn world_to_cell(&self, p: Vec2<f32>) -> Cell {
        (
            (p.x / self.cell_size).floor() as i32,
            (p.y / self.cell_size).floor() as i32,
        )
    }

    fn cells_for_aabb(&self, min: Vec2<f32>, max: Vec2<f32>) -> Vec<Cell> {
        let (cx0, cy0) = self.world_to_cell(min);
        let (cx1, cy1) = self.world_to_cell(max);
        let mut out = Vec::with_capacity(((cx1 - cx0 + 1) * (cy1 - cy0 + 1)).max(1) as usize);
        for cy in cy0..=cy1 {
            for cx in cx0..=cx1 {
                out.push((cx, cy));
            }
        }
        out
    }

    /// The per-entry map, made from the cells when the last change was a whole rebuild.
    fn places(&mut self) -> &mut HashMap<Id, Vec<Cell>> {
        let cells = &self.cells;
        self.id_cells.get_or_insert_with(|| {
            let mut places: HashMap<Id, Vec<Cell>> = HashMap::new();
            for (cell, bucket) in cells {
                for entry in bucket {
                    let row = places.entry(entry.id.clone()).or_default();
                    if !row.contains(cell) { row.push(*cell); }
                }
            }
            places
        })
    }

    fn insert_internal(&mut self, entry: Entry<Id, Item>) {
        self.distinct = false;
        let (min, max) = Self::entry_aabb(&entry);
        let cells = self.cells_for_aabb(min, max);
        for cell in &cells {
            self.cells.entry(*cell).or_default().push(entry.clone());
        }
        self.places().insert(entry.id.clone(), cells);
    }

    fn remove_internal(&mut self, id: &Id) -> bool {
        let cells = match self.places().remove(id) {
            Some(cells) => cells,
            None => return false,
        };
        for cell in cells {
            if let Some(bucket) = self.cells.get_mut(&cell) {
                bucket.retain(|entry| entry.id != *id);
                if bucket.is_empty() {
                    self.cells.remove(&cell);
                }
            }
        }
        true
    }
}

impl<Id, Item> SpatialIndex<Id, Item> for SpatialHashGrid<Id, Item>
where
    Id: Clone + Eq + Hash + Ord + Send + Sync + 'static,
    Item: Clone + Send + Sync + 'static,
{
    fn initialize(&mut self, _bounds: Bounds, entries: Vec<Entry<Id, Item>>) {
        self.id_cells = None;
        // Buckets keep their memory for the next rebuild; a map walked all over drops them.
        if self.cells.len() > 4 * entries.len() + 1024 { self.cells.clear(); }
        for bucket in self.cells.values_mut() { bucket.clear(); }
        self.distinct = true;
        let mut last: Option<(Id, Vec2<f32>)> = None;
        for entry in entries {
            if let Some((id, at)) = &last {
                // The same unit listed twice in a row: a query would answer it once.
                if *id == entry.id && *at == entry.position && entry.bounding_radius <= 0.0 { continue; }
                self.distinct &= *id < entry.id;
            }
            last = Some((entry.id.clone(), entry.position));
            if entry.bounding_radius <= 0.0 {
                let cell = self.world_to_cell(entry.position);
                self.cells.entry(cell).or_default().push(entry);
            } else {
                self.distinct = false;
                let (min, max) = Self::entry_aabb(&entry);
                for cell in self.cells_for_aabb(min, max) { self.cells.entry(cell).or_default().push(entry.clone()); }
            }
        }
    }

    fn insert(&mut self, entry: Entry<Id, Item>) {
        self.remove_internal(&entry.id);
        self.insert_internal(entry);
    }

    fn remove(&mut self, id: &Id) -> bool {
        self.remove_internal(id)
    }

    fn update(&mut self, entry: Entry<Id, Item>) {
        self.remove_internal(&entry.id);
        self.insert_internal(entry);
    }

    fn query_in_range(&self, center: Vec2<f32>, radius: f32) -> Vec<Entry<Id, Item>> {
        let qmin = Vec2::new(center.x - radius, center.y - radius);
        let qmax = Vec2::new(center.x + radius, center.y + radius);
        let cells = self.cells_for_aabb(qmin, qmax);

        let mut seen: BTreeSet<Id> = BTreeSet::new();
        let mut results = Vec::new();
        for cell in cells {
            let Some(bucket) = self.cells.get(&cell) else {
                continue;
            };
            for entry in bucket {
                if !self.distinct && seen.contains(&entry.id) {
                    continue;
                }
                let extended = radius + entry.bounding_radius.max(0.0);
                if entry.position.distance(center) <= extended {
                    if !self.distinct { seen.insert(entry.id.clone()); }
                    results.push(entry.clone());
                }
            }
        }
        results
    }

    fn query_in_range_bounded(
        &self,
        center: Vec2<f32>,
        radius: f32,
        visit_budget: usize,
    ) -> BoundedQueryResult<Id, Item> {
        let qmin = Vec2::new(center.x - radius, center.y - radius);
        let qmax = Vec2::new(center.x + radius, center.y + radius);
        let cells = self.cells_for_aabb(qmin, qmax);
        let mut seen = BTreeSet::new();
        let mut entries = Vec::new();
        let mut visited_candidates = 0;

        'cells: for cell in cells {
            let Some(bucket) = self.cells.get(&cell) else {
                continue;
            };
            for entry in bucket {
                if seen.contains(&entry.id) {
                    continue;
                }
                if visited_candidates == visit_budget {
                    break 'cells;
                }
                seen.insert(entry.id.clone());
                visited_candidates += 1;
                let extended = radius + entry.bounding_radius.max(0.0);
                if entry.position.distance(center) <= extended {
                    entries.push(entry.clone());
                }
            }
        }

        BoundedQueryResult {
            entries,
            visited_candidates,
        }
    }

    fn count_nodes(&self) -> usize {
        self.cells.values().filter(|bucket| !bucket.is_empty()).count()
    }

    fn name(&self) -> &'static str {
        "hash_grid"
    }
}
