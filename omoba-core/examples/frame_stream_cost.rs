//! 用錄下的一場（evidence/pN/team-T-runtime）重算每格封包內容：總量、還原是否一致、每種內容占多少。
//!   cargo run --release --example frame_stream_cost --features kcp -- 目錄 [從第幾格] [幾格]
use omoba_core::game_proto::*;
use omoba_core::runtime::team_link::frame_stream::FrameStream;
use prost::Message;
use std::collections::BTreeMap;

/// 每三格一包，每包加上 KCP 與 UDP 之外的標頭約 29 B。
const PER_BUNDLE: usize = 3;

fn cost(start: &TeamGameStart, frames: &[TeamTickFrame], from: usize, check: bool, cut: &(dyn Fn(&mut TeamTickFrame) + Sync)) -> Vec<usize> {
    let (mut here, mut there) = (FrameStream::default(), FrameStream::default());
    here.start(start);
    there.start(start);
    let mut out = Vec::new();
    for (i, frame) in frames.iter().enumerate() {
        let mut frame = frame.clone();
        frame.padding.clear();
        cut(&mut frame);
        let size = match here.encode(&frame) {
            Some(bytes) => {
                if check { assert!(there.decode(&bytes).as_ref() == Some(&frame), "第 {i} 格還原後不同"); }
                bytes.len()
            }
            None => {
                eprintln!("第 {i} 格原樣送");
                here.raw(&frame);
                if check { there.raw(&frame); }
                frame.encoded_len()
            }
        };
        if i >= from { out.push(size + 5); }
    }
    out
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let read = |name: &str| std::fs::read(std::path::Path::new(&args[1]).join(name)).expect(name);
    let start = TeamGameStart::decode(&read("team-start.capture")[..]).expect("start");
    let bytes = read("team-frame.capture");
    let number = |i: usize, or: usize| args.get(i).and_then(|v| v.parse().ok()).unwrap_or(or);
    let (from, take) = (number(2, 600), number(3, 600));
    let mut frames = Vec::new();
    let mut at = 0;
    while at + 4 <= bytes.len() && frames.len() < from + take {
        let n = u32::from_be_bytes(bytes[at..at + 4].try_into().unwrap()) as usize;
        if at + 4 + n > bytes.len() { break; }
        frames.push(TeamTickFrame::decode(&bytes[at + 4..at + 4 + n]).expect("frame"));
        at += 4 + n;
    }
    let from = from.min(frames.len() / 2);
    let all = cost(&start, &frames, from, true, &|_| {});
    let sum: usize = all.iter().sum();
    let packets: usize = all.chunks(PER_BUNDLE).map(|c| c.iter().sum::<usize>().div_ceil(1371)).sum();
    let seconds = all.len() as f64 / 30.0;
    println!("{} 格，平均每格 {} B，最大 {} B；{:.1} KB/秒，約 {:.1} 包/秒；還原全部一致", all.len(), sum / all.len(),
        all.iter().max().unwrap(), sum as f64 / seconds / 1000.0, packets as f64 / seconds);
    let mut raw = BTreeMap::<u32, (usize, usize)>::new();
    for event in frames[from..].iter().flat_map(|f| f.step.iter()).flat_map(|s| &s.public_events) {
        let row = raw.entry(event.event_kind).or_default();
        row.0 += 1;
        row.1 += event.sanitized_payload.len();
    }
    let n = all.len();
    let part = |name: String, cut: &(dyn Fn(&mut TeamTickFrame) + Sync)| {
        let left: usize = cost(&start, &frames, from, false, cut).iter().sum();
        (sum as i64 - left as i64, name)
    };
    let mut rows: Vec<(i64, String)> = std::thread::scope(|scope| {
        let part = &part;
        let mut jobs: Vec<_> = raw.iter().map(|(&kind, &(count, bytes))| scope.spawn(move || part(
            format!("事件 {kind:>10}（每格 {:.1} 筆、原始 {} B）", count as f64 / n as f64, bytes / n),
            &|f| if let Some(s) = &mut f.step { s.public_events.retain(|e| e.event_kind != kind) }))).collect();
        jobs.push(scope.spawn(move || part("現身／消失".into(), &|f| f.pre_step = None)));
        jobs.push(scope.spawn(move || part("格末修正".into(), &|f| f.post_step = None)));
        jobs.into_iter().map(|job| job.join().unwrap()).collect()
    });
    rows.sort_by_key(|row| -row.0);
    for (saved, name) in rows { println!("{:>7.1} B/格  {name}", saved as f64 / n as f64); }
}
