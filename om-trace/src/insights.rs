//! 輸出 `.utrace`，用 Unreal Insights 5.6 以上開。

use ri_sdk::{Config, CounterUnit, FrameType, StaticCounter, StaticScope};
use std::path::Path;
use std::sync::atomic::{AtomicI64, Ordering};
use std::time::Duration;

pub use ri_sdk::Timeline as Track;

/// SDK 的時鐘減共用時鐘。
static OFFSET: AtomicI64 = AtomicI64::new(0);

pub struct Session;

impl Session {
    pub fn start(app: &str, file: &Path, every: Duration) -> Result<Self, String> {
        let config = Config::file(file.with_extension("utrace")).app_name(app).flush_interval(every);
        // 當機紀錄由各程式自己做；沒有錄呼叫堆疊，不需要模組清單。
        ri_sdk::init(config.install_panic_hook(false).register_modules(false)).map_err(|e| e.to_string())?;
        OFFSET.store(ri_sdk::now() as i64 - crate::on::now(), Ordering::Relaxed);
        Ok(Self)
    }

    pub fn stop(self) -> Result<(), String> {
        ri_sdk::shutdown();
        Ok(())
    }
}

pub struct Site(StaticScope);

impl Site {
    pub const fn new(name: &'static str, file: &'static str, line: u32) -> Self {
        Self(StaticScope::new(name, file, line))
    }
}

#[inline]
pub fn begin(site: &crate::on::Site) {
    ri_sdk::begin_scope(site.insights.0.id());
}

pub fn begin_named(name: &str) {
    ri_sdk::begin_scope_dynamic(name);
}

#[inline]
pub fn end() {
    ri_sdk::end_scope();
}

pub fn begin_frame() {
    ri_sdk::begin_frame(FrameType::Game);
}

pub fn end_frame() {
    ri_sdk::end_frame(FrameType::Game);
}

pub fn instant(name: &str) {
    ri_sdk::bookmark(name);
}

pub fn thread_name(name: &str) {
    ri_sdk::set_thread_name(name);
}

pub struct Counter(StaticCounter);

impl Counter {
    pub const fn new(name: &'static str) -> Self {
        Self(StaticCounter::new(name))
    }

    pub fn set(&self, value: f64) {
        self.0.get(true, CounterUnit::None).set_float(value);
    }
}

pub fn track(name: &str) -> Track {
    ri_sdk::timeline(name)
}

pub fn span(track: Track, name: &str, start: i64, end: i64) {
    let at = |time: i64| (time + OFFSET.load(Ordering::Relaxed)).max(0) as u64;
    track.begin_scope_dynamic_at(name, at(start));
    track.end_scope_at(at(end));
}
