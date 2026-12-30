//! 伺服器每秒約十次把好幾格一起送來；這裡照格率一格一格放給模擬，畫面才不會一頓一頓。
//! 只決定「什麼時候放」，不改內容、不改順序、不丟任何訊息。
//! 卡住或斷訊而落後時加速放完積著的格，追上就回到正常速度，不是一下子跳過去（使用者 2026-12-30）。
//! 放招與前搖的消息例外：一收到就先交給畫面（`early.rs`），不等輪到那一格。
use std::collections::VecDeque;
use std::time::{Duration, Instant};

use omoba_core::kcp::LockstepInbound;
use tokio::sync::mpsc;

/// 看最近多久的到達時間來決定要留多少緩衝。
const REMEMBER: Duration = Duration::from_millis(1500);
/// 比最早收到的格多等的一點餘裕，吸收小抖動。
const MARGIN: Duration = Duration::from_millis(5);
/// 緩衝最多這麼多。斷線後補來的一大串舊格不會把之後的播放一起拖慢。
const MAX_BUFFER: Duration = Duration::from_millis(250);
/// 每落後這麼多格就快一倍：落後 6 格兩倍速、30 格六倍速，越接近越慢。
const TICKS_PER_SPEED: f64 = 6.0;
/// 系統計時器最多醒晚這麼久。
const TIMER: Duration = Duration::from_millis(15);
/// 落後超過這麼久（接回對局、載入太久）就不演了，直接跳到現在。
const TOO_FAR: Duration = Duration::from_secs(3);

/// 每一格該在什麼時候放。
pub struct Playout {
    period: Duration,
    origin: Option<(u64, Instant)>,
    /// (到達時間, 這一格比它的名目時間晚多少微秒)
    late: VecDeque<(Instant, i64)>,
    /// 量測用（`OM_PLAYOUT_FRAMES`）：固定只留這麼多格，不管合包隔多久。
    fixed: Option<u32>,
    /// 上一格照排定是什麼時候放的。
    released: Option<Instant>,
}

impl Playout {
    pub fn new(tick_rate_hz: u32) -> Self {
        Self { period: Duration::from_secs(1) / tick_rate_hz.max(1), origin: None, late: VecDeque::new(), fixed: None, released: None }
    }

    fn nominal(&self, origin: (u64, Instant), tick: u64) -> i64 {
        (tick as i64 - origin.0 as i64).saturating_mul(self.period.as_micros() as i64)
    }

    pub fn arrived(&mut self, tick: u64, now: Instant) {
        let origin = *self.origin.get_or_insert((tick, now));
        let late = now.duration_since(origin.1).as_micros() as i64 - self.nominal(origin, tick);
        while self.late.front().is_some_and(|(at, _)| now.duration_since(*at) > REMEMBER) { self.late.pop_front(); }
        self.late.push_back((now, late));
    }

    /// 照這個緩衝，放出去時比最快的封包晚幾格。
    pub fn behind(&self) -> f64 {
        let (Some(origin), Some(earliest)) = (self.origin, self.late.iter().map(|row| row.1).min()) else { return 0.0 };
        let due = self.due(origin.0).map_or(0, |at| at.duration_since(origin.1).as_micros() as i64);
        (due - earliest) as f64 / self.period.as_micros() as f64
    }

    /// 已經過了的時間代表現在就放。
    pub fn due(&self, tick: u64) -> Option<Instant> {
        let origin = self.origin?;
        let latest = self.late.iter().map(|row| row.1).max()? + MARGIN.as_micros() as i64;
        let earliest = self.late.iter().map(|row| row.1).min()?;
        let wait = match self.fixed {
            Some(frames) => earliest + (self.period * frames).as_micros() as i64,
            None => latest.min(earliest + MAX_BUFFER.as_micros() as i64),
        };
        let at = self.nominal(origin, tick) + wait;
        Some(origin.1 + Duration::from_micros(at.max(0) as u64))
    }

    /// 現在這個時間，這一格該什麼時候放：沒落後就照 [`Self::due`]，落後就一格接一格加快。
    pub fn release_at(&self, tick: u64, now: Instant) -> Option<Instant> {
        let due = self.due(tick)?;
        let late = now.saturating_duration_since(due);
        let Some(last) = self.released.filter(|_| !late.is_zero() && late < TOO_FAR) else { return Some(due) };
        let speed = 1.0 + late.as_secs_f64() / self.period.as_secs_f64() / TICKS_PER_SPEED;
        // 停住的那段時間不算進來，只補計時器醒晚的那一點。
        Some((last + self.period.div_f64(speed)).max(now.checked_sub(TIMER).unwrap_or(now)).max(due))
    }

    /// 放出一格；`at` 是 [`Self::release_at`]。計時器醒得晚時照排定的時間往下算，速度才不會變慢。
    pub fn released(&mut self, at: Instant) {
        self.released = Some(at);
    }
}

