//! 輸出 `.pftrace`，用 <https://ui.perfetto.dev> 開。

use rperfetto_sdk::{self as pf, Category, InitArgs, SessionConfig, TracingSession};
use std::path::Path;
use std::sync::atomic::{AtomicI64, Ordering};
use std::sync::mpsc::{channel, RecvTimeoutError, Sender};
use std::sync::OnceLock;
use std::thread::JoinHandle;
use std::time::Duration;

pub use pf::Track;

static OMOBA: Category = Category::new("omoba");
/// SDK 的時鐘減共用時鐘。
static OFFSET: AtomicI64 = AtomicI64::new(0);

pub struct Session {
    stop: Sender<()>,
    flusher: JoinHandle<Result<(), String>>,
}

impl Session {
    pub fn start(app: &str, file: &Path, every: Duration) -> Result<Self, String> {
        let text = |e: pf::Error| e.to_string();
        let file = file.with_extension("pftrace");
        pf::init(InitArgs { process_name: Some(app.to_owned()), ..InitArgs::default() }).map_err(text)?;
        let session = TracingSession::start(SessionConfig { output_file: Some(file.clone()), ..SessionConfig::default() }).map_err(text)?;
        OFFSET.store(pf::now_ns() as i64 - crate::on::now(), Ordering::Relaxed);
        let (stop, stopped) = channel();
        let flusher = std::thread::Builder::new().name("om-trace".into()).spawn(move || {
            while stopped.recv_timeout(every) == Err(RecvTimeoutError::Timeout) {
                session.flush();
            }
            let done = session.stop_and_write(&file).map_err(|e| e.to_string());
            pf::shutdown();
            done
        });
        Ok(Self { stop, flusher: flusher.map_err(|e| e.to_string())? })
    }

    pub fn stop(self) -> Result<(), String> {
        drop(self.stop);
        self.flusher.join().map_err(|_| "寫檔的執行緒中斷了".to_owned())?
    }
}

#[inline]
pub fn begin(site: &crate::on::Site) {
    begin_named(site.name);
}

#[inline]
pub fn begin_named(name: &str) {
    pf::slice_begin(&OMOBA, name, &[]);
}

#[inline]
pub fn end() {
    pf::slice_end(&OMOBA);
}

pub fn instant(name: &str) {
    pf::instant(&OMOBA, name, &[]);
}

pub fn thread_name(name: &str) {
    pf::set_thread_name(name);
}

pub struct Counter {
    name: &'static str,
    track: OnceLock<pf::CounterTrack>,
}

impl Counter {
    pub const fn new(name: &'static str) -> Self {
        Self { name, track: OnceLock::new() }
    }

    pub fn set(&self, value: f64) {
        pf::counter(&OMOBA, *self.track.get_or_init(|| pf::CounterTrack::new(self.name)), value);
    }
}

pub fn track(name: &str) -> Track {
    Track::named(name)
}

pub fn span(track: Track, name: &str, start: i64, end: i64) {
    let at = |time: i64| (time + OFFSET.load(Ordering::Relaxed)).max(0) as u64;
    pf::slice_begin_on_at(&OMOBA, track, at(start), name, &[]);
    pf::slice_end_on_at(&OMOBA, track, at(end));
}
