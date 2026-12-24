//! 輸出 `.pftrace`，用 <https://ui.perfetto.dev> 開。

use rperfetto_sdk::{self as pf, Category, InitArgs, SessionConfig, TracingSession};
use std::path::Path;
use std::sync::mpsc::{channel, RecvTimeoutError, Sender};
use std::thread::JoinHandle;
use std::time::Duration;

pub use pf::{CounterTrack, Track};

static OMOBA: Category = Category::new("omoba");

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
pub fn begin(name: &str) {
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

pub fn counter_track(name: &str) -> CounterTrack {
    CounterTrack::new(name)
}

pub fn counter(track: CounterTrack, value: f64) {
    pf::counter(&OMOBA, track, value);
}

pub fn track(name: &str) -> Track {
    Track::named(name)
}

pub fn now() -> u64 {
    pf::now_ns()
}

pub fn span(track: Track, name: &str, start: u64, end: u64) {
    pf::slice_begin_on_at(&OMOBA, track, start, name, &[]);
    pf::slice_end_on_at(&OMOBA, track, end);
}
