//! Fixed-point lane rules shared by authority and the two disclosure models.
//! A caller supplies only candidates it is permitted to consider.
use super::{
    combat_controls::within_attack_reach, native::spatial_grid::PointGrid, BlockedRegions,
};
use omoba_sim::{Fixed64, Vec2};

pub(crate) fn nearest(
    grid: &PointGrid,
    from: Vec2,
    aggro: Fixed64,
    range: Fixed64,
    radius: Fixed64,
    widest: Fixed64,
    candidate: impl Fn(u32) -> Option<(Vec2, Fixed64, u64)>,
) -> Option<u32> {
    let reach = aggro.max(range + radius + widest).max(Fixed64::ZERO);
    let limit = aggro * aggro;
    let nearest = std::cell::Cell::new(None::<(i64, u64, u32)>);
    grid.each_outward(
        from,
        reach.raw(),
        |at| {
            let Some((pos, r, key)) = candidate(at) else {
                return;
            };
            let squared = (pos - from).length_squared();
            let row = (squared.raw(), key, at);
            if nearest.get().is_none_or(|best| row < best)
                && (squared <= limit || within_attack_reach(from, pos, range, radius, r))
            {
                nearest.set(Some(row));
            }
        },
        |bound| {
            nearest.get().is_none_or(|(best, _, _)| {
                let d = Fixed64::from_raw(bound);
                (d * d).raw() <= best
            })
        },
    );
    nearest.get().map(|row| row.2)
}

pub(crate) fn walk(
    from: Vec2,
    goal: Option<Vec2>,
    route: &[Vec2],
    cursor: &mut usize,
    step: Fixed64,
    regions: &BlockedRegions,
) -> Vec2 {
    let radius = Fixed64::from_i32(20);
    match goal {
        Some(at) => {
            crate::tick::hero_command_tick::static_step_toward(from, at, step, radius, regions)
        }
        None => crate::tick::hero_command_tick::static_advance_route(
            route, cursor, from, step, radius, regions,
        ),
    }
}
pub(crate) fn strike(remaining: Fixed64, disarmed: bool) -> bool {
    remaining <= Fixed64::ZERO && !disarmed
}
pub(crate) fn next_seq(sequence: u32) -> u32 {
    sequence.wrapping_add(1).max(1)
}
