//! What was last seen of every entity, by entity index: tells what changed since the last look
//! without a search per entity.
use specs::Entity;

#[derive(Clone, Debug)]
pub struct Observed<V> { last: Vec<Option<(Entity, V)>>, next: Vec<Option<(Entity, V)>> }

impl<V> Default for Observed<V> {
    fn default() -> Self { Self { last: Vec::new(), next: Vec::new() } }
}

impl<V> Observed<V> {
    /// Takes the rows as they are now; `see` gets each with what that same entity had at the last
    /// call. Entities without a row are forgotten.
    pub fn observe(&mut self, rows: impl IntoIterator<Item = (Entity, V)>, mut see: impl FnMut(Entity, Option<&V>, &V)) {
        self.next.clear();
        for (entity, now) in rows {
            see(entity, self.get(entity), &now);
            let at = entity.id() as usize;
            if self.next.len() <= at { self.next.resize_with(at + 1, || None); }
            self.next[at] = Some((entity, now));
        }
        std::mem::swap(&mut self.last, &mut self.next);
    }

    pub fn get(&self, entity: Entity) -> Option<&V> {
        self.last.get(entity.id() as usize)?.as_ref().filter(|row| row.0 == entity).map(|row| &row.1)
    }

    /// Records a value the rest of the tick must take as already seen.
    pub fn set(&mut self, entity: Entity, value: V) {
        let at = entity.id() as usize;
        if self.last.len() <= at { self.last.resize_with(at + 1, || None); }
        self.last[at] = Some((entity, value));
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use specs::world::Generation;

    #[test]
    fn a_row_is_compared_with_its_own_entity_only() {
        let entity = |id, generation| Entity::new(id, Generation::new(generation));
        let mut seen = Observed::default();
        let mut look = |rows: Vec<(Entity, i32)>| {
            let mut out = Vec::new();
            seen.observe(rows, |entity, last, now| out.push((entity.id(), last.copied(), *now)));
            out
        };
        assert_eq!(look(vec![(entity(1, 1), 5), (entity(3, 1), 7)]), [(1, None, 5), (3, None, 7)]);
        assert_eq!(look(vec![(entity(1, 1), 6), (entity(3, 2), 7)]), [(1, Some(5), 6), (3, None, 7)], "another life is another unit");
        assert_eq!(look(vec![(entity(3, 2), 7)]), [(3, Some(7), 7)]);
        assert_eq!(look(vec![(entity(1, 1), 6)]), [(1, None, 6)], "a unit without a row is forgotten");
    }
}
