//! Generated modules contain the real wire writer, recorder and meter at each revision.
#![allow(dead_code)]
use omoba_core::game_proto::{renderer_ipc_envelope::Payload, RendererIpcEnvelope, TeamPresentationSnapshot};
use omoba_core::renderer_protocol as presentation_bridge;
use presentation_bridge::{MAX_PRESENTATION_FRAME_BYTES, PRESENTATION_MAGIC, PRESENTATION_PROTOCOL_VERSION};
use prost::Message;
use std::{hint::black_box, sync::Arc, time::Instant};
use tokio::{io::AsyncWriteExt, sync::Mutex};

mod after;
mod before;
#[cfg(feature = "counts")]
#[path = "../../scripts/bench/heap.rs"]
mod heap;

#[derive(Debug)]
enum ClientRuntimeError {
    Ipc(String),
}

const N: usize = 480; // Eight complete meter windows.

macro_rules! sample {
    ($version:ident, $record:expr, $runtime:expr, $frame:expr, $scratch:ident $(, $extra:expr)?) => {{
        use $version::{meter::PresentationIpcMeter, recording::*, write_measured};
        let path = std::env::temp_dir().join(format!("ipc-{}.omenv", std::process::id()));
        let recorder = $record.then(|| Arc::new(EnvelopeRecorder::create(&path).unwrap()));
        let meter = Mutex::new(PresentationIpcMeter::new(1, 1, 1));
        let frame = &$frame;
        let mut wire = Vec::with_capacity(frame.encoded_len() + 4);
        #[allow(unused_mut)]
        let mut $scratch = Vec::<u8>::new();
        let mut batch = || {
            $runtime.block_on(async {
                for _ in 0..N {
                    wire.clear();
                    write_measured(&mut wire, $($extra,)? frame, &meter, recorder.as_ref())
                        .await
                        .unwrap();
                    black_box(&wire);
                }
            })
        };
        batch();
        #[cfg(feature = "counts")]
        let result = heap::measure(batch);
        #[cfg(not(feature = "counts"))]
        let result = {
            let start = Instant::now();
            batch();
            start.elapsed().as_micros()
        };
        assert_eq!(wire[..4], (frame.encoded_len() as u32).to_be_bytes());
        assert_eq!(wire[4..], frame.encode_to_vec());
        drop(recorder);
        if $record {
            let rows = read_recording(&path).unwrap();
            std::fs::remove_file(&path).unwrap();
            assert_eq!(rows.len(), 2 * N);
            assert!(rows.iter().all(|(_, row)| row == frame));
        }
        (result, $scratch.capacity())
    }};
}

fn main() {
    let now = Instant::now();
    let mut a = before::meter::PresentationIpcMeter::new(1, 1, 1);
    let mut b = after::meter::PresentationIpcMeter::new(1, 1, 1);
    assert_eq!(a.enable_line(), b.enable_line());
    for i in 0..180 {
        let t = now + std::time::Duration::from_micros(if i < 61 { 0 } else { i });
        assert_eq!(a.observe_send_at(i + 1, t), b.observe_send_at(i + 1, t));
        assert_eq!(a.observe_receive_at(i, t), b.observe_receive_at(i, t));
    }
    let runtime = tokio::runtime::Builder::new_current_thread().build().unwrap();
    let frame = RendererIpcEnvelope {
        magic: PRESENTATION_MAGIC,
        protocol_version: PRESENTATION_PROTOCOL_VERSION,
        sequence: 42,
        payload: Some(Payload::Snapshot(TeamPresentationSnapshot {
            removed_render_ids: (1..=1024).collect(),
            ..Default::default()
        })),
        ..Default::default()
    };
    println!("N={N} frame={} B, (alloc/realloc/peak or us, retained B)", frame.encoded_len());
    for record in [false, true] {
        for _ in 0..if cfg!(feature = "counts") { 1 } else { 3 } {
            for old in [true, false, false, true] {
                let stats = if old {
                    sample!(before, record, runtime, frame, scratch)
                } else {
                    sample!(after, record, runtime, frame, scratch, &mut scratch)
                };
                println!("record={record} old={old} {stats:?}");
            }
        }
    }
}
