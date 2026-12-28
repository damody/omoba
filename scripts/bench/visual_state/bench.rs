#![allow(dead_code)]
mod new;
mod old;
include!("fixed.rs");
use std::hint::black_box;
#[cfg(count)]
#[path = "../../scripts/bench/heap.rs"]
mod heap;
macro_rules! encode {
    ($m:ident,$i:expr,$phase:expr,$raw:expr) => {{
        use $m::*;
        let i: u32 = $i;
        let a = AttackVisualState {
            sequence: i,
            phase: $phase,
            paused: i & 1 != 0,
            critical: i & 2 != 0,
            elapsed_raw: i64::from(i % 1025),
            duration_raw: 1024,
        };
        let ch = if i & 1 == 0 {
            ChannelVisualState::Recall
        } else {
            ChannelVisualState::None
        };
        (
            black_box(a).encode(),
            black_box(ch).encode(),
            encode_range(black_box(Fixed64::from_raw($raw))),
        )
    }};
}
#[test]
fn parity() {
    for i in 0..65536u32 {
        let phase = [1, 2, 0, 255][i as usize % 4];
        let raw = [-1, 0, 1, 1024000000, 1024000001, i64::MAX, i64::MIN][i as usize % 7];
        let result = encode!(new, i, phase, raw);
        assert_eq!(result, encode!(old, i, phase, raw));
        if let Some(v) = result.0 {
            assert_eq!(
                new::AttackVisualState::decode(&v)
                    .unwrap()
                    .encode()
                    .unwrap(),
                v
            );
        }
        assert_eq!(
            new::ChannelVisualState::decode(&result.1).unwrap().encode(),
            result.1
        );
        if let Some(v) = result.2 {
            assert_eq!(new::decode_range(&v), Some(Fixed64::from_raw(raw)));
        }
    }
    assert_eq!(
        old::AttackVisualState::default().encode(),
        new::AttackVisualState::default().encode()
    );
}
macro_rules! batch {
    ($m:ident) => {{
        for i in 0..100000u32 {
            black_box(encode!($m, i, 1 + (i % 2) as u8, i.into()));
        }
    }};
}
fn main() {
    let runs: [fn(); 2] = [|| batch!(old), || batch!(new)];
    for f in runs {
        f();
    }
    #[cfg(count)]
    for f in runs {
        println!("alloc realloc peak {:?}", heap::measure(f));
    }
    #[cfg(not(count))]
    {
        let mut times = [[0u128; 15]; 2];
        for k in 0..15 {
            for j in 0..2 {
                let i = (k + j) % 2;
                let t = std::time::Instant::now();
                runs[i]();
                times[i][k] = t.elapsed().as_nanos();
            }
        }
        for mut ts in times {
            ts.sort();
            println!("median ns {}", ts[7]);
        }
    }
}
