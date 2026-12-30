//! 畫面上的位置比模擬快一點：模擬照合包的節奏留緩衝，畫面只落後伺服器 ping 的 1.5 倍、至少一幀，差的部分
//! 由這裡補（使用者 2026-12-30：「用戶端緩衝應該要用ping值的1.5倍…取30fps的門檻」「那要用預測的才對」）。
//! 已經收到、還沒輪到的格子直接用裡面的位置；更後面的照最後的方向往前推，猜錯了分幾格滑回來。
//! 只改送給前端的畫面資料，不碰模擬，所以猜錯也不會讓兩端不同步。
use std::collections::{BTreeMap, HashMap, VecDeque};
use std::time::Duration;

use omoba_core::game_proto::{transition::Transition as T, TeamTickFrame};
use omoba_core::runtime::{comp::Facing, FactKind, FilteredRenderSnapshot, DEMO_RENDER_COMPONENT_SCHEMA_ID, DISCLOSED_FACING_COMPONENT_SCHEMA_ID};

/// 走路一格最多這麼遠（每秒 1200）；更快的是衝刺或被擊飛，不往前猜。
const WALK: f64 = 40.0 * 1024.0;
/// 比這更遠是瞬移，直接到，不滑過去。
const LEAP: f64 = 400.0 * 1024.0;
/// 小兵、英雄、野怪、召喚物；其他（飛行物）照自己的速度直飛。
const WALKERS: std::ops::RangeInclusive<u8> = 1..=4;

type Spot = [f64; 2];

#[derive(Clone, Copy)]
struct Track { tick: u64, at: Spot, step: Spot }

#[derive(Default)]
pub struct Ahead {
    /// 收到、畫面還沒走過的格子：每個有移動的單位在那一格結束時的位置與面向。
    frames: VecDeque<(u64, HashMap<u64, (Spot, Option<i32>)>)>,
    /// 每個單位最後一次移動。
    tracks: HashMap<u64, Track>,
    /// 模擬比最快的封包晚幾格。
    behind: f64,
    /// 上一張畫面替下一張猜的位置，與還沒滑完的誤差。
    shown: HashMap<u64, (Spot, Spot)>,
    /// 猜錯多少（遊戲距離），量測用。
    pub errors: Vec<f32>,
    /// 一共猜了幾次走路。
    pub guesses: usize,
}

/// 畫面要落後幾幀：ping 的 1.5 倍，無條件進位，至少一幀。
pub fn frames_kept(ping: Option<Duration>, period: Duration) -> f64 {
    (ping.unwrap_or_default().as_secs_f64() * 1.5 / period.as_secs_f64()).ceil().max(1.0)
}

fn gap(a: Spot, b: Spot) -> Spot { [a[0] - b[0], a[1] - b[1]] }
fn far(v: Spot) -> f64 { v[0].hypot(v[1]) }

impl Ahead {
    pub fn arrived(&mut self, frame: &TeamTickFrame, behind: f64) {
        self.behind = behind;
        for row in frame.pre_step.iter().flat_map(|step| &step.transitions) {
            let id = match &row.transition {
                Some(T::Reveal(row)) => &row.replica_entity_id,
                Some(T::Replace(row)) => &row.replica_entity_id,
                Some(T::Hide(row)) => &row.replica_entity_id,
                Some(T::Forget(row)) => &row.replica_entity_id,
                None => continue,
            };
            if let Some(id) = id { self.tracks.remove(&id.value); }
        }
        let mut moved = HashMap::new();
        // 走完又被拉走的，以後面那個為準。
        for kind in [FactKind::PreStepMovement, FactKind::Movement] {
            for event in frame.step.iter().flat_map(|step| &step.public_events).filter(|event| event.event_kind == kind as u32) {
                let (Some(id), raw) = (event.subject.as_ref(), &event.sanitized_payload) else { continue };
                if raw.len() < 16 { continue; }
                let axis = |i: usize| i64::from_le_bytes(raw[8 * i..8 * i + 8].try_into().expect("eight bytes")) as f64;
                moved.insert(id.value, ([axis(0), axis(1)], raw.get(16..20).map(|v| i32::from_le_bytes(v.try_into().expect("four bytes")))));
            }
        }
        for (id, (at, _)) in &moved {
            let step = self.tracks.get(id).map_or([0.0; 2], |track| gap(*at, track.at));
            self.tracks.insert(*id, Track { tick: frame.server_tick, at: *at, step });
        }
        self.frames.push_back((frame.server_tick, moved));
    }

