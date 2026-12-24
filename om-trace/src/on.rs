//! 至少開了一個後端時的實作。

#[cfg(feature = "insights")]
use crate::insights;
#[cfg(feature = "perfetto")]
use crate::perfetto;
use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};

/// 定期把各執行緒的緩衝交出去寫檔。perfetto 的 SDK 另有 256 KB 緩衝，滿了或收尾時才寫進檔案。
const FLUSH_EVERY: Duration = Duration::from_millis(500);
/// 啟動腳本是直接停掉程序的，停之前先在追蹤資料夾放這個檔；看到就收尾，檔案才完整。
const STOP_FILE: &str = "stop";
const STOP_POLL: Duration = Duration::from_millis(200);

static ENABLED: AtomicBool = AtomicBool::new(false);

#[inline(always)]
pub fn enabled() -> bool {
    ENABLED.load(Ordering::Relaxed)
}

/// 每個編進來的後端各做一次。
macro_rules! each {
    ($f:ident($($a:expr),*)) => {{
        #[cfg(feature = "perfetto")]
        perfetto::$f($($a),*);
        #[cfg(feature = "insights")]
        insights::$f($($a),*);
    }};
}

/// 共用的時鐘；各後端在開始錄製時量好和自己時鐘的差。
pub(crate) fn now() -> i64 {
    static BASE: OnceLock<Instant> = OnceLock::new();
    BASE.get_or_init(Instant::now).elapsed().as_nanos() as i64
}

/// 錄製中；丟掉時收尾。
pub struct Session(Arc<Mutex<Backends>>);

impl Drop for Session {
    fn drop(&mut self) {
        finish(&self.0);
    }
}

fn finish(backends: &Mutex<Backends>) {
    backends.lock().unwrap_or_else(|e| e.into_inner()).stop();
}

#[derive(Default)]
struct Backends {
    #[cfg(feature = "perfetto")]
    perfetto: Option<perfetto::Session>,
    #[cfg(feature = "insights")]
    insights: Option<insights::Session>,
}

pub fn start_from_env(app: &str) -> Session {
    let mut session = Backends::default();
    let done = |session| Session(Arc::new(Mutex::new(session)));
    let Some(folder) = std::env::var_os("OM_TRACE_DIR").filter(|v| !v.is_empty()).map(PathBuf::from) else { return done(session) };
    let tell = |error: String| eprintln!("om-trace：不能錄到 {}：{error}", folder.display());
    if let Err(error) = std::fs::create_dir_all(&folder) {
        tell(error.to_string());
        return done(session);
    }
    let file = folder.join(format!("{app}-{}", std::process::id()));
    #[cfg(feature = "perfetto")]
    {
        session.perfetto = perfetto::Session::start(app, &file, FLUSH_EVERY).map_err(tell).ok();
    }
    #[cfg(feature = "insights")]
    {
        session.insights = insights::Session::start(app, &file, FLUSH_EVERY).map_err(tell).ok();
    }
    let recording = session.recording();
    ENABLED.store(recording, Ordering::Release);
    let session = done(session);
    if recording {
        let (backends, stop) = (session.0.clone(), folder.join(STOP_FILE));
        let watch = move || {
            while enabled() && !stop.exists() {
                std::thread::sleep(STOP_POLL);
            }
            finish(&backends);
        };
        if let Err(error) = std::thread::Builder::new().name("om-trace-stop".into()).spawn(watch) {
            eprintln!("om-trace：不能等停止錄製的檔：{error}");
        }
    }
    session
}

impl Backends {
    fn recording(&self) -> bool {
        let mut any = false;
        #[cfg(feature = "perfetto")]
        {
            any |= self.perfetto.is_some();
        }
        #[cfg(feature = "insights")]
        {
            any |= self.insights.is_some();
        }
        any
    }
}

impl Backends {
    fn stop(&mut self) {
        if !self.recording() {
            return;
        }
        ENABLED.store(false, Ordering::Release);
        #[cfg(feature = "perfetto")]
        if let Some(Err(error)) = self.perfetto.take().map(perfetto::Session::stop) {
            eprintln!("om-trace：收尾失敗：{error}");
        }
        #[cfg(feature = "insights")]
        if let Some(Err(error)) = self.insights.take().map(insights::Session::stop) {
            eprintln!("om-trace：收尾失敗：{error}");
        }
    }
}

/// 一個埋點的位置。
pub struct Site {
    #[cfg_attr(not(feature = "perfetto"), allow(dead_code))]
    pub(crate) name: &'static str,
    #[cfg(feature = "insights")]
    pub(crate) insights: insights::Site,
}

impl Site {
    #[cfg_attr(not(feature = "insights"), allow(unused_variables))]
    pub const fn new(name: &'static str, file: &'static str, line: u32) -> Self {
        Self {
            name,
            #[cfg(feature = "insights")]
            insights: insights::Site::new(name, file, line),
        }
    }
}

#[must_use = "丟掉時範圍就結束了"]
pub struct Scope {
    open: bool,
    /// 開始與結束要在同一個執行緒。
    _here: std::marker::PhantomData<*const ()>,
}