/// 接在連線和模擬之間。連線結束或對局結束時，手上剩的一次全放。
pub fn paced(mut from: mpsc::Receiver<LockstepInbound>, tick_rate_hz: u32, early: crate::early::Early) -> mpsc::Receiver<LockstepInbound> {
    let (to, out) = mpsc::channel(from.max_capacity());
    tokio::spawn(async move {
        let mut clock = Playout::new(tick_rate_hz);
        clock.fixed = std::env::var("OM_PLAYOUT_FRAMES").ok().and_then(|frames| frames.parse().ok());
        let mut held: VecDeque<LockstepInbound> = VecDeque::new();
        let (mut open, mut flush) = (true, false);
        loop {
            while let Some(head) = held.front() {
                let wait = match head {
                    LockstepInbound::TeamTickFrame { msg, .. } if open && !flush => clock.release_at(msg.server_tick, Instant::now()),
                    _ => None,
                };
                if wait.is_some_and(|at| at > Instant::now()) { break; }
                if let Some(at) = wait { clock.released(at); }
                if to.send(held.pop_front().expect("head")).await.is_err() { return; }
            }
            if held.is_empty() {
                flush = false;
                if !open { return; }
            }
            let due = held.front().and_then(|head| match head {
                LockstepInbound::TeamTickFrame { msg, .. } => clock.release_at(msg.server_tick, Instant::now()),
                _ => None,
            });
            tokio::select! {
                item = from.recv(), if open => match item {
                    Some(item) => {
                        if let LockstepInbound::TeamTickFrame { msg, .. } = &item {
                            clock.arrived(msg.server_tick, Instant::now());
                            early.arrived(msg, clock.behind());
                        }
                        flush |= matches!(item, LockstepInbound::MatchTerminated { .. });
                        held.push_back(item);
                    }
                    None => open = false,
                },
                () = to.closed() => return,
                () = async { match due { Some(at) => tokio::time::sleep_until(at.into()).await, None => std::future::pending().await } } => {}
            }
        }
    });
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    /// 三格一包、每 100 毫秒一包：開頭過後每 33 毫秒放一格。
    #[test]
    fn bundles_play_evenly() {
        let start = Instant::now();
        let mut clock = Playout::new(30);
        let mut at = Vec::new();
        for bundle in 0..40_u64 {
            let now = start + Duration::from_millis(bundle * 100);
            for tick in bundle * 3..bundle * 3 + 3 { clock.arrived(tick, now); }
            for tick in bundle * 3..bundle * 3 + 3 { at.push(clock.due(tick).unwrap().max(now)); }
        }
        for pair in at[3..].windows(2) {
            let gap = pair[1].duration_since(pair[0]).as_secs_f64() * 1000.0;
            assert!((32.0..=35.0).contains(&gap), "{gap}");
        }
    }

    /// 每毫秒醒一次地放，回傳每一格放出去的時間（毫秒）。`arrive` 是每一格到的時間。
    fn play(arrive: &[u64], until: u64) -> Vec<u64> {
        let start = Instant::now();
        let (mut clock, mut out, mut next) = (Playout::new(30), Vec::new(), 0);
        for ms in 0..until {
            let now = start + Duration::from_millis(ms);
            while next < arrive.len() && arrive[next] <= ms { clock.arrived(next as u64, now); next += 1; }
            while out.len() < next {
                let at = clock.release_at(out.len() as u64, now).unwrap();
                if at > now { break; }
                clock.released(at);
                out.push(ms);
            }
        }
        out
    }

    /// 斷訊一秒後一次收到 30 格：加速演完，不是跳過去；追平後回到每格 33 毫秒。
    #[test]
    fn a_stall_is_caught_up_by_playing_faster() {
        let arrive: Vec<u64> = (0..200).map(|tick: u64| {
            let bundled = (tick / 3) * 100 + 100;
            if (2000..3000).contains(&bundled) { 3000 } else { bundled }
        }).collect();
        let out = play(&arrive, 7500);
        assert_eq!(out.len(), 200, "一格都沒少");
        let stalled = out.iter().rposition(|at| *at < 3000).unwrap() + 1;
        let burst = out[stalled..].iter().filter(|at| **at < 3010).count();
        assert!(burst <= 4, "一下子放了 {burst} 格");
        let caught = out.iter().enumerate().position(|(tick, at)| *at > 3000 && *at < arrive[tick].max(tick as u64 * 100 / 3 + 100) + 260).unwrap();
        assert!(out[caught] - 3000 < 900, "花了 {} 毫秒追上", out[caught] - 3000);
        // 緩衝在斷訊的紀錄過期後縮回來，之後一樣平穩。
        let end = &out[180..];
        assert!(end.windows(2).all(|pair| (32..=35).contains(&(pair[1] - pair[0]))), "{end:?}");
        let gaps: Vec<_> = out[stalled..].windows(2).map(|pair| pair[1] - pair[0]).collect();
        assert!(gaps.iter().all(|gap| *gap <= 60), "追趕中不再停頓 {gaps:?}");
    }

    #[test]
    fn far_behind_jumps_to_the_present() {
        let arrive: Vec<u64> = (0..300).map(|tick: u64| if tick < 6 { 100 } else { 9900 }).collect();
        let out = play(&arrive, 10_600);
        assert!(out.iter().filter(|at| (9900..9905).contains(*at)).count() > 180, "超過三秒的不演");
    }

    #[test]
    fn frames_that_came_late_go_out_at_once_and_do_not_slow_the_rest() {
        let start = Instant::now();
        let mut clock = Playout::new(30);
        clock.arrived(0, start);
        let back = start + Duration::from_secs(10);
        for tick in 1..=300 { clock.arrived(tick, back); }
        assert!(clock.due(200).unwrap() <= back);
        assert!(clock.due(300).unwrap() <= back + MAX_BUFFER);
    }
}
