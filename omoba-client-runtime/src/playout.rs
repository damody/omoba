//! 伺服器每秒約十次把好幾格一起送來；這裡照格率一格一格放給模擬，畫面才不會一頓一頓。
//! 只決定「什麼時候放」，不改內容、不改順序、不丟任何訊息。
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

/// 每一格該在什麼時候放。
pub struct Playout {
    period: Duration,
    origin: Option<(u64, Instant)>,
    /// (到達時間, 這一格比它的名目時間晚多少微秒)
    late: VecDeque<(Instant, i64)>,
    /// 量測用（`OM_PLAYOUT_FRAMES`）：固定只留這麼多格，不管合包隔多久。
    fixed: Option<u32>,
}

impl Playout {
    pub fn new(tick_rate_hz: u32) -> Self {
        Self { period: Duration::from_secs(1) / tick_rate_hz.max(1), origin: None, late: VecDeque::new(), fixed: None }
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
                    LockstepInbound::TeamTickFrame { msg, .. } if open && !flush => clock.due(msg.server_tick),
                    _ => None,
                };
                if wait.is_some_and(|at| at > Instant::now()) { break; }
                if to.send(held.pop_front().expect("head")).await.is_err() { return; }
            }
            if held.is_empty() {
                flush = false;
                if !open { return; }
            }
            let due = held.front().and_then(|head| match head {
                LockstepInbound::TeamTickFrame { msg, .. } => clock.due(msg.server_tick),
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