impl Scope {
    fn new(open: bool) -> Self {
        Self { open, _here: std::marker::PhantomData }
    }
}

#[inline]
pub fn scope(site: &'static Site) -> Scope {
    let open = enabled();
    if open {
        each!(begin(site));
    }
    Scope::new(open)
}

pub fn scope_named(name: &'static str) -> Scope {
    let open = enabled();
    if open {
        each!(begin_named(name));
    }
    Scope::new(open)
}

impl Drop for Scope {
    #[inline]
    fn drop(&mut self) {
        if self.open {
            each!(end());
        }
    }
}

#[must_use = "丟掉時這一格就結束了"]
pub struct Frame {
    #[cfg(feature = "insights")]
    open: bool,
    _scope: Scope,
}

pub fn frame(site: &'static Site) -> Frame {
    #[cfg(feature = "insights")]
    let open = enabled();
    #[cfg(feature = "insights")]
    if open {
        insights::begin_frame();
    }
    Frame {
        #[cfg(feature = "insights")]
        open,
        _scope: scope(site),
    }
}

#[cfg(feature = "insights")]
impl Drop for Frame {
    fn drop(&mut self) {
        if self.open {
            insights::end_frame();
        }
    }
}

pub struct Counter {
    #[cfg(feature = "perfetto")]
    perfetto: perfetto::Counter,
    #[cfg(feature = "insights")]
    insights: insights::Counter,
}

impl Counter {
    pub const fn new(name: &'static str) -> Self {
        Self {
            #[cfg(feature = "perfetto")]
            perfetto: perfetto::Counter::new(name),
            #[cfg(feature = "insights")]
            insights: insights::Counter::new(name),
        }
    }

    pub fn set(&self, value: f64) {
        #[cfg(feature = "perfetto")]
        self.perfetto.set(value);
        #[cfg(feature = "insights")]
        self.insights.set(value);
    }
}

pub fn instant(name: &'static str) {
    if enabled() {
        each!(instant(name));
    }
}

pub fn thread_name(name: &str) {
    if enabled() {
        each!(thread_name(name));
    }
}

/// 自訂軌道；同名的是同一條。
#[derive(Clone, Copy)]
struct Track {
    #[cfg(feature = "perfetto")]
    perfetto: perfetto::Track,
    #[cfg(feature = "insights")]
    insights: insights::Track,
}

impl Track {
    fn named(name: &'static str) -> Self {
        static KNOWN: Mutex<Option<HashMap<&'static str, Track>>> = Mutex::new(None);
        *KNOWN.lock().unwrap_or_else(|e| e.into_inner()).get_or_insert_default().entry(name).or_insert_with(|| Track {
            #[cfg(feature = "perfetto")]
            perfetto: perfetto::track(name),
            #[cfg(feature = "insights")]
            insights: insights::track(name),
        })
    }

    fn span(self, name: &str, start: i64, end: i64) {
        #[cfg(feature = "perfetto")]
        perfetto::span(self.perfetto, name, start, end);
        #[cfg(feature = "insights")]
        insights::span(self.insights, name, start, end);
    }
}

pub struct Laps {
    track: &'static str,
    handle: Option<Track>,
    last: i64,
}

impl Laps {
    pub fn start(track: &'static str) -> Self {
        Self { track, handle: enabled().then(|| Track::named(track)), last: now() }
    }

    /// 從現在重新開始算，不記前面那一段。
    pub fn restart(&mut self) {
        *self = Self::start(self.track);
    }

    pub fn lap(&mut self, name: &str) {
        let end = now();
        let start = std::mem::replace(&mut self.last, end);
        if let Some(track) = self.handle.filter(|_| enabled()) {
            track.span(name, start, end);
        }
    }
}

pub struct GpuTrack {
    name: &'static str,
    /// 共用時鐘減顯示卡時鐘。讀結果一定晚於做完，所以看過最小的差最接近真值。
    offset: Option<i64>,
    /// 上一段的結尾；推估值變小時，新的一段不能疊到舊的上面。
    last: i64,
}

impl GpuTrack {
    pub const fn new(name: &'static str) -> Self {
        Self { name, offset: None, last: 0 }
    }

    /// 一格裡各段的（名稱、開始、結束），顯示卡時鐘的奈秒，照時間排好。在確定做完之後呼叫。
    pub fn passes<'a>(&mut self, passes: impl Iterator<Item = (&'a str, u64, u64)>) {
        if !enabled() {
            return;
        }
        let passes: Vec<_> = passes.collect();
        let Some(done) = passes.iter().map(|p| p.2).max() else { return };
        let seen = now() - done as i64;
        let offset = self.offset.map_or(seen, |known| known.min(seen));
        self.offset = Some(offset);
        let track = Track::named(self.name);
        for (name, start, end) in passes {
            let start = (start as i64 + offset).max(self.last);
            let end = (end as i64 + offset).max(start);
            track.span(name, start, end);
            self.last = end;
        }
    }
}
