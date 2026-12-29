//! Wall time of named pieces inside one tick, for a measurement (`moba-tick-bench`). Only a build
//! with the `tick-probe` feature has it; in any other a span is nothing at all.
#[cfg(feature = "tick-probe")]
mod probe {
    use std::sync::Mutex;
    use std::time::Instant;

    use std::sync::atomic::{AtomicU64, AtomicUsize, Ordering::Relaxed};

    static ROWS: Mutex<Vec<(&'static str, u128)>> = Mutex::new(Vec::new());

    /// The tallies: a place for each name (by its address), found without a lock. A tally that waited for
    /// one would cost more than most of what it times.
    struct Place { name: AtomicUsize, size: AtomicUsize, ns: AtomicU64, count: AtomicU64 }
    static PLACES: [Place; 256] = [const { Place { name: AtomicUsize::new(0), size: AtomicUsize::new(0), ns: AtomicU64::new(0), count: AtomicU64::new(0) } }; 256];

    impl Place {
        fn of(name: &'static str) -> Option<&'static Self> {
            let address = name.as_ptr() as usize;
            let first = (address >> 3) % PLACES.len();
            (0..PLACES.len()).map(|step| &PLACES[(first + step) % PLACES.len()]).find(|place| {
                let held = place.name.load(Relaxed);
                held == address || held == 0 && match place.name.compare_exchange(0, address, Relaxed, Relaxed) {
                    // Whoever took the place says how long the name is; until then nobody reads it.
                    Ok(_) => { place.size.store(name.len(), std::sync::atomic::Ordering::Release); true }
                    Err(other) => other == address,
                }
            })
        }
    }

    pub struct Span(&'static str, Instant);
    /// As [`Span`], for a piece that runs many times a tick: its times add up.
    pub struct Tally(&'static str, Instant);

    /// Times until the value drops. Spans of one name on several workers are kept as the longest.
    #[must_use]
    pub fn span(name: &'static str) -> Span { Span(name, Instant::now()) }

    #[must_use]
    pub fn tally(name: &'static str) -> Tally { Tally(name, Instant::now()) }

    impl Drop for Tally {
        fn drop(&mut self) {
            let ns = self.1.elapsed().as_nanos() as u64;
            if let Some(place) = Place::of(self.0) { place.ns.fetch_add(ns, Relaxed); place.count.fetch_add(1, Relaxed); }
        }
    }

    impl Drop for Span {
        fn drop(&mut self) {
            let ns = self.1.elapsed().as_nanos();
            if let Ok(mut rows) = ROWS.lock() {
                match rows.iter_mut().find(|row| row.0 == self.0) {
                    Some(row) => row.1 = row.1.max(ns),
                    None => rows.push((self.0, ns)),
                }
            }
        }
    }

    /// The tallies since the last call: name, ns, how often. One name written at two places is one row.
    fn tallies(take: fn(&Place) -> &AtomicU64) -> Vec<(&'static str, u64)> {
        let mut rows: Vec<(&'static str, u64)> = Vec::new();
        for place in &PLACES {
            let size = place.size.load(std::sync::atomic::Ordering::Acquire);
            if size == 0 { continue; }
            let (address, value) = (place.name.load(Relaxed), take(place).swap(0, Relaxed));
            if value == 0 { continue; }
            // SAFETY: the address and the size of one `&'static str`, both from the same writer.
            let name = unsafe { std::str::from_utf8_unchecked(std::slice::from_raw_parts(address as *const u8, size)) };
            match rows.iter_mut().find(|row| row.0 == name) { Some(row) => row.1 += value, None => rows.push((name, value)) }
        }
        rows
    }

    /// How often each tally ran since the last call.
    pub fn take_counts() -> Vec<(&'static str, u64)> { tallies(|place| &place.count) }

    /// What was timed since the last call.
    pub fn take() -> Vec<(&'static str, u128)> {
        let mut rows = ROWS.lock().map(|mut rows| std::mem::take(&mut *rows)).unwrap_or_default();
        rows.extend(tallies(|place| &place.ns).into_iter().map(|(name, ns)| (name, u128::from(ns))));
        rows
    }
}

#[cfg(not(feature = "tick-probe"))]
mod probe {
    pub struct Span;
    // A caller may end a span early by dropping it.
    impl Drop for Span { #[inline(always)] fn drop(&mut self) {} }
    #[must_use]
    #[inline(always)]
    pub fn span(_: &'static str) -> Span { Span }
    #[must_use]
    #[inline(always)]
    pub fn tally(_: &'static str) -> Span { Span }
}

pub use probe::*;
