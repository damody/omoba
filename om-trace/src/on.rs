//! 至少開了一個後端時的實作。

use crate::perfetto as backend;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::OnceLock;
use std::time::{Duration, Instant};

/// 啟動腳本會直接停掉後端，來不及收尾，所以定期把各執行緒的緩衝交出去寫檔。
/// SDK 的檔案另有 256 KB 緩衝要滿了才寫，被停掉時會少掉那一段；正常結束則是完整的。
const FLUSH_EVERY: Duration = Duration::from_millis(500);

static ENABLED: AtomicBool = AtomicBool::new(false);

#[inline(always)]
pub fn enabled() -> bool {
    ENABLED.load(Ordering::Relaxed)
}

/// 錄製中；丟掉時收尾。
pub struct Session(Option<backend::Session>);

pub fn start_from_env(app: &str) -> Session {
    let Some(folder) = std::env::var_os("OM_TRACE_DIR").filter(|v| !v.is_empty()).map(PathBuf::from) else { return Session(None) };
    let name = format!("{app}-{}", std::process::id());
    match std::fs::create_dir_all(&folder).map_err(|e| e.to_string()).and_then(|()| backend::Session::start(app, &folder.join(name), FLUSH_EVERY)) {
        Ok(session) => {
            ENABLED.store(true, Ordering::Release);
            Session(Some(session))
        }
        Err(error) => {
            eprintln!("om-trace：不能錄到 {}：{error}", folder.display());
            Session(None)
        }
    }
}

impl Drop for Session {
    fn drop(&mut self) {
        if let Some(session) = self.0.take() {
            ENABLED.store(false, Ordering::Release);
            if let Err(error) = session.stop() {
                eprintln!("om-trace：收尾失敗：{error}");
            }
        }
    }
}

#[must_use = "丟掉時範圍就結束了"]
pub struct Scope {
    open: bool,
    /// 開始與結束要在同一個執行緒。
    _here: std::marker::PhantomData<*const ()>,
}

#[inline]
pub fn scope(name: &'static str) -> Scope {
    let open = enabled();
    if open {
        backend::begin(name);
    }
    Scope { open, _here: std::marker::PhantomData }
}

impl Drop for Scope {
    #[inline]
    fn drop(&mut self) {
        if self.open {
            backend::end();
        }
    }
}

pub struct Counter {
    name: &'static str,
    track: OnceLock<backend::CounterTrack>,
}

impl Counter {
    pub const fn new(name: &'static str) -> Self {
        Self { name, track: OnceLock::new() }
    }

    pub fn set(&self, value: f64) {
        backend::counter(*self.track.get_or_init(|| backend::counter_track(self.name)), value);
    }
}

pub fn instant(name: &'static str) {
    if enabled() {
        backend::instant(name);
    }
}

pub fn thread_name(name: &str) {
    if enabled() {
        backend::thread_name(name);
    }
}

pub struct Laps {
    track: &'static str,
    handle: Option<backend::Track>,
    last: Instant,
}

impl Laps {
    pub fn start(track: &'static str) -> Self {
        Self { track, handle: enabled().then(|| backend::track(track)), last: Instant::now() }
    }

    /// 從現在重新開始算，不記前面那一段。
    pub fn restart(&mut self) {
        *self = Self::start(self.track);
    }

    pub fn lap(&mut self, name: &str) {
        let now = Instant::now();
        let from = std::mem::replace(&mut self.last, now);
        if let Some(track) = self.handle.filter(|_| enabled()) {
            let end = backend::now();
            backend::span(track, name, end.saturating_sub((now - from).as_nanos() as u64), end);
        }
    }
}

pub struct GpuTrack {
    name: &'static str,
    handle: Option<backend::Track>,
    /// 追蹤時鐘減顯示卡時鐘。讀結果一定晚於做完，所以看過最小的差最接近真值。
    offset: Option<i64>,
    /// 上一段的結尾；推估值變小時，新的一段不能疊到舊的上面。
    last: u64,
}

impl GpuTrack {
    pub const fn new(name: &'static str) -> Self {
        Self { name, handle: None, offset: None, last: 0 }
    }

    /// 一格裡各段的（名稱、開始、結束），顯示卡時鐘的奈秒，照時間排好。在確定做完之後呼叫。
    pub fn passes<'a>(&mut self, passes: impl Iterator<Item = (&'a str, u64, u64)>) {
        if !enabled() {
            return;
        }
        let passes: Vec<_> = passes.collect();
        let Some(done) = passes.iter().map(|p| p.2).max() else { return };
        let seen = backend::now() as i64 - done as i64;
        let offset = self.offset.map_or(seen, |known| known.min(seen));
        self.offset = Some(offset);
        let track = *self.handle.get_or_insert_with(|| backend::track(self.name));
        for (name, start, end) in passes {
            let start = ((start as i64 + offset).max(0) as u64).max(self.last);
            let end = ((end as i64 + offset).max(0) as u64).max(start);
            backend::span(track, name, start, end);
            self.last = end;
        }
    }
}