    /// `tick`：模擬演到哪一格。傳回畫面比它快幾格。
    pub fn show(&mut self, tick: u64, kept: f64, snapshot: &mut FilteredRenderSnapshot) -> f64 {
        while self.frames.front().is_some_and(|row| row.0 <= tick) { self.frames.pop_front(); }
        let lead = (self.behind - kept).clamp(0.0, 4.0);
        let latest = self.frames.back().map_or(tick, |row| row.0);
        let mut shown = HashMap::with_capacity(self.shown.len());
        for entity in &mut snapshot.entities {
            let id = entity.replica_id;
            let Some(render) = entity.components.get(&DEMO_RENDER_COMPONENT_SCHEMA_ID).filter(|bytes| bytes.len() == 25) else { continue };
            let axis = |i: usize| i64::from_be_bytes(render[8 * i..8 * i + 8].try_into().expect("eight bytes")) as f64;
            let (now, walker) = ([axis(0), axis(1)], WALKERS.contains(&render[20]));
            let (mut at, mut face) = (now, None);
            let mut path = BTreeMap::from([(tick, now)]);
            for (at_tick, rows) in &self.frames {
                if let Some((to, facing)) = rows.get(&id) {
                    path.insert(*at_tick, *to);
                    if *at_tick as f64 <= (tick as f64 + lead).ceil() { face = facing.or(face); }
                }
            }
            let track = self.tracks.get(&id).copied();
            let place = |when: f64| {
                let spot = |when: u64| *path.range(..=when).next_back().map_or(&now, |row| row.1);
                if when <= latest as f64 {
                    let (from, to) = (spot(when.floor() as u64), spot(when.ceil() as u64));
                    let way = gap(to, from);
                    return if far(way) > LEAP { to } else { [0, 1].map(|i| from[i] + way[i] * when.fract()) };
                }
                let end = spot(latest);
                let limit = if walker { WALK } else { LEAP };
                match track.filter(|track| track.tick == latest && far(track.step) <= limit) {
                    Some(track) => [0, 1].map(|i| end[i] + track.step[i] * (when - latest as f64)),
                    None => end,
                }
            };
            let target = tick as f64 + lead;
            if lead > 0.0 { at = place(target); }
            let mut off = [0.0; 2];
            if let Some((guess, held)) = self.shown.get(&id) {
                let wrong = gap(*guess, at);
                let size = far(wrong);
                // 衝刺、被擊飛的不算：那不是走路猜錯。
                let walking = walker && track.is_some_and(|track| far(track.step) <= WALK);
                self.guesses += usize::from(walking);
                if walking && size > 1024.0 {
                    self.errors.push((size / 1024.0) as f32);
                }
                off = [0, 1].map(|i| (held[i] + wrong[i]) * 0.5);
                // 飛行物命中了：停在命中的地方，不再滑。
                if far(off) > LEAP || far(off) < 512.0 || (!walker && track.is_none()) { off = [0.0; 2]; }
            }
            if path.len() > 1 || track.is_some_and(|track| track.tick >= tick) || off != [0.0; 2] {
                shown.insert(id, (place(target + 1.0), off));
            }
            let at = [at[0] + off[0], at[1] + off[1]];
            if at != now {
                let render = entity.components.get_mut(&DEMO_RENDER_COMPONENT_SCHEMA_ID).expect("read above");
                for i in 0..2 { render[8 * i..8 * i + 8].copy_from_slice(&(at[i].round() as i64).to_be_bytes()); }
            }
            if let (Some(face), Some(old)) = (face, entity.components.get_mut(&DISCLOSED_FACING_COMPONENT_SCHEMA_ID)) {
                if let Ok(new) = serde_json::to_vec(&Facing(omoba_sim::Angle::from_ticks(face))) { *old = new; }
            }
        }
        self.shown = shown;
        lead
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use omoba_core::game_proto::{ReplicaEntityId, Step, TeamPublicEvent};
    use omoba_core::runtime::{decode_demo_render_state, encode_demo_render_state, DemoRenderState, FilteredRenderEntity};

    fn frame(tick: u64, x: Option<i64>) -> TeamTickFrame {
        let events = x.map(|x| {
            let mut payload = [(x * 1024).to_le_bytes(), 0_i64.to_le_bytes()].concat();
            payload.extend(0_i32.to_le_bytes());
            TeamPublicEvent { event_kind: FactKind::Movement as u32, subject: Some(ReplicaEntityId { value: 1 }), sanitized_payload: payload, stable_sub_index: 0 }
        }).into_iter().collect();
        TeamTickFrame { server_tick: tick, step: Some(Step { public_events: events, ..Default::default() }), ..Default::default() }
    }
    fn seen(ahead: &mut Ahead, tick: u64, x: i64) -> f64 {
        let render = encode_demo_render_state(DemoRenderState { x_raw: x * 1024, y_raw: 0, team_id: 1, kind: 1, owner_player_id: 1 });
        let mut view = FilteredRenderSnapshot { entities: vec![FilteredRenderEntity { replica_id: 1, disclosure_epoch: 1, entity_kind: 1,
            components: [(DEMO_RENDER_COMPONENT_SCHEMA_ID, render)].into() }], ..Default::default() };
        ahead.show(tick, 1.0, &mut view);
        decode_demo_render_state(&view.entities[0].components[&DEMO_RENDER_COMPONENT_SCHEMA_ID]).unwrap().x_raw as f64 / 1024.0
    }

    #[test]
    fn a_frame_at_least_and_one_and_a_half_pings() {
        let frame = Duration::from_micros(33_333);
        let kept = |ms| frames_kept(Some(Duration::from_millis(ms)), frame);
        assert_eq!([kept(0), kept(20), kept(30), kept(60)], [1.0, 1.0, 2.0, 3.0]);
        assert_eq!(frames_kept(None, frame), 1.0);
    }

    /// 每格走 10；模擬晚 2.2 格，畫面只留 1 格，所以快 1.2 格。走到第 20 格停下。
    #[test]
    fn a_walker_is_shown_where_it_is_and_stops_without_a_jerk() {
        let mut ahead = Ahead::default();
        let mut told = 0;
        let at = |tick: u64| tick.min(20) as i64 * 10;
        let mut last = None;
        for tick in 1..=30_u64 {
            // 三格一包：演到第 3n 格時，後面三格一起到。
            while told < tick.div_ceil(3) * 3 { told += 1; ahead.arrived(&frame(told, (told <= 20).then(|| at(told))), 2.2); }
            let x = seen(&mut ahead, tick, at(tick));
            if (4..=17).contains(&tick) { assert!((x - (at(tick) as f64 + 12.0)).abs() < 0.6, "第 {tick} 格在 {x}"); }
            assert!((-6.1..=6.1).contains(&(x - at(tick + 1).min(200) as f64 - 1.0)) || tick < 4, "第 {tick} 格在 {x}");
            if let Some(last) = last.replace(x) { assert!((-7.0..=22.1).contains(&(x - last)), "第 {tick} 格跳了 {}", x - last); }
        }
        assert_eq!(last, Some(200.0), "最後站在真正的位置");
    }

    #[test]
    fn a_blink_is_not_slid_over() {
        let mut ahead = Ahead::default();
        ahead.arrived(&frame(1, Some(0)), 3.0);
        ahead.arrived(&frame(2, Some(1000)), 3.0);
        ahead.arrived(&frame(3, None), 3.0);
        assert_eq!(seen(&mut ahead, 1, 0), 1000.0);
        assert_eq!(seen(&mut ahead, 2, 1000), 1000.0);
    }
}
