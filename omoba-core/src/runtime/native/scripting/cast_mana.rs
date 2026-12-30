//! Private, same-tick settlement receipts. Only the existing positive SpentMana event
//! reaches script listeners. No frame, observer or replica resource is added.
use omoba_sim::Fixed64;
use specs::{Entity, World, WorldExt};

pub const FOREST_PULSE: &str = "a09_forest_pulse";

#[derive(Clone, Copy, Debug)]
pub struct Receipt {
    /// Source-order attempt, not the index among successes.
    pub issued_tick: u64,
    pub attempt: u64,
    pub payer: Entity,
    pub limit: Fixed64,
    pub actual: Fixed64,
}

#[derive(Default)]
pub struct CastManaReceipts {
    tick: u64,
    next_attempt: u64,
    rows: Vec<Receipt>,
}

impl CastManaReceipts {
    pub fn at(&self, tick: u64) -> &[Receipt] {
        if self.tick == tick { &self.rows } else { &[] }
    }

    pub(crate) fn begin(world: &mut World) {
        let tick = world.try_fetch::<crate::runtime::Tick>().map_or(0, |t| t.0);
        if !world.has_value::<Self>() { world.insert(Self::default()); }
        let mut receipts = world.write_resource::<Self>();
        if receipts.tick != tick {
            receipts.tick = tick;
            receipts.next_attempt = 0;
            receipts.rows.clear();
        }
    }

    pub(crate) fn issue(world: &World) -> (u64, u64) {
        let mut rows = world.write_resource::<Self>();
        let attempt = rows.next_attempt;
        rows.next_attempt = attempt.checked_add(1).expect("bounded casts per tick");
        (rows.tick, attempt)
    }

    pub(crate) fn record(world: &World, receipt: Receipt) {
        world.write_resource::<Self>().rows.push(receipt);
    }
}
