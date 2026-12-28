//! Wall time of named pieces inside one tick, for a measurement (`moba-tick-bench`). Only a build
//! with the `tick-probe` feature has it; in any other a span is nothing at all.
#[cfg(feature = "tick-probe")]
mod probe {
    use std::sync::Mutex;
    use std::time::Instant;

    static ROWS: Mutex<Vec<(&'static str, u128)>> = Mutex::new(Vec::new());
    static COUNTS: Mutex<Vec<(&'static str, u64)>> = Mutex::new(Vec::new());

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
            let ns = self.1.elapsed().as_nanos();
            if let Ok(mut rows) = ROWS.lock() {
                match rows.iter_mut().find(|row| row.0 == self.0) { Some(row) => row.1 += ns, None => rows.push((self.0, ns)) }
            }
            if let Ok(mut rows) = COUNTS.lock() {
                match rows.iter_mut().find(|row| row.0 == self.0) { Some(row) => row.1 += 1, None => rows.push((self.0, 1)) }
            }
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

    /// How often each tally ran since the last call.
    pub fn take_counts() -> Vec<(&'static str, u64)> {
        COUNTS.lock().map(|mut rows| std::mem::take(&mut *rows)).unwrap_or_default()
    }

    /// What was timed since the last call.
    pub fn take() -> Vec<(&'static str, u128)> {
        ROWS.lock().map(|mut rows| std::mem::take(&mut *rows)).unwrap_or_default()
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
