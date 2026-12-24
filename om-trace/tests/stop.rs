#![cfg(any(feature = "perfetto", feature = "insights"))]
//! 啟動腳本停掉程序之前會放 `stop` 檔：看到就把檔案寫完整，之後的埋點不再錄、也不出錯。

use std::time::{Duration, Instant};

#[test]
fn a_stop_file_finishes_the_recording() {
    let folder = std::env::temp_dir().join(format!("om-trace-stop-{}", std::process::id()));
    std::env::set_var("OM_TRACE_DIR", &folder);
    let session = om_trace::session!("測試");
    assert!(om_trace::on::enabled());
    om_trace::scope!("停的時候還開著");
    for _ in 0..100 {
        om_trace::scope!("範圍");
    }
    std::fs::write(folder.join("stop"), "").unwrap();
    let begun = Instant::now();
    while om_trace::on::enabled() {
        assert!(begun.elapsed() < Duration::from_secs(5), "沒有停");
        std::thread::sleep(Duration::from_millis(20));
    }
    // 啟動腳本只等 1.5 秒。
    std::thread::sleep(Duration::from_millis(1000));
    let sizes = || -> Vec<u64> { std::fs::read_dir(&folder).unwrap().map(|e| e.unwrap().metadata().unwrap().len()).collect() };
    let written = sizes();
    om_trace::instant!("停了以後");
    drop(session);
    assert_eq!(written, sizes(), "停了以後檔案不該再變");
    #[cfg(feature = "perfetto")]
    {
        use rperfetto_sdk::protos::{Trace, TYPE_SLICE_BEGIN};
        use rperfetto_sdk::prost::Message;
        let file = std::fs::read_dir(&folder).unwrap().map(|e| e.unwrap().path()).find(|p| p.extension().is_some_and(|e| e == "pftrace")).unwrap();
        let trace = Trace::decode(&*std::fs::read(file).unwrap()).unwrap();
        let begun = trace.packet.iter().filter_map(|p| p.track_event.as_ref()).filter(|e| e.r#type == Some(TYPE_SLICE_BEGIN)).count();
        assert_eq!(begun, 101);
    }
    std::fs::remove_dir_all(&folder).unwrap();
}
