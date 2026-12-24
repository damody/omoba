#![cfg(feature = "insights")]
//! 開啟時：定期寫出不用等收尾，被直接停掉也讀得到。內容由 SDK 附的 ri-convert 讀回檢查，見 omfre/docs/trace.md。

#[test]
fn a_recording_is_on_disk_before_it_ends() {
    let folder = std::env::temp_dir().join(format!("om-trace-insights-{}", std::process::id()));
    std::env::set_var("OM_TRACE_DIR", &folder);
    let session = om_trace::session!("測試");
    for units in 0..100 {
        om_trace::frame!("畫面");
        { om_trace::scope!("更新"); }
        om_trace::counter!("單位數", units);
    }
    om_trace::instant!("開打");
    let mut laps = om_trace::Laps::start("階段");
    laps.lap("輸入");
    laps.lap("模擬");
    om_trace::GpuTrack::new("顯示卡").passes([("陰影", 100, 200), ("場景", 200, 900)].into_iter());
    std::thread::Builder::new().name("工人".into()).spawn(|| { om_trace::function!(); }).unwrap().join().unwrap();
    std::thread::sleep(std::time::Duration::from_millis(1200));
    let file = std::fs::read_dir(&folder).unwrap().map(|e| e.unwrap().path()).find(|p| p.extension().is_some_and(|e| e == "utrace")).unwrap();
    let before = std::fs::read(&file).unwrap();
    drop(session);
    let whole = std::fs::read(&file).unwrap();
    assert_eq!(&whole[..4], b"2CRT");
    // 收尾只再補幾個結束事件。
    assert!(before.len() > 2000 && whole.len() - before.len() < 1000, "{} / {}", before.len(), whole.len());
    if let Some(keep) = std::env::var_os("OM_TRACE_KEEP") {
        std::fs::copy(&file, keep).unwrap();
    }
    std::fs::remove_dir_all(&folder).unwrap();
}
