//! Visible lane only. Decisions read the same immutable previous frame on both
//! ends. Never send an enemy target, private route, blocker or hidden identity.
use super::*;
use omoba_sim::{Fixed64 as F, Vec2};
use runtime::{
    lane_rules as rules,
    native::{
        spatial_grid::PointGrid,
        summon_navigation::{slip_past, Body as Circle},
    },
};
#[derive(Clone, Default)]
pub(super) struct Field {
    pub routes: Vec<[Vec<Vec2>; 2]>,
    pub terrain: runtime::BlockedRegions,
}
impl Field {
    pub fn from_start(start: &crate::game_proto::TeamGameStart) -> Self {
        let mut out = Self::default();
        if let Ok(Some(map)) = runtime::moba_map_layout::decode(&start.public_metadata) {
            out.routes = (0..map.lane_count())
                .map(|lane| {
                    [0, 1].map(|side| {
                        map.lane_route(lane, side)
                            .unwrap_or_default()
                            .into_iter()
                            .map(|(x, y)| Vec2::new(F::from_i32(x), F::from_i32(y)))
                            .collect()
                    })
                })
                .collect();
        }
        for m in &start.public_metadata {
            if m.namespace == runtime::PUBLIC_BLOCKED_REGIONS_NAMESPACE
                && m.key == runtime::PUBLIC_BLOCKED_REGIONS_KEY
                && m.schema_version == 1
            {
                if let Some(t) = runtime::decode_public_blocked_regions(&m.value) {
                    out.terrain = t
                }
                break;
            }
        }
        out
    }
}
#[derive(Clone, Default)]
pub(super) struct Pawn {
    pub side: usize,
    pub at: Vec2,
    pub speed: F,
    pub range: F,
    pub alive: bool,
    pub aim: Option<(u64, u64)>,
    pub path: Option<(usize, usize)>,
    pub face: Option<i32>,
    pub seq: u32,
    pub interval: i64,
    pub guess: Option<Vec<u8>>,
    pub wind: Option<Vec<u8>>,
}
impl Pawn {
    fn attach(&mut self, field: &Field) {
        if self.path.is_some() {
            return;
        }
        let mut best = None;
        for (lane, sides) in field.routes.iter().enumerate() {
            let route = &sides[self.side];
            for (i, pair) in route.windows(2).enumerate() {
                let d = pair[1] - pair[0];
                let l = d.length_squared();
                if l <= F::ZERO {
                    continue;
                }
                let off = self.at - pair[0];
                let k = ((off.x * d.x + off.y * d.y) / l).max(F::ZERO).min(F::ONE);
                let row = (
                    (self.at - (pair[0] + d * k)).length_squared().raw(),
                    lane,
                    i + 1,
                );
                if best.is_none_or(|v| row < v) {
                    best = Some(row)
                }
            }
        }
        self.path = best.map(|(_, l, i)| (l, i));
    }
    pub fn applied(&mut self, raw: &[u8]) {
        self.at = Vec2::new(F::from_raw(coord(raw, 0)), F::from_raw(coord(raw, 1)));
        if raw.len() == 20 {
            self.face = Some(i32::from_le_bytes(raw[16..].try_into().unwrap()))
        }
    }
    pub fn clock(&mut self, raw: &[u8]) {
        if let Some(a) = AttackVisualState::decode(raw) {
            if a.phase == 2 {
                self.seq = a.sequence;
                self.interval = a.duration_raw
            }
        }
    }
}
#[derive(Clone, Copy)]
struct Seen {
    id: u64,
    epoch: u64,
    pos: Vec2,
    lane: usize,
}
pub(super) fn decide(
    field: &Field,
    bodies: &mut BTreeMap<u64, Body>,
    blocked: &BTreeSet<u64>,
    dt: i64,
) {
    let mut sides: [Vec<Seen>; 2] = Default::default();
    for (&id, b) in bodies.iter_mut() {
        let u = &mut b.pawn;
        u.guess = None;
        u.wind = None;
        if !u.alive || blocked.contains(&id) {
            continue;
        }
        u.attach(field);
        if let Some((lane, _)) = u.path {
            sides[u.side].push(Seen {
                id,
                epoch: b.epoch,
                pos: u.at,
                lane,
            })
        }
    }
    if dt <= 0 || dt > 1024 || field.routes.is_empty() {
        return;
    }
    let grid = sides
        .each_ref()
        .map(|v| PointGrid::new(&v.iter().map(|r| r.pos).collect::<Vec<_>>()));
    let _hold = crate::tick::hero_command_tick::TerrainIndex::hold(&field.terrain);
    let mut near = Vec::new();
    for (&id, b) in bodies.iter_mut() {
        let u = &mut b.pawn;
        let Some((lane, cursor)) = u.path.as_mut() else {
            continue;
        };
        if !u.alive || blocked.contains(&id) {
            continue;
        }
        let other = 1 - u.side;
        let foes = &sides[other];
        let from = u.at;
        let range = u.range;
        let aggro = range.max(F::from_i32(700));
        let held = u.aim.and_then(|(key, epoch)| {
            foes.binary_search_by_key(&key, |v| v.id)
                .ok()
                .map(|i| foes[i])
                .filter(|v| {
                    v.epoch == epoch
                        && v.lane == *lane
                        && (v.pos - from).length_squared() <= aggro * aggro
                })
        });
        let goal = held.or_else(|| {
            rules::nearest(&grid[other], from, aggro, range, F::ZERO, F::ZERO, |i| {
                let e = foes[i as usize];
                (e.lane == *lane).then_some((e.pos, F::ZERO, e.id))
            })
            .map(|i| foes[i as usize])
        });
        u.aim = goal.map(|v| (v.id, v.epoch));
        let engage = goal.filter(|v| {
            runtime::combat_controls::within_attack_reach(from, v.pos, range, F::ZERO, F::ZERO)
        });
        let (pos, dir) = if let Some(foe) = engage {
            if let Some(clock) = b.attack.as_ref().and_then(|a| AttackVisualState::decode(a)) {
                let left = F::from_raw(clock.duration_raw - clock.elapsed_raw);
                if !clock.paused && rules::strike(left, false) && u.interval > 0 {
                    u.wind = AttackVisualState {
                        sequence: rules::next_seq(u.seq),
                        phase: 2,
                        duration_raw: u.interval,
                        ..Default::default()
                    }
                    .encode();
                }
            }
            (from, foe.pos)
        } else {
            let to = rules::walk(
                from,
                goal.map(|v| v.pos),
                &field.routes[*lane][u.side],
                cursor,
                u.speed * F::from_raw(dt),
                &field.terrain,
            );
            let radius = F::from_i32(24);
            grid[u.side].each_near(from, (radius + radius).raw(), |i| {
                let v = sides[u.side][i as usize];
                if v.lane == *lane {
                    near.push(Circle {
                        at: v.pos,
                        radius,
                        order: v.id,
                    })
                }
            });
            let p = slip_past(
                Circle {
                    at: from,
                    radius,
                    order: id,
                },
                to,
                near.drain(..),
                &field.terrain,
            );
            (p, p)
        };
        let facing = runtime::native::moba_match::direction_angle(from, dir)
            .map(|a| a.ticks())
            .filter(|x| Some(*x) != u.face);
        let mut v = Vec::with_capacity(20);
        v.extend(pos.x.raw().to_le_bytes());
        v.extend(pos.y.raw().to_le_bytes());
        if let Some(angle) = facing {
            v.extend(angle.to_le_bytes())
        }
        u.guess = Some(v);
    }
}
