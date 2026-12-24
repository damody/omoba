#![cfg(feature = "perfetto")]
//! 開啟時：寫出來的檔案讀得回來，事件、軌道、執行緒都在。

use rperfetto_sdk::protos::{Trace, TYPE_COUNTER, TYPE_SLICE_BEGIN, TYPE_SLICE_END};
use rperfetto_sdk::prost::Message;
use std::collections::BTreeSet;

#[test]
fn a_recording_reads_back() {
    // 還沒開始時叫了也沒事。
    om_trace::scope!("太早");
    om_trace::counter!("太早", 1);
    let folder = std::env::temp_dir().join(format!("om-trace-test-{}", std::process::id()));
    std::env::set_var("OM_TRACE_DIR", &folder);
    let session = om_trace::session!("測試");
    for units in 0..10 {
        om_trace::frame!("畫面");
        { om_trace::scope!("更新"); }
        om_trace::counter!("單位數", units);
    }
    om_trace::instant!("開打");
    let mut laps = om_trace::Laps::start("階段");
    laps.lap("輸入");
    laps.lap("模擬");
    let mut gpu = om_trace::GpuTrack::new("顯示卡");
    gpu.passes([("陰影", 100, 200), ("場景", 200, 900)].into_iter());
    std::thread::Builder::new().name("工人".into()).spawn(|| { om_trace::function!(); }).unwrap().join().unwrap();

    let file = std::fs::read_dir(&folder).unwrap().map(|e| e.unwrap().path()).find(|p| p.extension().is_some_and(|e| e == "pftrace")).unwrap();
    drop(session);

    let trace = Trace::decode(&*std::fs::read(&file).unwrap()).unwrap();
    let (mut names, mut tracks) = (BTreeSet::new(), BTreeSet::new());
    let (mut begins, mut ends, mut counters) = (0, 0, 0);
    for packet in &trace.packet {
        if let Some(track) = &packet.track_descriptor {
            tracks.extend(track.name.clone());
            tracks.extend(track.thread.as_ref().and_then(|t| t.thread_name.clone()));
        }
        let Some(event) = &packet.track_event else { continue };
        match event.r#type {
            Some(TYPE_SLICE_BEGIN) => begins += 1,
            Some(TYPE_SLICE_END) => ends += 1,
            Some(TYPE_COUNTER) => counters += 1,
            _ => {}
        }
        if let Some(name) = &event.name {
            names.insert(name.clone());
        }
    }
    for name in ["畫面", "更新", "開打", "輸入", "模擬", "陰影", "場景", "perfetto::a_recording_reads_back::{{closure}}"] {
        assert!(names.contains(name), "沒有 {name}：{names:?}");
    }
    assert!(!names.contains("太早"));
    for name in ["單位數", "階段", "顯示卡", "工人"] {
        assert!(tracks.contains(name), "沒有軌道 {name}：{tracks:?}");
    }
    assert_eq!((begins, ends, counters), (25, 25, 10));
    std::fs::remove_dir_all(&folder).unwrap();
}
