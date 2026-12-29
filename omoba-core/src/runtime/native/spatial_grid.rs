//! Points in square cells, built once from a list and then only read: who stands near a place.
//! It only narrows the candidates. Callers decide by their own exact rule, so an answer never
//! depends on the cell size.
use omoba_sim::Vec2;

/// Cell edge, a power of two of raw units: 128 world units.
const CELL_SHIFT: u32 = 17;
/// More cells than this and the cells grow: a stray far point must not cost memory.
const MAX_CELLS: i64 = 1 << 16;

#[derive(Clone, Debug, Default)]
pub struct PointGrid {
    min: [i64; 2],
    shift: u32,
    size: [i64; 2],
    /// Items of cell `c` are `items[starts[c]..starts[c + 1]]`.
    starts: Vec<u32>,
    items: Vec<u32>,
}

impl PointGrid {
    /// Item `i` stands at `points[i]`.
    pub fn new(points: &[Vec2]) -> Self {
        let mut grid = Self::default();
        grid.rebuild(points);
        grid
    }

    /// The same over other points, reusing the memory.
    pub fn rebuild(&mut self, points: &[Vec2]) {
        self.starts.clear();
        self.items.clear();
        self.size = [0; 2];
        self.shift = CELL_SHIFT;
        let Some(first) = points.first() else { return };
        let (mut low, mut high) = ([first.x.raw(), first.y.raw()], [first.x.raw(), first.y.raw()]);
        for point in points {
            for (axis, raw) in [point.x.raw(), point.y.raw()].into_iter().enumerate() {
                low[axis] = low[axis].min(raw);
                high[axis] = high[axis].max(raw);
            }
        }
        self.min = low;
        loop {
            self.size = [0, 1].map(|axis| (high[axis].saturating_sub(low[axis]) >> self.shift) + 1);
            if self.size[0].saturating_mul(self.size[1]) <= MAX_CELLS { break; }
            self.shift += 1;
        }
        // Counting sort: each cell keeps its items in list order.
        self.starts.resize((self.size[0] * self.size[1]) as usize + 1, 0);
        for point in points { let cell = self.cell_of(*point); self.starts[cell] += 1; }
        // Where each cell ends, then, filled from its last item back, where it starts.
        let mut end = 0;
        for start in &mut self.starts { end += *start; *start = end; }
        self.items.resize(points.len(), 0);
        for (index, point) in points.iter().enumerate().rev() {
            let cell = self.cell_of(*point);
            self.starts[cell] -= 1;
            self.items[self.starts[cell] as usize] = index as u32;
        }
    }

    fn cell_of(&self, point: Vec2) -> usize {
        let [x, y] = self.coordinates(point);
        (y * self.size[0] + x) as usize
    }

    /// The cell a place falls in, inside the grid or not.
    fn coordinates(&self, point: Vec2) -> [i64; 2] {
        [point.x.raw().saturating_sub(self.min[0]) >> self.shift, point.y.raw().saturating_sub(self.min[1]) >> self.shift]
    }

    /// One row of cells `from..=to`, clipped to the grid.
    fn row(&self, y: i64, from: i64, to: i64, visit: &mut impl FnMut(u32)) {
        if y < 0 || y >= self.size[1] { return; }
        let (from, to) = (from.max(0), to.min(self.size[0] - 1));
        if from > to { return; }
        let base = y * self.size[0];
        let (start, end) = (self.starts[(base + from) as usize], self.starts[(base + to) as usize + 1]);
        for item in &self.items[start as usize..end as usize] { visit(*item); }
    }

    /// Every item within `radius_raw` of `center`, and some beyond it.
    pub fn each_near(&self, center: Vec2, radius_raw: i64, mut visit: impl FnMut(u32)) {
        if self.items.is_empty() || radius_raw < 0 { return; }
        let cell = |axis: usize, raw: i64| raw.saturating_sub(self.min[axis]) >> self.shift;
        let (left, right) = (cell(0, center.x.raw().saturating_sub(radius_raw)), cell(0, center.x.raw().saturating_add(radius_raw)));
        let (low, high) = (cell(1, center.y.raw().saturating_sub(radius_raw)), cell(1, center.y.raw().saturating_add(radius_raw)));
        for y in low.max(0)..=high.min(self.size[1] - 1) { self.row(y, left, right, &mut visit); }
    }

