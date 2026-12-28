//! Measure allocation calls, reallocations and extra peak live bytes in a single-threaded run.
use std::alloc::{GlobalAlloc, Layout, System};
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};
struct Meter;
#[global_allocator]
static M: Meter = Meter;
static ALLOC: AtomicUsize = AtomicUsize::new(0);
static REALLOC: AtomicUsize = AtomicUsize::new(0);
static LIVE: AtomicUsize = AtomicUsize::new(0);
static PEAK: AtomicUsize = AtomicUsize::new(0);
fn add(n: usize) {
    PEAK.fetch_max(LIVE.fetch_add(n, Relaxed) + n, Relaxed);
}
unsafe impl GlobalAlloc for Meter {
    unsafe fn alloc(&self, l: Layout) -> *mut u8 {
        let p = System.alloc(l);
        if !p.is_null() {
            ALLOC.fetch_add(1, Relaxed);
            add(l.size());
        }
        p
    }
    unsafe fn dealloc(&self, p: *mut u8, l: Layout) {
        LIVE.fetch_sub(l.size(), Relaxed);
        System.dealloc(p, l)
    }
    unsafe fn realloc(&self, p: *mut u8, l: Layout, n: usize) -> *mut u8 {
        let p = System.realloc(p, l, n);
        if !p.is_null() {
            REALLOC.fetch_add(1, Relaxed);
            LIVE.fetch_sub(l.size(), Relaxed);
            add(n);
        }
        p
    }
}
pub fn measure(run: impl FnOnce()) -> [usize; 3] {
    let base = LIVE.load(Relaxed);
    PEAK.store(base, Relaxed);
    ALLOC.store(0, Relaxed);
    REALLOC.store(0, Relaxed);
    run();
    assert_eq!(LIVE.load(Relaxed), base);
    [
        ALLOC.load(Relaxed),
        REALLOC.load(Relaxed),
        PEAK.load(Relaxed) - base,
    ]
}