    /// Items outward from `center`, ring of cells by ring, up to `radius_raw`. Before each ring `more`
    /// is asked with a distance no item from there on is nearer than; false ends the walk.
    pub fn each_outward(&self, center: Vec2, radius_raw: i64, mut visit: impl FnMut(u32), mut more: impl FnMut(i64) -> bool) {
        if self.items.is_empty() || radius_raw < 0 { return; }
        let [x, y] = self.coordinates(center);
        // Rings that cannot reach the grid are skipped; past its far side nothing is left.
        let away = [(-x).max(x - (self.size[0] - 1)).max(0), (-y).max(y - (self.size[1] - 1)).max(0)];
        let last = [x, y].into_iter().zip(self.size).map(|(at, size)| at.abs().max((size - 1 - at).abs())).max().unwrap_or(0);
        let mut ring = away[0].max(away[1]);
        while ring <= last {
            let bound = (ring - 1).max(0) << self.shift;
            if bound > radius_raw || !more(bound) { return; }
            self.row(y - ring, x - ring, x + ring, &mut visit);
            if ring > 0 {
                for side in y - ring + 1..y + ring {
                    self.row(side, x - ring, x - ring, &mut visit);
                    self.row(side, x + ring, x + ring, &mut visit);
                }
                self.row(y + ring, x - ring, x + ring, &mut visit);
            }
            ring += 1;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use omoba_sim::Fixed64;

    fn scatter(count: usize, spread: i64, seed: u64) -> Vec<Vec2> {
        let mut state = seed;
        let mut next = || { state = state.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407); (state >> 33) as i64 % (2 * spread) - spread };
        (0..count).map(|_| Vec2::new(Fixed64::from_raw(next()), Fixed64::from_raw(next()))).collect()
    }

    #[test]
    fn finds_exactly_what_a_full_scan_finds() {
        for (count, spread) in [(0, 1), (1, 4096), (300, 900 * 1024), (300, 40_000 * 1024), (200, 1 << 40)] {
            let points = scatter(count, spread, 7 + count as u64);
            let grid = PointGrid::new(&points);
            for center in scatter(40, spread + spread / 2, 99) {
                for radius in [0, 48 * 1024, 700 * 1024, 5000 * 1024] {
                    let within = |i: &usize| {
                        let (dx, dy) = (i128::from(points[*i].x.raw() - center.x.raw()), i128::from(points[*i].y.raw() - center.y.raw()));
                        dx * dx + dy * dy <= i128::from(radius) * i128::from(radius)
                    };
                    let want: Vec<usize> = (0..points.len()).filter(within).collect();
                    let mut near = Vec::new();
                    grid.each_near(center, radius, |i| near.push(i as usize));
                    near.sort();
                    assert!(near.windows(2).all(|pair| pair[0] != pair[1]), "each once");
                    assert_eq!(near.into_iter().filter(within).collect::<Vec<_>>(), want);
                    let mut outward = Vec::new();
                    let mut bound = 0;
                    grid.each_outward(center, radius, |i| outward.push(i as usize), |next| { assert!(next >= bound); bound = next; true });
                    outward.sort();
                    assert!(outward.windows(2).all(|pair| pair[0] != pair[1]), "each once");
                    assert_eq!(outward.into_iter().filter(within).collect::<Vec<_>>(), want);
                }
            }
        }
    }

    #[test]
    fn no_later_ring_holds_anything_nearer_than_announced() {
        let points = scatter(500, 3000 * 1024, 5);
        let grid = PointGrid::new(&points);
        for center in scatter(30, 4000 * 1024, 11) {
            let bound = std::cell::Cell::new(0i64);
            grid.each_outward(center, i64::MAX >> 8, |i| {
                let at = points[i as usize];
                let (dx, dy) = ((at.x.raw() - center.x.raw()) as i128, (at.y.raw() - center.y.raw()) as i128);
                assert!(dx * dx + dy * dy >= i128::from(bound.get()) * i128::from(bound.get()));
            }, |next| { bound.set(next); true });
        }
    }
}
